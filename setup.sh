#!/usr/bin/env bash
#
# Installs everything this Neovim config needs: macOS, Debian/Ubuntu/Raspberry Pi OS, and WSL.
# Safe to run again: anything already installed in a suitable version is left alone.
#
# Linux binaries go to ~/.local (no root); only system packages use sudo.
# Kept compatible with bash 3.2, the version shipped with macOS.

set -uo pipefail

MIN_NVIM=0.12.0
MIN_TREE_SITTER=0.26.1
MIN_NODE=22.22.3
MIN_GO=1.25.1
MIN_JAVA=21

PLATFORM=
WITH_LATEX=0
SKIP_PLUGINS=0
CHECK_ONLY=0
FAILED=()

CONFIG_DIR=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)
BIN_DIR=$HOME/.local/bin
OPT_DIR=$HOME/.local/opt

usage() {
  cat <<'USAGE'
Usage: ./setup.sh [options]

  --platform mac|linux|wsl  Override the detected system
  --with-latex              Also install LaTeX and a PDF viewer (several GB)
  --skip-plugins            Install tools only, not plugins, parsers and LSP servers
  --check                   Only report what is installed or missing; changes nothing
  -h, --help                Show this help

Set GITHUB_TOKEN if GitHub's anonymous download limit is reached.
USAGE
}

info() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }
ok() { printf '  \033[32mok\033[0m   %s\n' "$*"; }
warn() { printf '  \033[33mwarn\033[0m %s\n' "$*" >&2; }
die() { printf '\033[31merror:\033[0m %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

while [ $# -gt 0 ]; do
  case $1 in
    --platform) [ $# -ge 2 ] || die '--platform needs a value'; PLATFORM=$2; shift ;;
    --platform=*) PLATFORM=${1#*=} ;;
    --with-latex) WITH_LATEX=1 ;;
    --skip-plugins) SKIP_PLUGINS=1 ;;
    --check) CHECK_ONLY=1 ;;
    -h | --help) usage; exit 0 ;;
    *) usage >&2; die "unknown option: $1" ;;
  esac
  shift
done

# ------------------------------------------------------------------ detection

detect_platform() {
  case $(uname -s) in
    Darwin) echo mac ;;
    Linux) if grep -qi microsoft /proc/version 2>/dev/null; then echo wsl; else echo linux; fi ;;
  esac
}

[ -n "$PLATFORM" ] || PLATFORM=$(detect_platform)
case $PLATFORM in
  mac | linux | wsl) ;;
  '') die 'could not detect the system; use --platform mac|linux|wsl' ;;
  *) die "invalid platform: $PLATFORM (use mac, linux or wsl)" ;;
esac
if [ "$PLATFORM" = mac ] && [ "$(uname -s)" != Darwin ]; then die '--platform mac only works on macOS'; fi
if [ "$PLATFORM" != mac ] && [ "$(uname -s)" != Linux ]; then die "--platform $PLATFORM only works on Linux"; fi

case $(uname -m) in
  arm64 | aarch64) ARCH=arm64 ;;
  x86_64 | amd64) ARCH=x64 ;;
  *) die "unsupported architecture: $(uname -m) (a 64-bit system is required)" ;;
esac
# A 64-bit kernel can run a 32-bit userland (older Raspberry Pi OS)
if [ "$PLATFORM" != mac ] && [ "$(getconf LONG_BIT)" != 64 ]; then die 'a 64-bit operating system is required'; fi

export PATH="$BIN_DIR:$PATH"

# ------------------------------------------------------------------- versions

# version_ge A B: true when A >= B
version_ge() { [ "$(printf '%s\n%s\n' "$1" "$2" | sort -V | head -n 1)" = "$2" ]; }

# Prints the version of a tool, or nothing when it is missing or cannot run
tool_version() {
  have "$1" || return 0
  case $1 in
    go) go version 2>/dev/null ;;
    java) java -version 2>&1 | sed -n 's/.*version "\([0-9.]*\).*/\1/p' ;;
    lazygit) lazygit --version 2>/dev/null | sed 's/.*, version=//' ;;
    *) "$1" --version 2>/dev/null ;;
  esac | grep -oE '[0-9]+(\.[0-9]+)*' | head -n 1
}

# meets TOOL MIN: installed, runnable and recent enough
meets() {
  local version
  version=$(tool_version "$1")
  [ -n "$version" ] && version_ge "$version" "$2"
}

# step NAME COMMAND...: run a step; a failure is recorded without stopping the rest
step() {
  local name=$1
  shift
  info "$name"
  "$@" || { warn "$name failed"; FAILED+=("$name"); }
}

# ---------------------------------------------------------------------- macOS

setup_mac() {
  if ! have brew; then die 'Homebrew is required: see https://brew.sh and run this script again'; fi

  brew_formula() { brew list --formula "$1" >/dev/null 2>&1 || brew install "$1"; }
  # need TOOL MIN FORMULA: install or upgrade only when the current one is not enough
  need() {
    meets "$1" "$2" && { ok "$1 $(tool_version "$1")"; return; }
    if brew list --formula "$3" >/dev/null 2>&1; then brew upgrade "$3"; else brew install "$3"; fi
  }

  if ! xcode-select -p >/dev/null 2>&1; then die 'run "xcode-select --install" first, then run this script again'; fi
  step 'Neovim' need nvim $MIN_NVIM neovim
  step 'tree-sitter CLI' need tree-sitter $MIN_TREE_SITTER tree-sitter-cli
  step 'Node.js' need node $MIN_NODE node
  step 'Go' need go $MIN_GO go
  local tool
  for tool in rg:ripgrep fd:fd wget:wget lazygit:lazygit lazydocker:lazydocker php:php sql-formatter:sql-formatter; do
    have "${tool%%:*}" || step "${tool#*:}" brew_formula "${tool#*:}"
  done
  meets java $MIN_JAVA || step 'Java' brew install --cask temurin
  if ! have sshfs; then
    [ -d /Library/Filesystems/macfuse.fs ] || step 'macFUSE' brew install --cask macfuse
    step 'sshfs' brew install gromgit/fuse/sshfs-mac
    warn 'macFUSE: approve it in System Settings > Privacy & Security and restart the Mac'
  fi
  if [ $WITH_LATEX = 1 ]; then
    have latexmk || step 'LaTeX' brew install --cask mactex-no-gui
    [ -d /Applications/Skim.app ] || step 'Skim' brew install --cask skim
  fi
}

# --------------------------------------------------------------- Linux and WSL

apt_install() { $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends "$@"; }

apt_base() {
  $SUDO apt-get update &&
    apt_install ca-certificates curl wget git unzip tar gzip xz-utils build-essential jq \
      ripgrep fd-find php-cli php-xml php-mbstring sshfs xdg-utils
}

apt_latex() {
  apt_install latexmk texlive-latex-recommended texlive-latex-extra texlive-fonts-recommended texlive-lang-portuguese \
    texlive-extra-utils libyaml-tiny-perl libfile-homedir-perl
}

fetch() { curl -fsSL --retry 3 --connect-timeout 20 -o "$2" "$1"; }

check_sha256() {
  [ -n "$2" ] || { warn "no checksum published for $(basename "$1")"; return 1; }
  echo "$2  $1" | sha256sum -c --status || { warn "checksum mismatch: $(basename "$1")"; return 1; }
}

# github_asset REPO REGEX FILE: download the matching asset of the latest release and verify it
github_asset() {
  local json url sha
  local auth=()
  [ -z "${GITHUB_TOKEN:-}" ] || auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  json=$(curl -fsSL --retry 3 ${auth[@]+"${auth[@]}"} "https://api.github.com/repos/$1/releases/latest") || return 1
  url=$(jq -r --arg re "$2" 'first(.assets[] | select(.name | test($re))).browser_download_url // empty' <<<"$json")
  sha=$(jq -r --arg re "$2" 'first(.assets[] | select(.name | test($re))).digest // empty' <<<"$json")
  [ -n "$url" ] || { warn "no release file for $1 ($ARCH)"; return 1; }
  fetch "$url" "$3" && check_sha256 "$3" "${sha#sha256:}"
}

# install_tree NAME ARCHIVE: unpack a tarball with a single top directory into ~/.local/opt/NAME
install_tree() {
  local new="$OPT_DIR/$1.new"
  rm -rf "$new" && mkdir -p "$new" &&
    tar -xf "$2" -C "$new" --strip-components=1 &&
    rm -rf "${OPT_DIR:?}/$1" && mv "$new" "$OPT_DIR/$1"
}

link() { ln -sfn "$1" "$BIN_DIR/$(basename "${2:-$1}")"; }

install_nvim() {
  local arch=x86_64
  [ $ARCH = x64 ] || arch=arm64
  github_asset neovim/neovim "^nvim-linux-$arch\\.tar\\.gz$" "$TMP/nvim.tgz" &&
    install_tree nvim "$TMP/nvim.tgz" && link "$OPT_DIR/nvim/bin/nvim" && meets nvim $MIN_NVIM
}

install_tree_sitter() {
  if github_asset tree-sitter/tree-sitter "^tree-sitter-cli-linux-$ARCH\\.zip$" "$TMP/ts.zip" &&
    unzip -qo "$TMP/ts.zip" -d "$TMP/ts" && install -m 755 "$TMP/ts/tree-sitter" "$BIN_DIR/tree-sitter" &&
    meets tree-sitter $MIN_TREE_SITTER; then return; fi
  # The official binary may need a newer glibc than the one in this distribution
  rm -f "$BIN_DIR/tree-sitter"
  warn 'the official tree-sitter binary does not run here; building it (this takes a few minutes)'
  build_tree_sitter
}

build_tree_sitter() {
  local cargo_home="$TMP/cargo" target=x86_64-unknown-linux-gnu
  [ $ARCH = x64 ] || target=aarch64-unknown-linux-gnu
  apt_install libclang-dev || return 1
  # Temporary Rust toolchain, removed with $TMP at the end
  fetch "https://static.rust-lang.org/rustup/dist/$target/rustup-init" "$TMP/rustup-init" &&
    fetch "https://static.rust-lang.org/rustup/dist/$target/rustup-init.sha256" "$TMP/rustup-init.sha256" &&
    check_sha256 "$TMP/rustup-init" "$(cut -d' ' -f1 "$TMP/rustup-init.sha256")" &&
    chmod +x "$TMP/rustup-init" &&
    CARGO_HOME=$cargo_home RUSTUP_HOME=$TMP/rustup "$TMP/rustup-init" -y -q --no-modify-path --profile minimal &&
    CARGO_HOME=$cargo_home RUSTUP_HOME=$TMP/rustup "$cargo_home/bin/cargo" install -q --locked --root "$HOME/.local" tree-sitter-cli &&
    meets tree-sitter $MIN_TREE_SITTER
}

install_node() {
  local base=https://nodejs.org/dist version file sha
  version=$(curl -fsSL "$base/index.json" | jq -r 'first(.[] | select(.lts)).version') || return 1
  file="node-$version-linux-$ARCH.tar.xz"
  sha=$(curl -fsSL "$base/$version/SHASUMS256.txt" | awk -v f="$file" '$2 == f { print $1 }')
  fetch "$base/$version/$file" "$TMP/node.txz" && check_sha256 "$TMP/node.txz" "$sha" &&
    install_tree node "$TMP/node.txz" || return 1
  local tool
  for tool in node npm npx; do link "$OPT_DIR/node/bin/$tool"; done
  meets node $MIN_NODE
}

install_go() {
  local arch=amd64 json file sha
  [ $ARCH = x64 ] || arch=arm64
  json=$(curl -fsSL 'https://go.dev/dl/?mode=json' |
    jq --arg a $arch 'first(.[] | select(.stable)).files[] | select(.os == "linux" and .arch == $a and .kind == "archive")') || return 1
  file=$(jq -r .filename <<<"$json")
  sha=$(jq -r .sha256 <<<"$json")
  fetch "https://go.dev/dl/$file" "$TMP/go.tgz" && check_sha256 "$TMP/go.tgz" "$sha" &&
    install_tree go "$TMP/go.tgz" && link "$OPT_DIR/go/bin/go" && meets go $MIN_GO
}

install_java() {
  # Prefer the distribution package; fall back to Eclipse Temurin where it is too old
  if [ -n "$(apt-cache search --names-only "^openjdk-$MIN_JAVA-jdk-headless$")" ]; then
    apt_install "openjdk-$MIN_JAVA-jdk-headless" && meets java $MIN_JAVA && return
  fi
  local arch=x64 json
  [ $ARCH = x64 ] || arch=aarch64
  json=$(curl -fsSL "https://api.adoptium.net/v3/assets/latest/$MIN_JAVA/hotspot?os=linux&architecture=$arch&image_type=jdk") || return 1
  fetch "$(jq -r '.[0].binary.package.link' <<<"$json")" "$TMP/jdk.tgz" &&
    check_sha256 "$TMP/jdk.tgz" "$(jq -r '.[0].binary.package.checksum' <<<"$json")" &&
    install_tree jdk "$TMP/jdk.tgz" && link "$OPT_DIR/jdk/bin/java" && link "$OPT_DIR/jdk/bin/javac" && meets java $MIN_JAVA
}

# install_lazy NAME: lazygit or lazydocker
install_lazy() {
  local arch=x86_64
  [ $ARCH = x64 ] || arch=arm64
  github_asset "jesseduffield/$1" "^$1_.*_[Ll]inux_$arch\\.tar\\.gz$" "$TMP/$1.tgz" &&
    tar -xf "$TMP/$1.tgz" -C "$TMP" "$1" && install -m 755 "$TMP/$1" "$BIN_DIR/$1"
}

install_sql_formatter() {
  npm install --silent --global --prefix "$HOME/.local" sql-formatter && have sql-formatter
}

setup_linux() {
  have apt-get || die 'only apt-based distributions are supported (Debian, Ubuntu, Raspberry Pi OS)'
  SUDO=
  if [ "$(id -u)" -ne 0 ]; then
    have sudo || die 'sudo is required to install system packages'
    SUDO=sudo
  fi
  TMP=$(mktemp -d) || die 'could not create a temporary directory'
  trap 'rm -rf "$TMP"' EXIT
  mkdir -p "$BIN_DIR" "$OPT_DIR"

  step 'System packages (apt)' apt_base
  # Debian ships fd as "fdfind"
  if ! have fd && have fdfind; then link "$(command -v fdfind)" fd; fi

  if meets nvim $MIN_NVIM; then ok "nvim $(tool_version nvim)"; else step 'Neovim' install_nvim; fi
  if meets tree-sitter $MIN_TREE_SITTER; then ok "tree-sitter $(tool_version tree-sitter)"; else step 'tree-sitter CLI' install_tree_sitter; fi
  if meets node $MIN_NODE; then ok "node $(tool_version node)"; else step 'Node.js' install_node; fi
  if meets go $MIN_GO; then ok "go $(tool_version go)"; else step 'Go' install_go; fi
  if meets java $MIN_JAVA; then ok "java $(tool_version java)"; else step 'Java' install_java; fi
  have lazygit || step 'lazygit' install_lazy lazygit
  have lazydocker || step 'lazydocker' install_lazy lazydocker
  have sql-formatter || step 'sql-formatter' install_sql_formatter

  if [ "$PLATFORM" = linux ]; then
    step 'Clipboard tools' apt_install wl-clipboard xclip
  fi
  if [ $WITH_LATEX = 1 ]; then
    have latexmk || step 'LaTeX' apt_latex
    if [ "$PLATFORM" = wsl ]; then
      have wslview || step 'wslu (opens PDFs in Windows)' apt_install wslu
    else
      have zathura || step 'Zathura' apt_install zathura zathura-pdf-poppler
    fi
  fi
}

# -------------------------------------------------- plugins, parsers and servers

# nvim_lua CODE: run Lua in headless Neovim with this config loaded
# (custom.plugins is the last thing init.lua loads, so it being loaded means init.lua succeeded)
nvim_lua() {
  nvim --headless --cmd 'lua vim.g.setup_sync = true' --cmd 'let g:auto_session_enabled = v:false' \
    -c "lua if not package.loaded['custom.plugins'] then vim.cmd 'cquit' end" -c "lua $1" -c 'qa!' </dev/null
}

sync_plugins() {
  # Fails when Neovim reports an error, which -c alone would hide
  nvim_lua "local ok, err = pcall(vim.pack.update, nil, { target = 'lockfile', force = true }) if not ok then io.stderr:write(err) vim.cmd 'cquit' end" &&
    nvim_lua "local s = require 'gitlab.server' local ok, err = pcall(s.build, true) if not ok then io.stderr:write(err) vim.cmd 'cquit' end"
}

sync_mason() {
  nvim_lua "vim.cmd 'MasonToolsInstallSync'"
  printf '\n'
  # mason-tool-installer does not return failures, so compare against its own list
  nvim_lua "
    local missing = {}
    local map = require('mason-lspconfig').get_mappings().lspconfig_to_package
    for _, name in ipairs(vim.g.mason_ensure_installed or {}) do
      local pkg = map[name] or name
      if not require('mason-registry').is_installed(pkg) then missing[#missing + 1] = pkg end
    end
    if #missing > 0 then io.stderr:write('\nnot installed: ' .. table.concat(missing, ', ') .. '\n') vim.cmd 'cquit' end" && return
  warn 'this can be a temporary download problem; run this script again later'
  return 1
}

setup_plugins() {
  local expected=${XDG_CONFIG_HOME:-$HOME/.config}/nvim
  if [ "$(cd "$expected" 2>/dev/null && pwd -P)" != "$CONFIG_DIR" ]; then
    warn "this repository is not at $expected, so Neovim would not load it; plugins skipped"
    FAILED+=('plugins (wrong config location)')
    return
  fi
  meets nvim $MIN_NVIM || { FAILED+=('plugins (Neovim unavailable)'); return; }
  step 'Plugins and Treesitter parsers' sync_plugins
  step 'LSP servers and formatters (Mason)' sync_mason
}

# --------------------------------------------------------------------- report

report() {
  info "Summary ($PLATFORM, $ARCH)"
  local entry tool min version missing=0
  for entry in nvim:$MIN_NVIM tree-sitter:$MIN_TREE_SITTER node:$MIN_NODE go:$MIN_GO java:$MIN_JAVA \
    git: make: rg: fd: lazygit: lazydocker: php: sql-formatter: sshfs:; do
    tool=${entry%%:*} min=${entry#*:}
    version=$(tool_version "$tool")
    if ! have "$tool"; then
      warn "$tool: missing"
      missing=1
    elif [ -n "$min" ] && ! meets "$tool" "$min"; then
      warn "$tool: ${version:-does not run} (needs $min or newer)"
      missing=1
    else
      ok "$tool ${version:-}"
    fi
  done
  if have latexmk; then ok 'latexmk'; else echo '  --   latexmk: optional, use --with-latex'; fi
  return $missing
}

if [ $CHECK_ONLY = 1 ]; then
  report
  exit
fi

info "Setting up Neovim for $PLATFORM ($ARCH)"
if [ "$PLATFORM" = mac ]; then setup_mac; else setup_linux; fi
[ $SKIP_PLUGINS = 1 ] || setup_plugins

echo
report || FAILED+=('missing tools (see summary)')
if [ "$PLATFORM" != mac ]; then
  echo
  echo 'If "nvim" is not found or is an old version, add this to ~/.bashrc or ~/.zshrc and open a new terminal:'
  # shellcheck disable=SC2016
  echo '  export PATH="$HOME/.local/bin:$PATH"'
fi
if [ ${#FAILED[@]} -gt 0 ]; then
  echo
  warn 'Finished with problems:'
  printf '         - %s\n' "${FAILED[@]}" >&2
  exit 1
fi
echo
info 'Done. Open Neovim and run :checkhealth'

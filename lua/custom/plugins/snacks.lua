local function gh(repo) return 'https://github.com/' .. repo end

-- snacks.nvim replaces dressing.nvim (vim.ui.input), lazygit.nvim and lazydocker.nvim.
-- Lists (vim.ui.select) are still handled by telescope-ui-select.
vim.pack.add { gh 'folke/snacks.nvim' }

require('snacks').setup {
  input = { enabled = true },
  indent = { enabled = true, animate = { enabled = false } },
  picker = { enabled = false, ui_select = false },
}

local function lazygit() Snacks.lazygit() end
local function lazydocker() Snacks.terminal.toggle 'lazydocker' end

vim.keymap.set('n', '<leader>gg', lazygit, { desc = 'LazyGit' })
vim.keymap.set('n', '<leader>lg', lazygit, { desc = 'LazyGit' })
vim.keymap.set('n', '<leader>gD', lazydocker, { desc = 'LazyDocker' })
vim.keymap.set('n', '<leader>ld', lazydocker, { desc = 'LazyDocker' })

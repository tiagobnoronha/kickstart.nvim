local function gh(repo) return 'https://github.com/' .. repo end

vim.pack.add { gh 'lervag/vimtex' }

-- PDF viewer: Skim on macOS, Zathura on Linux when installed, otherwise the system
-- default (on WSL, `wslview` opens the PDF in the Windows default app)
if vim.fn.has 'mac' == 1 then
  vim.g.vimtex_view_method = 'skim'
elseif vim.fn.executable 'zathura' == 1 then
  vim.g.vimtex_view_method = 'zathura'
else
  vim.g.vimtex_view_method = 'general'
  if vim.fn.has 'wsl' == 1 and vim.fn.executable 'wslview' == 1 then vim.g.vimtex_view_general_viewer = 'wslview' end
end
vim.g.vimtex_compiler_method = 'latexmk'
vim.g.vimtex_mappings_enabled = 1

vim.keymap.set('n', '<leader>lc', '<cmd>VimtexCompile<cr>',   { desc = '[L]aTeX [C]ompile (toggle)' })
vim.keymap.set('n', '<leader>lv', '<cmd>VimtexView<cr>',      { desc = '[L]aTeX [V]iew PDF' })
vim.keymap.set('n', '<leader>le', '<cmd>VimtexErrors<cr>',    { desc = '[L]aTeX [E]rrors' })
vim.keymap.set('n', '<leader>lk', '<cmd>VimtexClean<cr>',     { desc = '[L]aTeX [K]lean aux files' })
vim.keymap.set('n', '<leader>lt', '<cmd>VimtexTocToggle<cr>', { desc = '[L]aTeX [T]oc' })

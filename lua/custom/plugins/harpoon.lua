local function gh(repo) return 'https://github.com/' .. repo end

vim.pack.add { { src = gh 'ThePrimeagen/harpoon', version = 'harpoon2' } }

local harpoon = require 'harpoon'
harpoon:setup()

vim.keymap.set('n', '<leader>Ha', function() harpoon:list():add() end, { desc = '[H]arpoon [A]dd file' })
vim.keymap.set('n', '<leader>Hh', function() harpoon.ui:toggle_quick_menu(harpoon:list()) end, { desc = '[H]arpoon menu' })

-- <C-1>..<C-4> depend on terminal support, so <leader>1..4 do the same everywhere
for i = 1, 4 do
  local function select() harpoon:list():select(i) end
  vim.keymap.set('n', '<C-' .. i .. '>', select, { desc = 'Harpoon file ' .. i })
  vim.keymap.set('n', '<leader>' .. i, select, { desc = 'Harpoon file ' .. i })
end

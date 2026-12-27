local function gh(repo) return 'https://github.com/' .. repo end

vim.pack.add { { src = gh 'ThePrimeagen/harpoon', version = 'harpoon2' } }

local harpoon = require 'harpoon'
-- Keep edits made in the menu (reorder, dd) when it is closed; by default only :w saves them
harpoon:setup { settings = { save_on_toggle = true, sync_on_ui_close = true } }

vim.keymap.set('n', '<leader>Ha', function() harpoon:list():add() end, { desc = '[H]arpoon [A]dd file' })
vim.keymap.set('n', '<leader>Hd', function()
  local list = harpoon:list()
  if list:get_by_value(list.config.create_list_item(list.config).value) then
    list:remove()
    vim.notify 'Harpoon: file removed'
  else
    vim.notify('Harpoon: this file is not in the list', vim.log.levels.WARN)
  end
end, { desc = '[H]arpoon [D]elete file' })
vim.keymap.set('n', '<leader>Hh', function() harpoon.ui:toggle_quick_menu(harpoon:list()) end, { desc = '[H]arpoon menu' })

-- <C-1>..<C-4> depend on terminal support, so <leader>1..4 do the same everywhere
for i = 1, 4 do
  local function select() harpoon:list():select(i) end
  vim.keymap.set('n', '<C-' .. i .. '>', select, { desc = 'Harpoon file ' .. i })
  vim.keymap.set('n', '<leader>' .. i, select, { desc = 'Harpoon file ' .. i })
  require('which-key').add { { '<leader>' .. i, hidden = true } } -- works, but stays out of the menu
end

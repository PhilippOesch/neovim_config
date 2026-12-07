vim.g.loaded_netrw = 1
vim.g.loaded_netrwPlugin = 1

-- Set <space> as the leader key
-- See `:help mapleader`
--  NOTE: Must happen before plugins are required (otherwise wrong leader will be used)
vim.g.mapleader = " "
vim.g.maplocalleader = " "

vim.o.scrollback = 0
vim.opt_global.exrc = true

local plugins = require("utils.plugin_manager").new({
	"https://github.com/tpope/vim-fugitive",
	"https://github.com/tpope/vim-rhubarb",
	"https://github.com/tpope/vim-sleuth",
	"https://github.com/nvim-lua/plenary.nvim",
	"https://github.com/j-hui/fidget.nvim",
	"https://github.com/MunifTanjim/nui.nvim",
	"https://github.com/nvim-mini/mini.test",
	require("plugins.whichkey"),
	require("plugins.todo"),
	require("plugins.webdev_icons"),
	require("config.theme"),
	require("plugins.comment"),
	require("plugins.autopairs"),
	require("plugins.conform"),
	require("plugins.dadbod"),
	require("plugins.lsp.init"),
	require("plugins.treesitter"),
	require("plugins.gitsigns"),
	require("plugins.harpoon"),
	require("plugins.blink_cmp"),
	require("plugins.oil"),
	require("plugins.rest"),
	require("plugins.snacks"),
	require("plugins.diff"),
	require("plugins.todo_comment"),
	require("plugins.surround"),
	require("plugins.strudel"),
	require("plugins.smear_nvim"),
	require("plugins.obsidian_nvim"),
	require("plugins.markdown_render"),
	require("plugins.markdown_web_preview"),
	require("plugins.dap.init"),
	require("plugins.persisted_nvim"),
	require("plugins.nvimcolorizer"),
	require("plugins.lineforge"),
	require("plugins.clipboard"),
	require("plugins.testreport"),
	require("plugins.liveserver"),
	require("plugins.otter"),
	require("plugins.ado"),
	require("plugins.herdr_prompt"),
})

require("config.general")
require("config.keymaps")

plugins:init()

vim.api.nvim_create_user_command("PackUpdateSingle", function()
	plugins:select_update()
end, { desc = "Select and update a single installed plugin" })

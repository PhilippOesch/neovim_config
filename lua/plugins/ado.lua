-- ado.nvim: setup() lives in ~/dev/.nvim.lua (exrc), so local paths stay out of this repo.
---@type Config.Plugin
return {
	deps = {
		"git@ssh.dev.azure.com:v3/babtec/Gamble/babo.nvim",
	},
	init = function()
		-- vim.opt.rtp:prepend(vim.fn.expand("~/dev/ado.nvim"))
	end,
}

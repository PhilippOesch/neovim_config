---@type Config.Plugin
return {
	deps = {
		"https://github.com/tpope/vim-dadbod",
		"https://github.com/kristijanhusak/vim-dadbod-ui",
		"https://github.com/kristijanhusak/vim-dadbod-completion",
	},
	init = function()
		vim.g.db_ui_use_nerd_fonts = 1
		vim.g.db_ui_winwidth = 45
		vim.g.db_ui_win_position = "right"
		vim.g.db_ui_auto_execute_table_helpers = 1
		vim.g.db_ui_use_nvim_notify = 1

		vim.api.nvim_create_user_command("DBUIT", "tab DBUI", { desc = "open DBUI" })

		-- vim-dadbod fires User <output-file>/DBExecutePost after writing the result file
		vim.api.nvim_create_autocmd("User", {
			group = vim.api.nvim_create_augroup("UserDbuiRealign", { clear = true }),
			pattern = "*DBExecutePost",
			desc = "shrink sqlcmd column padding in SQL Server results",
			callback = function(args)
				local file = vim.fn.fnamemodify(args.match, ":h")
				local buf = vim.fn.bufnr(file)
				local db = buf > 0 and vim.b[buf].db or nil
				local url = type(db) == "table" and db.db_url or nil
				if type(url) ~= "string" or not url:lower():match("^sqlserver:") then
					return
				end
				local lines = vim.fn.readfile(file, "b")
				local realigned = require("utils.dbout_realign").realign(lines)
				if vim.deep_equal(realigned, lines) then
					return
				end
				vim.fn.writefile(realigned, file, "b")
				local win = vim.fn.win_findbuf(buf)[1]
				if win then
					vim.api.nvim_win_call(win, function()
						vim.cmd("silent edit!")
					end)
				end
			end,
		})
	end,
}

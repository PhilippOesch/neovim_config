---@type Config.Plugin
return {
	deps = {
		"git@github.com:PhilippOesch/testreport.nvim.git",
		-- {
		-- 	src = "git@github.com:PhilippOesch/testreport.nvim.git",
		-- 	version = "feat/allow-specifiying-adapter-on-run-tests",
		-- },
	},
	init = function()
		require("testreport").setup({
			sidebar_width = 60,
		})

		local function in_codediff()
			return require("codediff.ui.lifecycle").get_session(vim.api.nvim_get_current_tabpage()) ~= nil
		end

		vim.keymap.set("n", "<leader>tef", function()
			if in_codediff() then
				vim.schedule(function()
					require("testreport").run_file()
				end)
				return "<Ignore>"
			end
		end, { noremap = true, silent = true, desc = "Run tests for current file" })
		vim.keymap.set("n", "<leader>tet", function()
			if in_codediff() then
				vim.schedule(function()
					require("testreport").toggle_sidebar()
				end)
				return "<Ignore>"
			end
		end, { noremap = true, silent = true, desc = "Toggle test results sidebar" })

		vim.api.nvim_create_user_command("TestReportRun", function(opts)
			if opts.args and opts.args ~= "" then
				require("testreport").run_file(opts.args)
			else
				require("testreport").run_file()
			end
		end, { nargs = "?" })
	end,
}

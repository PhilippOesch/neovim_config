local M = {}

function M.init()
	vim.lsp.config("roc", {
		cmd = { "roc", "experimental-lsp" },
		filetypes = { "roc" },
		root_markers = { "main.roc", ".git" },
	})
	vim.lsp.enable("roc")
end

return M

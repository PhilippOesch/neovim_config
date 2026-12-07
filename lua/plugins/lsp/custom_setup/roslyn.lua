local lspHelpers = require("plugins.lsp.utils")

local M = {}

-- install roslyn: dotnet tool install --global roslyn-language-server --prerelease
-- see reference: https://github.com/dotnet/roslyn/blob/main/src/LanguageServer/Microsoft.CodeAnalysis.LanguageServer/README.md

local opts = {
	settings = {
		["csharp|inlay_hints"] = {
			csharp_enable_inlay_hints_for_implicit_object_creation = true,
			csharp_enable_inlay_hints_for_implicit_variable_types = true,
		},
		-- default is fullSolution: analyzes every project in the background
		["csharp|background_analysis"] = {
			dotnet_analyzer_diagnostics_scope = "openFiles",
			dotnet_compiler_diagnostics_scope = "openFiles",
		},
		-- reference counts above every member are expensive on big solutions
		-- ["csharp|code_lens"] = {
		-- 	dotnet_enable_references_code_lens = false,
		-- },
	},
}

function M.init()
	opts.capabilities = vim.tbl_deep_extend("force", {}, lspHelpers.capabilities, opts.capabilities or {})
	vim.lsp.config("roslyn", opts)
	vim.lsp.enable("roslyn")
end

return M

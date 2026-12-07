local obsidian_opts = {
	picker = {
		name = "snacks.picker", -- use snacks picker
	},
	workspaces = {
		{
			name = "personal",
			path = "$OBSIDIAN_PATH",
		},
	},
	completion = {
		min_chars = 3,
	},
	ui = {
		enable = true,
	},
	footer = {
		enabled = true,
		format = "{{backlinks}} backlinks  {{properties}} properties",
	},
	legacy_commands = false,
	notes_subdir = "01 - 📚 zettelkasten",
	templates = {
		enabled = true,
		folder = "04 - 📄 templates",
		notes_subdir = "01 - 📚 zettelkasten",
	},
	cache = {
		enabled = false,
		-- backend = "sharded",
	},
	-- see below for full list of options 👇
	attachments = {
		-- The default folder to place images in via `:ObsidianPasteImg`.
		-- If this is a relative path it will be interpreted as relative to the vault root.
		-- You can always override this per image by passing a full path to the command instead of just a filename.
		folder = "03 - 📁 attachments", -- This is the default
		-- A function that determines the text to insert in the note when pasting an image.
		-- It takes two arguments, the `obsidian.Client` and an `obsidian.Path` to the image file.
		-- This is the default implementation.
		---@param client obsidian.Client
		---@param path obsidian.Path the absolute path to the image file
		---@return string
		img_text_func = function(client, path)
			path = client:vault_relative_path(path) or path
			return string.format("![%s](%s)", path.name, path)
		end,
	},
}

---@type Config.Plugin
return {
	deps = {
		{
			src = "https://github.com/obsidian-nvim/obsidian.nvim",
			version = "v3.16.10",
		},
	},
	init = function()
		-- custom sharded cache backend (see lua/obsidian_cache.lua); must be
		-- registered before setup, and only when obsidian actually provides the
		-- cache module (guards against upstream API drift on version bumps)
		local ok = pcall(function()
			require("obsidian.cache").register("sharded", require("obsidian_cache"))
		end)
		if not ok then
			vim.notify("obsidian_cache: could not register sharded backend", vim.log.levels.WARN)
		end
		require("obsidian").setup(obsidian_opts)
	end,
}

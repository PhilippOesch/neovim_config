local MiniTest = require("mini.test")
local eq = MiniTest.expect.equality

local MODULE = "codediff.ui.lifecycle"
local original_module

-- Stub codediff's lifecycle module; get_session returns `session` for the current tabpage.
local function stub_session(session)
	package.loaded[MODULE] = {
		get_session = function(tabpage)
			if tabpage == vim.api.nvim_get_current_tabpage() then
				return session
			end
		end,
	}
end

local T = MiniTest.new_set({
	hooks = {
		pre_case = function()
			original_module = package.loaded[MODULE]
		end,
		post_case = function()
			package.loaded[MODULE] = original_module
			package.preload[MODULE] = nil
		end,
	},
})

local codediff_path = require("utils.codediff_path")

local function with_buf(fn)
	local buf = vim.api.nvim_create_buf(false, true)
	local ok, err = pcall(fn, buf)
	vim.api.nvim_buf_delete(buf, { force = true })
	if not ok then
		error(err, 0)
	end
end

local function session_for(original_bufnr, modified_bufnr)
	return {
		original_bufnr = original_bufnr,
		modified_bufnr = modified_bufnr,
		original = { relative = "src/old.lua", absolute = "/home/me/repo/src/old.lua" },
		modified = { relative = "src/a.lua", absolute = "/home/me/repo/src/a.lua" },
	}
end

T["modified buffer gives modified path"] = function()
	with_buf(function(buf)
		stub_session(session_for(-1, buf))
		eq(codediff_path.get(buf), "/home/me/repo/src/a.lua")
	end)
end

T["original buffer gives original path"] = function()
	with_buf(function(buf)
		stub_session(session_for(buf, -1))
		eq(codediff_path.get(buf), "/home/me/repo/src/old.lua")
	end)
end

T["unrelated buffer gives nil"] = function()
	with_buf(function(buf)
		stub_session(session_for(-1, -2))
		eq(codediff_path.get(buf), nil)
	end)
end

T["empty absolute path gives nil"] = function()
	with_buf(function(buf)
		local session = session_for(-1, buf)
		session.modified = { relative = "", absolute = "" }
		stub_session(session)
		eq(codediff_path.get(buf), nil)
	end)
end

T["no session gives nil"] = function()
	with_buf(function(buf)
		stub_session(nil)
		eq(codediff_path.get(buf), nil)
	end)
end

T["codediff not installed gives nil"] = function()
	package.loaded[MODULE] = nil
	package.preload[MODULE] = function()
		error("module not found")
	end
	with_buf(function(buf)
		eq(codediff_path.get(buf), nil)
	end)
end

T["defaults to the current buffer"] = function()
	with_buf(function(buf)
		stub_session(session_for(-1, buf))
		vim.api.nvim_set_current_buf(buf)
		eq(codediff_path.get(), "/home/me/repo/src/a.lua")
	end)
end

T["keymap modifiers give full path, name and cwd-relative path"] = function()
	local root = vim.fn.resolve(vim.fn.tempname())
	vim.fn.mkdir(root, "p")
	local old_cwd = vim.fn.getcwd()
	vim.fn.chdir(root)
	local ok, err = pcall(with_buf, function(buf)
		local session = session_for(-1, buf)
		session.modified = { relative = "src/a.lua", absolute = root .. "/src/a.lua" }
		stub_session(session)
		local path = codediff_path.get(buf)
		eq(vim.fn.fnamemodify(path, ":p"), root .. "/src/a.lua")
		eq(vim.fn.fnamemodify(path, ":t"), "a.lua")
		eq(vim.fn.fnamemodify(path, ":p:."), "src/a.lua")
	end)
	vim.fn.chdir(old_cwd)
	vim.fn.delete(root, "rf")
	if not ok then
		error(err, 0)
	end
end

return T

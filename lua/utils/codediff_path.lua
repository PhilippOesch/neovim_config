-- Real file path behind codediff.nvim buffers, for the copy-path keymaps.
local M = {}

-- Diff buffers: the session of the current tabpage knows the real path of both sides.
-- Needed because inline layout shows revisions in an unnamed scratch buffer.
local function from_diff_buffer(bufnr)
	local ok, lifecycle = pcall(require, "codediff.ui.lifecycle")
	local session = ok and lifecycle.get_session(vim.api.nvim_get_current_tabpage())
	if not session then
		return nil
	end
	local side
	if bufnr == session.modified_bufnr then
		side = session.modified
	elseif bufnr == session.original_bufnr then
		side = session.original
	end
	local path = side and side.absolute
	if path == nil or path == "" then
		return nil
	end
	return path
end

-- Returns the absolute working-tree path for a codediff buffer, nil for any other buffer.
---@param bufnr? integer defaults to the current buffer
---@return string?
function M.get(bufnr)
	bufnr = bufnr or vim.api.nvim_get_current_buf()
	return from_diff_buffer(bufnr)
end

return M

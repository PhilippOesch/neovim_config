-- References proxy for angularls + vtsls: asks angularls first, falls back to vtsls.
local M = {}
local REFERENCES = "textDocument/references"
local ERRORS = vim.lsp.protocol.ErrorCodes

-- True when nothing is left after a picker hides results on the cursor line.
local function nothing_useful(result, params)
	if not result or result == vim.NIL then return true end
	local file = vim.fs.normalize(vim.uri_to_fname(params.textDocument.uri))
	local cursor_line = params.position.line
	for _, loc in ipairs(result) do
		local same_file = vim.fs.normalize(vim.uri_to_fname(loc.uri)) == file
		if not same_file or loc.range.start.line > cursor_line or loc.range["end"].line < cursor_line then return false end
	end
	return true
end

function M.request_references(params, callback)
	local bufnr = vim.uri_to_bufnr(params.textDocument.uri)
	local function get_client(name) return vim.lsp.get_clients({ bufnr = bufnr, name = name })[1] end
	local angularls, vtsls = get_client("angularls"), get_client("vtsls")
	local function ask(client, fallback)
		local function on_result(err, result)
			if fallback and (err or nothing_useful(result, params)) then return ask(fallback) end
			callback(err, result)
		end
		if not client:request(REFERENCES, params, on_result, bufnr) then
			on_result({ code = ERRORS.InternalError, message = client.name .. ": request failed" })
		end
	end
	if angularls then
		ask(angularls, vtsls)
	elseif vtsls then
		ask(vtsls)
	else
		callback(nil, nil)
	end
end

local function proxy_server(dispatchers)
	local closing, last_id = false, 0
	local rpc = {}
	function rpc.request(method, params, callback, notify_reply)
		if closing then return false end
		last_id = last_id + 1
		local id = last_id
		local function reply(err, result)
			if closing then return end
			if notify_reply then notify_reply(id) end
			callback(err, result, id)
		end
		if method == "initialize" then
			reply(nil, { capabilities = { referencesProvider = true, positionEncoding = "utf-16" } })
		elseif method == REFERENCES then
			M.request_references(params, reply)
		elseif method == "shutdown" then
			reply(nil, nil)
		else
			reply({ code = ERRORS.MethodNotFound, message = "Method not found: " .. method })
		end
		return true, id
	end
	function rpc.notify(method)
		if method == "exit" then rpc.terminate() end
		return true
	end
	function rpc.is_closing() return closing end
	function rpc.terminate()
		if closing then return end
		closing = true
		dispatchers.on_exit(0, 0)
	end
	return rpc
end

function M.init()
	vim.api.nvim_create_autocmd("LspAttach", {
		group = vim.api.nvim_create_augroup("angular-references", { clear = true }),
		callback = function(event)
			local client = vim.lsp.get_client_by_id(event.data.client_id)
			if not client or (client.name ~= "angularls" and client.name ~= "vtsls") then return end
			client.server_capabilities.referencesProvider = false
			-- No root_dir: vim.lsp.start reuses the one proxy client for every buffer.
			vim.lsp.start({ name = "angular-references", cmd = proxy_server }, { bufnr = event.buf })
		end,
	})
end

return M

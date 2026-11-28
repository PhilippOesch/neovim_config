-- References proxy for angularls + vtsls: asks angularls first, falls back to vtsls.
local M = {}
local method = "textDocument/references"

-- True when nothing is left after a picker hides results on the cursor line.
local function cursor_line_only(result, params)
	if not result or result == vim.NIL then return true end
	local file = vim.fs.normalize(vim.uri_to_fname(params.textDocument.uri))
	local line = params.position.line
	for _, loc in ipairs(result) do
		local same_file = vim.fs.normalize(vim.uri_to_fname(loc.uri)) == file
		if not same_file or loc.range.start.line > line or loc.range["end"].line < line then return false end
	end
	return true
end

function M.route(params, callback)
	local bufnr = vim.uri_to_bufnr(params.textDocument.uri)
	local function find(name) return vim.lsp.get_clients({ bufnr = bufnr, name = name })[1] end
	local angular, typescript = find("angularls"), find("vtsls")
	local function ask(client, fallback)
		local function done(err, result)
			if fallback and (err or cursor_line_only(result, params)) then return ask(fallback) end
			callback(err, result)
		end
		if not client:request(method, params, done, bufnr) then
			done({ code = -32603, message = client.name .. ": request failed" })
		end
	end
	if angular then
		ask(angular, typescript)
	elseif typescript then
		ask(typescript)
	else
		callback(nil, nil)
	end
end

local function server(dispatchers)
	local closing, last_id = false, 0
	local rpc = {}
	function rpc.request(m, params, callback, notify_reply)
		if closing then return false end
		last_id = last_id + 1
		local id = last_id
		local function reply(err, result)
			if closing then return end
			if notify_reply then notify_reply(id) end
			callback(err, result, id)
		end
		if m == "initialize" then
			reply(nil, { capabilities = { referencesProvider = true, positionEncoding = "utf-16" } })
		elseif m == method then
			M.route(params, reply)
		elseif m == "shutdown" then
			reply(nil, nil)
		else
			reply({ code = -32601, message = "Method not found: " .. m })
		end
		return true, id
	end
	function rpc.notify(m)
		if m == "exit" then rpc.terminate() end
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

function M.setup()
	vim.api.nvim_create_autocmd("LspAttach", {
		group = vim.api.nvim_create_augroup("angular-references", { clear = true }),
		callback = function(event)
			local client = vim.lsp.get_client_by_id(event.data.client_id)
			if not client or (client.name ~= "angularls" and client.name ~= "vtsls") then return end
			client.server_capabilities.referencesProvider = false
			-- No root_dir: vim.lsp.start reuses the one proxy client for every buffer.
			vim.lsp.start({ name = "angular-references", cmd = server }, { bufnr = event.buf })
		end,
	})
end

return M

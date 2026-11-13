-- A buffer-local LSP proxy for the Angular/vtsls references overlap.
local M = {}
local method = "textDocument/references"
local name = "angular-references"
local routes = {}
local wrapped = {}

local function wrap(client)
	if wrapped[client.id] then return end
	local original = client.supports_method
	local function supports(a, b, c)
		local m, arg
		if a == client then
			m, arg = b, c
		else
			m, arg = a, b
		end
		local buf = type(arg) == "table" and arg.bufnr or arg
		if buf == 0 then buf = vim.api.nvim_get_current_buf() end
		if m == method and routes[buf] and routes[buf].members[client.id] then return false end
		return original(client, m, arg)
	end
	wrapped[client.id] = { client = client, original = original, supports = supports }
	client.supports_method = supports
end

local function unwrap_unused()
	for id, entry in pairs(wrapped) do
		local used = false
		for _, route in pairs(routes) do
			if route.members[id] then
				used = true
				break
			end
		end
		if not used then
			if entry.client.supports_method == entry.supports then
				entry.client.supports_method = entry.original
			end
			wrapped[id] = nil
		end
	end
end

-- The proxy speaks UTF-8. Translate both request positions and result ranges,
-- since the two underlying servers may use different encodings.
local function line_at(buf, line)
	if not vim.api.nvim_buf_is_loaded(buf) then vim.fn.bufload(buf) end
	return vim.api.nvim_buf_get_lines(buf, line, line + 1, false)[1] or ""
end

local function convert(position, buf, from, to)
	if from == to then return end
	local line = line_at(buf, position.line)
	local byte = vim.str_byteindex(line, from, position.character, false)
	position.character = vim.str_utfindex(line, to, byte, false)
end

local function convert_results(result, encoding)
	if not result or result == vim.NIL then return result end
	local locations = vim.islist(result) and result or { result }
	for _, loc in ipairs(locations) do
		local uri = loc.uri or loc.targetUri
		local range = loc.range or loc.targetSelectionRange
		if uri and range then
			local buf = vim.uri_to_bufnr(uri)
			convert(range.start, buf, encoding, "utf-8")
			convert(range["end"], buf, encoding, "utf-8")
		end
	end
	return result
end

local function hidden_only(result, params)
	if not result or result == vim.NIL then return true end
	local locations = vim.islist(result) and result or { result }
	local filename = vim.fs.normalize(vim.uri_to_fname(params.textDocument.uri))
	local line = params.position.line
	for _, loc in ipairs(locations) do
		local uri = loc.uri or loc.targetUri
		local range = loc.range or loc.targetSelectionRange
		if not uri
			or not range
			or vim.fs.normalize(vim.uri_to_fname(uri)) ~= filename
			or not (range.start.line == line or (range.start.line <= line and range["end"].line >= line))
		then
			return false
		end
	end
	return true
end

local function server(dispatchers, buf, angular, typescript)
	local next_id, pending, closing = 0, {}, false
	local rpc = {}
	local function finish(id, err, result)
		local request = pending[id]
		if not request then return end
		pending[id] = nil
		if request.notify then request.notify(id) end
		request.callback(err, result, id)
	end
	local function forward(id, client, params, fallback)
		local request = pending[id]
		if not request then return end
		local translated = vim.deepcopy(params)
		convert(translated.position, buf, "utf-8", client.offset_encoding)
		local completed = false
		local ok, sent, request_id = pcall(client.request, client, method, translated, function(err, result)
			completed = true
			if not pending[id] then return end
			if fallback and (err or hidden_only(result, translated)) then
				forward(id, typescript, params, false)
			else
				finish(id, err, err and nil or convert_results(result, client.offset_encoding))
			end
		end, buf)
		if not ok and completed then error(sent, 0) end
		if not ok or not sent then
			if fallback then
				forward(id, typescript, params, false)
			else
				finish(id, { code = -32603, message = tostring(ok and "request failed" or sent) })
			end
		elseif not completed and pending[id] then
			request.client, request.id = client, request_id
		end
	end
	function rpc.request(m, params, callback, notify)
		if closing then return false end
		next_id = next_id + 1
		local id = next_id
		if m == "initialize" then
			callback(nil, { capabilities = { referencesProvider = true, positionEncoding = "utf-8" } }, id)
		elseif m == "shutdown" then
			callback(nil, nil, id)
		elseif m == method then
			pending[id] = { callback = callback, notify = notify }
			forward(id, angular, params, true)
		else
			callback({ code = -32601, message = "Method not found" }, nil, id)
		end
		return true, id
	end
	function rpc.notify(m, params)
		if m == "$/cancelRequest" then
			local request = pending[params.id]
			if request then
				finish(params.id, { code = -32800, message = "Request cancelled" })
				if request.client and request.id then request.client:cancel_request(request.id) end
			end
		elseif m == "exit" then
			rpc.terminate()
		end
		return true
	end
	function rpc.is_closing() return closing end
	function rpc.terminate()
		if closing then return end
		closing = true
		local first_error
		local function attempt(fn, ...)
			local ok, err = pcall(fn, ...)
			if not ok and not first_error then first_error = err end
		end
		for id, request in pairs(pending) do
			attempt(finish, id, { code = -32800, message = "Request cancelled" })
			if request.client and request.id then attempt(request.client.cancel_request, request.client, request.id) end
		end
		attempt(dispatchers.on_exit, 0, 0)
		if first_error then error(first_error, 0) end
	end
	return rpc
end

local function update(buf)
	local clients = vim.lsp.get_clients({ bufnr = buf })
	local route = routes[buf]
	local angular, typescript, proxy_attached
	for _, client in ipairs(clients) do
		if route and client.id == route.id then proxy_attached = true end
		local entry = wrapped[client.id]
		local supports = entry and entry.original or client.supports_method
		if supports(client, method, buf) then
			if client.name == "angularls" then angular = angular or client end
			if client.name == "vtsls" then typescript = typescript or client end
		end
	end
	if route and (not proxy_attached or not angular or not typescript or route.angular ~= angular or route.typescript ~= typescript) then
		routes[buf] = nil
		local proxy = vim.lsp.get_client_by_id(route.id)
		if proxy then proxy:stop(true) end
		route = nil
	end
	if not route and angular and typescript and vim.api.nvim_buf_is_loaded(buf) then
		local id = vim.lsp.start({
			name = name,
			cmd = function(dispatchers) return server(dispatchers, buf, angular, typescript) end,
		}, { bufnr = buf, reuse_client = function() return false end })
		if id then
			route = { id = id, angular = angular, typescript = typescript, members = {} }
			routes[buf] = route
		end
	end
	if route then
		route.members = {}
		for _, client in ipairs({ route.angular, route.typescript }) do
			route.members[client.id] = true
			wrap(client)
		end
	end
	unwrap_unused()
end

function M.setup()
	local group = vim.api.nvim_create_augroup("angular-references", { clear = true })
	vim.api.nvim_create_autocmd({ "LspAttach", "LspDetach" }, {
		group = group,
		callback = function(event)
			vim.schedule(function() update(event.buf) end)
		end,
	})
end

return M

local MiniTest = require("mini.test")
local T = MiniTest.new_set()
local references = require("plugins.lsp.custom_setup.angular_references")
local eq = MiniTest.expect.equality

local uri = vim.uri_from_fname(vim.fn.tempname() .. "/app.component.ts")
local other_uri = vim.uri_from_fname(vim.fn.tempname() .. "/other.ts")
local params = { textDocument = { uri = uri }, position = { line = 4, character = 2 } }

local function location(location_uri, line)
	return { uri = location_uri, range = { start = { line = line, character = 0 }, ["end"] = { line = line, character = 5 } } }
end

local function fake_client(name, result)
	local client = { name = name, asked = 0 }
	function client:request(_, _, handler)
		self.asked = self.asked + 1
		handler(nil, result)
		return true, self.asked
	end
	return client
end

local function request_with(clients)
	local original = vim.lsp.get_clients
	vim.lsp.get_clients = function(filter)
		return vim.tbl_filter(function(c) return c.name == filter.name end, clients)
	end
	local answer
	references.request_references(params, function(err, result) answer = { err = err, result = result } end)
	vim.lsp.get_clients = original
	return answer
end

T["angular real results: vtsls is not asked"] = function()
	local angularls = fake_client("angularls", { location(other_uri, 10) })
	local vtsls = fake_client("vtsls", { location(other_uri, 20) })
	local answer = request_with({ angularls, vtsls })
	eq(answer.result, { location(other_uri, 10) })
	eq(vtsls.asked, 0)
end

T["angular cursor-line-only results: falls back to vtsls"] = function()
	local angularls = fake_client("angularls", { location(uri, 4) })
	local vtsls = fake_client("vtsls", { location(uri, 4), location(other_uri, 20) })
	local answer = request_with({ angularls, vtsls })
	eq(answer.result, { location(uri, 4), location(other_uri, 20) })
	eq(angularls.asked, 1)
	eq(vtsls.asked, 1)
end

T["only one server attached: returns that server's result"] = function()
	local only_angularls = fake_client("angularls", { location(uri, 4) })
	eq(request_with({ only_angularls }).result, { location(uri, 4) })
	local only_vtsls = fake_client("vtsls", { location(other_uri, 20) })
	eq(request_with({ only_vtsls }).result, { location(other_uri, 20) })
end

return T

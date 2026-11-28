local MiniTest = require("mini.test")
local T = MiniTest.new_set()
local references = require("plugins.lsp.references")
local eq = MiniTest.expect.equality

local uri = vim.uri_from_fname(vim.fn.tempname() .. "/app.component.ts")
local other_uri = vim.uri_from_fname(vim.fn.tempname() .. "/other.ts")
local params = { textDocument = { uri = uri }, position = { line = 4, character = 2 } }

local function location(location_uri, line)
	return { uri = location_uri, range = { start = { line = line, character = 0 }, ["end"] = { line = line, character = 5 } } }
end

local function fake(name, result)
	local client = { name = name, asked = 0 }
	function client:request(_, _, handler)
		self.asked = self.asked + 1
		handler(nil, result)
		return true, self.asked
	end
	return client
end

local function route(clients)
	local original = vim.lsp.get_clients
	vim.lsp.get_clients = function(filter)
		return vim.tbl_filter(function(c) return c.name == filter.name end, clients)
	end
	local answer
	references.route(params, function(err, result) answer = { err = err, result = result } end)
	vim.lsp.get_clients = original
	return answer
end

T["angular real results: vtsls is not asked"] = function()
	local angular = fake("angularls", { location(other_uri, 10) })
	local typescript = fake("vtsls", { location(other_uri, 20) })
	local answer = route({ angular, typescript })
	eq(answer.result, { location(other_uri, 10) })
	eq(typescript.asked, 0)
end

T["angular cursor-line-only results: falls back to vtsls"] = function()
	local angular = fake("angularls", { location(uri, 4) })
	local typescript = fake("vtsls", { location(uri, 4), location(other_uri, 20) })
	local answer = route({ angular, typescript })
	eq(answer.result, { location(uri, 4), location(other_uri, 20) })
	eq(angular.asked, 1)
	eq(typescript.asked, 1)
end

T["only one server attached: returns that server's result"] = function()
	local only_angular = fake("angularls", { location(uri, 4) })
	eq(route({ only_angular }).result, { location(uri, 4) })
	local only_typescript = fake("vtsls", { location(other_uri, 20) })
	eq(route({ only_typescript }).result, { location(other_uri, 20) })
end

return T

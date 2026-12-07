local MiniTest = require("mini.test")
local T = MiniTest.new_set()
local hp = require("plugins.herdr_prompt")
local eq = MiniTest.expect.equality

local function agent(name, cwd, pane, title, status)
	return { agent = name, cwd = cwd, pane_id = pane, terminal_title_stripped = title or pane, agent_status = status or "idle" }
end

local function list_json(agents)
	return vim.json.encode({ id = "cli:agent:list", result = { agents = agents, type = "agent_list" } })
end

local function scratch(lines)
	local buf = vim.api.nvim_create_buf(false, true)
	vim.api.nvim_buf_set_lines(buf, 0, -1, false, lines)
	return buf
end

T["buffer_text joins all lines with newline"] = function()
	local buf = scratch({ "first", "", "  third" })
	eq(hp.buffer_text(buf), "first\n\n  third")
	vim.api.nvim_buf_delete(buf, { force = true })
end

T["buffer_text returns nil for empty or whitespace-only buffer"] = function()
	local buf = scratch({ "", "  ", "\t" })
	eq(hp.buffer_text(buf), nil)
	vim.api.nvim_buf_delete(buf, { force = true })
end

T["claude_agents keeps only claude entries"] = function()
	local json = list_json({ agent("claude", "/a", "w1:p1"), agent("pi", "/a", "w1:p2"), agent("claude", "/b", "w1:p3") })
	local agents = hp.claude_agents(json)
	eq(#agents, 2)
	eq(agents[1].pane_id, "w1:p1")
	eq(agents[2].pane_id, "w1:p3")
end

T["claude_agents returns empty list when no claude agent runs"] = function()
	eq(hp.claude_agents(list_json({ agent("opencode", "/a", "w1:p1") })), {})
	eq(hp.claude_agents(list_json({})), {})
end

T["pick returns the single same-cwd agent directly"] = function()
	local a, b = agent("claude", "/a", "w1:p1"), agent("claude", "/b", "w1:p2")
	local target, choices = hp.pick({ a, b }, "/a")
	eq(target, a)
	eq(choices, nil)
end

T["pick offers only same-cwd agents when several match"] = function()
	local a1, a2, b = agent("claude", "/a", "w1:p1"), agent("claude", "/a", "w1:p2"), agent("claude", "/b", "w1:p3")
	local target, choices = hp.pick({ a1, b, a2 }, "/a")
	eq(target, nil)
	eq(choices, { a1, a2 })
end

T["pick offers all agents when none matches cwd exactly"] = function()
	local a, b = agent("claude", "/a/sub", "w1:p1"), agent("claude", "/", "w1:p2")
	local target, choices = hp.pick({ a, b }, "/a")
	eq(target, nil)
	eq(choices, { a, b })
end

T["label shows title and cwd"] = function()
	eq(hp.label(agent("claude", "/home/x", "w1:p1", "Fix tests")), "Fix tests (/home/x)")
end

-- Task 2: herdr calls, notifications, command, keymap

local orig = {}
local calls, notes, selects
local responses -- keyed by herdr subcommand: "list" / "send-text"; "throw" simulates missing binary
local choose -- function(items) -> chosen item or nil

local function stub()
	orig.system, orig.select, orig.notify = vim.system, vim.ui.select, vim.notify
	calls, notes, selects = {}, {}, {}
	vim.system = function(cmd, _, on_exit)
		table.insert(calls, cmd)
		local r = responses[cmd[3]]
		if r == "throw" then
			error("ENOENT: no such file or directory")
		end
		on_exit(vim.tbl_extend("keep", r, { code = 0, stdout = "", stderr = "" }))
		return {}
	end
	vim.ui.select = function(items, opts, on_choice)
		table.insert(selects, { items = items, labels = vim.tbl_map(opts.format_item, items) })
		on_choice(choose(items))
	end
	vim.notify = function(msg, level)
		table.insert(notes, { msg = msg, level = level })
	end
end

local function unstub()
	vim.system, vim.ui.select, vim.notify = orig.system, orig.select, orig.notify
end

local function send_calls()
	return vim.tbl_filter(function(c) return c[3] == "send-text" end, calls)
end

local function run(lines)
	local buf = scratch(lines)
	vim.api.nvim_set_current_buf(buf)
	hp.send()
	vim.wait(500, function() return #notes > 0 end)
	local after = vim.api.nvim_buf_get_lines(buf, 0, -1, false)
	vim.api.nvim_buf_delete(buf, { force = true })
	return after
end

local cwd = vim.fn.getcwd()
local S = MiniTest.new_set({ hooks = { pre_case = stub, post_case = unstub } })
T["send"] = S

S["inserts whole buffer as bracketed paste into the single same-cwd agent and leaves buffer unchanged"] = function()
	responses = {
		list = { stdout = list_json({ agent("claude", cwd, "w1:p1", "Here"), agent("claude", "/other", "w1:p2") }) },
		["send-text"] = {},
	}
	local after = run({ "line one", "line two" })
	eq(send_calls(), { { "herdr", "pane", "send-text", "w1:p1", "\27[200~line one\nline two\27[201~" } })
	eq(#selects, 0)
	eq(notes[1].level, vim.log.levels.INFO)
	eq(notes[1].msg:find("Here", 1, true) ~= nil, true)
	eq(notes[1].msg:find("inserted", 1, true) ~= nil, true)
	eq(after, { "line one", "line two" })
end

S["asks among same-cwd agents when several match and sends to the chosen one"] = function()
	responses = {
		list = { stdout = list_json({ agent("claude", cwd, "w1:p1", "A"), agent("claude", "/other", "w1:p2", "B"), agent("claude", cwd, "w1:p3", "C") }) },
		["send-text"] = {},
	}
	choose = function(items) return items[2] end
	run({ "hi" })
	eq(selects[1].labels, { "A (" .. cwd .. ")", "C (" .. cwd .. ")" })
	eq(send_calls()[1][4], "w1:p3")
end

S["asks among all claude agents when none has the same cwd"] = function()
	responses = {
		list = { stdout = list_json({ agent("claude", "/x", "w1:p1", "A"), agent("pi", cwd, "w1:p2", "P"), agent("claude", "/y", "w1:p3", "B") }) },
		["send-text"] = {},
	}
	choose = function(items) return items[1] end
	run({ "hi" })
	eq(selects[1].labels, { "A (/x)", "B (/y)" })
	eq(send_calls()[1][4], "w1:p1")
end

S["cancelling the picker sends nothing"] = function()
	responses = { list = { stdout = list_json({ agent("claude", "/x", "w1:p1"), agent("claude", "/y", "w1:p2") }) } }
	choose = function() return nil end
	local buf = scratch({ "hi" })
	vim.api.nvim_set_current_buf(buf)
	hp.send()
	vim.wait(500, function() return #selects > 0 end)
	eq(#selects, 1)
	eq(send_calls(), {})
	vim.api.nvim_buf_delete(buf, { force = true })
end

S["empty buffer notifies error and calls nothing"] = function()
	responses = {}
	run({ "", "   " })
	eq(calls, {})
	eq(notes[1].level, vim.log.levels.ERROR)
end

S["no claude agent notifies error and sends nothing"] = function()
	responses = { list = { stdout = list_json({ agent("pi", cwd, "w1:p1") }) } }
	run({ "hi" })
	eq(send_calls(), {})
	eq(notes[1].level, vim.log.levels.ERROR)
end

S["missing herdr binary notifies error"] = function()
	responses = { list = "throw" }
	run({ "hi" })
	eq(send_calls(), {})
	eq(notes[1].level, vim.log.levels.ERROR)
end

S["failing agent list notifies error and sends nothing"] = function()
	responses = { list = { code = 1, stderr = "server not running" } }
	run({ "hi" })
	eq(send_calls(), {})
	eq(notes[1].level, vim.log.levels.ERROR)
end

S["blocked same-cwd agent notifies error and sends nothing"] = function()
	responses = { list = { stdout = list_json({ agent("claude", cwd, "w1:p1", "A", "blocked") }) }, ["send-text"] = {} }
	run({ "hi" })
	eq(send_calls(), {})
	eq(notes[1].level, vim.log.levels.ERROR)
end

S["blocked picker choice notifies error and sends nothing"] = function()
	responses = {
		list = { stdout = list_json({ agent("claude", "/x", "w1:p1", "A", "blocked"), agent("claude", "/y", "w1:p2", "B") }) },
		["send-text"] = {},
	}
	choose = function(items) return items[1] end
	run({ "hi" })
	eq(send_calls(), {})
	eq(notes[1].level, vim.log.levels.ERROR)
end

S["failing send-text notifies error with herdr's message"] = function()
	responses = {
		list = { stdout = list_json({ agent("claude", cwd, "w1:p1") }) },
		["send-text"] = { code = 1, stderr = '{"error":{"code":"pane_not_found","message":"pane w1:p1 not found"},"id":"cli:pane:send-text"}' },
	}
	run({ "hi" })
	eq(notes[1].level, vim.log.levels.ERROR)
	eq(notes[1].msg:find("pane w1:p1 not found", 1, true) ~= nil, true)
end

T["init registers :HerdrPrompt and <leader>ap"] = function()
	hp.init()
	eq(vim.fn.exists(":HerdrPrompt"), 2)
	eq(vim.fn.maparg("<leader>ap", "n", false, true).desc ~= nil, true)
end

return T

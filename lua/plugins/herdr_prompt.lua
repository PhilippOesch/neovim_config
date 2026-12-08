-- Send the current buffer as a prompt to a Claude agent running in a Herdr pane.
local M = {}

--- All buffer lines joined with "\n"; nil when the buffer has no non-whitespace text.
function M.buffer_text(buf)
	local text = table.concat(vim.api.nvim_buf_get_lines(buf or 0, 0, -1, false), "\n")
	return text:match("%S") and text or nil
end

function M.agents(json)
	local agents = {}
	for _, a in ipairs(vim.json.decode(json).result.agents) do
		if a.agent == "claude" or a.agent == "pi" then
			table.insert(agents, a)
		end
	end
	return agents
end

--- Returns the target when exactly one agent has the same cwd, otherwise nil plus the picker choices.
function M.pick(agents, cwd)
	local same = vim.tbl_filter(function(a)
		return a.cwd == cwd
	end, agents)
	if #same == 1 then
		return same[1], nil
	end
	return nil, #same > 1 and same or agents
end

function M.label(agent)
	return agent.terminal_title_stripped .. " (" .. agent.cwd .. ")"
end

local function notify_error(msg)
	vim.notify("herdr_prompt: " .. msg, vim.log.levels.ERROR)
end

local function herdr_message(result)
	local out = vim.trim(result.stderr ~= "" and result.stderr or result.stdout)
	local ok, decoded = pcall(vim.json.decode, out)
	return ok and type(decoded) == "table" and decoded.error and decoded.error.message or out
end

local function herdr(args, on_done)
	local ok, err = pcall(vim.system, vim.list_extend({ "herdr" }, args), { text = true }, vim.schedule_wrap(on_done))
	if not ok then
		notify_error("cannot run herdr: " .. tostring(err))
	end
end

--- Bracketed paste keeps newlines from submitting; no Enter is sent.
local function insert(agent, text)
	if agent.agent_status == "blocked" then
		return notify_error(M.label(agent) .. " is blocked")
	end
	herdr({ "pane", "send-text", agent.pane_id, "\27[200~" .. text .. "\27[201~" }, function(result)
		if result.code ~= 0 then
			return notify_error("insert into " .. M.label(agent) .. " failed: " .. herdr_message(result))
		end
		vim.notify("herdr_prompt: inserted into " .. M.label(agent), vim.log.levels.INFO)
	end)
end

function M.send()
	local text = M.buffer_text(0)
	if not text then
		return notify_error("buffer is empty")
	end
	local cwd = vim.fn.getcwd()
	herdr({ "agent", "list" }, function(result)
		if result.code ~= 0 then
			return notify_error("herdr agent list failed: " .. herdr_message(result))
		end
		local ok, agents = pcall(M.agents, result.stdout)
		if not ok then
			return notify_error("cannot parse herdr agent list output")
		end
		if #agents == 0 then
			return notify_error("no Claude agent running in Herdr")
		end
		local target, choices = M.pick(agents, cwd)
		if target then
			return insert(target, text)
		end
		vim.ui.select(choices, { prompt = "Send buffer to Claude agent", format_item = M.label }, function(choice)
			if choice then
				insert(choice, text)
			end
		end)
	end)
end

function M.init()
	vim.api.nvim_create_user_command("HerdrPrompt", M.send, { desc = "Send buffer to Claude agent in Herdr" })
	vim.keymap.set("n", "<leader>ap", M.send, { desc = "Send buffer to Claude agent in Herdr" })
end

return M

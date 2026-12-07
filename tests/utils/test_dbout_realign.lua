local MiniTest = require("mini.test")
local T = MiniTest.new_set()
local realign = require("utils.dbout_realign").realign
local eq = MiniTest.expect.equality

local function fixture(name)
	return vim.fn.readfile("tests/fixtures/dbout/" .. name .. ".dbout")
end

-- result sets: header line, dash line, rows up to the next blank line
local function result_sets(lines)
	local sets = {}
	for i = 2, #lines do
		if lines[i]:match("^%-[%- ]*$") then
			local last = i
			while lines[last + 1] and lines[last + 1] ~= "" do
				last = last + 1
			end
			sets[#sets + 1] = { header = i - 1, sep = i, last = last }
		end
	end
	return sets
end

-- column positions (0-based character offset, width) from a dash line
local function columns(sep)
	local cols = {}
	for from, dashes in sep:gmatch("()(%-+)") do
		cols[#cols + 1] = { from = from - 1, width = #dashes }
	end
	return cols
end

local function cell(line, col)
	return vim.fn.strcharpart(line, col.from, col.width)
end

local function value(text)
	return text:match("^ *(.-) *$")
end

-- checks success criteria 1-3 for one result set
local function check_set(before, after, bset, aset)
	eq(aset.last - aset.header, bset.last - bset.header)
	local bcols, acols = columns(before[bset.sep]), columns(after[aset.sep])
	eq(#acols, #bcols)
	local width = vim.fn.strchars(after[aset.sep])
	for k, bcol in ipairs(bcols) do
		local acol = acols[k]
		local longest = 0
		for offset = 0, bset.last - bset.header do
			if offset ~= 1 then
				longest = math.max(longest, vim.fn.strchars(value(cell(before[bset.header + offset], bcol))))
			end
		end
		eq(acol.width, longest) -- 1: width = max(header, longest value)
		for offset = 0, aset.last - aset.header do
			if offset ~= 1 then
				local b, a = cell(before[bset.header + offset], bcol), cell(after[aset.header + offset], acol)
				eq(value(a), value(b)) -- 2: same value, only pad spaces removed
				if not b:match("^ ") then
					eq(a:match("^ ") == nil, true) -- 3: left-aligned stays left-aligned
				end
				if not b:match(" $") then
					eq(a:match(" $") == nil, true) -- 3: right-aligned stays right-aligned
				end
			end
		end
	end
	for i = aset.header, aset.last do
		local line = after[i]
		eq(vim.fn.strchars(line), width) -- 3: every line of the set has the same layout
		for k = 2, #acols do
			eq(vim.fn.strcharpart(line, acols[k].from - 1, 1), " ") -- 3: single-space gap
		end
	end
end

local function check_other_lines_unchanged(before, after)
	eq(#after, #before)
	local in_set = {}
	for _, set in ipairs(result_sets(before)) do
		for i = set.header, set.last do
			in_set[i] = true
		end
	end
	for i = 1, #before do
		if not in_set[i] then
			eq(after[i], before[i]) -- 5
		end
	end
end

local function pad(text, width)
	return text .. (" "):rep(width - vim.fn.strchars(text))
end

local function lpad(text, width)
	return (" "):rep(width - vim.fn.strchars(text)) .. text
end

T["padded fixture: columns shrink to max(header, longest value), values kept"] = function()
	local before = fixture("padded")
	local after = realign(fixture("padded"))
	eq(#result_sets(after), 1)
	check_set(before, after, result_sets(before)[1], result_sets(after)[1])
	check_other_lines_unchanged(before, after)
	eq(vim.fn.strchars(after[1]) < vim.fn.strchars(before[1]), true)
end

T["multi fixture: each result set is realigned"] = function()
	local before = fixture("multi")
	local after = realign(fixture("multi"))
	local bsets, asets = result_sets(before), result_sets(after)
	eq(#bsets, 2)
	eq(#asets, 2)
	for k = 1, 2 do
		check_set(before, after, bsets[k], asets[k])
	end
	check_other_lines_unchanged(before, after)
end

T["result sets are aligned on their own; numbers stay right-aligned"] = function()
	local before = {
		pad("name", 10) .. " " .. pad("n", 11),
		("-"):rep(10) .. " " .. ("-"):rep(11),
		pad("abc", 10) .. " " .. lpad("1", 11),
		"",
		"(1 row affected)",
		pad("name", 10) .. " " .. pad("n", 11),
		("-"):rep(10) .. " " .. ("-"):rep(11),
		pad("abcdefgh", 10) .. " " .. lpad("12345", 11),
		pad("NULL", 10) .. " " .. lpad("NULL", 11),
		"",
		"(2 rows affected)",
	}
	eq(realign(before), {
		"name n",
		"---- -",
		"abc  1",
		"",
		"(1 row affected)",
		"name     n    ",
		"-------- -----",
		"abcdefgh 12345",
		"NULL      NULL",
		"",
		"(2 rows affected)",
	})
end

T["values with spaces and non-ASCII characters keep their content"] = function()
	local before = {
		pad("txt", 20) .. " " .. pad("city", 10),
		("-"):rep(20) .. " " .. ("-"):rep(10),
		pad("a b  c", 20) .. " " .. pad("Zürich", 10),
		pad("  lead", 20) .. " " .. pad("Genève", 10),
		"",
		"(2 rows affected)",
	}
	eq(realign(before), {
		"txt    city  ",
		"------ ------",
		"a b  c Zürich",
		"  lead Genève",
		"",
		"(2 rows affected)",
	})
end

T["empty result shrinks to the header"] = function()
	local before = {
		pad("name", 255) .. " " .. pad("n", 11),
		("-"):rep(255) .. " " .. ("-"):rep(11),
		"",
		"(0 rows affected)",
	}
	eq(realign(before), { "name n", "---- -", "", "(0 rows affected)" })
end

T["non-table lines stay unchanged"] = function()
	local lines = { "Changed database context to 'x'.", "", "(3 rows affected)", "Msg 208, Level 16, State 1" }
	eq(realign(vim.deepcopy(lines)), lines)
end

T["linebreak fixture stays unchanged"] = function()
	eq(realign(fixture("linebreak")), fixture("linebreak"))
end

T["a result set with a line break stays unchanged, others are realigned"] = function()
	local lines = {
		pad("txt", 5) .. " " .. pad("n", 11),
		("-"):rep(5) .. " " .. ("-"):rep(11),
		"a",
		"b   " .. lpad("1", 11), -- value "a\nb" padded to 5 characters, line break included
		"",
		"(1 row affected)",
		pad("txt", 5) .. " " .. pad("n", 11),
		("-"):rep(5) .. " " .. ("-"):rep(11),
		pad("ab", 5) .. " " .. lpad("1", 11),
		"",
		"(1 row affected)",
	}
	local after = realign(vim.deepcopy(lines))
	eq(vim.list_slice(after, 1, 6), vim.list_slice(lines, 1, 6))
	eq(vim.list_slice(after, 7, 9), { "txt n", "--- -", "ab  1" })
end

local function run_hook(url)
	require("plugins.dadbod").init()
	local file = vim.fn.tempname() .. ".dbout"
	local raw = vim.fn.readfile("tests/fixtures/dbout/padded.dbout", "b")
	vim.fn.writefile(raw, file, "b")
	vim.cmd.edit(vim.fn.fnameescape(file))
	local buf = vim.api.nvim_get_current_buf()
	vim.b[buf].db = { db_url = url }
	vim.api.nvim_exec_autocmds("User", { pattern = file .. "/DBExecutePost" })
	local result = {
		raw = raw,
		file = vim.fn.readfile(file, "b"),
		buffer = vim.api.nvim_buf_get_lines(buf, 0, -1, false),
	}
	vim.api.nvim_buf_delete(buf, { force = true })
	vim.fn.delete(file)
	return result
end

T["hook realigns SQL Server output file and reloads the buffer"] = function()
	local result = run_hook("sqlserver://localhost:1433?database=x")
	eq(result.file, realign(vim.deepcopy(result.raw)))
	eq(result.buffer, vim.list_slice(result.file, 1, #result.file - 1))
end

T["hook leaves other databases unchanged"] = function()
	local result = run_hook("postgresql://localhost/x")
	eq(result.file, result.raw)
	eq(result.buffer, vim.list_slice(result.raw, 1, #result.raw - 1))
end

return T

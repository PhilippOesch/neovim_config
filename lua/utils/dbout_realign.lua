-- Shrinks the column padding of go-sqlcmd result output.
-- sqlcmd pads every column to its declared size and counts characters (Unicode code points).
local M = {}

local function char_count(line)
	local _, n = line:gsub("[^\128-\191]", "")
	return n
end

local function is_dash_line(line)
	return line:find("^%-[%- ]*$") ~= nil and not line:find("  ", 1, true) and line:sub(-1) ~= " "
end

-- columns as { from = first character (1-based), width = characters }
local function columns(dash_line)
	local cols = {}
	for from, dashes in dash_line:gmatch("()(%-+)") do
		cols[#cols + 1] = { from = from, width = #dashes }
	end
	return cols
end

local function cut_cells(line, cols)
	local starts -- byte start of each character, only needed for non-ASCII lines
	if line:find("[\128-\255]") then
		starts = {}
		for pos in line:gmatch("()[^\128-\191]") do
			starts[#starts + 1] = pos
		end
		starts[#starts + 1] = #line + 1
	end
	local cells = {}
	for i, col in ipairs(cols) do
		local first, after = col.from, col.from + col.width
		if starts then
			first, after = starts[first], starts[after] or #line + 1
		end
		cells[i] = line:sub(first, after - 1)
	end
	return cells
end

-- header, dash line and rows of one result set; nil when it is left as is
local function realign_set(set)
	local width = #set[2]
	for i, line in ipairs(set) do
		if i ~= 2 and char_count(line) ~= width then
			return nil -- a value with a line break splits its row into shorter lines
		end
	end
	local cols = columns(set[2])
	local cells = {}
	for i, line in ipairs(set) do
		cells[i] = cut_cells(line, cols)
	end
	for c, col in ipairs(cols) do
		local lead, trail = col.width, col.width
		for i = 3, #set do
			local cell = cells[i][c]
			if cell:find("[^ ]") then
				lead = math.min(lead, #cell:match("^ *"))
				trail = math.min(trail, #cell:match(" *$"))
			end
		end
		local header_len = col.width - #cells[1][c]:match(" *$")
		-- sqlcmd right-aligns numbers: they never end with a pad space
		local right = trail == 0 and lead > 0
		local new_width = math.max(1, header_len, col.width - (right and lead or trail))
		local cut = col.width - new_width
		cells[1][c] = cells[1][c]:sub(1, -cut - 1)
		cells[2][c] = ("-"):rep(new_width)
		for i = 3, #set do
			local cell = cells[i][c]
			cells[i][c] = right and cell:sub(cut + 1) or cell:sub(1, -cut - 1)
		end
	end
	local lines = {}
	for i, row in ipairs(cells) do
		lines[i] = table.concat(row, " ")
	end
	return lines
end

---@param lines string[] sqlcmd output
---@return string[]
function M.realign(lines)
	local out = {}
	local i = 1
	while i <= #lines do
		local dash_line = lines[i + 1]
		if dash_line and is_dash_line(dash_line) then
			local last = i + 1
			while lines[last + 1] and lines[last + 1] ~= "" do
				last = last + 1
			end
			local set = vim.list_slice(lines, i, last)
			vim.list_extend(out, realign_set(set) or set)
			i = last + 1
		else
			out[#out + 1] = lines[i]
			i = i + 1
		end
	end
	return out
end

return M

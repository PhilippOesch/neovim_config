-- Generate a deterministic benchmark vault for the obsidian.nvim cache backends.
--
-- Usage: nvim --headless -u NONE -c "luafile scripts/gen_bench_vault.lua"
-- Target: tests/fixtures/bench_vault/ (gitignored; regenerable at any time)
--
-- Deterministic: fixed random seed, no timestamps — regenerating yields a
-- byte-identical vault so cache file sizes and benchmark runs are comparable.

local SEED = 42
local NOTE_COUNT = 1000
local VAULT_PATH = vim.fs.joinpath(vim.fn.getcwd(), "tests", "fixtures", "bench_vault")

local topics = {
	"algorithms", "architecture", "biology", "cooking", "design", "economics",
	"history", "machine-learning", "music", "philosophy", "physics", "productivity",
}
local word_pool = {
	"system", "pattern", "context", "signal", "model", "practice", "theory",
	"boundary", "feedback", "tradeoff", "interface", "constraint", "emergence",
	"process", "structure", "question", "insight", "review", "draft", "summary",
}
local tag_pool = {
	"inbox", "idea", "permanent", "literature", "fleeting", "project", "moc",
	"reference", "meeting", "daily",
}

math.randomseed(SEED)

local function pick(pool)
	return pool[math.random(#pool)]
end

local function words(n)
	local parts = {}
	for i = 1, n do
		parts[i] = pick(word_pool) .. (i == n and "" or "")
	end
	return table.concat(parts, " ")
end

-- Remove any previous vault so regeneration is byte-identical.
vim.fn.delete(VAULT_PATH, "rf")

local link_targets = {}
for i = 1, NOTE_COUNT do
	local topic = topics[(i - 1) % #topics + 1]
	link_targets[i] = ("%s/%s-%04d"):format(topic, topic, i)
end

local note_paths = {}
for i = 1, NOTE_COUNT do
	local topic = topics[(i - 1) % #topics + 1]
	local rel = ("%s/%s-%04d.md"):format(topic, topic, i)
	note_paths[i] = rel

	local lines = {}
	lines[#lines + 1] = "---"
	lines[#lines + 1] = "id: " .. ("%08d-aaaa-bbbb-cccc-%012d"):format(i, i * 7919)
	lines[#lines + 1] = "title: " .. words(math.random(2, 4)):gsub("^%l", string.upper)
	local alias_count = math.random(0, 3)
	if alias_count > 0 then
		lines[#lines + 1] = "aliases:"
		for _ = 1, alias_count do
			lines[#lines + 1] = "  - " .. words(math.random(1, 3))
		end
	end
	lines[#lines + 1] = "tags:"
	for _ = 1, math.random(1, 4) do
		lines[#lines + 1] = "  - " .. pick(tag_pool)
	end
	lines[#lines + 1] = "created: 2026-" .. ("%02d"):format(math.random(1, 12)) .. "-" .. ("%02d"):format(math.random(1, 28))
	lines[#lines + 1] = "---"
	lines[#lines + 1] = ""
	lines[#lines + 1] = "# " .. words(math.random(2, 5))

	local heading_count = math.random(3, 10)
	for h = 1, heading_count do
		lines[#lines + 1] = ""
		lines[#lines + 1] = ("%s %s"):format(string.rep("#", math.random(2, 4)), words(math.random(2, 6)))
		lines[#lines + 1] = ""
		lines[#lines + 1] = words(math.random(8, 25)) .. "."
		local link_count = math.random(0, 3)
		for _ = 1, link_count do
			local target = link_targets[math.random(NOTE_COUNT)]
			lines[#lines + 1] = ""
			lines[#lines + 1] = "Related: [[" .. target .. "]]."
		end
		if math.random() < 0.3 then
			lines[#lines + 1] = ""
			lines[#lines + 1] = ("- [ ] %s"):format(words(math.random(3, 6)))
		end
	end

	local abs = vim.fs.joinpath(VAULT_PATH, rel)
	vim.fn.mkdir(vim.fs.dirname(abs), "p")
	vim.fn.writefile(lines, abs)
end

print(("Generated %d notes at %s"):format(NOTE_COUNT, VAULT_PATH))
vim.cmd("qa!")

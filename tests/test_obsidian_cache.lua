local MiniTest = require("mini.test")
local T = MiniTest.new_set()
local eq = MiniTest.expect.equality
local backend = require("obsidian_cache")

-- The plugin passes path = "<cache_root>/index.json" to every backend (hardcoded);
-- the backend ignores it and owns its file layout: "<cache_root>/shard-%02d.json".
local function tmp_store_root()
	return vim.fn.tempname() .. "-obsidian-cache-test"
end

local function shard_path(root, i)
	return ("%s/shard-%02d.json"):format(root, i)
end

local function write_bin(path, str)
	local f = assert(io.open(path, "wb"))
	f:write(str)
	f:close()
end

local function read_bin(path)
	local f = assert(io.open(path, "rb"))
	local s = f:read("*a")
	f:close()
	return s
end

-- Row shapes copied from a real obsidian.nvim index (kind/stat/links/headings/tasks).
local function note_row(i)
	return {
		kind = "note",
		stat = { mtime_sec = 1795985090 + (i or 0), mtime_nsec = 123456789, size = 2048 },
		aliases = { "Zettel", "First" },
		tags = { "inbox", "idea" },
		properties = { id = "abc-" .. tostring(i or 0), score = 5, done = false },
		links_out = {
			{ raw = "[[Zettel Two]]", target = "zettel-two.md", lnum = 3, col = 1 },
		},
		headings = {
			{ header = "Section A", anchor = "section-a", level = 2, line = 1 },
		},
		tasks = { { line = 20, text = "- [ ] buy milk", done = false } },
	}
end

---@param n integer
local function put_many(store, n)
	local keys = {}
	for i = 1, n do
		local key = ("/vault/test/dir%d/note-%d.md"):format(i % 7, i)
		store:put(key, note_row(i))
		keys[#keys + 1] = key
	end
	return keys
end

---@param opts_overrides table?
local function open_store(root, opts_overrides)
	local opts = vim.tbl_extend("force", { path = root .. "/index.json", root = root, vault = "/vault/test" }, opts_overrides or {})
	return backend.open(opts)
end

T["open creates the cache root directory"] = function()
	local root = tmp_store_root()
	open_store(root)
	eq(vim.fn.isdirectory(root), 1)
	vim.fn.delete(root, "rf")
end

T["put/get/all/delete work in memory before any flush"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	local row = note_row(1)
	store:put("/vault/test/note.md", row)
	eq(store:get("/vault/test/note.md"), row)
	eq(store:get("/vault/test/missing.md"), nil)
	eq(vim.tbl_count(store:all()), 1)
	store:delete("/vault/test/note.md")
	eq(store:get("/vault/test/note.md"), nil)
	vim.fn.delete(root, "rf")
end

T["rows across many shards survive put, flush, reopen byte-for-byte"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	local keys = put_many(store, 200)
	store:flush()

	local reopened = open_store(root)
	eq(vim.tbl_count(reopened:all()), 200)
	for _, key in ipairs(keys) do
		eq(reopened:get(key), note_row(tonumber(key:match("note%-(%d+)%.md"))))
	end
	vim.fn.delete(root, "rf")
end

T["the plugin-passed index.json path is ignored in favor of shard files"] = function()
	local root = tmp_store_root()
	vim.fn.mkdir(root, "p")
	write_bin(root .. "/index.json", "stale json data")
	local store = open_store(root)
	store:put("/vault/test/one.md", note_row(1))
	store:flush()
	eq(read_bin(root .. "/index.json"), "stale json data")
	local found = false
	for i = 0, backend.SHARD_COUNT - 1 do
		if vim.uv.fs_stat(shard_path(root, i)) then
			found = true
		end
	end
	eq(found, true)
	vim.fn.delete(root, "rf")
end

T["flush writes only dirty shards and is a no-op when clean"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	store:put("/vault/test/one.md", note_row(1))
	store:flush()

	-- exactly one shard file exists after a single put
	local written = {}
	for i = 0, backend.SHARD_COUNT - 1 do
		if vim.uv.fs_stat(shard_path(root, i)) then
			written[#written + 1] = i
		end
	end
	eq(#written, 1)

	local stat = vim.uv.fs_stat(shard_path(root, written[1]))
	vim.wait(10)
	store:flush()
	local stat_after = vim.uv.fs_stat(shard_path(root, written[1]))
	eq(stat_after.mtime.sec, stat.mtime.sec)
	eq(stat_after.mtime.nsec, stat.mtime.nsec)
	eq(stat_after.size, stat.size)
	vim.fn.delete(root, "rf")
end

T["deleted rows stay deleted after flush and reopen"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	store:put("/vault/test/one.md", note_row(1))
	store:put("/vault/test/two.md", note_row(2))
	store:delete("/vault/test/one.md")
	store:flush()

	local reopened = open_store(root)
	eq(reopened:get("/vault/test/one.md"), nil)
	eq(vim.tbl_count(reopened:all()), 1)
	vim.fn.delete(root, "rf")
end

T["a corrupt single shard is discarded without touching other shards"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	local keys = put_many(store, 200)
	store:flush()

	-- pick a shard file that actually has entries, corrupt it
	local victim, victim_keys = nil, {}
	for i = 0, backend.SHARD_COUNT - 1 do
		local p = shard_path(root, i)
		if vim.uv.fs_stat(p) then
			local shard = vim.json.decode(read_bin(p))
			if not victim and next(shard.entries) then
				victim = p
				for k, _ in pairs(shard.entries) do
					victim_keys[#victim_keys + 1] = k
				end
			end
		end
	end
	eq(victim ~= nil, true)
	write_bin(victim, "corrupted!")

	local reopened = open_store(root)
	local victim_set = {}
	for _, k in ipairs(victim_keys) do
		victim_set[k] = true
	end
	local lost, kept = 0, 0
	for _, key in ipairs(keys) do
		if victim_set[key] then
			if reopened:get(key) == nil then
				lost = lost + 1
			end
		elseif reopened:get(key) ~= nil then
			kept = kept + 1
		end
	end
	eq(lost, #victim_keys)
	eq(kept, #keys - #victim_keys)
	vim.fn.delete(root, "rf")
end

T["schema or indexer version mismatch in one shard discards only that shard"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	local keys = put_many(store, 200)
	store:flush()

	local victim, victim_keys = nil, {}
	for i = 0, backend.SHARD_COUNT - 1 do
		local p = shard_path(root, i)
		if vim.uv.fs_stat(p) then
			local shard = vim.json.decode(read_bin(p))
			if not victim and next(shard.entries) then
				victim = p
				for k, _ in pairs(shard.entries) do
					victim_keys[#victim_keys + 1] = k
				end
			end
		end
	end
	eq(victim ~= nil, true)
	local shard = vim.json.decode(read_bin(victim))
	shard.schema_version = shard.schema_version + 1
	write_bin(victim, vim.json.encode(shard))

	local reopened = open_store(root)
	local victim_set = {}
	for _, k in ipairs(victim_keys) do
		victim_set[k] = true
	end
	for _, key in ipairs(keys) do
		if victim_set[key] then
			eq(reopened:get(key), nil)
		else
			eq(reopened:get(key) ~= nil, true)
		end
	end
	vim.fn.delete(root, "rf")
end

T["vault mismatch discards only the mismatching shard"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	local keys = put_many(store, 200)
	store:flush()

	local victim, victim_keys = nil, {}
	for i = 0, backend.SHARD_COUNT - 1 do
		local p = shard_path(root, i)
		if vim.uv.fs_stat(p) then
			local shard = vim.json.decode(read_bin(p))
			if not victim and next(shard.entries) then
				victim = p
				for k, _ in pairs(shard.entries) do
					victim_keys[#victim_keys + 1] = k
				end
			end
		end
	end
	local shard = vim.json.decode(read_bin(victim))
	shard.vault = "/vault/other"
	write_bin(victim, vim.json.encode(shard))

	local reopened = open_store(root)
	local victim_set = {}
	for _, k in ipairs(victim_keys) do
		victim_set[k] = true
	end
	for _, key in ipairs(keys) do
		if victim_set[key] then
			eq(reopened:get(key), nil)
		else
			eq(reopened:get(key) ~= nil, true)
		end
	end
	vim.fn.delete(root, "rf")
end

T["close persists pending changes"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	store:put("/vault/test/one.md", note_row(1))
	store:close()
	eq(open_store(root):get("/vault/test/one.md"), note_row(1))
	vim.fn.delete(root, "rf")
end

T["empty rows survive a roundtrip"] = function()
	local root = tmp_store_root()
	local store = open_store(root)
	store:put("/vault/test/empty.md", {
		kind = "note",
		stat = { mtime_sec = 1, mtime_nsec = 0, size = 0 },
	})
	store:flush()
	local reopened = open_store(root)
	local row = reopened:get("/vault/test/empty.md")
	eq(row.kind, "note")
	eq(row.stat, { mtime_sec = 1, mtime_nsec = 0, size = 0 })
	eq(row.aliases, nil)
	vim.fn.delete(root, "rf")
end

return T

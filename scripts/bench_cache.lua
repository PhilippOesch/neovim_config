-- Benchmark a single obsidian.nvim cache backend inside a live Neovim session.
--
-- Launched by `make bench` once per backend, with:
--   OBSIDIAN_PATH=<bench vault>  OBSIDIAN_CACHE_BACKEND=<json|sharded|memory>
--
-- Prints one RESULT line (milliseconds unless noted) for the make target to
-- assemble into the comparison table. Timing source: vim.uv.hrtime().
--
-- Measurements:
--   cold_ready_ms  full re-setup: open empty store + scan all notes + explicit
--                  flush (persisted cache deleted first, so every backend is cold)
--   reopen_ms      backend.open() on the existing persisted cache (decode cost)
--   flush_ms       flush() after changing a single row (whole file for json,
--                  one shard for sharded)
--   all_us         notes.all(), average over 10 runs (completion workload)
--   headings_us    notes.find_headings(), average over 10 runs (completion workload)
--   size_kb        total size of persisted cache files (n/a for memory backend)

local backend_name = vim.env.OBSIDIAN_CACHE_BACKEND or "sharded"
local vault = vim.fs.normalize(vim.env.OBSIDIAN_PATH)
local cache_root = vim.fs.joinpath(
	vim.fn.stdpath("cache"),
	"obsidian.nvim",
	vim.fn.sha256(vault):sub(1, 16)
)

local function ms(ns)
	return ns / 1e6
end

local function us(ns)
	return ns / 1e3
end

local function backend_open(opts)
	if backend_name == "json" then
		return require("obsidian.cache.json_backend").open(opts)
	elseif backend_name == "sharded" then
		return require("obsidian_cache").open(opts)
	end
	return nil
end

local function delete_persisted_cache()
	-- remove every cache file (index.json, leftover shards from other runs)
	-- so each backend's cold measurement starts truly empty
	vim.fn.delete(cache_root, "rf")
end

local function reopen_cost()
	if backend_name == "memory" then
		return -1, -1, true -- nothing persisted to measure
	end
	local opts = { path = cache_root .. "/index.json", root = cache_root, vault = vault }
	local t0 = vim.uv.hrtime()
	local store = backend_open(opts)
	local t1 = vim.uv.hrtime()
	local row = nil
	for k, r in pairs(store:all()) do
		if r.kind == "note" then
			row = vim.deepcopy(r)
			row.stat.mtime_sec = row.stat.mtime_sec + 1
			store:put(k, row)
			break
		end
	end
	local t2 = vim.uv.hrtime()
	store:flush()
	local t3 = vim.uv.hrtime()
	return ms(t1 - t0), ms(t3 - t2), row ~= nil
end

local function query_costs()
	local cache = require("obsidian.cache")
	local t0 = vim.uv.hrtime()
	for _ = 1, 10 do
		local _ = cache.notes.all()
	end
	local t1 = vim.uv.hrtime()
	for _ = 1, 10 do
		local _ = cache.notes.find_headings("pattern")
	end
	local t2 = vim.uv.hrtime()
	return us((t1 - t0) / 10), us((t2 - t1) / 10)
end

local function size_kb()
	if backend_name == "json" then
		local stat = vim.uv.fs_stat(cache_root .. "/index.json")
		return stat and stat.size / 1024 or -1
	elseif backend_name == "sharded" then
		local total = 0
		local names = vim.fn.readdir(cache_root)
		for _, name in ipairs(names) do
			local stat = vim.uv.fs_stat(cache_root .. "/" .. name)
			if stat and stat.type == "file" then
				total = total + stat.size
			end
		end
		return total > 0 and total / 1024 or -1
	end
	return -1
end

local function report(cold_ready, reopen, flush_ms, all_avg, headings_avg, size)
	local parts = {
		("RESULT backend=%s"):format(backend_name),
		("cold_ready_ms=%.1f"):format(cold_ready),
	}
	if reopen >= 0 then
		parts[#parts + 1] = ("reopen_ms=%.1f"):format(reopen)
		parts[#parts + 1] = ("flush_ms=%.2f"):format(flush_ms)
		parts[#parts + 1] = ("size_kb=%.0f"):format(size)
	else
		parts[#parts + 1] = "reopen_ms=n/a"
		parts[#parts + 1] = "flush_ms=n/a"
		parts[#parts + 1] = "size_kb=n/a"
	end
	parts[#parts + 1] = ("all_us=%.0f"):format(all_avg)
	parts[#parts + 1] = ("headings_us=%.0f"):format(headings_avg)
	print(table.concat(parts, " "))
end

local function wait_ready(fn)
	local cache = require("obsidian.cache")
	if cache.is_ready() then
		fn()
	else
		vim.defer_fn(function()
			wait_ready(fn)
		end, 100)
	end
end

wait_ready(function()
	-- Warmup complete: plugin loaded and initial setup finished.
	-- Now the actual cold measurement: fresh setup with persisted cache removed.
	delete_persisted_cache()
	local cache = require("obsidian.cache")
	local t0 = vim.uv.hrtime()
	cache.setup({ enabled = true, backend = backend_name })
	wait_ready(function()
		cache.notes.flush()
		local t1 = vim.uv.hrtime()
		local cold_ready = ms(t1 - t0)

		local reopen, flush_ms, has_row = reopen_cost()
		local all_avg, headings_avg = query_costs()

		if not has_row then
			print(("ERROR backend=%s no note row found to change"):format(backend_name))
			vim.cmd("qa!")
			return
		end
		report(cold_ready, reopen, flush_ms, all_avg, headings_avg, size_kb())
		vim.defer_fn(function()
			vim.cmd("qa!")
		end, 100)
	end)
end)

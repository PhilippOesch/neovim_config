-- Sharded persistent cache backend for obsidian.nvim.
--
-- Implements the `obsidian.cache.Backend` contract (see the plugin's
-- lua/obsidian/cache/init.lua): `open(opts) -> Store`, where a Store provides
-- `get/all/put/delete` plus optional `flush/close`. Registered from
-- lua/plugins/obsidian_nvim.lua as cache.backend = "sharded".
--
-- Layout: 64 shard files under the cache root; the shard for a row is picked
-- by a stable multiplicative hash (h = 31*h + byte, mod 2^32) of the absolute
-- path key. A changed note marks exactly one shard dirty, and flush rewrites
-- only dirty shards — so a single note save rewrites ~1/64 of the index
-- instead of the whole monolithic file the builtin "json" backend rewrites.
-- The codec is vim.json: measured fastest of the builtin options.
--
-- Each shard file is self-describing ({schema_version, indexer_version,
-- vault, entries}); a corrupt or version-mismatched shard is discarded
-- individually — the plugin's vault scan rebuilds just that shard's rows.
--
-- NOTE: the plugin passes opts.path = "<cache_root>/index.json" to every
-- backend (hardcoded in cache/init.lua setup). This backend ignores that
-- and owns its file layout instead: "<cache_root>/shard-<nn>.json".

local M = {}
M.__index = M

M.SCHEMA_VERSION = 2
M.INDEXER_VERSION = 6
M.SHARD_COUNT = 64

local HASH_LIMIT = 2 ^ 32

---@param key string  absolute path
---@return integer  shard index, 1-based
local function shard_index(key)
	local h = 7
	for i = 1, #key do
		h = (h * 31 + string.byte(key, i)) % HASH_LIMIT
	end
	return h % M.SHARD_COUNT + 1
end

---@param root string
---@param idx integer  1-based shard index
---@return string
local function shard_path(root, idx)
	return ("%s/shard-%02d.json"):format(root, idx - 1)
end

---@param path string
---@return string?
local function read_file(path)
	local f = io.open(path, "rb")
	if not f then
		return nil
	end
	local s = f:read("*a")
	f:close()
	return s
end

---@param path string
---@param contents string
local function atomic_write(path, contents)
	local tmp = path .. ".tmp"
	local f, err = io.open(tmp, "wb")
	if not f then
		error("cannot open " .. tmp .. ": " .. tostring(err))
	end
	f:write(contents)
	f:close()
	local ok, rename_err = vim.uv.fs_rename(tmp, path)
	if not ok then
		error("rename failed: " .. tostring(rename_err))
	end
end

---Decode one shard file, validating schema/indexer/vault. Returns nil when the
---file is missing, corrupt, or written for a different vault or indexer version.
---@param path string
---@param vault string
---@return table?
local function load_shard(path, vault)
	local raw = read_file(path)
	if not raw or #raw == 0 then
		return nil
	end
	local ok, decoded = pcall(vim.json.decode, raw)
	if
		ok
		and type(decoded) == "table"
		and decoded.schema_version == M.SCHEMA_VERSION
		and decoded.indexer_version == M.INDEXER_VERSION
		and decoded.vault == vault
		and type(decoded.entries) == "table"
	then
		return decoded.entries
	end
	return nil
end

---@param opts { path: string, root: string, vault: string }
function M.open(opts)
	vim.fn.mkdir(opts.root, "p")
	local self = setmetatable({}, M)
	self.root = opts.root
	self.vault = opts.vault
	self.entries = {}

	for idx = 1, M.SHARD_COUNT do
		self[idx] = { entries = {}, dirty = false }
		local loaded = load_shard(shard_path(opts.root, idx), opts.vault)
		if loaded then
			for key, row in pairs(loaded) do
				self.entries[key] = row
				self[idx].entries[key] = row
			end
		end
	end

	return self
end

---@param key string  absolute path
function M:get(key)
	return self.entries[key]
end

---@return table<string, table>
function M:all()
	return self.entries
end

---@param key string
---@param row table
function M:put(key, row)
	local idx = shard_index(key)
	self.entries[key] = row
	self[idx].entries[key] = row
	self[idx].dirty = true
end

---@param key string
function M:delete(key)
	if self.entries[key] == nil then
		return
	end
	local idx = shard_index(key)
	self.entries[key] = nil
	self[idx].entries[key] = nil
	self[idx].dirty = true
end

function M:flush()
	for idx = 1, M.SHARD_COUNT do
		local shard = self[idx]
		if shard.dirty then
			atomic_write(shard_path(self.root, idx), vim.json.encode({
				schema_version = M.SCHEMA_VERSION,
				indexer_version = M.INDEXER_VERSION,
				vault = self.vault,
				generated_at = os.time(),
				entries = shard.entries,
			}))
			shard.dirty = false
		end
	end
end

function M:close()
	self:flush()
end

return M

LUA_FILES := $(shell find lua tests scripts ftplugin snippets -name '*.lua' 2>/dev/null) init.lua

.PHONY: test test_file check bench_vault bench

deps/mini.nvim:
	@mkdir -p deps
	git clone --filter=blob:none https://github.com/nvim-mini/mini.nvim $@

test: deps/mini.nvim
	nvim --headless --noplugin -u scripts/minimal_init.lua -c "lua MiniTest.run()"

test_file: deps/mini.nvim
	nvim --headless --noplugin -u scripts/minimal_init.lua -c "lua MiniTest.run_file('$(FILE)')"

check:
	@for f in $(LUA_FILES); do \
		nvim --headless -u NONE -c "lua assert(loadfile('$$f'))" -c 'q' || exit 1; \
	done
	@echo "All Lua files parsed successfully"

bench_vault:
	nvim --headless -u NONE -c "luafile scripts/gen_bench_vault.lua"

bench: bench_vault
	@echo "backend  cold_ready_ms  reopen_ms  flush_ms  all_us  headings_us  size_kb"
	@for b in json sharded memory; do \
		OBSIDIAN_CACHE_BACKEND=$$b OBSIDIAN_PATH="$(CURDIR)/tests/fixtures/bench_vault" \
			nvim --headless -c "luafile scripts/bench_cache.lua" 2>/dev/null \
			| grep -E '^RESULT|^ERROR' || exit 1; \
	done

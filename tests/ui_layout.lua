-- The layout matrix of the UI smoke test, from the repo root: lua5.1 tests/ui_layout.lua [locale ...]
-- One fresh process per locale, side by side: the generated-data layout sweep (scripts/real_smoke.lua --layout-only),
-- and for each translated locale the Capital check (tests/ui_smoke.lua --capital), which ui_smoke runs in enUS. Each
-- prints its layout line; a failing one prints its findings (each once, with its text).
-- With no locale given: enUS and every locale the toc loads (FAL_LOCALE, see playground/wow/shims.lua) under Lua 5.1,
-- enUS alone under LuaJIT (the layout does not depend on the interpreter; the client runs Lua 5.1). CI runs one job
-- per locale (.github/workflows/ci.yml).
local say = print
local function __read(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local failures = {}
local function check(cond, msg) if not cond then failures[#failures + 1] = msg; say("FAIL: " .. msg) end end

do
  local lua = assert(arg and arg[-1], "can't find the Lua interpreter for the layout sweep")
  local function q(s) return "'" .. s:gsub("'", "'\\''") .. "'" end
  local locales = { ... }
  if #locales == 0 then
    locales[1] = "enUS"
    if not jit then
      for code in __read("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc"):gmatch("Source[/\\]Locales[/\\](%w+)%.lua") do
        locales[#locales + 1] = code
      end
    end
  end
  local base, jobs = os.tmpname(), {}
  for _, code in ipairs(locales) do
    local out = base .. "." .. code
    jobs[#jobs + 1] = "(FAL_LOCALE=" .. code .. " " .. q(lua) .. " scripts/real_smoke.lua --layout-only --list-layout > "
      .. q(out) .. " 2>&1; echo $? > " .. q(out .. ".rc") .. ") &"
    if code ~= "enUS" then
      jobs[#jobs + 1] = "(FAL_LOCALE=" .. code .. " " .. q(lua) .. " tests/ui_smoke.lua --capital > " .. q(out .. ".capital")
        .. " 2>&1; echo $? > " .. q(out .. ".capital.rc") .. ") &"
    end
  end
  os.execute(table.concat(jobs, " ") .. " wait")
  for _, code in ipairs(locales) do
    local out = base .. "." .. code
    local log, rc = __read(out) or "", tonumber(__read(out .. ".rc") or "")
    say(code .. ": " .. (log:match("layout: [^\n]*") or "no layout line"))
    if rc ~= 0 then
      local skipped = 0
      for line in log:gmatch("[^\n]+") do
        if line:find("new layout finding", 1, true) then skipped = skipped + 1 else say("  " .. line) end
      end
      if skipped > 0 then say(("  (%d per-cell 'new layout finding' lines left out)"):format(skipped)) end
    end
    check(rc == 0, code .. ": generated layout sweep failed")
    os.remove(out); os.remove(out .. ".rc")
    if code ~= "enUS" then
      local clog, crc = __read(out .. ".capital") or "", tonumber(__read(out .. ".capital.rc") or "")
      if crc ~= 0 then say(code .. " Capital:\n" .. clog) end
      check(crc == 0, code .. ": the Capital check failed")
      os.remove(out .. ".capital"); os.remove(out .. ".capital.rc")
    end
  end
  os.remove(base)
end

if #failures > 0 then
  say(string.format("\n%d failure(s)", #failures))
  os.exit(1)
end
say("ui_layout: OK")

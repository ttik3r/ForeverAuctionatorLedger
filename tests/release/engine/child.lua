-- One unit of the release test in its own Lua process (a fresh client, as after a login):
--   lua5.1 tests/release/engine/child.lua <kind> <name> [key=value ...]
-- kinds: list, journey, sweep, tour, monkey, replay, soak (tests/release/suites/<kind>.lua). Writes its results to
-- stdout, one record per line, tab separated, for tests/release/run.lua:
--   FIND kind severity where message detail   a problem (engine/checks.lua names the kinds)
--   TRACE line                                 what the simulated player did
--   TIME ms where                              a slow step
--   STAT key value                             counters (steps, frames, memory)
--   ACT descriptor                             a monkey action, replayable
--   ITEM kind name extra                       list output
--   SKIP reason / END
-- Options: seed=, data=generated|empty|real, db=<file> (boot on a saved AHLEDGER_DB), savedb=<file> (save it at
-- the end, after PLAYER_LOGOUT), pro=0|1, mode=standalone|ah, skin=, size=WxH, text=normal|largest, phase=N,
-- combat=0|1 (log in during a fight: the lockdown is on while the add-on loads; P.combat(false) ends it), alts=N (the
-- account holds N characters, playground/data/world.lua; FAL_ALTS does the same for every unit).
-- FAL_LOCALE picks the client locale. A journey's boot table can also set clock: the computer's date at the login, an
-- os.time table ({ year =, month =, day =, hour =, min =, sec = }), or a list of them, one per phase.
io.stdout:setvbuf("line")
local out = io.stdout
local function esc(s) return (tostring(s or ""):gsub("\\", "\\\\"):gsub("\t", "\\t"):gsub("\r?\n", "\\n")) end
local function record(...)
  local t = { ... }
  for i = 1, select("#", ...) do t[i] = esc(t[i]) end
  out:write(table.concat(t, "\t"), "\n")
end

__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local kind, name = arg[1], arg[2]
local opts, badArgs = {}, {}
for i = 3, #arg do
  local k, v = arg[i]:match("^([%w_]+)=(.*)$")
  if k then opts[k] = v else badArgs[#badArgs + 1] = arg[i] end
end

local Guard = dofile("tests/release/engine/guard.lua")
local Serialize = dofile("tests/release/engine/serialize.lua")
local Driver = dofile("tests/release/engine/driver.lua")
local World = __read("tests/release/engine/world.lua") and dofile("tests/release/engine/world.lua") or nil

local C = { kind = kind, name = name, opts = opts, record = record, Guard = Guard, Serialize = Serialize, World = World }
local unitId = kind .. ":" .. tostring(name or "")
C.unit = unitId

local failCount = 0
-- Problems a journey causes on purpose (an injected failure it then checks the add-on recovers from): P.allow(kind,
-- pattern) turns the matching findings into notes. Each allowance must match at least once, or the journey's setup
-- no longer does what it says.
C.allowed = {}
function C.emit(k, severity, where, msg, detail)
  for _, a in ipairs(C.allowed) do
    if a.kind == k and tostring(msg):find(a.pattern) then
      a.hits = a.hits + 1
      record("FIND", k, "note", where, "(allowed by the journey) " .. tostring(msg), "")
      return
    end
  end
  if severity == "fail" then failCount = failCount + 1 end
  record("FIND", k, severity, where, msg, detail and detail:sub(1, 1500) or "")
end
function C.allow(kind, pattern) C.allowed[#C.allowed + 1] = { kind = kind, pattern = pattern, hits = 0 } end
function C.trace(line) record("TRACE", line) end

-- Boots the mock client with the add-on. spec: the options above (a journey's boot table merged with the command line).
local function oneOf(name, v, allowed)
  if v == nil or v == "" then return end
  for _, a in ipairs(allowed) do if v == a then return end end
  error("option " .. name .. "=" .. tostring(v) .. " is not one of " .. table.concat(allowed, ", "), 0)
end
function C.boot(spec)
  spec = spec or {}
  oneOf("data", spec.data, { "generated", "empty", "real" })
  oneOf("mode", spec.mode, { "standalone", "ah" })
  if spec.seed ~= nil and spec.seed ~= "" and not tonumber(spec.seed) then error("option seed=" .. tostring(spec.seed) .. " is not a number", 0) end
  if spec.size ~= nil and spec.size ~= "" and not tostring(spec.size):match("^%d+x%d+$") then
    error("option size=" .. tostring(spec.size) .. " is not WxH", 0)
  end
  if spec.pro ~= nil and spec.pro ~= "" and spec.pro ~= true and spec.pro ~= false then oneOf("pro", spec.pro, { "0", "1", "true", "false" }) end
  if spec.alts ~= nil and spec.alts ~= "" and not tonumber(spec.alts) then error("option alts=" .. tostring(spec.alts) .. " is not a number", 0) end
  if tonumber(spec.phase) and tonumber(spec.phase) > 1 and not (spec.db and spec.db ~= "") then
    error("phase " .. spec.phase .. " needs db=<the saved data of the phase before>", 0)
  end
  dofile("playground/wow/load.lua")
  local PG = PG
  C.PG = PG
  if tonumber(spec.alts) then PG.alts = tonumber(spec.alts) end
  local clock = spec.clock
  if type(clock) == "table" and type(clock[1]) == "table" then clock = clock[tonumber(spec.phase) or 1] end
  if clock ~= nil then
    if type(clock) ~= "table" or not (clock.year and clock.month and clock.day) then
      error("option clock needs { year =, month =, day = } (or one per phase)", 0)
    end
    PG.BASE = os.time(clock) -- time() and date() count on from it
  end
  -- A violation while booting is a finding too (C.P does not exist yet).
  Guard.onViolation = function(msg) C.emit("protected", "fail", C.P and C.P.where(Guard.action) or (unitId .. " > boot"), msg) end
  if World and World.preload then World.preload(PG) end
  Guard.preload() -- after the world: it defines some of the protected functions itself
  -- Wrap the protected functions just before the add-on's files run (the data setup and the client files, which
  -- replace some of them, have run by then), so references the add-on keeps at load time are the recorded ones.
  local loadAddon = PG.loadAddon
  PG.loadAddon = function(addon, ...)
    if addon == PG.addonName then Guard.install() end
    return loadAddon(addon, ...)
  end
  local generate = PG.data.generate
  PG.data.generate = function(seed)
    generate(seed)
    if spec.data == "empty" then AHLEDGER_DB = nil; PG.data.afterLogin = nil end
    if spec.db and spec.db ~= "" then
      local db, err = Serialize.read(spec.db)
      if type(db) ~= "table" then error("cannot load the saved data " .. spec.db .. ": " .. tostring(err or ("it holds " .. type(db))), 0) end
      AHLEDGER_DB = db
      PG.data.afterLogin = nil -- the save already has what the first login added
    end
  end
  local real = spec.data == "real"
  if real then
    local dir = os.getenv("FAL_SAVES") or "playground/data/real"
    PG.realDir = dir:gsub("/*$", "") .. "/"
    if not PG.real.available(PG.realDir) then record("SKIP", "no saves in " .. dir); record("END"); os.exit(0) end
  end
  local t0 = os.clock()
  PG.inCombat = spec.combat == true or spec.combat == "1"
  PG.boot({ seed = tonumber(spec.seed) or 1, real = real, mode = spec.mode == "ah" and "ah" or "standalone", skin = spec.skin })
  record("STAT", "boot_ms", string.format("%.0f", (os.clock() - t0) * 1000))
  if real and PG.realError then C.emit("engine", "fail", unitId .. " > boot", "real saves did not load: " .. tostring(PG.realError)) end
  local A = FAL
  C.A = A
  local P = Driver.new({ PG = PG, A = A, Guard = Guard, emit = C.emit, trace = C.trace, unit = unitId, allow = C.allow })
  C.P = P
  if World and World.install then World.install(P) end
  P.step("boot")
  P.checks:step(P.where(), P.window())
  if spec.pro ~= nil and spec.pro ~= "" then
    local pro = spec.pro == true or spec.pro == "1" or spec.pro == "true"
    if A.Mode.Pro() ~= pro then A.Mode.Set(pro); P.settle() end
  end
  if spec.skin and spec.skin ~= "" then P.skin(spec.skin) end
  if spec.size and spec.size ~= "" then
    local w, h = tostring(spec.size):match("^(%d+)x(%d+)$")
    if w then P.size(tonumber(w), tonumber(h)) end
  end
  if spec.text and spec.text ~= "" then
    local key, best
    for _, t in ipairs(A.Settings.TEXT_SIZES) do
      if spec.text == "largest" then
        if not best or t.offset > best then key, best = t.key, t.offset end
      elseif (spec.text == "normal" and t.offset == 0) or t.key == spec.text then
        key = t.key
      end
    end
    if not key then error("option text=" .. tostring(spec.text) .. " names no text size", 0) end
    P.textSize(key)
  end
  P.step("start")
  return P
end

-- The end of a unit: saved-data checks, logout and save when asked, counters, slow steps.
function C.finish(P)
  if not P then record("END"); return end
  P.finish()
  for _, a in ipairs(C.allowed) do
    if a.hits == 0 then
      C.emit("expectation", "fail", unitId .. " > end", "P.allow(" .. a.kind .. ", " .. a.pattern ..
        ") matched nothing: the problem the journey causes on purpose did not happen")
    end
  end
  if opts.savedb and opts.savedb ~= "" then
    P.game("log out", function() C.PG.fireEvent("PLAYER_LOGOUT") end)
    Serialize.write(opts.savedb, AHLEDGER_DB)
  end
  record("STAT", "steps", P.steps)
  record("STAT", "frames", C.PG.seq)
  collectgarbage("collect")
  record("STAT", "memory_kb", string.format("%.0f", collectgarbage("count")))
  record("STAT", "protected_calls", #Guard.calls)
  local total = 0
  table.sort(P.timings, function(a, b) return a[1] > b[1] end)
  for i, t in ipairs(P.timings) do
    total = total + t[1]
    if i <= 10 and t[1] >= 50 then record("TIME", string.format("%.0f", t[1]), t[2]) end
  end
  record("STAT", "step_ms", string.format("%.0f", total))
  record("END")
end

if #badArgs > 0 then
  record("FIND", "engine", "fail", unitId, "arguments that are not key=value: " .. table.concat(badArgs, " "), "")
  record("END")
  os.exit(2)
end
local suite = kind and kind:match("^%w+$") and __read("tests/release/suites/" .. kind .. ".lua")
  and dofile("tests/release/suites/" .. kind .. ".lua")
if not suite then
  record("FIND", "engine", "fail", unitId, "unknown unit kind " .. tostring(kind), "")
  record("END")
  os.exit(2)
end
local ok, err = xpcall(function() suite(C) end, debug.traceback)
if not ok then
  C.emit("engine", "fail", unitId, "the unit stopped: " .. tostring(err):match("^[^\n]*"), err)
  record("END")
end
os.exit(0)

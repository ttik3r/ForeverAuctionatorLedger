-- FALProbe (FAL-282): topic dumps are kept apart from the event ring, and profession casts stay out of the
-- log until /ahlprobe casts on. Loads FALProbe.lua with stubs. Run from the repo root.
local failed, total = 0, 0
local function check(ok, msg) total = total + 1; if not ok then failed = failed + 1; print("FAIL " .. msg) end end

local handlers = {}
local function frame()
  local fr = {}
  return setmetatable(fr, { __index = function(_, k)
    if k == "SetScript" then return function(self, what, fn) handlers[#handlers + 1] = { what = what, fn = fn } end end
    return function() return true end
  end })
end
local env = setmetatable({
  CreateFrame = frame, time = os.time, date = os.date, GetTime = os.clock, print = function() end,
  pairs = pairs, ipairs = ipairs, pcall = pcall, select = select, type = type, tostring = tostring,
  tonumber = tonumber, next = next, table = table, string = string, math = math, os = os, setmetatable = setmetatable,
  SlashCmdList = {}, C_Timer = { After = function() end },
  C_Spell = {}, GetSpellInfo = function() return "Spell" end,
}, { __index = function() return nil end })
env._G = env
env.FAL_PROBE = {}

-- FAL-595: the game rules and the client's name answers at login, under test control
local rules = { PvPRuleset = false, RPRuleset = false, HardcoreRuleset = false }
local RULE_IDS = { "PvPRuleset", "RPRuleset", "HardcoreRuleset" }
env.Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } }
env.C_GameRules = { IsGameRuleActive = function(id) return rules[RULE_IDS[id]] end }
local realmName, unitName = "Duskmane", "Corin"
env.GetRealmName = function() return realmName end
env.UnitName = function() return unitName end
local clock, timers = 0, {}
env.GetTime = function() return clock end
env.C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function runTimers()
  local due = timers
  timers = {}
  for _, fn in ipairs(due) do fn() end
end

local chunk = assert(loadfile("FALProbe/FALProbe.lua"))
setfenv(chunk, env)
chunk("FALProbe", {})

local main -- the event frame's OnEvent
for _, h in ipairs(handlers) do
  if h.what == "OnEvent" then main = h.fn end -- the main frame sets its handler last
end

local function fire(e, ...)
  for _, h in ipairs(handlers) do
    if h.what == "OnEvent" then h.fn(nil, e, ...) end
  end
end

-- ## FAL-595: the login rules watch. The rules read all false (Normal) at load, PvP a moment later: both reads are kept
-- until the save is loaded, then logged in order; no name the client answers is saved.
do
  local p = env.FAL_PROBE
  local function rulesEntries()
    local out = {}
    for _, d in ipairs(p.day or {}) do if d.cat == "rules" then out[#out + 1] = d end end
    return out
  end
  check(#rulesEntries() == 0, "rules: nothing is logged before the save is loaded")
  clock = 1
  rules.PvPRuleset = true
  runTimers()
  check(#timers == 1, "rules: the watch keeps reading before PLAYER_ENTERING_WORLD")
  realmName, unitName = "PvP", "Corin Duskmane"
  fire("ADDON_LOADED", "FALProbe")
  fire("PLAYER_LOGIN")
  local l = rulesEntries()
  check(#l == 4, "rules: the load read, the PvP change and ADDON_LOADED wait for the login, then PLAYER_LOGIN (" .. #l .. ")")
  local a, b = l[1] and l[1].data or {}, l[2] and l[2].data or {}
  check(a.at == "load" and a.ruleset == "Normal" and a.pvp == false, "rules: the load read is Normal")
  check(a.realm == "other" and a.name == "first", "rules: the surname as realm and the first name are saved by shape")
  check(b.at == "change" and b.ruleset == "PvP" and b.pvp == true and b.readGt == 1, "rules: the change to PvP, read at 1 s")
  check(l[#l].data.at == "PLAYER_LOGIN" and l[#l].data.realm == "PvP" and l[#l].data.name == "full",
    "rules: PLAYER_LOGIN reads the ruleset realm and the full name")
  env.AHLEDGER_DB = { lastChar = "Corin Duskmane-PvP", gold = { ["Corin Duskmane-Normal"] = {}, ["Corin Duskmane-PvP"] = {},
    ["Anna Smith-PvP"] = {}, ["Anna-Smith"] = {} } }
  clock = 2
  fire("PLAYER_ENTERING_WORLD", true, false)
  local n = #rulesEntries()
  check(rulesEntries()[n].data.at == "PLAYER_ENTERING_WORLD", "rules: each PLAYER_ENTERING_WORLD is logged")
  clock = 10
  runTimers()
  check(#rulesEntries() == n, "rules: an unchanged read is not logged")
  clock = 23
  runTimers()
  local last = rulesEntries()[#rulesEntries()]
  check(last.kind == "rules_end" and last.data.splitNames == 1 and last.data.ledgerRealm == "PvP",
    "rules: the watch ends 20 s after PLAYER_ENTERING_WORLD with one name on two rulesets")
  check(#timers == 0, "rules: no reads after the watch")
  local text = {}
  for _, d in ipairs(rulesEntries()) do for k, v in pairs(d.data) do text[#text + 1] = k .. "=" .. tostring(v) end end
  text = table.concat(text, " ")
  check(not text:find("Corin") and not text:find("Duskmane") and not text:find("Anna"), "rules: no names saved")
end
check(main ~= nil, "the probe registers an OnEvent handler")

local p = env.FAL_PROBE
local slash = env.SlashCmdList.AHLPROBE
check(slash ~= nil, "the probe registers /ahlprobe")

-- a topic dump, then 3000 later events
slash("zone")
check(p.dumps and p.dumps.zone and #p.dumps.zone.lines > 0, "/ahlprobe zone saves a dump in FAL_PROBE.dumps.zone")
for i = 1, 3000 do main(nil, "TIME_PLAYED_MSG", i, i) end
check(#p.log == 2000, "the event ring stays at its cap (" .. #p.log .. ")")
check(p.dumps.zone and #p.dumps.zone.lines > 0, "the zone dump survives 3000 later events")
check(p.dumps.zone.lines[1].kind == "zone", "the dump holds the topic's own lines")

-- profession casts stay out of the ring unless asked
local before = #p.log
main(nil, "UNIT_SPELLCAST_SENT", "player", "t", "g", 12345)
main(nil, "UNIT_SPELLCAST_SUCCEEDED", "player", "g", 12345)
check(#p.log == before and not p.casts, "casts are not logged by default")

-- /ahlprobe dump lists both
local out = {}
env.print = function(...) local t = {} for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end out[#out + 1] = table.concat(t, " ") end
slash("dump")
local text = table.concat(out, "\n")
check(text:find("dump zone", 1, true) ~= nil, "/ahlprobe dump lists the zone dump")
check(text:find("TIME_PLAYED_MSG", 1, true) ~= nil, "/ahlprobe dump lists the event ring")

-- a rerun replaces the dump; clear wipes it
local n = #p.dumps.zone.lines
slash("zone")
check(#p.dumps.zone.lines == n, "a rerun keeps one run per topic")
slash("casts on")
check(p.casts == true, "/ahlprobe casts on turns cast logging on")
slash("casts off")
check(p.casts == false, "/ahlprobe casts off turns it off")
slash("clear")
check(next(p.dumps) == nil and #p.log == 0, "/ahlprobe clear wipes the dumps and the ring")

if failed > 0 then print(failed .. " of " .. total .. " probe checks failed"); os.exit(1) end
print("probe dumps: " .. total .. " checks passed")

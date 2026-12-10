-- AHLedgerProbe (FAL-282): topic dumps are kept apart from the event ring, and profession casts stay out of the
-- log until /ahlprobe casts on. Loads AHLedgerProbe.lua with stubs. Run from the repo root.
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
env.AHLEDGER_PROBE = {}

local chunk = assert(loadfile("AHLedgerProbe/AHLedgerProbe.lua"))
setfenv(chunk, env)
chunk("AHLedgerProbe", {})

local main -- the event frame's OnEvent
for _, h in ipairs(handlers) do
  if h.what == "OnEvent" then main = h.fn end -- the main frame sets its handler last
end
check(main ~= nil, "the probe registers an OnEvent handler")

local p = env.AHLEDGER_PROBE
local slash = env.SlashCmdList.AHLPROBE
check(slash ~= nil, "the probe registers /ahlprobe")

-- a topic dump, then 3000 later events
slash("zone")
check(p.dumps and p.dumps.zone and #p.dumps.zone.lines > 0, "/ahlprobe zone saves a dump in AHLEDGER_PROBE.dumps.zone")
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

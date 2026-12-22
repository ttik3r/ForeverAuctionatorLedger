-- Tests for Source/Ledger/WorldEvents.lua and Data/WorldEvents.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local E, P = A.WorldEvents, A.Phases
  local function day(t) return date("%Y-%m-%d", t) end
  local function mid(y, m, d) return P.Midnight(y, m, d) end

  -- ## Faire rule
  local function check(y, m, setup, open, lastDay, where)
    local w = E.FaireWindow(y, m)
    local tag = string.format("faire %d-%02d", y, m)
    eq(w.id, string.format("faire:%04d-%02d", y, m), tag .. " id")
    eq(w.kind, "faire", tag .. " kind")
    eq(day(w.setup), setup, tag .. " setup"); eq(date("%a", w.setup), "Fri", tag .. " setup is a Friday")
    eq(day(w.open), open, tag .. " open"); eq(date("%a", w.open), "Mon", tag .. " opens on a Monday")
    eq(day(w.close - 3600 * 12), lastDay, tag .. " last day"); eq(date("%a", w.close - 3600 * 12), "Sun", tag .. " last day is a Sunday")
    eq(date("%H:%M", w.close), "00:00", tag .. " closes at a local midnight")
    eq(w.where, where, tag .. " where")
    eq(w.label, "Darkmoon Faire (" .. where .. ")", tag .. " label")
  end
  check(2026, 12, "2026-12-04", "2026-12-07", "2026-12-13", "Mulgore")
  check(2027, 1, "2027-01-01", "2027-01-04", "2027-01-10", "Elwynn Forest")
  check(2027, 2, "2027-02-05", "2027-02-08", "2027-02-14", "Mulgore")
  check(2027, 10, "2027-10-01", "2027-10-04", "2027-10-10", "Mulgore") -- the 1st is a Friday
  check(2026, 11, "2026-11-06", "2026-11-09", "2026-11-15", "Elwynn Forest") -- the 1st is a Sunday
  check(2027, 5, "2027-05-07", "2027-05-10", "2027-05-16", "Elwynn Forest")

  -- ## State
  local dec = E.FaireWindow(2026, 12)
  eq(E.State(dec, mid(2026, 12, 3)), "ahead", "before setup")
  eq(E.State(dec, mid(2026, 12, 4)), "setup", "setup Friday")
  eq(E.State(dec, mid(2026, 12, 6) + 3600 * 23), "setup", "Sunday of setup week")
  eq(E.State(dec, mid(2026, 12, 7)), "open", "opening Monday")
  eq(E.State(dec, mid(2026, 12, 13) + 3600 * 23), "open", "last day")
  eq(E.State(dec, mid(2026, 12, 14)), "closed", "after close")

  -- ## Windows: range and order
  local now = mid(2026, 12, 8) + 3600 * 12
  local ws = E.Windows(now)
  local ids = {}
  for _, w in ipairs(ws) do ids[#ids + 1] = w.id end
  -- 90 days back is 9 Sep, 45 days ahead is 22 Jan; the realms launched 4 Nov, so no Sep or Oct Faire
  eq(table.concat(ids, ","), "faire:2026-11,faire:2026-12,raid:unlock,faire:2027-01", "windows in range from the launch, by open")
  local raid = ws[3]
  eq(raid.at, 1796857200, "raid unlock instant is 9 Dec 23:00 UTC")
  eq(day(raid.open), day(raid.at), "raid unlock opens on the instant's local day (9 Dec in the Americas, 10 Dec in Europe)")
  eq(date("%H:%M", raid.open), "00:00", "raid window starts at a local midnight")
  eq(raid.short, "Raids open", "raid short label")
  local early = {}
  for _, w in ipairs(E.Windows(mid(2026, 11, 5))) do early[#early + 1] = w.id end
  eq(early[1], "faire:2026-11", "the first Faire is the one after the launch")
  eq(#E.Windows(mid(2027, 6, 1)), 5, "later: only Faires (Mar..Jul touching the range), no raid unlock")
  for _, w in ipairs(E.Windows(mid(2027, 6, 1))) do eq(w.kind, "faire", "no raid window past the range") end
  local late = E.Windows(mid(2027, 6, 1))
  eq(late[1].id, "faire:2027-03", "range starts 90 days back"); eq(late[#late].id, "faire:2027-07", "range ends 45 days ahead")

  -- ## Calendar override
  local ws2 = E.Windows(now, { calendar = { { kind = "faire", open = mid(2026, 12, 8), close = mid(2026, 12, 15), where = "Elwynn Forest" } } })
  local d2
  for _, w in ipairs(ws2) do if w.id == "faire:2026-12" then d2 = w end end
  eq(day(d2.open), "2026-12-08", "calendar open replaces the rule"); eq(day(d2.close), "2026-12-15", "calendar close replaces the rule")
  eq(d2.where, "Elwynn Forest", "calendar location"); eq(d2.label, "Darkmoon Faire (Elwynn Forest)", "label follows it")
  eq(day(d2.setup), "2026-12-04", "the rule's setup is kept")
  local jan
  for _, w in ipairs(ws2) do if w.id == "faire:2027-01" then jan = w end end
  eq(day(jan.open), "2027-01-04", "other months stay on the rule")
  eq(#ws2, #ws, "an override adds no window")
  local ws3 = E.Windows(now, { calendar = { { kind = "faire", open = mid(2025, 3, 3), close = mid(2025, 3, 10) } } })
  eq(#ws3, #ws, "a calendar entry outside the range changes nothing")

  -- ## Next
  eq(E.Next(now).id, "faire:2026-12", "the open Faire is next")
  eq(E.Next(mid(2026, 12, 14)).id, "faire:2027-01", "after close: the next Faire")
  eq(E.Next(mid(2027, 1, 2)).id, "faire:2027-01", "in setup week: that Faire is next")

  -- ## Markers
  local ms = E.Markers(now)
  eq(#ms, #ws + 2, "one marker per window, plus the two raid hotfixes")
  eq(ms[2].id, "faire:2026-12", "marker id"); eq(ms[2].t, dec.open, "marker is on the open day")
  eq(ms[2].event, true, "marked as an event"); eq(ms[2].label, "Darkmoon Faire (Mulgore)", "marker label")
  eq(ms[3].id, "raid:unlock", "raid marker"); eq(ms[3].at, raid.at, "the raid marker keeps the unlock instant")
  eq(ms[2].at, nil, "a Faire marker has no time of day")
  -- FAL-646: the hotfixes that moved raid prices, on the day Blizzard dates them (no time of day is published)
  eq(ms[4].id, "hotfix:2026-12-11", "11 Dec hotfix marker, by time"); eq(day(ms[4].t), "2026-12-11", "on its day")
  eq(date("%H:%M", ms[4].t), "00:00", "at a local midnight"); eq(ms[4].at, nil, "no time of day")
  eq(ms[4].event, true, "a hotfix is a game event"); eq(ms[4].short, "Fewer herbs", "11 Dec short label")
  eq(ms[5].id, "hotfix:2026-12-17", "17 Dec hotfix marker"); eq(ms[5].short, "Herbs x2", "17 Dec short label")
  eq(ms[6].id, "faire:2027-01", "the January Faire after them")
  local lateMs = E.Markers(mid(2027, 6, 1))
  eq(#lateMs, 12, "markers reach back to the launch: Nov to Jul, the raid unlock and its hotfixes")
  eq(lateMs[1].id, "faire:2026-11", "first marker is the first Faire"); eq(lateMs[3].id, "raid:unlock", "raid marker stays")
  eq(#E.Windows(now), #ws, "hotfixes are markers, not event windows")
  fresh()
  eq(A.DB.Get().settings.phaseMarkers, nil, "computing markers stores nothing")
  eq(#P.Markers(A.DB.Get().settings), 0, "Markers stays yours only")

  -- ## Phases.All
  local st = A.DB.Get().settings
  eq(#P.All(st, now), #ms, "no player marker: events only")
  -- a marker of yours on the raid's local day replaces the event marker and keeps its whole day
  P.Add(st, date("%Y-%m-%d", raid.open), "Raid night")
  local all = P.All(st, now)
  eq(#all, #ms, "a player marker on the raid day replaces the event marker")
  local function nraid(list)
    local n = 0
    for _, m in ipairs(list) do if m.id == "raid:unlock" then n = n + 1 end end
    return n
  end
  eq(nraid(all), 0, "no duplicate raid marker")
  eq(all[3].id, "u1", "the player's marker takes its place in order")
  eq(all[3].at, nil, "FAL-646: your own marker on the raid day takes no unlock instant")
  eq(P.Window(all[3], now).afterFrom, raid.open, "FAL-646: your own marker on the raid day compares from its day")
  P.Remove(st, "u1")
  -- the raid marker migrated into the save (stored on the unlock's UTC day) stands for the event in every time zone
  local legacy = A.DB.LEGACY_MARKER
  P.Add(st, legacy.day, legacy.label, legacy.short)
  all = P.All(st, now)
  eq(#all, #ms, "FAL-646: the migrated raid marker replaces the event marker")
  eq(nraid(all), 0, "FAL-646: no raid event marker beside the migrated one")
  local mig
  for _, m in ipairs(all) do if m.label == legacy.label then mig = m end end
  eq(mig and mig.t, raid.open, "FAL-646: the migrated raid marker sits on the unlock's local day")
  eq(mig and mig.at, raid.at, "FAL-646: the migrated raid marker takes the unlock instant")
  eq(P.Window(mig, now).afterFrom, A.Util.DayStart(raid.at, raid.at > raid.open and 1 or 0),
    "FAL-646: the migrated raid marker compares from the first full day after the unlock")
  eq(P.Markers(st)[1].at, nil, "FAL-646: the instant is not written into your save")
  eq(day(P.Markers(st)[1].t), legacy.day, "FAL-646: the saved day stays as stored")
  P.Add(st, "2026-12-20", "Patch day")
  all = P.All(st, now)
  eq(#all, #ms + 1, "a player marker on another day is added"); eq(all[#all - 1].label, "Patch day", "sorted by time")
  eq(#P.Markers(st), 2, "Markers still returns only yours")
  P.Remove(st, "u1"); P.Remove(st, "u2")

  -- ## Turn-ins
  local all21 = E.TurnIns()
  eq(#all21, 21, "all turn-ins without a level")
  eq(#E.TurnIns(1), 4, "level 1"); eq(#E.TurnIns(9), 4, "level 9"); eq(#E.TurnIns(10), 8, "level 10")
  eq(#E.TurnIns(39), 16, "level 39"); eq(#E.TurnIns(40), 21, "level 40"); eq(#E.TurnIns(60), 21, "level 60")

  -- ## Data sanity
  for i, t in ipairs(A.WorldEventData.FAIRE.TURNINS) do
    local tag = "turn-in " .. i
    eq(type(t.item) == "number" and type(t.qty) == "number" and type(t.tickets) == "number" and type(t.level) == "number", true, tag .. " has item, qty, tickets, level")
    eq(type(t.name) == "string" and t.name ~= "", true, tag .. " has a name")
    for _, mat in ipairs(t.mats or {}) do
      eq(type(mat[1]) == "number" and mat[2] > 0 and type(mat[3]) == "string", true, tag .. " mat is { itemID, perUnit, name }")
    end
  end
  eq(A.WorldEventData.FAIRE.currency, 515, "ticket currency")
  for id, it in pairs(E.RaidItems()) do
    eq(it.role == "consumable" or it.role == "mat" or it.role == "newmat", true, "raid item " .. id .. " has a role")
    eq(it.keep == nil or it.keep > 0, true, "raid item " .. id .. " keep")
    eq(it.need == nil or it.need == "confirmed" or it.need == "speculative", true, "raid item " .. id .. " need")
  end
  eq(E.RaidItems()[13457].need, "confirmed", "Greater Fire Protection is confirmed")
  eq(E.RaidItems()[13458].need, "speculative", "Greater Nature Protection is speculative")
  eq(E.RaidItems()[274030].role, "newmat", "Malleable Essence of Nature is the new mat")
  -- FAL-646: what raiders buy since the 11 Dec hotfix (Chromatic flasks; Death Lotus and Dark Rune from the supply
  -- crate; Artisan's Tier and enchanting mats)
  local items = E.RaidItems()
  eq(items[13513] and items[13513].role, "consumable", "Flask of Chromatic Resistance")
  eq(items[248822] and items[248822].role, "mat", "Death Lotus")
  eq(items[20520] and items[20520].role, "consumable", "Dark Rune")
  eq(items[12360] and items[12360].role, "mat", "Arcanite Bar")
  eq(items[16203] and items[16203].role, "mat", "Greater Eternal Essence")
  for i, h in ipairs(A.WorldEventData.RAID.HOTFIXES) do
    eq(P.ParseDay(h.day) ~= nil and h.label ~= "" and h.short ~= "", true, "raid hotfix " .. i .. " has a day, a label and a short label")
  end

  -- ## FAL-649: the Hardcore launch, on a Hardcore character only
  local hcNow = mid(2027, 1, 20)
  local function hcWindows()
    local out = {}
    for _, w in ipairs(E.Windows(hcNow)) do if w.kind == "hardcore" then out[#out + 1] = w end end
    return out
  end
  local function hcMarker()
    for _, m in ipairs(E.Markers(hcNow)) do if m.id == "hardcore:launch" then return m end end
  end
  eq(#hcWindows(), 0, "another ruleset: no Hardcore launch window")
  eq(hcMarker(), nil, "another ruleset: no Hardcore launch marker")
  eq(E.HardcoreItems(), nil, "another ruleset: no Hardcore watch list")
  local oRuleset = AHLEDGER_DB.lastRuleset
  AHLEDGER_DB.lastRuleset = "Hardcore"
  local hw = hcWindows()
  eq(#hw, 1, "Hardcore: the launch window")
  eq(hw[1] and hw[1].at, 1801782000, "Hardcore launch is 4 Feb 2027 23:00 UTC")
  eq(hw[1] and day(hw[1].open), hw[1] and day(hw[1].at), "Hardcore launch opens on the instant's local day")
  eq(hw[1] and hw[1].short, "Hardcore opens", "Hardcore launch short label")
  local hm = hcMarker()
  eq(hm and hm.at, 1801782000, "Hardcore: the launch marker keeps the instant")
  local hcItems = E.HardcoreItems() or {}
  for _, id in ipairs({ 4366, 4392, 16023 }) do
    eq(hcItems[id] and hcItems[id].role, "watch", "Hardcore watch list holds target dummy " .. id)
    eq(hcItems[id] and hcItems[id].when, "levelling", "target dummy " .. id .. ": demand comes with levelling")
  end
  AHLEDGER_DB.lastRuleset = oRuleset
end

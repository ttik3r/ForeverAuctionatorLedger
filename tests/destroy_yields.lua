-- Tests for AHL-28: measured disenchant / mill / prospect yields. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local D, U = A.Destroy, A.Util
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local function link(id) return "|cff1eff00|Hitem:" .. id .. "::::::::|h[x]|h|r" end

  -- ## Methods, keys
  eq(D.MethodOf(13262), "de", "disenchant spell id"); eq(D.MethodOf(51005), "mill", "milling spell id"); eq(D.MethodOf(31252), "prospect", "prospecting spell id")
  eq(D.MethodOf(1), nil, "other spell")
  local names = { [13262] = "Entzaubern", [51005] = "Mahlen", [31252] = "Sondieren" }
  eq(D.MethodOf(99999, "Mahlen", function(id) return names[id] end), "mill", "method by name")
  eq(D.MethodOf(99999, "Other", function(id) return names[id] end), nil, "unknown name")
  eq(D.MethodOf(99999, "Mahlen", function() error("boom") end), nil, "name lookup error swallowed")
  eq(D.KeyOf("mill", 2447), "mill:2447", "mill key"); eq(D.KeyOf("de", nil, 2, 23), "de:2:20", "de key band"); eq(D.KeyOf("de", nil, 2, 24), "de:2:20", "same band")
  eq(D.KeyOf("de", nil, 2, 25), "de:2:25", "next band"); eq(D.KeyOf("de", nil, nil, 25), nil, "de key needs quality"); eq(D.KeyOf("x", 1), nil, "bad method")

  -- ## Record and aggregate
  fresh()
  local db = A.DB.Get()
  eq(type(db.destroys), "table", "destroys list exists")
  eq(D.Record(db, NOW, "mill", 2447, 5, {}), nil, "no results, no record")
  eq(D.Record(db, NOW, "bad", 2447, 5, { { 1, 1 } }), nil, "bad method, no record")
  eq(D.Record(db, NOW, "mill", 2447, 0, { { 1, 1 } }), nil, "no source quantity, no record")
  local r = D.Record(db, NOW, "mill", 2447, 5, { { 39151, 2 }, { 39151, 1 }, { 39334, 1 } })
  eq(#r.results, 2, "duplicate results merged"); eq(r.results[1][2], 3, "merged quantity")
  eq(r.char, "Hero-Realm", "the cast names the character who made it")
  eq(r.v, nil, "no result has a price: no worth then")
  do -- the worth then: the results' after-cut fair price at the faction AH, floored, priced results only
    local M, oldFair = A.Market, A.Market.FairPrice
    M.FairPrice = function(id) return ({ [39151] = 1001 })[id] end
    local p = D.Record(db, NOW, "mill", 2447, 5, { { 39151, 3 }, { 39334, 1 } })
    eq(p.v, math.floor(M.AfterCut(3003, "faction")), "v: the priced results after the cut")
    M.FairPrice = oldFair
    table.remove(db.destroys)
  end
  do -- an essence is worth the better of its two sizes, in what the cast was worth then and what the materials are worth today (AGB-560)
    local M, oldFair = A.Market, A.Market.FairPrice
    local fair = { [10938] = 100, [10939] = 1500 }
    M.FairPrice = function(id) return fair[id] end
    local p = D.Record(db, NOW, "de", 1, 1, { { 10938, 3 } }, 2, 12)
    eq(p.v, math.floor(M.AfterCut(1500, "faction")), "v: 3 lesser essences worth a greater, not 3 x 100")
    local H = D.History(db, NOW - 10, nil, NOW)
    eq(H.now, math.floor(M.AfterCut(1500, "faction")), "worth now: the same rule")
    fair[10938] = 900
    table.remove(db.destroys)
    p = D.Record(db, NOW, "de", 1, 1, { { 10938, 3 } }, 2, 12)
    eq(p.v, math.floor(M.AfterCut(2700, "faction")), "v: the lesser's own price when it is more than a third of the greater")
    M.FairPrice = oldFair
    table.remove(db.destroys)
  end
  local m = D.Measured(db, "mill:2447")
  eq(m.n, 1, "one cast"); near(m.per[39151], 0.6, "per unit pigment"); near(m.per[39334], 0.2, "per unit second pigment")
  eq(D.Measured(db, "mill:1"), nil, "no casts, no measurement"); eq(D.Measured(db, nil), nil, "nil key")

  -- Value: static below the threshold with a blend, measured from 5 casts
  local function price(id) return ({ [39151] = 1000, [39334] = 2000, [39338] = 4000 })[id] end
  local v0 = D.Value(2447, price, nil)
  eq(v0.measured, false, "static without db"); near(v0.perUnit, 500, "static value"); eq(v0.n, 0, "no casts")
  local v1 = D.Value(2447, price, db)
  eq(v1.measured, false, "one cast is not measured"); eq(v1.n, 1, "one cast counted")
  near(v1.perUnit, 0.8 * 500 + 0.2 * (0.6 * 1000 + 0.2 * 2000), "blend below the threshold")
  for _ = 1, 4 do D.Record(db, NOW, "mill", 2447, 5, { { 39151, 3 }, { 39334, 1 } }) end
  local v5 = D.Value(2447, price, db)
  eq(v5.measured, true, "five casts are measured"); eq(v5.n, 5, "n=5"); eq(v5.verify, nil, "measured is not flagged to verify")
  near(v5.perUnit, 0.6 * 1000 + 0.2 * 2000, "measured value replaces the table")
  -- an item the table does not know, measured only
  for i = 1, 5 do D.Record(db, NOW, "prospect", 12345, 5, { { 39338, 1 } }) end
  local vp = D.Value(12345, price, db)
  eq(vp.kind, "prospect", "measured-only kind"); eq(vp.measured, true, "measured-only"); near(vp.perUnit, 800, "measured-only value")
  eq(D.Value(12345, price, nil), nil, "unknown item without measurements")
  eq(D.Value(2447, function() return nil end, db), nil, "no prices, no value")

  -- Disenchant by (quality, ilvl band)
  for i = 1, 4 do D.Record(db, NOW, "de", 100 + i, 1, { { 10940, 2 } }, 2, 20 + i) end
  eq(D.Measured(db, "de:2:20").n, 4, "four disenchants: below MIN_CASTS")
  D.Record(db, NOW, "de", 200, 1, { { 10940, 2 } }, 2, 24)
  eq(D.Measured(db, "de:2:20").n, 5, "five disenchants of one band")
  eq(D.Measured(db, "de:3:20"), nil, "other quality has no data"); eq(D.Measured(db, "de:2:30"), nil, "other band has no data")

  -- Prune: every cast of the last year is kept; older ones while among the last 200 of their key; other keys untouched
  fresh(); db = A.DB.Get()
  local OLD = NOW - D.YEAR - 1000
  for i = 1, 210 do D.Record(db, OLD + i, "mill", 2447, 5, { { 39151, 1 } }) end
  eq(#db.destroys, 210, "casts within a year of the newest are all kept")
  D.Record(db, NOW, "mill", 765, 5, { { 39151, 1 } })
  eq(#db.destroys, 211, "a cast of another key prunes nothing of this one")
  D.Record(db, NOW, "mill", 2447, 5, { { 39151, 1 } })
  eq(#db.destroys, 201, "over a year old: the last 200 per source kept, others untouched")
  eq(D.Measured(db, "mill:2447").n, 200, "n capped at 200")
  eq(db.destroys[1].t, OLD + 12, "oldest dropped")
  fresh(); db = A.DB.Get()
  for i = 1, 250 do D.Record(db, NOW - 300 * 86400 + i, "de", 100, 1, { { 10940, 1 } }, 2, 20) end
  eq(#db.destroys, 250, "a year of disenchants is kept past 200")
  eq(D.Prune(db, nil, NOW + 300 * 86400), 50, "a year later the cap applies again")

  -- ## Migration: idempotent, old data untouched
  fresh(); db = A.DB.Get(); db.destroys = nil
  A.DB.Init(); db = A.DB.Get()
  eq(type(db.destroys), "table", "migration adds destroys")
  db.destroys[1] = { t = 1, method = "mill", srcItemID = 1, srcQty = 5, results = { { 2, 1 } } }
  A.DB.Init(); eq(#A.DB.Get().destroys, 1, "migration keeps existing destroys")

  -- ## Item stats: measured disenchant replaces Auctionator's, ilvl bands
  fresh(); db = A.DB.Get()
  local realGII = GetItemInfo
  function GetItemInfo() return "Sword", nil, 2, 22, nil, nil, nil, nil, nil, nil, nil, 2 end
  Auctionator = { API = { v1 = { GetDisenchantPriceByItemID = function() return 111 end } } }
  local IS = A.ItemStats; IS.Invalidate()
  eq(IS.Destroy({ itemID = 6 }, NOW).de, 111, "Auctionator estimate without casts")
  eq(IS.Destroy({ itemID = 6 }, NOW).deN, nil, "estimate has no n")
  local realHP, realCur = A.History.HomePrice, A.History.Current
  A.History.HomePrice = function(id) return id == 10940 and 100 or nil end
  A.History.Current = A.History.HomePrice
  for _ = 1, 5 do D.Record(db, NOW, "de", 7, 1, { { 10940, 3 } }, 2, 21) end
  IS.Invalidate()
  local d = IS.Destroy({ itemID = 6 }, NOW)
  eq(d.de, 300, "measured disenchant replaces the estimate"); eq(d.deN, 5, "measured n")
  A.History.HomePrice, A.History.Current = realHP, realCur; Auctionator = nil; GetItemInfo = realGII; IS.Invalidate()

  -- ## Recorder: cast -> loot window -> record
  fresh(); db = A.DB.Get()
  local REC = A.DestroyRec
  local bags = { [2447] = 20, [100] = 3 }
  C_Container = { GetContainerNumSlots = function(bag) return bag == 0 and 2 or 0 end,
    GetContainerItemInfo = function(_, slot)
      local ids = { 2447, 100 }; local id = ids[slot]
      return { itemID = id, stackCount = bags[id] }
    end }
  local loot, guid = { { 39151, 3 }, { 39334, 1 } }, "Item-1-2-3"
  function GetNumLootItems() return #loot end
  function GetLootSlotType() return 1 end
  function GetLootSlotLink(i) return link(loot[i][1]) end
  function GetLootSlotInfo(i) return nil, nil, loot[i][2] end
  function GetLootSourceInfo() return guid, 1 end
  local timeNow = 100
  function GetTime() return timeNow end
  function GetItemInfoInstant() return nil end
  local function cast(spell)
    REC.Reset()
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "Peacebloom", "guid", spell)
    bags[2447] = bags[2447] - 5 -- the herbs are consumed
    A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", spell)
  end
  cast(51005); timeNow = 102
  A.Events.Dispatch("LOOT_OPENED")
  eq(#db.destroys, 1, "mill recorded")
  local rec = db.destroys[1] or { results = {} } -- a miss is a FAIL above, not an abort of the run
  eq(rec.method, "mill", "method"); eq(rec.srcItemID, 2447, "source from the bag diff")
  eq(rec.srcQty, 5, "source quantity"); eq(rec.results[1] and rec.results[1][1], 39151, "result item")
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "a second loot window is not the cast's")
  -- too late
  timeNow = 100; cast(51005); timeNow = 120
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "loot long after the cast is not linked")
  -- loot from a creature is not an item source
  timeNow = 100; guid = "Creature-0-1"; cast(51005); timeNow = 101
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "creature loot is not linked")
  guid = "Item-1-2-3"
  -- no successful cast, interrupted cast
  timeNow = 100; REC.Reset(); A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "x", "g", 51005)
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "no linking before the cast succeeds")
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 51005); A.Events.Dispatch("UNIT_SPELLCAST_INTERRUPTED", "player", "g", 51005)
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "an interrupted cast is dropped")
  -- other spells and units
  REC.Reset(); A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "x", "g", 1); A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 1)
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "other spells ignored")
  REC.Reset(); A.Events.Dispatch("UNIT_SPELLCAST_SENT", "party1", "x", "g", 51005); A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "party1", "g", 51005)
  A.Events.Dispatch("LOOT_OPENED"); eq(#db.destroys, 1, "other units ignored")
  -- player casts that are not destroy spells cost no spell lookups once the names are known
  do
    local lookups, realSpell = 0, C_Spell
    C_Spell = { GetSpellInfo = function(id) lookups = lookups + 1; return { name = "Spell " .. id } end }
    REC.Reset()
    for _ = 1, 6 do A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "x", "g", 1) end
    eq(lookups <= 4, true, "non-destroy casts: names read once, not per cast (" .. lookups .. " lookups)")
    -- a client with no name for one destroy spell: repeated non-destroy casts still cost no lookups
    C_Spell = { GetSpellInfo = function(id) lookups = lookups + 1; if id ~= 51005 then return { name = "Spell " .. id } end end }
    REC.Reset(); lookups = 0
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "x", "g", 1)
    local first = lookups
    for _ = 1, 5 do A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "x", "g", 1) end
    eq(lookups, first, "an unreadable destroy spell name is asked for once (" .. first .. " lookups, then none)")
    -- a destroy spell found by its localized name still counts, from the cached names
    C_Spell = { GetSpellInfo = function(id) lookups = lookups + 1; return { name = id == 2 and "Zerlegen" or id == 13262 and "Zerlegen" or "Spell " .. id } end }
    REC.Reset(); lookups = 0
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "x", "g", 2)
    A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 2)
    timeNow = 101; loot = { { 10940, 2 } }; bags[2447] = bags[2447] - 1
    local before = #db.destroys
    A.Events.Dispatch("LOOT_OPENED")
    eq(#db.destroys, before + 1, "a destroy spell known by its localized name is recorded")
    C_Spell = realSpell
    timeNow = 100; loot = { { 39151, 3 }, { 39334, 1 } }
  end
  -- secret spell id
  local realSecret = issecretvalue
  issecretvalue = function(v) return v == "SECRET" end
  REC.Reset(); A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "SECRET", "g", 51005)
  issecretvalue = realSecret
  -- disenchant takes the source from the target name when it resolves
  timeNow = 100; REC.Reset()
  function GetItemInfoInstant(n) if n == "Sword" then return 555 end end
  function GetItemInfo() return "Sword", nil, 3, 41 end
  A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "Sword", "g", 13262)
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
  loot = { { 10940, 2 } }
  A.Events.Dispatch("LOOT_OPENED")
  local de = db.destroys[#db.destroys]
  eq(de.method, "de", "disenchant recorded"); eq(de.srcItemID, 555, "source from the target name"); eq(de.srcQty, 1, "one item"); eq(de.q, 3, "quality"); eq(de.il, 41, "item level")
  -- the Forever client: C_Item only, no global GetItemInfo or GetItemInfoInstant; quality and level are still kept
  timeNow = 100; REC.Reset()
  local itemGlobals, savedItem = { GetItemInfoInstant, GetItemInfo }, C_Item
  C_Item = { GetItemInfoInstant = itemGlobals[1], GetItemInfo = itemGlobals[2] }
  GetItemInfoInstant, GetItemInfo = nil, nil
  A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "Sword", "g", 13262)
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "g", 13262)
  A.Events.Dispatch("LOOT_OPENED")
  local deC = db.destroys[#db.destroys]
  eq(deC ~= de, true, "C_Item only: the disenchant recorded")
  eq(deC.srcItemID, 555, "C_Item only: source from the target name"); eq(deC.q, 3, "C_Item only: quality"); eq(deC.il, 41, "C_Item only: item level")
  GetItemInfoInstant, GetItemInfo, C_Item = itemGlobals[1], itemGlobals[2], savedItem

  C_Container, GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, GetTime, GetItemInfoInstant, GetItemInfo =
    nil, nil, nil, nil, nil, nil, nil, nil, nil
  REC.Reset(); fresh()

  -- ## One pass per data version, same numbers as the per-key pass, new casts seen
  fresh()
  db = A.DB.Get()
  local calls, orig = 0, D.MeasuredAll
  D.MeasuredAll = function(d) calls = calls + 1; return orig(d) end
  math.randomseed(7)
  for _ = 1, 300 do
    local m = ({ "de", "mill", "prospect" })[math.random(3)]
    local src = m == "de" and 1 or 2447 + math.random(3)
    D.Record(db, NOW, m, src, m == "de" and 1 or 5, { { 100 + math.random(4), math.random(3) } }, m == "de" and math.random(2, 4) or nil, m == "de" and math.random(10, 60) or nil)
  end
  calls = 0
  local function pr(id) return 100 + id % 7 end
  local want = {}
  for k = 2448, 2450 do D.Value(k, pr, db) end
  eq(calls, 1, "one pass over the casts for every lookup of a data version")
  D.MeasuredAllCached(db)
  D.Record(db, NOW, "mill", 9999, 5, { { 555, 5 } })
  local before = D.Value(9999, pr, db)
  D.Record(db, NOW, "mill", 9999, 5, { { 555, 5 } })
  D.Value(9999, pr, db)
  eq(calls, 3, "a new cast rebuilds the pass once")
  local after = D.Value(9999, pr, db)
  eq(after.n, before.n + 1, "the new cast is seen")
  D.MeasuredAll = orig

  -- ## Each part of the memo check (list identity, length, last cast) on its own
  local function cast(id) return { t = NOW, method = "mill", srcItemID = id or 7777, srcQty = 5, results = { { 555, 5 } } } end
  local function cnt() local v = D.Value(7777, pr, db); return v and v.n or 0 end
  fresh(); db = A.DB.Get()
  local a, b, c = cast(), cast(), cast()
  db.destroys = { a, b, c }
  eq(cnt(), 3, "memo: three casts")
  db.destroys = { cast(1), cast(2), c } -- a new list, same length, same last cast
  eq(cnt(), 1, "memo: a swapped list with the same length and last cast is seen")
  db.destroys = { a, b, c }; cnt()
  table.remove(db.destroys, 1) -- same list, same last cast, shorter
  eq(cnt(), 2, "memo: an in-place removal is seen")
  db.destroys = { a, b, c }; cnt()
  table.remove(db.destroys, 1); table.insert(db.destroys, cast(1)) -- same list, same length, other last cast
  eq(cnt(), 2, "memo: a changed last cast at the same length is seen")
end

-- Tests for AHL-55: loot, sessions, crafts, own-auction snapshots, gold per hour, respec, riding.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local L, S, C, OW, O = A.Loot, A.Sessions, A.Crafts, A.Owned, A.Other
  local DAY = 86400
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local function link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r" end
  local CHAR = "Hero-Realm"

  -- ## Loot: source kind
  eq(L.SourceKind("Creature-0-1-2-3-4-5"), "mob", "creature is a mob")
  eq(L.SourceKind("Vehicle-0-1"), "mob", "vehicle is a mob")
  eq(L.SourceKind("Item-0-1-2"), "item", "item source")
  eq(L.SourceKind("GameObject-0-1-2", "Copper Vein"), "node", "game object is a node")
  eq(L.SourceKind("GameObject-0-1-2", "Battered Chest"), "container", "chest game object is a container")
  eq(L.SourceKind("Player-0-1"), nil, "unknown guid kind")
  eq(L.SourceKind(nil), nil, "no guid")
  eq(L.SourceKind(42), nil, "non-string guid")

  -- ## Loot: chat lines (English globals missing -> defaults)
  L.ResetPatterns()
  local id, n = L.ParseChat("You receive loot: " .. link(2589, "Linen Cloth") .. ".")
  eq(id, 2589, "solo loot id"); eq(n, 1, "solo loot qty")
  id, n = L.ParseChat("You receive loot: " .. link(2589, "Linen Cloth") .. "x4.")
  eq(id, 2589, "multiple loot id"); eq(n, 4, "multiple loot qty")
  eq(L.ParseChat("Bob receives loot: " .. link(2589, "Linen Cloth") .. "."), nil, "other player's loot ignored")
  eq(L.ParseChat("You receive loot: Nothing."), nil, "no item link")
  id, n = L.ParseOther("Bob receives loot: " .. link(2589, "Linen Cloth") .. ".")
  eq(id, 2589, "another player's loot id"); eq(n, 1, "another player's loot qty")
  id, n = L.ParseOther("Bob receives loot: " .. link(2589, "Linen Cloth") .. "x4.")
  eq(id, 2589, "another player's multiple loot id"); eq(n, 4, "another player's multiple loot qty")
  id, n = L.ParseOther("Bob receives loot: " .. link(2000, "Linen Box") .. ".")
  eq(id, 2000, "another player's loot of an item with an x in its name"); eq(n, 1, "...is one")
  for _, who in ipairs({ "Nan", "Inf", "Infinity" }) do
    id, n = L.ParseOther(who .. " receives loot: " .. link(2589, "Linen Cloth") .. "x4.")
    eq(id == 2589 and n, 4, "a player called " .. who .. ": the count is the number")
    id, n = L.ParseOther(who .. " receives loot: " .. link(2589, "Linen Cloth") .. ".")
    eq(id == 2589 and n, 1, "a player called " .. who .. ": one item")
  end
  eq(L.ParseOther("You receive loot: " .. link(2589, "Linen Cloth") .. "."), nil, "the player's own line is not another player's")
  eq(L.ParseOther("Bob won: " .. link(2589, "Linen Cloth")), nil, "a roll line is not a loot line")
  eq(L.ParseOther(nil), nil, "nil line")
  eq(L.ParseChat(nil), nil, "nil line")
  LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = "Ihr erhaltet Beute: %s.", "Ihr erhaltet Beute: %sx%d."
  L.ResetPatterns()
  id, n = L.ParseChat("Ihr erhaltet Beute: " .. link(7, "X") .. "x2.")
  eq(id, 7, "deDE multiple id"); eq(n, 2, "deDE multiple qty")
  LOOT_ITEM_SELF, LOOT_ITEM_SELF_MULTIPLE = nil, nil
  L.ResetPatterns()
  local realSecret = issecretvalue
  issecretvalue = function(v) return v == "SECRET" end
  eq(L.ParseChat("SECRET"), nil, "secret loot line skipped")
  eq(L.SourceKind("SECRET"), nil, "secret guid skipped")
  issecretvalue = realSecret

  -- ## Loot: the two paths are one loot
  local tr = L.NewTracker()
  local rec, seen = tr:Slot(10, 2, "mob", "Boar", 100)
  eq(rec.itemID, 10, "slot record item"); eq(rec.source, "mob", "slot record source"); eq(rec.sourceName, "Boar", "slot record name")
  eq(seen, false, "a slot with no chat line yet is not confirmed")
  eq(tr:Chat(10, 2, nil, nil, 100.5), rec, "the chat line after the slot confirms that slot's record")
  eq(#tr:Flush(110), 0, "chat after slot: no duplicate")
  tr:Chat(11, 1, "mob", "Wolf", 200)
  eq(#tr:Flush(200.5), 0, "chat waits for a slot")
  rec, seen = tr:Slot(11, 1, "mob", "Wolf", 201)
  eq(rec ~= nil and seen, true, "slot after chat records, confirmed")
  eq(#tr:Flush(210), 0, "chat after a later slot: no duplicate")
  tr:Slot(13, 1, "mob", "Wolf", 220); tr:Slot(13, 1, "mob", "Wolf", 220.5)
  local first = tr:Chat(13, 1, nil, nil, 221)
  local second = tr:Chat(13, 1, nil, nil, 221.2)
  eq(first ~= nil and second ~= nil and first ~= second, true, "two like slots: each chat line confirms one of them")
  tr:Slot(14, 1, "mob", "Wolf", 230)
  eq(tr:Chat(14, 1, nil, nil, 234), nil, "a slot WINDOW seconds old with no chat line (another player's) is not confirmed")
  eq(#tr:Flush(240), 1, "...that line is a loot of its own")
  tr:Chat(12, 3, "node", nil, 300)
  local out = tr:Flush(304)
  eq(#out, 1, "unmatched chat line is flushed"); eq(out[1].itemID, 12, "flushed item"); eq(out[1].qty, 3, "flushed qty"); eq(out[1].source, "node", "flushed source")
  eq(#tr:Flush(310), 0, "flushed once")
  eq(tr:Slot("x", 1, nil, nil, 1), nil, "bad item id"); eq(tr:Slot(5, 0, nil, nil, 1), nil, "zero qty")
  tr:Chat(20, 1, nil, nil, 400)
  eq(tr:Slot(20, 2, nil, nil, 400.5) ~= nil, true, "different quantity is a different loot")
  eq(#tr:Flush(410), 1, "...and the chat line stays")

  -- ## Loot: a slot held in a group
  do
    local ht = L.NewTracker()
    eq(ht:Hold(30, 1, "mob", "Boar", 100), nil, "a held slot is not recorded yet")
    local rec, held = ht:Chat(30, 1, nil, nil, 100.5)
    eq(rec ~= nil and held, true, "the player's line releases the held slot to be recorded")
    eq(rec.source, "mob", "the released record has the slot's source")
    eq(#ht:Flush(110), 0, "...and leaves nothing to flush")
    ht:Hold(31, 1, "mob", "Boar", 200)
    ht:Other(31, 1, 200.5)
    eq(ht:Chat(31, 1, nil, nil, 201), nil, "another player's line drops the held slot: a line after it is a loot of its own")
    eq(#ht:Flush(210), 1, "...left to the chat fallback")
    ht:Other(32, 2, 300)
    eq(ht:Hold(32, 2, "mob", "Boar", 300.5), nil, "another player's line first: the slot is theirs")
    eq(ht:Chat(32, 2, nil, nil, 301), nil, "...nothing is held")
    eq(#ht:Flush(304), 1, "...and the player's line is a loot of its own, left to the chat fallback")
    ht:Hold(33, 1, "mob", "Boar", 400)
    eq(#ht:Flush(403), 0, "a held slot nobody claimed is dropped")
    eq(ht:Chat(33, 1, nil, nil, 403.5), nil, "...and no later line confirms it")
    ht:Chat(34, 1, nil, nil, 500)
    rec, held = ht:Hold(34, 1, "mob", "Boar", 500.5)
    eq(rec ~= nil and held, true, "the player's line before the held slot: recorded at once")
    ht:Other(35, 1, 600)
    ht:Hold(35, 1, "mob", "Boar", 604)
    rec, held = ht:Chat(35, 1, nil, nil, 604.5)
    eq(rec ~= nil and held, true, "another player's line older than the window drops nothing: the player's line releases it")
    eq(ht:Hold("x", 1, nil, nil, 1), nil, "bad item id"); eq(ht:Hold(5, 0, nil, nil, 1), nil, "zero qty")
    -- the player's own chat-only lines wait for Flush, whatever else the tracker is asked meanwhile
    local ft = L.NewTracker()
    ft:Chat(50, 1, "mob", "Boar", 0)
    ft:Other(51, 1, 3.1)
    eq(#ft:Flush(3.2), 1, "an own chat-only line survives another player's line at 3.1s until Flush")
    ft:Chat(52, 1, "mob", "Boar", 10)
    ft:Chat(53, 1, "mob", "Boar", 13.1)
    eq(#ft:Flush(13.2) + #ft:Flush(16.3), 2, "two own chat-only lines 3.1s apart are two records (each flushed on its own timer)")
    ft:Chat(54, 1, "mob", "Boar", 20)
    ft:Hold(55, 1, "mob", "Boar", 23.1)
    eq(#ft:Flush(23.2), 1, "...and a held slot at 3.1s does not delete it either")
    -- solo: Slot records at once, as before
    local st = L.NewTracker()
    local r, seen = st:Slot(40, 1, "mob", "Boar", 700)
    eq(r ~= nil and seen, false, "solo: the slot is the record, unconfirmed")
  end

  -- ## Loot: recorder through the events
  fresh()
  local clock = 1000
  function GetTime() return clock end
  local slotsData = { { link = link(2589, "Linen Cloth"), qty = 3, guid = "Creature-0-1-2-3-4-5" },
    { link = link(2770, "Copper Ore"), qty = 1, guid = "GameObject-0-1-2" } }
  function GetNumLootItems() return #slotsData end
  function GetLootSlotType() return 1 end
  function GetLootSlotLink(i) return slotsData[i].link end
  function GetLootSlotInfo(i) return "icon", "name", slotsData[i].qty end
  function GetLootSourceInfo(i) return slotsData[i].guid, 1 end
  function UnitExists() return false end
  A.CaptureRec.Reset()
  A.Events.Dispatch("LOOT_READY")
  A.Events.Dispatch("LOOT_OPENED")
  A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
  A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(2589, "Linen Cloth") .. "x3.")
  A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
  A.Events.Dispatch("LOOT_SLOT_CLEARED", 1) -- already taken
  local db = A.DB.Get()
  eq(#db.loot, 2, "two loot records")
  eq(db.loot[1].itemID, 2589, "loot item"); eq(db.loot[1].qty, 3, "loot qty"); eq(db.loot[1].source, "mob", "loot from a mob")
  eq(db.loot[2].source, "node", "loot from a node"); eq(db.loot[1].char, CHAR, "loot char"); eq(db.loot[1].t, NOW, "loot time")
  clock = 2000 -- chat-only loot (no slot data) is recorded by the fallback after the window
  A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3000, "Bone") .. ".")
  eq(#db.loot, 2, "chat fallback waits")
  clock = 2004
  A.CaptureRec.tracker:Flush(clock) -- what the timer does
  do -- FAL-377: only loot the player's chat line confirms gets a card; a card error never loses the batch's other loot
    local realOnLoot, realTimer, carded, timers = A.Alerts.OnLoot, C_Timer, {}, {}
    A.Alerts.OnLoot = function(rec) carded[#carded + 1] = rec.itemID end
    C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    clock = 3000
    A.CaptureRec.Reset()
    A.Events.Dispatch("LOOT_READY")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 2) -- another player won it: no line
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(2589, "Linen Cloth") .. "x3.")
    A.Events.Dispatch("LOOT_CLOSED")
    eq(table.concat(carded, ","), "2589", "the slot with the player's loot line is carded, the other is not")
    carded = {}
    A.Alerts.OnLoot = function(rec) carded[#carded + 1] = rec.itemID; error("card failed") end
    local n0 = #db.loot
    clock = 3100
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3000, "Bone") .. ".")
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3001, "Rib") .. ".")
    clock = 3104
    timers[#timers]()
    eq(#db.loot - n0, 2, "a card error keeps the rest of the batch: both chat loots are recorded")
    eq(#carded, 2, "each chat-only loot is offered a card")
    eq(A.ErrorLog[#A.ErrorLog] and A.ErrorLog[#A.ErrorLog].event, "OnLoot", "the card error is logged")
    A.Alerts.OnLoot, C_Timer = realOnLoot, realTimer
  end
  do -- FAL-553: in a group the window also clears slots another player won: only the player's own line records them
    local realOnLoot, realTimer, carded, timers = A.Alerts.OnLoot, C_Timer, {}, {}
    A.Alerts.OnLoot = function(rec) carded[#carded + 1] = rec.itemID end
    C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
    local cloth, ore = link(2589, "Linen Cloth"), link(2770, "Copper Ore")
    local function window(guid1, guid2) -- a window of the two slots; the test clears them
      slotsData = { { link = cloth, qty = 3, guid = guid1 }, { link = ore, qty = 1, guid = guid2 } }
      A.CaptureRec.Reset()
      A.Events.Dispatch("LOOT_READY")
    end
    local function count(id) local n = 0 for _, r in ipairs(db.loot) do if r.itemID == id and r.char == CHAR then n = n + 1 end end return n end
    local mob = "Creature-0-1-2-3-4-5"
    local base2589, base2770 = count(2589), count(2770)

    -- alone: no chat line, still recorded at once (IsInGroup missing counts as alone too)
    IsInGroup = function() return false end
    clock = 5000
    window(mob, mob)
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("LOOT_CLOSED")
    eq(count(2589) - base2589, 1, "alone: a cleared slot with no chat line is recorded")
    eq(#carded, 0, "alone: ...with no card, as before")
    IsInGroup = nil
    clock = 5010
    window(mob, mob)
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    eq(count(2770) - base2770, 1, "no IsInGroup at all: a cleared slot is recorded as before")
    A.Events.Dispatch("LOOT_CLOSED")

    -- in a group: another player wins (their line, before or after the slot clears, or no line at all)
    IsInGroup = function() return true end
    base2589, base2770 = count(2589), count(2770)
    carded = {}
    clock = 5100
    window(mob, mob)
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("CHAT_MSG_LOOT", "Bob receives loot: " .. cloth .. "x3.")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    A.Events.Dispatch("CHAT_MSG_LOOT", "Bob receives loot: " .. ore .. ".")
    A.Events.Dispatch("LOOT_CLOSED")
    clock = 5110
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3000, "Bone") .. ".") -- a later line flushes
    timers[#timers]()
    eq(count(2589) - base2589, 0, "group, another player wins (their line after the clear): no record")
    eq(count(2770) - base2770, 0, "group, another player wins: no record of the second slot either")
    eq(#carded, 0, "group, another player wins: no card")
    clock = 5200
    window(mob, mob)
    A.Events.Dispatch("CHAT_MSG_LOOT", "Bob receives loot: " .. cloth .. "x3.") -- their line first
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("LOOT_CLOSED")
    eq(count(2589) - base2589, 0, "group, another player wins (their line before the clear): no record")
    clock = 5300
    window(mob, mob)
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("LOOT_CLOSED")
    clock = 5310
    A.CaptureRec.tracker:Flush(clock)
    eq(count(2589) - base2589, 0, "group, no line of any kind: not recorded")

    -- in a group: the player wins (their line after the clear, or before it)
    carded = {}
    clock = 5400
    window(mob, mob)
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    eq(count(2589) - base2589, 0, "group: the slot waits for the player's line")
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. cloth .. "x3.")
    A.Events.Dispatch("LOOT_CLOSED")
    eq(count(2589) - base2589, 1, "group, the player wins: one record")
    eq(db.loot[#db.loot].source, "mob", "...with the slot's source")
    eq(table.concat(carded, ","), "2589", "...and one card")
    clock = 5500
    window(mob, mob)
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. ore .. ".")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    A.Events.Dispatch("LOOT_CLOSED")
    eq(count(2770) - base2770, 1, "group, the player's line before the clear: one record")
    eq(table.concat(carded, ","), "2589,2770", "...and one more card")
    clock = 5510
    A.CaptureRec.tracker:Flush(clock)
    eq(count(2589) - base2589, 1, "group: flushing adds nothing twice")
    eq(count(2770) - base2770, 1, "group: ...nor the other")

    -- in a group, two slots of one item: one won by another player, one by the player
    clock = 5600
    base2589 = count(2589)
    carded = {}
    slotsData = { { link = cloth, qty = 3, guid = mob }, { link = cloth, qty = 3, guid = mob } }
    A.CaptureRec.Reset()
    A.Events.Dispatch("LOOT_READY")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("CHAT_MSG_LOOT", "Bob receives loot: " .. cloth .. "x3.")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. cloth .. "x3.")
    A.Events.Dispatch("LOOT_CLOSED")
    eq(count(2589) - base2589, 1, "group, two like slots, one each: only the player's is recorded")
    eq(#carded, 1, "...and one card")

    -- the player's line after the window: the chat fallback still records the loot, once
    clock = 5700
    base2589 = count(2589)
    window(mob, mob)
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
    A.Events.Dispatch("LOOT_CLOSED")
    clock = 5710
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. cloth .. "x3.")
    clock = 5714
    timers[#timers]()
    eq(count(2589) - base2589, 1, "group, the player's line comes late: the chat fallback records it once")

    IsInGroup, A.Alerts.OnLoot, C_Timer = nil, realOnLoot, realTimer
  end
  -- LOOT_READY and LOOT_OPENED of one window scan the slots once; either alone still records the loot
  do
    local scans = 0
    function GetLootSlotType() scans = scans + 1; return 1 end
    -- (the other-gold recorder reads the slots on LOOT_OPENED itself, so both runs include its share)
    A.CaptureRec.Reset()
    A.Events.Dispatch("LOOT_READY"); A.Events.Dispatch("LOOT_OPENED")
    local both = scans
    A.Events.Dispatch("LOOT_CLOSED"); scans = 0
    A.Events.Dispatch("LOOT_OPENED")
    eq(both, scans, "READY then OPENED scans the slots once, as OPENED alone does")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    eq(db.loot[#db.loot].itemID, 2770, "OPENED alone: loot recorded")
    A.Events.Dispatch("LOOT_CLOSED"); scans = 0
    A.Events.Dispatch("LOOT_READY")
    eq(scans, #slotsData, "READY alone: slots scanned")
    slotsData[3] = { link = link(2840, "Copper Bar"), qty = 1, guid = "GameObject-0-1-2" }
    A.Events.Dispatch("LOOT_OPENED")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 3)
    eq(db.loot[#db.loot].itemID, 2840, "a window that grew between the events is scanned again")
    slotsData[3] = nil
    A.Events.Dispatch("LOOT_CLOSED")
  end
  do -- FAL-506: a loot window of a kill or a gather remembers where the player stood, for its place
    local saved = { GetRealZoneText, GetSubZoneText, C_Map, IsInInstance, issecretvalue, GetItemInfoInstant }
    local P = A.PlacePoints
    local mapID, pos = 1429, { 0.42, 0.65 }
    function GetRealZoneText() return "Elwynn Forest" end
    function GetSubZoneText() return "Goldshire" end
    C_Map = { GetBestMapForUnit = function() return mapID end,
      GetPlayerMapPosition = function() return pos and { GetXY = function() return pos[1], pos[2] end } or nil end }
    function IsInInstance() return false end
    local function window(guid, itemID)
      slotsData = { { link = link(itemID, "Thing"), qty = 1, guid = guid } }
      A.CaptureRec.Reset()
      A.Events.Dispatch("LOOT_READY")
      A.Events.Dispatch("LOOT_CLOSED")
    end
    db.placePoints = {}
    window("Creature-0-1-2-3-4-5", 2589)
    local m, x, y = P.Get(db, "Elwynn Forest", "Goldshire")
    eq(m == 1429 and x == 0.42 and y == 0.65, true, "a kill's loot window stores the spot of its place")
    pos = { 0.6, 0.2 }
    function GetItemInfoInstant() return 2770, nil, nil, nil, nil, 7, 7 end -- ore
    window("GameObject-0-1-2", 2770)
    eq(select(2, P.Count(db)), 2, "a gather's window stores another spot")
    pos = { 0.9, 0.9 }
    function GetItemInfoInstant() return nil end
    window("Item-0-1-2", 4338)
    window("GameObject-0-1-2", 4338)
    eq(select(2, P.Count(db)), 2, "a window of a container item or a plain node stores no spot")
    pos = { 0.9, 0.9 }
    function IsInInstance() return true end
    window("Creature-0-1-2-3-4-5", 2589)
    eq(select(2, P.Count(db)), 2, "nothing is stored inside an instance")
    function IsInInstance() return false end
    pos = nil
    window("Creature-0-1-2-3-4-5", 2589)
    eq(select(2, P.Count(db)), 2, "a client with no position stores nothing")
    pos = { 0, 0 }
    window("Creature-0-1-2-3-4-5", 2589)
    eq(select(2, P.Count(db)), 2, "the client's 0, 0 (no position) stores nothing")
    pos = { 0.9, 0.9 }
    mapID = nil
    window("Creature-0-1-2-3-4-5", 2589)
    eq(select(2, P.Count(db)), 2, "no map stores nothing")
    mapID = 1429
    function issecretvalue(v) return v == 0.9 end
    window("Creature-0-1-2-3-4-5", 2589)
    eq(select(2, P.Count(db)), 2, "a secret position stores nothing")
    issecretvalue = saved[5]
    C_Map = { GetBestMapForUnit = function() error("poisoned") end }
    eq(pcall(window, "Creature-0-1-2-3-4-5", 2589), true, "a failing map call does not break the loot window")
    C_Map = nil
    eq(pcall(window, "Creature-0-1-2-3-4-5", 2589), true, "no C_Map does not break the loot window")
    function GetRealZoneText() return nil end
    C_Map = { GetBestMapForUnit = function() return 1429 end, GetPlayerMapPosition = function() return { GetXY = function() return 0.1, 0.1 end } end }
    window("Creature-0-1-2-3-4-5", 2589)
    eq(select(2, P.Count(db)), 2, "no zone name stores nothing")
    GetRealZoneText, GetSubZoneText, C_Map, IsInInstance, issecretvalue, GetItemInfoInstant = unpack(saved, 1, 6)
    slotsData = { { link = link(2589, "Linen Cloth"), qty = 3, guid = "Creature-0-1-2-3-4-5" } }
  end
  GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists = nil, nil, nil, nil, nil, nil

  -- ## Loot: 90-day cap archives like other
  fresh(); db = A.DB.Get()
  db.loot = { { t = NOW - 100 * DAY, char = CHAR, itemID = 1, qty = 1, source = "mob" },
    { t = NOW - 91 * DAY, char = CHAR, itemID = 2, qty = 1, source = "mob" },
    { t = NOW - 89 * DAY, char = CHAR, itemID = 3, qty = 1, source = "mob" } }
  local v = A.Data.version
  eq(L.Prune(db, NOW), 2, "two old loot records archived")
  eq(A.Data.version > v, true, "archiving loot refreshes the views")
  eq(#db.loot, 1, "one loot record stays live"); eq(db.loot[1].itemID, 3, "the recent one stays")
  eq(#A.Archive.LootList(db), 3, "archived loot stays queryable")
  eq(A.Archive.Counts(db).loot, 2, "archive counts loot")
  eq(L.Prune(db, NOW), 0, "prune is idempotent")
  v = A.Data.version
  eq(A.Archive.Restore(db).loot, 2, "restore counts the loot it moves")
  eq(A.Data.version > v, true, "restoring loot alone refreshes the views")
  eq(#db.loot, 3, "restore brings loot back")
  eq(L.Prune({}, NOW), 0, "no loot list")

  -- ## Sessions
  fresh(); db = A.DB.Get()
  local s1 = S.Start(db, CHAR, 1000, "Elwynn Forest")
  eq(#db.sessions, 1, "session started"); eq(s1.start, 1000, "session start"); eq(s1.zones[1], "Elwynn Forest", "first zone")
  eq(S.AddZone(s1, "Elwynn Forest"), false, "duplicate zone"); eq(S.AddZone(s1, ""), false, "empty zone"); eq(S.AddZone(s1, nil), false, "nil zone")
  for i = 1, 10 do S.AddZone(s1, "Zone " .. i) end
  eq(#s1.zones, S.MAX_ZONES, "zones are capped")
  S.Touch(s1, 1500); S.Stop(s1, 2000)
  eq(s1.stop, 2000, "session stop"); S.Stop(s1, 3000); eq(s1.stop, 2000, "stop is final")
  local s2 = S.Start(db, CHAR, 2060, "Westfall") -- a reload: same character within RESUME
  eq(s2 == s1, true, "reload continues the session"); eq(s2.stop, nil, "continued session is open")
  eq(#db.sessions, 1, "no new session for a reload")
  S.Stop(s2, 2100)
  local s3 = S.Start(db, CHAR, 2100 + S.RESUME + 1, "Duskwood")
  eq(s3 ~= s1 and #db.sessions == 2, true, "a later login is a new session")
  S.Touch(s3, 5000) -- crash: no stop
  local s4 = S.Start(db, "Other-Realm-Horde", 9000, "Orgrimmar")
  eq(s3.stop, 5000, "a crashed session ends when last seen"); eq(#db.sessions, 3, "another character is its own session")
  S.SetPlayed(s4, 3600, 12); eq(s4.played, 3600, "played total"); eq(s4.playedLevel, 12, "played level")
  S.SetPlayed(s4, "x", nil); eq(s4.played, 3600, "bad played ignored"); S.SetPlayed(nil, 1, 1)
  for i = 1, S.MAX_KEEP + 5 do S.Start(db, "Bulk-" .. i, 20000 + i * 1000, nil) end
  eq(#db.sessions, S.MAX_KEEP, "sessions are capped")

  -- ## Gold per hour
  fresh(); db = A.DB.Get()
  local T0 = NOW - 10 * 3600
  local sess = { start = T0, stop = T0 + 2 * 3600, char = CHAR, zones = { "Barrens" } }
  db.sessions = { sess }
  db.other = {
    { kind = "loot", amount = 10000, t = T0 + 100, char = CHAR },
    { kind = "loot", amount = 5000, t = T0 + 3600, char = CHAR },
    { kind = "loot", amount = 99999, t = T0 + 3 * 3600, char = CHAR }, -- after the session
    { kind = "loot", amount = 77777, t = T0 + 100, char = "Else-Realm-Alliance" }, -- another character
    { kind = "repair", amount = -3000, t = T0 + 7000, char = CHAR },
    { kind = "vendor", amount = 4000, t = T0 + 200, char = CHAR }, -- not looted gold
  }
  db.loot = { { t = T0 + 50, char = CHAR, itemID = 1, qty = 4 }, { t = T0 + 60, char = CHAR, itemID = 2, qty = 1 },
    { t = T0 + 70, char = CHAR, itemID = 3, qty = 5 }, -- no price: counted as an item, worth nothing
    { t = T0 - 5, char = CHAR, itemID = 1, qty = 100 },
    { t = T0 + 80, char = CHAR, itemID = 2, qty = 3, source = "item" } } -- disenchanted or opened: the input was counted
  local prices = { [1] = 1000, [2] = 20000 }
  local r = S.GoldPerHour(db, sess, function(i) return prices[i] end, NOW)
  eq(r.gold, 15000, "looted gold"); eq(r.itemValue, 24000, "item value at market"); eq(r.repairs, 3000, "repairs")
  eq(r.items, 10, "items looted"); near(r.hours, 2, "hours"); eq(r.net, 36000, "net"); near(r.gph, 18000, "gold per hour")
  local r0 = S.GoldPerHour(db, { start = T0, stop = T0 + 10, char = CHAR }, function() return 1 end, NOW)
  eq(r0.gph, nil, "no rate under a minute")
  local rz = S.GoldPerHour(db, { start = T0, stop = T0, char = CHAR }, function() return 1 end, NOW)
  eq(rz.gph, nil, "zero length session: no division by zero"); eq(rz.hours, 0, "zero hours")
  local ropen = S.GoldPerHour(db, { start = NOW - 3600, char = CHAR }, function() return 1 end, NOW)
  near(ropen.hours, 1, "an open session runs to now")
  local rp = S.GoldPerHour(db, sess, function() error("boom") end, NOW)
  eq(rp.itemValue, 0, "a failing price function is a missing price")
  db.other[#db.other + 1] = { kind = "loot", amount = 1, t = T0 + 5, char = CHAR }
  local rows = S.Rows(db, 10, function(i) return prices[i] end, NOW)
  eq(#rows, 1, "one session row"); eq(rows[1].zones, "Barrens", "row zones"); eq(rows[1].open, false, "row closed")
  for i = 1, 12 do db.sessions[#db.sessions + 1] = { start = T0 + i, stop = T0 + i + 100, char = "Z", zones = {} } end
  rows = S.Rows(db, 10, function() return nil end, NOW)
  eq(#rows, 10, "last 10 sessions"); eq(rows[1].start, T0 + 12, "newest first")
  eq(#S.Rows({}, 10, nil, NOW), 0, "no sessions")
  eq(S.DefaultPrice(999999), nil, "default price: unknown item")

  -- ## Sessions through the events
  fresh(); db = A.DB.Get()
  function GetRealZoneText() return "Durotar" end
  A.CaptureRec.Reset()
  A.Events.Dispatch("PLAYER_ENTERING_WORLD")
  local live = A.CaptureRec.Session()
  eq(live ~= nil and live.zones[1], "Durotar", "session starts at login with its zone")
  eq(#db.sessions, 1, "one session")
  function GetRealZoneText() return "Orgrimmar" end
  A.Events.Dispatch("ZONE_CHANGED_NEW_AREA")
  A.Events.Dispatch("PLAYER_ENTERING_WORLD") -- a loading screen is not a new session
  eq(#db.sessions, 1, "loading screens do not start sessions"); eq(#live.zones, 2, "zone change adds the zone")
  A.Events.Dispatch("TIME_PLAYED_MSG", 5, 1)
  eq(live.played, nil, "played: an unrequested reply is not stored")
  A.Events.Dispatch("PLAYER_LOGOUT")
  eq(live.stop, NOW, "logout stops the session")
  -- only the reply to our own request is stored (FAL-309)
  local timers, asked, realAfter, realReq = {}, 0, C_Timer, RequestTimePlayed
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  function RequestTimePlayed() asked = asked + 1 end
  A.CaptureRec.Reset(); db.sessions = {}
  A.Events.Dispatch("PLAYER_ENTERING_WORLD")
  local s5 = A.CaptureRec.Session()
  A.Events.Dispatch("TIME_PLAYED_MSG", 111, 5)
  eq(s5.played, nil, "played: a reply nobody asked for is ignored")
  timers[1]() -- the 8 s request
  eq(asked, 1, "played: one request")
  A.Events.Dispatch("TIME_PLAYED_MSG", 7200, 600)
  eq(s5.played, 7200, "played: the reply to our request is stored")
  A.Events.Dispatch("TIME_PLAYED_MSG", 9999, 700)
  eq(s5.played, 7200, "played: a later /played does not overwrite it")
  eq(s5.playedLevel, 600, "played: nor the level")
  -- our request goes out, no reply comes; the player's /played 16 s later is not ours
  A.CaptureRec.Reset(); db.sessions = {}; timers = {}
  A.Events.Dispatch("PLAYER_ENTERING_WORLD")
  local s6 = A.CaptureRec.Session()
  timers[1]() -- the request
  eq(asked, 2, "played: the second session asks once")
  local realTime = time
  function time() return NOW + 16 end
  A.Events.Dispatch("TIME_PLAYED_MSG", 9999, 700)
  time = realTime
  eq(s6.played, nil, "played: a reply after the 15 s window is not ours")
  C_Timer, RequestTimePlayed = realAfter, realReq
  GetRealZoneText = nil

  -- ## Crafts: pure
  local before = { [10] = 5, [20] = 3, [30] = 1 }
  local after = { [10] = 3, [20] = 3, [40] = 2 }
  local gained, spent = C.DiffBags(before, after)
  eq(#gained, 1, "one item gained"); eq(gained[1][1], 40, "gained item"); eq(gained[1][2], 2, "gained qty")
  eq(#spent, 2, "two reagents spent"); eq(spent[1][1], 10, "biggest spend first"); eq(spent[1][2], 2, "spent qty"); eq(spent[2][1], 30, "second reagent")
  eq(#C.DiffBags(nil, nil), 0, "nil bags")
  local cr = C.Record(CHAR, 555, { 40, 2 }, { { 10, 2 }, { 20, 0 }, { "x", 1 } }, 99)
  eq(cr.itemID, 40, "craft item"); eq(cr.qty, 2, "craft qty"); eq(#cr.reagents, 1, "bad reagents dropped"); eq(cr.recipeID, 555, "craft recipe")
  eq(C.Record(CHAR, 1, nil, {}, 1), nil, "no output no craft"); eq(C.Record(CHAR, 1, { 5 }, {}, 1).qty, 1, "qty defaults to 1")
  fresh(); db = A.DB.Get()
  eq(C.CostOf(40, db, function() return 100 end), nil, "no crafts no cost")
  C.Add(db, C.Record(CHAR, 555, { 40, 2 }, { { 10, 4 }, { 20, 2 } }, 1))   -- 2 units cost 4*100 + 2*50 = 500
  C.Add(db, C.Record(CHAR, 555, { 40, 1 }, { { 10, 2 }, { 20, 1 } }, 2))   -- 1 unit costs 250
  local price = { [10] = 100, [20] = 50 }
  near(C.CostOf(40, db, function(i) return price[i] end), 250, "average reagent cost per unit")
  eq(C.CostOf(41, db, function(i) return price[i] end), nil, "other item: no cost")
  price[20] = nil
  eq(C.CostOf(40, db, function(i) return price[i] end), nil, "a missing reagent price gives no cost")
  C.Add(db, C.Record(CHAR, 555, { 40, 1 }, { { 10, 1 } }, 3))
  near(C.CostOf(40, db, function(i) return price[i] end), 100, "crafts with unknown prices are left out")
  for i = 1, C.MAX_KEEP + 3 do C.Add(db, C.Record(CHAR, 1, { 1, 1 }, {}, i)) end
  eq(#db.crafts, C.MAX_KEEP, "crafts are capped")

  -- ## Crafts: recorder
  fresh(); db = A.DB.Get()
  A.CaptureRec.Reset()
  local sch = { outputItemID = 40, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
    { reagents = { { itemID = 10 } }, quantityRequired = 2, reagentType = 1 } } }
  C_TradeSkillUI = { GetRecipeSchematic = function(id) return id == 555 and sch or nil end,
    GetRecipeInfo = function(id) return (id == 555 or id == 556) and { learned = true } or nil end }
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 555)
  eq(#db.crafts, 0, "no craft while the profession window is closed")
  A.Events.Dispatch("TRADE_SKILL_SHOW")
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "party1", "guid", 555)
  eq(#db.crafts, 0, "other units ignored")
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 999)
  eq(#db.crafts, 0, "not a recipe")
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 555)
  eq(#db.crafts, 1, "craft recorded from the schematic")
  eq(db.crafts[1].itemID, 40, "craft output"); eq(db.crafts[1].reagents[1][1], 10, "craft reagent"); eq(db.crafts[1].reagents[1][2], 2, "craft reagent qty")
  eq(db.crafts[1].recipeID, 555, "craft recipe id"); eq(db.crafts[1].char, CHAR, "craft char")
  -- no schematic: the bag difference
  local bag = { [10] = 5 }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and 1 or 0 end,
    GetContainerItemInfo = function(b, s) return { itemID = 10, stackCount = bag[10] } end }
  C_TradeSkillUI.GetRecipeSchematic = function() return nil end
  local bagItem = { itemID = 10, stackCount = 5 }
  C_Container.GetContainerItemInfo = function() return bagItem end
  A.Events.Dispatch("UNIT_SPELLCAST_START", "player", "guid", 556)
  A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 556)
  eq(#db.crafts, 1, "bag diff waits for the bags")
  bagItem = { itemID = 10, stackCount = 3 }
  A.Events.Dispatch("BAG_UPDATE_DELAYED")
  eq(#db.crafts, 1, "nothing gained: no craft")
  -- a known recipe is recorded from its reagents: the bags are not read at all
  do
    local reads = 0
    C_Container = { GetContainerNumSlots = function() return 3 end,
      GetContainerItemInfo = function() reads = reads + 1; return { itemID = 10, stackCount = 5 } end }
    C_TradeSkillUI = { GetRecipeSchematic = function(id) return id == 555 and sch or nil end,
      GetRecipeInfo = function() return { learned = true } end }
    A.Events.Dispatch("TRADE_SKILL_SHOW")
    local n = #db.crafts
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "target", "guid", 555)
    A.Events.Dispatch("UNIT_SPELLCAST_START", "player", "guid", 555)
    A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 555)
    eq(#db.crafts, n + 1, "known recipe: craft recorded from the schematic")
    eq(reads, 0, "known recipe: no bag snapshot")
    -- a failed cast, then the recipe changes on a rescan: the next cast records the new reagents
    local n2 = #db.crafts
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "target", "guid", 555)
    A.Events.Dispatch("UNIT_SPELLCAST_FAILED", "player", "guid", 555)
    local sch2 = { outputItemID = 40, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = {
      { reagents = { { itemID = 10 } }, quantityRequired = 3, reagentType = 1 } } }
    C_TradeSkillUI.GetRecipeSchematic = function(id) return id == 555 and sch2 or nil end
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "target", "guid", 555)
    A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 555)
    eq(#db.crafts, n2 + 1, "after a failed cast: craft recorded")
    eq(db.crafts[#db.crafts].reagents[1][2], 3, "after a failed cast: the changed recipe's reagents are used")
    C_TradeSkillUI.GetRecipeSchematic = function() return nil end
    -- an unknown recipe still takes its snapshot on SENT alone (bag diff after the cast)
    C_TradeSkillUI.GetRecipeSchematic = function() return nil end
    local bagItem = { itemID = 10, stackCount = 5 }
    C_Container.GetContainerItemInfo = function() reads = reads + 1; return bagItem end
    A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", "target", "guid", 556)
    eq(reads > 0, true, "unknown recipe: bags read before the cast")
    bagItem = { itemID = 10, stackCount = 5 }
    A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", 556)
    bagItem = { itemID = 10, stackCount = 3 }
    A.Events.Dispatch("BAG_UPDATE_DELAYED")
    eq(#db.crafts, n + 2, "unknown recipe, nothing gained: no craft")
  end
  C_Container, C_TradeSkillUI = nil, nil
  A.Events.Dispatch("TRADE_SKILL_CLOSE")

  -- ## Own-auction snapshot
  local owned = { { auctionID = 5, itemKey = { itemID = 10, itemLevel = 33, itemSuffix = 7 }, itemLink = "|Hitem:10::::::7|h[Ten]|h",
      quantity = 3, buyoutAmount = 900, timeLeftSeconds = 7200, status = 0 },
    { auctionID = 6, itemKey = { itemID = 11 }, quantity = 1, buyoutAmount = 50, timeLeftSeconds = 100, status = 1, bidder = "Bidder-1" }, "junk" }
  local snap = OW.Snapshot(owned)
  eq(#snap, 2, "junk entries skipped"); eq(snap[1].itemID, 10, "snapshot item"); eq(snap[1].qty, 3, "snapshot qty"); eq(snap[1].buyout, 900, "snapshot buyout")
  eq(snap[1].timeLeftSeconds, 7200, "snapshot time left"); eq(snap[2].status, 1, "snapshot status"); eq(snap[1].auctionID, 5, "snapshot auction id")
  eq(snap[1].ilvl, 33, "snapshot item level"); eq(snap[1].suffix, 7, "snapshot suffix")
  eq(snap[1].link, "|Hitem:10::::::7|h[Ten]|h", "snapshot link"); eq(snap[1].bid, nil, "no bid")
  eq(snap[2].bid, true, "an auction with a bidder has a bid"); eq(snap[2].ilvl, nil, "no item level when the key has none")
  eq(#OW.Snapshot(nil), 0, "nil owned list")
  fresh(); db = A.DB.Get()
  OW.Store(db, CHAR, owned, 100); OW.Store(db, CHAR, { owned[2] }, 200)
  eq(db.owned[CHAR].t, 200, "snapshot time"); eq(#db.owned[CHAR].list, 1, "the new snapshot replaces the old one")
  C_AuctionHouse = { GetOwnedAuctions = function() return owned end }
  A.Events.Dispatch("OWNED_AUCTIONS_UPDATED")
  eq(#db.owned[CHAR].list, 2, "OWNED_AUCTIONS_UPDATED stores the snapshot"); eq(db.owned[CHAR].t, NOW, "stored at the event time")
  C_AuctionHouse = nil
  A.Events.Dispatch("OWNED_AUCTIONS_UPDATED") -- missing API: no error

  -- ## Saved data: new lists are filled in, repaired and kept
  AHLEDGER_DB = { version = 1, nextId = 1, postings = {}, sales = {}, purchases = {}, failures = {}, settings = {} }
  A.DB.Init()
  db = A.DB.Get()
  eq(type(db.loot) == "table" and type(db.sessions) == "table" and type(db.crafts) == "table" and type(db.owned) == "table", true, "old data gets the new lists")
  fresh(); db = A.DB.Get()
  db.gold["Aldric Stonehand-Normal-Alliance"] = { [1] = 5 }
  db.sessions = { { start = 1, char = "Aldric-Stonehand", zones = {} } }
  db.owned["Aldric-Stonehand"] = { t = 5, list = {} }
  db.owned["Aldric Stonehand-Normal-Alliance"] = { t = 9, list = { { auctionID = 1 } } }
  db.classes = { ["Aldric-Stonehand"] = "MAGE" }
  A.DB.RepairKeys(db)
  eq(db.sessions[1].char, "Aldric Stonehand-Normal-Alliance", "session character repaired")
  eq(db.owned["Aldric-Stonehand"], nil, "bad owned key merged"); eq(#db.owned["Aldric Stonehand-Normal-Alliance"].list, 1, "newer owned snapshot kept")
  eq(db.classes["Aldric-Stonehand"], nil, "bad classes key merged")
  eq(db.classes["Aldric Stonehand-Normal-Alliance"], "MAGE", "the class moves to the repaired name")
  -- what each character can offer as a service (FAL-523) follows the character's key, and survives an erase or import
  db.serviceSpells = { ["Aldric-Stonehand"] = { [10140] = true }, ["Aldric Stonehand-Normal-Alliance"] = { [11416] = true } }
  db.lockpicking = { ["Aldric-Stonehand"] = 140, ["Aldric Stonehand-Normal-Alliance"] = 90 }
  A.DB.RepairKeys(db)
  local good = "Aldric Stonehand-Normal-Alliance"
  eq(db.serviceSpells["Aldric-Stonehand"], nil, "bad serviceSpells key merged")
  eq(db.serviceSpells[good][10140] and db.serviceSpells[good][11416], true, "...the spells of both keys kept")
  eq(db.lockpicking["Aldric-Stonehand"], nil, "bad lockpicking key merged"); eq(db.lockpicking[good], 140, "...the higher skill kept")
  A.DB.EraseRecords(); db = A.DB.Get()
  eq(db.serviceSpells[good][11416], true, "erasing records keeps the known service spells"); eq(db.lockpicking[good], 140, "...and the skill")
  A.DB.ApplyData({ version = 2, sales = {}, nextId = 1 }); db = A.DB.Get()
  eq(db.serviceSpells[good][11416], true, "an import keeps the known service spells"); eq(db.lockpicking[good], 140, "...and the skill")
  fresh(); db = A.DB.Get()
  eq(type(db.serviceSpells) == "table" and type(db.lockpicking) == "table", true, "new saves have the service tables")

  -- ## Respec
  local rt = O.NewRespecTracker()
  eq(rt:Money(-500, 10), nil, "no respec without the confirm")
  rt:Confirm(5000, 10)
  eq(rt:Money(-300, 12), nil, "another cost is not the respec")
  local rr = rt:Money(-5000, 60)
  eq(rr[1].kind, "respec", "respec kind"); eq(rr[1].amount, -5000, "respec amount"); eq(rr[1].source, "Talent respec", "respec source")
  eq(rt:Money(-5000, 61), nil, "recorded once")
  rt:Confirm(5000, 10)
  eq(rt:Money(-5000, 10 + O.RESPEC_WINDOW + 1), nil, "the dialog expired")
  rt:Confirm(nil, 100)
  eq(rt:Money(100, 101), nil, "a gain is not a respec")
  eq(rt:Money(-777, 101)[1].amount, -777, "unknown cost: the next drop counts")
  rt:Confirm(nil, 100)
  eq(rt:Money(-777, 100 + O.RESPEC_BLIND + 1), nil, "unknown cost: short window")
  eq(O.KIND_LABEL.respec, "Respecs", "respec has a label")
  -- through the events
  fresh(); db = A.DB.Get()
  local money = 100000
  function GetMoney() return money end
  A.Events.Dispatch("PLAYER_LOGIN")
  clock = 5000
  A.Events.Dispatch("CONFIRM_TALENT_WIPE", 20000, "x")
  money = 80000
  A.Events.Dispatch("PLAYER_MONEY")
  eq(#db.other, 1, "respec recorded"); eq(db.other[1].kind, "respec", "recorded kind"); eq(db.other[1].amount, -20000, "recorded amount")
  A.Events.Dispatch("CONFIRM_TALENT_WIPE", "SECRET")
  money = 70000
  A.Events.Dispatch("PLAYER_MONEY")
  eq(#db.other, 2, "a non-number cost is treated as unknown")
  GetMoney, GetTime = nil, nil

  -- ## Riding
  eq(O.TrainerSource("Apprentice Riding"), "Riding", "riding skill label")
  eq(O.TrainerSource("Expert Riding"), "Riding", "expert riding label")
  eq(O.TrainerSource("Fireball"), "Fireball", "other trainer service keeps its name")
  eq(O.TrainerSource(nil), nil, "nil service"); eq(O.TrainerSource(""), nil, "empty service")
  issecretvalue = function(v) return v == "SECRET" end
  eq(O.TrainerSource("SECRET"), nil, "secret service name")
  issecretvalue = realSecret
  local TR = A.OtherGold.trainer
  TR:Declare(O.TrainerSource("Journeyman Riding"), 40000, 1)
  eq(TR:Money(-40000, 2)[1].source, "Riding", "trainer record source is Riding")

  -- ## FAL-289: gather kind, loot zone and GUID, trade service tag
  do
    -- GatherKind: first match wins (fishing, cast, container, item class)
    eq(L.GatherKind({ fishing = true, cast = "skin", source = "container" }), "fish", "fishing beats a cast")
    eq(L.GatherKind({ cast = "ore", source = "container", classID = 7, subclassID = 9 }), "ore", "a cast beats a container and the class")
    eq(L.GatherKind({ source = "container", classID = 7, subclassID = 9 }), "chest", "a container beats the item class")
    eq(L.GatherKind({ source = "node", classID = 7, subclassID = 9 }), "herb", "trade goods herb")
    eq(L.GatherKind({ classID = 7, subclassID = 7 }), "ore", "trade goods metal and stone")
    eq(L.GatherKind({ source = "mob", classID = 7, subclassID = 5 }), "cloth", "trade goods cloth")
    eq(L.GatherKind({ classID = 7, subclassID = 6 }), nil, "leather is no gather kind")
    eq(L.GatherKind({ classID = 2, subclassID = 9 }), nil, "another item class with an herb subclass number")
    eq(L.GatherKind({ source = "mob" }), nil, "nothing known")
    eq(L.GatherKind({}), nil, "empty context"); eq(L.GatherKind(nil), nil, "no context")
    -- GatherCast: by ID, else by the name of a reference ID
    eq(L.GatherCast(8618), "skin", "skinning rank id"); eq(L.GatherCast(2366), "herb", "herb gathering id")
    eq(L.GatherCast(10248), "ore", "mining rank id"); eq(L.GatherCast(7731), "fish", "fishing rank id")
    eq(L.GatherCast(133), nil, "other spell"); eq(L.GatherCast("x"), nil, "non-number spell")
    local gnames = { [8613] = "Skinning", [2366] = "Herb Gathering", [2575] = "Mining", [7620] = "Fishing",
      [99991] = "Skinning", [99992] = "Frostbolt" }
    local function gname(id) return gnames[id] end
    eq(L.GatherCast(99991, gname), "skin", "rank id not in the list matches by name")
    eq(L.GatherCast(99992, gname), nil, "other name is no gather")
    eq(L.GatherCast(99991, function() return nil end), nil, "unknown names")
    eq(L.GatherCast(99991), nil, "no name lookup, unknown id")
    -- RecentCast: only within the window before now
    local lc = { kind = "herb", t = 100 }
    eq(L.RecentCast(lc, 100), "herb", "same moment"); eq(L.RecentCast(lc, 100 + L.GATHER_WINDOW), "herb", "edge of the window")
    eq(L.RecentCast(lc, 100 + L.GATHER_WINDOW + 0.5), nil, "cast older than the window ignored")
    eq(L.RecentCast(lc, 99), nil, "cast in the future ignored"); eq(L.RecentCast(nil, 100), nil, "no cast")

    -- tracker carries the extra fields on both paths; none when unset
    local xt = L.NewTracker()
    local xr = xt:Slot(5, 2, "mob", "Wolf", 10, { zone = "Z", subzone = "S", guid = "Creature-0-1", gather = "skin" })
    eq(xr.zone, "Z", "slot zone"); eq(xr.subzone, "S", "slot subzone"); eq(xr.guid, "Creature-0-1", "slot guid"); eq(xr.gather, "skin", "slot gather")
    xr = xt:Slot(6, 1, "mob", nil, 10, { zone = "Z" })
    eq(xr.zone, "Z", "partial extra"); eq(xr.guid, nil, "no guid stored"); eq(xr.gather, nil, "no gather stored")
    xr = xt:Slot(7, 1, nil, nil, 10)
    eq(xr.zone, nil, "no extra, no zone")
    xt:Chat(8, 1, nil, nil, 20, { zone = "Q", gather = "herb" })
    xr = xt:Flush(30)[1]
    eq(xr.zone, "Q", "chat fallback zone"); eq(xr.gather, "herb", "chat fallback gather"); eq(xr.guid, nil, "chat fallback has no guid")

    -- recorder through the events
    fresh()
    local clock = 5000
    local saved = { GetTime, GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists,
      GetRealZoneText, GetSubZoneText, IsFishingLoot, GetItemInfoInstant, GetSpellInfo }
    function GetTime() return clock end
    local win, zone, sub, fishing, classes = {}, "Elwynn Forest", "Goldshire", false, {}
    function GetNumLootItems() return #win end
    function GetLootSlotType() return 1 end
    function GetLootSlotLink(i) return win[i].link end
    function GetLootSlotInfo(i) return "icon", "name", win[i].qty or 1 end
    function GetLootSourceInfo(i) return win[i].guid, 1 end
    function UnitExists() return false end
    function GetRealZoneText() return zone end
    function GetSubZoneText() return sub end
    function IsFishingLoot() return fishing end
    function GetItemInfoInstant(id) local c = classes[id]; if c then return id, "t", "s", "", 0, c[1], c[2] end end
    function GetSpellInfo(id) return gnames[id] end
    local d = A.DB.Get()
    A.CaptureRec.Reset()
    local function loot(slots)
      win = slots
      A.Events.Dispatch("LOOT_READY")
      for i = 1, #slots do A.Events.Dispatch("LOOT_SLOT_CLEARED", i) end
      A.Events.Dispatch("LOOT_CLOSED")
      return d.loot[#d.loot]
    end
    local function cast(id) A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", id) end
    local function lastLoot(n) return d.loot[#d.loot - (n or 0)] end

    cast(8618); clock = clock + 1 -- Skinning, then the corpse loot of the same second or the next
    local rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.gather, "skin", "skin cast then loot: skin"); eq(rec.zone, "Elwynn Forest", "loot zone")
    eq(rec.subzone, "Goldshire", "loot subzone"); eq(rec.guid, "Creature-0-1-2-3-4-5", "loot source guid")
    eq(rec.source, "mob", "source still recorded")
    clock = clock + 10 -- the cast is older than the window
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.gather, nil, "stale cast: no gather kind"); eq(rec.zone, "Elwynn Forest", "zone without gather")
    classes[2589] = { 7, 5 }
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.gather, "cloth", "cloth by item class from a mob")
    classes[2447] = { 7, 9 }
    rec = loot({ { link = link(2447, "Peacebloom"), guid = "GameObject-0-1-2" } })
    eq(rec.gather, "herb", "herb by item class from a node, no cast")
    cast(2575); clock = clock + 1 -- a Mining cast beats the class
    rec = loot({ { link = link(2447, "Peacebloom"), guid = "GameObject-0-1-2" } })
    eq(rec.gather, "ore", "cast beats the item class")
    clock = clock + 10
    rec = loot({ { link = link(2000, "Strongbox"), guid = "GameObject-0-1-2" } })
    eq(rec.gather, nil, "node without class or cast: no gather kind")
    cast(99991); clock = clock + 1 -- a rank missing from the list, by name
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.gather, "skin", "gather cast matched by name")
    clock = clock + 10
    fishing = true
    rec = loot({ { link = link(6358, "Oily Blackmouth"), guid = "GameObject-0-1-2" } })
    eq(rec.gather, "fish", "fishing loot"); fishing = false
    -- a cast belongs to the first window that uses it
    clock = clock + 10
    cast(8618); clock = clock + 1
    rec = loot({ { link = link(3000, "Bone"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.gather, "skin", "first corpse after the cast: skin")
    clock = clock + 1 -- still inside Loot.GATHER_WINDOW of the cast
    rec = loot({ { link = link(3000, "Bone"), guid = "Creature-0-9-9-9-9-9" } })
    eq(rec.gather, nil, "another corpse inside the window of the same cast: no gather kind")
    -- a rescan of the same window (the slot count grew) keeps the cast
    clock = clock + 10
    A.CaptureRec.Reset()
    cast(2575); clock = clock + 1
    win = { { link = link(3000, "Bone"), guid = "GameObject-0-1-2" } }
    A.Events.Dispatch("LOOT_READY")
    win[2] = { link = link(3001, "Bone"), guid = "GameObject-0-1-2" }
    A.Events.Dispatch("LOOT_OPENED")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1); A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    A.Events.Dispatch("LOOT_CLOSED")
    eq(lastLoot(1).gather, "ore", "window rescan: first slot keeps the cast"); eq(lastLoot(0).gather, "ore", "window rescan: new slot has the cast")
    -- a herb or ore node takes its name from the target of the gather cast (UNIT_SPELLCAST_SENT); nothing else names a node
    local function sent(id, target) A.Events.Dispatch("UNIT_SPELLCAST_SENT", "player", target, "cast-guid", id) end
    clock = clock + 10
    A.CaptureRec.Reset()
    sent(2366, "Peacebloom"); clock = clock + 3; cast(2366); clock = clock + 1
    rec = loot({ { link = link(2447, "Peacebloom"), guid = "GameObject-0-1-2" } })
    eq(rec.source, "node", "a herb node"); eq(rec.sourceName, "Peacebloom", "the node is named by the cast's target")
    clock = clock + 10
    sent(2575, "Copper Vein"); cast(2575); clock = clock + 1
    win = { { link = link(2770, "Copper Ore"), guid = "GameObject-0-1-2" } }
    A.Events.Dispatch("LOOT_READY")
    win[2] = { link = link(2771, "Tin Ore"), guid = "GameObject-0-1-2" }
    A.Events.Dispatch("LOOT_OPENED")
    A.Events.Dispatch("LOOT_SLOT_CLEARED", 1); A.Events.Dispatch("LOOT_SLOT_CLEARED", 2)
    A.Events.Dispatch("LOOT_CLOSED")
    eq(lastLoot(1).sourceName, "Copper Vein", "a window rescan: the first slot keeps the node's name")
    eq(lastLoot(0).sourceName, "Copper Vein", "a window rescan: the new slot has it")
    clock = clock + 10
    cast(2366); clock = clock + 1 -- a cast with no target sent
    rec = loot({ { link = link(2447, "Peacebloom"), guid = "GameObject-0-1-2" } })
    eq(rec.sourceName, nil, "no target sent: the node has no name")
    clock = clock + 10
    sent(2366, "Peacebloom"); clock = clock + 60; cast(2366); clock = clock + 1 -- a target sent long before the cast succeeds
    rec = loot({ { link = link(2447, "Peacebloom"), guid = "GameObject-0-1-2" } })
    eq(rec.sourceName, nil, "a stale target is no node's name")
    clock = clock + 10
    sent(8618, "Boar"); cast(8618); clock = clock + 1 -- skinning: the corpse is named by the dead target, not the cast
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.sourceName, nil, "a skinning cast names no node")
    -- chat-only loot: the gather kind comes only from the window the line belongs to
    clock = clock + 10
    fishing = true
    rec = loot({ { link = link(6358, "Oily Blackmouth"), guid = "GameObject-0-1-2" } })
    eq(rec.gather, "fish", "fishing loot"); fishing = false
    A.CaptureRec.tracker:Flush(clock + 100)
    clock = clock + 1
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3001, "Roll") .. ".")
    clock = clock + 4
    eq(A.CaptureRec.tracker:Flush(clock)[1].gather, "fish", "chat line inside the window's tie keeps its gather kind")
    clock = clock + 1 -- 6 s after the window: past the tie, still inside the 30 s source rule
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3002, "Roll") .. ".")
    clock = clock + 4
    local late = A.CaptureRec.tracker:Flush(clock)[1]
    eq(late.itemID, 3002, "late chat line flushed"); eq(late.gather, nil, "chat line past the window's tie: no gather kind")
    eq(late.source, "node", "chat line past the tie still takes the 30 s source")
    classes[6358] = nil
    -- two slots of one window: one zone read, one gather decision per slot
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" }, { link = link(2447, "Peacebloom"), guid = "Creature-0-1-2-3-4-5" } })
    eq(lastLoot(1).gather, "cloth", "slot one of two"); eq(lastLoot(0).gather, "herb", "slot two of two")
    eq(lastLoot(1).guid, lastLoot(0).guid, "one corpse: same guid on both records")
    -- empty or unreadable zone text is not stored
    zone, sub = "", nil
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.zone, nil, "empty zone stored as nothing"); eq(rec.subzone, nil, "nil subzone stored as nothing")
    local realSecretX = issecretvalue
    zone, sub = "SECRET", "SECRET"
    issecretvalue = function(v) return v == "SECRET" end
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "SECRET" } })
    eq(rec.zone, nil, "secret zone not stored"); eq(rec.guid, nil, "secret guid not stored"); eq(rec.source, nil, "secret guid has no source kind")
    issecretvalue = realSecretX
    -- chat fallback: the zone at record time
    zone, sub = "Duskwood", "Darkshire"
    win = {}
    A.Events.Dispatch("CHAT_MSG_LOOT", "You receive loot: " .. link(3000, "Bone") .. ".")
    zone = "Westfall" -- moved before the flush
    clock = clock + 4
    local flushed = A.CaptureRec.tracker:Flush(clock) -- what the timer does
    eq(#flushed, 1, "chat-only loot flushed"); eq(flushed[1].zone, "Duskwood", "chat fallback zone read at record time")
    eq(flushed[1].subzone, "Darkshire", "chat fallback subzone"); eq(flushed[1].guid, nil, "chat fallback has no guid")
    -- FAL-71: the mob's level when the loot's corpse is the dead target, and whether the loot is in an instance
    local saved2 = { UnitExists, UnitIsDead, UnitName, UnitGUID, UnitLevel, IsInInstance }
    local tgt, inInst = { guid = "Creature-0-1-2-3-4-5", level = 31 }, false
    UnitExists = function() return true end
    UnitIsDead = function() return true end
    UnitName = function() return "Ridge Huntress" end
    UnitGUID = function() return tgt.guid end
    UnitLevel = function() return tgt.level end
    IsInInstance = function() return inInst end
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.sourceName, "Ridge Huntress", "target name on the mob loot"); eq(rec.level, 31, "the dead target's level")
    eq(rec.inst, nil, "open world: no instance flag")
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-7-7-7-7-7" } })
    eq(rec.level, nil, "another corpse than the target: no level")
    inInst, tgt.level = true, -1
    rec = loot({ { link = link(2589, "Linen Cloth"), guid = "Creature-0-1-2-3-4-5" } })
    eq(rec.inst, true, "instance loot flagged"); eq(rec.level, nil, "unknown level (skull) not stored")
    rec = loot({ { link = link(2447, "Peacebloom"), guid = "GameObject-0-1-2" } })
    eq(rec.level, nil, "a node has no level"); eq(rec.inst, true, "node loot in an instance flagged too")
    UnitExists, UnitIsDead, UnitName, UnitGUID, UnitLevel, IsInInstance = unpack(saved2, 1, 6)
    -- old and new records count together
    local oldRec = { t = NOW - 100, char = CHAR, itemID = 5, qty = 4, source = "mob" }
    local newRec = { t = NOW - 90, char = CHAR, itemID = 5, qty = 3, source = "mob", zone = "Z", subzone = "S", guid = "Creature-0-1", gather = "skin" }
    d.loot = { oldRec, newRec }
    local sres = S.GoldPerHour(d, { start = NOW - 200, stop = NOW, char = CHAR }, function() return 10 end, NOW)
    eq(sres.items, 7, "old and new loot records both count"); eq(sres.itemValue, 70, "old and new loot records both valued")
    eq(A.Loot.Prune(d, NOW), 0, "prune keeps recent records of both shapes"); eq(#d.loot, 2, "both records stay")
    GetTime, GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists,
      GetRealZoneText, GetSubZoneText, IsFishingLoot, GetItemInfoInstant, GetSpellInfo = unpack(saved, 1, 12)

    -- ## trade service: pure
    local snames = { [10059] = "Portal: Stormwind", [1804] = "Pick Lock", [698] = "Ritual of Summoning",
      [90001] = "Portal: Darnassus", [90002] = "Pick Lock", [90003] = "Ritual of Summoning", [90004] = "Teleport: Moonglade",
      [90005] = "Portal Master" }
    local function sname(id) return snames[id] end
    eq(O.ServiceCast(1804), "lockpick", "pick lock id"); eq(O.ServiceCast(698), "summon", "ritual of summoning id")
    eq(O.ServiceCast(10059), "portal", "portal id"); eq(O.ServiceCast(53142), "portal", "another portal id")
    eq(O.ServiceCast(90001, sname), "portal", "portal by the localized prefix")
    eq(O.ServiceCast(90002, sname), "lockpick", "lockpick rank by name"); eq(O.ServiceCast(90003, sname), "summon", "summon by name")
    eq(O.ServiceCast(90004, sname), nil, "teleport is no portal"); eq(O.ServiceCast(90005, sname), nil, "portal word without the colon")
    eq(O.ServiceCast(133, sname), nil, "other spell"); eq(O.ServiceCast(90001), nil, "unknown id without names")
    eq(O.ServiceCast(90001, function() return nil end), nil, "no names at all")
    local fw = { [10059] = "Portal\239\188\154Stormwind", [90001] = "Portal\239\188\154Darnassus", [90004] = "Teleport\239\188\154Moonglade" }
    eq(O.ServiceCast(90001, function(id) return fw[id] end), "portal", "fullwidth colon prefix")
    eq(O.ServiceCast(90004, function(id) return fw[id] end), nil, "fullwidth colon, other prefix")
    eq(O.TradeService(true, "portal"), "enchant", "enchant wins"); eq(O.TradeService(nil, "lockpick"), "lockpick", "cast service")
    eq(O.TradeService(nil, nil), nil, "no service")

    -- ## trade service: tracker
    local tt = O.NewTradeTracker()
    tt:Show("Bob"); tt:Money(0, 5000); tt:Enchant(); tt:Closed(10)
    local tr = tt:Complete(11)
    eq(tr[1].service, "enchant", "enchant trade tagged")
    tt:Show("Bob"); tt:Money(0, 5000); tt:Cast("lockpick", 20); tt:Closed(21)
    tr = tt:Complete(22)
    eq(tr[1].service, "lockpick", "cast during the trade tags it")
    tt:Show("Bob"); tt:Money(0, 5000); tt:Closed(30); tt:Cast("summon", 31)
    eq(tt:Complete(32)[1].service, "summon", "cast between close and complete tags it")
    tt:Show("Bob"); tt:Money(6000, 5000); tt:Complete(40); tt:Closed(40.1)
    local tagged = tt:Cast("portal", 45)
    eq(#tagged, 2, "cast after completion tags every record of the trade")
    tt:Show("Bob"); tt:Money(0, 7000)
    local rs = tt:Complete(100)
    eq(rs[1].service, nil, "no service stays nil")
    eq(tt:Cast("portal", 100 + O.SERVICE_WINDOW + 1), nil, "cast after the window tags nothing"); eq(rs[1].service, nil, "...and leaves service nil")
    eq(#tt:Cast("portal", 100 + O.SERVICE_WINDOW), 1, "cast at the edge of the window counts"); eq(rs[1].service, "portal", "tagged at the edge")
    eq(tt:Cast("lockpick", 110), nil, "first service wins"); eq(rs[1].service, "portal", "first service kept")
    local tt2 = O.NewTradeTracker()
    eq(tt2:Cast("portal", 1), nil, "cast with no trade")
    tt2:Show("Amy"); tt2:Money(0, 300); tt2:Complete(200); tt2:Show("Zed"); tt2:Money(0, 400); tt2:Cast("summon", 205)
    eq(tt2:Complete(206)[1].service, "summon", "a cast during a new trade belongs to it")
    eq(tt2.last.recs[1].amount, 400, "last completed trade is the new one")
    -- a cancelled trade after a completed one does not take the completed one's service
    local tt3 = O.NewTradeTracker()
    tt3:Show("Ann"); tt3:Money(0, 5000)
    local ar = tt3:Complete(300); tt3:Closed(300.1)
    tt3:Show("Ben"); tt3:Money(0, 700); tt3:Closed(305) -- cancelled: never completes
    eq(#tt3:Cast("portal", 308), 1, "cast after a cancelled trade tags the completed one"); eq(ar[1].service, "portal", "completed trade tagged")
    -- ...unless that closed trade does complete: the cast was its own
    local tt4 = O.NewTradeTracker()
    tt4:Show("Ann"); tt4:Money(0, 5000)
    local ar4 = tt4:Complete(400); tt4:Closed(400.1)
    tt4:Show("Ben"); tt4:Money(0, 700); tt4:Closed(405)
    tt4:Cast("summon", 405.5)
    eq(ar4[1].service, "summon", "tagged while the closed trade is unresolved")
    local br4 = tt4:Complete(406)
    eq(br4[1].service, "summon", "the closed trade that completed owns the cast"); eq(ar4[1].service, nil, "the earlier trade's tag is taken back")

    -- ## trade service: recorder through the events
    fresh()
    local d2 = A.DB.Get()
    local clock2 = 9000
    local tsaved = { GetTime, GetPlayerTradeMoney, GetTargetTradeMoney, GetTradePlayerItemInfo, GetTradeTargetItemInfo, GetSpellInfo }
    function GetTime() return clock2 end
    local myMoney, theirMoney, myEnch, theirEnch = 0, 0, nil, nil
    function GetPlayerTradeMoney() return myMoney end
    function GetTargetTradeMoney() return theirMoney end
    function GetTradePlayerItemInfo(i) if i == 7 then return "Scroll", "tex", 1, 1, 1, myEnch end end
    function GetTradeTargetItemInfo(i) if i == 7 then return "Boots", "tex", 1, 1, 1, theirEnch end end
    local lookups = 0
    -- (the Pick Lock name is read only by the trade service match; the gather match reads other names)
    function GetSpellInfo(id) if id == 1804 then lookups = lookups + 1 end; return snames[id] end
    local function trade(my, theirs, enchantTheirs)
      myMoney, theirMoney, theirEnch = my, theirs, enchantTheirs
      A.Events.Dispatch("TRADE_SHOW")
      A.Events.Dispatch("TRADE_ACCEPT_UPDATE")
      A.Events.Dispatch("TRADE_CLOSED")
      A.Events.Dispatch("UI_INFO_MESSAGE", 1, "Trade complete.")
      myMoney, theirMoney, theirEnch = 0, 0, nil
      return d2.other[#d2.other]
    end
    local function ucast(id) A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "player", "cast-guid", id) end
    local r1 = trade(0, 5000, "Enchant Boots - Minor Speed")
    eq(r1.service, "enchant", "enchant read from slot 7"); eq(r1.amount, 5000, "enchant trade money unchanged")
    r1 = trade(0, 5000, "")
    eq(r1.service, nil, "empty enchantment is no service")
    myEnch = "Enchant Cloak"
    r1 = trade(1000, 0)
    eq(r1.service, "enchant", "enchantment on the player's own side"); myEnch = nil
    clock2 = clock2 + 100; ucast(10059); clock2 = clock2 + 5
    r1 = trade(0, 9000)
    eq(r1.service, nil, "a portal cast before the trade is not its service")
    A.Events.Dispatch("TRADE_SHOW"); ucast(1804); theirMoney = 4000
    A.Events.Dispatch("TRADE_UPDATE"); A.Events.Dispatch("TRADE_CLOSED"); A.Events.Dispatch("UI_INFO_MESSAGE", 1, "Trade complete.")
    eq(d2.other[#d2.other].service, "lockpick", "lockpick cast during the trade")
    theirMoney = 0
    r1 = trade(0, 12000)
    local v0 = A.Data.version
    clock2 = clock2 + 20; ucast(90001)
    eq(r1.service, "portal", "portal cast after the tip tags the written record")
    eq(A.Data.version > v0, true, "...and the views refresh")
    local r2 = trade(0, 800)
    clock2 = clock2 + O.SERVICE_WINDOW + 1; ucast(698)
    eq(r2.service, nil, "summon cast after the window tags nothing")
    local r3 = trade(0, 700)
    clock2 = clock2 + 5; ucast(90003)
    eq(r3.service, "summon", "summon after the trade tags it")
    ucast(133); ucast(nil)
    local r4 = trade(0, 600); clock2 = clock2 + 5; ucast(133)
    eq(r4.service, nil, "an unrelated cast tags nothing")
    A.Events.Dispatch("UNIT_SPELLCAST_SUCCEEDED", "target", "g", 10059)
    eq(r4.service, nil, "another unit's cast tags nothing")
    -- once no trade is in play, a cast costs no spell name lookup
    local l0 = lookups
    ucast(90001)
    eq(lookups > l0, true, "a cast inside the service window looks the spell up")
    clock2 = clock2 + O.SERVICE_WINDOW + 5
    l0 = lookups
    ucast(133); ucast(90001)
    eq(lookups, l0, "a cast after the service window does no spell lookup")
    -- the service's details through the events: conjured items and counts, the lockbox in slot 7, the portal spell
    local linkSaved = { GetTradePlayerItemLink, GetTradeTargetItemLink }
    local mine, lockbox = {}, nil -- [slot] = { itemID, count }; the partner's slot 7 item
    function GetTradePlayerItemLink(i) local s = mine[i]; return s and ("|Hitem:" .. s[1] .. "::::|h[x]|h") or nil end
    function GetTradeTargetItemLink(i) return i == 7 and lockbox and ("|Hitem:" .. lockbox .. "::::|h[Box]|h") or nil end
    function GetTradePlayerItemInfo(i)
      if i == 7 then return "Scroll", "tex", 1, 1, 1, myEnch end
      local s = mine[i]
      if s then return "Item", "tex", s[2], 1, 1, nil end
    end
    mine = { { 8079, 20 }, { 2589, 5 }, { 8076, 10 } } -- water, linen cloth (not conjured), food
    local rc = trade(0, 1000)
    eq(rc.service, "conjure", "conjured items read from the trade"); eq(rc.conjured[8079], 20, "...the water and its count")
    eq(rc.conjured[8076], 10, "...the food"); eq(rc.conjured[2589], nil, "...no other item")
    mine = {}
    lockbox = 4636
    A.Events.Dispatch("TRADE_SHOW"); A.Events.Dispatch("TRADE_UPDATE"); ucast(1804); theirMoney = 3000
    A.Events.Dispatch("TRADE_ACCEPT_UPDATE"); A.Events.Dispatch("TRADE_CLOSED"); A.Events.Dispatch("UI_INFO_MESSAGE", 1, "Trade complete.")
    theirMoney, lockbox = 0, nil
    local rl = d2.other[#d2.other]
    eq(rl.service, "lockpick", "Pick Lock on the partner's lockbox"); eq(rl.item, 4636, "...the lockbox read from slot 7")
    local rp = trade(0, 2000)
    clock2 = clock2 + 5; ucast(11416)
    eq(rp.service, "portal", "a portal after the trade"); eq(rp.spell, 11416, "...names its spell")
    GetTradePlayerItemLink, GetTradeTargetItemLink = linkSaved[1], linkSaved[2]
    -- records without a service (older ones) still show in the Other list
    d2.other[#d2.other + 1] = { id = "old", t = NOW, char = CHAR, kind = "trade", amount = 123, source = "Old", itemCount = 1 }
    eq(O.Kind(d2.other[#d2.other]) ~= nil, true, "older trade record has a kind")
    GetTime, GetPlayerTradeMoney, GetTargetTradeMoney, GetTradePlayerItemInfo, GetTradeTargetItemInfo, GetSpellInfo = unpack(tsaved, 1, 6)
  end
end

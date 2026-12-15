-- Tests for AHL-217: bag price per slot and the cheapest bag per slot (Ledger/BagSlots.lua, the Tooltip's bagSlot
-- line). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local B, T = A.BagSlots, A.Tooltip
  local saved = { CONTAINER_SLOTS = CONTAINER_SLOTS, issecretvalue = issecretvalue, GetItemInfoInstant = GetItemInfoInstant,
    C_Container = C_Container, GetInventoryItemID = GetInventoryItemID, C_TooltipInfo = C_TooltipInfo,
    keys = A.History.Keys, stamp = A.History.Stamp, age = A.History.AuctionAge, price = A.Market.CurrentPrice,
    nameOf = A.Market.NameOf, time = time }

  -- ## Slot counts from tooltip lines
  CONTAINER_SLOTS = "%d Slot %s"
  eq(B.ParseSlots({ lines = { { leftText = "Netherweave Bag" }, { leftText = "16 Slot Bag" }, { leftText = "Binds when picked up" } } }), 16,
    "slots: the client's CONTAINER_SLOTS line")
  eq(B.ParseSlots({ lines = { { leftText = "|cffffffff18 Slot Quiver|r" } } }), 18, "slots: a colour code around the line is fine")
  eq(B.ParseSlots({ "Bag", "6 Slot Herb Bag" }), 6, "slots: an array of strings")
  CONTAINER_SLOTS = nil
  eq(B.ParseSlots({ lines = { { leftText = "10 Slot Bag" } } }), 10, "slots: without the global, a \"<n> Slot\" line")
  eq(B.ParseSlots({ lines = { { leftText = "Hearthstone" } } }), nil, "slots: no slot line, no count")
  eq(B.ParseSlots({ lines = { { leftText = "0 Slot Bag" } } }), nil, "slots: zero is not a bag")
  eq(B.ParseSlots({ lines = { { leftText = "900 Slot Bag" } } }), nil, "slots: an absurd count is not a bag")
  eq(B.ParseSlots(nil), nil, "slots: no tooltip data")
  local SECRET = "16 Slot Bag"
  issecretvalue = function(v) return rawequal(v, SECRET) end
  eq(B.ParseSlots({ lines = { { leftText = SECRET } } }), nil, "slots: a secret line is skipped")
  issecretvalue = nil

  -- ## Price per slot
  eq(B.PerSlot(240000, 16), 15000, "per slot: price / slots")
  eq(B.PerSlot(100, 3), 33, "per slot: rounded to a copper")
  eq(B.PerSlot(nil, 16), nil, "per slot: no price"); eq(B.PerSlot(100, nil), nil, "per slot: no slots")

  -- ## Saved counts: a hovered bag, the bags you wear, no other item
  fresh()
  local db = A.DB.Get()
  eq(type(db.bagSlots), "table", "a new save has the bag sizes table")
  local classes = { [100] = { 1, 0 }, [101] = { 1, 1 }, [102] = { 1, 0 }, [103] = { 1, 0 }, [104] = { 1, 0 }, [105] = { 1, 1 },
    [106] = { 1, 0 }, [200] = { 2, 4 } }
  GetItemInfoInstant = function(id) local c = classes[id]; if c then return id, "x", "y", "", 0, c[1], c[2] end end
  A.StatsMore.ResetCache() -- ClassOf caches per id
  eq(B.Seen(db, 200, { lines = { { leftText = "4 Slot thing" } } }), nil, "seen: a weapon is not a bag")
  eq(db.bagSlots[200], nil, "seen: nothing saved for a weapon")
  eq(B.Seen(db, 100, { lines = { { leftText = "16 Slot Bag" } } }), 16, "seen: a bag's count")
  eq(db.bagSlots[100], 16, "seen: the count is saved")
  eq(B.Seen(db, 100, { lines = { { leftText = "Loading..." } } }), 16, "seen: later hovers use the saved count")
  eq(B.Slots(db, 100), 16, "Slots: the saved count"); eq(B.Slots(db, 999), nil, "Slots: unknown")
  local v0 = B.version
  B.Learn(db, 100, 16); eq(B.version, v0, "learn: the same count changes nothing")
  B.Learn(db, 101, 8); eq(B.version > v0, true, "learn: a new count bumps the version")
  B.Learn(db, 102, 0); eq(db.bagSlots[102], nil, "learn: an invalid count is not saved")

  C_Container = { GetContainerNumSlots = function(bag) return ({ [1] = 18, [2] = 0, [3] = 14 })[bag] or 0 end,
    ContainerIDToInventoryID = function(bag) return 30 + bag end }
  GetInventoryItemID = function(_, inv) return ({ [31] = 300, [33] = 302 })[inv] end
  B.LearnEquipped(db)
  eq(db.bagSlots[300], 18, "worn bags: the first bag's count"); eq(db.bagSlots[302], 14, "worn bags: the third bag's count")
  eq(db.bagSlots[301], nil, "worn bags: an empty slot teaches nothing")
  C_Container, GetInventoryItemID = nil, nil
  B.LearnEquipped(db) -- the client calls missing: nothing happens

  -- ## Cheapest bag per slot: subclass, stale, unknown counts
  local slots = { [100] = 16, [101] = 8, [102] = 18, [103] = 10, [104] = 12, [105] = 6, [106] = 14 }
  local price = { ["100"] = 240000, ["101"] = 40000, ["102"] = 180000, ["103"] = 100000, ["104"] = 120000, ["105"] = 30000,
    ["106"] = 280000 }
  local age = { [100] = 0, [101] = 0, [102] = 3, [103] = nil, [104] = 0, [105] = 0, [106] = 0 }
  local keys = { "100", "101", "102", "103", "104", "105", "106", "200", "g:55:200", "p:5", "nope" }
  local c = { classOf = function(id) local k = classes[id]; if k then return k[1], k[2] end end,
    slotsOf = function(id) if id == 104 then return nil end return slots[id] end,
    priceOf = function(k) return price[k] end, ageOf = function(id) return age[id] end, maxAge = 2 }
  local best = B.Pick(keys, c)
  -- general: 100 = 15000, 102 = 10000 (3 days old: stale at 2), 103 = 10000 (age unknown: counts), 104 no slots, 106 = 20000
  eq(best[0] and best[0].itemID, 103, "pick: the cheapest general bag per slot (a stale price and a bag with no count are left out)")
  eq(best[0] and best[0].perSlot, 10000, "pick: its price a slot")
  eq(best[0] and best[0].slots, 10, "pick: its slots")
  -- specialty subclass 1: 101 = 5000, 105 = 5000 (tie: more slots wins)
  eq(best[1] and best[1].itemID, 101, "pick: a specialty bag competes with its own subclass, a tie goes to more slots")
  eq(best[4], nil, "pick: a weapon never competes")
  c.maxAge = 0
  eq(B.Pick(keys, c)[0].itemID, 102, "pick: max age 0 counts every price")
  price["103"] = nil
  eq(B.Pick({ "103" }, c)[0], nil, "pick: a bag with no price is left out")
  price["103"] = 100000
  eq(B.Pick(function() return nil end, c)[0], nil, "pick: no keys, no bag")

  -- ## Cheapest: the pass behind the tooltip reads Auctionator's keys once and is memoised
  local walks, stampN = 0, 1
  A.History.Keys = function() walks = walks + 1; local i = 0; return function() i = i + 1; return keys[i] end end
  A.History.Stamp = function() return stampN, true end
  A.History.AuctionAge = function(id) return age[id] end
  A.Market.CurrentPrice = function(k) return price[k] end
  db = A.DB.Get()
  for id, n in pairs(slots) do if id ~= 104 then db.bagSlots[id] = n end end -- 104: a bag whose count is not known
  B.ResetCache()
  db.settings.sniperMaxAgeDays = 2
  local row, pending = B.Cheapest(0)
  eq(row and row.itemID, 103, "cheapest: the pass picks the cheapest general bag"); eq(pending, false, "cheapest: the pass is done")
  eq(B.Cheapest(1).itemID, 101, "cheapest: a specialty subclass has its own pick")
  eq(B.Cheapest(7), nil, "cheapest: a subclass with no bag")
  eq(walks, 1, "cheapest: one walk answers every call")
  stampN = 2
  B.Cheapest(0)
  eq(walks, 1, "cheapest: Auctionator's data changed, but within the minute the result stands")
  local t = NOW
  time = function() return t end
  t = NOW + B.TTL + 1
  B.Cheapest(0)
  eq(walks, 2, "cheapest: a changed stamp walks again after the minute")
  db.settings.sniperMaxAgeDays = 0
  B.Cheapest(0)
  eq(walks, 3, "cheapest: another max age walks again at once")
  eq(B.Cheapest(0).itemID, 102, "cheapest: without a max age the old price counts")
  -- the Sniper module's switch is not ours: the Tooltips module is
  A.Modules.Set("tooltip", false)
  eq(B.Cheapest(0), nil, "cheapest: nothing while the tooltip lines module is off")
  A.Modules.Set("tooltip", true)
  time = saved.time

  -- ## The frame-budgeted pass: slices, a changed max age, a throwing slice
  do
    local queue, clockNow = {}, 0
    local savedTimer, savedClock = C_Timer, debugprofilestop
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() clockNow = clockNow + B.FRAME_MS; return clockNow end -- every key uses up the frame
    local function flush() local n = 0; while #queue > 0 do local fn = table.remove(queue, 1); fn(); n = n + 1 end; return n end
    B.ResetCache(); db.settings.sniperMaxAgeDays = 2
    local w0 = walks
    local r1, p1 = B.Cheapest(0)
    eq(r1, nil, "pass: a slice leaves no result yet"); eq(p1, true, "pass: a slice leaves work pending")
    eq(#queue > 0, true, "pass: the rest is queued for the next frame")
    local r2, p2 = B.Cheapest(0)
    eq(p2, true, "pass: asking again while it runs is still pending"); eq(walks, w0 + 1, "pass: asking again does not restart it")
    flush()
    local r3, p3 = B.Cheapest(0)
    eq(r3 and r3.itemID, 103, "pass: flushing the queue finishes it"); eq(p3, false, "pass: nothing pending after the last slice")
    -- another max age mid-pass restarts the walk, and the old context's answer is not shown meanwhile
    B.ResetCache(); B.Cheapest(0)
    db.settings.sniperMaxAgeDays = 0
    local w1 = walks
    local r4, p4 = B.Cheapest(0)
    eq(r4, nil, "pass: the old max age's result is not shown for the new one")
    eq(walks, w1 + 1, "pass: a changed max age restarts the walk"); eq(p4, true, "pass: the new walk is pending")
    flush()
    eq(B.Cheapest(0).itemID, 102, "pass: the restarted walk answers for the new max age")
    -- a finished pass of one max age is not shown while another runs
    db.settings.sniperMaxAgeDays = 2
    local r5, p5 = B.Cheapest(0)
    eq(r5, nil, "pass: the previous context's result is not shown while the new pass runs"); eq(p5, true, "pass: a new max age pass is pending")
    flush()
    eq(B.Cheapest(0).itemID, 103, "pass: then the new result shows")
    -- the same context keeps its last result while a new pass runs (the minute is up, the data changed)
    local tNow = NOW
    time = function() return tNow end
    B.ResetCache(); B.Cheapest(0); flush()
    tNow, stampN = NOW + B.TTL + 1, stampN + 1
    local r8, p8 = B.Cheapest(0)
    eq(r8 and r8.itemID, 103, "pass: the same context shows its last result during the new pass"); eq(p8, true, "pass: while it runs")
    flush()
    -- another AH while a pass runs: the pass ends without publishing, a switch back shows nothing of it
    B.ResetCache(); B.Cheapest(0)
    local savedAH, ah = A.Util.AH, "blackwater"
    A.Util.AH = function() return ah end
    flush()
    local r9, p9 = B.Cheapest(0)
    eq(r9, nil, "pass: a pass cut off by another AH publishes nothing"); eq(p9, true, "pass: a new one starts for the new AH")
    flush()
    ah = "faction"; A.Util.AH = savedAH
    B.ResetCache(); B.Cheapest(0)
    A.Util.AH = function() return "blackwater" end
    flush()
    A.Util.AH = savedAH
    local r10, p10 = B.Cheapest(0)
    eq(r10, nil, "pass: switching back within the minute shows no result of the cut-off pass"); eq(p10, true, "pass: it walks again")
    flush()
    time = saved.time
    -- a slice that throws clears the walk
    B.ResetCache()
    local realPrice = A.Market.CurrentPrice
    A.Market.CurrentPrice = function() error("boom") end
    local ok = pcall(B.Cheapest, 0)
    eq(ok, true, "pass: a throwing slice does not reach the caller")
    flush()
    local w2 = walks
    local _, p6 = B.Cheapest(0) -- starts a new one: not wedged
    eq(walks, w2 + 1, "pass: after a throwing slice the next call starts a new walk"); eq(p6, false, "pass: a slice that throws leaves no walk pending")
    flush() -- this walk holds the failing price function too, so it ends the same way
    for _ = 1, 5 do B.Cheapest(0); flush() end
    eq(walks, w2 + (B.MAX_FAILS - 1), "pass: after B.MAX_FAILS failures in a row no walk starts")
    A.Market.CurrentPrice = realPrice
    db.settings.sniperMaxAgeDays = 1 -- another context may try again
    B.Cheapest(0)
    flush()
    local r7, p7 = B.Cheapest(0)
    eq(r7 and r7.itemID, 103, "pass: and it finishes once the cause is gone"); eq(p7, false, "pass: nothing pending")
    C_Timer, debugprofilestop = savedTimer, savedClock
  end

  -- ## ForItem: a bag with its price a slot, other items nothing
  B.ResetCache(); db.settings.sniperMaxAgeDays = 2
  local f = B.ForItem(100)
  eq(f and f.slots, 16, "item: slots from the saved count"); eq(f and f.perSlot, 15000, "item: price a slot")
  eq(f and f.best and f.best.itemID, 103, "item: the cheapest bag of its subclass")
  eq(B.ForItem(200), nil, "item: a weapon is not a bag")
  eq(B.ForItem(100, 20).slots, 20, "item: a count read from this tooltip wins")
  price["100"] = nil
  eq(B.ForItem(100).perSlot, nil, "item: no price, no price a slot")
  price["100"] = 240000

  -- ## C_TooltipInfo: only an answer with lines counts as a try
  do
    local calls, reply = 0, { lines = {} }
    C_TooltipInfo = { GetItemByID = function() calls = calls + 1; return reply end }
    db.bagSlots[106] = nil
    for _ = 1, B.INFO_TRIES + 2 do B.ForItem(106) end
    eq(calls, B.INFO_TRIES + 2, "info: a cold cache (no lines) is asked again every time")
    reply = { lines = { { leftText = "14 Slot Bag" } } }
    eq(B.ForItem(106).slots, 14, "info: the bag is learned once the cache is warm"); eq(db.bagSlots[106], 14, "info: and saved")
    db.bagSlots[105] = nil; calls, reply = 0, { lines = { { leftText = "Bag" } } }
    for _ = 1, B.INFO_TRIES + 2 do B.ForItem(105) end
    eq(calls, B.INFO_TRIES, "info: lines without a count are tried INFO_TRIES times")
    db.bagSlots[105] = 6
    -- answers without lines (nil, an error, empty) stop at B.INFO_EMPTY
    for k, kind in ipairs({ "nil", "error", "empty" }) do
      calls = 0
      C_TooltipInfo = { GetItemByID = function()
        calls = calls + 1
        if kind == "error" then error("no data") end
        if kind == "empty" then return { lines = {} } end
        return nil
      end }
      local id = 3000 + k -- a bag id of its own per kind
      classes[id] = { 1, 0 }; A.StatsMore.ResetCache()
      for _ = 1, B.INFO_EMPTY + 5 do B.ForItem(id) end
      eq(calls, B.INFO_EMPTY, "info: " .. kind .. " answers are asked B.INFO_EMPTY times, then no more")
    end
  end

  -- ## Tooltip line: text and the Always / Shift / Off modes
  A.Market.NameOf = function(id) return id == 103 and "Mageweave Bag" or nil end
  local function flat(r) return r and (r.text .. " " .. r.right) end
  local plain = flat(T.BagSlotText({ itemID = 100, slots = 16, perSlot = 15000, best = { itemID = 103, perSlot = 10000 } }))
  eq(plain:find("16 slots", 1, true) ~= nil and plain:find(A.Util.CoinsShort(15000) .. " a slot", 1, true) ~= nil, true, "text: slots and price a slot: " .. plain)
  eq(plain:find("Cheaper:", 1, true) ~= nil and plain:find("Mageweave Bag", 1, true) ~= nil
    and plain:find(A.Util.CoinsShort(10000) .. " a slot", 1, true) ~= nil, true, "text: the cheapest bag and its price a slot: " .. plain)
  eq(flat(T.BagSlotText({ itemID = 103, slots = 10, perSlot = 10000, best = { itemID = 103, perSlot = 10000 } })):find("Cheapest now", 1, true) ~= nil,
    true, "text: the cheapest bag says so")
  eq(T.BagSlotText({ itemID = 100, slots = 1 }).right, "1 slot", "text: one slot, no price, no pass yet")
  eq(flat(T.BagSlotText({ itemID = 100, slots = 16, best = { itemID = 777, perSlot = 5 } })):find("item 777", 1, true) ~= nil, true,
    "text: a bag whose name is not loaded still reads")
  eq(T.BagSlotText(nil), nil, "text: not a bag, no line")

  eq(T.Defaults().lines.bagSlot, "off", "the line is Off by default")
  local S, Mk = T.Sample(NOW)
  S.bagSlot = { itemID = 100, slots = 16, perSlot = 15000, best = { itemID = 103, perSlot = 10000 } }
  local cfg = T.Defaults()
  cfg.lines.bagSlot = "shift"
  local function has(shift)
    for _, l in ipairs(T.BuildLines(S, Mk, cfg, shift, NOW)) do if l.key == "bagSlot" then return true end end
    return false
  end
  eq(has(false), false, "mode shift: hidden without Shift"); eq(has(true), true, "mode shift: shown with Shift")
  cfg.lines.bagSlot = "always"; eq(has(false), true, "mode always: shown without Shift")
  cfg.lines.bagSlot = "off"; eq(has(true), false, "mode off: never shown")
  cfg.lines.bagSlot = "shift"; S.bagSlot = nil; eq(has(true), false, "no bag, no line")

  -- ## The hook: hovering a bag learns its size from the tooltip lines and adds the line
  fresh(); B.ResetCache(); A.StatsMore.ResetCache()
  db = A.DB.Get()
  T.Config().lines.bagSlot = "always"
  IsShiftKeyDown = function() return false end
  local shown = {}
  local tt = { GetItem = function() return "Bag", "|cffffffff|Hitem:100::::::::70:::::|h[Bag]|h|r" end, Show = function() end,
    AddLine = function(_, l) shown[#shown + 1] = l end, AddDoubleLine = function(_, l, r) shown[#shown + 1] = l .. "|" .. r end }
  T.Process(tt, { id = 100, lines = { { leftText = "Bag" }, { leftText = "16 Slot Bag" } } })
  local text = table.concat(shown, "\n")
  eq(text:find("16 slots", 1, true) ~= nil, true, "hover: the bag's line shows its slots: " .. text)
  eq(db.bagSlots[100], 16, "hover: the size is saved for next time")
  T.Config().lines.bagSlot = "off"
  shown = {}
  tt = { GetItem = tt.GetItem, Show = function() end, AddLine = function(_, l) shown[#shown + 1] = l end, AddDoubleLine = function() end }
  T.Process(tt, { id = 100, lines = { { leftText = "16 Slot Bag" } } })
  eq(table.concat(shown, "\n"):find("slots", 1, true), nil, "hover: the line off shows nothing")
  IsShiftKeyDown = nil

  -- ## The saved table survives a reset of the records and a login on an old save
  fresh()
  db = A.DB.Get(); db.bagSlots[100] = 16
  A.DB.EraseRecords()
  eq(A.DB.Get().bagSlots[100], 16, "erase records keeps the bag sizes")
  AHLEDGER_DB.bagSlots = nil
  A.DB.Init()
  eq(type(AHLEDGER_DB.bagSlots), "table", "a save without bag sizes gets the table at login")

  CONTAINER_SLOTS, issecretvalue, GetItemInfoInstant = saved.CONTAINER_SLOTS, saved.issecretvalue, saved.GetItemInfoInstant
  C_Container, GetInventoryItemID, C_TooltipInfo = saved.C_Container, saved.GetInventoryItemID, saved.C_TooltipInfo
  A.History.Keys, A.History.Stamp, A.History.AuctionAge = saved.keys, saved.stamp, saved.age
  A.Market.CurrentPrice, A.Market.NameOf, time = saved.price, saved.nameOf, saved.time
  A.StatsMore.ResetCache()
  B.ResetCache()
end

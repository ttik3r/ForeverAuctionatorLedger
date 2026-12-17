-- Tests for AHL-74: AH vendor deals (Ledger/VendorDeals.lua). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local VD, DD, U = A.VendorDeals, A.DEDeals, A.Util
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end

  -- ## Classification: under the vendor price (any item), gear up to the margin over it, nothing else
  local function info(class, vendor, extra)
    local t = { name = "Item " .. class .. ":" .. tostring(vendor), quality = 2, ilvl = 20, classID = class, vendor = vendor }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
  end
  local items = {
    [200] = info(0, 100),                 -- consumable, vendor 100
    [201] = info(0, 0),                   -- no vendor buys it
    [202] = info(4, 100),                 -- armor, vendor 100
    [203] = info(2, 100),                 -- weapon, vendor 100
    [204] = info(4, 100),                 -- armor, vendor 100
    [205] = info(0, 100),                 -- consumable, vendor 100
  }
  local prices, ages = {}, {}
  local function set(id, p, age) prices[tostring(id)] = p; ages[tostring(id)] = age or 0 end
  set(200, 60); set(201, 50); set(202, 110); set(203, 130); set(204, 40); set(205, 110)
  local function priceOf(key) return prices[key], ages[key] end
  local keys = { "200", "201", "202", "203", "204", "205" }
  local db = A.DB.Get()
  local function run(extra) -- use rows on (settings.vendorGear; off by default)
    local o = { db = db, now = NOW, ah = "faction", keys = keys, infoOf = function(id) return items[id] end, priceOf = priceOf, gear = true }
    for k, v in pairs(extra or {}) do o[k] = v end
    local rows, st = VD.Compute(o)
    local by = {}
    for _, r in ipairs(rows) do by[r.itemID] = r end
    return rows, by, st
  end

  fresh()
  db = A.DB.Get()
  local rows, by, st = run()
  eq(#rows, 3, "three vendor rows: two under, one gear used then vendor")
  eq(by[200].kind, "under", "consumable under the vendor is an under row")
  eq(by[200].profit, 40, "under profit = vendor - AH price, no AH cut")
  eq(by[204].kind, "under", "gear under the vendor is an under row")
  eq(by[202].kind, "use", "armor within the margin is a use row")
  eq(by[202].profit, -10, "use row: a loss of price - vendor, shown negative")
  near(by[202].margin, -10 / 110, "use row margin")
  eq(by[201], nil, "no vendor price: no deal")
  eq(by[203], nil, "weapon 30% over the vendor price is beyond the 20% margin")
  eq(by[205], nil, "a consumable over the vendor price is no deal")
  eq(st.under, 2, "stats: two under"); eq(st.use, 1, "stats: one use")
  eq(rows[1].itemID, 204, "ranked by profit: the 60 profit is first")
  eq(rows[#rows].itemID, 202, "the use row (a loss) ranks last")
  eq(VD.Max(by[200]), 100, "an under row is bought up to the vendor price")
  eq(VD.Max(by[202]), 110, "a use row is bought only at the price shown")
  eq(VD.Spec({ kind = "under", vendor = 100, price = 60 }), nil, "no shopping list spec without a name")

  -- ## Minimum deal profit: under rows below it go, use rows (a loss on purpose) stay
  db.settings.dealMinProfit = 50
  rows, by, st = run()
  eq(by[200], nil, "min deal profit 50: the 40 profit under row goes")
  eq(by[204] ~= nil, true, "min deal profit 50: the 60 profit under row stays")
  eq(by[202] ~= nil and by[202].kind == "use", true, "min deal profit leaves use rows alone")
  eq(st.under, 1, "min deal profit: under count follows")
  db.settings.dealMinProfit = nil

  -- ## Settings: gear toggle and margin
  rows, by = run({ gear = false })
  eq(by[202], nil, "gear off: the use row is gone"); eq(by[200] ~= nil, true, "gear off: under rows stay")
  rows, by = run({ margin = 0.30 })
  eq(by[203] ~= nil and by[203].kind == "use", true, "a 30% margin admits the weapon at 130")
  rows, by = run({ margin = 0.05 })
  eq(by[202], nil, "a 5% margin rejects the armor at 110")
  eq(VD.Margin(), VD.MARGIN_DEFAULT, "default margin")
  eq(VD.GearOn(), false, "gear off by default (FAL-344: a use row loses money)")
  local plain, plainSt = VD.Compute({ db = db, now = NOW, ah = "faction", keys = keys, infoOf = function(id) return items[id] end, priceOf = priceOf })
  eq(#plain == 2 and plainSt.use == 0 and plainSt.under == 2, true, "by default only the under rows show")
  db.settings.vendorMargin = 0.5; db.settings.vendorGear = true
  eq(VD.Margin(), 0.5, "margin read from settings"); eq(VD.GearOn(), true, "gear read from settings")
  db.settings.vendorMargin, db.settings.vendorGear = nil, nil

  -- ## The page's own filters (FAL-609): Min profit, Max price, and the higher of Min profit and the minimum deal profit
  local s = {}
  eq(VD.MinProfit(s), nil, "Min profit unset: nil"); eq(VD.MaxPrice(s), nil, "Max price unset: nil")
  s.vendorMinProfit, s.vendorMaxPrice = 0, 0
  eq(VD.MinProfit(s), nil, "Min profit 0: unset"); eq(VD.MaxPrice(s), nil, "Max price 0: unset")
  s.vendorMinProfit, s.vendorMaxPrice = 250.7, 900.2
  eq(VD.MinProfit(s), 250, "Min profit read in whole copper"); eq(VD.MaxPrice(s), 900, "Max price read in whole copper")
  s.vendorMinProfit, s.vendorMaxPrice = 2e12, 2e12
  eq(VD.MinProfit(s), nil, "Min profit past 1e12: unset"); eq(VD.MaxPrice(s), nil, "Max price past 1e12: unset")
  s.vendorMinProfit, s.dealMinProfit = 250, 100
  local f, own = VD.Floor(s); eq(f == 250 and own, true, "Floor: the box over the minimum deal profit wins")
  s.dealMinProfit = 400
  f, own = VD.Floor(s); eq(f == 400 and not own, true, "Floor: a higher minimum deal profit still applies")
  s.vendorMinProfit = nil
  f, own = VD.Floor(s); eq(f == 400 and not own, true, "Floor: an empty box leaves the minimum deal profit")
  -- the page's call (opts.page) prices them into the rows; the other callers' rows keep only the minimum deal profit
  db.settings.vendorMaxPrice = 50
  rows, by, st = run({ page = true })
  eq(by[200] == nil and by[202] == nil and by[204] ~= nil and st.under == 1, true,
    "page Max price 50: the rows priced 60 and 110 (a use row too) go, the one priced 40 stays")
  eq(#run(), 3, "Max price leaves the rows of a call that is not the page's")
  db.settings.vendorMaxPrice, db.settings.vendorMinProfit = nil, 50
  rows, by = run({ page = true })
  eq(by[200] == nil and by[204] ~= nil and by[202] ~= nil, true, "page Min profit 50: the 40 profit row goes, the use row stays")
  eq(#run(), 3, "Min profit leaves the rows of a call that is not the page's")
  db.settings.vendorMinProfit = nil

  -- ## A listing older than DD.LISTING_DAYS is gone (an auction runs 24 h at most): counted (st.stale), never a row
  -- (FAL-344: most under rows were listings last seen days ago)
  ages["200"] = DD.LISTING_DAYS
  rows, by = run()
  eq(by[200] and by[200].age, DD.LISTING_DAYS, "a listing seen within a day is a row")
  ages["200"], ages["202"] = DD.LISTING_DAYS + 1, DD.LISTING_DAYS + 1
  rows, by, st = run()
  eq(by[200] == nil and by[202] == nil and st.stale, 2, "older listings, under and use, are no rows, counted as stale")
  eq(st.under, 1, "the fresh under row stays")
  ages["200"], ages["202"] = nil, 0
  rows, by, st = run()
  eq(by[200] == nil and st.stale, 1, "a listing of unknown age is no row either")
  ages["200"] = 0

  -- ## Rank: profit first, then margin, then name
  local tie = VD.Rank({ { itemName = "b", profit = 10, margin = 0.1 }, { itemName = "a", profit = 10, margin = 0.5 }, { itemName = "c", profit = 50, margin = 0.01 } })
  eq(tie[1].itemName, "c", "rank: profit"); eq(tie[2].itemName, "a", "rank: tie by margin")

  -- ## The page's Compute: reused while nothing changed; an unloaded item is asked for once and its row
  -- appears once it arrives
  fresh(); VD.ResetCache()
  db = A.DB.Get()
  local savedKeys, savedC, savedGII = A.History.Keys, C_Item, GetItemInfo
  local savedCur, savedKey, savedAge = A.History.Current, A.History.PriceByKey, A.History.AuctionAge
  local walks, asked, loaded = 0, 0, false
  A.History.Keys = function()
    walks = walks + 1
    local ks, i = { "500", "501" }, 0
    return function() i = i + 1; return ks[i] end
  end
  C_Item = nil
  GetItemInfo = function(id)
    if id == 501 then return "Settled", nil, 1, 1, nil, nil, nil, nil, nil, nil, 0, 7, 0 end -- loaded, no vendor price
    asked = asked + 1
    if not loaded then return nil end
    return "Late Gear", nil, 2, 23, nil, nil, nil, nil, "INVTYPE_CHEST", nil, 100, 4, 1
  end
  local cur = { [500] = 50, [501] = 50 }
  A.History.Current = function(id) return cur[id] end
  A.History.PriceByKey = function() return nil end
  A.History.AuctionAge = function() return 0 end
  local rows1, st1 = VD.Compute({})
  eq(#rows1, 0, "unloaded item: no row yet"); eq(st1.loading, 1, "one item still loading")
  local rows2 = VD.Compute({})
  eq(rows2, rows1, "an unchanged refresh reuses the rows"); eq(walks, 1, "Auctionator's keys walked once")
  eq(asked, 1, "the unloaded item is requested once")
  VD.Compute({})
  eq(asked, 1, "a second refresh within the window does not ask again")
  loaded = true
  A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 500, true)
  local evaluated, realCand, realRow = 0, VD.Candidate, VD.RowOf
  VD.Candidate = function(...) evaluated = evaluated + 1; return realCand(...) end
  local rows3, st3 = VD.Compute({})
  eq(evaluated, 1, "an arriving item re-evaluates only the key that was loading, not every key")
  eq(#rows3 == 1 and rows3[1].name == "Late Gear", true, "the item arrived: its row shows"); eq(st3.loading, 0, "nothing loading")
  eq(rows3[1].kind, "under", "the arrived item is under its vendor price")
  A.Data.Changed()
  VD.Compute({}); eq(walks, 1, "a record does not walk Auctionator's keys again")
  local priced = 0
  VD.RowOf = function(...) priced = priced + 1; return realRow(...) end
  evaluated = 0
  A.History.Bump() -- Auctionator's database updated (RegisterForDBUpdate) or a price-recorder pass ended
  VD.Compute({}); eq(walks == 1 and evaluated + priced == 0, true, "an Auctionator update inside VD.TTL evaluates no key")
  local savedTime = time
  time = function() return NOW + VD.TTL end
  VD.Compute({}); eq(walks, 2, "VD.TTL after the last walk an Auctionator update walks them again")
  eq(evaluated == 2 and priced == 1, true, "the walk again looks both keys up and prices only the item a vendor buys")
  -- the walk key carries the minimum deal profit: changing the setting alone walks again at once
  db.settings.dealMinProfit = rows3[1].profit + 1
  eq(#VD.Compute({}), 0, "page Compute: a min deal profit 1c over the row's profit hides it without a data change")
  eq(walks, 3, "a setting walks Auctionator's keys again inside VD.TTL")
  db.settings.dealMinProfit = nil
  eq(#VD.Compute({}), 1, "page Compute: min deal profit off, the row is back")
  -- ignored items (FAL-294): the walk key carries the ignore set, so the row leaves at once and comes back when let go
  A.IgnoredItems.Set(A.DB.Get(), 500, true)
  eq(#VD.Compute({}), 0, "page Compute: an ignored item is no vendor deal")
  A.IgnoredItems.Set(A.DB.Get(), 500, false)
  eq(#VD.Compute({}), 1, "page Compute: the item let go is a vendor deal again")
  -- the page's filters (FAL-609) walk into a memo of their own: the shared rows (Plan, the AH panel) stay, and clearing
  -- the filters goes back to them without a walk
  db.settings.vendorMaxPrice = rows3[1].price - 1
  eq(#VD.Compute({ page = true }), 0, "page Compute: Max price 1c under the row's price hides it")
  local walked = walks
  eq(#VD.Compute({}), 1, "the shared Compute keeps the row"); eq(walks, walked, "and walks no key for it")
  db.settings.vendorMaxPrice = nil
  eq(#VD.Compute({ page = true }), 1, "page Compute without its filters: the shared rows"); eq(walks, walked, "without a walk")
  -- in game the page's own walk spreads over frames: its wait is the page's, never Plan's (DEDeals.Pending)
  do
    local queue, ms, savedCT, savedDPS, savedGT = {}, 0, C_Timer, debugprofilestop, GetTime
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() ms = ms + 10; return ms end -- each key one frame's worth
    GetTime = nil
    local function drain() while #queue > 0 do local q = queue; queue = {}; for _, fn in ipairs(q) do fn() end end end
    db.settings.vendorMaxPrice = rows3[1].price + 1
    local r, s = VD.Compute({ page = true })
    eq(#r == 0 and s.pending == true, true, "frames: the page's Max price walk is pending")
    eq(DD.Pending(), false, "frames: Plan and the AH panel are not told the page's walk runs")
    eq(DD.Pending(true), true, "frames: the page's own wait shows with page")
    eq(#VD.Compute({}) == 1 and DD.Pending() == false, true, "frames: Plan's own call meanwhile has its rows, and no wait")
    drain()
    r, s = VD.Compute({ page = true })
    eq(#r == 1 and not s.pending and DD.Pending(true) == false, true, "frames: the page's walk done, its row shows and nothing waits")
    db.settings.vendorMaxPrice = nil
    C_Timer, debugprofilestop, GetTime = savedCT, savedDPS, savedGT
  end
  -- a walk that keeps failing is given up (FAL-265), by the vendor's own count: the Disenchant walk still starts
  do
    local N, fault, calls, savedLog = A.DEDeals.MAX_FAILS, true, 0, A.UI.LogOnce
    A.UI.LogOnce = function() end
    A.History.Keys = function()
      calls = calls + 1
      if fault then error("keys fault") end
      local i = 0
      return function() i = i + 1; return ({ "500", "501" })[i] end
    end
    VD.ResetCache(); A.DEDeals.ResetCache()
    local r, s
    for i = 1, N - 1 do
      r, s = VD.Compute({})
      eq(calls == i and s.pending == true and not s.failed, true, "vendor given up: failed walk " .. i .. " still walks next time")
    end
    r, s = VD.Compute({})
    eq(calls == N and s.failed == true and not s.pending and #r == 0, true, "vendor given up: walk " .. N .. " fails, st.failed and no rows")
    for _ = 1, 4 do r, s = VD.Compute({}) end
    eq(calls == N and s.failed == true, true, "vendor given up: no further walk starts")
    local _, ds = A.DEDeals.Compute({})
    eq(calls == N + 1 and ds.pending == true and not ds.failed, true, "vendor given up: the Disenchant walk has its own count and still starts")
    fault = false
    db.settings.dealMinProfit = 1
    r, s = VD.Compute({})
    eq(calls == N + 2 and not s.failed and not s.pending, true, "vendor given up: another hard key walks again")
    db.settings.dealMinProfit = nil
    A.UI.LogOnce = savedLog
    VD.ResetCache(); A.DEDeals.ResetCache()
  end
  VD.Candidate, VD.RowOf, time = realCand, realRow, savedTime
  A.History.Keys, C_Item, GetItemInfo = savedKeys, savedC, savedGII
  A.History.Current, A.History.PriceByKey, A.History.AuctionAge = savedCur, savedKey, savedAge
  VD.ResetCache()

  -- ## Click: AH closed -> shopping list; AH open -> one-item Sniper search at the max, tagged "vendor"
  fresh(); db = A.DB.Get()
  local lists = {}
  local savedAuc = Auctionator
  Auctionator = { API = { v1 = {} } }
  Auctionator.API.v1.ConvertToSearchString = function(_, s) return string.format('"%s";;;;;;;;;%d', s.searchString, s.maxPrice or 0) end
  Auctionator.API.v1.CreateShoppingList = function(_, name, strings) lists[name] = strings end
  Auctionator.API.v1.GetShoppingListItems = function(_, name) assert(lists[name], "no list"); local o = {}; for i, v in ipairs(lists[name]) do o[i] = v end; return o end
  Auctionator.API.v1.AlterShoppingListItem = function(_, name, old, new)
    for i, v in ipairs(lists[name]) do if v == old then lists[name][i] = new; return end end
    error("no entry")
  end
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  local kind, n = VD.Act({ itemID = 200, name = "Potion", itemName = "Potion", vendor = 100, price = 60, kind = "under" })
  eq(kind, "list", "AH closed: shopping list"); eq(n, 1, "list created with the item")
  eq(lists[VD.LIST_NAME][1], '"Potion";;;;;;;;;100', "under rows list up to the vendor price")
  kind = VD.Act({ itemID = 202, name = "Armor", itemName = "Armor", vendor = 100, price = 110, kind = "use" })
  eq(kind, "list", "a use row is listed too"); eq(#lists[VD.LIST_NAME], 2, "both rows on the list")
  eq(lists[VD.LIST_NAME][2], '"Armor";;;;;;;;;110', "use row listed at the price shown")
  local why
  kind, why = VD.Act({ itemID = 206, name = nil, itemName = "Item 206", vendor = 10, price = 5, kind = "under" })
  eq(kind, nil, "unnamed row not listed"); eq(why, "name not loaded yet", "unnamed row reason")

  local sent = {}
  local savedCAH, savedEnum = C_AuctionHouse, Enum
  C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end, IsThrottledMessageSystemReady = function() return true end }
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  kind = VD.Act({ itemID = 300, name = "Gear", itemName = "Gear", vendor = 1000, price = 800, kind = "under" })
  eq(kind, "list", "AH open: the click still puts it on the shopping list"); eq(#sent, 0, "a click sends no Sniper search")
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  C_AuctionHouse, Enum = savedCAH, savedEnum
  Auctionator = savedAuc
  -- ## Request budget: 200 uncached keys, at most VD.REQUEST_BUDGET client requests per Compute -----------
  do
    local loaded, asked = {}, {}
    local realItem = C_Item
    C_Item = { GetItemInfo = function(id)
      if not loaded[id] then asked[#asked + 1] = id; return nil end -- the client asks the server
      return "Item " .. id, "|cffffffff|Hitem:" .. id .. "|r", 1, 1, nil, nil, nil, nil, "", nil, 100, 0
    end }
    local keys = {}
    for i = 1, 200 do keys[i] = tostring(1000 + i) end
    local opts = { db = A.DB.Get(), now = NOW, ah = "faction", keys = keys, priceOf = function() return 60, 0 end, maxAge = 3 }
    VD.ResetCache()
    local rows1, st1 = VD.Compute(opts)
    eq(#asked, VD.REQUEST_BUDGET, "first Compute requests the budget and no more")
    eq(asked[1], 1001, "first batch is the first keys"); eq(asked[#asked], 1000 + VD.REQUEST_BUDGET, "batch end")
    eq(#rows1, 0, "nothing loaded yet"); eq(st1.loading, 200, "every uncached key is loading")
    for i = 1, VD.REQUEST_BUDGET do loaded[1000 + i] = true; A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 1000 + i, true) end
    asked = {}
    local rows2 = VD.Compute(opts)
    eq(#asked, VD.REQUEST_BUDGET, "next Compute after the arrivals requests the next batch")
    eq(asked[1], 1001 + VD.REQUEST_BUDGET, "the arrived items cost no request")
    eq(#rows2, VD.REQUEST_BUDGET, "the arrived items evaluate from the cache")
    C_Item = realItem
    VD.ResetCache()
  end

  -- ## Vendor buys are not resale stock: no Outcomes item, class record or stuck count after 7 days -------
  do
    fresh()
    local db = A.DB.Get()
    local classes = { [1] = { 7, 9 }, [2] = { 7, 9 } }
    local opts = { classOf = function(id) local c = classes[id]; if c then return c[1], c[2] end end }
    local function buy(id, t, qty, price, snipe)
      db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = "Item" .. id, qty = qty, price = price,
        unit = math.floor(price / qty), char = "Hero-Realm", house = "R-A", snipe = snipe }
    end
    buy(1, NOW - 30 * 86400, 1, 100)                                                 -- a plain lot: stuck
    buy(2, NOW - 30 * 86400, 2, 400, { level = "medium", profit = 50, purpose = "vendor" })
    A.Data.Changed()
    local out = A.Outcomes.Get(db, NOW, opts)
    eq(out.items[2], nil, "vendor buy: no item record")
    eq(out.classes["7:9"].lots, 1, "vendor buy: not in the subclass record")
    eq(out.classes["7"].stuck, 1, "vendor buy: not stuck after 7 days")
    eq(out.items[1].stuck, 1, "the plain lot is stuck, so the stuck count is live")
  end
  VD.ResetCache()

  -- ## One item info cache: both walks ask the client once per id, and an item that loads later reaches both --
  do
    local loaded, calls = {}, {}
    local realItem = C_Item
    local gearOf = { [2001] = { 4, 1 }, [2002] = { 2, 8 }, [2003] = { 4, 2 } } -- armor, weapon, armor; 2004 is a consumable
    C_Item = {
      GetItemInfoInstant = function(id) local g = gearOf[id] or { 0, 0 }; return id, nil, nil, nil, nil, g[1], g[2] end,
      GetItemInfo = function(id)
        calls[id] = (calls[id] or 0) + 1
        if not loaded[id] then return nil end
        local g = gearOf[id] or { 0, 0 }
        return "Item " .. id, "|cffffffff|Hitem:" .. id .. "|r", 3, 40, nil, nil, nil, nil, "INVTYPE_CHEST", nil, 100, g[1], g[2]
      end,
    }
    for _, id in ipairs({ 2001, 2002, 2004 }) do loaded[id] = true end
    local keys = { "2001", "2002", "2003", "2004" }
    VD.ResetCache()
    for _, w in ipairs({ DD, VD }) do w.ItemInfo(2001); w.ItemInfo(2002); w.ItemInfo(2004) end
    eq(calls[2001], 1, "GetItemInfo asked once for a loaded gear item across both walks")
    eq(calls[2002], 1, "once for the second gear item")
    eq(calls[2004], 1, "a non-gear item: Vendor asks once, the Enchanting walk never asks")
    eq(DD.ItemInfo(2001), VD.ItemInfo(2001), "both walks read the same entry")
    local v0 = VD.InfoVersion()
    eq(VD.ItemInfo(2003), nil, "an unloaded item is loading for Vendor"); eq(DD.ItemInfo(2003), nil, "and for Enchanting")
    eq(calls[2003], 1, "the unloaded item is requested once across both walks")
    loaded[2003] = true; A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 2003, true)
    eq(VD.InfoVersion(), v0 + 1, "one arrival moves the version once"); eq(DD.InfoVersion(), VD.InfoVersion(), "the same version for both lists")
    local a, b = DD.ItemInfo(2003), VD.ItemInfo(2003)
    eq(a and a.name, "Item 2003", "the Enchanting walk picks up the item that loaded later")
    eq(b and b.vendor, 100, "the Vendor walk picks it up with its vendor price"); eq(a, b, "as the same entry")
    eq(calls[2003], 2, "one request, one read after the arrival")
    eq(a.subclassID, 2, "the entry carries Enchanting's subclass"); eq(a.classID, 4, "and the class")
    -- an item the server does not know: no row for either walk, no re-ask
    A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 2005, false)
    VD.ResetCache()
    gearOf[2005] = { 4, 1 }
    eq(VD.ItemInfo(2005), nil, "unloaded 2005 for Vendor"); A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 2005, false)
    eq(DD.ItemInfo(2005), nil, "a failed item is no gear for Enchanting"); eq(VD.ItemInfo(2005).vendor, 0, "and a zero-price entry for Vendor")
    C_Item = realItem
    VD.ResetCache()
  end
end

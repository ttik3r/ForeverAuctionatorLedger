-- Tests for ignored items (Source/Ledger/IgnoredItems.lua, FAL-294): the marks, /fal ignore and /fal unignore, the
-- saved data, and every list that leaves an ignored item out (the bag lists, the deals, the Sniper picks, Flips, the
-- Mail helper). The Sniper scan, the shared deal walks and the menus are checked in tests/run.lua, tests/de_deals.lua,
-- tests/vendor_deals.lua and tests/ui_smoke.lua.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local I, K, SA, X = A.IgnoredItems, A.Kept, A.SellAdvisor, A.Export
  local names = { [100] = "beta", [101] = "Alpha", [102] = "gamma" }
  local realNameOf = A.Market.NameOf
  A.Market.NameOf = function(id) return names[id] end

  -- ## Marks: account-wide by item ID, apart from Kept
  fresh()
  local db = A.DB.Get()
  eq(I.Is(db, 100), false, "nothing ignored on a new save")
  eq(I.Set(db, 100, true, NOW), true, "marking changes"); eq(I.Is(db, 100), true, "marked")
  eq(db.ignoredItems[100], NOW, "the mark holds when it was made")
  eq(I.Set(db, 100, true), false, "marking twice changes nothing")
  eq(I.Set(db, "100", true), false, "only item IDs are marked")
  eq(K.Is(db, 100), false, "ignoring an item does not keep it")
  eq(I.IsID(100), true, "IsID reads the loaded save")
  eq(I.Set(db, 100, false), true, "unmarking changes"); eq(I.Is(db, 100), false, "let go")
  I.Set(db, 100, true); I.Set(db, 101, true); I.Set(db, 102, true); I.Set(db, 999, true)
  eq(table.concat(I.List(db), ","), "101,100,102,999", "listed by name, case-insensitive, unnamed items last")
  local ready = A.DB.ready
  A.DB.ready = false
  eq(I.IsID(100), false, "IsID is false, not an error, before the saved variables are ready")
  A.DB.ready = ready
  eq(I.Is(nil, 100), false, "Is without a save")
  eq(I.Clear(db), 4, "clear says how many went"); eq(#I.List(db), 0, "nothing ignored after clear")
  eq(I.Clear(db), 0, "clearing nothing")

  K.Set(db, 100, true, NOW)
  I.Set(db, 100, true, NOW)
  eq(table.concat(K.List(db), ","), "", "ignoring a kept item takes it out of Kept")
  K.Set(db, 100, true, NOW)
  eq(I.Is(db, 100), false, "keeping an ignored item brings it back")
  eq(K.Is(db, 100), true, "it is now kept")
  K.Set(db, 100, false)

  -- ## Filter: the list itself when nothing is ignored, else a copy without the ignored items
  local list = { { itemID = 1 }, { itemID = 2 }, { itemID = 3 } }
  eq(I.Filter(db, list), list, "nothing ignored: the same list, no copy")
  I.Set(db, 2, true)
  local kept = I.Filter(db, list)
  eq(#kept == 2 and kept[1].itemID == 1 and kept[2].itemID == 3, true, "an ignored entry is dropped, the order stays")
  eq(#list, 3, "the input list is not changed")
  eq(I.Filter(db, { { itemID = 5 } })[1].itemID, 5, "an unmarked list passes whole")
  I.Clear(db)

  -- ## /fal ignore, /fal unignore
  local said = {}
  local realPrint = A.Print
  A.Print = function(m) said[#said + 1] = m end
  A.SlashHandler("ignore")
  eq(said[#said]:find("nothing ignored", 1, true) ~= nil, true, "empty list says how to ignore")
  A.SlashHandler("ignore 101")
  eq(I.Is(db, 101), true, "ignored by item ID"); eq(said[#said]:find("ignoring Alpha", 1, true) ~= nil, true, "names the item")
  A.SlashHandler("ignore 101")
  eq(I.Is(db, 101), true, "ignoring twice keeps it"); eq(said[#said], "Alpha is already ignored", "says so")
  A.SlashHandler("ignore |cffffffff|Hitem:102::::::::70:::::|h[gamma]|h|r")
  eq(I.Is(db, 102), true, "ignored by link")
  A.SlashHandler("ignore")
  eq(said[#said], "ignored (2): Alpha, gamma", "lists the ignored items by name")
  A.SlashHandler("unignore 101")
  eq(I.Is(db, 101), false, "unignore lets it go"); eq(said[#said], "no longer ignoring Alpha", "says so")
  A.SlashHandler("unignore 101")
  eq(said[#said], "Alpha is not ignored", "unignoring an item that is not ignored")
  A.SlashHandler("ignore nosuchitem")
  eq(said[#said]:find("/fal ignore", 1, true) ~= nil, true, "unknown item: usage")
  A.SlashHandler("unignore")
  eq(said[#said]:find("/fal unignore", 1, true) ~= nil, true, "unignore without an item: usage")
  eq(I.Is(db, 102), true, "usage changes nothing")
  A.SlashHandler("unignore clear")
  eq(I.Is(db, 102), true, "unignore does not take the clear word")
  A.SlashHandler("ignore CLEAR")
  eq(I.Is(db, 102), false, "clear lets everything go"); eq(said[#said], "1 ignored items listed again", "clear says how many")
  local what, id = I.Parse(db, "  101 ")
  eq(what == "item" and id == 101, true, "Parse: an item ID, trimmed")
  eq(I.Parse(db, ""), "list", "Parse: nothing lists"); eq(I.Parse(db, "clear"), "clear", "Parse: clear")
  eq(I.Parse(db, "zzz nonsense"), nil, "Parse: no such item")
  A.Print = realPrint

  -- ## Saved with the export string, merged on import, kept by Erase records
  I.Set(db, 100, true, NOW); I.Set(db, 101, true, NOW)
  local str = X.Build(db, NOW)
  local parsed = assert(X.Parse(str))
  eq(parsed.data.ignoredItems and parsed.data.ignoredItems[100], NOW, "the export string holds the marks")
  fresh()
  db = A.DB.Get()
  I.Set(db, 102, true, NOW)
  K.Set(db, 100, true, NOW)
  X.Merge(db, parsed.data)
  eq(I.Is(db, 100) and I.Is(db, 101) and I.Is(db, 102), true, "a merge import adds the marks to the ones here")
  eq(I.Count(db), 3, "and no more")
  eq(K.Is(db, 100), false, "Ignore wins when a merge would leave both marks")
  A.DB.EraseRecords()
  eq(I.Is(A.DB.Get(), 100), true, "erasing records keeps the marks")

  -- ## The bag lists: an ignored item is in no group, outside the totals, and is not counted as skipped
  fresh()
  db = A.DB.Get()
  local function item(id, count, v) return { itemID = id, count = count, verdict = v } end
  local items = {
    item(1, 2, { best = "ah", net = 1000 }),
    item(2, 1, { best = "vendor", net = 50 }),
    item(3, 3, { best = "ah", net = 400 }),
  }
  local last = SA.Group(items)
  last.items, last.skipped, last.t, last.ah = items, { count = 0 }, NOW, "faction"
  local realState, realListeners = SA.state.result, SA.listeners
  SA.state.result, SA.listeners = last, {}
  local got
  SA.Subscribe(function(r) got = r end)
  I.Set(db, 1, true)
  eq(got ~= nil and got == SA.state.result, true, "listeners get the regrouped result")
  local units = {}
  for _, g in ipairs(got.groups) do for _, it in ipairs(g.items) do units[it.itemID] = (units[it.itemID] or 0) + it.count end end
  eq(units[1], nil, "the ignored item is in no group"); eq(units[2], 1, "the others stay"); eq(units[3], 3, "the others stay (2)")
  eq(got.total, 50 + 1200, "and the total drops it")
  eq(#got.items, 2, "the regrouped items drop it too, so the next regroup keeps it out")
  I.Set(db, 2, true)
  eq(SA.state.result.total, 1200, "a second mark regroups again")
  SA.state.result, SA.listeners = realState, realListeners

  -- a bag pass reads the slots but leaves an ignored item out, without counting it as skipped
  fresh()
  db = A.DB.Get()
  local queue = {}
  local realAfter, realContainer, realEval = SA.after, C_Container, SA.Evaluate
  SA.after = function(_, fn) queue[#queue + 1] = fn end
  local function drain() while #queue > 0 do table.remove(queue, 1)() end end
  local bag = {
    { itemID = 501, stackCount = 2, hyperlink = "|Hitem:501|h[Cheap]|h" },
    { itemID = 502, stackCount = 1, hyperlink = "|Hitem:502|h[Thing]|h" },
    { itemID = 503, stackCount = 4, hyperlink = "|Hitem:503|h[Stuff]|h" },
  }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and #bag or 0 end,
    GetContainerItemInfo = function(b, s) return b == 0 and bag[s] or nil end }
  SA.Evaluate = function() return { best = "ah", net = 100 } end
  realState, realListeners = SA.state.result, SA.listeners
  SA.listeners = {}
  local scanned
  SA.Subscribe(function(r) scanned = r end)
  I.Set(db, 502, true)
  eq(SA.Scan(), true, "scan starts"); drain()
  local ids = {}
  for _, it in ipairs(scanned.items) do ids[#ids + 1] = it.itemID end
  table.sort(ids)
  eq(table.concat(ids, ","), "501,503", "an ignored item is not read into the bag list")
  eq(scanned.skipped.count, 0, "and not counted as skipped")
  -- The bag snapshot can outlive an Ignore click: don't publish an item read before the click.
  SA.Evaluate = function(it)
    if it.itemID == 501 then I.Set(db, 503, true) end
    return { best = "ah", net = 100 }
  end
  SA.Scan(); drain()
  eq(#scanned.items == 1 and scanned.items[1].itemID == 501, true, "an item ignored during a bag pass never reappears")
  I.Set(db, 503, false)
  SA.Evaluate = function() return { best = "ah", net = 100 } end
  I.Set(db, 502, false)
  scanned = nil
  SA.Scan(); drain()
  eq(#scanned.items, 3, "let go: the next bag pass lists it again")
  SA.after, C_Container, SA.Evaluate = realAfter, realContainer, realEval
  SA.state.result, SA.listeners = realState, realListeners

  -- ## Deals from recipes (Craft for vendor): an ignored product is no deal
  fresh()
  db = A.DB.Get()
  local VD = A.VendorDeals
  VD.ResetCache()
  local function rec(o, q, r, n) return { o = o, q = q, r = r, n = n or ("Item " .. o), p = "Tailoring" } end
  local buy = { [10] = 100, [11] = 40 }
  local function buyOf(itemID) return buy[itemID], "auctionator" end
  local vend = { [100] = 500, [102] = 700 }
  local function infoOf(itemID) return { name = "P" .. itemID, vendor = vend[itemID] or 0 } end
  local crafts = {
    [1] = rec(100, 1, { { 10, 4 } }, "Bolt"),            -- cost 400, vendor 500
    [3] = rec(102, 2, { { 10, 3 }, { 11, 5 } }, "Pair"), -- cost 500, vendor 1400
  }
  local DM = A.DealMath
  local savedQuality = DM.Quality
  DM.Quality = function() return { ok = true } end -- DealMath trusts the materials' AH prices
  local function craftRows() return (VD.CraftCompute({ db = db, now = NOW, recipes = crafts, buyOf = buyOf, infoOf = infoOf })) end
  eq(#craftRows(), 2, "both crafts pay off")
  db.recipes = crafts
  local sell = { [100] = 500, [102] = 700 }
  -- DEDeals.ItemMarket, stubbed: the product sells within the day at its price
  local function marketOf(id)
    return { q = { ok = true }, ok = sell[id] ~= nil, sell = sell[id], demand = math.huge, listed = 0, deposit = 0 }
  end
  local function resaleRows()
    return A.Crafting.Rows(db, buyOf, {}, function() return 0 end, nil, marketOf)
  end
  eq(#resaleRows(), 2, "both products in Crafts")
  I.Set(db, 100, true)
  I.Set(db, 10, true)
  local resale = resaleRows()
  eq(#resale == 1 and resale[1].itemID == 102, true, "Crafts hides an ignored output but still uses an ignored reagent")
  local rows = craftRows()
  eq(#rows == 1 and rows[1].recipeID == 3, true, "an ignored product's craft is no deal")
  I.Set(db, 100, false)
  eq(#craftRows(), 2, "let go: the craft is back")
  DM.Quality = savedQuality

  -- ## Sniper picks: an ignored item is no pick
  fresh()
  db = A.DB.Get()
  local P = A.SniperPicks
  local data = { ["1"] = { 600, 1000 }, ["11"] = { 650, 1000 } } -- key -> { price now, usual price }
  local function picks()
    local o = { db = db, now = NOW, keys = { "1", "11" }, cut = 0.05, pct = 0.7, minVolume = 5, minProfit = 300,
      keepOf = function() return 20 end,
      qualityOf = function(key) local d = data[key]; return d and { price = d[2], safe = d[2], sigma = 0, days = 14, volume = 20 } or { days = 0 } end,
      currentOf = function(key) return data[key] and data[key][1] end, ageOf = function() return 0 end,
      heldOf = function() return 0 end, roiOf = function() return nil end }
    local out, st = P.Compute(o)
    local by = {}
    for _, r in ipairs(out) do by[r.itemID] = r end
    return out, by, st
  end
  local prows, pby = picks()
  eq(#prows, 2, "both items are picks")
  I.Set(db, 1, true)
  prows, pby = picks()
  eq(#prows == 1 and pby[11] ~= nil and pby[1] == nil, true, "an ignored item is no pick")
  I.Set(db, 1, false)
  eq(#picks(), 2, "let go: a pick again")

  -- ## Flips: an ignored item has no flips and no open position
  fresh()
  db = A.DB.Get()
  local F, DAY = A.Flips, 86400
  local T0 = NOW - 30 * DAY
  local function addBuy(id, name, t, qty, price)
    db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = qty, price = price,
      unit = math.floor(price / qty), char = "A-R", house = "R-A" }
  end
  local function addSale(id, name, t, qty, gross, cut)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = qty, gross = gross, cut = cut,
      char = "A-R", house = "R-A" }
  end
  addBuy(100, "Foo", T0, 10, 1000); addSale(100, "Foo", T0 + DAY, 10, 2000, 100)
  addBuy(101, "Bar", T0, 5, 500); addSale(101, "Bar", T0 + DAY, 5, 900, 45)
  addBuy(102, "Baz", T0, 3, 300) -- never sold: an open position
  local function flips() return F.Compute(db, "all", nil, NOW, { valueOf = function() return nil end }) end
  local r = flips()
  eq(#r.flips, 2, "two flips"); eq(#r.open, 1, "one open position"); eq(r.summary.count, 2, "summary counts both")
  I.Set(db, 100, true); I.Set(db, 102, true)
  r = flips()
  eq(#r.flips == 1 and r.flips[1].itemID == 101, true, "an ignored item has no flip")
  eq(#r.open, 0, "an ignored item has no open position")
  eq(r.summary.count, 1, "the summary leaves it out too")
  eq(#db.sales, 2, "the records stay")
  I.Clear(db)
  eq(#flips().flips, 2, "let go: the flip is back")

  -- ## Mail helper: an ignored item is on no route
  fresh()
  db = A.DB.Get()
  local MH = A.MailHelper
  local saved = { C_Container = C_Container, LibStub = LibStub, BAGANATOR_CONFIG = BAGANATOR_CONFIG, Baganator = Baganator,
    Syndicator = Syndicator, Bagnon_Sets = Bagnon_Sets, Evaluate = SA.Evaluate }
  local mbag = { { id = 101, name = "Silk" }, { id = 102, name = "Green Sword" }, { id = 103, name = "Other Sword" } }
  C_Container = {
    GetContainerNumSlots = function(b) return b == 0 and #mbag or 0 end,
    GetContainerItemInfo = function(b, s)
      local it = b == 0 and mbag[s]
      if not it then return nil end
      return { itemID = it.id, stackCount = 1, hyperlink = "|cff1eff00|Hitem:" .. it.id .. "::::::::|h[" .. it.name .. "]|h|r" }
    end,
  }
  LibStub, BAGANATOR_CONFIG, Baganator, Syndicator, Bagnon_Sets = nil, nil, nil, nil, nil
  local verdict = { [101] = "ah", [102] = "de", [103] = "de" }
  SA.Evaluate = function(e) return { best = verdict[e.itemID] } end
  local function routeIDs(route)
    local out = {}
    for _, e in ipairs(MH.Scan().routes[route].items) do out[#out + 1] = e.itemID end
    return table.concat(out, ",")
  end
  eq(routeIDs(1), "101", "the AH route"); eq(routeIDs(2), "102,103", "the Disenchant route")
  I.Set(db, 102, true); I.Set(db, 101, true)
  eq(routeIDs(1), "", "an ignored item is not on the AH route"); eq(routeIDs(2), "103", "nor on the Disenchant route")
  C_Container, LibStub, BAGANATOR_CONFIG, Baganator = saved.C_Container, saved.LibStub, saved.BAGANATOR_CONFIG, saved.Baganator
  Syndicator, Bagnon_Sets, SA.Evaluate = saved.Syndicator, saved.Bagnon_Sets, saved.Evaluate

  A.Market.NameOf = realNameOf
  fresh(); A.Data.Changed()
end

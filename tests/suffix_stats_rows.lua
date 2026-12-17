-- FAL-540: the trade-stat rows per random-suffix version: Query.Items / ItemsOf / ListedQty, Results (stop list, stop
-- rows, aging stock), Flips, Cost and Capital. One item id traded as the plain item and as two versions ("of the
-- Owl", "of the Bear"): each is an item of its own, its rows, cost basis, flips and held stock are its own, and the plain
-- item's exclude every version's.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local Q, RS, F, CP, Cost = A.Query, A.Results, A.Flips, A.Capital, A.Cost
  local DAY = 86400
  local ID = 7455
  local PLAIN_N, OWL_N, BEAR_N = "Elder's Boots", "Elder's Boots of the Owl", "Elder's Boots of the Bear"
  local GR_OWL, GR_BEAR = "gr:7455:4", "gr:7455:12"
  local CHAR = "Hero-Realm-Alliance"

  -- the suffix labels of Auctionator's keys: a row that holds only a key (held stock) is named from them
  local live = A.History
  dofile("ForeverAuctionatorLedger/Source/Integration/AuctionatorHistory.lua")
  local saveA = Auctionator
  Auctionator = { Constants = {}, Utilities = { SuffixLabels = { [4] = "of the Owl", [12] = "of the Bear" } } }

  fresh()
  local db = A.DB.Get()
  db.versionsPending = nil
  local NAME_OF = { [false] = PLAIN_N, [GR_OWL] = OWL_N, [GR_BEAR] = BEAR_N }
  local function rec(vk, t, extra)
    local r = { id = A.DB.NextId(), itemID = ID, itemName = NAME_OF[vk or false], vk = vk, t = NOW - t * DAY, char = CHAR,
      house = "R-A" }
    for k, v in pairs(extra) do r[k] = v end
    return r
  end
  local function buy(vk, t, qty, price) table.insert(db.purchases, rec(vk, t, { qty = qty, price = price, unit = price / qty })) end
  local function sell(vk, t, qty, gross, cut) table.insert(db.sales, rec(vk, t, { qty = qty, gross = gross, cut = cut, depositBack = 20 })) end
  local function fail(vk, t, qty, lost) table.insert(db.failures, rec(vk, t, { qty = qty, kind = "expired", depositLost = lost })) end
  buy(nil, 25, 4, 4000)                -- plain: 4 bought at 1000 each, 2 sold, 1 expired
  sell(nil, 20, 2, 3000, 150)
  fail(nil, 19, 1, 10)
  buy(GR_OWL, 24, 2, 20000)            -- Owl: 2 bought at 10000 each, 1 sold
  sell(GR_OWL, 18, 1, 15000, 750)
  buy(GR_BEAR, 23, 3, 9000)            -- Bear: 3 bought at 3000 each, none sold, 6 expired over three postings
  for _ = 1, 3 do fail(GR_BEAR, 17, 2, 200) end
  -- one Bear listed, with the deposit it posted
  db.postings[901] = { id = 901, itemID = ID, itemName = BEAR_N, vk = GR_BEAR, t = NOW - 3600, char = CHAR, qty = 1,
    remaining = 1, unit = 9500, deposit = 100, duration = 3, state = "open", house = "R-A" }
  -- held: 2 plain, 1 Owl and 2 Bear in the bags (the third Bear is the listed one)
  A.Inventory.Set(db, CHAR, "bags", { [ID] = 5 }, NOW, { [ID] = { [GR_OWL] = 1, [GR_BEAR] = 2 } })
  A.Data.Changed()

  local function byVK(rows)
    local out = {}
    for _, r in ipairs(rows) do out[r.vk or "plain"] = r end
    return out
  end

  -- ## Query.Items: a row per version, with its own quantities and cost basis
  local rows = Q.Items(db, "all", nil, NOW)
  eq(#rows, 3, "Items: the plain item and each version are three rows")
  local it = byVK(rows)
  eq(it.plain and it.plain.soldQty, 2, "Items: the plain item's sales are its own")
  eq(it.plain and it.plain.boughtQty, 4, "Items: the plain item's purchases")
  eq(it.plain and it.plain.expiredQty, 1, "Items: the plain item's expired units")
  eq(it.plain and it.plain.avgCost, 1000, "Items: the plain item's cost basis")
  eq(it[GR_OWL] and it[GR_OWL].soldQty, 1, "Items: the Owl's sales")
  eq(it[GR_OWL] and it[GR_OWL].boughtQty, 2, "Items: the Owl's purchases")
  eq(it[GR_OWL] and it[GR_OWL].avgCost, 10000, "Items: the Owl's cost basis is its own, not the plain item's")
  eq(it[GR_OWL] and it[GR_OWL].itemName, OWL_N, "Items: the Owl's row carries its own name")
  eq(it[GR_OWL] and it[GR_OWL].itemID, ID, "Items: and the item id")
  eq(it[GR_BEAR] and it[GR_BEAR].soldQty, 0, "Items: the Bear sold nothing")
  eq(it[GR_BEAR] and it[GR_BEAR].expiredQty, 6, "Items: the Bear's expired units")
  eq(it[GR_BEAR] and it[GR_BEAR].avgCost, 3000, "Items: the Bear's cost basis")
  eq(it.plain and it.plain.stop, nil, "Items: the plain item is no stop-posting row, the Bear's expiries are not its own")
  eq(it[GR_BEAR] and it[GR_BEAR].stop ~= nil, true, "Items: the Bear is")
  local ls = Q.ListedQty(db, NOW)
  eq(ls.byVK[GR_BEAR], 1, "ListedQty: the Bear's listed unit, at its own key")
  eq(ls.byID[ID], nil, "ListedQty: none of it listed under the plain item")
  eq(ls.byName[BEAR_N], 1, "ListedQty: and under its own name")

  -- ## Cost basis: an override of a version is its own
  Cost.SetOverride(db, { itemID = ID, vk = GR_OWL }, 777)
  eq((Cost.Basis(db, { itemID = ID, name = OWL_N, vk = GR_OWL })), 777, "Cost: the Owl's override")
  eq((Cost.Basis(db, { itemID = ID, name = PLAIN_N })), 1000, "Cost: the plain item has none of the Owl's override")
  Cost.SetOverride(db, { itemID = ID, vk = GR_OWL }, nil)
  eq((Cost.Basis(db, { itemID = ID, name = OWL_N, vk = GR_OWL })), 10000, "Cost: the Owl's purchases once it is cleared")
  eq(Cost.Key({ itemID = ID, vk = GR_OWL }), GR_OWL, "Cost: a version's key")
  eq(Cost.Key({ itemID = ID }), "7455", "Cost: the plain item's key")

  -- ## Results: stop list, stop rows, action rows
  local list = RS.StopList(db, NOW)
  eq(list.byVK[GR_BEAR] ~= nil, true, "StopList: the Bear is on it, by its own key")
  eq(list.byID[ID], nil, "StopList: the plain item is not")
  eq(RS.StopOf(db, { itemID = ID, vk = GR_BEAR, name = BEAR_N }, NOW) ~= nil, true, "StopOf: the Bear is a stop")
  eq(RS.StopOf(db, { itemID = ID, name = PLAIN_N }, NOW), nil, "StopOf: the plain item is not")
  eq(RS.StopOf(db, { itemID = ID, vk = GR_OWL, name = OWL_N }, NOW), nil, "StopOf: nor the Owl")
  eq(list.byVK[GR_BEAR], (RS.StopOf(db, { itemID = ID, vk = GR_BEAR, name = BEAR_N }, NOW)),
    "StopOf: the same reason the list gives")

  local prices = { [ID] = 2000, [GR_BEAR] = 9000 } -- the Owl has no price of its own
  local asked = {}
  local function valueOf(key) asked[key] = true; return prices[key] end
  local R = RS.Compute(db, "30d", nil, NOW, nil, { valueOf = valueOf, vendorOf = function() end, classOf = function() end,
    className = function() return "Armor" end, nameOf = function() return PLAIN_N end })
  eq(#R.stop.rows, 1, "Compute: one stop row")
  local sr = R.stop.rows[1]
  eq(sr and sr.vk, GR_BEAR, "Compute: it is the Bear's")
  eq(sr and sr.itemName, BEAR_N, "Compute: with its own name")
  eq(sr and sr.expiredQty, 6, "Compute: its own expired units")
  eq(asked[GR_BEAR], true, "Compute: the stop row is priced at the Bear's key")
  eq(sr and sr.verdict ~= nil, true, "Compute: so it has a verdict")
  local earners = byVK(R.earners.items)
  eq(earners.plain ~= nil and earners[GR_OWL] ~= nil, true, "Compute: the plain item and the Owl are earners of their own")
  eq(earners[GR_OWL] and earners[GR_OWL].soldQty, 1, "Compute: the Owl's units")
  eq(earners.plain and earners.plain.soldQty, 2, "Compute: the plain item's units")
  prices[GR_BEAR] = nil
  asked = {}
  R = RS.Compute(db, "30d", nil, NOW, nil, { valueOf = valueOf, vendorOf = function() end, classOf = function() end,
    className = function() return "Armor" end, nameOf = function() return PLAIN_N end })
  eq(asked[GR_BEAR], true, "Compute: an unpriced Bear is still asked at its own key")
  eq(R.stop.rows[1] and R.stop.rows[1].verdict, nil, "Compute: the Bear has no price, so no verdict: the item id's 2000 is not its")
  prices[GR_BEAR] = 9000

  -- ## Flips pair a version's purchase only with that version's sale
  local FL = F.Compute(db, "all", nil, NOW, { valueOf = valueOf })
  local flip = {}
  for _, f in ipairs(FL.flips) do flip[f.vk or "plain"] = f end
  eq(#FL.flips, 2, "Flips: the plain sale and the Owl's")
  eq(flip.plain and flip.plain.cost, 2000, "Flips: the plain sale is paid at the plain purchase's price")
  eq(flip[GR_OWL] and flip[GR_OWL].cost, 10000, "Flips: the Owl's sale at the Owl's purchase, not the cheaper plain one")
  eq(flip[GR_OWL] and flip[GR_OWL].net, 15000 - 750 - 10000, "Flips: the Owl's profit")
  eq(flip.plain and flip.plain.net, 3000 - 150 - 2000, "Flips: the plain item's profit")
  eq(flip[GR_BEAR], nil, "Flips: the Bear sold nothing")
  eq(FL.summary.unmatchedQty, 0, "Flips: no sale left without a purchase of its own version")
  local open = {}
  for _, p in ipairs(FL.open) do open[p.vk or "plain"] = p end
  eq(open.plain and open.plain.qty, 2, "Flips: two plain units still open")
  eq(open[GR_OWL] and open[GR_OWL].qty, 1, "Flips: one Owl")
  eq(open[GR_BEAR] and open[GR_BEAR].qty, 3, "Flips: three Bear")
  eq(open[GR_BEAR] and open[GR_BEAR].value, 9000, "Flips: the Bear lot at the Bear's price")
  eq(open[GR_OWL] and open[GR_OWL].value, nil, "Flips: the Owl lot has none, not the item id's")
  eq(open.plain and open.plain.value, 2000, "Flips: the plain lot at the item id's")
  eq(open[GR_BEAR] and open[GR_BEAR].priceKey, GR_BEAR, "Flips: the Bear lot's price key")
  eq(open.plain and open.plain.priceKey, ID, "Flips: the plain lot's price key")
  local roi = F.ItemROI(ID, PLAIN_N, db)
  eq(roi and roi.profit, 850, "ItemROI: the plain item's own flips")
  roi = F.ItemROI(ID, OWL_N, db, GR_OWL)
  eq(roi and roi.profit, 4250, "ItemROI: the Owl's own flips")
  eq(F.ItemROI(ID, BEAR_N, db, GR_BEAR), nil, "ItemROI: the Bear was never flipped, whatever the others did")

  -- ## Aging stock: a row per version, each at its own price
  local function aging() return RS.Aging(db, nil, NOW, nil, { valueOf = valueOf, nameOf = function() return PLAIN_N end }) end
  local ag = aging()
  local ar = byVK(ag.rows)
  eq(#ag.rows, 3, "aging: a row per version")
  eq(ar.plain and ar.plain.qty, 2, "aging: the plain item's units")
  eq(ar[GR_OWL] and ar[GR_OWL].qty, 1, "aging: the Owl's")
  eq(ar[GR_BEAR] and ar[GR_BEAR].qty, 3, "aging: the Bear's, the listed one with them")
  eq(ar.plain and ar.plain.value, 4000, "aging: the plain row at the item id's price")
  eq(ar[GR_BEAR] and ar[GR_BEAR].value, 27000, "aging: the Bear row at the Bear's")
  eq(ar[GR_OWL] and ar[GR_OWL].value, nil, "aging: the Owl has no price: its row is unpriced, not at the item id's")
  eq(ag.unpriced, 1, "aging: one row unpriced")
  eq(ag.qty, 6, "aging: six units")
  eq(ag.value, 4000 + 27000, "aging: the value of the priced rows")
  eq(ar[GR_OWL] and ar[GR_OWL].itemName, OWL_N, "aging: the Owl's row is named by its suffix")

  -- ## Capital: a row per held version
  local function capital()
    return CP.Compute(db, nil, NOW, nil, { valueOf = valueOf, latestOf = valueOf, vendorOf = function() end,
      vendorOnlyOf = function() end, nameOf = function() return PLAIN_N end })
  end
  local C = capital()
  local cut = C.cut
  local function net(v) return v - math.floor(v * cut) end
  local cr = byVK(C.rows)
  eq(#C.rows, 3, "Capital: one row per version held")
  eq(cr.plain and cr.plain.held, 2, "Capital: the plain item's units")
  eq(cr[GR_OWL] and cr[GR_OWL].held, 1, "Capital: the Owl's")
  eq(cr[GR_BEAR] and cr[GR_BEAR].held, 3, "Capital: the Bear's")
  eq(cr[GR_BEAR] and cr[GR_BEAR].ah, 1, "Capital: of which one listed")
  eq(cr[GR_BEAR] and cr[GR_BEAR].bags, 2, "Capital: and two in the bags")
  eq(cr.plain and cr.plain.unitCost, 1000, "Capital: the plain item's cost")
  eq(cr[GR_OWL] and cr[GR_OWL].unitCost, 10000, "Capital: the Owl's cost is its own")
  eq(cr[GR_BEAR] and cr[GR_BEAR].unitCost, 3000, "Capital: the Bear's cost")
  eq(cr[GR_OWL] and cr[GR_OWL].itemName, OWL_N, "Capital: a version's row is named by its suffix")
  eq(cr.plain and cr.plain.itemName, PLAIN_N, "Capital: the plain row by the item's name")
  eq(cr.plain and cr.plain.itemID == ID and cr[GR_OWL] and cr[GR_OWL].itemID == ID, true, "Capital: all of the one item id")
  eq(cr[GR_OWL] and cr[GR_OWL].value, nil, "Capital: the Owl has no price, so its row is not priced from the item id")
  eq(cr[GR_OWL] and cr[GR_OWL].counted, nil, "Capital: and is not counted")
  eq(cr.plain and cr.plain.value, 2 * net(2000), "Capital: the plain row keeps its value")
  eq(cr[GR_BEAR] and cr[GR_BEAR].value, 3 * net(9000), "Capital: the Bear at its own price")
  eq(cr[GR_BEAR] and cr[GR_BEAR].marketValue, 3 * 9000, "Capital: market value, each version at its price")
  eq(cr.plain and cr.plain.age, 25 * DAY, "Capital: the plain row's age")
  eq(cr[GR_BEAR] and cr[GR_BEAR].age, 23 * DAY, "Capital: the Bear's age")
  eq(C.qty, 6, "Capital: units in all")
  eq(C.items, 3, "Capital: three items")
  eq(C.counted, 2, "Capital: two counted")
  eq(C.uncounted, 1, "Capital: the unpriced Owl is not")
  eq(C.unpricedQty, 1, "Capital: its unit is unpriced")
  eq(C.value, 2 * net(2000) + 3 * net(9000), "Capital: the value totals the priced rows")
  eq(C.cost, 2 * 1000 + 3 * 3000, "Capital: and the cost the same rows'")
  eq(C.chars[1] and C.chars[1].value, C.value, "Capital: the character's value adds up")
  eq(C.chars[1] and C.chars[1].unpricedQty, 1, "Capital: and its unpriced units")
  prices[GR_OWL] = 12000
  C = capital()
  cr = byVK(C.rows)
  eq(cr[GR_OWL] and cr[GR_OWL].value, net(12000), "Capital: the Owl at its own price once it has one")
  eq(C.counted, 3, "Capital: all three counted")
  eq(C.value, 2 * net(2000) + 3 * net(9000) + net(12000), "Capital: totals with every row priced")
  prices[GR_OWL] = nil
  -- a tag that names the Owl's version matches its row only
  local seen = {}
  CP.Compute(db, nil, NOW, { tagMatch = function(item) seen[item.vk or "plain"] = true; return item.vk == GR_OWL end }, {
    valueOf = valueOf, latestOf = valueOf, vendorOf = function() end, vendorOnlyOf = function() end,
    nameOf = function() return PLAIN_N end })
  eq(seen.plain and seen[GR_OWL] and seen[GR_BEAR], true, "Capital: the tag filter is asked once per version, with its vk")

  -- ## a record with only a name joins the version of that name
  table.insert(db.sales, { id = A.DB.NextId(), itemName = OWL_N, qty = 3, gross = 300, cut = 0, t = NOW - DAY, char = CHAR })
  A.Data.Changed()
  rows = Q.Items(db, "all", nil, NOW)
  eq(#rows, 3, "Items: the name-only record makes no row of its own")
  eq(byVK(rows)[GR_OWL].soldQty, 4, "Items: it joins the Owl")
  eq(byVK(rows).plain.soldQty, 2, "Items: not the plain item")

  Auctionator, A.History = saveA, live
  fresh(); A.Data.Changed()
end

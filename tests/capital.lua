-- Tests for AHL-80: capital tied up in held stock (Ledger/Capital.lua).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local CP, SC, V = A.Capital, A.SellChance, A.Verdict
  local DAY = 86400
  local C1, C2 = "Aldric-Realm", "Bryn-Realm"
  local NAMES = { [100] = "Copper Ore", [200] = "Silk Cloth", [300] = "Iron Bar", [400] = "Odd Trinket" }
  local function near(got, want, label) eq(math.abs((got or -1e9) - want) < 1e-6, true, label .. " (" .. tostring(got) .. " vs " .. tostring(want) .. ")") end

  -- Own sale rates: lambda0 = 0.25 a day; 100 sold 10 over 16 unit-days, 300 sold 2 over 10; 200 and 400 never posted.
  local build = { lambda0 = 0.25, byItem = {
    [100] = { sold = 10, unitDays = 16, hours = 40, posts = 4, lastT = NOW - DAY },
    [300] = { sold = 2, unitDays = 10, hours = 30, posts = 2, lastT = NOW - 3600 },
  } }
  local market = { [100] = 1999, [200] = 800, [300] = 1900 }
  local opts = { build = build, valueOf = function(id) return market[id] end, vendorOf = function() return nil end,
    nameOf = function(id) return NAMES[id] end, latestOf = function() return nil end }

  fresh()
  local db = A.DB.Get()
  -- 100: bought 10 at 1000 each 20 days ago; held 6 in C1's bags, 4 in C2's bank
  db.purchases[1] = { id = A.DB.NextId(), t = NOW - 20 * DAY, itemID = 100, itemName = "Copper Ore", qty = 10, price = 10000,
    unit = 1000, char = C1, house = "R-A" }
  -- 200: no cost known, 5 in C1's mail; 300: manual cost 2000, 3 listed by C2 (24 h, deposit 100 a unit)
  db.costOverrides = { ["300"] = 2000 }
  db.inv = {
    [C1] = { bags = { [100] = 6 }, bank = {}, mail = { [200] = 5 }, t = { bags = NOW } },
    [C2] = { bags = {}, bank = { [100] = 4 }, mail = {}, t = { bank = NOW } },
  }
  db.postings[901] = { id = 901, t = NOW - 3600, char = C2, itemID = 300, itemName = "Iron Bar", qty = 3, remaining = 3,
    unit = 2100, deposit = 300, duration = 3, state = "open", house = "R-A" }
  A.Data.Changed()

  local R = CP.Compute(db, nil, NOW, nil, opts)
  local by = {}
  for _, r in ipairs(R.rows) do by[r.itemID] = r end

  -- ## Valuation: at cost, at market net of the cut (floor of market x cut), unrealised P/L
  local o = by[100]
  eq(o.held, 10, "ore held across characters"); eq(o.bags, 6, "ore in bags"); eq(o.bank, 4, "ore in bank")
  eq(o.unitCost, 1000, "ore cost from purchases"); eq(o.costSource, "purchases", "ore cost source")
  eq(o.marketNet, 1999 - 99, "market net of the 5% cut, cut floored"); eq(o.cost, 10000, "ore at cost")
  eq(o.value, 19000, "ore at market after the cut"); eq(o.unrealised, 9000, "ore unrealised P/L")
  eq(by[300].ah, 3, "listed units count as held"); eq(by[300].costSource, "override", "manual cost")
  eq(by[300].value, 3 * 1805, "iron at market after the cut")

  -- ## Unknown cost: valued at market, left out of cost and P/L
  local s = by[200]
  eq(s.unitCost, nil, "silk has no cost"); eq(s.cost, nil, "silk no cost total"); eq(s.unrealised, nil, "silk no P/L")
  eq(s.value, 3800, "silk still valued at market"); eq(s.breakEven, nil, "no break-even without a cost")
  eq(s.underwater, nil, "no underwater flag without a cost")
  eq(R.qty, 18, "units held"); eq(R.items, 3, "items held")
  -- AHL-166: totals cover counted items only (value and cost both known), so value and cost are the same stock
  eq(R.cost, 16000, "cost total over counted items")
  eq(R.costUnknownItems, 1, "items with no cost"); eq(R.costUnknownQty, 5, "units with no cost")
  eq(R.value, 19000 + 5415, "value after the cut over counted items: silk (no cost) left out")
  eq(R.unrealised, 9000 + (5415 - 6000), "unrealised total")
  eq(R.counted, 2, "two items counted"); eq(R.uncounted, 1, "one item not counted"); eq(R.uncountedQty, 5, "its units")
  eq(s.counted, nil, "silk not counted"); eq(o.counted, true, "ore counted")
  -- market value: the latest price before the cut (median when there is none), summed over the same items
  eq(o.latest, 1999, "no latest price: the median"); eq(R.market, 10 * 1999 + 3 * 1900, "market value before the cut")
  local latest = { [100] = 2100 }
  local opts2 = {}
  for k, v in pairs(opts) do opts2[k] = v end
  opts2.latestOf = function(id) return latest[id] end
  local RL = CP.Compute(db, nil, NOW, nil, opts2)
  eq(RL.market, 10 * 2100 + 3 * 1900, "market value uses the latest price")
  eq(RL.value, R.value, "after the cut stays on the 14-day median")

  -- ## Days to sell: held / own shrunk rate; never posted = inferred (the prior)
  near(o.rate, 11 / 20, "ore shrunk rate (10 + 4 x 0.25) / (16 + 4)")
  near(o.days, 10 / (11 / 20), "ore days to sell"); eq(o.inferred, false, "ore rate is your own")
  near(s.days, 5 / 0.25, "silk days at the prior rate"); eq(s.inferred, true, "silk rate is inferred")
  -- a never-posted item with fresh scans: its days to sell follow the rate its chance implies
  do
    local b2 = { lambda0 = 0.25, byItem = build.byItem, speeds = { [200] = { prior = 0.6, listed = 1401, pairs = 20, lastT = NOW } } }
    local o3 = {}
    for k, v in pairs(opts) do o3[k] = v end
    o3.build = b2
    local s3
    for _, r in ipairs(CP.Compute(db, nil, NOW, nil, o3).rows) do if r.itemID == 200 then s3 = r end end
    near(1 - math.exp(-s3.rate), s3.chance, "silk: the rate is the one its chance implies")
    near(s3.days, 5 / s3.rate, "silk: days to sell from that rate")
  end
  near(by[300].days, 3 / (3 / 14), "iron days to sell")
  -- gold-weighted turn days over the whole stock
  local w1, w2, w3 = 19000, 3800, 5415
  near(R.turnDays, (w1 * o.days + w2 * s.days + w3 * by[300].days) / (w1 + w2 + w3), "gold-weighted days to turn")
  near(R.inferredShare, w2 / (w1 + w2 + w3), "share of the stock with an inferred rate")
  eq(CP.DaysText(R.turnDays), "~18 days", "turn days text")

  -- ## Break-even: lowest price whose net after the cut and the deposit risk recovers the cost
  eq(CP.BreakEven(2000, 50, 0.05), 2157, "2157 - floor(107.85) - 50 = 2000")
  eq(CP.BreakEven(2000, 0, 0.05), 2105, "no deposit risk: 2105 - floor(105.25) = 2000"); eq(CP.BreakEven(0, 0, 0.05), 0, "nothing to recover")
  local i = by[300]
  local ch = SC.Chance(300, { build = build, now = NOW, hours = 24 }).chance
  eq(i.deposit, 100, "deposit learned from the posting (300 for 3 at 24 h)"); eq(i.depositSource, "recorded", "deposit source")
  near(i.chance, ch, "own 24 h sell chance")
  eq(i.depositLoss, math.floor(100 * (1 - ch) + 0.5), "expected deposit loss")
  eq(i.breakEven, CP.BreakEven(2000, i.depositLoss, 0.05), "iron break-even")
  eq(i.underwater, true, "market 1900 under break-even")
  eq(i.atRisk, 3 * (2000 + i.depositLoss - 1805), "gold at risk = held x (cost + deposit loss - market net)")
  eq(o.underwater, nil, "ore above break-even"); eq(o.breakEven, CP.BreakEven(1000, o.depositLoss, 0.05), "ore break-even")
  near(s.chance, SC.Chance(200, { build = build, now = NOW, hours = 24 }).chance, "inferred item uses SellChance's prior estimate")
  eq(R.underwater, 1, "one item underwater"); eq(R.atRisk, i.atRisk, "gold at risk total")

  -- ## Aging buckets come from Results.Aging
  eq(o.bucket, "14-30 days", "ore bought 20 days ago sits in the 14-30 bucket")
  eq(R.aging.buckets[1].qty >= 10, true, "aging buckets carried over")

  -- ## Per character
  local cs = {}
  for _, c in ipairs(R.chars) do cs[c.char] = c end
  eq(cs[C1].qty, 11, "C1 units"); eq(cs[C1].cost, 6000, "C1 at cost"); eq(cs[C1].value, 6 * 1900, "C1 after the cut, counted items")
  eq(cs[C1].unrealised, 6 * 1900 - 6000, "C1 P/L"); eq(cs[C1].costUnknownQty, 5, "C1 units with no cost")
  eq(cs[C2].qty, 7, "C2 units incl. listed"); eq(cs[C2].cost, 4000 + 6000, "C2 at cost")
  eq(cs[C2].value, 4 * 1900 + 5415, "C2 at market"); eq(cs[C2].unrealised, 4 * 1900 - 4000 + 5415 - 6000, "C2 P/L")
  eq(R.chars[1].char, C2, "most value first")
  local one = CP.Compute(db, C1, NOW, nil, opts)
  eq(one.qty, 11, "character filter"); eq(#one.chars, 1, "one character row")
  eq(CP.Compute(db, nil, NOW, { search = "silk" }, opts).items, 1, "search filter")

  -- ## Sorting: value, days to sell, gold at risk (nil last either way)
  local rows = {}
  for k, r in ipairs(R.rows) do rows[k] = r end
  eq(R.rows[1].itemID, 100, "value first by default")
  CP.Sort(rows, "days", true)
  eq(rows[1].itemID .. "," .. rows[2].itemID .. "," .. rows[3].itemID, "300,100,200", "fewest days first")
  CP.Sort(rows, "atRisk", false); eq(rows[1].itemID, 300, "most at risk first")
  CP.Sort(rows, "atRisk", true); eq(rows[1].itemID, 300, "rows without risk stay last")

  -- ## Desk line
  eq(CP.Summary(R, function(v) return tostring(v) end), "Stock 24415 (cost 16000, 2 of 3 items) - ~18 days to turn", "desk stock line")
  eq(CP.Summary({ qty = 0 }), nil, "no line without stock")

  -- ## Unpriced stock: weighted by cost, no P/L, no underwater flag
  fresh()
  db = A.DB.Get()
  db.costOverrides = { ["400"] = 500 }
  db.inv = { [C1] = { bags = { [400] = 2 }, bank = {}, mail = {}, t = { bags = NOW } } }
  A.Data.Changed()
  local U2 = CP.Compute(db, nil, NOW, nil, opts)
  eq(U2.unpriced, 1, "unpriced item counted"); eq(U2.value, 0, "unpriced adds no market value")
  eq(U2.cost, 0, "unpriced item left out of the cost total too"); eq(U2.uncounted, 1, "unpriced item not counted")
  eq(CP.Summary(U2), "Stock: 1 item, no price and cost known", "nothing counted: the line says so")
  eq(U2.rows[1].unrealised, nil, "no P/L without a price"); eq(U2.underwater, 0, "no underwater without a price")
  near(U2.turnDays, 2 / 0.25, "turn days weighted by cost when unpriced")
  -- ignored characters are left out
  db.settings.ignoredChars = { [C1] = true }
  eq(CP.Compute(db, nil, NOW, nil, opts).qty, 0, "ignored character left out")
  db.settings.ignoredChars = nil

  -- ## The search text is lowered once per call, not once per item (FAL-271)
  fresh()
  db = A.DB.Get()
  db.inv = { [C1] = { bags = { [100] = 2, [200] = 3, [300] = 4, [400] = 5 }, bank = {}, mail = {}, t = { bags = NOW } } }
  A.Data.Changed()
  local realLower, onSearch = string.lower, 0
  string.lower = function(x) if x == "SILK" then onSearch = onSearch + 1 end return realLower(x) end
  local okS, S = pcall(CP.Compute, db, nil, NOW, { search = "SILK" }, opts)
  local okE, E = pcall(CP.Compute, db, nil, NOW, { search = "" }, opts)
  string.lower = realLower
  eq(okS and okE, true, "search compute runs")
  eq(onSearch <= 3, true, "the search text is lowered once per call (Compute, Aging, its query), not per item (" .. onSearch .. ")")
  eq(S.items, 1, "search still filters by lowered name"); eq(S.rows[1].itemID, 200, "search keeps the matching item")
  eq(E.items, 4, "empty search keeps every item")

  -- ## FAL-383: stock keeps to the realm, as Wallet.Chars; a character without records stays
  fresh()
  db = A.DB.Get()
  local C3, C4 = "Hardy-Realm", "Fresh-Realm"
  db.inv = {
    [C1] = { bags = { [100] = 2 }, bank = {}, mail = {}, t = { bags = NOW } },
    [C3] = { bags = { [100] = 7 }, bank = {}, mail = {}, t = { bags = NOW } },
    [C4] = { bags = { [100] = 1 }, bank = {}, mail = {}, t = { bags = NOW } },
  }
  db.sales[1] = { id = A.DB.NextId(), t = NOW - DAY, itemID = 300, itemName = "Iron Bar", qty = 1, gross = 100, cut = 5, char = C1, house = "Normal-Alliance" }
  db.sales[2] = { id = A.DB.NextId(), t = NOW - DAY, itemID = 300, itemName = "Iron Bar", qty = 1, gross = 100, cut = 5, char = C3, house = "Hardcore-Alliance" }
  A.Data.Changed()
  eq(CP.Compute(db, nil, NOW, nil, opts).qty, 10, "no realm: every character's stock")
  eq(CP.Compute(db, nil, NOW, { realm = "Normal" }, opts).qty, 3, "realm Normal: the Hardcore character's 7 left out, the one without records kept")
  eq(CP.Compute(db, C3, NOW, { realm = "Normal" }, opts).qty, 0, "a character picked on another realm holds nothing here")

  -- ## FAL-383: the UI caches (Capital, Results) are rebuilt when the price data moves (History.Stamp)
  local realCP, realRS, nCP, nRS = CP.Compute, A.Results.Compute, 0, 0
  CP.Compute = function() nCP = nCP + 1; return { n = nCP } end
  A.Results.Compute = function() nRS = nRS + 1; return { n = nRS } end
  local okC, errC = pcall(function()
    local c1, r1 = CP.Cached(db, nil, NOW, nil), A.Results.Cached(db, "7d", nil, NOW, nil)
    eq(CP.Cached(db, nil, NOW, nil), c1, "same view and prices: Capital's cached value")
    eq(A.Results.Cached(db, "7d", nil, NOW, nil), r1, "same view and prices: Results' cached value")
    A.History.Bump()
    eq(CP.Cached(db, nil, NOW, nil).n, 2, "new prices (a scan): Capital is computed again")
    eq(A.Results.Cached(db, "7d", nil, NOW, nil).n, 2, "new prices (a scan): Results is computed again")
    eq(CP.Cached(db, nil, NOW, { realm = "Hardcore" }).n, 3, "another realm is its own view")
  end)
  CP.Compute, A.Results.Compute = realCP, realRS
  eq(okC, true, "cache checks run (" .. tostring(errC) .. ")")
end

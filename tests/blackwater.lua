-- Tests for Source/Ledger/Blackwater.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local B, M, DAY = A.Blackwater, A.Market, 86400
  local today = M.DayOf(NOW)
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local db
  -- candle on `daysAgo` with the given close, into side ("candles" or "candlesBW")
  local function candle(side, key, daysAgo, close)
    db[side][key] = db[side][key] or {}
    db[side][key][today - daysAgo] = { o = close, h = close, l = close, c = close, n = 1 }
  end
  local function both(key, home, bw, n)
    for d = 0, (n or 3) - 1 do candle("candles", key, d, home); candle("candlesBW", key, d, bw) end
  end

  -- ## Empty data
  fresh(); db = A.DB.Get()
  local pa = B.PerAH(db, "all", nil, NOW)
  eq(pa.empty, true, "empty per-AH"); eq(pa.faction.net, 0, "empty faction net"); eq(pa.blackwater.cutPct, nil, "empty cut pct")
  eq(B.Spread("100", NOW), nil, "no spread without candles")
  local c = B.Candidates(db, NOW)
  eq(c.count, 0, "no candidates"); eq(#c.toHome, 0, "no toHome"); eq(#c.toBW, 0, "no toBW")
  local pr = B.Premium(db, NOW)
  eq(pr.median, nil, "no premium"); eq(pr.count, 0, "premium count 0"); eq(pr.confidence, "low", "premium confidence low")

  -- ## Per-AH profit
  fresh(); db = A.DB.Get()
  local function sale(id, ah, gross, cut, back)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - DAY, itemID = id, itemName = "I" .. id, qty = 1, gross = gross,
      cut = cut, depositBack = back or 0, char = "Hero", house = "R-A", ah = ah }
  end
  local function buy(id, ah, price)
    db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = NOW - 2 * DAY, itemID = id, itemName = "I" .. id, qty = 1,
      price = price, unit = price, char = "Hero", house = "R-A", ah = ah }
  end
  local function post(id, ah, deposit)
    local pid = A.DB.NextId()
    db.postings[pid] = { id = pid, t = NOW - 3 * DAY, itemID = id, itemName = "I" .. id, qty = 1, unit = 1000, deposit = deposit,
      state = "sold", remaining = 0, char = "Hero", house = "R-A", duration = 3, ah = ah }
  end
  sale(1, "faction", 10000, 500, 100); post(1, "faction", 100)
  sale(2, "blackwater", 20000, 3000, 200); post(2, "blackwater", 200); buy(2, "faction", 4000)
  sale(3, nil, 5000, 250, 0)
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = NOW - DAY, itemID = 2, itemName = "I2", qty = 1, kind = "expired",
    depositLost = 50, char = "Hero", house = "R-A", ah = "blackwater" }
  pa = B.PerAH(db, "all", nil, NOW)
  eq(pa.empty, false, "per-AH not empty")
  eq(pa.faction.gross, 10000, "faction gross"); eq(pa.faction.cut, 500, "faction cut"); near(pa.faction.cutPct, 0.05, "faction cut pct")
  eq(pa.faction.net, 10000 + 100 - 500 - 100 - 4000, "faction net (purchase made at faction AH)")
  eq(pa.blackwater.gross, 20000, "bw gross"); near(pa.blackwater.cutPct, 0.15, "bw cut pct")
  eq(pa.blackwater.net, 20000 + 200 - 3000 - 200, "bw net"); eq(pa.blackwater.depositLost, 50, "bw deposit lost")
  eq(pa.blackwater.soldCount, 1, "bw sold count"); eq(pa.blackwater.depositPaid, 200, "bw deposit paid")
  eq(pa.unknown.gross, 5000, "unknown gross"); eq(pa.unknown.net, 5000 - 250, "unknown net")
  eq(pa.faction.net + pa.blackwater.net + pa.unknown.net, A.Query.Totals(db, "all", nil, NOW).net, "rows add up to Totals.net")
  -- the ah filter in extra is ignored; char / range still apply
  local pf = B.PerAH(db, "all", nil, NOW, { ah = "faction" })
  eq(pf.blackwater.gross, 20000, "extra.ah ignored")
  eq(B.PerAH(db, "all", "Other", NOW).empty, true, "other character has nothing")
  eq(B.PerAH(db, "today", nil, NOW).empty, true, "range applies")

  -- ## Spread, both directions
  fresh(); db = A.DB.Get()
  both("100", 10000, 14500, 3)
  local s = B.Spread("100", NOW)
  eq(s.home, 10000, "spread home"); eq(s.bw, 14500, "spread bw"); eq(s.paired, 3, "paired days"); eq(s.samples, 3, "samples")
  eq(s.enough, true, "enough samples"); eq(s.confidence, "high", "high confidence")
  near(s.premium, 0.45, "premium 45%")
  near(s.toHome.profit, 10000 * 0.95 - 14500, "buy bw sell home profit (a loss at +45%)")
  near(s.toBW.profit, 14500 * 0.85 - 10000, "buy home sell bw profit")
  near(s.toBW.roi, (14500 * 0.85 - 10000) / 10000, "buy home sell bw roi")
  near(s.toHome.roi, (10000 * 0.95 - 14500) / 14500, "buy bw sell home roi")
  -- Blackwater cheaper than home: buy there, sell home
  both("200", 10000, 7000, 3)
  s = B.Spread("200", NOW)
  near(s.toHome.profit, 10000 * 0.95 - 7000, "bw cheap: toHome profit"); eq(s.toHome.profit > 0, true, "toHome positive")
  near(s.toBW.profit, 7000 * 0.85 - 10000, "bw cheap: toBW loss")

  -- ## Windows, samples and confidence
  candle("candles", "300", 0, 1000); candle("candlesBW", "300", 5, 500)
  s = B.Spread("300", NOW)
  eq(s.samples, 1, "one day each side"); eq(s.paired, 0, "no day with both"); eq(s.enough, false, "not enough samples"); eq(s.confidence, "low", "low confidence")
  eq(B.Spread("300", NOW, { minSamples = 1 }).enough, true, "minSamples option")
  candle("candles", "400", 30, 1000); candle("candlesBW", "400", 0, 1000)
  eq(B.Spread("400", NOW), nil, "home price outside the window is no price")
  eq(B.Spread("400", NOW, { days = 40 }).homeDays, 1, "days option widens the window")
  candle("candles", "500", 0, 1000)
  eq(B.Spread("500", NOW), nil, "no Blackwater side")
  -- median over the window ignores one odd close
  fresh(); db = A.DB.Get()
  candle("candles", "600", 0, 1000); candle("candles", "600", 1, 1000); candle("candles", "600", 2, 9000)
  candle("candlesBW", "600", 0, 1500); candle("candlesBW", "600", 1, 1500); candle("candlesBW", "600", 2, 1500)
  s = B.Spread("600", NOW); eq(s.home, 1000, "median close"); eq(s.confidence, "high", "paired days drive confidence")
  fresh(); db = A.DB.Get()
  for d = 0, 2 do candle("candles", "700", d, 1000) end
  for d = 3, 5 do candle("candlesBW", "700", d, 1500) end
  s = B.Spread("700", NOW); eq(s.paired, 0, "disjoint days"); eq(s.confidence, "medium", "medium confidence")

  -- ## Candidates and premium
  fresh(); db = A.DB.Get()
  both("1", 10000, 6000, 3)     -- toHome profit 3500
  both("2", 10000, 8000, 3)     -- toHome profit 1500
  both("3", 10000, 9500, 3)     -- toHome 0 (9500 vs 9500): not a candidate
  both("4", 10000, 15000, 3)    -- toBW 2750
  both("5", 10000, 12000, 3)    -- toBW 200
  both("6", 10000, 11000, 3)    -- neither: toHome -1500, toBW -650
  candle("candles", "7", 0, 100); candle("candlesBW", "7", 0, 50) -- one sample: skipped
  candle("candlesBW", "8", 0, 50); candle("candlesBW", "8", 1, 50) -- no home side
  c = B.Candidates(db, NOW)
  eq(c.count, 6, "items compared"); eq(#c.toHome, 2, "two buy-bw candidates"); eq(#c.toBW, 2, "two buy-home candidates")
  eq(c.toHome[1].key, "1", "best toHome first"); eq(c.toHome[2].key, "2", "second toHome")
  near(c.toHome[1].profit, 3500, "toHome profit"); eq(c.toHome[1].itemID, 1, "candidate item id"); eq(c.toHome[1].bw, 6000, "candidate bw price")
  eq(c.toBW[1].key, "4", "best toBW first"); near(c.toBW[1].profit, 15000 * 0.85 - 10000, "toBW profit")
  eq(c.toHome[1].confidence, "high", "candidate confidence")
  eq(#B.Candidates(db, NOW, { limit = 1 }).toHome, 1, "limit option")
  eq(#B.Candidates(db, NOW, { minSamples = 1 }).toHome, 3, "minSamples 1 adds the one-sample item")
  db.settings.dealMinProfit = 2000
  c = B.Candidates(db, NOW)
  eq(#c.toHome, 1, "min deal profit: the 1500 toHome goes"); eq(c.toHome[1].key, "1", "the 3500 toHome stays")
  eq(#c.toBW, 1, "min deal profit: the 200 toBW goes"); eq(c.count, 6, "min deal profit leaves the items compared")
  db.settings.dealMinProfit = nil
  pr = B.Premium(db, NOW)
  -- premiums: -0.4, -0.2, -0.05, 0.5, 0.2, 0.1 -> sorted -0.4 -0.2 -0.05 0.1 0.2 0.5 -> median (−0.05+0.1)/2
  near(pr.median, 0.025, "median premium"); eq(pr.count, 6, "premium item count"); eq(pr.confidence, "medium", "premium confidence")

  -- ## Names for keys without an item id, and pruned-away candles
  fresh(); db = A.DB.Get()
  both("gr:55:7", 10000, 5000, 3)
  c = B.Candidates(db, NOW)
  eq(c.toHome[1].itemID, 55, "gear key keeps its item id")
  fresh(); db = A.DB.Get()
  both("1", 10000, 5000, 3)
  A.Prices.Prune(db.candlesBW, today + 100, 10)
  eq(B.Candidates(db, NOW).count, 0, "no candidates after the Blackwater side is pruned")

  -- ## Flips: every item cheaper on one AH than it resells for on the other, both ways, no row cap
  fresh(); db = A.DB.Get()
  both("1", 10000, 6000, 3)     -- buy on Blackwater, sell at home: 3500
  both("2", 10000, 8000, 3)     -- toHome 1500
  both("3", 10000, 9500, 3)     -- toHome 0: no row
  both("4", 10000, 15000, 3)    -- buy at home, sell on Blackwater: 2750
  both("6", 10000, 11000, 3)    -- neither way pays
  candle("candles", "7", 0, 100); candle("candlesBW", "7", 0, 50) -- one sample: not compared
  for i = 20, 39 do both(tostring(i), 10000, 8000 - i, 3) end -- 20 more toHome rows: past the 8 a direction of Candidates
  local f = B.Flips(db, NOW)
  eq(f.count, 25, "flips: items compared"); eq(#f.rows, 23, "flips: 2 + 20 toHome and 1 toBW, no cap beyond Candidates' 8")
  eq(f.rows[1].key, "1", "flips: best profit first"); eq(f.rows[1].dir, "toHome", "flips: the direction")
  eq(f.rows[1].buyAH, "blackwater", "flips: buys on Blackwater"); eq(f.rows[1].sellAH, "faction", "flips: sells at home")
  near(f.rows[1].buy, 6000, "flips: buy price"); near(f.rows[1].sell, 10000, "flips: sell price")
  near(f.rows[1].afterCut, 10000 * 0.95, "flips: sell after the home cut"); near(f.rows[1].profit, 10000 * 0.95 - 6000, "flips: profit")
  near(f.rows[1].roi, (10000 * 0.95 - 6000) / 6000, "flips: margin is profit over the buy price")
  near(f.rows[1].afterCut - f.rows[1].buy, f.rows[1].profit, "flips: sell after the cut less buy is the profit")
  local toBW
  for _, r in ipairs(f.rows) do if r.key == "4" then toBW = r end end
  eq(toBW.dir, "toBW", "flips: the other direction"); eq(toBW.buyAH, "faction", "flips: buys at home"); eq(toBW.sellAH, "blackwater", "flips: sells on Blackwater")
  near(toBW.afterCut, 15000 * 0.85, "flips: after the Blackwater cut"); near(toBW.profit, 15000 * 0.85 - 10000, "flips: toBW profit")
  near(toBW.roi, (15000 * 0.85 - 10000) / 10000, "flips: toBW margin")
  eq(toBW.itemID, 4, "flips: item id"); eq(toBW.confidence, "high", "flips: data confidence")
  for _, r in ipairs(f.rows) do eq(r.key ~= "3" and r.key ~= "6" and r.key ~= "7", true, "flips: no row for an item that does not pay (" .. r.key .. ")") end
  db.settings.dealMinProfit = 3000
  f = B.Flips(db, NOW)
  eq(#f.rows, 1, "flips: the minimum deal profit drops the rows under it"); eq(f.rows[1].key, "1", "flips: the 3500 stays"); eq(f.count, 25, "flips: the count of compared items stays")
  db.settings.dealMinProfit = nil
  -- the buy side's newest price: its listed units and how old it is
  fresh(); db = A.DB.Get()
  both("1", 10000, 6000, 3)
  db.candlesBW["1"][today] = { c = 6000, n = 1, a = 42, t = NOW - 5400 }
  db.candlesBW["1"][today - 1] = { c = 6000, n = 1, a = 11 }
  f = B.Flips(db, NOW)
  eq(f.rows[1].listed, 42, "flips: units listed at the buy side's newest price"); eq(f.rows[1].priceAt, NOW - 5400, "flips: the time of the price is its sample time")
  db.candlesBW["1"][today].t = nil
  f = B.Flips(db, NOW)
  eq(f.rows[1].priceAt, nil, "flips: a price of today with no sample time has no time")
  db.candlesBW["1"][today] = nil
  f = B.Flips(db, NOW)
  eq(f.rows[1].listed, 11, "flips: newest priced day"); eq(f.rows[1].priceAt, M.DayStart(today), "flips: a price of an earlier day dates from the end of that day")
  -- a buy price older than a Sniper deal's (3 days) makes no row: a 5-day-old Blackwater candle is a guess, a 2-day-old one a flip
  fresh(); db = A.DB.Get()
  for d = 0, 9 do candle("candles", "1", d, 10000) end
  for d = 5, 9 do candle("candlesBW", "1", d, 6000) end
  f = B.Flips(db, NOW)
  eq(#f.rows, 0, "flips: no row from a buy price 5 days old")
  for d = 2, 6 do candle("candlesBW", "1", d, 6000) end
  f = B.Flips(db, NOW)
  eq(#f.rows, 1, "flips: a buy price 2 days old still makes a row"); eq(f.rows[1].dir, "toHome", "flips: bought at Blackwater")
  -- trust is read at the selling AH: Blackwater candles only when selling there
  fresh(); db = A.DB.Get()
  both("4", 10000, 15000, 3)
  f = B.Flips(db, NOW)
  eq(f.rows[1].dir, "toBW", "flips trust: sells on Blackwater")
  eq(f.rows[1].trust ~= nil and A.Trust.LEVELS[f.rows[1].trust.level] ~= nil, true, "flips trust: a level")
  eq(#f.rows[1].trust.checks > 0, true, "flips trust: its checks")
  local hist
  for _, c in ipairs(f.rows[1].trust.checks) do if c.check == "history" then hist = c end end
  eq(hist and hist.text:find("Blackwater price history", 1, true) ~= nil, true, "flips trust: judged on the Blackwater history")
  local function check(t, name) for _, c in ipairs(t.checks) do if c.check == name then return c end end end
  -- trust at the faction AH reads our own candles only: an Auctionator low on a day with no home candle changes nothing
  fresh(); db = A.DB.Get()
  both("1", 10000, 6000, 3)
  f = B.Flips(db, NOW)
  eq(f.rows[1].dir, "toHome", "flips trust: sells at home")
  local before = f.rows[1].trust
  local historyKept = A.History.History
  A.History.History = function() return { { day = M.DayOf(NOW) - 6, t = NOW - 6 * DAY, low = 2000, high = 2000 } } end
  f = B.Flips(db, NOW)
  A.History.History = historyKept
  eq(f.rows[1].trust.score, before.score, "flips trust: an Auctionator low does not move the score")
  eq(check(f.rows[1].trust, "history").text, check(before, "history").text, "flips trust: nor the days of history")
  eq(check(before, "history").text:find("3 days", 1, true) ~= nil, true, "flips trust: three days from the candles")
  -- a far cheaper side is a warning to check it sells, never bait: the row stays visible
  fresh(); db = A.DB.Get()
  both("9", 10000, 4000, 14)
  f = B.Flips(db, NOW)
  local m = check(f.rows[1].trust, "margin")
  eq(m.status, "warn", "flips trust: a resale price over twice the buy price is a warning"); eq(m.text:find("bait", 1, true), nil, "flips trust: not worded as bait")
  eq(m.text:find("check it sells", 1, true) ~= nil, true, "flips trust: says to check it sells")
  eq(f.rows[1].trust.level ~= "low", true, "flips trust: such a row is not hidden by default")
  -- ## The Market page at one AH (FAL-550): Blackwater's history, price and value come from its own candles
  do
    fresh(); db = A.DB.Get()
    local key, DD = "100", A.DEDeals
    local item = { key = key, itemID = 100, kind = "item" }
    db.candlesBW[key] = {
      [today - 2] = { o = 5000, h = 5500, l = 4800, c = 5200, n = 3, a = 4 }, -- several samples: its own low and high
      [today - 1] = { c = 6000, n = 1, a = 9 },                                 -- one sample: only its close
    }
    db.weeksBW[key] = { [today - 30] = { o = 4000, h = 4100, l = 3900, c = 4000, n = 5, a = 2 } }
    db.candles[key] = { [today] = { c = 10000, n = 1, a = 20 } }
    local h = M.History(key, "blackwater", db)
    eq(#h, 3, "Blackwater history: one point per candle day, and the rolled-up week")
    eq(h[1].day, today - 30, "Blackwater history: oldest first, the week on its first day")
    eq(h[1].low, 3900, "Blackwater history: a week's low"); eq(h[1].high, 4100, "Blackwater history: a week's high")
    eq(h[2].day, today - 2, "Blackwater history: then the day candles")
    eq(h[2].low, 4800, "Blackwater history: a day's low"); eq(h[2].high, 5500, "Blackwater history: a day's high")
    eq(h[3].low, 6000, "Blackwater history: a one-sample candle's close is its low"); eq(h[3].available, 9, "Blackwater history: listed units")
    eq(h[3].t, M.DayStart(today - 1), "Blackwater history: the day's start")
    eq(#M.History(key, "blackwater", db, today - 1), 1, "Blackwater history: from a day on, weeks before it left out")
    -- a week whose first day also has a day candle is that candle's point only
    db.candlesBW[key][today - 30] = { c = 4200, n = 1 }
    eq(#M.History(key, "blackwater", db), 3, "Blackwater history: a week is not counted twice beside its day candle")
    db.candlesBW[key][today - 30] = nil
    eq(#M.History("999", "blackwater", db), 0, "Blackwater history: an item with no Blackwater candle has none")
    -- the Trend over a range with only rolled-up weeks in it follows the chart
    eq(M.RangeChange(h, "all", nil) ~= nil, true, "Blackwater Trend: all time reads the weeks too")
    local kept = A.History.History
    A.History.History = function() return { { day = today, t = NOW, low = 111, high = 222 } } end
    eq(M.History(key, nil, db)[1].low, 111, "faction history stays Auctionator's, never the candles")
    A.History.History = kept

    local d = M.AHData(item, "blackwater", db, NOW)
    eq(d.history[3].low, 6000, "AHData Blackwater: the candle history")
    eq(d.candles, db.candlesBW[key], "AHData Blackwater: its candles")
    eq(d.weeks, db.weeksBW[key], "AHData Blackwater: its weeks")
    eq(d.price, 6000, "AHData Blackwater: the latest close while no neutral AH is open")
    eq(d.age, 1, "AHData Blackwater: the close's age in days")
    eq(M.AHData({ key = "999", itemID = 999, kind = "item" }, "blackwater", db, NOW).price, nil, "AHData Blackwater: no candle, no price")
    local keptHome, keptNeutral = A.History.HomePrice, A.History.Neutral
    A.History.HomePrice = function() return 9999 end
    local f = M.AHData(item, "faction", db, NOW)
    eq(f.price, 9999, "AHData faction: Auctionator's home price"); eq(f.candles, db.candles[key], "AHData faction: the home candles")
    eq(f.weeks, db.weeks[key], "AHData faction: the home weeks")
    A.History.HomePrice = keptHome

    -- the Blackwater AH open: Auctionator's current price is the neutral one and wins over the last close
    local keptCur, keptPBK = A.History.Current, A.History.PriceByKey
    A.History.Neutral = function() return true end
    A.History.Current = function() return 7777, true end
    eq(M.AHData(item, "blackwater", db, NOW).price, 7777, "AHData Blackwater: Auctionator's price while the neutral AH is open")
    A.History.Neutral, A.History.Current, A.History.PriceByKey = keptNeutral, keptCur, keptPBK
  end
  -- ## Sold, Net and purchases at one AH (FAL-550): the Market page counts the AH its switch picked
  do
    fresh(); db = A.DB.Get()
    local item = { key = "100", itemID = 100, kind = "item", name = "I100" }
    local function rec(list, ah, extra)
      local r = { id = A.DB.NextId(), t = NOW - DAY, itemID = 100, itemName = "I100", qty = 1, char = "Hero", house = "R-A", ah = ah }
      for k, v in pairs(extra) do r[k] = v end
      db[list][#db[list] + 1] = r
    end
    rec("sales", "faction", { gross = 1000, cut = 50 })
    rec("sales", nil, { gross = 3000, cut = 150 })               -- no AH recorded: unknown, kept at the faction AH
    rec("sales", "blackwater", { gross = 2000, cut = 300 })
    rec("purchases", "faction", { price = 400 })
    rec("purchases", nil, { price = 600 })
    rec("purchases", "blackwater", { price = 500 })
    local function totals(ah, extra) return A.Query.Totals(db, "all", nil, NOW, M.ScopeAH(extra, ah)) end
    local f, bw = totals("faction"), totals("blackwater")
    eq(f.gross, 4000, "faction AH: Sold counts its sales and the unknown ones, not Blackwater's")
    eq(f.cut, 200, "faction AH: the cut is the faction's 5%")
    eq(f.spent, 1000, "faction AH: Purchases leave Blackwater's out")
    eq(bw.gross, 2000, "Blackwater: Sold counts only its sales"); eq(bw.cut, 300, "Blackwater: the cut is its 15%")
    eq(bw.spent, 500, "Blackwater: Purchases are the ones bought there")
    local recs = M.ItemRecords(db, item, nil, "I100", nil, M.ScopeAH(nil, "blackwater"))
    eq(#recs.sales, 1, "Blackwater item records: one sale"); eq(#recs.purchases, 1, "Blackwater item records: one purchase")
    local fr = M.ItemRecords(db, item, nil, "I100", nil, M.ScopeAH(nil, "faction"))
    eq(#fr.sales, 2, "faction item records: two sales"); eq(#fr.purchases, 2, "faction item records: two purchases")
    local IS = A.ItemStats
    eq(IS.Stats(db, item, "all", NOW, "blackwater").avgBuy, 500, "Stats at Blackwater: the average buy is Blackwater's")
    eq(IS.Stats(db, item, "all", NOW, "faction").avgSell, 2000, "Stats at the faction AH: the average sell leaves Blackwater's out")
    eq(IS.Stats(db, item, "all", NOW).soldQty, 3, "Stats without an AH count them all")
    eq(IS.SoldLostByItem(db, nil, M.ScopeAH(nil, "blackwater")).sold(100, nil, nil), 1, "Sold before at Blackwater: its units only")
    eq(IS.SoldLostByItem(db, nil, M.ScopeAH(nil, "faction")).sold(100, nil, nil), 2, "Sold before at the faction AH: Blackwater's left out")
    -- the page's own filters stay: a tag test of the player's is kept beside the Blackwater exclusion
    local only = M.ScopeAH({ tagMatch = function(r) return r.gross == 1000 end }, "faction")
    eq(#M.ItemRecords(db, item, nil, "I100", nil, only).sales, 1, "the faction scope keeps the filter it was given")
    eq(M.ScopeAH({ ah = "blackwater", faction = "Alliance" }, "faction").ah, nil, "the faction scope drops a Blackwater pick of the Filters menu")
    eq(M.ScopeAH({ ah = "faction", faction = "Alliance" }, "blackwater").faction, nil, "the Blackwater scope drops the faction pick")

    -- a purchase takes the AH the buy event saw
    local keptAH = A.Util.AH
    for _, kind in ipairs({ "blackwater", "faction" }) do
      A.Util.AH = function() return kind end
      A.Events.Dispatch("ITEM_PURCHASED", 100)
      local r = A.Purchase.Record({ itemName = "I100", qty = 1, price = 700, t = time(), itemID = 100 })
      eq(r.ah, kind, "a purchase carries the AH its buy event saw: " .. kind)
    end
    A.Util.AH = keptAH
    eq(A.Purchase.Record({ itemName = "I100", qty = 1, price = 700, t = time() + 99999999, itemID = 100 }).ah, nil,
      "a purchase with no buy event of its own has no AH recorded")
  end
end

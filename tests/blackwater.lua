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
end

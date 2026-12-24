-- Tests for AGB-343: DealMath (Ledger/DealMath.lua) and the bad deals Plan and Sniper Recommended offered before it.
-- Each "pattern" block feeds generated Auctionator price data through the public entry points (SniperPicks.Compute,
-- Plan.Build and Plan.Refresh), so the same fixture runs against the engine before and after the change. Loaded by
-- tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DM, H, M, P, SP = A.DealMath, A.History, A.Market, A.Plan, A.SniperPicks
  local function near(got, want, label, tol)
    eq(got ~= nil and math.abs(got - want) < (tol or 1e-6), true, label .. " (got " .. tostring(got) .. ")")
  end
  local G = 10000 -- 1g in copper

  -- ## Price data: generated Auctionator history behind History and Market
  -- spec[key] = { lows = { oldest .. newest day }, avail = { same days } (nil = 20 a day), age (days since the newest
  -- day; 0 = today) }. Replaces History.History, History.AuctionAge, History.Keys, History.VendorPrice and
  -- Market.CurrentPrice; returns the function that puts them back.
  local function prices(spec)
    local saved = { H.History, H.AuctionAge, H.Keys, H.VendorPrice, M.CurrentPrice }
    local today = M.DayOf(NOW, M.Day0())
    H.History = function(key, fromDay)
      local s, out = spec[tostring(key)], {}
      if not s then return out end
      local n = #s.lows
      for i, low in ipairs(s.lows) do -- false: a day without a scan
        local day = today - (s.age or 0) - (n - i)
        if low and (not fromDay or day >= fromDay) then
          out[#out + 1] = { day = day, t = M.DayStart(day), low = low, high = low, available = s.avail and s.avail[i] or 20 }
        end
      end
      return out
    end
    H.AuctionAge = function(id) local s = spec[tostring(id)]; return s and (s.age or 0) or nil end
    H.Keys = function()
      local keys = {}
      for k in pairs(spec) do keys[#keys + 1] = k end
      table.sort(keys)
      local i = 0
      return function() i = i + 1; return keys[i] end
    end
    H.VendorPrice = function() return nil end
    M.CurrentPrice = function(key) local s = spec[tostring(key)]; return s and s.age == nil and s.lows[#s.lows] or nil end
    H.Bump()
    return function()
      H.History, H.AuctionAge, H.Keys, H.VendorPrice, M.CurrentPrice = (table.unpack or unpack)(saved, 1, 5)
      H.Bump()
    end
  end
  local function rep(v, n) local t = {}; for i = 1, n do t[i] = v end; return t end
  local function cat(...) local t = {}; for _, l in ipairs({ ... }) do for _, v in ipairs(l) do t[#t + 1] = v end end; return t end

  local swing, spiky = {}, {} -- prices swinging 5x and 3x day to day
  for i = 1, 14 do swing[i] = i % 2 == 0 and 400 or 2000 end
  for i = 1, 13 do spiky[i] = i % 2 == 1 and 3000 or 1000 end

  -- ## DealMath: data quality, price, selling, expected value
  local today = M.DayOf(NOW, M.Day0())
  local function hist(lows, avail)
    local out = {}
    for i, low in ipairs(lows) do out[i] = { day = today - (#lows - i), low = low, available = avail and avail[i] or 20 } end
    return out
  end
  local q = DM.QualityOf(hist(rep(1000, 14)), nil, 1000, 0, NOW)
  eq(q.ok, true, "quality: 14 steady days are trusted"); eq(q.price, 1000, "quality: the usual price")
  eq(q.sigma, 0, "quality: a steady price has no volatility"); eq(q.safe, 1000, "quality: so the safe price is the usual one")
  eq(DM.QualityOf(hist(rep(1000, 2)), nil, 1000, 0, NOW).reason, "thin", "quality: 2 days of data are thin")
  eq(DM.QualityOf(hist(rep(1000, 14)), nil, 1000, DM.MAX_AGE + 1, NOW).reason, "stale", "quality: an old current price is stale")
  eq(DM.QualityOf({}, nil, nil, nil, NOW).reason, "noPrice", "quality: no data at all")
  eq(DM.QualityOf(hist(swing), nil, 400, 0, NOW).reason, "volatile", "quality: a price that swings 5x day to day is volatile")
  q = DM.QualityOf(hist(rep(1000, 14), { 40, 38, 36, 34, 32, 30, 28, 26, 24, 22, 20, 18, 16, 14 }), nil, 1000, 0, NOW)
  eq(q.demand, 2, "demand: the units the market clears a day (listed units dropping by 2)")
  eq(q.listed, 14, "supply: the units listed today"); eq(DM.DaysOfSupply(q.listed, q.demand), 7, "days of supply = listed / demand")
  q = DM.QualityOf(hist(cat(rep(1000, 10), { 600, 600, 600, 560 })), nil, 560, 0, NOW)
  eq(q.median, 1000, "price: the plain median still sits at the old price after a drop")
  eq(q.price, 600, "price: the recency-weighted median follows the drop")
  q = DM.QualityOf(hist(cat(rep(1000, 13), { 600 }), cat(rep(20, 13), { 100 })), nil, 600, 0, NOW)
  eq(q.flooded, true, "supply: today's listings 5x the usual is a flood")
  eq(DM.QualityOf(hist(cat(rep(1000, 13), { 600 })), nil, 600, 0, NOW).flooded, false, "supply: a cheap day at the usual depth is no flood")
  eq(DM.QualityOf(hist(cat(rep(1000, 13), { 600 }), cat(rep(4, 13), { 8 })), nil, 600, 0, NOW).flooded, false,
    "supply: a thin item listed 4 more than its usual 4 is no flood (a few listings, not a wave)")
  eq(DM.QualityOf(hist(cat(rep(1000, 13), { 600 }), cat(rep(4, 13), { 9 })), nil, 600, 0, NOW).flooded, true,
    "supply: 5 more than its usual 4 is a flood")
  -- a fresh dip: yesterday's low was near the usual price; a low that held for 2 scans is the new price
  q = DM.QualityOf(hist(cat(rep(1000, 13), { 600 })), nil, 600, 0, NOW)
  eq(q.prev, 1000, "fresh: the previous day's low"); eq(q.held, false, "fresh: yesterday's low at the usual price: the dip is new")
  q = DM.QualityOf(hist(cat(rep(1000, 12), { 600, 600 }), rep(30, 14)), nil, 600, 0, NOW)
  eq(q.price, 1000, "held: two days at the lower level do not move the usual price yet")
  eq(q.held, true, "held: the same low as yesterday's, far under the usual price: not a new dip")
  -- days without a scan before today's low (AGB-670): the price may have fallen on one of them and held since
  local function unscanned(h, from, to)
    local out = {}
    for _, e in ipairs(h) do if e.day < today - from or e.day > today - to then out[#out + 1] = e end end
    return out
  end
  q = DM.QualityOf(unscanned(hist(cat(rep(1000, 13), { 600 })), 5, 1), nil, 600, 0, NOW)
  eq(q.prev, 1000, "gap: the previous priced day's low, 6 days back"); eq(q.gap, 5, "gap: 5 days without a price before today")
  eq(q.held, false, "gap: the last scan saw the usual price, so the low is not held")
  eq(DM.QualityOf(hist(cat(rep(1000, 13), { 600 })), nil, 600, 0, NOW).gap, 0, "gap: none when yesterday was scanned")
  eq(DM.QualityOf(unscanned(hist(rep(1000, 14)), 8, 4), nil, 1000, 0, NOW).gap, 0, "gap: days missing further back do not count")
  eq(DM.QualityOf({ { day = today, low = 600, available = 20 } }, nil, 600, 0, NOW).gap, nil, "gap: one day of data has none")
  eq(DM.QualityOf(hist(cat(rep(1000, 12), { 600, 600 }), rep(24, 14)), nil, 600, 0, NOW).held, false,
    "held: on an item listed 24 a day the low that stayed is most likely the same listing, unbought: still a dip")
  eq(DM.QualityOf(hist(cat(rep(1000, 12), { 900, 600 }), rep(30, 14)), nil, 600, 0, NOW).held, false, "held: yesterday 10% under the usual is noise")
  eq(DM.QualityOf(hist(cat(rep(1000, 12), { 800, 600 }), rep(30, 14)), nil, 600, 0, NOW).held, true, "held: yesterday already 20% under it")
  eq(DM.QualityOf(hist(rep(1000, 14), rep(30, 14)), nil, 1000, 0, NOW).held, false, "held: a steady price never is")
  eq(DM.QualityOf({ { day = today, low = 600, available = 30 } }, nil, 600, 0, NOW).held, false, "held: one day of data has no yesterday")
  q = { ok = true, safe = 900, current = 800, age = 0 }
  eq(DM.SellPrice(q, false), 799, "sell price: undercut today's lowest listing when it is under the safe price")
  eq(DM.SellPrice(q, true), 900, "sell price: a unit bought at the dip resells at the safe price")
  q.held = true
  eq(DM.SellPrice(q, true), 799, "sell price: a low that held since yesterday is no dip: resells under today's lowest listing")
  q.held, q.gap = false, 2
  eq(DM.SellPrice(q, true), 799, "sell price: a low after days without a scan is not known to be a dip: resells under it")
  q.gap = 0
  eq(DM.SellPrice(q, true), 900, "sell price: with yesterday scanned the dip is yours again")
  q.held = true
  q.age = 3
  eq(DM.SellPrice(q, true), 900, "sell price: without a current price the safe price")
  eq(DM.SellPrice({ ok = false, safe = 900 }), nil, "sell price: none from untrusted data")
  -- the market's listing drops count expirations and cancels as sales (AGB-549): only DM.MARKET_SHARE of them is
  -- taken as sales; your own pace is a count of your sales and is not discounted
  eq(DM.MARKET_SHARE > 0 and DM.MARKET_SHARE < 1, true, "demand: the share of listing drops taken as sales is a fraction")
  near(DM.Demand({ demand = 2 }, nil), 2 * DM.MARKET_SHARE, "demand: the market's pace is discounted")
  eq(DM.Demand({ demand = 2 }, 3), 3, "demand: your own pace when it is faster than the discounted market's")
  near(DM.Demand({ demand = 2 }, 2 * DM.MARKET_SHARE / 2), 2 * DM.MARKET_SHARE, "demand: the discounted market's when it is faster than yours")
  near(DM.Demand({ demand = 2 }, 2 * DM.MARKET_SHARE + 0.1), 2 * DM.MARKET_SHARE + 0.1, "demand: your pace just over the discounted market's is not discounted itself")
  near(DM.Demand({ demand = 2 }, nil, 1.5), 3 * DM.MARKET_SHARE, "demand: an event's multiplier")
  eq(DM.Demand({}, nil), nil, "demand: unknown without either")
  eq(DM.Demand({}, 0.4), 0.4, "demand: your own pace alone")
  near(DM.Sold(1, 2, 1, 0), 1 - math.exp(-2), "selling: one unit at 1 a day sells within 2 days 86% of the time")
  eq(DM.Marginal(1, 2, 2, 0) < DM.Marginal(1, 2, 1, 0), true, "selling: each further unit sells less often")
  eq(DM.Marginal(1, 2, 1, 100) < DM.Marginal(1, 2, 1, 0), true, "selling: competing listings slow your units")
  eq(DM.Sold(nil, 2, 3, 0), 0, "selling: nothing sells without demand")
  eq(DM.EV(2, 1.5, 100, 120, 10, 2), 1.5 * 100 - 0.5 * 10 * 2 - 120, "EV = sold x net - unsold x deposit x reposts - cost")
  -- your own sell chance blended into the market's by your closed postings (AGB-359: the cap under-predicted sales
  -- on few postings of yours; a record of not selling still counts)
  local p1 = DM.Sold(1, 1, 1, 0)
  local function mk(own) return { demand = 1, listed = 0, own = own } end
  eq(DM.OwnScale(0.5, mk(nil), 1), 0.5, "own: none, the market's chance")
  eq(DM.OwnScale(0.5, mk({ chance = 0.3, sold = 0, closed = 0 }), 1), 0.5, "own: no closed posting of yours, the market's")
  near(DM.OwnScale(0.5, mk({ chance = 0.2, sold = 3, closed = 5 }), 1), 0.5 * (1 + 0.5 * (0.2 / p1 - 1)),
    "own: 5 closed postings weigh half")
  local never = DM.OwnScale(0.5, mk({ chance = 0.01, sold = 0, closed = 20 }), 1)
  near(never, 0.5 * (1 + 0.8 * (0.01 / p1 - 1)), "own: 20 postings never sold weigh 0.8, sold or not")
  eq(never < 0.15, true, "own: so a record of not selling keeps a risky deal low (got " .. never .. ")")
  near(DM.OwnScale(p1, mk({ chance = 0.2, closed = 5000 }), 1), 0.2, "own: many postings, one unit sells at your own chance", 1e-3)
  eq(DM.OwnScale(0.5, mk({ chance = 0.9, closed = 5 }), 1) > 0.5, true, "own: a better seller than the market raises it")
  eq(DM.OwnScale(0.9, mk({ chance = 1, closed = 5000 }), 1), 1, "own: never above 1")
  eq(DM.OwnScale(0.5, mk({ sold = 4, closed = 6 }), 1), 0.5, "own: no chance of yours, the market's, whatever you sold")
  eq(DM.OwnScale(0.5, { listed = 0, own = { chance = 0.2, closed = 5 } }, 1), 0.5, "own: no market demand, p as given")
  -- a market that drops 10 units a day reads as a sure sale for one unit in 2 days when every drop is a sale; the
  -- discounted rate does not, and your closed postings take over from it (AGB-549)
  do
    local q = { ok = true, safe = 1000, current = 900, age = 0, demand = 10, listed = 30 }
    local m = DM.Market(q, nil)
    local undiscounted = DM.Sold(10, 2, 1, 30)
    near(m.demand, 10 * DM.MARKET_SHARE, "market: the demand is the discounted drops")
    eq(DM.Marginal(m.demand, 2, 1, m.listed) < undiscounted - 0.01, true, "market: one unit's 2-day chance is under the undiscounted one")
    near(DM.OwnScale(DM.Marginal(m.demand, 2, 1, m.listed), m, 2), DM.Marginal(m.demand, 2, 1, m.listed), "market: no postings of yours, the discounted chance")
    local mine = DM.Market(q, { chance = 0.3, sold = 30 * 10, closed = 5000, confidence = "high" })
    eq(mine.demand, 10, "market: your own pace of 10 a day is over the discounted market's, and not discounted itself")
    local own = { chance = 0.3, sold = 1, closed = 5000, confidence = "high" }
    mine = DM.Market(q, own)
    near(DM.OwnScale(DM.Marginal(mine.demand, 2, 1, mine.listed), mine, 2), 0.3, "market: with many postings of yours the one-unit chance is yours, whatever the share", 1e-3)
    own = { chance = 0.3, sold = 1, closed = 5, confidence = "low" }
    mine = DM.Market(q, own)
    local p = DM.Marginal(mine.demand, 2, 1, mine.listed)
    near(DM.OwnScale(p, mine, 2), p * (1 + 0.5 * (0.3 / p - 1)), "market: 5 postings of yours weigh half")
  end
  -- the horizon: over 2 days at 1 a day the market's one-unit chance is Sold(1, 2, 1), not the 1-day one
  local two = DM.Sold(1, 2, 1, 0)
  near(DM.OwnScale(two, mk({ chance = 0.3, closed = 5 }), 2), two + 0.5 * (0.3 - two),
    "own: one unit over 2 days lands halfway between the market's and your own 2-day chance")

  -- ## Pattern: a dip that is the new price (Sniper Recommended resold it at the old 14-day median)
  fresh()
  local db = A.DB.Get()
  local function picks()
    SP.ResetCache()
    local rows = SP.Compute({ db = db, now = NOW, cut = 0.05, pct = 0.7, minVolume = 5, minProfit = 300,
      heldOf = function() return 0 end, roiOf = function() return nil end })
    local by = {}
    for _, r in ipairs(rows) do by[r.itemID] = r end
    return by
  end
  local restore = prices({
    ["31"] = { lows = cat(rep(1000, 10), { 600, 600, 600, 560 }) },  -- dropped 3 days ago and stays there
    ["32"] = { lows = cat(spiky, { 600 }) },                       -- swings 3x day to day: the median is a coin toss
    ["33"] = { lows = cat(rep(1000, 13), { 600 }), avail = cat(rep(20, 13), { 100 }) }, -- cheap in a wave of listings
    ["34"] = { lows = cat(rep(1000, 13), { 600 }) },                 -- a real dip: the control
    ["35"] = { lows = cat(rep(1000, 12), { 600, 600 }), avail = rep(30, 14) }, -- fell yesterday and held a 2nd day: the new price
    ["40"] = { lows = cat(rep(1000, 8), { false, false, false, false, false, 600 }) }, -- cheap after 5 days without a scan
  })
  local by = picks()
  eq(by[31], nil, "pattern dip-is-new-price: a price that dropped and stayed is not a deal")
  eq(by[32], nil, "pattern volatile: a price that swings 3x day to day is not a deal")
  eq(by[33], nil, "pattern flooded: cheap because far more are listed than usual is not a deal")
  eq(by[34] ~= nil, true, "a cheap day at the usual depth and a steady price stays a pick")
  eq(by[35], nil, "pattern held-dip: a lower level held for 2 days is the new price, not a deal")
  eq(by[40], nil, "pattern scan-gap: a low after days without a scan may have held since one of them: not a deal (AGB-670)")
  restore()

  -- ## Plan patterns, through Plan.Refresh with the game-side inputs
  fresh()
  db = A.DB.Get()
  local char = A.Util.Char()
  local function plan(o)
    local undo = prices(o.prices)
    db.settings.planInvest = o.invest or 1000 * G
    if o.canDE then db.canDE = { [char] = true } end
    A.Data.Changed()
    local R = P.Refresh(db, NOW, { char = char, settings = db.settings, range = "30d", gold = 2000 * G,
      crafts = function() return o.crafts or {} end, buys = function() return o.buys or {} end,
      picks = function() return o.picks or {} end, de = function() return o.de or {} end, vendor = function() return o.vendor or {} end })
    undo()
    local of = {}
    for _, a in ipairs(R.actions) do of[a.itemID] = a end
    return R, of
  end
  -- a Sniper buy-list row as the buy list hands it over (its old fields: the buy list's chance and profit per unit)
  local function buyRow(id, unit, units, extra)
    local r = { itemID = id, unitPrice = unit, qty = units, units = units, commodity = true, score = 30,
      estProfitUnit = 95000 - unit, chance = 0.9, confidence = "inferred", trustLevel = "high", auctionID = id * 10 }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
  end
  local dip = cat(rep(100000, 13), { 50000 }) -- 10g usual, 5g today

  -- Pattern held dip: a pick resold at the usual price after the price had fallen the day before and stayed
  local fallingAvail = { 80, 75, 70, 65, 60, 55, 50, 45, 40, 35, 30, 25, 20, 15 } -- 5 off the listings a day: 2 sold (MARKET_SHARE)
  local function pickOf(id) return { itemID = id, itemName = "Pick" .. id, current = 50000 } end
  R, of = plan({ prices = { ["36"] = { lows = dip, avail = fallingAvail } }, picks = { pickOf(36) } })
  eq(of[36] ~= nil and of[36].source, "picks", "a fresh dip (yesterday at the usual price) is a pick in the plan")
  eq(of[36] ~= nil and of[36].confidence, "low", "and a lead: low confidence, not checked live")
  R, of = plan({ prices = { ["37"] = { lows = cat(rep(100000, 12), { 50000, 50000 }), avail = fallingAvail } }, picks = { pickOf(37) } })
  eq(of[37], nil, "pattern held-dip: a pick whose low held since yesterday resells under that low, no profit: not in the plan")
  R, of = plan({ prices = { ["38"] = { lows = cat(rep(100000, 12), { 50000, 50000 }), avail = fallingAvail } }, buys = { buyRow(38, 50000, 5) } })
  eq(of[38], nil, "pattern held-dip: a live buy at a low that held since yesterday resells under it too: no profit, not in the plan")
  R, of = plan({ prices = { ["39"] = { lows = dip, avail = fallingAvail } }, buys = { buyRow(39, 50000, 5) } })
  eq(of[39] ~= nil, true, "a live buy at a fresh dip stays in the plan")
  R, of = plan({ prices = { ["41"] = { lows = cat(rep(100000, 8), { false, false, false, false, false, 50000 }), avail = fallingAvail } },
    buys = { buyRow(41, 50000, 5) } })
  eq(of[41], nil, "pattern scan-gap: a live buy at a low after days without a scan resells under it: no profit, not in the plan")

  -- Pattern pennies: a deal expected to make a few silver filled the plan
  local R, of = plan({ prices = {}, vendor = {
    { key = "v1", itemID = 41, kind = "under", price = 100, vendor = 150, profit = 50 },
    { key = "v2", itemID = 42, kind = "under", price = 5 * G, vendor = 8 * G, profit = 3 * G } } })
  eq(of[41], nil, "pattern pennies: a vendor deal making 50 copper is not worth a click")
  eq(of[42] ~= nil, true, "a vendor deal making 3g stays")

  -- Pattern no-demand: a buy priced on a guessed chance to sell, for an item nobody buys (its listings never go down)
  R, of = plan({ prices = { ["43"] = { lows = dip, avail = rep(20, 14) } }, buys = { buyRow(43, 50000, 5) } })
  eq(of[43], nil, "pattern no-demand: no buy of an item the market takes none of")
  eq((R.noData or 0) >= 1, true, "and it is counted as not enough data")

  -- Pattern beyond-demand: 30 units bought where the market takes 2 a day (the listings drop by 5 a day, 40% of it read as sales)
  local falling = { 70, 65, 60, 55, 50, 45, 40, 35, 30, 25, 20, 15, 10, 5 }
  R, of = plan({ prices = { ["44"] = { lows = dip, avail = falling } }, buys = { buyRow(44, 50000, 30) } })
  eq(of[44] ~= nil and of[44].qty >= 1 and of[44].qty <= 4, true,
    "pattern beyond-demand: buys stop near what the market takes in 2 days (got " .. tostring(of[44] and of[44].qty) .. ")")

  -- Pattern stale: a craft priced on data 10 days old
  R, of = plan({ prices = { ["45"] = { lows = rep(100000, 14), age = 10 } },
    crafts = { { recipeID = 45, itemID = 45, itemName = "Stale", cost = 20000, profit = 75000, canCraft = 0 } } })
  eq(of[45], nil, "pattern stale: no craft of an item whose price is 10 days old")

  -- Pattern concentration: the whole amount on one item
  local deep = {}
  for i = 1, 14 do deep[i] = i % 2 == 0 and 100 or 200 end
  R, of = plan({ invest = 100 * G, prices = { ["46"] = { lows = dip, avail = deep } }, buys = { buyRow(46, 50000, 12) } })
  eq(of[46] ~= nil and of[46].step == nil and of[46].blocked == "share", true,
    "pattern concentration: 60g of a 100g amount on one item is not funded")

  -- listings falling by 1 / MARKET_SHARE a day: the market takes 1 a day of them (AGB-549)
  local fall47 = {}
  for i = 1, 14 do fall47[i] = (15 - i) / A.DealMath.MARKET_SHARE end
  -- Pattern shared demand: three disenchants into a material the market takes 1 of a day each counted the whole demand
  -- (you sold the material every time you posted it, so each one alone looks sure to sell)
  for i = 1, 6 do
    local sp = A.DB.NextId()
    db.postings[sp] = { id = sp, t = NOW - i * 86400, itemID = 47, qty = 1, unit = 30000, duration = 3, state = "sold", char = char, house = "R-A" }
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - i * 86400 + 3600, itemID = 47, qty = 1, gross = 30000, cut = 1500,
      postingId = sp, char = char, house = "R-A" }
  end
  local deRows = {}
  for i = 1, 3 do
    deRows[i] = { key = "d" .. i, itemID = 470 + i, itemName = "Gear " .. i, ilvl = 10, price = G, de = 28500, profit = 18500,
      source = "estimate", mats = { { id = 47, chance = 1, qty = 1, price = 30000 } } }
  end
  R, of = plan({ canDE = true, prices = { ["47"] = { lows = rep(30000, 14), avail = fall47 } },
    de = deRows })
  local nDE = 0
  for _, a in ipairs(R.actions) do if a.kind == "de" then nDE = nDE + 1 end end
  eq(nDE, 2, "pattern shared demand: of three disenchants into a material that sells 1 a day, the week holds two, not all three (got " .. nDE .. ")")
  -- a disenchant the plan leaves out (a vendor deal of the same item nets more) yields nothing: the next one sells the material
  R, of = plan({ canDE = true, prices = { ["47"] = { lows = rep(30000, 14), avail = fall47 } },
    de = deRows, vendor = { { key = "v471", itemID = 471, kind = "under", price = G, vendor = 5 * G, profit = 4 * G } } })
  eq(of[471] and of[471].kind, "vendor", "shared demand: the vendor deal of the first item wins over its disenchant")
  eq(of[472] and of[472].kind, "de", "shared demand: so the second disenchant has the material's demand")
  -- a Sniper buy of the material and a disenchant into it share the material's demand: the disenchant sells behind the buy
  local mat47 = { ["47"] = { lows = rep(30000, 14), avail = fall47 } }
  local _, ofBuy = plan({ prices = mat47, buys = { buyRow(47, 5000, 3) } })
  local _, ofDE = plan({ canDE = true, prices = mat47, de = { deRows[1] } })
  local _, ofBoth = plan({ canDE = true, prices = mat47, buys = { buyRow(47, 5000, 3) }, de = { deRows[1] } })
  eq(ofBuy[47] ~= nil and ofDE[471] ~= nil, true, "shared demand: the material's buy alone and the disenchant alone are both in the plan")
  if ofBuy[47] and ofDE[471] then
    eq(ofBoth[47] and ofBoth[47].qty, ofBuy[47].qty, "shared demand: the buy comes first in the material's queue")
    eq(ofBoth[471] == nil or ofBoth[471].chance < ofDE[471].chance - 1e-9, true,
      "shared demand: the disenchant's material sells behind the bought units (chance " .. tostring(ofDE[471].chance) .. " alone, "
      .. tostring(ofBoth[471] and ofBoth[471].chance) .. " with the buy)")
  end
  db.canDE = nil
  -- the Enchanting skill is found under the client's own name for it (AGB-382): a German client stores "Verzauberkunst"
  local gear40 = { key = "d40", itemID = 481, itemName = "Gear 40", ilvl = 40, price = G, de = 28500, profit = 18500,
    source = "estimate", mats = { { id = 47, chance = 1, qty = 1, price = 30000 } } }
  db.profSkill = { [char] = { Verzauberkunst = { cur = 150, max = 225, t = NOW } } }
  _, ofDE = plan({ canDE = true, prices = mat47, de = { gear40 } })
  eq(ofDE[481] and ofDE[481].kind, "de", "a German enchanter at 150 disenchants item level 40 gear (it needs 100)")
  db.profSkill = { [char] = { Verzauberkunst = { cur = 50, max = 75, t = NOW } } }
  _, ofDE = plan({ canDE = true, prices = mat47, de = { gear40 } })
  eq(ofDE[481], nil, "an enchanter at 50 does not disenchant item level 40 gear")
  -- the profession list gives the skill without the profession window opened (AGB-382), under the client's own name
  local savedGP, savedGPI = GetProfessions, GetProfessionInfo
  GetProfessions = function() return 3, nil, nil, 5 end
  GetProfessionInfo = function(i)
    if i == 3 then return "Encantar", nil, 150, 225, 0, 0, 2940 end
    return "Pesca", nil, 10, 75, 0, 0, 356
  end
  db.profSkill = { [char] = { Cooking = { cur = 5, max = 75, t = NOW } } }
  A.SellAdvisor.RecordAbility()
  eq(A.DEDeals.Skill(db, char), 150, "the Enchanting skill is read from the profession list")
  eq((A.LevelUp.Skill(db, char)), "Cooking", "the level-up planner's last seen profession stays the window's")
  _, ofDE = plan({ canDE = true, prices = mat47, de = { gear40 } })
  eq(ofDE[481] and ofDE[481].kind, "de", "so the plan disenchants item level 40 gear with the window never opened")
  GetProfessions, GetProfessionInfo = savedGP, savedGPI
  db.profSkill, db.canDE = {}, nil

  -- Crafts the plan leaves out (under Min profit here) make no units the buys of the item queue behind
  local function only(R2, kind) local n = 0; for _, a in ipairs(R2.actions) do if a.kind == kind then n = n + 1 end end; return n end
  local mkt = { ["48"] = { lows = dip, avail = falling } }
  local craft48 = { { recipeID = 48, itemID = 48, itemName = "Craft", cost = 20000, canCraft = 0 } }
  local knower = A.Crafting.Knower
  A.Crafting.Knower = function() return nil end -- every recipe known
  local Rb, ofb = plan({ prices = mkt, buys = { buyRow(48, 50000, 30) } })
  local Rc, ofc = plan({ prices = mkt, crafts = craft48 })
  eq(ofb[48] ~= nil and ofc[48] ~= nil and ofc[48].net < ofb[48].net, true, "queue: the buy alone and the craft alone both pay, the buy more")
  if ofb[48] and ofc[48] then
    db.settings.planMinProfit = math.floor((ofc[48].net + ofb[48].net) / 2)
    local Rm, ofm = plan({ prices = mkt, buys = { buyRow(48, 50000, 30) }, crafts = craft48 })
    eq(only(Rm, "craft"), 0, "queue: the craft is under Min profit")
    eq(ofm[48] and ofm[48].kind == "buy" and ofm[48].qty, ofb[48].qty, "queue: the buy is sized as if the left-out craft made nothing")
    db.settings.planMinProfit = nil
  end

  -- An item both crafted and on the buy list, with prices too old to trust, counts once as left out
  local stale49 = { ["49"] = { lows = rep(100000, 14), age = 10 } }
  local craft49 = { { recipeID = 49, itemID = 49, itemName = "Stale", cost = 20000, canCraft = 0 } }
  eq(select(1, plan({ prices = stale49, crafts = craft49 })).noData, 1, "noData: the craft alone counts the item")
  eq(select(1, plan({ prices = stale49, buys = { buyRow(49, 50000, 3) } })).noData, 1, "noData: the buy alone counts the item")
  eq(select(1, plan({ prices = stale49, crafts = craft49, buys = { buyRow(49, 50000, 3) } })).noData, 1,
    "noData: crafted and on the buy list, the item counts once")
  A.Crafting.Knower = knower

  -- Nothing funded because each action would put over a quarter of the amount on its item: the reason is the share
  local Rs = P.Fill(P.Rank({ { kind = "buy", itemID = 1, gold = 5 * G, net = 2 * G, profit = 2 * G, slots = 1, days = 1 },
    { kind = "buy", itemID = 2, gold = 4 * G, net = 2 * G, profit = 2 * G, slots = 1, days = 1 } }),
    { gold = 10 * G, slots = 10, share = 10 * G * P.MAX_SHARE })
  eq(#Rs.steps, 0, "share: neither 5g nor 4g fits a quarter of 10g")
  eq(Rs.cheapest, nil, "share: no action is over budget, so there is no cheapest")
  eq(P.Blocked(Rs), "share", "share: the empty plan names the quarter cap, not a cheapest action")
  eq(P.Blocked(P.Fill({ { kind = "hit", itemID = 3, gold = G, net = G, profit = G, slots = 2 } }, { gold = 10 * G, slots = 1 })), "slots",
    "slots: an action that needs more bag space than is free")
  eq(P.Blocked(P.Fill({ { kind = "hit", itemID = 4, gold = 20 * G, net = G, profit = G, slots = 1 },
    { kind = "hit", itemID = 5, gold = 4 * G, net = G, profit = G, slots = 1 } }, { gold = 10 * G, share = 2.5 * G })), "gold",
    "gold: an action over budget names the budget (with its cheapest)")
  eq(P.Blocked({ rest = {} }), nil, "nothing left out: no reason")
end

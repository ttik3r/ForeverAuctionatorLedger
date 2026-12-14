-- One sell-chance engine: every surface that prints an item's sell chance reads SellChance, within 24 h, and
-- one 30-day stop-posting source serves the tooltip and Results. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SC, IS, SA, PC, RS, Q, T, R, U = A.SellChance, A.ItemStats, A.SellAdvisor, A.PriceCurve, A.Results, A.Query,
    A.Tooltip, A.Rate, A.Util
  local DAY, HOUR = 86400, 3600
  local db, char
  local function reset() fresh(); db = A.DB.Get(); char = U.Char(); U.ResetAH(); IS.Invalidate() end
  local function post(id, name, t, extra)
    local p = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = 1, remaining = 1, unit = 1000, mkt = 1000,
      deposit = 60, duration = 3, state = "open", char = char, house = "R-A" }
    for k, v in pairs(extra or {}) do p[k] = v end
    db.postings[p.id] = p
    return p
  end
  local function sell(p, after)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = p.t + after, itemID = p.itemID, itemName = p.itemName, qty = 1,
      gross = p.unit, cut = math.floor(p.unit * 0.05), depositBack = p.deposit, postingId = p.id, char = char, house = "R-A" }
    p.state, p.remaining = "sold", 0
  end
  local function expire(p)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = p.t + DAY, itemID = p.itemID, itemName = p.itemName, qty = 1,
      kind = "expired", depositLost = p.deposit, postingId = p.id, char = char, house = "R-A" }
    p.state, p.remaining = "expired", 0
  end
  local function cancel(p, after)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = p.t + after, itemID = p.itemID, itemName = p.itemName, qty = 1,
      kind = "cancelled", depositLost = p.deposit, postingId = p.id, char = char, house = "R-A" }
    p.state, p.remaining = "cancelled", 0
  end
  local function lineWith(lines, s)
    for _, l in ipairs(lines) do if l.text:find(s, 1, true) then return l.text .. " " .. (l.right or "") end end
  end

  -- ## Horizon: always 24 h (the 24 h posting), whatever lengths you post
  reset()
  eq(SC.Chance(nil, { db = db, now = NOW }).horizon, 24, "no postings: 24 h")
  for i = 1, 3 do post(700, "Short Leaf", NOW - i * DAY, { duration = 1, state = "expired" }) end
  A.Data.Changed()
  local c700 = SC.Chance(700, { db = db, now = NOW })
  eq(c700.horizon, 24, "posted at 2 h only: still 24 h")
  eq(c700.chance, SC.FromSummary(SC.Build(db, NOW).byItem[700], SC.Build(db, NOW).lambda0, 24, NOW).chance,
    "the chance is for 24 h")

  -- ## Journalator postings without a known outcome count nowhere: never paired ("imported"), or marked sold
  -- with the sale linked to another posting (the importer links only the first match)
  reset()
  local function jpost(state, t)
    local p = post(710, "Imported Leaf", t, { state = state, remaining = 0, src = "journalator" })
    p.duration = nil
    return p
  end
  local j1 = jpost("sold", NOW - DAY)
  jpost("sold", NOW - DAY + 60)
  sell(j1, HOUR)
  jpost("imported", NOW - 2 * DAY)
  A.Data.Changed()
  local e710 = SC.Build(db, NOW).byItem[710]
  eq(e710 and e710.posts, 1, "only the posting with its sale linked counts")
  eq(e710 and e710.sold, 1, "its sale counts")
  eq(math.abs((e710 and e710.unitDays or 0) - 1 / 24) < 1e-9, true, "exposure: the sold unit until its sale")

  -- ## Sale rate: sold / (sold + expired); a cancel is no failure
  eq(R.SaleRate(3, 1), 0.75, "3 sold, 1 expired"); eq(R.SaleRate(0, 2), 0, "only expiries")
  eq(R.SaleRate(0, 0), nil, "no sale and no expiry: unknown")
  reset()
  for i = 1, 3 do sell(post(800, "Rate Leaf", NOW - i * DAY), HOUR) end
  expire(post(800, "Rate Leaf", NOW - 4 * DAY))
  for i = 1, 4 do cancel(post(800, "Rate Leaf", NOW - 5 * DAY - i * HOUR), HOUR) end
  A.Data.Changed()
  local rows = Q.Items(db, "30d", nil, NOW, nil)
  eq(rows[1].saleRate, 0.75, "Query.Items: four cancels change nothing")
  eq(Q.Totals(db, "30d", nil, NOW).saleRate, 0.75, "Query.Totals")
  eq(IS.Compute(db, { itemID = 800, name = "Rate Leaf" }, nil, NOW).rate, 0.75, "item tooltip / ItemStats")
  eq(A.Stats.Compute(db, "30d", nil, NOW).listings.saleRate, 0.75, "Stats listings")
  local M = A.Market
  eq(M.ItemStats(M.ItemRecords(db, { itemID = 800, name = "Rate Leaf" }, nil)).saleRate, 0.75, "Market detail")
  -- closed postings (DealMath.OwnScale's weight): sold, expired and cancelled ones; an open one is not
  post(800, "Rate Leaf", NOW - HOUR)
  A.Data.Changed()
  local c800 = SC.Chance(800, { db = db, now = NOW })
  eq(c800.posts, 9, "9 postings"); eq(c800.closed, 8, "3 sold, 1 expired and 4 cancelled are closed; the open one is not")

  -- ## One item, one chance: tooltip line, verdict, AH panel hint, price advice, Sniper buy list, Results
  reset()
  local ID, NAME = 900, "Pin Herb"
  local item = { itemID = ID, name = NAME }
  sell(post(ID, NAME, NOW - 9 * DAY), 6 * HOUR)
  for i = 1, 5 do expire(post(ID, NAME, NOW - i * DAY - 2 * DAY)) end
  A.Data.Changed()
  local saveGI, saveValue = GetItemInfo, A.Market.ValueOf
  GetItemInfo = function() return NAME, nil, nil, nil, nil, nil, nil, nil, nil, nil, 100 end
  A.Market.ValueOf = function() return { value = 1000, source = "median", days = 14 } end
  local c = SC.Chance(ID, { db = db, now = NOW, name = NAME })
  eq(c.confidence ~= "inferred" and c.chance > 0 and c.chance < 1, true, "the item has its own chance (" .. c.chance .. ")")
  eq(c.horizon, 24, "horizon: 24 h")
  local pct = string.format("%d%% ", U.Round(c.chance * 100))

  -- tooltip: the Your sales line
  local cfg = T.Config({})
  cfg.lines.rate = "always"
  local S, Mk = T.Gather({ itemID = ID, name = NAME }, nil, cfg, NOW)
  eq(S.sellChance, c.chance, "tooltip: the engine's chance")
  local lines = T.BuildLines(S, Mk, cfg, false, NOW)
  local rateLine = lineWith(lines, "Sell chance")
  eq(rateLine ~= nil and rateLine:find(pct, 1, true) ~= nil, true, "tooltip line names the chance and horizon: " .. tostring(rateLine))
  -- verdict (tooltip line and bag sell advisor)
  local v = SA.Evaluate(item, SA.Context(db, NOW))
  eq(v.chance, c.chance, "verdict: the same chance"); eq(v.hours, c.horizon, "verdict: the same horizon")
  eq(S.verdict.chance, c.chance, "tooltip verdict: the same chance")
  eq(lines ~= nil and S.exposure.chance == S.verdict.chance and S.exposure.horizon == S.verdict.hours, true,
    "the tooltip's sell chance line and its verdict share one chance and horizon")
  -- AH panel post hint
  local h = IS.Hint(db, item, NOW)
  eq(h.chance, c.chance, "AH panel hint: the same chance"); eq(h.horizon, c.horizon, "AH panel hint: the same horizon")
  -- price advice: every posting at the market price, so the market point is the item's band
  local cv = PC.Curve(ID, { db = db, now = NOW })
  local adv = PC.Advise({ curve = cv, market = 1000, deposit = 60, cut = 0.05 })
  eq(adv.points[1].chance, c.chance, "price advice at market: the same chance"); eq(cv.hours, c.horizon, "price advice: the same horizon")
  -- Sniper buy list
  local bl = SC.BuyList({ { itemID = ID, unitPrice = 500, qty = 1, buyout = 500, estProfitUnit = 400 } }, { db = db, now = NOW })
  eq(bl.rows[1].chance, c.chance, "Sniper buy list: the same chance"); eq(bl.rows[1].horizon, c.horizon, "Sniper: the same horizon")
  -- Results stop list
  local res = RS.Compute(db, "7d", nil, NOW, nil, { valueOf = function() return 1000 end, vendorOf = function() return 100 end,
    classOf = function() return nil end, nameOf = function() return NAME end })
  local row
  for _, r in ipairs(res.stop.rows) do if r.itemID == ID then row = r end end
  eq(row ~= nil, true, "Results lists the item")
  eq(row and row.verdict.chance, c.chance, "Results: the same chance"); eq(row and row.verdict.hours, c.horizon, "Results: the same horizon")
  -- Stats by item
  local qr
  for _, r in ipairs(Q.Items(db, "7d", nil, NOW, nil)) do if r.itemID == ID then qr = r end end
  eq(qr.sellChance, c.chance, "Stats by item: the same chance")
  GetItemInfo, A.Market.ValueOf = saveGI, saveValue

  -- ## Stop posting: one 30-day source for the tooltip and Results, whatever the period
  reset()
  -- item 901 expired five times this week but sold ten in the weeks before: fine over 30 days
  for i = 1, 10 do sell(post(901, "Fine Herb", NOW - 15 * DAY - i * HOUR), HOUR) end
  for i = 1, 5 do expire(post(901, "Fine Herb", NOW - i * DAY)) end
  -- item 902 expired six times three weeks ago: flagged over 30 days, nothing this week
  for i = 1, 6 do expire(post(902, "Dud Herb", NOW - 20 * DAY - i * HOUR)) end
  A.Data.Changed()
  local week = IS.StartT("7d", NOW)
  local opts = { valueOf = function() return nil end, vendorOf = function() return nil end, classOf = function() return nil end }
  local listed = {}
  for _, r in ipairs(RS.Compute(db, "7d", nil, NOW, nil, opts).stop.rows) do listed[r.itemID] = r end
  eq(IS.Compute(db, { itemID = 901, name = "Fine Herb" }, week, NOW).stop, nil, "tooltip: no flag on a bad week of a good month")
  eq(listed[901], nil, "Results agrees")
  local s902 = IS.Compute(db, { itemID = 902, name = "Dud Herb" }, week, NOW).stop
  eq(s902 ~= nil, true, "tooltip: flagged over the last 30 days, even with a quiet week")
  eq(listed[902] ~= nil and listed[902].flag, s902, "Results lists it with the same reason")
  -- the Plan blocks the same list, whatever its range
  local pstop = A.Plan.Inputs(db, NOW, { char = char, range = "7d" }).stop
  eq(pstop[902] ~= nil, true, "Plan at a 7-day range: blocks the item flagged over 30 days")
  eq(pstop[901], nil, "Plan at a 7-day range: no block on a bad week of a good month")
end

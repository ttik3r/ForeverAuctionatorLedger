-- Tests for Source/Ledger/PriceCurve.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local PC, SC, DAY, HOUR = A.PriceCurve, A.SellChance, 86400, 3600
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local db, char
  local function post(id, t, qty, unit, mkt, extra)
    local p = { id = A.DB.NextId(), t = t, itemID = id, qty = qty, remaining = qty, unit = unit, mkt = mkt, duration = 3,
      state = "open", char = char, house = "R-A" }
    for k, v in pairs(extra or {}) do p[k] = v end
    db.postings[p.id] = p
    return p
  end
  local function sale(p, t, qty)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = p.itemID, qty = qty, gross = p.unit * qty, cut = 0,
      postingId = p.id, char = char, house = "R-A" }
    p.state = "sold"
  end
  local function fail(p, t, kind, qty)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = p.itemID, qty = qty or p.qty, kind = kind,
      depositLost = 0, postingId = p.id, char = char, house = "R-A" }
    p.state = kind
  end
  local function reset() fresh(); db = A.DB.Get(); char = A.Util.Char() end

  -- ## Bands: 90% or less, under 100%, 100-110%, over 110%
  eq(PC.Band(0.5), 1, "band deep"); eq(PC.Band(0.9), 1, "0.9 is the deep band")
  eq(PC.Band(0.95), 2, "band under"); eq(PC.Band(1), 3, "at market is 100-110%")
  eq(PC.Band(1.1), 3, "1.1 is still 100-110%"); eq(PC.Band(1.11), 4, "band over")
  eq(PC.Band(0), nil, "zero ratio"); eq(PC.Band(nil), nil, "no ratio"); eq(PC.Band(0 / 0), nil, "nan ratio")

  -- ## Per-band chance: SellChance's model over the band's postings; no posting in the band = the prior estimate
  reset()
  local t0 = NOW - DAY
  for i = 1, 4 do -- item 10 at market: four 24 h posts each sold after 6 h -> 4 sold over 1 unit-day
    local p = post(10, t0 + i * 60, 1, 1000, 1000); sale(p, p.t + 6 * HOUR, 1)
  end
  for i = 1, 2 do -- item 10 at 80%: two expiries, 2 unit-days, nothing sold
    local p = post(10, t0 + 300 + i, 1, 800, 1000); fail(p, p.t + DAY, "expired")
  end
  local p12 = post(12, t0 + 400, 1, 1050, 1000); fail(p12, p12.t + DAY, "expired") -- item 12 at market, expired
  local pc = post(12, t0 + 500, 2, 1000, 1000); fail(pc, pc.t + 12 * HOUR, "cancelled") -- a cancel is exposure
  post(10, t0 + 600, 5, 1000, 1000)          -- still open: exposure so far (as SellChance), not a closed unit
  post(10, t0 + 700, 5, 1000, nil, { state = "expired" }) -- no market at post time: left out
  A.Data.Changed()
  local B = PC.Build(db, NOW)
  eq(B.units[10], 6, "closed units with a market only")
  eq(B.hours, 24, "SellChance's horizon: the usual 24 h duration")
  eq(B.items[10][3].sold, 4, "item band sold")
  near(B.items[10][3].unitDays, 1 + 5 * (DAY - 600) / DAY, "item band exposure, the open posting so far")
  near(B.items[10][1].unitDays, 2, "expired posts expose their full duration")
  near(B.items[12][3].unitDays, 1 + 2 * 0.5, "cancelled after 12 h exposes 2 units half a day")
  local r12 = PC.BandChance(B, 12, 3, 24)
  near(r12.chance, SC.Chance(12, { db = db, now = NOW, hours = 24 }).chance, "posted in one band only: SellChance's chance")
  eq(r12.confidence, SC.Chance(12, { db = db, now = NOW }).confidence, "and its confidence"); eq(r12.source, "item", "own posts in the band")
  local r11 = PC.BandChance(B, 11, 3, 24)
  eq(r11.source, "prior", "no own posts: the prior estimate"); eq(r11.confidence, "inferred", "no own posts is inferred")
  near(r11.chance, SC.Chance(11, { db = db, now = NOW, hours = 24 }).chance, "the prior estimate is SellChance's")
  local r10 = PC.BandChance(B, 10, 3, 24)
  eq(r10.chance > PC.BandChance(B, 10, 1, 24).chance, true, "selling band beats the expiring band")
  eq(r10.chance > PC.BandChance(B, 10, 3, 2).chance, true, "a longer duration sells more")
  near(r10.ratio, 1, "own mean ratio in the band")
  eq(PC.BandChance(B, 10, 4, 24).ratio, PC.BANDS[4].rep, "no own posts: the band's middle")
  local cv = PC.Curve(10, { build = B, now = NOW })
  eq(cv.gate, true, "6 closed units pass the gate"); eq(#cv.bands, 4, "four bands"); eq(cv.hours, 24, "at the horizon")
  eq(PC.Curve(12, { build = B, now = NOW }).gate, true, "3 closed units pass the gate")
  eq(PC.Curve(11, { build = B, now = NOW }).gate, false, "never posted: below the gate")

  -- ## Window and confidence are SellChance's: 30 days, stale after 3 days
  reset()
  for i = 1, 3 do
    local p = post(30, NOW - 10 * DAY + i * 60, 1, 1000, 1000); sale(p, p.t + 6 * HOUR, 1)
  end
  local old = post(30, NOW - 40 * DAY, 1, 800, 1000); fail(old, old.t + DAY, "expired") -- 40 days old
  A.Data.Changed()
  B = PC.Build(db, NOW)
  eq(PC.BandChance(B, 30, 3, 24).confidence, "stale", "10-day-old band is stale, as SellChance")
  eq(PC.BandChance(B, 30, 1, 24).source, "prior", "a posting outside the 30-day window is left out")

  -- ## Advice: expected net per posting = chance x (price - cut) - (1 - chance) x deposit, best marked
  local function curve(c1, c2, c3, c4)
    return { gate = true, bands = {
      { chance = c1, confidence = "low", source = "all", ratio = 0.85 },
      { chance = c2, confidence = "medium", source = "item", ratio = 0.95 },
      { chance = c3, confidence = "high", source = "item", ratio = 1.02 },
      { chance = c4, confidence = "low", source = "item", ratio = 1.2 } } }
  end
  local adv = PC.Advise({ curve = curve(0.9, 0.8, 0.3, 0.1), market = 1000, deposit = 50, cut = 0.05 })
  eq(#adv.points, 3, "market, undercut and your other band")
  eq(adv.points[1].key, "market", "market first"); eq(adv.points[1].price, 1000, "market price")
  near(adv.points[1].net, 0.3 * 950 - 0.7 * 50, "net at market")
  eq(adv.points[2].price, 950, "one undercut step"); eq(adv.points[2].cut, 47, "cut floors like the Verdict")
  near(adv.points[2].net, 0.8 * 903 - 0.2 * 50, "net undercut")
  eq(adv.points[3].key, "band", "own band point"); eq(adv.points[3].price, 1200, "at your mean ratio there")
  eq(adv.points[3].label, "120%", "band label")
  eq(adv.best, 2, "undercut nets the most"); eq(adv.points[2].best, true, "best marked")
  eq(adv.points[1].best, nil, "others unmarked")
  adv = PC.Advise({ curve = curve(0.9, 0.8, 0.3, 0.9), market = 1000, deposit = 50, cut = 0.05 })
  eq(adv.best, 3, "a band that sells at a higher price wins")
  local c = curve(0.9, 0.8, 0.3, 0.1); c.bands[4].source = "class"
  adv = PC.Advise({ curve = c, market = 1000, deposit = 50, cut = 0.05 })
  eq(#adv.points, 2, "no own posts in the other bands: two points")
  adv = PC.Advise({ curve = curve(0.5, 0.5, 0.5, 0.5), market = 1000, deposit = 0, cut = 0.05 })
  eq(adv.best, 3, "equal chances: the highest price")
  c = curve(0.9, 0.8, 0.3, 0.1); c.gate = false
  eq(PC.Advise({ curve = c, market = 1000, deposit = 50, cut = 0.05 }), nil, "below the gate: nothing")
  eq(PC.Advise({ curve = curve(0.9, 0.8, 0.3, 0.1), market = nil, deposit = 50 }), nil, "no market price: nothing")

  -- ## Undercut regret
  reset()
  local function side(n, unit, sold, qty)
    for i = 1, n do
      local p = post(20, NOW - 2 * DAY + i * 60 + unit, qty, unit, 1000)
      if i <= sold then sale(p, p.t + HOUR, qty) else fail(p, p.t + DAY, "expired") end
    end
  end
  side(5, 900, 4, 2)  -- under: 8 sold, 2 expired -> 80%
  side(5, 1000, 3, 1) -- at market: 3 sold, 2 expired -> 60%
  local pcan = post(20, NOW - DAY, 4, 900, 1000); fail(pcan, NOW - DAY + HOUR, "cancelled") -- cancels are no failures
  A.Data.Changed()
  local R = PC.Regret(db, "all", nil, NOW, nil)
  eq(R.under.posts, 5, "under-market postings"); eq(R.above.posts, 5, "at or above postings")
  near(R.under.sellThrough, 0.8, "under sell-through"); near(R.above.sellThrough, 0.6, "at or above sell-through")
  eq(R.gap, 4 * 2 * 100 * 0.95, "price below market on the under sales, after the AH cut"); eq(R.sales, 4, "under sales")
  near(R.share, 0.75, "share that would have sold at market")
  eq(R.givenUp, 570, "gold given up (net of the cut)"); eq(R.likely, 3, "sales that would likely have sold anyway")
  eq(R.enough, true, "5 postings each side pass the gate")
  db.failures[#db.failures] = nil -- drop the cancel, then one at-market posting's expiry
  for i = #db.failures, 1, -1 do
    local p = A.Archive.PostingByID(db, db.failures[i].postingId)
    if p.unit == 1000 then table.remove(db.failures, i); break end
  end
  A.Data.Changed()
  R = PC.Regret(db, "all", nil, NOW, nil)
  eq(R.above.posts, 4, "4 resolved at-market postings"); eq(R.enough, false, "below the sample gate")
  side(5, 1000, 5, 1) -- at market always sells: share capped at 1
  A.Data.Changed()
  R = PC.Regret(db, "all", nil, NOW, nil)
  eq(R.share, 1, "share capped at 1"); eq(R.givenUp, 760, "everything given up"); eq(R.enough, true, "gate passes again")
end

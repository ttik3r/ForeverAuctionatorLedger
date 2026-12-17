-- Tests for crafted cost basis, SellChance exposure (imported postings too), sale rate, sell-through, stop flag.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local R, IS, C, Q = A.Rate, A.ItemStats, A.Cost, A.Query
  local H, DAY = A.History, 86400
  local function near(got, want, label)
    eq(got ~= nil and math.abs(got - want) < 1e-9, true, label .. " (got " .. tostring(got) .. ")")
  end
  local nextId = 100
  local function post(db, f)
    nextId = nextId + 1
    local p = { id = nextId, t = NOW - 10 * DAY, itemID = 700, itemName = "Rate Herb", qty = 1, unit = 1000, deposit = 10,
      state = "expired", duration = 3, char = "Hero-Realm-Alliance" }
    for k, v in pairs(f or {}) do p[k] = v end
    if p.state == "open" then p.remaining = p.qty end
    db.postings[p.id] = p
    return p
  end
  local function sale(db, p, qty, atT, gross)
    local r = { id = #db.sales + 1, postingId = p.id, itemID = p.itemID, itemName = p.itemName, qty = qty,
      gross = gross or 1000 * qty, cut = 50 * qty, depositBack = 10, t = atT, char = p.char }
    table.insert(db.sales, r)
    return r
  end
  local function fail(db, p, kind, qty, lost, atT)
    table.insert(db.failures, { id = #db.failures + 1, postingId = p.id, itemID = p.itemID, itemName = p.itemName,
      qty = qty, kind = kind, depositLost = lost, t = atT or p.t + 86400, char = p.char })
  end

  -- ## Crafted cost basis
  local realPrice = H.HomePrice
  H.HomePrice = function(id) return ({ [10] = 100, [11] = 50 })[id] end
  fresh()
  local db = A.DB.Get()
  local item = { itemID = 500, name = "Crafted Thing" }
  eq(C.FromCrafts(db, item), nil, "crafted: no crafts")
  eq(C.Basis(db, item), nil, "crafted: basis unknown")
  A.Crafts.Add(db, A.Crafts.Record("Hero", 1, { 500, 2 }, { { 10, 4 } }, NOW)) -- 400 for 2 units
  A.Crafts.Add(db, A.Crafts.Record("Hero", 1, { 500, 1 }, { { 10, 1 }, { 11, 2 } }, NOW)) -- 200 for 1 unit
  A.Data.Changed()
  eq(C.FromCrafts(db, item), math.floor(600 / 3), "crafted: average reagent cost per unit")
  local c, src = C.Basis(db, item)
  eq(c, 200, "crafted basis value"); eq(src, "crafted", "crafted basis source")
  eq(C.SOURCE_LABEL.crafted, "crafted", "crafted label")
  A.Crafts.Add(db, A.Crafts.Record("Hero", 1, { 500, 1 }, { { 10, 3 } }, NOW)) -- index follows new crafts
  eq(C.FromCrafts(db, item), math.floor(900 / 4), "crafted: new craft is included")
  A.Crafts.Add(db, A.Crafts.Record("Hero", 2, { 501, 1 }, { { 99, 1 } }, NOW)) -- reagent without a price
  eq(C.FromCrafts(db, { itemID = 501, name = "X" }), nil, "crafted: unpriced reagent gives no cost")
  -- Order: override > purchases > crafted.
  table.insert(db.purchases, { id = 1, itemID = 500, itemName = "Crafted Thing", qty = 1, price = 777, t = NOW, char = "Hero-Realm-Alliance" })
  A.Data.Changed()
  c, src = C.Basis(db, item)
  eq(c, 777, "purchases beat crafted"); eq(src, "purchases", "purchases source")
  C.SetOverride(db, item, 5)
  c, src = C.Basis(db, item)
  eq(c, 5, "override beats purchases"); eq(src, "override", "override source")
  db.purchases = {}; db.costOverrides = {}
  A.Data.Changed()
  c, src = C.Basis(db, item)
  eq(c, 225, "crafted when nothing else is known"); eq(src, "crafted", "crafted source")
  H.HomePrice = realPrice

  -- ## Exposure per posting (SellChance.Exposure)
  fresh(); db = A.DB.Get()
  local SC = A.SellChance
  local function exp(p, sales, now)
    local x = SC.Exposure(p, SC.Outcomes(sales), now or NOW)
    return x.sold, x.unitDays
  end
  local p1 = post(db, { state = "expired", endT = NOW - 10 * DAY + 86400 })
  local s, d = exp(p1, {})
  eq(s, 0, "expired: no sold"); near(d, 1, "expired: full duration unit-day")
  local p2 = post(db, { state = "cancelled", qty = 4, endT = NOW - 10 * DAY + 6 * 3600 })
  s, d = exp(p2, {})
  eq(s, 0, "cancelled: not sold"); near(d, 4 * 0.25, "cancelled: exposure until the cancel time")
  local p3 = post(db, { state = "expired", endT = nil })
  s, d = exp(p3, {})
  near(d, 1, "no endT: falls back to the duration")
  local p4 = post(db, { state = "sold", qty = 1, endT = NOW - 10 * DAY + 12 * 3600 })
  local sl = { sale(db, p4, 1, p4.t + 12 * 3600) }
  s, d = exp(p4, sl)
  eq(s, 1, "sold unit"); near(d, 0.5, "sold: exposed until the sale")
  local p5 = post(db, { state = "expired", qty = 5, endT = NOW - 10 * DAY + 86400 })
  sl = { sale(db, p5, 2, p5.t + 3600) }
  s, d = exp(p5, sl)
  eq(s, 2, "partial: sold"); near(d, 2 / 24 + 3, "partial: sold units until sale, the rest the full duration")
  local p6 = post(db, { state = "open", qty = 2, t = NOW - 6 * 3600 })
  s, d = exp(p6, {})
  near(d, 2 * 0.25, "open: exposed until now")
  local p7 = post(db, { state = "open", qty = 1, t = NOW - 3 * 86400 })
  s, d = exp(p7, {})
  near(d, 1, "open past its duration: capped at the duration")

  -- ## Imported Journalator postings: no duration, no end time, remaining 0. A sold-out one needs no end time
  -- (exposure runs to the last sale); unsold units with no end run 24 h (SC.HORIZON_DURATION). One with no
  -- known outcome (never paired: "imported"; marked sold with no sale linked) counts nowhere.
  local function imported(f)
    local p = post(db, f)
    p.duration, p.endT, p.remaining, p.src = nil, nil, 0, "journalator"
    return p
  end
  local i1 = imported({ state = "sold", qty = 2 })
  sl = { sale(db, i1, 1, i1.t + 3 * 3600), sale(db, i1, 1, i1.t + 9 * 3600) }
  s, d = exp(i1, sl)
  eq(s, 2, "imported sold out: both units sold"); near(d, (3 + 9) / 24, "imported sold out: each unit until its sale")
  near(SC.Exposure(i1, SC.Outcomes(sl), NOW).days, 9 / 24, "imported sold out: listed until the last sale")
  local i2 = imported({ state = "sold", qty = 3 })
  sl = { sale(db, i2, 1, i2.t + 6 * 3600) }
  s, d = exp(i2, sl)
  eq(s, 1, "imported partly sold"); near(d, 6 / 24 + 2, "imported unsold units: 24 h")
  local i3 = imported({ state = "imported", qty = 1 })
  eq(SC.Exposure(i3, SC.Outcomes({}), NOW), nil, "imported, never paired: no exposure")
  local i5 = imported({ state = "sold", qty = 1 })
  eq(SC.Exposure(i5, SC.Outcomes({}), NOW), nil, "imported sold with the sale linked elsewhere: no exposure")
  local i4 = imported({ state = "expired", qty = 1 })
  i4.duration = 1
  s, d = exp(i4, {})
  near(d, 2 / 24, "imported with a known duration: that duration")
  A.Data.Changed()
  local ci = SC.Chance(700, { db = db, now = NOW })
  eq(ci.confidence ~= "inferred", true, "imported postings give the item a sell chance")
  eq(ci.sold, 6, "imported sales count in the item's sold units (3 of the 6)")

  -- ## SellChance.Build: prior = median rate, confidence badges
  fresh(); db = A.DB.Get(); nextId = 100
  local function mk(id, name, sold, lastAge, extra)
    for i = 1, sold do
      local p = post(db, { itemID = id, itemName = name, state = "sold", t = NOW - lastAge * DAY + i * 10,
        endT = NOW - lastAge * DAY + i * 10 + 86400 })
      sale(db, p, 1, p.t + 86400)
    end
    for _ = 1, (extra or 0) do post(db, { itemID = id, itemName = name, t = NOW - lastAge * DAY, endT = NOW - lastAge * DAY + 86400 }) end
  end
  mk(1, "A", 4, 1) -- 4 sold / 4 unit-days = 1
  mk(2, "B", 1, 1, 1) -- 1 / 2 = 0.5
  mk(3, "C", 1, 1, 9) -- 1 / 10 = 0.1
  A.Data.Changed()
  local b0 = SC.Build(db, NOW)
  near(b0.lambda0, 0.5, "prior is the median rate")
  local a, b = SC.Chance(1, { db = db, now = NOW }), SC.Chance(2, { db = db, now = NOW })
  near(a.lambda, (4 + 1) / (4 + 1 / 0.5), "A shrunk rate: 4 sold over 4 unit-days, the prior worth one sale")
  eq(a.confidence, "medium", "4 sales: not low"); eq(b.confidence, "low", "1 sale: low")
  eq(SC.Badge(a.confidence), nil, "no badge for solid fresh data"); eq(SC.Badge(b.confidence), "low confidence", "low badge")
  eq(SC.Build(db, NOW), b0, "build is cached")
  eq(SC.Chance(99, { db = db, now = NOW, name = "none" }).confidence, "inferred", "unknown item: the prior estimate")
  mk(4, "D", 3, 5) -- 3 sales, last activity 5 days ago
  A.Data.Changed()
  local dd = SC.Chance(4, { db = db, now = NOW })
  eq(dd.confidence, "stale", "older than 3 days: stale"); eq(SC.Badge(dd.confidence), "stale", "stale badge")
  -- Ignored characters stay out.
  db.settings.ignoredChars = { ["Hero-Realm-Alliance"] = true }
  A.Data.Changed()
  eq(SC.Chance(1, { db = db, now = NOW }).confidence, "inferred", "ignored character gives no sell chance")
  db.settings.ignoredChars = nil
  A.Data.Changed()

  -- ## Cancels are exposure, not failures (ItemStats.Compute)
  fresh(); db = A.DB.Get(); nextId = 100
  local pa = post(db, { state = "sold", endT = NOW - 10 * DAY + 3600 }); sale(db, pa, 1, pa.t + 3600)
  local pb = post(db, { state = "cancelled", endT = NOW - 10 * DAY + 7200 }); fail(db, pb, "cancelled", 1, 10, pb.endT)
  local pc = post(db, { state = "expired", endT = NOW - 10 * DAY + 86400 }); fail(db, pc, "expired", 1, 10, pc.endT)
  A.Data.Changed()
  local S = IS.Compute(db, { itemID = 700, name = "Rate Herb" }, nil)
  near(S.rate, 1 / 2, "sale rate: sold / (sold + expired), the cancel is no failure")
  near(S.exposure.unitDays, 1 / 24 + 2 / 24 + 1, "exposure unit-days: sale + cancel + expiry")
  eq(S.exposure.sold, 1, "exposure sold units")
  near(S.sellThrough, 0.5, "sell-through ignores cancels")
  near(S.lostDepositRate, 20 / 30, "lost-deposit rate: lost / (lost + returned)")
  eq(S.sellChance ~= nil and S.sellChance > 0 and S.sellChance < 1, true, "sell chance is a probability")
  eq(S.confidence, "stale", "badge on one sale, 10 days old")

  -- ## Flags / stop posting
  local f = R.Flags({ sold = 1, expired = 3, closed = 4, depositLost = 100, gross = 1000, cut = 50 })
  eq(f.stop, nil, "under the sample minimum: no flag")
  f = R.Flags({ sold = 0, expired = 20, closed = 1, depositLost = 500 })
  eq(f.stop, nil, "one 20-stack that expired: one posting, no flag")
  f = R.Flags({ sold = 0, expired = 20, closed = 2, depositLost = 500 })
  eq(f.stop, nil, "two postings: still too few")
  f = R.Flags({ sold = 0, expired = 20, closed = 3, depositLost = 500 })
  eq(f.stop ~= nil, true, "three expired postings flag")
  eq(R.Enough(4, 3), false, "Enough: 4 units over 3 postings is too few units")
  eq(R.Enough(5, 2), false, "Enough: 5 units over 2 postings is too few postings")
  eq(R.Enough(5, 3), true, "Enough: 5 units over 3 postings")
  local seen = {}
  eq(R.NewPosting(seen, { postingId = 7 }) + R.NewPosting(seen, { postingId = 7 }) + R.NewPosting(seen, {})
    + R.NewPosting(seen, {}), 3, "NewPosting: one per posting id, one per record without one")
  f = R.Flags({ sold = 1, expired = 5, closed = 6, depositLost = 10, depositBack = 10, gross = 100000, cut = 5000 })
  eq(f.stop ~= nil and f.stop:find("sale rate", 1, true) ~= nil, true, "low sale rate flags")
  near(f.sellThrough, 1 / 6, "sell-through value"); near(f.lostDepositRate, 0.5, "lost-deposit rate value")
  f = R.Flags({ sold = 4, expired = 2, closed = 6, depositLost = 900, gross = 1000, cut = 50, cost = 100 })
  eq(f.stop ~= nil and f.stop:find("deposits") ~= nil, true, "deposits above profit flag (profit 550)")
  f = R.Flags({ sold = 4, expired = 2, closed = 6, depositLost = 300, gross = 1000, cut = 50, cost = 100 })
  eq(f.stop, nil, "deposits under profit: no flag")
  f = R.Flags({ sold = 5, expired = 0, closed = 5, cancelled = 9, depositLost = 0, gross = 1000, cut = 50 })
  eq(f.stop, nil, "cancels never flag"); near(f.sellThrough, 1, "cancels leave sell-through at 100%")
  f = R.Flags({})
  eq(f.sellThrough, nil, "no data: no sell-through"); eq(f.lostDepositRate, nil, "no data: no deposit rate")

  -- ## Query.Items rows and the Items CSV
  fresh(); db = A.DB.Get(); nextId = 100
  for i = 1, 6 do
    local p = post(db, { itemID = 800, itemName = "Dud", t = NOW - (9 - i) * DAY, endT = NOW - (9 - i) * DAY + 86400 })
    fail(db, p, "expired", 1, 40, p.endT)
  end
  local ps = post(db, { itemID = 801, itemName = "Good", state = "sold", endT = NOW - 8 * DAY + 3600 })
  sale(db, ps, 1, ps.endT)
  A.Data.Changed()
  local rows = Q.Items(db, "all", nil, NOW, nil)
  local by = {}
  for _, r in ipairs(rows) do by[r.itemName] = r end
  eq(by.Dud.stop ~= nil, true, "row: stop flag on a dud")
  near(by.Dud.sellThrough, 0, "row: dud sell-through"); near(by.Dud.lostDepositRate, 1, "row: all deposits lost")
  eq(by.Dud.sellChance < by.Good.sellChance, true, "row: dud sells less than the good item (prior keeps it above 0)")
  eq(by.Dud.confidence, "low confidence", "row: low confidence")
  eq(by.Good.stop, nil, "row: good item not flagged")
  eq(by.Good.sellChance ~= nil and by.Good.sellChance > 0, true, "row: sell chance")
  eq(by.Good.saleRate, 1, "row: saleRate")
  local csv = A.Stats.ItemsCSV(rows)
  eq(csv:find("Sell chance %%") ~= nil and csv:find("Stop posting", 1, true) ~= nil, true, "csv columns")
  local filtered = Q.Items(db, "7d", nil, NOW, nil)
  eq(#filtered >= 0, true, "range filter runs")

  -- ## Post hint tiers: the sale rate at or below / above the hint price
  fresh(); db = A.DB.Get(); nextId = 100
  local posts, sales, fails = {}, {}, {}
  for i = 1, 3 do -- cheap postings: sell
    local p = post(db, { unit = 900, state = "sold", t = NOW - i * DAY, endT = NOW - i * DAY + 3600 })
    posts[#posts + 1] = p; sales[#sales + 1] = sale(db, p, 1, p.endT, 900)
  end
  for i = 1, 2 do -- dear postings: expire; one cancelled
    local p = post(db, { unit = 5000, state = "expired", t = NOW - i * DAY, endT = NOW - i * DAY + 86400 })
    posts[#posts + 1] = p; fails[#fails + 1] = { postingId = p.id, kind = "expired", qty = 1 }
  end
  local pcx = post(db, { unit = 5000, state = "cancelled", t = NOW - 2 * DAY, endT = NOW - 2 * DAY + 3600 })
  posts[#posts + 1] = pcx; fails[#fails + 1] = { postingId = pcx.id, kind = "cancelled", qty = 1 }
  local h = IS.PostHint(sales, fails, posts)
  eq(h.atOrBelow.rate, 1, "hint: cheap tier sells"); near(h.above.rate, 0, "hint: dear tier expires")
  eq(h.above.units, 2, "hint: the cancelled unit is no failure and not counted")
  local text = A.Tooltip.HintText(h)
  local both = text[2].right .. " " .. text[3].right
  eq(both:find("100%", 1, true) ~= nil and both:find("/1d", 1, true) == nil, true, "hint text shows the tier sale rates")

  -- ## Stays O(records): one build serves every item
  fresh(); db = A.DB.Get(); nextId = 100
  for i = 1, 3000 do
    local p = post(db, { itemID = 1000 + (i % 300), itemName = "Bulk" .. (i % 300), t = NOW - (i % 20) * DAY, state = "expired",
      endT = NOW - (i % 20) * DAY + 86400 })
    if i % 3 == 0 then p.state = "sold"; sale(db, p, 1, p.t + 3600) end
  end
  A.Data.Changed()
  local clock = os.clock()
  local bb = SC.Build(db, NOW)
  for i = 0, 299 do SC.Chance(1000 + i, { build = bb, now = NOW, name = "Bulk" .. i }) end
  eq(SC.Build(db, NOW), bb, "bulk: build cached")
  eq(os.clock() - clock < 1.5, true, "bulk: 3000 postings, 300 items in well under 1.5 s")
  eq(#Q.Items(db, "all", nil, NOW, nil) > 0, true, "bulk: Items rows")
end

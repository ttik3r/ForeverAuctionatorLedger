-- Tests for Source/Ledger/PanelHints.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local PH, DAY, HOUR = A.PanelHints, 86400, 3600
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local db, char
  local function post(id, t, qty, unit, dur, state, extra)
    local p = { id = A.DB.NextId(), t = t, itemID = id, qty = qty, remaining = qty, unit = unit, duration = dur or 3,
      state = state or "open", char = char, house = "R-A" }
    for k, v in pairs(extra or {}) do p[k] = v end
    db.postings[p.id] = p
    return p
  end
  local function sale(p, t, qty, unit)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = p.itemID, qty = qty, gross = unit * qty, cut = 0,
      postingId = p.id, char = char, house = "R-A" }
    p.state = "done"
  end
  local function fail(p, t, kind)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = p.itemID, qty = p.qty, kind = kind,
      depositLost = 0, postingId = p.id, char = char, house = "R-A" }
    p.state = "lost"
  end
  local function reset() fresh(); db = A.DB.Get(); char = A.Util.Char(); A.ItemStats.Invalidate() end

  -- ## No sales: no hint
  reset()
  eq(PH.Hint(db, { itemID = 5 }, NOW, 100), nil, "no sales no hint")
  eq(#PH.Undercuts(db, char, NOW, function() return 1 end), 0, "no auctions no rows")

  -- ## Exposure model: 4 sales (each after 12 h), one expiry (24 h), one cancel after 6 h (exposure, no failure)
  reset()
  for i = 1, 4 do
    local p = post(7, NOW - (10 - i) * DAY, 1, 1000 + i * 10)
    sale(p, p.t + 12 * HOUR, 1, 1000 + i * 10)
  end
  local pe = post(7, NOW - 5 * DAY, 1, 2000); fail(pe, pe.t + 24 * HOUR, "expired")
  local pc = post(7, NOW - 4 * DAY, 1, 2000); fail(pc, pc.t + 6 * HOUR, "cancelled")
  A.Data.Changed(); A.ItemStats.Invalidate()
  local h = PH.Hint(db, { itemID = 7 }, NOW, 1000)
  eq(h ~= nil, true, "hint exists")
  eq(h.sold, 4, "sold units")
  near(h.days, 4 * 0.5 + 1 + 0.25, "unit-days listed")
  near(h.rate, (4 + 4 * (4 / 6)) / (3.25 + 4), "rate shrunk to the all-item prior (4 sold in 6 unit-days)")
  near(h.chance, 1 - ((3.25 + 4) / (3.25 + 4 + 1)) ^ 4.5, "sell chance within 24 h")
  near(h.ratio, h.price / 1000, "ratio to market")
  eq(h.conf, "stale", "last sale 6 days ago is stale")
  local pr = post(7, NOW - 2 * HOUR, 1, 1100); sale(pr, NOW - HOUR, 1, 1100)
  A.Data.Changed(); A.ItemStats.Invalidate()
  h = PH.Hint(db, { itemID = 7 }, NOW, nil)
  eq(h.conf, "medium", "5 sales and recent is medium"); eq(h.ratio, nil, "no market no ratio"); eq(h.home, nil, "no home")
  reset()
  local p1 = post(8, NOW - 3 * HOUR, 1, 500); sale(p1, NOW - HOUR, 1, 500)
  h = PH.Hint(db, { itemID = 8 }, NOW, 500)
  eq(h.conf, "low", "one sale is low confidence"); near(h.ratio, 1, "ratio 1")
  reset()
  for i = 1, 10 do local p = post(9, NOW - i * HOUR, 1, 100); sale(p, p.t + HOUR / 2, 1, 100) end
  eq(PH.Hint(db, { itemID = 9 }, NOW, 100).conf, "high", "ten recent sales is high")

  -- ## Undercuts from the snapshot
  reset()
  post(1, NOW - 2 * HOUR, 1, 900, 3, "open", { auctionID = 11 })
  db.owned[char] = { t = NOW - 600, list = {
    { auctionID = 11, itemID = 1, qty = 1, buyout = 900, timeLeftSeconds = 2 * HOUR },
    { auctionID = 12, itemID = 2, qty = 5, buyout = 5000, timeLeftSeconds = 20 * HOUR },
    { auctionID = 13, itemID = 3, qty = 1, buyout = 700, timeLeftSeconds = 3 * HOUR },
    { auctionID = 14, itemID = 4, qty = 1, buyout = 100, timeLeftSeconds = 5 * HOUR, status = 1 },
    { auctionID = 15, itemID = 5, qty = 1, buyout = 800, timeLeftSeconds = 300 },
  } }
  local prices = { [1] = 800, [2] = 1000 }
  local rows = PH.Undercuts(db, char, NOW, function(id) return prices[id] end)
  eq(#rows, 3, "sold and gone auctions skipped")
  eq(rows[1].itemID, 1, "undercut first"); eq(rows[1].status, "undercut", "undercut status"); eq(rows[1].under, 100, "undercut by")
  eq(rows[1].lowest, 800, "lowest"); eq(rows[1].soon, true, "expires within 2h")
  near(rows[1].left, 2 * HOUR - 600, "time left aged by the snapshot")
  eq(rows[2].itemID, 2, "lowest second"); eq(rows[2].status, "lowest", "lowest status")
  eq(rows[2].unit, 1000, "unit from buyout / qty"); eq(rows[2].soon, false, "not soon")
  eq(rows[3].status, "unknown", "no market price is unknown")
  eq(#PH.Undercuts(db, "Other-R", NOW, function() return 1 end), 0, "another character has no snapshot and no postings")

  -- ## Without a snapshot: open postings
  db.owned = {}
  post(6, NOW - 1 * HOUR, 2, 300, 1, "open")
  post(6, NOW - 3 * HOUR, 2, 300, 1, "open")
  rows = PH.Undercuts(db, char, NOW, function() return 250 end)
  local only = {}
  for _, r in ipairs(rows) do if r.itemID == 6 then only[#only + 1] = r end end
  eq(#only, 1, "overdue posting left out"); eq(only[1].status, "undercut", "posting vs lowest")
  eq(only[1].under, 50, "posting undercut by"); near(only[1].left, HOUR, "posting time left from its duration")
end

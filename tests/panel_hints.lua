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
    A.Data.Changed() -- a recorder calls it after every record; the trade caches key on it
    return p
  end
  local function sale(p, t, qty, unit)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = p.itemID, qty = qty, gross = unit * qty, cut = 0,
      postingId = p.id, char = char, house = "R-A" }
    p.state = "done"
    A.Data.Changed()
  end
  local function fail(p, t, kind)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = p.itemID, qty = p.qty, kind = kind,
      depositLost = 0, postingId = p.id, char = char, house = "R-A" }
    p.state = "lost"
    A.Data.Changed()
  end
  local function reset() fresh(); db = A.DB.Get(); char = A.Util.Char(); A.ItemStats.Invalidate() end

  -- ## The post price hint (ItemStats.Hint, the tooltip's too): no sales, no hint
  local IS, SC = A.ItemStats, A.SellChance
  reset()
  eq(IS.Hint(db, { itemID = 5 }, NOW), nil, "no sales no hint")
  eq(#PH.Undercuts(db, char, NOW, function() return nil end), 0, "no auctions no rows")

  -- ## Its sell chance is SellChance's: 4 sales (each after 12 h), one expiry (24 h), one cancel after 6 h
  -- (exposure, no failure)
  reset()
  for i = 1, 4 do
    local p = post(7, NOW - (10 - i) * DAY, 1, 1000 + i * 10)
    sale(p, p.t + 12 * HOUR, 1, 1000 + i * 10)
  end
  local pe = post(7, NOW - 5 * DAY, 1, 2000); fail(pe, pe.t + 24 * HOUR, "expired")
  local pc = post(7, NOW - 4 * DAY, 1, 2000); fail(pc, pc.t + 6 * HOUR, "cancelled")
  A.Data.Changed(); A.ItemStats.Invalidate()
  local h = IS.Hint(db, { itemID = 7 }, NOW)
  local c = SC.Chance(7, { db = db, now = NOW })
  eq(h ~= nil, true, "hint exists")
  eq(h.sold, 4, "sold units"); near(h.listedHours, 4 * 12 + 24 + 6, "hours listed: sales, the expiry, the cancel")
  near(h.chance, c.chance, "the engine's chance"); eq(h.horizon, 24, "within 24 h")
  eq(h.confidence, "stale", "last sale 6 days ago is stale"); eq(h.badge, "stale", "and badged")
  near(h.above.rate, 2 / 3, "above the hint price: 2 sold, the expiry fails, the cancel is no failure")
  eq(h.above.units, 3, "the cancelled unit is not counted")
  local pr = post(7, NOW - 2 * HOUR, 1, 1100); sale(pr, NOW - HOUR, 1, 1100)
  A.Data.Changed(); A.ItemStats.Invalidate()
  h = IS.Hint(db, { itemID = 7 }, NOW)
  eq(h.confidence, "medium", "5 sales and recent is medium")
  reset()
  local p1 = post(8, NOW - 3 * HOUR, 1, 500); sale(p1, NOW - HOUR, 1, 500)
  h = IS.Hint(db, { itemID = 8 }, NOW)
  eq(h.confidence, "low", "one sale is low confidence"); eq(h.badge, "low confidence", "badged")
  reset()
  for i = 1, 10 do local p = post(9, NOW - i * 4 * HOUR, 1, 100); sale(p, p.t + 3 * HOUR, 1, 100) end
  eq(IS.Hint(db, { itemID = 9 }, NOW).confidence, "high", "ten recent sales over 30 h listed is high")

  -- ## Undercuts from the snapshot, each row judged by the undercut scan (verdictFn stands in for UndercutScan.Verdict)
  reset()
  post(1, NOW - 2 * HOUR, 1, 900, 3, "open", { auctionID = 11, link = "posted-link" })
  db.owned[char] = { t = NOW - 600, list = {
    { auctionID = 11, itemID = 1, ilvl = 20, suffix = 0, qty = 1, buyout = 900, timeLeftSeconds = 2 * HOUR },
    { auctionID = 12, itemID = 2, ilvl = 30, suffix = 7, link = "snap-link", qty = 5, buyout = 5000, timeLeftSeconds = 20 * HOUR, bid = true },
    { auctionID = 13, itemID = 3, ilvl = 10, suffix = 0, qty = 1, buyout = 700, timeLeftSeconds = 3 * HOUR },
    { auctionID = 14, itemID = 4, qty = 1, buyout = 100, timeLeftSeconds = 5 * HOUR, status = 1 },
    { auctionID = 15, itemID = 5, qty = 1, buyout = 800, timeLeftSeconds = 300 },
    { auctionID = 16, itemID = 6, qty = 1, buyout = 600, timeLeftSeconds = 4 * HOUR },
  } }
  local verdicts = { [1] = { status = "undercut", under = 100, ahead = 3, t = NOW - 60 }, [2] = { status = "lowest", t = NOW - 60 } }
  local rows = PH.Undercuts(db, char, NOW, function(r) return verdicts[r.itemID] end)
  eq(#rows, 4, "sold and gone auctions skipped")
  eq(rows[1].itemID, 1, "undercut first"); eq(rows[1].status, "undercut", "undercut status"); eq(rows[1].under, 100, "undercut by")
  eq(rows[1].ahead, 3, "units ahead"); eq(rows[1].checked, NOW - 60, "when it was checked"); eq(rows[1].soon, true, "expires within 2h")
  eq(rows[1].auctionID, 11, "auction id"); eq(rows[1].ilvl, 20, "item level"); eq(rows[1].link, "posted-link", "the posting's link first")
  near(rows[1].left, 2 * HOUR - 600, "time left aged by the snapshot")
  eq(rows[2].itemID, 2, "lowest second"); eq(rows[2].status, "lowest", "lowest status")
  eq(rows[2].unit, 1000, "unit from buyout / qty"); eq(rows[2].soon, false, "not soon")
  eq(rows[2].suffix, 7, "suffix"); eq(rows[2].bid, true, "bid"); eq(rows[2].link, "snap-link", "else the snapshot's link")
  eq(rows[3].status, "unchecked", "no verdict is not checked"); eq(rows[3].itemID, 3, "not checked by time left")
  eq(rows[4].itemID, 6, "the later one last")
  eq(#PH.Undercuts(db, "Other-R", NOW, function() return nil end), 0, "another character has no snapshot and no postings")

  -- ## Without a snapshot: open postings, never checked (no variant to search)
  db.owned = {}
  post(6, NOW - 1 * HOUR, 2, 300, 1, "open")
  post(6, NOW - 3 * HOUR, 2, 300, 1, "open")
  rows = PH.Undercuts(db, char, NOW, function() return { status = "undercut", under = 50, ahead = 1, t = NOW } end)
  local only = {}
  for _, r in ipairs(rows) do if r.itemID == 6 then only[#only + 1] = r end end
  eq(#only, 1, "overdue posting left out"); eq(only[1].status, "unchecked", "a posting row is not checked")
  near(only[1].left, HOUR, "posting time left from its duration")
end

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
  -- a matched row (AGB-659) sorts after the undercut ones and before the lowest, keeps its tied units, gets no cancel advice
  verdicts = { [1] = { status = "lowest", t = NOW }, [2] = { status = "matched", tied = 4, ahead = 0, cheapest = 1000, t = NOW },
    [3] = { status = "undercut", under = 50, ahead = 1, cheapest = 650, t = NOW } }
  rows = PH.Undercuts(db, char, NOW, function(r) return verdicts[r.itemID] end)
  eq(rows[1].itemID .. rows[2].itemID .. rows[3].itemID, "321", "undercut, then matched, then lowest")
  eq(rows[2].status, "matched", "matched status"); eq(rows[2].tied, 4, "matched: other sellers' units at its price")
  eq(rows[2].advice, nil, "matched: no cancel advice"); eq(rows[2].depositLost, nil, "matched: no deposit a cancel loses")

  -- ## Without a snapshot: open postings, never checked (no variant to search)
  db.owned = {}
  post(6, NOW - 1 * HOUR, 2, 300, 1, "open")
  post(6, NOW - 3 * HOUR, 2, 300, 1, "open")
  rows = PH.Undercuts(db, char, NOW, function() return { status = "undercut", under = 50, ahead = 1, t = NOW } end)
  local only = {}
  for _, r in ipairs(rows) do if r.itemID == 6 then only[#only + 1] = r end end
  eq(#only, 1, "overdue posting left out"); eq(only[1].status, "unchecked", "a posting row is not checked")
  near(only[1].left, HOUR, "posting time left from its duration")

  -- ## Cancel advice (AGB-564): a cancel loses the auction's deposit and the repost pays another; repost only when the
  -- expected gain over leaving it up beats both. The chance c of a unit first in the queue gives the market m = -ln(1 - c)
  -- units a day; left up, the auction waits behind the `ahead` cheaper units.
  local function inp(patch)
    local t = { unit = 10000, qty = 1, ahead = 5, cheapest = 9000, cut = 0.05, chance = 0.6, left = 24 * HOUR,
      depositLost = 100, newDeposit = 100 }
    for k, v in pairs(patch or {}) do t[k] = v end
    return t
  end
  local a = PH.Advise(inp())
  eq(a.action, "repost", "far behind five cheaper units at a good chance: cancel and repost")
  eq(a.newUnit, 8999, "reposted a copper under the cheapest")
  eq(a.cost, 200, "the deposit lost plus the new one")
  local m = -math.log(1 - 0.6)
  near(a.soldRepost, 1 - math.exp(-m), "one unit, first in the queue: the chance itself")
  near(a.repost, (1 - math.exp(-m)) * (8999 - math.floor(8999 * 0.05)), "its net of the cut")
  local behind = 1 - math.exp(-m) * (1 + m + m ^ 2 / 2 + m ^ 3 / 6 + m ^ 4 / 24 + m ^ 5 / 120) -- P(taken >= 6)
  near(a.soldStay, behind, "left up it sells only when the five units ahead have gone too")
  near(a.gain, a.repost - a.stay, "the gain is what the repost earns over leaving it up")
  -- a cheap auction barely behind: the gain does not cover two deposits
  a = PH.Advise(inp({ unit = 1000, ahead = 1, cheapest = 990, chance = 0.5, depositLost = 200, newDeposit = 200 }))
  eq(a.action, "leave", "a small gain under both deposits: leave it up")
  eq(a.gain > 0 and a.gain < a.cost, true, "it gains, but less than the deposits")
  -- the same auction with cheap deposits is worth it
  eq(PH.Advise(inp({ unit = 1000, ahead = 1, cheapest = 990, chance = 0.5, depositLost = 20, newDeposit = 20 })).action, "repost",
    "the same gain over small deposits: repost")
  -- exactly the cost is not worth it (the gain has to exceed it)
  local g = PH.Advise(inp({ depositLost = 0, newDeposit = 0 })).gain
  eq(PH.Advise(inp({ depositLost = g, newDeposit = 0 })).action, "leave", "a gain equal to the deposits: leave it up")
  -- less time left makes leaving it up worse; no time known reads a full 24 h
  eq(PH.Advise(inp({ left = HOUR })).soldStay < PH.Advise(inp({ left = 24 * HOUR })).soldStay, true, "an hour left: fewer sales left up")
  near(PH.Advise(inp({ left = 40 * HOUR })).soldStay, PH.Advise(inp({ left = false })).soldStay, "never more than 24 h counts")
  -- a stack: each unit waits for its place
  a = PH.Advise(inp({ qty = 20, ahead = 40, cheapest = 9990, chance = 0.5 }))
  near(a.soldRepost, 10, "a stack at the front: each unit sells with the chance")
  local m5 = -math.log(0.5)
  near(a.soldStay, 20 * (1 - math.exp(-m5) * (1 + m5 + m5 ^ 2 / 2)), "behind two stacks of its size it waits for three")
  eq(PH.Advise(inp({ qty = 20, ahead = 40, depositLost = 1000, newDeposit = 1000 })).action,
    PH.Advise(inp({ qty = 1, ahead = 2, depositLost = 50, newDeposit = 50 })).action, "a stack is judged as the single unit it is made of")
  -- unknown data: no advice
  eq(PH.Advise(inp({ chance = false })), nil, "no sell chance: no advice")
    eq(PH.Advise(inp({ depositLost = false })), nil, "no deposit to lose known: no advice")
  eq(PH.Advise(inp({ newDeposit = false })), nil, "no new deposit known: no advice")
  eq(PH.Advise(inp({ cheapest = false })), nil, "no cheapest seller: no advice")
  eq(PH.Advise(inp({ unit = false })), nil, "no price: no advice")
  eq(PH.Advise(inp({ cheapest = 1 })), nil, "nothing under a 1 copper price")
  eq(PH.Advise(inp({ chance = 0 })).action, "leave", "an item that never sells: nothing to gain")
  eq(PH.Advise(inp({ chance = 1 })).action, "repost", "a sure sale is capped, not infinite")

  -- the undercut rows carry the deposit of their posting and the advice
  reset()
  local posted = post(31, NOW - 2 * HOUR, 4, 2500, 3, "open", { auctionID = 41, deposit = 400 })
  db.owned[char] = { t = NOW, list = {
    { auctionID = 41, itemID = 31, ilvl = 0, suffix = 0, qty = 4, buyout = 10000, timeLeftSeconds = 20 * HOUR },
    { auctionID = 42, itemID = 32, ilvl = 0, suffix = 0, qty = 1, buyout = 5000, timeLeftSeconds = 20 * HOUR },
  } }
  local undercut = function() return { status = "undercut", under = 500, ahead = 3, cheapest = 2000, t = NOW } end
  rows = PH.Undercuts(db, char, NOW, undercut)
  eq(rows[1].auctionID, 41, "rows sorted"); eq(rows[1].depositLost, 400, "the posting's own deposit"); eq(rows[1].depositSource, "recorded", "recorded")
  eq(rows[1].cheapest, 2000, "the cheapest seller's price")
  eq(rows[2].depositLost, nil, "no posting, no vendor price: no deposit known")
  eq(rows[2].advice, nil, "so no advice")
  eq(rows[1].advice ~= nil and rows[1].advice.cost >= 400, true, "an item you posted gets advice: the deposit lost counts in its cost")
  eq(PH.Undercuts(db, char, NOW, function() return { status = "lowest", t = NOW } end)[1].depositLost, nil, "a row that is not undercut has none")
  -- a part sold: the share of the deposit on the units that are left
  db.owned[char].list[1].qty = 1
  db.owned[char].list[1].buyout = 2500
  rows = PH.Undercuts(db, char, NOW, undercut)
  eq(rows[1].depositLost, 100, "a quarter of the units left: a quarter of the deposit")
  -- no posting: the deposit is estimated from the vendor price (the formula, 24 h)
  local H = A.History
  local savedVendor = H.VendorPrice
  H.VendorPrice = function(id) return id == 32 and 1000 or nil end
  rows = PH.Undercuts(db, char, NOW, undercut)
  local row32
  for _, r in ipairs(rows) do if r.itemID == 32 then row32 = r end end
  eq(row32.depositSource, "estimated", "estimated without a posting")
  eq(row32.depositLost, A.Util.Round(A.Verdict.FormulaDeposit(1000, A.SellChance.HORIZON_DURATION, nil, 1)), "the formula's deposit at 24 h")
  eq(row32.advice, nil, "an item with no postings of yours and no scans (no data yet) gets no advice, whatever its deposit")
  H.VendorPrice = savedVendor
end

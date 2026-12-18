-- Tests for Source/Ledger/PriceCurve.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local PC, DAY, HOUR = A.PriceCurve, 86400, 3600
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

  -- ## Undercut regret: the Price vs market table's buckets, below market (< 90%) against the rest
  reset()
  local function side(n, unit, sold, qty)
    for i = 1, n do
      local p = post(20, NOW - 2 * DAY + i * 60 + unit, qty, unit, 1000)
      if i <= sold then sale(p, p.t + HOUR, qty) else fail(p, p.t + DAY, "expired") end
    end
  end
  local function regret()
    A.Data.Changed()
    return PC.Regret(A.StatsMore.VsMarket(db, "all", nil, NOW, nil, function() return 1000 end))
  end
  side(5, 800, 4, 2)  -- below market: 8 sold, 2 expired -> 80%
  side(5, 900, 3, 1)  -- 90% of market counts as at market: 3 sold, 2 expired -> 60%
  local pcan = post(20, NOW - DAY, 4, 800, 1000); fail(pcan, NOW - DAY + HOUR, "cancelled") -- cancels are no failures
  local R = regret()
  eq(R.under.posts, 5, "below-market sales and expiries"); eq(R.above.posts, 5, "at or above sales and expiries")
  near(R.under.sellThrough, 0.8, "under sell-through"); near(R.above.sellThrough, 0.6, "at or above sell-through")
  eq(R.gap, 4 * 2 * 200 * 0.95, "price below market on the under sales, after the AH cut"); eq(R.sales, 4, "under sales")
  near(R.share, 0.75, "share that would have sold at market")
  eq(R.givenUp, 1140, "gold given up (net of the cut)"); eq(R.likely, 3, "sales that would likely have sold anyway")
  eq(R.enough, true, "5 each side pass the gate")
  db.failures[#db.failures] = nil -- drop the cancel, then one at-market posting's expiry
  for i = #db.failures, 1, -1 do
    local p = A.Archive.PostingByID(db, db.failures[i].postingId)
    if p.unit == 900 then table.remove(db.failures, i); break end
  end
  R = regret()
  eq(R.above.posts, 4, "4 resolved at-market sales and expiries"); eq(R.enough, false, "below the sample gate")
  side(5, 1000, 5, 1) -- at market always sells: share capped at 1
  R = regret()
  eq(R.share, 1, "share capped at 1"); eq(R.givenUp, 1520, "everything given up"); eq(R.enough, true, "gate passes again")
end

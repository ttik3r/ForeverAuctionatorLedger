-- Tests for stale open postings (state "lost") and sale-notice retention (AHL-49).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DAY, HOUR = 86400, 3600
  local function post(id, ageSecs, duration, extra)
    local p = { id = id, t = NOW - ageSecs, state = "open", char = "Hero-Realm", house = "Realm-Alliance",
      itemName = "Linen Cloth", itemID = 2589, qty = 20, remaining = 20, unit = 100, deposit = 40, duration = duration }
    for k, v in pairs(extra or {}) do p[k] = v end
    AHLEDGER_DB.postings[id] = p
    return p
  end

  fresh()
  local db = A.DB.Get()
  local fresh1 = post(1, 5 * HOUR, 2)                       -- 8 h, still listed
  local overdue = post(2, 8 * HOUR + 10 * DAY, 2)           -- past duration, inside the 30 day grace
  local stale = post(3, 8 * HOUR + 30 * DAY + 60, 2)        -- past duration + 30 days
  local noDur = post(4, 90 * DAY, nil)                      -- unknown duration: left alone
  local sold = post(5, 90 * DAY, 3, { state = "sold" })
  local part = post(6, 24 * HOUR + 31 * DAY, 3, { remaining = 5 })

  eq(A.Match.MarkLost(NOW), 2, "two postings marked lost")
  eq(fresh1.state, "open", "fresh stays open"); eq(overdue.state, "open", "grace stays open")
  eq(stale.state, "lost", "stale lost"); eq(noDur.state, "open", "no duration untouched")
  eq(sold.state, "sold", "sold untouched"); eq(part.state, "lost", "partial lost")
  eq(A.Match.MarkLost(NOW), 0, "idempotent")
  eq(#db.failures, 2, "one expiry record each")
  local f
  for _, r in ipairs(db.failures) do if r.postingId == 3 then f = r end end
  eq(f.kind, "expired", "shows as expiry"); eq(f.lost, true, "flagged lost"); eq(f.depositLost, 40, "deposit lost")
  eq(f.qty, 20, "qty"); eq(f.t, stale.t + 8 * HOUR, "expiry time")
  for _, r in ipairs(db.failures) do if r.postingId == 6 then f = r end end
  eq(f.depositLost, 10, "partial deposit share (5 of 20)"); eq(f.qty, 5, "partial qty")

  -- Not on the AH, not overdue; the deposit counts as lost.
  local L = A.Query.OpenListings(db, NOW, nil, nil)
  eq(L.count, 2, "On the AH count (fresh + no duration)"); eq(L.overdue, 1, "overdue only the grace one")
  eq(L.qty, 40, "On the AH qty")
  local T = A.Query.Totals(db, "all", nil, NOW)
  eq(T.depositLostExpired, 50, "deposits lost in totals"); eq(T.expiredCount, 2, "expiry rows")
  eq(A.Query.ListedQty(db, NOW).byID[2589], 40, "ListedQty skips lost")

  -- Archive handles lost postings.
  A.Archive.Run(db, 1, NOW)
  eq(db.postings[3], nil, "lost posting archived"); eq(db.postings[1] ~= nil, true, "open stays live")
  eq(db.postings[4] ~= nil, true, "open without duration stays live")
  eq(A.Archive.PostingByID(db, 3).state, "lost", "archived lost reachable")

  -- A mail scan marks them too.
  fresh(); db = A.DB.Get()
  post(1, 8 * HOUR + 31 * DAY, 2)
  A.Mail.Scan()
  eq(AHLEDGER_DB.postings[1].state, "lost", "scan marks lost")

  -- Sale notices live 31 days.
  fresh(); db = A.DB.Get()
  table.insert(db.soldNotices, { itemName = "X", t = NOW - 30 * DAY, char = "Hero-Realm" })
  table.insert(db.soldNotices, { itemName = "Y", t = NOW - 32 * DAY, char = "Hero-Realm" })
  A.System.OnMessage(nil, string.format(ERR_AUCTION_SOLD_S, "Z"))
  eq(#db.soldNotices, 2, "31 day pruning (30 kept, 32 dropped, new added)")
  eq(db.soldNotices[1].itemName, "X", "30 day old notice kept")

  -- An auction-created event drops pending posts older than two minutes and gives the auction to the oldest fresh one.
  fresh(); db = A.DB.Get()
  post(1, 300, 3, { state = "pending" })
  post(2, 30, 3, { state = "pending" })
  post(3, 10, 3, { state = "pending" })
  A.Posting.OnCreated(900)
  eq(db.postings[1], nil, "OnCreated drops a stale pending post")
  eq(db.postings[2].state, "open", "OnCreated opens the oldest fresh pending post"); eq(db.postings[2].auctionID, 900, "...with the auction id")
  eq(db.postings[3].state, "pending", "...and leaves the next one pending")
end

-- Tests for Source/Ledger/DeskData.lua (Desk v2). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DD, Q, DAY = A.DeskData, A.Query, 86400
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  -- a fixed midday so "today" has hours behind it in any time zone
  local ts = Q.RangeStart("today", NOW)
  local now = ts + 12 * 3600

  fresh()
  local db = A.DB.Get()
  local function post(t, deposit, state)
    local id = A.DB.NextId()
    db.postings[id] = { id = id, t = t, itemName = "P", qty = 1, unit = 1, deposit = deposit, state = state or "sold", char = "Jandro", house = "R-A", duration = 3 }
  end
  local function sale(t, gross, cut, back, name)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemName = name or "P", qty = 1, gross = gross, cut = cut, depositBack = back, char = "Jandro", house = "R-A" }
  end
  local function fail(t, lost, name)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, kind = "expired", itemName = name or "P", qty = 1, depositLost = lost, char = "Jandro", house = "R-A" }
  end
  -- today: net 1000 + 10 - 50 - 10 (deposit) - 100 (bought) - 30 (deposit of an expired post) = 820
  post(ts + 1800, 10); sale(ts + 3600, 1000, 50, 10)
  db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = ts + 4000, itemName = "P", qty = 1, price = 100, char = "Jandro", house = "R-A" }
  post(ts + 1000, 30, "expired"); fail(ts + 7200, 30)
  -- yesterday, same hours: 500 + 5 - 25 - 5 = 475
  post(ts - DAY + 1800, 5); sale(ts - DAY + 3600, 500, 25, 5)
  -- 3 days ago: 2000 + 20 - 100 - 20 = 1900
  post(now - 3 * DAY, 20); sale(now - 3 * DAY + 60, 2000, 100, 20)
  -- 5 days ago: an expired post, deposit 40 lost
  post(now - 5 * DAY, 40, "expired"); fail(now - 5 * DAY + 60, 40)
  -- 10 days ago (the week before): 800 + 8 - 40 - 8 = 760
  post(now - 10 * DAY, 8); sale(now - 10 * DAY + 60, 800, 40, 8)
  A.Data.Changed()

  -- ## Tiles and change vs the previous period
  local T = DD.Tiles(db, "30d", nil, now)
  eq(T.today.net, 820, "today net"); eq(T.today.prev, 475, "today prev (same hours yesterday)")
  eq(T.today.diff, 345, "today diff"); near(T.today.pct, 345 / 475 * 100, "today pct")
  eq(T.week.net, 3155, "week net"); eq(T.week.prev, 760, "week prev"); eq(T.week.diff, 2395, "week diff")
  near(T.week.pct, 2395 / 760 * 100, "week pct")
  eq(T.range.net, 3915, "30d net"); eq(T.range.prev, 0, "30d prev is empty"); eq(T.range.pct, nil, "no pct against 0")
  eq(DD.Tiles(db, "all", nil, now).range.prev, nil, "all time has no previous period")
  eq(DD.Tiles(db, "today", nil, now).range.net, 820, "range today equals the today tile")
  eq(T.week.net, Q.Totals(db, "7d", nil, now).net, "week tile = Q.Totals 7d")
  -- with no other gold the range tile is the AH net
  for _, r in ipairs({ "today", "7d", "30d", "all" }) do
    eq(DD.Tiles(db, r, nil, now).range.net, Q.Totals(db, r, nil, now).net, "range tile net is Totals net, range " .. r)
  end

  -- session start bookkeeping: a fresh login starts a session, a reload keeps it
  local d2 = {}
  DD.StartSession(d2, 100, false)
  eq(d2.sessionStart, 100, "first login sets the session start")
  DD.StartSession(d2, 500, false)
  eq(d2.sessionStart, 500, "new login: new start")
  DD.StartSession(d2, 900, true)
  eq(d2.sessionStart, 500, "reload keeps the session")
  db.sessionStart = 111
  A.Gold.OnLogin(nil, nil, false)
  eq(db.sessionStart, NOW, "Gold.OnLogin starts the session")
  db.sessionStart = 111
  A.Gold.OnLogin(nil, nil, true)
  eq(db.sessionStart, 111, "Gold.OnLogin on reload keeps it")
  db.gold = {} -- Gold.OnLogin took a snapshot; the sources tests below set their own

  -- ## Other gold counts in the tiles (vendor, quest, repair); transfers only with the setting on
  local function other(t, kind, amount, source)
    db.other[#db.other + 1] = { id = A.DB.NextId(), t = t, char = "Jandro", kind = kind, amount = amount, source = source or kind }
  end
  other(ts + 5000, "vendor", 1200, "Vendor")
  other(ts + 6000, "transfer", 5000, "From Alt")
  other(now - 3 * DAY, "repair", -300, "Repair")
  other(ts - DAY + 3000, "quest", 700, "A quest") -- yesterday, inside the hours today has run
  A.Data.Changed()
  T = DD.Tiles(db, "30d", nil, now)
  eq(T.today.net, 820 + 1200, "today counts the vendor sale, not the transfer")
  eq(T.today.prev, 475 + 700, "yesterday's same hours count the quest")
  eq(T.week.net, 3155 + 1200 + 700 - 300, "week: AH plus other gold")
  eq(T.range.net, 3915 + 1600, "30d: AH plus other gold")
  eq(DD.Net(db, "7d", nil, now), T.week.net, "Net is the week tile")
  eq(DD.Net(db, "7d", nil, now, { search = "nothing matches" }), 1600, "a filter narrows the AH only")
  db.settings.includeTransfers = true
  eq(DD.Tiles(db, "today", nil, now).today.net, 820 + 1200 + 5000, "transfers count with includeTransfers")
  eq(#DD.OtherCounted(db, nil, now), 4, "the curve gets the transfer with the setting on")
  db.settings.includeTransfers = nil
  eq(#DD.OtherCounted(db, nil, now), 3, "the curve leaves the transfer out")

  -- ## Where gold came from
  local SR = DD.Sources(db, "7d", nil, now)
  local keys = {}
  for i, r in ipairs(SR.rows) do keys[i] = r.key end
  eq(table.concat(keys, ","), "ah,vendor,quest,repair,transfer", "AH first, then by gold moved, the transfer last")
  eq(SR.rows[1].net, 3155, "AH row net"); eq(SR.rows[4].out, 300, "repair row out")
  eq(SR.rows[5].excluded, true, "transfer row is excluded"); eq(SR.rows[2].excluded, nil, "vendor row counts")
  eq(SR.total.net, T.week.net, "total is the week tile")
  eq(SR.held, nil, "no gold snapshots: no gold on hand")
  db.settings.includeTransfers = true
  SR = DD.Sources(db, "7d", nil, now)
  eq(SR.rows[2].key, "transfer", "with the setting on the transfer sorts by size")
  eq(SR.rows[2].excluded, nil, "and counts"); eq(SR.total.net, T.week.net + 5000, "total with the transfer")
  db.settings.includeTransfers = nil
  eq(#DD.Sources(db, "today", nil, now + 30 * DAY).rows, 1, "a range with nothing: the AH row alone")
  -- gold on hand from the wallet snapshots: the day before the range's first UTC day, and now
  local W = A.Wallet
  local day = W.DayOf(Q.RangeStart("7d", now))
  W.Record(db, "Jandro", 10000, (day - 1) * DAY + 10)
  W.Record(db, "Jandro", 10000 + 3155 + 6600 + 250, now)
  SR = DD.Sources(db, "7d", nil, now)
  eq(SR.since, day * DAY, "since the start of the range's first UTC day")
  eq(SR.held, 3155 + 6600 + 250, "gold on hand change")
  eq(SR.unexplained, 250, "unexplained: held minus the AH and every other record, transfers included")
  eq(DD.Sources(db, "all", nil, now).held, nil, "all time: no gold on hand line")
  eq(DD.Sources(db, "7d", nil, now, { search = "P" }).held, nil, "a filter hides the gold on hand line")
  eq(DD.Sources(db, "30d", nil, now).held, nil, "no snapshot before the range: no gold on hand line")
  db.gold = {}

  -- ## Recent activity: AH and other gold, newest first
  local R = DD.Recent(db, nil, now, nil, 4)
  eq(#R, 4, "recent: n events")
  eq(R[1].t, ts + 7200, "newest: the expired post"); eq(R[1].other, nil, "an AH event")
  eq(R[2].kind, "transfer", "then the transfer"); eq(R[2].other, true, "an other event")
  eq(R[3].kind, "vendor", "then the vendor sale"); eq(R[3].source, "Vendor", "other events keep their source")
  eq(R[4].t, ts + 4000, "then the purchase")
  eq(#DD.Recent(db, nil, now, { search = "nothing matches" }, 10), 4, "a filter leaves the other gold")

  -- ## Profit curve: day nets split into AH and other
  local M = A.Market
  local pts = M.NetSeries(Q.Scoped(db, nil, now), M.StartT("7d", now), now, M.Day0(), DD.OtherCounted(db, nil, now))
  local cum, ahSum, otherSum = 0, 0, 0
  for _, p in ipairs(pts) do
    eq(p.ah + p.other, p.net, "day net = AH + other")
    ahSum, otherSum, cum = ahSum + p.ah, otherSum + p.other, p.cum
  end
  eq(otherSum, 1600, "other gold in the curve"); eq(cum, ahSum + otherSum, "the curve ends at the sum")
  local spec = A.Chart and A.Chart.GoldSpec and A.Chart.GoldSpec(Q.Scoped(db, nil, now), M.StartT("7d", now), now, DD.OtherCounted(db, nil, now))
  if spec then eq(spec.bars and spec.bars.mode, "split", "the curve's bars split AH and other gold") end

  -- ## Chart verdict
  eq(DD.Verdict(5), "green", "up is green"); eq(DD.Verdict(0), "green", "flat is green"); eq(DD.Verdict(-1), "red", "down is red")
  eq(DD.Verdict(nil), "green", "no data is green")
end

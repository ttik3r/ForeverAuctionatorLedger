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
    db.postings[id] = { id = id, t = t, itemName = "P", qty = 1, unit = 1, deposit = deposit, state = state or "sold", char = "Hero", house = "R-A", duration = 3 }
  end
  local function sale(t, gross, cut, back, name)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemName = name or "P", qty = 1, gross = gross, cut = cut, depositBack = back, char = "Hero", house = "R-A" }
  end
  local function fail(t, lost, name)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, kind = "expired", itemName = name or "P", qty = 1, depositLost = lost, char = "Hero", house = "R-A" }
  end
  -- today: net 1000 + 10 - 50 - 10 (deposit) - 100 (bought) - 30 (deposit of an expired post) = 820
  post(ts + 1800, 10); sale(ts + 3600, 1000, 50, 10)
  db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = ts + 4000, itemName = "P", qty = 1, price = 100, char = "Hero", house = "R-A" }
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
  eq(T.today.diff, 345, "today diff"); eq(T.today.pct, nil, "no pct against a previous period under 1 gold")
  eq(T.week.net, 3155, "week net"); eq(T.week.prev, 760, "week prev"); eq(T.week.diff, 2395, "week diff")
  eq(T.week.pct, nil, "no pct against a previous week under 1 gold")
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
  A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("PLAYER_ENTERING_WORLD", true, false)
  eq(db.sessionStart, NOW, "a fresh login starts the session")
  db.sessionStart = 111
  A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("PLAYER_ENTERING_WORLD", false, true)
  eq(db.sessionStart, 111, "a /reload keeps it")
  db.gold = {} -- entering the world took a snapshot; the sources tests below set their own

  -- ## Other gold counts in the tiles (vendor, quest, repair); transfers only with the setting on
  local function other(t, kind, amount, source)
    db.other[#db.other + 1] = { id = A.DB.NextId(), t = t, char = "Hero", kind = kind, amount = amount, source = source or kind }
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
  W.Record(db, "Hero", 10000, (day - 1) * DAY + 10)
  W.Record(db, "Hero", 10000 + 3155 + 6600 + 250, now)
  SR = DD.Sources(db, "7d", nil, now)
  eq(SR.since, day * DAY, "since the start of the range's first UTC day")
  eq(SR.held, 3155 + 6600 + 250, "gold on hand change")
  eq(SR.unexplained, 250, "unexplained: held minus the AH and every other record, transfers included")
  eq(DD.Sources(db, "all", nil, now).held, nil, "all time: no gold on hand line")
  eq(DD.Sources(db, "7d", nil, now, { search = "P" }).held, nil, "a filter hides the gold on hand line")
  eq(DD.Sources(db, "30d", nil, now).held, nil, "no snapshot before the range: no gold on hand line")
  db.gold = {}

  -- ## The realm scopes everything (UI.Extra always sets it); only filters within it hide the gold on hand
  local HERE = { realm = "R" }
  db.other[#db.other + 1] = { id = A.DB.NextId(), t = ts + 5500, char = "Hc-Char", house = "Hardcore-Horde", kind = "quest",
    amount = 900, source = "Elsewhere" }
  A.Data.Changed()
  eq(DD.Net(db, "today", nil, now, HERE), 820 + 1200, "another realm's quest is not counted")
  eq(DD.Net(db, "today", nil, now), 820 + 1200 + 900, "without a realm it is")
  eq(#DD.OtherCounted(db, nil, now, HERE), 3, "the curve leaves the other realm out")
  for _, r in ipairs(DD.Sources(db, "7d", nil, now, HERE).rows) do
    if r.key == "quest" then eq(r.inn, 700, "Sources: the quest row holds the realm's quests only") end
  end
  for _, e in ipairs(DD.Recent(db, nil, now, HERE, 10)) do eq(e.source ~= "Elsewhere", true, "Recent leaves the other realm out") end
  eq(#A.Other.Rows(db, "all", nil, now, nil, nil, HERE), 4, "Other.Rows: the realm applies")
  W.Record(db, "Hero", 10000, (day - 1) * DAY + 10)
  W.Record(db, "Hero", 10000 + 3155 + 6600 + 250, now)
  W.Record(db, "Hc-Char", 50, (day - 1) * DAY + 10)
  W.Record(db, "Hc-Char", 50 + 900 + 77, now)
  SR = DD.Sources(db, "7d", nil, now, HERE)
  eq(SR.held, 3155 + 6600 + 250, "realm set: the gold on hand of the realm's characters")
  eq(SR.unexplained, 250, "realm set: wallet and records reconciled over the realm")
  eq(DD.Sources(db, "7d", nil, now, { realm = "R", ah = "blackwater" }).held, nil, "an AH filter hides the gold on hand")
  SR = DD.Sources(db, "7d", nil, now)
  eq(SR.held, 3155 + 6600 + 250 + 900 + 77, "no realm: every character")
  eq(SR.unexplained, 250 + 77, "no realm: every record")
  db.gold = {}
  db.other[#db.other] = nil
  A.Data.Changed()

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

  -- ## Recent: an AH event and other gold at the same time sort by id, as Query.Sort does
  local tie = now - 60
  sale(tie, 10, 1, 0, "Tie")
  other(tie, "vendor", 5, "Tie vendor")
  A.Data.Changed()
  R = DD.Recent(db, nil, now, nil, 2)
  eq(R[1].source, "Tie vendor", "same time: the newer id first"); eq(R[2].itemName, "Tie", "then the older id")

  -- ## Other.Rows with a limit: folded repairs do not cut rows short
  fresh()
  db = A.DB.Get()
  db.other[1] = { id = A.DB.NextId(), t = now - 1000, char = "Hero", kind = "quest", amount = 50, source = "Old quest" }
  for i = 1, 45 do
    db.other[#db.other + 1] = { id = A.DB.NextId(), t = now - 500 + i, char = "Hero", kind = "repair", amount = -2, source = "Repair" }
  end
  A.Data.Changed()
  local rows = A.Other.Rows(db, "all", nil, now, nil, 40)
  eq(#rows, 2, "45 repairs fold into one row, the older quest still shows")
  eq(rows[1].n, 45, "every repair folded"); eq(rows[1].out, 90, "every repair cost counted")
  eq(rows[2].source, "Old quest", "then the quest")
  eq(#A.Other.Rows(db, "all", nil, now, nil, 1), 1, "the limit holds")

  -- ## Archived and live other records: one list in time order
  db.archive = { ["2020-01"] = { sales = {}, purchases = {}, failures = {}, postings = {},
    other = { { id = A.DB.NextId(), t = now - 2000, char = "Hero", kind = "loot", amount = 3 } } } }
  A.Data.Changed()
  local list = A.Archive.OtherList(db)
  eq(list[1].kind, "loot", "the archived record first: it is older")
  eq(#list, 47, "every record listed")
  db.other[#db.other + 1] = { id = A.DB.NextId(), t = now - 10, char = "Hero", kind = "quest", amount = 1 }
  eq(#A.Archive.OtherList(db), 48, "a new record is in the list")

  -- ## Characters with other gold only can be picked and ignored
  db.other[#db.other + 1] = { id = A.DB.NextId(), t = now - 5, char = "Quester-R", house = "R-A", kind = "quest", amount = 7 }
  A.Data.Changed()
  local chars = table.concat(Q.Chars(db), ",")
  eq(chars:find("Quester-R", 1, true) ~= nil, true, "an alt that only quests is listed")
  eq(table.concat(Q.Chars(db, "Hardcore"), ","):find("Quester-R", 1, true), nil, "but not on another realm")

  -- ## The AH row's record count includes cancellations with a fee
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = now - 100, kind = "cancelled", itemName = "C", qty = 1, depositLost = 4,
    fee = 6, char = "Hero", house = "R-A" }
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = now - 90, kind = "cancelled", itemName = "C", qty = 1, depositLost = 4,
    char = "Hero", house = "R-A" }
  A.Data.Changed()
  local ahRow = A.StatsMore.GoldFlow(db, "today", nil, now).rows[1]
  eq(ahRow.out, 6, "the cancel fee is AH money out"); eq(ahRow.count, 1, "the cancellation with a fee is a record of it")

  -- ## The % against the previous period only shows when it means something: same sign, previous at least 1 gold
  local function today(prevNet, net)
    fresh(); db = A.DB.Get()
    local function book(t, n)
      if n >= 0 then sale(t, n, 0, 0) else db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t, itemName = "P", qty = 1, price = -n, char = "Hero", house = "R-A" } end
    end
    book(ts + 3600, net); book(ts - DAY + 3600, prevNet)
    A.Data.Changed()
    return DD.Tiles(db, "30d", nil, now).today
  end
  local G = 10000
  local both = today(2 * G, 5 * G)
  eq(both.diff, 3 * G, "gold-scale diff"); near(both.pct, 150, "both up, previous 2 gold: pct")
  near(today(-2 * G, -3 * G).pct, -50, "both negative: pct against the size of the previous loss")
  eq(today(-3 * G, 5 * G).pct, nil, "previous a loss, now a gain: no pct")
  eq(today(3 * G, -5 * G).pct, nil, "previous a gain, now a loss: no pct")
  eq(today(G - 1, 5 * G).pct, nil, "previous under 1 gold: no pct")
  eq(today(G, 5 * G).pct ~= nil, true, "previous exactly 1 gold: pct")
  eq(today(-6 * G, -5 * G).diff, G, "the signed difference is still there")

  -- ## Profit curve of a day or less: one bar per hour, the fill runs to 0
  fresh(); db = A.DB.Get()
  local M2 = A.Market
  sale(ts + 3600 + 60, 5000, 0, 0); sale(ts + 3 * 3600 + 60, 3000, 0, 0)
  A.Data.Changed()
  eq(M2.CurveStep(ts, now), 3600, "today: hours"); eq(M2.CurveStep(now - DAY, now), 3600, "24 hours: hours")
  eq(M2.CurveStep(now - 7 * DAY, now), DAY, "7 days: days"); eq(M2.CurveStep(nil, now), DAY, "all time: days")
  local hs = M2.NetSeries(Q.Scoped(db, nil, now), ts, now, M2.Day0(), nil, 3600)
  eq(#hs >= 3, true, "an hourly series has a point per hour")
  eq(hs[#hs].cum, 8000, "the hours add up"); eq(hs[1].net, 5000, "the first hour with a record")
  eq(hs[2].t - hs[1].t, 3600, "points an hour apart"); eq(hs[3].net, 3000, "the next record two hours later")
  local hspec = A.Chart.GoldSpec(Q.Scoped(db, nil, now), ts, now)
  eq(#hspec.points, #hs, "GoldSpec of today is hourly"); eq(hspec.price.base, 0, "the fill runs to 0")
  eq(#A.Chart.GoldSpec(Q.Scoped(db, nil, now), now - 7 * DAY, now).points, 1, "7 days stay daily")
end

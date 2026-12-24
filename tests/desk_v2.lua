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
  eq(#A.Other.Rows(db, "all", nil, now, nil, HERE), 4, "Other.Rows: the realm applies")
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

  -- ## Other.Recent: folded repairs do not cut rows short
  fresh()
  db = A.DB.Get()
  db.other[1] = { id = A.DB.NextId(), t = now - 1000, char = "Hero", kind = "quest", amount = 50, source = "Old quest" }
  for i = 1, 45 do
    db.other[#db.other + 1] = { id = A.DB.NextId(), t = now - 500 + i, char = "Hero", kind = "repair", amount = -2, source = "Repair" }
  end
  A.Data.Changed()
  local rows = A.Other.Recent(db, nil, now, 40)
  eq(#rows, 2, "45 repairs fold into one row, the older quest still shows")
  eq(rows[1].n, 45, "every repair folded"); eq(rows[1].out, 90, "every repair cost counted")
  eq(rows[2].source, "Old quest", "then the quest")
  eq(#A.Other.Recent(db, nil, now, 1), 1, "the limit holds")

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

  -- ## Home page layouts (AGB-402): Simple in Ledger mode, Detailed in Goblinomics, one pick per mode or one for both
  local st = {}
  eq(DD.Layout(st, false), "simple", "Ledger mode defaults to Simple"); eq(DD.Layout(st, true), "detailed", "Goblinomics defaults to Detailed")
  DD.SetLayout(st, false, "detailed")
  eq(DD.Layout(st, false), "detailed", "the Ledger pick"); eq(DD.Layout(st, true), "detailed", "Goblinomics keeps its own")
  DD.SetLayout(st, true, "simple")
  eq(DD.Layout(st, false), "detailed", "Goblinomics' pick leaves Ledger mode alone")
  DD.SetSame(st, true, true)
  eq(DD.Layout(st, false), "simple", "Same takes the current mode's pick")
  DD.SetLayout(st, false, "detailed")
  eq(DD.Layout(st, true), "detailed", "with Same one pick sets both")
  DD.SetSame(st, false)
  eq(st.homeSame, nil, "Same off clears the flag")

  -- ## Profit chart buckets: AH and everything else stacked per bucket, best and worst, 0 on the axis
  fresh(); db = A.DB.Get()
  sale(ts + 3600 + 60, 5000, 0, 0)
  other(ts + 3600 + 120, "quest", 700, "A quest")
  other(ts + 3 * 3600 + 60, "repair", -2000, "Repair")
  sale(ts + 5 * 3600 + 60, 9000, 0, 0)
  A.Data.Changed()
  local P = DD.ProfitBuckets(db, "today", nil, now)
  eq(P.step, 3600, "today buckets by the hour")
  for _, b in ipairs(P.buckets) do
    local sum = 0
    for _, v in pairs(b.parts) do sum = sum + v end
    eq(sum, b.net, "the stacked parts add up to the bucket's net")
  end
  local hour1 = P.buckets[1]
  eq(hour1.parts.ah, 5000, "the AH part"); eq(hour1.parts.rest, 700, "everything else")
  eq(P.buckets[P.best].net, 9000, "best is the biggest gain"); eq(P.buckets[P.worst].net, -2000, "worst is the biggest loss")
  eq(P.keys[1], "ah", "the AH stacks first")
  local zero = false
  for _, t in ipairs(P.ticks) do if t == 0 then zero = true end end
  eq(zero, true, "0 is a tick"); eq(P.lo <= -2000 and P.hi >= 12700, true, "the scale holds the bars and the running total")
  local PS = DD.ProfitBuckets(db, "today", nil, now, nil, true)
  eq(PS.buckets[1].parts.quest, 700, "by source: the quest gold is its own part")
  eq(PS.buckets[3].parts.repair, -2000, "by source: repairs")
  eq(PS.buckets[1].parts.rest, nil, "by source: no everything-else part")
  fresh()
  local PE = DD.ProfitBuckets(A.DB.Get(), "today", nil, now)
  eq(PE.best == nil and PE.worst == nil, true, "an empty range has no best or worst bucket")

  -- ## Folding sources under 1 gold only when the rows do not fit
  local function rowsOf(nets)
    local out = {}
    for i, n in ipairs(nets) do out[i] = { key = "s" .. i, label = "s" .. i, inn = n > 0 and n or 0, out = n < 0 and -n or 0, net = n, count = 1 } end
    return out
  end
  local five = rowsOf({ 50000, -30000, 800, -500, 100 })
  eq(DD.FoldSources(five, 5), five, "rows that fit come back as they are")
  local f3 = DD.FoldSources(five, 3)
  eq(#f3, 3, "folded down to the room"); eq(f3[3].fold, true, "the last row is the fold")
  eq(f3[3].count, 3, "it holds the three rows under 1 gold"); eq(f3[3].net, 400, "and their net")
  local big = rowsOf({ 50000, -30000, 20000, 10000 })
  eq(#DD.FoldSources(big, 2), 4, "rows of 1 gold or more never fold")
  eq(#DD.FoldSources(rowsOf({ 50000, -30000, 800 }), 2), 3, "one row folded into one saves nothing")

  -- Starting a session at noon does not make this morning's recorded gold unexplained.
  fresh(); db = A.DB.Get()
  local midnight = math.floor(now / DAY) * DAY
  local midday = midnight + DAY / 2
  DD.StartSession(db, midday - 60, false)
  sale(midnight + 3600, 10000, 0, 0)
  sale(midday - 30, 2000, 0, 0)
  W.Record(db, "Hero", 20000, midnight - 60)
  W.Record(db, "Hero", 32000, midday)
  A.Data.Changed()
  local R = DD.FlowRows(db, "session", nil, midday, HERE).sources
  eq(R.total.net, 2000, "sources show only the session's records")
  eq(R.since, midnight, "the wallet comparison begins at its snapshot cutoff")
  eq(R.held, 12000, "the wallet gain includes this morning")
  eq(R.unexplained, 0, "none of the recorded gold is unexplained")

  -- ## Gold on hand against the records, character by character (AGB-class 3, 4, 11)
  -- Each character is compared with its wallet over the same span: from the day after its first snapshot when it was
  -- first seen inside the window, and a sale counts when its money was taken from the mail, not when it was booked.
  do
    local WD = A.Wallet
    fresh(); db = A.DB.Get()
    local d0 = WD.DayOf(Q.RangeStart("7d", now))
    local since = d0 * DAY
    local function rec(char, t, amount, kind)
      db.other[#db.other + 1] = { id = A.DB.NextId(), t = t, char = char, kind = kind or "quest", amount = amount, source = "Q" }
    end
    local function sold(char, t, gross, extra)
      local r = { id = A.DB.NextId(), t = t, itemName = "P", qty = 1, gross = gross, cut = 0, depositBack = 0, char = char, house = "R-A" }
      for k, v in pairs(extra or {}) do r[k] = v end
      db.sales[#db.sales + 1] = r
      return r
    end
    -- Hero: an old character, 5000 gold-copper from quests, fully explained
    WD.Record(db, "Hero", 10000, since - 50)
    WD.Record(db, "Hero", 15000, now)
    rec("Hero", since + 3 * 3600, 5000)
    A.Data.Changed()
    local R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.held, 5000, "one old character: its wallet change"); eq(R.unexplained, 0, "one old character: all explained")
    eq(R.inMail, nil, "nothing waits in the mail")

    -- a character first seen today: its first snapshot, plus the records of its first day, add nothing
    WD.Record(db, "Newbie", 46000, now)
    rec("Newbie", now - 3600, 47000)
    sold("Newbie", now - 1800, 900)
    A.Data.Changed()
    R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.held, 5000, "a character first seen today adds no gold on hand")
    eq(R.unexplained, 0, "a character first seen today adds nothing to not explained")

    -- first seen in the middle of the range: counted from the day after its first snapshot, on both sides
    local mid = since + 3 * DAY
    WD.Record(db, "Midway", 20000, mid + 600)
    WD.Record(db, "Midway", 20500, now)
    rec("Midway", mid + 300, 8000)      -- its first day: the snapshot already holds it
    rec("Midway", mid + DAY + 60, 500)  -- after: counted
    A.Data.Changed()
    R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.held, 5000 + 500, "a character first seen mid-range: its change from its first snapshot")
    eq(R.unexplained, 0, "a character first seen mid-range: records from the day after its first snapshot")
    eq(R.since, since, "the footer's window is still the range's first UTC day")
    -- the character alone
    eq(DD.Sources(db, "7d", "Newbie", now, HERE).held, nil, "a character with no snapshot before the window alone: no line")

    -- a record of a character with no snapshot at all has no wallet to compare with
    rec("Ghost", since + 3600, 900)
    A.Data.Changed()
    R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.unexplained, 0, "records of a character without any snapshot are left out of the comparison")

    -- a record of an old character still counts, and a real gap still shows
    rec("Hero", since + 5 * 3600, -300)
    A.Data.Changed()
    eq(DD.Sources(db, "7d", nil, now, HERE).unexplained, 300, "an unrecorded gain of an old character stays not explained")
    db.other[#db.other] = nil
    A.Data.Changed()

    -- sale money counts when it was taken
    local late = sold("Hero", since - 3600, 4000, { takenT = since + 7200 }) -- booked the evening before, taken in the window
    WD.Record(db, "Hero", 19000, now)
    A.Data.Changed()
    R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.held, 9000 + 500, "a taken sale: wallet change")
    eq(R.unexplained, 0, "a sale booked before the window and taken in it is explained by the wallet")
    -- the same sale without a take time (an old record) is booked at its sale time: today's behaviour
    late.takenT = nil
    A.Data.Changed()
    eq(DD.Sources(db, "7d", nil, now, HERE).unexplained, 4000, "a sale with no take time counts at its sale time")
    -- a sale moved back to its posting (mailT set) with no take time: its money came with the mail, so it counts then
    late.t, late.mailT = since - 3600, since + 3600
    A.Data.Changed()
    eq(DD.Sources(db, "7d", nil, now, HERE).unexplained, 0, "an old sale with no take time counts at its mail time, the money day")
    late.mailT = nil
    db.sales[#db.sales] = nil
    WD.Record(db, "Hero", 15000, now)
    -- a sale in the window whose money is still in the mail is not unexplained
    sold("Hero", now - 7200, 2500, { inMail = now - 7200 })
    A.Data.Changed()
    R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.unexplained, 0, "sale money still in the mail is not counted against the wallet")
    eq(R.inMail, 2500, "and is reported as in the mail")
    db.sales[#db.sales].inMail, db.sales[#db.sales].takenT = nil, now - 60
    A.Data.Changed()
    R = DD.Sources(db, "7d", nil, now, HERE)
    eq(R.inMail, nil, "taken: nothing in the mail"); eq(R.unexplained, -2500, "taken, but the wallet never got it: the gap shows")

    -- today: the window starts at the UTC day the local day starts in, and says so
    local todayDay = WD.DayOf(Q.RangeStart("today", now))
    eq(DD.Sources(db, "today", nil, now, HERE).since, todayDay * DAY, "today's window starts at that UTC day")
  end

  -- ## Wealth: Δ = the character's recorded net + its held stock change
  fresh(); db = A.DB.Get()
  sale(ts + 3600, 4000, 0, 0)
  db.gold["Hero"] = { [math.floor(now / DAY)] = 90000 }
  A.Data.Changed()
  local win = { [7] = { now = 30000, before = 25000 } }
  local storage = { win = win, chars = { Hero = { win = win } } }
  local Wd = DD.Wealth(db, "today", nil, now, nil, storage, 7)
  eq(#Wd.rows, 1, "a row per character with a balance")
  eq(Wd.rows[1].recorded, 4000, "recorded net"); eq(Wd.rows[1].held, 5000, "held stock change")
  eq(Wd.rows[1].delta, 9000, "Δ = recorded + held"); eq(Wd.total.delta, 9000, "the total row sums the Δ")
  eq(Wd.rows[1].spark[1], 0, "the trend starts at 0"); eq(Wd.rows[1].spark[#Wd.rows[1].spark], 4000, "and ends at the net")
  eq(DD.Wealth(db, "today", nil, now, nil, nil, 7).rows[1].delta, 4000, "no held stock: Δ is the recorded net")
  eq(DD.HeldDays("today", now), 1, "a day: 24h"); eq(DD.HeldDays("30d", now), 7, "longer: 7 days")

  sale(now - 900 * DAY, 15000, 0, 0)
  db.sales[#db.sales + 1] = { t = now - 100, gross = 800, char = "Imported", house = "R-A" }
  db.sales[#db.sales + 1] = { t = now - 100, gross = 50000, char = "Hardcore", house = "Hardcore-A" }
  W.Record(db, "Hardcore", 1000000, now)
  A.Data.Changed()
  local all = DD.Wealth(db, "all", nil, now, HERE, storage, 7)
  eq(#all.rows, 1, "a wallet on another ruleset does not enter Wealth")
  eq(all.total.value, 90000, "total net worth is scoped to this ruleset")
  eq(all.total.recorded, 19800, "the aggregate includes imported sales without a wallet")
  eq(all.rows[1].spark[1], 15000, "the all-time trend starts with the net predating the chart")
  eq(all.total.spark[#all.total.spark], 19800, "the aggregate trend ends at Recorded")

  local imported = { homeLedger = "simple", homeGob = "detailed", homeSame = true }
  A.DB.MigrateSettings(imported)
  eq(imported.homeSame, nil, "merging dissimilar picks cannot leave the shared flag active")
  eq(DD.Layout(imported, false), "simple", "import preserves the explicit Ledger pick")
  eq(DD.Layout(imported, true), "detailed", "import preserves the Goblinomics pick")

  -- ## Held stock block: change, top losers and gainers, the rest as other items
  local HB = DD.HeldBlock({ win = { [7] = { now = 1000, before = 800, missing = 2 } }, items = {
    [1] = { win = { [7] = { now = 100, before = 300 } } }, [2] = { win = { [7] = { now = 500, before = 100 } } },
    [3] = { win = { [7] = { now = 50, before = 40 } } }, [4] = { win = { [7] = { now = 10, before = 10 } } } } }, 7, 1)
  eq(HB.change, 200, "change"); near(HB.pct, 25, "pct"); eq(HB.missing, 2, "items with no price then")
  eq(HB.losers[1].itemID, 1, "top loser"); eq(HB.gainers[1].itemID, 2, "top gainer")
  eq(HB.other, 200 - (-200) - 400, "the rest is other items")

  fresh(); db = A.DB.Get()
  db.loot = {
    { id = 1, t = ts + 3600, char = "Hero", source = "mob", sourceName = "Wolf", guid = "wolf", itemID = 1 },
    { id = 2, t = ts + 3600, char = "Hero", source = "mob", sourceName = "Bear", guid = "bear", itemID = 2 },
    { id = 3, t = ts + 3600, char = "Alt", source = "mob", sourceName = "Bear", guid = "alt-bear", itemID = 2 },
  }
  A.Data.Changed()
  local farm = DD.FarmingToday(db, nil, now, nil, function() return 100 end)
  eq(farm.secs, 2 * A.Farming.PAD, "that pull counts once per character, not once per mob")
  near(farm.gph, 300 * 3600 / farm.secs, "the rate counts every drop")
end

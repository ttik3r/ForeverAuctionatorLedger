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

  -- ## Since last login
  eq(DD.SinceLogin(db, nil, now), nil, "no earlier session: nothing to show")
  db.lastSessionStart = now - 2 * DAY
  local SL = DD.SinceLogin(db, nil, now)
  eq(SL.net, 1295, "since login net"); eq(SL.soldCount, 2, "since login sold"); eq(SL.expiredCount, 1, "since login expired")
  eq(SL.depositLost, 30, "since login deposits lost")
  db.lastSessionStart = now + 5
  eq(DD.SinceLogin(db, nil, now), nil, "a start in the future shows nothing")

  -- session start bookkeeping: the previous value survives a fresh login and a reload
  local d2 = {}
  DD.StartSession(d2, 100, false)
  eq(d2.sessionStart, 100, "first login sets the session start"); eq(d2.lastSessionStart, nil, "no previous session yet")
  DD.StartSession(d2, 500, false)
  eq(d2.sessionStart, 500, "new login: new start"); eq(d2.lastSessionStart, 100, "new login: previous start kept")
  DD.StartSession(d2, 900, true)
  eq(d2.sessionStart, 500, "reload keeps the session"); eq(d2.lastSessionStart, 100, "reload keeps the previous start")
  db.sessionStart, db.lastSessionStart = 111, nil
  A.Gold.OnLogin(nil, nil, false)
  eq(db.lastSessionStart, 111, "Gold.OnLogin keeps the old start"); eq(db.sessionStart, NOW, "Gold.OnLogin starts the session")
  A.Gold.OnLogin(nil, nil, true)
  eq(db.lastSessionStart, 111, "Gold.OnLogin on reload keeps it")

  -- ## Waterfall adds up to the net
  local TT = Q.Totals(db, "7d", nil, now)
  local W = DD.Waterfall(TT)
  eq(W.gross, 3500, "waterfall gross"); eq(W.cut, 175, "waterfall cut"); eq(W.deposits, 70, "waterfall deposits")
  eq(W.bought, 100, "waterfall bought"); eq(W.net, 3155, "waterfall net")
  eq(W.gross - W.cut - W.deposits - W.bought, TT.net, "waterfall sums to Q.Totals net")
  for _, r in ipairs({ "today", "30d", "all" }) do
    local t = Q.Totals(db, r, nil, now)
    local w = DD.Waterfall(t)
    eq(w.gross - w.cut - w.deposits - w.bought, t.net, "waterfall sums, range " .. r)
  end
  -- the Ledger page shows the waterfall net and the range tile side by side: both are Query.Totals' net
  for _, r in ipairs({ "today", "7d", "30d", "all" }) do
    local t = Q.Totals(db, r, nil, now)
    eq(DD.Waterfall(t).net, t.net, "waterfall net is Totals net, range " .. r)
    eq(DD.Tiles(db, r, nil, now).range.net, t.net, "range tile net is Totals net, range " .. r)
  end
  eq(DD.WaterfallText(W, tostring), "Gross 3500 - Cut 175 - Deposits 70 - Bought 100 = Net 3155", "waterfall text")

  -- ## Chart verdict
  eq(DD.Verdict(5), "green", "up is green"); eq(DD.Verdict(0), "green", "flat is green"); eq(DD.Verdict(-1), "red", "down is red")
  eq(DD.Verdict(nil), "green", "no data is green")

  -- ## Winners and losers by profit
  fresh()
  db = A.DB.Get()
  for i, v in ipairs({ { "A", 900 }, { "B", 600 }, { "C", 300 }, { "D", 100 } }) do sale(now - i * 3600, v[2], 0, 0, v[1]) end
  fail(now - 100, 90, "X"); fail(now - 200, 10, "Y"); fail(now - 300, 50, "Z"); fail(now - 400, 20, "W")
  A.Data.Changed()
  local M = DD.Movers(db, "7d", nil, now, nil, 3)
  eq(#M.winners, 3, "three winners"); eq(M.winners[1].name, "A", "best winner"); eq(M.winners[2].name, "B", "second winner")
  eq(M.winners[3].name, "C", "third winner"); eq(M.winners[1].value, 900, "winner value")
  eq(#M.losers, 3, "three losers"); eq(M.losers[1].name, "X", "worst loser"); eq(M.losers[1].value, -90, "loser value")
  eq(M.losers[2].name, "Z", "second loser"); eq(M.losers[3].name, "W", "third loser")
  -- the cost basis counts: an item sold below what it cost is a loser even with a positive net
  db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = now - 50 * DAY, itemName = "P", itemID = 9, qty = 1, price = 1000, char = "Jandro", house = "R-A" }
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = now - 500, itemName = "P", itemID = 9, qty = 1, gross = 400, cut = 20, depositBack = 0, char = "Jandro", house = "R-A" }
  A.Data.Changed()
  M = DD.Movers(db, "7d", nil, now, nil, 3)
  eq(M.losers[1].name, "P", "item sold under its cost leads the losers"); eq(M.losers[1].value, -620, "profit after cost")
  eq(DD.Movers(db, "7d", nil, now, nil, 3), M, "movers are cached per data version")
  fresh(); db = A.DB.Get()
  M = DD.Movers(db, "7d", nil, now, nil, 3)
  eq(#M.winners, 0, "empty winners"); eq(#M.losers, 0, "empty losers")

  -- ## Gold goal and ETA
  eq(DD.Goal(db, 1000, now), nil, "no goal set")
  db.settings.goldGoal = 1000000
  sale(now - 3 * DAY, 150000, 7500, 0)          -- net 142,500 in the last 14 days
  sale(now - 20 * DAY, 999999, 0, 0)            -- older than 14 days: not in the rate
  A.Data.Changed()
  local G = DD.Goal(db, 400000, now)
  near(G.frac, 0.4, "goal progress"); eq(G.remaining, 600000, "goal remaining")
  near(G.rate, 142500 / 14, "goal rate: net per day over 14 days"); eq(G.days, 59, "goal ETA days")
  eq(DD.EtaText(G), "~59 days", "goal ETA text")
  G = DD.Goal(db, 2000000, now)
  eq(G.frac, 1, "progress is capped"); eq(G.days, 0, "reached"); eq(DD.EtaText(G), "reached", "reached text")
  db.sales = {}; A.Data.Changed()
  G = DD.Goal(db, 400000, now)
  eq(G.rate, 0, "no sales: rate 0"); eq(G.days, nil, "no ETA without a rate"); eq(DD.EtaText(G), "—", "dash without a rate")
  db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = now - DAY, itemName = "P", qty = 1, price = 5000, char = "Jandro", house = "R-A" }
  A.Data.Changed()
  G = DD.Goal(db, 400000, now)
  eq(G.rate < 0, true, "losing gold: negative rate"); eq(DD.EtaText(G), "—", "dash when the rate is negative")

  -- ## Setting the goal: parse, store, slash command
  eq(DD.ParseGoal("500000"), 5000000000, "gold amount"); eq(DD.ParseGoal("12g 5s"), 120500, "g s amount")
  eq(DD.ParseGoal("clear"), false, "clear"); eq(DD.ParseGoal("off"), false, "off"); eq(DD.ParseGoal("0"), false, "zero clears")
  eq(DD.ParseGoal("lots"), nil, "not an amount"); eq(DD.ParseGoal(""), nil, "empty is not an amount")
  A.SlashHandler("goal 250000")
  eq(db.settings.goldGoal, 2500000000, "/ahl goal sets it")
  A.SlashHandler("goal nonsense")
  eq(db.settings.goldGoal, 2500000000, "/ahl goal with a bad amount changes nothing")
  A.SlashHandler("goal clear")
  eq(db.settings.goldGoal, nil, "/ahl goal clear removes it")
  eq(DD.Goal(db, 1, now), nil, "no goal after clear")
end

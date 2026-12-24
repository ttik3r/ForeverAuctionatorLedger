-- Tests for Source/Ledger/PlanStock.lua (AGB-688): Plan's Free up gold feed, held stock to sell to a vendor or relist.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P, D, U, SA = A.Plan, A.PlanDetail, A.Util, A.SellAdvisor
  local DAY = 86400
  local function has(s, part) return type(s) == "string" and s:find(part, 1, true) ~= nil end
  local function byID(list, id)
    for _, a in ipairs(list) do if a.itemID == id then return a end end
  end
  local function verdict(best, price, vendor)
    return { best = best, options = { ah = price and { price = price } or nil, vendor = vendor and { net = vendor } or nil } }
  end
  -- deep markets sell every unit; demand 1 a day over a week does not
  local markets = {
    [403] = { ok = true, demand = 1e6, listed = 0, hours = 48 },
    [407] = { ok = false, reason = "thin" },
    [409] = { ok = true, demand = 1, listed = 0, hours = 168 },
    [410] = { ok = true, demand = 1, listed = 0, hours = 168 },
    [411] = { ok = true, demand = 10, listed = 0, hours = 48 },
    [416] = { ok = true, demand = 1e6, listed = 0, hours = 48 },
    [417] = { ok = true, demand = 1e6, listed = 0, hours = 48 },
    [418] = { ok = true, demand = 1e6, listed = 0, hours = 48 },
  }
  local function ctx(counts)
    return { now = NOW, hours = 48, cut = 0.05, counts = counts, marketOf = function(id) return markets[id] end,
      depositOf = function() return 100 end }
  end

  -- ## FromStock: the Bags page's verdict, the stop list and the item's window decide each held item
  local counts = {}
  local rows = {
    { itemID = 401, itemName = "Junk", qty = 4, verdict = verdict("vendor", 600, 500) },
    { itemID = 402, itemName = "Loser", qty = 2, verdict = verdict("ah", 5000, 300), stop = "deposits lost exceed profit" },
    { itemID = 403, itemName = "Stale", qty = 3, listed = 0, verdict = verdict("ah", 30000, 100) },
    { itemID = 404, itemName = "Fresh", qty = 3, acquired = NOW - 3600, verdict = verdict("ah", 30000, 100) },
    { itemID = 405, itemName = "Dust", qty = 1, verdict = verdict("de", 30000, 100) },
    { itemID = 406, itemName = "No vendor", qty = 1, verdict = verdict("ah", 5000, nil), stop = "sale rate 0% over 8 units" },
    { itemID = 407, itemName = "Thin", qty = 1, verdict = verdict("ah", 5000, 100) },
    { itemID = 408, itemName = "Unpriced", qty = 1 },
    { itemID = 409, itemName = "Slow", qty = 10, acquired = NOW - 8 * DAY, verdict = verdict("ah", 30000, 20000) },
    { itemID = 410, itemName = "Week", qty = 1, acquired = NOW - 3 * DAY, verdict = verdict("ah", 30000, 100) },
    { itemID = 411, itemName = "Two days", qty = 1, acquired = NOW - 3 * DAY, verdict = verdict("ah", 30000, 100) },
    { itemID = 416, itemName = "Came back", qty = 2, back = true, verdict = verdict("ah", 30000, 100) },
    { itemID = 417, itemName = "Alt mail", qty = 2, mail = 2, verdict = verdict("ah", 30000, 100) },
    { itemID = 418, itemName = "Some mail", qty = 3, mail = 1, verdict = verdict("ah", 30000, 100) },
  }
  local out = P.FromStock(rows, ctx(counts))
  local junk = byID(out, 401)
  eq(junk and junk.kind, "stock", "vendor verdict: a stock action")
  eq(junk and junk.way, "vendor", "vendor verdict: sell it to a vendor")
  eq(junk and junk.label, A.L["Sell to a vendor"], "the action names what to do")
  eq(junk and junk.why, A.L["A vendor pays %s: more than the AH nets after its cut and deposit risk"]:format(U.CoinsShort(2000)),
    "the AH nets less: the why says so")
  eq(junk and junk.qty, 4, "every held unit"); eq(junk and junk.gold, 0, "selling costs nothing")
  eq(junk and junk.frees, 2000, "frees 4 x 5s"); eq(junk and junk.net, 2000, "its net is the vendor's pay")
  eq(junk and junk.target.kind, "bags", "opens the Bags page"); eq(junk and junk.target.itemID, 401, "on the item")
  local loser = byID(out, 402)
  eq(loser and loser.way, "vendor", "AH verdict on the stop list: sell it to a vendor")
  eq(loser and loser.frees, 600, "frees 2 x 3s"); eq(has(loser and loser.why, "deposits lost exceed profit"), true, "the why names the stop reason")
  local stale = byID(out, 403)
  eq(stale and stale.way, "relist", "AH verdict, no purchase, craft or loot in its window: post it")
  eq(stale and stale.label, A.L["List"], "never back from the AH: named List")
  eq(byID(out, 416) and byID(out, 416).label, A.L["Relist"], "an auction of it came back: named Relist")
  local alt = byID(out, 417)
  eq(alt and alt.label, A.L["List"], "mail from an alt: List")
  eq(alt and has(alt.why, "2 in the mail") and not has(alt.why, "window"), true, "all in the mail: no window claim: " .. tostring(alt and alt.why))
  local some = byID(out, 418)
  eq(some and has(some.why, "1 in the mail") and has(some.why, "2 days"), true, "some in the mail: both: " .. tostring(some and some.why))
  eq(stale and stale.qty, 3, "a deep market takes every unit"); eq(stale and stale.price, 30000, "at the Bags page's AH price")
  eq(stale and stale.hours, 48, "within the item's window"); eq(stale and stale.gold, 300, "the deposits are the gold it needs")
  eq(stale and stale.profit, 3 * 28500, "3 sales after the 5% cut"); eq(stale and stale.frees, nil, "a relist frees nothing now")
  eq(stale and stale.net > 3 * 28500 - 1 and stale.net <= 3 * 28500, true, "net: the sales at a near-sure chance")
  eq(has(stale and stale.why, "2 days"), true, "the why names the window")
  eq(byID(out, 404), nil, "acquired inside its window: nothing to do yet")
  eq(byID(out, 405), nil, "disenchant verdict: the Disenchant page's item")
  eq(byID(out, 406), nil, "on the stop list without a vendor price: nothing to say")
  eq(byID(out, 407), nil, "an untrusted market: no relist")
  eq(counts.noData, 1, "the untrusted market counts once")
  eq(byID(out, 408), nil, "no verdict: nothing")
  local slow = byID(out, 409)
  eq(slow and slow.qty > 0 and slow.qty < 10, true, "a slow market relists the units that beat the vendor (" .. tostring(slow and slow.qty) .. ")")
  local p = P.UnitChance(markets[409], slow.qty + 1, 168)
  eq(A.DealMath.EV(1, p, 28500, 20000, 100, 7) <= 0, true, "the next unit is worth more vendored")
  eq(byID(out, 410), nil, "3 days into a week's window: not stale")
  eq(byID(out, 411) and byID(out, 411).way, "relist", "3 days past a 2-day window: stale")

  -- ## Why a vendor: the verdict's own reason
  local held = verdict("vendor", 190, 150)
  held.ahHeld, held.gate = { net = 170.4, gain = 20.4, why = "margin" }, 0.25
  local junky = verdict("vendor", 900, 10)
  junky.ahHeld = { net = 850, gain = 840, why = "junk" }
  out = P.FromStock({ { itemID = 420, qty = 10, verdict = held }, { itemID = 421, qty = 1, verdict = junky },
    { itemID = 422, qty = 1, verdict = verdict("vendor", nil, 40) } }, ctx({}))
  eq(byID(out, 420) and byID(out, 420).why, A.L["A vendor pays %s · the AH would net %s each, under your %s margin"]:format(
    U.CoinsShort(1500), U.CoinsShort(170), "25%"), "held by the margin: the why names it, not deposits")
  eq(byID(out, 421) and byID(out, 421).why, A.L["A vendor pays %s · you never sold one on the AH"]:format(U.CoinsShort(10)),
    "held as junk: the why names it")
  eq(byID(out, 422) and byID(out, 422).why, A.L["A vendor pays %s"]:format(U.CoinsShort(40)), "no AH price: the vendor's pay alone")

  -- ## Finish: gold a Vendor action frees funds later actions
  local craft
  local function finish(gold, filters, stock, minProfit)
    craft = { kind = "craft", itemID = 500, itemName = "Craft", qty = 1, gold = 700, cost = 700, profit = 2100, net = 1400,
      ret = 2, chance = 1, slots = 0, confidence = "high", deposit = 0, reposts = 1, trade = 0, days = 1 }
    local inp = ctx({})
    inp.stock, inp.gold, inp.filters, inp.minProfit = stock, gold, filters, minProfit
    return P.Finish({ actions = { craft } }, inp)
  end
  -- 4 units a vendor pays 25s for: 1g freed, the craft's 7s over the 5s amount is funded
  local sellJunk = { { itemID = 401, itemName = "Junk", qty = 4, verdict = verdict("vendor", 3000, 2500) } }
  local R = finish(500, nil, sellJunk)
  eq(#R.steps, 2, "the vendor sale and the craft it funds")
  eq(R.steps[1].kind, "stock", "the sale comes first"); eq(R.steps[2], craft, "the craft is funded")
  eq(R.freed, 10000, "freed gold reported"); eq(R.caps.gold, 10500, "the amount plus the freed gold")
  eq(R.left.gold, 9800, "what is left after the craft")
  R = finish(500, nil, nil)
  eq(#R.steps, 0, "without the sale the craft is over the amount"); eq(craft.blocked, "gold", "blocked on gold")
  eq(R.freed, 0, "nothing freed")
  R = finish(500, { off = { stock = true } }, sellJunk)
  eq(#R.steps, 0, "the Stock chip off hides the feed and its gold"); eq(R.freed, 0, "a hidden sale frees nothing")
  eq(R.kinds.stock, 1, "the chip still counts the hidden action")
  R = finish(500, nil, sellJunk, 20000)
  eq(R.freed, 0, "a sale under Min profit is left out and frees nothing"); eq(R.small, 2, "counted as small, with the craft")

  -- ## Detail: what to do, in the item's numbers
  local m = D.Build(junk, { now = NOW })
  eq(m.what, A.L["Sell %d to a vendor for %s"]:format(4, U.CoinsShort(2000)), "vendor: what to do")
  m = D.Build(stale, { now = NOW })
  eq(m.what, A.L["Post %d at %s"]:format(3, U.CoinsShort(30000)), "relist: what to do")

  -- ## StockRows: this character's free units, minus kept, ignored and bound ones, with the Bags page's verdict
  fresh()
  local db = A.DB.Get()
  local me = U.Char()
  db.inv[me] = { bags = { [401] = 4, [402] = 2, [403] = 3, [412] = 5, [413] = 1 }, bank = { [403] = 2 },
    mail = { [414] = 1, [416] = 2, [403] = 1 }, bound = { bags = { [412] = 5 } }, t = { bags = NOW, bank = NOW, mail = NOW } }
  db.inv["Alt-Realm"] = { bags = { [401] = 9, [415] = 3 }, t = { bags = NOW } }
  A.Kept.Set(db, 413, true, NOW)
  A.IgnoredItems.Set(db, 414, true)
  db.loot = { { t = NOW - 3600, itemID = 401, qty = 4, char = me } }
  db.purchases = { { id = 1, t = NOW - 10 * DAY, itemID = 403, itemName = "Stale", qty = 5, price = 1000, unit = 200, char = me } }
  for n = 1, 8 do
    db.failures[n] = { id = 10 + n, t = NOW - 2 * DAY, char = me, kind = "expired", itemID = 402, itemName = "Loser", qty = 1, depositLost = 500 }
  end
  db.postings[30] = { id = 30, itemID = 403, itemName = "Stale", qty = 2, remaining = 2, duration = 3, state = "open", t = NOW - 3600, char = me }
  A.Data.Changed()
  local calls = {}
  local realEvaluate = SA.Evaluate
  SA.Evaluate = function(it, c)
    calls[it.itemID] = { count = it.count, ah = c.ah }
    if it.itemID == 401 then return verdict("vendor", 30000, 25000) end
    return verdict("ah", 30000, 100)
  end
  local srows = P.StockRows(db, NOW, me, "faction")
  local got = {}
  for _, r in ipairs(srows) do got[r.itemID] = r end
  eq(got[401] and got[401].qty, 4, "bag units counted"); eq(got[401] and got[401].acquired, NOW - 3600, "looted an hour ago")
  eq(got[401] and got[401].verdict.best, "vendor", "the Bags page's verdict rides along")
  eq(got[402] and got[402].stop, A.Results.StopList(db, NOW).byID[402], "the Results stop reason")
  eq(got[402] and got[402].stop ~= nil, true, "the losing item is on the stop list")
  eq(got[403] and got[403].qty, 6, "bags, bank and mail together"); eq(got[403] and got[403].listed, 2, "your units on the AH ahead")
  eq(got[403] and got[403].mail, 1, "the units in the mail"); eq(got[401] and got[401].mail, nil, "none in the mail: nil")
  eq(got[416] and got[416].mail, 2, "an item only in the mail"); eq(got[403] and got[403].back, nil, "never back from the AH")
  eq(got[402] and got[402].back, true, "expired 2 days ago: back from the AH")
  eq(got[403] and got[403].acquired, nil, "bought 10 days ago: past any window")
  eq(got[412], nil, "bound units cannot be sold"); eq(got[413], nil, "kept items never show")
  eq(got[414], nil, "ignored items never show"); eq(got[415], nil, "an alt's bags are not this character's gold")
  eq(calls[403] and calls[403].count, 6, "evaluated for the units held"); eq(calls[403] and calls[403].ah, "faction", "at the plan's AH")

  -- ## Refresh: the feed rides the plan
  db.settings.planInvest = nil
  local res = P.Refresh(db, NOW, { char = me, settings = db.settings, gold = 1000 })
  local sale = byID(res.actions, 401)
  eq(sale and sale.kind == "stock" and sale.way, "vendor", "Refresh shows the vendor sale")
  eq(res.freed >= 100000, true, "and counts its gold freed")
  SA.Evaluate = realEvaluate
end

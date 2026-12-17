-- AHL-166: the same number means the same thing everywhere (cut and deposit rates, "today", cancel fees,
-- craft costs, most profitable, Blackwater values). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local U, Q, M, DAY = A.Util, A.Query, A.Market, 86400
  local CHAR, HOUSE = "Hero", "R-A"
  local db
  local function sale(t, gross, cut, extra)
    local r = { id = A.DB.NextId(), t = t, itemName = "P", qty = 1, gross = gross, cut = cut, char = CHAR, house = HOUSE }
    for k, v in pairs(extra or {}) do r[k] = v end
    db.sales[#db.sales + 1] = r
    return r
  end
  local function post(t, deposit, extra)
    local id = A.DB.NextId()
    local r = { id = id, t = t, itemName = "P", qty = 1, unit = 1, deposit = deposit, state = "sold", char = CHAR, house = HOUSE, duration = 3 }
    for k, v in pairs(extra or {}) do r[k] = v end
    db.postings[id] = r
    return r
  end

  -- ## AH cut and deposit from the game's data -------------------------------------------------------------
  fresh(); db = A.DB.Get()
  eq(U.Cut("faction"), 0.05, "no sales: the faction cut falls back to 5%")
  eq(U.Cut("blackwater"), 0.15, "no sales: the Blackwater cut falls back to 15%")
  for i = 1, 3 do sale(NOW - i * 60, 20000, 1200, { ah = "faction" }) end
  sale(NOW - 10, 20000, 4000, { ah = "faction", manual = true }) -- typed in by hand: not evidence
  A.Data.Changed()
  eq(U.Cut("faction"), 0.06, "the faction cut is read from the game's invoices")
  eq(U.Cut(), 0.06, "no AH given = the faction AH")
  eq(U.Cut("blackwater"), 0.15, "no Blackwater invoices: its cut stays the known one")
  eq(M.AfterCut(1000), 940, "after the cut uses the learned rate")
  fresh(); db = A.DB.Get()
  for i = 1, 2 do sale(NOW - i * 60, 20000, 1200, { ah = "faction" }) end
  A.Data.Changed()
  eq(U.Cut("faction"), 0.05, "two invoices are not enough to learn a rate")

  local H = A.History
  local savedVendor = H.VendorPrice
  H.VendorPrice = function(id) return id == 900 and 1000 or nil end
  fresh(); db = A.DB.Get()
  eq(U.DepositRate("faction"), 0.05, "no postings: the faction deposit rate falls back to 5%")
  for i = 1, 3 do post(NOW - i * 60, 2 * 1000 * 12 * 6 / 100, { itemID = 900, qty = 2, ah = "faction" }) end
  A.Data.Changed()
  eq(U.DepositRate("faction"), 0.06, "the deposit rate is read from what the game charged")
  eq(A.Verdict.FormulaDeposit(1000, 3, "faction"), 720, "the deposit formula uses the learned rate")
  eq(U.DepositRate("blackwater"), 0.25, "no Blackwater postings: its rate stays the known one")

  -- the newest 50 usable postings by time, whatever order the map gives them in, and one vendor price per item
  fresh(); db = A.DB.Get()
  local asked = 0
  H.VendorPrice = function(id) asked = asked + 1; return id == 900 and 1000 or nil end
  for i = 1, 60 do
    local rank = (i * 37) % 60 -- 0 = newest; ids do not follow time
    post(NOW - (rank + 1) * 60, 2 * 1000 * 12 * (rank < 30 and 7 or 2) / 100, { itemID = 900, qty = 2, ah = "faction" })
  end
  A.Data.Changed()
  eq(U.DepositRate("faction"), 0.07, "the rate is the median of the newest 50 postings (all 60 would give 0.05)")
  eq(asked, 1, "the vendor price is asked once per item")
  sale(NOW - 30, 20000, 1000, { ah = "faction" })
  A.Data.Changed()
  eq(U.DepositRate("faction"), 0.07, "a sale keeps the rate")
  eq(asked, 1, "a sale does not relearn the deposit rate")
  post(NOW - 20, 2 * 1000 * 12 * 7 / 100, { itemID = 900, qty = 2, ah = "faction" })
  A.Data.Changed()
  U.DepositRate("faction")
  eq(asked, 2, "a new posting relearns it")
  H.VendorPrice = function(id) return id == 900 and 1000 or nil end

  -- FAL-370: new postings are added to what was learned (only their items' vendor prices are asked); a removal or an
  -- edited deposit learns again from every posting. The deposits per item follow, and so does a Blackwater base when
  -- the learned rates move. Deposits: 2 units x 1000c vendor x 12 blocks x the rate.
  do
    local V = A.Verdict
    local D5, D8 = 2 * 1000 * 12 * 5 / 100, 2 * 1000 * 12 * 8 / 100
    local function near(a, b, msg) eq(a ~= nil and math.abs(a - b) < 1e-9, true, msg .. ": got " .. tostring(a) .. ", want " .. b) end
    fresh(); db = A.DB.Get()
    asked = 0
    H.VendorPrice = function(id) asked = asked + 1; return (id == 900 or id == 901) and 1000 or nil end
    for i = 1, 50 do post(NOW - 1000 + i, D5, { itemID = 900, qty = 2, ah = "faction" }) end
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.05, "relearn: 50 postings at 5%")
    local newer = {}
    for i = 1, 26 do newer[i] = post(NOW - 100 + i, D8, { itemID = 901, qty = 2, ah = "faction" }) end
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.08, "relearn: 26 newer postings at 8% are the median of the newest 50")
    eq(asked, 2, "relearn: only the new postings are learned (one vendor price asked, for their item)")
    db.postings[newer[26].id], db.postings[newer[25].id] = nil, nil
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.05, "relearn: removed postings learn again from every posting")
    post(NOW - 50, 1200, { itemID = 903, qty = 1, ah = "blackwater" })
    A.Data.Changed()
    near(V.LearnedDeposits(db.postings)[903].base, 1200 / 12 / (0.25 / 0.05), "learned deposit: Blackwater base at 5%")
    newer[25] = post(NOW - 10, D8, { itemID = 901, qty = 2, ah = "faction" })
    newer[26] = post(NOW - 5, D8 / 2, { itemID = 901, qty = 1, ah = "faction" })
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.08, "relearn: two more postings at 8%")
    local learned = V.LearnedDeposits(db.postings)
    near(learned[901].base, D8 / 2 / 12, "learned deposit: the newest posting of an added item")
    near(learned[903].base, 1200 / 12 / (0.25 / 0.08), "learned deposit: a Blackwater base follows the learned rate")
    local copy = {}
    for k, p in pairs(db.postings) do copy[k] = p end
    for id, e in pairs(V.LearnedDeposits(copy)) do near(learned[id] and learned[id].base, e.base, "learned deposit: item " .. id .. " as a full pass gives it") end
    for i = 25, 26 do A.Manual.Edit(db, newer[i].id, { amount = newer[i].qty * 1000 * 12 * 5 / 100 }) end
    eq(U.DepositRate("faction"), 0.05, "relearn: an edited deposit learns again from every posting")
    near(V.LearnedDeposits(db.postings)[901].base, 1000 * 5 / 100, "learned deposit: an edited deposit is read again")

    -- a vendor price the client does not have yet: those postings wait and are learned on a later pass
    fresh(); db = A.DB.Get()
    local known = false
    H.VendorPrice = function(id) if id == 902 and not known then return nil end return (id == 900 or id == 902) and 1000 or nil end
    for i = 1, 50 do post(NOW - 1000 + i, D5, { itemID = 900, qty = 2, ah = "faction" }) end
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.05, "relearn: 50 postings at 5% again")
    for i = 1, 26 do post(NOW - 100 + i, D8, { itemID = 902, qty = 2, ah = "faction" }) end
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.05, "relearn: postings without a vendor price yet are not learned")
    known = true
    sale(NOW - 1, 20000, 1000, { ah = "faction" })
    A.Data.Changed()
    eq(U.DepositRate("faction"), 0.08, "relearn: they are learned on the next pass once the vendor price is known")

    -- postings added in batches, times not following ids, both AHs: each batch gives what a full pass gives
    fresh(); db = A.DB.Get()
    H.VendorPrice = function() return 1000 end
    local seed = 7
    local function rnd(n) seed = (seed * 16807) % 2147483647; return seed % n end
    for batch = 1, 5 do
      for _ = 1, 15 do
        post(NOW - rnd(5000), 2 * 1000 * 12 * (3 + rnd(8)) / 100,
          { itemID = 900 + rnd(3), qty = 2, ah = rnd(3) == 0 and "blackwater" or "faction" })
      end
      A.Data.Changed()
      local got = U.DepositRate("faction") .. " / " .. U.DepositRate("blackwater")
      U.PostingsEdited(); A.Data.Changed()
      eq(got, U.DepositRate("faction") .. " / " .. U.DepositRate("blackwater"), "relearn: batch " .. batch .. " as a full pass gives it")
    end
    H.VendorPrice = function(id) return id == 900 and 1000 or nil end
  end

  -- the exact deposit from the client while the AH is open
  local savedAH, savedFrame, savedFaction = C_AuctionHouse, AuctionHouseFrame, UnitFactionGroup
  C_AuctionHouse = { CalculateCommodityDeposit = function(id, duration, qty) return id == 900 and duration == 3 and qty == 1 and 333 or nil end }
  U.ResetAH()
  eq(U.GameDeposit(900, 3), nil, "no AH open: the client is not asked")
  AuctionHouseFrame = { IsShown = function() return true end }
  UnitFactionGroup = function(unit) if unit == "npc" then return "Alliance" end return "Alliance" end
  eq(U.AH(), "faction", "the faction AH is open")
  eq(U.GameDeposit(900, 3), 333, "the client's deposit for the item")
  eq(U.GameDeposit(901, 3), nil, "no answer from the client: nil")
  C_AuctionHouse.CalculateCommodityDeposit = function(id, duration, qty) return id == 900 and duration == 3 and qty == 20 and 6660 or nil end
  eq(U.GameDeposit(900, 3, 20), 333, "FAL-603: the client is asked for the whole stack, the answer is per unit")
  eq(U.GameDeposit(900, 3), nil, "one unit asked: not the stack's answer")
  C_AuctionHouse.CalculateCommodityDeposit = function(id, duration, qty) return id == 900 and duration == 3 and qty == 1 and 333 or nil end
  local savedValue = M.ValueOf
  M.ValueOf = function() return { value = 5000 } end
  local SA = A.SellAdvisor
  local v = SA.Evaluate({ itemID = 900 }, SA.Context(db, NOW))
  eq(v and v.deposit, 333, "the sell verdict charges the client's deposit")
  eq(v and v.depositSource, "game", "and says so")
  M.ValueOf = savedValue
  C_AuctionHouse, AuctionHouseFrame, UnitFactionGroup = savedAH, savedFrame, savedFaction
  U.ResetAH()
  H.VendorPrice = savedVendor

  -- ## Blackwater values come from Blackwater data -----------------------------------------------------------
  fresh(); db = A.DB.Get()
  local today = M.DayOf(NOW)
  db.candles["950"], db.candlesBW["950"] = {}, {}
  for d = 0, 2 do
    db.candles["950"][today - d] = { o = 1000, h = 1000, l = 1000, c = 1000, n = 1 }
    db.candlesBW["950"][today - d] = { o = 3000, h = 3000, l = 3000, c = 3000, n = 1 }
  end
  A.Data.Changed()
  local savedCurrent = H.Current
  H.Current = function() return 1000, false end -- Auctionator's price is the home one
  eq(M.ValueOf("950", NOW, db, "blackwater").value, 3000, "the Blackwater value is read from the Blackwater candles")
  eq(M.FairPrice(950, NOW, "blackwater"), 3000, "the fair price at Blackwater too")
  H.Current = savedCurrent

  -- ## "Today" is the calendar day, across a clock change ------------------------------------------------------
  -- a made-up zone: UTC+1, then UTC+2 from `switch` (02:00 local becomes 03:00), so that day has 23 hours
  local function daysFromCivil(y, m, d)
    if m <= 2 then y = y - 1 end
    local era = math.floor(y / 400)
    local yoe = y - era * 400
    local doy = math.floor((153 * ((m + 9) % 12) + 2) / 5) + d - 1
    return era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
  end
  local base = math.floor(NOW / DAY) * DAY -- a UTC midnight: local 01:00 on the clock change day
  local switch = base + 3600
  local function offset(t) return t >= switch and 7200 or 3600 end
  local realDate, realTime = date, os.time
  date = function(fmt, t)
    t = t or NOW
    if fmt == "*t" then
      local d = os.date("!*t", t + offset(t)); d.isdst = offset(t) == 7200; return d
    end
    return os.date("!" .. (fmt or "%c"), t + offset(t))
  end
  os.time = function(d)
    if not d then return realTime() end
    local l = daysFromCivil(d.year, d.month, 1) * DAY + (d.day - 1) * DAY + (d.hour or 12) * 3600 + (d.min or 0) * 60 + (d.sec or 0)
    if l - 3600 < switch then return l - 3600 end
    return l - 7200
  end
  local ok, err = pcall(function()
    local dayStart = base - 3600 -- local midnight of the clock change day
    eq(Q.RangeStart("today", switch + 10 * 3600), dayStart, "today starts at local midnight on a clock change day")
    local nextStart = dayStart + 23 * 3600
    eq(Q.RangeStart("today", nextStart + 12 * 3600), nextStart, "the day after starts 23 hours later")
    fresh(); db = A.DB.Get()
    sale(dayStart - 1800, 500, 25)  -- 23:30 the evening before: not part of yesterday
    sale(dayStart + 3600, 1000, 50) -- 01:00 yesterday
    A.Data.Changed()
    local T = A.DeskData.Tiles(db, "30d", nil, nextStart + 12 * 3600)
    eq(T.today.prev, 950, "yesterday's same hours start at yesterday's local midnight")
  end)
  date, os.time = realDate, realTime
  if not ok then error(err, 0) end

  -- ## Cancel fees are money out everywhere ------------------------------------------------------------------
  fresh(); db = A.DB.Get()
  sale(NOW - 3600, 10000, 500, { ah = "faction", depositBack = 100 })
  post(NOW - 7200, 100, { ah = "faction" })
  post(NOW - 7000, 60, { ah = "blackwater", state = "cancelled" })
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = NOW - 6000, kind = "cancelled", itemName = "P", qty = 1,
    depositLost = 60, fee = 200, ah = "blackwater", char = CHAR, house = HOUSE }
  db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = NOW - 5000, itemName = "Q", qty = 1, price = 1000,
    ah = "faction", char = CHAR, house = HOUSE }
  A.Data.Changed()
  local T = Q.Totals(db, "all", nil, NOW)
  eq(T.cancelFees, 200, "the cancel fee is counted")
  eq(T.net, 10000 + 100 - 500 - 160 - 1000 - 200, "the net takes the cancel fee off")
  eq(T.netCash, T.net, "the cash net agrees with the net")
  local P = A.Blackwater.PerAH(db, "all", nil, NOW)
  eq(P.faction.net + P.blackwater.net + P.unknown.net, T.net, "the per-AH nets add up to the net")
  eq(P.blackwater.cancelFees, 200, "the fee is on the AH it was paid at")
  local st = A.Stats.Compute(db, "all", nil, NOW)
  local wf, sum = A.Stats.Waterfall(st.money), 0
  for i = 1, #wf - 1 do sum = sum + wf[i].value end
  eq(sum, wf[#wf].value, "the Stats waterfall steps add up to its net")
  eq(wf[#wf].value, T.net, "the Stats net is the Ledger net")
  eq(A.StatsMore.Fees(db, "all", nil, NOW).total, 500 + 60 + 200, "the fees total counts the cancel fee")
  local RS = A.Results.Compute(db, "all", nil, NOW, nil, { valueOf = function() return nil end, vendorOf = function() return nil end })
  eq(RS.drains.fees, T.cancelFees, "Results counts the same cancel fees")
  local series = M.NetSeries(db, nil, NOW)
  eq(series[#series].cum, T.net, "the gold chart's running net ends at the Ledger net")
  local net = 0
  for _, p in ipairs(series) do net = net + p.net end
  eq(net, T.net, "its daily nets add up to it")
  local items = {}
  for _, it in ipairs(Q.Items(db, "all", nil, NOW)) do items[it.itemName] = it end
  eq(items.P.net, 10000 - 500 - 60 - 200, "the item's net takes its cancel fee off")
  eq(M.ItemStats({ sales = { db.sales[1] }, purchases = {}, failures = { db.failures[1] } }).net, 10000 - 500 - 60 - 200,
    "the Market item footer's net too")
  local api = A.API.v1.GetTotals()
  eq(api.cancelFees, 200, "the API reports the cancel fees")
  eq(api.net, T.net, "and the same net")

  -- ## Craft cost recorded when the craft is made ------------------------------------------------------------
  local C = A.Crafts
  local price = { [10] = 100, [11] = 50 }
  local function pf(id) return price[id] end
  eq(C.CostAtCraft({ { 10, 2 }, { 11, 1 } }, nil, pf), 250, "the reagents at their price when crafted")
  eq(C.CostAtCraft({ { 10, 2 }, { 12, 1 } }, nil, pf), nil, "a reagent without a price: no cost")
  eq(C.CostAtCraft({}, nil, pf), nil, "no reagents: no cost")
  fresh(); db = A.DB.Get()
  local function craft(t, qty, cost)
    local r = C.Record(CHAR, 1, { 40, qty }, { { 10, 2 } }, t)
    r.cost = cost
    C.Add(db, r)
  end
  craft(NOW - 3 * DAY, 5, 300)
  A.Data.Changed()
  local unit, est = C.CostOf(40, db, pf)
  eq(unit, 60, "the recorded cost is used, not today's price (300 / 5)")
  eq(est, false, "a recorded cost is not an estimate")
  craft(NOW - 2 * DAY, 5, nil) -- recorded before costs were kept: today's price, 200
  A.Data.Changed()
  unit, est = C.CostOf(40, db, pf)
  eq(unit, 50, "old crafts at today's price ((300 + 200) / 10)")
  eq(est, true, "and the cost is marked estimated")
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - DAY, itemID = 40, itemName = "Craft", qty = 10, gross = 1000, cut = 50,
    char = CHAR, house = HOUSE }
  A.Data.Changed()
  local L = A.CraftLoop.Compute(db, "all", nil, NOW, nil, { priceFn = pf })
  eq(L.byID[40].cost, 50, "the craft loop uses the recorded cost and today's price for the rest")
  eq(L.byID[40].estimated, true, "the craft loop marks the item estimated")
  eq(L.estimated, true, "and the total")
  local p, src = A.CraftStock.Profit({ o = 40, q = 1, r = { { 10, 2 } } }, { loop = L, marketOf = pf, costOf = pf })
  eq(p, 45, "craft profit from your sales: 950 / 10 - 50")
  eq(src, "sales", "from sales with some reagents at today's prices")

  -- ## Most profitable item ranks by profit -------------------------------------------------------------------
  fresh(); db = A.DB.Get()
  local function buy(name, id, qty, price1, t)
    db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t, itemName = name, itemID = id, qty = qty, price = price1 * qty, char = CHAR, house = HOUSE }
  end
  local function sell(name, id, qty, gross, t)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemName = name, itemID = id, qty = qty, gross = gross, cut = gross / 20, char = CHAR, house = HOUSE }
  end
  buy("Big", 501, 2, 4000, NOW - 5 * DAY); sell("Big", 501, 2, 10000, NOW - 4 * DAY)     -- net 9500, profit 1500
  buy("Lean", 502, 1, 100, NOW - 5 * DAY); sell("Lean", 502, 1, 2000, NOW - 4 * DAY)     -- net 1900, profit 1800
  A.Data.Changed()
  local mp = A.Stats.Compute(db, "all", nil, NOW).records.mostProfitable
  eq(mp and mp.name, "Lean", "the most profitable item has the biggest profit, not the biggest net")
  eq(mp and mp.value, 1800, "its value is the profit"); eq(mp and mp.basis, "profit", "ranked by profit")
  fresh(); db = A.DB.Get()
  sell("Big", 501, 2, 10000, NOW - 4 * DAY); sell("Lean", 502, 1, 2000, NOW - 4 * DAY)
  A.Data.Changed()
  mp = A.Stats.Compute(db, "all", nil, NOW).records.mostProfitable
  eq(mp and mp.name, "Big", "no cost known anywhere: ranked by net")
  eq(mp and mp.basis, "net", "and says so")

  -- ## ValueOf's cache keeps one entry per AH ---------------------------------------------------------------
  fresh(); db = A.DB.Get()
  local H = A.History
  local oldCurrent, oldByKey, oldHistory = H.Current, H.PriceByKey, H.History
  H.Current = function() return 5000, true end
  H.PriceByKey = function() return nil end
  H.History = function() return {} end
  H.Bump()
  local fac = M.ValueOf("777", NOW, db, "faction")
  db.candlesBW = { ["777"] = {} }
  for i = 1, 5 do db.candlesBW["777"][#db.candlesBW["777"] + 1] = { day = A.Market.Day0() - i, close = 9000, vol = 10, lo = 9000, hi = 9000 } end
  local bwFirst = M.ValueOf("777", NOW, db, "blackwater")
  local bw = M.ValueOf("777", NOW, db, "blackwater")
  local fac2 = M.ValueOf("777", NOW, db, "faction")
  local fac3 = M.ValueOf("777", NOW, db)
  eq(fac2, fac, "AHL-166: the faction value comes back from the cache after a Blackwater one")
  eq(fac3, fac, "no AH given = the faction entry")
  eq(bw, bwFirst, "and the Blackwater value from its own entry")
  eq(bw ~= fac, true, "faction and Blackwater values are two entries, not one")
  eq(M.FairPrice(777, NOW, "blackwater"), bw.value, "FairPrice at an AH reads that AH's entry")
  eq(M.FairPrice(777, NOW, "faction"), fac.value, "FairPrice at the faction AH reads the faction entry")
  H.Current, H.PriceByKey, H.History = oldCurrent, oldByKey, oldHistory
  H.Bump()

  -- ## One after-cut rounding -------------------------------------------------------------------------------
  -- 5% of 1999 is 99.95: the sale takes floor = 99, so the seller keeps 1900 (not floor(1999 x 0.95) = 1899)
  eq(M.AfterCut(1999, "faction"), 1900, "AHL-166: after the cut = value - floor(value x cut)")
  eq(M.AfterCut(1999, nil, 0.05), 1900, "an explicit cut fraction rounds the same way")
  eq(M.AfterCut(1999, nil, 0), 1999, "no cut keeps the value")
  eq(M.AfterCut(nil, "faction"), nil, "no value stays nil")
  local b = A.Crafting.Breakdown({ q = 1, o = 888, r = { { 889, 1 } } }, function(id) if id == 889 then return 100, "test" end end, 0.05,
    function() return 1999, "test" end)
  eq(b.net, 1900, "Sells for after the cut rounds as Market.AfterCut does")
  eq(b.cutAmt, 99, "the cut taken is floor(gross x cut)")

  -- ## The plan's cached inputs follow the resale AH ----------------------------------------------------------
  fresh(); db = A.DB.Get()
  local SN, savedResale = A.Sniper, A.Sniper.ResaleAH
  local function plan() return A.Plan.Refresh(db, NOW, { char = CHAR, settings = db.settings, gold = 100000 }) end
  local okP, errP = pcall(function()
    SN.ResaleAH = function() return "faction" end
    eq(plan().inputs.cut, 0.05, "AHL-166: away from Blackwater the plan uses the faction cut")
    SN.ResaleAH = function() return "blackwater" end
    eq(plan().inputs.cut, 0.15, "opening the Blackwater AH within the hour rebuilds the plan at its cut")
  end)
  SN.ResaleAH = savedResale
  if not okP then error(errP, 0) end
end

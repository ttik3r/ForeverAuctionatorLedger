-- Tests for Source/Ledger/StatsMore.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SM, DAY = A.StatsMore, 86400
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-9, true, label .. " (got " .. tostring(got) .. ")") end

  -- ## Empty data: every function returns zeros / nils, no division by zero
  fresh()
  local db = A.DB.Get()
  local tts = SM.TimeToSell(db, "all", nil, NOW)
  eq(tts.sales, 0, "empty tts sales"); eq(tts.avg, nil, "empty tts avg"); eq(tts.coverage, nil, "empty tts coverage")
  eq(tts.avgRelists, nil, "empty avg relists")
  local bt = SM.BestTimes(db, "all", nil, NOW)
  eq(#bt.hours, 24, "24 hour buckets"); eq(#bt.weekdays, 7, "7 weekday buckets")
  eq(bt.bestHour, nil, "empty best hour"); eq(bt.bestWeekday, nil, "empty best weekday")
  local vm = SM.VsMarket(db, "all", nil, NOW, nil, function() return 100 end)
  eq(vm.coverage, nil, "empty vs market coverage"); eq(vm.buckets[1].saleRate, nil, "empty bucket rate")
  local fe = SM.Fees(db, "all", nil, NOW)
  eq(fe.gross, 0, "empty fees gross"); eq(fe.cutPct, nil, "empty cut pct"); eq(fe.totalPct, nil, "empty total pct")
  eq(#SM.Categories(db, "all", nil, NOW).classes, 0, "empty categories")
  eq(#SM.PerCharacter(db, "all", nil, NOW), 0, "empty per character")
  local pd = SM.ItemsByProfitPerDay(db, "all", nil, NOW, nil, 3)
  eq(pd.count, 0, "empty items ranked"); eq(#pd.best, 0, "empty best"); eq(#pd.worst, 0, "empty worst")
  local ov = SM.Overview(db, "all", nil, NOW)
  eq(ov.empty, true, "empty overview"); eq(ov.avgSale, nil, "empty avg sale"); eq(ov.bestItem, nil, "empty best item")
  eq(ov.activeListings.count, 0, "empty active listings")

  -- One sale among postings still up ranks no hour: a bucket needs SM.MIN_FINISHED sold or expired postings.
  fresh()
  db = A.DB.Get()
  local hT = os.time({ year = 2027, month = 1, day = 11, hour = 16 })
  local pids = {}
  for k = 1, 6 do
    local pid = A.DB.NextId()
    pids[k] = pid
    db.postings[pid] = { id = pid, t = hT + k * 60, itemID = 100, itemName = "Foo", qty = 1, unit = 1000, deposit = 10,
      state = "open", remaining = 1, char = "A-R", house = "R-A", duration = 3 }
  end
  local function soldNow(k)
    db.postings[pids[k]].state, db.postings[pids[k]].remaining = "sold", 0
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = hT + 600 + k, itemID = 100, itemName = "Foo", qty = 1, gross = 1000,
      cut = 50, depositBack = 10, postingId = pids[k], char = "A-R", house = "R-A" }
    A.Data.Changed()
  end
  soldNow(1)
  bt = SM.BestTimes(db, "all", nil, NOW)
  eq(bt.hours[17].posts, 6, "six postings at 16:00"); eq(bt.hours[17].finished, 1, "one of them finished")
  eq(bt.hours[17].qualifies, false, "one sale among postings still up does not qualify")
  eq(bt.bestHour, nil, "and ranks no best hour"); eq(bt.minFinished, 3, "min finished")
  soldNow(2)
  bt = SM.BestTimes(db, "all", nil, NOW)
  eq(bt.hours[17].finished, 2, "two finished"); eq(bt.bestHour, nil, "two finished postings rank no hour")
  db.postings[pids[3]].state, db.postings[pids[3]].remaining = "expired", 0
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = hT + 3 * 3600, kind = "expired", itemID = 100, itemName = "Foo",
    qty = 1, depositLost = 10, postingId = pids[3], char = "A-R", house = "R-A" }
  A.Data.Changed()
  bt = SM.BestTimes(db, "all", nil, NOW)
  eq(bt.hours[17].finished, 3, "an expiry finishes a posting too")
  eq(bt.bestHour, bt.hours[17], "three finished postings rank the hour")

  -- ## Fixture. d0 = Monday 2027-01-11 00:00 local.
  fresh()
  db = A.DB.Get()
  local d0 = os.time({ year = 2027, month = 1, day = 11, hour = 0 })
  local function post(char, id, name, t, qty, unit, state)
    local pid = A.DB.NextId()
    db.postings[pid] = { id = pid, t = t, itemID = id, itemName = name, qty = qty, unit = unit, deposit = 10,
      state = state or "sold", remaining = 0, char = char, house = "R-A", duration = 3 }
    return pid
  end
  local function sale(char, id, name, t, qty, gross, cut, pid)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = qty, gross = gross,
      cut = cut, depositBack = 10, postingId = pid, char = char, house = "R-A" }
  end
  local function fail(char, id, name, t, kind, pid)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = 1, kind = kind,
      depositLost = 10, postingId = pid, char = char, house = "R-A" }
  end
  local P, pt = {}, {}
  for k = 1, 5 do
    pt[k] = d0 + 10 * 3600 + k * 60
    P[k] = post("A-R", 100, "Foo", pt[k], 1, 1000, k <= 3 and "sold" or (k == 4 and "expired" or "cancelled"))
  end
  for k = 1, 3 do sale("A-R", 100, "Foo", pt[k] + 1000 * k, 1, 1000, 50, P[k]) end
  fail("A-R", 100, "Foo", pt[4] + DAY, "expired", P[4])
  fail("A-R", 100, "Foo", pt[5] + DAY, "cancelled", P[5])
  local p6t = d0 + DAY + 14 * 3600 -- Tuesday 14:00, Bar
  local P6 = post("A-R", 200, "Bar", p6t, 1, 1000)
  local barSaleT = p6t + 200
  sale("A-R", 200, "Bar", barSaleT, 1, 1000, 50, P6)
  local p7t = d0 + 2 * DAY + 9 * 3600 -- Wednesday 09:00, Foo, relisted twice before
  local P7 = post("A-R", 100, "Foo", p7t, 1, 1000)
  sale("A-R", 100, "Foo", p7t + 500, 1, 800, 40, P7)
  sale("A-R", 100, "Foo", d0 + 3 * DAY, 2, 2000, 100, nil) -- imported: no posting, post time unknown
  local pB = post("B-R", 100, "Foo", d0 + 11 * 3600, 1, 500)
  sale("B-R", 100, "Foo", d0 + 11 * 3600 + 100, 1, 500, 25, pB)
  db.purchases[1] = { id = A.DB.NextId(), t = d0, itemID = 200, itemName = "Bar", qty = 1, price = 300, char = "A-R", house = "R-A" }
  db.purchases[2] = { id = A.DB.NextId(), t = d0, itemID = 300, itemName = "Baz", qty = 1, price = 100, char = "A-R", house = "R-A" }

  -- TimeToSell
  tts = SM.TimeToSell(db, "all", "A-R", NOW)
  eq(tts.sales, 6, "tts sales"); eq(tts.timed, 5, "tts timed"); eq(tts.unknown, 1, "tts unknown")
  near(tts.coverage, 5 / 6, "tts coverage"); eq(tts.avg, 1340, "tts avg"); eq(tts.median, 1000, "tts median")
  eq(tts.relists, 2, "tts relists"); eq(tts.salesAfterRelist, 1, "tts sales after relist")
  near(tts.avgRelists, 2 / 6, "tts avg relists")
  eq(tts.items[1].name, "Foo", "tts item order"); eq(tts.items[1].sales, 5, "tts foo sales")
  eq(tts.items[1].timed, 4, "tts foo timed"); eq(tts.items[1].relists, 2, "tts foo relists")
  eq(tts.items[1].median, 1500, "tts foo median"); eq(tts.items[2].avg, 200, "tts bar avg")
  eq(SM.TimeToSell(db, "all", nil, NOW).sales, 7, "tts all chars")
  eq(SM.TimeToSell(db, "all", "B-R", NOW).avg, 100, "tts char filter")
  local tagB = { tagMatch = function(r) return r.itemID == 200 end }
  local ttag = SM.TimeToSell(db, "all", nil, NOW, tagB)
  eq(ttag.sales, 1, "tts tag filter"); eq(ttag.avg, 200, "tts tag avg")
  -- range boundaries: start inclusive, stop exclusive; relists still look before the range
  eq(SM.TimeToSell(db, { start = barSaleT, stop = barSaleT + 1 }, "A-R", NOW).sales, 1, "tts range includes start")
  eq(SM.TimeToSell(db, { start = barSaleT - 10, stop = barSaleT }, "A-R", NOW).sales, 0, "tts range stop exclusive")
  local late = SM.TimeToSell(db, { start = p7t, stop = p7t + DAY }, "A-R", NOW)
  eq(late.sales, 2, "tts late range sales"); eq(late.relists, 2, "tts relists look before range")
  eq(SM.TimeToSell(db, "7d", "A-R", NOW).sales, 6, "tts 7d key")
  -- a local midday two days after the last fixture record: "today" holds nothing in any time zone
  eq(SM.TimeToSell(db, "today", "A-R", d0 + 5 * DAY + 12 * 3600).sales, 0, "tts today key")

  -- BestTimes
  bt = SM.BestTimes(db, "all", "A-R", NOW)
  local h10 = bt.hours[11]
  eq(h10.posts, 5, "hour 10 posts"); eq(h10.soldQty, 3, "hour 10 sold"); eq(h10.resolved, 4, "hour 10 resolved: sold + expired, the cancel left out")
  near(h10.saleRate, 0.75, "hour 10 rate: sold / (sold + expired)"); eq(h10.qualifies, true, "hour 10 qualifies")
  eq(bt.hours[15].posts, 1, "hour 14 posts"); near(bt.hours[15].saleRate, 1, "hour 14 rate"); eq(bt.hours[15].qualifies, false, "hour 14 too few posts")
  eq(bt.bestHour.index, 10, "best hour is the qualified one"); eq(bt.bestHour.label, "10:00", "best hour label")
  eq(bt.bestWeekday.label, "Mon", "best weekday"); eq(bt.weekdays[1].posts, 5, "mon posts")
  eq(bt.weekdays[2].qualifies, false, "tue does not qualify"); eq(bt.minPosts, 5, "min posts")
  eq(bt.unattributedSales, 1, "unattributed sales")
  eq(SM.BestTimes(db, "all", nil, NOW).hours[12].posts, 1, "bt all chars sees B post")
  eq(SM.BestTimes(db, "all", "B-R", NOW).bestHour, nil, "bt small sample has no best")
  eq(SM.BestTimes(db, "all", "A-R", NOW, tagB).hours[11].posts, 0, "bt tag filter")
  eq(SM.BestTimes(db, { start = d0 + 12 * 3600, stop = d0 + 20 * 3600 }, "A-R", NOW).hours[11].posts, 0, "bt range excludes")

  -- VsMarket
  local values = { [100] = 1000, [200] = 500 }
  vm = SM.VsMarket(db, "all", "A-R", NOW, nil, function(id) return values[id] end)
  eq(vm.priced, 6, "vm priced"); eq(vm.unpriced, 0, "vm unpriced"); near(vm.coverage, 1, "vm coverage")
  eq(vm.buckets[1].sales, 1, "vm below"); eq(vm.buckets[2].sales, 4, "vm near"); eq(vm.buckets[3].sales, 1, "vm above")
  near(vm.buckets[1].avgRatio, 0.8, "vm below avg ratio"); eq(vm.buckets[2].avgTimeToSell, 2000, "vm near avg time")
  eq(vm.buckets[2].failedQty, 1, "vm near failed: expiries only"); near(vm.buckets[2].saleRate, 5 / 6, "vm near sale rate")
  eq(vm.buckets[3].avgTimeToSell, 200, "vm above time"); near(vm.buckets[3].saleRate, 1, "vm above rate")
  vm = SM.VsMarket(db, "all", "A-R", NOW, nil, function(id) if id == 100 then error("boom") end return 500 end)
  eq(vm.priced, 1, "vm provider errors count as unpriced"); eq(vm.unpriced, 5, "vm unpriced after errors")
  vm = SM.VsMarket(db, "all", "A-R", NOW, nil, function() return 0 end)
  eq(vm.priced, 0, "vm zero value is no value")
  -- default provider: own candle close of the sale's day, only when Market.DayOf exists
  db.candles = { ["200"] = { [A.Market.DayOf(barSaleT)] = { o = 900, h = 1100, l = 900, c = 1000, n = 3 } } }
  vm = SM.VsMarket(db, "all", "A-R", NOW)
  eq(vm.priced, 1, "vm default candle priced"); eq(vm.buckets[2].sales, 1, "vm default candle ratio 1.0")
  local M = A.Market
  A.Market = nil
  vm = SM.VsMarket(db, "all", "A-R", NOW)
  eq(vm.priced, 0, "vm default without Market is unpriced")
  A.Market = M
  db.candles = {}

  -- Fees
  fe = SM.Fees(db, "all", "A-R", NOW)
  eq(fe.gross, 6800, "fees gross"); eq(fe.cut, 340, "fees cut"); eq(fe.depositLost, 20, "fees deposit lost")
  eq(fe.depositLostExpired, 10, "fees lost expired"); eq(fe.depositLostCancelled, 10, "fees lost cancelled")
  eq(fe.depositBack, 60, "fees deposit back"); eq(fe.depositPaid, 70, "fees deposit paid"); eq(fe.total, 360, "fees total")
  near(fe.cutPct, 0.05, "fees cut pct"); near(fe.depositLostPct, 20 / 6800, "fees lost pct")
  near(fe.totalPct, 360 / 6800, "fees total pct")
  eq(fe.depositOpen, -10, "fees open = paid - back - lost: below zero when refunds of earlier postings come in")
  eq(SM.Fees(db, "all", nil, NOW, tagB).cut, 50, "fees tag filter")
  eq(SM.Fees(db, { start = barSaleT, stop = barSaleT + 1 }, "A-R", NOW).gross, 1000, "fees range")

  -- Categories (item info stubbed through classOf and the Blizzard name functions)
  local function classOf(id)
    if id == 100 then return 2, 1 elseif id == 200 then return 7, 5 end
    return nil
  end
  GetItemClassInfo = function(c) return "Class" .. c end
  GetItemSubClassInfo = function(c, s) return "Sub" .. c .. ":" .. s end
  SM.ResetCache()
  local cats = SM.Categories(db, "all", "A-R", NOW, nil, classOf)
  eq(#cats.classes, 3, "categories count"); eq(cats.total, 6800, "categories total")
  eq(cats.classes[1].name, "Class2", "category name"); eq(cats.classes[1].gross, 5800, "category gross")
  eq(cats.classes[1].subs[1].name, "Sub2:1", "subcategory name"); eq(cats.classes[1].soldQty, 6, "category sold qty")
  eq(cats.classes[2].name, "Class7", "category 2"); eq(cats.classes[2].net, 950, "category net")
  eq(cats.classes[3].name, "Unknown", "unknown category"); eq(cats.classes[3].spent, 100, "unknown spent")
  eq(SM.Categories(db, "all", "A-R", NOW, nil, function() error("no item info") end).classes[1].name, "Unknown", "category pcall guard")
  eq(#SM.Categories(db, "all", nil, NOW, tagB, classOf).classes, 1, "categories tag filter")
  -- FAL-628: a sale with only a name (a mail sale has no item id) takes the category of the item id seen under that name
  do
    local qt = d0 + 4 * DAY
    local qp = post("A-R", 400, "Qux", qt - 3600, 1, 700, "sold") -- the posting that knows the id, outside the range below
    sale("A-R", nil, "Qux", qt, 1, 700, 35, nil)
    local qcats = SM.Categories(db, { start = qt - 60, stop = qt + 60 }, "A-R", NOW, nil, function(id) if id == 400 then return 7, 5 end end)
    eq(#qcats.classes, 1, "name-only sale: one category"); eq(qcats.classes[1].name, "Class7", "name-only sale: the category of its item id, not Unknown")
    db.sales[#db.sales] = nil; db.postings[qp] = nil
  end
  GetItemInfoInstant = function(id) return id, "t", "s", "e", 1, 2, 1 end
  SM.ResetCache()
  local c1, s1 = SM.ClassOf(100)
  eq(c1, 2, "ClassOf class"); eq(s1, 1, "ClassOf subclass")
  GetItemInfoInstant = function() error("nope") end
  SM.ResetCache()
  eq(SM.ClassOf(100), nil, "ClassOf survives errors")
  GetItemInfoInstant, GetItemClassInfo, GetItemSubClassInfo = nil, nil, nil
  SM.ResetCache()
  eq(SM.ClassName(2), "Unknown", "class name falls back"); eq(SM.SubClassName(2, 1), "Unknown", "subclass name falls back")
  eq(SM.ClassName(nil), "Unknown", "class name without id")

  -- PerCharacter
  local pc = SM.PerCharacter(db, "all", nil, NOW)
  eq(#pc, 2, "chars"); eq(pc[1].name, "A-R", "top char"); eq(pc[1].gross, 6800, "char gross")
  eq(pc[1].soldCount, 6, "char sale count"); eq(pc[1].avgSale, 1133, "char avg sale"); eq(pc[1].posts, 7, "char posts")
  eq(pc[1].expiredCount, 1, "char expired"); eq(pc[1].cancelledCount, 1, "char cancelled")
  eq(pc[2].name, "B-R", "second char")
  eq(#SM.PerCharacter(db, "all", "B-R", NOW), 1, "char filter")
  eq(#SM.PerCharacter(db, "all", nil, NOW, tagB), 1, "char tag filter")
  eq(#SM.PerCharacter(db, { start = d0 + DAY * 3, stop = d0 + DAY * 4 }, nil, NOW), 1, "char range")

  -- ItemsByProfitPerDay: Foo has no cost (net), Bar has a known cost (300)
  pd = SM.ItemsByProfitPerDay(db, "30d", "A-R", NOW, nil, 1)
  eq(pd.count, 2, "ranked items"); eq(pd.best[1].name, "Foo", "best item"); eq(pd.best[1].value, 5490, "best value")
  eq(pd.best[1].costKnown, false, "foo cost unknown"); eq(pd.worst[1].name, "Bar", "worst item")
  eq(pd.worst[1].value, 650, "worst value uses profit"); eq(pd.worst[1].costKnown, true, "bar cost known")
  near(pd.best[1].days, 30, "days from range start"); near(pd.best[1].perDay, 5490 / 30, "per day")
  pd = SM.ItemsByProfitPerDay(db, "30d", "A-R", NOW, nil, 5)
  eq(#pd.best, 2, "best capped by items"); eq(#pd.worst, 0, "worst never repeats best")
  pd = SM.ItemsByProfitPerDay(db, "all", "A-R", NOW, nil, 1)
  eq(pd.best[1].days > 1, true, "all time days from first record")
  eq(SM.ItemsByProfitPerDay(db, "all", nil, NOW, tagB, 3).count, 1, "ranked tag filter")
  eq(SM.ItemsByProfitPerDay(db, { start = barSaleT, stop = barSaleT + 1 }, "A-R", NOW, nil, 3).count, 1, "ranked range")
  near(SM.ItemsByProfitPerDay(db, { start = barSaleT, stop = barSaleT + 1 }, "A-R", NOW, nil, 3).best[1].days, 1, "days at least one")

  -- Overview
  local op = post("A-R", 100, "Foo", NOW - 3600, 2, 100, "open")
  db.postings[op].remaining = 2
  ov = SM.Overview(db, "all", "A-R", NOW)
  eq(ov.empty, false, "overview not empty"); eq(ov.gross, 6800, "ov gross"); eq(ov.soldCount, 6, "ov sold count")
  eq(ov.soldQty, 7, "ov units"); eq(ov.avgSale, 1133, "ov avg sale"); eq(ov.avgUnit, 971, "ov avg unit")
  eq(ov.uniqueItemsSold, 2, "ov unique items"); eq(ov.depositLost, 20, "ov deposits lost")
  eq(ov.expiredCount, 1, "ov expired"); eq(ov.cancelledCount, 1, "ov cancelled")
  eq(ov.avgTimeToSell, 1340, "ov avg time"); eq(ov.medianTimeToSell, 1000, "ov median time")
  near(ov.timeCoverage, 5 / 6, "ov time coverage")
  eq(ov.bestItem.name, "Foo", "ov best item"); eq(ov.worstItem.name, "Bar", "ov worst item")
  eq(ov.activeListings.count, 1, "ov active listings"); eq(ov.activeListings.qty, 2, "ov listed units")
  eq(ov.bestPostHour and ov.bestPostHour.index, 10, "ov best post hour")
  eq(ov.peakSaleWeekday ~= nil, true, "ov peak weekday"); eq(ov.chars, 1, "ov chars")
  eq(ov.topChar.name, "A-R", "ov top char"); near(ov.cutPct, 0.05, "ov cut pct")
  eq(ov.biggestSale.gross, 2000, "ov biggest sale")
  local st = A.Stats.Compute(db, "all", "A-R", NOW)
  eq(SM.Overview(db, "all", "A-R", NOW, nil, st).net, st.money.net, "ov reuses a given stats result")

  -- ## FAL-383: a range with other gold but no AH record shows Money and Overview (their all-gold numbers)
  local ST = A.Stats
  fresh()
  db = A.DB.Get()
  db.other[1] = { id = A.DB.NextId(), t = NOW - DAY, char = "A-R", kind = "quest", amount = 5000, source = "Quest" }
  db.other[2] = { id = A.DB.NextId(), t = NOW - 40 * DAY, char = "B-R", kind = "loot", amount = 700, source = "Loot" }
  A.Data.Changed()
  local g = A.Stats.Compute(db, "7d", nil, NOW)
  eq(g.empty, true, "no AH record: the range is empty for the AH sections")
  eq(ST.Shows("money", g), true, "Money shows the range's other gold"); eq(ST.Shows("overview", g), true, "Overview too")
  eq(SM.GoldFlow(db, "7d", nil, NOW).total.net, 5000, "the gold Money shows")
  eq(ST.Shows("fees", g), false, "an AH-only section shows Nothing recorded")
  eq(ST.Shows("capital", g), true, "Capital (the stock held now) shows anyway")
  local none = A.Stats.Compute(db, "7d", "B-R", NOW)
  eq(ST.Shows("money", none), false, "a character without gold in the range: Nothing recorded")
  eq(ST.Shows("money", A.Stats.Compute(db, "all", "B-R", NOW)), true, "its older loot in a longer range")
  eq(ST.Shows("money", A.Stats.Compute(db, "7d", nil, NOW, { realm = "Hardcore" })), true, "other gold has no house: kept on every realm")

  -- ## FAL-630: relists are counted per sale from the item's sorted failure times, the same numbers as walking every failure
  fresh()
  db = A.DB.Get()
  local base = NOW - 100 * DAY
  local function addSale(name, t)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = 900, itemName = name, qty = 1, gross = 100, cut = 5,
      depositBack = 0, char = "A-R", house = "R-A" }
  end
  local function addFail(name, t)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = 900, itemName = name, qty = 1, kind = "expired",
      depositLost = 1, char = "A-R", house = "R-A" }
  end
  -- the old algorithm: every failure of the item against every sale
  local function walked(name)
    local sales, fails = {}, {}
    for _, r in ipairs(db.sales) do if r.itemName == name then sales[#sales + 1] = r end end
    for _, r in ipairs(db.failures) do if r.itemName == name then fails[#fails + 1] = r end end
    table.sort(sales, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
    local total, after = 0, 0
    for i, sl in ipairs(sales) do
      local prev, n = sales[i - 1], 0
      for _, f in ipairs(fails) do
        if f.t < sl.t and (not prev or f.t > prev.t) then n = n + 1 end
      end
      total = total + n
      if n > 0 then after = after + 1 end
    end
    return total, after
  end
  local function relistsOf(R, name)
    for _, it in ipairs(R.items) do if it.name == name then return it.relists end end
  end
  -- ties and failures before / after every sale, counts worked out by hand: 50 and 150 before 100 / 200, the failure
  -- equal to a sale's time is not between, nothing between two sales of the same second, 250 before 300, 350 after all
  for _, t in ipairs({ 100, 200, 200, 300 }) do addSale("Edge", base + t) end
  for _, t in ipairs({ 50, 100, 150, 200, 200, 250, 350 }) do addFail("Edge", base + t) end
  A.Data.Changed()
  local edge = SM.TimeToSell(db, "all", nil, NOW)
  eq(relistsOf(edge, "Edge"), 3, "relists: ties and failures outside the sales")
  eq(edge.relists, 3, "relists total"); eq(edge.salesAfterRelist, 3, "sales after a relist")
  eq(walked("Edge"), 3, "the hand count is the walked count")
  -- no failure at all, and failures only after the only sale
  addSale("Quiet", base + 10)
  addSale("Late", base + 10); addFail("Late", base + 20); addFail("Late", base + 10)
  addSale("Early", base + 10); addFail("Early", base + 5)
  A.Data.Changed()
  local more = SM.TimeToSell(db, "all", nil, NOW)
  eq(relistsOf(more, "Quiet"), 0, "no failures: no relists"); eq(relistsOf(more, "Late"), 0, "failures at or after the sale")
  eq(relistsOf(more, "Early"), 1, "a failure before the first sale")
  -- many sales and failures on few distinct seconds against the walked count, whole history and a range
  fresh()
  db = A.DB.Get()
  local seed = 12345
  local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
  for _ = 1, 150 do addSale("Mix", base + rnd(60)); addFail("Mix", base + rnd(60)) end
  A.Data.Changed()
  local wantTotal, wantAfter = walked("Mix")
  local mix = SM.TimeToSell(db, "all", nil, NOW)
  eq(mix.relists, wantTotal, "relists match the walked count"); eq(mix.salesAfterRelist, wantAfter, "sales after a relist match")
  -- one item with 4000 sales and 4000 expiries: a lookup per sale, not a walk of every failure (1 s before)
  fresh()
  db = A.DB.Get()
  for i = 1, 4000 do addSale("Bulk", base + i * 60); addFail("Bulk", base + i * 60 + 30) end
  A.Data.Changed()
  local c0 = os.clock()
  local bulk = SM.TimeToSell(db, "all", nil, NOW)
  local took = os.clock() - c0
  eq(bulk.relists, 3999, "bulk relists: one expiry between each pair of sales, none before the first")
  eq(bulk.sales, 4000, "bulk sales")
  eq(took < 0.25, true, "4000 sales and 4000 expiries take far less than the 1 s of walking every failure (took " .. took .. " s)")

  -- Overview takes the TimeToSell result the page already has, and computes its own without one
  eq(SM.Overview(db, "all", nil, NOW, nil, nil, nil, { avg = 7, median = 8, coverage = 0.5, avgRelists = 2 }).avgTimeToSell, 7,
    "ov uses a given time-to-sell result")
  near(SM.Overview(db, "all", nil, NOW).avgRelists, 3999 / 4000, "ov computes its own time to sell")
end

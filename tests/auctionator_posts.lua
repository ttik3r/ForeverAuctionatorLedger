-- Tests for Source/Import/AuctionatorPosts.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
-- Synthetic data only; the shape is Auctionator's AUCTIONATOR_POSTING_HISTORY.
return function(A, eq, fresh, NOW)
  local P, Q, SM = A.AuctionatorPosts, A.Query, A.StatsMore
  local function hist()
    return {
      ["1210"] = { { price = 350, quantity = 1, time = NOW - 5000 }, { price = 379, quantity = 2, time = NOW - 4000 } },
      ["3464"] = { { price = 24, quantity = 200, time = NOW - 3000 }, { price = 24, quantity = 200, time = NOW - 3000 } }, -- identical twins
      ["gr:5555:of the Boar"] = { { price = 1000, quantity = 1, time = NOW - 2000 } },
      ["p:123"] = { { price = 5, quantity = 1, time = NOW - 100 }, { price = 6, quantity = 1, time = NOW - 90 } }, -- pet: unusable
      ["7777"] = { { price = 10, quantity = 1, time = NOW - 80 }, { price = "x", quantity = 1, time = NOW }, { quantity = 1 } }, -- 1 ok, 2 bad
      ["__dbversion"] = 2,
    }
  end
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

  -- key parsing
  eq(P.ParseKey("1210"), 1210, "ap key plain"); eq(P.ParseKey("gr:5555:of the Boar"), 5555, "ap key gr")
  eq(P.ParseKey("g:42"), 42, "ap key g"); eq(P.ParseKey("i:42:0:1"), 42, "ap key i"); eq(P.ParseKey("item:42:::"), 42, "ap key item")
  eq(P.ParseKey("p:123"), nil, "ap key pet"); eq(P.ParseKey("junk"), nil, "ap key junk"); eq(P.ParseKey("0"), nil, "ap key zero")

  -- availability
  fresh()
  AUCTIONATOR_POSTING_HISTORY = nil
  eq((P.Available()), false, "ap unavailable without table")
  AUCTIONATOR_POSTING_HISTORY = {}
  eq((P.Available()), true, "ap available")
  AUCTIONATOR_POSTING_HISTORY = nil

  -- mapping: counts and record shape
  fresh()
  local plan = P.Map(hist())
  eq(plan.stats.postings, 6, "ap map posts"); eq(plan.stats.invalid, 4, "ap map unusable (2 pet + 2 bad)"); eq(plan.stats.dup, 0, "ap map dup")
  local r = plan.postings[1]
  eq(r.imported, "auctionator", "ap flag"); eq(r.src, "auctionator", "ap src"); eq(r.state, "imported", "ap state")
  eq(r.char, P.CHAR, "ap neutral char"); eq(r.deposit, nil, "ap no deposit"); eq(r.remaining, 0, "ap remaining 0")
  eq(r.itemID, 1210, "ap item id"); eq(r.qty, 1, "ap qty"); eq(r.unit, 350, "ap unit"); eq(r.t, NOW - 5000, "ap time")
  eq(count(AHLEDGER_DB.postings), 0, "ap map writes nothing")

  -- import, summary counts, re-import
  fresh()
  local said = {}
  local oldPrint = A.Print
  A.Print = function(m) said[#said + 1] = m end
  P.Import(hist())
  eq(count(AHLEDGER_DB.postings), 6, "ap imported posts stored")
  eq(said[#said], "Auctionator posting history import done: 6 posts added, 0 already present, 4 unusable.", "ap summary")
  eq(AHLEDGER_DB.imports[1].source, "auctionator", "ap logged")
  P.Import(hist())
  eq(count(AHLEDGER_DB.postings), 6, "ap re-import adds nothing")
  eq(said[#said], "Auctionator posting history import done: 0 posts added, 6 already present, 4 unusable.", "ap re-import summary")
  eq(#AHLEDGER_DB.imports, 1, "ap re-import logs nothing")
  -- a grown history only adds the new post
  local h2 = hist(); table.insert(h2["1210"], { price = 400, quantity = 1, time = NOW - 10 })
  P.Import(h2)
  eq(count(AHLEDGER_DB.postings), 7, "ap new post added on re-import")
  A.Print = oldPrint

  -- undo
  fresh()
  A.Match.RecordSale({ itemName = "Native", qty = 1, gross = 5, cut = 0, depositBack = 0, t = NOW - 100 })
  P.Import(hist())
  eq(A.ImportLog.Describe(A.ImportLog.Last(AHLEDGER_DB)):find("Auctionator, 6 records", 1, true) ~= nil, true, "ap log text")
  local c = A.ImportLog.Undo(AHLEDGER_DB)
  eq(c.postings, 6, "ap undo removed"); eq(count(AHLEDGER_DB.postings), 0, "ap undo empties"); eq(#AHLEDGER_DB.sales, 1, "ap undo keeps native")
  eq(count(AHLEDGER_DB.importedKeys), 0, "ap undo forgets keys")
  P.Import(hist()); eq(count(AHLEDGER_DB.postings), 6, "ap re-import after undo")
  A.Archive.Run(AHLEDGER_DB, 1, NOW + 400 * 86400)
  eq(count(AHLEDGER_DB.postings), 0, "ap archived for the test")
  A.ImportLog.Undo(AHLEDGER_DB)
  local left = 0
  for _, m in pairs(AHLEDGER_DB.archive or {}) do left = left + count(m.postings) end
  eq(left, 0, "ap undo reaches the archive")

  -- dedupe against our own posts: same item, within a minute, same qty and unit
  fresh()
  local function own(id, t, qty, unit)
    local rec = { itemID = id, itemName = "I" .. id, qty = qty, unit = unit, remaining = qty, state = "open", duration = 3, deposit = 5 }
    A.DB.Stamp(rec, t); AHLEDGER_DB.postings[rec.id] = rec
  end
  own(1210, NOW - 5000 + 30, 1, 350)   -- 30 s off: same post
  own(3464, NOW - 3000, 200, 25)       -- unit differs: not the same
  own(5555, NOW - 2000 - 90, 1, 1000)  -- 90 s off: not the same
  own(7777, NOW - 80, 2, 10)           -- qty differs: not the same
  local p3 = P.Map(hist())
  eq(p3.stats.native, 1, "ap native dedupe"); eq(p3.stats.postings, 5, "ap rest kept")
  -- an own post absorbs at most one imported post
  fresh()
  own(3464, NOW - 3000, 200, 24)
  eq(P.Map(hist()).stats.native, 1, "ap own absorbs one of two twins"); eq(P.Map(hist()).stats.postings, 5, "ap other twin kept")

  -- exclusion from outcome statistics ------------------------------------------------
  fresh()
  local db = AHLEDGER_DB
  local function mk(t) return t end
  -- own history: one sold post (qty 10), one expired (qty 10), one open
  db.postings[1] = { id = 1, itemID = 100, itemName = "Foo", t = NOW - 9 * 3600, unit = 100, qty = 10, remaining = 0, state = "sold", char = "A-R", house = "H", duration = 3, deposit = 4 }
  db.postings[2] = { id = 2, itemID = 100, itemName = "Foo", t = NOW - 8 * 3600, unit = 200, qty = 10, remaining = 0, state = "expired", char = "A-R", house = "H", duration = 3, deposit = 4 }
  db.sales[1] = { id = 1, t = NOW - 8 * 3600, qty = 10, gross = 1000, cut = 50, depositBack = 4, itemID = 100, itemName = "Foo", postingId = 1, char = "A-R", house = "H" }
  db.failures[1] = { id = 1, t = NOW - 5 * 3600, qty = 10, kind = "expired", itemID = 100, itemName = "Foo", postingId = 2, char = "A-R", house = "H", depositLost = 4 }
  db.postings[3] = { id = 3, itemID = 100, itemName = "Foo", t = NOW - 3600, unit = 150, qty = 5, remaining = 5, state = "open", char = "A-R", house = "H", duration = 3 }
  db.nextId = 10
  A.Data.Changed()
  local before = {
    T = Q.Totals(db, "all", nil, NOW), St = A.Stats.Compute(db, "all", nil, NOW), bt = SM.BestTimes(db, "all", nil, NOW),
    tts = SM.TimeToSell(db, "all", nil, NOW), ol = Q.OpenListings(db, NOW), lq = Q.ListedQty(db, NOW),
    ev = #Q.Activity(db, "all", nil, NOW), chars = #Q.Chars(db), houses = #Q.Houses(db),
    net = #A.Market.NetSeries(db, nil, NOW), items = Q.Items(db, "all", nil, NOW)[1], bc = A.Inventory.ListedByChar(db, NOW),
    pc = SM.PerCharacter(db, "all", nil, NOW)[1],
  }
  -- imported posts: one closed-looking, one with a stray state = "open" and a long duration
  P.Import({ ["100"] = { { price = 5, quantity = 50, time = NOW - 7 * 3600 }, { price = 6, quantity = 50, time = NOW - 3600 } },
    ["999"] = { { price = 7, quantity = 3, time = NOW - 100 } } })
  eq(count(db.postings), 6, "ap excl setup")
  for _, p in pairs(db.postings) do
    if p.imported == "auctionator" and p.itemID == 100 and p.t == NOW - 3600 then p.state = "open"; p.duration = 3; p.remaining = p.qty end
  end
  A.Data.Changed()
  local T = Q.Totals(db, "all", nil, NOW)
  eq(T.postCount, before.T.postCount, "ap excl postCount"); eq(T.saleRate, before.T.saleRate, "ap excl sale rate")
  eq(T.saleRate, 0.5, "ap sale rate still 10/20"); eq(T.expiredQty, 10, "ap excl expired qty"); eq(T.cancelledQty, 0, "ap excl cancelled")
  eq(T.depositPaid, before.T.depositPaid, "ap excl deposit paid")
  local St = A.Stats.Compute(db, "all", nil, NOW)
  eq(St.listings.posts, before.St.listings.posts, "ap excl stats posts"); eq(St.listings.postUnits, before.St.listings.postUnits, "ap excl stats post units")
  eq(St.listings.saleRate, before.St.listings.saleRate, "ap excl stats sale rate"); eq(St.listings.expiryRate, before.St.listings.expiryRate, "ap excl expiry rate")
  eq(St.listings.avgTimeToSell, before.St.listings.avgTimeToSell, "ap excl avg time to sell")
  local bt = SM.BestTimes(db, "all", nil, NOW)
  local bp, ap = 0, 0
  for _, b in ipairs(bt.hours) do bp = bp + b.posts end
  for _, b in ipairs(before.bt.hours) do ap = ap + b.posts end
  eq(bp, ap, "ap excl best-times posts"); eq(bt.unattributedSales, before.bt.unattributedSales, "ap excl best-times unattributed")
  local tts = SM.TimeToSell(db, "all", nil, NOW)
  eq(tts.timed, before.tts.timed, "ap excl tts timed"); eq(tts.avg, before.tts.avg, "ap excl tts avg"); eq(tts.unknown, before.tts.unknown, "ap excl tts unknown")
  local ol = Q.OpenListings(db, NOW)
  eq(ol.count, before.ol.count, "ap excl open count"); eq(ol.gold, before.ol.gold, "ap excl open gold"); eq(ol.qty, before.ol.qty, "ap excl open qty")
  eq(Q.ListedQty(db, NOW).byID[100], before.lq.byID[100], "ap excl listed qty"); eq(Q.ListedQty(db, NOW).byID[999], nil, "ap excl listed new item")
  eq(A.Inventory.ListedByChar(db, NOW)[P.CHAR], nil, "ap excl listed by char")
  eq(#Q.Activity(db, "all", nil, NOW), before.ev, "ap excl activity posted"); eq(#Q.Chars(db), before.chars, "ap excl chars"); eq(#Q.Houses(db), before.houses, "ap excl houses")
  eq(#A.Market.NetSeries(db, nil, NOW), before.net, "ap excl net series")
  local it = Q.Items(db, "all", nil, NOW)[1]
  eq(it.saleRate, before.items.saleRate, "ap excl items sale rate"); eq(it.expiredQty, before.items.expiredQty, "ap excl items expired")
  eq(SM.PerCharacter(db, "all", nil, NOW)[1].posts, before.pc.posts, "ap excl per character posts")
  eq(#SM.PerCharacter(db, "all", nil, NOW), 1, "ap excl per character rows")
  -- ...and with a character filter and a real sale rate through the item stats / API
  A.ItemStats.Invalidate()
  eq(A.ItemStats.Compute(db, { itemID = 100, name = "Foo" }, nil).rate, 0.5, "ap excl item stats rate")
  eq(A.API.v1.GetSaleRate(100), 0.5, "ap excl api sale rate")

  -- inclusion: posting price history, post hints, item list, icon lookup ---------------
  A.ItemStats.Invalidate()
  local hint = A.ItemStats.Hint(db, { itemID = 100, name = "Foo" }, NOW)
  eq(hint.posted.n, 5, "ap hint posted count includes imported"); eq(hint.posted.low, 5, "ap hint posted low"); eq(hint.posted.high, 200, "ap hint posted high")
  eq(hint.price, 100, "ap hint sell price unchanged"); eq(hint.n, 1, "ap hint sales unchanged")
  eq(hint.atOrBelow.units, 10, "ap hint tiers ignore imported"); eq(hint.above.units, 10, "ap hint tiers above ignore imported")
  A.ItemStats.Invalidate()
  eq(A.API.v1.GetPostHint(100).posted.n, 5, "ap api hint posted")
  local map = A.Market.OurItems(db, NOW)
  eq(map["999"] ~= nil, true, "ap item known to the market list")
  -- pure PostHint: imported posts add to price history only
  local plain = { { id = 1, t = 1, unit = 100, qty = 5, state = "sold" },
    { id = 2, t = 2, unit = 40, qty = 9, state = "imported", imported = "auctionator" } }
  local h3 = A.ItemStats.PostHint({ { id = 1, t = 3600, qty = 5, gross = 500, postingId = 1 } }, {}, plain)
  eq(h3.posted.n, 2, "ap PostHint posted n"); eq(h3.posted.low, 40, "ap PostHint posted low")
  eq(h3.atOrBelow.units, 5, "ap PostHint tier units"); eq(h3.atOrBelow.rate, 1, "ap PostHint tier rate")
  A.ItemStats.Invalidate(); fresh()
end

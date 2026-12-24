-- Regression checks for the query indexes and caches (docs/design.md, "Caching"). Loaded by
-- tests/run.lua: dofile(...)(A, eq, fresh, NOW). No wall-clock times: every record is a proxy that
-- counts field reads, so "does not scan old records" and "does not grow with items x records" are
-- asserted as counts on scaled data. The full-size timings live in scripts/bench.lua.
return function(A, eq, fresh, NOW)
  local Q, M, IS, DAY = A.Query, A.Market, A.ItemStats, 86400
  local reads = 0
  local function counted(rec)
    return setmetatable({}, { __index = function(_, k) reads = reads + 1; return rec[k] end })
  end

  -- n items; 20n sales, 5n purchases, 5n failures, 10n postings spread over `days` days, time-sorted.
  local function build(n, days)
    fresh()
    local db = A.DB.Get()
    local span = days * DAY
    local function spread(i, count) return NOW - span + math.floor(i * (span - 100) / count) end
    local function item(i) local k = (i * 7919) % n + 1; return 1000 + k, "Item " .. k end
    local function rec(i, count, extra)
      local id, name = item(i)
      local r = { id = A.DB.NextId(), t = spread(i, count), char = "Hero-Realm", house = "Realm-Alliance", itemID = id,
        itemName = name, link = "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r", qty = 1 + i % 5 }
      for k, v in pairs(extra) do r[k] = v end
      return counted(r)
    end
    for i = 1, 20 * n do db.sales[#db.sales + 1] = rec(i, 20 * n, { gross = 100 + i, cut = 5, depositBack = 2, postingId = nil }) end
    for i = 1, 5 * n do db.purchases[#db.purchases + 1] = rec(i, 5 * n, { price = 50 + i, unit = 10 }) end
    for i = 1, 5 * n do db.failures[#db.failures + 1] = rec(i, 5 * n, { kind = i % 2 == 0 and "expired" or "cancelled", depositLost = 3 }) end
    for i = 1, 10 * n do
      local state = i > 10 * n - 20 and "open" or (i % 3 == 0 and "expired" or "sold")
      local p = rec(i, 10 * n, { unit = 100 + i, deposit = 4, duration = 3, remaining = 1, state = state })
      db.postings[rawget(p, "id") or p.id] = p
    end
    A.Data.Changed()
    return db
  end

  local function measure(fn) reads = 0; fn(); return reads end

  -- ## Q.Items: per-item work follows the item's own records, not the whole history
  local small, big = build(60, 30), nil
  local r1 = measure(function() Q.Items(small, "all", nil, NOW, nil) end)
  big = build(120, 30)
  local r2 = measure(function() Q.Items(big, "all", nil, NOW, nil) end)
  -- items x2 and records x2: a scan per item would read 4x as much, an index about 2x
  eq(r2 / r1 < 2.6, true, "Q.Items reads scale linearly with history (ratio " .. string.format("%.2f", r2 / r1) .. ")")

  -- cost basis from the purchase index equals the brute-force average of the item's purchases
  do
    local rows = Q.Items(big, "all", nil, NOW, nil)
    local ok, checked = true, 0
    for _, row in ipairs(rows) do
      local qty, spent = 0, 0
      for _, p in ipairs(big.purchases) do
        if p.itemID == row.itemID then qty = qty + p.qty; spent = spent + p.price end
      end
      local want = qty > 0 and math.floor(spent / qty) or nil
      if row.avgCost ~= want then ok = false end
      checked = checked + 1
    end
    eq(ok, true, "cost basis equals the brute-force purchase average"); eq(checked, 120, "one row per item")
  end

  -- ## Tags.Totals: one pass for every tag, the same numbers as one Query run per tag (FAL-254)
  do
    local db = build(60, 30)
    local Tg = A.Tags
    local function tagged(name, from, to, byName)
      Tg.Create(db, name)
      for k = from, to do Tg.Set(db, name, byName and { itemName = "Item " .. k } or { itemID = 1000 + k, itemName = "Item " .. k }, true) end
    end
    tagged("Alpha", 1, 10); tagged("Beta", 5, 20); tagged("Gamma", 50, 60); tagged("Names", 30, 33, true); Tg.Create(db, "Empty")
    A.Cost.SetOverride(db, { itemID = 1003, name = "Item 3" }, 7)
    local function brute(range, char, extra)
      local out = {}
      for _, tag in ipairs(Tg.List(db)) do
        local ex = {}
        for k, v in pairs(extra or {}) do ex[k] = v end
        ex.tagMatch = Tg.Matcher(db, tag)
        local T, rows = Q.Totals(db, range, char, NOW, ex), Q.Items(db, range, char, NOW, ex)
        local profit, known = 0, 0
        for _, it in ipairs(rows) do if it.profit then profit = profit + it.profit; known = known + 1 end end
        out[tag] = { items = #rows, gross = T.gross, net = T.net, profit = profit, profitItems = known, soldQty = T.soldQty, saleRate = T.saleRate }
      end
      return out
    end
    for _, case in ipairs({ { "all", nil, nil }, { "7d", nil, nil }, { "30d", "Hero-Realm", { realm = "Realm" } }, { "all", nil, { search = "item 1" } } }) do
      local want, got = brute(case[1], case[2], case[3]), Tg.Totals(db, case[1], case[2], NOW, case[3])
      eq(#got, 5, "one total per tag (" .. case[1] .. ")")
      for _, row in ipairs(got) do
        local w = want[row.name]
        local same = w ~= nil
        for _, k in ipairs({ "items", "gross", "net", "profit", "profitItems", "soldQty", "saleRate" }) do
          if same and row[k] ~= w[k] then same = false; print("  " .. row.name .. "." .. k .. ": " .. tostring(row[k]) .. " vs " .. tostring(w[k])) end
        end
        eq(same, true, "tag " .. row.name .. " totals equal a Query run for it (" .. case[1] .. ")")
      end
    end
    -- a tagMatch the caller passes does not narrow the per-tag totals (as before)
    local alone = Tg.Totals(db, "all", nil, NOW, { tagMatch = function() return false end })
    eq(alone[1].gross, Tg.Totals(db, "all", nil, NOW, nil)[1].gross, "a caller's tagMatch is ignored")
    -- reads follow the records, not records x tags
    Tg.Totals(db, "all", nil, NOW, nil)
    local one = build(60, 30)
    Tg.Create(one, "Alpha"); for k = 1, 10 do Tg.Set(one, "Alpha", { itemID = 1000 + k }, true) end
    local r1 = measure(function() Tg.Totals(one, "all", nil, NOW, nil) end)
    local many = build(60, 30)
    for t = 1, 6 do
      Tg.Create(many, "T" .. t); for k = 1, 10 do Tg.Set(many, "T" .. t, { itemID = 1000 + k + t }, true) end
    end
    local r6 = measure(function() Tg.Totals(many, "all", nil, NOW, nil) end)
    eq(r6 < r1 * 2, true, "Tags.Totals reads for 6 tags stay near the reads for 1 (" .. r1 .. " vs " .. r6 .. ")")
  end

  -- ## Stats.Compute: the daily net comes from the filtered lists (one date() per record), sums to Totals.net, and the
  -- result is computed once per data version and view (FAL-254)
  do
    local db = build(60, 30)
    -- a cancel with a fee, an expiry and a spread of days, so every kind of event lands in the day buckets
    db.failures[#db.failures + 1] = A.Query and { id = A.DB.NextId(), t = NOW - 100, char = "Hero-Realm", house = "Realm-Alliance", itemID = 1001, itemName = "Item 1", qty = 1, kind = "cancelled", depositLost = 5, fee = 17 }
    A.Data.Changed()
    local events, days = Q.Activity(db, "all", nil, NOW, nil), {}
    local order = {}
    for _, e in ipairs(events) do
      local key = date("%Y-%m-%d", e.t or 0)
      local d = days[key]
      if not d then d = { date = key, net = 0, events = 0 }; days[key] = d; order[#order + 1] = d end
      d.net = d.net + (e.amount or 0); d.events = d.events + 1
    end
    table.sort(order, function(a, b) return a.date < b.date end)
    local best, worst, busiest
    for _, d in ipairs(order) do
      if not best or d.net > best.net then best = d end
      if not worst or d.net < worst.net then worst = d end
      if not busiest or d.events > busiest.events then busiest = d end
    end
    local realDate, dateCalls = date, 0
    date = function(...) dateCalls = dateCalls + 1; return realDate(...) end
    local ok, R = pcall(A.Stats.Compute, db, "all", nil, NOW, nil)
    date = realDate
    assert(ok, R)
    eq(R.money.activeDays, #order, "active days equal the activity feed's days")
    eq(R.money.bestDay.date .. R.money.bestDay.net, best.date .. best.net, "best day equals the activity feed's")
    eq(R.money.worstDay.date .. R.money.worstDay.net, worst.date .. worst.net, "worst day equals the activity feed's")
    eq(R.records.busiestDay.date .. R.records.busiestDay.events, busiest.date .. busiest.events, "busiest day equals the activity feed's")
    local sum = 0
    for _, d in ipairs(order) do sum = sum + d.net end
    eq(sum, R.totals.net, "the daily net adds up to Totals.net")
    eq(R.money.avgNetPerDay, math.floor(R.totals.net / #order), "average net per active day")
    local records = #db.sales + #Q.PostingList(db) + #db.failures + #db.purchases
    eq(dateCalls <= records + 1, true, "Compute calls date() once per record, plus the biggest sale (" .. dateCalls .. " for " .. records .. ")")
    -- memo: the second call reads nothing, a data change recomputes
    local first = A.Stats.Cached(db, "all", nil, NOW, nil)
    eq(rawequal(first, A.Stats.Cached(db, "all", nil, NOW, nil)), true, "Stats.Cached returns the same result within a data version")
    eq(measure(function() A.Stats.Cached(db, "all", nil, NOW, nil) end), 0, "a Stats.Cached hit reads no record")
    eq(rawequal(first, A.Stats.Cached(db, "7d", nil, NOW, nil)), false, "another range is another view")
    eq(rawequal(A.Stats.Scratch(db, "all", nil, NOW, nil), A.Stats.Scratch(db, "all", nil, NOW, nil)), true, "the page scratch table is shared within a view")
    A.Data.Changed()
    eq(rawequal(first, A.Stats.Cached(db, "all", nil, NOW, nil)), false, "a data change recomputes Stats.Cached")
    -- price-derived sections follow the price data: a scan or recorded candle (History.Stamp) starts a new result
    local again, scratch = A.Stats.Cached(db, "all", nil, NOW, nil), A.Stats.Scratch(db, "all", nil, NOW, nil)
    eq(rawequal(again, A.Stats.Cached(db, "all", nil, NOW, nil)), true, "Stats.Cached holds without a price update")
    A.History.Bump()
    eq(rawequal(again, A.Stats.Cached(db, "all", nil, NOW, nil)), false, "a price update recomputes Stats.Cached")
    eq(rawequal(scratch, A.Stats.Scratch(db, "all", nil, NOW, nil)), false, "a price update starts a new page scratch table")
    -- the hour moves relative ranges; one view holds one result, not one per hour
    local hourOld = A.Stats.Cached(db, "7d", nil, NOW, nil)
    local hourNew = A.Stats.Cached(db, "7d", nil, NOW + 3600, nil)
    eq(rawequal(hourOld, hourNew), false, "a new hour recomputes a rolling range")
  end

  -- ## Tooltip: an item's last trades read its own records (the item index), not the whole history
  do
    local function one(n)
      local db = build(n, 30)
      IS.LastTrades(db, { itemID = 1001 }, NOW) -- builds the index
      IS.Invalidate()
      return measure(function() IS.LastTrades(db, { itemID = 1002 }, NOW) end)
    end
    local a, b = one(60), one(120)
    eq(a > 0 and b <= a * 1.3, true, "LastTrades reads follow the item's records, not the history (" .. a .. " vs " .. b .. ")")
  end

  -- ## Activity with a limit: the newest rows, without turning old records into events
  local db = build(60, 30)
  local full = Q.Activity(db, "all", nil, NOW)
  local lim = Q.Activity(db, "all", nil, NOW, nil, 25)
  eq(#lim, 25, "limited feed length")
  local same = true
  for i = 1, 25 do if lim[i].id ~= full[i].id or lim[i].kind ~= full[i].kind then same = false end end
  eq(same, true, "limited feed is the head of the full feed")
  local a1 = measure(function() Q.Activity(db, "all", nil, NOW, nil, 25) end)
  local bigdb = build(240, 30)
  Q.Activity(bigdb, "all", nil, NOW, nil, 25) -- warm the sort checks
  local a2 = measure(function() Q.Activity(bigdb, "all", nil, NOW, nil, 25) end)
  eq(a2 < a1 * 1.5, true, "limited feed reads stay flat as history grows x4 (" .. a1 .. " vs " .. a2 .. ")")

  -- ## Range queries skip older records of time-sorted lists
  db = build(60, 30)
  Q.Totals(db, "all", nil, NOW); Q.Activity(db, "today", nil, NOW) -- warm: sortedness checks run once per version
  local tAll = measure(function() Q.Totals(db, "all", nil, NOW) end)
  local tDay = measure(function() Q.Totals(db, "today", nil, NOW) end)
  eq(tDay * 8 < tAll, true, "today reads far fewer records than all (" .. tDay .. " vs " .. tAll .. ")")
  do -- the sliced answer equals a brute-force scan
    local start, gross, soldQty = NOW - 7 * DAY, 0, 0
    for _, s in ipairs(db.sales) do if s.t >= start then gross = gross + s.gross; soldQty = soldQty + s.qty end end
    local T = Q.Totals(db, "7d", nil, NOW)
    eq(T.gross, gross, "7d gross equals a full scan"); eq(T.soldQty, soldQty, "7d units equal a full scan")
    local stop = NOW - 3 * DAY
    local c = 0
    for _, s in ipairs(db.sales) do if s.t >= start and s.t < stop then c = c + 1 end end
    eq(#Q.Filter(db.sales, { start = start, stop = stop }, nil, NOW), c, "start/stop slice equals a full scan")
  end

  -- an older record appended out of order turns the cut off, never gives a wrong answer; SortByTime restores it
  do
    local before = #Q.Filter(db.sales, "7d", nil, NOW)
    db.sales[#db.sales + 1] = { id = 999999, t = NOW - 60 * DAY, qty = 1, gross = 1, itemName = "Old", char = "Hero-Realm" }
    db.sales[#db.sales + 1] = { id = 999998, t = NOW - DAY, qty = 1, gross = 1, itemName = "Recent", char = "Hero-Realm" }
    A.Data.Changed()
    eq(#Q.Filter(db.sales, "7d", nil, NOW), before + 1, "out-of-order list still answers correctly")
    eq(Q.SortByTime(db.sales), true, "SortByTime sorts an out-of-order list")
    eq(Q.SortByTime(db.sales), false, "SortByTime leaves a sorted list alone")
    A.Data.Changed()
    eq(#Q.Filter(db.sales, "7d", nil, NOW), before + 1, "sorted again, same answer")
    local ok = true
    for i = 2, #db.sales do if db.sales[i].t < db.sales[i - 1].t then ok = false end end
    eq(ok, true, "list is in time order")
  end

  -- ## Posting list and state index: cached per data version, rebuilt after Changed
  db = build(60, 30)
  local pl = Q.PostingList(db)
  eq(rawequal(pl, Q.PostingList(db)), true, "posting list cached within a data version")
  eq(#pl, 600, "posting list holds every posting")
  local open = Q.OpenPostings(db)
  eq(#open, 20, "state index: open postings")
  eq(rawequal(open, Q.OpenPostings(db)), true, "open index cached")
  local L1 = Q.OpenListings(db, NOW, nil, nil)
  local victim = open[1]
  victim.state = "sold"
  eq(Q.OpenListings(db, NOW, nil, nil).count, L1.count, "no Changed yet: the cache still serves the old index")
  A.Data.Changed()
  eq(rawequal(pl, Q.PostingList(db)), false, "Changed rebuilds the posting list")
  eq(#Q.OpenPostings(db), 19, "Changed rebuilds the open index")
  eq(Q.OpenListings(db, NOW, nil, nil).count, L1.count - 1, "open listings follow the state change")
  -- a recorded posting goes through Changed itself
  local before = #Q.PostingList(db)
  A.Posting.Add({ itemID = 1, link = "[x]|h[Rosecap]|h", qty = 1, unit = 1, duration = 1, deposit = 1 })
  eq(#Q.PostingList(db), before, "pending postings stay out of the list")
  A.Posting.OnCreated(1)
  eq(#Q.PostingList(db), before + 1, "a confirmed posting appears without a manual invalidate")
  eq(#Q.OpenPostings(db), 20, "and in the open index")
  -- FAL-363: the list a step a frame (Query.PostingListSteps) is Q.PostingList's, in (t, id) order however the ids
  -- came; it is kept, and a trade record between the steps drops it
  do
    local function byPair(db)
      local out = {}
      for _, p in pairs(db.postings) do if p.state ~= "pending" and not Q.NoOutcome(p) then out[#out + 1] = p end end
      table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
      return out
    end
    local function same(got, want, what)
      local ok = #got == #want
      for i = 1, #want do if not rawequal(got[i], want[i]) then ok = false end end
      eq(ok, true, what)
    end
    local old = Q.PostingList(db)[1].t - 86400
    for _, id in ipairs({ 900002, 900001, 900003 }) do -- an import: an old time on new ids, two of them tied
      db.postings[id] = { id = id, t = id == 900003 and old + 60 or old, itemID = 7, qty = 1, state = "sold" }
    end
    A.Data.Changed()
    eq(Q.PostingListKept(db), false, "a trade record leaves the posting list to build")
    local steps = Q.PostingListSteps(db)
    for _, fn in ipairs(steps) do fn() end
    eq(Q.PostingListKept(db), true, "the steps keep the posting list")
    local pl = Q.PostingList(db)
    same(pl, byPair(db), "the steps' list is in (t, id) order with the imported posts first")
    eq(pl[1].id .. "," .. pl[2].id .. "," .. pl[3].id, "900001,900002,900003", "a tie on time goes by id")
    eq(#Q.ColdPostingSteps(db, { "all", "today" }, NOW), 0, "no steps left once the lists are kept")
    A.Data.Changed()
    steps = Q.PostingListSteps(db)
    steps[1]()
    A.Posting.Add({ itemID = 1, link = "[x]|h[Rosecap]|h", qty = 1, unit = 1, duration = 1, deposit = 1 })
    A.Posting.OnCreated(1)
    steps[2](); steps[3]()
    eq(Q.PostingListKept(db), false, "a record between the steps drops their build")
    same(Q.PostingList(db), byPair(db), "the list built at once after it has the new posting")
    db.postings[900001].t = old + 0.5 -- a time that does not pack: the whole list sorts by the pair
    A.Data.Changed()
    same(Q.PostingList(db), byPair(db), "a fractional time keeps the (t, id) order")
    for _, id in ipairs({ 900001, 900002, 900003 }) do db.postings[id] = nil end
    A.Data.Changed()
  end

  -- ## Records recorded later show up (version moves with every record)
  db = build(60, 30)
  local n0 = #Q.Activity(db, "all", nil, NOW, nil, 5)
  A.Match.RecordSale({ itemName = "Fresh Item", itemID = 5, qty = 1, gross = 77, cut = 3, depositBack = 0, t = NOW })
  local top = Q.Activity(db, "all", nil, NOW, nil, 5)
  eq(n0, 5, "limit 5 rows"); eq(top[1].itemName, "Fresh Item", "newest sale on top of the limited feed")
  eq(Q.Items(db, "all", nil, NOW)[#Q.Items(db, "all", nil, NOW)] ~= nil, true, "items still build")
  local found = false
  for _, row in ipairs(Q.Items(db, "all", nil, NOW)) do if row.itemName == "Fresh Item" then found = true end end
  eq(found, true, "item index sees the new sale")

  -- ## Archive: caches follow archive, restore and import undo
  db = build(60, 90)
  local totAll = Q.Totals(db, "all", nil, NOW)
  local plAll, itemsAll = #Q.PostingList(db), #Q.Items(db, "all", nil, NOW)
  local ar = A.Archive.Run(db, 1, NOW)
  eq(ar.sales > 0, true, "archive moved sales")
  local tot2 = Q.Totals(db, "all", nil, NOW)
  eq(tot2.gross, totAll.gross, "all-time gross unchanged after archiving"); eq(tot2.soldCount, totAll.soldCount, "all-time sales unchanged")
  eq(#Q.PostingList(db), plAll, "posting list after archiving keeps archived postings"); eq(#Q.Items(db, "all", nil, NOW), itemsAll, "item rows unchanged")
  eq(Q.Totals(db, "7d", nil, NOW).gross, (function()
    local g = 0
    for _, s in ipairs(db.sales) do if s.t >= NOW - 7 * DAY then g = g + s.gross end end
    return g end)(), "recent range after archiving")
  do
    local view = A.Archive.View(db, nil)
    local ok = true
    for _, name in ipairs({ "sales", "purchases", "failures" }) do
      for i = 2, #view[name] do if view[name][i].t < view[name][i - 1].t then ok = false end end
    end
    eq(ok, true, "merged archive view is time-sorted")
  end
  A.Archive.Restore(db)
  eq(Q.Totals(db, "all", nil, NOW).gross, totAll.gross, "all-time gross unchanged after restore")
  eq(#Q.PostingList(db), plAll, "posting list after restore")
  local ok = true
  for i = 2, #db.sales do if db.sales[i].t < db.sales[i - 1].t then ok = false end end
  eq(ok, true, "restored live list is back in time order")

  -- ## Candle compaction: one-sample candles keep only c, n, a
  local P = A.Prices
  local c = {}
  P.Fold(c, "100", 5, 50, 7)
  local d = c["100"][5]
  eq(d.o, nil, "new one-sample candle has no open"); eq(d.h, nil, "no high"); eq(d.l, nil, "no low")
  eq(d.c, 50, "close kept"); eq(d.n, 1, "samples kept"); eq(d.a, 7, "available kept")
  P.Fold(c, "100", 5, 80)
  eq(d.o, 50, "second sample restores the open"); eq(d.h, 80, "high"); eq(d.l, 50, "low"); eq(d.c, 80, "close"); eq(d.n, 2, "samples")
  -- migration of an old save: only one-sample candles with o = h = l = c are compacted; idempotent; marks the pass
  AHLEDGER_DB = { candles = { ["100"] = {
    [1] = { o = 5, h = 5, l = 5, c = 5, n = 1, a = 3 }, [2] = { o = 5, h = 9, l = 4, c = 7, n = 3 },
    [3] = { o = 6, h = 6, l = 6, c = 6, n = 1 }, [4] = { o = 5, h = 6, l = 5, c = 6, n = 1 } } },
    candlesBW = { ["100"] = { [1] = { o = 8, h = 8, l = 8, c = 8, n = 1 } } } }
  A.DB.Init()
  local cs = AHLEDGER_DB.candles["100"]
  eq(cs[1].o, nil, "migration drops open of a one-sample candle"); eq(cs[1].h, nil, "drops high"); eq(cs[1].l, nil, "drops low")
  eq(cs[1].c, 5, "keeps close"); eq(cs[1].a, 3, "keeps available"); eq(cs[3].c, 6, "second one-sample candle")
  eq(cs[2].o, 5, "multi-sample candle untouched"); eq(cs[2].h, 9, "multi-sample high"); eq(cs[2].l, 4, "multi-sample low")
  eq(cs[4].h, 6, "uneven one-sample candle untouched")
  eq(AHLEDGER_DB.candlesBW["100"][1].o, nil, "migration compacts candlesBW too"); eq(AHLEDGER_DB.candlesBW["100"][1].c, 8, "BW close kept")
  eq(AHLEDGER_DB.candlesCompact, true, "migration marks the pass done")
  eq(A.DB.CompactCandles(AHLEDGER_DB.candles), 0, "migration is idempotent")
  -- the outlier filter reads closes only, so compacted history still guards the day
  local oc = {}
  for dd = 1, 5 do oc["9"] = oc["9"] or {}; oc["9"][dd] = { c = 100, n = 1 } end
  eq(P.Fold(oc, "9", 6, 400), nil, "outlier opening a day after compact candles is dropped")
  eq(P.Fold(oc, "9", 6, 105).c, 105, "normal sample after compact candles is kept")
  local bw = { ["9"] = { [1] = { c = 1, n = 1 }, [900] = { c = 2, n = 1 } } }
  P.Prune(bw, 1000, 365)
  eq(bw["9"][1], nil, "prune drops old compact BW candle"); eq(bw["9"][900].c, 2, "prune keeps recent compact BW candle")
  -- readers only need the close of such candles
  local today = M.DayOf(NOW, 0)
  local v = M.ComputeValue({}, { [today] = { c = 100, n = 1 }, [today - 1] = { c = 120, n = 1 }, [today - 2] = { c = 110, n = 1 } }, nil, NOW, 0)
  eq(v.days, 3, "value reads compact candles")
  local pts = M.Series({}, nil, nil, 0, { [10] = { c = 100, n = 1 }, [11] = { o = 1, h = 9, l = 1, c = 5, n = 2 } })
  eq(#pts, 1, "series draws only candles with two or more samples from candles"); eq(pts[1].high, 9, "series high")

  -- ## Out-of-order appends: Filter and Activity equal a full scan. Mail-recorded sales carry an
  -- estimated past time and expiry failures carry posting time + duration, so lists are not always sorted.
  do
    local db = build(30, 30)
    local range = { start = NOW - 10 * DAY, stop = NOW - 2 * DAY }
    local function scan(list, extra)
      local out = {}
      for _, r in ipairs(list) do
        local t = r.t or 0
        if t >= range.start and t < range.stop then out[#out + 1] = r end
      end
      return out
    end
    local function same(a, b, msg)
      local ok = #a == #b
      for i = 1, #a do if a[i] ~= b[i] then ok = false end end
      eq(ok, true, msg .. " (" .. #a .. " vs " .. #b .. ")")
    end
    same(Q.Filter(db.sales, range, nil, NOW), scan(db.sales), "sorted Filter equals scan")
    local function mk(t, extra)
      local r = { id = A.DB.NextId(), t = t, char = "Hero-Realm", house = "Realm-Alliance", itemID = 1001,
        itemName = "Item 1", qty = 1, gross = 10, cut = 1, kind = "expired", depositLost = 1 }
      for k, v in pairs(extra or {}) do r[k] = v end
      return r
    end
    -- appended with older times, one at a time, checking after each append (no Data.Changed in between)
    for i = 1, 4 do
      db.sales[#db.sales + 1] = mk(NOW - 5 * DAY - i * 100)
      db.failures[#db.failures + 1] = mk(NOW - 6 * DAY - i * 100)
      same(Q.Filter(db.sales, range, nil, NOW), scan(db.sales), "sales Filter after out-of-order append " .. i)
      same(Q.Filter(db.failures, range, nil, NOW), scan(db.failures), "failures Filter after out-of-order append " .. i)
    end
    A.Data.Changed()
    local function ids(rows) local t = {} for _, e in ipairs(rows) do t[#t + 1] = e.kind .. e.id end table.sort(t); return table.concat(t, ",") end
    local want = {}
    for _, r in ipairs(scan(db.sales)) do want[#want + 1] = "sold" .. r.id end
    for _, r in ipairs(scan(db.purchases)) do want[#want + 1] = "bought" .. r.id end
    for _, r in ipairs(scan(db.failures)) do want[#want + 1] = (r.kind == "cancelled" and "cancelled" or "expired") .. r.id end
    for _, r in ipairs(scan(Q.PostingList(db, range.start))) do want[#want + 1] = "posted" .. r.id end
    table.sort(want)
    eq(ids(Q.Activity(db, range, nil, NOW)), table.concat(want, ","), "Activity equals full scan with unsorted lists")
    -- limit: the newest rows of the full result
    local all, lim = Q.Activity(db, "all", nil, NOW), Q.Activity(db, "all", nil, NOW, nil, 15)
    eq(#lim >= 15, true, "limited Activity returns at least the limit")
    local okLim = true
    for i = 1, 15 do if lim[i].id ~= all[i].id or lim[i].kind ~= all[i].kind then okLim = false end end
    eq(okLim, true, "limited Activity holds the newest rows of the unsorted lists")
  end
  -- Blackwater spread reads compact candles (close only)
  do
    fresh()
    local db = A.DB.Get()
    local today = M.DayOf(NOW)
    db.candles["777"], db.candlesBW["777"] = {}, {}
    for d = 0, 3 do
      db.candles["777"][today - d] = { c = 1000, n = 1 }
      db.candlesBW["777"][today - d] = { c = 1500, n = 1 }
    end
    local sp = A.Blackwater.Spread("777", NOW, nil, db)
    eq(sp and sp.home, 1000, "spread home price from compact candles"); eq(sp and sp.bw, 1500, "spread Blackwater price from compact candles")
  end
  -- ## Plan: a new amount (invest, reserve, gold) re-ranks the cached actions without reading a record
  do
    local db = build(60, 30)
    local P, builds = A.Plan, 0
    local opts = { char = "Hero-Realm", range = "30d", settings = db.settings, gold = 1e6, bagsT = 1,
      crafts = function() builds = builds + 1; return {} end }
    local first
    local cold = measure(function() first = P.Refresh(db, NOW, opts) end)
    eq(cold > 0 and builds == 1, true, "first plan refresh reads the records (" .. cold .. ")")
    db.settings.planInvest = 5000
    opts.gold = 2e6
    local again
    eq(measure(function() again = P.Refresh(db, NOW, opts) end), 0, "new amount and gold: no record read")
    eq(builds, 1, "new caps: the craft rows are not rebuilt")
    eq(again.caps.gold, 5000, "the typed amount reaches the caps")
    db.settings.planInvest = nil
    again = P.Refresh(db, NOW, opts)
    eq(again.caps.gold, P.Budget(2e6), "new gold reaches the caps")
    eq(#again.actions, #first.actions, "same candidates after a re-rank")
    A.Data.Changed()
    eq(measure(function() P.Refresh(db, NOW, opts) end) > 0 and builds == 2, true, "a new record rebuilds the plan inputs")
    db.settings.planHorizon = "week"
    P.Refresh(db, NOW, opts)
    eq(builds, 3, "a new horizon rebuilds the chances")
    db.settings.planHorizon = nil
  end

  -- ## Data.Changed: caches see a change at once, the listeners run once per frame
  do
    local savedTimer, queue = C_Timer, {}
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    local calls, v0 = 0, A.Data.version
    A.Data.Subscribe(function() calls = calls + 1 end)
    for _ = 1, 10 do A.Data.Changed() end
    eq(A.Data.version, v0 + 10, "every change moves the data version at once")
    eq(calls, 0, "no listener runs before the frame ends"); eq(#queue, 1, "ten changes in a frame queue one call")
    for _, fn in ipairs(queue) do fn() end
    eq(calls, 1, "the listeners run once for the frame's ten changes")
    C_Timer = savedTimer
  end

  -- ## Market.OurItems: one build per hour, only the latest hour kept
  do
    local db = build(10, 3)
    local hour = NOW - NOW % 3600
    local m1 = M.OurItems(db, hour + 5)
    eq(M.OurItems(db, hour + 1800), m1, "OurItems: one build serves the whole hour")
    local m2 = M.OurItems(db, hour + 3600)
    eq(m2 ~= m1 and M.OurItems(db, hour + 3601) == m2, true, "OurItems: the next hour builds once")
    eq(M.OurItems(db, hour + 10) ~= m1, true, "OurItems: only the latest hour is kept")
  end

  -- ## Q.Sort: each row's sort value is read once per sort, not once per comparison
  do
    local keyReads = 0
    local function row(id, key, v)
      return setmetatable({ id = id }, { __index = function(_, k) if k == key then keyReads = keyReads + 1; return v end end })
    end
    local rows, names = {}, { "b", "A", "c", false, "D" }
    for i = 1, 5 do rows[i] = row(i, "name", names[i] or nil) end
    Q.Sort(rows, "name", true)
    local ids = {}
    for i, r in ipairs(rows) do ids[i] = r.id end
    eq(table.concat(ids, ","), "2,1,3,5,4", "Q.Sort: case-insensitive, missing values last")
    eq(keyReads, 5, "Q.Sort: one read per row")
    local big = {}
    for i = 1, 300 do big[i] = row(i, "v", (i * 7919) % 1000) end
    keyReads = 0
    Q.Sort(big, "v", false)
    eq(keyReads, 300, "Q.Sort: 300 rows, 300 reads of the sort value")
  end

  -- ## Sniper picks: the walk over Auctionator's keys follows prices and settings, never a record
  do
    fresh()
    local P, H = A.SniperPicks, A.History
    local savedKeys, savedTime, savedAuc = H.Keys, time, Auctionator
    local walks, hooks = 0, {}
    Auctionator = { API = { v1 = { RegisterForDBUpdate = function(_, fn) hooks[#hooks + 1] = fn end } } }
    H.Keys = function() walks = walks + 1; return function() return nil end end
    local t0 = NOW - NOW % 3600 + 100
    time = function() return t0 end
    P.ResetCache(); P.Compute()
    eq(walks == 1 and #hooks >= 1, true, "picks: one walk; the price stamp follows Auctionator's updates")
    time = function() return t0 + 2 * P.TTL end
    A.Data.Changed(); P.Compute()
    eq(walks, 1, "picks: a record does not walk Auctionator's keys again, even after P.TTL")
    for _, fn in ipairs(hooks) do fn() end
    P.Compute()
    eq(walks, 2, "picks: an Auctionator update walks them again")
    for _, fn in ipairs(hooks) do fn() end
    P.Compute()
    eq(walks, 2, "picks: a second update inside P.TTL waits")
    A.DB.Get().settings.sniperMinVolume = 10
    P.Compute()
    eq(walks, 3, "picks: a settings change walks them at once")
    H.Keys, time, Auctionator = savedKeys, savedTime, savedAuc
    P.ResetCache()
  end

  -- ## Sniper picks: the walk takes P.FRAME_MS of profiler time per frame; pages show the last result meanwhile
  do
    fresh()
    local P, H, Mk, DM = A.SniperPicks, A.History, A.Market, A.DealMath
    local saved = { H.Keys, H.AuctionAge, DM.Quality, Mk.CurrentPrice, Auctionator, C_Timer, debugprofilestop }
    local ms, queue, perFrame = 0, {}, 0
    Auctionator = nil
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() return ms end
    local keys = {}
    for i = 1, 100 do keys[i] = tostring(1000 + i) end
    H.Keys = function() local i = 0; return function() i = i + 1; return keys[i] end end
    H.AuctionAge = function() return 0 end
    Mk.CurrentPrice = function() return 100 end
    -- every key is a deal and costs 1 ms of profiler time
    DM.Quality = function() ms = ms + 1; perFrame = perFrame + 1; return { price = 100000, safe = 100000, sigma = 0, days = 14, volume = 50 } end
    local function frame() local q = queue; queue, perFrame = {}, 0; for _, fn in ipairs(q) do fn() end; return #q > 0 end
    local function drain()
      local frames, most = 0, 0
      while frame() do frames = frames + 1; most = math.max(most, perFrame) end
      return frames, most
    end
    local told = 0
    P.Subscribe(function() told = told + 1 end)
    P.ResetCache()
    local rows, st = P.Compute()
    eq(#rows == 0 and st.pending == true, true, "picks walk: the first one shows nothing yet, pending")
    eq(perFrame, P.FRAME_MS, "picks walk: the starting frame stops at P.FRAME_MS")
    local frames, most = drain()
    eq(frames > 10 and most <= P.FRAME_MS, true, "picks walk: spread over frames, P.FRAME_MS each (" .. frames .. " frames, " .. most .. " keys)")
    eq(told, 1, "picks walk: subscribers hear of the finished walk")
    rows, st = P.Compute()
    eq(#rows == 100 and not st.pending, true, "picks walk: the finished walk's rows")
    A.DB.Get().settings.sniperMinVolume = 60 -- drops every key, once a walk has run with it
    rows = P.Compute()
    eq(#rows, 100, "picks walk: a settings change shows the last result while the new walk runs")
    frame()
    A.DB.Get().settings.sniperMinVolume = 70
    P.Compute()
    frames, most = drain()
    eq(most <= P.FRAME_MS, true, "picks walk: a replaced walk stops; one walk per frame (" .. most .. " keys)")
    rows, st = P.Compute()
    eq(#rows == 0 and st.lowVolume == 100 and told == 2, true, "picks walk: the replacing walk's result, told once")
    A.DB.Get().settings.sniperMinVolume = nil
    P.ResetCache(); queue = {}
    eq(#P.ScanIDs({}), P.ScanTop({}), "picks walk: ScanIDs finishes the first walk at once")
    H.Keys, H.AuctionAge, DM.Quality, Mk.CurrentPrice, Auctionator, C_Timer, debugprofilestop = (table.unpack or unpack)(saved, 1, 7)
    P.ResetCache()
  end

  -- ## Sniper deals' trust (FAL-531): a bag change (a loot, an Inventory.Stamp bump) rebuilds Compute's rows but neither
  -- rates the deals again (Trust.Assess) nor rebuilds the lots of your record (Outcomes.Build); a trade record does
  do
    fresh()
    local P, H, Mk, DM, O, T = A.SniperPicks, A.History, A.Market, A.DealMath, A.Outcomes, A.Trust
    local saved = { H.Keys, H.AuctionAge, DM.Quality, Mk.CurrentPrice, Auctionator, time, T.Context, T.Assess, O.Build }
    Auctionator = nil
    local t0 = NOW - NOW % 3600 + 100
    time = function() return t0 end
    H.Keys = function() local i, keys = 0, { "2001", "2002", "2003", "2004", "2005" }; return function() i = i + 1; return keys[i] end end
    H.AuctionAge = function() return 0 end
    Mk.CurrentPrice = function() return 100 end
    DM.Quality = function() return { price = 100000, safe = 100000, sigma = 0, days = 14, volume = 50 } end
    local assessed, built = 0, 0
    T.Context = function(id) return { id = id } end
    T.Assess = function() assessed = assessed + 1; return { score = 55, level = "medium", checks = {} } end
    local build = O.Build
    O.Build = function(...) built = built + 1; return build(...) end
    P.ResetCache()
    P.ScanIDs({}) -- finishes the first walk at once
    local rows = P.Shown()
    O.Get(nil, t0)
    eq(#rows, 5, "deals trust: five deals shown")
    eq(assessed, 5, "deals trust: each deal rated once")
    eq(built, 1, "deals trust: the lots built once")
    local before = P.Compute()
    A.Inventory.rev = A.Inventory.rev + 1 -- a bag change: Compute's rows are built again
    local after = P.Compute()
    eq(after ~= before, true, "deals trust: a bag change builds the rows again")
    rows = P.Shown()
    O.Get(nil, t0)
    A.Data.OtherChanged() -- a loot record
    P.Shown(); O.Get(nil, t0)
    eq(assessed, 5, "deals trust: a bag change or a loot does not rate the deals again")
    eq(built, 1, "deals trust: a bag change or a loot does not rebuild the lots")
    eq(rows[1] and rows[1].trust and rows[1].trust.level, "medium", "deals trust: the rebuilt rows carry the trust")
    A.Data.Changed() -- a trade record
    P.Shown(); O.Get(nil, t0)
    eq(assessed, 10, "deals trust: a trade record rates them again")
    eq(built, 2, "deals trust: a trade record rebuilds the lots")
    H.Keys, H.AuctionAge, DM.Quality, Mk.CurrentPrice, Auctionator, time, T.Context, T.Assess, O.Build = (table.unpack or unpack)(saved, 1, 9)
    P.ResetCache()
  end

  -- ## Disenchant deals: the walk over Auctionator's keys takes DD.FRAME_MS of profiler time per frame and builds only the
  -- rows that make the best DD.LIMIT; an Auctionator update re-walks only DD.TTL after the last walk (scaled: 1,500 gear
  -- keys, 500 other keys)
  do
    fresh()
    local DD, H = A.DEDeals, A.History
    local saved = { H.Keys, H.Current, H.PriceByKey, H.AuctionAge, Auctionator, C_Timer, debugprofilestop, C_Item, GetItemInfo,
      GetItemInfoInstant, time, GetTime }
    local ms, queue, perFrame, hooks, t, walks, frameNo = 0, {}, 0, {}, NOW, 0, 0
    Auctionator = { API = { v1 = { RegisterForDBUpdate = function(_, fn) hooks[#hooks + 1] = fn end } } }
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() return ms end
    time = function() return t end
    GetTime = function() return frameNo end
    -- every 4th key is not gear; gear key i costs 10 + i, so the keys come best profit first (DE value 608 each)
    local keys, gear, gearKeys, profitable, over100 = {}, {}, {}, 0, 0
    for i = 1, 2000 do
      keys[i] = tostring(100000 + i)
      if i % 4 ~= 0 then
        gear[100000 + i] = 10 + i
        gearKeys[#gearKeys + 1] = keys[i]
        if 608 - (10 + i) > 0 then profitable = profitable + 1 end
        if 608 - (10 + i) >= 100 then over100 = over100 + 1 end
      end
    end
    local mats = { [10940] = 100, [10998] = 1000, [10978] = 400 }
    -- the materials sell at their price within the day (DD.Worth = DD.Value), the listings are today's
    local dopts = { marketOf = function(id) local p = mats[id]; return p and { ok = true, sell = p, demand = math.huge, listed = 0, deposit = 0 } or nil end }
    C_Item = nil
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, gear[id] and 4 or 7 end
    GetItemInfo = function(id) return "Gear " .. id, nil, 2, 23, nil, nil, nil, nil, "INVTYPE_CHEST", nil, nil, 4, 1 end
    H.Current = function(id) -- an item price costs 1 ms of profiler time
      local p = gear[id]
      if p then ms = ms + 1; perFrame = perFrame + 1; return p end
      return mats[id]
    end
    H.PriceByKey = function() return nil end
    H.AuctionAge = function() return 0 end
    H.Keys = function() walks = walks + 1; local i = 0; return function() i = i + 1; return keys[i] end end
    local looked, priced, built = 0, 0, 0
    local realCand, realRow, realHits = DD.Candidate, DD.RowOf, A.Sniper.Hits
    A.Sniper.Hits = function() return {} end -- no extra keys: every count below is the walk's
    DD.Candidate = function(...) looked = looked + 1; return realCand(...) end
    DD.RowOf = function(...)
      priced = priced + 1
      local r, lite = realRow(...)
      if r and not lite then built = built + 1 end
      return r, lite
    end
    local function frame()
      local q = queue
      queue, perFrame, frameNo = {}, 0, frameNo + 1
      for _, fn in ipairs(q) do fn() end
      return #q > 0
    end
    local function drain()
      local frames, most = 0, 0
      while frame() do frames = frames + 1; most = math.max(most, perFrame) end
      return frames, most
    end
    local told = {}
    DD.Subscribe(function(name) told[#told + 1] = name end)
    DD.ResetCache()
    local rows, st = DD.Compute(dopts)
    eq(#rows == 0 and st.pending == true, true, "deal walk: the first one shows nothing yet, pending")
    eq(perFrame, DD.FRAME_MS, "deal walk: the starting frame stops at DD.FRAME_MS")
    local frames, most = drain()
    eq(frames > 100 and most <= DD.FRAME_MS, true, "deal walk: spread over frames, DD.FRAME_MS each (" .. frames .. " frames, " .. most .. " keys)")
    eq(table.concat(told, ","), "de", "deal walk: subscribers hear of the finished walk")
    rows, st = DD.Compute(dopts)
    eq(#rows == DD.LIMIT and not st.pending, true, "deal walk: the finished walk's best DD.LIMIT rows")
    drain() -- our items, built over frames: the handlers hear of that too
    eq(table.concat(told, ","), "de,de", "deal walk: subscribers hear when our items are built")
    rows, st = DD.Compute(dopts)
    eq(rows[1].key .. " " .. rows[#rows].key, gearKeys[1] .. " " .. gearKeys[DD.LIMIT], "deal walk: best profit first")
    eq(st.rows, profitable, "deal walk: every profitable row counts, kept or not")
    eq(looked == 2000 and priced == #gearKeys, true, "deal walk: each key looked up once, each gear key priced once")
    eq(built, DD.LIMIT, "deal walk: only the rows that make the best DD.LIMIT are built (" .. built .. ")")
    local first = rows
    looked, priced, built = 0, 0, 0
    t = NOW + 1
    for _, fn in ipairs(hooks) do fn() end -- Auctionator's database updated: History.Stamp moves, and follows it
    rows = DD.Compute(dopts)
    eq(#hooks >= 1 and walks == 1 and looked + priced == 0, true, "deal walk: an Auctionator update inside DD.TTL walks nothing")
    eq(rows, first, "deal walk: inside DD.TTL the rows are reused")
    t = NOW + DD.TTL
    rows, st = DD.Compute(dopts)
    eq(walks == 2 and rows == first and not st.pending, true, "deal walk: DD.TTL later it walks again, showing the last rows meanwhile")
    drain()
    eq(looked == 2000 and priced == #gearKeys and built == DD.LIMIT, true,
      "deal walk: it looks each key up once and prices only the gear keys (" .. priced .. " priced, " .. built .. " built)")
    eq(table.concat(told, ","), "de,de,de", "deal walk: subscribers hear of the second walk")
    A.DB.Get().settings.dealMinProfit = 100
    t = NOW + DD.TTL + 1
    rows, st = DD.Compute(dopts)
    eq(walks == 3 and #rows == 0 and st.pending == true, true, "deal walk: a setting walks again at once, pending meanwhile (never rows priced for the old one)")
    drain()
    rows, st = DD.Compute(dopts)
    eq(st.rows == over100 and rows[#rows].profit >= 100, true, "deal walk: the setting's walk is shown once done")
    A.DB.Get().settings.dealMinProfit = nil
    DD.Candidate, DD.RowOf, A.Sniper.Hits = realCand, realRow, realHits
    H.Keys, H.Current, H.PriceByKey, H.AuctionAge, Auctionator, C_Timer, debugprofilestop, C_Item, GetItemInfo,
      GetItemInfoInstant, time, GetTime = (table.unpack or unpack)(saved, 1, 12)
    DD.ResetCache()
  end

  -- ## Two deal walks at once (an AH switch starts the DE and the vendor walk) share one DD.FRAME_MS per frame
  do
    fresh()
    local DD, VD, H = A.DEDeals, A.VendorDeals, A.History
    local saved = { H.Keys, H.Current, H.PriceByKey, H.AuctionAge, C_Timer, debugprofilestop, C_Item, GetItemInfo,
      GetItemInfoInstant, GetTime, A.Sniper.Hits }
    local ms, queue, perFrame, frameNo = 0, {}, 0, 0
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() return ms end
    GetTime = function() return frameNo end
    local keys, mats = {}, { [10940] = 100, [10998] = 1000, [10978] = 400 }
    local dopts = { marketOf = function(id) local p = mats[id]; return p and { ok = true, sell = p, demand = math.huge, listed = 0, deposit = 0 } or nil end }
    for i = 1, 400 do keys[i] = tostring(100000 + i) end
    C_Item = nil
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, 4 end
    GetItemInfo = function(id) return "Gear " .. id, nil, 2, 23, nil, nil, nil, nil, "INVTYPE_CHEST", nil, 2000, 4, 1 end
    H.Current = function(id) -- a gear price costs 1 ms of profiler time, in either walk
      if mats[id] then return mats[id] end
      ms = ms + 1; perFrame = perFrame + 1
      return 10 + id % 500
    end
    H.PriceByKey = function() return nil end
    H.AuctionAge = function() return 0 end
    H.Keys = function() local i = 0; return function() i = i + 1; return keys[i] end end
    A.Sniper.Hits = function() return {} end
    DD.ResetCache(); VD.ResetCache()
    local _, dst = DD.Compute(dopts)
    local _, vst = VD.Compute({})
    local most, frames = perFrame, 0
    while #queue > 0 do
      local q = queue
      queue, perFrame, frameNo = {}, 0, frameNo + 1
      for _, fn in ipairs(q) do fn() end
      frames = frames + 1
      most = math.max(most, perFrame)
    end
    eq(dst.pending and vst.pending, true, "two walks: both pending at first")
    eq(most, DD.FRAME_MS, "two walks: DD.FRAME_MS per frame between them, not each (" .. most .. " ms at most)")
    local dr, vr = DD.Compute(dopts), VD.Compute({})
    eq(#dr > 0 and #vr > 0 and frames >= 800 / DD.FRAME_MS, true, "two walks: both finish (" .. frames .. " frames)")
    H.Keys, H.Current, H.PriceByKey, H.AuctionAge, C_Timer, debugprofilestop, C_Item, GetItemInfo, GetItemInfoInstant,
      GetTime, A.Sniper.Hits = (table.unpack or unpack)(saved, 1, 11)
    DD.ResetCache(); VD.ResetCache()
  end

  -- ## Price recorder: the day's available is one read of Auctionator's db entry per key, no history built;
  -- a partial sample that cannot use it (a full candle, a new price) reads nothing
  do
    local P, H, U = A.Prices, A.History, A.Util
    local saved = { Auctionator, H.Current, H.PriceByKey, P.after, U.AH, P.scanHook }
    local n, day, histCalls, aReads, price = 300, M.DayOf(NOW), 0, 0, 100
    local s = tostring(day)
    fresh()
    local db, entries = A.DB.Get(), {}
    for k = 1, n do
      db.sales[k] = { itemID = 1000 + k, itemName = "Item " .. k, t = NOW, qty = 1, gross = 1 }
      entries[tostring(1000 + k)] = { h = { [s] = 100 }, l = { [s] = 100 },
        a = setmetatable({}, { __index = function(_, d) aReads = aReads + 1; return d == s and 5 or nil end }) }
    end
    Auctionator = { Constants = { SCAN_DAY_0 = M.FALLBACK_DAY0 },
      Database = { db = entries, GetPriceHistory = function() histCalls = histCalls + 1; return {} end } }
    H.Current = function() return price, false end
    H.PriceByKey = function() return nil end
    P.after = function(fn) fn() end
    U.AH = function() return "faction" end
    P.scanHook, P.fullFlag = true, false
    P.state.running, P.state.pending = false, false
    P.Run()
    eq(histCalls, 0, "price pass builds no price history"); eq(aReads, n, "price pass: one available read per key")
    eq(db.candles["1001"][day].a, 5, "price pass records the available")
    P.OnScanComplete()
    aReads = 0; price = 120; P.Run()
    eq(aReads, 0, "partial pass on full candles reads no available"); eq(histCalls, 0, "nor any history")
    Auctionator, H.Current, H.PriceByKey, P.after, U.AH, P.scanHook = (table.unpack or unpack)(saved, 1, 6)
  end
  -- ## Market search: one more query neither walks nor parses nor names Auctionator's keys again
  do
    local H = A.History
    local savedH, savedParse, savedC = { H.Keys, H.Stamp }, M.ParseKey, C_Item
    local realParse = M.ParseKey
    local ks, stamp, walks, parsed, named = {}, 7771, 0, 0, 0
    for i = 1, 3000 do
      ks[#ks + 1] = tostring(900000 + i)
      if i % 3 == 0 then ks[#ks + 1] = "gr:" .. (900000 + i) .. ":" .. (i % 50) end
    end
    H.Keys = function() walks = walks + 1; local i = 0; return function() i = i + 1; return ks[i] end end
    H.Stamp = function() return stamp, true end
    M.ParseKey = function(k) parsed = parsed + 1; return realParse(k) end
    C_Item = { GetItemNameByID = function(id) named = named + 1; return "Thing " .. id end }
    local r1 = M.Search("thing 9000", nil, 50)
    eq(#r1, 50, "search: the first query fills its page")
    eq(walks, 1, "search: one walk over the keys")
    eq(parsed >= #ks and named >= 3000, true, "search: the first query names every key once")
    parsed, named = 0, 0
    local r2 = M.Search("thing 9001", nil, 50)
    M.Search("(variant 7", nil, 50)
    eq(#r2, 50, "search: the next query fills its page")
    eq(walks, 1, "search: the next queries do not walk the keys again")
    eq(parsed <= 100, true, "search: the next queries parse only their results (" .. parsed .. ")")
    stamp = stamp + 1
    parsed, named = 0, 0
    M.Search("thing 9002", nil, 50)
    eq(walks, 2, "search: an Auctionator update walks the keys again")
    eq(parsed <= 100, true, "search: ... and parse none of the keys it already knew (" .. parsed .. ")")
    H.Keys, H.Stamp, M.ParseKey, C_Item = savedH[1], savedH[2], savedParse, savedC
  end

  -- ## Market.ValueOf reads the 14-day window, not the whole history (FAL-257)
  do
    local H = A.History
    local saved = { H.History, H.HomePrice, H.Current, H.PriceByKey, H.Stamp }
    local day, win = M.DayOf(NOW), M.VALUE_DAYS
    local hist, asked = {}, {}
    for d = day - 200, day do -- gaps: every 3rd day missing; old days with other prices
      if d % 3 ~= 0 then hist[#hist + 1] = { day = d, low = d >= day - win and 1000 + d % 50 or 5, high = 2000, available = 3 + d % 4 } end
    end
    H.History = function(_, fromDay)
      asked[#asked + 1] = fromDay
      local out = {}
      for _, e in ipairs(hist) do if not fromDay or e.day >= fromDay then out[#out + 1] = e end end
      return out
    end
    H.HomePrice, H.Current, H.PriceByKey = function() return nil end, function() return nil end, function() return nil end
    H.Stamp = function() return 1 end
    local reads, cand, candBW = 0, {}, {}
    for d = day - 300, day do
      cand[d] = { c = d >= day - win and 900 + d % 17 or 7, a = 4 }
      if d >= day - 5 then candBW[d] = { c = 3000 + d % 11, a = 2 } end
    end
    fresh()
    local db = A.DB.Get()
    db.candles = { ["777"] = cand }; db.candlesBW = { ["777"] = candBW }
    local full = M.ComputeValue(hist, cand, nil, NOW, M.Day0())
    local v = M.ValueOf("777", NOW, db)
    eq(v.value, full.value, "windowed ValueOf value = value over everything"); eq(v.days, full.days, "same day count")
    eq(v.volume, full.volume, "same volume"); eq(v.volatility, full.volatility, "same volatility")
    eq(asked[1], day - win + 1, "ValueOf asks the history for the window only")
    local bw = M.ValueOf("777", NOW, db, "blackwater")
    local fullBW = M.ComputeValue(nil, candBW, nil, NOW, M.Day0())
    eq(bw.value, fullBW.value, "Blackwater value unchanged"); eq(bw.days, fullBW.days, "Blackwater days unchanged")
    -- candle reads: a proxy table that counts index reads; the full table would be walked with pairs
    local counted = setmetatable({}, { __index = function(_, d) reads = reads + 1; return cand[d] end })
    local viaProxy = M.ComputeValue({}, counted, nil, NOW, M.Day0())
    eq(viaProxy.value, M.ComputeValue({}, cand, nil, NOW, M.Day0()).value, "candles are looked up by day")
    eq(reads, win, "candles are read for the window's days only")
    H.History, H.HomePrice, H.Current, H.PriceByKey, H.Stamp = (table.unpack or unpack)(saved, 1, 5)
  end

  -- ## Realm / faction / search filter (FAL-257): same records as a per-record check, house keys split once per
  -- key, the search lowered once per query
  do
    local db = build(60, 30)
    local houses = { "Realm-Alliance", "Realm-Horde", "Other-Alliance", "Neutral-Blackwater" }
    for _, list in ipairs({ db.sales, db.purchases }) do
      for i, p in ipairs(list) do
        -- build() records are proxies; swap each for a plain copy with a rotating house, a mixed-case name and an ah,
        -- so the filter has something to reject
        list[i] = { id = p.id, t = p.t, char = p.char, itemID = p.itemID, qty = p.qty, gross = p.gross, price = p.price,
          cut = p.cut, unit = p.unit, house = houses[i % 4 + 1], ah = (i % 4 == 3) and "blackwater" or "faction",
          itemName = (i % 2 == 0) and ("Heavy Leather " .. i % 7) or ("light CLOTH " .. i % 5) }
      end
    end
    A.Data.Changed()
    local function brute(list, extra)
      local out = {}
      for _, r in ipairs(list) do
        local ok = true
        if extra.realm and r.house and r.house:match("^(.*)%-%a+$") ~= extra.realm then ok = false end
        if extra.ah and r.ah ~= extra.ah then ok = false end
        if extra.faction and (r.house:match("%-(%a+)$")) ~= extra.faction then ok = false end
        if extra.search and extra.search ~= "" and not (r.itemName or ""):lower():find(extra.search:lower(), 1, true) then ok = false end
        if ok then out[#out + 1] = r end
      end
      return out
    end
    for _, extra in ipairs({ { realm = "Realm" }, { realm = "Realm", search = "LEATHER 3" }, { search = "Cloth" },
        { realm = "Other", ah = "faction", faction = "Alliance" }, { ah = "blackwater" }, { search = "" } }) do
      local want = brute(db.sales, extra)
      local got = Q.Filter(db.sales, "all", nil, NOW, extra)
      local same = #got == #want
      for i = 1, #want do if got[i] ~= want[i] then same = false end end
      eq(same, true, "Filter equals the per-record check for " .. (extra.realm or "-") .. "/" .. (extra.search or "-") .. "/" .. (extra.faction or "-"))
    end
    Q.ResetHouseCache()
    local real, calls = string.match, 0
    string.match = function(...) calls = calls + 1; return real(...) end
    Q.Filter(db.sales, "all", nil, NOW, { realm = "Realm", faction = "Alliance" })
    string.match = real
    eq(calls > 0 and calls <= 2 * #houses, true, "cold: house keys are split once each, not once per record (" .. calls .. " match calls)")
    -- the search is lowered once per query: a lower() on the search text, not one per record
    local realLower, onSearch = string.lower, 0
    string.lower = function(x) if x == "LEATHER 3" then onSearch = onSearch + 1 end return realLower(x) end
    Q.Filter(db.sales, "all", nil, NOW, { search = "LEATHER 3" })
    string.lower = realLower
    eq(onSearch, 1, "the search text is lowered once per query (" .. onSearch .. ")")
    -- a distinct-key flood stays bounded and answers stay right
    for i = 1, 1000 do Q.RealmOf("R" .. i .. "-Alliance") end
    eq(Q.RealmOf("R5-Alliance"), "R5", "realm of a house key after the cache was cleared")
  end
  -- Views side (FAL-259 part 2): shared results and cheap lookups behave as the plain scans did.
  do
    fresh()
    local C = A.Crafting
    local db = A.DB.Get()
    db.recipes = { [503] = { o = 602, q = 1, r = { { 702, 1 } } }, [9] = { o = 9, q = 1, r = { { 1, 1 } } } }
    local n = 0
    for _ in pairs(C.AllRecipes(db)) do n = n + 1 end
    eq(C.Count(db), n, "Count equals the recipes AllRecipes holds")
    eq(n, 2, "AllRecipes holds every cached recipe")

    -- the tooltip config fills from defaults without sharing them
    local T = A.Tooltip
    local cfg = T.Config({})
    cfg.lines.sparks = "off"; cfg.period = "all"
    eq(T.Config({}).lines.sparks, T.Defaults().lines.sparks, "a changed config does not change the defaults")
    eq(T.Config({}).period, "7d", "a fresh config starts from the default period")

    -- loot: the merged list is shared per data version and follows a new record
    fresh(); db = A.DB.Get()
    db.archive = { ["2026-01"] = { loot = { { t = NOW - 400 * DAY, char = "A-R", itemID = 1, qty = 1 } } } }
    db.loot = { { t = NOW - 10, char = "A-R", itemID = 2, qty = 3 } }
    local l1 = A.Archive.LootList(db)
    eq(#l1, 2, "archived and live loot are listed"); eq(A.Archive.LootList(db) == l1, true, "the merged loot list is shared")
    table.insert(db.loot, { t = NOW - 5, char = "A-R", itemID = 3, qty = 1 })
    eq(#A.Archive.LootList(db), 3, "a new loot record shows in the merged list")

    -- cached item numbers: a call with the name also counts id-less records of that name, so it keeps its own entry
    fresh(); db = A.DB.Get()
    db.sales = { { id = 1, t = NOW - 100, char = "A-R", itemID = 5, itemName = "Foo", qty = 1, gross = 100, cut = 5 },
      { id = 2, t = NOW - 50, char = "A-R", itemName = "Foo", qty = 2, gross = 200, cut = 10 } }
    A.Data.Invalidate()
    local byID = A.ItemStats.Stats(db, { itemID = 5 }, "all", NOW).soldQty
    local byBoth = A.ItemStats.Stats(db, { itemID = 5, name = "Foo" }, "all", NOW).soldQty
    eq(byID, 1, "the id alone counts its own records"); eq(byBoth, 3, "with the name the id-less records of that name count too")
    eq(A.ItemStats.Stats(db, { itemID = 5 }, "all", NOW).soldQty, 1, "the id-only entry is not replaced by the named one")
    fresh(); db = A.DB.Get()

    -- sessions: all rows in one pass give what one session at a time gives
    db.sessions = { { start = NOW - 7200, stop = NOW - 3600, char = "A-R", zones = {} }, { start = NOW - 100, char = "A-R", zones = {} },
      { start = NOW - 100, char = "B-R", zones = {} } }
    db.other = { { id = 1, t = NOW - 5000, char = "A-R", kind = "loot", amount = 500 }, { id = 2, t = NOW - 50, char = "A-R", kind = "repair", amount = -70 },
      { id = 3, t = NOW - 50, char = "B-R", kind = "loot", amount = 9 } }
    local price = function(id) return id * 10 end
    local rows = A.Sessions.Rows(db, 10, price, NOW)
    eq(#rows, 3, "a row per session")
    for i, row in ipairs(rows) do
      local one = A.Sessions.GoldPerHour(db, db.sessions[#db.sessions - i + 1], price, NOW)
      eq(row.gold == one.gold and row.items == one.items and row.itemValue == one.itemValue and row.repairs == one.repairs, true,
        "session row " .. i .. " matches its own scan")
    end
    eq(rows[3].gold, 500, "the old session counts only its own time span"); eq(rows[2].repairs, 70, "the open session counts its repair")
    eq(rows[1].gold, 9, "another character's session counts only its own gold")

  end

  -- ## Trade version (FAL-255): a loot or other-gold record leaves the trade-history caches warm
  do
    local RS, SC, F = A.Results, A.SellChance, A.Flips
    local item = { itemID = 1005, name = "Item 5" }
    local function link(id, name) return "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r" end
    local function lootOnce()
      local saved = { GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists }
      function GetNumLootItems() return 1 end
      function GetLootSlotType() return 1 end
      function GetLootSlotLink() return link(2589, "Linen Cloth") end
      function GetLootSlotInfo() return "icon", "name", 3 end
      function GetLootSourceInfo() return "Creature-0-1-2-3-4-5", 1 end
      function UnitExists() return false end
      A.CaptureRec.Reset()
      A.Events.Dispatch("LOOT_READY"); A.Events.Dispatch("LOOT_OPENED"); A.Events.Dispatch("LOOT_SLOT_CLEARED", 1)
      GetNumLootItems, GetLootSlotType, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo, UnitExists = (table.unpack or unpack)(saved, 1, 6)
    end
    local function otherOnce() A.OtherGold.Add({ kind = "quest", amount = 500, source = "Quest" }) end
    local function warm(db)
      IS.Invalidate()
      return { stats = IS.Stats(db, item, "30d", NOW), ours = M.OurItems(db, NOW), stop = RS.StopList(db, NOW), flips = F.Matched(db),
        chance = SC.Build(db, NOW, nil), postings = Q.PostingList(db), open = Q.OpenPostings(db) }
    end
    local function same(a, b)
      local out = {}
      for k, v in pairs(a) do if not rawequal(v, b[k]) then out[#out + 1] = k end end
      table.sort(out)
      return table.concat(out, ",")
    end
    for _, case in ipairs({ { "an other-gold record", otherOnce }, { "a loot record", lootOnce } }) do
      local db = build(60, 30)
      local w = warm(db)
      M.ItemRecords(db, { itemID = 1009 }, nil, "Item 9")
      local tv, v, n = A.Data.tradeVersion, A.Data.version, #db.other + #(db.loot or {})
      case[2]()
      eq(#db.other + #(db.loot or {}), n + 1, case[1] .. " was recorded")
      eq(A.Data.tradeVersion, tv, case[1] .. " leaves the trade version")
      eq(A.Data.version > v, true, case[1] .. " moves the data version")
      eq(same(w, { stats = IS.Stats(db, item, "30d", NOW), ours = M.OurItems(db, NOW), stop = RS.StopList(db, NOW),
        flips = F.Matched(db), chance = SC.Build(db, NOW, nil), postings = Q.PostingList(db), open = Q.OpenPostings(db) }), "",
        "after " .. case[1] .. " every trade cache is the same table")
      local warmReads = measure(function() M.ItemRecords(db, { itemID = 1010 }, nil, "Item 10") end)
      eq(warmReads < 100, true, "after " .. case[1] .. " the record index is not rebuilt (" .. warmReads .. " reads)")
    end

    -- a trade record drops them all
    local db = build(60, 30)
    local w = warm(db)
    A.Match.RecordSale({ itemName = "Item 5", itemID = 1005, qty = 1, gross = 77, cut = 3, depositBack = 0, t = NOW })
    local after = { stats = IS.Stats(db, item, "30d", NOW), ours = M.OurItems(db, NOW), stop = RS.StopList(db, NOW),
      flips = F.Matched(db), chance = SC.Build(db, NOW, nil), postings = Q.PostingList(db), open = Q.OpenPostings(db) }
    eq(same(w, after), "chance,flips,open,ours,postings,stats,stop", "a sale drops every trade cache")
    eq(after.stats.soldQty, w.stats.soldQty + 1, "and the tooltip numbers see the sale")

    -- views that mix other gold still refresh and rebuild
    db = build(20, 10)
    local fired, builds = 0, 0
    local live = true
    A.Data.Subscribe(function() if live then fired = fired + 1 end end)
    local function mixed() return A.Data.Memo(db, "perf|mixed", function() builds = builds + 1; return #db.other end) end
    eq(mixed(), 0, "mixed memo built"); eq(mixed(), 0, "and held")
    eq(builds, 1, "memo built once")
    A.OtherGold.Add({ kind = "quest", amount = 500, source = "Quest", char = "Newbie-Realm", house = "Realm-Alliance" })
    eq(fired, 1, "an other-gold record refreshes the views")
    eq(mixed(), 1, "a memo that reads other gold rebuilds"); eq(builds, 2, "rebuilt once")
    eq(Q.CharRealms(db)["Newbie-Realm"], "Realm", "the character of a new other-gold record is known")
    local seen = false
    for _, c in ipairs(Q.Chars(db)) do if c == "Newbie-Realm" then seen = true end end
    eq(seen, true, "Query.Chars lists it")
    eq(#A.Archive.OtherList(db), 1, "the other list has it")
    live = false

    -- every writer and editor of a trade record moves the trade version
    local function moves(label, fn)
      local before = A.Data.tradeVersion
      fn()
      eq(A.Data.tradeVersion > before, true, "trade version moves on " .. label)
    end
    do
      fresh()
      local clock = 5000
      local savedGT = GetTime
      function GetTime() clock = clock + 1; return clock end
      local pdb = A.DB.Get()
      local P = A.Posting
      local info = { itemID = 1, link = "[x]|h[Rosecap]|h", qty = 1, unit = 1, duration = 1, deposit = 1 }
      moves("Posting.Add", function() P.Add(info) end)
      moves("Posting.OnCreated", function() P.OnCreated(1) end)
      P.Add(info)
      moves("Posting.OnPostError (a refused post is dropped)", function() P.OnPostError() end)
      moves("Purchase.Record", function() A.Purchase.Record({ itemName = "Rosecap", qty = 2, price = 50, t = NOW }) end)
      local sale
      moves("Match.RecordSale", function() sale = A.Match.RecordSale({ itemName = "Rosecap", qty = 1, gross = 100, cut = 5, depositBack = 1, t = NOW }) end)
      moves("Match.RecordFailure", function() A.Match.RecordFailure("expired", { itemName = "Rosecap", qty = 1, t = NOW }) end)
      pdb.postings[900] = { id = 900, t = NOW - 90 * DAY, itemID = 7, itemName = "Old", qty = 1, remaining = 1, unit = 5, deposit = 2,
        duration = 1, state = "open", char = A.Util.Char(), house = "Realm-Alliance" }
      moves("Match.MarkLost", function() eq(A.Match.MarkLost(NOW), 1, "one overdue posting marked lost") end)
      pdb.sales[#pdb.sales + 1] = { id = A.DB.NextId(), t = NOW, itemName = "Prov", qty = 1, gross = 100, cut = 0, depositBack = 0,
        char = A.Util.Char(), house = "Realm-Alliance", provisional = true }
      moves("Mail.Upgrade (a provisional sale gets its invoice)", function()
        eq(A.Mail.Upgrade({ kind = "sale", itemName = "Prov", qty = 1, bid = 100, cut = 10, deposit = 10, who = "Buyer" }, NOW), true, "upgraded")
      end)
      pdb.purchases[#pdb.purchases + 1] = { id = A.DB.NextId(), t = NOW, itemName = "ProvBuy", qty = 2, price = 90, unit = 45,
        char = A.Util.Char(), house = "Realm-Alliance", provisional = true }
      moves("Mail.Upgrade (a provisional purchase gets its invoice)", function()
        eq(A.Mail.Upgrade({ kind = "purchase", itemName = "ProvBuy", qty = 2, bid = 100, who = "Seller", itemID = 9 }, NOW), true, "upgraded")
      end)
      -- a pending post the server never answered is dropped on the next answer (dropStale)
      pdb.postings[901] = { id = 901, t = time() - 600, itemID = 8, itemName = "Stale", qty = 1, remaining = 1, unit = 5, deposit = 2,
        duration = 1, state = "pending", char = A.Util.Char(), house = "Realm-Alliance" }
      moves("Posting stale drop", function() P.OnCreated(12345) end)
      eq(pdb.postings[901], nil, "the stale pending post is gone")
      -- the fee of a cancelled auction goes on its posting
      do
        local gold, savedMoney = 100000, GetMoney
        function GetMoney() return gold end
        local op = P.Add({ itemID = 3, link = "[x]|h[Cancelled]|h", qty = 1, unit = 50, duration = 1, deposit = 1 })
        P.OnCreated(777)
        P.OnCancel(777)
        gold = gold - 25
        moves("Posting cancel fee", function() P.OnMoney() end)
        eq(op.cancelFee, 25, "the fee is on the posting")
        GetMoney = savedMoney
      end
      -- an import lands over several frames: every batch invalidates, not just the last
      do
        local queued, savedTimer = {}, C_Timer
        C_Timer = { After = function(_, fn) queued[#queued + 1] = fn end }
        local plan = { sales = {} }
        for n = 1, 600 do plan.sales[n] = { key = "perf-batch-" .. n, t = NOW - n, itemName = "Batch", qty = 1, gross = 10, cut = 0, depositBack = 0 } end
        A.JImport.Apply(plan, function() end)
        eq(#queued, 1, "the first batch is in and the next waits")
        moves("Journalator.Apply, a middle batch", function() table.remove(queued, 1)() end)
        eq(#queued, 1, "a third batch waits")
        table.remove(queued, 1)()
        eq(#pdb.sales >= 600, true, "the whole plan is in")
        C_Timer = savedTimer
      end
      local man
      moves("Manual.Add", function() man = A.Manual.Add(pdb, "sale", { name = "Manual", qty = 1, amount = 900 }) end)
      moves("Manual.Edit", function() A.Manual.Edit(pdb, man.id, { amount = 950 }) end)
      moves("Manual.Delete", function() A.Manual.Delete(pdb, man.id) end)
      moves("Cost.SetOverride", function() A.Cost.SetOverride(pdb, { itemID = 5 }, 100) end)
      moves("Archive.Run", function() A.Archive.Run(pdb, 1, NOW + 400 * DAY) end)
      moves("Archive.Restore", function() A.Archive.Restore(pdb) end)
      local str = A.Export.Build(pdb, NOW)
      moves("Export.Import merge", function() A.Export.Import(str, "merge") end)
      moves("Export.Import replace", function() A.Export.Import(str, "replace") end)
      moves("Import undo", function()
        A.AuctionatorPosts.Import({ ["1210"] = { { price = 350, quantity = 1, time = NOW - 5000 } }, ["__dbversion"] = 2 })
        local before = A.Data.tradeVersion
        A.ImportLog.Undo(A.DB.Get())
        eq(A.Data.tradeVersion > before, true, "undo moved it itself")
      end)
      moves("DB.ApplyData", function() A.DB.ApplyData({ sales = {}, nextId = 1 }) end)
      moves("DB.Restore", function() A.DB.Safety("test"); A.DB.Restore("safety") end)
      moves("DB.EraseRecords", function() A.DB.EraseRecords() end)
      moves("DB.Reset", function() A.DB.Reset() end)
      moves("DB.Init (migration)", function() A.DB.Init() end)
      GetTime = savedGT
    end
  end

  -- ## Guard: only the files known to write trade records do. A new file that writes sales, purchases, failures or
  -- postings must call Data.Changed (the trade caches no longer notice by themselves): add it to the writer cases
  -- above and to this list.
  do
    local WRITERS = { ["Import/Journalator.lua"] = true, ["Recorder/Posting.lua"] = true, ["Recorder/Purchase.lua"] = true,
      ["Ledger/Export.lua"] = true, ["Ledger/Archive.lua"] = true, ["Ledger/Match.lua"] = true }
    local toc = io.open("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc", "rb")
    eq(toc ~= nil, true, "the toc is readable from the repo root")
    local found, scanned = {}, 0
    for line in toc and toc:lines() or function() end do
      local f = line:match("^Source[/\\](.-%.lua)%s*$")
      local fh = f and io.open("ForeverAuctionatorLedger/Source/" .. f:gsub("\\", "/"), "rb")
      if fh then
        scanned = scanned + 1
        local text = fh:read("*a"); fh:close()
        local writes, bumps = false, text:find("Data%.Changed") or text:find("Data%.Invalidate") or text:find("Archive%.Invalidate")
        for l in text:gmatch("[^\n]+") do
          l = l:gsub("%-%-.*$", "")
          if not l:find("out%.") then
            for _, name in ipairs({ "sales", "purchases", "failures", "postings" }) do
              if l:find("table%.insert%([^,%)]-%f[%w_]" .. name .. "%f[^%w_][^,%)]-,") or l:find("table%.remove%([^,%)]-%f[%w_]" .. name .. "%f[^%w_]")
                or l:find("%f[%w_]" .. name .. "%[[^%]]+%]%s*=[^=]") then writes = true end
            end
          end
        end
        f = f:gsub("\\", "/")
        if writes then
          found[f] = true
          eq(bumps ~= nil, true, f .. " writes trade records and calls Data.Changed or Invalidate")
        end
      end
    end
    if toc then toc:close() end
    eq(scanned > 50, true, "the guard read the sources (" .. scanned .. ")")
    for f in pairs(found) do eq(WRITERS[f], true, f .. " writes trade records: add it to the writer cases and the guard's list") end
    for f in pairs(WRITERS) do eq(found[f], true, f .. " is still a writer (update the guard's list)") end
  end
  fresh()
end

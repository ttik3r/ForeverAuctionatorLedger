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
      local r = { id = A.DB.NextId(), t = spread(i, count), char = "Jandro-Realm", house = "Realm-Alliance", itemID = id,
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
    db.sales[#db.sales + 1] = { id = 999999, t = NOW - 60 * DAY, qty = 1, gross = 1, itemName = "Old", char = "Jandro-Realm" }
    db.sales[#db.sales + 1] = { id = 999998, t = NOW - DAY, qty = 1, gross = 1, itemName = "Recent", char = "Jandro-Realm" }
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

  -- ## Restock: one aggregate pass picks the same items as per-item ItemStats.Compute
  db = build(40, 30)
  for i = 1, 40 do db.inv = db.inv or {} end
  local cands = A.Sniper.RestockCandidates({ limit = 1000 })
  local want, startT = {}, IS.StartT("30d", NOW)
  local _, order = M.OurItems(db, NOW)
  for _, it in ipairs(order) do
    local st = IS.Compute(db, { itemID = it.itemID, name = it.name }, startT)
    if st.rate and st.rate >= A.Sniper.RESTOCK_MIN_RATE and st.soldQty >= A.Sniper.RESTOCK_MIN_SOLD
      and not A.Inventory.Owned(db, it.itemID, NOW, A.Util.Char()) then want[#want + 1] = { it.itemID, st.soldQty } end
  end
  table.sort(want, function(a, b) if a[2] ~= b[2] then return a[2] > b[2] end return a[1] < b[1] end)
  eq(#want > 0, true, "restock fixture yields candidates"); eq(#cands, #want, "restock candidate count equals per-item compute")
  local same2 = true
  for i = 1, #want do
    if not cands[i] or cands[i].itemID ~= want[i][1] or cands[i].soldQty ~= want[i][2] then same2 = false end
  end
  eq(same2, true, "restock candidates and units equal per-item compute")
  A.Data.Changed() -- cold caches on both sides
  local c1 = measure(function() A.Sniper.RestockCandidates({ limit = 1000 }) end)
  local big2 = build(80, 30)
  local c2 = measure(function() A.Sniper.RestockCandidates({ limit = 1000 }) end)
  eq(c2 / c1 < 2.6, true, "restock reads scale linearly (ratio " .. string.format("%.2f", c2 / c1) .. ")")
  eq(big2 ~= nil, true, "restock big fixture")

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
      local r = { id = A.DB.NextId(), t = t, char = "Jandro-Realm", house = "Realm-Alliance", itemID = 1001,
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
    local opts = { char = "Jandro-Realm", range = "30d", settings = db.settings, gold = 1e6, bagsT = 1,
      restock = function() builds = builds + 1; return {} end, crafts = function() return {} end }
    local first
    local cold = measure(function() first = P.Refresh(db, NOW, opts) end)
    eq(cold > 0 and builds == 1, true, "first plan refresh reads the records (" .. cold .. ")")
    db.settings.planInvest = 5000
    opts.gold = 2e6
    local again
    eq(measure(function() again = P.Refresh(db, NOW, opts) end), 0, "new amount and gold: no record read")
    eq(builds, 1, "new caps: the restock rows are not rebuilt")
    eq(again.caps.gold, 5000, "the typed amount reaches the caps")
    db.settings.planInvest = nil
    again = P.Refresh(db, NOW, opts)
    eq(again.caps.gold, P.Budget(2e6, P.Reserve(db.settings)), "new gold reaches the caps")
    eq(#again.actions, #first.actions, "same candidates after a re-rank")
    A.Data.Changed()
    eq(measure(function() P.Refresh(db, NOW, opts) end) > 0 and builds == 2, true, "a new record rebuilds the plan inputs")
    db.settings.planHorizon = "week"
    P.Refresh(db, NOW, opts)
    eq(builds, 3, "a new horizon rebuilds the chances")
    db.settings.planHorizon = nil
  end
  fresh()
end

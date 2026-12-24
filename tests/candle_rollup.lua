-- Tests for weekly roll-up and candle quality (full vs partial samples). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local P, M, H, U = A.Prices, A.Market, A.History, A.Util
  local day = M.DayOf(NOW)

  -- roll-up: old days move into weeks instead of vanishing
  local c, w = {}, {}
  c["5"] = {
    [10] = { o = 10, h = 14, l = 9, c = 12, n = 3, a = 4 },
    [11] = { c = 20, n = 1, a = 9 },
    [13] = { o = 18, h = 30, l = 8, c = 25, n = 2 },
    [14] = { c = 7, n = 1 },
    [900] = { c = 50, n = 1 } }
  eq(P.Prune(c, 900, 365, w), 4, "four old days removed")
  eq(c["5"][10], nil, "old day gone from candles"); eq(c["5"][900].c, 50, "recent day kept")
  eq(w["5"][7].o, 10, "week open = first day open"); eq(w["5"][7].h, 30, "week high"); eq(w["5"][7].l, 8, "week low")
  eq(w["5"][7].c, 25, "week close = last day close"); eq(w["5"][7].n, 6, "week samples sum"); eq(w["5"][7].a, 9, "week a = max")
  eq(w["5"][14].c, 7, "next week bucket"); eq(w["5"][14].o, 7, "compact day opens at its close")
  -- a later prune merges more days into the same week
  c["5"][15] = { c = 40, n = 2, o = 6, h = 41, l = 6 }
  P.Prune(c, 1000, 365, w)
  eq(w["5"][14].c, 40, "later roll-up extends the week close"); eq(w["5"][14].h, 41, "and the high"); eq(w["5"][14].n, 3, "and the count")
  -- without a weeks table prune still deletes
  eq(P.Prune({ ["1"] = { [1] = { c = 1, n = 1 } } }, 1000, 365), 1, "prune without weeks deletes")
  -- weekly cap
  local wk = { ["5"] = { [7] = { c = 1 }, [1090] = { c = 2 } } }
  eq(P.PruneWeeks(wk, 1200, 156), 1, "weeks past the cap are pruned")
  eq(wk["5"][1090].c, 2, "recent week kept")
  fresh(); local db = A.DB.Get()
  eq(type(db.weeks), "table", "fresh DB has weeks"); eq(type(db.weeksBW), "table", "and weeksBW")
  eq(P.CandleWeeks(), 156, "candleWeeks default")
  db.settings.candleWeeks = 10; eq(P.CandleWeeks(), 10, "candleWeeks setting")
  db.candles["8"] = { [day - 400] = { c = 100, n = 1 }, [day] = { c = 100, n = 1 } }
  db.candlesBW["8"] = { [day - 401] = { c = 140, n = 1 } }
  P.PruneAll(db)
  eq(db.candles["8"][day - 400], nil, "PruneAll rolls home")
  eq(db.weeks["8"], nil, "week past candleWeeks = 10 is dropped")
  db.settings.candleWeeks = nil
  db.candles["8"][day - 400] = { c = 100, n = 1 }; db.candlesBW["8"] = { [day - 401] = { c = 140, n = 1 } }
  P.PruneAll(db)
  eq(db.weeks["8"][P.WeekOf(day - 400)].c, 100, "home week kept")
  eq(db.weeksBW["8"][P.WeekOf(day - 401)].c, 140, "BW week kept")

  -- readers
  local ws = P.WeekOf(day - 400)
  local pts = M.Series({}, nil, nil, 0, { [day] = { c = 100, n = 1 } }, { [ws] = { o = 90, h = 120, l = 80, c = 100, n = 6, a = 7 } })
  eq(#pts, 1, "series: weekly point only (compact daily has n = 1)"); eq(pts[1].day, ws, "weekly point on the week start")
  eq(pts[1].high, 120, "weekly high"); eq(pts[1].weekly, true, "marked weekly"); eq(pts[1].value, 100, "line value is the week close")
  local pts2 = M.Series({}, nil, M.DayStart(day - 30, 0), 0, nil, { [ws] = { o = 90, h = 120, l = 80, c = 100, n = 6 } })
  eq(#pts2, 0, "weeks outside the range are left out")
  local pts3 = M.Series({}, nil, nil, 0, { [ws] = { o = 1, h = 2, l = 1, c = 2, n = 3 } }, { [ws] = { o = 90, h = 120, l = 80, c = 100, n = 6 } })
  eq(pts3[1].high, 2, "daily candle wins over the week on the same day")
  local weeks = { [0] = { c = 100, a = 10 }, [7] = { c = 110, a = 20 }, [14] = { c = 105, a = 30 } }
  local daily = {}
  for d = 21, 27 do daily[d] = { c = 200, n = 1, a = 50 } end
  local R = A.Phases.CompareDays(daily, 21, 21, weeks)
  eq(R.before.days, 3, "compare: weeks count once each"); eq(R.before.close, 105, "compare: weekly median close")
  eq(R.after.days, 7, "compare: daily days unchanged"); eq(R.after.close, 200, "daily close")
  eq(A.Phases.CompareDays(daily, 21, 21).ok, false, "without weeks the before side is missing")
  eq(R.ok, true, "with weeks the compare works")

  -- quality: full vs partial
  local f = {}
  P.Fold(f, "1", 5, 100, 4, false)
  eq(f["1"][5].src, "p", "partial-only day is marked src p"); eq(f["1"][5].c, 100, "partial builds the candle")
  P.Fold(f, "1", 5, 110, nil, false)
  eq(f["1"][5].h, 110, "partials fold into a partial candle"); eq(f["1"][5].src, "p", "still partial")
  P.Fold(f, "1", 5, 90, 3, true)
  eq(f["1"][5].src, nil, "a full sample replaces the partial candle"); eq(f["1"][5].c, 90, "close from the full sample")
  eq(f["1"][5].n, 1, "partial samples dropped"); eq(f["1"][5].h, nil, "compact one-sample form"); eq(f["1"][5].a, 4, "day max a survives")
  P.Fold(f, "1", 5, 500, 2, false)
  eq(f["1"][5].c, 90, "partial after full is ignored"); eq(f["1"][5].n, 1, "and not counted")
  P.Fold(f, "1", 5, 95, 8, true)
  eq(f["1"][5].l, 90, "second full sample folds"); eq(f["1"][5].a, 8, "a is the day max (up)")
  P.Fold(f, "1", 5, 96, 1, true)
  eq(f["1"][5].a, 8, "a is the day max (not lowered)")

  -- recorder pass: changed-only partial passes, full passes sample everything
  local origCur, origKey, origHist, origAfter, origAH, origNeutral = H.Current, H.PriceByKey, H.History, P.after, U.AH, H.Neutral
  local price = 100
  U.AH = function() return "faction" end
  H.Neutral = function() return false end
  H.Current = function() return price, false end
  H.PriceByKey = function() return nil end
  H.History = function() return {} end
  P.after = function(fn) fn() end
  fresh(); db = A.DB.Get()
  db.sales[1] = { itemID = 100, itemName = "A", t = NOW, qty = 1, gross = 1 }
  local oldHook = P.scanHook
  P.scanHook = true -- scan events reachable
  P.state.running = false; P.state.pending = false
  P.Run()
  eq(db.candles["100"][day].src, "p", "update without a scan event is partial")
  P.Run()
  eq(db.candles["100"][day].n, 1, "unchanged price is not sampled again")
  price = 105; P.Run()
  eq(db.candles["100"][day].n, 2, "changed price is sampled"); eq(db.candles["100"][day].src, "p", "still partial")
  P.OnScanComplete()
  eq(db.candles["100"][day].src, nil, "scan-complete pass makes a full candle"); eq(db.candles["100"][day].c, 105, "full close")
  eq(db.candles["100"][day].n, 1, "partial samples replaced")
  P.OnScanComplete()
  eq(db.candles["100"][day].n, 2, "full scan samples even an unchanged price")
  price = 120; P.Run()
  eq(db.candles["100"][day].c, 105, "later partial does not touch a full candle")
  P.scanHook = false
  P.Run()
  eq(db.candles["100"][day].c, 120, "no scan hook: passes count as full")
  P.scanHook = oldHook

  -- scan-event adapter feature detection
  eq(H.RegisterForScanComplete(function() end), false, "no Auctionator events: not registered")
  local saved = Auctionator
  local got
  Auctionator = { FullScan = { Events = { ScanComplete = "FS" } }, IncrementalScan = { Events = { ScanComplete = "IS" } },
    EventBus = { Register = function(_, l, ev) got = { l = l, ev = ev } end } }
  local fired = 0
  eq(H.RegisterForScanComplete(function() fired = fired + 1 end), true, "events registered")
  eq(#got.ev, 2, "both scan-complete events"); got.l:ReceiveEvent("FS"); eq(fired, 1, "listener calls fn")
  Auctionator = { FullScan = { Events = {} }, EventBus = { Register = function() end } }
  eq(H.RegisterForScanComplete(function() end), false, "missing event names: not registered")
  Auctionator = saved

  -- the day's available quantity comes straight from Auctionator's db entry (H.AvailableOn); H.History only
  -- stands in for an entry of another shape
  H.History = origHist
  local histCalls, s = 0, tostring(day)
  local function aucDB(entries)
    return { Constants = { SCAN_DAY_0 = M.FALLBACK_DAY0 }, Database = { db = entries, GetPriceHistory = function(self, key)
      histCalls = histCalls + 1
      local e = self.db[key]
      if not e then return {} end
      if e.hist then return e.hist end
      local out = {}
      for k in pairs(e.h) do out[#out + 1] = { rawDay = k, minSeen = e.l[k] or e.h[k], maxSeen = e.h[k], available = e.a and e.a[k] } end
      table.sort(out, function(x, y) return tonumber(x.rawDay) > tonumber(y.rawDay) end)
      return out
    end } }
  end
  local y = tostring(day - 1)
  Auctionator = aucDB({
    ["100"] = { h = { [s] = 120, [y] = 110 }, l = { [s] = 100, [y] = 105 }, a = { [s] = 7, [y] = 9 } },
    ["101"] = { h = { [day] = 50 }, l = { [day] = 40 }, a = { [day] = 3 } },
    ["102"] = { h = { [s] = 5 }, l = {} },
    ["103"] = { h = { [y] = 5 }, l = { [y] = 5 }, a = { [s] = 4 } },
    ["104"] = { hist = { { rawDay = s, minSeen = 10, maxSeen = 12, available = 4 } } },
    ["105"] = { h = { [s] = 5 }, l = { [s] = 5 }, a = { [s] = "SECRET" } },
    ["106"] = { h = { [s] = 5 }, l = { [s] = 5 }, a = { [s] = 0 } } })
  local function viaHistory(key, dd)
    for _, e in ipairs(H.History(key)) do if e.day == dd then return e.available end end
  end
  for _, key in ipairs({ "100", "101", "102", "103", "106" }) do
    for _, dd in ipairs({ day, day - 1 }) do
      eq(H.AvailableOn(key, dd), viaHistory(key, dd), "available on " .. key .. " day " .. (day - dd) .. " = H.History's")
    end
  end
  histCalls = 0
  eq(H.AvailableOn("100", day), 7, "available from the day's string key"); eq(H.AvailableOn("101", day), 3, "number day keys")
  eq(H.AvailableOn("106", day), 0, "an available of 0 is kept")
  eq(H.AvailableOn("103", day), nil, "a quantity without a price that day is not the day's")
  eq(histCalls, 0, "the db entry is read directly: no price history built")
  eq(H.AvailableOn("104", day), 4, "an entry of another shape falls back to H.History"); eq(histCalls, 1, "fallback builds the history once")
  local savedSecret = issecretvalue
  issecretvalue = function(v) return v == "SECRET" end
  eq(H.AvailableOn("105", day), nil, "a secret quantity is skipped")
  issecretvalue = savedSecret

  -- the newest priced day comes off the entry too (H.LastDay: a deal walk reads it for every gear key), as H.History's
  local function lastViaHistory(key) local h = H.History(key); return h[#h] and h[#h].day end
  for _, key in ipairs({ "100", "101", "102", "103", "104", "106" }) do
    eq(H.LastDay(key), lastViaHistory(key), "last day of " .. key .. " = H.History's")
  end
  histCalls = 0
  eq(H.LastDay("100"), day, "last day: the newest of the entry's days")
  eq(H.LastDay("103"), day - 1, "last day: a quantity without a price is no priced day")
  eq(histCalls, 0, "last day: the db entry is read directly, no price history built")
  -- and that day's high: the sell verdict's price today stays under it (AGB-701)
  eq(select(2, H.LastDay("100")), 120, "last day's high off the entry"); eq(select(2, H.LastDay("104")), 12, "and off H.History")
  eq(A.Market.LastHighAt("100"), 120, "faction AH: the high of Auctionator's newest day")
  eq(A.Market.LastHighAt("100", "blackwater", { candlesBW = { ["100"] = { [5] = { h = 30, c = 25 }, [6] = { c = 20 } } } }), 20,
    "Blackwater: the newest candle's, its close when it has no high")
  eq(A.Market.LastHighAt("100", "blackwater", { candlesBW = {} }), nil, "Blackwater without candles: none")
  eq(H.LastDay("none"), nil, "last day: no entry")
  Auctionator = aucDB({ ["107"] = { h = { [s] = "SECRET", [y] = 5 }, l = { [s] = 5, [y] = 5 } } })
  issecretvalue = function(v) return v == "SECRET" end
  eq(H.LastDay("107"), day - 1, "last day: a secret price is skipped")
  issecretvalue = savedSecret

  -- recorder passes: no history built; History.Stamp moves only when a pass changed a candle
  fresh(); db = A.DB.Get()
  db.sales[1] = { itemID = 100, itemName = "A", t = NOW, qty = 1, gross = 1 }
  local entry = { h = { [s] = 100 }, l = { [s] = 100 }, a = { [s] = 7 } }
  Auctionator = aucDB({ ["100"] = entry })
  price, histCalls = 100, 0
  P.scanHook, P.fullFlag = true, false
  local s0 = H.Stamp()
  P.Run()
  eq(db.candles["100"][day].a, 7, "a pass records the day's available"); eq(histCalls, 0, "a pass builds no price history")
  local s1 = H.Stamp()
  eq(s1 ~= s0, true, "a pass that changes a candle moves History.Stamp")
  P.Run()
  eq(H.Stamp(), s1, "a pass that changes no candle leaves History.Stamp")
  entry.a[s] = 9; P.Run()
  eq(db.candles["100"][day].a, 9, "an unchanged price still raises the day's available")
  eq(H.Stamp() ~= s1, true, "so that pass moves History.Stamp")
  P.OnScanComplete()
  local s2 = H.Stamp()
  price = 130; P.Run()
  eq(db.candles["100"][day].c, 100, "a partial sample leaves the full candle"); eq(H.Stamp(), s2, "and History.Stamp")
  -- the first pass of a session (scan events reachable, no scan seen yet) counts as full, as before
  local n0 = db.candles["100"][day].n
  P.fullFlag = nil
  price = 140; P.Run()
  eq(db.candles["100"][day].c, 140, "a first-pass sample folds into the full candle"); eq(db.candles["100"][day].n, n0 + 1, "and counts")
  local s3 = H.Stamp()
  eq(s3 ~= s2, true, "and moves History.Stamp")
  P.PruneAll(db)
  eq(H.Stamp() ~= s3, true, "PruneAll moves History.Stamp")
  P.scanHook = oldHook
  Auctionator = saved

  H.Current, H.PriceByKey, H.History, P.after, U.AH, H.Neutral = origCur, origKey, origHist, origAfter, origAH, origNeutral
  fresh()
end

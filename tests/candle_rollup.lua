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

  H.Current, H.PriceByKey, H.History, P.after, U.AH, H.Neutral = origCur, origKey, origHist, origAfter, origAH, origNeutral
  fresh()
end

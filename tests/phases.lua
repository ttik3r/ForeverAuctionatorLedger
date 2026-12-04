-- Tests for Source/Ledger/Phases.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P = A.Phases
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-9, true, label .. " (got " .. tostring(got) .. ")") end

  -- ## Markers
  fresh()
  local st = A.DB.Get().settings
  local ms = P.Markers(st)
  eq(#ms, 1, "one built-in marker"); eq(ms[1].id, "raids-2026-12-09", "built-in id")
  eq(date("%Y-%m-%d %H:%M", ms[1].t), "2026-12-09 00:00", "built-in is local midnight of 9 Dec")
  local m1, e1 = P.Add(st, "2026-12-20", "Patch day")
  eq(e1, nil, "add ok"); eq(m1.id, "u1", "first user id"); eq(date("%Y-%m-%d", m1.t), "2026-12-20", "user date")
  local m2 = P.Add(st, "2026-12-01", "Early")
  eq(m2.id, "u2", "second user id")
  ms = P.Markers(st)
  eq(#ms, 3, "three markers"); eq(ms[1].label, "Early", "sorted by time"); eq(ms[3].label, "Patch day", "latest last")
  eq(select(2, P.Add(st, "12/20/2026", "x")), "date must be YYYY-MM-DD", "bad date format")
  eq(select(2, P.Add(st, "2026-02-31", "x")), "not a real date", "impossible date")
  eq(select(2, P.Add(st, "2026-12-20", "  ")), "a label is needed", "empty label")
  eq(#P.Markers(st), 3, "failed adds change nothing")
  eq(P.Remove(st, "raids-2026-12-09"), false, "built-in cannot be removed")
  eq(P.Remove(st, "nope"), false, "unknown id")
  eq(P.Remove(st, "u1"), true, "remove user marker")
  eq(#P.Markers(st), 2, "marker gone")
  local m3 = P.Add(st, "2027-01-02", "Later")
  eq(m3.id, "u3", "ids are not reused within the list")
  P.Remove(st, "u2"); P.Remove(st, "u3")
  eq(st.phaseMarkers, nil, "empty list is dropped")
  eq(P.Short({ label = "A very long marker label indeed" }), "A very long marker la...", "short label truncates")

  -- ## Compare with synthetic candles. Marker on day 100: before = days 93..99, after = 100..106.
  local function candles(fromDay, toDay, close, a)
    local t = {}
    for d = fromDay, toDay do t[d] = { c = close(d), n = 3, a = a and a(d) or nil } end
    return t
  end
  local byDay = candles(93, 99, function() return 1000 end, function() return 10 end)
  for d = 100, 106 do byDay[d] = { c = 1500, n = 3, a = 25 } end
  local R = P.CompareDays(byDay, 100)
  eq(R.ok, true, "compare ok"); eq(R.before.days, 7, "7 days before"); eq(R.after.days, 7, "7 days after")
  near(R.before.close, 1000, "before close"); near(R.after.close, 1500, "after close")
  near(R.closePct, 50, "close +50%"); near(R.volumePct, 150, "volume +150%")
  -- median, not mean: one outlier day does not move it
  byDay[101] = { c = 90000, n = 3, a = 25 }
  near(P.CompareDays(byDay, 100).after.close, 1500, "median resists an outlier")
  -- exactly 3 days per side is enough, 2 is not
  local thin = { [97] = { c = 100, n = 2 }, [98] = { c = 100, n = 2 }, [99] = { c = 100, n = 2 },
    [100] = { c = 50, n = 1 }, [101] = { c = 50, n = 1 }, [102] = { c = 50, n = 1 } }
  R = P.CompareDays(thin, 100)
  eq(R.ok, true, "3 days a side is enough"); near(R.closePct, -50, "close -50%"); near(R.volumePct, -50, "volume falls back to n")
  thin[102] = nil
  R = P.CompareDays(thin, 100)
  eq(R.ok, false, "2 days after is not enough"); eq(R.reason, "not enough data", "reason")
  eq(P.CompareDays(nil, 100).ok, false, "no candles")
  eq(P.CompareDays({}, 100).reason, "not enough data", "empty candles")
  -- days outside the window do not count
  local far = candles(80, 92, function() return 1 end)
  eq(P.CompareDays(far, 100).before.days, 0, "days before the window are ignored")
  -- a custom window
  byDay[101] = { c = 1500, n = 3, a = 25 }
  eq(P.CompareDays(byDay, 100, 3).before.days, 3, "days=3 window")

  -- Compare through the db: day numbers come from the marker time and the Market day 0
  fresh()
  local db = A.DB.Get()
  local marker = { id = "t", t = NOW, label = "T" }
  local md = A.Market.DayOf(NOW)
  db.candles = { ["13457"] = {} }
  for d = md - 7, md + 6 do db.candles["13457"][d] = { c = d < md and 200 or 300, n = 2 } end
  R = P.Compare(13457, marker, nil, db)
  eq(R.ok, true, "Compare reads db.candles"); near(R.closePct, 50, "Compare change")
  eq(P.Compare("999", marker, 7, db).ok, false, "unknown item has not enough data")

  -- ## Raid prep: gap and cost
  fresh()
  db = A.DB.Get()
  st = db.settings
  eq(#P.RAID_PREP, 15, "15 verified items")
  eq(#P.RaidIDs(), 15, "RaidIDs")
  A.Inventory.Set(db, "Jandro-Realm", "bags", { [13457] = 8, [13468] = 5 }, NOW)
  A.Inventory.Set(db, "Alt-Realm", "bank", { [13457] = 4 }, NOW)
  A.Inventory.Set(db, "Alt-Realm", "mail", { [6049] = 3 }, NOW)
  local prices = { [13457] = 1000, [13468] = 500000 }
  local function priceOf(id) return prices[id] end
  local rows, T = P.RaidPrep(db, st, NOW, priceOf)
  eq(#rows, 15, "a row per item")
  local byId = {}
  for _, r in ipairs(rows) do byId[r.id] = r end
  eq(byId[13457].target, 20, "default target"); eq(byId[13457].owned, 12, "owned across alts")
  eq(byId[13457].gap, 8, "gap"); eq(byId[13457].cost, 8000, "cost at market price")
  eq(byId[13468].gap, 0, "owned more than the target: no gap"); eq(byId[13468].cost, 0, "no cost without a gap")
  eq(byId[6049].owned, 3, "mail counts"); eq(byId[6049].gap, 7, "gap 10-3"); eq(byId[6049].price, nil, "no price"); eq(byId[6049].cost, 0, "unpriced has no cost")
  eq(byId[13457].name, "Greater Fire Protection Potion", "built-in name when none is known")
  eq(T.cost, 8000, "total cost counts priced gaps only")
  eq(T.unpriced, 13, "items with a gap and no price")
  eq(T.gapUnits, 141, "gap units")
  -- own targets win; reset returns the default
  eq(P.SetTarget(st, 13457, 12), true, "set target")
  rows = P.RaidPrep(db, st, NOW, priceOf)
  eq(rows[1].target, 12, "user target"); eq(rows[1].gap, 0, "gap closed"); eq(rows[1].cost, 0, "cost zero")
  eq(P.SetTarget(st, 13457, 0), true, "target 0 allowed"); eq(P.Target(st, 13457), 0, "target 0 kept")
  eq(select(1, P.SetTarget(st, 13457, 1.5)), false, "fractional target refused")
  eq(select(1, P.SetTarget(st, 1234, 5)), false, "not a raid item")
  eq(P.SetTarget(st, 13457, nil), true, "reset"); eq(P.Target(st, 13457), 20, "default again"); eq(st.raidTargets, nil, "table dropped")
  -- ignored characters are not counted
  st.ignoredChars = { ["Alt-Realm"] = true }
  rows = P.RaidPrep(db, st, NOW, priceOf)
  eq(rows[1].owned, 8, "ignored character left out")
  st.ignoredChars = nil
  -- shopping specs: only gaps, exact name, quantity = gap
  rows = P.RaidPrep(db, st, NOW, priceOf, function(id) return id == 13457 and "GFPP" or nil end)
  local specs = P.ShoppingSpecs(rows)
  eq(#specs, 14, "14 items have a gap"); eq(specs[1].searchString, "GFPP", "name from nameOf"); eq(specs[1].quantity, 8, "quantity is the gap")
  eq(specs[1].isExact, true, "exact search")
  -- everything owned: nothing to buy
  for _, e in ipairs(P.RAID_PREP) do st.raidTargets = st.raidTargets or {}; st.raidTargets[e.id] = 0 end
  eq(#P.ShoppingSpecs((P.RaidPrep(db, st, NOW, priceOf))), 0, "no gap, no specs")

  -- ## Watch preset
  fresh()
  db = A.DB.Get(); st = db.settings
  st.watchGroups = { { id = "ungrouped", name = "Ungrouped", items = { "5" } } }
  local W = A.Market.WatchItems
  eq(P.Watch(st, db, NOW), 15, "15 added"); eq(#W(st), 16, "watchlist grown"); eq(W(st)[1], "5", "existing pin kept")
  eq(P.Watch(st, db, NOW), 0, "idempotent"); eq(#W(st), 16, "no duplicates")
end

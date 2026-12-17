-- Tests for Source/Ledger/Phases.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P = A.Phases
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-9, true, label .. " (got " .. tostring(got) .. ")") end

  -- ## Markers
  fresh()
  local st = A.DB.Get().settings
  eq(#P.Markers(st), 0, "no marker is built in: the raid unlock is a marker in the save (DB.AddLegacyMarker)")
  local m1, e1 = P.Add(st, "2026-12-20", "Patch day")
  eq(e1, nil, "add ok"); eq(m1.id, "u1", "first user id"); eq(date("%Y-%m-%d %H:%M", m1.t), "2026-12-20 00:00", "user date at local midnight")
  local m2 = P.Add(st, "2026-12-01", "Early")
  eq(m2.id, "u2", "second user id")
  local ms = P.Markers(st)
  eq(#ms, 2, "two markers"); eq(ms[1].label, "Early", "sorted by time"); eq(ms[2].label, "Patch day", "latest last")
  eq(select(2, P.Add(st, "12/20/2026", "x")), "date must be YYYY-MM-DD", "bad date format")
  eq(select(2, P.Add(st, "2026-02-31", "x")), "not a real date", "impossible date")
  eq(select(2, P.Add(st, "2026-12-20", "  ")), "a label is needed", "empty label")
  eq(#P.Markers(st), 2, "failed adds change nothing")
  eq(P.Remove(st, "nope"), false, "unknown id")
  eq(P.Remove(st, "u1"), true, "remove user marker")
  eq(#P.Markers(st), 1, "marker gone")
  local m3 = P.Add(st, "2027-01-02", "Later")
  eq(m3.id, "u3", "ids are not reused within the list")
  P.Remove(st, "u2"); P.Remove(st, "u3")
  eq(st.phaseMarkers, nil, "empty list is dropped")
  -- a day: "YYYY-MM-DD" (one-digit month and day too) -> the canonical day and its local midnight
  local day, t = P.ParseDay(" 2026-12-9 ")
  eq(day, "2026-12-09", "day normalised"); eq(t, P.Midnight(2026, 12, 9), "its midnight")
  eq(date("%Y-%m-%d %H:%M", t), "2026-12-09 00:00", "local midnight")
  eq(select(2, P.ParseDay(nil)), "date must be YYYY-MM-DD", "no day")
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
  eq(R.ok, true, "3 days a side is enough"); near(R.closePct, -50, "close -50%"); eq(R.volumePct, nil, "no listed quantity, no volume: the scan count n is not volume")
  -- FAL-628: a side with the listed quantity on fewer than MIN_DAYS days has no volume, however many scans it had
  local mixed = candles(93, 99, function() return 1000 end, function() return 200 end)
  for d = 100, 106 do mixed[d] = { c = 1000, n = 4 } end
  R = P.CompareDays(mixed, 100)
  eq(R.ok, true, "mixed: the closes compare"); eq(R.after.volume, nil, "mixed: the scan-only side has no volume"); eq(R.volumePct, nil, "mixed: no -98% from n=4 against a=200")
  mixed[100], mixed[101] = { c = 1000, n = 4, a = 100 }, { c = 1000, n = 4, a = 100 }
  eq(P.CompareDays(mixed, 100).volumePct, nil, "mixed: 2 days with a are not enough")
  mixed[102] = { c = 1000, n = 4, a = 100 }
  near(P.CompareDays(mixed, 100).volumePct, -50, "mixed: 3 days with a on each side give the volume")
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
end

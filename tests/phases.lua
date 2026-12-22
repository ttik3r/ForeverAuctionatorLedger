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
  local md = P.MarketDay(marker.t)
  db.candles = { ["13457"] = {} }
  for d = md - 7, md + 6 do db.candles["13457"][d] = { c = d < md and 200 or 300, n = 2 } end
  R = P.Compare(13457, marker, nil, db)
  eq(R.ok, true, "Compare reads db.candles"); near(R.closePct, 50, "Compare change")
  eq(P.Compare("999", marker, 7, db).ok, false, "unknown item has not enough data")

  -- ## FAL-631: a marker typed in either order, with an error that says what to fix
  local d1, t1, n1 = P.ParseEntry("2026-12-05 Raid release")
  eq(d1, "2026-12-05", "date first: the day"); eq(t1, P.Midnight(2026, 12, 5), "date first: its midnight"); eq(n1, "Raid release", "date first: the name")
  local d2, _, n2 = P.ParseEntry("  Raid release   2026-12-5 ")
  eq(d2, "2026-12-05", "date last: the day, normalised"); eq(n2, "Raid release", "date last: the name, trimmed")
  eq(select(3, P.ParseEntry("Faire - 2026-12-07")), "Faire", "a dash between name and date is not part of the name")
  eq(select(3, P.ParseEntry("Raid 2026-12-05 opens")), "Raid opens", "a date in the middle leaves the words around it")
  eq(select(2, P.ParseEntry("Raid release 12/05/2026")), "No date found: write it as 2026-12-05", "another date format: no date found")
  eq(select(2, P.ParseEntry("Raid release")), "No date found: write it as 2026-12-05", "no date at all")
  eq(select(2, P.ParseEntry("2026-02-30 Raid")), "2026-02-30 is not a real date", "an impossible date is named")
  eq(select(2, P.ParseEntry("2026-13-01 Raid")), "2026-13-01 is not a real date", "month 13 is named")
  eq(select(2, P.ParseEntry(" 2026-12-05  ")), "Add a name for the date", "a date without a name")
  eq(P.ParseEntry("120261-12-05 x"), nil, "five digits are no year")

  -- ## FAL-631: the default marker, the days begun and the window
  local today = A.Util.DayStart(NOW)
  local function mk(id, daysAgo) return { id = id, t = A.Util.DayStart(today, -daysAgo), label = id } end
  eq(P.DaysIn(mk("t", 0), NOW), 1, "a marker today: its first day has begun")
  eq(P.DaysIn(mk("p", 2), NOW), 3, "two days ago: three days begun")
  eq(P.DaysIn(mk("old", 30), NOW), P.DAYS, "an old marker: capped at the window")
  eq(P.DaysIn(mk("f", -3), NOW), 0, "a future marker: no day begun")
  local old, ready, fresh2, future = mk("old", 20), mk("ready", 2), mk("fresh", 1), mk("future", -4)
  eq(P.Default({ old, ready, fresh2, future }, NOW).id, "ready", "the latest marker with 3 days after it, not the newest")
  eq(P.Default({ fresh2, future }, NOW).id, "fresh", "none has 3 days: the latest begun")
  eq(P.Default({ future }, NOW).id, "future", "only a future marker: it")
  eq(P.Default({}, NOW), nil, "no marker: none")
  local w = P.Window(mk("w", 4), NOW)
  eq(w.beforeFrom, A.Util.DayStart(today, -11), "before starts 7 days before the marker")
  eq(w.beforeTo, A.Util.DayStart(today, -5), "before ends the day before the marker")
  eq(w.afterFrom, A.Util.DayStart(today, -4), "after starts on the marker day")
  eq(w.afterTo, A.Util.DayStart(today, 2), "after ends on its 7th day")
  eq(w.days, 5, "5 of 7 days begun"); eq(w.startsIn, 0, "begun: starts in 0")
  eq(P.Window(mk("f", -3), NOW).startsIn, 3, "a marker in 3 days starts in 3")
  -- the days are your local calendar days at any time of day and across a summer time change (EU, US and Australian
  -- change days and the days after), and the marker's Market day is its own with Auctionator's local day 0 too
  local function at(y, m, d, h, mi) return os.time({ year = y, month = m, day = d, hour = h, min = mi }) end
  local day0 = P.Midnight(2020, 1, 1)
  for _, c in ipairs({ { 2027, 1, 15 }, { 2027, 3, 14 }, { 2027, 3, 15 }, { 2027, 3, 28 }, { 2027, 3, 29 }, { 2027, 4, 4 },
    { 2027, 4, 5 }, { 2027, 10, 3 }, { 2027, 10, 31 }, { 2027, 11, 1 }, { 2027, 11, 7 }, { 2027, 7, 1 } }) do
    local y, mo, d = c[1], c[2], c[3]
    local on = string.format("%04d-%02d-%02d", y, mo, d)
    for _, hm in ipairs({ { 0, 30 }, { 11, 50 }, { 23, 30 } }) do
      local now, when = at(y, mo, d, hm[1], hm[2]), string.format(" (%s %02d:%02d)", on, hm[1], hm[2])
      eq(P.DaysIn({ t = P.Midnight(y, mo, d) }, now), 1, "a marker today: day 1" .. when)
      eq(P.DaysIn({ t = P.Midnight(y, mo, d - 2) }, now), 3, "two days ago: three days" .. when)
      eq(P.Window({ t = P.Midnight(y, mo, d + 3) }, now).startsIn, 3, "in 3 days: starts in 3" .. when)
      eq(P.Window({ t = P.Midnight(y, mo, d + 1) }, now).startsIn, 1, "tomorrow: starts in 1" .. when)
    end
    eq(P.MarketDay(P.Midnight(y, mo, d), day0), math.floor((P.Midnight(y, mo, d) - day0) / 86400 + 0.5),
      "the Market day of a marker on " .. on .. " with a local day 0")
  end

  -- ## FAL-631: the rows, biggest price move first, and where the items come from
  fresh()
  db = A.DB.Get()
  local m0 = mk("m0", 10)
  local md0 = P.MarketDay(m0.t)
  db.candles = {}
  local function series(id, before, after)
    local c = {}
    for d = md0 - 7, md0 + 6 do c[d] = { c = d < md0 and before or after, n = 2, a = 10 } end
    db.candles[tostring(id)] = c
  end
  series(2589, 100, 110)  -- +10%
  series(4306, 100, 60)   -- -40%
  series(2592, 100, 125)  -- +25%
  for _, id in ipairs({ 2589, 4306, 2592, 14047 }) do A.Market.TogglePin(db.settings, tostring(id), db, NOW) end
  local rows, src = P.Rows(db, db.settings, NOW, m0)
  local ids = {}
  for _, r in ipairs(rows) do ids[#ids + 1] = r.itemID end
  eq(src.pinned, true, "pinned items: the source is your watchlist")
  eq(table.concat(ids, ","), "4306,2592,2589,14047", "biggest move first, whatever its sign; no data last")
  eq(rows[4].R.ok, false, "the item without candles has not enough data")
  for i = 1, 20 do A.Market.TogglePin(db.settings, tostring(30000 + i), db, NOW) end
  rows, src = P.Rows(db, db.settings, NOW, m0)
  eq(#rows, P.MAX_ITEMS, "the first 15 watched items are compared"); eq(src.total, 24, "the source counts every watched item")
end

-- Tests for AHL-60: craft profit loop (Ledger/CraftLoop.lua).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local CL, C = A.CraftLoop, A.Crafts
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local CHAR = "Jandro-Realm"
  local MIN = 60
  local T0 = NOW - 3 * 86400
  local price = { [10] = 100, [11] = 50 }
  local function pf(id) return price[id] end

  fresh()
  local db = A.DB.Get()
  eq(#CL.Compute(db, "all", nil, NOW).items, 0, "no crafts: no items")
  eq(CL.Compute(db, "all", nil, NOW).perHour, nil, "no crafts: no rate")
  eq(CL.Hint(nil), nil, "no hint without an item")

  local function craft(t, id, qty, extra)
    local r = C.Record(CHAR, 1, { id, qty }, { { 10, 2 } }, t)
    for k, v in pairs(extra or {}) do r[k] = v end
    C.Add(db, r)
  end
  local function sale(t, id, qty, gross)
    table.insert(db.sales, { id = #db.sales + 1, t = t, char = CHAR, itemID = id, qty = qty, gross = gross, cut = gross * 0.05 })
  end
  -- Session 1: item 40, three crafts of 5 at 0, 4 and 8 minutes (reagents 200 per craft = 40 per unit).
  craft(T0, 40, 5); craft(T0 + 4 * MIN, 40, 5); craft(T0 + 8 * MIN, 40, 5)
  -- 20 minutes later: session 2 (gap over 10 minutes): item 41, two crafts of 1, one minute apart.
  craft(T0 + 28 * MIN, 41, 1, { cost = 500 }); craft(T0 + 29 * MIN, 41, 1, { cost = 700 })
  sale(T0 - MIN, 40, 3, 9999)           -- before the first craft: not counted
  sale(T0 + 60 * MIN, 40, 4, 800)
  sale(T0 + 90 * MIN, 40, 2, 400)
  sale(T0 + 60 * MIN, 41, 1, 3000)
  db.inv[CHAR] = { bags = { [40] = 6 }, bank = { [40] = 2 }, mail = {}, t = {} }
  db.inv["Alt-Realm"] = { bags = { [40] = 1 }, t = {} }

  local R = CL.Compute(db, "all", nil, NOW, nil, { priceFn = pf })
  local a, b = R.byID[40], R.byID[41]
  eq(a.made, 15, "made 15 of item 40"); eq(a.sold, 6, "sold 6 since the first craft")
  eq(a.held, 9, "held across characters and locations")
  near(a.cost, 40, "reagent cost per unit at market (2 x 100 / 5)")
  near(a.net, 1140, "net = gross - cut (1200 - 60)")
  eq(a.profit, 1140 - 40 * 6, "profit on the sold units only (partial sale)")
  eq(b.made, 2, "item 41 made"); eq(b.sold, 1, "item 41 sold"); eq(b.held, 0, "item 41 not held")
  near(b.cost, 600, "recorded cost per unit")
  eq(b.profit, 2850 - 600, "item 41 profit at the recorded cost")
  eq(R.made, 17, "total made"); eq(R.sold, 7, "total sold"); eq(R.held, 9, "total held")
  eq(R.profit, a.profit + b.profit, "total profit")
  eq(R.items[1].itemID, 41, "best profit first")

  -- Sessions: [0, 8] min -> 9 min; [28, 29] -> 2 min. 11 minutes in all.
  eq(#R.sessions, 2, "two sessions")
  eq(R.sessions[1].duration, 9 * MIN, "session 1 = last - first + 1 minute")
  eq(R.sessions[2].duration, 2 * MIN, "session 2 duration")
  near(R.hours, 11 / 60, "total craft hours")
  eq(R.perHour, math.floor(R.profit / (11 / 60) + 0.5), "profit per craft hour")
  near(a.hours, 9 / 60, "item 40 hours: session 1 only"); near(b.hours, 2 / 60, "item 41 hours: session 2 only")
  eq(a.perHour, math.floor(a.profit / (9 / 60) + 0.5), "per-item profit per hour")
  near(CL.UnitsPerHour(db, 40, NOW), 100, "units per craft hour: 15 units in a 9 minute session")
  near(CL.UnitsPerHour(db, 41, NOW), 60, "units per craft hour of the second item: 2 units in a 2 minute session")
  eq(CL.UnitsPerHour(db, 999, NOW), nil, "no craft on record: no pace")
  eq(CL.Hint(a), "Made 15 · sold 6 · " .. A.Util.CoinsShort(a.perHour) .. "/h", "profession window hint")

  -- A gap under 10 minutes joins a session; exactly 10 minutes splits.
  fresh(); db = A.DB.Get()
  craft(T0, 40, 1); craft(T0 + 10 * MIN - 1, 40, 1); craft(T0 + 20 * MIN - 2, 40, 1)
  eq(#CL.Compute(db, "all", nil, NOW).sessions, 1, "gaps under 10 minutes join")
  fresh(); db = A.DB.Get()
  craft(T0, 40, 1); craft(T0 + 10 * MIN, 40, 1)
  eq(#CL.Compute(db, "all", nil, NOW).sessions, 2, "a 10 minute gap splits")
  C.Add(db, C.Record("Alt-Realm", 1, { 40, 1 }, {}, T0 + MIN))
  eq(#CL.Compute(db, "all", nil, NOW).sessions, 3, "sessions are per character")
  eq(#CL.Compute(db, "all", "Alt-Realm", NOW).sessions, 1, "character filter")

  -- Unknown cost: no profit, no rate; sales beyond what was crafted are capped at the units made.
  fresh(); db = A.DB.Get()
  craft(T0, 40, 2)
  sale(T0 + 5 * MIN, 40, 5, 1000)
  R = CL.Compute(db, "all", nil, NOW, nil, { priceFn = function() return nil end })
  eq(R.byID[40].cost, nil, "unpriced reagents: no cost"); eq(R.byID[40].profit, nil, "no cost: no profit")
  eq(R.byID[40].perHour, nil, "no profit: no per-item rate"); eq(R.sold, 5, "sold still counted")
  R = CL.Compute(db, "all", nil, NOW, nil, { priceFn = pf })
  eq(R.byID[40].profit, math.floor(950 / 5 * 2 - 100 * 2 + 0.5), "profit counts only the crafted units")

  -- Range: crafts outside it are left out.
  fresh(); db = A.DB.Get()
  craft(NOW - 40 * 86400, 40, 3); craft(NOW - 86400, 41, 1, { cost = 10 })
  R = CL.Compute(db, "7d", nil, NOW)
  eq(R.byID[40], nil, "old craft outside the range"); eq(R.made, 1, "recent craft inside")
  eq(CL.Compute(db, "all", nil, NOW).made, 4, "all time sees both")

  -- Garbage records do not break it.
  table.insert(db.crafts, { t = NOW }); table.insert(db.crafts, { t = NOW, itemID = 40, qty = "x" })
  eq(CL.Compute(db, "all", nil, NOW).made, 4, "garbage crafts ignored")
end

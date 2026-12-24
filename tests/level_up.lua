-- Level up planner (Ledger/LevelUp.lua): colours and skill-ups, the threshold formula, colour drift, cost
-- basis vs market, the resale credit, the step choice by net cost per point, held reagents, the shopping
-- list, the recorder capture and the edge cases (target reached, no recipes, cooldowns, cap, stuck).
return function(A, eq, fresh, NOW)
  local LU, M = A.LevelUp, A.Market
  local oldFair, oldName, oldPrint = M.FairPrice, M.NameOf, A.Print
  local market = { [10] = 10, [11] = 12, [12] = 50, [100] = 400, [101] = 30 }
  local names = { [10] = "Linen", [11] = "Thread", [12] = "Dye", [100] = "Bolt", [101] = "Gem" }
  M.FairPrice = function(id) return market[id] end
  M.NameOf = function(id) return names[id] end
  local function marketOf(id) return market[id] end
  local function noCost() return nil end
  local function base(extra)
    local o = { prof = "Tailoring", current = 50, target = 60, held = {}, costOf = noCost, marketOf = marketOf,
      chanceOf = function() return nil end, cut = 0.05 }
    for k, v in pairs(extra or {}) do o[k] = v end
    return o
  end

  -- ## Colours from the client and skill-ups per colour
  eq(LU.Colour("optimal"), "orange", "skillType optimal = orange"); eq(LU.Colour("medium"), "yellow", "medium = yellow")
  eq(LU.Colour("easy"), "green", "easy = green"); eq(LU.Colour("trivial"), "grey", "trivial = grey")
  eq(LU.Colour("header"), nil, "header is no colour"); eq(LU.Colour(0), "orange", "enum 0 = optimal")
  eq(LU.Colour(3), "grey", "enum 3 = trivial")
  local oldEnum = Enum
  Enum = { TradeskillRelativeDifficulty = { Optimal = 5, Medium = 6, Easy = 7, Trivial = 8 } }
  eq(LU.Colour(7), "green", "client enum values used when present"); eq(LU.Colour(0), nil, "unknown enum value")
  Enum = oldEnum
  for colour, want in pairs({ orange = 1, yellow = 0.75, green = 0.25, grey = 0 }) do
    local got, c, est = LU.SkillUps({ d = { [colour] = { 40, 60 } } }, 50)
    eq(got, want, "skill-ups per craft: " .. colour); eq(c, colour, "colour at an observed skill: " .. colour)
    eq(est, false, "observed: not an estimate (" .. colour .. ")")
  end
  eq(LU.SkillUps({ d = { orange = { 40, 60 } }, su = 2 }, 50), 2, "orange crafts giving 2 points")
  eq(LU.SkillUps({}, 50), nil, "no colour data")

  -- ## Thresholds: the standard formula
  local th = { th = { yellow = 50, grey = 70 } }
  eq(LU.SkillUps(th, 40), 1, "below yellow: always"); eq(LU.SkillUps(th, 60), 0.5, "(grey - skill) / (grey - yellow)")
  eq(LU.SkillUps(th, 70), 0, "grey: never")
  eq(select(2, LU.SkillUps(th, 60)), "green", "green from the midpoint"); eq(select(2, LU.SkillUps(th, 55)), "yellow", "yellow")
  -- SkillUp's Working Overtime estimate (AGB-661): mul and add raise a yellow or green chance, capped at 1
  local function near(x, want, msg) eq(x and math.abs(x - want) < 1e-9, true, msg) end
  near(LU.SkillUps(th, 60, nil, 1.2), 0.6, "green x1.2"); near(LU.SkillUps(th, 51, nil, 1.2), 1, "capped at 1")
  near(LU.SkillUps(th, 40, nil, 1.2), 1, "orange stays 1"); near(LU.SkillUps(th, 70, nil, 1.2), 0, "grey stays 0")
  near(LU.SkillUps(th, 60, nil, 1, 0.2), 0.7, "the legacy bonus adds"); near(LU.SkillUps(th, 51, nil, 1, 0.2), 1, "capped too")
  near(LU.SkillUps({ d = { yellow = { 40, 60 } } }, 50, nil, 1.2), 0.9, "observed yellow 0.75 x1.2")
  near(LU.SkillUps({ d = { orange = { 40, 60 } }, su = 2 }, 50, nil, 1.2), 2, "orange points untouched")
  eq(LU.CleanThresholds({ yellow = 70, grey = 50 }), nil, "thresholds out of order dropped")
  local rt = LU.ReadThresholds({ trivialSkillLineRankLow = 25, trivialSkillLineRankHigh = 65, minSkillLineRank = 1 })
  eq(rt.yellow, 25, "yellow from the recipe info"); eq(rt.grey, 65, "grey from the recipe info"); eq(rt.green, 45, "green midpoint")
  eq(rt.orange, 1, "orange from the recipe info"); eq(LU.ReadThresholds({ name = "x" }), nil, "no thresholds in the info")

  -- ## Drift without thresholds: the last observation below holds until the next one
  local drift = { d = { orange = { 50, 54 }, yellow = { 58, 58 } } }
  local c, est = LU.ColourAt(drift, 56)
  eq(c, "orange", "between observations: the last colour below"); eq(est, true, "between observations: estimate")
  c, est = LU.ColourAt(drift, 45)
  eq(c, "orange", "below every observation: the first one above"); eq(est, true, "below: estimate")
  eq(LU.ColourAt(drift, 70), "yellow", "above every observation: the last one")
  local obs = {}
  LU.Observe(obs, 50, "orange"); LU.Observe(obs, 60, "orange"); LU.Observe(obs, 55, "yellow")
  eq(obs.d.orange[2], 54, "a later easier colour trims the harder range"); eq(obs.d.yellow[1], 55, "yellow stored")
  LU.Observe(obs, 52, "grey")
  eq(obs.d.yellow, nil, "contradicted range dropped"); eq(obs.d.orange[2], 51, "orange trimmed below grey")
  eq(LU.Observe(obs, "x", "orange"), false, "garbage skill ignored")

  -- ## Cost basis vs market, resale credit
  local rec = { o = 100, q = 1, r = { { 10, 2 }, { 11, 1 } } }
  local v = LU.CraftValue(rec, { costOf = noCost, marketOf = marketOf, cut = 0.05 })
  eq(v.gross, 32, "reagents at market when no cost basis"); eq(v.fromCost, 0, "no reagent at cost"); eq(v.credit, 0, "no sell chance: no credit")
  v = LU.CraftValue(rec, { costOf = function(id) return id == 10 and 4 or nil end, marketOf = marketOf, cut = 0.05 })
  eq(v.gross, 8 + 12, "cost basis wins over market"); eq(v.fromCost, 1, "one reagent at cost")
  eq(LU.CraftValue(rec, { costOf = function() return 0 end, marketOf = marketOf }).gross, 0, "a cost basis of 0 counts")
  v = LU.CraftValue(rec, { costOf = noCost, marketOf = marketOf, chanceOf = function() return 0.5 end, cut = 0.05 })
  eq(v.credit, 152, "credit = market x 0.8 (haircut) x (1 - cut) x own sell chance"); eq(v.net, 32 - 152, "net = gross - credit")
  -- AGB-561: with the AH's weekly volume, the whole craft counts at the discounted price, capped by the plan
  v = LU.CraftValue(rec, { costOf = noCost, marketOf = marketOf, chanceOf = function() return 0.5 end, cut = 0.05,
    volumeOf = function() return 22 end, vendorOf = function() return 25 end })
  eq(v.credit, 304, "volume data: market x 0.8 x (1 - cut), no sell chance"); eq(v.cap, 5, "cap = a quarter of 22 a week, whole units")
  eq(v.vendor, 25, "units above the cap at the vendor price")
  -- AGB-606: the sell verdict (SellAdvisor.Evaluate) picks the way; vendor sends every unit there, with or without volume
  local toVendor = function() return { best = "vendor", net = 400 } end
  for _, week in ipairs({ 22, false }) do
    v = LU.CraftValue(rec, { costOf = noCost, marketOf = marketOf, chanceOf = function() return 0.5 end, cut = 0.05,
      volumeOf = function() return week or nil end, vendorOf = function() return 400 end, verdictOf = toVendor })
    eq(v.cap .. "/" .. v.credit .. "/" .. v.vendor, "0/400/400", "the verdict says vendor: every unit there (volume " .. tostring(week) .. ")")
  end
  v = LU.CraftValue(rec, { costOf = noCost, marketOf = marketOf, cut = 0.05, volumeOf = function() return 22 end,
    vendorOf = function() return 25 end, verdictOf = function() return { best = "ah", net = 350 } end })
  eq(v.cap .. "/" .. v.credit .. "/" .. v.vendor, "5/304/25", "the verdict says AH: the AH share and the rest at the vendor")
  v = LU.CraftValue(rec, { costOf = noCost, cut = 0.05, verdictOf = function() return { best = "vendor", net = 25 } end,
    marketOf = function(id) if id ~= 100 then return marketOf(id) end end })
  eq(v.cap .. "/" .. v.credit, "0/25", "no AH price: the vendor's counts")
  eq(LU.CraftValue({ o = 100, r = { { 13, 1 } } }, { costOf = noCost, marketOf = marketOf }), nil, "unpriced reagent")
  fresh()
  local db = A.DB.Get()
  local src = LU.Sources(db, NOW)
  eq(src.chanceOf(100), nil, "never posted: no own sell chance, so no credit")
  eq(src.volumeOf(100), nil, "no scans and no sales: no weekly volume, so no cap")
  do -- the real sources take the Bags and tooltip sell verdict (AGB-606), read once per item
    local SA = A.SellAdvisor
    local realEval, calls = SA.Evaluate, 0
    SA.Evaluate = function(it) calls = calls + 1; return it.itemID == 100 and { best = "vendor", net = 9 } or nil end
    local s = LU.Sources(db, NOW)
    s.marketOf = function(id) return id ~= 100 and marketOf(id) or 400 end
    v = LU.CraftValue(rec, s); LU.CraftValue(rec, s)
    SA.Evaluate = realEval
    eq(v.cap .. "/" .. v.credit .. " " .. calls, "0/9 1", "the real sources count what the sell verdict says, priced once")
  end

  -- ## Step choice by cost per point
  local recipes = {
    [1] = { n = "Bolt", p = "Tailoring", o = 100, q = 1, r = { { 10, 2 } }, d = { orange = { 1, 100 } } },  -- 20 a point
    [2] = { n = "Gem", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, d = { yellow = { 1, 100 } } },  -- 12 / 0.75 = 16 a point
    [3] = { n = "Other trade", p = "Mining", o = 101, q = 1, r = { { 11, 1 } }, d = { orange = { 1, 100 } } }, -- cheaper, other profession
  }
  local res = LU.Plan(db, base({ recipes = recipes }))
  eq(#res.steps, 1, "one step"); eq(res.steps[1].name, "Gem", "cheapest per point, not per craft")
  eq(res.steps[1].crafts, 14, "10 points at 0.75 a craft: 14 crafts"); eq(res.steps[1].gross, 168, "gross = crafts x cost")
  eq(res.steps[1].from, 50, "from"); eq(res.steps[1].to, 60, "to"); eq(res.to, 60, "plan reaches the target")
  eq(res.gross, 168, "total gross"); eq(res.net, 168, "no credit: net = gross"); eq(res.estimate, false, "observed colours: no estimate")
  res = LU.Plan(db, base({ recipes = recipes, chanceOf = function(id) return id == 100 and 0.5 or nil end }))
  eq(res.steps[1].name, "Bolt", "the resale credit changes the pick"); eq(res.steps[1].crafts, 10, "orange: a craft a point")
  eq(res.steps[1].credit, 1520, "step credit"); eq(res.steps[1].net, 200 - 1520, "step net")
  eq(res.credit, 1520, "total credit"); eq(res.net, -1320, "total net (a profit)")

  -- the resale cap (AGB-561): at most a quarter of a week's volume (20: 5 Bolts) at the AH over the whole plan
  local week = { volumeOf = function(id) return id == 100 and 20 or nil end, vendorOf = function() return nil end }
  res = LU.Plan(db, base({ recipes = recipes, volumeOf = week.volumeOf, vendorOf = week.vendorOf }))
  eq(res.steps[1].name .. res.steps[1].from .. "-" .. res.steps[1].to, "Bolt50-55", "Bolt while its AH units last")
  eq(res.steps[1].credit, 5 * 304, "5 Bolts at the discounted AH price"); eq(res.steps[2].name, "Gem", "then Gem: no vendor price")
  local capped = { [1] = { n = "Bolt", p = "Tailoring", o = 100, q = 1, r = { { 10, 2 } }, d = { orange = { 1, 51 }, grey = { 52, 100 } } },
    [4] = { n = "Bolt Again", p = "Tailoring", o = 100, q = 1, r = { { 10, 2 } }, d = { orange = { 52, 100 } } },
    [2] = recipes[2] }
  local o = base({ recipes = capped, volumeOf = week.volumeOf, vendorOf = function(id) return id == 100 and 25 or nil end })
  o.curve = {}
  res = LU.Plan(db, o)
  eq(res.steps[1].crafts .. "/" .. res.steps[2].name .. "/" .. res.steps[2].crafts, "2/Bolt Again/8", "two steps making Bolts")
  eq(res.steps[2].credit, 3 * 304 + 5 * 25, "the cap spans the plan: 3 AH units left after the first step, the rest at the vendor")
  eq(res.credit, 5 * 304 + 5 * 25, "total credit"); eq(res.net, 200 - (5 * 304 + 5 * 25), "total net")
  eq(res.steps[1].ahUnits .. "/" .. res.steps[1].vendorUnits .. " " .. res.steps[2].ahUnits .. "/" .. res.steps[2].vendorUnits,
    "2/0 3/5", "each step says how many units count at the AH and how many at the vendor (AGB-587)")
  eq(res.steps[1].r, capped[1].r, "a step carries its recipe's reagents")
  eq(o.curve.net[60], res.net, "the curve ends at the plan's net")
  eq(o.curve.net[53], LU.Plan(db, base({ recipes = capped, target = 53, volumeOf = week.volumeOf,
    vendorOf = function(id) return id == 100 and 25 or nil end })).net, "the curve at 53 = the net of a plan to 53")
  res = LU.Plan(db, base({ recipes = recipes, volumeOf = week.volumeOf, vendorOf = week.vendorOf,
    verdictOf = function(id) if id == 100 then return { best = "vendor", net = 400 } end end }))
  eq(res.steps[1].name .. " " .. res.steps[1].ahUnits .. "/" .. res.steps[1].vendorUnits .. " " .. res.steps[1].credit, "Bolt 0/10 4000",
    "the verdict says vendor: every Bolt to a vendor, none at the AH (AGB-606)")

  -- switch when the colour drifts: Gem goes green at 55, Bolt is cheaper from there
  recipes[2].d = { yellow = { 1, 54 }, green = { 55, 100 } }
  res = LU.Plan(db, base({ recipes = recipes }))
  eq(#res.steps, 2, "two steps"); eq(res.steps[1].name .. res.steps[1].from .. "-" .. res.steps[1].to, "Gem50-55", "Gem while yellow")
  eq(res.steps[2].name .. res.steps[2].from .. "-" .. res.steps[2].to, "Bolt55-60", "Bolt once Gem is green")
  eq(res.steps[1].colour, "yellow", "step colour"); eq(res.steps[1].crafts, 7, "5 points at 0.75: 7 crafts")

  -- a kept route (AGB-568): its steps stand while their recipes give skill-ups, cheaper or not
  res = LU.Plan(db, base({ recipes = recipes, kept = { { id = 1, from = 50, to = 60 } } }))
  eq(#res.steps .. res.steps[1].name .. res.steps[1].from .. "-" .. res.steps[1].to, "1Bolt50-60", "the kept step stands though Gem is cheaper at first")
  eq(res.steps[1].kept, true, "marked kept"); eq(res.kept, 1, "one kept step"); eq(res.dropped, nil, "nothing dropped")
  res = LU.Plan(db, base({ recipes = recipes, current = 53, kept = { { id = 1, from = 50, to = 55 } } }))
  eq(res.steps[1].name .. res.steps[1].from .. "-" .. res.steps[1].to .. "/" .. res.steps[1].crafts, "Bolt53-55/2", "the skill gained drops the points done")
  eq(res.steps[2].name .. res.steps[2].from .. "-" .. res.steps[2].to, "Bolt55-60", "beyond the kept route the plan is free")
  eq(res.steps[2].kept, nil, "a free step on the kept recipe stays its own step")
  eq(#res.reagents .. "/" .. res.reagents[1].want, "1/14", "reagents: what the kept step still needs, then the free one")
  local greyed = { [1] = recipes[1], [2] = { n = "Gem", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, d = { yellow = { 1, 54 }, grey = { 55, 100 } } } }
  res = LU.Plan(db, base({ recipes = greyed, kept = { { id = 2, from = 50, to = 58 }, { id = 1, from = 58, to = 60 } } }))
  eq(res.dropped and res.dropped.name .. "/" .. res.dropped.at .. "/" .. res.dropped.why .. "/" .. res.dropped.index, "Gem/55/grey/1", "a kept recipe gone grey is dropped there")
  eq(res.steps[1].name .. res.steps[1].to .. tostring(res.steps[1].kept), "Gem55true", "the kept part before it stays")
  eq(res.steps[2].name .. res.steps[2].from .. "-" .. res.steps[2].to .. tostring(res.steps[2].kept), "Bolt55-60nil", "the later kept steps are let go")
  res = LU.Plan(db, base({ recipes = recipes, kept = { { id = 99, from = 50, to = 60 } } }))
  eq(res.dropped and res.dropped.name .. "/" .. res.dropped.why, "Recipe 99/unknown", "a recipe no longer known"); eq(res.kept, 0, "nothing kept")
  eq(res.steps[1].name, "Gem", "planned freely")
  greyed[7] = { n = "Unpriced", p = "Tailoring", o = 101, q = 1, r = { { 13, 1 } }, d = { orange = { 1, 100 } } }
  res = LU.Plan(db, base({ recipes = greyed, kept = { { id = 7, from = 50, to = 60 } } }))
  eq(res.dropped and res.dropped.name .. "/" .. res.dropped.why, "Unpriced/unusable", "a recipe with no price")

  -- drift estimate and the threshold formula in a plan
  res = LU.Plan(db, base({ recipes = { [5] = { n = "Drift", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } },
    d = { orange = { 50, 54 }, yellow = { 58, 58 } } } } }))
  eq(res.steps[1].crafts, 11, "8 orange points + 2 yellow: 10.67 crafts, 11"); eq(res.steps[1].estimate, true, "drift marks the step")
  eq(res.estimate, true, "plan marked as an estimate")
  res = LU.Plan(db, base({ current = 60, target = 62, recipes = { [6] = { n = "Exact", p = "Tailoring", o = 101, q = 1,
    r = { { 11, 1 } }, th = { yellow = 50, grey = 70 } } } }))
  eq(res.steps[1].crafts, 5, "formula: 1/0.5 + 1/0.45 = 4.2 crafts, 5"); eq(res.steps[1].estimate, false, "thresholds: exact")

  -- the curve: one plan to the highest target gives the net of the climb to every skill below it, equal to a plan to that
  -- skill (crafts round up per step, so the partial last step counts its crafts so far); the drift step is an estimate
  do
    local curveRecipes = { [1] = recipes[1], [2] = recipes[2],
      [5] = { n = "Drift", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, d = { orange = { 50, 54 }, yellow = { 58, 58 } } } }
    local curve = {}
    local top = LU.Plan(db, base({ recipes = curveRecipes, target = 90, curve = curve }))
    eq(top.to, 90, "the curve plan reaches its top")
    for _, t in ipairs({ 51, 52, 55, 56, 60, 61, 75, 90 }) do
      local one = LU.Plan(db, base({ recipes = curveRecipes, target = t }))
      eq(curve.net[t], one.net, "the curve's net at " .. t .. " is a plan to " .. t .. "'s net")
      eq(curve.est[t], one.estimate, "the curve's estimate flag at " .. t)
    end
    eq(curve.net[50], nil, "no entry for the skill you start at")
    local stuck = {}
    local capped = LU.Plan(db, base({ recipes = { [1] = { n = "Short", p = "Tailoring", o = 100, q = 1, r = { { 10, 2 } }, th = { yellow = 40, grey = 56 } } },
      target = 70, curve = stuck }))
    eq(capped.stuckAt, 56, "a plan with no recipe past grey stops there")
    eq(stuck.net[56] ~= nil and stuck.net[57] == nil, true, "and the curve stops with it")
  end

  -- lo: the lowest skill a recipe can be crafted at. Below it the plan uses another recipe, or is stuck; a recipe that
  -- carries loEst makes its steps an estimate; recipes without lo plan as before
  do
    local early = { n = "Early", p = "Tailoring", o = 100, q = 1, r = { { 10, 2 } }, th = { yellow = 70, grey = 100 }, lo = 1 }
    local late = { n = "Late", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, th = { yellow = 70, grey = 100 }, lo = 55, loEst = true }
    local cheapLate = { [1] = early, [2] = late } -- Late is cheaper per point (12 a craft against 20)
    local r1 = LU.Plan(db, base({ current = 50, target = 60, recipes = cheapLate }))
    eq(r1.to, 60, "with lo, the plan still reaches the target")
    eq(#r1.steps, 2, "Early below Late's lo, then Late")
    eq(r1.steps[1].name .. r1.steps[1].from .. "-" .. r1.steps[1].to, "Early50-55", "the cheaper recipe is not used below its lo")
    eq(r1.steps[2].name .. r1.steps[2].from .. "-" .. r1.steps[2].to, "Late55-60", "and is used from its lo")
    eq(r1.steps[1].estimate, false, "a step on a recipe with an exact lo is exact")
    eq(r1.steps[2].estimate, true, "a step on a recipe whose lo is an estimate is an estimate")
    eq(r1.estimate, true, "so is the plan")
    local c = {}
    LU.Plan(db, base({ current = 50, target = 60, recipes = cheapLate, curve = c }))
    eq(c.est[55], false, "the curve's estimate flag stays off before the estimate step")
    eq(c.est[56], true, "and turns on with it")
    local r2 = LU.Plan(db, base({ current = 40, target = 60, recipes = { [2] = late } }))
    eq(r2.stuckAt, 40, "with only a recipe above the skill: stuck where it starts")
    eq(r2.to, 40, "and no step is taken")
    local noLo = { n = "Free", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, th = { yellow = 70, grey = 100 } }
    eq(LU.Plan(db, base({ current = 40, target = 60, recipes = { [2] = noLo } })).to, 60, "a recipe without lo works at any skill")
  end

  -- an enchant (AGB-572): no product, so the recipe cache skips it; the enchants the Enchanting window showed
  -- (db.enchants) plan by default, at the cost of their materials and with no resale credit
  do
    local keptR, keptE = db.recipes, db.enchants
    db.recipes = { [9100] = { n = "Runed Rod", p = "Enchanting", o = 100, q = 1, r = { { 10, 1 } }, d = { grey = { 1, 300 } } } }
    db.enchants = { [9101] = { n = "Enchant Bracer - Minor Health", p = "Enchanting", r = { { 10, 1 } }, d = { orange = { 1, 300 } } },
      [9102] = { n = "Old Enchant", r = { { 11, 1 } } } }
    local o4 = base({ prof = "Enchanting", current = 28, target = 30, chanceOf = function() return 1 end })
    local r4 = LU.Plan(db, o4)
    local st = r4.steps[1]
    eq(#r4.steps .. "/" .. (st and st.name or "-"), "1/Enchant Bracer - Minor Health", "the enchant plans where the rod is grey")
    eq(st and st.crafts .. "/" .. st.gross .. "/" .. st.credit .. "/" .. st.net, "2/20/0/20", "cost = its materials, no resale credit")
    eq(st and st.itemID, nil, "the step makes no item")
    eq(LU.StepText(st):find("resale", 1, true), nil, "the step's text gives the cost only")
    eq(LU.SummaryText(r4):find("Enchanting 28 to 30: cost", 1, true) ~= nil and LU.SummaryText(r4):find("resale", 1, true) == nil, true,
      "a plan of enchants only has no resale in its summary")
    eq(A.Crafting.AllRecipes(db)[9101], nil, "the enchant stays out of the recipe cache: Crafts never lists it")
    eq(LU.Recipes(db)[9102].p, LU.ClientName("Enchanting"), "an enchant kept before it had a profession counts as Enchanting")
    db.recipes, db.enchants = keptR, keptE
  end
  -- nothing gives skill-ups where the plan starts: no plan, said so (AGB-572); a partial plan keeps its note
  do
    local r5 = LU.Plan(db, base({ prof = "Enchanting", current = 28, target = 30,
      recipes = { [9100] = { n = "Runed Rod", p = "Enchanting", o = 100, q = 1, r = { { 10, 1 } }, d = { grey = { 1, 300 } } } } }))
    eq(#r5.steps .. "/" .. tostring(r5.stuckAt), "0/28", "stuck where it starts")
    eq(LU.SummaryText(r5), "can't plan Enchanting from 28: none of your recipes gives skill-ups there", "no-plan text")
    -- some candidates have no colours yet (enchants kept before AGB-572): the line says how to get them
    local r7 = LU.Plan(db, base({ prof = "Enchanting", current = 28, target = 30,
      recipes = { [9100] = { n = "Runed Rod", p = "Enchanting", o = 100, q = 1, r = { { 10, 1 } }, d = { grey = { 1, 300 } } },
        [9101] = { n = "Old Enchant", p = "Enchanting", r = { { 10, 1 } } }, [9102] = { n = "Older Enchant", p = "Enchanting", r = { { 11, 1 } } } } }))
    eq(LU.SummaryText(r7), "can't plan Enchanting from 28: none of your recipes gives skill-ups there"
      .. "; 2 without skill-up colours: open the profession window to record them", "no-plan text names the recipes with no colours")
    local r6 = LU.Plan(db, base({ recipes = { [7] = { n = "Greyed", p = "Tailoring", o = 101, r = { { 11, 1 } }, d = { orange = { 1, 54 }, grey = { 55, 99 } } } } }))
    eq(LU.SummaryText(r6):find("Tailoring 50 to 55: cost", 1, true) ~= nil and LU.SummaryText(r6):find("; no recipe gives skill-ups at 55", 1, true) ~= nil,
      true, "a partial plan keeps its summary and says where it stops")
  end

  -- ## Held reagents and the shopping list
  res = LU.Plan(db, base({ recipes = recipes, held = { [11] = 5, [10] = 50 } }))
  local by = {}
  for _, g in ipairs(res.reagents) do by[g.itemID] = g end
  eq(by[11].want, 7, "Thread wanted"); eq(by[11].held, 5, "Thread held"); eq(by[11].need, 2, "need = want - held")
  eq(by[10].need, 0, "Linen fully held"); eq(#res.buy, 1, "only what is missing is bought"); eq(res.buy[1].itemID, 11, "Thread to buy")
  db.inv["Hero-Realm"] = { bags = { [11] = 3 } }
  db.inv["Alt-Realm"] = { mail = { [11] = 1 } }
  local o2 = base({ recipes = recipes })
  o2.held = nil
  local r2 = LU.Plan(db, o2)
  local g11
  for _, g in ipairs(r2.reagents) do if g.itemID == 11 then g11 = g end end
  eq(g11.held, 4, "default holdings: bags and mail of every character")
  local lists = {}
  local api = {
    ConvertToSearchString = function(_, t) return string.format('"%s";;%d;%d', t.searchString, t.maxPrice or 0, t.quantity or 0) end,
    CreateShoppingList = function(_, n, s) lists[n] = s end,
    GetShoppingListItems = function(_, n) assert(lists[n], "no list"); local o = {}; for i, x in ipairs(lists[n]) do o[i] = x end; return o end,
    AlterShoppingListItem = function(_, n, old, new) for i, x in ipairs(lists[n]) do if x == old then lists[n][i] = new; return end end error("no entry") end,
    DeleteShoppingListItem = function(_, n, item) for i, x in ipairs(lists[n]) do if x == item then table.remove(lists[n], i); return end end error("no entry") end,
    DeleteShoppingList = function(_, n) lists[n] = nil end,
  }
  local oldAuctionator = Auctionator
  Auctionator = { API = { v1 = api } }
  eq((LU.PushList(res)), 1, "one reagent pushed")
  eq(#lists[LU.LIST_NAME], 1, "the list holds the missing reagent only"); eq(lists[LU.LIST_NAME][1], '"Thread";;0;2', "held units subtracted")
  res = LU.Plan(db, base({ recipes = recipes, held = { [11] = 0, [10] = 0 } }))
  LU.PushList(res)
  eq(#lists[LU.LIST_NAME], 2, "list updated in place with both reagents")

  -- ## Edge cases
  res = LU.Plan(db, base({ recipes = recipes, current = 60, target = 60 }))
  eq(res.reached, true, "target already reached"); eq(#res.steps, 0, "no steps when reached"); eq(res.gross, 0, "nothing to pay")
  res = LU.Plan(db, base({ recipes = recipes, current = 70, target = 60 }))
  eq(res.reached, true, "above the target")
  res = LU.Plan(db, base({ recipes = {} }))
  eq(res.why, "no recipes", "no recipes"); eq(#res.steps, 0, "no steps without recipes")
  eq(LU.SummaryText(res):find("no recipe", 1, true) ~= nil, true, "no recipes text")
  res = LU.Plan(db, base({ recipes = { [7] = { n = "Uncoloured", p = "Tailoring", o = 101, r = { { 11, 1 } } } } }))
  eq(res.why, "no recipes", "recipes without colours are not planned"); eq(res.skipped.noColour, 1, "counted")
  res = LU.Plan(db, base({ recipes = { [8] = { n = "Transmute: Iron to Gold", p = "Tailoring", o = 101, r = { { 11, 1 } }, d = { orange = { 1, 99 } } },
    [9] = { n = "Daily", p = "Tailoring", o = 101, r = { { 11, 1 } }, d = { orange = { 1, 99 } }, cd = true } } }))
  eq(res.skipped.cooldown, 2, "cooldown recipes skipped"); eq(res.why, "no recipes", "only cooldown recipes: nothing to plan")
  -- cooldown crafts by recipe id (AGB-562): Mooncloth and the Arcanite transmute carry neither a cd flag nor a "Transmute"
  -- name, and are never planned; as a reagent their product is priced at what you pay, never at what making it cost
  do
    local oldCostOf = A.Crafts.CostOf
    A.Crafts.CostOf = function(id) return ({ [14342] = 40, [12360] = 60, [10] = 7 })[id] end -- "crafted" cost basis
    market[14342], market[14256], market[12360], market[12359], market[12363] = 300, 20, 500, 30, 30
    local cd = {
      [18560] = { n = "Mooncloth", p = "Tailoring", o = 14342, q = 1, r = { { 14256, 2 } }, d = { orange = { 1, 300 } } },
      [17187] = { n = "Arcanite Bar", p = "Alchemy", o = 12360, q = 1, r = { { 12359, 1 }, { 12363, 1 } }, d = { orange = { 1, 300 } } },
      [900] = { n = "Moon Robe", p = "Tailoring", o = 101, q = 1, r = { { 14342, 1 }, { 10, 1 } }, d = { orange = { 1, 300 } } },
      [901] = { n = "Arcane Belt", p = "Tailoring", o = 101, q = 1, r = { { 12360, 1 } }, d = { orange = { 1, 300 } } },
    }
    local r = LU.Plan(db, { prof = "Tailoring", current = 250, target = 251, recipes = { [18560] = cd[18560], [900] = cd[900] }, held = {} })
    eq(r.skipped.cooldown, 1, "Mooncloth is a cooldown craft by its id: skipped")
    eq(r.steps[1].name, "Moon Robe", "a Mooncloth step is never planned, though it is the cheapest")
    eq(r.steps[1].gross, 300 + 7, "Mooncloth as a reagent at its market price, not its crafted cost; other reagents at theirs")
    eq(r.steps[1].perCraft.fromCost, 1, "only the reagent that is no cooldown product counts at the cost basis")
    local cdAlch = LU.Plan(db, { prof = "Alchemy", current = 250, target = 251, recipes = cd, held = {} })
    eq(cdAlch.why, "no recipes", "the Arcanite transmute is a cooldown craft by its id: never planned")
    local belt = LU.Plan(db, { prof = "Tailoring", current = 250, target = 251, held = {},
      recipes = { [17187] = cd[17187], [901] = cd[901] } }).steps[1]
    eq(belt and belt.gross, 500, "a transmute's bar, made in another profession, is bought too")
    eq(A.RecipeSources.CooldownProducts()[14342] and A.RecipeSources.CooldownProducts()[12360], true, "the recipe data names Mooncloth's and Arcanite's products")
    belt = LU.Plan(db, { prof = "Tailoring", current = 250, target = 251, held = {}, recipes = { [901] = cd[901] } }).steps[1]
    eq(belt and belt.gross, 500, "with the recipe data, the bar is bought though no transmute is among the recipes")
    A.Modules.Set("recipes", false) -- without the recipe data: the recipes given still name the cooldown products
    belt = LU.Plan(db, { prof = "Tailoring", current = 250, target = 251, held = {}, recipes = { [17187] = cd[17187], [901] = cd[901] } }).steps[1]
    eq(belt and belt.gross, 500, "Recipe sources off: the transmute among the recipes still makes its bar bought")
    A.Modules.Set("recipes", true)
    A.Crafts.CostOf = oldCostOf
  end
  res = LU.Plan(db, base({ recipes = { [7] = { n = "Unpriced", p = "Tailoring", o = 101, r = { { 13, 1 } }, d = { orange = { 1, 99 } } } } }))
  eq(res.skipped.noPrice, 1, "unpriced recipes skipped")
  res = LU.Plan(db, base({ recipes = { [7] = { n = "Greyed", p = "Tailoring", o = 101, r = { { 11, 1 } }, d = { orange = { 1, 54 }, grey = { 55, 99 } } } } }))
  eq(res.stuckAt, 55, "no skill-ups from 55"); eq(res.to, 55, "plan stops where it is stuck"); eq(res.steps[1].crafts, 5, "crafts up to the stop")
  -- AGB-618: a target past the trainer cap plans on to it, a step starting at each skill the route trains a rank at
  local long = { [2] = { n = "Gem", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, d = { yellow = { 1, 300 } } } }
  res = LU.Plan(db, base({ recipes = long, target = 100, max = 75 }))
  eq(res.cap, 75, "trainer cap"); eq(res.to, 100, "planned past the cap to the target")
  eq(table.concat(res.train, ","), "75", "trained at the cap"); eq(#res.steps, 2, "the step splits at the cap")
  eq(res.steps[1].to, 75, "first step ends at the cap"); eq(res.steps[1].train, nil, "no training before the cap")
  eq(res.steps[2].from, 75, "second step starts at the cap"); eq(res.steps[2].train, 75, "it trains first")
  eq(LU.SummaryText(res):find("; train at 75 on the way", 1, true) ~= nil, true, "the summary says where to train")
  -- the split crafts what the unsplit step would: 25 points at 0.75 make 33.3 crafts, the second half takes the rest
  local whole = LU.Plan(db, base({ recipes = long, target = 100 }))
  eq(#whole.steps, 1, "no cap: one step"); eq(whole.steps[1].crafts, 67, "50 points at 0.75 a craft: 67 crafts")
  eq(res.steps[1].crafts + res.steps[2].crafts, 67, "split at the cap: the same 67 crafts"); eq(res.steps[1].crafts, 34, "34 to the cap")
  eq(res.gross, whole.gross, "and the same cost")
  res = LU.Plan(db, base({ recipes = long, target = 300, max = 75 }))
  eq(table.concat(res.train, ","), "75,150,225", "each rank's cap on the way to 300, not 300 itself"); eq(res.to, 300, "to 300")
  res = LU.Plan(db, base({ recipes = long, target = 350, max = 75 }))
  eq(res.target, 300, "a target past 300 plans to 300"); eq(res.to, 300, "to 300")
  eq(table.concat(res.train, ","), "75,150,225", "with the ranks on the way, nothing past 300")
  eq(LU.TrainText(150), "train Expert at 150", "the rank a trainer teaches at 150"); eq(LU.TrainText(60), "train at 60", "no rank")
  res = LU.Plan(db, base({ recipes = long, target = 75, max = 75 }))
  eq(#res.train, 0, "a target at the cap trains nothing"); eq(#res.steps, 1, "one step")
  local short = { [2] = { n = "Gem", p = "Tailoring", o = 101, q = 1, r = { { 11, 1 } }, d = { yellow = { 1, 99 }, grey = { 100, 300 } } } }
  res = LU.Plan(db, base({ recipes = short, current = 75, target = 160, max = 75 }))
  eq(res.reached, nil, "at the cap with a higher target: a plan, not reached"); eq(res.steps[1].train, 75, "it trains first")
  eq(table.concat(res.train, ","), "75", "stuck at 100 before 150: only the cap"); eq(res.stuckAt, 100, "grey from 100")
  local o3 = base({ recipes = recipes })
  o3.current = nil
  eq(LU.Plan(db, o3).why, "no skill", "no current skill")

  -- ## Recorder: colours, skill, thresholds and cooldowns captured; a rescan keeps them
  fresh()
  db = A.DB.Get()
  local RC = A.Recipes
  RC.after = function(_, fn) fn() end
  local skill = 42
  C_TradeSkillUI = {
    GetAllRecipeIDs = function() return { 700, 701, 702 } end,
    GetRecipeSchematic = function(id) return { outputItemID = id + 1000, quantityMin = 1, quantityMax = 1,
      reagentSlotSchematics = { { reagents = { { itemID = 10 } }, quantityRequired = 1, reagentType = 1 } } } end,
    GetRecipeInfo = function(id)
      local info = { name = "R" .. id, learned = true, relativeDifficulty = id == 700 and 0 or 2, numSkillUps = id == 700 and 2 or 1 }
      if id == 702 then info.trivialSkillLineRankLow, info.trivialSkillLineRankHigh = 30, 60 end
      return info
    end,
    GetBaseProfessionInfo = function() return { professionName = "Tailoring", skillLevel = skill, maxSkillLevel = 75 } end,
    GetRecipeCooldown = function(id) if id == 701 then return nil, true end end,
  }
  eq(RC.Scan(), true, "scan runs")
  local p, e = LU.Skill(db, A.Util.Char())
  eq(p, "Tailoring", "profession skill recorded"); eq(e.cur, 42, "current skill"); eq(e.max, 75, "max skill")
  eq(db.recipes[700].d.orange[1], 42, "orange seen at 42"); eq(db.recipes[700].su, 2, "two points per orange craft")
  eq(db.recipes[701].d.green[1], 42, "green seen at 42"); eq(db.recipes[701].cd, true, "daily cooldown flagged")
  eq(db.recipes[702].th.yellow, 30, "thresholds stored"); eq(db.recipes[702].th.green, 45, "green threshold derived")
  skill = 48
  eq(RC.Scan(), true, "rescan")
  eq(db.recipes[700].d.orange[2], 48, "range grows on a rescan"); eq(db.recipes[700].d.orange[1], 42, "earlier observation kept")
  eq(LU.Skill(db, A.Util.Char(), "Tailoring") ~= nil, true, "skill by profession")
  -- classic API: colours by recipe link or name
  C_TradeSkillUI = nil
  GetNumTradeSkills = function() return 3 end
  GetTradeSkillLine = function() return "Tailoring", 50, 75 end
  GetTradeSkillInfo = function(i) return ({ "R700", "Cloth", "R701" })[i], ({ "medium", "header", "trivial" })[i] end
  GetTradeSkillRecipeLink = function(i) if i == 1 then return "|cffffffff|Henchant:700|h[R700]|h|r" end end
  eq(RC.CaptureClassic(), 2, "classic colours recorded, headers skipped")
  eq(db.recipes[700].d.yellow[1], 50, "classic: by the recipe link"); eq(db.recipes[701].d.grey[1], 50, "classic: by name")
  GetNumTradeSkills, GetTradeSkillLine, GetTradeSkillInfo, GetTradeSkillRecipeLink = nil, nil, nil, nil
  -- an enchant (AGB-572): kept in db.enchants with its profession and colours, never in the recipe cache
  C_TradeSkillUI = {
    GetAllRecipeIDs = function() return { 7418 } end,
    GetRecipeSchematic = function() return { reagentSlotSchematics = { { reagents = { { itemID = 10940 } }, quantityRequired = 1, reagentType = 1 } } } end,
    GetRecipeInfo = function() return { name = "Enchant Bracer - Minor Health", learned = true, relativeDifficulty = 0 } end,
    GetBaseProfessionInfo = function() return { professionName = "Enchanting", professionID = 333, skillLevel = 28, maxSkillLevel = 75 } end,
  }
  eq(RC.Scan(), true, "Enchanting scan")
  local ench = db.enchants and db.enchants[7418]
  eq(ench and ench.p .. "/" .. ench.d.orange[1], "Enchanting/28", "the enchant's profession and colour recorded")
  eq(db.recipes[7418], nil, "not in the recipe cache")
  C_TradeSkillUI = nil
  GetNumTradeSkills = function() return 1 end
  GetTradeSkillLine = function() return "Enchanting", 30, 75 end
  GetTradeSkillInfo = function() return "Enchant Bracer - Minor Health", "medium" end
  eq(RC.CaptureClassic(), 1, "classic colours of an enchant")
  eq(ench and ench.d.yellow and ench.d.yellow[1], 30, "classic: an enchant by name")
  GetNumTradeSkills, GetTradeSkillLine, GetTradeSkillInfo = nil, nil, nil
  db.enchants, db.profSkill[A.Util.Char()].Enchanting = nil, nil

  -- ## Slash command: the plan for this character's last profession
  local printed = {}
  A.Print = function(s) printed[#printed + 1] = s end
  db.recipes[700].d = { orange = { 1, 100 } }
  LU.Slash("60")
  local out = table.concat(printed, "\n")
  eq(out:find("Tailoring 50 to 60", 1, true) ~= nil, true, "slash prints the summary")
  eq(out:find("R700: 5 crafts", 1, true) ~= nil, true, "slash prints the steps (2 points per orange craft)")
  printed = {}
  LU.Slash("60 list")
  eq(lists[LU.LIST_NAME] ~= nil and lists[LU.LIST_NAME][1], '"Linen";;0;5', "slash list pushes the reagents")
  -- the list keeps the plan's route (AGB-568): a price change later plans the same steps, marked kept
  local me = A.Util.Char()
  local saved = LU.SavedPlan(db, me, "Tailoring")
  eq(saved and #saved == 1 and saved[1].id == 700 and saved[1].from == 50 and saved[1].to == 60, true, "list saves the route")
  market[10] = 100
  -- known by this character: its window was scanned whole above, so only recipes marked with it are its own (AGB-608)
  db.recipes[703] = { n = "R703", p = "Tailoring", o = 1703, q = 1, r = { { 11, 1 } }, d = { orange = { 1, 100 } }, kb = { [me] = true } }
  printed = {}
  LU.Slash("60")
  out = table.concat(printed, "\n")
  eq(out:find("R700: 5 crafts, 50-60 (orange, kept)", 1, true) ~= nil, true, "a price change keeps the bought route, marked kept")
  eq(out:find("R703", 1, true), nil, "the cheaper recipe waits for a replan")
  eq(out:find("/agb levelup replan plans again", 1, true) ~= nil, true, "the note says how to plan again")
  db.profSkill[me].Tailoring.cur = 55
  printed = {}
  LU.Slash("60 list")
  out = table.concat(printed, "\n")
  eq(out:find("R700: 3 crafts, 55-60 (orange, kept)", 1, true) ~= nil, true, "skill gained: the points done drop")
  eq(lists[LU.LIST_NAME][1], '"Linen";;0;3', "the list asks for what the kept step still needs")
  printed = {}
  LU.Slash("replan 60")
  out = table.concat(printed, "\n")
  eq(out:find("kept route dropped", 1, true) ~= nil and out:find("R703: ", 1, true) ~= nil, true, "replan plans again at today's prices")
  eq(out:find("kept)", 1, true), nil, "nothing kept"); eq(LU.SavedPlan(db, me, "Tailoring"), nil, "the route is forgotten until the next list")
  LU.SavePlan(db, me, "Tailoring", { { id = 704, from = 50, to = 60 } })
  printed = {}
  LU.Slash("60")
  out = table.concat(printed, "\n")
  eq(out:find("Recipe 704 left the kept route at 55 (no longer among your recipes)", 1, true) ~= nil, true, "a kept recipe that is gone, with a note")
  eq(LU.SavedPlan(db, me, "Tailoring"), nil, "and it leaves the saved route")
  LU.SavePlan(db, me, "Tailoring", { { id = 700, from = 50, to = 55 } })
  LU.Slash("60")
  eq(LU.SavedPlan(db, me, "Tailoring"), nil, "a route the skill has passed is forgotten")
  market[10], db.recipes[703], db.profSkill[me].Tailoring.cur = 10, nil, 50
  -- nothing gives skill-ups where the plan starts (AGB-572): no 0-cost "28 to 28" summary; the enchants plan it
  do
    local keptR = db.recipes
    db.recipes = { [9100] = { n = "Runed Rod", p = "Enchanting", o = 1900, q = 1, r = { { 10, 1 } }, d = { grey = { 1, 300 } } } }
    db.profSkill[me].Enchanting = { cur = 28, max = 75, t = NOW }
    printed = {}
    LU.Slash("enchanting")
    eq(table.concat(printed, "\n"), "level up: can't plan Enchanting from 28: none of your recipes gives skill-ups there", "slash: no plan, said so")
    db.enchants = { [9101] = { n = "Enchant Bracer - Minor Health", p = "Enchanting", r = { { 10, 1 } }, d = { orange = { 1, 300 } } } }
    printed = {}
    LU.Slash("enchanting 30")
    out = table.concat(printed, "\n")
    eq(out:find("Enchanting 28 to 30: cost", 1, true) ~= nil and out:find("Enchant Bracer - Minor Health: 2 crafts, 28-30 (orange), cost", 1, true) ~= nil,
      true, "slash plans the enchants")
    eq(out:find("resale", 1, true), nil, "with no resale")
    db.recipes, db.enchants, db.profSkill[me].Enchanting = keptR, nil, nil
  end
  -- a cached recipe with no colours plans from the game data's thresholds (AGB-498), with Recipe sources on
  do
    local kept = db.recipes
    db.recipes = { [2389] = { n = "Red Linen Robe", o = 100, q = 1, r = { { 10, 4 } }, p = "Tailoring", kb = { [me] = true } } } -- spell 2389: yellow 50, grey 85
    printed = {}
    LU.Slash("60")
    out = table.concat(printed, "\n")
    eq(out:find("Red Linen Robe", 1, true) ~= nil and out:find("Tailoring 50 to 60", 1, true) ~= nil, true, "slash plans a recipe with no colours from the static thresholds")
    eq(out:find("(estimate)", 1, true), nil, "and it is no estimate")
    A.Modules.Set("recipes", false)
    printed = {}
    LU.Slash("60")
    eq((printed[1] or ""):find("no recipe with skill-up colours", 1, true) ~= nil, true, "with Recipe sources off the recipe has no colours")
    A.Modules.Set("recipes", true)
    db.recipes = kept
  end
  printed = {}
  db.profSkill = {}
  LU.Slash("60")
  eq((printed[1] or ""):find("open the profession window", 1, true) ~= nil, true, "slash without a recorded skill")
  -- a profession nobody has plans from skill 1 (AGB-566), on the recipes learned with it and the ones to learn (AGB-608)
  do
    M.FairPrice = function(id) return market[id] or 10 end
    for _, p in ipairs(A.RecipeSources.Data().profs) do
      local r = LU.ForChar(db, nil, p, NOW, p)
      eq(r and r.fromOne and r.steps[1] ~= nil and r.steps[1].from == 1 and r.steps[1].to > 1, true, p .. ": a plan from skill 1")
    end
    -- Enchanting from 1 (AGB-572): the trainer's enchants are in the data, so the climb crafts them, without resale
    local en1 = LU.ForChar(db, 100, "Enchanting", NOW, "Enchanting")
    local enchSteps = 0
    for _, st in ipairs(en1 and en1.steps or {}) do
      if not st.itemID then
        enchSteps = enchSteps + 1
        eq(st.credit .. "/" .. st.net, "0/" .. st.gross, "an enchant step: no resale, net = cost")
      end
    end
    eq(enchSteps > 0 and en1.to, 100, "Enchanting plans from 1 to 100 on enchants among the rest")
    printed = {}
    LU.Slash("tail 30")
    out = table.concat(printed, "\n")
    eq(out:find("Tailoring 1 to 30", 1, true) ~= nil, true, "slash: a profession by its first letters, from 1 to the target")
    eq(out:find("nobody has Tailoring yet", 1, true) ~= nil, true, "and it says why it starts at 1")
    eq(out:find("/agb levelup Tailoring 30 list", 1, true) ~= nil, true, "the list hint names the profession")
    printed = {}
    LU.Slash("first AID")
    eq(table.concat(printed, "\n"):find("First Aid 1 to 75", 1, true) ~= nil, true, "a two-word name, any case; target 75 by default")
    printed = {}
    LU.Slash("knitting")
    eq((printed[1] or ""):find('no profession called "knitting"', 1, true) ~= nil, true, "an unknown name says so")
    db.profSkill = { ["Alt-Realm"] = { Tailoring = { cur = 40, max = 75, t = NOW } }, ["Low-Realm"] = { Tailoring = { cur = 20, max = 75, t = NOW } } }
    printed = {}
    LU.Slash("Tailoring 60")
    out = table.concat(printed, "\n")
    eq(out:find("Tailoring 40 to 60", 1, true) ~= nil, true, "you lack it: from the highest skill another character has")
    eq(out:find("starts from Alt's skill", 1, true) ~= nil, true, "named")
    -- a client in another language keeps skills under its own names: an English name finds them, routes keep that name
    local oldGSI, oldCSpell = GetSpellInfo, C_Spell
    C_Spell, GetSpellInfo = nil, function(id) return ({ [3908] = "Sastrería", [2550] = "Cocina" })[id] end
    db.profSkill = { [me] = { ["Sastrería"] = { cur = 50, max = 75, t = NOW } } }
    db.recipes[705] = { n = "R705", p = "Sastrería", o = 1705, q = 1, r = { { 10, 1 } }, d = { orange = { 1, 100 } } }
    local key, en = LU.FindProfession(db, "tailoring")
    eq(tostring(key) .. "/" .. tostring(en), "Sastrería/Tailoring", "an English name: the client's name the skill is kept under")
    printed = {}
    LU.Slash("tailoring 60 list")
    out = table.concat(printed, "\n")
    eq(out:find("Sastrería 50 to 60", 1, true) ~= nil and out:find("R705: ", 1, true) ~= nil, true, "it plans from the real skill")
    eq(LU.SavedPlan(db, me, "Sastrería") ~= nil and LU.SavedPlan(db, me, "Tailoring") == nil, true, "the route is kept under the client's name")
    printed = {}
    LU.Slash("cooking 20 list")
    out = table.concat(printed, "\n")
    eq(out:find("Cocina 1 to 20", 1, true) ~= nil, true, "nobody has it: from 1, under the client's name")
    eq(LU.SavedPlan(db, me, "Cocina") ~= nil and LU.SavedPlan(db, me, "Cooking") == nil, true, "and its route too, as a later scan keys the skill")
    C_Spell, GetSpellInfo, db.levelUpPlans, db.recipes[705] = oldCSpell, oldGSI, {}, nil
    db.profSkill = {}
    A.Modules.Set("recipes", false)
    printed = {}
    LU.Slash("tailoring")
    eq((printed[1] or ""):find("needs Recipe sources", 1, true) ~= nil, true, "without the recipe data, no plan from 1")
    A.Modules.Set("recipes", true)
    M.FairPrice = function(id) return market[id] end
  end

  -- the Level up page (AGB-587): a plan for a given character, kept routes sharing held stock in list order, the rail
  do
    local keptR, keptInv = db.recipes, db.inv
    M.FairPrice = function(id) return market[id] or 10 end
    db.recipes = { [99001] = { n = "R99001", p = "Tailoring", o = 99101, q = 1, r = { { 10, 1 } }, d = { orange = { 1, 300 } } } }
    db.levelUpPlans = {}
    db.profSkill = { [me] = { Tailoring = { cur = 50, max = 75, t = NOW }, ["First Aid"] = { cur = 150, max = 150, t = NOW } },
      ["Alt-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } } }
    db.inv = { [me] = { bags = { [10] = 4 } }, ["Alt-Realm"] = { bank = { [10] = 6 } } }
    local function reagent(r, id) for _, g in ipairs(r.reagents) do if g.itemID == id then return g end end end
    -- a character given: its own skill, never another's; lacking it, from skill 1
    local alt = LU.ForChar(db, 55, "Tailoring", NOW, "Tailoring", false, "Alt-Realm")
    eq(alt.char .. " " .. alt.from .. "-" .. alt.to, "Alt-Realm 50-55", "the alt's own plan")
    eq(alt.who, nil, "planned for the alt, not substituted")
    local cook = LU.ForChar(db, 20, "Cooking", NOW, "Cooking", false, "Alt-Realm")
    eq(cook and cook.fromOne and cook.char == "Alt-Realm" and cook.from, 1, "a profession the character lacks: from 1 for it")
    db.profSkill[me].Cooking = { cur = 90, max = 150, t = NOW }
    local cook1 = LU.ForChar(db, 20, "Cooking", NOW, "Cooking", false, "Alt-Realm")
    eq(cook1 and cook1.fromOne and cook1.from, 1, "from 1 for that character even when another has it")
    db.profSkill[me].Cooking = nil
    -- the alt's route went on the list first: it takes its 5 Linen from the alt, and this character's plan counts what is left
    LU.SavePlan(db, "Alt-Realm", "Tailoring", alt.steps, 100)
    local mine = LU.ForChar(db, 60, "Tailoring", NOW, "Tailoring", false, me)
    local g = reagent(mine, 10)
    eq(g.want .. "/" .. g.held .. "/" .. g.need, "10/5/5", "held leaves out the 5 the earlier route counts")
    eq(g.here .. " " .. g.reserved .. " " .. (g.away[1] and g.away[1].char .. ":" .. g.away[1].n or "-"), "4 5 Alt-Realm:1",
      "4 on this character, 1 left on the alt to mail, 5 counted by the alt's route")
    eq(#mine.reservedBy == 1 and mine.reservedBy[1].char .. "/" .. mine.reservedBy[1].prof .. "/" .. mine.reservedBy[1].items[10],
      "Alt-Realm/Tailoring/5", "the note names the route that took them")
    local altKept = LU.ForChar(db, 55, "Tailoring", NOW, "Tailoring", false, "Alt-Realm")
    eq(reagent(altKept, 10).held .. "/" .. #altKept.reservedBy .. "/" .. tostring(altKept.keptT), "10/0/100",
      "the route listed first counts every unit, and says when it went on the list")
    -- the list holds every kept route's reagents, each unit counted once
    eq(select(1, LU.ListPlan(db, mine, NOW)), 1, "list updated")
    eq(lists[LU.LIST_NAME][1], '"Linen";;0;5', "the alt's 5 held, 5 to buy for this character: 15 wanted, 10 held")
    eq(LU.SavedPlan(db, me, "Tailoring") ~= nil, true, "the route is kept")
    local t0 = db.levelUpPlans[me].Tailoring.t
    LU.SavePlan(db, "Alt-Realm", "Tailoring", alt.steps, t0 + 50)
    LU.ListPlan(db, mine, NOW)
    eq(db.levelUpPlans[me].Tailoring.t, t0, "Update list keeps an already kept route's place in the list order")
    -- listed again later, the alt's route comes second: this character's takes its units first
    LU.SavePlan(db, "Alt-Realm", "Tailoring", alt.steps, time() + 100)
    eq(#LU.ForChar(db, 60, "Tailoring", NOW, "Tailoring", false, me).reservedBy, 0, "now listed first: nothing reserved")
    local alt2 = LU.ForChar(db, 55, "Tailoring", NOW, "Tailoring", false, "Alt-Realm")
    eq(reagent(alt2, 10).held .. " " .. alt2.reservedBy[1].char, "0 " .. me, "the alt's route counts what this character's left")
    -- a list that can't be updated keeps the route kept before
    local before = db.levelUpPlans[me].Tailoring
    Auctionator = nil
    eq(select(1, LU.ListPlan(db, LU.ForChar(db, 65, "Tailoring", NOW, "Tailoring", false, me), NOW)), nil, "no Auctionator: not listed")
    eq(db.levelUpPlans[me].Tailoring.t, before.t, "the route listed before stays, in its place")
    Auctionator = { API = { v1 = api } }
    -- the rail: this character first, at-cap professions apart, kept routes marked, a kept route from 1 shown
    LU.SavePlan(db, me, "Cooking", cook.steps, 200)
    local roster = LU.Roster(db)
    eq(#roster .. " " .. roster[1].char .. " " .. tostring(roster[1].me) .. " " .. roster[2].char, "2 " .. me .. " true Alt-Realm", "characters, this one first")
    local names = {}
    for _, p in ipairs(roster[1].profs) do names[#names + 1] = p.key .. (p.kept and "*" or "") .. (p.fromOne and "1" or "") end
    eq(table.concat(names, ","), "Cooking*1,Tailoring*", "professions to plan, kept routes marked, a kept route from 1")
    eq(#roster[1].atCap == 1 and roster[1].atCap[1].key .. " " .. roster[1].atCap[1].cur, "First Aid 150", "at its cap: apart")
    local nl = {}
    for _, p in ipairs(LU.NotLearned(db, me)) do nl[#nl + 1] = p.key end
    nl = table.concat(nl, ",")
    eq(nl:find("Alchemy", 1, true) ~= nil and nl:find("Tailoring", 1, true) == nil and nl:find("First Aid", 1, true) == nil
      and nl:find("Cooking", 1, true) == nil, true, "not learned: neither a skill nor a kept route")
    eq(LU.KeptBuy(db, NOW)[1] ~= nil, true, "kept routes from 1 count on the list too")
    -- a replan drops this character's route: syncing the list takes its Linen off (the alt's route holds its own 5)
    local function onList(name) for _, x in ipairs(lists[LU.LIST_NAME] or {}) do if x:find('"' .. name .. '"', 1, true) == 1 then return true end end return false end
    LU.ListPlan(db, LU.ForChar(db, 60, "Tailoring", NOW, "Tailoring", false, me), NOW)
    eq(onList("Linen"), true, "before the replan: Linen to buy")
    local re = LU.ForChar(db, 60, "Tailoring", NOW, "Tailoring", true, me)
    eq(tostring(re.replanned) .. " " .. tostring(LU.SavedPlan(db, me, "Tailoring")), "true nil", "replan drops the kept route")
    local synced = LU.SyncList(db, NOW)
    eq(tostring(synced ~= nil) .. " " .. tostring(onList("Linen")), "true false", "the list no longer asks for the dropped route's Linen")
    -- a kept route the skill has passed is dropped, and the plan says so
    LU.SavePlan(db, me, "Tailoring", re.steps, NOW)
    db.profSkill[me].Tailoring.cur = 60
    local done = LU.ForChar(db, 75, "Tailoring", NOW, "Tailoring", false, me)
    eq(tostring(done.passed) .. " " .. tostring(LU.SavedPlan(db, me, "Tailoring")), "true nil", "a passed route: dropped, with a note")
    db.recipes, db.inv, db.levelUpPlans, db.profSkill = keptR, keptInv, {}, {}
    M.FairPrice = function(id) return market[id] end
  end

  -- recipes to learn (AGB-608): the cheapest allowed way, only when it beats the known recipes, and by how much
  do
    local RS = A.RecipeSources
    local keptR, keptInv, oldLearn, oldStart = db.recipes, db.inv, RS.LearnRecipes, RS.StartRecipes
    M.FairPrice = function(id) return market[id] or 10 end
    local known = { n = "Known", p = "Tailoring", o = 99101, q = 1, r = { { 10, 4 } }, d = { orange = { 1, 300 } } }
    db.recipes = { [99001] = known }
    db.levelUpPlans, db.inv = {}, {}
    db.profSkill = { [me] = { Tailoring = { cur = 50, max = 75, t = NOW } } }
    local learn = {}
    RS.LearnRecipes = function() return learn end
    RS.StartRecipes = function() return {} end
    local function teach(id, o, reagent, ways) learn[id] = { rec = { o = o, q = 1, r = { { reagent, 1 } }, d = { orange = { 1, 300 } } }, ways = ways } end
    local function plan(ways, char, target) return LU.ForChar(db, target or 60, "Tailoring", NOW, "Tailoring", false, char or me, { ways = ways }) end
    local function ids(r) local t = {} for _, st in ipairs(r.steps) do t[#t + 1] = st.recipeID end return table.concat(t, ",") end
    -- Thread (12 a craft) beats 4 Linen (40): learnt from the vendor at 30, cheaper than the trainer's 50
    teach(99002, 99102, 11, { trainer = { cost = 50 }, vendor = { cost = 30, itemID = 99202 } })
    local r = plan(nil)
    eq(ids(r), "99002", "every way: the recipe to learn replaces the dearer known one")
    eq(#r.learn == 1 and r.learn[1].how .. "/" .. r.learn[1].cost .. "/" .. r.learn[1].recipeItem .. "/" .. r.learn[1].at, "vendor/30/99202/50",
      "the cheapest way, its recipe item and the skill it is used from")
    eq(r.steps[1].learnFirst and r.fees, 30, "its price counts once, with its first step")
    eq(r.vsKnown and r.vsKnown.to .. "/" .. (r.vsKnown.net - r.net), "60/250", "the known plan: same skill, 250 more (400 against 120 + 30)")
    r = plan({ trainer = true })
    eq(r.learn[1] and r.learn[1].how .. "/" .. r.learn[1].cost, "trainer/50", "vendor off: the trainer's")
    r = plan({})
    eq(ids(r) .. "/" .. #r.learn .. "/" .. tostring(r.vsKnown), "99001/0/nil", "no way allowed: the known recipes only")
    -- a recipe whose price eats its saving is let go, even when the plan picks it craft by craft
    teach(99003, 99103, 13, { vendor = { cost = 5000, itemID = 99203 } })
    r = plan(nil)
    eq(ids(r) .. "/" .. #r.learn, "99002/1", "the dear recipe (10 a craft, 5000 to learn) is let go for the cheap one")
    learn[99002] = nil
    r = plan(nil)
    eq(ids(r) .. "/" .. #r.learn .. "/" .. tostring(r.vsKnown), "99001/0/nil", "nothing to learn pays: the known plan, no comparison")
    -- a recipe to learn that takes the plan higher than the known ones
    teach(99002, 99102, 11, { trainer = { cost = 50 } })
    known.d = { orange = { 1, 54 }, grey = { 55, 300 } }
    r = plan(nil)
    eq(r.to .. "/" .. (r.vsKnown and r.vsKnown.to or "-"), "60/55", "reaches 60: the known recipes stop at 55")
    known.d = { orange = { 1, 300 } }
    -- a kept route's recipe to learn stays when its way is turned off
    teach(99002, 99102, 11, { vendor = { cost = 30, itemID = 99202 } })
    LU.SavePlan(db, me, "Tailoring", plan(nil).steps, NOW)
    r = plan({})
    eq(ids(r) .. "/" .. tostring(r.steps[1].kept) .. "/" .. (r.learn[1] and r.learn[1].how or "-"), "99002/true/vendor",
      "known only: the kept route still learns its recipe")
    db.levelUpPlans = {}
    -- a whole scan of the window: a cached recipe only an alt knows is not this character's
    db.profSkill[me].Tailoring.kb, known.kb = true, { ["Alt-Realm"] = true }
    eq(#plan({}).steps, 0, "after a whole scan, the alt's recipe is not known")
    db.profSkill[me].Tailoring.kb, known.kb = nil, nil
    -- from skill 1: only the recipes learned with the profession are known
    eq(#plan({}, "Nobody-Realm", 20).steps, 0, "from 1, known only: the cached recipe is not this character's")
    eq(ids(plan(nil, "Nobody-Realm", 20)), "99002", "from 1: the recipe to learn plans it")
    -- known another way (our recipe scans, SkillUp Forever): no recipe to learn, no price
    db.profSkill[me].Tailoring.kb, known.kb = true, { ["Alt-Realm"] = true }
    db.knownRecipes = { [me] = { [99001] = true, [99002] = true } }
    r = plan(nil)
    eq(ids(r) .. "/" .. #r.learn .. "/" .. r.fees, "99002/0/0", "a spell in knownRecipes without the scan mark: known, nothing to learn")
    eq(ids(plan({})), "99002", "known only: it is among the known recipes")
    db.knownRecipes, db.profSkill[me].Tailoring.kb, known.kb = nil, nil, nil
    -- a way with no price (a trainer fee nobody gave) is the dearest: a priced way wins
    teach(99002, 99102, 11, { trainer = {}, vendor = { cost = 30, itemID = 99202 } })
    r = plan(nil)
    eq(r.learn[1] and r.learn[1].how .. "/" .. tostring(r.learn[1].cost), "vendor/30", "the vendor's 30 beats the trainer's unknown fee")
    r = plan({ trainer = true })
    eq(r.learn[1] and r.learn[1].how .. "/" .. tostring(r.learn[1].cost), "trainer/nil", "trainer only: learnt there, its fee unknown")
    teach(99002, 99102, 11, { vendor = { cost = 30, itemID = 99202 } })
    -- whose bags count: every character's, or this character's alone
    db.inv = { [me] = { bags = { [11] = 3 } }, ["Alt-Realm"] = { bags = { [11] = 5 } } }
    local function thread(res) for _, g in ipairs(res.reagents) do if g.itemID == 11 then return g end end end
    local g = thread(plan(nil))
    eq(g.held .. "/" .. #g.away, "8/1", "every character's: 8 held, 5 of them on the alt")
    g = thread(LU.ForChar(db, 60, "Tailoring", NOW, "Tailoring", false, me, { mine = true }))
    eq(g.held .. "/" .. g.here .. "/" .. #g.away, "3/3/0", "this character's alone: its 3, nothing to mail")
    -- an alt's kept route listed first takes the thread from every character's bags, but not from this character's alone
    db.profSkill["Alt-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } }
    LU.SavePlan(db, "Alt-Realm", "Tailoring", plan(nil, "Alt-Realm").steps, NOW - 60)
    g = thread(plan(nil))
    eq(g.held .. "/" .. g.reserved, "0/8", "every character's: the alt's route took all 8")
    g = thread(LU.ForChar(db, 60, "Tailoring", NOW, "Tailoring", false, me, { mine = true }))
    eq(g.held .. "/" .. g.reserved, "3/0", "this character's alone: another character's route takes nothing")
    db.levelUpPlans = {}
    RS.LearnRecipes, RS.StartRecipes = oldLearn, oldStart
    db.recipes, db.inv, db.levelUpPlans, db.profSkill = keptR, keptInv, {}, {}
    M.FairPrice = function(id) return market[id] end
  end

  Auctionator = oldAuctionator
  RC.after = function(sec, fn) if C_Timer then C_Timer.After(sec, fn) else fn() end end
  M.FairPrice, M.NameOf, A.Print = oldFair, oldName, oldPrint
  fresh()
end

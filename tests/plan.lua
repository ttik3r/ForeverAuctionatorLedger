-- Tests for Source/Ledger/Plan.lua (AHL-81, AHL-105: Plan). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P, DAY = A.Plan, 86400
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end

  -- ## Settings: reserve, invest amount, horizon
  eq(P.Reserve(nil), 0, "no reserve by default"); eq(P.Reserve({ planReserve = 5000 }), 5000, "reserve setting")
  eq(P.Reserve({ planReserve = -3 }), 0, "a negative reserve is ignored")
  eq(P.Budget(10000, 2500), 7500, "budget = gold - reserve"); eq(P.Budget(1000, 2500), 0, "budget never negative")
  eq(P.Budget(nil, 0), nil, "unknown gold: no cap")
  eq(P.Invest({}), nil, "no invest amount by default"); eq(P.Invest({ planInvest = 0 }), nil, "zero is no amount")
  eq(P.Amount({ planInvest = 3000, planReserve = 500 }, 10000), 3000, "a typed amount wins over gold less the reserve")
  eq(P.Amount({ planReserve = 2500 }, 10000), 7500, "no amount: gold on hand minus the reserve")
  eq(P.Amount({ planReserve = 2500 }, nil), nil, "no amount and unknown gold: no cap")
  eq(P.Horizon({}), "quick", "quick by default"); eq(P.Horizon({ planHorizon = "week" }), "week", "week setting")
  eq(P.Horizon({ planHorizon = "month" }), "quick", "unknown horizon: quick")
  eq(P.Hours("quick"), 48, "quick = 48 h"); eq(P.Hours("week"), 168, "week = 168 h")
  local kinds = {}
  for k in pairs(P.KINDS) do kinds[#kinds + 1] = k end
  table.sort(kinds)
  eq(table.concat(kinds, ","), "buy,craft,de,vendor", "buy, craft, disenchant and vendor are the plan kinds")

  -- ## Buy list rows
  local ctx = { stop = { [104] = true }, cut = 0.05, hours = 48 }
  local buys = P.FromBuys({
    { itemID = 201, unitPrice = 100, qty = 10, units = 4, commodity = true, score = 30, estProfitUnit = 60, chance = 0.5,
      confidence = "high", trustLevel = "medium", pctOfValue = 0.5, auctionID = 9 },
    { itemID = 202, unitPrice = 500, qty = 2, buyout = 1000, score = 50, estProfitUnit = 100, chance = 0.5, confidence = "high", trustLevel = "high" },
    { itemID = 203, unitPrice = 500, qty = 1, score = 0 },
    { itemID = 104, unitPrice = 500, qty = 1, score = 90 },
  }, ctx)
  eq(#buys, 2, "no-profit and stop-posting buys left out")
  eq(buys[1].profit, 240, "buy profit = profit per unit x units"); eq(buys[1].chance, 0.5, "buy chance"); eq(buys[1].net, 120, "net = profit x chance")
  eq(buys[1].gold, 400, "commodity cost"); eq(buys[1].cost, 400, "cost")
  eq(buys[1].confidence, "medium", "confidence = the lower of trust and sell chance")
  eq(buys[1].target.auctionID, 9, "buy targets the Sniper hit"); eq(buys[1].slots, 1, "a buy takes a slot")
  eq(buys[2].qty, 2, "outside the budget the whole listing"); eq(buys[2].gold, 1000, "single auction cost = buyout")
  near(buys[1].cut + buys[1].profit + buys[1].cost, buys[1].sale, "sale = cost + profit + cut")
  eq(math.abs(buys[1].cut / buys[1].sale - 0.05) < 0.002, true, "cut is 5% of the sale (rounded to copper)")
  local never = P.FromBuys({ { itemID = 205, unitPrice = 100, qty = 1, score = 30, estProfitUnit = 60, chance = 0.98, confidence = "inferred" } }, ctx)
  eq(never[1].chance, 0.98, "a hit on an item never posted: the buy list's chance (SellChance's prior estimate)")
  local capped = P.FromBuys({ { itemID = 206, unitPrice = 100, qty = 5, units = 0, commodity = true, score = 30, estProfitUnit = 60,
    chance = 0.5, confidence = "high", capped = true } }, ctx)
  eq(#capped, 0, "a buy the stock cap gave no units is not funded")
  -- the deposit: an unsold post loses it, so the expected net counts it on the unsold share
  local dep = P.FromBuys({ { itemID = 207, unitPrice = 100, qty = 2, units = 2, commodity = true, score = 30, estProfitUnit = 60,
    chance = 0.75, confidence = "inferred" } }, { stop = {}, cut = 0.05, hours = 48, depositOf = function() return 10.4 end })
  eq(dep[1].deposit, 21, "deposit = per unit x units, to the copper")
  near(dep[1].net, 120 * 0.75 - 21 * 0.25, "net = profit x chance - deposit x (1 - chance)")
  near(dep[1].ret, dep[1].net / 200, "ret = net / cost")
  eq(dep[1].inferred, true, "a hit on an item never posted: its chance is a guess")
  eq(buys[1].inferred, false, "a hit with sales of yours: not a guess"); eq(buys[1].deposit, 0, "no deposit known: 0")

  local cctx = { stop = {}, skip = { [201] = true }, cut = 0.05,
    chanceOf = function(id) return { chance = id == 301 and 0.5 or 0.25, confidence = "high" } end }

  -- ## Crafts (craft loop losses left out; materials on hand need no gold)
  cctx.batch = 4
  cctx.loop = { [402] = { made = 10, sold = 8, profit = -500 }, [403] = { made = 10, sold = 9, profit = 900 } }
  local crafts = {}
  for _, a in ipairs(P.FromCrafts({
    { recipeID = 1, itemID = 401, itemName = "New", cost = 100, profit = 60, canCraft = 0, recipe = { r = { 1, 2 } } },
    { recipeID = 2, itemID = 402, itemName = "Loss", cost = 100, profit = 60, canCraft = 9 },
    { recipeID = 3, itemID = 403, itemName = "Winner", cost = 100, profit = 60, canCraft = 9 },
    { recipeID = 4, itemID = 404, itemName = "Unpriced", profit = 60 },
    { recipeID = 5, itemID = 405, itemName = "Thin", cost = 100, profit = -1 },
  }, cctx)) do crafts[a.itemID] = a end
  eq(crafts[402], nil, "craft loop loss: left out"); eq(crafts[404], nil, "unpriced materials: left out")
  eq(crafts[405], nil, "no profit: left out")
  eq(crafts[401].gold, 400, "no materials: buy them for the batch"); eq(crafts[401].confidence, "low", "no crafts recorded: low")
  near(crafts[401].net, 60 * 4 * 0.25, "craft net = profit x batch x chance")
  eq(crafts[403].gold, 0, "materials on hand: no gold"); eq(crafts[403].cost, 400, "but the materials still count as the cost")
  eq(crafts[403].confidence, "high", "profitable loop: chance confidence")
  eq(crafts[403].target.recipeID, 3, "craft targets its recipe")
  local known = {}
  cctx.knows = function(id) return id ~= 3 end
  for _, a in ipairs(P.FromCrafts({
    { recipeID = 3, itemID = 403, itemName = "Winner", cost = 100, profit = 60, canCraft = 9 },
    { recipeID = 6, itemID = 406, itemName = "Mine", cost = 100, profit = 60, canCraft = 9 },
  }, cctx)) do known[a.itemID] = true end
  eq(known[403], nil, "a recipe the character does not know: left out"); eq(known[406], true, "a known recipe stays")
  cctx.knows = nil
  -- Targets: an item with a row is crafted only up to its shortage (units per craft from the recipe)
  local roomOf = { [403] = 3, [406] = 0, [407] = 10 }
  cctx.room = function(id) return roomOf[id] end
  local toTarget = {}
  for _, a in ipairs(P.FromCrafts({
    { recipeID = 3, itemID = 403, itemName = "Winner", cost = 100, profit = 60, canCraft = 9, recipe = { q = 2 } },
    { recipeID = 6, itemID = 406, itemName = "Stocked", cost = 100, profit = 60, canCraft = 9 },
    { recipeID = 7, itemID = 407, itemName = "Deep", cost = 100, profit = 60, canCraft = 0 },
    { recipeID = 8, itemID = 408, itemName = "Free", cost = 100, profit = 60, canCraft = 0 },
  }, cctx)) do toTarget[a.itemID] = a end
  eq(toTarget[403] and toTarget[403].qty, 2, "3 short at 2 a craft: 2 crafts")
  eq(toTarget[403].why:find("3 short of your target", 1, true) ~= nil, true, "why names the shortage")
  eq(toTarget[406], nil, "stocked target: no craft")
  eq(toTarget[407] and toTarget[407].qty, 4, "short more than a batch: the batch")
  eq(toTarget[408] and toTarget[408].qty, 4, "no target: the batch")
  cctx.room = nil
  -- the room reaches the crafts through P.Build too (P.Slow's context), not only through FromCrafts
  local built = P.Build({ now = NOW, gold = 1e9, slots = 99, batch = 5, chanceOf = function() return { chance = 1, confidence = "high" } end,
    room = function(id) return id == 403 and 0 or nil end,
    crafts = { { recipeID = 3, itemID = 403, itemName = "Winner", cost = 100, profit = 60, canCraft = 0, recipe = { q = 1 } } } })
  eq(#built.actions, 0, "P.Build: a stocked target crafts nothing")
  local plan = P.Build({ now = NOW, gold = 10000, slots = 99, ignoredItems = { [403] = NOW },
    chanceOf = function() return { chance = 1, confidence = "high" } end,
    crafts = {
      { recipeID = 3, itemID = 403, cost = 100, profit = 60 },
      { recipeID = 4, itemID = 404, cost = 100, profit = 60 },
    } })
  eq(#plan.actions == 1 and plan.actions[1].itemID == 404, true, "Plan funds only the non-ignored product")
  -- Demand: with sales of your own the crafts cover what you sell within the horizon, less what you hold and list
  local demandOf, haveOf = { [411] = 7.2, [412] = 3, [413] = 1000, [414] = 5 }, { [411] = 1, [412] = 3 }
  cctx.demandOf = function(id) return demandOf[id] end
  cctx.haveOf = function(id) return haveOf[id] or 0 end
  cctx.depositOf = function(id) return id == 411 and 5 or nil end
  local function sizedOf()
    local out = {}
    for _, a in ipairs(P.FromCrafts({
      { recipeID = 11, itemID = 411, cost = 100, profit = 60, canCraft = 0, recipe = { q = 2 } },
      { recipeID = 12, itemID = 412, cost = 100, profit = 60, canCraft = 0 },
      { recipeID = 13, itemID = 413, cost = 100, profit = 60, canCraft = 0 },
      { recipeID = 14, itemID = 414, cost = 100, profit = 60, canCraft = 0 },
      { recipeID = 15, itemID = 415, cost = 100, profit = 60, canCraft = 0 },
    }, cctx)) do out[a.itemID] = a end
    return out
  end
  local sized = sizedOf()
  eq(sized[411] and sized[411].qty, 4, "7.2 sold, 1 on hand, 2 a craft: 4 crafts")
  eq(sized[411].deposit, 40, "deposit = per unit x the units the crafts make")
  eq(sized[411].why:find("you sell 7.2 in 2 days and have 1", 1, true) ~= nil, true, "why names your pace")
  eq(sized[412], nil, "what you have covers what you sell: no craft")
  eq(sized[413] and sized[413].qty, P.CRAFT_MAX, "at most CRAFT_MAX")
  eq(sized[414] and sized[414].qty, 5, "5 sold: 5 crafts, more than the batch of 4")
  eq(sized[415] and sized[415].qty, 4, "no sales: the batch")
  eq(sized[415].why:find("no sales yet: a batch", 1, true) ~= nil, true, "why says it is a batch")
  cctx.room = function(id) return id == 414 and 2 or nil end
  eq(sizedOf()[414].qty, 2, "a Targets row still caps the crafts")
  cctx.demandOf, cctx.haveOf, cctx.depositOf, cctx.room = nil, nil, nil, nil

  -- ## Buy to disenchant (Disenchant deals within the Enchanting skill)
  local DD = A.DEDeals
  eq(DD.SkillNeeded(20), 1, "ilvl 20: any skill"); eq(DD.SkillNeeded(21), 25, "ilvl 21: 25")
  eq(DD.SkillNeeded(25), 25, "ilvl 25: 25"); eq(DD.SkillNeeded(26), 50, "ilvl 26: 50")
  eq(DD.SkillNeeded(200), 225, "capped at 225"); eq(DD.SkillNeeded(nil), nil, "no level: unknown")
  local deRows = {
    { key = "a", itemID = 601, itemName = "Wand", ilvl = 23, price = 300, de = 1288, profit = 988, source = "estimate",
      mats = { { id = 10, chance = 1, qty = 1, price = 1000 }, { id = 11, chance = 0.5, qty = 1, price = 200 } } },
    { key = "b", itemID = 602, ilvl = 40, price = 100, de = 500, profit = 400, source = "estimate", mats = {} },
    { key = "c", itemID = 603, ilvl = 10, price = 100, de = 50, profit = -50, mats = {} },
    { key = "d", itemID = 604, ilvl = 10, price = 100, de = 500, profit = 400, stale = true, mats = {} },
    { key = "e", itemID = 605, ilvl = 10, price = 100, de = 500, profit = 400, source = "measured", n = 6,
      mats = { { id = 10, chance = 1, qty = 1, price = 500 } } },
  }
  local dctx = { skill = 27, cut = 0.05, hours = 48,
    chanceOf = function(id) return { chance = id == 10 and 0.8 or id and 0.4 or 0.3, confidence = "high" } end }
  local des = P.FromDE(deRows, dctx)
  eq(#des, 2, "over the skill, no profit and stale prices left out")
  eq(des[1].itemID, 601, "ilvl 23 within skill 27"); eq(des[1].kind, "de", "disenchant kind")
  eq(des[1].gold, 300, "gold = the item's price"); eq(des[1].profit, 988, "profit = DE value after the cut - price")
  near(des[1].chance, (1000 * 0.8 + 100 * 0.4) / 1100, "chance = materials' chances weighted by their value")
  eq(des[1].confidence, "low", "an estimated yield: low"); eq(des[2].confidence, "high", "a measured yield: the main material's")
  eq(des[1].target.kind, "de", "targets the Disenchant row"); eq(des[1].target.key, "a", "by its key")
  eq(#P.FromDE(deRows, { chanceOf = dctx.chanceOf }), 0, "no Enchanting skill: nothing to disenchant")
  local many = {}
  for i = 1, P.DE_LIMIT + 5 do many[i] = { key = "m" .. i, itemID = 700 + i, ilvl = 5, price = 100, de = 500, profit = 400, mats = {} } end
  eq(#P.FromDE(many, dctx), P.DE_LIMIT, "at most DE_LIMIT disenchants")
  eq(P.FromDE(many, dctx)[1].chance, 0.3, "no priced materials: the prior estimate (chanceOf(nil))")
  local fin = P.Finish({ actions = {} }, { buys = { { itemID = 601, unitPrice = 300, qty = 1, score = 30, estProfitUnit = 988,
    chance = 0.5, confidence = "high" } }, de = deRows, deSkill = 27, chanceOf = dctx.chanceOf, hours = 48, cut = 0.05, gold = 100000, slots = 10 })
  local of601 = {}
  for _, a in ipairs(fin.actions) do if a.itemID == 601 then of601[#of601 + 1] = a.kind end end
  eq(table.concat(of601, ","), "buy", "a Sniper hit also on the Disenchant list: one purchase, funded once")
  eq(des[1].inferred, false, "materials with sales of yours: not a guess")
  eq(P.FromDE(many, dctx)[1].inferred, true, "no priced materials: a guess")

  -- ## Buy to vendor (Vendor deals under the vendor price)
  local vs = P.FromVendor({
    { key = "v1", itemID = 801, itemName = "Junk", kind = "under", price = 100, vendor = 150, profit = 50 },
    { key = "v2", itemID = 802, kind = "use", price = 100, vendor = 90, profit = -10 },
    { key = "v3", itemID = 803, kind = "under", price = 100, vendor = 150, profit = 50, stale = true },
    { key = "v4", itemID = 804, kind = "under", price = 0, vendor = 150, profit = 150 },
  })
  eq(#vs, 1, "use rows, stale and unpriced rows left out")
  eq(vs[1].kind, "vendor", "vendor kind"); eq(vs[1].chance, 1, "a vendor always buys"); eq(vs[1].net, 50, "net = vendor price - price")
  eq(vs[1].sale, nil, "no AH cut"); eq(vs[1].deposit, 0, "no deposit"); eq(vs[1].target.key, "v1", "targets the Vendor row")
  eq(vs[1].inferred, nil, "a vendor sale is no guess")
  local manyV = {}
  for i = 1, P.VENDOR_LIMIT + 3 do manyV[i] = { key = "w" .. i, itemID = 900 + i, kind = "under", price = 100, vendor = 200, profit = 100 } end
  eq(#P.FromVendor(manyV), P.VENDOR_LIMIT, "at most VENDOR_LIMIT vendor deals")
  -- one purchase per item: of a disenchant and a vendor deal of it the better net stays
  fin = P.Finish({ actions = {} }, { de = deRows, deSkill = 27, chanceOf = dctx.chanceOf, hours = 48, cut = 0.05, gold = 100000,
    vendor = { { key = "x", itemID = 601, kind = "under", price = 300, vendor = 400, profit = 100 },
      { key = "y", itemID = 605, kind = "under", price = 100, vendor = 1000, profit = 900 } } })
  local kindOf = {}
  for _, a in ipairs(fin.actions) do kindOf[a.itemID] = (kindOf[a.itemID] and (kindOf[a.itemID] .. ",") or "") .. a.kind end
  eq(kindOf[601], "de", "the disenchant nets more: it stays alone"); eq(kindOf[605], "vendor", "the vendor pays more: it stays alone")
  eq(fin.guess, false, "a vendor deal is no guess")

  -- ## Minimum return: thin actions are dropped and counted
  local guessed = function() return { chance = 0.37, confidence = "inferred" } end
  local thin = P.Build({ now = NOW, gold = 1e9, cut = 0.05, chanceOf = guessed,
    crafts = { { recipeID = 21, itemID = 421, cost = 100, profit = 42, canCraft = 0 },
      { recipeID = 22, itemID = 422, cost = 100, profit = 26, canCraft = 0 } } })
  eq(#thin.actions, 1, "42% at a 37% chance (15.5%) stays, 26% (9.6%) goes"); eq(thin.actions[1].itemID, 421, "the thicker one")
  eq(thin.dropped, 1, "the dropped action is counted"); eq(thin.guess, true, "every chance the prior estimate: a guess")
  eq(P.Pays({ ret = P.MIN_RETURN }), true, "exactly the minimum stays")
  eq(P.Pays({ ret = P.MIN_RETURN - 1e-9 }), false, "under it goes"); eq(P.Pays({}), true, "no cost: stays")
  local sunk = P.Build({ now = NOW, gold = 1e9, batch = 1, depositOf = function() return 20 end,
    chanceOf = function() return { chance = 0.5, confidence = "high" } end,
    crafts = { { recipeID = 23, itemID = 423, cost = 100, profit = 30, canCraft = 0 } } })
  eq(#sunk.actions, 0, "30 at 50% less half a 20 deposit is 5%: dropped"); eq(sunk.dropped, 1, "and counted")
  eq(sunk.guess, false, "no actions: no guess")

  -- ## Minimum profit: actions that make less than settings.planMinProfit are left out and counted apart
  eq(P.MinProfit({}), nil, "no minimum profit by default"); eq(P.MinProfit({ planMinProfit = 0 }), nil, "zero is no minimum")
  eq(P.MinProfit({ planMinProfit = 10000 }), 10000, "minimum profit setting"); eq(P.MinProfit({ planMinProfit = -5 }), nil, "a negative minimum is ignored")
  local sure = function() return { chance = 1, confidence = "high" } end
  local small = P.Build({ now = NOW, gold = 1e9, batch = 5, chanceOf = sure, minProfit = 500,
    crafts = { { recipeID = 24, itemID = 424, cost = 100, profit = 100, canCraft = 0 },
      { recipeID = 25, itemID = 425, cost = 100, profit = 99, canCraft = 0 },
      { recipeID = 26, itemID = 426, cost = 10000, profit = 50, canCraft = 0 } } })
  eq(#small.actions, 1, "5 x 100 = 500 reaches the minimum, 5 x 99 does not"); eq(small.actions[1].itemID, 424, "the one at the minimum")
  eq(small.small, 1, "the action under the minimum profit is counted"); eq(small.dropped, 1, "one under the minimum return is counted once, as thin")
  local free = P.Build({ now = NOW, gold = 1e9, batch = 5, chanceOf = sure,
    crafts = { { recipeID = 25, itemID = 425, cost = 100, profit = 99, canCraft = 0 } } })
  eq(#free.actions, 1, "no minimum: every paying action stays"); eq(free.small, 0, "and none is counted")

  -- ## Relist from mail
  fresh()
  local db, char = A.DB.Get(), A.Util.Char()
  eq(#P.Relists(db, char, NOW), 0, "no mail snapshot: nothing to relist")
  db.inv = { [char] = { mail = { [100] = 3, [300] = 5 }, t = { mail = NOW } } }
  local function fail(id, t, kind, qty, extra)
    local f = { id = A.DB.NextId(), t = t, itemID = id, qty = qty, kind = kind, depositLost = 0, char = char, house = "R-A" }
    for k, v in pairs(extra or {}) do f[k] = v end
    db.failures[#db.failures + 1] = f
  end
  fail(100, NOW - DAY, "expired", 2); fail(100, NOW - 2 * DAY, "expired", 2); fail(100, NOW - DAY, "expired", 5, { lost = true })
  fail(100, NOW - DAY, "cancelled", 4); fail(200, NOW - DAY, "expired", 1); fail(300, NOW - 40 * DAY, "expired", 5)
  fail(300, NOW - DAY, "expired", 5, { char = "Other-Realm" })
  A.Data.Changed()
  local rl = P.Relists(db, char, NOW)
  eq(#rl, 1, "only recent own expiries still in the mail"); eq(rl[1].itemID, 100, "relist item")
  eq(rl[1].qty, 3, "relist capped by the mail count")

  -- ## Rank: no gold first, then net per gold, ties by net
  local function act(kind, net, gold, slots, id, profit)
    return { kind = kind, net = net, gold = gold, cost = gold, profit = profit or net, slots = slots or 1, itemID = id }
  end
  local r = P.Rank({ act("buy", 300, 100, 1, 1), act("buy", 200, 0, 1, 2), act("craft", 100, 10, 1, 3), act("buy", 500, 500, 1, 4),
    act("craft", 900, 0, 1, 5), act("buy", 300, 100, 1, 6) })
  local order = {}
  for _, a in ipairs(r) do order[#order + 1] = a.itemID end
  eq(table.concat(order, ","), "5,2,3,1,6,4", "gold-free first by net, then net per gold (10 > 3 = 3 > 1), ties by item id")
  r = P.Rank({ act("buy", 100, 100, 1, 1), act("buy", 200, 200, 1, 2) })
  eq(r[1].itemID, 2, "same net per gold: the bigger net first")

  -- ## Fill: skip what does not fit, a cheaper later row still funds
  local f = P.Fill(P.Rank({ act("buy", 900, 500, 1, 1), act("buy", 450, 400, 1, 2), act("buy", 20, 100, 1, 3) }), { gold = 600 })
  eq(#f.steps, 2, "the second row does not fit but the cheaper third does"); eq(f.steps[1].itemID, 1, "best first")
  eq(f.steps[2].itemID, 3, "a later, cheaper row is funded"); eq(f.steps[2].step, 2, "funded rows are numbered 1..N")
  eq(f.rest[1].itemID, 2, "the one that did not fit is over budget"); eq(f.rest[1].blocked, "gold", "blocked by gold")
  eq(f.left.gold, 0, "gold left"); eq(f.totals.gold, 600, "gold used"); eq(f.totals.net, 920, "expected net of the funded rows")
  eq(f.cheapest, 400, "cheapest unfunded cost")
  f = P.Fill(P.Rank({ act("buy", 300, 0, 2, 1), act("buy", 100, 0, 1, 2) }), { slots = 1 })
  eq(#f.steps, 1, "bag slots cap"); eq(f.steps[1].itemID, 2, "the row that needs two slots is skipped, the one slot row funds")
  eq(f.rest[1].blocked, "slots", "no bag space"); eq(f.left.slots, 0, "slots left")
  f = P.Fill(P.Rank({ act("buy", 300, 500, 3, 1) }), {})
  eq(#f.steps, 1, "no caps: everything"); eq(f.left.gold, nil, "unknown gold stays unknown"); eq(f.cheapest, nil, "nothing unfunded")
  f = P.Fill(P.Rank({ act("buy", 300, 500, 1, 1) }), { gold = 0 })
  eq(#f.steps, 0, "no gold: nothing funded"); eq(f.cheapest, 500, "cheapest to fund")

  -- ## Build: empty inputs, stop posting, amount
  local empty = P.Build({ now = NOW, gold = 1000 })
  eq(#empty.actions, 0, "no inputs: no actions"); eq(#empty.steps, 0, "no inputs: empty plan")
  local B = P.Build({ now = NOW, cut = 0.05, gold = 10000, slots = 5, stop = { [501] = true }, hours = 48,
    chanceOf = function() return { chance = 0.5, confidence = "medium" } end,
    buys = { { itemID = 201, unitPrice = 100, qty = 1, score = 30, estProfitUnit = 60, chance = 0.5, confidence = "high", trustLevel = "high" } },
    crafts = { { recipeID = 9, itemID = 501, itemName = "Stopped", cost = 100, profit = 80, canCraft = 0 } } })
  eq(#B.actions, 1, "a stop-posting craft is left out"); eq(B.steps[1].kind, "buy", "the buy stays")

  -- ## Week raises the chances: same prices, longer window
  fresh()
  local db, char = A.DB.Get(), A.Util.Char()
  -- the expired post below makes the chance tiny: no floor here, these parts test the horizon, amount and targets
  local minReturn = P.MIN_RETURN
  P.MIN_RETURN = 0
  local function plan(settings)
    for k, v in pairs(settings) do db.settings[k] = v end
    return P.Refresh(db, NOW, { char = char, settings = db.settings, range = "30d", gold = 5000000,
      crafts = function() return { { recipeID = 9, itemID = 301, itemName = "Short", cost = 100, profit = 80, canCraft = 0 } } end, buys = function() return {} end })
  end
  -- item 301 was posted once and expired, so its chance is its own (a never posted item takes SellChance's prior)
  local pid = A.DB.NextId()
  db.postings[pid] = { id = pid, t = NOW - 2 * DAY, itemID = 301, itemName = "Short", qty = 1, unit = 100, duration = 3,
    state = "expired", char = char, house = "R-A" }
  A.Data.Changed()
  local SC = A.SellChance
  eq(P.Inputs(db, NOW, { char = char }).chanceOf(999).chance, SC.Chance(nil, { db = db, now = NOW, hours = 48 }).chance,
    "never posted: SellChance's prior estimate at the horizon")
  eq(P.Inputs(db, NOW, { char = char }).chanceOf(999).confidence, "inferred", "and says so")
  eq(P.Inputs(db, NOW, { char = char, horizon = "week" }).chanceOf(999).chance > P.Inputs(db, NOW, { char = char }).chanceOf(999).chance,
    true, "a week gives the prior estimate more time")
  local q = plan({ planHorizon = nil })
  local quickChance = q.actions[1].chance
  local wk = plan({ planHorizon = "week" })
  eq(wk.horizon, "week", "the result names its horizon"); eq(q.horizon, "quick", "quick by default")
  eq(wk.actions[1].chance > quickChance, true, "a week gives a better chance to sell (" .. quickChance .. " to " .. wk.actions[1].chance .. ")")
  eq(wk.actions[1].net > q.actions[1].net, true, "so the expected net is higher"); eq(wk.actions[1].profit, q.actions[1].profit, "profit is the same")
  db.settings.planHorizon = nil

  -- ## The amount: typed invest vs gold less the reserve
  db.settings.planReserve = 1000000
  local rv = plan({ planInvest = nil })
  eq(rv.amount, 4000000, "default amount = gold on hand less the reserve"); eq(rv.caps.gold, 4000000, "and it is the gold cap")
  local iv = plan({ planInvest = 300 })
  eq(iv.amount, 300, "a typed amount replaces it"); eq(#iv.steps, 0, "the craft materials do not fit 300"); eq(#iv.rest, 1, "so it is over budget")
  eq(iv.cheapest, 500, "cheapest unfunded cost")
  db.settings.planReserve, db.settings.planInvest = nil, nil

  -- ## Targets in P.Refresh: a target caps the craft, and a bag change (inventory stamp) rebuilds the cached plan
  A.Targets.SetKeep(db, 301, 2)
  local function crafts301(R) local n = 0; for _, x in ipairs(R.actions) do if x.itemID == 301 then n = n + x.qty end end; return n end
  eq(crafts301(plan({})), 2, "a target of 2 with none held: 2 crafts")
  A.Inventory.Set(db, char, "bags", { [301] = 2 }, NOW)
  eq(crafts301(plan({})), 0, "the bags now hold the 2: the cached plan is rebuilt and crafts none")
  A.Targets.SetKeep(db, 301, nil); A.Inventory.Set(db, char, "bags", {}, NOW)
  P.MIN_RETURN = minReturn

  -- ## Inputs: your pace of sales over SellChance's window sizes the crafts; your own deposit prices the risk
  for i = 1, 3 do
    local sp = A.DB.NextId()
    db.postings[sp] = { id = sp, t = NOW - i * DAY, itemID = 302, itemName = "Paced", qty = 1, unit = 100, deposit = 60,
      duration = 3, state = "sold", char = char, house = "R-A" }
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - i * DAY + 3600, itemID = 302, itemName = "Paced", qty = 1,
      gross = 100, cut = 5, depositBack = 60, postingId = sp, char = char, house = "R-A" }
  end
  A.Data.Changed()
  near(P.Inputs(db, NOW, { char = char }).demandOf(302), 3 / A.SellChance.WINDOW_DAYS * 2, "3 sold in the window: their pace over 2 days")
  near(P.Inputs(db, NOW, { char = char, horizon = "week" }).demandOf(302), 3 / A.SellChance.WINDOW_DAYS * 7, "and over 7")
  eq(P.Inputs(db, NOW, { char = char }).demandOf(999), nil, "no sales: no pace")
  eq((P.Inputs(db, NOW, { char = char }).depositOf(302) or 0) > 0, true, "your own deposit of the item prices the risk")

  -- ## Free bag slots: general bags only, stored by the bag scan
  local R = A.InventoryRecorder
  local free = { [0] = { 3, 0 }, [1] = { 2, 8 } }
  eq(R.FreeSlots({ 0, 1, 2 }, function(b) if not free[b] then error("no bag") end return free[b][1], free[b][2] end), 3,
    "profession bags and missing bags left out")
  eq(R.FreeSlots({ 2 }, function() error("no bag") end), nil, "no bag answered: unknown")
  fresh()
  db = A.DB.Get()
  A.Inventory.SetFree(db, char, 7, NOW)
  eq(P.FreeSlots(db, char), 7, "free slots from the snapshot"); eq(db.inv[char].t.free, NOW, "snapshot time")
  eq(P.FreeSlots(db, "Nobody-Realm"), nil, "no snapshot: unknown")

  -- ## Crafts for this character: who knows a recipe, its skill, and the product at today's price when lower
  fresh()
  db = A.DB.Get()
  local Cr = A.Crafting
  Cr.Add(db, 50, { o = 800, r = { { 1, 1 } }, p = "Cooking" }, "Ann-PvP")
  Cr.Add(db, 50, { o = 800, r = { { 1, 1 } }, p = "Cooking" }, "Bob-PvP")
  Cr.Add(db, 50, { o = 800, r = { { 1, 2 } }, p = "Cooking" })
  eq(db.recipes[50].kb["Ann-PvP"] and db.recipes[50].kb["Bob-PvP"], true, "knowers add up and survive a rescan")
  eq(db.recipes[50].r[1][2], 2, "the rescan still updates the recipe")
  Cr.Add(db, 51, { o = 801, r = { { 1, 1 } }, p = "Cooking" })
  Cr.Add(db, 52, { o = 802, r = { { 1, 1 } }, p = "Blacksmithing" })
  Cr.Add(db, 53, { o = 803, r = { { 1, 1 } }, p = "Enchanting" })
  Cr.Add(db, 54, { o = 804, r = { { 1, 1 } } })
  db.profSkill = { ["Ann Lee-PvP"] = { Enchanting = { cur = 27, max = 75 }, Cooking = { cur = 1, max = 75 } } }
  local k = Cr.Knower(db, "Ann Lee-PvP")
  eq(k(53, db.recipes[53]), true, "a profession the character has")
  eq(k(51, db.recipes[51]), true, "a second profession the character has")
  eq(k(52, db.recipes[52]), false, "a profession the character does not have")
  eq(k(54, db.recipes[54]), true, "no profession on the recipe: stays")
  eq(Cr.Knower(db, "Bob-PvP")(50, db.recipes[50]), true, "seen knowing it")
  eq(Cr.Knower(db, "Cara-PvP")(52, db.recipes[52]), true, "professions unknown: stays")
  db.profSkill["Cara-PvP"] = { Mining = { cur = 50, max = 75 } }
  eq(Cr.Knower(db, "Cara-PvP")(52, db.recipes[52]), false, "our own skill readings name the professions")
  -- a whole scan of Cara's Cooking window: Cooking recipes that do not name her are not hers
  A.LevelUp.RecordSkill(db, "Cara-PvP", "Cooking", 10, 75, NOW); A.LevelUp.MarkScanned(db, "Cara-PvP", "Cooking")
  A.LevelUp.RecordSkill(db, "Cara-PvP", "Cooking", 11, 75, NOW)
  eq(db.profSkill["Cara-PvP"].Cooking.kb, true, "a new skill reading keeps the scan mark")
  eq(Cr.Knower(db, "Cara-PvP")(51, db.recipes[51]), false, "scanned profession: a recipe not naming her is out")
  Cr.Add(db, 51, { o = 801, r = { { 1, 1 } }, p = "Cooking" }, "Cara-PvP")
  eq(Cr.Knower(db, "Cara-PvP")(51, db.recipes[51]), true, "scanned profession: a recipe naming her is in")
  eq(Cr.Knower(db, "Ann Lee-PvP")(51, db.recipes[51]), true, "another character's scan mark changes nothing")
  eq(Cr.Skill(db, "Ann Lee-PvP", "Enchanting"), 27, "our own reading")
  db.profSkill["Ann Lee-PvP"] = { Enchanting = { cur = 40, max = 75 } }
  eq(Cr.Skill(db, "Ann Lee-PvP", "Enchanting"), 40, "our own reading wins")
  eq(Cr.Skill(db, "Cara-PvP", "Enchanting"), nil, "no reading: unknown")
  local sell = Cr.SellChain({ market = function(id) return id == 1 and 344 or 100 end,
    auctionator = function(id) return id == 1 and 153 or 200 end })
  local p, src = sell(1)
  eq(p, 153, "today's price below the median: sells at today's price"); eq(src, "auctionator", "and says so")
  p, src = sell(2)
  eq(p, 100, "today's price above the median: the median"); eq(src, "market", "market value")
end

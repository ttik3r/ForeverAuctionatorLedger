-- Tests for Source/Ledger/Plan.lua (AHL-81, AHL-105: Plan). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P, DAY = A.Plan, 86400
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end

  -- ## Settings: invest amount, horizon
  eq(P.Reserve, nil, "Plan has no reserve (AGB-367)")
  eq(P.Budget(10000), 10000, "budget = all the gold on hand"); eq(P.Budget(-5), 0, "budget never negative")
  eq(P.Budget(nil), nil, "unknown gold: no cap")
  eq(P.Invest({}), nil, "no invest amount by default"); eq(P.Invest({ planInvest = 0 }), nil, "zero is no amount")
  eq(P.Amount({ planInvest = 3000 }, 10000), 3000, "a typed amount wins over the gold on hand")
  eq(P.Amount({ planReserve = 2500 }, 10000), 10000, "no amount: all the gold on hand, an old saved reserve ignored")
  eq(P.Amount({}, nil), nil, "no amount and unknown gold: no cap")
  eq(P.Horizon({}), "quick", "quick by default"); eq(P.Horizon({ planHorizon = "week" }), "week", "week setting")
  eq(P.Horizon({ planHorizon = "month" }), "quick", "unknown horizon: quick")
  eq(P.Hours("quick"), 48, "quick = 48 h"); eq(P.Hours("week"), 168, "week = 168 h")
  local kinds = {}
  for k in pairs(P.KINDS) do kinds[#kinds + 1] = k end
  table.sort(kinds)
  eq(table.concat(kinds, ","), "buy,cooldown,craft,crates,de,flips,merchant,stock,vendor", "buy, flips, craft, cooldown, crates, disenchant, vendor, merchant and held stock are the plan kinds")
  for k, d in pairs(P.KINDS) do eq(P.KIND_NAME[k] ~= nil and d.module ~= nil and d.tool ~= nil, true, k .. " has its CSV name, module and tool") end

  -- A market as DealMath.Market makes it: demand (units a day), listed, sell (what you hold or craft sells for, before the
  -- cut), buySell (a unit bought at today's dip), own (your own sell chance), q (DealMath.Quality's fields). Defaults:
  -- a deep, steady market where every unit sells.
  local DM, G = A.DealMath, 10000
  local function market(o)
    o = o or {}
    return { ok = true, demand = o.demand or 1e6, listed = o.listed or 0, sell = o.sell or 3 * G, buySell = o.buySell or o.sell or 3 * G,
      own = o.own, q = { sigma = o.sigma or 0.1, days = o.days or 14, flooded = o.flooded } }
  end
  local deep = market()

  -- ## Buy list rows: resale at the market's price, units while the next one pays
  local mk = { [201] = deep, [202] = market({ buySell = 2 * G }) }
  local counts = {}
  local ctx = { stop = { [104] = true }, cut = 0.05, hours = 48, counts = counts, marketOf = function(id) return mk[id] end }
  local buys = P.FromBuys({
    { itemID = 201, unitPrice = G, qty = 10, units = 4, commodity = true, score = 30, trustLevel = "medium", auctionID = 9, seenAt = NOW - 60, trust = { score = 70, level = "medium", checks = {} } },
    { itemID = 202, unitPrice = G, qty = 2, buyout = 2 * G, score = 50, trustLevel = "high" },
    { itemID = 203, unitPrice = G, qty = 1, score = 0 },
    { itemID = 104, unitPrice = G, qty = 1, score = 90 },
    { itemID = 209, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 },
  }, ctx)
  eq(#buys, 2, "no-profit, stop-posting and unpriced buys left out"); eq(counts.noData, 1, "the one without trusted prices is counted")
  eq(buys[1].profit, (28500 - G) * 4, "buy profit = (resale after the 5% cut - price) x units")
  near(buys[1].chance, 1, "a deep market sells every unit"); near(buys[1].net, buys[1].profit - P.TRADE_COST, "so the expected net is the profit less the cost of the trade")
  eq(buys[1].gold, 4 * G, "commodity cost"); eq(buys[1].cost, 4 * G, "cost")
  eq(buys[1].confidence, "medium", "confidence = the lower of trust and the market's")
  eq(buys[1].target.auctionID, 9, "buy targets the Sniper hit"); eq(buys[1].slots, 1, "a buy takes a slot")
  eq(buys[1].seenAt, NOW - 60, "a buy keeps the time of the scan that saw it"); eq(buys[1].trust.score, 70, "and the Sniper row's trust, for the detail panel")
  eq(buys[2].qty, 2, "a single auction is bought whole"); eq(buys[2].gold, 2 * G, "single auction cost = buyout")
  near(buys[1].cut + buys[1].profit + buys[1].cost, buys[1].sale, "sale = cost + profit + cut")
  eq(math.abs(buys[1].cut / buys[1].sale - 0.05) < 0.002, true, "cut is 5% of the sale (rounded to copper)")
  local none = P.FromBuys({ { itemID = 201, unitPrice = G, qty = 5, units = 0, commodity = true, score = 30 } }, ctx)
  eq(#none, 0, "a buy with no units is not funded")
  mk[208] = market({ flooded = true })
  eq(#P.FromBuys({ { itemID = 208, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } }, ctx), 0,
    "a dip in a flood of new listings is no buy")
  -- supply and demand: the market takes 1 a day; units are bought while the next one's expected profit pays
  local slow = market({ demand = 1 })
  local sctx = { stop = {}, cut = 0.05, hours = 48, marketOf = function() return slow end, depositOf = function() return 1000 end }
  local dep = P.FromBuys({ { itemID = 207, unitPrice = G, qty = 4, units = 4, commodity = true, score = 30 } }, sctx)
  eq(dep[1].qty, 2, "1 sold a day: the 3rd unit sells 20% of the time within 2 days and does not pay")
  local sold = DM.Sold(1, 2, 2, 0)
  near(dep[1].chance, sold / 2, "chance = the units expected to sell / the units")
  eq(dep[1].deposit, 2000, "deposit = per unit x units"); eq(dep[1].reposts, 2, "a 24 h post twice within 2 days")
  near(dep[1].net, sold * 28500 - (2 - sold) * 1000 * 2 - 2 * G - P.TRADE_COST, "net = sold x resale - unsold x deposit x reposts - cost - the trade")
  near(dep[1].ret, dep[1].net / (2 * G), "ret = net / cost")
  local held = P.FromBuys({ { itemID = 207, unitPrice = G, qty = 4, units = 4, commodity = true, score = 30 } },
    { stop = {}, cut = 0.05, hours = 48, marketOf = function() return slow end, haveOf = function() return 1 end })
  eq(held[1].qty, 1, "one in your bags already takes the first place: one more")
  local mine = market({ own = { chance = 0.5, sold = 3, closed = 5, confidence = "high" } })
  local own = P.FromBuys({ { itemID = 210, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } },
    { stop = {}, cut = 0.05, hours = 48, marketOf = function() return mine end })
  near(own[1].chance, 0.75, "your own sell chance (5 closed postings: half the weight) blended into the market's")
  -- at the plan's horizon (48 h) on a market that takes 1 a day: halfway between its 2-day chance and your own
  local m2 = market({ demand = 1, own = { chance = 0.3, sold = 2, closed = 5, confidence = "medium" } })
  near(P.UnitChance(m2, 1, 48), DM.Sold(1, 2, 1, 0) + 0.5 * (0.3 - DM.Sold(1, 2, 1, 0)), "UnitChance blends at the plan's horizon")
  local never = market({ demand = 1, own = { chance = 0.01, sold = 0, closed = 20, confidence = "low" } })
  eq(P.UnitChance(never, 1, 48) < 0.2, true, "20 postings that never sold keep the chance low")

  -- ## Crafts (craft loop losses left out; materials on hand need no gold)
  local cm = { [402] = deep, [403] = deep, [405] = market({ sell = 1000 }) }
  local cctx = { stop = {}, cut = 0.05, batch = 4, marketOf = function(id) return cm[id] or deep end }
  cctx.loop = { [402] = { made = 10, sold = 8, profit = -500 }, [403] = { made = 10, sold = 9, profit = 900 } }
  local crafts = {}
  for _, a in ipairs(P.FromCrafts({
    { recipeID = 1, itemID = 401, itemName = "New", cost = G, canCraft = 0, recipe = { r = { 1, 2 } } },
    { recipeID = 2, itemID = 402, itemName = "Loss", cost = G, canCraft = 9 },
    { recipeID = 3, itemID = 403, itemName = "Winner", cost = G, canCraft = 9 },
    { recipeID = 4, itemID = 404, itemName = "Unpriced" },
    { recipeID = 5, itemID = 405, itemName = "Thin", cost = G },
  }, cctx)) do crafts[a.itemID] = a end
  eq(crafts[402], nil, "craft loop loss: left out"); eq(crafts[404], nil, "unpriced materials: left out")
  eq(crafts[405], nil, "sells under the materials: left out")
  eq(crafts[401].qty, 4, "no sales of yours: the batch"); eq(crafts[401].gold, 4 * G, "no materials: buy them for the batch")
  eq(crafts[401].confidence, "low", "no crafts recorded: low")
  near(crafts[401].net, (28500 - G) * 4, "craft net = (product after the cut - materials) x crafts x chance")
  eq(crafts[403].gold, 0, "materials on hand: no gold"); eq(crafts[403].cost, 4 * G, "but the materials still count as the cost")
  eq(crafts[403].confidence, "medium", "profitable loop: the market's confidence")
  eq(crafts[403].target.recipeID, 3, "craft targets its recipe")
  local known = {}
  cctx.knows = function(id) return id ~= 3 end
  for _, a in ipairs(P.FromCrafts({
    { recipeID = 3, itemID = 403, itemName = "Winner", cost = G, canCraft = 9 },
    { recipeID = 6, itemID = 406, itemName = "Mine", cost = G, canCraft = 9 },
  }, cctx)) do known[a.itemID] = true end
  eq(known[403], nil, "a recipe the character does not know: left out"); eq(known[406], true, "a known recipe stays")
  cctx.knows = nil
  local plan = P.Build({ now = NOW, gold = 1e9, slots = 99, ignoredItems = { [403] = NOW }, marketOf = function() return deep end,
    crafts = { { recipeID = 3, itemID = 403, cost = G }, { recipeID = 4, itemID = 404, cost = G } } })
  eq(#plan.actions == 1 and plan.actions[1].itemID == 404, true, "Plan funds only the non-ignored product")
  -- supply and demand: crafts are added while the next craft's expected profit pays
  local cmk = { [411] = market({ demand = 1 }), [413] = market({ own = { chance = 1, confidence = "high" } }) }
  local have = {}
  cctx.marketOf = function(id) return cmk[id] or deep end
  cctx.haveOf = function(id) return have[id] or 0 end
  cctx.hours = 48
  local function sizedOf()
    local out = {}
    for _, a in ipairs(P.FromCrafts({
      { recipeID = 11, itemID = 411, cost = G, canCraft = 0 },
      { recipeID = 13, itemID = 413, cost = G, canCraft = 0 },
      { recipeID = 15, itemID = 415, cost = G, canCraft = 0 },
    }, cctx)) do out[a.itemID] = a end
    return out
  end
  local sized = sizedOf()
  eq(sized[411] and sized[411].qty, 2, "the market takes 1 a day: 2 crafts in 2 days pay, a 3rd does not")
  eq(sized[411].why:find("market takes 1.0 a day, you have 0", 1, true) ~= nil, true, "why names the market's pace")
  eq(sized[413] and sized[413].qty, P.CRAFT_MAX, "sales of your own and a deep market: at most CRAFT_MAX")
  eq(sized[415] and sized[415].qty, 4, "no sales of yours: the batch")
  have[411] = 1
  eq(sizedOf()[411].qty, 1, "one in your bags takes the market's first place: 1 craft")
  have[411] = 2
  eq(sizedOf()[411], nil, "two in your bags fill what the market takes: no craft")
  cctx.marketOf, cctx.haveOf = nil, nil

  -- ## Buy to disenchant (Disenchant deals within the Enchanting skill)
  local DD = A.DEDeals
  eq(DD.SkillNeeded(20), 1, "ilvl 20: any skill"); eq(DD.SkillNeeded(21), 25, "ilvl 21: 25")
  eq(DD.SkillNeeded(25), 25, "ilvl 25: 25"); eq(DD.SkillNeeded(26), 50, "ilvl 26: 50")
  eq(DD.SkillNeeded(200), 225, "capped at 225"); eq(DD.SkillNeeded(nil), nil, "no level: unknown")
  local deRows = {
    { key = "a", itemID = 601, itemName = "Wand", ilvl = 23, price = 3 * G, de = 12 * G, profit = 9 * G, source = "estimate",
      mats = { { id = 10, chance = 1, qty = 1, price = 10 * G }, { id = 11, chance = 0.5, qty = 1, price = 2 * G } } },
    { key = "b", itemID = 602, ilvl = 40, price = G, de = 5 * G, profit = 4 * G, source = "estimate", mats = {} },
    { key = "c", itemID = 603, ilvl = 10, price = G, de = 500, profit = -500, mats = {} },
    { key = "d", itemID = 604, ilvl = 10, price = G, de = 5 * G, profit = 4 * G, stale = true, mats = {} },
    { key = "e", itemID = 605, ilvl = 10, price = G, de = 5 * G, profit = 4 * G, source = "measured", n = 6,
      mats = { { id = 10, chance = 1, qty = 1, price = 5 * G } } },
  }
  local dm = { [10] = market({ own = { chance = 0.8, sold = 4, closed = 5, confidence = "high" } }) } -- blended: sells 0.9
  local dctx = { skill = 27, cut = 0.05, hours = 48, marketOf = function(id) return dm[id] end }
  local des = P.FromDE(deRows, dctx)
  eq(#des, 2, "over the skill, no profit and stale prices left out")
  eq(des[1].itemID, 601, "ilvl 23 within skill 27"); eq(des[1].kind, "de", "disenchant kind")
  eq(des[1].gold, 3 * G, "gold = the item's price")
  eq(des[1].profit, math.floor(9.5 * G + 0.5 * 1.9 * G) - 3 * G,
    "profit = the materials after the cut when every unit sells - price: row.de's sell chances are not taken twice")
  near(des[1].chance, 10 * 0.9 / 11, "chance = materials' chances weighted by their value (no trusted market: 0)")
  eq(des[1].confidence, "low", "an estimated yield: low"); eq(des[2].confidence, "high", "a measured yield: the main material's")
  eq(des[1].target.kind, "de", "targets the Disenchant row"); eq(des[1].target.key, "a", "by its key")
  eq(des[1].deSource, "estimate", "a disenchant keeps where its yields come from"); eq(des[2].deSource, "measured", "measured or estimated")
  eq(#P.FromDE(deRows, { marketOf = dctx.marketOf }), 0, "no Enchanting skill: nothing to disenchant")
  local many = {}
  for i = 1, P.DE_LIMIT + 5 do
    many[i] = { key = "m" .. i, itemID = 700 + i, ilvl = 5, price = G, de = 5 * G, profit = 4 * G, mats = { { id = 12, chance = 1, qty = 1, price = 5 * G } } }
  end
  dm[12] = deep
  eq(#P.FromDE(many, dctx), P.DE_LIMIT, "at most DE_LIMIT disenchants")
  local dcounts = {}
  eq(#P.FromDE({ { key = "n", itemID = 606, ilvl = 5, price = G, de = 5 * G, profit = 4 * G, mats = { { id = 13, chance = 1, qty = 1, price = 5 * G } } } },
    { skill = 27, hours = 48, marketOf = dctx.marketOf, counts = dcounts }), 0, "no material on a trusted market: no disenchant")
  eq(dcounts.noData, 1, "and it is counted as not enough data")
  -- the deals share their materials' demand: each one's material queues behind the ones before it
  dm[14] = market({ demand = 1 })
  local shared = {}
  for i = 1, 3 do shared[i] = { key = "s" .. i, itemID = 620 + i, ilvl = 5, price = G, de = 3 * G, profit = 2 * G, mats = { { id = 14, chance = 1, qty = 1, price = 3 * G } } } end
  local sh = P.FromDE(shared, dctx)
  near(sh[1].chance, DM.Sold(1, 2, 1, 0), "the first deal's material: the first place in the market")
  near(sh[2].chance, DM.Marginal(1, 2, 2, 0), "the second's queues behind it")
  local fin = P.Finish({ actions = {} }, { buys = { { itemID = 601, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } },
    de = deRows, deSkill = 27, marketOf = function(id) return dm[id] or deep end, hours = 48, cut = 0.05, gold = 1e9, slots = 10 })
  local of601 = {}
  for _, a in ipairs(fin.actions) do if a.itemID == 601 then of601[#of601 + 1] = a.kind end end
  eq(table.concat(of601, ","), "buy", "a Sniper hit also on the Disenchant list: one purchase, funded once")

  -- ## Buy to vendor (Vendor deals under the vendor price)
  local vs = P.FromVendor({
    { key = "v1", itemID = 801, itemName = "Junk", kind = "under", price = 100, vendor = 150, profit = 50 },
    { key = "v2", itemID = 802, kind = "use", price = 100, vendor = 90, profit = -10 },
    { key = "v3", itemID = 803, kind = "under", price = 100, vendor = 150, profit = 50, stale = true },
    { key = "v4", itemID = 804, kind = "under", price = 0, vendor = 150, profit = 150 },
  })
  eq(#vs, 1, "use rows, stale and unpriced rows left out")
  eq(vs[1].kind, "vendor", "vendor kind"); eq(vs[1].chance, 1, "a vendor always buys"); eq(vs[1].net, 50 - P.TRADE_COST, "net = vendor price - price - the trade")
  eq(vs[1].sale, nil, "no AH cut"); eq(vs[1].deposit, 0, "no deposit"); eq(vs[1].target.key, "v1", "targets the Vendor row")
  local manyV = {}
  for i = 1, P.VENDOR_LIMIT + 3 do manyV[i] = { key = "w" .. i, itemID = 900 + i, kind = "under", price = 100, vendor = 200, profit = 100 } end
  eq(#P.FromVendor(manyV), P.VENDOR_LIMIT, "at most VENDOR_LIMIT vendor deals")
  -- one purchase per item: of a disenchant and a vendor deal of it the better net stays
  fin = P.Finish({ actions = {} }, { de = deRows, deSkill = 27, marketOf = dctx.marketOf, hours = 48, cut = 0.05, gold = 1e9,
    vendor = { { key = "x", itemID = 601, kind = "under", price = 3 * G, vendor = 4 * G, profit = G },
      { key = "y", itemID = 605, kind = "under", price = G, vendor = 10 * G, profit = 9 * G } } })
  local kindOf = {}
  for _, a in ipairs(fin.actions) do kindOf[a.itemID] = (kindOf[a.itemID] and (kindOf[a.itemID] .. ",") or "") .. a.kind end
  eq(kindOf[601], "de", "the disenchant nets more: it stays alone"); eq(kindOf[605], "vendor", "the vendor pays more: it stays alone")
  -- a Disenchant the filters hide leaves its item to the vendor deal, which the Vendor chip counts (AGB-443)
  fin = P.Finish({ actions = {} }, { de = deRows, deSkill = 27, marketOf = dctx.marketOf, hours = 48, cut = 0.05, gold = 1e9,
    filters = P.Filters({ planKindsOff = { de = true } }),
    vendor = { { key = "x", itemID = 601, kind = "under", price = 3 * G, vendor = 4 * G, profit = G },
      { key = "y", itemID = 605, kind = "under", price = G, vendor = 10 * G, profit = 9 * G } } })
  kindOf = {}
  for _, a in ipairs(fin.actions) do kindOf[a.itemID] = (kindOf[a.itemID] and (kindOf[a.itemID] .. ",") or "") .. a.kind end
  eq(kindOf[601], "vendor", "Disenchant off: the vendor deal of its item stands in"); eq(kindOf[605], "vendor", "the other vendor deal stays")
  eq(fin.kinds.vendor, 2, "the Vendor chip counts both"); eq(fin.hidden >= 1, true, "the disenchants are hidden")
  -- with Vendor off the vendor deals do not compete: the disenchant of 605 (a better net as a vendor deal) is still there
  fin = P.Finish({ actions = {} }, { de = deRows, deSkill = 27, marketOf = dctx.marketOf, hours = 48, cut = 0.05, gold = 1e9,
    filters = P.Filters({ planKindsOff = { vendor = true } }),
    vendor = { { key = "x", itemID = 601, kind = "under", price = 3 * G, vendor = 4 * G, profit = G },
      { key = "y", itemID = 605, kind = "under", price = G, vendor = 10 * G, profit = 9 * G } } })
  kindOf = {}
  for _, a in ipairs(fin.actions) do kindOf[a.itemID] = (kindOf[a.itemID] and (kindOf[a.itemID] .. ",") or "") .. a.kind end
  eq(kindOf[605], "de", "Vendor off: the item's disenchant stays, not nothing"); eq(kindOf[601], "de", "and the other disenchant")
  eq(fin.kinds.de, 2, "the Disenchant chip counts them"); eq(fin.hidden, 0, "the vendor deals of items a disenchant took are not counted")

  -- ## Minimum return and net: thin and tiny actions are dropped and counted
  local function sells(v) return function() return market({ sell = v }) end end
  local thin = P.Build({ now = NOW, gold = 1e9, cut = 0, batch = 5, marketOf = function(id) return market({ sell = id == 421 and 111000 or 109000 }) end,
    crafts = { { recipeID = 21, itemID = 421, cost = 10 * G, canCraft = 0 }, { recipeID = 22, itemID = 422, cost = 10 * G, canCraft = 0 } } })
  eq(#thin.actions, 1, "an 11% return stays, 9% goes"); eq(thin.actions[1].itemID, 421, "the thicker one")
  eq(thin.dropped, 1, "the dropped action is counted")
  local tiny = P.Build({ now = NOW, gold = 1e9, cut = 0, batch = 5, marketOf = sells(1500),
    crafts = { { recipeID = 23, itemID = 423, cost = 1000, canCraft = 0 } } })
  eq(#tiny.actions, 1, "Min profit 0: a 50% return that makes 25 silver stays"); eq(tiny.dropped, 0, "and is not dropped")
  local tinyDefault = P.Build({ now = NOW, gold = 1e9, cut = 0, batch = 5, marketOf = sells(1500), minProfit = P.DEFAULT_MIN_PROFIT,
    crafts = { { recipeID = 23, itemID = 423, cost = 1000, canCraft = 0 } } })
  eq(#tinyDefault.actions, 0, "the default Min profit (1g) leaves out the one that makes 25 silver"); eq(tinyDefault.small, 1, "and counts it under Min profit")
  eq(P.MIN_NET, nil, "there is no second floor besides Min profit")
  eq(P.Pays({ ret = P.MIN_RETURN, net = 1 }), true, "the minimum return stays whatever it nets")
  eq(P.Pays({ ret = P.MIN_RETURN - 1e-9, net = 10 * G }), false, "a return under the minimum goes")
  eq(P.Pays({ net = 1 }), true, "no cost: stays")

  -- ## Minimum profit: actions whose expected net is under settings.planMinProfit are left out and counted apart
  eq(P.MinProfit({}), P.DEFAULT_MIN_PROFIT, "1g by default"); eq(P.DEFAULT_MIN_PROFIT, 10000, "the default is 1g")
  eq(P.MinProfit({ planMinProfit = 0 }), nil, "zero is no minimum")
  eq(P.MinProfit({ planMinProfit = 20000 }), 20000, "minimum profit setting"); eq(P.MinProfit({ planMinProfit = -5 }), P.DEFAULT_MIN_PROFIT, "a negative minimum is the default")
  eq(P.MinProfit({ planMinProfit = "x" }), P.DEFAULT_MIN_PROFIT, "not a number: the default")
  local small = P.Build({ now = NOW, gold = 1e9, cut = 0, batch = 5, minProfit = 5 * G,
    marketOf = function(id) return market({ sell = id == 424 and 2 * G or id == 425 and 2 * G - 100 or 10 * G + 500 }) end,
    crafts = { { recipeID = 24, itemID = 424, cost = G, canCraft = 0 },
      { recipeID = 25, itemID = 425, cost = G, canCraft = 0 },
      { recipeID = 26, itemID = 426, cost = 10 * G, canCraft = 0 } } })
  eq(#small.actions, 1, "5 x 1g = 5g reaches the minimum, 5 x 99s does not"); eq(small.actions[1].itemID, 424, "the one at the minimum")
  eq(small.small, 1, "the action under the minimum profit is counted"); eq(small.dropped, 1, "one under the minimum return is counted once, as thin")
  local free = P.Build({ now = NOW, gold = 1e9, cut = 0, batch = 5, marketOf = sells(2 * G - 100),
    crafts = { { recipeID = 25, itemID = 425, cost = G, canCraft = 0 } } })
  eq(#free.actions, 1, "no minimum: every paying action stays"); eq(free.small, 0, "and none is counted")

  -- ## Sniper Recommended deals (SniperPicks rows) as buys: the price Auctionator saw, not checked live
  local pm = { [701] = market({ listed = 3 }), [702] = market({ demand = 1, listed = 10 }), [703] = market({ flooded = true, listed = 5 }),
    [704] = deep, [705] = deep, [706] = deep, [707] = market({ listed = 5, sigma = 0.5 }) }
  local pcounts = {}
  local pctx = { stop = { [705] = true }, skip = { [706] = true }, cut = 0.05, hours = 48, counts = pcounts,
    marketOf = function(id) return pm[id] end, seenOf = function(id) return id == 701 and 3 * 3600 or nil end }
  local function pick(id, price) return { itemID = id, key = tostring(id), itemName = "Pick" .. id, current = price or G, safe = 3 * G, value = 3 * G } end
  local picks = P.FromPicks({ pick(701), pick(702), pick(703), pick(704), pick(705), pick(706), pick(707), { itemID = 708, current = nil } }, pctx)
  local byId = {}
  for _, a in ipairs(picks) do byId[a.itemID] = a end
  eq(#picks, 4, "the flooded, stop-posting, live-hit and unpriced picks are left out"); eq(pcounts.noData, 1, "the flooded one is counted")
  eq(byId[701].kind, "buy", "a pick is a buy"); eq(byId[701].source, "picks", "from the picks"); eq(byId[701].target.kind, "pick", "a click opens its Recommended row")
  eq(byId[701].qty, 1, "one unit, the listing Auctionator saw, though 3 are listed"); eq(byId[701].gold, G, "at the price Auctionator saw")
  eq(byId[702].qty, 1, "one unit of a slow market too"); eq(byId[704].qty, 1, "listed units unknown: one unit")
  eq(byId[701].seen, 3 * 3600, "seen: seconds since Auctionator saw the price"); eq(byId[702].seen, nil, "nil: today")
  eq(byId[701].why:find("not checked live", 1, true) ~= nil, true, "the why says it was not checked live")
  eq(byId[701].why:find("3h ago", 1, true) ~= nil, true, "and when Auctionator saw it"); eq(byId[702].why:find("today", 1, true) ~= nil, true, "or today")
  eq(byId[701].whyEn:find("not checked live", 1, true) ~= nil, true, "the English why too")
  eq(byId[701].confidence, "low", "a steady market too: a pick is a lead for a live scan, low confidence")
  eq(P.FromPicks({ pick(707) }, pctx)[1].confidence, "low", "an unsteady market stays low")
  eq(byId[701].why:find("Lead", 1, true) ~= nil, true, "the why calls it a lead")
  local pdrop = {}
  eq(#P.FromPicks({ pick(709, 29000) }, { cut = 0.05, hours = 48, counts = pdrop, marketOf = function() return deep end }), 0, "no unit pays: left out")
  eq(pdrop.dropped, 1, "and counted")

  -- Finish: live buys first, picks second; a pick wins over a disenchant or vendor deal of its item
  local fm = function() return deep end
  local win = P.Finish({ actions = {} }, { gold = 1e9, cut = 0.05, hours = 48, marketOf = fm, picks = { pick(711) },
    buys = { { itemID = 712, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } },
    vendor = { { key = "pv", itemID = 711, kind = "under", price = G, vendor = 10 * G, profit = 9 * G },
      { key = "pw", itemID = 712, kind = "under", price = G, vendor = 10 * G, profit = 9 * G } } })
  local kindsOf = {}
  for _, a in ipairs(win.actions) do kindsOf[a.itemID] = (kindsOf[a.itemID] and (kindsOf[a.itemID] .. ",") or "") .. a.kind .. ":" .. a.source end
  eq(kindsOf[711], "buy:picks", "the pick alone: the vendor deal of its item is dropped"); eq(kindsOf[712], "buy:sniper", "a live hit still wins")
  local live = P.Finish({ actions = {} }, { gold = 1e9, cut = 0.05, hours = 48, marketOf = fm, picks = { pick(712) },
    buys = { { itemID = 712, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } } })
  eq(#live.actions, 1, "an item with a live hit gets no pick"); eq(live.actions[1].source, "sniper", "the hit")
  -- an item the current scan searched gets no pick: bought (its hit gone, the units in the mail) or nothing cheap found
  local searched = P.Finish({ actions = {} }, { gold = 1e9, cut = 0.05, hours = 48, marketOf = fm, picks = { pick(713), pick(714) },
    searched = { [713] = true } })
  eq(#searched.actions, 1, "the searched item's pick is left out"); eq(searched.actions[1].itemID, 714, "the other stays")
  -- an item ScanDiff saw sold out since is left out
  local gone = P.FromPicks({ pick(715), pick(716) }, { cut = 0.05, hours = 48, marketOf = fm,
    seenOf = function(id) return id == 715 and P.GONE or nil end })
  eq(#gone, 1, "the sold-out pick is left out"); eq(gone[1].itemID, 716, "the other stays")

  -- Min profit compares the expected net, not the profit if everything sells
  local slowM = market({ demand = 1, listed = 10 })
  local one = P.FromPicks({ pick(720) }, { cut = 0.05, hours = 48, marketOf = function() return slowM end })[1]
  eq(one.net < one.profit, true, "slow market: the expected net is under the profit")
  local mid = math.floor((one.net + one.profit) / 2)
  local floored = P.Finish({ actions = {} }, { gold = 1e9, cut = 0.05, hours = 48, minProfit = mid, marketOf = function() return slowM end, picks = { pick(720) } })
  eq(#floored.actions, 0, "profit reaches the floor, the expected net does not: left out"); eq(floored.small, 1, "and counted under Min profit")
  eq(#P.Finish({ actions = {} }, { gold = 1e9, cut = 0.05, hours = 48, minProfit = math.floor(one.net), marketOf = function() return slowM end, picks = { pick(720) } }).actions, 1,
    "a net at the floor stays")

  -- Finish counts what is left out by reason
  local rich = market({ sell = 4 * G })
  local rm = { [731] = market({ sell = 6 * G }), [732] = rich, [733] = rich, [734] = rich, [735] = rich, [736] = rich,
    [737] = market({ flooded = true }), [738] = rich, [739] = rich }
  local bigShare = P.BIG_SHARE
  P.BIG_SHARE = 0 -- the cap itself here; the buy that may go over it is tested below (AGB-548)
  local why = P.Finish({ actions = {} }, { gold = 8 * G, cut = 0.05, hours = 48, minProfit = G, marketOf = function(id) return rm[id] end,
    picks = { pick(731, 24000), pick(732, 19000), pick(733, 19000), pick(734, 19000), pick(735, 19000), pick(736, 19000),
      pick(737), pick(738, 39000), pick(739, 30000) } })
  eq(why.left.why.share, 1, "one is over a quarter of the amount on its item"); eq(why.left.why.gold, 1, "one is over what is left")
  eq(why.left.why.slots, 0, "none lacks bag space"); eq(#why.rest, 2, "the two make the rest")
  eq(why.noData, 1, "the flooded one counts as thin prices"); eq(why.dropped, 1, "the one no unit of which pays counts under the return")
  eq(why.small, 1, "the one under Min profit counts")
  local bags = P.Finish({ actions = {} }, { gold = 1e9, slots = 1, cut = 0.05, hours = 48, marketOf = fm, picks = { pick(741), pick(742) } })
  eq(bags.left.why.slots, 1, "no bag space is counted")

  -- a bigger amount funds more of the picks
  local many, manyMk = {}, {}
  for i = 1, 8 do many[i] = pick(750 + i, 15000); manyMk[750 + i] = deep end
  local function stepsAt(gold) return #P.Build({ now = NOW, gold = gold, cut = 0.05, hours = 48, marketOf = function(id) return manyMk[id] end, picks = many }).steps end
  eq(stepsAt(10 * G), 6, "10g funds 6 of the 1.5g picks"); eq(stepsAt(50 * G), 8, "50g funds all 8")
  -- a quarter of the amount on one item: a 1.5g pick needs 6g
  local quarter = P.Build({ now = NOW, gold = 4 * G, cut = 0.05, hours = 48, marketOf = fm, picks = { pick(759, 15000) } })
  eq(#quarter.steps, 0, "4g: over a quarter on the pick"); eq(quarter.rest[1] and quarter.rest[1].blocked, "share", "and says why")
  eq(#P.Build({ now = NOW, gold = 6 * G, cut = 0.05, hours = 48, marketOf = fm, picks = { pick(759, 15000) } }).steps, 1, "6g: the pick fits its quarter")
  P.BIG_SHARE = bigShare

  -- ## Concentration: at most P.MAX_SHARE of the amount on one item
  local spread = P.Build({ now = NOW, gold = 10 * G, cut = 0, batch = 5, marketOf = sells(3 * G),
    crafts = { { recipeID = 27, itemID = 427, cost = G, canCraft = 0 } } })
  eq(#spread.steps, 0, "5g of a 10g amount on one item is not funded"); eq(spread.rest[1].blocked, "share", "and says why")
  local fits = P.Build({ now = NOW, gold = 20 * G, cut = 0, batch = 5, marketOf = sells(3 * G),
    crafts = { { recipeID = 27, itemID = 427, cost = G, canCraft = 0 } } })
  eq(#fits.steps, 1, "5g of a 20g amount is a quarter: funded")

  -- ## AGB-548: the selling window of an item (P.Window), and the one buy that may go over the cap (P.Convinced)
  do
    eq(P.Window(market({ demand = 1 }), 48), 168, "1 sold a day (gear, a recipe): a week to sell")
    eq(P.Window(market({ demand = 0.2 }), 48), 168, "slower still: never more than a week")
    eq(P.Window(market({ demand = 2 }), 48), 96, "2 a day: the days the market takes 7 units, 4")
    eq(P.Window(market({ demand = 3.5 }), 48), 48, "3.5 a day: 2 days")
    eq(P.Window(market({ demand = 40 }), 48), 48, "bulk: 2 days, never less")
    eq(P.Window(market({ demand = 40 }), 168), 168, "the Week setting is a week for every item")
    eq(P.Window({ ok = true }, 48), 48, "no pace known: the setting's hours")
    eq(P.WindowLabel(48), "2 days", "2 days"); eq(P.WindowLabel(168), "7 days", "7 days"); eq(P.WindowLabel(96), "4 days", "4 days")
    eq(P.WindowRange({ { hours = 48 }, { hours = 48 }, {} }, 168), "2 days", "the summary names one window when the actions share it")
    eq(P.WindowRange({ { hours = 168 }, { hours = 48 }, { hours = 96 } }, 48), "2-7 days", "and the range of a mix")
    eq(P.WindowRange({ {} }, 168), "7 days", "no action with a window: the setting's")
    -- the buy list reads each item's own window (m.hours, set where the market is built), the setting's hours without one
    local wm, bm = market({ demand = 1 }), market({ demand = 40 })
    wm.hours, bm.hours = 168, 48
    local wins = { [861] = wm, [862] = bm, [863] = market({ demand = 1 }) }
    local wb = P.FromBuys({ { itemID = 861, unitPrice = G, qty = 4, units = 4, commodity = true, score = 30 },
      { itemID = 862, unitPrice = G, qty = 4, units = 4, commodity = true, score = 30 },
      { itemID = 863, unitPrice = G, qty = 4, units = 4, commodity = true, score = 30 } },
      { stop = {}, cut = 0.05, hours = 48, marketOf = function(id) return wins[id] end, depositOf = function() return 1000 end })
    eq(wb[1].hours .. "/" .. wb[2].hours .. "/" .. wb[3].hours, "168/48/48", "each buy carries its item's window; no m.hours: the setting's")
    eq(wb[1].reposts, 7, "a 24 h post a day of its week"); eq(wb[2].reposts, 2, "and of its 2 days")
    eq(wb[1].qty > wb[3].qty, true, "the week holds more units of the slow seller than 2 days do (" .. wb[1].qty .. " to " .. wb[3].qty .. ")")
    near(wb[1].chance, DM.Sold(1, 7, wb[1].qty, 0) / wb[1].qty, "its chance is over its own week")
    local pw = P.FromPicks({ pick(861, 2 * G), pick(862, 2 * G) }, { stop = {}, cut = 0.05, hours = 48, marketOf = function(id) return wins[id] end })
    eq(pw[1].hours .. "/" .. pw[2].hours, "168/48", "picks too")
    local cw = P.FromCrafts({ { recipeID = 7, itemID = 861, itemName = "Slow", cost = G, canCraft = 0 }, { recipeID = 8, itemID = 862, itemName = "Bulk", cost = G, canCraft = 0 } },
      { stop = {}, cut = 0.05, hours = 48, batch = 5, marketOf = function(id) return wins[id] end })
    eq(cw[1].hours .. "/" .. cw[2].hours, "168/48", "crafts too"); eq(cw[1].reposts, 7, "with the deposit of each day of the window")

    -- a buy is convinced over the cap by its return, the gap between the price and the market's and a sure sale (its resale already weighs the price's volatility)
    local function buyOf(o)
      o = o or {}
      local cost = o.cost or 26 * G
      return { kind = o.kind or "buy", itemID = o.id or 1, gold = cost, cost = cost, slots = 1, profit = 0, net = o.net or cost * 0.35, ret = o.ret or 0.35,
        chance = o.chance or 0.99, sale = o.sale or cost * 1.5, confidence = o.conf or "medium" }
    end
    eq(P.Convinced(buyOf()), true, "a 35% return, a resale 1.5 x the price, a sure sale")
    eq(P.Convinced(buyOf({ ret = 0.2 })), false, "a return under P.BIG_RETURN is not")
    eq(P.Convinced(buyOf({ sale = 26 * G * 1.2 })), false, "a resale under P.BIG_GAP x the price is not")
    eq(P.Convinced(buyOf({ chance = 0.7 })), false, "a sale that may not happen is not")
    eq(P.Convinced(buyOf({ kind = "craft" })), false, "a craft puts no gold on an item's resale: not")
    eq(P.Convinced(buyOf({ kind = "de" })), false, "a disenchant has no next listing: not")
    eq(P.Convinced(buyOf({ kind = "flips" })), true, "a flip is a buy to resell")
    local cap = { gold = 100 * G, share = 25 * G, big = 50 * G }
    local f = P.Fill({ buyOf({ id = 1 }), buyOf({ id = 2 }), buyOf({ id = 3, ret = 0.05 }), buyOf({ id = 4, cost = 60 * G }) }, cap)
    eq(#f.steps, 1, "one over the cap"); eq(f.steps[1].itemID, 1, "the first in rank order that is convinced"); eq(f.steps[1].over, true, "marked, for the panel")
    eq(f.rest[1].blocked .. f.rest[2].blocked .. f.rest[3].blocked, "shareshareshare", "the second convinced, the weak one and the one over half stay blocked")
    eq(f.rest[1].over, nil, "only the one funded is marked")
    local g = P.Fill({ buyOf({ id = 5 }) }, { gold = 100 * G, share = 25 * G })
    eq(#g.steps, 0, "no caps.big: the cap holds"); eq(g.rest[1].blocked, "share", "as before")
    local h = P.Fill({ buyOf({ id = 6, cost = 60 * G }), buyOf({ id = 7 }) }, { gold = 40 * G, share = 10 * G, big = 20 * G })
    eq(h.rest[1].blocked, "gold", "over budget still comes first"); eq(h.rest[2].blocked, "share", "and 26g is over the 20g the exception allows")
    -- through P.Build: a slow pick priced under its market, 6g of a 20g amount (a quarter is 5g)
    local slowM = market({ demand = 1, sell = 10 * G }); slowM.hours = 168
    local slowPlan = P.Build({ now = NOW, gold = 20 * G, cut = 0.05, hours = 48, marketOf = function() return slowM end,
      picks = { pick(871, 6 * G), pick(872, 6 * G) } })
    eq(#slowPlan.steps, 1, "the slow pick goes over its quarter"); eq(slowPlan.steps[1].over, true, "and says so"); eq(slowPlan.rest[1].blocked, "share", "the other one does not")
    eq(slowPlan.caps.big, 10 * G, "half the amount at most"); eq(slowPlan.over == slowPlan.steps[1], true, "the result names it")
    eq(P.Blocked(slowPlan), "share", "the rest is still over a quarter")
    local tiny = P.Build({ now = NOW, gold = 10 * G, cut = 0.05, hours = 48, marketOf = function() return slowM end, picks = { pick(873, 6 * G) } })
    eq(#tiny.steps, 0, "6g of 10g is over half the amount: no exception")
  end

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

  -- ## Rank: no gold first, then net per trade, ties by return
  local function act(kind, net, gold, slots, id, profit, ret)
    return { kind = kind, net = net, gold = gold, cost = gold, profit = profit or net, slots = slots or 1, itemID = id, ret = ret }
  end
  local r = P.Rank({ act("buy", 300, 100, 1, 1), act("buy", 200, 0, 1, 2), act("craft", 100, 10, 1, 3), act("buy", 500, 500, 1, 4),
    act("craft", 900, 0, 1, 5), act("buy", 300, 100, 1, 6) })
  local order = {}
  for _, a in ipairs(r) do order[#order + 1] = a.itemID end
  eq(table.concat(order, ","), "5,2,4,1,6,3", "gold-free first by net, then the net of the trade (500 > 300 = 300 > 100), ties by item id")
  r = P.Rank({ act("buy", 200, 400, 1, 1, nil, 0.5), act("buy", 200, 200, 1, 2, nil, 1) })
  eq(r[1].itemID, 2, "same net per trade: the bigger return first")
  -- AGB-547: a copper-dust listing with a huge return ranks under a buy that nets 3g
  r = P.Rank({ act("buy", 1200, 5, 1, 1, nil, 240), act("buy", 3 * G, 3 * G, 1, 2, nil, 1), act("buy", 2 * G, 10 * G, 1, 3, nil, 0.2) })
  eq(r[1].itemID, 2, "3g net on 3g ranks first, not the 5 copper at 24,000%"); eq(r[3].itemID, 1, "the dust listing ranks last")

  -- ## AGB-547: a purchase costs a fixed trade, and one under the minimum cost is no trade at all
  eq(P.TRADE_COST > 0 and P.MIN_COST > 0, true, "the trade cost and the minimum cost are set")
  local tctx = { stop = {}, cut = 0.05, hours = 48, marketOf = function() return deep end }
  local tb = P.FromBuys({ { itemID = 231, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } }, tctx)[1]
  eq(tb.trade, P.TRADE_COST, "a buy carries the cost of the trade"); near(tb.net, tb.profit - P.TRADE_COST, "and its net is after it")
  near(tb.ret, tb.net / tb.cost, "the return is that net over the cost")
  eq(P.FromCrafts({ { recipeID = 31, itemID = 232, itemName = "Made", cost = G, canCraft = 9 } }, { stop = {}, cut = 0.05, batch = 4, marketOf = function() return deep end })[1].trade,
    0, "a craft buys nothing to resell: no trade cost")
  local dust = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 9, hours = 48, minProfit = 0, marketOf = function() return deep end,
    buys = { { itemID = 233, unitPrice = 5, qty = 1, units = 1, commodity = true, score = 30 },
      { itemID = 234, unitPrice = P.MIN_COST - 1, qty = 1, units = 1, commodity = true, score = 30 },
      { itemID = 235, unitPrice = P.MIN_COST, qty = 1, units = 1, commodity = true, score = 30 } } })
  eq(dust.cheap, 2, "two purchases under the minimum cost are counted")
  eq(#dust.actions, 1, "and left out"); eq(dust.actions[1].itemID, 235, "the one at the minimum cost stays")
  eq(dust.dropped, 0, "they are not counted as an under-return drop")
  local free = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 9, hours = 48, minProfit = 0, batch = 4, marketOf = function() return deep end,
    crafts = { { recipeID = 32, itemID = 236, itemName = "Cheap craft", cost = 5, canCraft = 9 } } })
  eq(free.cheap, 0, "a craft is not held to the minimum cost")
  do
    -- the price tiers of one commodity are one search and one buy: one trade, and the minimum cost on their sum
    local tiers = P.FromBuys({ { itemID = 241, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 },
      { itemID = 241, unitPrice = G + 100, qty = 1, units = 1, commodity = true, score = 30 },
      { itemID = 241, unitPrice = G + 200, qty = 1, units = 1, commodity = true, score = 30 },
      { itemID = 242, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30 } }, tctx)
    local paidFor, onlyOne = 0, nil
    for _, a in ipairs(tiers) do if a.itemID == 241 then paidFor = paidFor + a.trade else onlyOne = a.trade end end
    eq(paidFor, P.TRADE_COST, "3 tiers of one commodity pay one trade, not three"); eq(onlyOne, P.TRADE_COST, "another item pays its own")
    near(tiers[2].net, tiers[2].profit, "a later tier's net has no trade in it"); near(tiers[2].ret, tiers[2].net / tiers[2].cost, "nor its return")
    local split = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 9, hours = 48, minProfit = 0, marketOf = function() return deep end,
      buys = { { itemID = 243, unitPrice = 3000, qty = 1, units = 1, commodity = true, score = 30 },
        { itemID = 243, unitPrice = 4000, qty = 1, units = 1, commodity = true, score = 30 },
        { itemID = 244, unitPrice = 3000, qty = 1, units = 1, commodity = true, score = 30 } } })
    eq(split.cheap, 1, "a 30s tier alone is under the minimum cost, counted once")
    local kept = {}
    for _, a in ipairs(split.actions) do kept[a.itemID] = (kept[a.itemID] or 0) + 1 end
    eq(kept[243], 2, "a 30s tier and a 40s tier of one item make 70s: both stay"); eq(kept[244], nil, "the lone 30s is left out")
    -- a hit left out under the minimum cost holds nothing against a vendor deal of its item
    local held = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 9, hours = 48, minProfit = 0, marketOf = function() return deep end,
      buys = { { itemID = 245, unitPrice = 3000, qty = 1, units = 1, commodity = true, score = 30 } },
      vendor = { { key = "v", itemID = 245, kind = "under", price = 6000, vendor = 5 * G + 6000, profit = 5 * G } } })
    eq(held.cheap, 1, "the lone cheap hit is counted")
    eq(#held.actions == 1 and held.actions[1].kind, "vendor", "and the vendor deal of its item stands")
  end
  -- the trade eats a thin profit: 3g on a 10g purchase is under the return floor after the trade, though 30% before it
  local thinM = market({ sell = 10 * G * 1.3 / 0.95 })
  local thin = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 9, hours = 48, minProfit = 0, marketOf = function() return thinM end,
    buys = { { itemID = 237, unitPrice = 10 * G, qty = 1, units = 1, commodity = true, score = 30 } } })
  eq(#thin.actions, 1, "a 30% profit on 10g still pays after the trade"); eq(thin.dropped, 0, "nothing dropped")
  local thinM2 = market({ sell = 10 * G * 1.14 / 0.95 })
  local thin2 = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 9, hours = 48, minProfit = 0, marketOf = function() return thinM2 end,
    buys = { { itemID = 238, unitPrice = 10 * G, qty = 1, units = 1, commodity = true, score = 30 } } })
  eq(#thin2.actions, 0, "14% profit on 10g is under the 10% floor once the trade is paid"); eq(thin2.dropped, 1, "and counted as under the return")

  -- ## AGB-687: under P.BANKROLL the trade cost, the minimum cost and the default Min profit scale with the amount
  do
    local S = 5 * 100 -- a starting player's 5 silver
    local base = P.Limits(nil)
    eq(base.trade == P.TRADE_COST and base.minCost == P.MIN_COST and base.minProfit == P.DEFAULT_MIN_PROFIT, true,
      "an unknown amount: the full limits")
    local at = P.Limits(P.BANKROLL)
    eq(at.trade == P.TRADE_COST and at.minCost == P.MIN_COST and at.minProfit == P.DEFAULT_MIN_PROFIT, true,
      "at the bankroll threshold: the full limits")
    local half, few = P.Limits(P.BANKROLL / 2), P.Limits(S)
    eq(half.trade < P.TRADE_COST and half.minCost < P.MIN_COST and half.minProfit < P.DEFAULT_MIN_PROFIT, true, "under it they shrink")
    eq(few.trade <= half.trade and few.minCost <= half.minCost and few.minProfit <= half.minProfit, true, "and keep shrinking with the amount")
    eq(few.trade >= 1 and few.minCost >= 1 and few.minProfit >= 1, true, "a trade still costs at least a copper")
    eq(P.MinProfit({}, S), few.minProfit, "the default Min profit of a 5s amount is the scaled one")
    eq(P.MinProfit({}, P.BANKROLL), P.DEFAULT_MIN_PROFIT, "at the threshold it is the default")
    eq(P.MinProfit({ planMinProfit = 2 * G }, S), 2 * G, "a Min profit the player set stays what he set")
    -- made-up market: an item bought at 80c resells at 1s 50c on a deep market, a vendor pays 45c for one listed at 20c,
    -- and a 1c dust listing resells at 1s 50c (a huge return on nothing)
    local cheapM = market({ sell = 150 })
    local function plan(gold)
      return P.Build({ now = NOW, cut = 0.05, gold = gold, slots = 9, hours = 48, minProfit = P.MinProfit({}, gold),
        marketOf = function() return cheapM end,
        buys = { { itemID = 251, unitPrice = 80, qty = 1, units = 1, commodity = true, score = 30 },
          { itemID = 252, unitPrice = 1, qty = 1, units = 1, commodity = true, score = 30 } },
        vendor = { { key = "v253", itemID = 253, kind = "under", price = 20, vendor = 45, profit = 25 } } })
    end
    local small = plan(S)
    local funded = {}
    for _, a in ipairs(small.steps) do funded[a.itemID] = a end
    eq(funded[251] ~= nil and funded[253] ~= nil, true, "5 silver funds the 80c buy and the 20c vendor deal")
    eq(funded[252], nil, "the 1c dust listing stays out"); eq(small.cheap, 1, "counted as costing under the minimum")
    eq(funded[251].trade, few.trade, "the buy pays the scaled trade cost"); near(funded[251].net, funded[251].profit - few.trade, "its net is after it")
    eq(funded[253].net, 25 - few.trade, "the vendor deal nets its 25c less the trade")
    eq(small.totals.gold <= S, true, "the plan spends within the 5 silver")
    eq(small.limits.trade == few.trade and small.limits.minCost == few.minCost, true, "the result carries the limits it used")
    local big = plan(P.BANKROLL)
    eq(#big.steps, 0, "at the threshold the same deals are under the full limits: nothing funded, as before")
    eq(big.cheap, 3, "all three cost under the full minimum")
  end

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
  local B = P.Build({ now = NOW, cut = 0.05, gold = 100 * G, slots = 5, stop = { [501] = true }, hours = 48, marketOf = function() return deep end,
    buys = { { itemID = 201, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30, trustLevel = "high" } },
    crafts = { { recipeID = 9, itemID = 501, itemName = "Stopped", cost = G, canCraft = 0 } } })
  eq(#B.actions, 1, "a stop-posting craft is left out"); eq(B.steps[1].kind, "buy", "the buy stays")

  -- ## Filters (AGB-443): tools and a confidence floor hide actions after they are computed
  local function filters(s) return P.Filters(s) end
  eq(next(filters({}).off), nil, "no tool is off by default"); eq(filters({}).risk, nil, "any confidence by default")
  eq(P.FiltersOn(filters({})), false, "no filter set: none on")
  local fs = filters({ planKindsOff = { craft = true, bogus = true, vendor = false, buy = "yes" }, planRisk = "high" })
  eq(fs.off.craft, true, "a tool turned off is read"); eq(fs.off.bogus, nil, "a tool the plan does not know is ignored")
  eq(fs.off.vendor, nil, "a tool saved as not off is on"); eq(fs.off.buy, nil, "only true turns a tool off")
  eq(fs.risk, "high", "the confidence floor is read"); eq(P.FiltersOn(fs), true, "a filter set: on")
  eq(filters({ planRisk = "low" }).risk, nil, "low is no floor"); eq(filters({ planRisk = 5 }).risk, nil, "junk is no floor")
  eq(filters({ planKindsOff = 7 }).off.craft, nil, "a saved tools-off that is no table is ignored")
  eq(P.Filters({ planKindsOff = { craft = true } }).off.craft, true, "the filters of the settings")

  -- through P.Build: a craft (no craft recorded: low), a buy (steady market, high trust: medium) and a vendor deal (high)
  local fin3 = { now = NOW, gold = 1e9, slots = 99, cut = 0, hours = 48, batch = 5, marketOf = function() return deep end,
    crafts = { { recipeID = 31, itemID = 431, itemName = "Crafted", cost = G, canCraft = 0 } },
    buys = { { itemID = 231, itemName = "Bought", unitPrice = G, qty = 1, units = 1, commodity = true, score = 30, trustLevel = "high" } },
    vendor = { { key = "fv", itemID = 831, itemName = "Vended", kind = "under", price = G, vendor = 3 * G, profit = 2 * G } } }
  local function kindsOf(R) local t = {}; for _, a in ipairs(R.actions) do t[#t + 1] = a.kind end; table.sort(t); return table.concat(t, ",") end
  local function withFilters(s) fin3.filters = P.Filters(s); return P.Build(fin3) end
  local FA = withFilters({})
  eq(kindsOf(FA), "buy,craft,vendor", "three tools propose"); eq(FA.hidden, 0, "nothing hidden")
  local conf = {}
  for _, a in ipairs(FA.actions) do conf[a.kind] = a.confidence end
  eq(conf.craft, "low", "a craft without records is low"); eq(conf.buy, "medium", "a buy on a steady market with high trust is medium")
  eq(conf.vendor, "high", "a vendor always pays: high")
  local netBuy
  for _, a in ipairs(FA.actions) do if a.kind == "buy" then netBuy = a.net end end
  local FB = withFilters({ planKindsOff = { craft = true } })
  eq(kindsOf(FB), "buy,vendor", "craft off: no craft row"); eq(FB.hidden, 1, "one hidden"); eq(FB.kinds.craft, 1, "the craft chip says 1")
  for _, a in ipairs(FB.actions) do if a.kind == "buy" then eq(a.net, netBuy, "a filter reprices nothing: the buy's net is the same") end end
  local FC = withFilters({ planRisk = "medium" })
  eq(kindsOf(FC), "buy,vendor", "medium or better: the low craft goes"); eq(FC.hidden, 1, "one hidden")
  local FD = withFilters({ planRisk = "high" })
  eq(kindsOf(FD), "vendor", "high only: the vendor deal"); eq(FD.hidden, 2, "two hidden"); eq(FD.kinds.buy, nil, "the buy chip counts none at that floor")
  local FE = withFilters({ planRisk = "high", planKindsOff = { vendor = true } })
  eq(#FE.actions, 0, "everything filtered: an empty plan"); eq(FE.hidden, 3, "three hidden, none left over"); eq(#FE.steps + #FE.rest, 0, "nothing to fund")
  eq(FE.dropped, FA.dropped, "filters leave the dropped count alone"); eq(FE.small, FA.small, "and the Min profit count")
  -- the gold (here a bag slot) a hidden action would have taken goes to the next one
  fin3.slots = 1
  local tight = withFilters({})
  eq(tight.steps[1].kind, "craft", "one slot: the craft takes it"); eq(#tight.rest, 2, "the other two wait")
  local freed = withFilters({ planKindsOff = { craft = true } })
  eq(#freed.steps, 1, "craft off: the slot goes to another action"); eq(freed.steps[1].kind ~= "craft", true, "not the hidden craft")
  fin3.slots, fin3.filters = nil, nil
  -- a hidden buy leaves its item to the vendor deal: under High, a low-confidence buy of an item that also has a vendor deal
  local lowBuy = { now = NOW, gold = 1e9, slots = 99, cut = 0, hours = 48, batch = 5, marketOf = function() return deep end,
    buys = { { itemID = 231, itemName = "Bought", unitPrice = G, qty = 1, units = 1, commodity = true, score = 30, trustLevel = "low" } },
    vendor = { { key = "fv", itemID = 231, itemName = "Bought", kind = "under", price = G, vendor = 3 * G, profit = 2 * G } } }
  local LA = P.Build(lowBuy)
  eq(kindsOf(LA), "buy", "no filter: the buy keeps the item alone"); eq(LA.actions[1].confidence, "low", "a low-trust buy is low confidence")
  lowBuy.filters = P.Filters({ planRisk = "high" })
  local LB = P.Build(lowBuy)
  eq(kindsOf(LB), "vendor", "High confidence: the vendor deal stands in for the hidden buy"); eq(LB.hidden, 1, "the buy is hidden")
  eq(LB.kinds.vendor, 1, "and the Vendor chip counts the vendor deal"); eq(LB.kinds.buy, nil, "the Buy chip counts none at that floor")
  -- a Sniper hit the filters hide does not block the Recommended pick of its item (a pick is a lead: Medium+ hides it
  -- too, with the low-trust hit)
  local hitAndPick = { now = NOW, gold = 1e9, slots = 99, cut = 0.05, hours = 48, marketOf = fm,
    buys = { { itemID = 711, unitPrice = G, qty = 1, units = 1, commodity = true, score = 30, trustLevel = "low" } },
    picks = { pick(711) } }
  local HA = P.Build(hitAndPick)
  eq(#HA.actions, 1, "no filter: one purchase of the item"); eq(HA.actions[1].source, "sniper", "the hit")
  hitAndPick.filters = P.Filters({ planRisk = "medium" })
  local HB = P.Build(hitAndPick)
  eq(#HB.actions, 0, "Medium+: the low-trust hit and the lead of the item are both hidden")
  eq(HB.hidden, 2, "two hidden"); eq(HB.kinds.buy, nil, "the Buy chip counts none")

  -- ## Cooldowns (AGB-455): a ready cooldown of a known recipe with a profit is a craft of its best recipe on that character
  do
    local function cd(o)
      o = o or {}
      return { kind = "known", char = o.char or "Aldric-Realm", name = o.name or "Mooncloth", itemID = o.itemID or 901,
        ready = o.ready ~= false, readyAt = o.readyAt or (NOW - 10), cost = o.cost or G, units = o.units or 1, profit = o.profit or 1,
        reagents = o.reagents or { { 801, 2 } } }
    end
    local function build(rows, extra)
      local inp = { now = NOW, gold = 1e9, slots = 99, cut = 0.05, hours = 48, marketOf = function() return deep end, cooldowns = rows }
      for k, v in pairs(extra or {}) do inp[k] = v end
      return P.Build(inp)
    end
    local R = build({ cd() })
    eq(#R.actions, 1, "a ready cooldown with a profit is one action"); local a = R.actions[1]
    eq(a.kind, "cooldown", "of the cooldown kind"); eq(a.itemID, 901, "of the product")
    eq(a.itemName, "Mooncloth on Aldric", "named by the recipe and the character")
    eq(a.profit, 28500 - G, "profit = the product after the cut - the materials"); eq(a.gold, G, "gold = the materials")
    eq(a.cost, G, "cost = the materials"); eq(a.target.kind, "cooldown", "a click opens the cooldown")
    eq(a.target.char, "Aldric-Realm", "on its character"); eq(a.source, "cooldowns", "source")
    eq(a.confidence, "low", "no craft recorded: low"); eq(a.qty, 1, "one craft per cooldown")
    eq(R.kinds.cooldown, 1, "the chip counts it")
    eq(build({ cd({ ready = false, readyAt = NOW + 600 }) }).actions[1], nil, "a cooldown that is not ready gives no action")
    eq(build({ cd({ profit = 0 }) }).actions[1], nil, "a cooldown without a profit gives none")
    eq(build({ cd({ cost = 0 }) }).actions[1] ~= nil, true, "a free craft is an action")
    eq(build({ cd({ itemID = 902 }) }, { stop = { [902] = true } }).actions[1], nil, "an item flagged stop posting gets none")
    eq(build({ { kind = "unlearned", itemID = 901, ready = true, cost = G, profit = 1 } }).actions[1], nil, "an unlearned recipe is no action")
    eq(build({ cd() }, { haveOf = function(id) return id == 801 and 2 or 0 end }).actions[1].gold, 0, "the materials on hand need no gold")
    local c2 = build({ cd(), cd({ char = "Bria-Realm", name = "Transmute" }) })
    eq(#c2.actions, 2, "another character's cooldown counts too"); eq(c2.kinds.cooldown, 2, "both in the chip")
    local who = {}
    for _, x in ipairs(c2.actions) do who[#who + 1] = x.itemName end
    table.sort(who)
    eq(table.concat(who, ","), "Mooncloth on Aldric,Transmute on Bria", "each labelled with its character")
    -- not ready now but ready within the cache's hour: left out until then
    local soon = { cd({ ready = false, readyAt = NOW + 600 }) }
    eq(#build(soon, { readyBy = NOW + 3600 }).actions, 0, "ready later within the hour: not yet")
    eq(#build(soon, { readyBy = NOW + 3600, now = NOW + 601 }).actions, 1, "and an action once its time comes")
    eq(#build(soon, { readyBy = NOW + 300 }).actions, 0, "not ready by the cache's end: none")
    -- a craft not ready yet is no supply for the ready one of the same item
    local thin = { marketOf = function() return market({ demand = 1, listed = 0, sell = 5 * G }) end, readyBy = NOW + 3600 }
    local alone = build({ cd({ char = "Bela-Realm", units = 1 }) }, thin).actions[1]
    local behind = build({ cd({ ready = false, readyAt = NOW + 600, units = 30 }), cd({ char = "Bela-Realm", units = 1 }) }, thin).actions[1]
    eq(alone and behind and behind.chance == alone.chance, true, "units of a cooldown not ready yet do not queue ahead of a ready one")
    -- confidence and the floor: a recorded craft with a steady market is medium
    local loop = { [901] = { profit = 5, made = 3, sold = 3 } }
    eq(build({ cd() }, { loop = loop }).actions[1].confidence, "medium", "crafts recorded, a steady market: medium")
    eq(#build({ cd() }, { planRisk = nil, filters = P.Filters({ planRisk = "medium" }) }).actions, 0, "the unrecorded one is hidden at Medium+")
    local H = build({ cd() }, { filters = P.Filters({ planRisk = "medium" }) })
    eq(H.hidden, 1, "counted as hidden"); eq(H.kinds.cooldown, nil, "the chip counts none at that floor")
    local O = build({ cd() }, { filters = P.Filters({ planKindsOff = { cooldown = true } }) })
    eq(#O.actions, 0, "the Cooldown chip off hides it"); eq(O.hidden, 1, "one hidden"); eq(O.kinds.cooldown, 1, "the chip still counts it")
    eq(#build({ cd() }, { loop = { [901] = { profit = -5 } } }).actions, 0, "a craft loop that shows a loss: none")
    -- one item: a craft action of it shown wins; hidden, the cooldown craft stands in
    local crafts = { { recipeID = 61, itemID = 901, itemName = "Mooncloth", cost = G, canCraft = 0 } }
    local D1 = build({ cd() }, { crafts = crafts })
    eq(#D1.actions, 1, "a shown craft of the item stands for the cooldown craft"); eq(D1.actions[1].kind, "craft", "the craft")
    local D2 = build({ cd() }, { crafts = crafts, filters = P.Filters({ planKindsOff = { craft = true } }) })
    eq(#D2.actions, 1, "the craft hidden: the cooldown craft shows"); eq(D2.actions[1].kind, "cooldown", "the cooldown")
    -- supply: a second character's cooldown craft of the same item sells behind the first's
    local slowM = market({ demand = 1 })
    local D3 = build({ cd(), cd({ char = "Bria-Realm" }) }, { marketOf = function() return slowM end, hours = 48 })
    eq(#D3.actions >= 1 and D3.actions[1].chance > (D3.actions[2] and D3.actions[2].chance or 0), true, "the second sells with a lower chance")
    -- funded by the gold: over budget lands in the rest
    local D4 = build({ cd() }, { gold = G - 1 })
    eq(#D4.steps, 0, "gold short of the materials: not funded"); eq(#D4.rest, 1, "over budget")
    -- AGB-616: a ready cooldown is the plan's first step, whatever its net
    local dear = cd({ cost = 2 * G, itemID = 901 })
    local F1 = build({ dear }, { crafts = { { recipeID = 62, itemID = 902, itemName = "Bolt", cost = G, canCraft = 0 } } })
    local fc, ff
    for _, x in ipairs(F1.actions) do if x.kind == "craft" then fc = x else ff = x end end
    eq(fc ~= nil and ff ~= nil and fc.net > ff.net, true, "the craft nets more than the cooldown")
    eq(F1.actions[1].kind, "cooldown", "the cooldown ranks first anyway"); eq(F1.steps[1].kind, "cooldown", "and is the first step")
    eq(F1.steps[2] and F1.steps[2].kind, "craft", "the craft follows")
    local F2 = build({ cd({ cost = 2 * G }), cd({ char = "Bria-Realm", name = "Transmute", itemID = 903, cost = G }) },
      { crafts = { { recipeID = 62, itemID = 902, itemName = "Bolt", cost = 0, canCraft = 0 } } })
    eq(F2.actions[1].kind .. F2.actions[2].kind, "cooldowncooldown", "two ready cooldowns come before any craft")
    eq(F2.actions[1].net >= F2.actions[2].net, true, "and go by net between themselves")
    local F3 = build({ dear }, { slots = 1, crafts = { { recipeID = 62, itemID = 902, cost = G, canCraft = 0 } } })
    eq(F3.steps[1].kind, "cooldown", "the cooldown takes the one free slot first"); eq(F3.left.slots, 0, "the slot is used")
    eq(F3.rest[1] and F3.rest[1].kind .. F3.rest[1].blocked, "craftslots", "what no longer fits is left out for slots")
    local F4 = build({ cd({ cost = 0 }) }, { haveOf = function() return 0 end, gold = 0,
      crafts = { { recipeID = 62, itemID = 902, cost = 0, canCraft = 0 } } })
    eq(F4.steps[1] and F4.steps[1].kind, "cooldown", "a cooldown with nothing to pay is first even with no gold")
  end

  -- ## Crates (AGB-455): filling crates for Merchant's Favor, worth the recipes that Favor buys
  do
    local sinks = P.FavorSinks({
      { itemID = 9001, status = "can", favor = 250, ah = 20 * G, profit = G },
      { itemID = 9002, status = "can", favor = 100, ah = 5 * G, profit = G },
      { itemID = 9003, status = "skill", favor = 100, ah = 99 * G, profit = G },
      { itemID = 9004, status = "can", favor = 100, ah = nil, profit = G },
      { itemID = 9005, status = "can", favor = 100, ah = 9 * G, profit = 0 },
      { itemID = 9006, status = "can", favor = nil, ah = 9 * G, profit = G } })
    eq(#sinks, 2, "only recipes you can learn now, with a Favor price, an AH price and a profit are sinks")
    eq(sinks[1].itemID, 9001, "the most gold per Favor first (80 copper vs 50)"); eq(sinks[1].gold, 20 * G, "worth its AH price")
    local function crate(o)
      o = o or {}
      return { crateID = o.id or 701, itemID = o.id or 701, best = { itemID = 811, qty = 5 }, fill = o.fill or 2 * G, cratePrice = (o.price ~= false) and (o.price or G) or nil,
        owned = o.owned or 2, favor = o.favor or 125, favorSource = o.src or "learned" }
    end
    local one = { { itemID = 9001, favor = 250, gold = 20 * G } }
    local function build(rows, extra)
      local inp = { now = NOW, gold = 1e9, slots = 99, cut = 0.05, hours = 48, crates = rows, sinks = one, haveOf = function(id) return id == 811 and 5 or 0 end }
      for k, v in pairs(extra or {}) do inp[k] = v or nil end
      return P.Build(inp)
    end
    local R = build({ crate() })
    eq(#R.actions, 1, "a crate whose Favor buys a recipe worth more than its fills is an action"); local a = R.actions[1]
    eq(a.kind, "crates", "the crates kind"); eq(a.itemID, 701, "of the crate"); eq(a.qty, 2, "two crates make the 250 Favor the recipe costs")
    eq(a.cost, 2 * 3 * G, "cost = the fills and the crates, held or not"); eq(a.profit, 20 * G - 6 * G, "profit = what the Favor is worth - cost")
    eq(a.gold, 2 * G, "gold = the fills you do not hold (5 of the bundle's item on hand = one fill)")
    near(a.net, a.profit, "a turn-in pays: the net is the profit"); eq(a.chance, 1, "chance 1"); eq(a.deposit, 0, "no deposit")
    eq(a.sale, nil, "a turn-in has no AH cut"); eq(a.target.kind, "crate", "a click opens the crate"); eq(a.confidence, "medium", "a learned Favor: medium")
    eq(R.kinds.crates, 1, "the chip counts it")
    eq(build({ crate({ id = 248682 }) }).actions[1].itemName, "Apprentice Herbs", "a crate is named without \"Waylaid Crate:\" (the Action column says it)")
    eq(build({ crate({ src = "estimate" }) }).actions[1].confidence, "low", "an estimated Favor: low")
    eq(#build({ crate({ src = "estimate" }) }, { filters = P.Filters({ planRisk = "medium" }) }).actions, 0, "hidden under the confidence floor")
    local off = build({ crate() }, { filters = P.Filters({ planKindsOff = { crates = true } }) })
    eq(#off.actions, 0, "the Crates chip off hides it"); eq(off.hidden, 1, "one hidden"); eq(off.kinds.crates, 1, "still counted")
    eq(#build({ crate() }, { sinks = { { itemID = 9002, favor = 250, gold = 5 * G } } }).actions, 0, "an unprofitable crate gives none")
    eq(#build({ crate() }, { sinks = {} }).actions, 0, "no recipe to spend the Favor on: none")
    eq(#build({ crate() }, { sinks = false }).actions, 0, "nor without the sinks")
    eq(#build({ crate({ owned = 0, price = false }) }).actions, 0, "a crate you neither hold nor can buy: none")
    local buy = build({ crate({ owned = 0 }) }).actions[1]
    eq(buy.gold, 2 * G + 2 * G, "unheld crates are bought: the fills you lack and the crates")
    eq(#build({ crate({ id = 702, fill = 30 * G }) }).actions, 0, "fills dearer than the Favor is worth: none")
    -- the Favor in hand buys the first of the recipe
    local held = build({ crate() }, { favorHeld = 125 }).actions[1]
    eq(held.qty, 1, "125 Favor in hand: one crate more makes the 250"); eq(held.profit, 20 * G - 3 * G, "worth the whole recipe")
    -- Favor spoken for by one crate is not worth again to the next
    local two = build({ crate(), crate({ id = 703 }) })
    eq(#two.actions, 1, "the recipe is bought once: the second crate has nothing left to buy")
    -- the same crate bought by a Sniper hit is one purchase
    local dup = build({ crate({ owned = 0 }) }, { marketOf = function() return deep end,
      buys = { { itemID = 701, itemName = "Crate", unitPrice = G, qty = 1, units = 1, commodity = true, score = 30, trustLevel = "high" } } })
    local kinds2 = {}
    for _, x in ipairs(dup.actions) do kinds2[#kinds2 + 1] = x.kind end
    eq(table.concat(kinds2, ","), "buy", "a crate the plan already buys to resell is not filled too")
    local tight = build({ crate({ owned = 0 }) }, { gold = 3 * G })
    eq(#tight.steps, 0, "gold short of the fills and crates: not funded"); eq(#tight.rest, 1, "over budget")
  end

  -- ## Cross-AH flips (AGB-455): buy at the cheap AH, sell at the other on that AH's market, confidence from the row's trust
  do
    local asked = {}
    local function at(m) return function(id, ah) asked[#asked + 1] = id .. "@" .. ah; return m end end
    local function flip(o)
      o = o or {}
      local trust = { level = o.level or "high", score = 80 }
      if o.trust == false then trust = nil end
      return { key = tostring(o.id or 301), itemID = o.id or 301, dir = "toBW", buyAH = "faction", sellAH = "blackwater", buy = o.buy or G,
        sell = 3 * G, afterCut = 28500, cut = 0.05, profit = 18500, listed = (o.listed ~= false) and (o.listed or 4) or nil, trust = trust }
    end
    local function build(rows, extra)
      local inp = { now = NOW, gold = 1e9, slots = 99, cut = 0.05, hours = 48, flips = rows, marketAt = at(deep) }
      for k, v in pairs(extra or {}) do inp[k] = v end
      return P.Build(inp)
    end
    local R = build({ flip() })
    eq(#R.actions, 1, "a flip that pays on the selling AH's market is an action"); local a = R.actions[1]
    eq(a.kind, "flips", "the flips kind"); eq(a.itemID, 301, "of the item"); eq(a.qty, 4, "the units the cheap side listed")
    eq(a.cost, 4 * G, "cost = the units at the cheap AH's price"); eq(a.gold, 4 * G, "gold the same")
    eq(a.profit, 4 * 28500 - 4 * G, "profit = the selling AH's price after its cut, less the cost")
    eq(a.chance, 1, "a deep market sells them"); eq(a.confidence, "high", "the row's trust level is the confidence")
    eq(a.target.kind, "flip", "a click opens the flip"); eq(a.target.key, "301", "its row"); eq(a.target.dir, "toBW", "and direction")
    eq(a.source, "flips", "source"); eq(R.kinds.flips, 1, "the chip counts it")
    eq(asked[1], "301@blackwater", "the market asked is the selling AH's")
    eq(P.KINDS.flips.tool, "Sniper", "the button opens Sniper")
    -- the why names both AHs and the price
    eq(a.whyEn:find("buy at faction AH, resell at Blackwater, net", 1, true) ~= nil
      and a.whyEn:find("trust high 80", 1, true) ~= nil, true, "the why names the buy and sell AH and the trust: " .. a.whyEn)
    -- trust is the confidence: low trust (or none) is low and the floor hides it
    eq(build({ flip({ level = "low" }) }).actions[1].confidence, "low", "low trust: low confidence")
    eq(build({ flip({ trust = false }) }).actions[1].confidence, "low", "no trust reading: low")
    eq(build({ flip({ level = "medium" }) }).actions[1].confidence, "medium", "medium trust: medium")
    local floor = build({ flip({ id = 301, level = "low" }), flip({ id = 302, level = "medium" }) }, { filters = P.Filters({ planRisk = "medium" }) })
    eq(#floor.actions, 1, "Medium+ hides the low-trust flip"); eq(floor.actions[1].itemID, 302, "and keeps the medium one")
    eq(floor.hidden, 1, "counted as hidden"); eq(floor.kinds.flips, 1, "the chip counts the ones at or over the floor")
    local off = build({ flip() }, { filters = P.Filters({ planKindsOff = { flips = true } }) })
    eq(#off.actions, 0, "the Flips chip off hides it"); eq(off.hidden, 1, "one hidden"); eq(off.kinds.flips, 1, "still counted")
    -- the units: 1 when the cheap side's count is unknown, at most P.FLIP_MAX
    eq(build({ flip({ listed = false }) }).actions[1].qty, 1, "unknown listed: one unit")
    eq(build({ flip({ listed = 500 }) }).actions[1].qty, P.FLIP_MAX, "never more than P.FLIP_MAX")
    -- the units stop where the selling AH's market is full: it takes 1 a day, so a 4th unit does not pay
    local thin = build({ flip({ listed = 30 }) }, { marketAt = at(market({ demand = 1, sell = 3 * G, listed = 0 })) }).actions[1]
    eq(thin == nil or thin.qty < 30, true, "a thin market takes fewer units than the cheap side lists")
    -- no price data at the selling AH, or a price there that does not pay: none, counted
    local bad = market(); bad.ok = false
    local none = build({ flip() }, { marketAt = at(bad) })
    eq(#none.actions, 0, "no trusted market at the selling AH: no action"); eq(none.noData, 1, "counted")
    eq(#build({ flip() }, { marketAt = at(market({ sell = G / 2, buySell = G / 2 })) }).actions, 0, "a selling price under the buy price: none")
    eq(#build({ flip() }, { stop = { [301] = true } }).actions, 0, "an item on the stop list gets no flip")
    eq(#build({ flip() }, { ignoredItems = { [301] = true } }).actions, 0, "nor an ignored item")
    eq(#build({ flip({ buy = 3 * G }) }).actions, 0, "a buy price over the selling price after the cut (3g for 2.85g): none")
    -- one purchase per item: a Sniper hit, a disenchant or a vendor deal of the item that stands wins
    local hit = { itemID = 301, itemName = "Item", unitPrice = G, qty = 1, units = 1, commodity = true, score = 30, trustLevel = "high" }
    local kinds = function(res) local t = {}; for _, x in ipairs(res.actions) do t[#t + 1] = x.kind end; return table.concat(t, ",") end
    eq(kinds(build({ flip() }, { marketOf = function() return deep end, buys = { hit } })), "buy", "a Sniper hit of the item wins over its flip")
    eq(kinds(build({ flip() }, { vendor = { { key = "301", itemID = 301, itemName = "Item", kind = "under", price = G, vendor = 2 * G, profit = G } } })),
      "vendor", "a vendor deal of the item wins over its flip")
    -- a hidden hit leaves the item to the flip
    local hid = build({ flip() }, { marketOf = function() return deep end, buys = { hit }, filters = P.Filters({ planKindsOff = { buy = true } }) })
    eq(kinds(hid), "flips", "a hit the filters hide does not block the flip")
    -- the flip's units sell behind the held ones: 200 held, a market taking 1 a day
    local stock = { haveOf = function() return 200 end, marketAt = at(market({ demand = 1, listed = 0 })) }
    local held = build({ flip() }, { haveOf = stock.haveOf, marketAt = stock.marketAt, ah = "blackwater" })
    eq(#held.actions, 0, "units behind a stock the market takes weeks to sell at the selling AH: none")
    -- the held units, crafts and buys resell at the resale AH: they are no supply at the other AH
    local other = build({ flip() }, { haveOf = stock.haveOf, marketAt = stock.marketAt, ah = "faction" })
    eq(#other.actions, 1, "a stock that resells at the faction AH does not queue ahead of a flip selling at Blackwater")
  end

  -- ## Through P.Refresh: DealMath.Quality's market of each item (a steady 3g, 20 listed, listings dropping by 1 / MARKET_SHARE units a day, of which MARKET_SHARE are read as sales: 1 a day)
  fresh()
  local db, char = A.DB.Get(), A.Util.Char()
  local quality, steady = DM.Quality, { ok = true, days = 14, price = 3 * G, safe = 3 * G, sigma = 0, current = 3 * G + 1, age = 0,
    volume = 20, listed = 0, demand = 1 / DM.MARKET_SHARE }
  DM.Quality = function(key) return key == "999" and { ok = true, days = 14, safe = 3 * G, sigma = 0, current = 3 * G + 1, age = 0, volume = 20 } or steady end
  local function plan(settings)
    for k, v in pairs(settings) do db.settings[k] = v end
    return P.Refresh(db, NOW, { char = char, settings = db.settings, range = "30d", gold = 5000000,
      crafts = function() return { { recipeID = 9, itemID = 301, itemName = "Short", cost = G, canCraft = 0 } } end, buys = function() return {} end })
  end
  -- ## Week: more time to sell, so more crafts sell
  local q = plan({ planHorizon = nil })
  local wk = plan({ planHorizon = "week" })
  eq(wk.horizon, "week", "the result names its horizon"); eq(q.horizon, "quick", "quick by default")
  eq(q.actions[1].hours, 168, "1 sold a day: Quick gives the item a week to sell (AGB-548)")
  eq(q.actions[1].qty > 2, true, "so more than the 2 crafts that pay within 2 days"); eq(q.actions[1].qty, wk.actions[1].qty, "as many as Week does")
  eq(q.actions[1].net, wk.actions[1].net, "at the same expected net")
  -- 10 sold a day: Quick keeps 2 days; Week still takes a week
  steady.demand = 10 / DM.MARKET_SHARE; A.Data.Changed()
  db.settings.planHorizon = nil
  local qb = plan({ planHorizon = nil })
  local wkb = plan({ planHorizon = "week" })
  eq(qb.actions[1].hours, 48, "a bulk item: 2 days under Quick"); eq(wkb.actions[1].hours, 168, "and a week under Week")
  eq(wkb.actions[1].reposts, 7, "its deposit counts each day of that week"); eq(qb.actions[1].reposts, 2, "and of its 2 days")
  steady.demand = 1 / DM.MARKET_SHARE; A.Data.Changed()
  db.settings.planHorizon = nil

  -- ## The amount: typed invest vs all the gold on hand
  local rv = plan({ planInvest = nil })
  eq(rv.amount, 5000000, "default amount = all the gold on hand"); eq(rv.caps.gold, 5000000, "and it is the gold cap")
  local iv = plan({ planInvest = 300 })
  eq(iv.amount, 300, "a typed amount replaces it"); eq(#iv.steps, 0, "the craft materials do not fit 300"); eq(#iv.rest, 1, "so it is over budget")
  eq(iv.cheapest, q.actions[1].gold, "cheapest unfunded cost: the materials of the crafts of its week")
  db.settings.planInvest = nil

  -- ## Filters in P.Refresh (AGB-443): read from the settings on every refresh, with no new prices
  local pf = plan({})
  eq(#pf.actions, 1, "no filter: the craft"); eq(pf.hidden, 0, "nothing hidden"); eq(pf.kinds.craft, 1, "the craft chip says 1")
  local netUnfiltered = pf.actions[1].net
  local poff = plan({ planKindsOff = { craft = true } })
  eq(#poff.actions, 0, "Craft off through the settings"); eq(poff.hidden, 1, "one hidden"); eq(#poff.steps, 0, "nothing funded")
  db.settings.planKindsOff = nil
  local prisk = plan({ planRisk = "medium" })
  eq(#prisk.actions, 0, "the craft is low confidence: Medium+ hides it"); eq(prisk.hidden, 1, "one hidden"); eq(prisk.kinds.craft, nil, "its chip counts none")
  db.settings.planRisk = nil
  local pback = plan({})
  eq(#pback.actions, 1, "filters cleared: the craft is back"); eq(pback.actions[1].net, netUnfiltered, "at the same expected net")

  -- ## Inputs: the market's pace, else your own over SellChance's window; your own deposit prices the risk
  for i = 1, 3 do
    local sp = A.DB.NextId()
    db.postings[sp] = { id = sp, t = NOW - i * DAY, itemID = 302, itemName = "Paced", qty = 1, unit = 100, deposit = 60,
      duration = 3, state = "sold", char = char, house = "R-A" }
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - i * DAY + 3600, itemID = 302, itemName = "Paced", qty = 1,
      gross = 100, cut = 5, depositBack = 60, postingId = sp, char = char, house = "R-A" }
  end
  A.Data.Changed()
  local inp = P.Inputs(db, NOW, { char = char })
  near(inp.marketOf(302).demand, 1, "the market's pace (its drops times MARKET_SHARE) when it is faster than yours")
  near(inp.marketOf(301).demand, 1, "the same for an item with no posting of yours")
  near(P.UnitChance(inp.marketOf(301), 1, 48), DM.Marginal(1, 2, 1, 0), "the Plan's chance for one unit in 2 days runs on the discounted pace")
  eq(P.UnitChance(inp.marketOf(301), 1, 48) < DM.Marginal(1 / DM.MARKET_SHARE, 2, 1, 0), true, "not on every drop of the listings")
  eq(inp.marketOf(302).own ~= nil, true, "your own sell chance of an item you sold")
  eq(inp.marketOf(301).own, nil, "no posting of yours: no own chance (no made-up prior)")
  near(DM.Market(DM.Quality("999"), inp.marketOf(302).own).demand, 3 / A.SellChance.WINDOW_DAYS, "no market pace: your own")
  eq(inp.marketOf(999).reason, "noDemand", "no pace at all: no demand known"); eq(inp.marketOf(999).ok, false, "so no deal")
  near(P.Inputs(db, NOW, { char = char, demandMult = 2 }).marketOf(302).demand, 2, "an event's multiplier scales the demand")
  eq((inp.depositOf(302) or 0) > 0, true, "your own deposit of the item prices the risk")
  DM.Quality = quality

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
  -- the profession list's Enchanting reading (t = 0, AGB-382) does not make Dee's other professions known
  db.profSkill["Dee-PvP"] = { Enchanting = { cur = 150, max = 225, t = 0 } }
  eq(Cr.Knower(db, "Dee-PvP")(52, db.recipes[52]), true, "profession list reading alone: other recipes stay")
  db.profSkill["Dee-PvP"].Mining = { cur = 50, max = 75, t = NOW }
  eq(Cr.Knower(db, "Dee-PvP")(52, db.recipes[52]), false, "with a window reading the professions are known")
  eq(Cr.Knower(db, "Dee-PvP")(53, db.recipes[53]), true, "and the profession list's Enchanting counts among them")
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

  -- ## Recommended picks through P.Refresh and when Auctionator saw them
  local house = A.ScanDiff.House("faction")
  -- "Today" is the player's local day (P.SeenOf), and NOW is local midnight in some zones (00:00 in Los Angeles):
  -- these checks run at least 3 hours into NOW's local day, so their earlier-today sightings stay in today (AGB-654)
  local lt = os.date("*t", NOW)
  local T = NOW + math.max(0, 3 * 3600 - (lt.hour * 3600 + lt.min * 60 + lt.sec))
  db.scanDiff = { [house] = { [761] = { { T - 2 * DAY, 5, G }, { T, 0 } }, [762] = { { T - 2 * DAY, 5, G }, { T, 4, G } },
    [764] = { { T - 2 * 3600, 5, G }, { T - 3600, 0 } }, [765] = { { T - 2 * DAY, 0 }, { T - 2 * 3600, 4, G } },
    [766] = { { T - 2 * DAY, 5, G }, { T - DAY, 0 } } } }
  -- the game has no os library, only date and time (AGB-387)
  local realOs = os
  os = nil
  local okSeen, seen = pcall(function()
    local f = P.SeenOf(db, "faction", T)
    return { f(761), f(762), f(764), f(765), f(766), f(763), P.SeenOf(db, "faction", T + 30)(762) }
  end)
  os = realOs
  eq(okSeen, true, "SeenOf runs without the os library, as in the game (" .. tostring(not okSeen and seen or "") .. ")")
  seen = okSeen and seen or {}
  eq(seen[1], P.GONE, "sold out at the last scan: gone"); eq(seen[2], 0, "seen at this moment")
  eq(seen[3], P.GONE, "seen earlier today, sold out since: gone")
  eq(seen[4], 2 * 3600, "sold out days ago, seen again today: its age")
  eq(seen[5], nil, "sold out yesterday: not today's news, Auctionator's price stands")
  eq(seen[6], nil, "never scanned: unknown"); eq(seen[7], 30, "seconds since the sighting")
  DM.Quality = function() return steady end -- restored below
  local picked = P.Refresh(db, T, { char = char, settings = db.settings, range = "30d", gold = 5000000,
    picks = function() return { { itemID = 762, itemName = "Pick", current = 6000 } } end })
  local got
  for _, a in ipairs(picked.actions) do if a.itemID == 762 then got = a end end
  eq(got ~= nil and got.source, "picks", "Refresh reads the picks into the plan"); eq(got and got.seen, 0, "with when Auctionator saw them")
  local function refreshAt(invest, extra)
    db.settings.planInvest = invest
    local res = P.Refresh(db, T, { char = char, settings = db.settings, range = "30d", gold = 5000000,
      picks = function() return { { itemID = 762, itemName = "Pick", current = 6000 }, { itemID = 764, itemName = "Gone", current = 6000 } } end,
      searched = extra })
    db.settings.planInvest = nil
    local n = 0
    for _, a in ipairs(res.steps) do if a.source == "picks" then n = n + 1 end end
    return res, n
  end
  local r0, n0 = refreshAt(0)
  eq(r0.amount, 5000000, "Invest 0: the gold on hand"); eq(n0, 1, "and the pick is funded, the sold-out one is not")
  local r1, n1 = refreshAt(1)
  eq(r1.amount, 1, "Invest 1c: one copper"); eq(n1, 0, "funds no pick"); eq(r1.left.why.gold, 1, "the pick is over what is left")
  local rc, nc = refreshAt(99999999999)
  eq(rc.amount, 99999999999, "Invest at the gold cap"); eq(nc, 1, "funds the pick"); eq(rc.left.gold > 0, true, "and leaves the rest unused")
  local _, ns = refreshAt(nil, function() return { [762] = true } end)
  eq(ns, 0, "the item the scan searched: no pick through Refresh either")

  -- ## Cooldowns and crates through P.Refresh (AGB-455): the real lists feed the plan, readiness is read on every refresh
  do
    fresh()
    db = A.DB.Get()
    local me = "Aldric-Realm"
    db.recipes = { [18560] = { n = "Mooncloth", o = 14342, q = 1, r = { { 14256, 2 } }, p = "Tailoring", kb = { [me] = true } } }
    db.profSkill = { [me] = { Tailoring = { cur = 300, max = 300, t = NOW } } }
    db.cooldowns = { [me] = { [18560] = { name = "Mooncloth", readyAt = NOW + 600, len = 4 * 86400 } } }
    local realChains, realBase = A.Crafting.Chains, GetSpellBaseCooldown
    GetSpellBaseCooldown = function(spell) if spell == 18560 then return 4 * 86400 * 1000, 0 end return 0, 0 end
    A.Cooldowns.baseLen = {}
    local prices = { [14256] = 1000, [14342] = 5 * G }
    local function price(id) return prices[id], prices[id] and "auctionator" end
    A.Crafting.Chains = function() return price, price end
    local function cdPlan(at, settings)
      for k, v in pairs(settings or {}) do db.settings[k] = v end
      return P.Refresh(db, at, { char = char, settings = db.settings, range = "30d", gold = 5000000,
        buys = function() return {} end })
    end
    local function cds(R) local n = 0; for _, a in ipairs(R.actions) do if a.kind == "cooldown" then n = n + 1 end end; return n end
    eq(cds(cdPlan(NOW)), 0, "a cooldown with ten minutes left gives no action")
    local ready = cdPlan(NOW + 601)
    eq(cds(ready), 1, "once ready, the same cached hour gives the action")
    local act
    for _, a in ipairs(ready.actions) do if a.kind == "cooldown" then act = a end end
    eq(act.itemName, "Mooncloth on Aldric", "named by recipe and character"); eq(act.itemID, 14342, "of its product")
    eq(act.gold, 2000, "the materials from the Crafts price chain")
    eq(cds(cdPlan(NOW + 601, { planKindsOff = { cooldown = true } })), 0, "the chip off: hidden through the settings")
    db.settings.planKindsOff = nil
    A.Cooldowns.Record(db, me, 18560, "Mooncloth", 4 * 86400, NOW + 700, 4 * 86400)
    A.Data.Changed() -- the recipe scan that records it ends with Changed
    eq(cds(cdPlan(NOW + 701)), 0, "crafted again: the cooldown runs and the action is gone")
    A.Crafting.Chains, GetSpellBaseCooldown = realChains, realBase

    -- crates: Favor.Crates rows and the recipes Favor buys (RecipeSources.LearnRows) from their own modules; the Favor in hand is read each time
    local RS, F, FR = A.RecipeSources, A.Favor, A.FavorRec
    local realRate, realLearn, realCrates, realHeld = RS.FavorRate, RS.LearnRows, F.Crates, FR and FR.FavorHeld
    RS.FavorRate = function() return { name = "Merchant's Favor", gold = 10 } end
    RS.LearnRows = function() return { { itemID = 9001, status = "can", favor = 250, ah = 20 * G, profit = G } } end
    F.Crates = function() return { { crateID = 701, itemID = 701, best = { itemID = 811, qty = 5 }, fill = 2 * G, cratePrice = G, owned = 2,
      favor = 125, favorSource = "learned" } } end
    A.FavorRec = A.FavorRec or {}
    local held = 0
    A.FavorRec.FavorHeld = function() return held end
    local function crates(settings)
      return P.Refresh(db, NOW + 800, { char = char, settings = db.settings, range = "30d", gold = 50 * G, buys = function() return {} end })
    end
    local function crateOf(R) for _, a in ipairs(R.actions) do if a.kind == "crates" then return a end end end
    A.Data.Changed() -- the cached hour holds the plan without Favor
    local cr = crateOf(crates())
    eq(cr ~= nil and cr.qty, 2, "Refresh reads the crates and what their Favor buys into the plan")
    eq(cr.gold, 4 * G, "funded from the gold on hand: the two fills (no fill items held); the two crates are held")
    held = 125
    eq(crateOf(crates()).qty, 1, "the Favor in hand is read on every refresh, not kept with the cached hour")
    held = 0
    A.Modules.Set("crates", false)
    eq(crateOf(crates()), nil, "the Crates module off: no crate action"); eq(crates().kinds.crates, nil, "and no count")
    A.Modules.Set("crates", true)
    A.Modules.Set("recipes", false)
    eq(crateOf(crates()), nil, "Recipe sources off: the Favor buys nothing known, no crate action")
    A.Modules.Set("recipes", true)
    RS.FavorRate, RS.LearnRows, F.Crates = realRate, realLearn, realCrates
    if FR then FR.FavorHeld = realHeld else A.FavorRec = nil end
  end

  -- ## Flips through P.Refresh (AGB-455): the Blackwater flip rows are read once per cached hour, only with Sniper on and
  -- Blackwater prices
  do
    fresh()
    db = A.DB.Get()
    local B = A.Blackwater
    local realFlips, calls = B.Flips, 0
    B.Flips = function()
      calls = calls + 1
      return { count = 2, rows = {
        { key = "301", itemID = 301, dir = "toBW", buyAH = "faction", sellAH = "blackwater", buy = G, sell = 3 * G, afterCut = 28500, cut = 0.05,
          profit = 18500, listed = 2, trust = { level = "medium", score = 70 } },
        { key = "pet", name = "Pet", dir = "toHome", buyAH = "blackwater", sellAH = "faction", buy = G, sell = 3 * G, afterCut = 28500, cut = 0.05,
          profit = 18500, listed = 2 } } }
    end
    local function flips(at)
      local R = P.Refresh(db, at, { char = char, settings = db.settings, range = "30d", gold = 50 * G, buys = function() return {} end })
      local list = {}
      for _, a in ipairs(R.actions) do if a.kind == "flips" then list[#list + 1] = a end end
      return list, R
    end
    local t = NOW + 3 * 3600
    eq(#flips(t), 0, "no Blackwater prices: no flips"); eq(calls, 0, "and the flip rows are not computed")
    db.candlesBW = { ["301"] = { [1] = { c = G } } }
    local list, R = flips(t + 3600)
    eq(#list, 1, "Refresh reads the flips into the plan"); eq(calls, 1, "once")
    eq(list[1].itemID, 301, "the item"); eq(list[1].qty, 2, "the units the cheap side listed"); eq(list[1].confidence, "medium", "the row's trust")
    eq(list[1].buyAH .. list[1].sellAH, "factionblackwater", "a flip keeps its two AHs"); eq(list[1].trust.score, 70, "and its trust, for the detail panel")
    eq(R.kinds.flips, 1, "the chip counts it; a row without an item id (a pet) is left out")
    flips(t + 3600); eq(calls, 1, "a second refresh within the hour reuses them")
    db.settings.planRisk = "high"
    eq(#flips(t + 3600), 0, "High confidence hides the medium-trust flip, with no new reading"); eq(calls, 1, "the rows stay cached")
    db.settings.planRisk = nil
    A.Modules.Set("sniper", false)
    eq(#flips(t + 7200), 0, "Sniper off: no flips"); eq(calls, 1, "and none read")
    A.Modules.Set("sniper", true)
    B.Flips = realFlips
    db.candlesBW = nil
  end
  DM.Quality = quality
end

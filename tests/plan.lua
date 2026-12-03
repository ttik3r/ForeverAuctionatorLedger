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
  eq(table.concat(kinds, ","), "buy,craft,restock", "only buy, restock and craft are plan kinds")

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

  -- ## Restock (items with a buy row left out)
  local cctx = { stop = {}, skip = { [201] = true }, cut = 0.05,
    chanceOf = function(id) return { chance = id == 301 and 0.5 or 0.25, confidence = "high" } end }
  local rs = P.FromRestock({
    { itemID = 301, itemName = "Short", current = 100, value = 200, profit = 80, need = 5 },
    { itemID = 201, itemName = "Also a hit", current = 100, value = 200, profit = 80, need = 5 },
    { itemID = 302, itemName = "Stocked", current = 100, value = 200, profit = 80, need = 0 },
  }, cctx)
  eq(#rs, 1, "restock: buy rows and stocked items left out"); eq(rs[1].profit, 400, "restock profit = profit per unit x need")
  eq(rs[1].net, 80 * 5 * 0.5, "restock net = profit x need x chance"); eq(rs[1].gold, 500, "restock gold = price x need")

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
  local r = P.Rank({ act("buy", 300, 100, 1, 1), act("buy", 200, 0, 1, 2), act("restock", 100, 10, 1, 3), act("buy", 500, 500, 1, 4),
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
  f = P.Fill(P.Rank({ act("restock", 300, 0, 2, 1), act("restock", 100, 0, 1, 2) }), { slots = 1 })
  eq(#f.steps, 1, "bag slots cap"); eq(f.steps[1].itemID, 2, "the row that needs two slots is skipped, the one slot row funds")
  eq(f.rest[1].blocked, "slots", "no bag space"); eq(f.left.slots, 0, "slots left")
  f = P.Fill(P.Rank({ act("buy", 300, 500, 3, 1) }), {})
  eq(#f.steps, 1, "no caps: everything"); eq(f.left.gold, nil, "unknown gold stays unknown"); eq(f.cheapest, nil, "nothing unfunded")
  f = P.Fill(P.Rank({ act("buy", 300, 500, 1, 1) }), { gold = 0 })
  eq(#f.steps, 0, "no gold: nothing funded"); eq(f.cheapest, 500, "cheapest to fund")

  -- ## Build: empty inputs, restock skips items with a buy, stop posting, amount
  local empty = P.Build({ now = NOW, gold = 1000 })
  eq(#empty.actions, 0, "no inputs: no actions"); eq(#empty.steps, 0, "no inputs: empty plan")
  local B = P.Build({ now = NOW, cut = 0.05, gold = 10000, slots = 5, stop = { [501] = true }, hours = 48,
    chanceOf = function() return { chance = 0.5, confidence = "medium" } end,
    buys = { { itemID = 201, unitPrice = 100, qty = 1, score = 30, estProfitUnit = 60, chance = 0.5, confidence = "high", trustLevel = "high" } },
    restock = { { itemID = 201, current = 100, value = 200, profit = 80, need = 5 },
      { itemID = 501, current = 100, value = 200, profit = 80, need = 5 } } })
  eq(#B.actions, 1, "restock of a bought or stop-posting item left out"); eq(B.steps[1].kind, "buy", "the buy stays")

  -- ## Week raises the chances: same prices, longer window
  fresh()
  local db, char = A.DB.Get(), A.Util.Char()
  local function plan(settings)
    for k, v in pairs(settings) do db.settings[k] = v end
    return P.Refresh(db, NOW, { char = char, settings = db.settings, range = "30d", gold = 5000000,
      restock = function() return { { itemID = 301, itemName = "Short", current = 100, value = 200, profit = 80, need = 5 } } end,
      crafts = function() return {} end, buys = function() return {} end })
  end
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
  eq(iv.amount, 300, "a typed amount replaces it"); eq(#iv.steps, 0, "500 of restock does not fit 300"); eq(#iv.rest, 1, "so it is over budget")
  eq(iv.cheapest, 500, "cheapest unfunded cost")
  db.settings.planReserve, db.settings.planInvest = nil, nil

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
end

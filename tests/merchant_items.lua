-- Tests for Ledger/MerchantItems.lua, Recorder/Merchant.lua and Plan's merchant resale feed (AGB-689): what a merchant
-- sells is recorded when its window opens (unit price, npc, zone, stock, other currency, reputation), and Plan offers
-- buying it to post on the AH when the AH value after the cut and deposit beats the unit price. A made-up merchant
-- and made-up markets. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local MI, P, DM, G = A.MerchantItems, A.Plan, A.DealMath, 10000
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local function byID(rows) local t = {} for _, r in ipairs(rows) do t[r.itemID] = r end return t end
  fresh()
  local db = A.DB.Get()
  eq(type(db.merchantItems), "table", "new saves have the merchant table")

  -- ## Recording: every item of a merchant's list on MERCHANT_SHOW
  local merchant = {
    { id = 93001, price = 20, stack = 5, avail = -1, ok = true },                         -- a pack of 5 at 20c: 4c each
    { id = 93002, price = 10, stack = 1, avail = -1, ok = true },
    { id = 93003, price = 0, stack = 1, avail = -1, ok = true, cur = "Made-up Token", amt = 3 }, -- another currency
    { id = 93004, price = 5000, stack = 1, avail = 2, ok = true },                         -- limited stock: 2 left
    { id = 93005, price = 9000, stack = 1, avail = -1, ok = false },                       -- needs a standing you lack
  }
  local names = { "UnitGUID", "UnitName", "GetRealZoneText", "GetMerchantNumItems", "GetMerchantItemID", "GetMerchantItemInfo",
    "GetMerchantItemCostInfo", "GetMerchantItemCostItem", "C_MerchantFrame" }
  local saved = {}
  for _, k in ipairs(names) do saved[k] = _G[k] end
  local realName = UnitName
  UnitGUID = function(u) return u == "npc" and "Creature-0-1-0-1-77002-0000ABCDEF" or nil end
  UnitName = function(u) if u == "npc" then return "Made-up Vendor" end return realName(u) end
  GetRealZoneText = function() return "Made-up Town" end
  GetMerchantNumItems = function() return #merchant end
  GetMerchantItemID = function(i) return merchant[i].id end
  C_MerchantFrame = nil
  GetMerchantItemInfo = function(i)
    local m = merchant[i]
    return "Item " .. m.id, nil, m.price, m.stack, m.avail, m.ok, true, m.cur ~= nil
  end
  GetMerchantItemCostInfo = function(i) return merchant[i].cur and 1 or 0 end
  GetMerchantItemCostItem = function(i) return nil, merchant[i].amt, nil, merchant[i].cur end
  A.Modules.Set("vendor", false)
  eq(A.Merchant.OnShow(), 0, "Vendor off: nothing is recorded")
  eq(next(db.merchantItems), nil, "and nothing is saved")
  A.Modules.Set("vendor", true)
  eq(A.Merchant.OnShow(), 5, "every item the merchant sells is recorded")
  local fac, me = MI.Faction(), A.Util.Char()
  eq(fac, "Alliance", "recorded under the character's faction")
  local e = db.merchantItems[fac][93001][77002]
  eq(e.n == "Made-up Vendor" and e.z == "Made-up Town" and e.c == 20 and e.q == 5, true, "npc, zone, price and stack size are kept")
  eq(db.merchantItems[fac][93003][77002].cur, "Made-up Token", "the other currency is kept")
  local rows = byID(MI.Rows(db, fac, me))
  eq(rows[93001] and rows[93001].price, 4, "the unit price is the price over the stack size")
  eq(rows[93001].stack == 5 and rows[93001].name == "Made-up Vendor" and rows[93001].zone == "Made-up Town" and rows[93001].npc == 77002,
    true, "a row names the merchant, its zone and the stack it sells")
  eq(rows[93002].price, 10, "a single item's unit price is its price")
  eq(rows[93003], nil, "an item sold for another currency is left out")
  eq(rows[93004] and rows[93004].stock, 2, "a limited stock is kept")
  eq(rows[93002].stock, nil, "an unlimited one has none")
  eq(rows[93005], nil, "an item under a reputation the character lacks is left out")
  eq(MI.Rows(db, "Horde", me)[1], nil, "the other faction has none of it")
  -- the client's C_MerchantFrame table, when it has one
  C_MerchantFrame = { GetItemInfo = function(i)
    local m = merchant[i]
    return { price = m.price, stackCount = m.stack, numAvailable = m.avail, isPurchasable = m.ok, hasExtendedCost = m.cur ~= nil }
  end }
  merchant[2].price = 12
  eq(A.Merchant.OnShow(), 5, "C_MerchantFrame: recorded again")
  eq(byID(MI.Rows(db, fac, me))[93002].price, 12, "C_MerchantFrame: the new price replaces the old")
  -- a character with the standing sees the item; the one without still does not
  MI.Record(db, fac, 93005, 77002, { name = "Made-up Vendor", price = 9000, stack = 1, buyable = true }, "Alt-Realm", NOW + 1)
  eq(byID(MI.Rows(db, fac, "Alt-Realm"))[93005] ~= nil, true, "reputation: the character seen able to buy it gets it")
  eq(byID(MI.Rows(db, fac, me))[93005], nil, "reputation: the one seen unable still does not")
  eq(byID(MI.Rows(db, fac, "Third-Realm"))[93005], nil, "reputation: nor one never seen at the merchant")
  -- the cheapest merchant of an item wins; at most MAX_SEEN merchants per item, the newest kept
  MI.Record(db, fac, 93002, 77003, { name = "Cheaper Vendor", price = 8, stack = 1, buyable = true }, me, NOW + 2)
  eq(byID(MI.Rows(db, fac, me))[93002].name, "Cheaper Vendor", "the cheapest merchant of an item is the row")
  for i = 1, MI.MAX_SEEN + 2 do MI.Record(db, fac, 93006, 78000 + i, { name = "V" .. i, price = 100, stack = 1, buyable = true }, me, NOW + i) end
  local count = 0
  for _ in pairs(db.merchantItems[fac][93006]) do count = count + 1 end
  eq(count, MI.MAX_SEEN, "at most MAX_SEEN merchants per item")
  eq(db.merchantItems[fac][93006][78001], nil, "the oldest goes")
  for _, k in ipairs(names) do _G[k] = saved[k] end

  -- ## Plan feed: buy at the merchant, post on the AH
  -- A market as DealMath.Market makes it (tests/plan.lua's): a deep, steady one sells every unit.
  local function market(o)
    o = o or {}
    return { ok = true, demand = o.demand or 1e6, listed = o.listed or 0, sell = o.sell or 30, buySell = o.buySell or o.sell or 30,
      own = o.own, q = { sigma = o.sigma or 0.1, days = o.days or 14, flooded = o.flooded } }
  end
  -- The limits are set here: a copper margin passes only small ones, which AGB-687 scales to the bankroll.
  local limits = { min = P.MIN_COST, trade = P.TRADE_COST }
  P.MIN_COST, P.TRADE_COST = 0, 0
  local vial = { itemID = 93001, npc = 77002, name = "Made-up Vendor", zone = "Made-up Town", price = 4, stack = 5 }
  local mk = { [93001] = market({ sell = 12 }) }
  local counts = {}
  local ctx = { stop = {}, cut = 0.05, hours = 48, counts = counts, marketOf = function(id) return mk[id] end,
    depositOf = function() return 1 end }
  local out = P.FromMerchant({ vial }, ctx)
  local a = out[1]
  eq(#out == 1 and a.kind, "merchant", "a merchant item that resells above its price is an action")
  local sellNet = A.Market.AfterCut(12, nil, 0.05)
  eq(a.qty, P.MERCHANT_MAX, "a deep market takes the most a plan buys of one item")
  eq(a.qty % vial.stack, 0, "whole stacks: the merchant sells 5 at a time")
  eq(a.cost == 4 * a.qty and a.gold == a.cost, true, "cost = unit price x units")
  eq(a.profit, sellNet * a.qty - a.cost, "profit = the AH value after the cut x units - cost")
  near(a.chance, 1, "a deep market sells every unit")
  eq(a.deposit, a.qty, "the deposit of a 24 h post of every unit")
  eq(a.merchant == "Made-up Vendor" and a.zone == "Made-up Town", true, "the action names the merchant and its zone")
  eq(a.why:find("Made-up Vendor", 1, true) ~= nil and a.whyEn:find("Made-up Vendor", 1, true) ~= nil, true, "its why names the merchant")
  eq(a.target, nil, "nothing to open: the merchant is in the world")
  eq(a.confidence, P.MarketLevel(mk[93001]), "confidence is the market's: the merchant's price is set")
  -- the marginal rule: a thin market takes fewer stacks; one full of your own units none
  mk[93001] = market({ sell = 12, demand = 2 })
  local thin = P.FromMerchant({ vial }, ctx)[1]
  eq(thin ~= nil and thin.qty > 0 and thin.qty < P.MERCHANT_MAX and thin.qty % vial.stack == 0, true,
    "a thin market: whole stacks while the next pays, got " .. tostring(thin and thin.qty))
  local nextEV = 0
  for j = 1, vial.stack do nextEV = nextEV + DM.EV(1, P.UnitChance(mk[93001], thin.qty + j, 48), sellNet, 4, 1, 2) end
  eq(nextEV < 0, true, "the next stack would not pay")
  counts = {}
  ctx.counts, ctx.haveOf = counts, function() return 1000 end
  eq(#P.FromMerchant({ vial }, ctx), 0, "a thin market full of your own units: no action")
  eq(counts.dropped, 1, "counted as dropped")
  ctx.haveOf = nil
  -- the AH value after the cut and deposit has to beat the unit price
  mk[93001] = market({ sell = 4 })
  eq(#P.FromMerchant({ vial }, ctx), 0, "4c on the AH (4c after the cut): no gain on a 4c unit")
  mk[93001] = market({ sell = 12 })
  -- a limited stock caps the units; stop posting, ignored, skipped and untrusted items are left out
  local stocked = P.FromMerchant({ { itemID = 93001, name = "V", price = 4, stack = 5, stock = 2 } }, ctx)[1]
  eq(stocked.qty, 10, "a stock of 2 is 2 purchases of 5")
  eq(#P.FromMerchant({ vial }, { stop = { [93001] = true }, cut = 0.05, hours = 48, marketOf = ctx.marketOf }), 0, "stop posting: left out")
  eq(#P.FromMerchant({ vial }, { ignoredItems = { [93001] = NOW }, cut = 0.05, hours = 48, marketOf = ctx.marketOf }), 0, "an ignored item: left out")
  eq(#P.FromMerchant({ vial }, { skip = { [93001] = true }, cut = 0.05, hours = 48, marketOf = ctx.marketOf }), 0, "an item another action buys: left out")
  counts = {}
  eq(#P.FromMerchant({ vial }, { cut = 0.05, hours = 48, counts = counts, marketOf = function() return { ok = false } end }), 0,
    "an untrusted market: left out")
  eq(counts.noData, 1, "and counted once")

  -- ## In the plan: its chip, the trade, the minimum cost, one purchase per item
  local function build(extra)
    local inp = { now = NOW, cut = 0.05, gold = 1e9, slots = 99, hours = 48, minProfit = 0, merchant = { vial },
      marketOf = function(id) return mk[id] end, depositOf = function() return 1 end }
    for kk, v in pairs(extra or {}) do inp[kk] = v end
    return P.Build(inp)
  end
  local plan = build()
  local got
  for _, x in ipairs(plan.actions) do if x.kind == "merchant" then got = x end end
  eq(got ~= nil and got.itemID, 93001, "Plan offers the merchant resale")
  eq(plan.kinds.merchant, 1, "the Merchant chip counts it")
  eq(P.KINDS.merchant.buys and P.KINDS.merchant.module, "vendor", "a purchase of the Vendor tool")
  eq(P.KIND_NAME.merchant ~= nil, true, "it has its CSV name")
  plan = build({ filters = P.Filters({ planKindsOff = { merchant = true } }) })
  eq(#plan.actions == 0 and plan.hidden == 1 and plan.kinds.merchant == 1, true, "the chip off hides it and keeps its count")
  P.TRADE_COST = 7
  plan = build()
  eq(plan.actions[1].trade, 7, "a merchant purchase pays the trade")
  P.TRADE_COST, P.MIN_COST = 0, 1000
  plan = build()
  eq(#plan.actions == 0 and plan.cheap == 1, true, "under the minimum cost it is counted, not offered")
  P.MIN_COST = 0
  plan = build({ minProfit = 10 * G })
  eq(#plan.actions == 0 and plan.small == 1, true, "under Min profit it is counted, not offered")
  plan = build({ buys = { { itemID = 93001, unitPrice = 3, qty = 5, units = 5, commodity = true, score = 30 } } })
  local kinds = {}
  for _, x in ipairs(plan.actions) do if x.itemID == 93001 then kinds[#kinds + 1] = x.kind end end
  eq(table.concat(kinds, ","), "buy", "a Sniper buy of the item wins: one purchase per item")

  -- ## At the merchant (AGB-698): the open window's wares, marked when their AH net beats the merchant's unit price
  for _, k in ipairs(names) do saved[k] = _G[k] end
  GetMerchantNumItems = function() return #merchant end
  GetMerchantItemID = function(i) return merchant[i].id end
  C_MerchantFrame = nil
  GetMerchantItemInfo = function(i)
    local m = merchant[i]
    return "Item " .. m.id, nil, m.price, m.stack, m.avail, m.ok, true, m.cur ~= nil
  end
  GetMerchantItemCostInfo = function(i) return merchant[i].cur and 1 or 0 end
  GetMerchantItemCostItem = function(i) return nil, merchant[i].amt, nil, merchant[i].cur end
  local wares = byID(A.Merchant.Wares())
  eq(wares[93001] and wares[93001].price, 4, "wares: the unit price is the purchase's price over its stack")
  eq(wares[93001].slot == 1 and wares[93001].stack == 5, true, "wares: each keeps its slot and stack")
  eq(wares[93003], nil, "wares: an item for another currency is left out")
  eq(wares[93005], nil, "wares: one the character cannot buy (a standing it lacks) is left out")
  eq(wares[93004].stock == 2 and wares[93002].stock == nil, true, "wares: a limited stock is kept, an unlimited one has none")
  for _, k in ipairs(names) do _G[k] = saved[k] end
  local realInputs, have, horizon, stopped = P.MarketInputs, 0, nil, {}
  P.MarketInputs = function(_, _, o)
    horizon = o and o.horizon
    return { stop = stopped, hours = 48, cut = 0.05, marketOf = function(id) return mk[id] end, depositOf = function() return 1 end,
      haveOf = function() return have end }
  end
  db.settings.planHorizon = "week"
  local shelf = { { slot = 1, itemID = 93001, price = 6, stack = 5 }, { slot = 2, itemID = 93001, price = 4, stack = 5, stock = 2 },
    { slot = 3, itemID = 93002, price = 20, stack = 1 } }
  local adv = MI.Advice(db, NOW, shelf)
  local v = adv[93001]
  eq(v ~= nil, true, "advice: an item whose AH net beats its price is marked")
  eq(horizon, "week", "advice: on the Plan's horizon")
  eq(v.unitPrice, 4, "advice: an item listed twice is judged at its cheaper slot")
  eq(v.sellNet, sellNet - 1, "advice: the AH net of a unit, after the cut and one deposit")
  eq(v.profit, sellNet - 1 - 4, "advice: the profit of a unit")
  eq(v.qty == 10 and v.stack == 5 and v.stock == 2, true, "advice: how many, at most its stock (2 purchases of 5)")
  eq(adv[93002], nil, "advice: 20c each for a 12c AH value: not marked")
  -- any profit: 4c a unit (20c for 5) that the AH takes at 8c is marked under a 1g Min profit and Plan's limits, which
  -- would leave it out of a plan
  P.MIN_COST, P.TRADE_COST = limits.min, limits.trade
  db.settings.planMinProfit = G
  mk[93001] = market({ sell = 8, demand = 2000, listed = 13000 })
  local bulk = MI.Advice(db, NOW, { { slot = 1, itemID = 93001, price = 4, stack = 5 } })[93001]
  eq(bulk ~= nil and bulk.profit, 8 - 1 - 4, "advice: 4c for an 8c AH value is marked whatever Plan's floors")
  local planned = P.FromMerchant({ vial }, { cut = 0.05, hours = 48, marketOf = ctx.marketOf, depositOf = ctx.depositOf })[1]
  eq(planned == nil or P.LeftOut(planned, P.MinProfit(db.settings)) ~= nil, true, "advice: Plan keeps its floors: it leaves this one out")
  eq(bulk.qty, 2000 * 2, "advice: how many is what the AH sells over the window, with no fixed cap")
  near(bulk.demand, 2000, "advice: the AH's units sold a day")
  have = 1000
  eq(MI.Advice(db, NOW, { { slot = 1, itemID = 93001, price = 4, stack = 5 } })[93001].qty, 3000, "advice: behind what you hold and list")
  have = 1e6
  local full = MI.Advice(db, NOW, { { slot = 1, itemID = 93001, price = 4, stack = 5 } })[93001]
  eq(full ~= nil and full.qty, 0, "advice: how many never decides the mark: you hold enough, it is still marked")
  have = 0
  P.MIN_COST, P.TRADE_COST = 0, 0
  db.settings.planMinProfit = nil
  mk[93001] = market({ sell = 5 })
  eq(MI.Advice(db, NOW, shelf)[93001], nil, "advice: an AH net equal to the price (5c less 0c cut and 1c deposit): not marked")
  mk[93001] = market({ sell = 12 })
  mk[93001].ok = false
  eq(MI.Advice(db, NOW, shelf)[93001], nil, "advice: a market DealMath does not trust: not marked")
  mk[93001] = market({ sell = 12 })
  stopped[93001] = true
  eq(MI.Advice(db, NOW, shelf)[93001], nil, "advice: an item on the stop list: not marked")
  stopped[93001] = nil
  eq(next(MI.Advice(db, NOW, {})), nil, "advice: an empty window marks nothing")
  -- ## Vendor to AH (AGB-702): every recorded item, by the coins' rule
  db.merchantItems = {}
  MI.Record(db, "Alliance", 93001, 77001, { name = "Made-up Vendor", zone = "Made-up Town", price = 20, stack = 5, stock = 0 }, "A-R", NOW)
  MI.Record(db, "Alliance", 93002, 77001, { name = "Made-up Vendor", zone = "Made-up Town", price = 20, stack = 1 }, "A-R", NOW)
  MI.Record(db, "Alliance", 93003, 77001, { name = "Made-up Vendor", zone = "Made-up Town", currency = "Made-up Token", amount = 2 }, "A-R", NOW)
  MI.Record(db, "Alliance", 93004, 77003, { name = "Made-up Envoy", zone = "Made-up Keep", price = 1, buyable = false }, "A-R", NOW)
  mk[93004] = market({ sell = 12 })
  local res, judged = MI.Resale(db, NOW, "Alliance", "A-R")
  eq(judged, 2, "resale: the items for gold this character can buy are judged (not the token or the rep-gated one)")
  eq(#res == 1 and res[1].itemID, 93001, "resale: the one whose AH net beats its price")
  local one = MI.Advice(db, NOW, { { itemID = 93001, price = 4, stack = 5, stock = 1 } })[93001]
  eq(res[1].profit == one.profit and res[1].qty == one.qty, true, "resale: the merchant window's rule")
  eq(res[1].qty, 5, "resale: sold out at the last visit counts one purchase: the stock refills")
  eq(res[1].merchant == "Made-up Vendor" and res[1].zone == "Made-up Town" and res[1].npc == 77001 and res[1].seenAt == NOW, true,
    "resale: where to buy it")
  mk[93004] = nil
  P.MarketInputs = realInputs
  db.settings.planMinProfit, db.settings.planHorizon = nil, nil
  local mi = P.MarketInputs(db, NOW, {})
  eq(type(mi.marketOf) == "function" and type(mi.depositOf) == "function" and type(mi.haveOf) == "function" and mi.hours == P.Hours(),
    true, "MarketInputs: the market side of the plan's inputs")
  P.MIN_COST, P.TRADE_COST = limits.min, limits.trade
  fresh()
end

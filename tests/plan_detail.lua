-- Tests for Source/Ledger/PlanDetail.lua (AGB-478): the sections of the Plan detail panel for each kind of action.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local D, U, L = A.PlanDetail, A.Util, A.L
  local function coins(v) return U.CoinsShort(v) end
  local function has(s, part) return s:find(part, 1, true) ~= nil end
  local function price(m, label)
    for _, r in ipairs(m.prices) do if has(r.label, label) then return r end end
  end
  local function labels(m) local t = {} for _, r in ipairs(m.prices) do t[#t + 1] = r.label end return table.concat(t, "|") end
  fresh()

  -- ## A Sniper listing: one unit paid 2s, resold at 12s, a 5% cut, a deposit
  local trust = { score = 72, level = "medium", checks = { { status = "ok", points = 10, text = "21 days of prices" },
    { status = "bad", points = -15, text = "Far more listed than usual" } } }
  local buy = { kind = "buy", source = "sniper", itemID = 2589, qty = 1, units = 1, cost = 2000, sale = 12000, cut = 600,
    profit = 9400, net = 9000, ret = 4.5, chance = 0.99, deposit = 300, confidence = "medium", why = "a long why",
    parts = { { "1 at 2s", 2000 } }, listed = 98, demand = 17, seenAt = NOW - 300, trust = trust }
  local m = D.Build(buy, { now = NOW })
  eq(m.listed, 98, "buy: the units listed")
  eq(labels(m), "Lowest listing|Market value|AH cut|Net of the 5% AH cut|Deposit to post it", "buy: one unit shows the price rows only")
  eq(price(m, "Lowest").copper, 2000, "buy: the lowest listing is what one unit costs")
  eq(price(m, "Lowest").sub, "Sniper scan, 5m ago", "buy: the scan's age")
  eq(price(m, "Market value").copper, 12000, "buy: the market value is the price it posts at")
  eq(price(m, "Net of the").copper, 11400, "buy: the value after the cut")
  eq(price(m, "AH cut").neg and price(m, "AH cut").copper, 600, "buy: the cut is a cost, in copper per unit")
  eq(price(m, "Deposit").neg and price(m, "Deposit").copper, 300, "buy: the deposit is a cost")
  eq(price(m, "Time and effort"), nil, "buy: no trade cost on the action, no row")
  buy.trade = 5000
  local mt = D.Build(buy, { now = NOW })
  eq(price(mt, "Time and effort").neg and price(mt, "Time and effort").copper, 5000, "buy: the cost of the trade is a cost row (AGB-547)")
  buy.trade = nil
  -- the action's own window names the sell chance's time, the setting's when it has none (AGB-548)
  eq(m.horizonLabel, "2 days", "buy: no window on the action: the setting's label")
  buy.hours = 168
  eq(D.Build(buy, { now = NOW }).horizonLabel, "7 days", "buy: a week's window")
  buy.hours = 120
  eq(D.Build(buy, { now = NOW }).horizonLabel, "5 days", "buy: a window between the two")
  buy.hours = nil
  eq(m.over, nil, "buy: within the cap, nothing to explain")
  buy.over, buy.ret, buy.sale, buy.cost = true, 0.35, 15000, 10000
  local over = D.Build(buy, { now = NOW }).over
  eq(over ~= nil and has(over, "35%") and has(over, "1.5x"), true, "buy: over the cap says why: its return and its resale over the price (" .. tostring(over) .. ")")
  buy.over, buy.ret, buy.sale, buy.cost = nil, 4.5, 12000, 2000
  eq(m.what, "Buy 1 at " .. coins(2000) .. ", post at " .. coins(12000), "buy: one action line")
  eq(m.conf.score, 72, "buy: the trust score is shown"); eq(m.conf.label, A.Trust.LEVELS.medium.label, "buy: with its level")
  eq(#m.conf.checks, 2, "buy: every reason is listed"); eq(m.conf.rated, false, "buy: a plan level equal to the trust's needs no note")
  eq(m.speed.demand, 17, "buy: the sales speed"); eq(D.SpeedText(m.speed), "17 a day of 98 listed", "buy: the speed with the listing")
  eq(D.SpeedText({ demand = 2.5 }), "2.5 a day", "buy: a slow market keeps its decimal, an unknown listing is dropped")
  eq(m.each, 9000, "buy: the expected profit each"); eq(m.profit, 9400, "buy: the profit if everything sells")
  buy.confidence = "low"
  eq(D.Build(buy, { now = NOW }).conf.rated, true, "buy: a plan level under the trust's says so")
  -- several units show what they cost together, and no deposit shows no row
  buy.qty, buy.units, buy.cost, buy.sale, buy.cut, buy.profit, buy.deposit = 3, 3, 6000, 36000, 1800, 28200, 0
  buy.parts = { { "3 at 2s", 6000 } }
  m = D.Build(buy, { now = NOW })
  eq(labels(m), "Lowest listing|3 at 2s|Market value|AH cut|Net of the 5% AH cut", "buy: several units show the total paid")
  eq(m.what, "Buy 3 at " .. coins(2000) .. ", post at " .. coins(12000), "buy: the line is per unit")
  eq(price(m, "Net of the").copper, 11400, "buy: the value after the cut stays per unit")

  -- ## A listing without a scan time or listed count shows neither
  buy.seenAt, buy.listed, buy.demand, buy.trust = nil, nil, nil, nil
  m = D.Build(buy, { now = NOW })
  eq(price(m, "Lowest").sub, nil, "buy: no scan time, no age")
  eq(m.listed, nil, "buy: no listed count"); eq(m.speed, nil, "buy: no sales speed")
  eq(m.conf.score, nil, "buy: no trust, no score"); eq(#m.conf.checks, 0, "buy: and no reasons")

  -- ## A Recommended deal reads its trust for the selected row
  local pick = { kind = "buy", source = "picks", itemID = 2589, qty = 1, units = 1, cost = 2000, sale = 12000, cut = 600,
    profit = 9400, net = 9000, ret = 4.5, chance = 0.9, deposit = 0, confidence = "low", seen = 7200, parts = {} }
  m = D.Build(pick, { now = NOW })
  eq(price(m, "Lowest").sub, "Auctionator, 2h ago", "pick: the age of Auctionator's price")
  pick.seen = nil
  eq(price(D.Build(pick, { now = NOW }), "Lowest").sub, "Auctionator, " .. L["today"], "pick: today when no age is known")

  -- ## A craft lists its materials, the resale price and the market's checks
  local craft = { kind = "craft", qty = 2, units = 2, cost = 4000, sale = 30000, cut = 1500, profit = 24500, net = 20000, ret = 5,
    chance = 0.8, deposit = 200, confidence = "medium", parts = { { "Materials", 4000 } }, demand = 5, listed = 40 }
  m = D.Build(craft, { now = NOW })
  eq(labels(m), "Materials|Market value|AH cut|Net of the 5% AH cut|Deposit to post it", "craft: the materials, the market value, the cut, the deposit")
  eq(price(m, "Market value").copper, 15000, "craft: the resale price is per unit"); eq(price(m, "Net of the").copper, 14250, "craft: the value after the cut is per unit")
  eq(m.what, "Craft 2, post at " .. coins(15000), "craft: one action line")
  eq(m.conf.score, nil, "craft: it has a level, no score")

  -- ## A cooldown, a disenchant, a vendor deal and a crate fill
  local cd = D.Build({ kind = "cooldown", qty = 1, units = 1, cost = 1000, sale = 8000, cut = 400, profit = 6600, net = 6000, ret = 6,
    chance = 0.9, deposit = 0, confidence = "medium", parts = { { "Materials", 1000 } } }, { now = NOW })
  eq(cd.what, "Craft 1, post at " .. coins(8000), "cooldown: one action line")
  local cd2 = D.Build({ kind = "cooldown", qty = 2, units = 2, cost = 2000, sale = 16000, cut = 800, profit = 13200, net = 12000, ret = 6,
    chance = 0.9, deposit = 0, confidence = "medium", parts = {} }, { now = NOW })
  eq(cd2.what, "Craft 2, post at " .. coins(8000), "cooldown: several units post at the price each")
  eq(cd2.net, 12000, "cooldown: the model carries the expected total")
  local de = D.Build({ kind = "de", qty = 1, units = 1, cost = 2000, sale = 5000, cut = 250, profit = 2750, net = 2500, ret = 1.2,
    chance = 0.9, deposit = 0, confidence = "high", deSource = "measured", parts = { { "Dust", 3000 }, { "Essence", 2000 } } }, { now = NOW })
  eq(labels(de), "Dust|Essence|Materials sell for|AH cut|Net of the 5% AH cut", "de: what it yields, what that sells for, after the cut")
  eq(de.conf.checks[1].status, "ok", "de: measured yields are a good reason")
  local est = D.Build({ kind = "de", qty = 1, units = 1, cost = 2000, profit = 2750, net = 2500, chance = 0.9, deposit = 0,
    confidence = "low", parts = {} }, { now = NOW })
  eq(est.conf.checks[1].status, "warn", "de: estimated yields are a warning")
  local vd = D.Build({ kind = "vendor", qty = 5, units = 5, cost = 500, profit = 250, net = 250, ret = 0.5, chance = 1, deposit = 0,
    confidence = "high", parts = { { "5 at 1c", 500 } } }, { now = NOW })
  eq(labels(vd), "5 at 1c|A vendor pays", "vendor: what it costs and what a vendor pays")
  eq(price(vd, "vendor").copper, 750, "vendor: the vendor pays what it costs plus the profit"); eq(vd.conf.checks[1].status, "ok", "vendor: it always pays")
  eq(vd.what, "Buy at " .. coins(500) .. ", sell to a vendor at " .. coins(750), "vendor: one action line")
  local cr = D.Build({ kind = "crates", qty = 2, units = 2, cost = 3000, profit = 5000, net = 5000, ret = 1.6, chance = 1, deposit = 0,
    confidence = "low", parts = { { "Crate", 3000 } } }, { now = NOW })
  eq(price(cr, "Favor").copper, 8000, "crates: the Favor is worth what it costs plus the profit"); eq(cr.conf.checks[1].status, "warn", "crates: an estimated Favor warns")
  -- AGB-689: bought from a merchant, posted on the AH
  local mr = D.Build({ kind = "merchant", qty = 10, units = 10, cost = 40, sale = 120, cut = 5, profit = 75, net = 70, ret = 1.75,
    chance = 1, deposit = 10, trade = 5, confidence = "medium", merchant = "Made-up Vendor", zone = "Made-up Town",
    parts = { { "10 at 4c", 40 } } }, { now = NOW })
  eq(labels(mr), "Merchant price|10 at 4c|Market value|AH cut|Net of the 4% AH cut|Deposit to post it|Time and effort",
    "merchant: the merchant's price, the market's and the costs")
  eq(price(mr, "Merchant price").copper == 4 and price(mr, "Merchant price").sub, "Made-up Vendor (Made-up Town)", "merchant: one unit's price, at whom")
  eq(mr.conf.checks[1].status, "ok", "merchant: its price is set")
  eq(mr.what, "Buy 10 from Made-up Vendor at " .. coins(4) .. ", post at " .. coins(12), "merchant: one action line naming the merchant")

  -- ## A flip names both AHs, with the age of its price
  local flip = D.Build({ kind = "flips", qty = 3, units = 3, cost = 3000, sale = 18000, cut = 900, profit = 14100, net = 13000, ret = 4,
    chance = 0.9, deposit = 0, confidence = "medium", buyAH = "faction", sellAH = "blackwater", age = 3600, parts = { { "3 at 1s", 3000 } },
    trust = trust }, { now = NOW })
  eq(price(flip, "Buy at").sub, "Earlier scan, 1h ago", "flip: the age of the price"); eq(has(price(flip, "Sell at").label, "Blackwater"), true, "flip: the AH it sells at")
  eq(flip.what, "Buy 3 at " .. coins(1000) .. ", post at " .. coins(6000), "flip: one action line")
end

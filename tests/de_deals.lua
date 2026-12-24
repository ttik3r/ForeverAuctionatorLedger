-- Tests for AHL-64: AH disenchant deals (Ledger/DEDeals.lua). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local DD, D, U = A.DEDeals, A.Destroy, A.Util
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local STRANGE, LASTRAL, SGLIM, LBRIL, NEXUS = 10940, 10998, 10978, 14344, 20725

  -- ## Static table: bands, the weapon swap, rare and epic
  local armor = DD.TableYield(2, 23, 4)
  eq(#armor, 3, "green 21-25: dust, essence, shard")
  eq(armor[1][1], STRANGE, "armor dust"); near(armor[1][2], 0.75, "armor: dust 75%"); near(armor[1][3], 5, "4-6 dust = 5")
  eq(armor[2][1], LASTRAL, "armor essence"); near(armor[2][2], 0.15, "armor: essence 15%")
  eq(armor[3][1], SGLIM, "armor shard"); near(armor[3][2], 0.10, "shard 10%")
  local weapon = DD.TableYield(2, 23, 2)
  near(weapon[1][2], 0.15, "weapon: dust 15%"); near(weapon[2][2], 0.75, "weapon: essence 75%")
  -- green weapons over item level 50 have chances of their own (dust 22%, essence 75%, shard 3%), not the armor's swapped
  local hiWeapon, hiArmor = DD.TableYield(2, 58, 2), DD.TableYield(2, 58, 4)
  near(hiWeapon[1][2], 0.22, "weapon 56-60: dust 22%"); near(hiWeapon[2][2], 0.75, "weapon 56-60: essence 75%")
  near(hiWeapon[3][2], 0.03, "weapon 56-60: shard 3%")
  near(hiArmor[1][2], 0.75, "armor 56-60: dust 75%"); near(hiArmor[2][2], 0.20, "armor 56-60: essence 20%"); near(hiArmor[3][2], 0.05, "armor 56-60: shard 5%")
  eq(#DD.TableYield(2, 10, 4), 2, "lowest green band has no shard")
  local blue = DD.TableYield(3, 61, 4)
  eq(blue[1][1], LBRIL, "blue 56-65: large brilliant"); eq(blue[2][1], NEXUS, "blue 56-65: rare nexus")
  local epic = DD.TableYield(4, 63, 2)
  eq(epic[1][1], NEXUS, "epic 61+: nexus"); near(epic[1][3], 1.5, "epic 61+: 1-2 nexus")
  local epic45 = DD.TableYield(4, 45, 4)
  eq(epic45[1][4] .. "-" .. epic45[1][5], "2-4", "epic 40-45: 2-4 shards"); near(epic45[1][3], 3, "epic 40-45: 3 on average")
  eq(DD.TableYield(2, 3, 4), nil, "below the lowest band"); eq(DD.TableYield(3, 9, 4), nil, "blue below 10")
  eq(DD.TableYield(3, 10, 4)[1][1], SGLIM, "blue from item level 10: a small glimmering shard")
  eq(DD.TableYield(1, 30, 4), nil, "white has no yield"); eq(DD.TableYield(2, nil, 4), nil, "no item level")
  -- the Enchanting skill to disenchant (Warcraft Wiki, "Disenchanting"): rare gear up to 20 needs 25, over 60 is 225
  eq(DD.SkillNeeded(20, 2), 1, "uncommon up to 20: 1"); eq(DD.SkillNeeded(20, 3), 25, "rare up to 20: 25")
  eq(DD.SkillNeeded(60, 4), 200, "56-60: 200"); eq(DD.SkillNeeded(61, 4), 225, "61 and over: 225"); eq(DD.SkillNeeded(92, 4), 225, "epic 92: 225")

  -- ## Disenchantable
  local function info(q, ilvl, class, extra)
    local t = { name = "Gear " .. q .. ":" .. ilvl, quality = q, ilvl = ilvl, classID = class }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
  end
  eq(DD.Disenchantable(info(2, 20, 4)), true, "green armor")
  eq(DD.Disenchantable(info(4, 60, 2)), true, "epic weapon")
  eq(DD.Disenchantable(info(2, 20, 7)), false, "trade goods")
  eq(DD.Disenchantable(info(2, 20, 0)), false, "consumable")
  eq(DD.Disenchantable(info(1, 20, 4)), false, "white armor")
  eq(DD.Disenchantable(info(5, 60, 2)), false, "legendary")
  eq(DD.Disenchantable(info(2, 20, 4, { equipLoc = "INVTYPE_BODY" })), false, "shirt")
  eq(DD.Disenchantable(info(2, 20, 4, { equipLoc = "INVTYPE_TABARD" })), false, "tabard")
  eq(DD.Disenchantable(info(2, 20, 2, { subclassID = 20 })), false, "fishing pole")
  eq(DD.Disenchantable(nil), false, "unknown item")

  -- ## Compute with stubbed item facts and per-AH prices
  fresh()
  local db = A.DB.Get()
  local items = {
    [100] = info(2, 23, 4),   -- green armor 21-25
    [101] = info(2, 23, 2),   -- green weapon 21-25
    [102] = info(3, 61, 4),   -- blue 56-65
    [103] = info(2, 23, 7),   -- trade goods: never a candidate
    [104] = info(1, 23, 4),   -- white: never a candidate
    [105] = info(2, 23, 4, { equipLoc = "INVTYPE_TABARD" }),
  }
  local prices = { faction = {}, blackwater = {} }
  local ages = { faction = {}, blackwater = {} }
  local function set(ah, id, p, age) prices[ah][tostring(id)] = p; ages[ah][tostring(id)] = age end
  set("faction", STRANGE, 100, 0); set("faction", LASTRAL, 1000, 0); set("faction", SGLIM, 400, 0); set("faction", LBRIL, 5000, 0)
  set("blackwater", STRANGE, 150, 0); set("blackwater", LASTRAL, 1500, 0); set("blackwater", SGLIM, 600, 0)
  for _, id in ipairs({ 100, 101, 102, 103, 104, 105 }) do set("faction", id, 500, 0) end
  set("faction", 102, 6000, 0)
  set("blackwater", 100, 700, 0)
  local function priceOf(key, ah) return prices[ah][key], ages[ah][key] end
  -- DealMath's market of a material (DD.ItemMarket), stubbed: a priced one sells within the day at its price, unless
  -- its price data is not trusted (distrust); a listing is as old as its price (ageOf)
  local distrust = {}
  local function marketOf(id, ah)
    if distrust[id] then return { ok = false, reason = "thin" } end
    local p = prices[ah][tostring(id)]
    return p and { ok = true, sell = p, demand = math.huge, listed = 0, deposit = 0 } or nil
  end
  local function ageOf(_, _, a) return a end
  local keys = { "100", "101", "102", "103", "104", "105", "n:Something", "p:55" }
  local function run(ah, extra)
    local o = { db = db, now = NOW, ah = ah, keys = keys, infoOf = function(id) return items[id] end, priceOf = priceOf,
      marketOf = marketOf, ageOf = ageOf }
    for k, v in pairs(extra or {}) do o[k] = v end
    local rows, st = DD.Compute(o)
    local by = {}
    for _, r in ipairs(rows) do by[r.itemID] = r end
    return rows, by, st
  end
  local rows, by, st0 = run("faction")
  eq(#rows, 2, "two disenchantable rows make money")
  eq(by[103], nil, "trade goods excluded"); eq(by[104], nil, "white excluded"); eq(by[105], nil, "tabard excluded")
  -- armor at the faction AH: (0.75 x 5 x 100 + 0.15 x 1.5 x 1000 + 0.10 x 1 x 400) x 0.95
  local armorDE = math.floor((375 + 225 + 40) * (1 - U.Cut("faction")))
  eq(by[100].de, armorDE, "armor DE value after the faction cut")
  eq(by[100].profit, armorDE - 500, "profit = DE value - AH price")
  near(by[100].margin, (armorDE - 500) / 500, "margin")
  eq(by[100].source, "estimate", "no disenchants: estimate"); eq(DD.SourceText(by[100]), "estimate", "estimate label")
  -- weapon: dust 15%, essence 75%
  eq(by[101].de, math.floor((0.15 * 5 * 100 + 0.75 * 1.5 * 1000 + 0.10 * 400) * 0.95), "weapon DE value uses the swapped chances")
  -- blue: its DE value (the shard alone, the nexus has no price) is under its AH price: a loss is no row (AGB-344)
  eq(by[102], nil, "a loss is no row"); eq(st0.stale + st0.thin, 0, "nor a would-be deal")
  local blueDE, blueMats, blueUntrusted = DD.Worth({ mats = DD.TableYield(3, 61, 4) }, "faction", marketOf)
  eq(blueDE, math.floor(0.995 * 5000 * 0.95), "a material without a price counts as nothing"); eq(blueUntrusted, 1, "one material untrusted")
  eq(blueMats[2].reason, "noPrice", "its reason")
  -- faction and Blackwater material values side by side
  -- the cut is taken per unit in whole copper (150 x 15% = 22.5: 22)
  local function net(p, ah) return p - math.floor(p * U.Cut(ah)) end
  local bwDE = math.floor(0.75 * 5 * net(150, "blackwater") + 0.15 * 1.5 * net(1500, "blackwater") + 0.10 * net(600, "blackwater"))
  eq(by[100].deFaction, armorDE, "faction material value"); eq(by[100].deBW, bwDE, "Blackwater material value")
  eq(DD.Worth({ mats = DD.TableYield(3, 61, 4) }, "blackwater", marketOf), nil, "no Blackwater material prices, no Blackwater value")
  -- the minimum deal profit (settings.dealMinProfit) drops rows under it
  db.settings.dealMinProfit = 200
  local floorRows, floorBy, floorSt = run("faction")
  eq(#floorRows, 1, "min deal profit 200: only the weapon (678) stays")
  eq(floorBy[101] ~= nil and floorBy[100] == nil, true, "min deal profit drops the 108 profit")
  eq(floorSt.rows, 1, "min deal profit: st.rows counts the rows kept")
  db.settings.dealMinProfit = 108
  eq(select(2, run("faction"))[100] ~= nil, true, "min deal profit keeps a row at the bound")
  db.settings.dealMinProfit = nil
  -- ranking: profit first
  eq(rows[1].itemID, 101, "weapon ranks first (best profit)")
  for i = 2, #rows do eq(rows[i - 1].profit >= rows[i].profit, true, "ranked by profit " .. i) end
  eq(rows[#rows].profit > 0, true, "every row makes money")
  -- Slow materials (1.5 units a day): the armor is no deal within a day, but its materials sell within Plan's week.
  -- The page never shows it; Plan gets it as a plan row (DD.RowOf) and weighs it at its own horizon (AGB-344 review).
  do
    local fast = marketOf
    marketOf = function(id, ah)
      local m = fast(id, ah)
      if m and m.ok then m.demand = 1.5 end
      return m
    end
    local pRows, pBy, pSt = run("faction")
    eq(pBy[100], nil, "slow materials: the armor is no deal within a day")
    eq(#pRows == pSt.rows and pSt.plan, 1, "nor a page row: counted as a plan row")
    local _, planBy = run("faction", { plan = true })
    local r = planBy[100]
    eq(r ~= nil and r.plan and r.profit < 1, true, "Compute with plan keeps it: every unit sold, it pays")
    eq(planBy[101] ~= nil and planBy[101].plan, nil, "the weapon still a deal among them")
    eq(DD.Evaluate("100", { db = db, now = NOW, ah = "faction", infoOf = function(id) return items[id] end, priceOf = priceOf,
      marketOf = marketOf, ageOf = ageOf }), nil, "a plan row is no deal of its own")
    local function planAt(hours)
      local planRows = run("faction", { plan = true })
      for _, a in ipairs(A.Plan.FromDE(planRows, { skill = 300, hours = hours, marketOf = function(id) return marketOf(id, "faction") end })) do
        if a.itemID == 100 then return a end
      end
    end
    local week, day = planAt(168), planAt(24)
    eq(week ~= nil and week.net + week.trade > 0, true, "Plan over a week: the disenchant pays before the trade (expected net " .. tostring(week and week.net) .. ")")
    eq(day ~= nil and day.net < 0, true, "Plan over a day: it does not (expected net " .. tostring(day and day.net) .. ")")
    marketOf = fast
  end

  -- the cut per AH: the same prices at Blackwater keep 85%
  local rowsBW, byBW = run("blackwater")
  eq(#rowsBW, 1, "only the item with a Blackwater price is a Blackwater row")
  eq(byBW[100].de, bwDE, "Blackwater DE value after the 15% cut"); eq(byBW[100].price, 700, "Blackwater item price")
  eq(byBW[100].profit, bwDE - 700, "Blackwater profit")
  eq(byBW[100].ah, "blackwater", "row AH")
  prices.blackwater = {}
  for k, v in pairs(prices.faction) do prices.blackwater[k] = v end
  local _, same = run("blackwater")
  eq(same[100].de, math.floor((375 + 225 + 40) * 0.85), "same material prices: only the cut differs")
  eq(same[100].de < by[100].de, true, "the Blackwater cut costs more")
  prices.blackwater = {}; set("blackwater", STRANGE, 150, 0); set("blackwater", LASTRAL, 1500, 0); set("blackwater", SGLIM, 600, 0); set("blackwater", 100, 700, 0)

  -- ## DD.Worth: a unit sells within DD.SELL_DAYS with DealMath.Sold's chance (never above your own), else it loses
  -- its deposit (AGB-344: Auctionator's current price for every unit made losses look like deals)
  do
    local y, keep = { mats = { { STRANGE, 1, 2 } } }, 1 - U.Cut("faction")
    local m = { ok = true, sell = 1000, demand = 1, listed = 20, deposit = 50 }
    local p = A.DealMath.Sold(1, DD.SELL_DAYS, 2, 20) / 2
    local v, wm = DD.Worth(y, "faction", function() return m end)
    near(wm[1].sells, p, "worth: the market's chance to sell within the day")
    eq(v, math.floor(2 * p * 1000 * keep - 2 * (1 - p) * 50), "worth: sold x price after the cut - unsold x deposit")
    m.own, m.demand = { chance = 0.5, sold = 3, closed = 5 }, math.huge -- every unit would sell; 5 postings of yours say half
    eq(DD.Worth(y, "faction", function() return m end), math.floor(2 * (0.75 * 1000 * keep - 0.25 * 50)),
      "worth: your own sell chance blended in, 5 closed postings weigh half (sells 0.75)")
    m.own.closed = 0
    eq(DD.Worth(y, "faction", function() return m end), math.floor(2 * 1000 * keep), "worth: no closed posting of yours, the market's")
    -- the AH takes its cut of each unit in whole copper, rounded down
    local m1 = { ok = true, sell = 101, demand = math.huge, listed = 0, deposit = 0 }
    eq(DD.Worth({ mats = { { STRANGE, 1, 1 } } }, "faction", function() return m1 end), 101 - math.floor(101 * U.Cut("faction")),
      "worth: the cut rounds down per unit, as the AH takes it")
  end

  -- ## Essences: 3 lesser = 1 greater, so a unit counts as the better of its two sizes (AGB-560)
  do
    local LM, GM, LA, GA = 10938, 10939, 10998, 11082
    eq(DD.EssenceConvert(LM, 6), 2, "6 lesser are 2 greater"); eq(DD.EssenceConvert(GM, 2), 6, "2 greater are 6 lesser")
    eq(DD.EssenceConvert(LM, 1500), 500, "a greater at 1500 is 500 a lesser"); eq(DD.EssenceConvert(STRANGE, 1), nil, "dust does not convert")
    eq(DD.EssenceTwin(GM), LM, "a greater splits into lesser of the same kind")
    eq(DD.EssenceTwin(STRANGE), nil, "dust is no essence")
    for _, pair in ipairs({ { 10938, 10939 }, { 10998, 11082 }, { 11134, 11135 }, { 11174, 11175 }, { 16202, 16203 } }) do
      eq(DD.EssenceTwin(pair[1]), pair[2], "lesser " .. pair[1] .. " pairs with greater " .. pair[2])
      eq(DD.EssenceTwin(pair[2]), pair[1], "greater " .. pair[2] .. " pairs with lesser " .. pair[1])
    end
    local keep = 1 - U.Cut("faction")
    local function pr(tbl) return function(key) return tbl[tonumber(key)], 0 end end
    -- DD.Value (the tooltip's and the bags' value): the greater is cheaper per unit, the lesser is
    local cheapGreater = DD.Value({ mats = { { LM, 1, 1 } } }, "faction", pr({ [LM] = 900, [GM] = 1500 }))
    eq(cheapGreater, math.floor(900 * keep), "lesser dearer than a third of the greater: its own price")
    local v, mats = DD.Value({ mats = { { LM, 1, 2 } } }, "faction", pr({ [LM] = 100, [GM] = 1500 }))
    eq(v, math.floor(2 * 500 * keep), "a lesser is worth a third of the greater when that is more (2 x 500)")
    eq(mats[1].via, GM, "the row names the size it sold as"); near(mats[1].price, 500, "at the price per lesser")
    eq(mats[1].id, LM, "and keeps the essence that dropped")
    v, mats = DD.Value({ mats = { { GM, 1, 1 } } }, "faction", pr({ [LM] = 600, [GM] = 1500 }))
    eq(v, math.floor(1800 * keep), "a greater is worth three lesser when that is more"); eq(mats[1].via, LM, "as lesser")
    v, mats = DD.Value({ mats = { { GM, 1, 1 } } }, "faction", pr({ [LM] = 400, [GM] = 1500 }))
    eq(v, math.floor(1500 * keep), "a greater dearer than three lesser: its own price"); eq(mats[1].via, nil, "no conversion")
    v = DD.Value({ mats = { { GM, 1, 1 } } }, "faction", pr({ [LM] = 600 }))
    eq(v, math.floor(1800 * keep), "a greater with no price of its own is three lesser")
    v = DD.Value({ mats = { { LM, 1, 1 } } }, "faction", pr({ [GM] = 900 }))
    eq(v, math.floor(300 * keep), "a lesser with no price of its own is a third of a greater")
    eq(DD.Value({ mats = { { LM, 1, 1 } } }, "faction", pr({})), nil, "neither size priced: no value")
    v = DD.Value({ mats = { { LA, 1, 1 }, { GA, 1, 1 } } }, "faction", pr({ [LA] = 30, [GA] = 300 }))
    eq(v, math.floor((100 + 300) * keep), "each essence of a yield is valued on its own (astral lesser 100, greater 300)")
    -- the better AH decides per essence: the other size may net more at the other AH
    local best = { faction = { [LM] = 100, [GM] = 600 }, blackwater = { [LM] = 100, [GM] = 1500 } }
    v, mats = DD.Value({ mats = { { LM, 1, 1 } } }, "best", function(key, ah) return best[ah][tonumber(key)], 0 end)
    eq(mats[1].via, GM, "best AH: the lesser sold as a greater's third"); eq(mats[1].ah, "blackwater", "at the AH that nets more")
    eq(v, math.floor(500 * (1 - U.Cut("blackwater"))), "best AH: value after that AH's cut")

    -- DD.Worth (the deals): a market per size, units sold as the other size count in its units
    local function mk(sell, deposit) return { ok = true, sell = sell, demand = math.huge, listed = 0, deposit = deposit or 0 } end
    local function marketsOf(t) return function(id) return t[id] end end
    local w, wm = DD.Worth({ mats = { { LM, 1, 3 } } }, "faction", marketsOf({ [LM] = mk(100), [GM] = mk(1500) }))
    eq(w, 1500 - math.floor(1500 * U.Cut("faction")), "worth: 3 lesser sell as 1 greater at its price after the cut")
    eq(wm[1].via, GM, "worth: via the greater"); near(wm[1].price, 500, "worth: price per lesser"); eq(wm[1].id, LM, "worth: the essence itself")
    w, wm = DD.Worth({ mats = { { LM, 1, 3 } } }, "faction", marketsOf({ [LM] = mk(900), [GM] = mk(1500) }))
    eq(w, math.floor(3 * (900 - math.floor(900 * U.Cut("faction")))), "worth: the lesser's own price when it brings more"); eq(wm[1].via, nil, "worth: no conversion")
    w, wm = DD.Worth({ mats = { { GM, 1, 2 } } }, "faction", marketsOf({ [LM] = mk(600), [GM] = mk(1500) }))
    eq(w, 2 * 3 * (600 - math.floor(600 * U.Cut("faction"))), "worth: a greater sells as three lesser when they bring more"); eq(wm[1].via, LM, "worth: via the lesser")
    near(wm[1].price, 1800, "worth: price per greater")
    w, wm = DD.Worth({ mats = { { GM, 1, 1 } } }, "faction", marketsOf({ [LM] = mk(600) }))
    eq(w, 3 * (600 - math.floor(600 * U.Cut("faction"))), "worth: a greater with no market is three lesser")
    local third = math.floor((1500 - math.floor(1500 * U.Cut("faction"))) / 3)
    w, wm = DD.Worth({ mats = { { LM, 1, 1 } } }, "faction", marketsOf({ [LM] = { ok = false, reason = "thin" }, [GM] = mk(1500) }))
    eq(w, third, "worth: an untrusted lesser sells as the greater's third"); eq(wm[1].reason, nil, "worth: and is not untrusted")
    -- the deposit and the sell chance follow the units sold: 3 lesser are 1 greater
    w = DD.Worth({ mats = { { LM, 1, 3 } } }, "faction", marketsOf({ [LM] = { ok = true, sell = 100, demand = 1, listed = 20, deposit = 10 },
      [GM] = mk(1500, 50) }))
    eq(w, 3 * third, "worth: the greater's own market and deposit when 3 lesser sell as 1 greater")
    -- no essence: the row stays as it was
    eq(select(3, DD.Worth({ mats = { { STRANGE, 1, 1 } } }, "faction", marketsOf({}))), 1, "worth: an unpriced dust is still untrusted")
  end

  -- profit ties fall back to the margin
  local tie = DD.Rank({ { itemName = "b", profit = 100, margin = 0.1 }, { itemName = "a", profit = 100, margin = 0.5 }, { itemName = "c", profit = 200, margin = 0.01 } })
  eq(tie[1].itemName, "c", "rank: profit"); eq(tie[2].itemName, "a", "rank: tie by margin")

  -- ## Only the best `limit` rows are kept, in DD.Rank's order; every row is still counted
  do
    local many, manyItems = {}, {}
    for i = 1, 60 do
      local id = 400 + i
      manyItems[id] = info(2, 23, 4, { name = "Gear " .. i })
      set("faction", id, 100 + (i * 37) % 61 * 10, 0) -- 60 different prices, in no order
      many[i] = tostring(id)
    end
    local ctx = { db = db, now = NOW, ah = "faction", infoOf = function(id) return manyItems[id] end, priceOf = priceOf,
      marketOf = marketOf, ageOf = ageOf }
    local all = {}
    for _, k in ipairs(many) do
      local r = DD.Evaluate(k, ctx)
      if r then all[#all + 1] = r end
    end
    DD.Rank(all)
    eq(#all > 10, true, "limit 10: more deals than the limit (" .. #all .. ")")
    local want = {}
    for i = 1, 10 do want[i] = all[i].key end
    local top, topSt = DD.Compute({ db = db, now = NOW, ah = "faction", keys = many, infoOf = function(id) return manyItems[id] end,
      priceOf = priceOf, marketOf = marketOf, ageOf = ageOf, limit = 10 })
    local got = {}
    for i, r in ipairs(top) do got[i] = r.key end
    eq(table.concat(got, ","), table.concat(want, ","), "limit 10: the first 10 rows of the full ranking, in order")
    eq(topSt.rows, #all, "limit 10: st.rows counts every deal, the ones past the limit too")
    eq(top[10].mats ~= nil and top[10].deFaction ~= nil, true, "a kept row is a whole row")
  end

  -- ## A material DealMath does not trust counts as nothing: a deal only at its price today is counted (thin), never a row
  distrust[LASTRAL] = true
  local thinRows, thinBy, thinSt = run("faction")
  eq(#thinRows == 0 and thinSt.thin, 2, "a deal only on an untrusted material is no row, counted as thin")
  distrust[LASTRAL], distrust[SGLIM] = nil, true
  _, thinBy, thinSt = run("faction")
  eq(thinBy[101] and thinBy[101].untrusted, 1, "a deal that pays without the untrusted shard is a row, the shard marked")
  eq(thinBy[101].de, math.floor((0.15 * 5 * 100 + 0.75 * 1.5 * 1000) * 0.95), "the untrusted shard counts as nothing")
  eq(thinSt.thin, 0, "and is no would-be deal")
  -- a would-be deal on an untrusted material whose listing is old is stale, not thin
  distrust[LASTRAL], ages.faction["100"] = true, DD.LISTING_DAYS + 1
  _, thinBy, thinSt = run("faction")
  eq(thinSt.thin == 1 and thinSt.stale == 1, true, "an untrusted material on an old listing counts as stale")
  distrust[LASTRAL], ages.faction["100"] = nil, 0
  distrust[SGLIM] = nil

  -- ## Measured yields replace the table from Destroy.MIN_CASTS disenchants of the band
  for i = 1, D.MIN_CASTS - 1 do D.Record(db, NOW, "de", 900 + i, 1, { { STRANGE, 4 } }, 2, 22) end
  _, by = run("faction")
  eq(by[100].source, "estimate", "below the threshold: still the table"); eq(by[100].n, D.MIN_CASTS - 1, "casts so far counted")
  D.Record(db, NOW, "de", 999, 1, { { STRANGE, 2 }, { LASTRAL, 2 } }, 2, 24)
  _, by = run("faction")
  eq(by[100].source, "measured", "enough disenchants: measured"); eq(by[100].n, D.MIN_CASTS, "measured n")
  eq(DD.SourceText(by[100]), "measured " .. D.MIN_CASTS, "measured label")
  -- 5 casts: strange dust every time (18 units), lesser astral once (2 units)
  local mats = {}
  for _, m in ipairs(by[100].mats) do mats[m.id] = m end
  near(mats[STRANGE].chance, 1, "measured dust chance"); near(mats[STRANGE].qty, 18 / 5, "measured dust qty")
  near(mats[LASTRAL].chance, 0.2, "measured essence chance"); near(mats[LASTRAL].qty, 2, "measured essence qty")
  eq(by[100].de, math.floor((18 / 5 * 100 + 0.2 * 2 * 1000) * 0.95), "measured DE value")
  eq(by[101].source, "measured", "the band holds armor and weapons alike")
  eq(DD.Yield(db, 3, 61, 4).source, "estimate", "other quality keeps the table")

  -- ## The casts are read once per Compute, not once per row; MeasuredAll answers as Measured does per key
  do
    local all = D.MeasuredAll(db)
    for _, key in ipairs({ D.KeyOf("de", nil, 2, 22), D.KeyOf("de", nil, 2, 24) }) do
      local one = D.Measured(db, key)
      eq(all[key].n, one.n, key .. ": same casts"); near(all[key].per[STRANGE], one.per[STRANGE], key .. ": same dust per unit")
      eq(all[key].casts[LASTRAL], one.casts[LASTRAL], key .. ": same casts with essence")
    end
    eq(all[D.KeyOf("de", nil, 4, 60)], nil, "a key without casts has no entry")
    local real, reads, proxies = db.destroys, 0, {}
    for i, r in ipairs(real) do proxies[i] = setmetatable({}, { __index = function(_, k) reads = reads + 1; return r[k] end }) end
    db.destroys = proxies
    local many, manyItems = {}, {}
    for i = 1, 40 do manyItems[300 + i] = info(2, 4 + i, 4); set("faction", 300 + i, 500, 0); many[i] = tostring(300 + i) end
    DD.Compute({ db = db, now = NOW, ah = "faction", keys = many, infoOf = function(id) return manyItems[id] end, priceOf = priceOf,
      marketOf = marketOf, ageOf = ageOf })
    -- 40 item levels, 40 distinct yields: one pass reads each cast's few fields once; a pass per yield would be 40 times that
    eq(reads <= 8 * #proxies, true, "Compute reads the casts once for 40 yields: " .. reads .. " reads for " .. #proxies .. " casts")
    db.destroys = real
  end

  -- ## A listing older than DD.LISTING_DAYS is gone (an auction runs 24 h at most): a would-be deal, counted, never a
  -- row (AGB-344: most disenchant rows were listings last seen days ago)
  ages.faction["100"] = DD.LISTING_DAYS
  _, by = run("faction")
  eq(by[100] and by[100].age, DD.LISTING_DAYS, "a listing seen within a day is a row")
  ages.faction["100"] = DD.LISTING_DAYS + 1
  local _, staleBy, staleSt = run("faction")
  eq(staleBy[100] == nil and staleSt.stale, 1, "an older listing is no row, counted as stale")
  ages.faction["100"] = nil
  _, staleBy, staleSt = run("faction")
  eq(staleBy[100] == nil and staleSt.stale, 1, "a listing of unknown age is no row either")
  ages.faction["100"] = 0
  -- a gear variant Auctionator prices reads its own key's newest day (DealMath.KeyAge), not the item id's
  do
    local DM, savedKA = A.DealMath, A.DealMath.KeyAge
    DM.KeyAge = function(key) return key == "g:100:23" and 4 or 0 end
    local atAuctionator, atCandles = { ah = "faction", now = NOW, neutral = false }, { ah = "blackwater", now = NOW, neutral = false }
    eq(DD.ListingAge({ kind = "gear", key = "g:100:23" }, atAuctionator, 0), 4, "listing age: a gear key Auctionator prices, its own key's")
    eq(DD.ListingAge({ kind = "item", key = "100" }, atAuctionator, 0), 0, "listing age: a plain key, its price's")
    eq(DD.ListingAge({ kind = "gear", key = "g:100:23" }, atCandles, 2), 2, "listing age: a gear key from our candles, the candle's")
    DM.KeyAge = savedKA
  end

  -- ## Candidate keys: Auctionator keys plus our records, deduplicated; gear keys carry their level
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 100, itemID = 101, itemName = "Gear 2:23", qty = 1, gross = 600, cut = 30, char = "Hero-Realm" }
  A.Data.Changed()
  local ck = DD.CandidateKeys(db, NOW, { "100", "100" })
  local have = {}
  for _, k in ipairs(ck) do have[k] = (have[k] or 0) + 1 end
  eq(have["100"], 1, "keys deduplicated"); eq(have["101"], 1, "own record item added")
  items[106] = info(3, 20, 4) -- base level 20, the "g:" key says 61
  set("faction", "g:106:61", 4000, 0); set("faction", 106, 300, 0)
  rows = DD.Compute({ db = db, now = NOW, ah = "faction", keys = { "g:106:61", "106" }, infoOf = function(id) return items[id] end, priceOf = priceOf,
    marketOf = marketOf, ageOf = ageOf })
  local lv = {}
  for _, r in ipairs(rows) do if r.itemID == 106 then lv[#lv + 1] = r.ilvl end end
  table.sort(lv)
  eq(table.concat(lv, ","), "20,61", "gear key level used, plain key at the base level")

  -- ## PriceAt: Blackwater from our Blackwater candles while the faction AH is open (or closed)
  local day = A.Market.DayOf(NOW)
  db.candlesBW["777"] = { [day - 2] = { c = 321, n = 1 }, [day - 5] = { c = 999, n = 1 } }
  db.candles["777"] = { [day - 1] = { c = 123, n = 1 } }
  local H = A.History
  local savedCur, savedKey, savedAge = H.Current, H.PriceByKey, H.AuctionAge
  H.Current = function(id) return id == 777 and 200 or nil end
  H.PriceByKey = function() return nil end
  H.AuctionAge = function() return 1 end
  local p, age = DD.PriceAt("777", "blackwater", db, NOW)
  eq(p, 321, "Blackwater price from the newest Blackwater candle"); eq(age, 2, "Blackwater candle age")
  p, age = DD.PriceAt("777", "faction", db, NOW)
  eq(p, 200, "faction price is Auctionator's current one"); eq(age, 1, "Auctionator price age")
  eq(DD.PriceAt("888", "blackwater", db, NOW), nil, "no Blackwater candle, no price")

  -- ## Click: AH closed -> shopping list (other entries kept, same item altered); AH open -> Sniper search
  H.Current, H.PriceByKey, H.AuctionAge = savedCur, savedKey, savedAge
  local lists = {}
  local savedAuc = Auctionator
  Auctionator = { API = { v1 = {} } }
  Auctionator.API.v1.ConvertToSearchString = function(_, s) return string.format('"%s";;;;;;;;;%d', s.searchString, s.maxPrice or 0) end
  Auctionator.API.v1.CreateShoppingList = function(_, name, strings) lists[name] = strings end
  Auctionator.API.v1.GetShoppingListItems = function(_, name) assert(lists[name], "no list"); local o = {}; for i, v in ipairs(lists[name]) do o[i] = v end; return o end
  Auctionator.API.v1.AlterShoppingListItem = function(_, name, old, new)
    for i, v in ipairs(lists[name]) do if v == old then lists[name][i] = new; return end end
    error("no entry")
  end
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  lists[DD.LIST_NAME] = nil
  local kind, n = DD.Act({ itemID = 100, name = "Gear A", itemName = "Gear A", de = 640 })
  eq(kind, "list", "AH closed: shopping list"); eq(n, 1, "list created with the item")
  DD.Act({ itemID = 101, name = "Gear B", itemName = "Gear B", de = 900 })
  eq(#lists[DD.LIST_NAME], 2, "second item added, first kept")
  DD.Act({ itemID = 100, name = "Gear A", itemName = "Gear A", de = 700 })
  eq(#lists[DD.LIST_NAME], 2, "same item updated in place")
  eq(lists[DD.LIST_NAME][1], '"Gear A";;;;;;;;;700', "new max price on the entry")
  -- a row whose name is not loaded never builds an entry from its placeholder name
  local unnamed = DD.Evaluate("100", { db = db, now = NOW, ah = "faction", priceOf = priceOf, marketOf = marketOf, ageOf = ageOf,
    infoOf = function() local i = info(2, 23, 4); i.name = nil; return i end })
  eq(unnamed.itemName, "Item 100", "placeholder name for display"); eq(unnamed.name, nil, "no real name")
  eq(DD.Spec(unnamed), nil, "no shopping list entry without a real name")
  local why
  kind, why = DD.Act(unnamed)
  eq(kind, nil, "unnamed row not listed"); eq(why, "name not loaded yet", "unnamed row reason")
  eq(#lists[DD.LIST_NAME] == 2 and not lists[DD.LIST_NAME][3], true, "no placeholder entry on the list")
  -- a list that exists but cannot be read is never recreated (that would wipe its entries)
  local getItems = Auctionator.API.v1.GetShoppingListItems
  Auctionator.API.v1.GetShoppingListItems = function() error("database busy") end
  kind, why = DD.Act({ itemID = 102, name = "Gear C", itemName = "Gear C", de = 500 })
  eq(kind, nil, "unreadable list: not added"); eq(type(why) == "string" and why:find("database busy", 1, true) ~= nil, true, "unreadable list: the reason")
  eq(#lists[DD.LIST_NAME], 2, "unreadable list keeps its entries")
  Auctionator.API.v1.GetAllShoppingListNames = function() local o = {}; for k in pairs(lists) do o[#o + 1] = k end; return o end
  Auctionator.API.v1.GetShoppingListItems = function() error("List not found") end
  eq((DD.Act({ itemID = 102, name = "Gear C", itemName = "Gear C", de = 500 })), nil, "list names say it exists: not recreated")
  eq(#lists[DD.LIST_NAME], 2, "existing list kept despite a not-found error")
  lists[DD.LIST_NAME] = nil
  eq((DD.Act({ itemID = 102, name = "Gear C", itemName = "Gear C", de = 500 })), "list", "list names say it is missing: created")
  Auctionator.API.v1.GetAllShoppingListNames, Auctionator.API.v1.GetShoppingListItems = nil, getItems
  lists[DD.LIST_NAME] = nil
  eq((DD.Act({ itemID = 102, name = "Gear C", itemName = "Gear C", de = 500 })), "list", "a missing list is created")

  local sent = {}
  local savedCAH, savedEnum = C_AuctionHouse, Enum
  C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) sent[#sent + 1] = key.itemID end, IsThrottledMessageSystemReady = function() return true end }
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  kind = DD.Act({ itemID = 101, name = "Gear B", itemName = "Gear B", de = 900 })
  eq(kind, "list", "AH open: the click still puts it on the shopping list"); eq(#sent, 0, "a click sends no Sniper search")
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  C_AuctionHouse, Enum = savedCAH, savedEnum
  Auctionator = savedAuc

  -- ## The page's Compute: reused while nothing changed; an unloaded item is asked for once and its row
  -- appears once it arrives
  fresh(); DD.ResetCache()
  -- the page's walks: a material sells within the day at Auctionator's price (current, else by key), a listing is as old
  -- as its price
  local realMarket, realListingAge = DD.ItemMarket, DD.ListingAge
  DD.ItemMarket = function(id)
    local p = H.Current(id) or H.PriceByKey(tostring(id))
    return p and { ok = true, sell = p, demand = math.huge, listed = 0, deposit = 0 } or nil
  end
  DD.ListingAge = function(_, _, a) return a end
  local savedKeys, savedC, savedGII, savedGIII = H.Keys, C_Item, GetItemInfo, GetItemInfoInstant
  savedCur, savedKey, savedAge = H.Current, H.PriceByKey, H.AuctionAge
  local walks, asked, loaded = 0, 0, false
  H.Keys = function()
    walks = walks + 1
    local ks, i = { "500", tostring(STRANGE) }, 0
    return function() i = i + 1; return ks[i] end
  end
  C_Item = nil
  GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id == 500 and 4 or 7 end
  GetItemInfo = function(id)
    asked = asked + 1
    if not loaded then return nil end
    return "Late Gear", nil, 2, 23, nil, nil, nil, nil, "INVTYPE_CHEST", nil, nil, 4, 1
  end
  local cur = { [500] = 300, [STRANGE] = 100, [LASTRAL] = 1000, [SGLIM] = 400 }
  H.Current = function(id) return cur[id] end
  H.PriceByKey = function() return nil end
  H.AuctionAge = function() return 0 end
  local rows1, st1 = DD.Compute({})
  eq(#rows1, 0, "unloaded gear: no row yet"); eq(st1.loading, 1, "one item still loading")
  local rows2 = DD.Compute({})
  eq(rows2, rows1, "an unchanged refresh reuses the rows"); eq(walks, 1, "Auctionator's keys walked once")
  A.Data.Changed()
  DD.Compute({}); eq(walks, 1, "a record does not walk Auctionator's keys again")
  -- the key evaluation, counted: DD.Candidate (the price-independent part) and DD.RowOf (the pricing)
  local looked, realCand, realRow = 0, DD.Candidate, DD.RowOf
  DD.Candidate = function(...) looked = looked + 1; return realCand(...) end
  DD.RowOf = function(...) looked = looked + 1; return realRow(...) end
  A.History.Bump() -- Auctionator's database updated (RegisterForDBUpdate) or a price-recorder pass ended
  DD.Compute({})
  eq(walks == 1 and looked == 0, true, "an Auctionator update inside DD.TTL evaluates no key (" .. walks .. " walks, " .. looked .. " keys)")
  local savedTime = time
  time = function() return NOW + DD.TTL end
  looked = 0
  DD.Compute({})
  eq(walks, 2, "DD.TTL after the last walk an Auctionator update walks them again"); eq(asked, 1, "the unloaded item is not asked for again")
  eq(looked, 2, "the walk again looks both keys up (nothing is kept per key) and prices neither: one is loading, one not gear")
  loaded = true
  A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 500, true)
  local evaluated = 0
  DD.Candidate = function(...) evaluated = evaluated + 1; return realCand(...) end
  local rows3, st3 = DD.Compute({})
  eq(evaluated, 1, "an arriving item re-evaluates only the key that was loading, not every key")
  eq(#rows3 == 1 and rows3[1].name == "Late Gear", true, "the item arrived: its row shows"); eq(st3.loading, 0, "nothing loading")
  eq(asked, 2, "asked once more after it arrived")
  -- the walk key carries the minimum deal profit: changing the setting alone walks again at once, at the bound the row stays
  local st = A.DB.Get().settings
  st.dealMinProfit = rows3[1].profit + 1
  evaluated, looked = 0, 0
  eq(#DD.Compute({}), 0, "page Compute: a min deal profit 1c over the row's profit hides it without a data change")
  eq(walks, 3, "a setting walks Auctionator's keys again inside DD.TTL")
  eq(evaluated == 2 and looked == 1, true, "a setting looks both keys up again and prices only the gear one")
  st.dealMinProfit = rows3[1].profit
  eq(#DD.Compute({}), 1, "page Compute: a min deal profit equal to the row's profit keeps it")
  st.dealMinProfit = nil
  -- ignored items (AGB-294): the walk key carries the ignore set, so the row leaves at once and comes back when let go
  A.IgnoredItems.Set(A.DB.Get(), 500, true)
  eq(#DD.Compute({}), 0, "page Compute: an ignored item is no disenchant deal")
  A.IgnoredItems.Set(A.DB.Get(), 500, false)
  eq(#DD.Compute({}), 1, "page Compute: the item let go is a deal again")
  -- in game the walk spreads over frames: another AH never shows rows priced at the old one, an Auctionator update
  -- keeps the last rows until its walk is done
  do
    local savedGT = GetTime
    GetTime = nil -- every slice is a frame of its own
    local before = DD.Compute({})
    eq(#before == 1 and before[1].ah == "faction", true, "frames: the faction row shows")
    local queue, ms, savedCT, savedDPS, savedAH = {}, 0, C_Timer, debugprofilestop, U.AH
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() ms = ms + 10; return ms end -- each key one frame's worth
    local function drain() while #queue > 0 do local q = queue; queue = {}; for _, fn in ipairs(q) do fn() end end end
    U.AH = function() return "blackwater" end
    local r, s = DD.Compute({})
    eq(#r == 0 and s.pending == true, true, "frames: another AH is pending until its walk is done, never the old AH's rows")
    drain()
    r, s = DD.Compute({})
    eq(#r == 1 and r[1].ah == "blackwater" and not s.pending, true, "frames: the new AH's row once its walk is done")
    A.History.Bump()
    time = function() return NOW + 3 * DD.TTL end
    local walksBefore = walks
    local r2, s2 = DD.Compute({})
    eq(walks == walksBefore + 1 and r2 == r and not s2.pending, true, "frames: an Auctionator update walks again, showing the last rows meanwhile")
    drain()
    C_Timer, debugprofilestop, U.AH, GetTime = savedCT, savedDPS, savedAH, savedGT
  end
  -- a disenchant feeds the measured yields of the next walk: inside DD.TTL the rows keep showing, no walk starts
  do
    local before, walksBefore = DD.Compute({}), walks
    D.Record(A.DB.Get(), NOW, "de", 990, 1, { { STRANGE, 4 } }, 2, 23)
    local r, s = DD.Compute({})
    eq(walks == walksBefore and #r == #before and not s.pending, true, "a disenchant inside DD.TTL walks nothing, the rows stay")
  end
  -- a walk that throws never leaves the list waiting on it: the next Compute walks again
  do
    local realMA, thrown, savedLog = A.Destroy.MeasuredAll, false, A.UI.LogOnce
    A.Destroy.MeasuredAll = function(...)
      if not thrown then thrown = true; error("walk fault") end
      return realMA(...)
    end
    A.UI.LogOnce = function() end
    DD.ResetCache()
    pcall(DD.Compute, {})
    A.Destroy.MeasuredAll, A.UI.LogOnce = realMA, savedLog
    local r, s = DD.Compute({})
    eq(thrown and #r == 1 and not s.pending, true, "a walk that threw: the next Compute walks again and shows the row")
  end
  -- an empty walk (the panel opened before the first scan) waits no DD.TTL: the scan's keys show at the next update
  do
    local ks, T = {}, NOW + 10 * DD.TTL
    H.Keys = function() walks = walks + 1; local i = 0; return function() i = i + 1; return ks[i] end end
    time = function() return T end
    DD.ResetCache()
    local r, s = DD.Compute({})
    eq(#r == 0 and not s.pending, true, "empty: no keys before the first scan, no rows")
    ks[1] = "500"
    A.History.Bump()
    T = T + 5
    r, s = DD.Compute({})
    eq(#r == 1 and not s.pending, true, "empty: the first scan's keys show 5 s later, not DD.TTL after the empty walk")
  end
  -- ## A walk that keeps failing is given up (AGB-265): after DD.MAX_FAILS failed walks with the same hard key no
  -- walk starts, the result says st.failed (the last rows of that key when there are any), and a success, another hard
  -- key or DD.ResetCache starts the count over
  do
    local N, ks, T, fault, calls = DD.MAX_FAILS, { "500" }, NOW + 40 * DD.TTL, true, 0
    local settings = A.DB.Get().settings
    H.Keys = function()
      calls = calls + 1
      if fault then error("keys fault") end
      local i = 0
      return function() i = i + 1; return ks[i] end
    end
    time = function() return T end
    local savedLog = A.UI.LogOnce
    A.UI.LogOnce = function() end
    DD.ResetCache()
    local r, s
    for i = 1, N - 1 do
      r, s = DD.Compute({})
      eq(calls == i and s.pending == true and not s.failed, true, "given up: failed walk " .. i .. " of " .. N .. " still walks next time and waits")
    end
    r, s = DD.Compute({})
    eq(calls == N and s.failed == true and not s.pending and #r == 0, true, "given up: walk " .. N .. " fails, no rows and st.failed, not pending")
    eq(DD.Pending(), false, "given up: the plan is not told a walk runs")
    for _ = 1, 5 do r, s = DD.Compute({}) end
    T = T + 10 * DD.TTL
    A.History.Bump()
    r, s = DD.Compute({})
    eq(calls == N and s.failed == true and not s.pending, true, "given up: no further walk starts, not even after the ttl and an Auctionator update (" .. calls .. " walks)")
    -- a different hard key walks again
    settings.dealMinProfit = 1
    r, s = DD.Compute({})
    eq(calls == N + 1 and s.pending == true and not s.failed, true, "given up: another hard key starts a walk, counted from 1")
    fault = false
    r, s = DD.Compute({})
    eq(calls == N + 2 and #r == 1 and not s.failed and not s.pending, true, "given up: the fault gone, the walk succeeds and shows the row")
    -- a success in between starts the count over; failures with rows to show keep them (st.failed is the page's note)
    local rows = r
    fault, T = true, T + DD.TTL
    A.History.Bump()
    local before = calls
    for i = 1, N - 1 do
      r, s = DD.Compute({})
      eq(calls == before + i and r == rows and not s.failed and not s.pending, true, "given up: failed refresh " .. i .. " keeps the last rows, no note yet")
    end
    fault = false
    r, s = DD.Compute({})
    eq(calls == before + N and #r == 1 and not s.failed, true, "given up: a success after " .. (N - 1) .. " failures")
    fault, T = true, T + DD.TTL
    A.History.Bump()
    before = calls
    for i = 1, N - 1 do
      r, s = DD.Compute({})
      eq(calls == before + i and not s.failed, true, "given up: the success reset the count, failure " .. i .. " is not the last")
    end
    r, s = DD.Compute({})
    eq(calls == before + N and s.failed == true and not s.pending and #r == 1 and r[1].itemID == 500, true,
      "given up: after " .. N .. " failures the last rows show with st.failed")
    DD.Compute({})
    eq(calls, before + N, "given up: and no further walk starts")
    -- ResetCache starts over
    fault = false
    DD.ResetCache()
    r, s = DD.Compute({})
    eq(calls == before + N + 1 and #r == 1 and not s.failed, true, "given up: DD.ResetCache walks again")
    settings.dealMinProfit = nil
    A.UI.LogOnce = savedLog
    DD.ResetCache()
    A.History.Bump()
  end
  -- the fault inside slice(), not in History.Keys(): the iterator throws on its first pull, advance's pcall catches it, the
  -- retry at once (a second History.Keys() call) throws too, and that is one failed walk
  do
    local N, calls = DD.MAX_FAILS, 0
    H.Keys = function()
      calls = calls + 1
      return function() error("iterator fault") end
    end
    local savedLog = A.UI.LogOnce
    A.UI.LogOnce = function() end
    DD.ResetCache()
    local r, s
    for i = 1, N - 1 do
      r, s = DD.Compute({})
      eq(calls == 2 * i and s.pending == true and not s.failed, true, "iterator fault: failed walk " .. i .. " (" .. calls .. " Keys calls, two a walk) still walks next time")
    end
    r, s = DD.Compute({})
    eq(calls == 2 * N and s.failed == true and not s.pending and #r == 0, true, "iterator fault: walk " .. N .. " fails, st.failed and not pending (" .. calls .. " Keys calls)")
    for _ = 1, 4 do r, s = DD.Compute({}) end
    eq(calls == 2 * N and s.failed == true and DD.Pending() == false, true, "iterator fault: no further walk starts (" .. calls .. " Keys calls)")
    A.UI.LogOnce = savedLog
    DD.ResetCache()
  end
  -- ## A walk after a data change holds no frame (AGB-268): Auctionator's keys are copied, and our records' items built,
  -- over the frames the walk takes, and the rows are the ones a walk at once gives. Work is counted, not timed: the
  -- profiler clock is a fake one moving 4 ms a call, DD.FRAME_MS is 8.
  do
    DD.Candidate, DD.RowOf = realCand, realRow
    local M = A.Market
    local N, CHUNK = 3000, 512
    local pulls, stampN, follows = 0, 1, true
    local savedStamp, savedHas, savedGT = H.Stamp, H.Has, GetTime
    H.Stamp = function() return stampN, follows end
    H.Has = function(k) return false end
    GetTime = nil
    H.Keys = function()
      local i = 0
      return function()
        i = i + 1
        if i > N then return nil end
        pulls = pulls + 1
        return i % 3 == 0 and ("gr:" .. (5000 + i % 40) .. ":" .. i) or tostring(5000 + i)
      end
    end
    GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id >= 5000 and 4 or 7 end
    GetItemInfo = function(id) return "Gear" .. id, nil, 2, 20 + id % 7, nil, nil, nil, nil, "INVTYPE_CHEST", nil, nil, 4, 1 end
    H.PriceByKey = function(key) return (tonumber(key:match("%d+$")) * 37) % 700 + 50 end
    local T = NOW + 30 * DD.TTL
    time = function() return T end
    local db2 = A.DB.Get()
    db2.sales = {}
    for i = 1, 1500 do
      db2.sales[i] = { t = T - i * 60, itemID = 9000 + i % 400, itemName = "Own" .. i % 400, qty = 1, price = 1000, ah = "faction" }
    end
    A.Data.Changed()
    eq(M.OurItemsReady(db2, T), nil, "walk frames: our items are not built before the first Compute")
    local keysAll = {}
    for k in H.Keys() do keysAll[#keysAll + 1] = k end
    pulls = 0

    local queue, ms, savedCT, savedDPS = {}, 0, C_Timer, debugprofilestop
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() ms = ms + 4; return ms end
    local told = {}
    DD.Subscribe(function(name) told[#told + 1] = name end)
    local steps, realStep = 0, M.OurItemsStep
    M.OurItemsStep = function(...) steps = steps + 1; return realStep(...) end
    local function drain()
      local frames, worstPulls = 0, 0
      while #queue > 0 do
        local q = queue; queue = {}
        frames = frames + 1
        local before = pulls
        for _, fn in ipairs(q) do fn() end
        worstPulls = math.max(worstPulls, pulls - before)
      end
      return frames, worstPulls
    end
    DD.ResetCache()
    local r0, s0 = DD.Compute({})
    eq(#r0 == 0 and s0.pending, true, "walk frames: the first Compute waits on its walk")
    eq(pulls > 0 and pulls <= 2 * CHUNK, true, "walk frames: the Compute that starts the walk copies at most two chunks of keys (" .. pulls .. " of " .. N .. ")")
    eq(M.OurItemsReady(db2, T), nil, "walk frames: and builds nothing of our items")
    local frames, worstPulls = drain()
    eq(frames > 1 and worstPulls <= 2 * CHUNK and pulls == N, true, "walk frames: the rest of the keys follow over the frames (" .. frames .. " frames, at most " .. worstPulls .. " keys in one)")
    eq(told[1], "de", "walk frames: the handlers are told the walk is done")
    -- the walk is done: the extras (our items) are built over frames too, the rows meanwhile are the walk's
    steps = 0
    local walkRows = DD.Compute({})
    eq(steps, 0, "walk frames: a Compute builds nothing of our items itself")
    drain()
    eq(steps > 2, true, "walk frames: our items are built in several slices (" .. steps .. ")")
    eq(told[#told], "de", "walk frames: the handlers are told when our items are built")
    local rows, st = DD.Compute({})
    local want, wst = DD.Compute({ keys = keysAll }) -- no memo, no slices: every key and our items at once
    eq(#rows > 0 and #rows == #want, true, "walk frames: " .. #rows .. " rows after the walk")
    local same = #rows == #want
    for i = 1, math.min(#rows, #want) do
      local a, b = rows[i], want[i]
      if a.key ~= b.key or a.profit ~= b.profit or a.de ~= b.de or a.price ~= b.price or a.itemName ~= b.itemName then same = false end
    end
    eq(same, true, "walk frames: the same deals in the same order as one pass over every key")
    eq(st.seen == wst.seen and st.rows == wst.rows and st.measured == wst.measured and st.loading == wst.loading
      and st.stale == wst.stale and st.thin == wst.thin, true,
      "walk frames: the same counts as one pass (seen " .. tostring(st.seen) .. " / " .. tostring(wst.seen) .. ")")
    eq(#walkRows <= #rows, true, "walk frames: the rows before our items are built are the walk's own")
    local function sameMaps(m1, m2)
      local same = true
      for k, it in pairs(m1) do
        local o = m2[k]
        if not o or o.name ~= it.name or o.sold30 ~= it.sold30 or o.lastT ~= it.lastT or o.itemID ~= it.itemID then same = false end
      end
      for k in pairs(m2) do if not m1[k] then same = false end end
      return same
    end
    local function slices(stop)
      local map
      repeat map = realStep(db2, T, stop) until map
      return map
    end
    local oneChunk = function() return true end
    -- a record changed after the build had read it: the trade version moved, so the build starts over (and reads it again)
    A.Data.Changed()
    for _ = 1, 4 do eq(realStep(db2, T, oneChunk), nil, "walk frames: a slice of our items that is not the last returns nothing") end
    db2.sales[1].qty, db2.sales[1].t = 50, T
    A.Data.Changed()
    local late = slices(oneChunk)
    A.Data.Changed()
    local once = M.OurItems(db2, T)
    eq(once["9001"].sold30 >= 50 and once["9001"].lastT == T, true, "walk frames: the changed record counts in one pass")
    eq(sameMaps(late, once), true, "walk frames: a record changed after it was read: the slices start over and give what one pass gives")
    -- the slices give what one pass gives
    A.Data.Changed()
    local m1 = M.OurItems(db2, T)
    A.Data.Changed()
    eq(sameMaps(m1, slices(oneChunk)), true, "walk frames: our items built in slices are the ones built at once")

    -- a key twice in Auctionator's keys (a table that grows while it is read can repeat one) is one row: gr: keys have no row
    -- id, so the key is the id
    db2.sales = {}
    A.Data.Changed()
    local calls, secondAt = 0, {} -- secondAt: the profiler clock at each key of a walk's second copy
    local function keysOf(list, failAt)
      return function()
        calls = calls + 1
        local i, mine = 0, calls
        return function()
          i = i + 1
          pulls = pulls + 1
          if mine == 2 then secondAt[ms] = true end
          if failAt and mine <= failAt.times and i == failAt.at then error("keys fault") end
          return list[i]
        end
      end
    end
    local savedLog = A.UI.LogOnce
    local logs = {}
    A.UI.LogOnce = function(key, msg) logs[key] = msg end
    local function walkOf(keyFn)
      H.Keys = keyFn
      DD.ResetCache(); calls = 0; told = {}
      DD.Compute({}); drain()
      local rows, st = DD.Compute({}); drain()
      rows, st = DD.Compute({})
      return rows, st
    end
    local rowsOf = function(list) return DD.Compute({ keys = list }) end
    local rep, rst = walkOf(keysOf({ "gr:5010:7", "gr:5010:7", "5001", "5001", "gr:5011:8" }))
    local refR, refS = rowsOf({ "gr:5010:7", "5001", "gr:5011:8" })
    eq(#rep == #refR and #rep == 3 and rst.rows == refS.rows, true, "walk frames: a repeated gr: or plain key is one row (" .. #rep .. " rows)")

    -- the stamp moves while the keys are copied: the copy starts over, and the keys are those of a full pass
    local live = {}
    for i = 1, 1500 do live[i] = tostring(5000 + i) end
    local function liveKeys()
      calls = calls + 1
      local i = 0
      return function() i = i + 1; pulls = pulls + 1; return live[i] end
    end
    DD.ResetCache(); calls, pulls, told = 0, 0, {}
    H.Keys = liveKeys
    DD.Compute({})
    eq(pulls > 0 and pulls < #live, true, "walk frames: the copy is part way when the stamp moves (" .. pulls .. ")")
    table.remove(live, 1) -- Auctionator wrote while the iterator waited, and its stamp moved
    stampN = stampN + 1
    drain()
    local mv, mvs = DD.Compute({}); drain()
    mv, mvs = DD.Compute({})
    local want2, wst2 = DD.Compute({ keys = live })
    eq(calls, 2, "walk frames: a stamp that moved mid-copy starts the copy over")
    eq(mvs.seen == #live and mvs.seen == wst2.seen and #mv == #want2, true, "walk frames: and the walk has the keys of a full pass (" .. tostring(mvs.seen) .. " of " .. #live .. ")")

    -- a stamp that cannot follow Auctionator: the copy is taken in the first slice
    follows = false
    DD.ResetCache(); calls, pulls, told = 0, 0, {}
    H.Keys = liveKeys
    DD.Compute({})
    eq(pulls, #live + 1, "walk frames: a stamp that does not follow: every key is copied by the first slice (" .. pulls .. " pulls for " .. #live .. " keys)")
    drain()
    follows = true

    -- a copy that fails once is taken again at once; one that fails twice drops the walk, as any failed walk
    local fault = { at = 700, times = 1 }
    DD.ResetCache(); calls, told = 0, {}
    H.Keys = keysOf(keysAll, fault)
    DD.Compute({}); drain()
    eq(calls == 2 and told[1] == "de", true, "walk frames: a copy that failed once is taken again and the walk finishes (" .. calls .. " copies, told " .. #told .. ")")
    local readings = 0
    for _ in pairs(secondAt) do readings = readings + 1 end
    eq(readings == 1, true, "walk frames: the second copy is taken at once, the profiler clock not read in between (" .. readings .. " readings)")
    eq(type(logs["deals-copy"]) == "string" and logs["deals-copy"]:find("keys fault", 1, true) ~= nil, true,
      "walk frames: the first failed copy is logged before the retry (" .. tostring(logs["deals-copy"]) .. ")")
    eq(logs["deals-walk"], nil, "walk frames: a copy the retry saved is no failed walk")
    fault.times = 2
    DD.ResetCache(); calls, told = 0, {}
    H.Keys = keysOf(keysAll, fault)
    local _, ps = DD.Compute({}); drain()
    eq(#told == 1 and told[1] == "de" and ps.pending == true, true, "walk frames: a copy that fails twice drops the walk and tells the handlers, so a shown page asks again (" .. #told .. " told)")
    -- walks over frames that keep failing: every failed walk tells the handlers next frame, and a page that asks again on
    -- that (DD.Subscribe, as the pages do) walks again by itself until the walk is given up, DD.MAX_FAILS walks in all
    fault.times = 99
    DD.ResetCache(); calls, told = 0, {}
    H.Keys = keysOf(keysAll, fault)
    local pageOn, page = true, nil
    DD.Subscribe(function(name) if pageOn and name == "de" then _, page = DD.Compute({}) end end)
    _, page = DD.Compute({}) -- the only call by hand: the page opens
    eq(page.pending == true and not page.failed, true, "walk frames: the page opens waiting on its walk")
    drain()
    eq(calls == 2 * DD.MAX_FAILS and #told == DD.MAX_FAILS, true, "walk frames: the page walked " .. DD.MAX_FAILS .. " times on its own (" .. calls .. " key copies, two a walk, " .. #told .. " told)")
    eq(page.failed == true and not page.pending and DD.Pending() == false, true, "walk frames: and the last call it made says failed, not pending")
    local given = calls
    drain(); DD.Compute({}); drain()
    eq(calls, given, "walk frames: no walk starts after that")
    pageOn = false
    -- the rows shown while our items are built (DD.ExtraKeys gives nil) carry the note too, on a copy of the memo's counts
    H.Keys = keysOf(keysAll)
    DD.ResetCache(); calls, told = 0, {}
    DD.Compute({}); drain()
    local goodRows, goodSt = DD.Compute({})
    eq(#goodRows > 0 and not goodSt.failed, true, "walk frames: a walk that worked, rows and no note")
    H.Keys = keysOf(keysAll, { at = 1, times = 1e9 })
    T = T + 2 * DD.TTL
    stampN = stampN + 1
    calls = 0
    for _ = 1, DD.MAX_FAILS - 1 do DD.Compute({}); drain() end
    local realEK = DD.ExtraKeys
    DD.ExtraKeys = function() return nil end
    local shownRows, shownSt = DD.Compute({}) -- the walk that is given up fails in this call
    DD.ExtraKeys = realEK
    eq(shownRows == goodRows and shownSt.failed == true, true, "walk frames: given up, the rows of the last walk show with st.failed while our items are built")
    local failedRows, failedSt = DD.Compute({})
    eq(goodSt.failed == nil and failedSt.failed == true, true, "walk frames: the note is on a copy, the earlier counts are not changed")
    -- a hard key that is no longer given up loses the note, even from the memo's counts while our items are built
    -- (AGB-278): given up at A (the memo says failed), a walk at B fails once (the count moves to B), back at A
    local settings = A.DB.Get().settings
    local savedMin = settings.dealMinProfit
    settings.dealMinProfit = (savedMin or 0) + 7
    DD.Compute({}); drain()
    settings.dealMinProfit = savedMin
    DD.ExtraKeys = function() return nil end
    local backRows, backSt = DD.Compute({})
    DD.ExtraKeys = realEK
    eq(backRows == failedRows and not backSt.failed, true, "walk frames: back at a hard key that is not given up, its last rows show without the note (" .. tostring(backSt.failed) .. ")")
    eq(failedSt.failed, true, "walk frames: and the memo's counts are not changed")
    eq(select(2, DD.Compute({})).failed == nil, true, "walk frames: and without it once our items are built")
    -- no failures: while a new walk runs and our items are built, the memo's counts come back as they are, not copied
    H.Keys = keysOf(keysAll)
    DD.ResetCache(); told = {}
    DD.Compute({}); drain()
    local _, okSt = DD.Compute({})
    T = T + 2 * DD.TTL
    stampN = stampN + 1
    A.Data.Changed()
    DD.ExtraKeys = function() return nil end
    local _, againSt = DD.Compute({}) -- starts a walk (Auctionator's data moved), shows the last one's rows
    DD.ExtraKeys = realEK
    eq(rawequal(againSt, okSt), true, "walk frames: with no failed walk the shared counts are returned, no copy")
    drain()
    A.UI.LogOnce = savedLog
    H.Keys = savedKeys

    M.OurItemsStep = realStep
    C_Timer, debugprofilestop, GetTime = savedCT, savedDPS, savedGT
    H.Stamp, H.Has = savedStamp, savedHas
    db2.sales = {}
    A.Data.Changed()
  end
  DD.Candidate, DD.RowOf, time = realCand, realRow, savedTime
  DD.ItemMarket, DD.ListingAge = realMarket, realListingAge
  H.Keys, C_Item, GetItemInfo, GetItemInfoInstant = savedKeys, savedC, savedGII, savedGIII
  H.Current, H.PriceByKey, H.AuctionAge = savedCur, savedKey, savedAge
  DD.ResetCache()
  -- an item with no posting of yours and no vendor price has no known deposit: none is guessed
  eq(DD.ItemMarket(999991, "faction", { db = db, now = NOW }).deposit, nil, "an unknown deposit stays unknown")

  -- ## DD.ItemMarket, unstubbed: DealMath's market of a material from its Auctionator history, its deposit learned from
  -- your own posting (else the formula from its vendor price), memoised per AH and item
  do
    local M, V, IS = A.Market, A.Verdict, A.ItemStats
    local TRUSTED, OLD = 999981, 999982
    local today = M.DayOf(NOW, M.Day0())
    local OLD_AGE = A.DealMath.MAX_AGE + 1
    local spec = { [TRUSTED] = { low = 1000, age = 0 }, [OLD] = { low = 1000, age = OLD_AGE } }
    local saved = { H.History, H.AuctionAge, H.VendorPrice, M.CurrentPrice }
    H.History = function(key, fromDay)
      local s, out = spec[tonumber(key)], {}
      if not s then return out end
      for i = 13, 0, -1 do -- 30 and 20 listed on alternate days: 10 bought every other day
        local day = today - s.age - i
        if not fromDay or day >= fromDay then
          out[#out + 1] = { day = day, t = M.DayStart(day), low = s.low, high = s.low, available = i % 2 == 0 and 20 or 30 }
        end
      end
      return out
    end
    H.AuctionAge = function(id) local s = spec[tonumber(id)]; return s and s.age or nil end
    H.VendorPrice = function(id) return spec[id] and 50 or nil end
    M.CurrentPrice = function(key) local s = spec[tonumber(key)]; return s and s.age == 0 and s.low or nil end
    H.Bump(); IS.Invalidate()
    local db3 = { postings = {}, sales = {} }
    local ctx = { db = db3, now = NOW }
    local m = DD.ItemMarket(TRUSTED, "faction", ctx)
    eq(m.ok, true, "a material with two weeks of steady prices has a trusted market")
    eq(m.sell ~= nil and m.sell > 0 and m.sell <= 1000, true, "it sells at or under its latest price: " .. tostring(m.sell))
    eq(m.deposit, V.FormulaDeposit(50, A.SellChance.HORIZON_DURATION, "faction"), "no posting of yours: the deposit from its vendor price")
    eq(rawequal(DD.ItemMarket(TRUSTED, "faction", ctx), m), true, "the market is memoised per AH and item")
    eq(rawequal(DD.ItemMarket(TRUSTED, "blackwater", ctx), m), false, "another AH is its own market")
    local old = DD.ItemMarket(OLD, "faction", ctx)
    eq(old.ok == false and old.reason, "stale", "a material last listed " .. OLD_AGE .. " days ago has no trusted market")
    -- a posting of yours: its deposit per unit, scaled to the 24 h post the sell chance prices
    local dur = A.SellChance.HORIZON_DURATION
    db3.postings[1] = { itemID = TRUSTED, qty = 2, deposit = 600, duration = dur, ah = "faction", t = NOW - 3600 }
    IS.Invalidate()
    near(DD.ItemMarket(TRUSTED, "faction", { db = db3, now = NOW }).deposit, 300, "your own posting's deposit per unit")
    -- what a disenchant brings with the real markets: the trusted material counts, the old one is untrusted
    local v, mats, untrusted = DD.Worth({ mats = { { TRUSTED, 1, 1 }, { OLD, 1, 1 } } }, "faction",
      function(id, ah) return DD.ItemMarket(id, ah, ctx) end)
    eq(v ~= nil and v > 0 and untrusted == 1 and mats[2].reason == old.reason, true,
      "DE value from the real markets: " .. tostring(v) .. ", untrusted " .. tostring(untrusted) .. " (" .. tostring(mats[2].reason) .. ")")
    H.History, H.AuctionAge, H.VendorPrice, M.CurrentPrice = (table.unpack or unpack)(saved, 1, 4)
    H.Bump(); IS.Invalidate(); DD.ResetCache()
  end
end

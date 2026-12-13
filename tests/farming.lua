-- Tests for FAL-285 / FAL-71: the Farming tab's numbers (Ledger/Farming.lua). Loaded by tests/run.lua.
return function(A, eq)
  local F = A.Farming
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local PRICE = { [1] = 100, [2] = 50, [3] = 1000, [4] = 7 }
  local function price(id) return PRICE[id] or 0 end
  local function rec(t, id, o)
    o = o or {}
    return { t = t, char = o.char or "A", itemID = id, qty = o.qty or 1, source = o.source or "node", guid = o.guid,
      zone = o.zone or "Z1", subzone = o.sub or "S1", gather = o.gather == nil and "herb" or o.gather or nil,
      sourceName = o.name, level = o.level, inst = o.inst }
  end

  -- ## gathers: one loot window each, by source GUID, else the same place within GATHER_JOIN seconds
  do
    local G = F.Gathering({
      rec(1000, 1, { guid = "GameObject-1" }), rec(1001, 2, { guid = "GameObject-1" }), -- one node, two items
      rec(1002, 1, { guid = "GameObject-2" }), -- the next node a second later
      rec(1010, 1), rec(1010 + F.GATHER_JOIN, 1), -- chat-only, same place, within the join
      rec(1010 + 2 * F.GATHER_JOIN + 1, 1), -- past the join: a gather of its own
      rec(1030, 1, { sub = "S2" }), -- another subzone at once: its own gather
      rec(1031, 4, { gather = false }), -- no gather kind: not a gather
    }, { price = price })
    eq(G.gathers, 5, "five gathers: two nodes, two chat-only windows, one in another subzone")
    near(G.value, 100 + 50 + 100 + 200 + 100 + 100, "value of every gathered item")
  end

  -- ## trips: a break of BREAK seconds starts a new one; the first gather counts PAD
  do
    local G = F.Gathering({
      rec(0, 1, { guid = "g1" }), rec(60, 1, { guid = "g2" }), rec(60 + F.BREAK - 1, 1, { guid = "g3" }), -- one trip
      rec(60 + F.BREAK - 1 + F.BREAK, 1, { guid = "g4" }), -- exactly BREAK later: a new trip
    }, { price = price })
    near(G.secs, F.PAD + 60 + (F.BREAK - 1) + F.PAD, "time: PAD, the gaps, PAD for the second trip")
    local S = F.Scope(G, "Z1")
    eq(#S.trips, 2, "two trips"); eq(S.trips[1].gathers, 3, "first trip: three gathers"); eq(S.trips[2].gathers, 1, "second trip: one")
    near(S.trips[1].secs, F.PAD + 60 + F.BREAK - 1, "first trip's time"); near(S.trips[2].secs, F.PAD, "second trip's time")
    near(S.trips[1].gph, 300 * 3600 / (F.PAD + 60 + F.BREAK - 1), "first trip's gold per hour")
    eq(S.last, 60 + F.BREAK - 1 + F.BREAK, "last visit: the last trip's start")
    -- another character's gathers in between neither break nor join the trip
    local G2 = F.Gathering({ rec(0, 1, { guid = "a1" }), rec(100, 1, { guid = "b1", char = "B" }), rec(200, 1, { guid = "a2" }) }, { price = price })
    near(G2.secs, F.PAD + 200 + F.PAD, "per character: A's gap is 200 s, B's own trip has PAD")
  end

  -- ## places: zones and their subzones by gold per hour; best place needs FEW_GATHERS
  do
    local loot = {}
    for i = 1, F.FEW_GATHERS do loot[#loot + 1] = rec(i * 60, 1, { guid = "h" .. i, zone = "Big", sub = i % 2 == 0 and "East" or "West" }) end
    loot[#loot + 1] = rec(F.FEW_GATHERS * 60 + 30, 3, { guid = "rich", zone = "Rare" }) -- one rich node: few
    table.sort(loot, function(a, b) return a.t < b.t end)
    local G = F.Gathering(loot, { price = price })
    eq(G.places[1].zone, "Rare", "the one rich node has the most gold per hour")
    eq(G.places[1].few, true, "but it is flagged few"); eq(G.best.zone, "Big", "best place: the zone with enough gathers")
    eq(#G.places[2].subs, 2, "Big has two subzones"); eq(G.places[2].few, false, "Big has enough gathers")
    eq(G.places[2].subs[1].few, true, "a subzone with five gathers is few")
    near(G.places[2].secs, G.places[2].subs[1].secs + G.places[2].subs[2].secs, "a zone's time is its subzones' together")
    local none = F.Gathering({ rec(0, 3, { guid = "x" }) }, { price = price })
    eq(none.best, nil, "no place with enough gathers: no best place")
    -- the kind filter keeps only that kind
    local mixed = F.Gathering({ rec(0, 1, { guid = "h" }), rec(10, 2, { guid = "o", gather = "ore" }) }, { price = price, kind = "ore" })
    eq(mixed.gathers, 1, "kind filter: only the ore gather"); near(mixed.value, 50, "kind filter: only the ore's value")
    eq(mixed.places[1].kind, "ore", "a place's kind is its most gathered")
  end

  -- ## scope: items by value with shares, the best subzone of a zone
  do
    local G = F.Gathering({
      rec(0, 1, { guid = "a", sub = "West" }), rec(0, 2, { guid = "a", sub = "West", qty = 4 }),
      rec(30, 3, { guid = "b", sub = "East" }),
    }, { price = price })
    local S = F.Scope(G, "Z1")
    eq(S.items[1].itemID, 3, "items by value: the 1000 copper item first")
    near(S.items[2].share, 200 / 1300, "share of the scope's value"); near(S.items[2].each, 50, "each = value / qty")
    eq(S.best, "East", "best source: the subzone of the most value")
    local W = F.Scope(G, "Z1", "West")
    eq(W.gathers, 1, "a subzone's own gathers"); eq(W.top, 2, "a subzone's top item"); eq(W.best, nil, "no best source within a subzone")
    eq(F.Scope(G, "Nowhere"), nil, "an unknown place has no scope"); eq(F.Scope(G, "Z1", "Nope"), nil, "an unknown subzone neither")
    -- What to gather: this place's items, then up to ELSEWHERE others, each by price x sold a day
    local loot = { rec(0, 1, { guid = "a", zone = "Here" }) }
    for i = 10, 10 + F.ELSEWHERE + 1 do loot[#loot + 1] = rec(i, i, { guid = "e" .. i, zone = "There" }) end
    local G2 = F.Gathering(loot, { price = price })
    local wt = F.WhatToGather(G2, F.Scope(G2, "Here"), { price = function(id) return id end, demand = function(id) return id == 1 and 5 or 1 end })
    eq(#wt.here, 1, "one item here"); near(wt.here[1].gold, 5, "gold a day = price x sold a day")
    eq(#wt.elsewhere, F.ELSEWHERE, "elsewhere capped"); eq(wt.elsewhere[1].itemID, 10 + F.ELSEWHERE + 1, "elsewhere by gold a day")
  end

  -- ## mobs: kills per corpse, coin joined to its corpse, per kill
  do
    local function mob(t, id, guid, o)
      o = o or {}
      o.source, o.guid, o.name, o.gather = "mob", guid, o.name or "Wolf", false
      return rec(t, id, o)
    end
    local loot = {
      mob(100, 1, "C-1", { level = 20 }), mob(100, 2, "C-1"), -- one corpse, two items
      mob(200, 1, "C-2", { level = 21 }), -- the second corpse, a newer level
      { t = 250, char = "A", itemID = 1, qty = 1, source = "mob", sourceName = "Wolf" }, -- chat-only: no corpse
      mob(300, 3, "C-3", { name = "Ghoul", inst = true }),
    }
    local coins = {
      { t = 101, char = "A", amount = 40, source = "Wolf" }, -- the first corpse's coin
      { t = 400, char = "A", amount = 60, source = "Wolf" }, -- a coin-only corpse
      { t = 401, char = "A", amount = 5, source = "Stranger" }, -- a mob without item loot is not listed
    }
    local mobs = F.Mobs(loot, coins, { price = price })
    eq(#mobs, 2, "two mobs with item loot"); eq(mobs[1].name, "Ghoul", "by gold per kill")
    local wolf = mobs[2]
    eq(wolf.kills, 3, "two corpses with items and one coin-only corpse")
    near(wolf.coin, 100, "coin of both"); near(wolf.value, 250, "drops valued, the chat-only loot left out")
    near(wolf.perKill, 350 / 3, "per kill = (coin + drops) / kills")
    eq(wolf.drops[1].kills, 2, "item 1 dropped on two corpses"); eq(wolf.level, 21, "the newest recorded level")
    eq(wolf.inst, nil, "wolf in the open world"); eq(mobs[1].inst, true, "ghoul in an instance"); eq(wolf.zone, "Z1", "zone")
    eq(wolf.few, true, "under FEW_KILLS kills: few")
    -- runs: one run here (kills at 100, 200 and the coin-only one at 400), PAD on top of its span
    eq(#wolf.runs, 1, "the wolf kills are one run"); local run = wolf.runs[1]
    eq(run.start, 100, "run start"); eq(run.kills, 3, "run kills, the coin-only kill included")
    near(run.secs, 300 + F.PAD, "run secs = last - first + PAD"); near(run.value, 350, "run value = drops + coin")
    near(run.gph, 350 * 3600 / (300 + F.PAD), "run gold per hour"); near(wolf.secs, run.secs, "mob secs = its runs' secs")
    near(wolf.gph, 350 * 3600 / wolf.secs, "mob gold per hour = (coin + drops) / secs")
    -- totals: the best mob needs FEW_KILLS kills
    local tot = F.MobTotals(mobs)
    eq(tot.kills, 4, "totals: kills"); near(tot.value, 250 + 1000, "totals: drops, the wolf's and the ghoul's"); near(tot.coin, 100, "totals: coin")
    near(tot.secs, wolf.secs + mobs[1].secs, "totals: secs"); near(tot.gph, (1250 + 100) * 3600 / tot.secs, "totals: gold per hour")
    eq(tot.best, nil, "no mob with FEW_KILLS kills: no best")
    -- looted: items summed over the mobs, filtered by name, by value
    local names = { [1] = "Linen Cloth", [2] = "Wool Cloth", [3] = "Bone" }
    local function nameOf(id) return names[id] end
    local all = F.Looted(mobs, "", nameOf)
    eq(#all, 3, "three items looted"); eq(all[1].itemID, 3, "by value"); eq(all[2].itemID, 1, "then the next value")
    eq(all[2].qty, 2, "item 1 qty over the corpses"); near(all[2].value, 200, "item 1 value")
    local cloth = F.Looted(mobs, "  CLOTH ", nameOf)
    eq(#cloth, 2, "the name filter ignores case and spaces"); eq(cloth[1].itemID, 1, "cloth by value")
    eq(#F.Looted(mobs, "silk", nameOf), 0, "no match: no rows")
    -- item drops: the mobs that dropped it, by rate
    local dr = F.ItemDrops(mobs, 1)
    eq(#dr, 1, "only the wolf dropped item 1"); eq(dr[1].mob, wolf, "the mob"); eq(dr[1].n, 2, "on 2 of its kills")
    eq(dr[1].m, 3, "of 3"); near(dr[1].rate, 2 / 3, "rate"); eq(dr[1].qty, 2, "qty"); near(dr[1].value, 200, "value")
    near(dr[1].perKill, 200 / 3, "per kill = the drops' value over the mob's kills")
    eq(#F.ItemDrops(mobs, 99), 0, "an item no mob dropped")
    -- recipe drops of the mobs killed, by price x drop %
    local index = { Wolf = { { itemID = 4, pct = 10 } }, Ghoul = { { itemID = 3, pct = 0.5 } }, Bear = { { itemID = 1, pct = 50 } } }
    local rd = F.RecipeDrops(mobs, price, index)
    eq(#rd, 2, "only mobs you killed"); eq(rd[1].itemID, 3, "by gold per kill"); near(rd[1].perKill, 5, "1000 x 0.5%")
    eq(rd[2].n, 0, "never looted it yourself"); eq(rd[2].m, 3, "of the wolf's kills")
  end

  -- ## runs: a gap over BREAK splits a mob's kills, each character has its own runs, coin-only kills count
  do
    local function k(t, guid, char) return { t = t, char = char or "A", itemID = 1, qty = 1, source = "mob", sourceName = "Boar", guid = guid } end
    local d = 60 + 2 * F.BREAK + 1 -- over BREAK after c
    local loot = { k(0, "a"), k(60, "b"), k(60 + F.BREAK, "c"), k(d, "d"), k(30, "e", "B") }
    local coins = {
      { t = d + 200, char = "A", amount = 500, source = "Boar" }, -- a coin-only kill inside the second run
      { t = 1, char = "A", amount = 10, source = "Boar" }, -- the first corpse's coin
    }
    local boar = F.Mobs(loot, coins, { price = price })[1]
    eq(#boar.runs, 3, "A's first run (a gap of exactly BREAK stays in it), A's second run, B's own run")
    local a1, b1, a2 = boar.runs[1], boar.runs[2], boar.runs[3]
    eq(a1.start, 0, "runs by start"); eq(b1.start, 30, "B's run"); eq(a2.start, d, "A's second run starts at its first kill")
    eq(a1.kills, 3, "first run kills"); near(a1.secs, 60 + F.BREAK + F.PAD, "first run secs"); near(a1.value, 310, "first run: drops and the corpse's coin")
    eq(b1.kills, 1, "B's one kill"); near(b1.secs, F.PAD, "a single kill counts PAD")
    eq(a2.kills, 2, "the run's corpse and its coin-only kill"); near(a2.secs, 200 + F.PAD, "second run secs")
    near(a2.value, 100 + 500, "second run value: the drop and the coin-only kill")
    near(a2.gph, 600 * 3600 / a2.secs, "run gph")
    eq(boar.kills, 6, "kills over every run"); near(boar.secs, a1.secs + b1.secs + a2.secs, "mob secs sum the runs")
    -- a second character looting a corpse the first opened has no kill of its own: no run, no error
    local shared = F.Mobs({ k(0, "s"), k(2, "s", "B") }, {}, { price = price })[1]
    eq(shared.kills, 1, "one corpse, one kill"); eq(#shared.runs, 1, "only the first looter's run")
  end

  -- ## best mob: the highest gold per hour among mobs with FEW_KILLS kills or more
  do
    local loot, coins = {}, {}
    local function grind(name, kills, step, coin)
      for i = 1, kills do
        loot[#loot + 1] = { t = i * step, char = "A", itemID = 1, qty = 1, source = "mob", sourceName = name, guid = name .. i }
        coins[#coins + 1] = { t = i * step, char = "A", amount = coin, source = name }
      end
    end
    grind("Slow", F.FEW_KILLS, 20, 10); grind("Fast", F.FEW_KILLS, 10, 10); grind("Lucky", F.FEW_KILLS - 1, 1, 10000)
    local tot = F.MobTotals(F.Mobs(loot, coins, { price = price }))
    eq(tot.best and tot.best.name, "Fast", "Lucky has the best rate but too few kills")
  end

  -- ## cost: a long grind of one mob. Joining each coin to its corpse looked at every item time of the mob, so 60k
  -- kills took minutes in Lua 5.1 and over a second in luajit; sorted times and a binary search take a tenth of a
  -- second. The loot comes newest first.
  do
    local N, loot, coins = 60000, {}, {}
    for i = N, 1, -1 do
      local t = i * 30
      loot[#loot + 1] = { t = t, char = "A", itemID = 1, qty = 1, source = "mob", sourceName = "Boar", guid = "C-" .. i }
      coins[#coins + 1] = { t = t + 1, char = "A", amount = 10, source = "Boar" } -- its corpse's coin
      if i % 2 == 0 then coins[#coins + 1] = { t = t + 15, char = "A", amount = 5, source = "Boar" } end -- a coin-only corpse
    end
    local t0 = os.clock()
    local mobs = F.Mobs(loot, coins, { price = price })
    local took = os.clock() - t0
    eq(mobs[1].kills, N + N / 2, "60k corpses with items and 30k coin-only corpses")
    eq(took < 1, true, "60k kills and 90k coins in under a second (took " .. string.format("%.3f", took) .. " s)")
  end
  -- ## materials (FAL-441): trade goods by class and subclass, the Classic numbers or the client's Enum
  do
    local kinds = { [5] = "cloth", [6] = "skin", [7] = "ore", [8] = "fish", [9] = "herb", [10] = "elemental" }
    for sub = 0, 16 do eq(F.MaterialKind(7, sub), kinds[sub], "Trade Goods subclass " .. sub) end
    eq(F.MaterialKind(0, 5), nil, "cooked food is a consumable, not a material")
    eq(F.MaterialKind(4, 9), nil, "armor of subclass 9 is not an herb")
    eq(F.MaterialKind(nil, nil), nil, "an item the client does not know has no kind")
    local saved = Enum
    Enum = { ItemClass = { Tradegoods = 70 }, ItemTradeGoodsSubclass = { Herb = 90, MetalStone = 71, Cloth = 51, Leather = 61, Cooking = 81, Elemental = 101 } }
    F.ResetKinds()
    eq(F.MaterialKind(70, 90), "herb", "the client's Enum numbers win"); eq(F.MaterialKind(70, 81), "fish", "Cooking is the Meat subclass")
    eq(F.MaterialKind(7, 9), nil, "and the Classic numbers do not apply then")
    Enum = saved
    F.ResetKinds()
    eq(F.MaterialKind(7, 9), "herb", "back to the Classic numbers")
  end

  do
    F.ResetKinds()
    local CLASS = { [1] = { 7, 9 }, [2] = { 7, 7 }, [3] = { 7, 6 }, [4] = { 7, 5 }, [5] = { 7, 8 }, [6] = { 4, 3 }, [7] = { 7, 12 }, [8] = { 7, 9 },
      [9] = { 7, 10 } }
    local asked = {}
    local function classOf(id) asked[id] = (asked[id] or 0) + 1; local c = CLASS[id]; if c then return c[1], c[2] end end
    local function keysOf(list) local i = 0; return function() i = i + 1; return list[i] end end
    local PRICE = { [1] = 100, [2] = 5000, [3] = 300, [4] = 40, [5] = 80, [6] = 9999, [7] = 700, [9] = 20 } -- 8 has no price
    local NORMAL = { [1] = 80, [2] = 5000, [3] = 300, [4] = 50, [5] = 80, [6] = 9999, [7] = 700, [8] = 10 }
    local DEMAND = { [1] = 10, [2] = 1, [3] = 2 }
    local opts = { price = function(id) return PRICE[id] end, normal = function(id) return NORMAL[id] end,
      afterCut = function(v) return v - math.floor(v * 0.05) end, demand = function(id) return DEMAND[id] end,
      change = function(id) return id == 1 and 25 or nil end }
    local keys = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "gr:2:5", "p:55", "n:Linen", "12x", "99" }
    local items = F.MaterialItems(keysOf(keys), classOf)
    local kindIds = {}
    for i, r in ipairs(items) do kindIds[i] = r.itemID .. r.kind end
    eq(table.concat(kindIds, ","), "1herb,2ore,3skin,4cloth,5fish,8herb,9elemental", "the materials among the keys: no armor, no enchanting, no version, name or odd keys")
    local rows = F.Gatherables(items, opts)
    local ids = {}
    for i, r in ipairs(rows) do ids[i] = r.itemID end
    -- 1: 76 x 10 = 760, 2: 4750 x 1 = 4750, 3: 285 x 2 = 570, then the ones with no demand by price: 5 (80), 4 (40), 9 (20), 8 (its normal, 10)
    eq(table.concat(ids, ","), "2,1,3,5,4,9,8", "by gold a day, then price")
    local r1 = rows[2]
    eq(r1.kind, "herb", "kind"); eq(r1.price, 100, "price"); eq(r1.normal, 80, "normal"); eq(r1.gold, 760, "gold a day: normal after the cut x sold a day")
    near(r1.vs, 0.25, "price against normal"); eq(r1.day, 25, "24h change"); eq(r1.demand, 10, "sold a day")
    eq(rows[6].normal, nil, "an item with a price and no normal is listed"); eq(rows[6].vs, nil, "and has no price against normal")
    eq(rows[4].gold, 0, "no demand: no gold a day")
    -- an item with a normal and no price (8) is listed, one with neither is not
    eq(rows[7].itemID == 8 and rows[7].price == nil, true, "an item with a normal and no price is listed without a price")
    opts.normal = function() return nil end
    eq(#F.Gatherables({ items[6] }, opts), 0, "an item with neither is not listed")
    PRICE[1] = 120
    opts.normal = function(id) return NORMAL[id] end
    local again = F.Gatherables(items, opts)
    eq(again[2] == rows[2] and again[2].price == 120, true, "priced again: the same rows, new numbers")
    near(again[2].vs, 0.5, "price against normal follows")
    -- spread over frames: the same list from a walk that yields every 3 keys
    local steps = 0
    local co = coroutine.create(function() return F.MaterialItems(keysOf(keys), classOf, 3) end)
    local ok, walked = coroutine.resume(co)
    while coroutine.status(co) == "suspended" do steps = steps + 1; ok, walked = coroutine.resume(co) end
    eq(ok and #walked == #items and steps >= 3, true, "a walk that yields still lists the same materials (yielded " .. steps .. " times)")
    -- the kind of an item is asked once; one the client did not answer for is asked again
    local n1 = asked[1]
    F.MaterialItems(keysOf(keys), classOf)
    eq(asked[1], n1, "a known kind is not asked again"); eq(asked[6], 1, "not even for an item that is no material")
    eq(asked[99], 3, "an item the client has no data for yet is asked again")
  end

  -- ## Watch these: a Market group for each kind, made once, then only the new items are added
  do
    local s = {}
    local W = A.Watch
    local name = { herb = "Herbs", ore = "Mining" }
    local function row(id, kind) return { itemID = id, kind = kind } end
    local first = F.WatchThese(s, { row(1, "herb"), row(2, "herb"), row(3, "ore") }, function(k) return name[k] end)
    eq(first.added, 3, "three new items"); eq(table.concat(first.groups, ","), "Herbs,Mining", "two groups used")
    local herbs, mining = W.Find(s, "Herbs"), W.Find(s, "Mining")
    eq(herbs ~= nil and mining ~= nil and herbs ~= mining, true, "a group of each kind")
    eq(table.concat(W.Items(s, herbs), ","), "1,2", "herbs in the Herbs group"); eq(table.concat(W.Items(s, mining), ","), "3", "ore in Mining")
    eq(#W.Groups(s), 3, "Ungrouped and the two kinds")
    -- the player moves an item to another group and renames the case of a group: neither is undone nor duplicated
    local mine = W.Create(s, "My herbs")
    W.Move(s, 2, mine)
    s.watchGroups[2].name = "herbs"
    local again = F.WatchThese(s, { row(1, "herb"), row(2, "herb"), row(3, "ore"), row(4, "herb") }, function(k) return name[k] end)
    eq(again.added, 1, "only the new item is added"); eq(table.concat(again.groups, ","), "Herbs", "to the one group of its kind")
    eq(#W.Groups(s), 4, "no second group of a kind")
    eq(table.concat(W.Items(s, herbs), ","), "1,4", "the new herb joins the old group, found by name whatever its case")
    eq(W.GroupOf(s, 2), mine, "an item you moved stays in your group")
    local none = F.WatchThese(s, { row(1, "herb"), row(3, "ore") }, function(k) return name[k] end)
    eq(none.added, 0, "nothing new: nothing added"); eq(#none.groups, 0, "and no group named")
    -- an item that is watched in Ungrouped stays there
    W.Add(s, 7)
    F.WatchThese(s, { row(7, "ore") }, function(k) return name[k] end)
    eq(W.GroupOf(s, 7), W.UNGROUPED, "an item already on the watchlist is not moved")
  end
end

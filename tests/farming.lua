-- Tests for FAL-285 / FAL-71: the Farming tab's numbers (Ledger/Farming.lua). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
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

  -- ## skinning: what a skinned corpse gave goes to skins, its loot to looted; drops keep both
  do
    local function k(t, id, guid, gather, qty)
      return rec(t, id, { source = "mob", name = "Wolf", guid = guid, gather = gather or false, qty = qty })
    end
    local loot = { k(0, 1, "a"), k(1, 2, "a", "skin", 2), k(30, 1, "b"), k(31, 2, "b", "skin"), k(60, 1, "c"), k(90, 2, "d") }
    local wolf = F.Mobs(loot, {}, { price = price })[1]
    eq(wolf.kills, 4, "four corpses"); eq(wolf.skinned, 2, "two of them skinned")
    eq(wolf.skins[2].kills, 2, "skins: the item on both skinned corpses"); eq(wolf.skins[2].qty, 3, "skins: 2 + 1")
    near(wolf.skins[2].value, 3 * price(2), "skins: valued"); eq(wolf.skins[1], nil, "the loot is not a skin")
    eq(wolf.looted[1].kills, 3, "looted: item 1 on three corpses"); eq(wolf.looted[2].kills, 1, "looted: item 2 dropped once")
    eq(wolf.drops[2].kills, 3, "drops: item 2 from any corpse"); eq(wolf.drops[2].qty, 4, "drops: skinned and looted")
    near(wolf.value, 3 * price(1) + 4 * price(2), "the mob's value has both")
  end

  -- ## nodes: the herb and ore nodes of the loot by name, over the gathers (one loot window each) that gave them
  do
    local function n(t, id, name, guid, gather, qty)
      return rec(t, id, { source = "node", name = name, guid = guid, gather = gather or false, qty = qty })
    end
    local loot = {
      n(1000, 1, "Peacebloom", "p1", "herb"), n(1001, 2, "Peacebloom", "p1", "herb"), -- one gather, two items
      n(1010, 1, "Peacebloom", "p2", "herb", 2), -- the next node
      n(1100, 1, "Peacebloom", "p1", "herb"), -- the same node again, past the join: a gather of its own
      n(2000, 3, "Copper Vein", "c1", "ore"), n(2100, 3, "Copper Vein", "c2", "ore"), n(2101, 4, "Copper Vein", "c2", "ore"),
      n(3000, 1, "Shoal", "s1", "fish"), -- a node of another gather kind
      n(3100, 1, "Strange Weed", "w1", nil), -- no gather kind: not a gather
      rec(3200, 1, { source = "mob", name = "Wolf", guid = "m1", gather = "skin" }), -- a skin is no node
      rec(3300, 1, { source = "node", gather = "herb", guid = "x1" }), -- a node with no name
    }
    local nodes = F.Nodes(loot, { price = price })
    eq(#nodes, 2, "two nodes: the herb and the ore")
    local ore, herb = nodes[1], nodes[2]
    eq(ore.name, "Copper Vein", "best a gather first"); eq(ore.kind, "ore", "its kind")
    eq(ore.gathers, 2, "two gathers: the second has two items in one window")
    near(ore.value, 1000 + 1000 + 7, "value"); near(ore.perGather, (2007) / 2, "per gather")
    eq(ore.items[3].gathers, 2, "item 3 in both gathers"); eq(ore.items[3].qty, 2, "its quantity")
    eq(ore.items[4].gathers, 1, "item 4 in one gather"); near(ore.items[4].value, 7, "item 4's value")
    eq(herb.name, "Peacebloom", "the herb"); eq(herb.kind, "herb", "its kind")
    eq(herb.gathers, 3, "three gathers: a two-item window, another node, the first node again")
    near(herb.value, 100 + 50 + 200 + 100, "the value of all of them"); near(herb.perGather, 450 / 3, "per gather")
    eq(herb.items[1].gathers, 3, "item 1 in every gather"); eq(herb.items[1].qty, 4, "its quantity: 1 + 2 + 1")
    eq(herb.items[2].gathers, 1, "item 2 in one"); near(herb.items[2].value, 50, "item 2's value")
    eq(F.Nodes({}, {}) ~= nil and #F.Nodes({}, {}), 0, "no loot, no nodes")
    -- no price: the gathers still count
    eq(F.Nodes(loot)[1].perGather, 0, "without a price a gather is worth nothing")
    -- chat-only records (no GUID) of one place within the join are one gather, as Gathering counts them
    local chat = F.Nodes({ rec(10, 1, { source = "node", name = "Peacebloom" }), rec(11, 2, { source = "node", name = "Peacebloom" }) }, { price = price })
    eq(chat[1].gathers, 1, "one window")
  end

  -- ## your nodes: the same build as your mobs; a hover before the first build reads none
  do
    fresh(); local db = A.DB.Get()
    db.loot = {}
    for i = 1, 2 do
      db.loot[#db.loot + 1] = { t = NOW - 100 + i, char = "A", itemID = 2589, qty = 1, source = "node", sourceName = "Peacebloom",
        guid = "p" .. i, gather = "herb" }
    end
    A.Data.Changed()
    local queue = {}
    local realTimer, realCombat = C_Timer, InCombatLockdown
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    InCombatLockdown = function() return false end
    local node, built = F.OwnNode(db, "Peacebloom", time())
    eq(node, nil, "the first hover: nothing built yet"); eq(built, false, "and it says so"); eq(#queue, 1, "it asks for a build")
    queue[1]()
    node, built = F.OwnNode(db, "Peacebloom", time())
    eq(node and node.gathers, 2, "the hover reads the build"); eq(built, true, "built")
    node, built = F.OwnNode(db, "Briarthorn", time())
    eq(node, nil, "a node never gathered"); eq(built, true, "is known not to be there")
    C_Timer, InCombatLockdown = realTimer, realCombat
  end

  -- ## your mobs: a hover reads the last build and asks for a new one; the build runs on the next frame, in combat
  -- after it
  do
    fresh(); local db = A.DB.Get()
    local function kill(i) db.loot[#db.loot + 1] = { t = NOW - 100 + i, char = "A", itemID = 2589, qty = 1, source = "mob", sourceName = "Wolf", guid = "w" .. i } end
    db.loot = {}; kill(1); A.Data.Changed()
    local queue, combat, built = {}, true, 0
    local realTimer, realCombat = C_Timer, InCombatLockdown
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    InCombatLockdown = function() return combat end
    F.OnOwnBuilt(function() built = built + 1 end)
    local now = time()
    eq(F.OwnMob(db, "Wolf", now), nil, "the first hover: nothing built yet"); eq(#queue, 1, "it asks for a build")
    F.OwnMob(db, "Wolf", now); eq(#queue, 1, "one build asked for")
    queue[1]()
    eq(built, 0, "in combat the build waits"); eq(F.OwnMob(db, "Wolf", now), nil, "and the hover still reads none")
    eq(#queue, 1, "no new ask while it waits")
    combat = false; A.Events.Dispatch("PLAYER_REGEN_ENABLED")
    eq(built, 1, "out of combat it builds")
    now = time()
    local wolf = F.OwnMob(db, "Wolf", now)
    eq(wolf and wolf.kills, 1, "the hover reads the build"); eq(#queue, 1, "a fresh build asks for none")
    kill(2); A.Data.Changed()
    eq(F.OwnMob(db, "Wolf", now).kills, 1, "new loot: the last build within OWN_TTL"); eq(#queue, 1, "no ask yet")
    eq(F.OwnMob(db, "Wolf", now + F.OWN_TTL).kills, 1, "past OWN_TTL the hover still reads the last build")
    eq(#queue, 2, "and asks for a new one")
    queue[2]()
    eq(F.OwnMob(db, "Wolf", time()).kills, 2, "the next hover reads the new kill")
    C_Timer, InCombatLockdown = realTimer, realCombat
  end

  -- ## the mob and node tooltips price an item at Auctionator's price from the last scan, not after the AH cut: Tin Ore
  -- scanned at 2s 45c is Per gather 2s 45c on one ore a gather, its drop row too; with no scan price the Market value,
  -- then the vendor price; the Farming pages' Pricer stays after the cut
  do
    local TIN, ORE_NODE = 2771, "Tin Vein"
    local M, H = A.Market, A.History
    local realCurrent, realValueOf, realVendor = M.CurrentPrice, M.ValueOf, H.VendorPrice
    local scan, median, vendor = {}, {}, {}
    M.CurrentPrice = function(key) return scan[tostring(key)] end
    M.ValueOf = function(key) return { value = median[tostring(key)] } end
    H.VendorPrice = function(id) return vendor[id] end
    local realTimer, realCombat = C_Timer, InCombatLockdown
    C_Timer, InCombatLockdown = nil, nil
    local function setup(s, m, v)
      scan, median, vendor = s, m, v
      fresh(); local db = A.DB.Get()
      db.loot = {
        { t = NOW - 90, char = "A", itemID = TIN, qty = 1, source = "node", sourceName = ORE_NODE, guid = "t1", gather = "ore" },
        { t = NOW - 80, char = "A", itemID = TIN, qty = 1, source = "mob", sourceName = "Miner", guid = "m1" },
      }
      A.Data.Changed()
      return db, time()
    end
    local db, now = setup({ [tostring(TIN)] = 245 }, { [tostring(TIN)] = 200 }, { [TIN] = 50 })
    local node = F.OwnNode(db, ORE_NODE, now)
    eq(node and node.perGather, 245, "Per gather: one ore at the scan price, not the Market value 200 less the cut (190)")
    eq(node and node.items[TIN].value, 245, "its drop row")
    local miner = F.OwnMob(db, "Miner", now)
    eq(miner and miner.perKill, 245, "a mob's drop row at the scan price too"); eq(miner and miner.looted[TIN].value, 245, "its drop value")
    eq(F.Pricer(db, now)(TIN), 190, "the Farming pages' Pricer stays after the cut")
    db, now = setup({}, { [tostring(TIN)] = 200 }, { [TIN] = 50 })
    eq(F.OwnNode(db, ORE_NODE, now).perGather, 200, "no scan price: the Market value, before the cut")
    db, now = setup({}, {}, { [TIN] = 50 })
    eq(F.OwnNode(db, ORE_NODE, now).perGather, 50, "no AH value at all: the vendor price")
    eq(F.OwnMob(db, "Miner", now).perKill, 50, "a mob's drop too")
    db, now = setup({}, {}, {})
    eq(F.OwnNode(db, ORE_NODE, now).perGather, 0, "nothing priced: 0")
    M.CurrentPrice, M.ValueOf, H.VendorPrice = realCurrent, realValueOf, realVendor
    C_Timer, InCombatLockdown = realTimer, realCombat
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

  -- ## Confidence (FAL-454): the weakest of history, volatility, demand and the market checks; trend on the rows
  do
    local T, DM = A.Trust, A.DealMath
    local ok = { { check = "history", status = "ok", text = "h" }, { check = "pushed", status = "ok", text = "p" },
      { check = "trend", status = "ok", text = "Trend: +2% over 7 days." }, { check = "flood", status = "ok", text = "f" },
      { check = "fresh", status = "ok", text = "n" } }
    local function info(o)
      local i = { days = 20, sigma = 0.05, demand = 10, change = 0.02, checks = ok }
      for k, v in pairs(o or {}) do i[k] = v end
      if o and o.sigma == false then i.sigma = nil end
      if o and o.demand == false then i.demand = nil end
      if o and o.age == false then i.age = nil end
      return i
    end
    local function level(o) return (F.Confidence(info(o))) end
    local function check(name, status) return { { check = name, status = status, text = name } } end
    eq(level(), "high", "a long, steady, selling item with sound checks is high")
    local _, rank = F.Confidence(info())
    eq(rank, 3, "high is rank 3")
    eq(F.Confidence(nil), "low", "no read at all is low"); eq(select(2, F.Confidence(nil)), 1, "low is rank 1")
    -- history: Trust.HISTORY_GOOD days high, from Trust.SHORT_DAYS medium, under that low
    eq(level({ days = T.HISTORY_GOOD }), "high", "14 days of prices")
    eq(level({ days = T.HISTORY_GOOD - 1 }), "medium", "13 days")
    eq(level({ days = T.SHORT_DAYS }), "medium", "7 days")
    eq(level({ days = T.SHORT_DAYS - 1 }), "low", "6 days")
    -- volatility: up to CALM_SIGMA high, under DealMath.MAX_SIGMA medium, else low; unknown is low
    eq(level({ sigma = F.CALM_SIGMA }), "high", "a calm price")
    eq(level({ sigma = F.CALM_SIGMA + 0.01 }), "medium", "a swinging price")
    eq(level({ sigma = DM.MAX_SIGMA - 0.01 }), "medium", "just under the volatile limit")
    eq(level({ sigma = DM.MAX_SIGMA }), "low", "a volatile price")
    eq(level({ sigma = false }), "low", "no volatility read")
    -- demand
    eq(level({ demand = F.DEMAND_HIGH }), "high", "5 a day"); eq(level({ demand = F.DEMAND_HIGH - 0.1 }), "medium", "just under 5 a day")
    eq(level({ demand = F.DEMAND_MEDIUM }), "medium", "1 a day"); eq(level({ demand = F.DEMAND_MEDIUM - 0.1 }), "low", "under 1 a day")
    eq(level({ demand = false }), "low", "no demand read")
    -- the market checks: a pushed-up price or a supply flood is low; a warning, stale prices or a fast fall medium
    eq(level({ checks = check("pushed", "bad") }), "low", "a pushed-up price")
    eq(level({ checks = check("flood", "bad") }), "low", "a supply flood")
    eq(level({ checks = check("flood", "warn") }), "medium", "a supply warning")
    eq(level({ checks = check("fresh", "warn") }), "high", "hours since the last scan are a note, not a cap: only DealMath's age caps")
    eq(level({ age = DM.MAX_AGE }), "high", "prices at the age limit"); eq(level({ age = DM.MAX_AGE + 1 }), "medium", "older prices cap at medium")
    eq(level({ age = false }), "high", "an unknown age costs nothing")
    eq(level({ checks = check("trend", "bad") }), "medium", "a fast fall is shown in the trend, and caps at medium")
    eq(level({ checks = check("trend", "warn") }), "medium", "a falling price")
    eq(level({ checks = check("pushed", "unknown") }), "high", "a check without data costs nothing: history says the rest")
    eq(level({ checks = check("history", "bad") }), "high", "the history check is not counted twice: the days are")
    eq(level({ days = 5, sigma = 0.3 }), "low", "the weakest factor wins")

    -- the reasons: the days, the volatility and what sells, then the checks that are not fine, and the trend always
    local why = F.Why(info({ days = 9, sigma = 0.6, demand = 2.5, checks = { ok[2], ok[3], { check = "flood", status = "bad", text = "Supply flood: x" },
      { check = "fresh", status = "unknown", text = "no prices" } } }))
    local texts, statuses = {}, {}
    for i, r in ipairs(why) do texts[i], statuses[i] = r.text, r.status end
    eq(#why, 5, "days, volatility, demand, trend and the flood: not the ok pushed check or the unknown fresh one")
    eq(texts[1], "9 of the last 30 days have a price.", "days of history"); eq(statuses[1], "warn", "9 days is a warning")
    eq(texts[2]:find("Volatile price", 1, true) ~= nil and texts[2]:find("60%", 1, true) ~= nil, true, "volatility: " .. texts[2]); eq(statuses[2], "bad", "and bad")
    eq(texts[3], "Sells slowly: 2.5 a day.", "demand"); eq(statuses[3], "warn", "a slow seller is a warning")
    eq(texts[4], "Trend: +2% over 7 days.", "the trend is always listed"); eq(statuses[4], "ok", "ok")
    eq(texts[5], "Supply flood: x", "a check that is not fine is listed"); eq(statuses[5], "bad", "as bad")
    -- the age of the prices is a note: ok within DealMath's limit, a warning past it
    local function freshLine(age)
      for _, r in ipairs(F.Why(info({ age = age, checks = { { check = "fresh", status = "warn", text = "Stale prices: newest is 9 hours old." } } }))) do
        if r.text:find("Stale prices", 1, true) then return r.status end
      end
    end
    eq(freshLine(1), "ok", "9 hours old is a note"); eq(freshLine(DM.MAX_AGE + 1), "warn", "past the age limit it is a warning")
    local nowhy = F.Why(nil)
    eq(#nowhy, 3, "no read: days, volatility and demand, each unknown or none")
    eq(nowhy[1].text, "0 of the last 30 days have a price.", "no days"); eq(nowhy[2].status, "bad", "no volatility is bad")
    eq(nowhy[3].text:find("unknown", 1, true) ~= nil, true, "no demand is unknown")

    -- from real price series: a steady 20-day series is high and flat, a slide shows as a falling trend
    local M = A.Market
    local day0, now = M.Day0(), NOW or time()
    local today = M.DayOf(now, day0)
    local function series(fn)
      local c = {}
      for i = 1, 20 do c[today - 20 + i] = { c = fn(i), a = 50 } end
      return c
    end
    local function read(candles, demand)
      local ctx = T.Build(candles, nil, now, day0)
      ctx.perDay = demand
      return { days = ctx.days, sigma = 0.05, demand = demand, change = ctx.change, checks = T.Valuation(ctx, true), ctx = ctx }
    end
    local steady = read(series(function() return 1000 end), 10)
    eq(F.Confidence(steady), "high", "a steady series")
    near(steady.change, 0, "no trend")
    local slide = read(series(function(i) return i <= 13 and 1300 or 1300 - (i - 13) * 100 end), 10)
    eq(slide.change < -0.25, true, "a slide of a quarter or more over 7 days: " .. tostring(slide.change))
    eq(F.Confidence(slide), "medium", "a falling price lowers the confidence to medium only: it has its own column")
    eq(read(series(function() return 1000 end), nil).days, 20, "twenty days read")
    -- statuses at grading time, the words only when a tooltip asks
    eq(steady.checks[1].text, nil, "a graded read carries no words")
    local texts = {}
    for _, r in ipairs(F.Why(slide)) do texts[#texts + 1] = r.text end
    eq(table.concat(texts, "\n"):find("Falling", 1, true) ~= nil, true, "Why builds the trend's words from the context: " .. table.concat(texts, " | "))
    eq(read({}, 10).change, nil, "no prices: no trend"); eq(F.Confidence(read({}, 10)), "low", "and low confidence")

    -- rows: Materials and What to gather carry the trend and confidence, and still rank by gold a day
    F.ResetKinds()
    local good, weak = info(), info({ days = 3, change = -0.1 })
    local function keysOf(list) local i = 0; return function() i = i + 1; return list[i] end end
    local classOf = function() return 7, 9 end
    local reads = 0
    local items = F.MaterialItems(keysOf({ "1", "2" }), classOf)
    local rows = F.Gatherables(items, { price = function() return 100 end,
      normal = function() return 100 end, demand = function(id) return id == 1 and 10 or 20 end,
      assess = function(id) reads = reads + 1; return id == 1 and good or weak end })
    eq(reads, 2, "one read per item")
    eq(#rows, 2, "a low-confidence row is not hidden"); eq(rows[1].itemID, 2, "and it still ranks by gold a day (the most gold first)")
    eq(rows[1].conf, "low", "its confidence"); eq(rows[1].confRank, 1, "its rank"); near(rows[1].trend, -0.1, "its trend")
    eq(rows[1].info, weak, "the read it was graded on, for the tooltip")
    eq(rows[2].conf, "high", "the other is high"); near(rows[2].trend, 0.02, "with its trend")
    rows = F.Gatherables(F.MaterialItems(keysOf({ "1" }), classOf), { price = function() return 100 end, normal = function() return 100 end })
    eq(rows[1].conf, "low", "no read at all: low"); eq(rows[1].trend, nil, "and no trend")
    local G = F.Gathering({ rec(0, 1, { guid = "a", zone = "Here" }), rec(1, 2, { guid = "b", zone = "Here" }) }, { price = price })
    local wt = F.WhatToGather(G, F.Scope(G, "Here"), { price = function() return 10 end, demand = function(id) return id == 1 and 1 or 9 end,
      assess = function(id) return id == 1 and good or weak end })
    eq(#wt.here, 2, "both items listed"); eq(wt.here[1].itemID, 2, "the one with the most gold a day first, low confidence or not")
    eq(wt.here[1].conf, "low", "its confidence"); near(wt.here[1].trend, -0.1, "its trend"); eq(wt.here[2].conf, "high", "the other's")
    -- only the rows kept are read: the elsewhere list is trimmed to F.ELSEWHERE before anything is assessed
    local recs = { rec(0, 1, { guid = "h", zone = "Here" }) }
    for i = 1, F.ELSEWHERE + 5 do recs[#recs + 1] = rec(i, 100 + i, { guid = "e" .. i, zone = "Far" }) end
    local G2 = F.Gathering(recs, { price = price })
    local read = {}
    local wt2 = F.WhatToGather(G2, F.Scope(G2, "Here"), { price = function(id) return id end, demand = function() return 1 end,
      assess = function(id) read[#read + 1] = id; return good end })
    eq(#wt2.elsewhere, F.ELSEWHERE, "trimmed"); eq(#read, 1 + F.ELSEWHERE, "one read per kept row, none for the trimmed ones")
    eq(wt2.elsewhere[1].itemID, 100 + F.ELSEWHERE + 5, "the best by gold a day kept")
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
    -- FAL-481: the groups it makes carry their kind and are found by it, whatever they are renamed to
    eq(s.watchGroups[2].kind, "herb", "the Herbs group is marked as the herb kind"); eq(s.watchGroups[3].kind, "ore", "and Mining as ore")
    eq(W.FindKind(s, "herb"), herbs, "found by the kind")
    s.watchGroups[2].name = "Flowers"
    local renamed = F.WatchThese(s, { row(5, "herb") }, function(k) return name[k] end)
    eq(renamed.added, 1, "a renamed default group still takes its kind's items"); eq(#W.Groups(s), 4, "and no second group of the kind is made")
    eq(table.concat(W.Items(s, herbs), ","), "1,4,5", "the new herb joined the renamed group")
    -- a group the player made with the kind's name, with no kind stored, is found by name and not marked
    local t = {}
    W.Create(t, "Cloth")
    F.WatchThese(t, { row(9, "cloth") }, function() return "Cloth" end)
    eq(#W.Groups(t), 2, "a player's group named like the kind is used, not duplicated"); eq(t.watchGroups[2].kind, nil, "and stays the player's")
    -- an item that is watched in Ungrouped stays there
    W.Add(s, 7)
    F.WatchThese(s, { row(7, "ore") }, function(k) return name[k] end)
    eq(W.GroupOf(s, 7), W.UNGROUPED, "an item already on the watchlist is not moved")
  end
end

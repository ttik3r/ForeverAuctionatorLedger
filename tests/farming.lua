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
    -- Drop finder and suggestions
    local names = { [1] = "Linen Cloth", [2] = "Wool Cloth", [3] = "Bone" }
    local function nameOf(id) return names[id] end
    local hits = F.DropFinder(mobs, "  CLOTH ", nameOf)
    eq(#hits, 1, "only the wolf dropped cloth"); eq(hits[1].n, 2, "on 2 of its kills"); eq(hits[1].m, 3, "of 3")
    near(hits[1].perKill, 250 / 3, "per kill: the matching drops over the kills")
    eq(#F.DropFinder(mobs, "", nameOf), 0, "no query: no rows"); eq(#F.DropFinder(mobs, "silk", nameOf), 0, "no match: no rows")
    local sug = F.Suggest(mobs, nameOf, 2)
    eq(sug[1], "Linen Cloth", "the item dropped on the most kills first"); eq(#sug, 2, "at most n")
    -- recipe drops of the mobs killed, by price x drop %
    local index = { Wolf = { { itemID = 4, pct = 10 } }, Ghoul = { { itemID = 3, pct = 0.5 } }, Bear = { { itemID = 1, pct = 50 } } }
    local rd = F.RecipeDrops(mobs, price, index)
    eq(#rd, 2, "only mobs you killed"); eq(rd[1].itemID, 3, "by gold per kill"); near(rd[1].perKill, 5, "1000 x 0.5%")
    eq(rd[2].n, 0, "never looted it yourself"); eq(rd[2].m, 3, "of the wolf's kills")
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
end

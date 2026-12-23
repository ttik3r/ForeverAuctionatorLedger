-- Farming (FAL-285, FAL-71): what your own loot says about gathering and about mobs, for the Farming tab
-- (UI/FarmingPage.lua). Pure over the loot records (db.loot and its archive, Ledger/Capture.lua) and the coin loot
-- (db.other kind "loot"); prices and names come in as functions, so it runs offline in tests.
--
-- Gathering: a gather is one node, fishing catch or chest: the loot records of one window (one source GUID, else the
-- same place within GATHER_JOIN seconds) whose items have a gather kind. A break of BREAK seconds or more between two
-- gathers of a character starts a new trip. A gather's time is the time since the gather before it in its trip (PAD
-- for a trip's first), so the time of a place is the sum over its gathers and gold per hour = value / time. Places
-- are zones, each split into its subzones (the game does not tell the node's name).
-- Mobs: a kill is one corpse looted (one source GUID). Coin looted from a mob with no item of the same mob within
-- COIN_JOIN seconds is a kill of its own. Per kill = (coin + the drops' value) / kills. Loot without a source GUID
-- (read from chat only) cannot be tied to a corpse and is left out of the mobs.
--
-- API
--   Gathering(loot, opts) -> G   opts: price(itemID, vk) -> copper a unit, kind (nil = every gather kind). G = {
--       gathers, secs, value, gph, best (the place of the most gold per hour with FEW gathers or more, or nil),
--       places = { place } by gold per hour, best first }; place = { zone, gathers, secs, value, gph, few, top (item id
--       of the most value), kinds (gather kind -> gathers), subs = { sub } by gold per hour }; sub = { zone, subzone,
--       kind (its most gathered kind), gathers, secs, value, gph, few, top }
--   Scope(G, zone, subzone) -> the detail of a place or one of its subzones (subzone nil = the whole zone): { gathers,
--       secs, value, gph, items = { { itemID, qty, value, each, share } } by value, trips = { { start, secs, gathers,
--       value, gph } } oldest first, best (the subzone of the most value, zone only), top, last (the last trip's start) }
--   WhatToGather(G, here, opts) -> { here = rows, elsewhere = rows }   rows { itemID, price, perDay, gold, trend, conf,
--       confRank, info } by gold a day: the items gathered in `here` (a Scope), then up to ELSEWHERE others gathered
--       anywhere. opts: price(itemID) -> copper a unit, demand(itemID) -> units the market takes a day (nil = unknown),
--       assess(itemID) -> info (see Confidence), which gives the row its trend, conf (level) and confRank
--   Mobs(loot, coins, opts) -> { mob } by gold per kill   coins: coin loot records { t, char, amount, source };
--       opts: price(itemID, vk). mob = { name, kills, coin, value, perKill, few, level (the newest recorded), zone (where
--       most of its loot was), inst (looted in an instance), drops = { [itemID] = { qty, kills, value } }, looted (the
--       same for the corpses' loot alone) and skins (for what skinning them gave, a record with gather "skin"), skinned
--       (corpses skinned), runs = { run } oldest first, secs (the runs' time), gph = (coin + value) per hour of it };
--       run = { start, secs, kills, value (the drops and the coin of its kills), gph }. A run is one character's kills of
--       the mob with no gap over BREAK seconds between two; its time is last - first + PAD, as a gathering trip's.
--   MobTotals(mobs) -> { value, coin, kills, secs, gph, best (the mob of the most gold per hour with FEW_KILLS kills or
--       more, or nil) }
--   Nodes(loot, opts) -> { node } by gold a gather: the herb and ore nodes of the loot (a record with source "node" and
--       a gather kind herb or ore) by name, over the gathers Gathering counts (one loot window each); opts.price as
--       Gathering's. node = { name, kind, gathers, value, perGather, items = { [itemID] = { qty, gathers (the gathers
--       that gave it), value } } }
--   Looted(mobs, query, nameOf) -> { { itemID, qty, value } } by value: the drops summed over the mobs, the ones whose
--       name holds query (when it is not empty)
--   ItemDrops(mobs, itemID) -> { { mob, n, m, rate, qty, value, perKill } } by rate: the mobs that dropped the item, on n
--       of their m kills, perKill = the item's value / m
--   Pricer(db, now) -> price(itemID, vk)   today's after-cut value of a unit: the AH value (Market.HeldValue), else the
--       vendor price, else 0; cached per item for the pricer's life
--   TooltipPricer(db, now) -> price(itemID, vk)   what the mob and node tooltips price a unit at, no AH cut: Auctionator's price
--       from the last scan (Market.CurrentPrice, the item's own version for a vk), else the Market value (Market.ValueOf),
--       else the vendor price, else 0; cached per item for the pricer's life
--   OwnItemDrops(db, itemID, now) -> ItemDrops of the mobs of all your loot, from the last build (empty before the
--       first); a stale build asks for a new one (see ownMobs)
--   OwnMob(db, name, now) -> the mob of that name in the last build of the mobs of all your loot, or nil
--   OwnNode(db, name, now) -> the node of that name in the same build, or nil; then whether a build was read at all (a
--       nil with false is "not built yet", with true "no such node")
--   OnOwnBuilt(fn)         fn() after each build of the mobs of all your loot (the tooltip still open shows it)
--   RecipeDrops(mobs, price, static) -> { { itemID, mob, pct, price, perKill, n, m } } by gold per kill: recipe drops
--       (Data/RecipeSources.lua) of the mobs you killed, perKill = price x pct / 100; n of m kills dropped it for you
--   MaterialKind(classID, subClassID) -> "herb" | "ore" | "skin" | "cloth" | "fish" | "elemental" | nil   the Trade Goods
--       subclass of an item (herbs; ore, stone and bars; leather, hides and scales; cloth and bolts; raw fish and meat;
--       elemental essences), nil for any other item
--   Confidence(info) -> "high" | "medium" | "low", rank (3 | 2 | 1)   how far a gold-a-day figure can be believed, from
--       info = { days (days with a price in the last Trust.LONG_DAYS), sigma (DealMath's robust volatility), demand
--       (units sold a day), age (days since the newest price, DealMath), change (the 7-day price change as a fraction,
--       Trust's trend), checks (Trust.Valuation, quiet), ctx (what Why builds the checks' words from) }, nil = low.
--       The weakest of: history (days: high from Trust.HISTORY_GOOD, medium from Trust.SHORT_DAYS, else low), volatility
--       (sigma: high up to CALM_SIGMA, medium under DealMath.MAX_SIGMA, else low; unknown = low), demand (high from
--       DEMAND_HIGH a day, medium from DEMAND_MEDIUM, else low; unknown = low), and the market checks of Trust.Valuation
--       (pushed up or a supply flood = low; a warning or a fast fall = at most medium). Prices older than DealMath.MAX_AGE
--       days cap it at medium; the hours since the last scan (the Trust fresh check) are a note in Why, not a cap.
--   Why(info) -> { { status = "ok" | "warn" | "bad", text } }   the reasons behind it, for the row's tooltip, built when
--       asked: the days of history, the volatility, what sells a day, the age of the prices, then the Trust checks that
--       are not fine (and the trend)
--   MaterialItems(keys, classOf, yieldEvery) -> { { itemID, kind } }   the plain item ids (a key of digits) among the price
--       database's keys (an iterator, as History.Keys) that are materials. classOf(itemID) -> classID, subClassID (the
--       client's static item data). yieldEvery: inside a coroutine, yields after that many keys, so a caller can spread
--       the walk over frames. The kind of an item is asked once per session.
--   Gatherables(items, opts) -> { { itemID, kind, price, normal, vs, day, demand, gold, trend, conf, confRank, info } } by gold a day: the MaterialItems
--       that have a price or a normal, their rows filled in place (the list is built again at every pricing). opts:
--       price(itemID) -> copper now, normal(itemID) -> the market value, afterCut(copper) -> copper (default as is),
--       change(itemID) -> the 24h change in percent, demand(itemID) -> units sold a day, assess(itemID) -> info (see
--       Confidence; trend = info.change, the 7-day change as a fraction; read again at every pricing, so memoise it).
--       vs = price / normal - 1, gold = the normal price after the cut x demand (0 without a demand)
--   WatchThese(settings, rows, groupName) -> { added, groups = { name, ... } }   puts the rows' items on the Market
--       watchlist (Ledger/Watch.lua), each into the group of its kind (found by its stored kind, then by the name
--       groupName(kind) gives, else created with that name and kind: never two groups of one name); an item that is already watched anywhere stays where it is
local A = FAL
local L = A.L
local F = {}
A.Farming = F

F.BREAK = 15 * 60     -- seconds without a gather that end a trip
F.PAD = 60            -- seconds counted for a trip's first gather
F.GATHER_JOIN = 5     -- seconds: records of one place without a source GUID join one gather
F.COIN_JOIN = 5       -- seconds: coin and items of the same mob looted this close are one corpse
F.FEW_GATHERS = 10    -- a place with fewer gathers is flagged and cannot be the best place
F.FEW_KILLS = 20      -- a mob with fewer kills is faded and flagged
F.ELSEWHERE = 4       -- What to gather: items from other places listed under this place's own
F.CALM_SIGMA = 0.15   -- confidence: volatility (DealMath sigma) up to this is a steady price
F.DEMAND_HIGH = 5     -- confidence: units sold a day from which the demand is good
F.DEMAND_MEDIUM = 1   -- and from which it is slow but there (under it: little)
F.KINDS = { "herb", "ore", "skin", "cloth", "fish", "chest" }

local function gph(value, secs) return secs > 0 and value * 3600 / secs or 0 end
local function byGph(a, b)
  if a.gph ~= b.gph then return a.gph > b.gph end
  return (a.subzone or a.zone or "") < (b.subzone or b.zone or "")
end
local function topOf(items)
  local top, best
  for id, e in pairs(items) do
    if not best or e.value > best or (e.value == best and id < top) then top, best = id, e.value end
  end
  return top
end
local function addItem(items, id, qty, value)
  local e = items[id]
  if not e then e = { qty = 0, value = 0 }; items[id] = e end
  e.qty, e.value = e.qty + qty, e.value + value
end

-- The gathers of the loot (time order), each { t, char, zone, subzone, kind, secs, trip, value, items, name }; name is the
-- node's own (loot source "node"), nil for any other source.
local function gathers(loot, price, kind)
  local out, state = {}, {}
  for _, r in ipairs(loot or {}) do
    local t = r.t
    if r.gather and (not kind or r.gather == kind) and type(r.itemID) == "number" and type(t) == "number" then
      local c = r.char or ""
      local st = state[c]
      if not st then st = {}; state[c] = st end
      local key = r.guid or ((r.zone or "") .. "\0" .. (r.subzone or ""))
      local g = st.g
      if not (g and g.key == key and t - g.last <= F.GATHER_JOIN) then
        local trip
        if st.trip and t - st.t < F.BREAK then trip = st.trip else trip = { start = t } end
        g = { key = key, t = t, last = t, char = c, zone = r.zone or "", subzone = r.subzone or "", kind = r.gather,
          secs = trip == st.trip and (t - st.t) or F.PAD, trip = trip, value = 0, items = {} }
        st.g, st.trip, st.t = g, trip, t
        out[#out + 1] = g
      end
      g.last = t
      if not g.name and r.source == "node" and type(r.sourceName) == "string" then g.name = r.sourceName end
      local qty = type(r.qty) == "number" and r.qty or 1
      local v = qty * (price(r.itemID, r.vk) or 0)
      g.value = g.value + v
      addItem(g.items, r.itemID, qty, v)
    end
  end
  return out
end

local function newPlace(zone, subzone)
  return { zone = zone, subzone = subzone, gathers = 0, secs = 0, value = 0, items = {}, kinds = {}, list = {} }
end
local function addGather(p, g)
  p.gathers, p.secs, p.value = p.gathers + 1, p.secs + g.secs, p.value + g.value
  p.kinds[g.kind] = (p.kinds[g.kind] or 0) + 1
  for id, e in pairs(g.items) do addItem(p.items, id, e.qty, e.value) end
  p.list[#p.list + 1] = g
end
local function finish(p)
  p.gph, p.few, p.top = gph(p.value, p.secs), p.gathers < F.FEW_GATHERS, topOf(p.items)
  local kind, n = nil, 0
  for k, c in pairs(p.kinds) do if c > n or (c == n and k < kind) then kind, n = k, c end end
  p.kind = kind
  return p
end

function F.Gathering(loot, opts)
  opts = opts or {}
  local price = opts.price or function() return 0 end
  local list = gathers(loot, price, opts.kind)
  local G = { gathers = 0, secs = 0, value = 0, places = {}, list = list }
  local byZone = {}
  for _, g in ipairs(list) do
    G.gathers, G.secs, G.value = G.gathers + 1, G.secs + g.secs, G.value + g.value
    local z = byZone[g.zone]
    if not z then z = newPlace(g.zone); z.bySub = {}; z.subs = {}; byZone[g.zone] = z; G.places[#G.places + 1] = z end
    addGather(z, g)
    local s = z.bySub[g.subzone]
    if not s then s = newPlace(g.zone, g.subzone); z.bySub[g.subzone] = s; z.subs[#z.subs + 1] = s end
    addGather(s, g)
  end
  G.gph = gph(G.value, G.secs)
  for _, z in ipairs(G.places) do
    finish(z)
    for _, s in ipairs(z.subs) do finish(s) end
    table.sort(z.subs, byGph)
    if not z.few and (not G.best or z.gph > G.best.gph) then G.best = z end
  end
  table.sort(G.places, byGph)
  return G
end

function F.Scope(G, zone, subzone)
  local z
  for _, p in ipairs(G.places) do if p.zone == zone then z = p end end
  if not z then return nil end
  local p = z
  if subzone then p = z.bySub[subzone] end
  if not p then return nil end
  local S = { gathers = p.gathers, secs = p.secs, value = p.value, gph = p.gph, top = p.top, items = {}, trips = {} }
  for id, e in pairs(p.items) do
    S.items[#S.items + 1] = { itemID = id, qty = e.qty, value = e.value, each = e.qty > 0 and e.value / e.qty or 0,
      share = p.value > 0 and e.value / p.value or 0 }
  end
  table.sort(S.items, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.itemID < b.itemID
  end)
  local at = {}
  for _, g in ipairs(p.list) do
    local tr = at[g.trip]
    if not tr then tr = { start = g.t, secs = 0, gathers = 0, value = 0 }; at[g.trip] = tr; S.trips[#S.trips + 1] = tr end
    tr.secs, tr.gathers, tr.value = tr.secs + g.secs, tr.gathers + 1, tr.value + g.value
  end
  for _, tr in ipairs(S.trips) do tr.gph = gph(tr.value, tr.secs) end
  S.last = #S.trips > 0 and S.trips[#S.trips].start or nil
  if not subzone then
    local best
    for _, s in ipairs(z.subs) do if not best or s.value > best.value then best = s end end
    S.best = best and best.subzone
  end
  return S
end

-- The herb and ore nodes of your loot by name, each over the gathers (the windows Gathering counts) of that name:
-- { name, kind (the one it was gathered as most), gathers, value, perGather = value / gathers,
--   items = { [itemID] = { qty, gathers (the gathers that gave it), value } } }, best a gather first (name breaks ties).
F.NODE_KINDS = { herb = true, ore = true }
function F.Nodes(loot, opts)
  local price = opts and opts.price or function() return 0 end
  local nodes, byName = {}, {}
  for _, g in ipairs(gathers(loot, price)) do
    if g.name and F.NODE_KINDS[g.kind] then
      local n = byName[g.name]
      if not n then
        n = { name = g.name, gathers = 0, value = 0, items = {}, kinds = {} }
        byName[g.name] = n
        nodes[#nodes + 1] = n
      end
      n.gathers, n.value = n.gathers + 1, n.value + g.value
      n.kinds[g.kind] = (n.kinds[g.kind] or 0) + 1
      for id, e in pairs(g.items) do
        local d = n.items[id]
        if not d then d = { qty = 0, gathers = 0, value = 0 }; n.items[id] = d end
        d.qty, d.gathers, d.value = d.qty + e.qty, d.gathers + 1, d.value + e.value
      end
    end
  end
  for _, n in ipairs(nodes) do
    n.perGather = n.value / n.gathers
    local kind, most
    for k, c in pairs(n.kinds) do if not most or c > most or (c == most and k < kind) then kind, most = k, c end end
    n.kind, n.kinds = kind, nil
  end
  table.sort(nodes, function(a, b)
    if a.perGather ~= b.perGather then return a.perGather > b.perGather end
    return a.name < b.name
  end)
  return nodes
end

function F.WhatToGather(G, here, opts)
  opts = opts or {}
  local price, demand = opts.price or function() return nil end, opts.demand or function() return nil end
  local assess = opts.assess
  local mine, seen = {}, {}
  for _, it in ipairs(here and here.items or {}) do mine[it.itemID] = true end
  local out = { here = {}, elsewhere = {} }
  local function row(id)
    local p, d = price(id), demand(id)
    return { itemID = id, price = p, perDay = d, gold = (p or 0) * (d or 0) }
  end
  for _, g in ipairs(G.list) do
    for id in pairs(g.items) do
      if not seen[id] then
        seen[id] = true
        local list = mine[id] and out.here or out.elsewhere
        list[#list + 1] = row(id)
      end
    end
  end
  local function sort(list)
    table.sort(list, function(a, b)
      if a.gold ~= b.gold then return a.gold > b.gold end
      return a.itemID < b.itemID
    end)
  end
  sort(out.here); sort(out.elsewhere)
  for i = #out.elsewhere, F.ELSEWHERE + 1, -1 do out.elsewhere[i] = nil end
  -- only the rows kept are read: the market read behind a confidence is the dear part
  for _, list in pairs(out) do
    for _, r in ipairs(list) do
      local info = assess and assess(r.itemID)
      r.info, r.trend = info, info and info.change
      r.conf, r.confRank = F.Confidence(info)
    end
  end
  return out
end

-- A mob's events of one character: the times of its kills (kt), and every value (items at their price, coin) with its
-- time (vt, vv), which land in the run the time falls in.
local function evOf(m, c)
  local ev = m.ev[c]
  if not ev then ev = { kt = {}, vt = {}, vv = {} }; m.ev[c] = ev end
  return ev
end

-- The runs of one character's events: kill times split at gaps over BREAK, then each value into the last run that
-- started at or before its time (binary search: O((n + v) log n)).
local function runsOf(ev)
  local kt, runs = ev.kt, {}
  table.sort(kt)
  for _, t in ipairs(kt) do
    local r = runs[#runs]
    if not r or t - r.last > F.BREAK then r = { start = t, last = t, kills = 0, value = 0 }; runs[#runs + 1] = r end
    r.last, r.kills = t, r.kills + 1
  end
  if #runs == 0 then return runs end -- a character that only looted corpses another one opened
  for i, t in ipairs(ev.vt) do
    local lo, hi = 1, #runs
    while lo < hi do
      local mid = math.floor((lo + hi + 1) / 2)
      if runs[mid].start <= t then lo = mid else hi = mid - 1 end
    end
    runs[lo].value = runs[lo].value + ev.vv[i]
  end
  return runs
end

-- One loot record into a mob's drops table; seen: the items already counted for this corpse in that table (a kill counts
-- once an item in each table: drops, and looted or skins).
local function addDrop(tbl, seen, id, qty, v)
  local d = tbl[id]
  if not d then d = { qty = 0, kills = 0, value = 0 }; tbl[id] = d end
  d.qty, d.value = d.qty + qty, d.value + v
  if not seen[id] then seen[id] = true; d.kills = d.kills + 1 end
end

function F.Mobs(loot, coins, opts)
  opts = opts or {}
  local price = opts.price or function() return 0 end
  local mobs, byName = {}, {}
  local function mobOf(name)
    local m = byName[name]
    if not m then
      m = { name = name, kills = 0, coin = 0, value = 0, drops = {}, looted = {}, skins = {}, skinned = 0, zones = {},
        corpses = {}, times = {}, ev = {} }
      byName[name] = m
      mobs[#mobs + 1] = m
    end
    return m
  end
  for _, r in ipairs(loot or {}) do
    if r.source == "mob" and type(r.sourceName) == "string" and r.guid and type(r.itemID) == "number" then
      local m = mobOf(r.sourceName)
      local c, t = r.char or "", r.t or 0
      local corpse = m.corpses[r.guid]
      if not corpse then corpse = { t = t, c = c }; m.corpses[r.guid] = corpse; m.kills = m.kills + 1
      elseif t < corpse.t then corpse.t = t end
      local times = m.times[c]
      if not times then times = {}; m.times[c] = times end
      times[#times + 1] = t
      local qty = type(r.qty) == "number" and r.qty or 1
      local v = qty * (price(r.itemID, r.vk) or 0)
      m.value = m.value + v
      local ev = evOf(m, c)
      ev.vt[#ev.vt + 1], ev.vv[#ev.vv + 1] = t, v
      addDrop(m.drops, corpse, r.itemID, qty, v)
      if r.gather == "skin" then
        if not corpse.s then corpse.s = {}; m.skinned = m.skinned + 1 end
        addDrop(m.skins, corpse.s, r.itemID, qty, v)
      else
        corpse.l = corpse.l or {}
        addDrop(m.looted, corpse.l, r.itemID, qty, v)
      end
      if r.zone then m.zones[r.zone] = (m.zones[r.zone] or 0) + 1 end
      if type(r.level) == "number" and (r.t or 0) >= (m.levelT or -1) then m.level, m.levelT = r.level, r.t or 0 end
      if r.inst then m.inst = true end
    end
  end
  -- coin: a corpse of its own unless items of the same mob were looted within COIN_JOIN seconds. Each character's
  -- item times are sorted once and each coin finds its nearest one by binary search: O((n + c) log n), so a long
  -- grind of one mob stays cheap.
  for _, m in ipairs(mobs) do
    for _, times in pairs(m.times) do table.sort(times) end
  end
  local function near(times, t)
    local lo, hi = 1, #times -- the first time at or after t - COIN_JOIN
    while lo <= hi do
      local mid = math.floor((lo + hi) / 2)
      if times[mid] < t - F.COIN_JOIN then lo = mid + 1 else hi = mid - 1 end
    end
    return times[lo] ~= nil and times[lo] <= t + F.COIN_JOIN
  end
  for _, r in ipairs(coins or {}) do
    local m = type(r.source) == "string" and byName[r.source] or nil
    if m and type(r.amount) == "number" and r.amount > 0 then
      m.coin = m.coin + r.amount
      local c, t = r.char or "", r.t or 0
      local times = m.times[c]
      local ev = evOf(m, c)
      ev.vt[#ev.vt + 1], ev.vv[#ev.vv + 1] = t, r.amount
      if not (times and near(times, t)) then
        m.kills = m.kills + 1
        ev.kt[#ev.kt + 1] = t
      end
    end
  end
  for _, m in ipairs(mobs) do
    m.perKill = m.kills > 0 and (m.coin + m.value) / m.kills or 0
    m.few = m.kills < F.FEW_KILLS
    for _, corpse in pairs(m.corpses) do
      local kt = evOf(m, corpse.c).kt
      kt[#kt + 1] = corpse.t
    end
    local runs, secs = {}, 0
    for char, ev in pairs(m.ev) do
      for _, r in ipairs(runsOf(ev)) do
        r.char = char
        r.secs = r.last - r.start + F.PAD
        r.gph, r.last = gph(r.value, r.secs), nil
        secs = secs + r.secs
        runs[#runs + 1] = r
      end
    end
    table.sort(runs, function(a, b)
      if a.start ~= b.start then return a.start < b.start end
      return a.secs < b.secs
    end)
    m.runs, m.secs, m.gph = runs, secs, gph(m.coin + m.value, secs)
    local zone, n = nil, 0
    for z, c in pairs(m.zones) do if c > n or (c == n and z < zone) then zone, n = z, c end end
    m.zone = zone
    m.corpses, m.times, m.ev, m.zones, m.levelT = nil, nil, nil, nil, nil
  end
  table.sort(mobs, function(a, b)
    if a.perKill ~= b.perKill then return a.perKill > b.perKill end
    return a.name < b.name
  end)
  return mobs
end

function F.MobTotals(mobs)
  local T = { value = 0, coin = 0, kills = 0, secs = 0 }
  for _, m in ipairs(mobs) do
    T.value, T.coin, T.kills, T.secs = T.value + m.value, T.coin + m.coin, T.kills + m.kills, T.secs + m.secs
    if m.kills >= F.FEW_KILLS and (not T.best or m.gph > T.best.gph) then T.best = m end
  end
  T.gph = gph(T.value + T.coin, T.secs)
  return T
end

function F.Looted(mobs, query, nameOf)
  query = type(query) == "string" and query:lower():match("^%s*(.-)%s*$") or ""
  local by, out = {}, {}
  for _, m in ipairs(mobs) do
    for id, d in pairs(m.drops) do
      local e = by[id]
      if not e then e = { itemID = id, qty = 0, value = 0 }; by[id] = e end
      e.qty, e.value = e.qty + d.qty, e.value + d.value
    end
  end
  for id, e in pairs(by) do
    local name = query ~= "" and nameOf(id)
    if query == "" or (type(name) == "string" and name:lower():find(query, 1, true)) then out[#out + 1] = e end
  end
  table.sort(out, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.itemID < b.itemID
  end)
  return out
end

function F.ItemDrops(mobs, itemID)
  local out = {}
  for _, m in ipairs(mobs) do
    local d = m.drops[itemID]
    if d and m.kills > 0 then
      out[#out + 1] = { mob = m, n = d.kills, m = m.kills, rate = d.kills / m.kills, qty = d.qty, value = d.value,
        perKill = d.value / m.kills }
    end
  end
  table.sort(out, function(a, b)
    if a.rate ~= b.rate then return a.rate > b.rate end
    return a.mob.name < b.mob.name
  end)
  return out
end

-- Today's after-cut value of a unit: the AH value (Market.HeldValue), else the vendor price (the Farming page and the Ledger
-- home price loot this way; the mob and node tooltips use TooltipPricer, before the cut).
function F.Pricer(db, now)
  local M, H = A.Market, A.History
  local cache = {}
  return function(itemID, vk)
    local key = vk and M.PriceKey(itemID, vk) or tostring(itemID)
    local v = cache[key]
    if v == nil then
      v = M.HeldValue(key, now, db) or (H and H.VendorPrice and H.VendorPrice(itemID)) or 0
      cache[key] = v
    end
    return v
  end
end

-- What the mob and node tooltips price a unit at, before the AH cut, so a line matches the price on the item's own
-- tooltip: Auctionator's price from the last scan, else the Market value, else the vendor price.
function F.TooltipPricer(db, now)
  local M, H = A.Market, A.History
  local cache = {}
  return function(itemID, vk)
    local key = vk and M.PriceKey(itemID, vk) or tostring(itemID)
    local v = cache[key]
    if v == nil then
      v = M.CurrentPrice(key)
      if not (v and v > 0) then v = M.ValueOf(key, now, db).value end
      if not (v and v > 0) then v = H and H.VendorPrice and H.VendorPrice(itemID) end
      v = v or 0
      cache[key] = v
    end
    return v
  end
end

-- The item tooltip's "Dropped by", the mob tooltip and the node tooltip: the mobs and the herb and ore nodes of all
-- your loot, priced by TooltipPricer (the Farming pages build their own, after the cut, with Pricer). Built from the
-- whole loot history, which is too slow for a hover: a hover reads the last build, and a stale one (another db,
-- OWN_MAX_AGE seconds old so the values follow the prices, or the loot changed and it is OWN_TTL seconds old, or the
-- ttl a caller passes: the nameplates pass OWN_MAX_AGE) asks for a new build on the next frame, or after combat when the
-- player is in combat.
F.OWN_TTL = 30
F.OWN_MAX_AGE = 300
local own, queued, combatDB
local builtFns = {}
-- fn() after each build; returns a function that takes fn off again.
function F.OnOwnBuilt(fn)
  builtFns[#builtFns + 1] = fn
  return function()
    for i = #builtFns, 1, -1 do if builtFns[i] == fn then table.remove(builtFns, i) end end
  end
end

local function buildOwn(db, now)
  queued = false
  if InCombatLockdown and InCombatLockdown() then combatDB = db; return end
  local coins = {}
  for _, r in ipairs(A.Archive.OtherList(db)) do
    if r.kind == "loot" then coins[#coins + 1] = r end
  end
  local loot, price = A.Archive.LootList(db), F.TooltipPricer(db, now)
  local mobs, byName = F.Mobs(loot, coins, { price = price }), {}
  for _, m in ipairs(mobs) do byName[m.name] = m end
  local nodes, byNode = F.Nodes(loot, { price = price }), {}
  for _, n in ipairs(nodes) do byNode[n.name] = n end
  own = { db = db, t = now, v = A.Data.version, mobs = mobs, byName = byName, byNode = byNode }
  for _, fn in ipairs(builtFns) do fn() end
end

local function ownMobs(db, now, ttl)
  local fresh = own and own.db == db and now >= own.t and now - own.t < F.OWN_MAX_AGE
    and (own.v == A.Data.version or now - own.t < (ttl or F.OWN_TTL))
  if not (fresh or queued or combatDB) then
    queued = true
    if C_Timer and C_Timer.After then C_Timer.After(0, function() buildOwn(db, time()) end) else buildOwn(db, now) end
  end
  return own and own.db == db and own or nil
end
A.Events.Register("PLAYER_REGEN_ENABLED", function()
  local db = combatDB
  if db then combatDB = nil; buildOwn(db, time()) end
end)

function F.OwnItemDrops(db, itemID, now)
  local o = ownMobs(db, now)
  return o and F.ItemDrops(o.mobs, itemID) or {}
end
function F.OwnMob(db, name, now, ttl)
  local o = ownMobs(db, now, ttl)
  return o and o.byName[name]
end
function F.OwnNode(db, name, now)
  local o = ownMobs(db, now)
  return o and o.byNode[name], o ~= nil
end

-- Recipe drops by mob name, built once from the static data: name -> { { itemID, pct } }. A drop seen in Forever with no
-- known chance (pct 0) is left out: it would price every kill at nothing.
local recipeIndex
local function recipesByMob()
  if recipeIndex then return recipeIndex end
  local RS = A.RecipeSources
  local D = RS and RS.Data()
  recipeIndex = {}
  if not D then return recipeIndex end
  for id in pairs(D.recipes) do
    local row = RS.Static(id)
    for _, e in ipairs(row and row.mobs or {}) do
      local npc = D.npcs[e[1]]
      local name = npc and npc[1]
      if name and e[2] > 0 then
        local l = recipeIndex[name]
        if not l then l = {}; recipeIndex[name] = l end
        l[#l + 1] = { itemID = id, pct = e[2] }
      end
    end
  end
  return recipeIndex
end

function F.RecipeDrops(mobs, price, index)
  index = index or recipesByMob()
  local out = {}
  for _, m in ipairs(mobs) do
    for _, e in ipairs(index[m.name] or {}) do
      local p = price(e.itemID)
      local d = m.drops[e.itemID]
      out[#out + 1] = { itemID = e.itemID, mob = m, pct = e.pct, price = p, perKill = (p or 0) * e.pct / 100,
        n = d and d.kills or 0, m = m.kills }
    end
  end
  table.sort(out, function(a, b)
    if a.perKill ~= b.perKill then return a.perKill > b.perKill end
    if a.itemID ~= b.itemID then return a.itemID < b.itemID end
    return a.mob.name < b.mob.name
  end)
  return out
end

-- ## Materials: every gatherable trade good the price database knows --------------------------------------------------

F.MATERIAL_KINDS = { "herb", "ore", "skin", "cloth", "fish", "elemental" }

-- Trade Goods and its subclasses as the client numbers them (Enum when it has them): Cloth 5, Leather 6, Metal & Stone 7,
-- Meat (Cooking) 8, Herb 9, Elemental 10. Raw fish is Meat; cooked food is a consumable and not a material.
local goodsClass, subKinds
local function tradeGoods()
  if goodsClass then return goodsClass, subKinds end
  local class, sub = Enum and Enum.ItemClass, (Enum and Enum.ItemTradeGoodsSubclass) or {}
  goodsClass = (class and class.Tradegoods) or 7
  subKinds = { [sub.Cloth or 5] = "cloth", [sub.Leather or 6] = "skin", [sub.MetalStone or 7] = "ore",
    [sub.Meat or sub.Cooking or 8] = "fish", [sub.Herb or 9] = "herb", [sub.Elemental or 10] = "elemental" }
  return goodsClass, subKinds
end

function F.MaterialKind(classID, subClassID)
  local goods, kinds = tradeGoods()
  if classID == goods then return kinds[subClassID] end
end

-- Kind by item id, false for an item that is none (the answer never changes), kept for the session: a price database
-- holds thousands of keys and each is asked about once. An item the client could not answer for stays unasked.
local kindOf = {}
function F.ResetKinds() goodsClass, subKinds, kindOf = nil, nil, {} end

-- ## Confidence: how far a value per day can be believed -----------------------------------------------------------

local RANKS = { "low", "medium", "high" }
local STATUS = { "bad", "warn", "ok" } -- by rank

local function daysRank(days)
  local T = A.Trust
  if days >= T.HISTORY_GOOD then return 3 end
  return days >= T.SHORT_DAYS and 2 or 1
end
local function sigmaRank(sigma)
  if not sigma then return 1 end
  if sigma <= F.CALM_SIGMA then return 3 end
  return sigma < A.DealMath.MAX_SIGMA and 2 or 1
end
local function demandRank(demand)
  if not demand then return 1 end
  if demand >= F.DEMAND_HIGH then return 3 end
  return demand >= F.DEMAND_MEDIUM and 2 or 1
end
-- A Trust.Valuation check: a pushed-up price or a supply flood is low; any other warning, or a fast fall, medium.
local function checkRank(c)
  if c.status == "bad" then return (c.check == "pushed" or c.check == "flood") and 1 or 2 end
  return c.status == "warn" and 2 or 3
end

function F.Confidence(info)
  if not info then return "low", 1 end
  local rank = math.min(daysRank(info.days or 0), sigmaRank(info.sigma), demandRank(info.demand))
  -- prices older than DealMath's limit cap it at medium; how many hours old they are is only a note (Why), not a cap:
  -- a scan every few hours is not required for a value a day
  if info.age and info.age > A.DealMath.MAX_AGE then rank = math.min(rank, 2) end
  for _, c in ipairs(info.checks or {}) do
    if c.check ~= "history" and c.check ~= "fresh" and rank > 1 then rank = math.min(rank, checkRank(c)) end
  end
  return RANKS[rank], rank
end

function F.Why(info)
  info = info or {}
  local out = {}
  local function add(rank, text) out[#out + 1] = { status = STATUS[rank], text = text } end
  local days = info.days or 0
  add(daysRank(days), L["%d of the last %d days have a price."]:format(days, A.Trust.LONG_DAYS))
  local sigma = info.sigma
  if not sigma then add(1, L["Volatility: unknown, no prices in the last %d days."]:format(A.DealMath.WINDOW))
  else
    local r, p = sigmaRank(sigma), string.format("%.0f%%", sigma * 100)
    add(r, (r == 3 and L["Steady price: it stays within about %s of its market value."] or r == 2 and L["Price swings: it moves about %s around its market value."]
      or L["Volatile price: it moves about %s around its market value."]):format(p))
  end
  local demand = info.demand
  if not demand then add(1, L["Sold a day: unknown, not enough listed-quantity history."])
  else
    local r = demandRank(demand)
    add(r, (r == 3 and L["Sells %.1f a day."] or r == 2 and L["Sells slowly: %.1f a day."] or L["Sells little: %.1f a day."]):format(demand))
  end
  -- the words of the checks are built here, when a tooltip asks: a graded list keeps only the context behind them
  local checks = info.ctx and A.Trust.Valuation(info.ctx) or info.checks or {}
  for _, c in ipairs(checks) do
    if c.check == "fresh" then
      if c.status ~= "unknown" then add(info.age and info.age > A.DealMath.MAX_AGE and 2 or 3, c.text) end
    elseif c.check ~= "history" and c.status ~= "unknown" and (c.check == "trend" or c.status ~= "ok") then
      add(checkRank(c), c.text)
    end
  end
  return out
end

local function byDay(a, b)
  if a.gold ~= b.gold then return a.gold > b.gold end
  local x, y = a.price or a.normal or 0, b.price or b.normal or 0
  if x ~= y then return x > y end
  return a.itemID < b.itemID
end
F.ByDay = byDay

function F.MaterialItems(keys, classOf, yieldEvery)
  local items, n = {}, 0
  for key in keys do
    n = n + 1
    if yieldEvery and n % yieldEvery == 0 then coroutine.yield() end
    local id = type(key) == "string" and key:find("^%d+$") and tonumber(key)
    if id then
      local kind = kindOf[id]
      if kind == nil then
        local class, sub = classOf(id)
        kind = F.MaterialKind(class, sub) or false
        if class ~= nil then kindOf[id] = kind end
      end
      if kind then items[#items + 1] = { itemID = id, kind = kind } end
    end
  end
  return items
end

function F.Gatherables(items, opts)
  local price, normal, afterCut, change, demand = opts.price, opts.normal, opts.afterCut, opts.change, opts.demand
  local assess = opts.assess
  local rows = {}
  for _, r in ipairs(items) do
    local id = r.itemID
    local p, n = price(id), normal(id)
    if p or n then
      local d = demand and demand(id)
      local worth = n and (afterCut and afterCut(n) or n) or 0
      r.price, r.normal, r.vs = p, n, (p and n and n > 0) and (p / n - 1) or nil
      r.day, r.demand, r.gold = change and change(id), d, worth * (d or 0)
      local info = assess and assess(id)
      r.info, r.trend = info, info and info.change
      r.conf, r.confRank = F.Confidence(info)
      rows[#rows + 1] = r
    end
  end
  table.sort(rows, byDay)
  return rows
end

function F.WatchThese(settings, rows, groupName)
  local W = A.Watch
  local out = { added = 0, groups = {} }
  local ids, seen = {}, {}
  for _, r in ipairs(rows) do
    local gid = ids[r.kind]
    if gid == nil then
      local name = groupName(r.kind)
      gid = W.FindKind(settings, r.kind) or W.Find(settings, name) or W.Create(settings, name, r.kind) or false
      ids[r.kind] = gid
    end
    if gid and not W.GroupOf(settings, r.itemID) then
      W.Add(settings, r.itemID, gid)
      out.added = out.added + 1
      if not seen[gid] then seen[gid] = true; out.groups[#out.groups + 1] = groupName(r.kind) end
    end
  end
  return out
end

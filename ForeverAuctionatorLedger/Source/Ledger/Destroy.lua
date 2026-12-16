-- Destroy value of an item: what milling or prospecting it is worth, from measured results
-- (db.destroys, recorded by Recorder/Destroy.lua) once there are enough casts, else from a small
-- static yield table, priced with Auctionator. Disenchanting is DEDeals.Yield's (ItemStats.Destroy
-- reads it); only its measured casts are tallied here. Pure Lua.
--
-- ALL YIELD DATA BELOW IS UNVERIFIED (written from memory, never checked in game on Forever, and
-- Forever may not offer Inscription or Jewelcrafting at all): every entry carries verify = true.
-- perUnit is the expected units of the output per single herb or ore (a mill or prospect uses 5),
-- an estimate, not a drop table. Replace with checked numbers before trusting the line.
local A = AHLedger
local D = {}
A.Destroy = D

D.UNVERIFIED = true

-- Output item ids (TO VERIFY): pigments from milling, gems from prospecting.
local ALABASTER, DUSKY, GOLDEN = 39151, 39334, 39338
local MALACHITE, TIGERSEYE, SHADOWGEM, LESSER_MOONSTONE, MOSS_AGATE = 774, 818, 1210, 1705, 1206
local JADE, CITRINE, AQUAMARINE, STAR_RUBY = 1529, 3864, 7909, 7910
local BLUE_SAPPHIRE, LARGE_OPAL, HUGE_EMERALD, AZEROTH_DIAMOND = 12361, 12799, 12364, 12800

-- [inputItemID] = { kind = "mill" | "prospect", name, out = { { id, perUnit } }, verify = true }
D.YIELDS = {
  -- Herbs -> pigments (Inscription)
  [2447] = { kind = "mill", name = "Peacebloom", out = { { ALABASTER, 0.5 } }, verify = true },
  [765]  = { kind = "mill", name = "Silverleaf", out = { { ALABASTER, 0.5 } }, verify = true },
  [2449] = { kind = "mill", name = "Earthroot", out = { { ALABASTER, 0.5 } }, verify = true },
  [785]  = { kind = "mill", name = "Mageroyal", out = { { DUSKY, 0.5 } }, verify = true },
  [2450] = { kind = "mill", name = "Briarthorn", out = { { DUSKY, 0.5 } }, verify = true },
  [2453] = { kind = "mill", name = "Bruiseweed", out = { { DUSKY, 0.5 } }, verify = true },
  [3357] = { kind = "mill", name = "Liferoot", out = { { GOLDEN, 0.5 } }, verify = true },
  [3818] = { kind = "mill", name = "Fadeleaf", out = { { GOLDEN, 0.5 } }, verify = true },
  [3821] = { kind = "mill", name = "Goldthorn", out = { { GOLDEN, 0.5 } }, verify = true },
  -- Ores -> gems (Jewelcrafting)
  [2770]  = { kind = "prospect", name = "Copper Ore",
    out = { { MALACHITE, 0.12 }, { TIGERSEYE, 0.12 }, { SHADOWGEM, 0.06 } }, verify = true },
  [2771]  = { kind = "prospect", name = "Tin Ore",
    out = { { MALACHITE, 0.08 }, { TIGERSEYE, 0.08 }, { SHADOWGEM, 0.08 }, { LESSER_MOONSTONE, 0.05 }, { MOSS_AGATE, 0.05 } }, verify = true },
  [2772]  = { kind = "prospect", name = "Iron Ore",
    out = { { MOSS_AGATE, 0.1 }, { LESSER_MOONSTONE, 0.1 }, { JADE, 0.08 }, { CITRINE, 0.04 } }, verify = true },
  [3858]  = { kind = "prospect", name = "Mithril Ore",
    out = { { CITRINE, 0.1 }, { JADE, 0.1 }, { AQUAMARINE, 0.08 }, { STAR_RUBY, 0.05 } }, verify = true },
  [10620] = { kind = "prospect", name = "Thorium Ore",
    out = { { STAR_RUBY, 0.1 }, { BLUE_SAPPHIRE, 0.05 }, { LARGE_OPAL, 0.05 }, { HUGE_EMERALD, 0.05 }, { AZEROTH_DIAMOND, 0.01 } }, verify = true },
}

-- ## Measured results ---------------------------------------------------------------------------
-- db.destroys = { {t, method = "de"|"mill"|"prospect", srcItemID, srcQty, results = { {itemID, qty} },
--                  q = quality?, il = item level?, char?, v? } }. Mill and prospect aggregate per source item,
-- disenchant per (quality, item level band). char: the character who cast it; v: what the results were worth
-- then (Σ after-cut fair price at the faction AH; absent when none had a price). Records from before FAL-490
-- have neither. A cast is kept for a year (D.YEAR); older casts stay while they are among the last KEEP of their key.
local U = A.Util

D.MIN_CASTS = 5   -- measured yields replace the table from this many casts on
D.KEEP = 200      -- casts kept per source key once they are over a year old
D.YEAR = 365 * 86400 -- casts this recent are all kept (the Disenchanting helper's history)
D.BAND = 5        -- item level band width for disenchanting
D.LINK_WINDOW = 5 -- seconds from a successful cast to the loot window that belongs to it
D.METHODS = { de = true, mill = true, prospect = true }
D.SPELLS = { [13262] = "de", [51005] = "mill", [31252] = "prospect" } -- Disenchant, Milling, Prospecting
D.BATCH = { de = 1, mill = 5, prospect = 5 }

-- Method of a cast: by spell id, else by spell name (nameOf(id) -> localized name, when given).
function D.MethodOf(spellID, spellName, nameOf)
  if type(spellID) == "number" and D.SPELLS[spellID] then return D.SPELLS[spellID] end
  spellName = U.ReadableString(spellName, "destroy spell name")
  if spellName and type(nameOf) == "function" then
    for id, m in pairs(D.SPELLS) do
      local ok, n = pcall(nameOf, id)
      if ok and n == spellName then return m end
    end
  end
end

-- Aggregation key: "mill:<itemID>", "prospect:<itemID>", "de:<quality>:<ilvl band>"; nil without the data.
function D.KeyOf(method, srcItemID, quality, ilvl)
  if method == "de" then
    if type(quality) ~= "number" or type(ilvl) ~= "number" then return nil end
    return string.format("de:%d:%d", quality, math.floor(ilvl / D.BAND) * D.BAND)
  end
  if D.METHODS[method] and type(srcItemID) == "number" then return method .. ":" .. srcItemID end
end

local function recKey(r) return D.KeyOf(r.method, r.srcItemID, r.q, r.il) end

-- The fair price of a unit of item id at time t; an essence counts as the better of its two sizes (DEDeals.EssenceBest).
local function unitPrice(id, t)
  return (A.DEDeals.EssenceBest(id, 1, function(i) return A.Market.FairPrice(i, t) end))
end

-- What the results are worth at time t: Σ the after-cut fair price at the faction AH, floored; nil when none has a price.
local function worth(results, t)
  local M, v = A.Market, nil
  for _, e in ipairs(results) do
    local p = unitPrice(e[1], t)
    if p then v = (v or 0) + M.AfterCut(p * e[2], "faction") end
  end
  return v and math.floor(v) or nil
end

-- Appends a measured cast and prunes the key's old ones. results = { {itemID, qty} }. Returns the
-- record, or nil for invalid input.
function D.Record(db, t, method, srcItemID, srcQty, results, quality, ilvl)
  if type(db) ~= "table" or not D.METHODS[method] or type(srcItemID) ~= "number"
    or type(srcQty) ~= "number" or srcQty <= 0 or type(results) ~= "table" then return nil end
  local merged, list = {}, {}
  for _, e in ipairs(results) do
    if type(e[1]) == "number" and type(e[2]) == "number" and e[2] > 0 then
      if merged[e[1]] then merged[e[1]][2] = merged[e[1]][2] + e[2]
      else merged[e[1]] = { e[1], e[2] }; list[#list + 1] = merged[e[1]] end
    end
  end
  if #list == 0 then return nil end
  local ok, v = pcall(worth, list, t) -- the loot handler records this: a price lookup that raises leaves v out
  local rec = { t = t, method = method, srcItemID = srcItemID, srcQty = srcQty, results = list,
    char = U.Char(), v = ok and v or nil }
  if method == "de" then
    if type(quality) == "number" then rec.q = quality end
    if type(ilvl) == "number" then rec.il = ilvl end
  end
  db.destroys = db.destroys or {}
  table.insert(db.destroys, rec)
  D.Prune(db, recKey(rec), t)
  return rec
end

-- Keeps every cast of the last year before now (default time()) and, of older ones, those among the last KEEP of
-- their key (of every key when key is nil). Returns the count removed.
function D.Prune(db, key, now)
  local list = db.destroys
  if type(list) ~= "table" then return 0 end
  local from = (now or time()) - D.YEAR
  local seen, drop, n = {}, {}, 0
  for i = #list, 1, -1 do
    local r = list[i]
    local k = recKey(r) or "?"
    if key == nil or k == key then
      seen[k] = (seen[k] or 0) + 1
      if seen[k] > D.KEEP and not ((tonumber(r.t) or 0) >= from) then drop[i] = true; n = n + 1 end
    end
  end
  if n == 0 then return 0 end
  local out = {}
  for i, r in ipairs(list) do if not drop[i] then out[#out + 1] = r end end
  db.destroys = out
  return n
end

local function newTally() return { n = 0, units = 0, got = {}, casts = {}, lo = {}, hi = {} } end
local function tally(a, r)
  a.n = a.n + 1; a.units = a.units + r.srcQty
  for _, e in ipairs(r.results) do
    local id, q = e[1], e[2] / r.srcQty -- per unit of the source: the whole quantity for a disenchant
    a.got[id] = (a.got[id] or 0) + e[2]; a.casts[id] = (a.casts[id] or 0) + 1
    if not a.lo[id] or q < a.lo[id] then a.lo[id] = q end
    if not a.hi[id] or q > a.hi[id] then a.hi[id] = q end
  end
end
local function measured(a)
  if not a or a.n == 0 or a.units <= 0 then return nil end
  local per = {}
  for id, q in pairs(a.got) do per[id] = q / a.units end
  return { n = a.n, per = per, casts = a.casts, lo = a.lo, hi = a.hi }
end

-- Measured yield of a key: casts (n), units out per unit in ({ [itemID] = per }) and the casts that gave
-- each output ({ [itemID] = casts }), and the least and most of each output one cast gave per unit in (lo, hi: derived
-- from the casts kept, so older records need no migration); nil without casts. One pass over every cast: a caller that asks for
-- many keys uses MeasuredAll instead.
function D.Measured(db, key)
  if not key or type(db) ~= "table" then return nil end
  local a = newTally()
  for _, r in ipairs(db.destroys or {}) do
    if recKey(r) == key then tally(a, r) end
  end
  return measured(a)
end

-- Every key's measured yield from one pass over the casts: { [key] = what Measured(db, key) returns }.
function D.MeasuredAll(db)
  local tallies, out = {}, {}
  for _, r in ipairs(type(db) == "table" and db.destroys or {}) do
    local key = recKey(r)
    if key then
      local a = tallies[key]
      if not a then a = newTally(); tallies[key] = a end
      tally(a, r)
    end
  end
  for key, a in pairs(tallies) do out[key] = measured(a) end
  return out
end

-- MeasuredAll of the db, kept while db.destroys is the same list with the same length and last cast (a new
-- cast appends, a prune swaps the list), so no writer has to invalidate it. Read-only for callers.
local allMemo = setmetatable({}, { __mode = "k" })
local function measuredAllCached(db)
  local list = db.destroys or {}
  local n = #list
  local m = allMemo[db]
  if not m or m.list ~= list or m.n ~= n or m.last ~= list[n] then
    m = { list = list, n = n, last = list[n], all = D.MeasuredAll(db) }
    allMemo[db] = m
  end
  return m.all
end

D.MeasuredAllCached = measuredAllCached

-- ## Disenchant history (the Helpers tab's Disenchanting helper, FAL-490) -----------------------------------------

-- The disenchants since startT (nil: all) by char (nil: every character; a cast without char counts only there),
-- valued at the faction AH: { n, got, now, oldPriced, items = { [srcItemID] = { times, got } },
-- mats = { [itemID] = { qty, now } } }. got: what the results were worth then (v; 0 for a cast with char but no v,
-- none of its results priced then), or now for a cast recorded before char and v were (oldPriced counts those); now:
-- what the materials are worth today, Σ mats[].now. Kept while the
-- list, its length and last cast, the range, the character and the second are the same. Read-only for callers.
local historyMemo = setmetatable({}, { __mode = "k" })

-- The Worth now tile's colour: "green" or "red" when now is at least 1% of got above or below it, else nil (the same
-- number on screen reads as no change).
function D.WorthTone(got, now)
  if math.abs(now - got) < 0.01 * got or now == got then return nil end
  return now > got and "green" or "red"
end
function D.History(db, startT, char, now)
  now = now or time()
  local list = type(db) == "table" and db.destroys or {}
  local n = #list
  local m = historyMemo[db]
  if m and m.list == list and m.n == n and m.last == list[n] and m.startT == startT and m.char == char and m.now == now then
    return m.H
  end
  local M = A.Market
  local H = { n = 0, got = 0, now = 0, oldPriced = 0, items = {}, mats = {} }
  for _, r in ipairs(list) do
    if r.method == "de" and (not startT or (tonumber(r.t) or 0) >= startT) and (not char or r.char == char) then
      local got = r.v or (r.char and 0)
      if not got then
        got = worth(r.results, now) or 0
        H.oldPriced = H.oldPriced + 1
      end
      H.n, H.got = H.n + 1, H.got + got
      local it = H.items[r.srcItemID]
      if not it then it = { times = 0, got = 0 }; H.items[r.srcItemID] = it end
      it.times, it.got = it.times + 1, it.got + got
      for _, e in ipairs(r.results) do
        local mat = H.mats[e[1]]
        if not mat then mat = { qty = 0, now = 0 }; H.mats[e[1]] = mat end
        mat.qty = mat.qty + e[2]
      end
    end
  end
  for id, mat in pairs(H.mats) do
    local p = unitPrice(id, now)
    mat.now = p and math.floor(M.AfterCut(p * mat.qty, "faction")) or 0
    H.now = H.now + mat.now
  end
  if type(db) == "table" then
    historyMemo[db] = { list = list, n = n, last = list[n], startT = startT, char = char, now = now, H = H }
  end
  return H
end

-- ## Static table and value ------------------------------------------------------------------------

-- The yield entry for an item id, or nil.
function D.Lookup(itemID) return itemID and D.YIELDS[itemID] or nil end

-- Value of one unit of an input item: { kind, name, perUnit (copper), batch (units per mill or
-- prospect), outputs = { { id, per, price } }, unpriced (outputs without a price), verify,
-- measured (true from MIN_CASTS casts on), n (measured casts) }, or nil when there is neither a
-- measurement nor a table entry, or no output has a price. priceOf(itemID) -> copper | nil.
-- Measured yields replace the table at MIN_CASTS casts; below that they blend in by n / MIN_CASTS.
-- db is optional (the measured casts).
function D.Value(itemID, priceOf, db)
  local e = D.Lookup(itemID)
  local m, kind = nil, e and e.kind
  for _, k in ipairs(e and { e.kind } or { "mill", "prospect" }) do
    local key = db and D.KeyOf(k, itemID)
    local c = key and type(db) == "table" and measuredAllCached(db)[key]
    if c and (not m or c.n > m.n) then m, kind = c, k end
  end
  if not e and not m then return nil end
  local per, order = {}, {} -- output id -> units per input unit
  local w = m and math.min(m.n / D.MIN_CASTS, 1) or 0
  if e then for _, o in ipairs(e.out) do per[o[1]] = (1 - w) * o[2]; order[#order + 1] = o[1] end end
  if m then
    local ids = {}
    for id in pairs(m.per) do ids[#ids + 1] = id end
    table.sort(ids)
    for _, id in ipairs(ids) do
      if per[id] == nil then order[#order + 1] = id end
      per[id] = (per[id] or 0) + w * m.per[id]
    end
  end
  local measured = m ~= nil and m.n >= D.MIN_CASTS
  local R = { kind = kind, name = e and e.name or nil, perUnit = 0, unpriced = 0, outputs = {}, batch = D.BATCH[kind],
    verify = (not measured) and e and e.verify or nil, measured = measured, n = m and m.n or 0 }
  for _, id in ipairs(order) do
    local price = priceOf(id)
    R.outputs[#R.outputs + 1] = { id = id, per = per[id], price = price }
    if price and price > 0 then R.perUnit = R.perUnit + price * per[id] else R.unpriced = R.unpriced + 1 end
  end
  if R.perUnit <= 0 then return nil end
  R.perUnit = math.floor(R.perUnit)
  return R
end


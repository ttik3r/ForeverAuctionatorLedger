-- Flip detection: purchases matched oldest-first (FIFO) to later sales of the same item. A random-suffix version of
-- gear is an item of its own: a lot is resold as the same version only (rec.vk), never as another's or the plain item.
--   Lots     one per purchase record, matched by item id (item name when a record has no id and none
--            can be resolved), account-wide unless settings.flipsSameChar is on (then per character).
--   Flip     one sale taking units from one lot: qty, buy / sell unit, the AH cut recorded on the sale,
--            deposits lost on expired / cancelled relists of the item while the lot was open (shared
--            pro rata by units among the open lots), hold time, net profit and ROI % (net over buy cost
--            plus those deposits), buy AH -> sell AH when the records carry an `ah` field.
--   Open     bought units not sold yet, with age and unrealised P/L at market (market value minus the cut).
-- Sales with no earlier purchase are not flips (crafted or looted stock). Only purchases made at or
-- before the sale count. One pass over the events sorted by time; the matching of all history is
-- cached until the record counts or the settings change. Pure Lua, no frames.
local A = AHLedger
local U = A.Util
local Q = A.Query
local F = {}
A.Flips = F

local function round(x) return math.floor(x + 0.5) end

local function settingsOf(db) return (db and db.settings) or {} end

function F.SameChar(db) return settingsOf(db or A.DB.Get()).flipsSameChar == true end

-- ## Matching (all history) ----------------------------------------------------------------------

local RANK = { purchase = 1, failure = 2, sale = 3 }

-- Item key of a record: its version's key (rec.vk), else its id, else the item the other records carry for that name,
-- else the client's cache, else "n:<name>". names: { [name] = key } built from the records that have an id.
local function keyOf(r, names, memo)
  local id = r.itemID or U.ItemIDFromLink(r.link)
  if id then return r.vk or id end
  local name = r.itemName or U.NameFromLink(r.link)
  if not name then return nil end
  id = names[name]
  if id == nil then
    id = memo[name]
    if id == nil then
      id = A.Purchase and A.Purchase.IDForName and A.Purchase.IDForName(name) or false
      -- the client knows the item's own id by a version's name too: the name says which version it is
      if id then id = A.History.SuffixKey(id, name) or id end
      memo[name] = id
    end
  end
  return id or ("n:" .. name)
end

-- The item id a key stands for: the id itself, or the one inside a version's key ("gr:<id>:<suffix>").
local function idOfKey(key)
  if type(key) == "number" then return key end
  return type(key) == "string" and tonumber(key:match("^gr:(%d+):")) or nil
end

-- The version a key stands for (nil for an item id or a name).
local function vkOfKey(key) return type(key) == "string" and key:find("^gr:") and key or nil end

local function match(db, sameChar)
  db = A.Archive.View(db, nil)
  local names, memo, events = {}, {}, {}
  local function learn(list)
    for _, r in ipairs(list or {}) do
      local id = r.itemID or U.ItemIDFromLink(r.link)
      local name = r.itemName or U.NameFromLink(r.link)
      if id and name then names[name] = r.vk or id end
    end
  end
  learn(db.purchases); learn(db.sales); learn(db.failures)
  local function add(kind, list)
    for _, r in ipairs(list or {}) do
      if not Q.IsIgnored(r.char) then
        events[#events + 1] = { t = r.t or 0, rank = RANK[kind], id = r.id or 0, kind = kind, r = r }
      end
    end
  end
  add("purchase", db.purchases); add("failure", db.failures); add("sale", db.sales)
  table.sort(events, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    if a.rank ~= b.rank then return a.rank < b.rank end
    return a.id < b.id
  end)

  local R = { flips = {}, bySale = {}, byItem = {}, lots = {}, unmatchedQty = 0 }
  local groups = {} -- group key -> { head = index, lots = {} }
  for _, e in ipairs(events) do
    local r = e.r
    local key = keyOf(r, names, memo)
    if key then
      local gk = sameChar and (tostring(key) .. "|" .. tostring(r.char)) or key
      local g = groups[gk]
      if not g then g = { head = 1, lots = {}, remaining = 0 }; groups[gk] = g end
      if e.kind == "purchase" then
        local qty = r.qty or 0
        if qty > 0 then
          local lot = { rec = r, key = key, itemID = idOfKey(key), vk = vkOfKey(key),
            itemName = r.itemName or U.NameFromLink(r.link), link = r.link, qty = qty, rem = qty,
            unit = (r.price or 0) / qty, dep = 0, t = e.t, char = r.char,
            sold = 0, net = 0, holdSum = 0, depSold = 0 }
          g.lots[#g.lots + 1] = lot
          g.remaining = g.remaining + qty
          R.lots[#R.lots + 1] = lot
        end
      elseif e.kind == "failure" then
        local d = r.depositLost or 0
        if d > 0 and g.remaining > 0 then
          for i = g.head, #g.lots do
            local lot = g.lots[i]
            if lot.rem > 0 then lot.dep = lot.dep + d * lot.rem / g.remaining end
          end
        end
      else
        local qty = r.qty or 0
        if qty > 0 then
          local left, gross, cut = qty, r.gross or 0, r.cut or 0
          local agg = { qty = 0, net = 0, invested = 0, holdSum = 0 }
          while left > 0 and g.head <= #g.lots do
            local lot = g.lots[g.head]
            local take = math.min(left, lot.rem)
            local frac = take / qty
            local dep = lot.dep * take / lot.rem
            local cost = lot.unit * take
            local revenue = (gross - cut) * frac
            local net = revenue - cost - dep
            local invested = cost + dep
            local hold = math.max(0, e.t - lot.t)
            local f = { key = key, itemID = lot.itemID or idOfKey(key), vk = lot.vk,
              itemName = lot.itemName or r.itemName, link = lot.link or r.link, qty = take,
              buyUnit = round(lot.unit), sellUnit = round(gross / qty), cut = round(cut * frac),
              deposits = round(dep), cost = round(cost), revenue = round(revenue), hold = hold,
              net = round(net), roi = invested > 0 and net / invested * 100 or nil,
              buyT = lot.t, sellT = e.t, t = e.t, char = r.char, buyChar = lot.char, house = r.house,
              saleId = r.id, purchaseId = lot.rec.id, buyAH = lot.rec.ah, sellAH = r.ah, _rec = r }
            R.flips[#R.flips + 1] = f
            agg.qty = agg.qty + take; agg.net = agg.net + net; agg.invested = agg.invested + invested
            agg.holdSum = agg.holdSum + hold * take
            lot.dep = lot.dep - dep
            lot.rem = lot.rem - take
            lot.sold, lot.net, lot.holdSum, lot.depSold = lot.sold + take, lot.net + net, lot.holdSum + hold * take, lot.depSold + dep
            g.remaining = g.remaining - take
            left = left - take
            if lot.rem <= 0 then g.head = g.head + 1 end
          end
          if left > 0 then R.unmatchedQty = R.unmatchedQty + left end
          if agg.qty > 0 and r.id then
            R.bySale[r.id] = { qty = agg.qty, saleQty = qty, net = round(agg.net),
              roi = agg.invested > 0 and agg.net / agg.invested * 100 or nil, hold = agg.holdSum / agg.qty }
          end
        end
      end
    end
  end

  -- Per-item totals (all history, account-wide per the setting): for the tooltip and Sniper.
  for _, f in ipairs(R.flips) do
    local it = R.byItem[f.key]
    if not it then
      it = { key = f.key, itemID = f.itemID, vk = f.vk, itemName = f.itemName, link = f.link, flips = 0, qty = 0, profit = 0,
        invested = 0, roiSum = 0, roiN = 0, holdSum = 0, wins = 0 }
      R.byItem[f.key] = it
    end
    it.flips = it.flips + 1; it.qty = it.qty + f.qty; it.profit = it.profit + f.net
    it.invested = it.invested + f.cost + f.deposits
    it.holdSum = it.holdSum + f.hold * f.qty
    if f.roi then it.roiSum = it.roiSum + f.roi; it.roiN = it.roiN + 1 end
    if f.net > 0 then it.wins = it.wins + 1 end
  end
  for _, it in pairs(R.byItem) do
    it.avgROI = it.roiN > 0 and it.roiSum / it.roiN or nil
    it.roi = it.invested > 0 and it.profit / it.invested * 100 or nil
    it.avgHold = it.qty > 0 and it.holdSum / it.qty or nil
  end
  return R
end

local cache -- valid for one trade version (A.Data.tradeVersion), the db and the signature below

local function last(list) local r = list and list[#list]; return r and r.id or 0 end

local function signature(view, sameChar)
  local ig = settingsOf(A.DB.Get()).ignoredChars
  local parts = {}
  for c, on in pairs(ig or {}) do if on then parts[#parts + 1] = c end end
  table.sort(parts)
  return table.concat({ #(view.sales or {}), last(view.sales), #(view.purchases or {}), last(view.purchases),
    #(view.failures or {}), last(view.failures), tostring(sameChar), table.concat(parts, ",") }, "|")
end

-- The cached matching of all history for the db and the same-character setting.
local function matched(db, sameChar)
  local view = A.Archive.View(db, nil)
  local sig = signature(view, sameChar)
  local v = A.Data.tradeVersion
  if cache and cache.db == db and cache.v == v and cache.sig == sig then return cache.R end
  local R = match(db, sameChar)
  cache = { db = db, v = v, sig = sig, R = R }
  return R
end

-- The matching of all history (cached): { lots, flips, byItem (by the version's key, else the item id), bySale,
-- unmatchedQty }. A lot: { rec (the purchase record), key, itemID, vk (its version), itemName, link, qty, rem (units
-- still held), unit, dep (deposits lost
-- on the units still held), t, char, sold (units resold), net (realised net of those units), holdSum
-- (hold seconds x units resold), depSold (deposits lost on the resold units) }. For Ledger/Outcomes.
function F.Matched(db)
  db = db or A.DB.Get()
  return matched(db, F.SameChar(db))
end

-- ## Queries ---------------------------------------------------------------------------------------

-- Realised flip numbers of one item over all history: { flips, qty, profit, roi (profit over invested),
-- avgROI (mean of the flips' ROI), avgHold (seconds, per unit), wins } or nil when it was never flipped. vk: the
-- random-suffix version asked for (the plain item and each version are items of their own); nil: the plain item.
-- For the tooltip and the Sniper buy list.
local nameIndex = setmetatable({}, { __mode = "k" }) -- matching -> { [itemName] = item entry }, built on the first name miss

function F.ItemROI(itemID, name, db, vk)
  db = db or A.DB.Get()
  if not db then return nil end
  local R = matched(db, F.SameChar(db))
  local it = (vk and R.byItem[vk]) or (not vk and itemID and R.byItem[itemID]) or (name and R.byItem["n:" .. name])
  if not it and name then
    local idx = nameIndex[R]
    if not idx then
      idx = {}
      for _, v in pairs(R.byItem) do
        if v.itemName and idx[v.itemName] == nil then idx[v.itemName] = v end
      end
      nameIndex[R] = idx
    end
    it = idx[name]
  end
  if it and it.itemID and it.vk ~= vk then return nil end -- another version's (or the plain item's) entry of that name
  return it
end

-- Flip of a sale record by its id: { qty (units that were flips), saleQty, net, roi, hold } or nil.
function F.SaleFlip(saleId, db)
  db = db or A.DB.Get()
  if not (db and saleId) then return nil end
  return matched(db, F.SameChar(db)).bySale[saleId]
end

-- Market value per unit (copper) of an item id or a version's own price key (Market.PriceKey), nil when unknown.
-- opts.valueOf overrides (tests).
local function marketValue(key, now, opts)
  if opts and opts.valueOf then return opts.valueOf(key) end
  if not (key and A.Market and A.Market.ValueOf) then return nil end
  local ok, v = pcall(A.Market.ValueOf, tostring(key), now)
  return ok and v and v.value or nil
end

-- The record test for extra (realm, tag, search), compiled once per call: the search is lowered once.
local function passer(extra)
  if not extra then return function() return true end end
  local realm, tagMatch, search = extra.realm, extra.tagMatch, extra.search
  if search == "" then search = nil end
  if search then search = search:lower() end
  return function(rec)
    if not rec then return true end
    if realm and rec.house and Q.RealmOf(rec.house) ~= realm then return false end
    if tagMatch and not tagMatch(rec) then return false end
    if search and not (rec.itemName or ""):lower():find(search, 1, true) then return false end
    return true
  end
end

-- Flips, open positions and a summary.
--   range  key or { start, stop } as Query.Filter; flips are the ones SOLD in the range
--   char   nil = every character; else flips sold by it and positions bought by it
--   opts   { sameChar = bool (default: settings.flipsSameChar), extra = Query filter table (realm, tagMatch,
--            search), valueOf = fn(key) -> copper per unit (key: the item id, or a version's own price key) }
-- flips: newest sale first. open: oldest first, { itemID, vk (the version it was bought as), itemName, link, qty,
-- buyUnit, deposits, cost, t, age, char, value (unit, nil unknown), unrealised (nil unknown), priceKey (Market.PriceKey
-- of the lot's version: random-suffix gear is valued at its own version's price, else at the item id's) }.
function F.Compute(db, range, char, now, opts)
  opts = opts or {}
  now = now or time()
  local sameChar = opts.sameChar
  if sameChar == nil then sameChar = F.SameChar(db) end
  local R = matched(db, sameChar)
  local start, stop
  if type(range) == "table" then start, stop = range.start, range.stop else start = Q.RangeStart(range or "all", now) end

  local passes = passer(opts.extra)
  local IG = A.IgnoredItems -- an ignored item (Ledger/IgnoredItems.lua) is in no flip and no open position
  local flips, S = {}, { count = 0, qty = 0, profit = 0, invested = 0, wins = 0, losses = 0, roiSum = 0, roiN = 0, holdSum = 0 }
  local byItem, order = {}, {}
  for _, f in ipairs(R.flips) do
    if (not start or f.t >= start) and (not stop or f.t < stop) and (not char or f.char == char) and not IG.Is(db, f.itemID) and passes(f._rec) then
      flips[#flips + 1] = f
      S.count = S.count + 1; S.qty = S.qty + f.qty; S.profit = S.profit + f.net
      S.invested = S.invested + f.cost + f.deposits
      S.holdSum = S.holdSum + f.hold * f.qty
      if f.net > 0 then S.wins = S.wins + 1 elseif f.net < 0 then S.losses = S.losses + 1 end
      if f.roi then S.roiSum = S.roiSum + f.roi; S.roiN = S.roiN + 1 end
      local it = byItem[f.key]
      if not it then
        it = { key = f.key, itemID = f.itemID, vk = f.vk, itemName = f.itemName, link = f.link, flips = 0, qty = 0,
          profit = 0, invested = 0 }
        byItem[f.key] = it; order[#order + 1] = it
      end
      it.flips = it.flips + 1; it.qty = it.qty + f.qty; it.profit = it.profit + f.net
      it.invested = it.invested + f.cost + f.deposits
    end
  end
  table.sort(flips, function(a, b)
    if a.t ~= b.t then return a.t > b.t end
    return (a.saleId or 0) > (b.saleId or 0)
  end)
  S.winRate = S.count > 0 and S.wins / S.count or nil
  S.avgROI = S.roiN > 0 and S.roiSum / S.roiN or nil
  S.roi = S.invested > 0 and S.profit / S.invested * 100 or nil
  S.avgHold = S.qty > 0 and S.holdSum / S.qty or nil
  for _, it in ipairs(order) do it.roi = it.invested > 0 and it.profit / it.invested * 100 or nil end
  table.sort(order, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return tostring(a.key) < tostring(b.key)
  end)
  local best, worst, inBest = {}, {}, {}
  for i = 1, math.min(3, #order) do best[i] = order[i]; inBest[order[i]] = true end
  for i = #order, 1, -1 do
    if #worst >= 3 then break end
    if not inBest[order[i]] then worst[#worst + 1] = order[i] end
  end
  S.best, S.worst, S.items = best, worst, #order
  S.unmatchedQty = R.unmatchedQty

  -- Open positions: the units each lot still holds.
  local open, values = {}, {}
  S.openCount, S.openQty, S.openCost, S.unrealised = 0, 0, 0, 0
  local anyValue = false
  for _, lot in ipairs(R.lots) do
    if lot.rem > 0 and (not char or lot.char == char) and not IG.Is(db, lot.itemID) and passes(lot.rec) then
      local id = lot.itemID
      local value, pkey
      if id then
        pkey = A.Market.PriceKey(id, lot.vk)
        if values[pkey] == nil then values[pkey] = marketValue(pkey, now, opts) or false end
        value = values[pkey] or nil
      end
      local cost = lot.unit * lot.rem
      local dep = lot.dep
      local p = { itemID = id, vk = lot.vk, itemName = lot.itemName, link = lot.link, qty = lot.rem, buyUnit = round(lot.unit),
        deposits = round(dep), cost = round(cost), t = lot.t, age = math.max(0, now - lot.t), char = lot.char,
        buyAH = lot.rec.ah, value = value, purchaseId = lot.rec.id, priceKey = pkey }
      if value then
        p.unrealised = round(value * lot.rem * (1 - A.Util.Cut("faction")) - cost - dep)
        S.unrealised = S.unrealised + p.unrealised
        anyValue = true
      end
      open[#open + 1] = p
      S.openCount = S.openCount + 1; S.openQty = S.openQty + lot.rem; S.openCost = S.openCost + p.cost
    end
  end
  if not anyValue then S.unrealised = nil end
  table.sort(open, function(a, b) if a.t ~= b.t then return a.t < b.t end return (a.purchaseId or 0) < (b.purchaseId or 0) end)
  return { flips = flips, open = open, summary = S }
end

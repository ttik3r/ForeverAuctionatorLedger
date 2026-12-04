-- Disenchant deals (AHL-64), pure Lua: gear on the AH whose expected disenchant value beats its AH price.
-- Candidates: every item key Auctionator has a price for (History.Keys; nothing is scanned), plus the items
-- of our own records and the Sniper's current hits, kept when the item is disenchantable gear (armor or a
-- weapon, green to epic, no shirt, tabard or fishing pole) and a yield is known for its quality and level.
-- Yield: the player's own measured disenchants of that quality and item level band (Ledger/Destroy.lua,
-- from Destroy.MIN_CASTS casts on: "measured n"), else the static table below ("estimate").
-- DE value = sum over materials of chance x qty x material price x (1 - AH cut), at one AH: faction prices
-- are Auctionator's current price (the home candle while a Blackwater AH is open), Blackwater prices our
-- Blackwater candles (Auctionator's current price while one is open); the cut is U.Cut of that AH.
-- Profit = DE value - the item's AH price at the same AH; margin = profit / AH price.
--
-- THE STATIC TABLE IS UNVERIFIED (Classic-era disenchant odds written from memory, never checked on
-- Forever): rows on it are flagged "estimate" until the player's own disenchants replace it.
local A = AHLedger
local U = A.Util
local DD = {}
A.DEDeals = DD

DD.UNVERIFIED = true
DD.LIST_NAME = "Ledger Disenchant"
DD.LIMIT = 300 -- rows kept, best profit first

-- Materials (TO VERIFY on Forever).
local STRANGE, SOUL, VISION, DREAM, ILLUSION = 10940, 11083, 11137, 11176, 16204
local LMAGIC, GMAGIC, LASTRAL, GASTRAL, LMYSTIC, GMYSTIC = 10938, 10939, 10998, 11082, 11134, 11135
local LNETHER, GNETHER, LETERNAL, GETERNAL = 11174, 11175, 16202, 16203
local SGLIM, LGLIM, SGLOW, LGLOW, SRAD, LRAD, SBRIL, LBRIL = 10978, 11084, 11138, 11139, 11177, 11178, 14343, 14344
local NEXUS = 20725

-- Uncommon: { lo, hi, dust, dust qty, essence, essence qty, shard, armor chances { dust, essence, shard } }.
-- Weapons swap the dust and essence chances. Quantities are the mean of the range (1-2 = 1.5).
local GREEN = {
  { 5, 15, STRANGE, 1.5, LMAGIC, 1.5, nil, { 0.80, 0.20, 0 } },
  { 16, 20, STRANGE, 2.5, GMAGIC, 1.5, SGLIM, { 0.75, 0.20, 0.05 } },
  { 21, 25, STRANGE, 5, LASTRAL, 1.5, SGLIM, { 0.75, 0.15, 0.10 } },
  { 26, 30, SOUL, 1.5, GASTRAL, 1.5, LGLIM, { 0.75, 0.20, 0.05 } },
  { 31, 35, SOUL, 3.5, LMYSTIC, 1.5, SGLOW, { 0.75, 0.20, 0.05 } },
  { 36, 40, VISION, 1.5, GMYSTIC, 1.5, LGLOW, { 0.75, 0.20, 0.05 } },
  { 41, 45, VISION, 3.5, LNETHER, 1.5, SRAD, { 0.75, 0.20, 0.05 } },
  { 46, 50, DREAM, 1.5, GNETHER, 1.5, LRAD, { 0.75, 0.20, 0.05 } },
  { 51, 55, DREAM, 3.5, LETERNAL, 1.5, SBRIL, { 0.75, 0.20, 0.05 } },
  { 56, 60, ILLUSION, 1.5, GETERNAL, 1.5, LBRIL, { 0.75, 0.20, 0.05 } },
  { 61, 65, ILLUSION, 3.5, GETERNAL, 2.5, LBRIL, { 0.75, 0.20, 0.05 } },
}
-- Rare and epic: { lo, hi, { { id, chance, qty } } }, armor and weapons alike.
local BLUE = {
  { 11, 25, { { SGLIM, 1, 1 } } }, { 26, 30, { { LGLIM, 1, 1 } } }, { 31, 35, { { SGLOW, 1, 1 } } },
  { 36, 40, { { LGLOW, 1, 1 } } }, { 41, 45, { { SRAD, 1, 1 } } }, { 46, 50, { { LRAD, 1, 1 } } },
  { 51, 55, { { SBRIL, 1, 1 } } }, { 56, 65, { { LBRIL, 0.995, 1 }, { NEXUS, 0.005, 1 } } },
}
local PURPLE = {
  { 40, 45, { { SRAD, 1, 3 } } }, { 46, 50, { { LRAD, 1, 3 } } }, { 51, 55, { { SBRIL, 1, 3 } } },
  { 56, 60, { { NEXUS, 1, 1 } } }, { 61, 94, { { NEXUS, 1, 1.5 } } },
}

DD.ARMOR, DD.WEAPON = 4, 2 -- item class ids
local NO_DE_SLOT = { INVTYPE_BODY = true, INVTYPE_TABARD = true }
local FISHING_POLE = 20 -- weapon subclass

-- Static yield of gear of this quality, item level and class: { { id, chance, qty } } or nil.
function DD.TableYield(quality, ilvl, classID)
  if type(ilvl) ~= "number" then return nil end
  if quality == 2 then
    for _, b in ipairs(GREEN) do
      if ilvl >= b[1] and ilvl <= b[2] then
        local p = b[8]
        local dustP, essP = p[1], p[2]
        if classID == DD.WEAPON then dustP, essP = essP, dustP end
        local out = { { b[3], dustP, b[4] }, { b[5], essP, b[6] } }
        if b[7] and p[3] > 0 then out[3] = { b[7], p[3], 1 } end
        return out
      end
    end
    return nil
  end
  local bands = quality == 3 and BLUE or quality == 4 and PURPLE or nil
  for _, b in ipairs(bands or {}) do
    if ilvl >= b[1] and ilvl <= b[2] then
      local out = {}
      for i, m in ipairs(b[3]) do out[i] = { m[1], m[2], m[3] } end
      return out
    end
  end
  return nil
end

-- Enchanting skill needed to disenchant gear of this item level: 1 up to 20, then 25 more per 5 levels
-- (21-25: 25, 26-30: 50, ... 56-60: 200), at most 300. Classic-era rule from memory, UNVERIFIED on Forever
-- like the table above. nil without a level.
DD.PROFESSION = "Enchanting"
function DD.SkillNeeded(ilvl)
  if type(ilvl) ~= "number" then return nil end
  if ilvl <= 20 then return 1 end
  return math.min(300, 25 * math.ceil((ilvl - 20) / 5))
end

-- Item facts the filter needs: { name, link, quality, ilvl, classID, subclassID, equipLoc }, or nil, true
-- while the client has not loaded the item. GetItemInfoInstant (no server request) rules out non-gear
-- first. An item GetItemInfo had to request is not asked again until its GET_ITEM_INFO_RECEIVED /
-- ITEM_DATA_LOAD_RESULT (DD.ItemLoaded) or DD.REQUEST_RETRY seconds later. Cached per session; tests
-- replace DD.ItemInfo.
DD.REQUEST_RETRY = 600
local keyCache = { byKey = {} } -- Compute's per-key results (DD.KeyCacheFor)
local infoCache = {}
local NOT_GEAR = {}
local requested = {} -- [itemID] = when GetItemInfo came back empty (the client asked the server for it)
local infoVersion = 0 -- bumped when a requested item arrives
function DD.ItemInfo(itemID)
  local c = infoCache[itemID]
  if c then return c ~= NOT_GEAR and c or nil end
  local asked = requested[itemID]
  if asked and time() - asked < DD.REQUEST_RETRY then return nil, true end
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if instant then
    local ok, _, _, _, _, _, classID = pcall(instant, itemID)
    if ok and type(classID) == "number" and classID ~= DD.ARMOR and classID ~= DD.WEAPON then
      infoCache[itemID] = NOT_GEAR
      return nil
    end
  end
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local ok, name, link, quality, ilvl, _, _, _, _, equipLoc, _, _, classID, subclassID = pcall(get, itemID)
  if not ok or type(quality) ~= "number" then -- not loaded yet: the client asked the server
    requested[itemID] = time()
    return nil, true
  end
  requested[itemID] = nil
  local info = { name = U.ReadableString(name, "item name"), link = U.ReadableString(link, "item link"), quality = quality,
    ilvl = ilvl, classID = classID, subclassID = subclassID, equipLoc = equipLoc }
  infoCache[itemID] = info
  return info
end
function DD.ResetCache() infoCache, requested, keyCache = {}, {}, DD.NewKeyCache() end -- test hook

-- An item arrived from the server (success false: no such item). True when it was one DD.ItemInfo asked for.
function DD.ItemLoaded(itemID, success)
  if not (itemID and requested[itemID]) then return false end
  requested[itemID] = nil
  if success == false then infoCache[itemID] = NOT_GEAR end
  infoVersion = infoVersion + 1
  return true
end
function DD.InfoVersion() return infoVersion end
A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, itemID, success) DD.ItemLoaded(itemID, success) end)
A.Events.Register("ITEM_DATA_LOAD_RESULT", function(_, itemID, success) DD.ItemLoaded(itemID, success) end)

-- Can an item with these facts be disenchanted (armor or a weapon, green to epic, a slot that has a yield)?
function DD.Disenchantable(info)
  if type(info) ~= "table" or type(info.quality) ~= "number" then return false end
  if info.classID ~= DD.ARMOR and info.classID ~= DD.WEAPON then return false end
  if info.quality < 2 or info.quality > 4 then return false end
  if NO_DE_SLOT[info.equipLoc] then return false end
  if info.classID == DD.WEAPON and info.subclassID == FISHING_POLE then return false end
  return true
end

-- Yield of one disenchant: the player's measured casts of this quality and item level band from
-- Destroy.MIN_CASTS on, else the static table. { source = "measured"|"estimate", n (casts measured),
-- mats = { { id, chance, qty } } } or nil when neither is known. measuredOf(db, key) replaces
-- Destroy.Measured (a caller with many items reads the casts once, Destroy.MeasuredAll).
function DD.Yield(db, quality, ilvl, classID, measuredOf)
  local D = A.Destroy
  local m = (measuredOf or D.Measured)(db, D.KeyOf("de", nil, quality, ilvl))
  if m and m.n >= D.MIN_CASTS then
    local ids = {}
    for id in pairs(m.per) do ids[#ids + 1] = id end
    table.sort(ids)
    local mats = {}
    for _, id in ipairs(ids) do
      local chance = (m.casts[id] or m.n) / m.n
      mats[#mats + 1] = { id, chance, m.per[id] / chance }
    end
    return { source = "measured", n = m.n, mats = mats }
  end
  local t = DD.TableYield(quality, ilvl, classID)
  if not t then return nil end
  return { source = "estimate", n = m and m.n or 0, mats = t }
end

-- Latest close of a candle table entry: price, age in days (relative to today), or nil.
local function latest(byDay, today)
  if type(byDay) ~= "table" then return nil end
  local best, price
  for day, c in pairs(byDay) do
    if type(day) == "number" and c.c and (not best or day > best) then best, price = day, c.c end
  end
  if not price then return nil end
  return price, math.max(0, today - best)
end

-- Price of an item key at one AH ("faction" | "blackwater"): price (copper), age in days (nil unknown).
-- Auctionator's current price belongs to the AH open now (the home faction one when closed); the other
-- AH is read from our candles of it (db.candles home, db.candlesBW Blackwater).
function DD.PriceAt(key, ah, db, now)
  local H, M = A.History, A.Market
  local d = M.ParseKey(key)
  local neutral = H.Neutral()
  if (ah == "blackwater") == neutral then
    local p = d.kind == "item" and H.Current(d.itemID) or nil
    p = p or H.PriceByKey(key)
    if p then return p, d.itemID and H.AuctionAge(d.itemID) or nil end
  end
  local candles = ah == "blackwater" and db.candlesBW or db.candles
  return latest((candles or {})[key], M.DayOf(now))
end

-- DE value at one AH: value (copper, after the cut; nil when no material has a price), mats = { { id,
-- chance, qty, price, age } }, unpriced (materials without a price), age (oldest priced material, days).
-- priceOf(key, ah) -> price, age.
function DD.Value(yield, ah, priceOf)
  local keep = 1 - U.Cut(ah)
  local v, mats, unpriced, age, any = 0, {}, 0, nil, false
  for i, m in ipairs(yield.mats) do
    local p, a = priceOf(tostring(m[1]), ah)
    mats[i] = { id = m[1], chance = m[2], qty = m[3], price = p, age = a }
    if p and p > 0 then
      any = true
      v = v + m[2] * m[3] * p * keep
      if a and (not age or a > age) then age = a end
    else
      unpriced = unpriced + 1
    end
  end
  if not any then return nil, mats, unpriced end
  return math.floor(v), mats, unpriced, age
end

-- Item keys to look at: Auctionator's keys (keys = an iterator or array; default History.Keys), plus
-- the items of our own records and the Sniper's hits. Deduplicated.
function DD.CandidateKeys(db, now, keys)
  local out, seen = {}, {}
  local function add(k) if type(k) == "string" and not seen[k] then seen[k] = true; out[#out + 1] = k end end
  if keys == nil then keys = A.History.Keys() end
  if type(keys) == "function" then for k in keys do add(k) end
  elseif type(keys) == "table" then for _, k in ipairs(keys) do add(k) end end
  local ok, _, order = pcall(A.Market.OurItems, db, now - now % 3600) -- only the keys are used: one build per hour, not per second
  if ok and type(order) == "table" then for _, it in ipairs(order) do add(it.key) end end
  if A.Sniper then for _, h in ipairs(A.Sniper.Hits()) do add(tostring(h.itemID)) end end
  return out
end

-- Days after which a price counts as stale: the Sniper's setting (settings.sniperMaxAgeDays, 0 = never).
function DD.MaxAge() return A.Sniper.MaxAgeDays() end

-- The yield and value of a row come from one table per quality, item level and class, and per AH: the rows of a
-- Compute share them (ctx.yields, ctx.values and ctx.measuredOf; a ctx without them computes each time).
-- The materials of a row are shared with the rows of the same yield: read-only.
local function yieldFor(ctx, quality, ilvl, classID)
  local memoY = ctx.yields
  if not memoY then return DD.Yield(ctx.db, quality, ilvl, classID) end
  local k = quality .. ":" .. ilvl .. ":" .. tostring(classID)
  local y = memoY[k]
  if y == nil then y = DD.Yield(ctx.db, quality, ilvl, classID, ctx.measuredOf) or false; memoY[k] = y end
  return y or nil
end
local function valueFor(ctx, y, ah)
  local memoV = ctx.values
  if not memoV then
    local de, mats, unpriced, age = DD.Value(y, ah, ctx.priceOf)
    return { de = de, mats = mats, unpriced = unpriced, age = age }
  end
  local per = memoV[y]
  if not per then per = {}; memoV[y] = per end
  local v = per[ah]
  if not v then
    local de, mats, unpriced, age = DD.Value(y, ah, ctx.priceOf)
    v = { de = de, mats = mats, unpriced = unpriced, age = age }
    per[ah] = v
  end
  return v
end

-- One row for an item key, or nil (not gear, not disenchantable, no yield, no AH price or no DE value);
-- nil, "loading" while the client has not loaded the item. ctx: { db, now, ah, infoOf, priceOf, maxAge }.
-- row.name is the item's real name (nil when unreadable); row.itemName falls back to "Item <id>" for display.
function DD.Evaluate(key, ctx)
  local d = A.Market.ParseKey(key)
  if not (d.itemID and (d.kind == "item" or d.kind == "gear")) then return nil end
  local info, loading = ctx.infoOf(d.itemID)
  if loading then return nil, "loading" end
  if not DD.Disenchantable(info) then return nil end
  local ilvl = (d.variantKind == "g" and tonumber(d.variant)) or info.ilvl
  if type(ilvl) ~= "number" then return nil end
  local y = yieldFor(ctx, info.quality, ilvl, info.classID)
  if not y then return nil end
  local price, priceAge = ctx.priceOf(key, ctx.ah)
  if not (price and price > 0) then return nil end
  local v = valueFor(ctx, y, ctx.ah)
  local de, mats, unpriced, matAge = v.de, v.mats, v.unpriced, v.age
  if not de then return nil end
  local fv = valueFor(ctx, y, "faction").de
  local bv = valueFor(ctx, y, "blackwater").de
  local profit = de - price
  local maxAge = ctx.maxAge or 0
  local staleItem = maxAge > 0 and priceAge ~= nil and priceAge > maxAge
  local staleMat = maxAge > 0 and matAge ~= nil and matAge > maxAge
  return { key = key, itemID = d.itemID, name = info.name, itemName = info.name or ("Item " .. d.itemID), link = info.link,
    quality = info.quality, ilvl = ilvl, classID = info.classID, ah = ctx.ah,
    price = price, age = priceAge, de = de, deFaction = fv, deBW = bv, profit = profit, margin = profit / price,
    source = y.source, n = y.n, mats = mats, unpriced = unpriced, matAge = matAge,
    stale = staleItem or staleMat, staleItem = staleItem, staleMat = staleMat }
end

-- Label of a row's yield source: "measured 12" or "estimate".
function DD.SourceText(r) return r.source == "measured" and ("measured " .. r.n) or "estimate" end

-- Best profit first, then the higher margin, then by name.
function DD.Rank(rows)
  table.sort(rows, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    if a.margin ~= b.margin then return a.margin > b.margin end
    return a.itemName < b.itemName
  end)
  return rows
end

-- Every candidate row at one AH, ranked, at most DD.LIMIT. opts: { db, now, ah (default the open AH, else
-- faction), keys, infoOf, priceOf(key, ah) -> price, age, maxAge, limit }. Returns rows, { seen (keys
-- looked at), profitable, measured, loading (items still loading from the server) }.
-- The page's call (no db, now, keys, infoOf or priceOf given) is memoised: the same rows come back while
-- the records (A.Data.version, db.nextId), the AH, the max age, the limit, Auctionator's database
-- (RegisterForDBUpdate stamp; without it at most DD.TTL seconds), the items loaded (DD.InfoVersion), the
-- Sniper's hits (Sniper.HitsVersion) and the hour stay the same. The rows are shared: read-only but for order.
DD.TTL = 60
local memo
local dbStamp, followsDB = 0, false
A.OnReady(function()
  followsDB = A.History.RegisterForDBUpdate(function() dbStamp = dbStamp + 1 end) == true
end)
-- Auctionator's database stamp and whether it moves (shared with Ledger/VendorDeals.lua's memo).
function DD.DBStamp() return dbStamp, followsDB end

-- Results of Evaluate per item key, kept across Computes (DE and vendor each own one): { byKey = { [key] = row,
-- or false for a key without a row } }. KeyCacheFor(cache, base, now) hands back the table while `base` (every
-- input a result has except which items are loaded) is unchanged and, with no Auctionator update stamp to
-- follow, for DD.TTL seconds. Items that arrive from the server then re-evaluate only the keys that were still
-- loading; keys that were loading are never stored.
function DD.NewKeyCache() return { byKey = {} } end
function DD.KeyCacheFor(cache, base, now)
  if cache.base ~= base or not (followsDB or now - cache.t < DD.TTL) then cache.base, cache.t, cache.byKey = base, now, {} end
  return cache.byKey
end

function DD.Compute(opts)
  opts = opts or {}
  if not A.Modules.On("disenchant") then return {}, { seen = 0, profitable = 0, measured = 0, loading = 0 } end
  local shared = not (opts.db or opts.now or opts.keys or opts.infoOf or opts.priceOf)
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local measuredAll
  local ctx = { db = db, now = now, ah = opts.ah or U.AH() or "faction", infoOf = opts.infoOf or DD.ItemInfo,
    priceOf = opts.priceOf or function(key, ah) return DD.PriceAt(key, ah, db, now) end,
    maxAge = opts.maxAge or DD.MaxAge(), yields = {}, values = {},
    measuredOf = function(_, key) measuredAll = measuredAll or A.Destroy.MeasuredAll(db); return measuredAll[key] end }
  local limit = opts.limit or DD.LIMIT
  local sig, byKey
  if shared then
    local hour = math.floor(now / 3600)
    sig = table.concat({ A.Data.version, db.nextId or 0, ctx.ah, ctx.maxAge, limit, dbStamp, infoVersion,
      A.Sniper.HitsVersion(), hour }, ":")
    if memo and memo.sig == sig and (followsDB or now - memo.t < DD.TTL) then return memo.rows, memo.st end
    byKey = DD.KeyCacheFor(keyCache, table.concat({ A.Data.version, db.nextId or 0, ctx.ah, ctx.maxAge, dbStamp, hour }, ":"), now)
  end
  local keys = DD.CandidateKeys(db, now, opts.keys)
  local rows, done, loading = {}, {}, {}
  local st = { seen = #keys, profitable = 0, measured = 0, loading = 0 }
  for _, key in ipairs(keys) do
    local r, why
    local c = byKey and byKey[key]
    if c ~= nil then
      r = c or nil
    else
      r, why = DD.Evaluate(key, ctx)
      if byKey and why ~= "loading" then byKey[key] = r or false end
    end
    -- one row per item and level (a plain key and its "g:" key at the same level are one item)
    local id = r and (r.itemID .. ":" .. r.ilvl .. ":" .. (key:match("^gr:%d+:(.+)$") or ""))
    if r and not done[id] then
      done[id] = true
      rows[#rows + 1] = r
      if r.profit > 0 then st.profitable = st.profitable + 1 end
      if r.source == "measured" then st.measured = st.measured + 1 end
    elseif why == "loading" then
      local itemID = A.Market.ParseKey(key).itemID
      if not loading[itemID] then loading[itemID] = true; st.loading = st.loading + 1 end
    end
  end
  DD.Rank(rows)
  for i = #rows, limit + 1, -1 do rows[i] = nil end
  if shared then memo = { sig = sig, t = now, rows = rows, st = st } end
  return rows, st
end

-- Shopping list entry for a row: the item by its exact real name, bought at or below its DE value; nil
-- while the name is not loaded (a placeholder name would search for nothing).
function DD.Spec(r)
  if type(r.name) ~= "string" or r.name == "" then return nil end
  return { searchString = r.name, isExact = true, maxPrice = r.de }
end

-- The click on a row (a hardware event). AH open: a one-item Sniper scan of the item with its DE value as
-- the fixed maximum, so listings at or below it become Sniper hits (profit = DE value - price), tagged
-- purpose "de" (judged on the DE value, kept out of the resale outcomes). AH closed: the item goes on the
-- Auctionator shopping list DD.LIST_NAME. Returns "search" | "list", or nil, reason.
function DD.Act(r)
  local S = A.Sniper
  if S.Ready() then
    local keep = 1 - S.Cut()
    local ok, why = S.Start({ { itemID = r.itemID, mode = "max", max = r.de } },
      { valueOf = function() return r.de / keep end, purpose = "de" })
    if ok then ok, why = S.Step() end
    if ok then return "search" end
    return nil, why
  end
  local spec = DD.Spec(r)
  if not spec then return nil, "name not loaded yet" end
  local n, err = A.History.AddToShoppingList(DD.LIST_NAME, spec)
  if n then return "list", n end
  return nil, err
end

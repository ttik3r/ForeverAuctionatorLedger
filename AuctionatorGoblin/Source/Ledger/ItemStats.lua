-- Per-item numbers for the item tooltip: our own trades in a period (sold,
-- success rate, avg/min/max, last sold, failures, buys, net per unit) and the
-- market side from Auctionator's price history (trend, listed quantity).
-- Pure Lua: runs offline in tests. Records are matched to an item the way
-- Market.lua does (id and version when both sides have an id, else name): a random-suffix version is an item of its
-- own (item.vk), and the plain item's numbers leave every version out.
local A = AGB
local L = A.L
local M = A.Market
local IS = {}
A.ItemStats = IS

IS.TTL = 5 -- seconds a cached result stays valid
IS.MIN_POINTS = 2 -- history points needed for a trend
IS.MARKET_MIN_SPAN = 2 * 86400 -- Auctionator keeps one price point per day: the market window spans 2 days at least
IS.PERIODS = { { key = "1d", label = L["1d"] }, { key = "7d", label = L["7d"] }, { key = "30d", label = L["30d"] }, { key = "all", label = L["All"] } }

function IS.StartT(period, now) return M.StartT(period, now) end

function IS.PeriodLabel(period)
  for _, p in ipairs(IS.PERIODS) do if p.key == period then return p.label end end
  return tostring(period)
end

local function unit(total, qty)
  if (qty or 0) > 0 then return math.floor((total or 0) / qty) end
  return total or 0
end

local function newer(r, best)
  if not best then return true end
  if (r.t or 0) ~= (best.t or 0) then return (r.t or 0) > (best.t or 0) end
  return (r.id or 0) > (best.id or 0)
end

-- item = { itemID = n|nil, vk = version key|nil, name = name|nil }; startT nil = all time; now defaults to time().
function IS.Compute(db, item, startT, now, ah)
  local recs = M.ItemRecords(db, item, startT, item.name, nil, ah and M.ScopeAH(nil, ah) or nil)
  local S = { soldQty = 0, gross = 0, cut = 0, expired = 0, cancelled = 0, depositLost = 0, depositBack = 0,
    boughtQty = 0, spent = 0 }
  local lastSale, lastBuy
  for _, r in ipairs(recs.sales) do
    local q = r.qty or 0
    S.soldQty = S.soldQty + q; S.gross = S.gross + (r.gross or 0); S.cut = S.cut + (r.cut or 0)
    S.depositBack = S.depositBack + (r.depositBack or 0)
    local u = unit(r.gross, q)
    if r.t and (not S.firstSoldT or r.t < S.firstSoldT) then S.firstSoldT = r.t end
    if not S.minSell or u < S.minSell then S.minSell = u end
    if not S.maxSell or u > S.maxSell then S.maxSell = u end
    if newer(r, lastSale) then lastSale = r end
  end
  for _, r in ipairs(recs.failures) do
    local q = r.qty or 0
    if r.kind == "cancelled" then S.cancelled = S.cancelled + q else S.expired = S.expired + q end
    S.depositLost = S.depositLost + (r.depositLost or 0)
  end
  for _, r in ipairs(recs.purchases) do
    S.boughtQty = S.boughtQty + (r.qty or 0); S.spent = S.spent + (r.price or 0)
    if newer(r, lastBuy) then lastBuy = r end
  end
  S.lostQty = S.expired + S.cancelled
  S.perDay = A.Query.PerDay(S.soldQty, startT, S.firstSoldT, time())
  S.avgSell = S.soldQty > 0 and math.floor(S.gross / S.soldQty) or nil
  S.avgBuy = S.boughtQty > 0 and math.floor(S.spent / S.boughtQty) or nil
  S.rate = A.Rate.SaleRate(S.soldQty, S.expired)
  if lastSale then S.lastSoldT = lastSale.t; S.lastSoldUnit = unit(lastSale.gross, lastSale.qty) end
  if lastBuy then S.lastBoughtT = lastBuy.t; S.lastBoughtUnit = unit(lastBuy.price, lastBuy.qty) end
  if S.avgSell and S.avgBuy then
    S.netPerUnit = S.avgSell - S.cut / S.soldQty - S.avgBuy
  end
  -- Cost basis (overrides, purchases of all time, crafts) against this period's selling.
  S.cost, S.costSource = A.Cost.Basis(db, item)
  if S.cost and S.avgSell then
    S.profitPerUnit = S.avgSell - S.cut / S.soldQty - S.cost
    S.profitPct = S.cost > 0 and S.profitPerUnit / S.cost * 100 or nil
  end
  -- Sell-through and lost-deposit rate of the period (Ledger/Rate.lua); the stop-posting flag from Results' 30-day
  -- source and the sell chance from SellChance (its window and horizon, the AH you are at), whatever the period.
  local fl = A.Rate.Flags({ sold = S.soldQty, expired = S.expired, depositLost = S.depositLost,
    depositBack = S.depositBack, gross = S.gross, cut = S.cut, cost = S.cost })
  S.sellThrough, S.lostDepositRate = fl.sellThrough, fl.lostDepositRate
  now = now or time()
  S.stop, S.stopEn = A.Results.StopOf(db, item, now)
  S.exposure = A.SellChance.Chance(item.itemID, { db = db, now = now, name = item.name, ah = ah or A.Util.AH(), vk = item.vk })
  S.sellChance = not S.exposure.noData and S.exposure.chance or nil -- no data yet: the prior stays in S.exposure
  S.confidence = A.SellChance.Badge(S.exposure.confidence, S.exposure.scanOnly)
  S.hasTrades = S.soldQty > 0 or S.lostQty > 0 or S.boughtQty > 0
  return S
end

-- Units sold and lost (expired + cancelled) per item since startT (nil = all time), from one pass
-- over the records of the range instead of one ItemStats.Compute per item. Records are matched the
-- way Market.RecMatches does: by version (vk) else item id, and records without an id by name. Returns
-- { sold = fn(itemID, name, vk) -> units, lost = fn(itemID, name, vk) -> units }; vk is the item's version key, nil
-- for the plain item (which counts no version's units).
function IS.SoldLostByItem(db, startT, extra)
  db = A.Archive.View(db, startT)
  local Q = A.Query
  local byID, byName = {}, {} -- byName: records that carry no item id
  local function add(r, field)
    local id = r.itemID or A.Util.ItemIDFromLink(r.link)
    local e
    if id then
      local k = r.vk or id
      e = byID[k]
      if not e then e = { sold = 0, lost = 0 }; byID[k] = e end
    elseif r.itemName then
      e = byName[r.itemName]
      if not e then e = { sold = 0, lost = 0 }; byName[r.itemName] = e end
    else
      return
    end
    e[field] = e[field] + (r.qty or 0)
  end
  for _, r in ipairs(Q.Filter(db.sales, { start = startT }, nil, nil, extra)) do add(r, "sold") end
  for _, r in ipairs(Q.Filter(db.failures, { start = startT }, nil, nil, extra)) do add(r, "lost") end
  local function get(field)
    return function(itemID, name, vk)
      local a = itemID and byID[vk or itemID]
      local b = name and byName[name]
      return (a and a[field] or 0) + (b and b[field] or 0)
    end
  end
  return { sold = get("sold"), lost = get("lost") }
end

-- Evenly bucket values down to at most n (bucket averages), order kept.
function IS.Downsample(values, n)
  local c = #values
  if c <= n then
    local out = {}
    for i = 1, c do out[i] = values[i] end
    return out
  end
  local out = {}
  for b = 1, n do
    local from, to = math.floor((b - 1) * c / n) + 1, math.floor(b * c / n)
    if to < from then to = from end
    local sum = 0
    for i = from, to do sum = sum + values[i] end
    out[b] = sum / (to - from + 1)
  end
  return out
end

-- Median of k (1..3) values of t from index a, without sorting or allocating.
local function median3(t, a, k)
  if k == 1 then return t[a] end
  if k == 2 then return (t[a] + t[a + 1]) / 2 end
  local x, y, z = t[a], t[a + 1], t[a + 2]
  return x + y + z - math.max(x, y, z) - math.min(x, y, z)
end

local lows = {} -- scratch of the trend's daily lows, reused by every call

-- Percent change over the daily lows: smooth = the median of the first 3 points against the median of the last 3
-- (the two halves when there are under 6), skipping lows under vendor (a vendor buys at that price: a misprice).
-- nil without 2 points left. Not smooth = the first point against the last.
local function trendPct(pts, smooth, vendor)
  local n = 0
  for i = 1, #pts do
    local low = pts[i].low
    if not (smooth and vendor and low < vendor) then n = n + 1; lows[n] = low end
  end
  if n < 2 then return nil end
  local first, last
  if smooth then
    local k = n >= 6 and 3 or math.floor(n / 2)
    first, last = median3(lows, 1, k), median3(lows, n - k + 1, k)
  else
    first, last = lows[1], lows[n]
  end
  return first > 0 and (last - first) / first * 100 or 0
end

-- history: oldest-first { t, low, available } (History.History). cfg: { trendThreshold, lowSupply }.
-- smooth (settings.trendSmooth, on by default in MarketFor), vendor (the item's vendor price): see trendPct.
-- Returns { enough, n, need } or, with enough history,
-- { enough, n, pct, dir ("up"|"down"|"stable"), prices, volumes, listedNow, avgListed, lowSupply, lastT (newest point's time) }.
function IS.Market(history, startT, cfg, smooth, vendor)
  local pts = {}
  for _, h in ipairs(history or {}) do
    if h.low and (not startT or (h.t or 0) >= startT) then pts[#pts + 1] = h end
  end
  local R = { n = #pts, need = IS.MIN_POINTS }
  if #pts < IS.MIN_POINTS then R.enough = false; return R end
  R.enough = true
  R.prices, R.volumes = {}, {}
  local sum, cnt = 0, 0
  for _, p in ipairs(pts) do
    R.prices[#R.prices + 1] = p.low
    if p.available then
      R.volumes[#R.volumes + 1] = p.available
      sum = sum + p.available; cnt = cnt + 1
    end
  end
  R.pct = trendPct(pts, smooth, vendor) or 0
  local thr = cfg.trendThreshold or 5
  R.dir = R.pct >= thr and "up" or (R.pct <= -thr and "down" or "stable")
  R.listedNow = pts[#pts].available
  R.lastT = pts[#pts].t
  if cnt > 0 then
    R.avgListed = sum / cnt
    R.lowSupply = R.avgListed < (cfg.lowSupply or 5)
  end
  return R
end

-- ## Cache --------------------------------------------------------------------
local cache, cacheV = {}, nil

-- fn() result cached under key for IS.TTL seconds of `now`, within one trade version (A.Data.tradeVersion: a
-- loot or other-gold record leaves the cache alone).
function IS.Cached(key, now, fn)
  if cacheV ~= A.Data.tradeVersion then cache, cacheV = {}, A.Data.tradeVersion end
  local e = cache[key]
  if e and now - e.t < IS.TTL and now >= e.t then return e.v end
  local v = fn()
  cache[key] = { t = now, v = v }
  return v
end

function IS.Invalidate() cache = {} end

-- Cache key of an item: its version key for a random-suffix version, its id, else its name.
function IS.ItemKey(item) return item.vk or (item.itemID and tostring(item.itemID)) or ("n:" .. tostring(item.name)) end

-- ah ("faction" | "blackwater", nil = every AH): the Market page's AH switch (AGB-550) narrows the records, the sell chance
-- and the scan speed to that AH.
function IS.Stats(db, item, period, now, ah)
  -- the name is part of the key: Compute also matches records without an item id by name, so a call with the name
  -- and one without it can give different numbers
  return IS.Cached("s|" .. IS.ItemKey(item) .. "|" .. tostring(item.name or "") .. "|" .. period .. "|" .. tostring(ah), now, function()
    return IS.Compute(db, item, IS.StartT(period, now), now, ah)
  end)
end

-- Newest sale and newest purchase of the item, all time, as unit prices:
-- { soldT, soldUnit, boughtT, boughtUnit }, nil without either. Reads only the item's own records
-- (Market.ItemRecords' index): it runs on every item tooltip.
function IS.LastTrades(db, item, now)
  return IS.Cached("l|" .. IS.ItemKey(item), now, function()
    local recs = M.ItemRecords(db, item, nil, item.name)
    local function newest(list)
      local best
      for _, r in ipairs(list) do
        if newer(r, best) then best = r end
      end
      return best
    end
    local sale, buy = newest(recs.sales), newest(recs.purchases)
    if not (sale or buy) then return false end
    return {
      soldT = sale and sale.t, soldUnit = sale and unit(sale.gross, sale.qty),
      boughtT = buy and buy.t, boughtUnit = buy and unit(buy.price, buy.qty),
    }
  end) or nil
end

-- Market start time for a period: the period's start, reaching back IS.MARKET_MIN_SPAN at least, so 1d
-- compares today's point with yesterday's. nil = all history. lastT (optional): the newest price point's time;
-- when it is over a day old (no scan today) the span counts back from it instead of from now, so 1d still
-- compares the newest point with the one before it.
function IS.MarketStartT(period, now, lastT)
  local startT = IS.StartT(period, now)
  if not startT then return nil end
  local from = (lastT and lastT < now - 86400) and lastT + 43200 or now -- half a day on: the newest point plays today's part
  return math.min(startT, from - IS.MARKET_MIN_SPAN)
end

-- Market side; nil when the item has no history at all (not in Auctionator's database).
function IS.MarketFor(dbKey, period, cfg, now)
  if not dbKey then return nil end
  local settings = A.DB.Get().settings
  local smooth = not (settings and settings.trendSmooth == false)
  local key = table.concat({ "m", dbKey, period, cfg.trendThreshold or 5, cfg.lowSupply or 5, smooth and "s" or "r" }, "|")
  return IS.Cached(key, now, function()
    local hist = A.History and A.History.History(dbKey) or {}
    if #hist == 0 then return false end
    local lastT
    for i = #hist, 1, -1 do
      if hist[i].low then lastT = hist[i].t; break end
    end
    local vendor
    if smooth and A.History and A.History.VendorPrice then
      local id = tonumber(dbKey) -- a gear key is no plain item id
      vendor = id and A.History.VendorPrice(id)
    end
    return IS.Market(hist, IS.MarketStartT(period, now, lastT), cfg, smooth, vendor)
  end) or nil
end

-- ## Post price hint (Hint below is the cached lookup)
-- From your own closed postings of one item: what price it sold at, how fast, and how postings
-- above and below that price fared. sales/failures: records of the item; postings: the item's
-- postings (any state). Returns nil without sales, else
-- { price (median unit price of the last IS.HINT_SALES sales), low, high, n (sales used),
--   hours (median hours from posting to sale, nil when unmatched), posted = { n, price, low, high },
--   atOrBelow = { rate, units }, above = { rate, units } } (rate = Rate.SaleRate of the tier's closed postings,
--   units = sold + expired; nil without closed postings there).
IS.HINT_SALES = 15

local function median(list)
  if #list == 0 then return nil end
  table.sort(list)
  local n = #list
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

function IS.PostHint(sales, failures, postings)
  local list = {}
  for _, r in ipairs(sales or {}) do
    if (r.qty or 0) > 0 then list[#list + 1] = r end
  end
  if #list == 0 then return nil end
  table.sort(list, function(a, b)
    if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) > (b.t or 0) end
    return (a.id or 0) > (b.id or 0)
  end)
  local byId = {}
  for _, p in ipairs(postings or {}) do byId[p.id] = p end
  local prices, waits = {}, {}
  for i = 1, math.min(#list, IS.HINT_SALES) do
    local r = list[i]
    prices[#prices + 1] = math.floor((r.gross or 0) / r.qty)
    local p = r.postingId and byId[r.postingId]
    if p and p.t and r.t and r.t >= p.t then waits[#waits + 1] = (r.t - p.t) / 3600 end
  end
  local hint = { n = #prices, hours = median(waits) }
  -- Posting price history: unit prices you posted at, imported Auctionator posts included.
  local posted = {}
  for _, p in ipairs(postings or {}) do
    if (p.unit or 0) > 0 and p.state ~= "pending" then posted[#posted + 1] = p.unit end
  end
  if #posted > 0 then
    local plo, phi = posted[1], posted[1]
    for _, v in ipairs(posted) do plo = math.min(plo, v); phi = math.max(phi, v) end
    hint.posted = { n = #posted, price = math.floor(median(posted)), low = plo, high = phi }
  end
  local lo, hi = prices[1], prices[1]
  for _, v in ipairs(prices) do lo = math.min(lo, v); hi = math.max(hi, v) end
  hint.low, hint.high = lo, hi
  hint.price = math.floor(median(prices))
  -- How closed postings fared by price tier (a cancel is not a failure).
  local soldBy, expiredBy = {}, {}
  for _, r in ipairs(sales or {}) do
    if r.postingId then soldBy[r.postingId] = (soldBy[r.postingId] or 0) + (r.qty or 0) end
  end
  for _, r in ipairs(failures or {}) do
    if r.postingId and r.kind ~= "cancelled" then expiredBy[r.postingId] = (expiredBy[r.postingId] or 0) + (r.qty or 0) end
  end
  local tiers = { atOrBelow = { sold = 0, expired = 0 }, above = { sold = 0, expired = 0 } }
  for _, p in ipairs(postings or {}) do
    if p.state ~= "pending" and p.state ~= "open" and p.unit and not A.Query.NoOutcome(p) then
      local t = p.unit <= hint.price and tiers.atOrBelow or tiers.above
      t.sold = t.sold + (soldBy[p.id] or 0)
      t.expired = t.expired + (expiredBy[p.id] or 0)
    end
  end
  for key, t in pairs(tiers) do
    local units = t.sold + t.expired
    hint[key] = { units = units > 0 and units or nil, rate = A.Rate.SaleRate(t.sold, t.expired) }
  end
  return hint
end

-- The one post price hint (the tooltip's "Post near"): IS.PostHint over the last IS.HINT_DAYS days
-- of records plus the item's sell chance (SellChance at the AH you are at): chance (nil while there is no data yet),
-- horizon (hours), confidence, badge (SellChance.Badge), sold (units, the chance's window), listedHours. nil without sales.
IS.HINT_DAYS = 90
function IS.Hint(db, item, now)
  local ah = A.Util.AH()
  return IS.Cached("h|" .. IS.ItemKey(item) .. "|" .. tostring(ah), now, function()
    local startT = now - IS.HINT_DAYS * 86400
    local recs = M.ItemRecords(db, item, startT, item.name)
    local posts = M.ItemPostings(db, item, startT, item.name)
    local hint = IS.PostHint(recs.sales, recs.failures, posts)
    if not hint then return false end
    local c = A.SellChance.Chance(item.itemID, { db = db, now = now, name = item.name, ah = ah, vk = item.vk })
    hint.chance, hint.horizon, hint.confidence, hint.badge = not c.noData and c.chance or nil, c.horizon, c.confidence,
      A.SellChance.Badge(c.confidence, c.scanOnly)
    hint.sold, hint.listedHours = c.sold, c.hours
    return hint
  end) or nil
end

-- Holdings of an item across characters (Inventory.Owned; vk: a version's own) and the list of known characters.
function IS.Owned(db, itemID, now, vk)
  local v = IS.Cached("o|" .. (vk or itemID), now, function()
    local chars = {}
    for c in pairs(db.inv or {}) do chars[#chars + 1] = c end
    return { owned = A.Inventory.Owned(db, itemID, now, A.Util.Char(), vk) or false, chars = chars }
  end)
  return v.owned or nil, v.chars
end

-- Destroy value. Disenchanting has ONE value, DEDeals.Yield's: the player's measured casts from Destroy.MIN_CASTS on,
-- else the static table, priced at the AH in use (DEDeals.PriceAt); the tooltip, the bag advisor and the disenchant
-- deals all read it. Auctionator's own disenchant price only stands in when neither gives a priced yield and the item
-- is not known to be undisenchantable (Data/NoDisenchant.lua). Milling and
-- prospecting: the table and the casts, priced with Auctionator. Returns { de (before the AH cut, unrounded: Verdict
-- applies the cut), net (after the cut: the deals' value), source ("measured" | "estimate" | "auctionator"; then mats are the unpriced yield, for the tooltip), deN (casts
-- measured), mats = { { id, chance, qty, low, high, price } } (DE), yield (mill / prospect) } or nil when none applies.
-- The cache miss of IS.Destroy: the value of item (itemID, link) whose client facts are info = { quality, ilvl,
-- classID, subclassID, equipLoc } (nil: not known), at AH ah ("faction", "blackwater", or "best": each material at the AH
-- where it nets more, DEDeals.Value, and the material's own AH is its `ah`), from db d.
function IS.DestroyFor(d, item, info, ah, now)
  local H, DD, D = A.History, A.DEDeals, A.Destroy
  local function priceOf(id) return H and H.HomePrice(id) or nil end
  local de, net, source, deN, mats, unpricedMats
  if d and info and DD.Disenchantable(info, item.itemID) and type(info.ilvl) == "number" then
    local y = DD.Yield(d, info.quality, info.ilvl, info.classID, function(_, k) return D.MeasuredAllCached(d)[k] end)
    if y then
      local val, ms, _, _, gross = DD.Value(y, ah, function(k, a2)
        return DD.PriceAt(k, a2, d, now, { kind = "item", itemID = tonumber(k) })
      end)
      if val then de, net, source, mats = gross, val, y.source, ms; deN = y.source == "measured" and y.n or nil end
      unpricedMats = not val and ms or nil -- shown beside Auctionator's value below
    end
  end
  -- no yield with a price: Auctionator's own estimate, unless the client flags the item as not disenchantable
  -- (it is the price at the AH in use, so only that AH gets it)
  local home = A.Util.AH() or "faction"
  if not de and not A.NoDisenchant[item.itemID or 0] and (ah == "best" or ah == home) then
    local own = H and H.DisenchantPrice and H.DisenchantPrice(item.link, item.itemID) or nil
    if own then
      ah = home
      de, net, source = own, math.floor(own * (1 - A.Util.Cut(ah))), "auctionator"
      mats = unpricedMats -- the materials and chances, none priced: the value stays Auctionator's
    end
  end
  local yield = item.itemID and D.Value(item.itemID, priceOf, d) or nil
  if not de and not yield then return false end
  return { de = de, net = net, source = source, deN = deN, mats = mats, yield = yield, ah = ah }
end

-- The value depends on the AH, the item and its level (gear of one base item with another suffix shares an entry; the
-- link only picks the level), so the cache key is those, not the link. ah: "faction", "blackwater" or "best" (see
-- DestroyFor); nil = the AH in use, the one the verdict and the deals read.
function IS.Destroy(item, now, ah)
  local home = A.Util.AH() or "faction"
  ah = ah or home
  local d = A.DB.ready and A.DB.Get() or nil
  local info
  if d and (item.link or item.itemID) then
    local ok, _, _, q, il, _, _, _, _, equipLoc, _, _, cls, sub = pcall((C_Item and C_Item.GetItemInfo) or GetItemInfo, item.link or item.itemID)
    if ok and type(q) == "number" then info = { quality = q, ilvl = il, classID = cls, subclassID = sub, equipLoc = equipLoc } end
  end
  -- "best" settles a tie at the home AH, so the home AH is part of its key
  local key = "d|" .. ah .. (ah == "best" and home or "") .. "|" .. (item.itemID and tostring(item.itemID) or IS.ItemKey(item)) .. "|" .. tostring(info and info.ilvl)
  local v = IS.Cached(key, now, function() return IS.DestroyFor(d, item, info, ah, now) end)
  return v or nil
end


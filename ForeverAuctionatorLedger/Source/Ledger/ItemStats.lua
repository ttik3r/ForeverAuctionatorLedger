-- Per-item numbers for the item tooltip: our own trades in a period (sold,
-- success rate, avg/min/max, last sold, failures, buys, net per unit) and the
-- market side from Auctionator's price history (trend, listed quantity).
-- Pure Lua: runs offline in tests. Records are matched to an item the way
-- Market.lua does (id when both sides have one, else base name).
local A = AHLedger
local M = A.Market
local IS = {}
A.ItemStats = IS

IS.TTL = 5 -- seconds a cached result stays valid
IS.MIN_POINTS = 2 -- history points needed for a trend
IS.PERIODS = { { key = "7d", label = "7d" }, { key = "30d", label = "30d" }, { key = "all", label = "All" } }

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

-- item = { itemID = n|nil, name = base name|nil }; startT nil = all time.
function IS.Compute(db, item, startT)
  local recs = M.ItemRecords(db, item, startT, item.name)
  local S = { soldQty = 0, gross = 0, cut = 0, expired = 0, cancelled = 0, depositLost = 0,
    boughtQty = 0, spent = 0 }
  local lastSale, lastBuy
  for _, r in ipairs(recs.sales) do
    local q = r.qty or 0
    S.soldQty = S.soldQty + q; S.gross = S.gross + (r.gross or 0); S.cut = S.cut + (r.cut or 0)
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
  local posted = S.soldQty + S.lostQty
  S.rate = posted > 0 and S.soldQty / posted or nil
  if lastSale then S.lastSoldT = lastSale.t; S.lastSoldUnit = unit(lastSale.gross, lastSale.qty) end
  if lastBuy then S.lastBoughtT = lastBuy.t; S.lastBoughtUnit = unit(lastBuy.price, lastBuy.qty) end
  if S.avgSell and S.avgBuy then
    S.netPerUnit = S.avgSell - S.cut / S.soldQty - S.avgBuy
  end
  -- Cost basis (overrides, purchases of all time, Mastercraft) against this period's selling.
  S.cost, S.costSource = A.Cost.Basis(db, item)
  if S.cost and S.avgSell then
    S.profitPerUnit = S.avgSell - S.cut / S.soldQty - S.cost
    S.profitPct = S.cost > 0 and S.profitPerUnit / S.cost * 100 or nil
  end
  S.hasTrades = S.soldQty > 0 or S.lostQty > 0 or S.boughtQty > 0
  return S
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

-- history: oldest-first { t, low, available } (History.History). cfg: { trendThreshold, lowSupply }.
-- Returns { enough, n, need } or, with enough history,
-- { enough, n, pct, dir ("up"|"down"|"stable"), prices, volumes, listedNow, avgListed, lowSupply }.
function IS.Market(history, startT, cfg)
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
  local first, last = pts[1].low, pts[#pts].low
  R.pct = first > 0 and (last - first) / first * 100 or 0
  local thr = cfg.trendThreshold or 5
  R.dir = R.pct >= thr and "up" or (R.pct <= -thr and "down" or "stable")
  R.listedNow = pts[#pts].available
  if cnt > 0 then
    R.avgListed = sum / cnt
    R.lowSupply = R.avgListed < (cfg.lowSupply or 5)
  end
  return R
end

-- ## Cache --------------------------------------------------------------------
local cache = {}

-- fn() result cached under key for IS.TTL seconds of `now`.
function IS.Cached(key, now, fn)
  local e = cache[key]
  if e and now - e.t < IS.TTL and now >= e.t then return e.v end
  local v = fn()
  cache[key] = { t = now, v = v }
  return v
end

function IS.Invalidate() cache = {} end

function IS.ItemKey(item) return item.itemID and tostring(item.itemID) or ("n:" .. tostring(item.name)) end

function IS.Stats(db, item, period, now)
  return IS.Cached("s|" .. IS.ItemKey(item) .. "|" .. period, now, function()
    return IS.Compute(db, item, IS.StartT(period, now))
  end)
end

-- Market side; nil when the item has no history at all (not in Auctionator's database).
function IS.MarketFor(dbKey, period, cfg, now)
  if not dbKey then return nil end
  local key = table.concat({ "m", dbKey, period, cfg.trendThreshold or 5, cfg.lowSupply or 5 }, "|")
  return IS.Cached(key, now, function()
    local hist = A.History and A.History.History(dbKey) or {}
    if #hist == 0 then return false end
    return IS.Market(hist, IS.StartT(period, now), cfg)
  end) or nil
end

-- Post price hint for an item from the last D.HINT_DAYS days of records (see Deals.PostHint).
IS.HINT_DAYS = 90
function IS.Hint(db, item, now)
  return IS.Cached("h|" .. IS.ItemKey(item), now, function()
    local startT = now - IS.HINT_DAYS * 86400
    local recs = M.ItemRecords(db, item, startT, item.name)
    local posts = {}
    for _, p in ipairs(A.Query.PostingList(db, startT)) do
      if (p.t or 0) >= startT and not A.Query.IsIgnored(p.char) and M.RecMatches(p, item, item.name) then
        posts[#posts + 1] = p
      end
    end
    return A.Deals.PostHint(recs.sales, recs.failures, posts) or false
  end) or nil
end

-- Holdings of an item across characters (Inventory.Owned) and the list of known characters.
function IS.Owned(db, itemID, now)
  local v = IS.Cached("o|" .. itemID, now, function()
    local chars = {}
    for c in pairs(db.inv or {}) do chars[#chars + 1] = c end
    return { owned = A.Inventory.Owned(db, itemID, now, A.Util.Char()) or false, chars = chars }
  end)
  return v.owned or nil, v.chars
end

-- Destroy value: Auctionator's disenchant price (adapter) and the milling / prospecting table
-- priced with Auctionator. Returns { de, yield } or nil when neither applies.
function IS.Destroy(item, now)
  local key = "d|" .. IS.ItemKey(item)
  local v = IS.Cached(key, now, function()
    local H = A.History
    local de = H and H.DisenchantPrice and H.DisenchantPrice(item.link, item.itemID) or nil
    local yield = item.itemID and A.Destroy.Value(item.itemID, function(id)
      return H and (H.Current(id) or H.PriceByKey(tostring(id))) or nil
    end) or nil
    if not de and not yield then return false end
    return { de = de, yield = yield }
  end)
  return v or nil
end

A.Data.Subscribe(IS.Invalidate)

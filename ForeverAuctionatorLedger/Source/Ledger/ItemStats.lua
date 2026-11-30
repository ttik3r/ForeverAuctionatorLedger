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
IS.PERIODS = { { key = "1d", label = "1d" }, { key = "7d", label = "7d" }, { key = "30d", label = "30d" }, { key = "all", label = "All" } }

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
  -- Sell-through, lost-deposit rate and the stop-posting flag (Ledger/Rate.lua).
  local fl = A.Rate.Flags({ sold = S.soldQty, expired = S.expired, depositLost = S.depositLost,
    depositBack = S.depositBack, gross = S.gross, cut = S.cut, cost = S.cost })
  S.sellThrough, S.lostDepositRate, S.stop = fl.sellThrough, fl.lostDepositRate, fl.stop
  -- Exposure-based sale rate: S.rate (sold / closed) stays for callers that read it.
  local now = time()
  S.exposure = A.Rate.Item(A.Rate.Index(db, startT, now), item.itemID, item.name, now)
  S.sellChance = S.exposure and S.exposure.chance
  S.confidence = A.Rate.Badge(S.exposure)
  S.hasTrades = S.soldQty > 0 or S.lostQty > 0 or S.boughtQty > 0
  return S
end

-- Units sold and lost (expired + cancelled) per item since startT (nil = all time), from one pass
-- over the records of the range instead of one ItemStats.Compute per item. Records are matched the
-- way Market.RecMatches does: by item id, and records without an id by name. Returns
-- { sold = fn(itemID, name) -> units, lost = fn(itemID, name) -> units }.
function IS.SoldLostByItem(db, startT)
  db = A.Archive.View(db, startT)
  local Q = A.Query
  local byID, byName = {}, {} -- byName: records that carry no item id
  local function add(r, field)
    local id = r.itemID or A.Util.ItemIDFromLink(r.link)
    local e
    if id then
      e = byID[id]
      if not e then e = { sold = 0, lost = 0 }; byID[id] = e end
    elseif r.itemName then
      e = byName[r.itemName]
      if not e then e = { sold = 0, lost = 0 }; byName[r.itemName] = e end
    else
      return
    end
    e[field] = e[field] + (r.qty or 0)
  end
  for _, r in ipairs(Q.Filter(db.sales, { start = startT }, nil, nil)) do add(r, "sold") end
  for _, r in ipairs(Q.Filter(db.failures, { start = startT }, nil, nil)) do add(r, "lost") end
  local function get(field)
    return function(itemID, name)
      local a = itemID and byID[itemID]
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

-- ## Post price hint (Hint below is the cached lookup)
-- From your own closed postings of one item: what price it sold at, how fast, and how postings
-- above and below that price fared. sales/failures: records of the item; postings: the item's
-- postings (any state). Returns nil without sales, else
-- { price (median unit price of the last IS.HINT_SALES sales), low, high, n (sales used),
--   hours (median hours from posting to sale, nil when unmatched),
--   atOrBelow = { rate, units }, above = { rate, units } } (rate/units nil without closed postings there).
IS.HINT_SALES = 15

local function median(list)
  if #list == 0 then return nil end
  table.sort(list)
  local n = #list
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

function IS.PostHint(sales, failures, postings, now, prior)
  now = now or time()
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
  hint.lowConfidence = hint.n < A.Rate.LOW_SALES
  hint.stale = now - (list[1].t or 0) > A.Rate.STALE_DAYS * 86400
  hint.badge = A.Rate.Badge(hint)
  hint.price = math.floor(median(prices))
  -- How closed postings fared by price tier.
  local soldBy, lostBy = {}, {}
  for _, r in ipairs(sales or {}) do
    if r.postingId then soldBy[r.postingId] = (soldBy[r.postingId] or 0) + (r.qty or 0) end
  end
  for _, r in ipairs(failures or {}) do
    if r.postingId then lostBy[r.postingId] = (lostBy[r.postingId] or 0) + (r.qty or 0) end
  end
  local tiers = { atOrBelow = { sold = 0, lost = 0, S = 0, H = 0, last = 0 }, above = { sold = 0, lost = 0, S = 0, H = 0, last = 0 } }
  local exposed = A.Rate.SoldBy(sales)
  for _, p in ipairs(postings or {}) do
    if p.state ~= "pending" and p.unit and not A.Query.NoOutcome(p) then
      local t = p.unit <= hint.price and tiers.atOrBelow or tiers.above
      if p.state ~= "open" then
        t.sold = t.sold + (soldBy[p.id] or 0)
        t.lost = t.lost + (lostBy[p.id] or 0)
      end
      -- Exposure model: unit-days listed (cancels count until the cancel time, not as failures).
      local sold, days = A.Rate.PostingExposure(p, exposed[p.id], now)
      if sold then
        t.S, t.H = t.S + sold, t.H + days
        t.last = math.max(t.last, p.t or 0, exposed[p.id] and exposed[p.id].lastT or 0)
      end
    end
  end
  for key, t in pairs(tiers) do
    local units = t.sold + t.lost
    local e = { units = units > 0 and units or nil, rate = units > 0 and t.sold / units or nil }
    if t.H > 0 then
      local lambda, alpha, beta = A.Rate.Shrink(t.S, t.H, prior)
      e.lambda, e.chance = lambda, A.Rate.PSell(alpha, beta, A.Rate.HORIZON_DAYS)
      e.lowConfidence = t.S < A.Rate.LOW_SALES
      e.stale = t.last > 0 and now - t.last > A.Rate.STALE_DAYS * 86400
    end
    hint[key] = e
  end
  return hint
end

-- Post price hint for an item from the last IS.HINT_DAYS days of records (see IS.PostHint).
IS.HINT_DAYS = 90
function IS.Hint(db, item, now)
  return IS.Cached("h|" .. IS.ItemKey(item), now, function()
    local startT = now - IS.HINT_DAYS * 86400
    local recs = M.ItemRecords(db, item, startT, item.name)
    local posts = {}
    for _, p in ipairs(A.Query.PostingList(db, startT, true)) do
      if (p.t or 0) >= startT and not A.Query.IsIgnored(p.char) and M.RecMatches(p, item, item.name) then
        posts[#posts + 1] = p
      end
    end
    local prior = A.Rate.Index(db, startT, now).lambda0
    return IS.PostHint(recs.sales, recs.failures, posts, now, prior) or false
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
    local d = A.DB.ready and A.DB.Get() or nil
    local function priceOf(id) return H and H.HomePrice(id) or nil end
    local deN
    -- Measured disenchants (db.destroys) replace Auctionator's estimate from MIN_CASTS casts on.
    if d and (de or item.itemID) then
      local ok, q, il, cls = pcall(function()
        local _, _, qq, ii, _, _, _, _, _, _, _, c = GetItemInfo(item.link or item.itemID)
        return qq, ii, c
      end)
      if ok and type(q) == "number" and type(il) == "number" and (de or cls == 2 or cls == 4) then
        local v, n = A.Destroy.DisenchantValue(d, q, il, priceOf)
        if v then de, deN = v, n end
      end
    end
    local yield = item.itemID and A.Destroy.Value(item.itemID, priceOf, d) or nil
    if not de and not yield then return false end
    return { de = de, deN = deN, yield = yield }
  end)
  return v or nil
end

-- The deposit the item was last posted with: per unit, with its duration index, from the newest sale or
-- expiry of the item whose posting is still live (items are indexed: no scan of all records). nil when
-- there is none.
function IS.RecordedDeposit(db, item, now)
  local v = IS.Cached("rd|" .. IS.ItemKey(item), now, function()
    local recs = M.ItemRecords(db, item, nil, item.name)
    local best
    for _, list in ipairs({ recs.sales, recs.failures }) do
      for _, r in ipairs(list) do
        local p = r.postingId and db.postings and db.postings[r.postingId]
        if p and (p.deposit or 0) > 0 and (p.qty or 0) > 0 and newer(r, best and best.r) then
          best = { r = r, deposit = p.deposit / p.qty, duration = p.duration }
        end
      end
    end
    return best and { deposit = best.deposit, duration = best.duration } or false
  end)
  return v or nil
end

-- Auction-or-vendor verdict for the tooltip (Verdict.Compute): vendor price, home market value, the
-- item's recorded deposit, its sale rate from S (IS.Stats). Cached helpers only. nil without both prices.
function IS.Verdict(db, item, S, key, now)
  local vendor = IS.Cached("vp|" .. IS.ItemKey(item), now, function()
    return A.History and A.History.VendorPrice(item.itemID, item.link) or false
  end)
  if not vendor then return nil end
  local value = key and A.Market.ValueOf(key, now)
  local rd = IS.RecordedDeposit(db, item, now)
  return A.Verdict.Compute({ market = value and value.value, vendor = vendor,
    deposit = rd and rd.deposit, duration = rd and rd.duration, rate = S.rate,
    samples = (S.soldQty or 0) + (S.lostQty or 0) })
end

A.Data.Subscribe(IS.Invalidate)

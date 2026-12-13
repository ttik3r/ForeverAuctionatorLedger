-- Blackwater view (pure, no frames): per-AH profit, the home vs Blackwater price spread with the AH
-- cut of each side, ranked buy-and-resell candidates and the median Blackwater premium.
-- Prices come from the daily candles: db.candles (home faction AH) and db.candlesBW (Blackwater AH),
-- both candles[itemKey][day] = { o, h, l, c, n } (a one-sample candle stores only c, n, a; only c is read here). One pass over the Blackwater items, each looked up
-- on the home side by key and read over a window of N days (O(items x days), no record scans).
local A = AHLedger
local L = A.L
local U = A.Util
local Q = A.Query
local B = {}
A.Blackwater = B

B.DAYS = 14        -- window of recent days read from the candles
B.MIN_SAMPLES = 2  -- days with a price on each side (the lower of the two counts) an item needs
B.LIMIT = 8        -- candidates per direction
B.AH_ORDER = { "faction", "blackwater", "unknown" }

local function median(t)
  table.sort(t)
  local n = #t
  if n == 0 then return nil end
  return n % 2 == 1 and t[(n + 1) / 2] or (t[n / 2] + t[n / 2 + 1]) / 2
end

-- ## Per-AH profit ---------------------------------------------------------------------------------
-- Records of each AH kind in the range (records with no `ah` are "unknown"). Honors char, house, tag and
-- search filters from extra; extra.ah is ignored (this splits by AH). Same arithmetic as Query.Totals,
-- so the rows add up to its net. Returns { faction = row, blackwater = row, unknown = row, empty = bool }
-- with row = { net, gross, cut, cutPct (cut / gross, nil without sales), depositPaid, depositBack,
-- depositLost, cancelFees, spent, soldCount, soldQty, postCount, purchaseCount, empty }.
function B.PerAH(db, range, char, now, extra)
  local ex
  if extra then
    ex = {}
    for k, v in pairs(extra) do if k ~= "ah" then ex[k] = v end end
  end
  local out = {}
  for _, k in ipairs(B.AH_ORDER) do
    out[k] = { net = 0, gross = 0, cut = 0, depositPaid = 0, depositBack = 0, depositLost = 0, cancelFees = 0, spent = 0,
      soldCount = 0, soldQty = 0, postCount = 0, purchaseCount = 0, empty = true }
  end
  local start = Q.StartOf(range, now)
  db = A.Archive.View(db, start)
  local function row(r) return out[r.ah == "faction" and "faction" or r.ah == "blackwater" and "blackwater" or "unknown"] end
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, ex)) do
    local o = row(r)
    o.gross = o.gross + (r.gross or 0); o.cut = o.cut + (r.cut or 0); o.depositBack = o.depositBack + (r.depositBack or 0)
    o.soldQty = o.soldQty + (r.qty or 0); o.soldCount = o.soldCount + 1
  end
  for _, r in ipairs(Q.Filter(Q.PostingList(db, start), range, char, now, ex)) do
    local o = row(r)
    o.depositPaid = o.depositPaid + (r.deposit or 0); o.postCount = o.postCount + 1
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now, ex)) do
    local o = row(r)
    o.depositLost = o.depositLost + (r.depositLost or 0)
    if r.kind == "cancelled" then o.cancelFees = o.cancelFees + (r.fee or 0) end
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, ex)) do
    local o = row(r)
    o.spent = o.spent + (r.price or 0); o.purchaseCount = o.purchaseCount + 1
  end
  local any = false
  for _, k in ipairs(B.AH_ORDER) do
    local o = out[k]
    o.net = o.gross + o.depositBack - (o.cut + o.depositPaid + o.spent + o.cancelFees)
    o.cutPct = o.gross > 0 and o.cut / o.gross or nil
    o.empty = o.soldCount + o.postCount + o.purchaseCount + o.depositLost + o.cancelFees == 0
    if not o.empty then any = true end
  end
  out.empty = not any
  return out
end

-- ## Spread ----------------------------------------------------------------------------------------

-- Median close and day counts of one item over the last `days` days (ending today), from both sides, then the
-- newest priced day and its candle (read-only: it carries the listed quantity `a` and the sample time `t`).
local function readSide(byDay, today, days, set)
  local closes, n, lastDay, last = {}, 0, nil, nil
  if byDay then
    for d = today - days + 1, today do
      local c = byDay[d]
      if c and c.c then closes[#closes + 1] = c.c; n = n + 1; lastDay, last = d, c; if set then set[d] = true end end
    end
  end
  return median(closes), n, lastDay, last
end

local function confidence(paired, samples)
  if paired >= 3 then return "high" end
  if samples >= 3 then return "medium" end
  return "low"
end

-- Spread of one item between the two AHs. nil without a price on either side.
-- opts = { days, minSamples }. Returns { key, home, bw (median closes, copper), homeDays, bwDays, paired
-- (days with both prices), samples (min of the two day counts), enough (samples >= minSamples),
-- confidence ("high": 3+ paired days, "medium": 3+ days on each side, "low"), premium (bw / home - 1),
-- toHome = buy on Blackwater, sell at home: profit (home x (1 - home cut) - bw) and roi,
-- toBW = buy at home, sell on Blackwater: profit (bw x (1 - Blackwater cut) - home) and roi,
-- homeDay / homeLast, bwDay / bwLast = the newest priced day on each side and its candle (read-only) }.
-- Deposits are not part of the profit (they come back when the item sells).
function B.Spread(itemKey, now, opts, db)
  opts = opts or {}
  db = db or A.DB.Get()
  local M = A.Market
  local today = M.DayOf(now)
  local days, minS = opts.days or B.DAYS, opts.minSamples or B.MIN_SAMPLES
  local homeSet = {}
  local home, hn, homeDay, homeLast = readSide((db.candles or {})[itemKey], today, days, homeSet)
  local bwSet = {}
  local bw, bn, bwDay, bwLast = readSide((db.candlesBW or {})[itemKey], today, days, bwSet)
  if not home or not bw or home <= 0 or bw <= 0 then return nil end
  local paired = 0
  for d in pairs(bwSet) do if homeSet[d] then paired = paired + 1 end end
  local samples = math.min(hn, bn)
  local s = { key = itemKey, home = home, bw = bw, homeDays = hn, bwDays = bn, paired = paired, samples = samples,
    enough = samples >= minS, confidence = confidence(paired, samples), premium = bw / home - 1,
    homeDay = homeDay, homeLast = homeLast, bwDay = bwDay, bwLast = bwLast }
  local pHome = home * (1 - U.Cut("faction")) - bw
  local pBW = bw * (1 - U.Cut("blackwater")) - home
  s.toHome = { profit = pHome, roi = pHome / bw }
  s.toBW = { profit = pBW, roi = pBW / home }
  return s
end

-- ## Candidates and premium ---------------------------------------------------------------------------

-- Spreads of every item with candles on both sides and enough samples.
local function spreads(db, now, opts)
  local list = {}
  for key in pairs(db.candlesBW or {}) do
    if (db.candles or {})[key] then
      local s = B.Spread(key, now, opts, db)
      if s and s.enough then list[#list + 1] = s end
    end
  end
  return list
end

local function label(s)
  local d = A.Market.ParseKey(s.key)
  local id = (d.kind == "item" or d.kind == "gear") and d.itemID or nil
  s.itemID = id
  s.name = (id and A.Market.NameOf(id)) or (d.kind == "name" and d.name) or (id and (L["Item %s"]:format(id))) or s.key
  return s
end

local function ranked(list, dir, limit, min)
  local pos = {}
  for _, s in ipairs(list) do if s[dir].profit > 0 and s[dir].profit >= min then pos[#pos + 1] = s end end
  table.sort(pos, function(a, b)
    if a[dir].profit ~= b[dir].profit then return a[dir].profit > b[dir].profit end
    return a.key < b.key
  end)
  local out = {}
  for i = 1, math.min(limit, #pos) do
    local s = pos[i]
    out[i] = label({ key = s.key, home = s.home, bw = s.bw, profit = s[dir].profit, roi = s[dir].roi,
      samples = s.samples, paired = s.paired, confidence = s.confidence, premium = s.premium })
  end
  return out
end

-- Items with prices on both sides ranked by cut-adjusted profit per unit, at least the minimum deal profit
-- (Market.MinDealProfit). opts = { days, minSamples, limit }. Returns { toHome = { rows }, toBW = { rows }, count }
-- where count is the items compared; rows = { key, itemID, name, home, bw, profit, roi, samples, paired, confidence,
-- premium }.
function B.Candidates(db, now, opts)
  opts = opts or {}
  local limit = opts.limit or B.LIMIT
  local list = spreads(db, now, opts)
  local min = A.Market.MinDealProfit(db.settings)
  return { toHome = ranked(list, "toHome", limit, min), toBW = ranked(list, "toBW", limit, min), count = #list }
end

-- ## Flips -------------------------------------------------------------------------------------------

-- When the newest price of a side was taken: its candle's sample time when stored, else the end of its day (so at
-- least that old); nil for a price of today with no sample time ("today").
local function priceTime(day, candle, today)
  if candle and candle.t then return tonumber(candle.t) end
  if day and day < today then return A.Market.DayStart(day + 1) end
  return nil
end

-- The item id of a row, and the name of a key that has no item (a pet): the shown rows get their item name from the page.
local function itemOf(r)
  local d = A.Market.ParseKey(r.key)
  r.itemID = (d.kind == "item" or d.kind == "gear") and d.itemID or nil
  r.name = not r.itemID and (d.kind == "name" and d.name or r.key) or nil
  return r
end

local DIRS = { "toBW", "toHome" }

local function trustOf(s, itemID, sellAH, buy, cut, now)
  if not (itemID and A.Trust) then return nil end
  -- our own candles only: Auctionator's one history mixes both houses' lows into the faction usual price
  local ok, ctx = pcall(A.Trust.Context, itemID, now, nil, sellAH, s.key, { noHistory = true })
  if not ok then return nil end
  local ok2, t = pcall(A.Trust.Assess, ctx, buy, cut, { flip = true })
  return ok2 and t or nil
end

-- Every item with prices on both AHs that is cheaper on one than it resells for on the other, both directions (the
-- 14-day medians of Spread, after the cut of the selling AH), best profit first, no row cap. A row is one item in
-- one direction, from at least the minimum deal profit (Market.MinDealProfit). opts = { days, minSamples }.
-- Returns { rows, count (items compared) }; row = { key, itemID, name, dir ("toBW" = buy at home, sell on Blackwater;
-- "toHome" = buy on Blackwater, sell at home), buyAH, sellAH ("faction" | "blackwater"), buy, sell (14-day medians),
-- afterCut (sell less the selling AH's cut), cut, profit, roi (profit / buy), listed (units on the buy side at its
-- newest price, nil when unknown), priceAt (when that price was taken, nil = today: the page turns it into an age), samples, paired, confidence,
-- trust (Trust.Assess on the selling AH's data at the buy price; nil without an item id) }.
-- Trust is read for the profitable rows only (one Trust.Context each): call once per refresh, not per frame.
function B.Flips(db, now, opts)
  opts = opts or {}
  local list = spreads(db, now, opts)
  local min = A.Market.MinDealProfit(db.settings)
  local today = A.Market.DayOf(now)
  local cuts, rows = { faction = U.Cut("faction"), blackwater = U.Cut("blackwater") }, {}
  for _, s in ipairs(list) do
    for _, dir in ipairs(DIRS) do
      local d = s[dir]
      if d.profit > 0 and d.profit >= min then
        local toBW = dir == "toBW"
        local buyAH, sellAH = toBW and "faction" or "blackwater", toBW and "blackwater" or "faction"
        local buy, sell = toBW and s.home or s.bw, toBW and s.bw or s.home
        local day, candle = toBW and s.homeDay or s.bwDay, toBW and s.homeLast or s.bwLast
        local at = priceTime(day, candle, today)
        -- the buy price must be as fresh as a Sniper deal's (DealMath.MAX_AGE): an older one is a guess, not a flip
        if not (at and now - at > A.DealMath.MAX_AGE * 86400) then
          local r = itemOf({ key = s.key, dir = dir, buyAH = buyAH, sellAH = sellAH, buy = buy, sell = sell,
            cut = cuts[sellAH], profit = d.profit, roi = d.roi, listed = candle and candle.a, priceAt = at,
            samples = s.samples, paired = s.paired, confidence = s.confidence })
          r.afterCut = sell * (1 - r.cut)
          r.trust = trustOf(s, r.itemID, sellAH, buy, r.cut, now)
          rows[#rows + 1] = r
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    if a.key ~= b.key then return a.key < b.key end
    return a.dir < b.dir
  end)
  return { rows = rows, count = #list }
end

-- Median Blackwater premium over the home price (0.45 = 45% higher) across items seen on both.
-- Returns { median (nil without items), count, confidence } (confidence from the item count: 10+ high, 4+ medium).
function B.Premium(db, now, opts)
  local list, vals = spreads(db, now, opts), {}
  for i, s in ipairs(list) do vals[i] = s.premium end
  local n = #vals
  return { median = median(vals), count = n, confidence = n >= 10 and "high" or n >= 4 and "medium" or "low" }
end

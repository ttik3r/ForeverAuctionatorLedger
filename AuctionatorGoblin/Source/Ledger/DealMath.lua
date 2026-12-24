-- Deal math (AGB-343): the one place for how much Auctionator's price data can be trusted, what an item really
-- sells for, how fast the market takes it and what a deal is expected to make. The screeners (Sniper
-- recommendations, Disenchant and Vendor deals) and Plan read it; docs/deal-math.md has the formulas and the
-- backtests behind every constant. Pure Lua apart from Quality and KeyAge, which read the game's data.
--
-- API
--   QualityOf(history, candles, current, age, now, day0) -> q   from plain inputs (history: oldest-first
--       { day, low, available } of Auctionator; candles: [day] = { c, a } of our recorder or nil; current: the
--       current price or nil; age: days since the current price, nil = unknown). q = { days (days with a price in the
--       last WINDOW), median (their plain median), price (the recency-weighted median, half-life HALF_LIFE days),
--       sigma (robust log volatility: 1.4826 x the median absolute deviation of the log daily lows), safe (price x
--       exp(-RISK_Z x sigma)), current, age, volume (median units listed a day), listed (units listed on the newest
--       day), demand (units the market cleared a day: mean drop of the listed units between consecutive days; nil
--       under MIN_PAIRS pairs), pairs, flooded (today's listed units over FLOOD x the median of the days before and
--       FLOOD_MIN or more over it: a wave of new listings, after which a dip stays low), prev (the low of the newest
--       day before the newest priced day; nil when there is none), gap (days without a price between prev's day and
--       the newest priced day; nil without prev), held (the previous low was already under FRESH x the usual price: a
--       low that held for 2 scans is the new price, so today's cheap price is no new dip; only at HELD_VOLUME units
--       listed a day or more: on a thinner item it is most likely the same listing, unbought), ok (enough data to trust),
--       reason (nil | "noPrice" | "stale" | "thin" | "volatile") }
--   Quality(key, now, ah) -> q   the same from the game's data at an AH ("blackwater": our Blackwater candles and
--       Auctionator's current price only while it is the neutral one), cached a minute per History.Stamp
--   KeyAge(key, now)   days since Auctionator last priced the key: an item id key History.AuctionAge, any other key
--       (gear variants) its own newest priced day (History.LastDay) within 60 days; nil = unknown
--   SellPrice(q, buying) -> copper per unit before the AH cut, nil when q is not ok: buying = true for a unit bought at
--       today's dip (the dip is yours: q.safe), else min(q.safe, today's current price) less UNDERCUT. A dip that is no
--       longer new (q.held) or not known to be new (q.gap > 0: the price may have fallen on a day without a scan and
--       held since) is no dip: the unit resells under today's price like any other
--   Demand(q, ownPerDay, mult) -> units a day the market takes (max of MARKET_SHARE x the market's drops and your own
--       pace, x mult for an event; your own pace counts sales and is not discounted), nil when neither is known
--   DaysOfSupply(listed, demand) -> days the units listed last at that demand (math.huge without demand)
--   BuyDays(qty, perDay) -> days of the market's sales that qty units are (qty / perDay), nil without a quantity or a pace
--   BuyWarn(qty, perDay) -> the days, rounded, when they come to more than BUY_DAYS_WARN (the buy panels warn then; the
--       purchase is never changed or blocked), else nil; nil too when the pace is unknown
--   SalesPerDay(itemID, now, ah) -> units a day the market takes at that AH (Market's demand: the market's drops and your
--       own sales), nil when unknown; reads the game's data like Quality
--   Sold(demand, days, units, listed) -> units of `units` expected to sell within `days`: you undercut, so the
--       demand reaches your units first, but each competing unit listed takes QUEUE_SHARE of a place in the queue:
--       units x (1 - exp(-demand x days / (units + QUEUE_SHARE x listed)))
--   Marginal(demand, days, k, listed) -> chance the k-th unit you list sells within `days` (Sold(k) - Sold(k - 1))
--   EV(units, sold, sellNet, cost, deposit, reposts) -> expected copper: sold x sellNet - (units - sold) x deposit x
--       reposts - cost (an unsold unit is worth nothing at the horizon: the conservative reading)
--   Market(q, own, mult) -> the item's market: q, own (your sell chance when it rests on postings of yours), demand,
--       listed, sell, buySell, ok, reason (q's, "noDemand" or "thin")
--   OwnScale(p, m, days) -> the market's chance p (of units on m's market selling within `days`) with your own sell
--       chance (m.own, at the same horizon) blended in: p x (1 + w x (own / p1 - 1)), at most 1, where p1 is the
--       market's chance for one unit and w = n / (n + OWN_K) for your n closed postings, sold or not. Few postings
--       of yours: about the market's chance; many: yours, a record of not selling included
local A = AGB
local DM = {}
A.DealMath = DM

DM.WINDOW = 14        -- days of price data read (Market.VALUE_DAYS)
DM.MIN_DAYS = 3       -- days with a price before a price is trusted (Market.VALUE_MIN_DAYS)
DM.HALF_LIFE = 3      -- days: a day's weight halves every HALF_LIFE days back
DM.MAX_AGE = 3        -- days since the current price after which it is stale (Sniper.MAX_AGE_DAYS)
DM.MAX_SIGMA = 0.5    -- log volatility from which a price is too noisy to plan on
DM.RISK_Z = 0.7       -- the safe price is beaten by the next days' low in 70% of past dips
DM.UNDERCUT = 1       -- copper under today's lowest listing
DM.MIN_PAIRS = 2      -- consecutive-day pairs before the market's demand is read
DM.MARKET_SHARE = 0.4 -- share of the market's listing drops read as sales (drops hold expirations and cancels too, AGB-549)
DM.QUEUE_SHARE = 0.05 -- share of a queue place each competing listed unit takes
DM.MIN_VOLUME = 5     -- units listed a day under which the price error doubles
DM.FLOOD = 1.5       -- today's listed units over this x the usual: a flood, not a lone cheap listing
DM.FLOOD_MIN = 5     -- and this many units over the usual: on a thin item a few more listings are noise, not a wave
DM.FRESH = 0.85      -- a previous low under this x the usual price: the dip is not new (it held for 2 scans)
DM.HELD_VOLUME = 25  -- median units listed a day from which a low that held is the new price, not one unbought listing
DM.BUY_DAYS_WARN = 3  -- a purchase of more days of the market's sales than this shows a warning
DM.OWN_K = 5         -- closed postings of yours at which your own sell chance weighs as much as the market's

local LOG_MAD = 1.4826

local function median(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- Weighted median of values vals with weights ws (the value where half the weight is reached, from the low end).
local function weightedMedian(vals, ws)
  local idx, total = {}, 0
  for i = 1, #vals do idx[i] = i; total = total + ws[i] end
  table.sort(idx, function(a, b) return vals[a] < vals[b] end)
  local acc = 0
  for _, i in ipairs(idx) do
    acc = acc + ws[i]
    if acc >= total / 2 then return vals[i] end
  end
end

function DM.QualityOf(history, candles, current, age, now, day0)
  day0 = day0 or A.Market.Day0()
  local today = A.Market.DayOf(now, day0)
  local from = today - DM.WINDOW + 1
  local byDay = {}
  for _, h in ipairs(history or {}) do
    if h.day and h.day >= from and h.day <= today and h.low and h.low > 0 then
      byDay[h.day] = { close = h.low, avail = h.available }
    end
  end
  if candles then
    for day = from, today do
      local c = candles[day]
      if c and c.c and c.c > 0 then
        local e = byDay[day] or {}
        e.close, e.avail = c.c, c.a or e.avail
        byDay[day] = e
      end
    end
  end
  local vals, ws, logs, avails = {}, {}, {}, {}
  local newest, prev, prevDay, listed, listedDay, sum, pairs_ = nil, nil, nil, nil, nil, 0, 0
  for day = from, today do
    local e = byDay[day]
    if e then
      vals[#vals + 1] = e.close
      ws[#ws + 1] = 0.5 ^ ((today - day) / DM.HALF_LIFE)
      logs[#logs + 1] = math.log(e.close)
      if e.avail then
        avails[#avails + 1] = e.avail
        listed, listedDay = e.avail, day
        local p = byDay[day - 1]
        if p and p.avail then sum, pairs_ = sum + math.max(0, p.avail - e.avail), pairs_ + 1 end
      end
      prev, prevDay, newest = newest and byDay[newest].close or nil, newest, day
    end
  end
  current = type(current) == "number" and current > 0 and current or nil
  local before = {}
  for i = 1, #avails - 1 do before[i] = avails[i] end
  local usual = median(before)
  local q = { days = #vals, current = current, age = age, volume = median(avails), listed = listed, pairs = pairs_,
    demand = pairs_ >= DM.MIN_PAIRS and sum / pairs_ or nil,
    prev = prev, gap = prevDay and newest - prevDay - 1 or nil,
    flooded = listedDay == today and usual and usual > 0 and listed > DM.FLOOD * usual
      and listed - usual >= DM.FLOOD_MIN or false }
  if q.age == nil and newest then q.age = today - newest end
  if #vals > 0 then
    q.median = median({ unpack(vals) })
    q.price = weightedMedian(vals, ws)
    local ml = median({ unpack(logs) })
    local dev = {}
    for i, l in ipairs(logs) do dev[i] = math.abs(l - ml) end
    q.sigma = LOG_MAD * median(dev)
    q.safe = math.floor(q.price * math.exp(-DM.RISK_Z * q.sigma))
    q.held = prev ~= nil and prev < DM.FRESH * q.price and (q.volume or 0) >= DM.HELD_VOLUME
  end
  if not (q.price or current) then q.reason = "noPrice"
  elseif not q.age or q.age > DM.MAX_AGE then q.reason = "stale"
  elseif q.days < DM.MIN_DAYS then q.reason = "thin"
  elseif q.sigma >= DM.MAX_SIGMA then q.reason = "volatile" end
  q.ok = q.reason == nil
  return q
end

function DM.KeyAge(key, now)
  local H = A.History
  if not H then return nil end
  key = tostring(key)
  local id = tonumber(key:match("^(%d+)$"))
  if id then return H.AuctionAge(id) end
  local today = A.Market.DayOf(now or time(), A.Market.Day0())
  local last = H.LastDay(key)
  if not last or last < today - 60 then return nil end
  return math.max(0, today - last)
end

-- Quality's results: valid while the db and the price data (History.Stamp) stay, each for a minute of `now`.
local cache, cacheDB, cacheStamp = {}, nil, nil
local TTL = 60

function DM.Quality(key, now, ah)
  key = tostring(key)
  now = now or time()
  local H, M = A.History, A.Market
  local db = A.DB.ready and A.DB.Get() or {}
  local stamp = H and H.Stamp() or 0
  if db ~= cacheDB or stamp ~= cacheStamp then cache, cacheDB, cacheStamp = {}, db, stamp end
  local bw = ah == "blackwater"
  local ck = bw and ("bw|" .. key) or key
  local e = cache[ck]
  if e and now >= e.t and now - e.t < TTL then return e.q end
  local day0 = M.Day0()
  local q
  if bw then
    local cur, neutral
    if H then
      local d = M.ParseKey(key)
      if d.kind == "item" and H.Current then cur, neutral = H.Current(d.itemID) end
      if not cur and H.PriceByKey then cur, neutral = H.PriceByKey(key) end
    end
    q = DM.QualityOf(nil, (db.candlesBW or {})[key], neutral and cur or nil, nil, now, day0)
  else
    local hist = H and H.History(key, M.DayOf(now, day0) - DM.WINDOW + 1) or {}
    q = DM.QualityOf(hist, (db.candles or {})[key], M.CurrentPrice(key), DM.KeyAge(key, now), now, day0)
  end
  cache[ck] = { t = now, q = q }
  return q
end

function DM.SellPrice(q, buying)
  if not (q and q.ok and q.safe and q.safe > 0) then return nil end
  local live = q.current and q.age and q.age <= 1
  if not live or (buying and not q.held and (q.gap or 0) == 0) then return q.safe end
  return math.max(1, math.min(q.safe, q.current - DM.UNDERCUT))
end

function DM.Demand(q, ownPerDay, mult)
  local m = (q and q.demand or 0) * DM.MARKET_SHARE
  local own = type(ownPerDay) == "number" and ownPerDay or 0
  local d = math.max(m, own)
  if d <= 0 then return nil end
  return d * (mult or 1)
end

function DM.DaysOfSupply(listed, demand)
  if not (demand and demand > 0) then return math.huge end
  return (listed or 0) / demand
end

function DM.BuyDays(qty, perDay)
  if not (type(qty) == "number" and qty > 0 and type(perDay) == "number" and perDay > 0) then return nil end
  return qty / perDay
end

function DM.BuyWarn(qty, perDay)
  local days = DM.BuyDays(qty, perDay)
  if not days then return nil end
  days = math.floor(days + 0.5)
  return days > DM.BUY_DAYS_WARN and days or nil
end

function DM.Sold(demand, days, units, listed)
  if not (demand and demand > 0 and units and units > 0) then return 0 end
  return units * (1 - math.exp(-demand * days / (units + DM.QUEUE_SHARE * (listed or 0))))
end

function DM.Marginal(demand, days, k, listed)
  return DM.Sold(demand, days, k, listed) - DM.Sold(demand, days, k - 1, listed)
end

function DM.EV(units, sold, sellNet, cost, deposit, reposts)
  return sold * sellNet - (units - sold) * (deposit or 0) * (reposts or 1) - cost
end

-- The market of an item from its price data q (DM.Quality), your own sell chance own (SellChance.Chance at the
-- horizon) and an event's demand multiplier mult (nil = 1): { q, own (own when it rests on sales of yours, else nil),
-- demand (units a day: DM.Demand of the market's pace and yours), listed, sell (DM.SellPrice of what you hold or
-- craft), buySell (of a unit bought at today's dip), ok, reason (nil | the q.reason | "noDemand" | "thin": under
-- DM.MIN_VOLUME listed a day and no sales of yours) }.
function DM.Market(q, own, mult)
  local mine = own and own.confidence ~= "inferred" and own or nil
  local m = { q = q, own = mine, listed = q.listed,
    demand = DM.Demand(q, mine and (mine.sold or 0) / A.SellChance.WINDOW_DAYS, mult),
    sell = DM.SellPrice(q, false), buySell = DM.SellPrice(q, true) }
  m.reason = q.reason or (not m.demand and "noDemand") or (not mine and (q.volume or 0) < DM.MIN_VOLUME and "thin") or nil
  m.ok = m.reason == nil
  return m
end

-- Units a day the market of an item takes at ah (nil = the open AH): DM.Market's demand from its price data and your own
-- 24 h sell chance. nil when neither shows sales.
function DM.SalesPerDay(itemID, now, ah)
  now = now or time()
  local SC = A.SellChance
  local db = A.DB.ready and A.DB.Get() or nil
  local own = SC and db and SC.Chance(itemID, { db = db, now = now, ah = ah }) or nil
  return DM.Market(DM.Quality(tostring(itemID), now, ah), own).demand
end

-- Your own sell chance (m.own, from DM.Market, at the horizon days) blended into the market's chance p within days
-- (AGB-359). It scales p by how your chance compares with the market's for one unit, weighted by your closed
-- postings: a cap of your own chance under-predicted the chance to sell when it rested on few postings, and a weight
-- of sales alone would ignore postings that never sold.
function DM.OwnScale(p, m, days)
  local own = m.own
  local n = own and own.chance and own.closed or 0
  if n <= 0 then return p end
  local p1 = DM.Sold(m.demand, days, 1, m.listed)
  if p1 <= 0 then return p end
  local w = n / (n + DM.OWN_K)
  return math.min(1, p * (1 + w * (own.chance / p1 - 1)))
end

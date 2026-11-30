-- Own price recorder: after every Auctionator scan (RegisterForDBUpdate) sample the
-- current price of tracked items and fold it into per-day candles
-- AHLEDGER_DB.candles[itemKey][day] = { o, h, l, c, n, a } (home faction data); samples taken while a
-- Blackwater AH is open go to AHLEDGER_DB.candlesBW with the same shape. A one-sample candle (n = 1) stores
-- only { c, n, a } (open, high and low all equal the close; saves half the file). Days use the Market
-- numbering (Auctionator's day 0). Passes run in batches across frames; an update
-- that fires during a pass schedules exactly one more pass.
local A = AHLedger
local M = A.Market
local H = A.History
local U = A.Util
local P = {}
A.Prices = P

P.BATCH = 200
P.DEFAULT_DAYS = 365
P.state = { running = false, pending = false, passes = 0, tracked = 0, lastT = nil, lastDuration = nil }

-- Overridable in tests: after(fn) runs fn on a later frame; clock() is seconds.
function P.after(fn)
  if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end
function P.clock() return (GetTime and GetTime()) or os.clock() end

local function settings() return A.DB.Get().settings end

function P.CandleDays()
  local d = tonumber(settings().candleDays)
  return (d and d > 0) and d or P.DEFAULT_DAYS
end

local function median(t)
  table.sort(t)
  local n = #t
  if n == 0 then return nil end
  return n % 2 == 1 and t[(n + 1) / 2] or (t[n / 2] + t[n / 2 + 1]) / 2
end

-- Median close of the 7 days before `day` (needs 3 or more days), or nil.
local function recentMedian(byDay, day)
  local closes = {}
  for d = day - 7, day - 1 do
    local c = byDay[d]
    if c and c.c then closes[#closes + 1] = c.c end
  end
  if #closes < 3 then return nil end
  return median(closes)
end

-- Fold one sample (copper) into candles[key][day]. avail is optional. Returns the candle (nil when a
-- sample outside 0.5x..2.5x of the 7-day median close would start a day: it is dropped).
-- Such a sample on an existing candle counts in n but stays out of h, l and c.
function P.Fold(candles, key, day, price, avail)
  local byDay = candles[key]
  if not byDay then byDay = {}; candles[key] = byDay end
  local c = byDay[day]
  local med = recentMedian(byDay, day)
  if med and (price < med * 0.5 or price > med * 2.5) then
    if not c then return nil end
    c.n = c.n + 1
    return c
  end
  if not c then
    c = { c = price, n = 1 }
    byDay[day] = c
  else
    if not c.h then c.o, c.h, c.l = c.c, c.c, c.c end -- a compact one-sample candle gets its fields back
    if price > c.h then c.h = price end
    if price < c.l then c.l = price end
    c.c = price
    c.n = c.n + 1
  end
  if avail then c.a = avail end
  return c
end

-- Drop days older than keepDays before today; empty items go too. Returns days removed.
function P.Prune(candles, today, keepDays)
  local cut, removed = today - keepDays, 0
  for key, byDay in pairs(candles) do
    for day in pairs(byDay) do
      if day < cut then byDay[day] = nil; removed = removed + 1 end
    end
    if next(byDay) == nil then candles[key] = nil end
  end
  return removed
end

-- Keys to sample: items we traded + watchlist pins; every Auctionator key when allIter is given.
-- Name-only keys ("n:...") have no price and are skipped. Returns array of keys.
function P.TrackedKeys(db, set, now, allIter)
  local seen, out = {}, {}
  local function add(k)
    if type(k) == "string" and not seen[k] and not k:find("^n:") then seen[k] = true; out[#out + 1] = k end
  end
  local _, order = M.OurItems(db, now)
  for _, it in ipairs(order) do add(it.key) end
  if type(set.watchlist) == "table" then for _, k in ipairs(set.watchlist) do add(tostring(k)) end end
  if allIter then for k in allIter do add(k) end end
  return out
end

-- price, available for a key (nil when Auctionator has no price). The price is whatever the last scan
-- wrote: P.Run files it under the AH that is open (neutral prices go to candlesBW).
function P.Sample(key, withAvail, day)
  local d = M.ParseKey(key)
  local price = (d.kind == "item" and H.Current(d.itemID)) or H.PriceByKey(key)
  if type(price) ~= "number" or price <= 0 then return nil end
  local avail
  if withAvail then
    local hist = H.History(key)
    local last = hist[#hist]
    if last and last.day == day then avail = last.available end
  end
  return price, avail
end

local function finish(st, started)
  st.running = false
  st.passes = st.passes + 1
  st.lastT = time()
  st.lastDuration = P.clock() - started
  if st.pending then st.pending = false; P.Run() end
end

-- Start a pass now, or remember to run one more when the current pass ends.
function P.Run()
  local st = P.state
  if st.running then st.pending = true; return end
  if not (A.DB.ready and M) then return end
  local set = settings()
  if set.recordPrices == false then return end
  local db = A.DB.Get()
  local now = time()
  local keys = P.TrackedKeys(db, set, now, set.recordAllPrices and H.Keys() or nil)
  local withAvail = not set.recordAllPrices
  local day = M.DayOf(now)
  db.candles = db.candles or {}
  db.candlesBW = db.candlesBW or {}
  local target = U.AH() == "blackwater" and db.candlesBW or db.candles
  st.running, st.tracked = true, #keys
  local started, i = P.clock(), 1
  local function step()
    local last = math.min(i + P.BATCH - 1, #keys)
    for j = i, last do
      local ok, price, avail = pcall(P.Sample, keys[j], withAvail, day)
      if ok and price then P.Fold(target, keys[j], day, price, avail) end
    end
    i = last + 1
    if i > #keys then finish(st, started) else P.after(step) end
  end
  P.after(step)
end

function P.OnUpdate() P.Run() end

function P.Status()
  local db, st = A.DB.Get(), P.state
  local items, days = 0, 0
  for _, byDay in pairs(db.candles or {}) do
    items = items + 1
    for _ in pairs(byDay) do days = days + 1 end
  end
  return { tracked = st.tracked, items = items, candles = days, passes = st.passes,
    lastT = st.lastT, lastDuration = st.lastDuration, running = st.running }
end

function P.Install()
  local db = A.DB.Get()
  db.candles = db.candles or {}
  db.candlesBW = db.candlesBW or {}
  if M then
    P.Prune(db.candles, M.DayOf(time()), P.CandleDays())
    P.Prune(db.candlesBW, M.DayOf(time()), P.CandleDays())
  end
  P.registered = H.RegisterForDBUpdate(P.OnUpdate)
end

A.OnReady(P.Install)

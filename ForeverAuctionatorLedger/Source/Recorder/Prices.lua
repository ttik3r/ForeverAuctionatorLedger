-- Own price recorder: after every Auctionator scan (RegisterForDBUpdate) sample the
-- current price of tracked items and fold it into per-day candles
-- AHLEDGER_DB.candles[itemKey][day] = { o, h, l, c, n, a } (home faction data); samples taken while a
-- Blackwater AH is open go to AHLEDGER_DB.candlesBW with the same shape. A one-sample candle (n = 1) stores
-- only { c, n, a } (open, high and low all equal the close; saves half the file). Days use the Market
-- numbering (Auctionator's day 0). Passes run in batches across frames; an update
-- that fires during a pass schedules exactly one more pass.
-- Quality: samples after an Auctionator full or incremental scan (ScanComplete event, when reachable) are
-- "full"; every other update is "partial" (a browse or one-item search). A day's candle is built from full
-- samples; a day with only partial samples gets a candle marked src = "p", dropped for the full samples
-- when a full scan arrives. Partial passes only sample keys whose price changed. a is the day max.
-- Candles older than candleDays roll up into weekly buckets AHLEDGER_DB.weeks / weeksBW
-- [itemKey][weekStartDay] = { o, h, l, c, n, a }, pruned past candleWeeks (156).
local A = AHLedger
local M = A.Market
local H = A.History
local U = A.Util
local P = {}
A.Prices = P

P.BATCH = 200
P.DEFAULT_DAYS = 365
P.DEFAULT_WEEKS = 156
P.state = { running = false, pending = false, passes = 0, tracked = 0, lastT = nil, lastDuration = nil }

-- Overridable in tests: after(fn) runs fn on a later frame; clock() is seconds.
function P.after(fn)
  if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end
function P.clock() return (GetTime and GetTime()) or ((os and os.clock) or time)() end

local function settings() return A.DB.Get().settings end

function P.CandleDays()
  local d = tonumber(settings().candleDays)
  return (d and d > 0) and d or P.DEFAULT_DAYS
end

function P.CandleWeeks()
  local w = tonumber(settings().candleWeeks)
  return (w and w > 0) and w or P.DEFAULT_WEEKS
end

-- First day (Market numbering) of the 7-day bucket holding day.
function P.WeekOf(day) return math.floor(day / 7) * 7 end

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

-- Fold one sample (copper) into candles[key][day]. avail is optional (the day max is kept). full is false
-- for a partial-scan sample (nil counts as full). Returns the candle (nil when a sample outside 0.5x..2.5x
-- of the 7-day median close would start a day: it is dropped) and whether a candle changed.
-- Such a sample on an existing candle counts in n but stays out of h, l and c.
-- A partial sample starts a candle marked src = "p" and folds into it; a full sample replaces such a
-- candle; a partial sample on a full candle is ignored.
function P.Fold(candles, key, day, price, avail, full)
  local byDay = candles[key]
  if not byDay then byDay = {}; candles[key] = byDay end
  local partial = full == false
  local c = byDay[day]
  if c then
    if partial and c.src ~= "p" then return c, false end
    if not partial and c.src == "p" then c = { a = c.a } end
  end
  local med = recentMedian(byDay, day)
  if med and (price < med * 0.5 or price > med * 2.5) then
    if not (c and c.c) then return nil, false end
    c.n = c.n + 1
    return c, true
  end
  if not (c and c.c) then
    local keepA = c and c.a
    c = { c = price, n = 1, a = keepA }
    if partial then c.src = "p" end
    byDay[day] = c
  else
    if not c.h then c.o, c.h, c.l = c.c, c.c, c.c end -- a compact one-sample candle gets its fields back
    if price > c.h then c.h = price end
    if price < c.l then c.l = price end
    c.c = price
    c.n = c.n + 1
  end
  if avail and (not c.a or avail > c.a) then c.a = avail end
  return c, true
end

-- Merge one day candle into a weekly bucket { o, h, l, c, n, a }. Days arrive oldest first, and later
-- prunes only roll newer days, so the close is always the latest merged day's.
local function addToWeek(w, c)
  local o = c.o or c.c
  if not w.o then
    w.o, w.h, w.l, w.c, w.n, w.a = o, c.h or c.c, c.l or c.c, c.c, c.n or 1, c.a
    return
  end
  if (c.h or c.c) > w.h then w.h = c.h or c.c end
  if (c.l or c.c) < w.l then w.l = c.l or c.c end
  w.c = c.c
  w.n = w.n + (c.n or 1)
  if c.a and (not w.a or c.a > w.a) then w.a = c.a end
end

-- Drop days older than keepDays before today; empty items go too. When weeks is given the dropped days
-- roll up into weeks[key][weekStart] instead of vanishing. Returns days removed.
function P.Prune(candles, today, keepDays, weeks)
  local cut, removed = today - keepDays, 0
  for key, byDay in pairs(candles) do
    local old
    for day in pairs(byDay) do
      if day < cut then old = old or {}; old[#old + 1] = day end
    end
    if old then
      table.sort(old)
      for _, day in ipairs(old) do
        if weeks then
          local wk = weeks[key]
          if not wk then wk = {}; weeks[key] = wk end
          local ws = P.WeekOf(day)
          local w = wk[ws]
          if not w then w = {}; wk[ws] = w end
          addToWeek(w, byDay[day])
        end
        byDay[day] = nil; removed = removed + 1
      end
    end
    if next(byDay) == nil then candles[key] = nil end
  end
  return removed
end

-- Drop weekly buckets older than keepWeeks weeks before today. Returns buckets removed.
function P.PruneWeeks(weeks, today, keepWeeks)
  local cut, removed = today - keepWeeks * 7, 0
  for key, wk in pairs(weeks) do
    for ws in pairs(wk) do
      if ws + 6 < cut then wk[ws] = nil; removed = removed + 1 end
    end
    if next(wk) == nil then weeks[key] = nil end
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
  for _, k in ipairs(M.WatchItems(set)) do add(tostring(k)) end
  if allIter then for k in allIter do add(k) end end
  return out
end

-- Current price for a key (nil when Auctionator has no price). The price is whatever the last scan
-- wrote: P.Run files it under the AH that is open (neutral prices go to candlesBW).
function P.Sample(key)
  local d = M.ParseKey(key)
  local price = (d.kind == "item" and H.Current(d.itemID)) or H.PriceByKey(key)
  if type(price) ~= "number" or price <= 0 then return nil end
  return price
end

local function finish(st, started, changed)
  st.running = false
  st.passes = st.passes + 1
  if changed then H.Bump() end -- a candle changed: price-derived caches (History.Stamp) rebuild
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
  -- A pass after a scan-complete event is full; with no scan events reachable every pass counts as full.
  local full = (not P.scanHook) or P.fullFlag
  P.fullFlag = false
  local day = M.DayOf(now)
  db.candles = db.candles or {}
  db.candlesBW = db.candlesBW or {}
  local target = U.AH() == "blackwater" and db.candlesBW or db.candles
  st.running, st.tracked = true, #keys
  local started, i, changed = P.clock(), 1, false
  -- Auctionator's available quantity for the day, read only for a sample that can use it.
  local function availOf(key) if withAvail then return H.AvailableOn(key, day) end end
  local function fold(key, price)
    local cur = target[key] and target[key][day]
    if not full and cur then
      if cur.c == price then -- unchanged price: no new sample, but the day's quantity can have grown
        local avail = availOf(key)
        if avail and (not cur.a or avail > cur.a) then cur.a = avail; changed = true end
        return
      end
      -- a partial sample never touches a full candle (P.Fold); nil (no scan event seen yet) counts as full
      if full == false and cur.src ~= "p" then return end
    end
    local _, did = P.Fold(target, key, day, price, availOf(key), full)
    if did then changed = true end
  end
  -- An item that fails (an odd candle, an API returning the wrong type) is skipped and logged; the pass
  -- still ends, so `running` never sticks. A failed fold may have touched its candle, so the pass counts as a change.
  local function step()
    local last = math.min(i + P.BATCH - 1, #keys)
    for j = i, last do
      local ok, price = pcall(P.Sample, keys[j])
      if ok and price then
        local okF, err = pcall(fold, keys[j], price)
        if not okF then changed = true; A.LogError("price recorder", err) end
      end
    end
    i = last + 1
    if i > #keys then finish(st, started, changed) else P.after(step) end
  end
  P.after(step)
end

function P.OnUpdate() P.Run() end

-- An Auctionator full or incremental scan finished: the next pass samples every tracked key as full.
function P.OnScanComplete()
  P.fullFlag = true
  P.Run()
end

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

-- Roll old days into weeks, drop weeks past candleWeeks (home and Blackwater). The candles changed, so
-- price-derived caches (History.Stamp) rebuild.
function P.PruneAll(db)
  local today = M.DayOf(time())
  db.weeks = db.weeks or {}
  db.weeksBW = db.weeksBW or {}
  P.Prune(db.candles, today, P.CandleDays(), db.weeks)
  P.Prune(db.candlesBW, today, P.CandleDays(), db.weeksBW)
  P.PruneWeeks(db.weeks, today, P.CandleWeeks())
  P.PruneWeeks(db.weeksBW, today, P.CandleWeeks())
  H.Bump()
end

-- What PruneAll would do with these limits, without doing it (the Settings page asks before a smaller limit
-- applies): rolled = daily candles older than days (they become weekly), items = the items they belong to,
-- dropped = weekly buckets that would be gone, counting the weeks the rolled days would make.
function P.Preview(db, days, weeks)
  local today = M.DayOf(time())
  local cutDay, cutWeek = today - days, today - weeks * 7
  local rolled, dropped, items = 0, 0, 0
  for _, candles in ipairs({ db.candles or {}, db.candlesBW or {} }) do
    for _, byDay in pairs(candles) do
      local any
      for day in pairs(byDay) do
        if day < cutDay then
          rolled, any = rolled + 1, true
        end
      end
      if any then items = items + 1 end
    end
  end
  for _, set in ipairs({ { db.weeks or {}, db.candles or {} }, { db.weeksBW or {}, db.candlesBW or {} } }) do
    for key, wk in pairs(set[1]) do
      for ws in pairs(wk) do if ws + 6 < cutWeek then dropped = dropped + 1 end end
    end
    for key, byDay in pairs(set[2]) do
      local seen = {}
      for day in pairs(byDay) do
        local ws = P.WeekOf(day)
        if day < cutDay and ws + 6 < cutWeek and not seen[ws] and not (set[1][key] and set[1][key][ws]) then
          seen[ws] = true
          dropped = dropped + 1
        end
      end
    end
  end
  return { rolled = rolled, items = items, dropped = dropped }
end

function P.Install()
  local db = A.DB.Get()
  db.candles = db.candles or {}
  db.candlesBW = db.candlesBW or {}
  db.weeks = db.weeks or {}
  db.weeksBW = db.weeksBW or {}
  if M then P.PruneAll(db) end
  P.registered = H.RegisterForDBUpdate(P.OnUpdate)
  P.scanHook = H.RegisterForScanComplete and H.RegisterForScanComplete(P.OnScanComplete) or false
end

A.OnReady(P.Install)

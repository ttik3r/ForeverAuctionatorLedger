-- Sniper recommendations (AHL-160, FAL-343): items worth a live Sniper search, found in Auctionator's price data for
-- every item without scanning. An item is recommended when Auctionator saw it today at or below the Sniper's buy share
-- of its usual price (DealMath.Quality: the recency-weighted median of the daily lows, at least 3 days of data, steady
-- enough to trust), it is listed in volume, the profit per unit after the AH cut at the risk-discounted resale price
-- (DealMath's safe price, docs/deal-math.md) is worth the trouble and you hold fewer than its target
-- (Targets.SniperKeep: the item's Targets row, else the stock cap). Pure Lua; reads Auctionator through A.History,
-- A.Market and A.DealMath, the records through A.Flips and A.Inventory.
--
-- API
--   Compute(opts)   rows, st. rows: { itemID, key, current, value (usual price), safe (resale price the profit
--                   rests on), pct (current / value), profit (per unit after the cut), volume (median listed per
--                   day), days (days of price data), held, flips, flipROI, score }, best score first, at most
--                   opts.limit (P.LIMIT). st: counts of why items dropped out:
--                   { seen, noPrice, stale, noHistory, volatile, lowVolume, flooded, settled, notCheap, lowProfit, held,
--                   over, picked }; settled: cheap, but the previous scan's low was already that low (a price that fell
--                   and held, the new price: DealMath's held), over: priced above opts.maxPrice, picked: rows before
--                   the limit.
--                   opts (tests and callers that want other limits): { db, now, keys (iterator or array; default
--                   History.Keys), ah (the resale AH; default Sniper.ResaleAH: value, current price and cut are
--                   all read at it), qualityOf(key, now) -> DealMath.Quality result, currentOf(key), ageOf(itemID),
--                   heldOf(itemID), roiOf(itemID) -> Flips.ItemROI result, keepOf(itemID) -> units to hold or nil
--                   (no limit), cut, pct, minVolume, minProfit,
--                   limit, maxPrice (copper per unit; rows priced above it go before the limit) }. Called without
--                   opts, or with maxPrice alone, the result is memoised in two parts. The walk over every
--                   Auctionator item (the price side, ~0.5 s on real saves) runs in the background, P.FRAME_MS of
--                   profiler time per frame; until it is done Compute returns the last walk's result (st.pending
--                   and no rows when there is none yet). A walk starts at once when the settings or the AH change;
--                   when Auctionator's data (History.Stamp) or the hour change, only after P.TTL seconds. Records
--                   never walk it again: the targets and flip ROI of its candidates follow the records, your
--                   stock, the targets and the minute at once.
--   Subscribe(fn)   fn() after every finished walk (a page shows the new picks).
--   ScanIDs(skip)   item ids of the top P.ScanTop() rows, leaving out ids in skip ({ [itemID] = true }). Finishes
--                   the first walk at once: a Scan needs its result now.
--   Trust(row, now) the deal's Trust.Assess result, kept on the row as row.trust for an hour (nil when unreadable).
--   Shown(opts)     Compute's rows with row.trust, the low-trust ones left out unless Show low-trust is on
--                   (settings.sniperShowRisky); rows, st, hidden. The Deals list, Plan, the chime and the Ledger card
--                   read this, never Compute, so each shows the deals the player can see.
--   Held(itemID, db, now)   units you hold on every character: bags, bank, mail and open auctions.
--   MinVolume(s) / MinProfit(s) / ScanTop(s)   the settings with their defaults (s = db.settings). MinProfit is the
--                   Sniper tab's Min profit box.
--   MaxPrice(s)     the Sniper tab's Max price box (copper per unit, nil = no limit): the Recommended view passes it
--                   to Compute as opts.maxPrice; what Scan searches (ScanIDs) and Plan stay without it.
-- Score = profit per unit, x (1 + the item's realised flip ROI, capped at 1) when you flipped it 2 or more
-- times at a profit (Flips.ItemROI): items you have resold well before rank higher.
local A = AHLedger
local P = {}
A.SniperPicks = P

P.LIMIT = 200
P.TTL = 60
P.FRAME_MS = 8                    -- profiler ms per frame the walk may take (a frame at 60 fps is about 16 ms)
P.MIN_DAYS = A.DealMath.MIN_DAYS -- days of price data before a usual price counts
P.DEFAULT_MIN_VOLUME = 5          -- units listed per day
P.DEFAULT_MIN_PROFIT = 10000      -- copper per unit after the cut (1g)
P.DEFAULT_SCAN_TOP = 50
P.FLIP_MIN = 2                    -- realised flips before an item's flip ROI boosts its score
P.VOLUME_CHOICES = { 1, 3, 5, 10, 25, 50 }
P.SCAN_CHOICES = { 25, 50, 100, 200 }

local function num(v, lo, hi) return type(v) == "number" and v >= lo and v <= hi end

function P.MinVolume(s)
  local v = s and s.sniperMinVolume
  return num(v, 0, 1e6) and v or P.DEFAULT_MIN_VOLUME
end

function P.MinProfit(s)
  local v = s and s.sniperMinProfit
  return num(v, 0, 1e12) and math.floor(v) or P.DEFAULT_MIN_PROFIT
end

function P.ScanTop(s)
  local v = s and s.sniperScanTop
  return num(v, 1, 1000) and math.floor(v) or P.DEFAULT_SCAN_TOP
end

function P.MaxPrice(s)
  local v = s and s.sniperMaxPrice
  return num(v, 1, 1e12) and math.floor(v) or nil
end

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or {}
end

-- Units held per item id on every character (ignored characters left out): bags, bank, mail and open auctions.
local function heldMap(db, now)
  local out = {}
  local function add(m)
    for id, n in pairs(m or {}) do
      if type(id) == "number" and type(n) == "number" then out[id] = (out[id] or 0) + n end
    end
  end
  for c, inv in pairs(db.inv or {}) do
    if not A.Query.IsIgnored(c) then add(inv.bags); add(inv.bank); add(inv.mail) end
  end
  for c, m in pairs(A.Inventory.ListedByChar(db, now)) do
    if not A.Query.IsIgnored(c) then add(m) end
  end
  return out
end

local heldCache
function P.Held(itemID, db, now)
  db = db or A.DB.Get()
  if not (db and itemID) then return 0 end
  now = now or time()
  local sig = table.concat({ tostring(db), A.Data.version, db.nextId or 0, A.Inventory.Stamp(), math.floor(now / 60) }, ":")
  if not (heldCache and heldCache.sig == sig) then heldCache = { sig = sig, map = heldMap(db, now) } end
  return heldCache.map[itemID] or 0
end

local function defaultAge(itemID)
  local H = A.History
  return H and H.AuctionAge and H.AuctionAge(itemID) or nil
end

local function defaultROI(itemID)
  local F = A.Flips
  if not (F and F.ItemROI) then return nil end
  local ok, v = pcall(F.ItemROI, itemID)
  return ok and v or nil
end

-- Price side of one item key (Auctionator's data and the settings, no records): a candidate { itemID, key, current,
-- value, safe, pct, profit, volume, days }, or nil and the st field that counts why it dropped out (nil: not an item
-- key). The usual price is the recency-weighted one: a 14-day median overstates what a dip resells for (by ~25% on
-- past dips, docs/deal-math.md); the profit rests on the safe price, the usual price less its volatility.
local function candidate(key, c)
  local id = tonumber(key:match("^(%d+)$"))
  if not id then return nil end
  local current = c.currentOf(key)
  if not (type(current) == "number" and current > 0) then return nil, "noPrice" end
  if c.ageOf(id) ~= 0 then return nil, "stale" end -- not seen today (unknown counts as not today)
  local q = c.qualityOf(key, c.now)
  if not (q and q.price and q.price > 0 and (q.days or 0) >= P.MIN_DAYS) then return nil, "noHistory" end
  if not (q.sigma and q.sigma < A.DealMath.MAX_SIGMA) then return nil, "volatile" end
  if not (q.volume and q.volume >= c.minVolume) then return nil, "lowVolume" end
  if current > q.price * c.pct then return nil, "notCheap" end
  if q.flooded then return nil, "flooded" end -- a cheap day with a wave of new listings: the dip is the new price
  if q.held then return nil, "settled" end -- a low that held since the previous scan is the new price: the usual lags behind
  local profit = A.Market.AfterCut(q.safe, nil, c.cut) - current
  if profit < c.minProfit or profit <= 0 then return nil, "lowProfit" end
  return { itemID = id, key = key, current = current, value = q.price, safe = q.safe, pct = current / q.price, profit = profit,
    volume = q.volume, days = q.days }
end

-- Record side of a candidate: its target and the flip ROI. Returns a new row, or nil, "held".
local function pick(cand, c)
  local id = cand.itemID
  local held = c.heldOf(id) or 0
  local keep = c.keepOf(id)
  if keep and held >= keep then return nil, "held" end
  local roi = c.roiOf(id)
  local flips, flipROI = roi and roi.flips or nil, roi and roi.avgROI or nil
  local score = cand.profit
  if flips and flips >= P.FLIP_MIN and flipROI and flipROI > 0 then score = cand.profit * (1 + math.min(flipROI, 1)) end
  return { itemID = id, key = cand.key, current = cand.current, value = cand.value, safe = cand.safe, pct = cand.pct,
    profit = cand.profit, volume = cand.volume, days = cand.days, held = held, flips = flips, flipROI = flipROI, score = score }
end

-- One key: a candidate into cands, or the reason it dropped out counted in st (keys that are not item keys count nowhere).
local function count(key, c, st, cands)
  if type(key) ~= "string" then return end
  local r, why = candidate(key, c)
  if r then
    st.seen = st.seen + 1
    cands[#cands + 1] = r
  elseif why then
    st.seen = st.seen + 1
    st[why] = st[why] + 1
  end
end

-- Candidates of every key (keys: an iterator or array), counting the ones that dropped out in st.
local function scan(keys, c, st)
  local cands = {}
  if type(keys) == "function" then for k in keys do count(k, c, st, cands) end
  elseif type(keys) == "table" then for _, k in ipairs(keys) do count(k, c, st, cands) end end
  return cands
end

local function rank(rows)
  table.sort(rows, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.volume ~= b.volume then return a.volume > b.volume end
    return a.itemID < b.itemID
  end)
end

-- scanMemo: the last finished walk { hard, soft, t, cands, st }. walk: the running one, with its key list, c and
-- position i.
local memo, scanMemo, walk, trustMemo
local listeners = {}

function P.Subscribe(fn) listeners[#listeners + 1] = fn end

function P.ResetCache() memo, scanMemo, walk, trustMemo = nil, nil, nil, nil end

local function notify()
  for _, fn in ipairs(listeners) do
    local ok, err = pcall(fn)
    if not ok and A.UI and A.UI.LogOnce then A.UI.LogOnce("picks-sub", "a Sniper picks handler failed: " .. tostring(err)) end
  end
end

-- One frame of walk w: keys until P.FRAME_MS of profiler time (debugprofilestop) has gone since from (default: now),
-- the rest next frame. all, or no profiler clock or timers (tests): to the end at once. The last key publishes w as
-- scanMemo and tells the subscribers next frame, never inside the Compute that started the walk.
local function advance(w, all, from)
  if walk ~= w then return end -- replaced or reset
  if not (A.Modules.On("sniper") and A.DB.ready) then walk = nil; return end
  local clock = not all and C_Timer and debugprofilestop
  local stop = clock and (from or clock()) + P.FRAME_MS
  local keys, c, st, cands, i, n = w.keys, w.c, w.st, w.cands, w.i, #w.keys
  while i < n do
    i = i + 1
    count(keys[i], c, st, cands)
    if stop and clock() >= stop then break end
  end
  w.i = i
  if i < n then C_Timer.After(0, function() advance(w) end); return end
  walk, w.keys, w.c = nil, nil, nil
  scanMemo = w
  if C_Timer then C_Timer.After(0, notify) else notify() end
end

-- The key list is copied up front (Auctionator may add keys while the walk runs, and next() over a table that
-- grows is undefined); the copy counts against the first frame.
local function start(hard, soft, c, st)
  local from = debugprofilestop and debugprofilestop()
  local keys = {}
  for k in A.History.Keys() do keys[#keys + 1] = k end
  local sst = {}
  for k, v in pairs(st) do sst[k] = v end
  walk = { hard = hard, soft = soft, t = c.now, c = c, keys = keys, i = 0, cands = {}, st = sst }
  advance(walk, false, from)
end

-- Auctionator's current price at the resale AH: the home price (Market.CurrentPrice) at faction; at Blackwater only
-- while Auctionator's price is the neutral one.
local function currentAt(ah)
  if ah ~= "blackwater" then return A.Market.CurrentPrice end
  return function(key)
    local H = A.History
    if not (H and H.PriceByKey) then return nil end
    local p, neutral = H.PriceByKey(key)
    return neutral and p or nil
  end
end

function P.Compute(opts)
  opts = opts or {}
  local st = { seen = 0, noPrice = 0, stale = 0, noHistory = 0, volatile = 0, lowVolume = 0, flooded = 0, settled = 0, notCheap = 0,
    lowProfit = 0, held = 0, over = 0, picked = 0 }
  if not (A.Modules.On("sniper") and A.DB.ready) then return {}, st end
  local maxP = opts.maxPrice
  local shared = next(opts) == nil or next(opts) == "maxPrice" and next(opts, "maxPrice") == nil
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local s = db.settings or {}
  local ah = opts.ah or A.Sniper.ResaleAH()
  local c = { now = now, cut = opts.cut or A.Sniper.Cut(ah), pct = opts.pct or A.Sniper.DefaultPct(),
    minVolume = opts.minVolume or P.MinVolume(s), minProfit = opts.minProfit or P.MinProfit(s),
    keepOf = opts.keepOf or function(id) return A.Targets.SniperKeep(db, id, now) end,
    qualityOf = opts.qualityOf or function(key, t) return A.DealMath.Quality(key, t, ah) end,
    currentOf = opts.currentOf or currentAt(ah), ageOf = opts.ageOf or defaultAge, roiOf = opts.roiOf or defaultROI }
  local limit = opts.limit or P.LIMIT
  local sig, cands, s
  if shared then
    local stamp, follows = A.History.Stamp()
    local hard = table.concat({ tostring(db), A.Util.AH() or "faction", c.pct, c.minVolume, c.minProfit }, ":")
    local soft = table.concat({ stamp, math.floor(now / 3600) }, ":")
    s = scanMemo
    if not (s and s.hard == hard and (now - s.t < P.TTL or s.soft == soft and follows)) then
      if not (walk and walk.hard == hard) then start(hard, soft, c, st) end
      s = scanMemo -- the last walk until the new one is done
      if not s then st.pending = true; return {}, st end
    end
    sig = table.concat({ A.Data.version, db.nextId or 0, A.Inventory.Stamp(), math.floor(now / 60) }, ":")
    -- one memo without Max price (ScanIDs, Plan, Chime) and one for the latest Max price (the Recommended view)
    if not (memo and memo.scan == s and memo.sig == sig) then memo = { scan = s, sig = sig } end
    local m = maxP and memo.capped or memo.none
    if m and m.maxP == maxP then return m.rows, m.st end
    cands = s.cands
    for k, v in pairs(s.st) do st[k] = v end
  else
    local keys = opts.keys
    if keys == nil then keys = A.History.Keys() end
    cands = scan(keys, c, st)
  end
  c.heldOf = opts.heldOf or function(id) return P.Held(id, db, now) end
  local rows = {}
  for _, cand in ipairs(cands) do
    if A.IgnoredItems.Is(db, cand.itemID) then -- an ignored item (Ledger/IgnoredItems.lua) is no pick
    elseif maxP and cand.current > maxP then st.over = st.over + 1
    else
      local r = pick(cand, c)
      if r then rows[#rows + 1] = r else st.held = st.held + 1 end
    end
  end
  st.picked = #rows
  rank(rows)
  for i = #rows, limit + 1, -1 do rows[i] = nil end
  if shared then
    local m = { maxP = maxP, rows = rows, st = st }
    if maxP then memo.capped = m else memo.none = m end
  end
  return rows, st
end

-- The trust of a deal (Trust.Assess at the open AH, at the price now and the Sniper's cut), kept on the row as row.trust.
-- nil when it cannot be read. Compute rebuilds its rows every minute and at every bag change, so the result lives in a
-- module cache keyed itemID|key|price, valid for the hour and for one state of the trade records (Data.tradeVersion: a
-- sale, purchase or posting; a loot or a bag change is not one) and of Auctionator's data (History.Stamp). A deal is
-- rated once, not at every rebuild.
local NO_TRUST = {} -- a deal whose trust cannot be read, remembered too
function P.Trust(row, now)
  if not A.Trust then return nil end
  now = now or time()
  local db = A.DB.Get()
  local sig = table.concat({ tostring(db), A.Data.tradeVersion, tostring((A.History.Stamp())), math.floor(now / 3600) }, ":")
  if not (trustMemo and trustMemo.sig == sig) then trustMemo = { sig = sig, by = {} } end
  local k = row.itemID .. "|" .. tostring(row.key) .. "|" .. tostring(row.current)
  local t = trustMemo.by[k]
  if t == nil then
    local ok, ctx = pcall(A.Trust.Context, row.itemID, now, nil, nil, row.key)
    if ok then
      local ok2, v = pcall(A.Trust.Assess, ctx, row.current, A.Sniper.Cut())
      t = ok2 and v or nil
    end
    trustMemo.by[k] = t or NO_TRUST
  end
  if t == NO_TRUST then t = nil end
  row.trust = t
  return t
end

-- Compute's deals as a player may see them: each with its trust (row.trust), the low-trust ones left out unless
-- settings.sniperShowRisky (Show low-trust) is on. Returns rows (the cached list itself when nothing is left out: do not
-- sort or change it), st (Compute's, every deal found) and how many deals were left out. Takes Compute's opts, with
-- maxPrice: the one rule for the Deals list, the chime and the cards.
function P.Shown(opts)
  local rows, st = P.Compute(opts)
  if #rows == 0 or not A.Trust then return rows, st, 0 end
  local now = opts and opts.now or time()
  local db = opts and opts.db or A.DB.Get()
  for _, r in ipairs(rows) do P.Trust(r, now) end
  local kept, hidden = A.Trust.Filter(rows, A.Trust.ShowRisky(db and db.settings))
  return kept, st, hidden
end

function P.ScanIDs(skip)
  local out = {}
  local n = P.ScanTop(settings())
  local rows = P.Compute()
  if walk and not scanMemo then advance(walk, true); rows = P.Compute() end
  for _, r in ipairs(rows) do
    if #out >= n then break end
    if not (skip and skip[r.itemID]) then out[#out + 1] = r.itemID end
  end
  return out
end

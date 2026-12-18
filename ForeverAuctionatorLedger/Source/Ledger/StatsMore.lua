-- Stats expansion: UI-free computations behind the extra Stats views (overview grid, time to
-- sell, best times, price vs market, fees, categories, per character, items by profit per day).
-- Pure Lua over AHLEDGER_DB. Every function takes the arguments Stats.Compute / Query take:
--   db, range (key or { start, stop }), char (nil = all), now, extra ({ search, house, tagMatch })
-- and scopes records with Query.Filter, so range, character, house, search and tag filters
-- behave exactly like the existing Stats page. Only date() and item info are used from the
-- client; item info is guarded (pcall + existence). Money is copper, times are unix seconds,
-- rates are 0..1 (nil when there is nothing to divide by).
--
-- Data coverage: a sale knows its post time only when it matched a recorded posting
-- (sale.postingId). Imported sales and sales with no matching posting have no post time; they
-- are counted as unknown ("unknown" / "coverage" fields), never guessed.
--
-- SM.TimeToSell(db, range, char, now, extra) ->
--   { sales, timed, unknown, coverage (timed/sales), avg, median (seconds, nil without timed),
--     relists (expiries + cancels of the same item before each sale, summed), avgRelists (per sale),
--     salesAfterRelist, items = { { name, link, itemID, sales, timed, avg, median, relists,
--     avgRelists } most sales first } }
-- SM.BestTimes(db, range, char, now, extra) ->
--   { hours = 24 buckets (index = hour + 1), weekdays = 7 buckets (Mon = 1), bestHour,
--     bestWeekday (a bucket or nil), minPosts, minFinished, unattributedSales }
--   bucket: { index, label, posts, finished, units, soldQty, soldCount, expiredQty, cancelledQty,
--     resolved (units that sold or expired), saleRate (Rate.SaleRate), qualifies }. Posts are postings made in that
--   hour / weekday in the range; their sales and failures are counted wherever they happened. finished = those
--   postings that sold or expired (a cancel or one still up is not finished).
--   Best = highest saleRate among buckets with posts >= minPosts and finished >= minFinished.
-- SM.VsMarket(db, range, char, now, extra, valueAt) ->
--   { buckets = { below (<90%), near (90-110%), above (>110%) } each { key, label, sales, qty,
--     gross, avgRatio, timed, avgTimeToSell, soldQty, failedQty, saleRate },
--     priced, unpriced, coverage, failedPriced, failedUnpriced }
--   Sales are bucketed by unit price / valueAt(itemID, sale time). Expired units (a cancel is no
--   failure) are bucketed by their posting's unit price / valueAt(itemID, failure time), so saleRate =
--   Rate.SaleRate(soldQty, failedQty) of a bucket.
--   valueAt(itemID, t) -> copper or nil. Default: own recorded candle close of that day
--   (db.candles), when Market.DayOf exists and the candle is there.
-- SM.Fees(db, range, char, now, extra) ->
--   { gross, cut, depositLost, depositLostExpired, depositLostCancelled, depositPaid, depositBack,
--     total (cut + depositLost), cutPct, depositLostPct, depositBackPct, depositPaidPct, totalPct
--     (each of gross, nil when gross is 0) }
-- SM.Categories(db, range, char, now, extra, classOf) ->
--   { classes = { { classID, name, items, gross, cut, depositLost, net, soldQty, expiredQty,
--     cancelledQty, spent, saleRate, subs = { same fields with subClassID } } most gross first },
--     total (gross) }. classOf(itemID) -> classID, subClassID (default SM.ClassOf).
-- SM.PerCharacter(db, range, char, now, extra) ->
--   { { name, gross, cut, depositLost, spent, net, soldQty, soldCount, posts, expiredCount,
--     cancelledCount, saleRate, avgSale } most gross first }
-- SM.ItemsByProfitPerDay(db, range, char, now, extra, n) ->
--   { best, worst (n rows each, worst never repeats a best row), count (items ranked) }
--   row: { name, link, itemID, value (profit when the cost is known, else net), costKnown, soldQty,
--     days, perDay (copper per day) }. days = from the range start (or the item's first record)
--   to the range end, at least 1.
-- SM.GoldFlow(db, range, char, now, extra) -> { rows (AH, then each Other kind), total }, each
--   { key, label, color, inn, out, net, count }
-- SM.Overview(db, range, char, now, extra, st, bt) -> one flat table of headline numbers (see the
--   fields below; topChar = the character with the highest net); st = an existing Stats.Compute result to reuse (optional).
local A = FAL
local Q = A.Query
local ST = A.Stats
local SM = {}
A.StatsMore = SM

SM.MIN_POSTS = 5 -- postings a bucket needs before it can be the best hour / weekday
SM.MIN_FINISHED = 3 -- and postings that sold or expired, so one sale among postings still up ranks nothing
SM.NEAR_LOW, SM.NEAR_HIGH = 0.9, 1.1 -- market ratio band counted as "at market"
SM.TOP_N = 3
SM.UNKNOWN = A.L["Unknown"]

local function ratio(a, total) return total > 0 and a / total or nil end
local function pct(part, whole) return whole > 0 and part / whole or nil end

-- whole seconds, like mean: an even count would otherwise give "12.5s"
local function median(list)
  local n = #list
  if n == 0 then return nil end
  local c = {}
  for i = 1, n do c[i] = list[i] end
  table.sort(c)
  if n % 2 == 1 then return c[(n + 1) / 2] end
  return math.floor((c[n / 2] + c[n / 2 + 1]) / 2)
end

local function mean(sum, n) return n > 0 and math.floor(sum / n) or nil end

-- Records of one query: sales, postings, failures, purchases inside range / char / extra.
local function scope(db, range, char, now, extra)
  local start = Q.StartOf(range, now)
  local view = A.Archive.View(db, start)
  return {
    db = view, start = start, stop = type(range) == "table" and range.stop or nil,
    sales = Q.Filter(view.sales, range, char, now, extra),
    posts = Q.Filter(Q.PostingList(view, start), range, char, now, extra),
    fails = Q.Filter(view.failures, range, char, now, extra),
    buys = Q.Filter(view.purchases, range, char, now, extra),
  }
end

local function postTime(view, sale)
  local p = A.Archive.PostingByID(view, sale.postingId)
  if p and p.t and sale.t and sale.t >= p.t then return sale.t - p.t, p end
  return nil, p
end

local function byTimeThenId(a, b)
  if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) < (b.t or 0) end
  return (a.id or 0) < (b.id or 0)
end

-- ## Time to sell ------------------------------------------------------------------

-- How many numbers in the ascending list are < x (orEqual: <= x), by binary search.
local function countBelow(list, x, orEqual)
  local lo, hi = 0, #list
  while lo < hi do
    local mid = math.floor((lo + hi + 1) / 2)
    local v = list[mid]
    if v < x or (orEqual and v == x) then lo = mid else hi = mid - 1 end
  end
  return lo
end

function SM.TimeToSell(db, range, char, now, extra)
  local S = scope(db, range, char, now, extra)
  -- Relists look back past the range start: all-time sales and failures, same char / extra scope.
  local all = A.Archive.View(db, nil)
  local sold, lost = {}, {}
  for _, r in ipairs(Q.Filter(all.sales, "all", char, now, extra)) do
    local k = r.itemName or "?"
    sold[k] = sold[k] or {}; table.insert(sold[k], r)
  end
  for _, r in ipairs(Q.Filter(all.failures, "all", char, now, extra)) do
    local k = r.itemName or "?"
    lost[k] = lost[k] or {}; table.insert(lost[k], r.t or 0) -- only the times count, sorted for the lookups below
  end
  for _, list in pairs(lost) do table.sort(list) end
  for _, list in pairs(sold) do table.sort(list, byTimeThenId) end
  local prevOf = {}
  for _, list in pairs(sold) do
    for i, r in ipairs(list) do prevOf[r] = list[i - 1] end
  end

  local R = { sales = #S.sales, timed = 0, unknown = 0, relists = 0, salesAfterRelist = 0, items = {} }
  local byItem, times, sum = {}, {}, 0
  for _, s in ipairs(S.sales) do
    local name = s.itemName or "?"
    local it = byItem[name]
    if not it then
      it = { name = name, link = s.link, itemID = s.itemID or A.Util.ItemIDFromLink(s.link), sales = 0, timed = 0,
        sum = 0, times = {}, relists = 0 }
      byItem[name] = it; R.items[#R.items + 1] = it
    end
    it.link = it.link or s.link
    it.sales = it.sales + 1
    local dt = postTime(S.db, s)
    if dt then
      it.timed = it.timed + 1; it.sum = it.sum + dt; it.times[#it.times + 1] = dt
      R.timed = R.timed + 1; sum = sum + dt; times[#times + 1] = dt
    else
      R.unknown = R.unknown + 1
    end
    local prev = prevOf[s]
    -- failures of the item after the previous sale (any time without one) and before this sale
    local n, fl = 0, lost[name]
    if fl then
      n = countBelow(fl, s.t or 0) - (prev and countBelow(fl, prev.t or 0, true) or 0)
      if n < 0 then n = 0 end -- a tie in time with the previous sale leaves no window
    end
    it.relists = it.relists + n
    R.relists = R.relists + n
    if n > 0 then R.salesAfterRelist = R.salesAfterRelist + 1 end
  end
  R.coverage = ratio(R.timed, R.sales)
  R.avg = mean(sum, R.timed)
  R.median = median(times)
  R.avgRelists = R.sales > 0 and R.relists / R.sales or nil
  for _, it in ipairs(R.items) do
    it.avg = mean(it.sum, it.timed)
    it.median = median(it.times)
    it.avgRelists = it.relists / it.sales
    it.sum, it.times = nil, nil
  end
  table.sort(R.items, function(a, b)
    if a.sales ~= b.sales then return a.sales > b.sales end
    return a.name < b.name
  end)
  return R
end

-- ## Best times ----------------------------------------------------------------------

local function newBucket(i, label)
  return { index = i, label = label, posts = 0, finished = 0, units = 0, soldQty = 0, soldCount = 0, expiredQty = 0,
    cancelledQty = 0 }
end

local function finishBuckets(list)
  for _, b in ipairs(list) do
    b.resolved = b.soldQty + b.expiredQty
    b.saleRate = A.Rate.SaleRate(b.soldQty, b.expiredQty)
    b.qualifies = b.posts >= SM.MIN_POSTS and b.finished >= SM.MIN_FINISHED
  end
end

local function bestBucket(list)
  local best
  for _, b in ipairs(list) do
    if b.qualifies and (not best or b.saleRate > best.saleRate
        or (b.saleRate == best.saleRate and b.soldQty > best.soldQty)) then
      best = b
    end
  end
  return best
end

function SM.BestTimes(db, range, char, now, extra)
  local S = scope(db, range, char, now, extra)
  -- sales and failures per posting over the whole history: the same for every view, one build per data version
  local att = A.Data.Memo(db, "bestTimesAttribution", function()
    local all = A.Archive.View(db, nil)
    local soldBy, failBy = {}, {}
    for _, r in ipairs(all.sales or {}) do
      if r.postingId then
        local e = soldBy[r.postingId] or { qty = 0, count = 0 }
        e.qty = e.qty + (r.qty or 0); e.count = e.count + 1; soldBy[r.postingId] = e
      end
    end
    for _, r in ipairs(all.failures or {}) do
      if r.postingId then
        local e = failBy[r.postingId] or { expired = 0, cancelled = 0 }
        if r.kind == "cancelled" then e.cancelled = e.cancelled + (r.qty or 0)
        elseif r.kind == "expired" then e.expired = e.expired + (r.qty or 0) end
        failBy[r.postingId] = e
      end
    end
    return { soldBy = soldBy, failBy = failBy }
  end)
  local soldBy, failBy = att.soldBy, att.failBy
  local hours, days = {}, {}
  for h = 0, 23 do hours[h + 1] = newBucket(h, string.format("%02d:00", h)) end
  for i = 1, 7 do days[i] = newBucket(i, ST.WEEKDAYS[i]) end
  for _, p in ipairs(S.posts) do
    local d = date("*t", p.t or 0)
    local sold, fail = soldBy[p.id], failBy[p.id]
    for _, b in ipairs({ hours[d.hour + 1], days[(d.wday + 5) % 7 + 1] }) do
      b.posts = b.posts + 1
      b.units = b.units + (p.qty or 0)
      if sold then b.soldQty = b.soldQty + sold.qty; b.soldCount = b.soldCount + sold.count end
      if fail then b.expiredQty = b.expiredQty + fail.expired; b.cancelledQty = b.cancelledQty + fail.cancelled end
      if sold or (fail and fail.expired > 0) then b.finished = b.finished + 1 end
    end
  end
  finishBuckets(hours); finishBuckets(days)
  local unattributed = 0
  for _, s in ipairs(S.sales) do
    if not A.Archive.PostingByID(S.db, s.postingId) then unattributed = unattributed + 1 end
  end
  return { hours = hours, weekdays = days, bestHour = bestBucket(hours), bestWeekday = bestBucket(days),
    minPosts = SM.MIN_POSTS, minFinished = SM.MIN_FINISHED, unattributedSales = unattributed }
end

-- ## Price vs market -------------------------------------------------------------------

-- Own candle close on the day of t for itemID (nil when Market.DayOf or the candle is missing).
function SM.CandleValueAt(db)
  return function(itemID, t)
    local M = A.Market
    if not (itemID and t and M and M.DayOf and db and db.candles) then return nil end
    local byDay = db.candles[tostring(itemID)]
    if not byDay then return nil end
    local ok, day = pcall(M.DayOf, t)
    local c = ok and byDay[day]
    return c and c.c or nil
  end
end

local BUCKETS = {
  { key = "below", label = A.L["Below market (<90%)"] },
  { key = "near", label = A.L["At market (90-110%)"] },
  { key = "above", label = A.L["Above market (>110%)"] },
}

local function bucketKey(r)
  if r < SM.NEAR_LOW then return 1 end
  if r > SM.NEAR_HIGH then return 3 end
  return 2
end

-- Sales and expiries in the range by your price vs that day's market value (valueAt, default the own candle), in
-- the BUCKETS bands. Per bucket: sales, qty, soldQty, failedQty, resolved (sales + expiries counted), gap (below
-- market only: (market - unit) x qty after the AH cut, PriceCurve.Regret), avgRatio, avgTimeToSell, saleRate.
function SM.VsMarket(db, range, char, now, extra, valueAt)
  local S = scope(db, range, char, now, extra)
  valueAt = valueAt or SM.CandleValueAt(S.db)
  local function value(itemID, t)
    if not itemID then return nil end
    local ok, v = pcall(valueAt, itemID, t)
    if ok and type(v) == "number" and v > 0 then return v end
    return nil
  end
  local B = {}
  for i, d in ipairs(BUCKETS) do
    B[i] = { key = d.key, label = d.label, sales = 0, qty = 0, gross = 0, ratioSum = 0, timed = 0, timeSum = 0,
      soldQty = 0, failedQty = 0, resolved = 0, gap = 0 }
  end
  local R = { buckets = B, priced = 0, unpriced = 0, failedPriced = 0, failedUnpriced = 0 }
  for _, s in ipairs(S.sales) do
    local q = s.qty or 0
    local v = q > 0 and value(s.itemID or A.Util.ItemIDFromLink(s.link), s.t) or nil
    if v then
      local r = (s.gross or 0) / q / v
      local k = bucketKey(r)
      local b = B[k]
      b.sales = b.sales + 1; b.qty = b.qty + q; b.gross = b.gross + (s.gross or 0)
      b.ratioSum = b.ratioSum + r; b.soldQty = b.soldQty + q; b.resolved = b.resolved + 1
      if k == 1 then b.gap = b.gap + (v * q - (s.gross or 0)) * (1 - A.Util.Cut(s.ah)) end
      local dt = postTime(S.db, s)
      if dt then b.timed = b.timed + 1; b.timeSum = b.timeSum + dt end
      R.priced = R.priced + 1
    else
      R.unpriced = R.unpriced + 1
    end
  end
  for _, f in ipairs(S.fails) do
    if f.kind ~= "cancelled" then -- a cancel is no failure
      local p = A.Archive.PostingByID(S.db, f.postingId)
      local id = f.itemID or (p and p.itemID) or A.Util.ItemIDFromLink(f.link)
      local v = (p and (p.unit or 0) > 0) and value(id, f.t) or nil
      if v then
        local b = B[bucketKey(p.unit / v)]
        b.failedQty = b.failedQty + (f.qty or 0); b.resolved = b.resolved + 1
        R.failedPriced = R.failedPriced + 1
      else
        R.failedUnpriced = R.failedUnpriced + 1
      end
    end
  end
  for _, b in ipairs(B) do
    b.avgRatio = b.sales > 0 and b.ratioSum / b.sales or nil
    b.avgTimeToSell = mean(b.timeSum, b.timed)
    b.saleRate = A.Rate.SaleRate(b.soldQty, b.failedQty)
    b.ratioSum, b.timeSum = nil, nil
  end
  R.coverage = ratio(R.priced, R.priced + R.unpriced)
  return R
end

-- ## Fees ------------------------------------------------------------------------------

-- Fees of the range: total = AH cut + deposits lost + cancel fees. depositOpen = paid - refunded - lost, the deposits
-- still on postings not resolved yet (below zero: refunds of postings paid before the range), so the Fees rows add up
-- to Gold flow's deposit step (refunded - paid = -(lost + open)).
function SM.Fees(db, range, char, now, extra)
  local T = Q.Totals(db, range, char, now, extra)
  local g = T.gross
  local total = T.cut + T.depositLost + T.cancelFees
  return {
    gross = g, cut = T.cut, depositLost = T.depositLost, depositLostExpired = T.depositLostExpired,
    depositLostCancelled = T.depositLostCancelled, depositPaid = T.depositPaid, depositBack = T.depositBack,
    cancelFees = T.cancelFees, total = total, depositOpen = T.depositPaid - T.depositBack - T.depositLost,
    cutPct = pct(T.cut, g), depositLostPct = pct(T.depositLost, g), depositBackPct = pct(T.depositBack, g),
    depositPaidPct = pct(T.depositPaid, g), cancelFeesPct = pct(T.cancelFees, g), totalPct = pct(total, g),
  }
end

-- ## Categories ------------------------------------------------------------------------

local classCache, nameCache = {}, {}

function SM.ResetCache() classCache, nameCache = {}, {} end

-- classID, subClassID of an item through GetItemInfoInstant (nil when unavailable). Cached.
function SM.ClassOf(itemID)
  if not itemID then return nil end
  local c = classCache[itemID]
  if c == nil then
    c = false
    local f = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if f then
      local ok, _, _, _, _, _, classID, subClassID = pcall(f, itemID)
      if ok and type(classID) == "number" then c = { classID, subClassID } end
    end
    classCache[itemID] = c
  end
  if not c then return nil end
  return c[1], c[2]
end

local function nameOf(key, fn, ...)
  local n = nameCache[key]
  if n == nil then
    n = false
    if fn then
      local ok, v = pcall(fn, ...)
      if ok and type(v) == "string" and v ~= "" then n = v end
    end
    nameCache[key] = n
  end
  return n or SM.UNKNOWN
end

function SM.ClassName(classID)
  if not classID then return SM.UNKNOWN end
  return nameOf("c" .. classID, (C_Item and C_Item.GetItemClassInfo) or GetItemClassInfo, classID)
end

function SM.SubClassName(classID, subClassID)
  if not (classID and subClassID) then return SM.UNKNOWN end
  return nameOf("s" .. classID .. ":" .. subClassID, (C_Item and C_Item.GetItemSubClassInfo) or GetItemSubClassInfo,
    classID, subClassID)
end

local function newCat(classID, subClassID, name)
  return { classID = classID, subClassID = subClassID, name = name, items = 0, gross = 0, cut = 0, depositLost = 0,
    net = 0, soldQty = 0, expiredQty = 0, cancelledQty = 0, spent = 0 }
end

local function addItem(c, it)
  c.items = c.items + 1
  c.gross = c.gross + it.gross; c.cut = c.cut + it.cut; c.depositLost = c.depositLost + it.depositLost
  c.net = c.net + it.net; c.soldQty = c.soldQty + it.soldQty
  c.expiredQty = c.expiredQty + it.expiredQty; c.cancelledQty = c.cancelledQty + it.cancelledQty
  c.spent = c.spent + it.spent
end

local function byGrossDesc(a, b)
  if a.gross ~= b.gross then return a.gross > b.gross end
  return a.name < b.name
end

function SM.Categories(db, range, char, now, extra, classOf)
  classOf = classOf or SM.ClassOf
  local classes, byKey = {}, {}
  local total = 0
  for _, it in ipairs(A.Market.FillItemIDs(db, now, Q.Items(db, range, char, now, extra))) do
    local ok, cid, sid = pcall(classOf, it.itemID)
    if not ok or type(cid) ~= "number" then cid, sid = nil, nil end
    local key = cid or "?"
    local c = byKey[key]
    if not c then
      c = newCat(cid, nil, cid and SM.ClassName(cid) or SM.UNKNOWN)
      c.subs, c.subByKey = {}, {}
      byKey[key] = c; classes[#classes + 1] = c
    end
    addItem(c, it)
    local skey = sid or "?"
    local sc = c.subByKey[skey]
    if not sc then
      sc = newCat(cid, sid, (cid and sid) and SM.SubClassName(cid, sid) or SM.UNKNOWN)
      c.subByKey[skey] = sc; c.subs[#c.subs + 1] = sc
    end
    addItem(sc, it)
    total = total + it.gross
  end
  for _, c in ipairs(classes) do
    c.saleRate = A.Rate.SaleRate(c.soldQty, c.expiredQty)
    for _, sc in ipairs(c.subs) do
      sc.saleRate = A.Rate.SaleRate(sc.soldQty, sc.expiredQty)
    end
    table.sort(c.subs, byGrossDesc)
    c.subByKey = nil
  end
  table.sort(classes, byGrossDesc)
  return { classes = classes, total = total }
end

-- ## Per character ---------------------------------------------------------------------

function SM.PerCharacter(db, range, char, now, extra)
  local out = {}
  for _, c in ipairs(Q.Chars(db)) do
    if (not char or c == char) and not Q.IsIgnored(c) then
      local T = Q.Totals(db, range, c, now, extra)
      if T.soldCount + T.postCount + T.expiredCount + T.cancelledCount + T.purchaseCount > 0 then
        out[#out + 1] = { name = c, gross = T.gross, cut = T.cut, depositLost = T.depositLost, spent = T.spent,
          net = T.net, soldQty = T.soldQty, soldCount = T.soldCount, posts = T.postCount,
          expiredCount = T.expiredCount, cancelledCount = T.cancelledCount, saleRate = T.saleRate,
          avgSale = mean(T.gross, T.soldCount) }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.gross ~= b.gross then return a.gross > b.gross end
    return a.name < b.name
  end)
  return out
end

-- The character with the highest net (first on ties by gross, then name); nil without AH activity.
function SM.TopCharacter(db, range, char, now, extra)
  local top
  for _, r in ipairs(SM.PerCharacter(db, range, char, now, extra)) do
    if not top or r.net > top.net then top = r end
  end
  return top
end

-- ## Items by profit per day -----------------------------------------------------------

function SM.ItemsByProfitPerDay(db, range, char, now, extra, n)
  n = n or SM.TOP_N
  local S = scope(db, range, char, now, extra)
  local first = {}
  for _, list in ipairs({ S.sales, S.fails }) do
    for _, r in ipairs(list) do
      local k = r.itemName or "?"
      if r.t and (not first[k] or r.t < first[k]) then first[k] = r.t end
    end
  end
  local stop = S.stop or now
  local rows = {}
  for _, it in ipairs(Q.Items(db, range, char, now, extra)) do
    if it.soldQty > 0 or it.depositLost > 0 then
      local from = S.start or first[it.itemName] or stop
      local days = math.max(1, (stop - from) / 86400)
      local value = it.profit or it.net
      rows[#rows + 1] = { name = it.itemName, link = it.link, itemID = it.itemID, value = value,
        costKnown = it.profit ~= nil, soldQty = it.soldQty, days = days, perDay = value / days }
    end
  end
  table.sort(rows, function(a, b)
    if a.perDay ~= b.perDay then return a.perDay > b.perDay end
    return a.name < b.name
  end)
  local best, worst = {}, {}
  for i = 1, math.min(n, #rows) do best[i] = rows[i] end
  local low = #rows
  for _ = 1, n do
    if low <= #best then break end
    worst[#worst + 1] = rows[low]
    low = low - 1
  end
  return { best = best, worst = worst, count = #rows }
end

-- ## Repeat buyers and sellers ------------------------------------------------------------------
-- Counterparties of the AH: who bought your auctions (sales.buyer) and whose auctions you bought
-- (purchases.seller). Blank and "Unknown" names and your own characters (Other.IsOwn) are skipped.
-- SM.Buyers(db, range, char, now, extra, n) / SM.Sellers(...) ->
--   { rows = { { name, count, units, gold, share } most gold first (n rows, default SM.PARTY_N) },
--     total (gold over all named counterparties), distinct (counterparties), repeat (with count >= 2),
--     unnamed (records skipped for lack of a name), own (records skipped as your own characters),
--     top (rows[1]) }
--   gold = gross for buyers, price paid for sellers; share = gold / total (nil when total is 0).
SM.PARTY_N = 10

local function nameKey(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("^%s+", ""):gsub("%s+$", "")
  if name == "" or name:lower() == "unknown" or name == "?" then return nil end
  return name
end

local function parties(list, field, goldField, db)
  local own = A.Other.OwnSet(db)
  local by, rows = {}, {}
  local R = { total = 0, distinct = 0, repeatCount = 0, unnamed = 0, own = 0 }
  for _, r in ipairs(list) do
    local name = nameKey(r[field])
    if not name then
      R.unnamed = R.unnamed + 1
    elseif A.Other.IsOwn(name, own) then
      R.own = R.own + 1
    else
      local key = name:lower()
      local e = by[key]
      if not e then
        e = { name = name, count = 0, units = 0, gold = 0 }
        by[key] = e; rows[#rows + 1] = e
      end
      e.count = e.count + 1; e.units = e.units + (r.qty or 0); e.gold = e.gold + (r[goldField] or 0)
      R.total = R.total + (r[goldField] or 0)
    end
  end
  R.distinct = #rows
  for _, e in ipairs(rows) do
    if e.count >= 2 then R.repeatCount = R.repeatCount + 1 end
  end
  table.sort(rows, function(a, b)
    if a.gold ~= b.gold then return a.gold > b.gold end
    if a.count ~= b.count then return a.count > b.count end
    return a.name < b.name
  end)
  return R, rows
end

local function partyResult(S, list, field, goldField, n)
  local R, rows = parties(list, field, goldField, S.db)
  local out = {}
  for i = 1, math.min(n or SM.PARTY_N, #rows) do
    local e = rows[i]
    e.share = pct(e.gold, R.total)
    out[i] = e
  end
  R.rows, R.top = out, out[1]
  R["repeat"] = R.repeatCount; R.repeatCount = nil
  return R
end

function SM.Buyers(db, range, char, now, extra, n)
  local S = scope(db, range, char, now, extra)
  return partyResult(S, S.sales, "buyer", "gross", n)
end

function SM.Sellers(db, range, char, now, extra, n)
  local S = scope(db, range, char, now, extra)
  return partyResult(S, S.buys, "seller", "price", n)
end

-- ## Sell-through by posting duration ----------------------------------------------------------
-- SM.ByDuration(db, range, char, now, extra, n) ->
--   { durations = { { code (1, 2, 3), hours (2, 8, 24), label, sold, expired, cancelled, lost, posts, resolved,
--     sellThrough } }, unknown = { sold, expired, cancelled, lost, posts } (records whose posting has no known
--     duration), best (the duration row with the highest sellThrough over Rate.Enough resolved units and postings,
--     or nil), items = { { name, link, itemID, total, byDuration = { [code] = same fields } } most units
--     first, n rows (default SM.TOP_ITEMS); total and byDuration count units with a known duration, an item with
--     none is left out), count (items listed) }
--   Units, not records; posts counts the postings that sold or failed (not cancels; Rate.NewPosting), totals only.
--   expired = expiries with a known outcome, lost = postings that never resolved (expiry records with lost = true),
--   cancelled = pulled back by you. sellThrough =
--   Rate.SaleRate(sold, expired + lost); cancelled units do not count against it. nil when nothing resolved.
SM.TOP_ITEMS = 8
SM.DURATIONS = { { code = 1, hours = 2, label = A.L["2h"] }, { code = 2, hours = 8, label = A.L["8h"] },
  { code = 3, hours = 24, label = A.L["24h"] } }

local function newDur() return { sold = 0, expired = 0, cancelled = 0, lost = 0, posts = 0 } end
local function finishDur(d)
  d.resolved = d.sold + d.expired + d.lost
  d.sellThrough = A.Rate.SaleRate(d.sold, d.expired + d.lost)
end

function SM.ByDuration(db, range, char, now, extra, n)
  local S = scope(db, range, char, now, extra)
  local durOf = {} -- posting id -> duration code or false
  local function codeOf(postingId)
    if not postingId then return false end
    local c = durOf[postingId]
    if c == nil then
      local p = A.Archive.PostingByID(S.db, postingId)
      c = p and Q.DURATION_HOURS[p.duration] and p.duration or false
      durOf[postingId] = c
    end
    return c
  end
  local R = { durations = {}, unknown = newDur(), items = {} }
  for i, d in ipairs(SM.DURATIONS) do
    R.durations[i] = { code = d.code, hours = d.hours, label = d.label, sold = 0, expired = 0, cancelled = 0, lost = 0,
      posts = 0 }
  end
  local byItem, seen = {}, {} -- seen: posting ids counted in a duration's postings
  local function add(r, field)
    local q = r.qty or 0
    local code = codeOf(r.postingId)
    local total = code and R.durations[code] or R.unknown
    total[field] = total[field] + q
    if field ~= "cancelled" then total.posts = total.posts + A.Rate.NewPosting(seen, r) end
    local name = r.itemName or "?"
    local it = byItem[name]
    if not it then
      it = { name = name, link = r.link, itemID = r.itemID or A.Util.ItemIDFromLink(r.link), total = 0,
        byDuration = { newDur(), newDur(), newDur() } }
      byItem[name] = it; R.items[#R.items + 1] = it
    end
    it.link = it.link or r.link
    if code then -- the items' Units are the units with a known duration: the rest is in the Unknown row
      it.total = it.total + q
      it.byDuration[code][field] = it.byDuration[code][field] + q
    end
  end
  for _, s in ipairs(S.sales) do add(s, "sold") end
  for _, f in ipairs(S.fails) do
    if f.kind == "cancelled" then add(f, "cancelled")
    elseif f.kind == "expired" then add(f, f.lost and "lost" or "expired") end
  end
  for _, d in ipairs(R.durations) do
    finishDur(d)
    if d.sellThrough and A.Rate.Enough(d.resolved, d.posts) and (not R.best or d.sellThrough > R.best.sellThrough) then
      R.best = d
    end
  end
  finishDur(R.unknown)
  table.sort(R.items, function(a, b)
    if a.total ~= b.total then return a.total > b.total end
    return a.name < b.name
  end)
  for i = #R.items, 1, -1 do
    if R.items[i].total == 0 then table.remove(R.items, i) end
  end
  R.count = #R.items
  for i = #R.items, (n or SM.TOP_ITEMS) + 1, -1 do R.items[i] = nil end
  for _, it in ipairs(R.items) do
    for _, d in ipairs(it.byDuration) do finishDur(d) end
  end
  return R
end

-- ## Gold by source -------------------------------------------------------------------------
-- { rows = { { key, label, color, inn, out, net, count } }, total = { inn, out, net, count } }.
-- "ah" first (inn / out exactly as Query.Totals inflow / outflow; count: sales, purchases, posts and cancellations
-- with a fee), then every Other.KINDS entry in order (zeros kept so the layout stays fixed). Other records follow the
-- range, character and realm (extra.realm); ignored characters are left out. The "transfer" row (mail and trades
-- between your own characters) is listed but left out of the total unless settings.includeTransfers is on. Item / tag
-- / AH filters (extra) apply to the AH only, as in Activity > Other.
function SM.GoldFlow(db, range, char, now, extra)
  local T = Q.Totals(db, range, char, now, extra)
  local rows = { { key = "ah", label = A.L["AH"], color = "catAh", inn = T.inflow, out = T.outflow, net = T.net,
    count = T.soldCount + T.purchaseCount + T.postCount + T.cancelFeeCount } }
  local by = {}
  for _, k in ipairs(A.Other.KINDS) do
    local r = { key = k.key, label = k.label, color = k.color, inn = 0, out = 0, net = 0, count = 0 }
    by[k.key] = r; rows[#rows + 1] = r
  end
  local own = A.Other.OwnSet(db)
  for _, r in ipairs(Q.Filter(A.Archive.OtherList(db), range, char, now, Q.RealmScope(extra))) do
    local b = by[A.Other.Kind(r, own)]
    if b then
      local amt = r.amount or 0
      if amt > 0 then b.inn = b.inn + amt else b.out = b.out - amt end
      b.count = b.count + 1
    end
  end
  local total = { key = "total", label = A.L["Total"], inn = 0, out = 0, net = 0, count = 0 }
  local withTransfers = A.Other.IncludeTransfers(db)
  for _, r in ipairs(rows) do
    r.net = r.inn - r.out
    if withTransfers or r.key ~= "transfer" then
      total.inn = total.inn + r.inn; total.out = total.out + r.out; total.count = total.count + r.count
    end
  end
  total.net = total.inn - total.out
  return { rows = rows, total = total }
end

-- ## Overview --------------------------------------------------------------------------

-- Flat table for a dense grid. Fields (nil when not available):
--   Money: gross, cut, net, spent, depositPaid, depositBack, depositLost, activeDays, avgNetPerDay,
--     bestDay { date, net }, worstDay
--   Sales: soldCount, soldQty, avgSale (gross per sale), avgUnit (gross per unit), uniqueItemsSold
--   Listings: posts, expiredCount, cancelledCount, expiredQty, cancelledQty, saleRate, cancelRate,
--     expiryRate, activeListings { count, qty, gold, soon, overdue } (open now, ignores the range)
--   Timing: avgTimeToSell, medianTimeToSell, timeCoverage, avgRelists
--   Fees: cutPct, depositLostPct, feesTotal, feesPct
--   Items: bestItem, worstItem (ItemsByProfitPerDay rows), topLoss (item with most deposit lost)
--   Patterns: peakSaleHour (0-23, most gold), peakSaleWeekday (1-7 Mon = 1), bestPostHour,
--     bestPostWeekday (BestTimes buckets, minimum sample applied)
--   Records: biggestSale, mostSold, mostProfitable, streak, distinctItems, activeChars
--   Groups: chars (count), topChar (PerCharacter row), tags (count), topTag (Tags.Totals row)
--   empty: nothing recorded in the range
function SM.Overview(db, range, char, now, extra, st, bt, tts)
  st = st or ST.Compute(db, range, char, now, extra)
  local m, L, rec = st.money, st.listings, st.records
  tts = tts or SM.TimeToSell(db, range, char, now, extra) -- the page passes the one it already has
  bt = bt or SM.BestTimes(db, range, char, now, extra) -- the page passes the one it already has
  local fees = SM.Fees(db, range, char, now, extra)
  local ranked = SM.ItemsByProfitPerDay(db, range, char, now, extra, 1)
  local unique = rec.soldItems -- items with a sale in the range
  local wd, hr = ST.PeakIndex(st.weekday), ST.PeakIndex(st.hour)
  local T = st.totals
  return {
    allNet = SM.GoldFlow(db, range, char, now, extra).total.net,
    gross = m.gross, cut = m.cut, net = m.net, spent = m.spent, depositPaid = m.depositPaid,
    depositBack = m.depositBack, depositLost = m.depositLost, activeDays = m.activeDays,
    avgNetPerDay = m.avgNetPerDay, bestDay = m.bestDay, worstDay = m.worstDay,
    soldCount = T.soldCount, soldQty = T.soldQty, avgSale = mean(m.gross, T.soldCount),
    avgUnit = mean(m.gross, T.soldQty), uniqueItemsSold = unique,
    posts = L.posts, postUnits = L.postUnits, expiredCount = L.expiredCount, cancelledCount = L.cancelledCount,
    expiredQty = L.expiredQty, cancelledQty = L.cancelledQty, saleRate = L.saleRate,
    cancelRate = L.cancelRate, expiryRate = L.expiryRate,
    activeListings = Q.OpenListings(db, now, char, extra),
    avgTimeToSell = tts.avg, medianTimeToSell = tts.median, timeCoverage = tts.coverage,
    avgRelists = tts.avgRelists,
    cutPct = fees.cutPct, depositLostPct = fees.depositLostPct, feesTotal = fees.total, feesPct = fees.totalPct,
    bestItem = ranked.best[1], worstItem = ranked.worst[1], topLoss = st.losses.byDeposit[1],
    peakSaleHour = hr and tonumber(st.hour[hr].label) or nil, peakSaleWeekday = wd,
    bestPostHour = bt.bestHour, bestPostWeekday = bt.bestWeekday,
    biggestSale = rec.biggestSale, mostSold = rec.mostSold, mostProfitable = rec.mostProfitable,
    streak = rec.streak, distinctItems = rec.distinctItems, activeChars = rec.activeChars,
    chars = #st.chars, topChar = SM.TopCharacter(db, range, char, now, extra),
    tags = #(st.tags or {}), topTag = (st.tags or {})[1],
    empty = st.empty,
  }
end

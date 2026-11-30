-- Sale rate from exposure, sell-through and the "stop posting" flag. Pure Lua: runs offline in tests.
--
-- Exposure model: a posting of q units exposes each unit from the posting time until the unit sells,
-- the posting is cancelled (cancel time, not a failure), the posting expires (full duration, a failure)
-- or, while open, until now. The posting end is the posting's endT when it has one, else its duration.
-- rate = units sold / unit-days listed, shrunk to a class prior (the median rate of all items):
--   lambda = (S + k * lambda0) / (H + k)            per unit-day
--   P(sell within T days) = 1 - (beta / (beta + T)) ^ alpha,  alpha = S + k * lambda0, beta = H + k
-- One pass over the postings and the sales builds every item's numbers (Rate.Build); Rate.Index caches it.
local A = AHLedger
local U = A.Util
local R = {}
A.Rate = R

R.PRIOR_K = 4 -- pseudo unit-days of the prior
R.LOW_SALES = 3 -- fewer units sold than this: low confidence
R.STALE_DAYS = 3 -- newest posting or sale older than this: stale
R.HORIZON_DAYS = 1 -- the displayed sell chance is P(sell within this many days)
R.STOP_MIN_UNITS = 5 -- closed units needed before the stop flag can fire
R.STOP_SELL_THROUGH = 0.25 -- sell-through under this (with enough units) flags the item
R.CACHE_SECONDS = 60

local DURATION_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
local function durationHours(p)
  local Q = A.Query
  return ((Q and Q.DURATION_HOURS) or DURATION_HOURS)[p.duration]
end

-- ## Model --------------------------------------------------------------------------------------

-- Shrunk rate per unit-day plus the gamma shape and rate. lambda0 nil/0 = no prior.
function R.Shrink(sold, days, lambda0, k)
  k = k or R.PRIOR_K
  local alpha = (sold or 0) + k * (lambda0 or 0)
  local beta = (days or 0) + k
  return alpha / beta, alpha, beta
end

-- P(a unit sells within T days) under the gamma-distributed rate.
function R.PSell(alpha, beta, T)
  if not alpha or not beta or beta <= 0 or alpha < 0 then return nil end
  T = math.max(T or R.HORIZON_DAYS, 0)
  return 1 - (beta / (beta + T)) ^ alpha
end

-- Units sold and unit-days listed of one posting. sales = { q = units sold on it, qt = sum of unit x sale time }
-- (nil when none). Returns sold, unit-days, or nil when the posting has no start or end to measure.
function R.PostingExposure(p, sales, now)
  local q, start = p.qty or 0, p.t
  if q <= 0 or not start then return nil end
  local hours = durationHours(p)
  local stop
  if p.state == "open" then
    stop = now
    if hours then stop = math.min(now, start + hours * 3600) end
  else
    stop = p.endT or (hours and start + hours * 3600)
  end
  if not stop then return nil end
  local sold, soldSecs = 0, 0
  if sales then sold, soldSecs = sales.q, math.max(0, sales.qt - sales.q * start) end
  local unsold = math.max(0, q - sold)
  return sold, (soldSecs + unsold * math.max(0, stop - start)) / 86400
end

-- ## One pass over postings and sales -----------------------------------------------------------

local function median(list)
  if #list == 0 then return nil end
  table.sort(list)
  local n = #list
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- Units sold per posting id from sale records: { [postingId] = { q = units, qt = sum of unit x time, lastT } }.
function R.SoldBy(sales)
  local soldBy = {}
  for _, r in ipairs(sales or {}) do
    local id = r.postingId
    if id and (r.qty or 0) > 0 then
      local e = soldBy[id]
      if not e then e = { q = 0, qt = 0, lastT = 0 }; soldBy[id] = e end
      e.q = e.q + r.qty; e.qt = e.qt + r.qty * (r.t or 0)
      if (r.t or 0) > e.lastT then e.lastT = r.t end
    end
  end
  return soldBy
end

-- posts: postings (any state but pending), sales: sale records (postingId ties a sale to its posting).
-- Returns { prior (median rate per unit-day over items with exposure), lambda0 = prior, get = fn(itemID, name) }.
-- get returns { sold, days, lastT } summed over the item's postings (id group plus the postings of its name
-- that carry no id), or nil when the item has none.
function R.Build(posts, sales, now)
  local soldBy = R.SoldBy(sales)
  local byID, byName = {}, {}
  local function slot(map, key)
    local e = map[key]
    if not e then e = { sold = 0, days = 0, lastT = 0 }; map[key] = e end
    return e
  end
  for _, p in ipairs(posts or {}) do
    local s = soldBy[p.id]
    local sold, days = R.PostingExposure(p, s, now)
    if sold then
      local id = p.itemID or U.ItemIDFromLink(p.link)
      local name = p.itemName or U.NameFromLink(p.link)
      local e = id and slot(byID, id) or (name and slot(byName, name))
      if e then
        e.sold = e.sold + sold; e.days = e.days + days
        local last = math.max(p.t or 0, s and s.lastT or 0)
        if last > e.lastT then e.lastT = last end
      end
    end
  end
  local rates = {}
  for _, map in ipairs({ byID, byName }) do
    for _, e in pairs(map) do
      if e.days > 0 then rates[#rates + 1] = e.sold / e.days end
    end
  end
  local prior = median(rates)
  local function get(itemID, name)
    local a = itemID and byID[itemID]
    local b = name and byName[name]
    if not a and not b then return nil end
    if a and b then
      return { sold = a.sold + b.sold, days = a.days + b.days, lastT = math.max(a.lastT, b.lastT) }
    end
    return a or b
  end
  return { prior = prior, lambda0 = prior, get = get }
end

-- The item's exposure numbers from a Build result: { sold, days, lambda, rawLambda, chance (P within HORIZON_DAYS),
-- lowConfidence, stale, lastT }, or nil when the item has no measurable posting.
function R.Item(ix, itemID, name, now)
  local e = ix and ix.get(itemID, name)
  if not e then return nil end
  local lambda, alpha, beta = R.Shrink(e.sold, e.days, ix.lambda0)
  return { sold = e.sold, days = e.days, lambda = lambda, alpha = alpha, beta = beta,
    rawLambda = e.days > 0 and e.sold / e.days or nil, chance = R.PSell(alpha, beta, R.HORIZON_DAYS),
    lowConfidence = e.sold < R.LOW_SALES, stale = e.lastT > 0 and now - e.lastT > R.STALE_DAYS * 86400,
    lastT = e.lastT > 0 and e.lastT or nil, prior = ix.lambda0 }
end

-- Badge text for the confidence of an R.Item result: "low confidence", "stale", both, or nil.
function R.Badge(x)
  if not x then return nil end
  local parts = {}
  if x.lowConfidence then parts[#parts + 1] = "low confidence" end
  if x.stale then parts[#parts + 1] = "stale" end
  if #parts == 0 then return nil end
  return table.concat(parts, ", ")
end

-- ## Cache for startT-only queries (ItemStats) ---------------------------------------------------

local cache = { v = -1, by = {} }
function R.Invalidate() cache = { v = -1, by = {} } end

-- Build result for the postings that started at or after startT (nil = all time), ignored characters left out.
-- Cached per data version and startT (to the minute).
function R.Index(db, startT, now)
  if cache.v ~= A.Data.version then cache = { v = A.Data.version, by = {} } end
  local key = (startT and math.floor(startT / R.CACHE_SECONDS) or "all") .. "|" .. math.floor(now / R.CACHE_SECONDS)
  local ix = cache.by[key]
  if ix then return ix end
  local posts = {}
  for _, p in ipairs(A.Query.PostingList(db, startT, false)) do
    if (not startT or (p.t or 0) >= startT) and not A.Query.IsIgnored(p.char) then posts[#posts + 1] = p end
  end
  local view = A.Archive.View(db, startT)
  ix = R.Build(posts, view.sales, now)
  local n = 0
  for _ in pairs(cache.by) do n = n + 1 end
  if n >= 8 then cache.by = {} end
  cache.by[key] = ix
  return ix
end

-- ## Sell-through, lost deposits and the stop flag ---------------------------------------------

-- t = { sold, expired (units), depositLost, depositBack, gross, cut, cost (copper per unit or nil) }.
-- Returns { sellThrough = sold / (sold + expired) (cancels are not failures), lostDepositRate = lost / (lost +
-- returned) (nil without deposits), units = sold + expired, stop = reason text or nil }.
-- Stop posting (needs R.STOP_MIN_UNITS closed units): the deposits lost exceed the profit before deposits
-- (gross - cut - cost x sold; without a cost, gross - cut), or the sell-through is under R.STOP_SELL_THROUGH.
function R.Flags(t)
  local sold, expired = t.sold or 0, t.expired or 0
  local units = sold + expired
  local out = { units = units }
  if units > 0 then out.sellThrough = sold / units end
  local lost, back = t.depositLost or 0, t.depositBack or 0
  if lost + back > 0 then out.lostDepositRate = lost / (lost + back) end
  if units >= R.STOP_MIN_UNITS then
    local profit = (t.gross or 0) - (t.cut or 0) - (t.cost and t.cost * sold or 0)
    if lost > 0 and lost > profit then
      out.stop = "deposits lost exceed profit"
    elseif out.sellThrough < R.STOP_SELL_THROUGH then
      out.stop = string.format("sell-through %d%% over %d units", U.Round(out.sellThrough * 100), units)
    end
  end
  return out
end

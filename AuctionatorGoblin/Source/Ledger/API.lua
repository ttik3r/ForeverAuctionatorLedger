-- Public API for other addons: AGB.API.v1. Documented in docs/api.md and skills/agb-api/SKILL.md (keep both).
-- Every call is safe to make at any time (before the database is ready it returns nil), never
-- raises, and returns plain values or tables the caller must treat as read-only (GetPostHint's is the
-- cached hint the tooltip reads). Money is copper.
local A = AGB
local U = A.Util
local IS, Q = A.ItemStats, A.Query

local V1 = {}
A.API = { v1 = V1 }

local PERIODS = { ["1d"] = true, ["7d"] = true, ["30d"] = true, ["90d"] = true, all = true }

-- item: itemID (number), item link, or item name -> { itemID?, name?, vk? }; nil when unusable. A link keeps its version
-- (vk): a random-suffix version is an item of its own, with its own stats.
local function resolve(item)
  if type(item) == "number" then return { itemID = item } end
  if type(item) ~= "string" or item == "" then return nil end
  local id = U.ItemIDFromLink(item)
  if id then return { itemID = id, name = U.NameFromLink(item), vk = A.Versions.Key(A.History and A.History.VersionKey(item)) } end
  return { name = item }
end

local function period(p) return PERIODS[p] and p or "all" end

-- Runs fn(db, item, period) under pcall; nil on any failure or when not ready.
local function call(item, p, fn)
  if not A.DB.ready then return nil end
  local it = resolve(item)
  if not it then return nil end
  local ok, a, b = pcall(fn, A.DB.Get(), it, period(p))
  if ok then return a, b end
end

-- The tooltip's cached numbers (ItemStats.Stats): another addon's tooltip hook asks for the same item every refresh.
local function stats(db, it, p)
  return IS.Stats(db, it, p, time())
end

function V1.GetVersion() return 1 end

-- Per-item numbers over a period ("1d" | "7d" | "30d" | "90d" | "all", default "all"), or nil.
-- Fields (nil when unknown): soldQty, gross, cut, avgSell, minSell, maxSell, expired, cancelled,
-- depositLost, saleRate (0..1), boughtQty, spent, avgBuy, lastSoldT, lastSoldUnit, lastBoughtT,
-- lastBoughtUnit, sellChance (SellChance, 0..1, within 24 h; nil while the item has no data yet), confidence ("low confidence"/
-- "stale"), sellThrough, lostDepositRate, stopPosting (reason text in English, the last 30 days whatever the period), cost, costSource ("override"|"purchases"|"crafted"), profitPerUnit, profitPct.
function V1.GetItemStats(item, p)
  return call(item, p, function(db, it, per)
    local S = stats(db, it, per)
    if not S.hasTrades and not S.cost then return nil end
    return { soldQty = S.soldQty, gross = S.gross, cut = S.cut, avgSell = S.avgSell, minSell = S.minSell,
      maxSell = S.maxSell, expired = S.expired, cancelled = S.cancelled, depositLost = S.depositLost,
      saleRate = S.rate, boughtQty = S.boughtQty, spent = S.spent, avgBuy = S.avgBuy,
      lastSoldT = S.lastSoldT, lastSoldUnit = S.lastSoldUnit, lastBoughtT = S.lastBoughtT,
      lastBoughtUnit = S.lastBoughtUnit, cost = S.cost, costSource = S.costSource,
      profitPerUnit = S.profitPerUnit, profitPct = S.profitPct, sellChance = S.sellChance,
      confidence = A.SellChance.BadgeCode(S.exposure.confidence, S.exposure.scanOnly),
      sellThrough = S.sellThrough, lostDepositRate = S.lostDepositRate, stopPosting = S.stopEn }
  end)
end

-- Units sold / (sold + expired) as 0..1 (a cancel is no failure), or nil without a sale or expiry.
function V1.GetSaleRate(item, p)
  return call(item, p, function(db, it, per) return stats(db, it, per).rate end)
end

-- Unit price and time of the last sale, or nil.
function V1.GetLastSold(item)
  return call(item, "all", function(db, it, per)
    local S = stats(db, it, per)
    return S.lastSoldUnit, S.lastSoldT
  end)
end

-- Unit price and time of the last purchase, or nil.
function V1.GetLastBought(item)
  return call(item, "all", function(db, it, per)
    local S = stats(db, it, per)
    return S.lastBoughtUnit, S.lastBoughtT
  end)
end

-- Cost per unit and where it comes from ("override" | "purchases" | "crafted"), or nil.
function V1.GetCostBasis(item)
  return call(item, "all", function(db, it) return A.Cost.Basis(db, it) end)
end

-- Profit per unit sold in the period (average sell - AH cut - cost basis) and as percent of the
-- cost, or nil when the cost or the sales are unknown.
function V1.GetProfitPerUnit(item, p)
  return call(item, p, function(db, it, per)
    local S = stats(db, it, per)
    return S.profitPerUnit, S.profitPct
  end)
end

-- Post price hint from the last 90 days of your own postings: { price (median unit sell price),
-- low, high, n (sales used), hours (median time to sell or nil), atOrBelow = { rate, units },
-- above = { rate, units } (rate = units sold / (sold + expired)), chance (sell chance within horizon hours),
-- horizon (24), confidence }, or nil without sales.
function V1.GetPostHint(item)
  return call(item, "all", function(db, it) return IS.Hint(db, it, time()) end)
end

-- Market value of an item: the median of daily closes over the last 14 days, or of the latest days after a price step
-- (Market.ComputeValue; own candles, else Auctionator's daily low; Auctionator's current price under 3 days of data).
-- An item link prices its own version (History.DBKeyForItem: a random-suffix version's price key). Returns
-- copper, { source ("median"|"current"|"thin"), days, volatility (% of the value, or nil),
-- volume (median listed quantity per day, or nil) }, or nil without any price.
function V1.GetMarketValue(item)
  return call(item, "all", function(db, it)
    if not it.itemID then return nil end
    local key = (type(item) == "string" and A.History and A.History.DBKeyForItem(item)) or tostring(it.itemID)
    local v = A.Market.ValueOf(key, time(), db)
    if not v.value then return nil end
    return v.value, { source = v.source, days = v.days, volatility = v.volatility, volume = v.volume }
  end)
end

-- Account-wide totals of a period: gross, cut, depositPaid, depositLost, cancelFees, spent, net (real AH cash
-- flow), soldQty, saleRate. Respects the characters the user ignores.
function V1.GetTotals(p)
  if not A.DB.ready then return nil end
  local ok, T = pcall(Q.Totals, A.DB.Get(), period(p), nil, time())
  if not ok then return nil end
  return { gross = T.gross, cut = T.cut, depositPaid = T.depositPaid, depositLost = T.depositLost,
    cancelFees = T.cancelFees, spent = T.spent, net = T.net, soldQty = T.soldQty, saleRate = T.saleRate }
end

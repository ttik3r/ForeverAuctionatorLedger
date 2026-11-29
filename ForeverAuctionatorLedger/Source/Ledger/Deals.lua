-- Flip candidates from your own history: items that sell (good sale rate, enough sales)
-- where your average sell price after the AH cut is above Auctionator's current price.
-- Pure Lua; the shopping list itself is created through the Auctionator adapter.
local A = AHLedger
local D = {}
A.Deals = D

D.MIN_RATE = 0.5       -- sale rate: sold / (sold + expired + cancelled)
D.MIN_SOLD = 3         -- units sold in the range
D.DEFAULT_MARGIN = 0.10
D.FALLBACK_CUT = 0.05  -- when an item has no recorded cut ratio
D.LIST_NAME = "Ledger Flips"

D.MARGINS = { 0.05, 0.10, 0.15, 0.20, 0.25 }

function D.Margin(settings)
  local m = settings and settings.flipMargin
  if type(m) == "number" and m >= 0 and m < 1 then return m end
  return D.DEFAULT_MARGIN
end

-- rows: Query.Items rows. priceOf(row) -> current Auctionator price (copper) or nil.
-- cfg: { margin, minRate, minSold }. Returns candidates, best profit per unit first:
-- { itemName, link, itemID, current, avgSell, afterCut, target, profit, margin, saleRate, soldQty }
-- afterCut = avg sell minus the cut recorded for the item (or 5%); target = afterCut less the
-- margin; profit = afterCut - current (what one unit earns when bought at the current price).
function D.Candidates(rows, priceOf, cfg)
  cfg = cfg or {}
  local margin = cfg.margin or D.DEFAULT_MARGIN
  local minRate, minSold = cfg.minRate or D.MIN_RATE, cfg.minSold or D.MIN_SOLD
  local out = {}
  for _, r in ipairs(rows) do
    if r.avgPrice and r.saleRate and r.saleRate >= minRate and (r.soldQty or 0) >= minSold then
      local cutRatio = (r.gross or 0) > 0 and (r.cut or 0) / r.gross or D.FALLBACK_CUT
      cutRatio = math.max(0, math.min(0.5, cutRatio))
      local afterCut = math.floor(r.avgPrice * (1 - cutRatio))
      local current = priceOf(r)
      if current and current > 0 and afterCut > current then
        out[#out + 1] = { itemName = r.itemName, link = r.link, itemID = r.itemID, current = current,
          avgSell = r.avgPrice, afterCut = afterCut, target = math.floor(afterCut * (1 - margin)),
          profit = afterCut - current, margin = margin, saleRate = r.saleRate, soldQty = r.soldQty, perDay = r.perDay }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.itemName < b.itemName
  end)
  return out
end

-- ## Restock and stock value

D.DEFAULT_RESTOCK = 20 -- units to keep on hand
D.RESTOCK_CHOICES = { 5, 10, 20, 40, 80, 200 }
D.RESTOCK_LIST_NAME = "Ledger Restock"

function D.RestockLevel(settings)
  local v = settings and settings.restockLevel
  if type(v) == "number" and v >= 1 and v <= 10000 then return math.floor(v) end
  return D.DEFAULT_RESTOCK
end

-- Candidates (profitable at the current price, see Candidates) that are short of the stock level.
-- heldOf(c) -> units on hand (nil counts as 0). Returns copies with held and need = level - held,
-- in the order given.
function D.Restock(cands, heldOf, level)
  local out = {}
  for _, c in ipairs(cands) do
    local held = heldOf(c) or 0
    if held < level then
      local copy = {}
      for k, v in pairs(c) do copy[k] = v end
      copy.held, copy.need = held, level - held
      out[#out + 1] = copy
    end
  end
  return out
end

-- Value of the stock on hand at current Auctionator prices. items: array; heldOf(it) -> units,
-- priceOf(it) -> copper or nil (unpriced items are counted, not valued).
-- Returns { value, items (with stock), unpriced }.
function D.StockValue(items, heldOf, priceOf)
  local R = { value = 0, items = 0, unpriced = 0 }
  for _, it in ipairs(items) do
    local held = heldOf(it) or 0
    if held > 0 then
      R.items = R.items + 1
      local p = priceOf(it)
      if p and p > 0 then R.value = R.value + p * held else R.unpriced = R.unpriced + 1 end
    end
  end
  return R
end

-- Same as SearchSpec plus the quantity to buy.
function D.RestockSpec(c)
  local spec = D.SearchSpec(c)
  spec.quantity = c.need
  return spec
end

-- Input for the adapter's ConvertToSearchString: exact name, max price = target buy.
function D.SearchSpec(c)
  return { searchString = c.itemName, isExact = true, maxPrice = c.target }
end

-- ## Post price hint
-- From your own closed postings of one item: what price it sold at, how fast, and how postings
-- above and below that price fared. sales/failures: records of the item; postings: the item's
-- postings (any state). Returns nil without sales, else
-- { price (median unit price of the last D.HINT_SALES sales), low, high, n (sales used),
--   hours (median hours from posting to sale, nil when unmatched),
--   atOrBelow = { rate, units }, above = { rate, units } } (rate/units nil without closed postings there).
D.HINT_SALES = 15

local function median(list)
  if #list == 0 then return nil end
  table.sort(list)
  local n = #list
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

function D.PostHint(sales, failures, postings)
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
  for i = 1, math.min(#list, D.HINT_SALES) do
    local r = list[i]
    prices[#prices + 1] = math.floor((r.gross or 0) / r.qty)
    local p = r.postingId and byId[r.postingId]
    if p and p.t and r.t and r.t >= p.t then waits[#waits + 1] = (r.t - p.t) / 3600 end
  end
  local hint = { n = #prices, hours = median(waits) }
  local lo, hi = prices[1], prices[1]
  for _, v in ipairs(prices) do lo = math.min(lo, v); hi = math.max(hi, v) end
  hint.low, hint.high = lo, hi
  hint.price = math.floor(median(prices))
  -- How closed postings fared by price tier.
  local soldBy, lostBy = {}, {}
  for _, r in ipairs(sales or {}) do
    if r.postingId then soldBy[r.postingId] = (soldBy[r.postingId] or 0) + (r.qty or 0) end
  end
  for _, r in ipairs(failures or {}) do
    if r.postingId then lostBy[r.postingId] = (lostBy[r.postingId] or 0) + (r.qty or 0) end
  end
  local tiers = { atOrBelow = { sold = 0, lost = 0 }, above = { sold = 0, lost = 0 } }
  for _, p in ipairs(postings or {}) do
    if p.state ~= "open" and p.state ~= "pending" and p.unit then
      local t = p.unit <= hint.price and tiers.atOrBelow or tiers.above
      t.sold = t.sold + (soldBy[p.id] or 0)
      t.lost = t.lost + (lostBy[p.id] or 0)
    end
  end
  for key, t in pairs(tiers) do
    local units = t.sold + t.lost
    hint[key] = { units = units > 0 and units or nil, rate = units > 0 and t.sold / units or nil }
  end
  return hint
end

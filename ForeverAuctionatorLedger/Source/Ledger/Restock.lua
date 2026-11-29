-- Restock and stock value, priced against market value (Market.ComputeValue) instead of your own
-- averages: items you sell well, short of the stock level, that Auctionator lists at or below a
-- chosen share of their market value. Pure Lua; the shopping list itself is created through the
-- Auctionator adapter.
local A = AHLedger
local R = {}
A.Restock = R

R.MIN_RATE = 0.5       -- sale rate: sold / (sold + expired + cancelled)
R.MIN_SOLD = 3         -- units sold in the range
R.DEFAULT_BELOW = 0.90 -- buy at or below this share of market value
R.BELOW_CHOICES = { 0.70, 0.80, 0.90, 0.95, 1.00 }
R.DEFAULT_LEVEL = 20   -- units to keep on hand
R.LEVEL_CHOICES = { 5, 10, 20, 40, 80, 200 }
R.LIST_NAME = "Ledger Restock"

function R.Below(settings)
  local v = settings and settings.restockBelow
  if type(v) == "number" and v >= 0.1 and v <= 1 then return v end
  return R.DEFAULT_BELOW
end

function R.Level(settings)
  local v = settings and settings.restockLevel
  if type(v) == "number" and v >= 1 and v <= 10000 then return math.floor(v) end
  return R.DEFAULT_LEVEL
end

-- rows: Query.Items rows. valueOf(row) -> market value (copper) or nil; priceOf(row) -> current
-- Auctionator price or nil. cfg: { below, minRate, minSold }. Items that sell (rate and units) and
-- whose current price is at or below `below` of their market value, best profit per unit first:
-- { itemName, link, itemID, current, value, afterCut, target, profit, below, saleRate, soldQty, perDay }
-- afterCut = market value minus the cut recorded for the item (or 5%); target = value * below (the
-- max price of the shopping list); profit = afterCut - current (what a unit earns bought now).
function R.Candidates(rows, valueOf, priceOf, cfg)
  cfg = cfg or {}
  local below = cfg.below or R.DEFAULT_BELOW
  local minRate, minSold = cfg.minRate or R.MIN_RATE, cfg.minSold or R.MIN_SOLD
  local out = {}
  for _, r in ipairs(rows) do
    if r.saleRate and r.saleRate >= minRate and (r.soldQty or 0) >= minSold then
      local value, current = valueOf(r), priceOf(r)
      if value and value > 0 and current and current > 0 and current <= value * below then
        local cutRatio = (r.gross or 0) > 0 and (r.cut or 0) / r.gross or A.Market.FALLBACK_CUT
        cutRatio = math.max(0, math.min(0.5, cutRatio))
        local afterCut = math.floor(value * (1 - cutRatio))
        out[#out + 1] = { itemName = r.itemName, link = r.link, itemID = r.itemID, current = current,
          value = value, afterCut = afterCut, target = math.floor(value * below), profit = afterCut - current,
          below = below, saleRate = r.saleRate, soldQty = r.soldQty, perDay = r.perDay }
      end
    end
  end
  table.sort(out, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.itemName < b.itemName
  end)
  return out
end

-- Candidates short of the stock level. heldOf(c) -> units on hand (nil counts as 0). Returns copies
-- with held and need = level - held, in the order given.
function R.Short(cands, heldOf, level)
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

-- Value of the stock on hand at market value. items: array; heldOf(it) -> units, valueOf(it) ->
-- copper or nil (unpriced items are counted, not valued).
-- Returns { value, items (with stock), unpriced }.
function R.StockValue(items, heldOf, valueOf)
  local S = { value = 0, items = 0, unpriced = 0 }
  for _, it in ipairs(items) do
    local held = heldOf(it) or 0
    if held > 0 then
      S.items = S.items + 1
      local p = valueOf(it)
      if p and p > 0 then S.value = S.value + p * held else S.unpriced = S.unpriced + 1 end
    end
  end
  return S
end

-- Input for the adapter's ConvertToSearchString: exact name, max price = target buy, quantity = need.
function R.Spec(c)
  return { searchString = c.itemName, isExact = true, maxPrice = c.target, quantity = c.need }
end

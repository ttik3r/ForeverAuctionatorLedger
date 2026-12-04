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
-- Auctionator price or nil. cfg: { below, minRate, minSold, exactOf }. exactOf(row) -> true / false / nil
-- (History.IsExact of the row's link or id): false marks the candidate `inexact`. Items that sell (rate and units) and
-- whose current price is at or below `below` of their market value, best profit per unit first:
-- { itemName, link, itemID, current, value, afterCut, target, profit, below, saleRate, soldQty, perDay, inexact }
-- afterCut = market value minus the cut of the AH the item sells through (cfg.ah, else the row's `ah`, else
-- the faction AH: Util.Cut, 5% or 15% at Blackwater); target = value * below (the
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
        local cutRatio = A.Util.Cut(cfg.ah or r.ah)
        local afterCut = math.floor(value * (1 - cutRatio))
        out[#out + 1] = { itemName = r.itemName, link = r.link, itemID = r.itemID, current = current,
          value = value, afterCut = afterCut, target = math.floor(value * below), profit = afterCut - current,
          below = below, saleRate = r.saleRate, soldQty = r.soldQty, perDay = r.perDay,
          inexact = cfg.exactOf and cfg.exactOf(r) == false or nil }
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

-- Break-even nudge: held units whose market value, after the AH cut and the deposit per unit, now beats
-- what they cost. One pass over the inventory (bags, bank, mail, open auctions, every character not
-- ignored). costOf(itemID) -> unit cost or nil (Cost.Basis); posOf: { [itemID] = { qty, cost } } from the
-- Flips open positions, used when costOf has none; valueOf(itemID) -> market value or nil; nameOf(itemID).
-- cfg: { ah = "faction"|"blackwater" (the AH it would sell at, default faction), minProfit = copper per unit }.
-- Returns rows { itemID, name, held, cost, costSource, value, afterCut, profitUnit, profit } best total
-- profit first, and the summed profit.
function R.BreakEven(db, now, costOf, posOf, valueOf, nameOf, cfg)
  cfg = cfg or {}
  local cut = A.Util.Cut(cfg.ah)
  local held = {}
  for c, inv in pairs(db.inv or {}) do
    if not A.Query.IsIgnored(c) then
      for _, loc in ipairs(A.Inventory.LOCS) do
        for id, n in pairs(inv[loc] or {}) do held[id] = (held[id] or 0) + n end
      end
    end
  end
  for c, m in pairs(A.Inventory.ListedByChar(db, now)) do
    if not A.Query.IsIgnored(c) then for id, n in pairs(m) do held[id] = (held[id] or 0) + n end end
  end
  local rows, total = {}, 0
  for id, n in pairs(held) do
    if n > 0 then
      local cost, source, dep = costOf(id), "basis", 0
      local pos = posOf and posOf[id]
      if pos and pos.qty > 0 then
        dep = pos.dep / pos.qty
        if not cost then cost, source = pos.cost / pos.qty, "flips" end
      end
      local value = cost and valueOf(id)
      if cost and cost > 0 and value and value > 0 then
        local afterCut = math.floor(value * (1 - cut))
        local profitUnit = math.floor(afterCut - dep - cost)
        if profitUnit > (cfg.minProfit or 0) then
          rows[#rows + 1] = { itemID = id, name = nameOf and nameOf(id) or ("Item " .. id), held = n, cost = math.floor(cost),
            costSource = source, value = value, afterCut = afterCut, profitUnit = profitUnit, profit = profitUnit * n }
          total = total + profitUnit * n
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.itemID < b.itemID
  end)
  return rows, total
end

-- Open Flips positions folded per item id: { [itemID] = { qty, cost, dep } } (cost excludes deposits; both in copper).
function R.OpenPositions(db, now)
  local pos = {}
  if not (A.Flips and A.Flips.Compute) then return pos end
  for _, p in ipairs(A.Flips.Compute(db, "all", nil, now).open) do
    if p.itemID then
      local e = pos[p.itemID] or { qty = 0, cost = 0, dep = 0 }
      pos[p.itemID] = e
      e.qty = e.qty + p.qty; e.cost = e.cost + p.cost; e.dep = e.dep + p.deposits
    end
  end
  return pos
end

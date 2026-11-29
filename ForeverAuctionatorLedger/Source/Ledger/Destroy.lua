-- Destroy value of an item: what milling or prospecting it is worth, from a small static yield
-- table priced with Auctionator. Disenchanting is priced by Auctionator itself (adapter
-- H.DisenchantPrice), nothing is tabled here. Pure Lua.
--
-- ALL YIELD DATA BELOW IS UNVERIFIED (written from memory, never checked in game on Forever, and
-- Forever may not offer Inscription or Jewelcrafting at all): every entry carries verify = true.
-- perUnit is the expected units of the output per single herb or ore (a mill or prospect uses 5),
-- an estimate, not a drop table. Replace with checked numbers before trusting the line.
local A = AHLedger
local D = {}
A.Destroy = D

D.UNVERIFIED = true

-- Output item ids (TO VERIFY): pigments from milling, gems from prospecting.
local ALABASTER, DUSKY, GOLDEN = 39151, 39334, 39338
local MALACHITE, TIGERSEYE, SHADOWGEM, LESSER_MOONSTONE, MOSS_AGATE = 774, 818, 1210, 1705, 1206
local JADE, CITRINE, AQUAMARINE, STAR_RUBY = 1529, 3864, 7909, 7910
local BLUE_SAPPHIRE, LARGE_OPAL, HUGE_EMERALD, AZEROTH_DIAMOND = 12361, 12799, 12364, 12800

-- [inputItemID] = { kind = "mill" | "prospect", name, out = { { id, perUnit } }, verify = true }
D.YIELDS = {
  -- Herbs -> pigments (Inscription)
  [2447] = { kind = "mill", name = "Peacebloom", out = { { ALABASTER, 0.5 } }, verify = true },
  [765]  = { kind = "mill", name = "Silverleaf", out = { { ALABASTER, 0.5 } }, verify = true },
  [2449] = { kind = "mill", name = "Earthroot", out = { { ALABASTER, 0.5 } }, verify = true },
  [785]  = { kind = "mill", name = "Mageroyal", out = { { DUSKY, 0.5 } }, verify = true },
  [2450] = { kind = "mill", name = "Briarthorn", out = { { DUSKY, 0.5 } }, verify = true },
  [2453] = { kind = "mill", name = "Bruiseweed", out = { { DUSKY, 0.5 } }, verify = true },
  [3357] = { kind = "mill", name = "Liferoot", out = { { GOLDEN, 0.5 } }, verify = true },
  [3818] = { kind = "mill", name = "Fadeleaf", out = { { GOLDEN, 0.5 } }, verify = true },
  [3821] = { kind = "mill", name = "Goldthorn", out = { { GOLDEN, 0.5 } }, verify = true },
  -- Ores -> gems (Jewelcrafting)
  [2770]  = { kind = "prospect", name = "Copper Ore",
    out = { { MALACHITE, 0.12 }, { TIGERSEYE, 0.12 }, { SHADOWGEM, 0.06 } }, verify = true },
  [2771]  = { kind = "prospect", name = "Tin Ore",
    out = { { MALACHITE, 0.08 }, { TIGERSEYE, 0.08 }, { SHADOWGEM, 0.08 }, { LESSER_MOONSTONE, 0.05 }, { MOSS_AGATE, 0.05 } }, verify = true },
  [2772]  = { kind = "prospect", name = "Iron Ore",
    out = { { MOSS_AGATE, 0.1 }, { LESSER_MOONSTONE, 0.1 }, { JADE, 0.08 }, { CITRINE, 0.04 } }, verify = true },
  [3858]  = { kind = "prospect", name = "Mithril Ore",
    out = { { CITRINE, 0.1 }, { JADE, 0.1 }, { AQUAMARINE, 0.08 }, { STAR_RUBY, 0.05 } }, verify = true },
  [10620] = { kind = "prospect", name = "Thorium Ore",
    out = { { STAR_RUBY, 0.1 }, { BLUE_SAPPHIRE, 0.05 }, { LARGE_OPAL, 0.05 }, { HUGE_EMERALD, 0.05 }, { AZEROTH_DIAMOND, 0.01 } }, verify = true },
}

-- The yield entry for an item id, or nil.
function D.Lookup(itemID) return itemID and D.YIELDS[itemID] or nil end

-- Value of one unit of an input item: { kind, name, perUnit (copper), pairs (units per mill or
-- prospect), outputs = { { id, per, price } }, unpriced (outputs without a price), verify }, or
-- nil when the item is not in the table or no output has a price. priceOf(itemID) -> copper | nil.
function D.Value(itemID, priceOf)
  local e = D.Lookup(itemID)
  if not e then return nil end
  local R = { kind = e.kind, name = e.name, perUnit = 0, unpriced = 0, outputs = {}, verify = e.verify, batch = 5 }
  for _, o in ipairs(e.out) do
    local price = priceOf(o[1])
    R.outputs[#R.outputs + 1] = { id = o[1], per = o[2], price = price }
    if price and price > 0 then R.perUnit = R.perUnit + price * o[2] else R.unpriced = R.unpriced + 1 end
  end
  if R.perUnit <= 0 then return nil end
  R.perUnit = math.floor(R.perUnit)
  return R
end

D.KIND_LABEL = { mill = "Mill", prospect = "Prospect" }

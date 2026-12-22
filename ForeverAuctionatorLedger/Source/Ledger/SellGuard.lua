-- Sell protection (AHL-214): does a post pay less than selling the same units to a vendor, or (FAL-660, with
-- settings.sellGuardPaid on) than what you paid for them? The rule is the sale after the AH cut and the deposit
-- against the higher floor:
--   price x qty - floor(price x qty x cut) - deposit < max(vendor, paid) x qty
-- Pure: UI/SellGuard.lua reads the sell form (Blizzard's or Auctionator's) and asks Check.
local A = FAL
local SG = {}
A.SellGuard = SG

-- keeps a cut that is not exact in binary (0.29 x 100 = 28.999...) from losing a copper, as Verdict's deposit does
local EPS = 1e-7

local function num(v) return type(v) == "number" and v == v and A.Util.Readable(v) and v or nil end

-- What qty units at `price` each pay after the cut the game takes (floored, as on the invoice).
local function afterCut(price, qty, cut)
  local gross = price * qty
  return gross - math.floor(gross * cut + EPS)
end

-- inp: { vendor (copper per unit), paid (copper per unit you paid, nil = not checked), price (copper per unit), qty
-- (units, nil = 1), cut (fraction; nil = the faction AH's), deposit (copper for the whole post, nil = 0) }. nil without
-- a vendor price and a paid price, or without a price (nothing to warn about), else { below, kind ("vendor", or "paid"
-- when what you paid is the higher floor; the vendor wins a tie), net (what the post pays after the cut and the
-- deposit), vendorTotal (vendor x qty, nil without a vendor price), paidTotal (paid x qty, nil without paid),
-- breakEven (the lowest unit price whose net reaches the higher floor), cut (copper), deposit (copper) }.
function SG.Check(inp)
  local vendor, paid, price = num(inp.vendor), num(inp.paid), num(inp.price)
  vendor = (vendor and vendor > 0) and vendor or nil
  paid = (paid and paid > 0) and paid or nil
  if not ((vendor or paid) and price and price > 0) then return nil end
  local qty = num(inp.qty)
  qty = (qty and qty >= 1) and math.floor(qty) or 1
  local cut = num(inp.cut)
  if not (cut and cut >= 0 and cut < 1) then cut = A.Util.Cut("faction") end
  local deposit = num(inp.deposit)
  deposit = (deposit and deposit > 0) and deposit or 0
  local kind, unit = "vendor", vendor
  if paid and (not vendor or paid > vendor) then kind, unit = "paid", paid end
  local floorTotal = unit * qty
  local paidOut = afterCut(price, qty, cut)
  local net = paidOut - deposit
  -- afterCut grows with the price (the cut is under 1), so the estimate needs a step or two at most
  local need = floorTotal + deposit
  local be = math.max(1, math.floor(need / (qty * (1 - cut))))
  while afterCut(be, qty, cut) < need do be = be + 1 end
  while be > 1 and afterCut(be - 1, qty, cut) >= need do be = be - 1 end
  return { below = net < floorTotal, kind = kind, net = net, vendorTotal = vendor and vendor * qty,
           paidTotal = paid and paid * qty, breakEven = be, cut = price * qty - paidOut, deposit = deposit }
end

-- What you paid per unit for an item you post (FAL-660): your manual cost (Cost.Override), else the purchases you
-- still hold, else Cost.Basis (all your purchases, then crafts). The purchases held are Flips' open lots of the item
-- (the version's own for random-suffix gear), newest first up to `held` units (nil: no cap), averaged by unit: an old
-- cheap buy you sold long ago does not hide a dear one you still hold. item: { itemID, vk }; lots: Flips.Matched's.
-- Returns copper per unit (whole) and its Cost.SOURCE_LABEL key, or nil when no cost is known.
function SG.Paid(db, item, lots, held)
  local Cost = A.Cost
  local c = Cost.Override(db, item)
  if c then return c, "override" end
  local key = item.vk or item.itemID
  local left, units, spent = held or math.huge, 0, 0
  for i = #(lots or {}), 1, -1 do
    if left <= 0 then break end
    local lot = lots[i]
    if lot.key == key and (lot.rem or 0) > 0 and num(lot.unit) then
      local take = math.min(lot.rem, left)
      left, units, spent = left - take, units + take, spent + take * lot.unit
    end
  end
  if units > 0 then return math.floor(spent / units + 0.5), "purchases" end
  return Cost.Basis(db, item)
end

-- The formula deposit for the whole post (copper, an integer): Verdict.FormulaDeposit is that total divided by
-- the units, so it is rounded back here (29 / 7 x 7 is not 29 in doubles). nil without a vendor price.
function SG.FormulaDeposit(vendor, duration, ah, qty)
  qty = (type(qty) == "number" and qty >= 1) and qty or 1
  local per = A.Verdict.FormulaDeposit(vendor, duration, ah, qty)
  return per and math.floor(per * qty + 0.5) or nil
end

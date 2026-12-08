-- Sell protection (AHL-214): does a post pay less than selling the same units to a vendor? The rule is the sale
-- after the AH cut and the deposit against the vendor price:
--   price x qty - floor(price x qty x cut) - deposit < vendor x qty
-- Pure: UI/SellGuard.lua reads the sell form (Blizzard's or Auctionator's) and asks Check.
local A = AHLedger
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

-- inp: { vendor (copper per unit), price (copper per unit), qty (units, nil = 1), cut (fraction; nil = the faction
-- AH's), deposit (copper for the whole post, nil = 0) }. nil without a vendor price or a price (nothing to warn
-- about), else { below, net (what the post pays after the cut and the deposit), vendorTotal (vendor x qty),
-- breakEven (the lowest unit price whose net reaches vendorTotal), cut (copper), deposit (copper) }.
function SG.Check(inp)
  local vendor, price = num(inp.vendor), num(inp.price)
  if not (vendor and vendor > 0 and price and price > 0) then return nil end
  local qty = num(inp.qty)
  qty = (qty and qty >= 1) and math.floor(qty) or 1
  local cut = num(inp.cut)
  if not (cut and cut >= 0 and cut < 1) then cut = A.Util.Cut("faction") end
  local deposit = num(inp.deposit)
  deposit = (deposit and deposit > 0) and deposit or 0
  local vendorTotal = vendor * qty
  local paid = afterCut(price, qty, cut)
  local net = paid - deposit
  -- afterCut grows with the price (the cut is under 1), so the estimate needs a step or two at most
  local need = vendorTotal + deposit
  local be = math.max(1, math.floor(need / (qty * (1 - cut))))
  while afterCut(be, qty, cut) < need do be = be + 1 end
  while be > 1 and afterCut(be - 1, qty, cut) >= need do be = be - 1 end
  return { below = net < vendorTotal, net = net, vendorTotal = vendorTotal, breakEven = be,
           cut = price * qty - paid, deposit = deposit }
end

-- The formula deposit for the whole post (copper, an integer): Verdict.FormulaDeposit is that total divided by
-- the units, so it is rounded back here (29 / 7 x 7 is not 29 in doubles). nil without a vendor price.
function SG.FormulaDeposit(vendor, duration, ah, qty)
  qty = (type(qty) == "number" and qty >= 1) and qty or 1
  local per = A.Verdict.FormulaDeposit(vendor, duration, ah, qty)
  return per and math.floor(per * qty + 0.5) or nil
end

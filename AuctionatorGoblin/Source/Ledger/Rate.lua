-- Sale rate, sell-through and the "stop posting" flag. Pure Lua: runs offline in tests. The sell chance (exposure
-- model) lives in SellChance.
local A = AGB
local L = A.L
local U = A.Util
local R = {}
A.Rate = R

R.STOP_MIN_UNITS = 5 -- closed units needed before the stop flag can fire
R.STOP_MIN_POSTS = 3 -- and closed postings (sold or expired), so one big stack that expired is no verdict
R.STOP_SELL_THROUGH = 0.25 -- sell-through under this (with enough units) flags the item

-- Sale rate: units sold / (sold + expired) as 0..1, nil without either. A cancel is not a failure; every screen
-- that shows a sale rate or sell-through uses this.
function R.SaleRate(sold, expired)
  local units = (sold or 0) + (expired or 0)
  return units > 0 and (sold or 0) / units or nil
end

-- Enough closed units and postings (sold or expired) to judge a sale rate: R.STOP_MIN_UNITS and R.STOP_MIN_POSTS.
-- A posting closes through one or more records (part sold, the rest expired): count them with R.NewPosting.
function R.Enough(units, posts)
  return (units or 0) >= R.STOP_MIN_UNITS and (posts or 0) >= R.STOP_MIN_POSTS
end

-- 1 when record r closes a posting not yet in seen (marked there), else 0; a record without a posting id (an
-- import) is a posting of its own.
function R.NewPosting(seen, r)
  local pid = r.postingId
  if pid == nil then return 1 end
  if seen[pid] then return 0 end
  seen[pid] = true
  return 1
end

-- t = { sold, expired (units), closed (postings that sold or expired), depositLost, depositBack, gross, cut,
-- cost (copper per unit or nil) }.
-- Returns { sellThrough = R.SaleRate, lostDepositRate = lost / (lost + returned) (nil without deposits),
-- units = sold + expired, stop = reason text or nil (in the player's language), stopEn = the same in English (the API) }.
-- Stop posting (needs R.Enough: closed units and postings): the deposits lost exceed the profit before deposits
-- (gross - cut - cost x sold; without a cost, gross - cut), or the sell-through is under R.STOP_SELL_THROUGH.
function R.Flags(t)
  local sold, expired = t.sold or 0, t.expired or 0
  local units = sold + expired
  local out = { units = units, sellThrough = R.SaleRate(sold, expired) }
  local lost, back = t.depositLost or 0, t.depositBack or 0
  if lost + back > 0 then out.lostDepositRate = lost / (lost + back) end
  if R.Enough(units, t.closed) then
    local profit = (t.gross or 0) - (t.cut or 0) - (t.cost and t.cost * sold or 0)
    if lost > 0 and lost > profit then
      out.stop, out.stopEn = L["deposits lost exceed profit"], "deposits lost exceed profit"
    elseif out.sellThrough < R.STOP_SELL_THROUGH then
      local p = U.Round(out.sellThrough * 100)
      out.stop = L["sale rate %d%% over %d units"]:format(p, units)
      out.stopEn = string.format("sale rate %d%% over %d units", p, units)
    end
  end
  return out
end

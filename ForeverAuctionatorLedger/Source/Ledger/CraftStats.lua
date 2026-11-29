-- Numbers for the Ledger section in the profession window: what the recipe's output item has done
-- for you (sold in 7 days, sale rate, last sold), the real profit per craft and a one-word tag.
-- Only what Auctionator and Mastercraft do not show. Pure Lua (offline tests).
--
-- Real profit per craft = units per craft x your realised net per unit - materials.
--   net per unit = (gross - AH cut - deposits lost on expired/cancelled auctions) / units sold,
--   from the last 30 days of your sales, else all time.
--   materials = reagents priced by Crafting.PriceChain (Mastercraft > Auctionator > your cost basis).
-- Tag rules (first match wins), sold7 = units sold in 7 days, rate = sold / (sold + expired + cancelled):
--   "No sales yet"   no sale of the item in your records
--   "Slow seller"    sold7 < 3, or rate < 50%
--   "Losing money"   sells well but profit per craft <= 0
--   "Worth crafting" sells well and profit per craft > 0
--   "Sells well"     sells well but the materials have no price, so profit is unknown
local A = AHLedger
local CS = {}
A.CraftStats = CS

CS.DAYS = 7
CS.MIN_SOLD = 3      -- units in 7 days for "sells well"
CS.MIN_RATE = 0.5    -- sold / posted for "sells well"
CS.TAGS = { none = "No sales yet", slow = "Slow seller", loss = "Losing money", good = "Worth crafting", unknown = "Sells well" }

local function num(v) return type(v) == "number" and v == v and v or nil end

-- st: { everSold, sold7, rate, profit }. Returns tag key.
function CS.TagKey(st)
  if type(st) ~= "table" or not st.everSold then return "none" end
  local sold7, rate = num(st.sold7) or 0, num(st.rate)
  if sold7 < CS.MIN_SOLD or (rate and rate < CS.MIN_RATE) then return "slow" end
  local profit = num(st.profit)
  if profit == nil then return "unknown" end
  return profit > 0 and "good" or "loss"
end

function CS.Tag(st) return CS.TAGS[CS.TagKey(st)] end

-- db: ledger DB. itemID: output item. recipe: { q, r = { {itemID, count}, ... } } or nil.
-- opts: priceOf(itemID) -> copper|nil (reagents), market (copper|nil), listed (units|nil).
-- Returns nil for a bad item id, else:
-- { itemID, everSold, sold7, perDay, rate, lastSoldT, lastSoldUnit, netUnit, matCost, unpriced,
--   units, profit, market, listed, tagKey, tag }
function CS.Compute(db, itemID, recipe, now, opts)
  if type(db) ~= "table" or type(itemID) ~= "number" then return nil end
  opts = type(opts) == "table" and opts or {}
  now = num(now) or time()
  local IS = A.ItemStats
  local item = { itemID = itemID }
  local ok7, s7 = pcall(IS.Compute, db, item, now - CS.DAYS * 86400)
  local ok30, s30 = pcall(IS.Compute, db, item, now - 30 * 86400)
  local okAll, sAll = pcall(IS.Compute, db, item, nil)
  s7, s30, sAll = ok7 and s7 or {}, ok30 and s30 or {}, okAll and sAll or {}
  local R = { itemID = itemID, sold7 = s7.soldQty or 0, perDay = s7.perDay, rate = s7.rate,
    everSold = (sAll.soldQty or 0) > 0, lastSoldT = sAll.lastSoldT, lastSoldUnit = sAll.lastSoldUnit }
  if R.rate == nil then R.rate = sAll.rate end
  -- Realised net per unit: 30 days when it sold in that window, else all time.
  local base = (s30.soldQty or 0) > 0 and s30 or sAll
  if (base.soldQty or 0) > 0 then
    R.netUnit = (base.gross - base.cut - (base.depositLost or 0)) / base.soldQty
  end
  -- Materials per craft.
  if type(recipe) == "table" and type(recipe.r) == "table" and type(opts.priceOf) == "function" then
    local cost, unpriced = 0, 0
    for _, e in ipairs(recipe.r) do
      local ok, p = pcall(opts.priceOf, e[1])
      if ok and num(p) and p > 0 then cost = cost + p * (num(e[2]) or 0) else unpriced = unpriced + 1 end
    end
    R.unpriced = unpriced
    if unpriced == 0 and #recipe.r > 0 then R.matCost = cost end
    R.units = num(recipe.q) and recipe.q > 0 and recipe.q or 1
  end
  if R.netUnit and R.matCost then R.profit = math.floor(R.netUnit * R.units - R.matCost) end
  R.market = num(opts.market) and opts.market > 0 and opts.market or nil
  R.listed = num(opts.listed)
  R.tagKey = CS.TagKey(R)
  R.tag = CS.TAGS[R.tagKey]
  return R
end

-- Lines to show, in order: array of keys.
function CS.Rows(st)
  if type(st) ~= "table" then return {} end
  local rows = {}
  if st.everSold then
    rows[#rows + 1] = "sold"
    if st.lastSoldT then rows[#rows + 1] = "last" end
    if st.profit ~= nil then rows[#rows + 1] = "profit" end
  end
  if st.market then rows[#rows + 1] = "market" end
  if st.listed and st.listed > 0 then rows[#rows + 1] = "listed" end
  return rows
end

-- Whether the profit line spells out the materials (Mastercraft already shows them).
function CS.ShowMats(st, hasMastercraft)
  return not hasMastercraft and type(st) == "table" and st.matCost ~= nil
end

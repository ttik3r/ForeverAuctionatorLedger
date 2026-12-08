-- Numbers for the Ledger section in the profession window: what the recipe's output item has done
-- for you (sold in 7 days, sale rate, last sold), the real profit per craft and a one-word tag.
-- Only what Auctionator and Mastercraft do not show. Also the profit per recipe for the profit tags on the game's
-- recipe list and the side panel (CS.Profits, below). Pure Lua (offline tests).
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

-- ## Profit per recipe (the game's recipe list, the profession window's side panel) ----------------------------
-- The same numbers as the Crafts tab: Crafting.Breakdown with the Crafts chains (Crafting.Chains) and the faction
-- AH cut, for every recipe in Crafting.AllRecipes. Built once per CS.ProfitKey, so the list's row callbacks only read
-- a table.

CS.TOP = 5 -- recipes in the side panel's best list

-- "+12g" / "-3s" / "+40c" for a profit in copper (one unit: gold from 1g, silver from 1s), with its colour name;
-- "0" muted for no profit either way, "-" muted when the profit is unknown (nil: a price is missing).
function CS.ProfitTag(profit)
  profit = num(profit)
  if not profit then return "-", "muted" end
  local a = math.floor(math.abs(profit) + 0.5)
  if a == 0 then return "0", "muted" end
  local text
  if a >= 10000 then text = math.floor(a / 10000) .. "g"
  elseif a >= 100 then text = math.floor(a / 100) .. "s"
  else text = a .. "c" end
  if profit > 0 then return "+" .. text, "green" end
  return "-" .. text, "red"
end

-- What moves a recipe's profit: the records (A.Data.version: costs, crafts, the Mastercraft switch), Auctionator's
-- prices (History.Stamp; also by the minute while the stamp does not follow Auctionator's updates), how many
-- recipes we cache and whether Mastercraft's are read. Cheap: the list asks for it while it scrolls, so it never
-- walks Mastercraft's recipes (Crafting.AllRecipes does).
function CS.ProfitKey(db, now)
  local stamp, follows = A.History.Stamp()
  local minute = follows and "" or tostring(math.floor((num(now) or time()) / 60))
  local n = 0
  for _ in pairs(type(db) == "table" and type(db.recipes) == "table" and db.recipes or {}) do n = n + 1 end
  local MC = A.Mastercraft
  local mc = MC and MC.Loaded and MC.Loaded() and "mc" or ""
  return table.concat({ tostring(A.Data.version), tostring(stamp), minute, tostring(n), mc }, "|")
end

local memo = {}

-- { byID = { [recipeID] = profit per craft, or false when a price is missing }, byName = { [recipe name] = recipeID },
--   recs = { [recipeID] = recipe } (every cached recipe, Mastercraft's included: read it instead of walking
--   Crafting.AllRecipes again), ranked = { { id, profit, rec } } priced recipes best first, key }. Shared and read-only.
function CS.Profits(db, now)
  local key = CS.ProfitKey(db, now)
  if memo.key == key and memo.db == db then return memo.val end
  local C = A.Crafting
  local priceOf, sellOf = C.Chains(db)
  local cut = A.Util.Cut()
  local R = { byID = {}, byName = {}, recs = {}, ranked = {}, key = key }
  for id, rec in pairs(C.AllRecipes(db)) do
    if type(rec) == "table" then R.recs[id] = rec end
    if type(rec) == "table" and type(rec.r) == "table" and type(rec.o) == "number" then
      local ok, B = pcall(C.Breakdown, rec, priceOf, cut, sellOf)
      local p = ok and type(B) == "table" and num(B.profit) or nil
      R.byID[id] = p or false
      local name = rec.n
      if type(name) == "string" and (R.byName[name] == nil or tostring(id) < tostring(R.byName[name])) then R.byName[name] = id end
      if p then R.ranked[#R.ranked + 1] = { id = id, profit = p, rec = rec } end
    end
  end
  table.sort(R.ranked, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return tostring(a.id) < tostring(b.id)
  end)
  memo.key, memo.db, memo.val = key, db, R
  return R
end

-- A cached recipe (ours or Mastercraft's) from the Profits map, nil when unknown: no Mastercraft walk per lookup.
function CS.Recipe(db, id, now)
  if id == nil then return nil end
  local ok, R = pcall(CS.Profits, db, now)
  local rec = ok and type(R) == "table" and R.recs[id]
  return type(rec) == "table" and rec or nil
end

-- The n best priced recipes of a profession (every profession when prof is nil), from CS.Profits.
function CS.Top(R, n, prof)
  local out = {}
  for _, e in ipairs(R and R.ranked or {}) do
    if #out >= (n or CS.TOP) then break end
    if prof == nil or e.rec.p == nil or e.rec.p == prof then out[#out + 1] = e end
  end
  return out
end

-- Recipe key of a classic trade skill line: the spell id in its recipe link when that recipe is known to R, else the
-- cached recipe of that name. nil when neither is known.
function CS.ClassicRecipeID(R, link, name)
  if not R then return nil end
  if type(link) == "string" then
    local id = tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)"))
    if id and R.byID[id] ~= nil then return id end
  end
  if type(name) == "string" then return R.byName[name] end
end

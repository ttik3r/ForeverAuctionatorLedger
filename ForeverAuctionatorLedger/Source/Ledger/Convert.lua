-- Convert first (AHL-67), pure Lua: an item that is worth more as something else. For a raw item that is
-- the only reagent of a cached recipe (cloth to a bolt, ore to a bar, an essence combined: our recipes
-- and Mastercraft's, whoever knows them) it compares, per unit of the raw item:
--   selling it raw   the AH price after the cut
--   crafting it      the product's AH price after the cut (Crafting.Breakdown, the one craft computation)
--                    divided by the units of the raw item one craft takes
-- A verdict exists only when every price is known and the crafted way is ahead by at least 1 copper a
-- unit. Recipes with other reagents are skipped: their share of the product's value is a guess, and the
-- materials' own prices belong to the Crafts list.
local A = AHLedger
local C = A.Crafting
local CV = {}
A.Convert = CV

-- { [rawItemID] = { { recipeID, recipe, qty } } } for the recipes whose reagents are all one item
-- (qty = units of it one craft uses). recipes: Crafting.AllRecipes result.
function CV.Index(recipes)
  local index = {}
  for id, rec in pairs(recipes) do
    local raw, qty = nil, 0
    for _, e in ipairs(rec.r) do
      if raw and raw ~= e[1] then raw = nil; break end
      raw, qty = e[1], qty + e[2]
    end
    if raw and qty > 0 and rec.o ~= raw and rec.q > 0 then
      local list = index[raw]
      if not list then list = {}; index[raw] = list end
      list[#list + 1] = { recipeID = id, recipe = rec, qty = qty }
    end
  end
  return index
end

-- The best conversion of one raw item, or nil.
-- ctx = { index (CV.Index), sellOf (Crafting price chain), cutRatio, ignoredItems }.
-- Returns { itemID, recipeID, outputID, name (recipe's product name), profession, outQty, qty (raw units per
-- craft), rawNet (selling one raw unit), craftNet (the product units of one craft, after the cut),
-- gainCraft = craftNet - qty x rawNet, gain = floor(gainCraft / qty) per raw unit }.
function CV.Verdict(itemID, ctx)
  local list = ctx.index[itemID]
  if not list then return nil end
  local raw = ctx.sellOf(itemID)
  if not raw then return nil end
  local rawNet = math.floor(raw * (1 - ctx.cutRatio))
  local best, marks = nil, ctx.ignoredItems
  for _, e in ipairs(list) do
    local B = not (marks and marks[e.recipe.o] ~= nil) and C.Breakdown(e.recipe, ctx.sellOf, ctx.cutRatio, ctx.sellOf)
    if B and B.net then
      local gainCraft = B.net - e.qty * rawNet
      local gain = math.floor(gainCraft / e.qty)
      if gain >= 1 and (not best or gainCraft / e.qty > best.gainCraft / best.qty) then
        best = { itemID = itemID, recipeID = e.recipeID, outputID = e.recipe.o, name = e.recipe.n, profession = e.recipe.p,
          outQty = e.recipe.q, qty = e.qty, rawNet = rawNet, craftNet = B.net, gainCraft = gainCraft, gain = gain }
      end
    end
  end
  return best
end

-- The index of the recipes the tooltip converts, kept while its inputs stand: the Mastercraft recipe table it read
-- (Mastercraft.Recipes hands the same table back until a reload, an edit or its own expiry) and our cached recipes
-- (the table and every recipe in it, by identity: Crafting.Add stores a new one). It holds no prices, so a price
-- change leaves it alone.
local idx -- { mc, own, n, snap = { [recipeID] = rec }, index }

local function sameOwn(own, snap, n)
  local c = 0
  for id, rec in pairs(own) do
    if snap[id] ~= rec then return false end
    c = c + 1
  end
  return c == n
end

local function recipeIndex(db)
  local MC = A.Mastercraft
  local mc = MC and MC.Recipes and MC.Recipes() or nil
  local own = db.recipes
  local c = idx
  if c and c.mc == mc and c.own == own and (not own or sameOwn(own, c.snap, c.n)) then return c.index end
  local snap, n = {}, 0
  for id, rec in pairs(own or {}) do snap[id] = rec; n = n + 1 end
  idx = { mc = mc, own = own, n = n, snap = snap, index = CV.Index(C.AllRecipes(db)) }
  return idx.index
end

-- The tooltip's verdict for an item id, cached a few seconds (the prices with it): nil when it is not worth
-- converting or a price is missing.
function CV.ForItem(itemID, now)
  if not (itemID and A.Modules.On("crafts")) then return nil end
  local IS = A.ItemStats
  local db = A.DB.Get()
  local ah = A.Util.AH()
  local shared = IS.Cached("cv|ctx|" .. tostring(ah), now, function()
    local _, sell = C.Chains(db)
    return { index = recipeIndex(db), sellOf = sell, cutRatio = A.Util.Cut(ah), ignoredItems = db.ignoredItems }
  end)
  return IS.Cached("cv|" .. itemID .. "|" .. tostring(ah), now, function() return CV.Verdict(itemID, shared) or false end) or nil
end

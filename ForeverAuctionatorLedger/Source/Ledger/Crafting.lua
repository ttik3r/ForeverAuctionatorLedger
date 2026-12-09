-- Crafting profit from cached recipes: what the materials cost, what the product sells for after
-- the AH cut, how often it sells for you, and what to buy for a batch. Pure Lua (offline tests).
-- Prices come from a chain of sources, first hit wins: Mastercraft (when loaded), Auctionator's public
-- API, then our own numbers (cost basis, recorded candle). Auctionator already shows reagent cost in
-- the profession window; this table adds your own sale rate and history across professions and
-- builds the shopping list.
--   AHLEDGER_DB.recipes[recipeID] = { n = name, o = output itemID, q = units per craft,
--                                      r = { { itemID, count }, ... }, p = profession name,
--                                      kb = { [char] = true }: the characters seen knowing it,
--                                      d, th, su, cd = skill-up data, see Ledger/LevelUp.lua }
-- Filled by Recorder/Recipes.lua when a profession window opens. With Mastercraft loaded, its known
-- recipes (all characters) fill the gaps, so no profession window needs opening first.
local A = AHLedger
local L = A.L
local C = {}
A.Crafting = C

C.LIST_NAME = "Ledger Crafts"
C.BATCHES = { 1, 5, 10, 20 }
C.DEFAULT_BATCH = 5
C.MAX_LIST = 15            -- recipes that go into one shopping list
C.SOURCE_LABEL = { mastercraft = "Mastercraft", auctionator = "Auctionator", market = L["market value"], cost = L["your cost"],
  candle = L["your history"], vendor = L["vendor price"] }
-- Materials are priced at what you would pay now (current price first); the product at the lower of its
-- market value (a robust 14-day median, so one dear listing does not decide the profit) and Auctionator's
-- current price (what it sells for today when the market has dropped), see C.SellChain.
C.BUY_ORDER = { "mastercraft", "auctionator", "market", "cost", "candle", "vendor" }
C.SELL_ORDER = { "market", "mastercraft", "auctionator", "cost", "candle" }

function C.Batch(settings)
  local v = settings and settings.craftBatch
  for _, b in ipairs(C.BATCHES) do if b == v then return v end end
  return C.DEFAULT_BATCH
end

-- Minimum profit per craft (copper) a recipe needs for the Crafts list, its shopping list, the Plan page.
-- 0 keeps every priced recipe, losses included.
C.MIN_PROFITS = { 0, 100, 500, 1000, 5000, 10000 }

function C.MinProfit(settings)
  local v = settings and settings.craftMinProfit
  for _, m in ipairs(C.MIN_PROFITS) do if m == v then return v end end
  return 0
end

-- The profit per craft the lists use: the higher of C.MinProfit and the minimum deal profit (Market.MinDealProfit).
-- Second value: true when the minimum deal profit is the higher one.
function C.Floor(settings)
  local own, deal = C.MinProfit(settings), A.Market.MinDealProfit(settings)
  if deal > own then return deal, true end
  return own, false
end

-- Rows whose profit per craft is at least min (C.Rows rows); min 0 returns rows itself.
function C.AtLeast(rows, min)
  if not min or min <= 0 then return rows end
  local out = {}
  for _, r in ipairs(rows) do if r.profit and r.profit >= min then out[#out + 1] = r end end
  return out
end

-- How many recipes AllRecipes holds, without building its merged table (the memo checks ask often).
function C.Count(db)
  local own, n = db.recipes or {}, 0
  for _ in pairs(own) do n = n + 1 end
  local MC = A.Mastercraft
  if MC and MC.Recipes then
    for id in pairs(MC.Recipes()) do
      if own[id] == nil then n = n + 1 end
    end
  end
  return n
end

-- Store one recipe. rec needs an output item and at least one reagent. char (optional): the character that
-- knows it, added to rec.kb. Returns true when stored.
function C.Add(db, recipeID, rec, char)
  if type(recipeID) ~= "number" or type(rec) ~= "table" then return false end
  if type(rec.o) ~= "number" or type(rec.r) ~= "table" or #rec.r == 0 then return false end
  local clean = {}
  for _, e in ipairs(rec.r) do
    if type(e[1]) == "number" and type(e[2]) == "number" and e[2] > 0 then clean[#clean + 1] = { e[1], e[2] } end
  end
  if #clean == 0 then return false end
  db.recipes = db.recipes or {}
  local old = db.recipes[recipeID]
  local keep = type(old) == "table" and old or {} -- skill-up data (Ledger/LevelUp.lua) and knowers survive a rescan
  local kb = type(keep.kb) == "table" and keep.kb or nil
  if type(char) == "string" then kb = kb or {}; kb[char] = true end
  db.recipes[recipeID] = { n = rec.n, o = rec.o, q = (type(rec.q) == "number" and rec.q > 0) and rec.q or 1,
    r = clean, p = rec.p, kb = kb, d = keep.d, th = keep.th, su = keep.su, cd = keep.cd }
  return true
end

-- Skill of char in a profession: our last reading (LevelUp.Skill, from the profession window), else
-- Mastercraft's; nil when neither has one.
function C.Skill(db, char, prof)
  local _, e = A.LevelUp.Skill(db, char, prof)
  if e then return e.cur end
  local mc = A.Mastercraft and A.Mastercraft.CharData(char)
  return mc and mc.skills[prof] or nil
end

-- Which recipes char can craft: fn(recipeID, rec) -> boolean. Known when rec.kb names char, or Mastercraft's
-- list of char's recipes in that profession has it. Without such a list, a profession whose window char had
-- scanned whole (db.profSkill[char][prof].kb, LevelUp.MarkScanned) trusts rec.kb: not named, not known. Else
-- the profession decides: char's professions from Mastercraft and our skill readings (db.profSkill); a recipe
-- of a profession char does not have is out. A recipe with no profession, or a char whose professions are
-- unknown, stays in.
function C.Knower(db, char)
  local mc = A.Mastercraft and A.Mastercraft.CharData(char)
  local profs, anyProf = {}, false
  for p in pairs(mc and mc.skills or {}) do profs[p], anyProf = true, true end
  local own = type(db.profSkill) == "table" and db.profSkill[char]
  own = type(own) == "table" and own or {}
  for p in pairs(own) do profs[p], anyProf = true, true end
  return function(id, rec)
    if type(rec.kb) == "table" and rec.kb[char] then return true end
    local list = mc and rec.p and mc.known[rec.p]
    if list then return list[id] == true end
    local scanned = rec.p and own[rec.p]
    if type(scanned) == "table" and scanned.kb then return false end
    if anyProf and rec.p then return profs[rec.p] == true end
    return true
  end
end

-- Reads one recipe from a schematic table in the shape of C_TradeSkillUI.GetRecipeSchematic:
-- { outputItemID, quantityMin, quantityMax, reagentSlotSchematics = { { reagents = { { itemID } },
-- quantityRequired, reagentType } } }. basicType = the value of Enum.CraftingReagentType.Basic.
-- Returns rec for C.Add or nil.
function C.FromSchematic(schematic, name, profession, basicType)
  if type(schematic) ~= "table" or type(schematic.outputItemID) ~= "number" then return nil end
  local reagents = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local first = type(slot.reagents) == "table" and slot.reagents[1]
    local need = slot.quantityRequired
    local basic = slot.reagentType == nil or slot.reagentType == basicType
    if basic and type(first) == "table" and type(first.itemID) == "number" and type(need) == "number" and need > 0 then
      reagents[#reagents + 1] = { first.itemID, need }
    end
  end
  if #reagents == 0 then return nil end
  local lo, hi = tonumber(schematic.quantityMin), tonumber(schematic.quantityMax)
  local q = (lo and hi) and (lo + hi) / 2 or lo or hi or 1
  return { o = schematic.outputItemID, q = q, r = reagents, n = name, p = profession }
end

-- ## Prices ---------------------------------------------------------------------

-- Price lookup following the source order. sources = { mastercraft = fn(id), auctionator = fn(id),
-- market = fn(id), cost = fn(id), candle = fn(id), vendor = fn(id) } (any may be missing; vendor is the last
-- resort for materials a vendor sells, not part of C.DefaultSources). order: C.BUY_ORDER (default)
-- or C.SELL_ORDER. Returns function(itemID) -> copper, source.
function C.PriceChain(sources, order)
  order = order or C.BUY_ORDER
  return function(itemID)
    for _, key in ipairs(order) do
      local fn = sources[key]
      if fn then
        local ok, p = pcall(fn, itemID)
        if ok and type(p) == "number" and p > 0 then return p, key end
      end
    end
  end
end

-- The real sources (game side): adapters and our own data.
function C.DefaultSources(db)
  local H = A.History
  return {
    mastercraft = A.Mastercraft and A.Mastercraft.Price,
    auctionator = H and function(id) return H.HomePrice(id) end,
    market = function(id) return A.Market.FairPrice(id) end,
    cost = function(id) return (A.Cost.Basis(db, { itemID = id })) end,
    candle = function(id)
      local byDay = db.candles and db.candles[tostring(id)]
      local bestDay, price
      for day, c in pairs(byDay or {}) do
        if c.c and (not bestDay or day > bestDay) then bestDay, price = day, c.c end
      end
      return price
    end,
  }
end

-- The product chain: SELL_ORDER over sources, but when it lands on the market value and the current price
-- (sources.auctionator) is lower, the current price ("auctionator"). Returns function(itemID) -> copper, source.
function C.SellChain(sources)
  local chain, current = C.PriceChain(sources, C.SELL_ORDER), sources.auctionator
  return function(itemID)
    local p, src = chain(itemID)
    if src == "market" and current then
      local ok, c = pcall(current, itemID)
      if ok and type(c) == "number" and c > 0 and c < p then return c, "auctionator" end
    end
    return p, src
  end
end

-- The materials chain (BUY_ORDER) and the product chain (C.SellChain) over the real sources: priceOf, sellOf.
function C.Chains(db)
  local src = C.DefaultSources(db)
  return C.PriceChain(src), C.SellChain(src)
end

-- ## Profit ---------------------------------------------------------------------

-- The one cost/profit computation of a craft; the Crafts list (C.Profit, C.Rows) and the detail panel read it.
-- recipe: stored recipe. priceOf: C.PriceChain result for the materials; sellOf (default priceOf) prices the
-- product. cutRatio: AH cut as a fraction (default Util.Cut(): the faction AH). opts (all optional):
-- heldOf(itemID) -> units on hand (shown, never changes the cost: materials you own are costed at what they
-- are worth now); depositOf(itemID) -> deposit per unit when known (shown, not deducted: it comes back when
-- the product sells).
-- Returns {
--   reagents = { { itemID, qty, unit, source, cost, held } },  unit, source and cost are nil without a price
--   missing  = { itemID, ... }                                 reagents with no price
--   cost     = total material cost of one craft, nil when any reagent has no price
--   outQty, unitSell, sellSource                               product units per craft, price per unit (nil = none)
--   gross = unitSell x outQty, cutRatio, cutAmt = gross - net, net = gross - floor(gross x cutRatio) (Market.AfterCut)
--   deposit = deposit per unit x outQty (nil when unknown)
--   profit = net - cost, margin = profit / cost            nil with the reason in `reason` ("no price for 2
--                                                          materials", "no sale price") when a price is missing
--   craftsPerHour, perHour = profit x craftsPerHour        only with opts.unitsPerHour (CraftLoop.UnitsPerHour: your own
--                                                          craft sessions) and a profit; nil otherwise, never estimated
--   sources = { [sourceKey] = true } }
function C.Breakdown(recipe, priceOf, cutRatio, sellOf, opts)
  cutRatio = cutRatio or A.Util.Cut()
  opts = opts or {}
  local R = { reagents = {}, missing = {}, sources = {}, outQty = recipe.q, cutRatio = cutRatio }
  local cost = 0
  for _, e in ipairs(recipe.r) do
    local p, src = priceOf(e[1])
    local line = { itemID = e[1], qty = e[2], held = opts.heldOf and (opts.heldOf(e[1]) or 0) or nil }
    if p then
      line.unit, line.source, line.cost = p, src, p * e[2]
      cost = cost + line.cost
      R.sources[src] = true
    else
      R.missing[#R.missing + 1] = e[1]
    end
    R.reagents[#R.reagents + 1] = line
  end
  if #R.missing == 0 then R.cost = cost end
  local out, src = (sellOf or priceOf)(recipe.o)
  if out then
    R.unitSell, R.sellSource = out, src
    R.gross = out * recipe.q
    R.net = A.Market.AfterCut(R.gross, nil, cutRatio)
    R.cutAmt = R.gross - R.net
    R.sources[src] = true
    local dep = opts.depositOf and opts.depositOf(recipe.o)
    if dep then R.deposit = dep * recipe.q end
  end
  if R.cost and R.net then
    R.profit = R.net - R.cost
    R.margin = R.cost > 0 and R.profit / R.cost or nil
    -- per hour: the profit of a craft x how many crafts an hour you actually make (opts.unitsPerHour, from CraftLoop)
    if opts.unitsPerHour and recipe.q > 0 then
      R.craftsPerHour = opts.unitsPerHour / recipe.q
      R.perHour = math.floor(R.profit * R.craftsPerHour + 0.5)
    end
  elseif #R.missing > 0 then
    R.reason = (#R.missing == 1 and L["no price for %s material"] or L["no price for %s materials"]):format(#R.missing)
  else
    R.reason = L["no sale price"]
  end
  return R
end

-- Cost and profit of a craft as the list shows them: { cost, unpriced, sell (after the cut), sellSource,
-- profit, margin, sources }. A view of C.Breakdown.
function C.Profit(recipe, priceOf, cutRatio, sellOf)
  local B = C.Breakdown(recipe, priceOf, cutRatio, sellOf)
  return { cost = B.cost, unpriced = #B.missing, sell = B.net, sellSource = B.sellSource, profit = B.profit,
    margin = B.margin, sources = B.sources }
end

-- Rows for the Sniper page's Crafts mode, most profitable first. items: Query.Items rows (own sale rate and
-- per-day by item id or name); heldOf(itemID) -> units on hand; nameOf(itemID) -> name or nil.
-- Our cached recipes, plus Mastercraft's for any recipe we have not cached ourselves.
function C.AllRecipes(db)
  local all = {}
  local MC = A.Mastercraft
  if MC and MC.Recipes then
    for id, rec in pairs(MC.Recipes()) do all[id] = rec end
  end
  for id, rec in pairs(db.recipes or {}) do all[id] = rec end
  return all
end

-- Row: { recipeID, itemName, itemID, recipe, cost, sell, profit, margin, cutRatio, saleRate, perDay, soldQty,
-- canCraft (crafts the materials on hand allow), sources }. cutRatio is what the profit used: pass it to
-- C.Breakdown for the detail of the same craft.
function C.Rows(db, priceOf, items, heldOf, nameOf, sellOf)
  local byID, byName = {}, {}
  for _, it in ipairs(items or {}) do
    if it.itemID then byID[it.itemID] = it end
    byName[it.itemName] = byName[it.itemName] or it
  end
  local rows = {}
  local marks = db.ignoredItems
  for id, rec in pairs(C.AllRecipes(db)) do
    if not (marks and marks[rec.o] ~= nil) then
      local name = (nameOf and nameOf(rec.o)) or rec.n
      local own = byID[rec.o] or (name and byName[name]) or nil
      local cutRatio = A.Util.Cut(own and own.ah)
      local R = C.Profit(rec, priceOf, cutRatio, sellOf)
      if R.cost and R.sell then
        local can
        for _, e in ipairs(rec.r) do
          local n = math.floor((heldOf(e[1]) or 0) / e[2])
          can = can and math.min(can, n) or n
        end
        local sources = {}
        for s in pairs(R.sources) do sources[#sources + 1] = s end
        table.sort(sources)
        rows[#rows + 1] = { recipeID = id, recipe = rec, itemName = name or L["Item %s"]:format(rec.o), itemID = rec.o,
          cost = R.cost, sell = R.sell, profit = R.profit, margin = R.margin, cutRatio = cutRatio,
          saleRate = own and own.saleRate or nil, perDay = own and own.perDay or nil, soldQty = own and own.soldQty or 0,
          canCraft = can or 0, sources = sources, id = id }
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return a.itemName < b.itemName
  end)
  return rows
end

-- Materials to buy for `batch` crafts of each recipe in rows (profitable ones, best first, at most
-- MAX_LIST), minus what is on hand, merged across recipes: array of { itemID, need } by id.
function C.Missing(rows, batch, heldOf)
  local want, order = {}, {}
  local used = 0
  for _, row in ipairs(rows) do
    if row.profit and row.profit > 0 and used < C.MAX_LIST then
      used = used + 1
      for _, e in ipairs(row.recipe.r) do
        if not want[e[1]] then want[e[1]] = 0; order[#order + 1] = e[1] end
        want[e[1]] = want[e[1]] + e[2] * batch
      end
    end
  end
  local out = {}
  for _, id in ipairs(order) do
    local need = want[id] - (heldOf(id) or 0)
    if need > 0 then out[#out + 1] = { itemID = id, need = need } end
  end
  table.sort(out, function(a, b) return a.itemID < b.itemID end)
  return out, used
end

-- Shopping list specs for the adapter (exact name, quantity). Items whose name is unknown are
-- skipped; returns specs and how many were skipped.
function C.ShoppingSpecs(missing, nameOf)
  local specs, skipped = {}, 0
  for _, m in ipairs(missing) do
    local name = nameOf(m.itemID)
    if name then specs[#specs + 1] = { searchString = name, isExact = true, quantity = m.need }
    else skipped = skipped + 1 end
  end
  return specs, skipped
end

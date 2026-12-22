-- Crafting profit from cached recipes: what the materials cost, what the product sells for after
-- the AH cut, how often it sells for you, and what to buy for a batch. Pure Lua (offline tests).
-- Prices come from a chain of sources, first hit wins: Auctionator's public
-- API, then our own numbers (cost basis, recorded candle). Auctionator already shows reagent cost in
-- the profession window; this table adds your own sale rate and history across professions and
-- builds the shopping list.
--   AHLEDGER_DB.recipes[recipeID] = { n = name, o = output itemID, q = units per craft,
--                                      r = { { itemID, count }, ... }, p = profession name,
--                                      kb = { [char] = true }: the characters seen knowing it,
--                                      d, th, su, cd = skill-up data, see Ledger/LevelUp.lua }
-- Filled by Recorder/Recipes.lua when a profession window opens.
local A = FAL
local L = A.L
local C = {}
A.Crafting = C

C.LIST_NAME = A.ListNames.CRAFTS
C.BATCHES = { 1, 5, 10, 20 }
C.DEFAULT_BATCH = 5
C.MAX_LIST = 15            -- recipes that go into one Auctionator list
C.SOURCE_LABEL = { auctionator = "Auctionator", market = L["market value"], cost = L["your cost"],
  candle = L["your history"], vendor = L["vendor price"] }
-- Prices read from Auctionator's data (its current price, the market value, DealMath's realistic price) are the
-- default: the UI names only the other sources a price came from (C.NamedSources).
C.ASSUMED_SOURCES = { auctionator = true, market = true, realistic = true }
-- Labels of the source keys in `list` that are not assumed, in list order: { "your cost", ... }.
function C.NamedSources(list)
  local names = {}
  for _, src in ipairs(list or {}) do
    if not C.ASSUMED_SOURCES[src] then names[#names + 1] = C.SOURCE_LABEL[src] or src end
  end
  return names
end
-- Materials are priced at what you would pay now (current price first); the product at the lower of its
-- market value (a robust median of recent days, so one dear listing does not decide the profit) and Auctionator's
-- current price (what it sells for today when the market has dropped), see C.SellChain. The Crafts list prices
-- the product with DealMath instead (C.Breakdown's opts.market).
C.BUY_ORDER = { "auctionator", "market", "cost", "candle", "vendor" }
C.SELL_ORDER = { "market", "auctionator", "cost", "candle" }
C.AH_SOURCES = { auctionator = true, market = true, candle = true } -- prices read from the AH's data
C.SELL_DAYS = 1 -- a product is posted once for 24 h (SellChance's horizon): it sells by then or loses its deposit

function C.Batch(settings)
  local v = settings and settings.craftBatch
  for _, b in ipairs(C.BATCHES) do if b == v then return v end end
  return C.DEFAULT_BATCH
end

-- Minimum profit per craft (copper) a recipe needs for the Crafts list, its shopping list, the Plan page.
-- 0: any recipe that makes money (the list never shows a loss since FAL-344).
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

-- How many recipes AllRecipes holds, without building a table (the memo checks ask often).
function C.Count(db)
  local own, n = db.recipes or {}, 0
  for _ in pairs(own) do n = n + 1 end
  return n
end

-- Product item -> recipe id (the lowest id when several make it), built on first use for the recipe table it
-- was built from and dropped when C.Add changes the cache.
local prodIdx, prodFor = {}, nil
function C.ByProduct(db, itemID)
  local all = db.recipes
  if type(all) ~= "table" or type(itemID) ~= "number" then return nil end
  if prodFor ~= all then
    prodIdx, prodFor = {}, all
    for id, rec in pairs(all) do
      local o = type(rec) == "table" and rec.o
      if type(o) == "number" and (not prodIdx[o] or id < prodIdx[o]) then prodIdx[o] = id end
    end
  end
  local id = prodIdx[itemID]
  local rec = id and all[id]
  if type(rec) == "table" and rec.o == itemID and type(rec.r) == "table" and #rec.r > 0 then return id, rec end
  return nil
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
  prodFor = nil -- the product index is stale
  local old = db.recipes[recipeID]
  local keep = type(old) == "table" and old or {} -- skill-up data (Ledger/LevelUp.lua) and knowers survive a rescan
  local kb = type(keep.kb) == "table" and keep.kb or nil
  if type(char) == "string" then kb = kb or {}; kb[char] = true end
  db.recipes[recipeID] = { n = rec.n, o = rec.o, q = (type(rec.q) == "number" and rec.q > 0) and rec.q or 1,
    r = clean, p = rec.p, kb = kb, d = keep.d, th = keep.th, su = keep.su, cd = keep.cd }
  return true
end

-- Skill of char in a profession: our last reading (LevelUp.Skill, from the profession window); nil without one.
function C.Skill(db, char, prof)
  local _, e = A.LevelUp.Skill(db, char, prof)
  return e and e.cur or nil
end

-- Which recipes char can craft: fn(recipeID, rec) -> boolean. Known when rec.kb names char. A profession whose window char had
-- scanned whole (db.profSkill[char][prof].kb, LevelUp.MarkScanned) trusts rec.kb: not named, not known. Else
-- the profession decides: char's professions from our skill readings (db.profSkill); a recipe
-- of a profession char does not have is out. A recipe with no profession, or a char whose professions are
-- unknown, stays in. A reading from the profession list alone (t = 0, DEDeals.RecordSkill: Enchanting at login) does
-- not make the professions known, as the list gives no other profession's reading.
function C.Knower(db, char)
  local profs, anyProf = {}, false
  local own = type(db.profSkill) == "table" and db.profSkill[char]
  own = type(own) == "table" and own or {}
  for p, e in pairs(own) do profs[p] = true; anyProf = anyProf or not (type(e) == "table" and e.t == 0) end
  return function(id, rec)
    if type(rec.kb) == "table" and rec.kb[char] then return true end
    local scanned = rec.p and own[rec.p]
    if type(scanned) == "table" and scanned.kb then return false end
    if anyProf and rec.p then return profs[rec.p] == true end
    return true
  end
end

-- Who knows a cached recipe, sorted: the characters rec.kb names and those db.knownRecipes lists it for. A recipe
-- cached before knowers were kept names nobody: then the characters C.Knower lets in (chars: RecipeSources.Chars;
-- knowers: optional { [char] = C.Knower fn }, reused across recipes). Also the characters SkillUp Forever says learned it
-- (FAL-503; read at the time, never saved). Never a character this one can share nothing with (Util.Unreachable).
function C.KnownBy(db, id, rec, chars, knowers)
  local set, list = {}, {}
  local function add(c) if not set[c] and not A.Util.Unreachable(c) then set[c] = true; list[#list + 1] = c end end
  if type(rec.kb) == "table" then for c in pairs(rec.kb) do if type(c) == "string" then add(c) end end end
  if type(db.knownRecipes) == "table" then
    for c, k in pairs(db.knownRecipes) do if type(c) == "string" and type(k) == "table" and k[id] then add(c) end end
  end
  local RS = A.RecipeSources
  if RS then
    for _, c in ipairs(chars or {}) do if RS.SkillUpKnows(db, c, id) then add(c) end end
  end
  if #list == 0 then
    for _, c in ipairs(chars or {}) do
      local fn = knowers and knowers[c]
      if not fn then fn = C.Knower(db, c); if knowers then knowers[c] = fn end end
      if fn(id, rec) then add(c) end
    end
  end
  table.sort(list)
  return list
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

-- Price lookup following the source order. sources = { auctionator = fn(id),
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

-- The one cost/profit computation of a craft; the Crafts list (C.Rows) and the detail panel read it.
-- recipe: stored recipe. priceOf: C.PriceChain result for the materials; sellOf (default priceOf) prices the
-- product. cutRatio: AH cut as a fraction (default Util.Cut(): the faction AH). opts (all optional):
-- heldOf(itemID) -> units on hand (shown, never changes the cost: materials you own are costed at what they
-- are worth now); depositOf(itemID) -> deposit per unit when known (shown, not deducted: it comes back when
-- the product sells); market(itemID) -> m (DEDeals.ItemMarket: DealMath.Market plus a 24 h deposit per unit), the
-- Crafts list's deal math (docs/deal-math.md): a material priced from the AH (C.AH_SOURCES) needs price data
-- DealMath trusts (m.q.ok, else line.noData = its reason); the product sells at m.sell ("realistic", sellOf unused)
-- with chance = the share of its units sold within C.SELL_DAYS (DealMath.Sold of m's demand and listed units, your
-- own sell chance blended in by DealMath.OwnScale), deposit = m.deposit x outQty (lost when it does not sell), and
-- profit = expected - cost.
-- Returns {
--   reagents = { { itemID, qty, unit, source, cost, held, noData } },  unit, source and cost are nil without a price
--   missing  = { itemID, ... }                                 reagents with no price
--   cost     = total material cost of one craft, nil when any reagent has no price
--   outQty, unitSell, sellSource                               product units per craft, price per unit (nil = none)
--   gross = unitSell x outQty, cutRatio, cutAmt = gross - net, net = gross - floor(gross x cutRatio) (Market.AfterCut)
--   deposit = deposit per unit x outQty (nil when unknown)
--   chance, expected = floor(chance x net - (1 - chance) x deposit)   with opts.market only
--   noData = true                                              opts.market: a material or the product on data
--                                                              DealMath does not trust
--   profit = (expected or net) - cost, margin = profit / cost  nil with the reason in `reason` ("no price for 2
--                                                          materials", "no sale price", "not enough data")
--   craftsPerHour, perHour = profit x craftsPerHour        only with opts.unitsPerHour (CraftLoop.UnitsPerHour: your own
--                                                          craft sessions) and a profit; nil otherwise, never estimated
--   sub = { cost, saves, parts, materials }                 only with opts.parts (a function returning C.Parts of the recipe:
--                                                          SkillUp Forever's sub-craft expansion, FAL-505; called once the
--                                                          reagents are all priced) when crafting the parts is cheaper than
--                                                          buying them and every raw material is priced (and trusted, with
--                                                          opts.market): cost and the profit use it; `direct` is the cost
--                                                          of buying the parts, `saves` = direct - cost, `parts` the
--                                                          sub-crafts { recipeID, itemID, crafts, made }, `materials` the
--                                                          priced raw lines { itemID, qty, unit, source, cost, held }
--   sources = { [sourceKey] = true } }
function C.Breakdown(recipe, priceOf, cutRatio, sellOf, opts)
  cutRatio = cutRatio or A.Util.Cut()
  opts = opts or {}
  local market = opts.market
  local R = { reagents = {}, missing = {}, sources = {}, outQty = recipe.q, cutRatio = cutRatio }
  local cost = 0
  for _, e in ipairs(recipe.r) do
    local p, src = priceOf(e[1])
    local line = { itemID = e[1], qty = e[2], held = opts.heldOf and (opts.heldOf(e[1]) or 0) or nil }
    if p then
      line.unit, line.source, line.cost = p, src, p * e[2]
      cost = cost + line.cost
      R.sources[src] = true
      if market and C.AH_SOURCES[src] then
        local q = market(e[1]).q
        if not q.ok then line.noData, R.noData = q.reason, true end
      end
    else
      R.missing[#R.missing + 1] = e[1]
    end
    R.reagents[#R.reagents + 1] = line
  end
  if #R.missing == 0 then R.cost = cost end
  local parts = R.cost and opts.parts and opts.parts()
  if parts then
    local sub, lines, srcs, ok = 0, {}, {}, true
    for _, m in ipairs(parts.materials) do
      local p, src = priceOf(m.itemID)
      if not p then ok = false; break end
      if market and C.AH_SOURCES[src] and not market(m.itemID).q.ok then ok = false; break end
      lines[#lines + 1] = { itemID = m.itemID, qty = m.count, unit = p, source = src, cost = p * m.count,
        held = opts.heldOf and (opts.heldOf(m.itemID) or 0) or nil }
      sub, srcs[src] = sub + p * m.count, true
    end
    if ok and sub < R.cost then
      R.direct = R.cost
      R.cost = sub
      R.sub = { cost = sub, saves = R.direct - sub, parts = parts.subs, materials = lines }
      for src in pairs(srcs) do R.sources[src] = true end
    end
  end
  local out, src, dep
  if market then
    local m = market(recipe.o)
    if m.ok and m.sell then
      out, src, dep = m.sell, "realistic", m.deposit
      local chance = A.DealMath.OwnScale(A.DealMath.Sold(m.demand, C.SELL_DAYS, recipe.q, m.listed) / recipe.q, m, C.SELL_DAYS)
      R.chance = chance
    else
      R.noData = true
    end
  else
    out, src = (sellOf or priceOf)(recipe.o)
    dep = out and opts.depositOf and opts.depositOf(recipe.o)
  end
  if out then
    R.unitSell, R.sellSource = out, src
    R.gross = out * recipe.q
    R.net = A.Market.AfterCut(R.gross, nil, cutRatio)
    R.cutAmt = R.gross - R.net
    R.sources[src] = true
    if dep then R.deposit = dep * recipe.q end
    if R.chance then R.expected = math.floor(R.chance * R.net - (1 - R.chance) * (R.deposit or 0)) end
  end
  if R.cost and R.net and not R.noData then
    R.profit = (R.expected or R.net) - R.cost
    R.margin = R.cost > 0 and R.profit / R.cost or nil
    -- per hour: the profit of a craft x how many crafts an hour you actually make (opts.unitsPerHour, from CraftLoop)
    if opts.unitsPerHour and recipe.q > 0 then
      R.craftsPerHour = opts.unitsPerHour / recipe.q
      R.perHour = math.floor(R.profit * R.craftsPerHour + 0.5)
    end
  elseif #R.missing > 0 then
    R.reason = (#R.missing == 1 and L["no price for %s material"] or L["no price for %s materials"]):format(#R.missing)
  elseif R.noData then
    R.reason = L["not enough data"]
  else
    R.reason = L["no sale price"]
  end
  return R
end

-- SkillUp Forever's sub-craft expansion of a recipe (what opts.parts of C.Breakdown returns), or nil without it (FAL-505).
function C.Parts(recipeID)
  return A.SkillUp and A.SkillUp.Parts(recipeID) or nil
end

-- What one craft of a Crafts row has you buy: { { itemID, qty } }. The raw materials of its sub-crafts when the row's cost
-- goes through them (row.sub), else the recipe's own: the shopping list, the Plan and the row's cost then agree.
function C.Inputs(row)
  local out = {}
  if row.sub then
    for _, m in ipairs(row.sub.materials) do out[#out + 1] = { itemID = m.itemID, qty = m.qty } end
  else
    for _, e in ipairs(row.recipe.r) do out[#out + 1] = { itemID = e[1], qty = e[2] } end
  end
  return out
end

-- Our cached recipes.
function C.AllRecipes(db)
  local all = {}
  for id, rec in pairs(db.recipes or {}) do all[id] = rec end
  return all
end

-- Rows for the Sniper page's Crafts mode, most profitable first: the cached recipes that make money by the deal math
-- (C.Breakdown with opts.market), at least 1c per craft. Cooldown crafts (Cooldowns.IsCraft: transmutes, Mooncloth) are
-- never rows, priced or unlearned: the Cooldowns list weighs them per day and the Plan has its cooldown actions.
-- items: Query.Items rows (own sale rate and per-day by item id
-- or name; their AH prices the product); heldOf(itemID) -> units on hand; nameOf(itemID) -> name or nil;
-- marketOf(itemID, ah) -> m (DEDeals.ItemMarket); min: the minimum profit per craft (C.Floor; nil = 1c).
-- unlearned (optional, the list's "Known recipes only" off): { list = RecipeSources.Unlearned, offer = function(row) ->
-- { price, ah, favor, favorGold } (RecipeSources.Offer) }: the recipes no character knows, built the same way.
-- Returns rows,
-- { noData (recipes whose materials or product DealMath does not trust but that would make max(1c, min) at least at
-- today's prices, priceOf pricing the product too: not enough data to call them deals), priced (a row for every recipe
-- whose materials are all priced, the deals' own tables among them, best profit first, then those without one: Plan
-- weighs them at its own horizon), unlearned (the rows of unlearned recipes that make money, best first; never in
-- rows or priced: no character can craft them) }.
-- Row: { recipeID, itemName, itemID, recipe, ah, cost, sell (expected per craft), profit, margin, chance, cutRatio,
-- saleRate, perDay, soldQty, sub (C.Breakdown's: the cost is the one through SkillUp's sub-crafts; nil when buying the parts is cheaper
-- or without SkillUp), canCraft (crafts the materials on hand allow; 0 on an unlearned row), sources, knownBy (the characters that know
-- it) and who (their names, "A, B +1"), both on rows only }; sell, profit, margin and chance
-- are nil on a priced row that DealMath has not enough data for. ah and cutRatio are what the profit used:
-- C.Breakdown of the same craft takes them (opts.market at that ah). An unlearned row has unlearned = true, learn = { row
-- (the RecipeSources row), recipeItem (the recipe item's ID), can (characters that could learn it now), ah (the recipe item's AH price), favor, favorGold },
-- recipePrice (copper, nil when unknown), payback (crafts until recipePrice is earned back, nil without one) and named
-- (the product's name is known: the static data has none).
function C.Rows(db, priceOf, items, heldOf, nameOf, marketOf, min, unlearned)
  local byID, byName = {}, {}
  for _, it in ipairs(items or {}) do
    if it.itemID then byID[it.itemID] = it end
    byName[it.itemName] = byName[it.itemName] or it
  end
  local rows, priced, lost = {}, {}, {}
  local st = { noData = 0, priced = priced, unlearned = lost }
  local least = math.max(1, min or 0)
  local marks = db.ignoredItems
  local RS = A.RecipeSources
  local chars, knowers = RS.Chars(db), {}
  local curID -- the recipe being built: the one closure below reads its parts, so no row allocates its own
  local function partsOf() return C.Parts(curID) end
  -- one craft's row; x: an RS.Unlearned entry (nil for a cached recipe)
  local function build(id, rec, x)
    if marks and marks[rec.o] ~= nil then return end
    if A.Cooldowns.IsCraft(id) then return end -- one craft per cooldown: the Cooldowns list's, per day (FAL-614)
    local name = (nameOf and nameOf(rec.o)) or rec.n
    local own = byID[rec.o] or (name and byName[name]) or nil
    local ah = own and own.ah == "blackwater" and "blackwater" or "faction"
    local cutRatio = A.Util.Cut(ah)
    curID = id
    local B = C.Breakdown(rec, priceOf, cutRatio, nil, { parts = partsOf, market = function(itemID) return marketOf(itemID, ah) end })
    if not B.cost then return end
    if B.noData and not x then
      local today = C.Breakdown(rec, priceOf, cutRatio, nil, { parts = partsOf })
      if today.profit and today.profit >= least then st.noData = st.noData + 1 end
    end
    local good = B.profit and B.profit >= 1
    if x and not good then return end -- an unlearned recipe is a row only while it makes money
    local can = 0 -- no character can craft an unlearned recipe, whatever it holds
    if not x then
      can = nil
      for _, e in ipairs(rec.r) do
        local n = math.floor((heldOf(e[1]) or 0) / e[2])
        can = can and math.min(can, n) or n
      end
    end
    local sources = {}
    for s in pairs(B.sources) do sources[#sources + 1] = s end
    table.sort(sources)
    local r = { recipeID = id, recipe = rec, itemName = name or L["Item %s"]:format(rec.o), itemID = rec.o, ah = ah,
      cost = B.cost, sell = B.profit and B.expected, profit = B.profit, margin = B.margin, chance = B.profit and B.chance,
      cutRatio = cutRatio, saleRate = own and own.saleRate or nil, perDay = own and own.perDay or nil,
      soldQty = own and own.soldQty or 0, canCraft = can or 0, sources = sources, id = id, sub = B.sub }
    if x then
      local o = unlearned.offer(x.row)
      r.unlearned, r.named = true, name ~= nil
      r.learn = { row = x.row, recipeItem = x.itemID, can = x.can, ah = o.ah, favor = o.favor, favorGold = o.favorGold }
      r.recipePrice, r.payback = o.price, RS.Payback(o.price, B.profit)
      lost[#lost + 1] = r
      return
    end
    priced[#priced + 1] = r
    if good then
      r.knownBy = C.KnownBy(db, id, rec, chars, knowers)
      r.who = #r.knownBy > 0 and RS.FirstNames(r.knownBy, chars, 2) or nil
      rows[#rows + 1] = r
    end
  end
  for id, rec in pairs(C.AllRecipes(db)) do build(id, rec) end
  if unlearned then for _, x in ipairs(unlearned.list) do build(x.id, x.recipe, x) end end
  local function before(a, b)
    if a.profit ~= b.profit then
      if not (a.profit and b.profit) then return a.profit ~= nil end
      return a.profit > b.profit
    end
    if a.itemName ~= b.itemName then return a.itemName < b.itemName end
    return tostring(a.recipeID) < tostring(b.recipeID)
  end
  table.sort(rows, before)
  table.sort(priced, before)
  table.sort(lost, before)
  return rows, st
end

-- Trust of each row's product (r.trust = Trust.Assess result, r.trustLevel, r.trustScore): the Sniper's checks of the
-- price history, a pushed-up or falling price, supply, your sales and the age of the prices, without its margin check
-- (that one judges a price you would pay, and a craft's price is its materials). contextOf(itemID, ah) -> Trust.Context
-- (it reads candles, history, your sales and record: asked once per product and AH, into `cache` when the caller keeps
-- one while its data holds). A product whose context fails gets no trust.
function C.AssessRows(rows, contextOf, cache)
  local Tr = A.Trust
  if not Tr then return end
  local seen = cache or {}
  for _, r in ipairs(rows) do
    local key = r.itemID .. r.ah
    local t = seen[key]
    if t == nil then
      t = false
      local ok, ctx = pcall(contextOf, r.itemID, r.ah)
      if ok and type(ctx) == "table" then
        local ok2, v = pcall(Tr.Assess, ctx, math.floor(r.cost / (r.recipe.q or 1)), r.cutRatio, { noMargin = true })
        if ok2 then t = v end
      end
      seen[key] = t
    end
    if t then r.trust, r.trustLevel, r.trustScore = t, t.level, t.score end
  end
end

-- Materials to buy for `batch` crafts of each recipe in rows (profitable ones, best first, at most
-- MAX_LIST, none of an unlearned recipe: no character can craft it), minus what is on hand, merged across recipes (C.Inputs:
-- a row with a sub-craft buys its raw materials, the ones its cost assumed):
-- array of { itemID, need } by id.
function C.Missing(rows, batch, heldOf)
  local want, order = {}, {}
  local used = 0
  for _, row in ipairs(rows) do
    if row.profit and row.profit > 0 and not row.unlearned and used < C.MAX_LIST then
      used = used + 1
      for _, e in ipairs(C.Inputs(row)) do
        if not want[e.itemID] then want[e.itemID] = 0; order[#order + 1] = e.itemID end
        want[e.itemID] = want[e.itemID] + e.qty * batch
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

-- Item id from a link, an id or a name (a cached recipe's product first, then the client's item cache). Used by the
-- slash commands that name an item (/fal kept, /fal ignore).
function C.ResolveItem(db, text)
  text = (text or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil end
  local id = A.Util.ItemIDFromLink(text) or (text:match("^%d+$") and tonumber(text))
  if id then return id end
  local want = text:lower()
  local best
  for _, rec in pairs(C.AllRecipes(db)) do
    if type(rec) == "table" and type(rec.o) == "number" then
      local name = A.Market.NameOf(rec.o) or rec.n
      if type(name) == "string" and name:lower() == want and (not best or rec.o < best) then best = rec.o end
    end
  end
  if best then return best end
  return A.Purchase and A.Purchase.IDForName and A.Purchase.IDForName(text) or nil
end

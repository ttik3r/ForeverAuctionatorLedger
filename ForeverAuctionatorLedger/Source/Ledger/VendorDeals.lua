-- Vendor deals (AHL-74, FAL-344), pure Lua: items on the AH that are cheaper than an NPC vendor pays for them.
-- Two kinds of row:
--   "under"  the AH price is under the vendor sell price: profit = vendor price - AH price (no AH cut:
--            a vendor sale has no fee), at least 1c and the minimum deal profit.
--   "use"    armor and weapons priced up to a margin over the vendor price (settings.vendorMargin, default
--            20%; only with settings.vendorGear, off by default since FAL-344: these rows lose money): using the
--            item and then selling it to a vendor loses (AH price - vendor price) a unit. Shown as a negative profit.
-- Both need a listing Auctionator saw within DEDeals.LISTING_DAYS (an auction runs 24 h at most: an older one is gone);
-- an older one is counted (st.stale), never a row (docs/deal-math.md, "Disenchant, Vendor and Crafts").
-- Candidates and prices come as in Ledger/DEDeals.lua: Auctionator's keys (History.Keys; nothing is
-- scanned), plus our records and the Sniper's hits. The vendor price is the 11th return of GetItemInfo;
-- 0 means no vendor buys the item, so it is no deal.
local A = FAL
local L = A.L
local U = A.Util
local VD = {}
local DD = A.DEDeals -- loads first (the .toc order)
A.VendorDeals = VD

VD.LIST_NAME = A.ListNames.VENDOR -- Auctionator list of the under-vendor rows
VD.LIMIT = 300 -- rows kept, best profit first
VD.MARGIN_DEFAULT = 0.20
VD.MARGIN_CHOICES = { 0.05, 0.10, 0.20, 0.30, 0.50 }
VD.ARMOR, VD.WEAPON = 4, 2 -- item class ids

function VD.Margin()
  local m = A.DB.Get().settings.vendorMargin
  return type(m) == "number" and m or VD.MARGIN_DEFAULT
end
function VD.GearOn() return A.DB.Get().settings.vendorGear == true end

-- The Vendor page's own filters (FAL-609), as the Sniper's Deals view has: Min profit (settings.vendorMinProfit, copper
-- per item for an under-vendor row, per craft for a Craft for vendor row) and Max price (settings.vendorMaxPrice, the AH
-- price per item, the materials per craft); nil when unset. Only the page reads them (Compute's opts.page, CraftCompute):
-- Plan and the AH panel keep the minimum deal profit alone.
function VD.MinProfit(s)
  local v = s and s.vendorMinProfit
  return type(v) == "number" and v >= 1 and v <= 1e12 and math.floor(v) or nil
end
function VD.MaxPrice(s)
  local v = s and s.vendorMaxPrice
  return type(v) == "number" and v >= 1 and v <= 1e12 and math.floor(v) or nil
end

-- The least profit the Vendor page lists: the higher of VD.MinProfit and the minimum deal profit (Market.MinDealProfit).
-- Second value: true when VD.MinProfit is the higher one.
function VD.Floor(s)
  local own, deal = VD.MinProfit(s) or 0, A.Market.MinDealProfit(s)
  if own > deal then return own, true end
  return deal, false
end

-- Item facts: the entry DD.LoadInfo keeps for the session (shared with the Enchanting walk), or nil, true
-- while the client has not loaded the item. Tests replace VD.ItemInfo.
-- A request is a GetItemInfo call that comes back unloaded (the server is asked). Cached items and calls
-- on loaded items never use the budget. Once it is spent, uncached items are reported loading, unasked.
VD.REQUEST_BUDGET = 40
local tool = {} -- Compute's memo (DEDeals.SharedRows state)
local pageTool = {} -- the page's Compute memo while its own Min profit or Max price filters (opts.page)
local craftMemo -- CraftCompute's memo
function VD.ItemInfo(itemID, budget) return DD.LoadInfo(itemID, budget) end
function VD.ResetCache() tool.walk, pageTool.walk = nil, nil; DD.ResetInfo(); tool, pageTool, craftMemo = {}, {}, nil end -- test hook (a running walk stops)
VD.ItemLoaded, VD.InfoVersion = DD.ItemLoaded, DD.InfoVersion -- one cache, one set of requests, one version

-- Armor or a weapon: the items "use then vendor" applies to.
function VD.IsGear(info)
  return info.classID == VD.ARMOR or info.classID == VD.WEAPON
end

-- The price-independent part of a key (as DEDeals.Candidate, ctx's scratch table): a candidate { key, kind, itemID,
-- info, itemName, id (one row per id; nil for a "gr:" key) }, or nil (not an item key, or no vendor buys it); nil,
-- "loading", itemID while the client has not loaded the item. ctx: { ignoredItems, infoOf }.
function VD.Candidate(key, ctx)
  local itemID, kind, variantKind = A.DEDeals.ItemKey(key)
  local marks = ctx.ignoredItems
  if not itemID or (marks and marks[itemID] ~= nil) then return nil end
  local info, loading = ctx.infoOf(itemID)
  if loading then return nil, "loading", itemID end
  if not info or not (info.vendor > 0) then return nil end
  local c = ctx.cand or {}
  ctx.cand = c
  c.key, c.kind, c.itemID, c.info, c.itemName = key, kind, itemID, info, info.name or L["Item %s"]:format(itemID)
  c.id = variantKind ~= "gr" and itemID or nil
  return c
end

-- The row of a candidate at its price, or nil (no AH price, priced neither under the vendor nor within the margin of it,
-- priced over ctx.maxPrice, or an under-vendor profit below 1c or ctx.minProfit). Use rows are a loss on purpose:
-- ctx.minProfit leaves them alone.
-- A row whose listing is older than DEDeals.LISTING_DAYS (ctx.ageOf, default DEDeals.ListingAge) is ctx's scratch table
-- with noData = "stale", true: counted, never a row.
-- worst: as DEDeals.RowOf (a row that ranks after it is ctx's scratch table with profit, margin, itemName and kind, true).
-- ctx: { ah, now, neutral, priceOf(key, ah, c), ageOf(c, ctx, priceAge), gear, margin, minProfit, maxPrice }.
function VD.RowOf(c, ctx, worst)
  local info = c.info
  local price, priceAge = ctx.priceOf(c.key, ctx.ah, c)
  if not (price and price > 0) or (ctx.maxPrice and price > ctx.maxPrice) then return nil end
  local kind
  if price < info.vendor then kind = "under"
  elseif ctx.gear and VD.IsGear(info) and price <= info.vendor * (1 + ctx.margin) then kind = "use"
  else return nil end
  local profit = info.vendor - price
  if kind == "under" and profit < math.max(1, ctx.minProfit or 0) then return nil end
  local age = (ctx.ageOf or DD.ListingAge)(c, ctx, priceAge)
  local s = ctx.scratch or {}
  ctx.scratch = s
  if not (age and age <= DD.LISTING_DAYS) then s.noData = "stale"; return s, true end
  s.noData = nil
  if worst then
    s.profit, s.margin, s.itemName, s.kind = profit, profit / price, c.itemName, kind
    if not VD.Before(s, worst) then return s, true end
  end
  return { key = c.key, itemID = c.itemID, name = info.name, itemName = c.itemName, link = info.link,
    quality = info.quality, ilvl = info.ilvl, classID = info.classID, ah = ctx.ah, kind = kind,
    price = price, age = age, vendor = info.vendor, profit = profit, margin = profit / price }
end

-- One row for an item key, or nil (VD.Candidate, then VD.RowOf); nil, "loading" while the client has not loaded the
-- item; nil, "stale" for a listing too old (VD.RowOf). ctx: as VD.RowOf's plus { db, infoOf }.
function VD.Evaluate(key, ctx)
  local c, why = VD.Candidate(key, ctx)
  if not c then return nil, why end
  local r, lite = VD.RowOf(c, ctx)
  if lite then return nil, r.noData end
  return r
end

-- Best profit first (under-vendor rows before use rows), then the higher margin, then by name.
function VD.Before(a, b)
  if a.profit ~= b.profit then return a.profit > b.profit end
  if a.margin ~= b.margin then return a.margin > b.margin end
  return (a.itemName or "") < (b.itemName or "")
end
function VD.Rank(rows)
  table.sort(rows, VD.Before)
  return rows
end

-- Price a row is bought up to: an under-vendor row up to its vendor price, a use row only at the price
-- shown (the loss it reports is what the buy costs).
function VD.Max(r) return r.kind == "under" and r.vendor or r.price end

-- Auctionator shopping list entry for a row; nil while the name is not loaded.
function VD.Spec(r)
  if type(r.name) ~= "string" or r.name == "" then return nil end
  return { searchString = r.name, isExact = true, maxPrice = VD.Max(r) }
end

-- Memoised as in Ledger/DEDeals.lua (DEDeals.SharedRows, its handlers told "vendor"): the page's call (no db, now, keys,
-- infoOf or priceOf) walks Auctionator's keys again at once when the AH, the margin and gear setting, the minimum deal
-- profit or the limit change, and VD.TTL seconds after the last walk when Auctionator's data (History.Stamp) or the
-- hour change. Records and the Sniper's hits add only their own items, items that arrive re-evaluate only the keys
-- that were loading. opts: { db, now, ah, keys, infoOf, priceOf, ageOf, gear, margin, limit, page }. page: the Vendor
-- page's call, with its own Min profit (VD.Floor) and Max price (VD.MaxPrice); while one is set it walks into a memo of
-- its own, so the rows it keeps are the best ones that pass them and the shared walk (Plan, the AH panel) stays.
-- Returns rows, { seen, under, use, stale (VD.RowOf), loading, pending, failed }.
VD.TTL = 60
local function countVD(st, r)
  if r.noData then st.stale = st.stale + 1
  elseif r.kind == "under" then st.under = st.under + 1
  else st.use = st.use + 1 end
end
local function newVDSt() return { seen = 0, under = 0, use = 0, loading = 0, stale = 0 } end

function VD.Compute(opts)
  opts = opts or {}
  if not A.Modules.On("vendor") then return {}, newVDSt() end
  if U.SelfFound() then -- a Self-Found character cannot buy on the AH (FAL-656): no deals, no walk
    local st = newVDSt()
    st.selfFound = true
    return {}, st
  end
  local shared = not (opts.db or opts.now or opts.keys or opts.infoOf or opts.priceOf)
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local budget = { left = VD.REQUEST_BUDGET } -- client requests this Compute (or the walk it starts) may still make
  local neutral = A.History.Neutral()
  local ctx = { now = now, ah = opts.ah or U.AH() or "faction", neutral = neutral,
    ignoredItems = db.ignoredItems and next(db.ignoredItems) and db.ignoredItems or nil,
    infoOf = opts.infoOf or function(itemID) return VD.ItemInfo(itemID, budget) end,
    priceOf = opts.priceOf or function(key, ah, d) return DD.PriceAt(key, ah, db, now, d, neutral) end,
    ageOf = opts.ageOf, gear = opts.gear == nil and VD.GearOn() or opts.gear,
    margin = opts.margin or VD.Margin(), minProfit = A.Market.MinDealProfit(db.settings) }
  local state = tool
  if opts.page then
    local own
    ctx.minProfit, own = VD.Floor(db.settings)
    ctx.maxPrice = VD.MaxPrice(db.settings)
    if own or ctx.maxPrice then state = pageTool end
  end
  local o = { cand = function(key) return VD.Candidate(key, ctx) end, row = function(c, worst) return VD.RowOf(c, ctx, worst) end,
    before = VD.Before, count = countVD, newSt = newVDSt, limit = opts.limit or VD.LIMIT }
  if not shared then return DD.Rows(DD.CandidateKeys(db, now, opts.keys), o) end
  local stamp = A.History.Stamp()
  o.name, o.module, o.ttl, o.now, o.info = "vendor", "vendor", VD.TTL, now, DD.InfoVersion()
  if opts.page then o.pendingKey = "vendorPage" end -- the page's wait is not the one Plan and the AH panel read (DD.Pending)
  o.hard = table.concat({ tostring(db), ctx.ah, tostring(ctx.gear), ctx.margin, ctx.minProfit, tostring(ctx.maxPrice), o.limit,
    A.IgnoredItems.Sig(db) }, ":")
  o.soft = table.concat({ stamp, math.floor(now / 3600) }, ":")
  o.extras = table.concat({ A.Data.version, db.nextId or 0, A.Sniper.HitsVersion() }, ":")
  o.extraKeys = function() return DD.ExtraKeys(db, now, o.name) end
  return DD.SharedRows(state, o)
end

-- The click on a row: the item goes on the Auctionator list VD.LIST_NAME (max = VD.Max), with the AH
-- open or closed, so it shows on Auctionator's Shopping tab. Returns "list", count, or nil, reason.
function VD.Act(r)
  local spec = VD.Spec(r)
  if not spec then return nil, L["name not loaded yet"] end
  local n, err = A.History.AddToShoppingList(VD.LIST_NAME, spec)
  if n then return "list", n end
  return nil, err
end

-- Shopping list specs for the under-vendor rows (the page's Create shopping list button).
function VD.Specs(rows)
  local specs = {}
  for _, r in ipairs(rows) do
    local spec = r.kind == "under" and VD.Spec(r)
    if spec then specs[#specs + 1] = spec end
  end
  return specs
end

-- ## Craft for vendor (AHL-67) -----------------------------------------------------------------------
-- Cached recipes (alts' included) whose product a vendor pays more for than the
-- materials cost on the AH: revenue = vendor sell price x units per craft (a vendor sale has no cut), cost
-- from the Crafting buy chain, both through Crafting.Breakdown. A recipe with an unpriced material or an
-- output no vendor buys is no row; one that pays off on a material priced from the AH's data (Crafting.AH_SOURCES)
-- that DealMath does not trust (DealMath.Quality: old, thin or volatile) is counted (st.noData), never a row (FAL-344).
-- Nothing is scanned; item facts come from VD.ItemInfo, within VD.REQUEST_BUDGET unloaded items per call, and only
-- for recipes whose materials are all priced.
VD.CRAFT_LIST_NAME = A.ListNames.CRAFT_VENDOR

-- One row for a recipe, or nil; nil, "loading" while the product is not loaded; nil, "noData" for a would-be row on
-- an untrusted material. ctx: { infoOf, buyOf, trusted(itemID) -> true when DealMath trusts its price data, minProfit
-- (the least profit per craft; 1c at least), maxCost (the most the materials of one craft may cost; nil = no limit) }.
-- Row: { recipeID, recipe, itemID, name, itemName, link, quality, profession, q, vendor (per unit), revenue,
-- cost, profit, margin, materials = { { itemID, qty, unit, source, maxUnit } } } where maxUnit is the most
-- one unit of that material may cost, the other materials as priced, for the craft to break even.
function VD.CraftEvaluate(id, rec, ctx)
  local C = A.Crafting
  local B = C.Breakdown(rec, ctx.buyOf, 0)
  if not B.cost or (ctx.maxCost and B.cost > ctx.maxCost) then return nil end
  local info, loading = ctx.infoOf(rec.o)
  if loading then return nil, "loading" end
  if not info or not (info.vendor > 0) then return nil end
  B = C.Breakdown(rec, ctx.buyOf, 0, function() return info.vendor, "vendor" end)
  if not (B.profit and B.profit >= math.max(1, ctx.minProfit or 0)) then return nil end
  local mats = {}
  for _, l in ipairs(B.reagents) do
    if C.AH_SOURCES[l.source] and not ctx.trusted(l.itemID) then return nil, "noData" end
    mats[#mats + 1] = { itemID = l.itemID, qty = l.qty, unit = l.unit, source = l.source,
      maxUnit = l.unit + math.floor(B.profit / l.qty) }
  end
  return { recipeID = id, recipe = rec, itemID = rec.o, name = info.name, itemName = info.name or rec.n or L["Item %s"]:format(rec.o),
    link = info.link, quality = info.quality, profession = rec.p, q = rec.q, vendor = info.vendor, revenue = B.net,
    cost = B.cost, profit = B.profit, margin = B.margin, materials = mats }
end

function VD.CraftRank(rows)
  table.sort(rows, function(a, b)
    if a.profit ~= b.profit then return a.profit > b.profit end
    return (a.itemName or "") < (b.itemName or "")
  end)
  return rows
end

-- Rows for every recipe (memoised as VD.Compute: the call without db, now, recipes, infoOf or buyOf reuses
-- them while the records, recipes, AH, Auctionator's database, items loaded and the hour stay). Only the Vendor page
-- reads it: its Min profit (VD.Floor, per craft) and Max price (VD.MaxPrice, the materials of one craft) apply.
-- opts: { db, now, recipes, infoOf, buyOf, trusted (default: DealMath.Quality of the material at the home AH is ok),
-- limit }. Returns rows, { seen, rows, loading, noData }.
function VD.CraftCompute(opts)
  opts = opts or {}
  if not (A.Modules.On("vendor") and A.Modules.On("crafts")) then return {}, { seen = 0, rows = 0, loading = 0, noData = 0 } end
  -- a Self-Found character cannot buy the materials on the AH (FAL-656)
  if U.SelfFound() then return {}, { seen = 0, rows = 0, loading = 0, noData = 0, selfFound = true } end
  local C = A.Crafting
  local shared = not (opts.db or opts.now or opts.recipes or opts.infoOf or opts.buyOf)
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local limit = opts.limit or VD.LIMIT
  local minProfit, maxCost = VD.Floor(db.settings), VD.MaxPrice(db.settings)
  local sig
  if shared then
    local stamp, followsDB = A.History.Stamp()
    sig = table.concat({ A.Data.version, db.nextId or 0, C.Count(db), tostring(U.AH() or "faction"), limit, stamp, DD.InfoVersion(),
      math.floor(now / 3600), minProfit, tostring(maxCost) }, ":")
    if craftMemo and craftMemo.sig == sig and (followsDB or now - craftMemo.t < VD.TTL) then return craftMemo.rows, craftMemo.st end
  end
  local budget = { left = VD.REQUEST_BUDGET }
  local buy = opts.buyOf or (C.Chains(db))
  local priced = {} -- one price lookup per material across the recipes
  local ctx = { minProfit = minProfit, maxCost = maxCost,
    infoOf = opts.infoOf or function(itemID) return VD.ItemInfo(itemID, budget) end,
    trusted = opts.trusted or function(itemID) return A.DealMath.Quality(tostring(itemID), now).ok end,
    buyOf = function(itemID)
      local e = priced[itemID]
      if e == nil then
        local p, src = buy(itemID)
        e = { p or false, src }
        priced[itemID] = e
      end
      return e[1] or nil, e[2]
    end }
  local rows, st, loading = {}, { seen = 0, rows = 0, loading = 0, noData = 0 }, {}
  for id, rec in pairs(opts.recipes or C.AllRecipes(db)) do
    if not A.IgnoredItems.Is(db, rec.o) then -- an ignored product (Ledger/IgnoredItems.lua) is no deal
      st.seen = st.seen + 1
      local r, why = VD.CraftEvaluate(id, rec, ctx)
      if r then rows[#rows + 1] = r
      elseif why == "noData" then st.noData = st.noData + 1
      elseif why == "loading" and not loading[rec.o] then loading[rec.o] = true; st.loading = st.loading + 1 end
    end
  end
  VD.CraftRank(rows)
  for i = #rows, limit + 1, -1 do rows[i] = nil end
  st.rows = #rows
  if shared then craftMemo = { sig = sig, t = now, rows = rows, st = st } end
  return rows, st
end

-- Shopping list specs for the materials of `rows` x batch crafts (merged across recipes: the quantities add,
-- the max price is the lowest of the recipes that use it). Items whose name is unknown are skipped.
-- Keep ignored reagents: the mark hides products you might make, not the materials another product needs.
-- Returns specs, skipped count.
function VD.CraftSpecs(rows, batch, nameOf)
  local want, order = {}, {}
  for _, r in ipairs(rows) do
    for _, m in ipairs(r.materials) do
      local w = want[m.itemID]
      if not w then w = { qty = 0, max = m.maxUnit }; want[m.itemID] = w; order[#order + 1] = m.itemID end
      w.qty, w.max = w.qty + m.qty * batch, math.min(w.max, m.maxUnit)
    end
  end
  local specs, skipped = {}, 0
  for _, id in ipairs(order) do
    local name = nameOf(id)
    if name then specs[#specs + 1] = { searchString = name, isExact = true, quantity = want[id].qty, maxPrice = want[id].max }
    else skipped = skipped + 1 end
  end
  return specs, skipped
end

-- Vendor deals (AHL-74), pure Lua: items on the AH that are cheaper than an NPC vendor pays for them.
-- Two kinds of row:
--   "under"  the AH price is under the vendor sell price: profit = vendor price - AH price (no AH cut:
--            a vendor sale has no fee).
--   "use"    armor and weapons priced up to a margin over the vendor price (settings.vendorMargin, default
--            20%; settings.vendorGear, on by default): using the item and then selling it to a vendor
--            loses (AH price - vendor price) a unit. Shown as a negative profit.
-- Candidates and prices come as in Ledger/DEDeals.lua: Auctionator's keys (History.Keys; nothing is
-- scanned), plus our records and the Sniper's hits. The vendor price is the 11th return of GetItemInfo;
-- 0 means no vendor buys the item, so it is no deal.
local A = AHLedger
local U = A.Util
local VD = {}
A.VendorDeals = VD

VD.LIST_NAME = "Ledger Vendor" -- Auctionator shopping list of the under-vendor rows
VD.LIMIT = 300 -- rows kept, best profit first
VD.MARGIN_DEFAULT = 0.20
VD.MARGIN_CHOICES = { 0.05, 0.10, 0.20, 0.30, 0.50 }
VD.ARMOR, VD.WEAPON = 4, 2 -- item class ids

function VD.Margin()
  local m = A.DB.Get().settings.vendorMargin
  return type(m) == "number" and m or VD.MARGIN_DEFAULT
end
function VD.GearOn() return A.DB.Get().settings.vendorGear ~= false end

-- Item facts: { name, link, quality, ilvl, classID, equipLoc, vendor }, or nil, true while the client has
-- not loaded the item. An item GetItemInfo had to request is not asked again until its
-- GET_ITEM_INFO_RECEIVED / ITEM_DATA_LOAD_RESULT (VD.ItemLoaded) or VD.REQUEST_RETRY seconds later.
-- Cached per session; tests replace VD.ItemInfo.
VD.REQUEST_RETRY = 600
-- A request is a GetItemInfo call that comes back unloaded (the server is asked). Cached items and calls
-- on loaded items never use the budget. Once it is spent, uncached items are reported loading, unasked.
VD.REQUEST_BUDGET = 40
local infoCache = {}
local tool = {} -- Compute's memo (DEDeals.SharedRows state)
local requested = {} -- [itemID] = when GetItemInfo came back empty (the client asked the server for it)
local infoVersion = 0 -- bumped when a requested item arrives
function VD.ItemInfo(itemID, budget)
  local c = infoCache[itemID]
  if c then return c end
  local asked = requested[itemID]
  if asked and time() - asked < VD.REQUEST_RETRY then return nil, true end
  if budget and budget.left <= 0 then return nil, true end
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not get then return nil end
  local ok, name, link, quality, ilvl, _, _, _, _, equipLoc, _, sell, classID = pcall(get, itemID)
  if not ok or type(quality) ~= "number" then -- not loaded yet: the client asked the server
    requested[itemID] = time()
    if budget then budget.left = budget.left - 1 end
    return nil, true
  end
  requested[itemID] = nil
  local info = { name = U.ReadableString(name, "item name"), link = U.ReadableString(link, "item link"), quality = quality,
    ilvl = ilvl, classID = classID, equipLoc = equipLoc, vendor = type(sell) == "number" and sell or 0 }
  infoCache[itemID] = info
  return info
end
function VD.ResetCache() tool.walk = nil; infoCache, requested, tool = {}, {}, {} end -- test hook (a running walk stops)

-- An item arrived from the server (success false: no such item). True when it was one VD.ItemInfo asked for.
function VD.ItemLoaded(itemID, success)
  if not (itemID and requested[itemID]) then return false end
  requested[itemID] = nil
  if success == false then infoCache[itemID] = { vendor = 0 } end
  infoVersion = infoVersion + 1
  return true
end
function VD.InfoVersion() return infoVersion end
A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, itemID, success) VD.ItemLoaded(itemID, success) end)
A.Events.Register("ITEM_DATA_LOAD_RESULT", function(_, itemID, success) VD.ItemLoaded(itemID, success) end)

-- Armor or a weapon: the items "use then vendor" applies to.
function VD.IsGear(info)
  return info.classID == VD.ARMOR or info.classID == VD.WEAPON
end

-- The price-independent part of a key (kept per key across Auctionator updates, as DEDeals.Candidate): a candidate
-- { key, kind, itemID, info, itemName, id (one row per id) }, or nil (not an item key, or no vendor buys it); nil,
-- "loading", itemID while the client has not loaded the item. ctx: { infoOf }.
function VD.Candidate(key, ctx)
  local d = A.Market.ParseKey(key)
  local itemID = d.itemID
  if not (itemID and (d.kind == "item" or d.kind == "gear")) then return nil end
  local info, loading = ctx.infoOf(itemID)
  if loading then return nil, "loading", itemID end
  if not info or not (info.vendor > 0) then return nil end
  return { key = key, kind = d.kind, itemID = itemID, info = info, itemName = info.name or ("Item " .. itemID),
    id = itemID .. ":" .. (d.variantKind == "gr" and d.variant or "") }
end

-- The row of a candidate at its price, or nil (no AH price, priced neither under the vendor nor within the margin of it,
-- or an under-vendor profit below ctx.minProfit). Use rows are a loss on purpose: ctx.minProfit leaves them alone.
-- worst: as DEDeals.RowOf (a row that ranks after it is ctx's scratch table with profit, margin, itemName and kind, true).
-- ctx: { ah, priceOf(key, ah, c), maxAge, gear, margin, minProfit }.
function VD.RowOf(c, ctx, worst)
  local info = c.info
  local price, priceAge = ctx.priceOf(c.key, ctx.ah, c)
  if not (price and price > 0) then return nil end
  local kind
  if price < info.vendor then kind = "under"
  elseif ctx.gear and VD.IsGear(info) and price <= info.vendor * (1 + ctx.margin) then kind = "use"
  else return nil end
  local profit = info.vendor - price
  if kind == "under" and profit < (ctx.minProfit or 0) then return nil end
  if worst then
    local s = ctx.scratch or {}
    ctx.scratch = s
    s.profit, s.margin, s.itemName, s.kind = profit, profit / price, c.itemName, kind
    if not VD.Before(s, worst) then return s, true end
  end
  local maxAge = ctx.maxAge or 0
  local stale = maxAge > 0 and priceAge ~= nil and priceAge > maxAge
  return { key = c.key, itemID = c.itemID, name = info.name, itemName = c.itemName, link = info.link,
    quality = info.quality, ilvl = info.ilvl, classID = info.classID, ah = ctx.ah, kind = kind,
    price = price, age = priceAge, vendor = info.vendor, profit = profit, margin = profit / price, stale = stale }
end

-- One row for an item key, or nil (VD.Candidate, then VD.RowOf); nil, "loading" while the client has not loaded the
-- item. ctx: { db, now, ah, infoOf, priceOf, maxAge, gear, margin, minProfit }.
function VD.Evaluate(key, ctx)
  local c, why = VD.Candidate(key, ctx)
  if not c then return nil, why end
  return (VD.RowOf(c, ctx))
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
-- infoOf or priceOf) walks Auctionator's keys again at once when the AH, the max age, the margin and gear setting, the
-- minimum deal profit or the limit change, and VD.TTL seconds after the last walk when Auctionator's data
-- (History.Stamp) or the hour change; a walk again prices only the items a vendor buys. Records and the Sniper's hits
-- add only their own items, items that arrive re-evaluate only the keys that were loading.
VD.TTL = 60
local function countVD(st, r) if r.kind == "under" then st.under = st.under + 1 else st.use = st.use + 1 end end
local function newVDSt() return { seen = 0, under = 0, use = 0, loading = 0 } end

function VD.Compute(opts)
  opts = opts or {}
  if not A.Modules.On("vendor") then return {}, newVDSt() end
  local shared = not (opts.db or opts.now or opts.keys or opts.infoOf or opts.priceOf)
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local DD = A.DEDeals
  local budget = { left = VD.REQUEST_BUDGET } -- client requests this Compute (or the walk it starts) may still make
  local neutral = A.History.Neutral()
  local ctx = { db = db, now = now, ah = opts.ah or U.AH() or "faction",
    infoOf = opts.infoOf or function(itemID) return VD.ItemInfo(itemID, budget) end,
    priceOf = opts.priceOf or function(key, ah, d) return DD.PriceAt(key, ah, db, now, d, neutral) end,
    maxAge = opts.maxAge or A.Sniper.MaxAgeDays(), gear = opts.gear == nil and VD.GearOn() or opts.gear,
    margin = opts.margin or VD.Margin(), minProfit = A.Market.MinDealProfit(db.settings) }
  local o = { cand = function(key) return VD.Candidate(key, ctx) end, row = function(c, worst) return VD.RowOf(c, ctx, worst) end,
    before = VD.Before, count = countVD, newSt = newVDSt, limit = opts.limit or VD.LIMIT }
  if not shared then return DD.Rows(DD.CandidateKeys(db, now, opts.keys), o) end
  local stamp = A.History.Stamp()
  o.name, o.module, o.ttl, o.now, o.info = "vendor", "vendor", VD.TTL, now, infoVersion
  o.facts = tostring(db)
  o.hard = table.concat({ o.facts, ctx.ah, ctx.maxAge, tostring(ctx.gear), ctx.margin, ctx.minProfit, o.limit }, ":")
  o.soft = table.concat({ stamp, math.floor(now / 3600) }, ":")
  o.extras = table.concat({ A.Data.version, db.nextId or 0, A.Sniper.HitsVersion() }, ":")
  o.extraKeys = function() return DD.ExtraKeys(db, now) end
  return DD.SharedRows(tool, o)
end

-- The click on a row (a hardware event). AH open: a one-item Sniper scan with VD.Max as the fixed maximum,
-- tagged purpose "vendor" (judged on the vendor price, kept out of the resale outcomes). AH closed: the
-- item goes on the Auctionator shopping list VD.LIST_NAME. Returns "search" | "list", or nil, reason.
function VD.Act(r)
  local S = A.Sniper
  if S.Ready() then
    local ok, why = S.Start({ { itemID = r.itemID, mode = "max", max = VD.Max(r) } },
      { valueOf = function() return r.vendor end, purpose = "vendor" })
    if ok then ok, why = S.Step() end
    if ok then return "search" end
    return nil, why
  end
  local spec = VD.Spec(r)
  if not spec then return nil, "name not loaded yet" end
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
-- Cached recipes (ours and Mastercraft's, alts' included) whose product a vendor pays more for than the
-- materials cost on the AH: revenue = vendor sell price x units per craft (a vendor sale has no cut), cost
-- from the Crafting buy chain, both through Crafting.Breakdown. A recipe with an unpriced material or an
-- output no vendor buys is no row. Nothing is scanned; item facts come from VD.ItemInfo, within
-- VD.REQUEST_BUDGET unloaded items per call, and only for recipes whose materials are all priced.
VD.CRAFT_LIST_NAME = "Ledger Craft Vendor"

-- One row for a recipe, or nil; nil, "loading" while the product is not loaded.
-- ctx: { infoOf, buyOf, minProfit (the least profit per craft) }.
-- Row: { recipeID, recipe, itemID, name, itemName, link, quality, profession, q, vendor (per unit), revenue,
-- cost, profit, margin, materials = { { itemID, qty, unit, source, maxUnit } } } where maxUnit is the most
-- one unit of that material may cost, the other materials as priced, for the craft to break even.
function VD.CraftEvaluate(id, rec, ctx)
  local C = A.Crafting
  local B = C.Breakdown(rec, ctx.buyOf, 0)
  if not B.cost then return nil end
  local info, loading = ctx.infoOf(rec.o)
  if loading then return nil, "loading" end
  if not info or not (info.vendor > 0) then return nil end
  B = C.Breakdown(rec, ctx.buyOf, 0, function() return info.vendor, "vendor" end)
  if not (B.profit and B.profit > 0 and B.profit >= (ctx.minProfit or 0)) then return nil end
  local mats = {}
  for _, l in ipairs(B.reagents) do
    mats[#mats + 1] = { itemID = l.itemID, qty = l.qty, unit = l.unit, source = l.source,
      maxUnit = l.unit + math.floor(B.profit / l.qty) }
  end
  return { recipeID = id, recipe = rec, itemID = rec.o, name = info.name, itemName = info.name or rec.n or ("Item " .. rec.o),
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
-- them while the records, recipes, AH, Auctionator's database, items loaded and the hour stay).
-- Returns rows, { seen, rows, loading }.
local craftMemo
function VD.CraftCompute(opts)
  opts = opts or {}
  if not (A.Modules.On("vendor") and A.Modules.On("crafts")) then return {}, { seen = 0, rows = 0, loading = 0 } end
  local C = A.Crafting
  local shared = not (opts.db or opts.now or opts.recipes or opts.infoOf or opts.buyOf)
  local db, now = opts.db or A.DB.Get(), opts.now or time()
  local limit = opts.limit or VD.LIMIT
  local sig
  if shared then
    local stamp, followsDB = A.History.Stamp()
    sig = table.concat({ A.Data.version, db.nextId or 0, C.Count(db), tostring(U.AH() or "faction"), limit, stamp, infoVersion,
      math.floor(now / 3600), A.Market.MinDealProfit(db.settings) }, ":")
    if craftMemo and craftMemo.sig == sig and (followsDB or now - craftMemo.t < VD.TTL) then return craftMemo.rows, craftMemo.st end
  end
  local budget = { left = VD.REQUEST_BUDGET }
  local buy = opts.buyOf or (C.Chains(db))
  local priced = {} -- one price lookup per material across the recipes
  local ctx = { minProfit = A.Market.MinDealProfit(db.settings),
    infoOf = opts.infoOf or function(itemID) return VD.ItemInfo(itemID, budget) end,
    buyOf = function(itemID)
      local e = priced[itemID]
      if e == nil then
        local p, src = buy(itemID)
        e = { p or false, src }
        priced[itemID] = e
      end
      return e[1] or nil, e[2]
    end }
  local rows, st, loading = {}, { seen = 0, rows = 0, loading = 0 }, {}
  for id, rec in pairs(opts.recipes or C.AllRecipes(db)) do
    st.seen = st.seen + 1
    local r, why = VD.CraftEvaluate(id, rec, ctx)
    if r then rows[#rows + 1] = r
    elseif why == "loading" and not loading[rec.o] then loading[rec.o] = true; st.loading = st.loading + 1 end
  end
  VD.CraftRank(rows)
  for i = #rows, limit + 1, -1 do rows[i] = nil end
  st.rows = #rows
  if shared then craftMemo = { sig = sig, t = now, rows = rows, st = st } end
  return rows, st
end

-- Shopping list specs for the materials of `rows` x batch crafts (merged across recipes: the quantities add,
-- the max price is the lowest of the recipes that use it). Items whose name is unknown are skipped.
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

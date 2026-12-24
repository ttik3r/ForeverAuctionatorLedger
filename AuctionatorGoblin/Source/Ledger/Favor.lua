-- Crates and writs (AHL-219, WoW: Forever), pure Lua: the cheapest way to fill a Waylaid Crate and what it costs per
-- Merchant's Favor, and what each Craftsman's Writ costs per reputation point.
--   * A crate takes any ONE of its bundles (Data/Crates.lua, else the bundles read from its tooltip, db.trade.bundles).
--     A bundle costs its Auctionator price x qty; an item without a price leaves that bundle unpriced. The fill is the
--     cheapest priced bundle. Gold per Favor = (fill + the empty crate's own price, when Auctionator has one) / Favor.
--   * Favor per sealed crate: what you actually got for one (db.trade.favor, learned by Recorder/Favor.lua), else
--     FAVOR_EST (from guides, estimated). Unknown Favor shows "?" and is never ranked.
--   * A writ costs min(Auctionator price, craft cost) x how many it asks for (db.trade.writs from the quest log, else
--     1, "usually 1"). Craft cost: the cheapest cached recipe making the item (Crafting.Breakdown over the Crafts
--     price chain), per unit. Reputation per writ is WRIT_REP by the writ's band (Blizzard's numbers per writ rank).
-- Prices come only from Auctionator (History.HomePrice); nothing here scans or buys.
local A = AGB
local L = A.L
local F = {}
A.Favor = F

F.CURRENCY = 3402 -- Merchant's Favor
F.CRATE_LIST = A.ListNames.CRATES
F.WRIT_LIST = A.ListNames.WRITS
F.MATCH_WINDOW = 5 -- seconds between a sealed crate leaving the bags and the Favor gain that pays for it
F.CRAFT_TTL = 60 -- seconds the recipe index (output -> recipes) is kept

-- Favor per sealed crate, [quality][tier] (1 white, 2 green; tiers as CrateData.TIERS). Guides, estimated:
-- https://foreverdb.net/guide/waylaid-crates-and-trade-reputation, https://conquestcapped.com/guides/wow-forever/wow-forever-merchants-favor/
-- Artisan and Elite are not known yet: "?" until you turn one in.
F.FAVOR_EST = {
  [1] = { 5, 10, 15 },
  [2] = { 10, 20, 30 },
}
-- Reputation per writ by band (Data/Writs.lua): Journeyman, Expert, Artisan writs pay 175, 225, 300 since Blizzard's
-- hotfix of 2026-12-08 (https://news.blizzard.com/en-us/article/24315281/wow-forever-hotfixes-december-18-2026; was
-- 75, 125, 200). Band 1-3 is taken as that rank, estimated: the client tables give a writ no rank.
F.WRIT_REP = { 175, 225, 300 }

local function trade(db)
  if type(db.trade) ~= "table" then db.trade = {} end
  local t = db.trade
  if type(t.favor) ~= "table" then t.favor = {} end
  if type(t.bundles) ~= "table" then t.bundles = {} end
  if type(t.writs) ~= "table" then t.writs = {} end
  if type(t.favorSeen) ~= "table" then t.favorSeen = {} end
  return t
end
F.Trade = trade

local function crates() return A.CrateData and A.CrateData.CRATES or {} end
local function writs() return A.WritData and A.WritData.LIST or {} end

-- The crate's bundles: { { itemID (nil when only the name is known), qty, name } }, and "data" or "learned"; nil for
-- an item that is no crate we know.
function F.Bundles(db, crateID)
  local c = crates()[crateID]
  if c then return c.bundles, "data" end
  local l = db and trade(db).bundles[crateID]
  if type(l) == "table" and #l > 0 then return l, "learned" end
end

function F.IsCrate(db, itemID) return F.Bundles(db, itemID) ~= nil end

-- Favor one sealed crate of this empty crate gives: n, "learned" | "estimate"; nil when unknown.
function F.FavorOf(db, crateID)
  local c = crates()[crateID]
  if not c then return nil end
  local got = db and trade(db).favor[c.sealed]
  if type(got) == "number" and got > 0 then return got, "learned" end
  local est = F.FAVOR_EST[c.quality] and F.FAVOR_EST[c.quality][c.tier]
  if est then return est, "estimate" end
end

-- Records one turn-in's pay for a sealed crate. A value is learned once it is seen twice and at least as often as
-- any other (the smaller wins a tie), so one bad sample or a Performance perk bonus cannot set it. favorSeen keeps
-- at most SEEN_MAX values per crate. True when the learned value changed.
F.SEEN_MAX = 6
function F.LearnFavor(db, sealedID, n)
  if type(sealedID) ~= "number" or type(n) ~= "number" or n <= 0 or n ~= math.floor(n) then return false end
  local t = trade(db)
  local seen = t.favorSeen[sealedID]
  if type(seen) ~= "table" then seen = {}; t.favorSeen[sealedID] = seen end
  if not seen[n] then
    local count, low = 0, nil
    for v, c in pairs(seen) do
      count = count + 1
      if not low or c < seen[low] then low = v end
    end
    if count >= F.SEEN_MAX then seen[low] = nil end
  end
  seen[n] = (seen[n] or 0) + 1
  local best, most = nil, 0
  for v, c in pairs(seen) do
    if c > most or (c == most and v < best) then best, most = v, c end
  end
  if most < 2 or t.favor[sealedID] == best then return false end
  t.favor[sealedID] = best
  return true
end

-- Turn-in matcher: a sealed crate leaving the bags, a Merchant's Favor gain and a quest turn-in, all within
-- MATCH_WINDOW seconds, in any order. w = F.NewWatch(); F.Watch(w, "drop", { [sealedID] = units gone }, now),
-- F.Watch(w, "gain", favor, now, capped) and F.Watch(w, "turnin", questID, now). Events of one kind inside the window
-- add up, so two quick turn-ins match nothing. Returns sealedID, favor once all three are in and they are exactly one
-- crate, one gain that did not hit the cap and one turn-in; anything else is dropped unmatched.
F.WATCH_KINDS = { "drop", "gain", "turnin" }
function F.NewWatch() return {} end
function F.Watch(w, kind, v, now, capped)
  for _, k in ipairs(F.WATCH_KINDS) do
    if w[k] and (now - w[k].t > F.MATCH_WINDOW or now < w[k].t) then w[k] = nil end
  end
  local e = w[kind]
  if not e then
    e = { n = 0, t = now, v = kind == "drop" and {} or 0 }
    w[kind] = e
  end
  e.n = e.n + 1
  if capped then e.capped = true end
  if kind == "drop" then
    for id, u in pairs(v) do e.v[id] = (e.v[id] or 0) + u end
  elseif kind == "gain" then
    e.v = e.v + v
  end
  if not (w.drop and w.gain and w.turnin) then return nil end
  local drop, gain, turn = w.drop, w.gain, w.turnin
  w.drop, w.gain, w.turnin = nil, nil, nil
  if gain.n ~= 1 or gain.capped or turn.n ~= 1 then return nil end
  local id, units = nil, 0
  for k, n in pairs(drop.v) do id = k; units = units + n end
  if units ~= 1 then return nil end
  return id, gain.v
end

-- Bundles from a crate tooltip's text (every line joined with "\n"): the part after "Fill the crate with any bundle
-- ... :" split on commas, "or" and line breaks; each piece "20 Peacebloom", "20x Peacebloom" or "Peacebloom x20".
-- English text only; returns nil when the line is not there or names nothing.
function F.ParseBundles(text)
  if type(text) ~= "string" then return nil end
  local s, e = text:find("[Ff]ill the crate with any bundle[^:]*:")
  if not s then return nil end
  local rest = text:sub(e + 1)
  local out = {}
  for raw in (rest:gsub("%s+or%s+", ","):gsub("\n", ",") .. ","):gmatch("([^,]*),") do
    local piece = raw:gsub("^%s+", ""):gsub("[%s%.]+$", "")
    local q, name = piece:match("^(%d+)%s*[xX]?%s+(.+)$")
    if not q then name, q = piece:match("^(.-)%s*[xX]%s*(%d+)$") end
    q = tonumber(q)
    if q and q > 0 and name and name ~= "" then out[#out + 1] = { nil, q, name } end
  end
  return #out > 0 and out or nil
end

-- Stores bundles read from a crate's tooltip (crates of Data/Crates.lua are never overwritten). True when new.
function F.LearnBundles(db, crateID, bundles)
  if type(crateID) ~= "number" or crates()[crateID] or type(bundles) ~= "table" or #bundles == 0 then return false end
  local t = trade(db).bundles
  local old = t[crateID]
  if type(old) == "table" and #old == #bundles then
    local same = true
    for i, b in ipairs(bundles) do if old[i][2] ~= b[2] or old[i][3] ~= b[3] then same = false end end
    if same then return false end
  end
  t[crateID] = bundles
  return true
end

-- How many items a writ's quest asks for, from the quest log (Recorder/Favor.lua).
function F.LearnWritQty(db, questID, n)
  if type(questID) ~= "number" or type(n) ~= "number" or n < 1 then return false end
  local t = trade(db).writs
  if t[questID] == n then return false end
  t[questID] = n
  return true
end

local byQuest
function F.WritByQuest(questID)
  if not byQuest then
    byQuest = {}
    for id, w in pairs(writs()) do byQuest[w.quest] = id end
  end
  return byQuest[questID]
end

-- ## Prices

local function homePrice(id) return A.History and A.History.HomePrice(id) end

-- Item id of a learned bundle's name (cached items only, GetItemInfoInstant needs no server call).
function F.IDByName(name)
  local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if type(fn) ~= "function" or type(name) ~= "string" then return nil end
  local ok, id = pcall(fn, name)
  if ok and type(id) == "number" and A.Util.Readable(id) then return id end
end

-- One crate. ctx: { priceOf(itemID) -> copper, ownedOf(itemID) -> units, idOf(name) -> itemID }.
-- Returns { crateID, itemID (= crateID), bundles = { { itemID, qty, name, unit, cost } }, best (the cheapest priced
-- bundle), fill, cratePrice, owned, favor, favorSource, perFavor, kind, tier, quality, source = "data" | "learned" }, or nil.
function F.Crate(db, crateID, ctx)
  local list, source = F.Bundles(db, crateID)
  if not list then return nil end
  local c = crates()[crateID] or {}
  local R = { crateID = crateID, itemID = crateID, bundles = {}, source = source, kind = c.kind, tier = c.tier, quality = c.quality }
  for _, b in ipairs(list) do
    local id = b[1] or (ctx.idOf and ctx.idOf(b[3]))
    local unit = id and ctx.priceOf(id)
    local e = { itemID = id, qty = b[2], name = b[3], unit = unit, cost = unit and unit * b[2] or nil }
    R.bundles[#R.bundles + 1] = e
    if e.cost and (not R.best or e.cost < R.best.cost) then R.best = e end
  end
  R.fill = R.best and R.best.cost
  R.cratePrice = ctx.priceOf(crateID)
  R.owned = ctx.ownedOf and ctx.ownedOf(crateID) or 0
  R.favor, R.favorSource = F.FavorOf(db, crateID)
  if R.fill and R.favor then R.perFavor = (R.fill + (R.cratePrice or 0)) / R.favor end
  return R
end

-- Cheapest gold per Favor first; crates without a priced fill or a known Favor after them, by name.
function F.Rank(rows, nameOf)
  table.sort(rows, function(a, b)
    if (a.perFavor ~= nil) ~= (b.perFavor ~= nil) then return a.perFavor ~= nil end
    if a.perFavor and a.perFavor ~= b.perFavor then return a.perFavor < b.perFavor end
    local na, nb = nameOf and nameOf(a.crateID) or "", nameOf and nameOf(b.crateID) or ""
    if na ~= nb then return na < nb end
    return a.crateID < b.crateID
  end)
  return rows
end

-- Units held by every character (bags, bank, mail, open auctions; ignored characters left out), as Inventory.Owned
-- counts them; the open auctions are read once per context, not once per item.
local function ownedCounter(db, now)
  local listed
  return function(id)
    listed = listed or A.Inventory.ListedByChar(db, now)
    local n = 0
    for c, inv in pairs(db.inv or {}) do
      if not A.Query.IsIgnored(c) then
        n = n + ((inv.bags or {})[id] or 0) + ((inv.bank or {})[id] or 0) + ((inv.mail or {})[id] or 0)
      end
    end
    for c, m in pairs(listed) do
      if not A.Query.IsIgnored(c) then n = n + (m[id] or 0) end
    end
    return n
  end
end

-- The live context: Auctionator prices, holdings, and the craft cost while the Crafts module is on.
local function defaultCtx(db, now)
  local ctx = { priceOf = homePrice, ownedOf = ownedCounter(db, now), idOf = F.IDByName }
  if A.Modules.On("crafts") then
    local buyOf
    ctx.craftOf = function(id)
      buyOf = buyOf or A.Crafting.Chains(db)
      return F.CraftCost(db, id, buyOf, now)
    end
  end
  return ctx
end

-- Every known crate, ranked. opts: ctx overrides (priceOf, ownedOf, idOf), nameOf.
function F.Crates(db, now, opts)
  opts = opts or {}
  local ctx = defaultCtx(db, now)
  for k, v in pairs(opts) do ctx[k] = v end
  local rows, seen = {}, {}
  for id in pairs(crates()) do seen[id] = true; rows[#rows + 1] = F.Crate(db, id, ctx) end
  for id in pairs(trade(db).bundles) do
    if not seen[id] then rows[#rows + 1] = F.Crate(db, id, ctx) end
  end
  return F.Rank(rows, opts.nameOf)
end

-- [output itemID] = { recipe, ... } over every cached recipe; kept F.CRAFT_TTL seconds per db.
local craftIdx, craftDB, craftT
function F.RecipesFor(db, itemID, now)
  if craftDB ~= db or not craftT or now - craftT > F.CRAFT_TTL or now < craftT then
    craftIdx, craftDB, craftT = {}, db, now
    for _, rec in pairs(A.Crafting.AllRecipes(db)) do
      if rec.o and type(rec.r) == "table" then
        craftIdx[rec.o] = craftIdx[rec.o] or {}
        table.insert(craftIdx[rec.o], rec)
      end
    end
  end
  return craftIdx[itemID]
end
function F.ResetRecipes() craftT = nil end

-- Craft cost of one unit of itemID: the cheapest recipe with every material priced (buyOf), or nil.
function F.CraftCost(db, itemID, buyOf, now)
  local best
  for _, rec in ipairs(F.RecipesFor(db, itemID, now) or {}) do
    -- no parts: the cost of buying the recipe's own reagents, not SkillUp's sub-crafts (AGB-505)
    local B = A.Crafting.Breakdown(rec, buyOf, 0, function() return nil end)
    if B.cost and (rec.q or 1) > 0 then
      local unit = B.cost / (rec.q or 1)
      if not best or unit < best then best = unit end
    end
  end
  return best and math.floor(best + 0.5) or nil
end

-- One writ. ctx: { priceOf, craftOf(itemID) -> unit cost, ownedOf }. Returns { writID, quest, itemID, name, prof,
-- band, qty, qtyKnown, buy, craft, unit, how ("buy" | "craft"), cost, rep, perRep, owned }, or nil.
function F.Writ(db, writID, ctx)
  local w = writs()[writID]
  if not w then return nil end
  local qty = trade(db).writs[w.quest]
  local R = { writID = writID, quest = w.quest, itemID = w.item, name = w.name, prof = w.prof, band = w.band,
    qty = qty or 1, qtyKnown = qty ~= nil, rep = F.WRIT_REP[w.band] }
  R.buy = ctx.priceOf(w.item)
  R.craft = ctx.craftOf and ctx.craftOf(w.item) or nil
  if R.buy and (not R.craft or R.buy <= R.craft) then R.unit, R.how = R.buy, "buy"
  elseif R.craft then R.unit, R.how = R.craft, "craft" end
  R.cost = R.unit and R.unit * R.qty or nil
  if R.cost and R.rep then R.perRep = R.cost / R.rep end
  R.owned = ctx.ownedOf and ctx.ownedOf(writID) or 0
  return R
end

-- Every writ: the ones you hold first, then cheapest gold per reputation point; unpriced last.
function F.Writs(db, now, opts)
  opts = opts or {}
  local ctx = defaultCtx(db, now)
  for k, v in pairs(opts) do ctx[k] = v end
  local rows = {}
  for id in pairs(writs()) do rows[#rows + 1] = F.Writ(db, id, ctx) end
  table.sort(rows, function(a, b)
    if (a.owned > 0) ~= (b.owned > 0) then return a.owned > 0 end
    if (a.perRep ~= nil) ~= (b.perRep ~= nil) then return a.perRep ~= nil end
    if a.perRep and a.perRep ~= b.perRep then return a.perRep < b.perRep end
    return a.writID < b.writID
  end)
  return rows
end

-- ## Shopping lists and text

-- The fill of each crate row you hold (or every row given with all = true): its cheapest bundle x crates held,
-- one spec per item. nameOf(itemID) gives the client's name; the bundle's own name is the fallback.
local function addSpec(specs, idx, name, qty)
  if not name then return end
  if idx[name] then idx[name].quantity = idx[name].quantity + qty
  else idx[name] = { searchString = name, isExact = true, quantity = qty }; specs[#specs + 1] = idx[name] end
end

-- withCrates: the crates themselves come first, one search each (every row given, quantity 1), then the fills.
function F.CrateSpecs(rows, nameOf, all, withCrates)
  local specs, idx = {}, {}
  if withCrates then
    for _, r in ipairs(rows) do
      local c = r.crateID and A.CrateData.CRATES[r.crateID]
      local name = (r.crateID and nameOf and nameOf(r.crateID)) or r.itemName
        or (c and ("Waylaid Crate: " .. A.CrateData.TIERS[c.tier] .. " " .. c.kind)) -- as the Crates page names it
      if name and not idx[name] then idx[name] = { searchString = name, isExact = true, quantity = 1 }; specs[#specs + 1] = idx[name] end
    end
  end
  for _, r in ipairs(rows) do
    local n = all and math.max(r.owned or 0, 1) or (r.owned or 0)
    if r.best and n > 0 then
      addSpec(specs, idx, (r.best.itemID and nameOf and nameOf(r.best.itemID)) or r.best.name, r.best.qty * n)
    end
  end
  return specs
end

function F.WritSpecs(rows, nameOf, all)
  local specs, idx = {}, {}
  for _, r in ipairs(rows) do
    local n = all and math.max(r.owned or 0, 1) or (r.owned or 0)
    if n > 0 then addSpec(specs, idx, (nameOf and nameOf(r.itemID)) or r.name, r.qty * n) end
  end
  return specs
end

-- Gold per point, short: "12s" or "1g 5s".
function F.PerText(v)
  if not v then return "?" end
  return A.Util.CoinsShort(math.floor(v + 0.5))
end

-- The tooltip line of a crate or writ item, or nil. ctx (optional) as F.Crate / F.Writ; holdings are not read.
function F.TooltipText(db, itemID, now, ctx)
  local crate = F.IsCrate(db, itemID)
  if not crate and not writs()[itemID] then return nil end
  if not ctx then ctx = defaultCtx(db, now); ctx.ownedOf = nil end
  local coins = A.Util.CoinsShort
  if crate then
    local r = F.Crate(db, itemID, ctx)
    if not r.best then return L["Crate: no bundle priced"] end
    local name = (r.best.itemID and A.Market.NameOf(r.best.itemID)) or r.best.name
    local fill = L["Fill: %d %s, %s"]:format(r.best.qty, name, coins(r.fill))
    if not r.favor then return fill .. L[", Favor ?"] end
    return L["%s, %s per Favor%s"]:format(fill, F.PerText(r.perFavor), r.favorSource == "estimate" and L[" (est.)"] or "")
  end
  if writs()[itemID] then
    local r = F.Writ(db, itemID, ctx)
    local what = L["Writ: %d %s"]:format(r.qty, r.name)
    if not r.cost then return what .. L[", no price yet"] end
    return L["%s, %s (%s), %s per Favor (est.)"]:format(what, coins(r.cost), r.how == "buy" and L["buy"] or L["craft"], F.PerText(r.perRep))
  end
end

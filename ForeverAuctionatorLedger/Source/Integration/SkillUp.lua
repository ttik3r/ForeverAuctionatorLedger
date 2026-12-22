-- Adapter for SkillUp Forever, through its public API (SkillUpForever.API, version 1; docs/api.md in cjber/skillup-forever).
-- SkillUp is GPL-3.0-or-later and its trainer data CMaNGOS's (GPL-3.0): this file only calls its API at run time, nothing
-- of its code or data is copied here. Every call runs under pcall and every answer is type-checked: a missing addon, a
-- version other than 1, a missing function, an error, a bad answer or "loading"/"none" all read as no answer, and the
-- caller keeps its own data. Its recipeID is the craft spell id, the key of our recipe cache and trainer rows.
--   SU.Requirement(spell) -> { skill, source = "trainer" or "item", fee (trainer fee in copper, trainer recipes only),
--     recipeItem }: the skill a recipe is learned at (the trainer's ask), or nil.
--   SU.Levels(spell) -> { orange, yellow, green, grey } as LevelUp.CleanThresholds returns them, or nil.
--   SU.Chance(spell) -> mul, add: the Working Overtime estimate RecipeSkill gives with the thresholds (FAL-661), or nil.
--   SU.Characters() -> { key }: the characters SkillUp saved, in its own key form; SU.Knows(key, spell) -> true or false:
--     whether it saved the spell as learned by that character (FAL-503).
-- Requirement and Levels are static data: kept until SkillUp says (Subscribe) that its saved variables finished loading;
-- a "loading" answer is never kept. SU.Version() moves then, so caches built from the answers know to drop them. A "trainer"
-- answer is asked again at every callback: SkillUp gives it for a recipe only the other faction's trainers teach until it
-- has read who they are (QuestieDB), then the recipe item. SU.Version() moves when one changed.
-- What a character learned changes while you play: Characters and Knows are kept until any Subscribe callback (the next read
-- asks again), and SU.Stamp() moves then. SU.Parts(spell) (RequiredMaterials, SubComponents; FAL-505) is not dropped per
-- callback, which fires on every bag change: it is kept PARTS_TTL seconds, and dropped when a recipe is learned or
-- SU.Version() moves.
--   SU.Routes() -> { { profession, target, items = { { itemID, need } } } }: the tracked routes' reagents (ShoppingList, FAL-504);
--     SU.RouteHold(itemID) -> need, profession, target: the most units of an item one tracked route needs, or nil.
--     SU.OnRoutes(fn, wanted): fn() once a callback changed what the routes hold (the bag advice regroups); callbacks come with
--     every bag change, so while wanted() is false (wanted is optional) they read nothing.
-- A commodity search's answer (ours, Auctionator's or the AH window's) gives SkillUp the cheapest unit price at which 5 of
-- other sellers' units are listed (ObservePrices, SkillUp 1.24): for this session it wins over Auctionator's quote in
-- SkillUp's routes. A "loading" answer holds the prices until SkillUp's next callback.
local A = FAL
local SU = {}
A.SkillUp = SU

local requirements, levels = {}, {}
local version, pending, subscribedTo = 0, false, nil
local chanceMul, chanceAdd, chanceSpell -- SU.Chance: the estimate, and the spell it was read from (nil: none read yet)
local charsKept, knowsKept, routesKept, dirty, epoch = nil, {}, nil, false, 0
local PARTS_TTL = 300
local partsKept, partsVersion, partsAt = {}, 0, 0
local watch, watchWanted, watchSig -- SU.OnRoutes: the function, its guard, and the holds it last saw
local watchRoutes, call, chanceOf, askRequirement, observe
local heldPrices -- [itemID] = price ObservePrices answered "loading" to: sent again at the next callback

local function apiOf(root)
  local a = root.API
  if type(a) == "table" and a.version == 1 then return a end
end

-- The API table when SkillUp Forever is loaded with API version 1 and Use SkillUp Forever is on (settings.useSkillUp is
-- not false; Settings > Your data > Integrations), else nil.
local function api()
  local root = SkillUpForever
  if type(root) ~= "table" then return nil end
  local db = A.DB.Get()
  if db and db.settings and db.settings.useSkillUp == false then return nil end
  local ok, a = pcall(apiOf, root)
  return ok and a or nil
end

local function sameRequirement(a, b)
  return a and b and a.skill == b.skill and a.source == b.source and a.fee == b.fee and a.recipeItem == b.recipeItem or a == b
end

-- SkillUp answered "loading" to something: when its Subscribe next fires, the answers are real and ours are stale. A kept
-- "trainer" answer is asked again (see the top). The Working Overtime estimate is the player's choice and talent, so each
-- callback reads it again (one RecipeSkill call).
local function onChange()
  dirty = true
  local changed = false
  if pending then
    pending = false
    requirements, levels = {}, {}
    version = version + 1
    changed = true
  else
    local moved = false
    for spell, hit in pairs(requirements) do
      if hit and hit.source == "trainer" then
        local out, keep = askRequirement(spell)
        if keep and not sameRequirement(out, hit) then requirements[spell], moved = out, true end
      end
    end
    if moved then version, changed = version + 1, true end
  end
  if chanceSpell then
    local r = call("RecipeSkill", chanceSpell)
    if type(r) == "table" then
      local m, a = chanceOf(r)
      if m ~= chanceMul or a ~= chanceAdd then chanceMul, chanceAdd, changed = m, a, true end
    end
  end
  if changed and A.Data and A.Data.Changed then A.Data.Changed() end
  if watch then watchRoutes() end
  if heldPrices then
    local p = heldPrices
    heldPrices = nil
    observe(p)
  end
end

-- Once per API table: a failed Subscribe is not retried on every read.
local function subscribe(a)
  if subscribedTo == a then return end
  subscribedTo = a
  pcall(function() local f = a.Subscribe; if type(f) == "function" then f(onChange) end end)
end

local function invoke(a, name, ...)
  local f = a[name]
  if type(f) ~= "function" then return nil, "missing" end
  return f(...)
end

-- name(...) of the API: the first answer, or nil and why ("loading", "none", "missing", "error").
function call(name, ...)
  local a = api()
  if not a then return nil, "missing" end
  subscribe(a)
  local ok, r, why = pcall(invoke, a, name, ...)
  if not ok then return nil, "error" end
  if r == nil and why == "loading" then pending = true end
  return r, why
end

local function num(v) return type(v) == "number" and v == v and v < math.huge and v or nil end

-- The Working Overtime estimate in a RecipeSkill answer (FAL-661): mul = chanceMultiplier (minor 18+: a yellow or green
-- chance x it; 1 or more), else add = the legacy chanceBonus (older SkillUp: percentage points added, 0 to 100) as a share;
-- 1 and 0 when neither is usable, and when the player keeps the estimate off (SkillUp's 1 and 0).
function chanceOf(r)
  local m = num(r.chanceMultiplier)
  if m and m >= 1 then return m, 0 end
  local b = num(r.chanceBonus)
  if b and b >= 0 and b <= 100 then return 1, b / 100 end
  return 1, 0
end

-- True when SkillUp Forever's API (version 1) is there; it may still be loading.
function SU.Available() return api() ~= nil end

-- Moves when SkillUp's answers changed under us (it finished loading): the stamp of caches built from them.
function SU.Version() return version end

-- One RecipeRequirement answer as SU.Requirement gives it (false: no requirement), and whether to keep it (not while
-- SkillUp is loading, missing or failed).
function askRequirement(spell)
  local r, why = call("RecipeRequirement", spell)
  if r == nil and why == "loading" then return nil, false end
  local out = false
  local skill = type(r) == "table" and num(r.skill)
  if skill and skill >= 1 and (r.source == "trainer" or r.source == "item") then
    local fee = r.source == "trainer" and num(r.trainerFee)
    out = { skill = math.floor(skill), source = r.source, fee = fee and fee > 0 and math.floor(fee) or nil,
      recipeItem = r.source == "item" and num(r.recipeItem) or nil }
  end
  return out, r ~= nil or why == "none"
end

-- The learn requirement of a recipe spell: { skill (whole, 1 or more), source ("trainer" or "item"), fee (copper, above 0,
-- a trainer's price only), recipeItem }, or nil (no SkillUp, loading, unknown recipe, a bad answer).
function SU.Requirement(spell)
  if type(spell) ~= "number" then return nil end
  local hit = requirements[spell]
  if hit ~= nil then return hit or nil end
  local out, keep = askRequirement(spell)
  if keep then requirements[spell] = out end
  return out or nil
end

-- The skill-up thresholds of a recipe spell: { orange (the skill it is learned at, when it has one), yellow, green, grey }
-- cleaned by LevelUp.CleanThresholds (yellow below grey), or nil.
function SU.Levels(spell)
  if type(spell) ~= "number" then return nil end
  local hit = levels[spell]
  if hit ~= nil then return hit or nil end
  local r, why = call("RecipeSkill", spell)
  if r == nil and why == "loading" then return nil end
  local out = false
  if type(r) == "table" then
    out = A.LevelUp.CleanThresholds({ orange = num(r.orange), yellow = num(r.yellow), green = num(r.green), grey = num(r.grey) }) or false
    chanceMul, chanceAdd = chanceOf(r)
    chanceSpell = spell
  end
  if r ~= nil or why == "none" then levels[spell] = out end
  return out or nil
end

-- SkillUp's Working Overtime estimate (FAL-661), the player's (one for every recipe): mul (a yellow or green skill-up chance
-- x it) and add (a share added to it, from an older SkillUp), both to cap at 1; orange and grey are not touched. Read from
-- spell's RecipeSkill answer (SU.Levels) until one answer gave it, then kept, and read again at each SkillUp callback. nil
-- when no answer gave it (no SkillUp, Use SkillUp Forever off, loading, no recipe it knows asked yet).
function SU.Chance(spell)
  if not chanceSpell then SU.Levels(spell) end
  if chanceSpell then return chanceMul, chanceAdd end
end

local function stale() -- a callback came: what a character learned is asked again
  if dirty then
    charsKept, knowsKept, routesKept, dirty = nil, {}, nil, false
    epoch = epoch + 1
  end
end

-- Moves when what SkillUp says about learned recipes may have changed: the stamp of caches built from SU.Characters/Knows.
function SU.Stamp() stale(); return epoch end

-- The characters SkillUp saved (strings, its key form), or nil (no SkillUp, loading, a bad answer).
function SU.Characters()
  stale()
  if charsKept then return charsKept end
  local r, why = call("Characters")
  if r == nil and why == "loading" then return nil end
  local out = {}
  if type(r) == "table" then
    for _, k in ipairs(r) do if type(k) == "string" and k ~= "" then out[#out + 1] = k end end
  end
  if why ~= "missing" then charsKept = out end
  return out
end

-- true when SkillUp saved the spell as learned by that character (a key from SU.Characters); false when it did not, does not
-- know the spell or the key, or answered something else; nil while it is loading (asked again).
function SU.Knows(key, spell)
  if type(key) ~= "string" or type(spell) ~= "number" then return nil end
  stale()
  local own = knowsKept[key]
  if own and own[spell] ~= nil then return own[spell] end
  local r, why = call("Knows", key, spell)
  if r == nil and why == "loading" then return nil end
  if not own then own = {}; knowsKept[key] = own end
  own[spell] = r == true
  return own[spell]
end

-- A recipe's inputs once its known, cheaper sub-crafts are expanded (FAL-505), for one craft: { materials = { { itemID,
-- count } } (the raw inputs), subs = { { recipeID, itemID, crafts, made } } (the sub-crafts it expands) }, or nil: no
-- SkillUp, loading, an unknown recipe, no sub-craft in the answer, or a row that is no whole count. Kept PARTS_TTL seconds,
-- until a recipe is learned, or until SU.Version() moves. The sub-crafts that count are the current character's known ones
-- (RequiredMaterials has no character argument).
function SU.Parts(spell)
  if type(spell) ~= "number" then return nil end
  stale()
  local now = time()
  if partsVersion ~= version or now - partsAt > PARTS_TTL or now < partsAt then partsKept, partsVersion, partsAt = {}, version, now end
  local hit = partsKept[spell]
  if hit ~= nil then return hit or nil end
  local subs, why = call("SubComponents", spell, 1) -- no sub-craft: RequiredMaterials adds nothing to ask
  if subs == nil and why == "loading" then return nil end
  local mats, why2 = nil, nil
  if type(subs) == "table" and #subs > 0 then
    mats, why2 = call("RequiredMaterials", spell, 1)
    if mats == nil and why2 == "loading" then return nil end
  end
  local out = false
  if type(mats) == "table" and type(subs) == "table" and #subs > 0 and #mats > 0 then
    local m, sb = {}, {}
    for _, r in ipairs(mats) do
      local id, n = type(r) == "table" and num(r.itemID), type(r) == "table" and num(r.count)
      if id and n and n >= 1 and n % 1 == 0 then m[#m + 1] = { itemID = id, count = n } else m = nil; break end
    end
    if m then
      for _, r in ipairs(subs) do
        local rid, id, c, made = type(r) == "table" and num(r.recipeID), type(r) == "table" and num(r.itemID),
          type(r) == "table" and num(r.crafts), type(r) == "table" and num(r.made)
        if rid and id and c and c >= 1 and made and made >= 1 then sb[#sb + 1] = { recipeID = rid, itemID = id, crafts = c, made = made } else sb = nil; break end
      end
    end
    if m and sb then out = { materials = m, subs = sb } end
  end
  partsKept[spell] = out
  return out or nil
end

-- The tracked routes' reagents: { { profession (string), target (number), items = { { itemID, need } } } }, empty when no
-- route is tracked, SkillUp is missing or still loading, or the answer is bad (rows that are not whole counts are dropped).
-- Kept until a callback: the callback fires on bag changes too, so the next read asks again.
function SU.Routes()
  stale()
  if routesKept then return routesKept end
  local r, why = call("ShoppingList")
  local out = {}
  if type(r) == "table" then
    for _, route in ipairs(r) do
      local prof, target = type(route) == "table" and route.profession, type(route) == "table" and num(route.target)
      if type(prof) == "string" and prof ~= "" and target and type(route.items) == "table" then
        local items = {}
        for _, it in ipairs(route.items) do
          local id, need = type(it) == "table" and num(it.itemID), type(it) == "table" and num(it.need)
          if id and need and need >= 1 and need % 1 == 0 then items[#items + 1] = { itemID = id, need = need } end
        end
        if #items > 0 then out[#out + 1] = { profession = prof, target = target, items = items } end
      end
    end
  end
  if why ~= "missing" and why ~= "loading" then routesKept = out end
  return out
end

-- The most units of the item one tracked route needs (routes are followed one at a time, so not summed), with that route's
-- profession and target; nil when no tracked route needs it. A route's first listed (professions sort by name) wins a tie.
function SU.RouteHold(itemID)
  local best, prof, target
  for _, route in ipairs(SU.Routes()) do
    for _, it in ipairs(route.items) do
      if it.itemID == itemID and (not best or it.need > best) then best, prof, target = it.need, route.profession, route.target end
    end
  end
  return best, prof, target
end

local function holdSignature()
  local parts = {}
  for _, route in ipairs(SU.Routes()) do
    for _, it in ipairs(route.items) do parts[#parts + 1] = it.itemID .. ":" .. it.need .. ":" .. route.profession .. ":" .. route.target end
  end
  table.sort(parts)
  return table.concat(parts, ";")
end

function watchRoutes()
  if watchWanted and not watchWanted() then return end -- nobody to tell: no ShoppingList read per bag change
  local sig = holdSignature()
  if sig == watchSig then return end
  watchSig = sig
  pcall(watch)
end

-- fn() runs when a SkillUp callback changed which items the tracked routes hold (not on every bag change).
function SU.OnRoutes(fn, wanted)
  watch, watchWanted = fn, wanted
  watchSig = holdSignature()
end

-- Forget what is kept (tests; and a profile change would call it).
function SU.Reset()
  requirements, levels, pending, heldPrices = {}, {}, false, nil
  chanceMul, chanceAdd, chanceSpell = nil, nil, nil
  charsKept, knowsKept, routesKept, dirty = nil, {}, nil, false
  partsKept, partsVersion, partsAt = {}, 0, 0
  watchSig = nil
  version, epoch = version + 1, epoch + 1
end

A.Events.Register("PLAYER_LOGIN", function()
  local a = api()
  if a then subscribe(a) end
  SU.OnRoutes(function()
    local SA = A.SellAdvisor
    if SA and SA.Regroup then SA.Regroup(A.DB.Get()) end
  end, function()
    local SA = A.SellAdvisor -- no bag list built yet (state.result): nothing to regroup; the pass that builds it reads the routes
    return SA ~= nil and SA.state ~= nil and SA.state.result ~= nil
  end)
end)

-- A recipe learned: the sub-crafts SkillUp counts as known may have changed.
local function onLearned() partsKept = {} end
A.Events.Register("NEW_RECIPE_LEARNED", onLearned)
A.Events.Register("LEARNED_SPELL_IN_TAB", onLearned)

-- Live AH prices to SkillUp's routes (see the top). Item searches send nothing: their listings differ by item level and
-- suffix, and SkillUp keeps one price an item.
local OBSERVE_ROWS = 50 -- listings read per answer
local OBSERVE_MIN = 5 -- units: the price sent is the cheapest at which this many of other sellers' units are listed
local units, avail = {}, {} -- reused per answer: unit price and other sellers' units of each listing read

-- ObservePrices(prices) on its own path: a "loading" answer holds the prices for the next callback and never sets pending
-- (that drops the static answers, and a price says nothing about them).
function observe(prices)
  local a = api()
  if not a then return end
  subscribe(a)
  local ok, r, why = pcall(invoke, a, "ObservePrices", "ForeverAuctionatorLedger", prices)
  if ok and r == nil and why == "loading" then
    heldPrices = heldPrices or {}
    for id, p in pairs(prices) do heldPrices[id] = p end
  end
end

-- The cheapest unit price at which OBSERVE_MIN of other sellers' units are listed, among the first OBSERVE_ROWS listings
-- (in price order): one bait listing of a unit or two never sets the price. None when fewer are listed.
A.Events.Register("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
  if type(itemID) ~= "number" or not api() then return end
  local AS = A.AHSearch
  local ok, n = AS.Call("GetNumCommoditySearchResults", itemID)
  local k = 0
  for i = 1, math.min(ok and tonumber(n) or 0, OBSERVE_ROWS) do
    local okr, r = AS.Call("GetCommoditySearchResultInfo", itemID, i)
    local unit = okr and type(r) == "table" and num(r.unitPrice)
    local left = unit and unit > 0 and (tonumber(r.quantity) or 0) - (tonumber(r.numOwnerItems) or 0)
    if left and left > 0 then
      k = k + 1
      local j = k -- insertion by price: the client lists cheapest first, so this rarely moves anything
      while j > 1 and units[j - 1] > unit do units[j], avail[j] = units[j - 1], avail[j - 1]; j = j - 1 end
      units[j], avail[j] = unit, left
    end
  end
  local got = 0
  for i = 1, k do
    got = got + avail[i]
    if got >= OBSERVE_MIN then observe({ [itemID] = units[i] }); return end
  end
end)

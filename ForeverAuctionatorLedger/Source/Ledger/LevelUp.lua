-- Level up planner (AHL-65): from the current profession skill to a target, the recipe to craft for each
-- skill point, what it costs and what the crafted items are worth to you. Pure Lua (offline tests) apart
-- from PushList, which puts the reagents on an Auctionator list through the adapter.
--
-- Skill-up data, recorded by Recorder/Recipes.lua while the profession window is open, lives in the
-- recipe cache (AHLEDGER_DB.recipes[recipeID], see Ledger/Crafting.lua) and, for an enchant (no product, so not in the
-- recipe cache), in AHLEDGER_DB.enchants[spellID] (Ledger/Services.lua); LU.Recipes gives the planner both:
--   d  = { orange = { lo, hi }, yellow = { lo, hi }, green = ..., grey = ... }: the skill levels at which
--        the recipe was seen with that colour (lowest, highest)
--   th = { orange, yellow, green, grey }: numeric thresholds, when the client exposes them
--   su = skill points one orange craft gives (only stored when above 1)
--   cd = true: the recipe has a cooldown (transmutes); never planned, nor any cooldown craft Ledger/Cooldowns.lua knows
-- The last seen skill per character and profession: AHLEDGER_DB.profSkill[char][profession] = { cur, max, t, kb }
-- (kb = true once a whole recipe scan of that window marked its recipes with the character, Crafting.Knower).
--
-- Expected skill points per craft: orange 1, yellow 0.75, green 0.25, grey 0; with thresholds the standard
-- formula (grey - skill) / (grey - yellow), 1 below yellow and 0 from grey. Without thresholds a recipe keeps
-- the colour of its last observation below the skill (or the first above) until the next observation; such
-- steps are marked as estimates. With SkillUp Forever's Working Overtime estimate on (SU.Chance, FAL-661) a yellow or
-- green chance is multiplied by its factor (an older SkillUp: its bonus added), capped at 1.
-- Cost of a craft (gross) = reagents at your cost basis, else market value; the product of a cooldown craft (FAL-562) at what
-- you paid for it (no "crafted" cost basis), else market value. Resale credit (FAL-561) = the product's market value
-- x LU.AH_HAIRCUT (prices may drop before yours sell) after the AH cut, for at most LU.SHARE_OF_WEEK of the units the AH
-- takes a week, over the whole plan; units above that count at the vendor sell price (0 without one). Without volume data:
-- that AH value x your own sell chance (0 when you have never posted it). A product the sell verdict (SellAdvisor.Evaluate,
-- the Bags and tooltip one) sends to a vendor goes there whole, at the vendor price (FAL-606). An enchant makes no item: no
-- credit (FAL-572).
-- Net = gross - credit.
-- Each skill point takes the recipe with the lowest expected net cost per point; consecutive points on the
-- same recipe make one step.
local A = FAL
local L = A.L
local LU = {}
A.LevelUp = LU

LU.LIST_NAME = A.ListNames.LEVEL_UP
LU.COLOURS = { "orange", "yellow", "green", "grey" }
LU.SKILL_UPS = { orange = 1, yellow = 0.75, green = 0.25, grey = 0 }
-- The trainer caps, and the rank a trainer teaches at each to raise it (FAL-618): Apprentice stops at 75, Journeyman at
-- 150, Expert at 225, Artisan at 300.
LU.CAPS = { 75, 150, 225, 300 }
LU.RANKS = { [75] = L["Journeyman"], [150] = L["Expert"], [225] = L["Artisan"] }

-- "train Journeyman at 75" (the rank a trainer teaches at that cap), or "train at 75" for a cap with no known rank.
function LU.TrainText(skill)
  local rank = LU.RANKS[skill]
  return rank and L["train %s at %d"]:format(rank, skill) or L["train at %d"]:format(skill)
end

-- The skills of a plan's train list (R.train) as "75, 150, 225".
function LU.TrainList(train)
  local parts = {}
  for i, s in ipairs(train or {}) do parts[i] = tostring(s) end
  return table.concat(parts, ", ")
end

local RANK = { orange = 1, yellow = 2, green = 3, grey = 4 }
-- Resale (FAL-561): the AH price counts at 80% (prices may drop before your units sell), and the plan sells at most a
-- quarter of the units the AH takes in a week of each product; the rest go to a vendor.
LU.AH_HAIRCUT = 0.8
LU.SHARE_OF_WEEK = 0.25

-- Field names a client may use for numeric thresholds in a recipe info table (the SkillLineAbility
-- columns, then plain names). The probe topic "tradeskill" dumps the real keys.
LU.THRESHOLD_FIELDS = {
  orange = { "minSkillLineRank", "skillOrange", "orange" },
  yellow = { "trivialSkillLineRankLow", "skillYellow", "yellow" },
  green = { "skillGreen", "green" },
  grey = { "trivialSkillLineRankHigh", "skillGrey", "grey", "gray" },
}

local function skillNum(v)
  v = tonumber(v)
  if v and v == v and v >= 0 and v < 10000 then return math.floor(v) end
end

-- ## Capture --------------------------------------------------------------------------------------------

local BY_TYPE = { optimal = "orange", medium = "yellow", easy = "green", trivial = "grey" }
local BY_ENUM = { [0] = "orange", [1] = "yellow", [2] = "green", [3] = "grey" }

-- Colour from what the client returns: a classic skillType ("optimal", "medium", "easy", "trivial"), an
-- Enum.TradeskillRelativeDifficulty value, or a colour name. nil for anything else ("header", "difficult").
function LU.Colour(v)
  if type(v) == "string" then
    v = v:lower()
    return BY_TYPE[v] or (RANK[v] and v) or (v == "gray" and "grey") or nil
  end
  if type(v) == "number" then
    local E = Enum and Enum.TradeskillRelativeDifficulty
    if type(E) == "table" and E.Optimal ~= nil then
      if v == E.Optimal then return "orange" elseif v == E.Medium then return "yellow"
      elseif v == E.Easy then return "green" elseif v == E.Trivial then return "grey" end
      return nil
    end
    return BY_ENUM[v]
  end
end

-- Record that rec shows `colour` at `skill`. Colours only get easier as skill rises, so ranges of other
-- colours that contradict the observation are trimmed. Returns true when stored.
function LU.Observe(rec, skill, colour)
  skill = skillNum(skill)
  local k = RANK[colour]
  if type(rec) ~= "table" or not skill or not k then return false end
  local d = type(rec.d) == "table" and rec.d or {}
  for c, r in pairs(d) do
    local j = RANK[c]
    if not j or type(r) ~= "table" or type(r[1]) ~= "number" or type(r[2]) ~= "number" then
      d[c] = nil
    elseif j < k and r[2] >= skill then -- a harder colour seen at or above this skill
      if r[1] >= skill then d[c] = nil else r[2] = skill - 1 end
    elseif j > k and r[1] <= skill then -- an easier colour seen at or below this skill
      if r[2] <= skill then d[c] = nil else r[1] = skill + 1 end
    end
  end
  local r = d[colour]
  if r then r[1], r[2] = math.min(r[1], skill), math.max(r[2], skill) else d[colour] = { skill, skill } end
  rec.d = d
  return true
end

-- Thresholds table { orange, yellow, green, grey } cleaned: yellow and grey required, yellow < grey; green
-- defaults to their midpoint (the classic rule); orange is dropped when above yellow. nil when unusable.
function LU.CleanThresholds(t)
  if type(t) ~= "table" then return nil end
  local y, gr = skillNum(t.yellow), skillNum(t.grey)
  if not (y and gr and y < gr) then return nil end
  local g = skillNum(t.green)
  if not (g and g >= y and g <= gr) then g = math.floor((y + gr) / 2) end
  local o = skillNum(t.orange)
  if o and o > y then o = nil end
  return { orange = o, yellow = y, green = g, grey = gr }
end

-- Numeric thresholds from a recipe info table (LU.THRESHOLD_FIELDS), or nil.
function LU.ReadThresholds(info)
  if type(info) ~= "table" then return nil end
  local t = {}
  for c, names in pairs(LU.THRESHOLD_FIELDS) do
    for _, n in ipairs(names) do
      local v = skillNum(info[n])
      if v then t[c] = v; break end
    end
  end
  return LU.CleanThresholds(t)
end

-- Store what one recipe info table (C_TradeSkillUI.GetRecipeInfo shape, or { skillType } from the classic
-- GetTradeSkillInfo) says at `skill`: colour, thresholds, skill points per orange craft. cooldown: true when
-- the client reports a cooldown for the recipe. Returns the colour seen, or nil.
function LU.Capture(rec, info, skill, cooldown)
  if type(rec) ~= "table" then return nil end
  if cooldown then rec.cd = true end
  if type(info) ~= "table" then return nil end
  local colour = LU.Colour(info.relativeDifficulty) or LU.Colour(info.difficulty) or LU.Colour(info.skillType)
  if colour then LU.Observe(rec, skill, colour) end
  local th = LU.ReadThresholds(info)
  if th then rec.th = th end
  local su = tonumber(info.numSkillUps)
  if colour == "orange" and su and su >= 1 and su <= 10 then rec.su = su > 1 and math.floor(su) or nil end
  return colour
end

-- Last seen skill of a character's profession (a scan's kb mark stays).
function LU.RecordSkill(db, char, prof, cur, max, now)
  cur = skillNum(cur)
  if type(char) ~= "string" or type(prof) ~= "string" or not cur then return false end
  if type(db.profSkill) ~= "table" then db.profSkill = {} end
  local c = db.profSkill[char]
  if type(c) ~= "table" then c = {}; db.profSkill[char] = c end
  local old = c[prof]
  c[prof] = { cur = cur, max = skillNum(max), t = now or time(), kb = type(old) == "table" and old.kb or nil }
  return true
end

-- After a whole recipe scan: char's recipes of prof all carry kb[char], so the rest are not char's.
function LU.MarkScanned(db, char, prof)
  local c = type(db.profSkill) == "table" and db.profSkill[char]
  local e = type(c) == "table" and c[prof]
  if type(e) == "table" then e.kb = true end
end

-- The character's profession seen last (prof given: that one): prof, { cur, max, t } or nil.
function LU.Skill(db, char, prof)
  local c = type(db.profSkill) == "table" and db.profSkill[char]
  if type(c) ~= "table" then return nil end
  if prof then
    local e = c[prof]
    if type(e) == "table" and skillNum(e.cur) then return prof, e end
    return nil
  end
  local best, bestE
  for p, e in pairs(c) do
    if type(p) == "string" and type(e) == "table" and skillNum(e.cur)
      and (not bestE or (tonumber(e.t) or 0) > (tonumber(bestE.t) or 0) or ((e.t or 0) == (bestE.t or 0) and p < best)) then
      best, bestE = p, e
    end
  end
  return best, bestE
end

-- ## Skill-ups ------------------------------------------------------------------------------------------

-- Colour of rec at skill s and whether it is an estimate (not observed at s and no thresholds), or nil. th: rec.th
-- already cleaned (LU.CleanThresholds), or false for a recipe without usable ones: the planner asks per skill point and
-- cleans each recipe's once.
function LU.ColourAt(rec, s, th)
  if th == nil then th = LU.CleanThresholds(rec.th) end
  if th then
    if s >= th.grey then return "grey", false end
    if s >= th.green then return "green", false end
    if s >= th.yellow then return "yellow", false end
    return "orange", false
  end
  if type(rec.d) ~= "table" then return nil end
  local below, belowHi, above, aboveLo
  for c, r in pairs(rec.d) do
    if RANK[c] and type(r) == "table" and type(r[1]) == "number" and type(r[2]) == "number" then
      if s >= r[1] and s <= r[2] then return c, false end
      if r[2] < s and (not belowHi or r[2] > belowHi) then below, belowHi = c, r[2] end
      if r[1] > s and (not aboveLo or r[1] < aboveLo) then above, aboveLo = c, r[1] end
    end
  end
  if below then return below, true end
  if above then return above, true end
end

-- Expected skill points of one craft at skill s: points, colour, estimate; nil without colour data. th: as LU.ColourAt.
-- mul and add (optional): SkillUp's Working Overtime estimate (SU.Chance, FAL-661), a yellow or green chance x mul + add,
-- capped at 1; orange and grey are not touched.
function LU.SkillUps(rec, s, th, mul, add)
  if th == nil then th = LU.CleanThresholds(rec.th) end
  local colour, est = LU.ColourAt(rec, s, th)
  if not colour then return nil end
  local p
  if th then
    if s < th.yellow then p = 1 elseif s >= th.grey then p = 0 else p = (th.grey - s) / (th.grey - th.yellow) end
  else
    p = LU.SKILL_UPS[colour]
  end
  if (mul or add) and (colour == "yellow" or colour == "green") then p = math.min(1, p * (mul or 1) + (add or 0)) end
  local su = tonumber(rec.su)
  if colour == "orange" and su and su > 1 then p = p * su end
  return p, colour, est
end

-- Cooldown crafts are never planned: one craft a day cannot level a profession. A recipe is one when it carries the cd flag,
-- its name starts with "Transmute", or its id (the recipe spell) is a cooldown craft to Ledger/Cooldowns.lua (CD.IsCraft:
-- the transmutes, Mooncloth, any spell the client gives a cooldown; FAL-562).
function LU.OnCooldown(rec, id)
  if rec.cd == true or (type(rec.n) == "string" and rec.n:find("^Transmute") ~= nil) then return true end
  return A.Cooldowns ~= nil and A.Cooldowns.IsCraft(id)
end

-- ## Costs ----------------------------------------------------------------------------------------------

local function price(fn, id, allowZero, bought)
  if not fn or id == nil then return nil end
  local ok, p = pcall(fn, id, bought)
  if ok and type(p) == "number" and p == p and (p > 0 or (allowZero and p == 0)) then return p end
end

-- One craft: { gross, credit, net, fromCost (reagents priced at your cost basis), market, chance, q (units made), unitAH
-- (one unit's AH credit: market x LU.AH_HAIRCUT after the cut), cap (units of the product the whole plan may count at the AH:
-- LU.SHARE_OF_WEEK of a week's volume; 0 when the sell verdict says vendor; nil without volume data), vendor (one unit's
-- vendor price, when cap) }, or nil when a reagent has no price. credit is the craft's before the cap: q x the vendor price
-- when the verdict says vendor, else q x unitAH with volume data, else q x unitAH x your own sell chance (0 without one);
-- LU.Plan applies the cap. A recipe with no product (rec.o nil: an enchant) has no market and no
-- credit: net = gross. src: { costOf(id, bought) (bought = true: only a cost you paid, no
-- "crafted" one), marketOf(id), chanceOf(id) (own sell chance 0..1 or nil), volumeOf(id) (units the AH takes a week, or
-- nil), vendorOf(id) (vendor sell price or nil), verdictOf(id) (the sell verdict of one unit: { best, net } or nil), cut,
-- bought (itemID -> true: reagents asked with bought, the products of cooldown crafts) }.
function LU.CraftValue(rec, src)
  local gross, fromCost = 0, 0
  local bought = src.bought
  for _, e in ipairs(rec.r or {}) do
    local p = price(src.costOf, e[1], true, bought and bought[e[1]] or nil)
    if p then fromCost = fromCost + 1 else p = price(src.marketOf, e[1]) end
    if not p then return nil end
    gross = gross + p * e[2]
  end
  gross = math.floor(gross + 0.5)
  local q = tonumber(rec.q) or 1
  local market = price(src.marketOf, rec.o)
  local chance = price(src.chanceOf, rec.o)
  local week = price(src.volumeOf, rec.o)
  local unitAH = market and market * LU.AH_HAIRCUT * (1 - (src.cut or A.Util.Cut())) or 0
  local verdict
  if src.verdictOf and rec.o ~= nil then
    local ok, r = pcall(src.verdictOf, rec.o)
    verdict = ok and type(r) == "table" and r or nil
  end
  local credit, cap, vendor = 0, nil, 0
  if verdict and verdict.best == "vendor" and (verdict.net or 0) > 0 then
    -- the sell verdict sends it to a vendor: every unit goes there, no AH share (FAL-606)
    cap, vendor = 0, verdict.net
    credit = math.floor(vendor * q + 0.5)
  elseif market and week then
    cap = math.floor(week * LU.SHARE_OF_WEEK)
    credit = math.floor(unitAH * q + 0.5)
    vendor = price(src.vendorOf, rec.o) or 0
  elseif market and chance then
    credit = math.floor(unitAH * q * math.min(chance, 1) + 0.5)
  end
  return { gross = gross, credit = credit, net = gross - credit, fromCost = fromCost, market = market, chance = chance,
    q = q, unitAH = unitAH, cap = cap, vendor = vendor }
end

-- The real sources: cost basis (asked with bought: none from your crafts), market value (Auctionator through
-- Market.FairPrice), own sell chance (none for items you have never posted), units the AH takes a week (DealMath.Demand of
-- the market's pace and yours, x 7; nil without data), vendor sell price, the sell verdict of one unit (the Bags and
-- tooltip one: SellAdvisor.Evaluate), the faction AH cut. Each answer is read once per item for the life of the table, so
-- one set serves every plan of a page refresh (FAL-608: a plan that learns recipes runs the planner several times).
function LU.Sources(db, now)
  now = now or time()
  local own = {} -- SellChance per item, read once for the chance and the pace
  local function ownOf(id)
    local r = own[id]
    if r == nil then
      r = A.SellChance.Chance(id, { db = db, now = now })
      r = r and r.confidence ~= "inferred" and r or false
      own[id] = r
    end
    return r or nil
  end
  local verdicts, ctx = {}, nil -- SellAdvisor.Evaluate per item, from one context
  local memo = { cost = {}, bought = {}, market = {}, volume = {}, vendor = {} }
  local function once(t, id, fn)
    local v = t[id]
    if v == nil then
      v = fn(id)
      if v == nil then v = false end
      t[id] = v
    end
    if v == false then return nil end
    return v
  end
  local function basis(id) return (A.Cost.Basis(db, { itemID = id })) end
  local function basisBought(id)
    local c, how = A.Cost.Basis(db, { itemID = id })
    if how == "crafted" then return nil end
    return c
  end
  local function market(id) return A.Market.FairPrice(id, now) end
  local function volume(id)
    local DM, r = A.DealMath, ownOf(id)
    local ok, q = pcall(DM.Quality, id, now)
    local d = DM.Demand(ok and q or nil, r and (r.sold or 0) / A.SellChance.WINDOW_DAYS)
    return d and d * 7
  end
  local function vendor(id) return A.History.VendorPrice(id) end
  return {
    costOf = function(id, bought)
      if bought then return once(memo.bought, id, basisBought) end
      return once(memo.cost, id, basis)
    end,
    marketOf = function(id) return once(memo.market, id, market) end,
    chanceOf = function(id)
      local r = ownOf(id)
      return r and r.chance
    end,
    volumeOf = function(id) return once(memo.volume, id, volume) end,
    vendorOf = function(id) return once(memo.vendor, id, vendor) end,
    verdictOf = function(id)
      local r = verdicts[id]
      if r == nil then
        ctx = ctx or A.SellAdvisor.Context(db, now)
        r = A.SellAdvisor.Evaluate({ itemID = id }, ctx) or false
        verdicts[id] = r
      end
      return r or nil
    end,
    cut = A.Util.Cut(),
  }
end

-- ## Plan -----------------------------------------------------------------------------------------------

-- The recipes the planner reads by default: the recipe cache (Crafting.AllRecipes) and the enchants the Enchanting window
-- showed (db.enchants, Ledger/Services.lua: no product, so the cache skips them; FAL-572), keyed by spell id; a recipe id
-- in both is the cache's. An enchant kept before it carried its profession counts as Enchanting by the client's name.
-- A fresh table; the recipes inside are the stored ones, do not change them.
function LU.Recipes(db)
  local all = A.Crafting.AllRecipes(db)
  local enchanting
  for id, e in pairs(type(db.enchants) == "table" and db.enchants or {}) do
    if all[id] == nil and type(e) == "table" and type(e.r) == "table" and #e.r > 0 then
      if e.p == nil then enchanting = enchanting or LU.ClientName("Enchanting") end
      all[id] = e.p and e or { n = e.n, r = e.r, kb = e.kb, p = enchanting, d = e.d, th = e.th, su = e.su }
    end
  end
  return all
end

-- A stamp of what LU.Recipes reads, for the memos built over it (RecipeSources RS.Climbs): it moves when the recipe cache
-- gains a recipe, or an enchant is kept or gains skill-up data (a colour, thresholds), which the recipe count misses.
function LU.RecipesStamp(db)
  local n = 0
  for _, e in pairs(type(db.enchants) == "table" and db.enchants or {}) do
    n = n + 1
    if type(e) == "table" then
      if type(e.d) == "table" then for _ in pairs(e.d) do n = n + 1 end end
      if type(e.th) == "table" then n = n + 1 end
    end
  end
  return A.Crafting.Count(db) .. ":" .. n
end

-- A recipe's name for a step: its own, else its product's, else the recipe spell's (an enchant from the trainer data has
-- neither name nor product), else "Recipe <id>".
function LU.RecipeName(id, rec)
  return rec.n or (type(rec.o) == "number" and A.Market.NameOf(rec.o)) or A.Util.SpellName(id) or L["Recipe %s"]:format(tostring(id))
end

local function heldMap(db, now)
  if A.Inventory and A.Inventory.Holdings then
    local ok, inv = pcall(A.Inventory.Holdings, db, now)
    if ok and type(inv) == "table" then return inv end
  end
  return {}
end

-- The resale credit of n units of a product when `used` units of it already count at the AH (FAL-561): up to v.cap at
-- v.unitAH, the rest at v.vendor; without a cap, v.credit per craft.
local function unitsCredit(v, n, used)
  if not v.cap then return v.credit * n / v.q end
  local ah = math.max(0, math.min(n, v.cap - used))
  return ah * v.unitAH + (n - ah) * v.vendor
end

-- A step's credit for `crafts` whole crafts, after the units of its product the earlier steps used (copper).
local function stepCredit(st, crafts, used)
  local v = st.perCraft
  if not v.cap then return crafts * v.credit end
  return math.floor(unitsCredit(v, crafts * v.q, used[st.itemID] or 0) + 0.5)
end

-- Closes a step at `crafts` whole crafts: adds its units to used and returns its net without the recipe fee.
local function closeStep(st, crafts, used)
  local credit = stepCredit(st, crafts, used)
  if st.perCraft.cap and st.itemID then used[st.itemID] = (used[st.itemID] or 0) + crafts * st.perCraft.q end
  return crafts * st.perCraft.gross - credit
end

-- A recipe may carry lo (the lowest skill it can be crafted at, e.g. the skill a trainer teaches it at) and loEst (true:
-- lo is an estimate); the plan never uses it below lo, and a step on it counts as an estimate. Cached recipes have neither.
-- It may also carry fee (copper, what learning the recipe costs: FAL-608): the plan pays it once, with the recipe's
-- first step, and it is part of that step's gross, so of the net (curve.fee[s] is the fees paid on the way to s). The choice
-- of the recipe for a skill point looks at the craft only, not at the fee.
-- opts: { prof (profession name; nil = every recipe), current, target, max (trainer cap: FAL-618, the plan goes past it to
-- the target and marks where to train), recipes (default
-- Crafting.AllRecipes), held (itemID -> units; default bags, bank and mail of every character), now,
-- costOf, marketOf, chanceOf, volumeOf, vendorOf, verdictOf, cut (default LU.Sources), curve (a table: Plan fills curve.net[s] with the net cost of
-- the climb from `current` to each skill s it reaches, curve.est[s] whether that climb has an estimate step and curve.fee[s]
-- the recipe fees in it, so one plan to the highest target prices every lower one: the same net as a plan to s),
-- kept (FAL-568: a saved route, { { id, from, to } } by from: at each skill a kept step covers, its recipe is crafted
-- whatever is cheaper, as long as it is a candidate that still gives skill-ups there; at the first that is not, that
-- kept step and all later ones are let go and R.dropped says why) }.
-- Returns { prof, from, to (skill the plan reaches), target, cap (max), train (FAL-618: the skills the route trains the next
--   rank at, in order: the cap, then each later rank's cap the route reaches; a step starts at each, st.train = that skill),
--   reached (already at the target), stuckAt (no recipe gives skill-ups there), why ("no skill", "no recipes"),
--   steps = { { recipeID, name, itemID, colour (at the step's start), from, to, crafts, gross (reagents and the recipe's fee),
--     credit, net, fee (the recipe's, on its first step), perCraft (CraftValue), estimate, kept (on a kept step), train, r (the
--     recipe's reagents per craft, the stored table: do not change it), ahUnits and vendorUnits (units of the product the
--     credit counts at the AH and at a vendor; nil without a volume cap), chanceFrom and chanceTo (the skill-up chance of a
--     craft, 0..1, at the step's first and last point: FAL-661) } }, gross,
--   credit, net, fees, estimate, kept (steps kept), dropped = { index (into opts.kept), at (skill), name, why ("grey": no
--   skill-ups there, "unusable": no colours, no price or a cooldown, "unknown": not among the recipes) } or nil,
--   reagents = { { itemID, want, held, need } } by id (every reagent), buy = the ones with need > 0,
--   skipped = { cooldown, noColour, noPrice } (recipe counts) }.
function LU.Plan(db, opts)
  opts = opts or {}
  local now = opts.now or time()
  local R = { prof = opts.prof, target = skillNum(opts.target), steps = {}, gross = 0, credit = 0, net = 0, fees = 0,
    reagents = {}, buy = {}, estimate = false, kept = 0, train = {}, skipped = { cooldown = 0, noColour = 0, noPrice = 0 } }
  local s = skillNum(opts.current)
  R.from, R.to = s, s
  if not (s and R.target) then R.why = "no skill"; return R end
  R.target = math.min(R.target, LU.CAPS[#LU.CAPS]) -- no skill past the last cap: a typed 350 plans to 300
  local goal, max = R.target, skillNum(opts.max)
  R.cap = max and max > 0 and max or nil
  local trainAt = {}
  if R.cap and goal > R.cap then
    trainAt[R.cap] = true
    for _, c in ipairs(LU.CAPS) do if c > R.cap and c < goal then trainAt[c] = true end end
  end
  if s >= goal then R.reached = true; return R end

  local def = opts.costOf and opts.marketOf and opts.chanceOf and opts.cut and opts or LU.Sources(db, now)
  local src = { costOf = opts.costOf or def.costOf, marketOf = opts.marketOf or def.marketOf,
    chanceOf = opts.chanceOf or def.chanceOf, volumeOf = opts.volumeOf or def.volumeOf,
    vendorOf = opts.vendorOf or def.vendorOf, verdictOf = opts.verdictOf or def.verdictOf, cut = opts.cut or def.cut, bought = {} }
  -- the products of cooldown crafts, of every profession (a transmute's bar is a smith's reagent): bought, never made
  local RS = A.RecipeSources
  if RS and A.Modules.On("recipes") then
    for itemID in pairs(RS.CooldownProducts()) do src.bought[itemID] = true end
  end
  local mine, cands = {}, {}
  local all = opts.recipes or LU.Recipes(db)
  for id, rec in pairs(all) do
    if type(rec) == "table" then
      local own = (not R.prof or rec.p == R.prof) and type(rec.r) == "table" and #rec.r > 0
      if LU.OnCooldown(rec, id) then
        if type(rec.o) == "number" then src.bought[rec.o] = true end
        if own then R.skipped.cooldown = R.skipped.cooldown + 1 end
      elseif own then
        mine[#mine + 1] = { id = id, rec = rec }
      end
    end
  end
  for _, m in ipairs(mine) do
    local id, rec = m.id, m.rec
    if not (LU.CleanThresholds(rec.th) or (type(rec.d) == "table" and next(rec.d))) then
      R.skipped.noColour = R.skipped.noColour + 1
    else
      local v = LU.CraftValue(rec, src)
      local fee = tonumber(rec.fee) -- copper: not a skill number, a fee of 1g or more is real
      fee = fee and fee == fee and fee > 0 and math.floor(fee) or nil
      if v then cands[#cands + 1] = { id = id, rec = rec, v = v, th = LU.CleanThresholds(rec.th) or false,
        lo = skillNum(rec.lo), loEst = rec.loEst == true, fee = fee } else R.skipped.noPrice = R.skipped.noPrice + 1 end
    end
  end
  if #cands == 0 then R.why = "no recipes"; R.stuckAt = s; return R end
  table.sort(cands, function(a, b) return tostring(a.id) < tostring(b.id) end)
  local kept, ki = opts.kept, 1
  local byId, NONE = {}, {}
  if kept then for _, c in ipairs(cands) do byId[c.id] = c end end
  -- SkillUp's Working Overtime estimate (FAL-661): the player's, one for every recipe; the first candidate it knows gives it
  local mul, add
  local SU = A.SkillUp
  if SU and SU.Available() then
    for _, c in ipairs(cands) do
      mul, add = SU.Chance(c.id)
      if mul then break end
    end
  end

  local step, done, curve = nil, 0, opts.curve
  -- live: the candidates that may still give skill-ups, in cands' order; one with thresholds is grey from th.grey on for
  -- good (the skill only climbs), so it leaves live once s reaches it (nextGrey: the lowest grey still in live)
  local live, nextGrey = cands, math.huge
  for _, c in ipairs(cands) do if c.th and c.th.grey < nextGrey then nextGrey = c.th.grey end end
  if curve then curve.net, curve.est, curve.fee = {}, {}, {} end
  local fees, feePaid = 0, {}
  local anyEst = false
  -- the resale cap (FAL-561) spans the whole plan: sold = units of each product the points so far make (the choice),
  -- used = units of each product the closed steps' whole crafts make (their credit, in step order, as the summary counts it)
  local sold, used = {}, {}
  while s < goal do
    local best, bestPer, bestUp, bestColour, bestEst, isKept
    while kept and kept[ki] and s >= kept[ki].to do ki = ki + 1 end
    local k = kept and kept[ki]
    if k and s >= k.from then
      local c = byId[k.id]
      local up, colour, est
      if c then up, colour, est = LU.SkillUps(c.rec, s, c.th, mul, add) end
      if up and up > 0 and not (c.lo and s < c.lo) then
        best, bestUp, bestColour, bestEst, isKept = c, up, colour, est or c.loEst, true
      else
        local rec = c and c.rec or type(all[k.id]) == "table" and all[k.id] or nil
        R.dropped = { index = ki, at = s, why = c and "grey" or rec and "unusable" or "unknown",
          name = rec and LU.RecipeName(k.id, rec) or L["Recipe %s"]:format(tostring(k.id)) }
        kept = nil
      end
    end
    if s >= nextGrey then
      local left = {}
      nextGrey = math.huge
      for _, c in ipairs(live) do
        if not (c.th and s >= c.th.grey) then
          left[#left + 1] = c
          if c.th and c.th.grey < nextGrey then nextGrey = c.th.grey end
        end
      end
      live = left
    end
    for _, c in ipairs(isKept and NONE or live) do -- a kept step's recipe stands: no choice to make
      local up, colour, est = LU.SkillUps(c.rec, s, c.th, mul, add)
      if up and up > 0 and not (c.lo and s < c.lo) then
        local v = c.v
        local per = (v.cap and v.gross - unitsCredit(v, v.q, sold[c.rec.o] or 0) or v.net) / up
        if not best or per < bestPer - 1e-9 or (math.abs(per - bestPer) <= 1e-9 and up > bestUp) then
          best, bestPer, bestUp, bestColour, bestEst = c, per, up, colour, est or c.loEst
        end
      end
    end
    if not best then R.stuckAt = s; break end
    if not (step and step.recipeID == best.id and step.kept == isKept and not trainAt[s]) then
      local carry = 0
      if step then
        local crafts = math.ceil(step.exp - 1e-9)
        -- a split at a train skill on the same recipe: what the first half's last craft gives past it carries over,
        -- so the two halves craft what the unsplit step would (FAL-618)
        if step.recipeID == best.id and step.kept == isKept then carry = step.exp - crafts end
        done = done + closeStep(step, crafts, used)
      end
      step = { recipeID = best.id, rec = best.rec, perCraft = best.v, itemID = best.rec.o, colour = bestColour,
        from = s, exp = carry, estimate = false, kept = isKept, train = trainAt[s] and s or nil, chanceFrom = math.min(bestUp, 1) }
      if best.fee and best.fee > 0 and not feePaid[best.id] then
        feePaid[best.id] = true
        step.fee, fees = best.fee, fees + best.fee
      end
      step.name = LU.RecipeName(best.id, best.rec)
      R.steps[#R.steps + 1] = step
    end
    step.exp = step.exp + 1 / bestUp
    step.chanceTo = math.min(bestUp, 1)
    if best.v.cap and step.itemID then sold[step.itemID] = (sold[step.itemID] or 0) + best.v.q / bestUp end
    step.estimate = step.estimate or bestEst
    s = s + 1
    step.to = s
    if curve then
      local crafts = math.ceil(step.exp - 1e-9)
      anyEst = anyEst or bestEst == true
      curve.net[s], curve.est[s] = fees + done + crafts * step.perCraft.gross - stepCredit(step, crafts, used), anyEst
      curve.fee[s] = fees
    end
  end
  R.to = s
  for _, st in ipairs(R.steps) do if st.train then R.train[#R.train + 1] = st.train end end

  local want, order = {}, {}
  used = {}
  for _, st in ipairs(R.steps) do
    st.crafts = math.ceil(st.exp - 1e-9)
    local v = st.perCraft
    if v.cap and st.itemID then
      local n = st.crafts * v.q
      local ah = math.max(0, math.min(n, v.cap - (used[st.itemID] or 0)))
      st.ahUnits, st.vendorUnits = ah, n - ah
    end
    st.credit = st.crafts * st.perCraft.gross - closeStep(st, st.crafts, used)
    st.gross = st.crafts * st.perCraft.gross + (st.fee or 0)
    st.net = st.gross - st.credit
    R.gross, R.credit, R.net, R.fees = R.gross + st.gross, R.credit + st.credit, R.net + st.net, R.fees + (st.fee or 0)
    R.estimate = R.estimate or st.estimate
    if st.kept then R.kept = R.kept + 1 end
    for _, e in ipairs(st.rec.r) do
      if not want[e[1]] then want[e[1]] = 0; order[#order + 1] = e[1] end
      want[e[1]] = want[e[1]] + e[2] * st.crafts
    end
    st.r = st.rec.r
    st.exp, st.rec = nil, nil
  end
  local held = opts.held or heldMap(db, now)
  for _, id in ipairs(order) do
    local h = tonumber(held[id]) or 0
    local g = { itemID = id, want = want[id], held = h, need = math.max(0, want[id] - h) }
    R.reagents[#R.reagents + 1] = g
    if g.need > 0 then R.buy[#R.buy + 1] = g end
  end
  table.sort(R.reagents, function(a, b) return a.itemID < b.itemID end)
  table.sort(R.buy, function(a, b) return a.itemID < b.itemID end)
  return R
end

-- The professions /fal levelup knows by name with nobody having them (FAL-566): English name -> the apprentice spell,
-- whose name the client gives in its own language. LU.FROM_ONE_TARGET: the target of a plan from skill 1 when none is
-- given (the apprentice cap).
LU.PROFESSIONS = { Alchemy = 2259, Blacksmithing = 2018, Cooking = 2550, Enchanting = 7411, Engineering = 4036,
  ["First Aid"] = 3273, Leatherworking = 2108, Tailoring = 3908 }
LU.FROM_ONE_TARGET = 75

local function spellName(id)
  local get = C_Spell and C_Spell.GetSpellName or GetSpellInfo
  if not get then return nil end
  local ok, name = pcall(get, id)
  return ok and type(name) == "string" and name ~= "" and name or nil
end

-- The client's own name of a profession LU.PROFESSIONS knows by its English name; the English name when the client gives none.
function LU.ClientName(en)
  return LU.PROFESSIONS[en] and spellName(LU.PROFESSIONS[en]) or en
end

-- The English name of a profession your characters' skills are kept under (the client's own name, AHLEDGER_DB.profSkill):
-- the name itself when English, else the one of LU.PROFESSIONS whose client name it is; nil when none.
local function englishOf(name)
  if LU.PROFESSIONS[name] then return name end
  for en, spell in pairs(LU.PROFESSIONS) do
    if spellName(spell) == name then return en end
  end
  return nil
end

-- The profession a typed name means, without case, whole or its first 3+ letters: the name your characters' skills are
-- kept under (AHLEDGER_DB.profSkill), else one of LU.PROFESSIONS by its English or client name. Returns the name to look
-- the skill up and keep the route by, and the English name (nil for a profession only your characters' skills name), or
-- nil. That name is the client's own (FAL-566): an English name typed on another client finds the skill a scan keeps
-- under the client's name; a profession nobody has is the client's name too, as a later scan will keep it.
function LU.FindProfession(db, query)
  local q = type(query) == "string" and query:lower() or ""
  if q == "" then return nil end
  local best, bestEn, bestScore = nil, nil, 0
  local function try(key, en, name)
    local n = name:lower()
    local score = n == q and 2 or (#q >= 3 and n:sub(1, #q) == q) and 1 or 0
    if score > bestScore or (score > 0 and score == bestScore and key < best) then best, bestEn, bestScore = key, en, score end
  end
  local keyOf = {} -- English name -> the name a character's skill is kept under
  for _, c in pairs(type(db.profSkill) == "table" and db.profSkill or {}) do
    if type(c) == "table" then
      for p in pairs(c) do
        if type(p) == "string" then
          local en = englishOf(p)
          if en and (not keyOf[en] or p < keyOf[en]) then keyOf[en] = p end
          try(p, en, p)
        end
      end
    end
  end
  for en, spell in pairs(LU.PROFESSIONS) do
    local name = spellName(spell)
    local key = keyOf[en] or name or en
    try(key, en, en)
    if name then try(key, en, name) end
  end
  return best, bestEn
end

-- ## Kept routes (FAL-568) --------------------------------------------------------------------------------

-- The route whose materials went on the list: AHLEDGER_DB.levelUpPlans[char][prof] = { t, steps = { { id, from, to } } }.
-- Later plans keep its steps (LU.Plan opts.kept) so the bought materials still fit, until /fal levelup replan, or until the
-- skill passes its last step. Returns the steps by from, or nil.
function LU.SavedPlan(db, char, prof)
  local c = type(db.levelUpPlans) == "table" and db.levelUpPlans[char]
  local p = type(c) == "table" and c[prof]
  if type(p) ~= "table" or type(p.steps) ~= "table" then return nil end
  local steps = {}
  for _, st in ipairs(p.steps) do
    if type(st) == "table" and st.id ~= nil then
      local from, to = skillNum(st.from), skillNum(st.to)
      if from and to and to > from then steps[#steps + 1] = { id = st.id, from = from, to = to } end
    end
  end
  if #steps == 0 then return nil end
  table.sort(steps, function(a, b) return a.from < b.from end)
  return steps
end

-- Bumped on every change to the kept routes, so a cached plan knows they changed (the Level up page).
LU.rev = 0

-- Drop char's saved route for prof; true when there was one.
function LU.DropPlan(db, char, prof)
  local c = type(db.levelUpPlans) == "table" and db.levelUpPlans[char]
  if type(c) ~= "table" or c[prof] == nil then return false end
  c[prof] = nil
  if next(c) == nil then db.levelUpPlans[char] = nil end
  LU.rev = LU.rev + 1
  return true
end

-- Save steps (Plan steps or saved ones) as char's route for prof, put on the list at t (default now); no steps drops it.
function LU.SavePlan(db, char, prof, steps, t)
  local out = {}
  for _, st in ipairs(steps) do out[#out + 1] = { id = st.recipeID or st.id, from = st.from, to = st.to } end
  if #out == 0 then LU.DropPlan(db, char, prof); return end
  if type(db.levelUpPlans) ~= "table" then db.levelUpPlans = {} end
  if type(db.levelUpPlans[char]) ~= "table" then db.levelUpPlans[char] = {} end
  db.levelUpPlans[char][prof] = { t = t or time(), steps = out }
  LU.rev = LU.rev + 1
end

-- When char's route for prof went on the list, or nil.
local function keptAt(db, char, prof)
  local c = type(db.levelUpPlans) == "table" and db.levelUpPlans[char]
  local p = type(c) == "table" and c[prof]
  return type(p) == "table" and tonumber(p.t) or nil
end

-- LU.Plan with char's saved route for prof kept (replan: dropped first, res.replanned); res.key = prof, the name the route
-- is kept under, res.keptT when it went on the list (steps kept). A route the skill has passed is dropped (res.passed);
-- one whose step can no longer be crafted is cut before that step (res.dropped says which), keeping its place on the list.
local function planKept(db, char, prof, opts, replan)
  local replanned = replan and LU.DropPlan(db, char, prof) or nil
  local kept = LU.SavedPlan(db, char, prof)
  local passed = kept and (skillNum(opts.current) or 0) >= kept[#kept].to
  if passed then LU.DropPlan(db, char, prof); kept = nil end
  opts.kept = kept
  local res = LU.Plan(db, opts)
  res.char, res.key, res.replanned, res.passed = char, prof, replanned, passed or nil
  if res.dropped and kept then LU.SavePlan(db, char, prof, { unpack(kept, 1, res.dropped.index - 1) }, keptAt(db, char, prof)) end
  res.keptT = res.kept > 0 and keptAt(db, char, prof) or nil
  return res
end

-- The recipes a plan from a skill reads: with Recipe sources on, a recipe without colours of its own plans from the game
-- data's thresholds (FAL-498, RS.PlanRecipes: a fresh copy of the cache, so a plan and the routes before it share one).
local function skillRecipes(db)
  local RS = A.RecipeSources
  return RS and A.Modules.On("recipes") and RS.PlanRecipes(db) or nil
end

-- ## Recipes to learn (FAL-608) -------------------------------------------------------------------------------------
-- A plan reads the recipes its character knows and, with Recipe sources on, the ones it can learn by the ways the player
-- allows (LU.WAYS: a trainer at its fee, a recipe item from a vendor or the AH at its price; RS.LearnRecipes). Learning one
-- costs its price once, with its first step (Plan's fee), so it is in the net. A plan that learns recipes is shown only
-- when it beats the plan on the known ones: it reaches a higher skill, or the same one for less (res.vsKnown says by how
-- much); else the known ones' plan is.
LU.WAYS = { "trainer", "vendor", "ah" }
local ALL_WAYS = { trainer = true, vendor = true, ah = true }
local NO_WAYS = {}

-- The Level up page's choices in the settings (FAL-608): { ways (the LU.WAYS not in levelUpWaysOff, as a set), mine
-- (levelUpMine: this character's bags alone) }, the opts of LU.ForChar the page and /fal levelup plan with.
function LU.PageOpts(db)
  local cfg = type(db.settings) == "table" and db.settings or {}
  local off = type(cfg.levelUpWaysOff) == "table" and cfg.levelUpWaysOff or {}
  local ways = {}
  for _, w in ipairs(LU.WAYS) do if not off[w] then ways[w] = true end end
  return { ways = ways, mine = cfg.levelUpMine == true }
end

-- The recipes char's plan of prof reads: the cached ones of the other professions as they are (a cooldown craft of any
-- marks its product bought), prof's that char knows and those it can learn (rec.learn = { how (a LU.WAYS name), cost
-- (copper, nil: a trainer fee nobody gave), itemID (the recipe item), classic (a vendor from the Classic data) }, fee =
-- cost). Known, with e (char's skill entry): after a whole recipe scan of char's window (e.kb) the cached recipes marked
-- with char, else every cached recipe of prof (the cache does not say whose they are), and with Recipe sources on, any
-- recipe RS.Knower says char knows (our scans, SkillUp Forever's), at no fee; from skill 1 (no e) the ones learned with
-- the profession. Learnable (Recipe sources on, en the English name): by the cheapest way ways (a set of LU.WAYS names)
-- allows, and by any way for a recipe in keep (recipe id -> true, a kept route's), so turning a way off never cuts a kept
-- route; a way with a price beats one without (cheaper). A cached recipe's colours win over the data's.
-- x is a cheaper way than w: a way with no price (a trainer fee nobody gave) is the dearest.
local function cheaper(x, w)
  if not w then return true end
  if x.cost == nil then return false end
  return w.cost == nil or x.cost < w.cost
end
local function recipeSet(db, char, prof, en, e, cached, ways, keep)
  local RS = A.RecipeSources
  local on = en and RS and A.Modules.On("recipes")
  local knower = on and e and RS.Knower(db, char) or nil
  local function knows(id) return knower ~= nil and knower({ spell = id }) end
  local out, made = {}, {}
  for id, rec in pairs(cached) do
    if type(rec) ~= "table" or rec.p ~= prof then out[id] = rec
    elseif e and (not e.kb or (type(rec.kb) == "table" and rec.kb[char]) or knows(id)) then
      out[id] = rec
      if type(rec.o) == "number" then made[rec.o] = true end
    end
  end
  if not on then return out end
  if not e then
    for spell, rec in pairs(RS.StartRecipes(en)) do
      if not out[spell] then
        local copy = {}
        for k, v in pairs(rec) do copy[k] = v end
        copy.p, out[spell] = prof, copy
        if type(rec.o) == "number" then made[rec.o] = true end
      end
    end
  end
  if not (knower or next(ways) or next(keep)) then return out end
  local H = A.History
  for spell, c in pairs(RS.LearnRecipes(db, en, H and H.HomePrice)) do
    if not out[spell] and not (type(c.rec.o) == "number" and made[c.rec.o]) then
      local known, how, w = knows(spell), nil, nil
      if not known then
        for _, way in ipairs(LU.WAYS) do
          local x = c.ways[way]
          if x and (ways[way] or keep[spell]) and cheaper(x, w) then how, w = way, x end
        end
      end
      if known or w then
        local rec, mine = {}, cached[spell]
        for k, v in pairs(c.rec) do rec[k] = v end
        if type(mine) == "table" and (LU.CleanThresholds(mine.th) or (type(mine.d) == "table" and next(mine.d))) then
          rec.th, rec.d, rec.su = mine.th, mine.d, mine.su
        end
        rec.p = prof
        if w then
          rec.fee = w.cost
          rec.learn = { how = how, cost = w.cost, itemID = w.itemID, classic = w.classic }
        end
        out[spell] = rec
      end
    end
  end
  return out
end

-- a beats b: it reaches a higher skill, or the same one for less
local function better(a, b)
  if a.to ~= b.to then return a.to > b.to end
  return a.net < b.net - 0.5
end

-- Marks res's steps on a recipe to learn (st.learn = set[id].learn) and lists those recipes in res.learn, in route order:
-- { { recipeID, name, itemID (the product), at (the skill its first step starts at), how, cost, recipeItem, classic } }.
local function markLearn(res, set)
  res.learn = {}
  local seen = {}
  for _, st in ipairs(res.steps) do
    local r = set[st.recipeID]
    local lr = type(r) == "table" and r.learn or nil
    st.learn = lr
    st.learnFirst = lr and not seen[st.recipeID] or nil
    if lr and not seen[st.recipeID] then
      seen[st.recipeID] = true
      res.learn[#res.learn + 1] = { recipeID = st.recipeID, name = st.name, itemID = st.itemID, at = st.from, how = lr.how,
        cost = lr.cost, recipeItem = lr.itemID, classic = lr.classic }
    end
  end
end

-- Lets go of the recipes to learn that do not pay for themselves (the plan picks a recipe per skill point on the craft
-- alone): one at a time, the dearest first (one with no price before any priced one), the plan without it replaces res
-- when `better`. A kept step's recipe stays. Changes set (opts.recipes).
local function prune(db, opts, set, res)
  local tried = {}
  while true do
    local cand, candFee
    for _, st in ipairs(res.steps) do
      local r = set[st.recipeID]
      local fee = type(r) == "table" and r.learn and (r.fee or math.huge) or 0
      if fee > 0 and not st.kept and not tried[st.recipeID] and (not cand or fee > candFee) then cand, candFee = st.recipeID, fee end
    end
    if not cand then return res end
    tried[cand] = true
    local rec = set[cand]
    set[cand] = nil
    local alt = LU.Plan(db, opts)
    if better(alt, res) then res = alt else set[cand] = rec end
  end
end

-- char's plan of prof up to target: from char's skill (target default its cap), else from skill 1 (res.fromOne, target
-- default LU.FROM_ONE_TARGET; FAL-566: needs Recipe sources and en, the profession's English name, which the game data's
-- recipes are under; else nil, noData). It reads recipeSet's recipes for ways (default every way). compare: a plan that
-- learns recipes is pruned (prune) and stays when it beats the plan on the known ones (res.vsKnown = { to, stuckAt, net }
-- of that plan) or has a kept step to learn; else the known ones' plan replaces it. held: as LU.Plan; recipes: the cached
-- recipes (default LU.Recipes); src: LU.Sources, shared by every plan here (default one of its own). res.learn: markLearn's.
local function planOne(db, char, prof, target, now, en, replan, held, noData, recipes, ways, compare, src)
  local _, e = LU.Skill(db, char, prof)
  local RS = A.RecipeSources
  src = src or LU.Sources(db, now)
  local opts = { now = now, held = held, costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf,
    volumeOf = src.volumeOf, vendorOf = src.vendorOf, verdictOf = src.verdictOf, cut = src.cut }
  if e then
    opts.target = skillNum(target) or skillNum(e.max)
    if not opts.target then return nil, L["no target skill"] end
    opts.prof, opts.current, opts.max = prof, e.cur, e.max
  else
    if not (en and RS and A.Modules.On("recipes")) then return nil, noData end
    -- a profession just learned is Apprentice: the plan trains each rank on the way (FAL-618)
    opts.prof, opts.current, opts.target, opts.max = en, 1, skillNum(target) or LU.FROM_ONE_TARGET, LU.CAPS[1]
  end
  local cached = recipes or LU.Recipes(db)
  local keep = {}
  for _, k in ipairs(LU.SavedPlan(db, char, prof) or {}) do keep[k.id] = true end
  local set = recipeSet(db, char, opts.prof, en, e, cached, ways or ALL_WAYS, keep)
  opts.recipes = set
  local res = planKept(db, char, prof, opts, replan)
  markLearn(res, set)
  if compare and #res.learn > 0 then
    local fields = { char = res.char, key = res.key, replanned = res.replanned, passed = res.passed, keptT = res.keptT }
    res = prune(db, opts, set, res)
    for k, v in pairs(fields) do res[k] = v end
    markLearn(res, set)
    if #res.learn > 0 then
      local known = recipeSet(db, char, opts.prof, en, e, cached, NO_WAYS, {})
      local base = {}
      for k, v in pairs(opts) do base[k] = v end
      base.kept, base.curve, base.recipes = nil, nil, known
      base = LU.Plan(db, base)
      local keptLearn = false
      for _, st in ipairs(res.steps) do keptLearn = keptLearn or (st.kept and st.learn ~= nil) end
      if better(res, base) then
        res.vsKnown = { to = base.to, stuckAt = base.stuckAt, net = base.net }
      elseif not keptLearn then
        opts.recipes = known
        res = planKept(db, char, prof, opts, false)
        res.replanned, res.passed = fields.replanned, fields.passed
        markLearn(res, known)
      end
    end
  end
  if not e then res.prof, res.fromOne = prof, true end
  return res
end

-- ## Held stock shared by the kept routes (FAL-587) --------------------------------------------------------
-- Every kept route counts the bags, bank and mail of all your characters, so two routes would count one stack twice. The
-- routes take their reagents in list order (when each went on the list): each its own character's units first, then the
-- others' by name. A plan counts what the routes listed before it left.

-- Units per character not ignored, of its bags, bank and mail: { [char] = { [itemID] = n } } (Inventory.Holdings by character).
function LU.HeldByChar(db)
  local out, Q = {}, A.Query
  for char, t in pairs(type(db.inv) == "table" and db.inv or {}) do
    if type(t) == "table" and not Q.IsIgnored(char) then
      local m = {}
      for _, loc in ipairs(A.Inventory.LOCS) do
        for id, n in pairs(type(t[loc]) == "table" and t[loc] or {}) do
          n = tonumber(n)
          if n and n > 0 then m[id] = (m[id] or 0) + n end
        end
      end
      out[char] = m
    end
  end
  return out
end

-- The kept routes of characters not ignored, in list order (the time each went on the list, then character and
-- profession): { { char, prof, t } }.
function LU.KeptRoutes(db)
  local out, Q = {}, A.Query
  for char, c in pairs(type(db.levelUpPlans) == "table" and db.levelUpPlans or {}) do
    if type(char) == "string" and type(c) == "table" and not Q.IsIgnored(char) then
      for prof, p in pairs(c) do
        if type(prof) == "string" and type(p) == "table" and type(p.steps) == "table" then
          out[#out + 1] = { char = char, prof = prof, t = tonumber(p.t) or 0 }
        end
      end
    end
  end
  table.sort(out, function(a, b)
    if a.t ~= b.t then return a.t < b.t end
    if a.char ~= b.char then return a.char < b.char end
    return a.prof < b.prof
  end)
  return out
end

-- Takes want ({ [itemID] = n }) off pool (LU.HeldByChar, changed): char's units first, then the other characters' by name.
-- Returns { [itemID] = units taken }.
local function reserve(pool, char, want)
  local names = {}
  for c in pairs(pool) do if c ~= char then names[#names + 1] = c end end
  table.sort(names)
  table.insert(names, 1, char)
  local took = {}
  for id, w in pairs(want) do
    local left = w
    for _, c in ipairs(names) do
      local m = pool[c]
      local h = m and m[id] or 0
      if h > 0 and left > 0 then
        local n = math.min(h, left)
        m[id], left = h - n, left - n
      end
    end
    if left < w then took[id] = w - left end
  end
  return took
end

-- The kept routes listed before char's route for prof (every one when char is nil or that route is not kept), each planned
-- to the end of its route with src (LU.Sources), taking its reagents off pool; only: char's own routes alone (This
-- character: another character's route takes nothing from char's bags). Returns { { char, prof, res, took } } in list order.
local function walkKept(db, pool, now, recipes, char, prof, src, only)
  local out = {}
  for _, r in ipairs(LU.KeptRoutes(db)) do
    if r.char == char and r.prof == prof then break end
    local kept = (not only or r.char == char) and LU.SavedPlan(db, r.char, r.prof)
    local res = kept and planOne(db, r.char, r.prof, kept[#kept].to, now, englishOf(r.prof), false, {}, nil, recipes, ALL_WAYS, false, src)
    if res and #res.steps > 0 then
      local want = {}
      for _, g in ipairs(res.reagents) do want[g.itemID] = g.want end
      out[#out + 1] = { char = r.char, prof = r.prof, res = res, took = reserve(pool, r.char, want) }
    end
  end
  return out
end

-- The plan of a profession up to target (default its cap):
-- - char given: char's skill in it, else from skill 1 (res.fromOne);
-- - char nil: this character's last seen profession (prof: that one); a profession this character lacks plans from the
--   highest skill another character has in it (res.who = that character), else, when no character has it, from skill 1.
-- A plan from skill 1 runs to target (default LU.FROM_ONE_TARGET) on the recipes learned with it and the ones to learn
-- (FAL-566: needs Recipe sources and en, the profession's English name, which the game data's recipes are under). Any
-- plan learns recipes by opts.ways (a set of LU.WAYS names; default every way) when that beats the known ones (planOne:
-- res.learn, res.vsKnown). The route saved for the character whose skill it plans (res.char) under prof is kept, or
-- dropped first with replan.
-- Held reagents are what the kept routes listed before this one left (FAL-587), on every character, or with opts.mine on
-- res.char alone, after res.char's own earlier routes only; each of res.reagents also gets here (units on res.char), away =
-- { { char, n } } (on the other characters, most first; none with opts.mine) and reserved (units the earlier routes took),
-- and res.reservedBy = { { char, prof, items = { [itemID] = n } } } names those routes in list order. One LU.Sources
-- prices every plan of the call.
-- Returns the Plan result, or nil and a reason.
function LU.ForChar(db, target, prof, now, en, replan, char, opts)
  opts = opts or {}
  local me = char or A.Util.Char()
  local p, e = LU.Skill(db, me, prof)
  local who
  if not p and prof and not char then
    for c in pairs(type(db.profSkill) == "table" and db.profSkill or {}) do
      local cp, ce = LU.Skill(db, c, prof)
      if cp and c ~= me and not A.Util.Unreachable(c) then
        local cur, top = skillNum(ce.cur), e and skillNum(e.cur)
        if not e or cur > top or (cur == top and c < who) then p, e, who = cp, ce, c end
      end
    end
  end
  if not (p or prof) then return nil, L["no profession skill seen yet: open the profession window once"] end
  local owner, key = who or me, p or prof
  local noData = char and L["%s doesn't have %s: a plan from skill 1 needs Recipe sources (Settings > Crafting)"]:format(A.Inventory.ShortName(char), key)
    or L["nobody has %s yet: a plan from skill 1 needs Recipe sources (Settings > Crafting)"]:format(key)
  local replanned = replan and LU.DropPlan(db, owner, key) or nil
  local recipes, src = skillRecipes(db), LU.Sources(db, now)
  local pool = LU.HeldByChar(db)
  local before = walkKept(db, pool, now, recipes, owner, key, src, opts.mine)
  local held = {}
  for c, m in pairs(pool) do
    if c == owner or not opts.mine then for id, n in pairs(m) do held[id] = (held[id] or 0) + n end end
  end
  local res, err = planOne(db, owner, key, target, now, en, false, held, noData, recipes, opts.ways, true, src)
  if not res then return nil, err end
  res.who, res.replanned = who, replanned
  local reserved = {}
  res.reservedBy = {}
  for _, b in ipairs(before) do
    local items, any = {}, false
    for _, g in ipairs(res.reagents) do
      local n = b.took[g.itemID]
      if n then items[g.itemID], any, reserved[g.itemID] = n, true, (reserved[g.itemID] or 0) + n end
    end
    if any then res.reservedBy[#res.reservedBy + 1] = { char = b.char, prof = b.prof, items = items } end
  end
  for _, g in ipairs(res.reagents) do
    g.here, g.reserved, g.away = pool[owner] and pool[owner][g.itemID] or 0, reserved[g.itemID] or 0, {}
    for c, m in pairs(opts.mine and {} or pool) do
      if c ~= owner and (m[g.itemID] or 0) > 0 then g.away[#g.away + 1] = { char = c, n = m[g.itemID] } end
    end
    table.sort(g.away, function(a, b) if a.n ~= b.n then return a.n > b.n end return a.char < b.char end)
  end
  return res
end

-- The reagents to buy for every kept route together, each held unit counted once: { { itemID, need } } by id.
function LU.KeptBuy(db, now)
  local need = {}
  for _, b in ipairs(walkKept(db, LU.HeldByChar(db), now, skillRecipes(db), nil, nil, LU.Sources(db, now))) do
    for _, g in ipairs(b.res.reagents) do
      local n = g.want - (b.took[g.itemID] or 0)
      if n > 0 then need[g.itemID] = (need[g.itemID] or 0) + n end
    end
  end
  local out = {}
  for id, n in pairs(need) do out[#out + 1] = { itemID = id, need = n } end
  table.sort(out, function(a, b) return a.itemID < b.itemID end)
  return out
end

-- ## The characters and their professions (the Level up page's rail) -----------------------------------------------

-- { { char, me, profs = { { key, en, cur, max, kept, keptT, fromOne } }, atCap = { { key, en, cur, max } } } }: every
-- character not ignored with a profession skill seen or a kept route, this character first, then by name; professions by
-- name. A profession at its cap (cur >= max) goes to atCap; a kept route of a profession the character has no skill in
-- yet is a fromOne row (cur 1, no max).
function LU.Roster(db)
  local me, Q = A.Util.Char(), A.Query
  local skills = type(db.profSkill) == "table" and db.profSkill or {}
  local chars = {}
  for c, t in pairs(skills) do if type(t) == "table" then chars[c] = true end end
  for _, r in ipairs(LU.KeptRoutes(db)) do chars[r.char] = true end
  local out = {}
  for char in pairs(chars) do
    if type(char) == "string" and not Q.IsIgnored(char) then
      local r, seen = { char = char, me = char == me, profs = {}, atCap = {} }, {}
      for key, e in pairs(type(skills[char]) == "table" and skills[char] or {}) do
        local cur = type(key) == "string" and type(e) == "table" and skillNum(e.cur)
        if cur then
          seen[key] = true
          local row = { key = key, en = englishOf(key), cur = cur, max = skillNum(e.max) }
          if row.max and row.max > 0 and cur >= row.max then
            r.atCap[#r.atCap + 1] = row
          else
            row.keptT = LU.SavedPlan(db, char, key) and keptAt(db, char, key) or nil
            row.kept = row.keptT ~= nil
            r.profs[#r.profs + 1] = row
          end
        end
      end
      for key in pairs(type(db.levelUpPlans) == "table" and type(db.levelUpPlans[char]) == "table" and db.levelUpPlans[char] or {}) do
        if type(key) == "string" and not seen[key] and LU.SavedPlan(db, char, key) then
          r.profs[#r.profs + 1] = { key = key, en = englishOf(key), cur = 1, kept = true, keptT = keptAt(db, char, key), fromOne = true }
        end
      end
      local byKey = function(a, b) return a.key < b.key end
      table.sort(r.profs, byKey)
      table.sort(r.atCap, byKey)
      if #r.profs + #r.atCap > 0 then out[#out + 1] = r end
    end
  end
  table.sort(out, function(a, b) if a.me ~= b.me then return a.me end return a.char < b.char end)
  return out
end

-- The professions of LU.PROFESSIONS char has no skill in and no kept route for: { { key (the client's name), en } } by key.
function LU.NotLearned(db, char)
  local out = {}
  for en in pairs(LU.PROFESSIONS) do
    local key = LU.ClientName(en)
    if not (LU.Skill(db, char, key) or LU.Skill(db, char, en) or LU.SavedPlan(db, char, key)) then
      out[#out + 1] = { key = key, en = en }
    end
  end
  table.sort(out, function(a, b) return a.key < b.key end)
  return out
end

-- ## Shopping list ---------------------------------------------------------------------------------------

-- Put the plan's reagents to buy (minus those held) on "(FAL) Level up", updated in place.
-- Returns items, err, stats, skipped (names not loaded yet).
function LU.PushList(res)
  local H = A.History
  if not (H and H.CanCreateShoppingList()) then return nil, L["Auctionator Lists are not available"] end
  local nameOf = A.Market.NameOf
  local specs, skipped = A.Crafting.ShoppingSpecs(res.buy or {}, nameOf)
  if skipped > 0 then for _, g in ipairs(res.buy) do if not nameOf(g.itemID) then A.Market.RequestName(g.itemID) end end end
  local n, err, stats = H.UpdateShoppingList(LU.LIST_NAME, specs, { remove = true })
  return n, err, stats, skipped
end

-- Put the reagents of every kept route on "(FAL) Level up" (LU.KeptBuy: a route listed earlier keeps its own, so routes
-- sharing a reagent don't count one stack twice), on the player's press: after a list, or a replan that dropped a route.
-- Returns as LU.PushList.
function LU.SyncList(db, now)
  return LU.PushList({ buy = LU.KeptBuy(db, now) })
end

-- Keep res's route and put every kept route's reagents on the list (LU.SyncList). A route already kept keeps its place in
-- the list order; a new one goes last. When the list is not updated, the route kept before stays. Returns as LU.PushList.
function LU.ListPlan(db, res, now)
  local c = type(db.levelUpPlans) == "table" and db.levelUpPlans[res.char]
  local old = type(c) == "table" and c[res.key] or nil
  LU.SavePlan(db, res.char, res.key, res.steps, keptAt(db, res.char, res.key))
  local n, err, stats, skipped = LU.SyncList(db, now)
  if not n then
    LU.DropPlan(db, res.char, res.key)
    if old then LU.SavePlan(db, res.char, res.key, old.steps, old.t) end
  end
  return n, err, stats, skipped
end

-- The chat line of a list update (LU.SyncList, LU.ListPlan).
function LU.ListText(n, err, skipped)
  if not n then return L["Auctionator List not updated: %s"]:format(tostring(err)) end
  return L["\"%s\": %d reagents to buy%s"]:format(LU.LIST_NAME, n, (skipped or 0) > 0 and L[" (%d names still loading)"]:format(skipped) or "")
end

-- ## Text -----------------------------------------------------------------------------------------------

LU.WHY_TEXT = { ["no skill"] = L["no profession skill seen yet: open the profession window once"],
  ["no recipes"] = L["no recipe with skill-up colours and prices: open the profession window to record them"] }

local COLOUR_TEXT = { orange = L["orange"], yellow = L["yellow"], green = L["green"], grey = L["grey"] }
local DROPPED_TEXT = { grey = L["grey there"], unusable = L["no price or skill-up colours"], unknown = L["no longer among your recipes"] }

-- A step on a recipe with no product (an enchant) has no resale: its text gives the cost only.
function LU.StepText(st)
  local C = A.Util.CoinsShort
  local note = (st.estimate and L[", estimate"] or "") .. (st.kept and L[", kept"] or "")
  local colour = COLOUR_TEXT[st.colour] or st.colour
  if not st.itemID then
    return (st.crafts == 1 and L["%s: %d craft, %d-%d (%s%s), cost %s"] or L["%s: %d crafts, %d-%d (%s%s), cost %s"]):format(st.name,
      st.crafts, st.from, st.to, colour, note, C(st.gross))
  end
  return (st.crafts == 1 and L["%s: %d craft, %d-%d (%s%s), cost %s, resale %s, net %s"] or L["%s: %d crafts, %d-%d (%s%s), cost %s, resale %s, net %s"]):format(st.name, st.crafts,
    st.from, st.to, colour, note, C(st.gross), C(st.credit), C(st.net))
end

-- No step at all (stuck where it starts) reads as no plan (FAL-572), with how to get the colours some recipes lack; a plan
-- whose steps make no item (enchants) has no resale.
function LU.SummaryText(r)
  if r.why then return LU.WHY_TEXT[r.why] or r.why end
  if r.reached then return L["%s is already at %d"]:format(r.prof or L["profession"], r.from) end
  if #r.steps == 0 and r.stuckAt then
    local out = L["can't plan %s from %d: none of your recipes gives skill-ups there"]:format(r.prof or L["profession"], r.from)
    local noColour = r.skipped and r.skipped.noColour or 0
    if noColour > 0 then out = out .. L["; %d without skill-up colours: open the profession window to record them"]:format(noColour) end
    return out
  end
  local C = A.Util.CoinsShort
  local items = false
  for _, st in ipairs(r.steps) do items = items or st.itemID ~= nil end
  local out
  if items then
    out = L["%s %d to %d: cost %s, resale %s, net %s%s"]:format(r.prof or L["profession"], r.from, r.to,
      C(r.gross), C(r.credit), C(r.net), r.estimate and L[" (estimate)"] or "")
  else
    out = L["%s %d to %d: cost %s%s"]:format(r.prof or L["profession"], r.from, r.to, C(r.gross), r.estimate and L[" (estimate)"] or "")
  end
  if r.stuckAt then out = out .. L["; no recipe gives skill-ups at %d"]:format(r.stuckAt) end
  if #(r.train or {}) > 0 then out = out .. L["; train at %s on the way"]:format(LU.TrainList(r.train)) end
  return out
end

-- /fal levelup [<profession>] [<target>] [list|replan]: the plan in chat; "list" also pushes the shopping list and keeps
-- the plan's route for later plans, "replan" drops the kept route first. It plans with the Level up page's choices
-- (LU.PageOpts), so the route it keeps is the page's.
function LU.Slash(arg)
  arg = A.Util.ReadableString(arg, "slash") or ""
  local db = A.DB.Get()
  local target, list, replan, words = nil, false, false, {}
  for w in arg:gmatch("%S+") do
    local lw = w:lower()
    if w:match("^%d+$") then target = target or w
    elseif lw == "list" then list = true
    elseif lw == "replan" then replan = true
    else words[#words + 1] = w end
  end
  local prof, en
  if #words > 0 then
    local query = table.concat(words, " ")
    prof, en = LU.FindProfession(db, query)
    if not prof then A.Print(L["level up: %s"]:format(L["no profession called \"%s\""]:format(query))); return end
  end
  local res, err = LU.ForChar(db, target, prof, nil, en, replan, nil, LU.PageOpts(db))
  if not res then A.Print(L["level up: %s"]:format(err)); return end
  -- no plan at all (no skill, no recipes, or none gives skill-ups where it starts) reads like the other refusals
  local noPlan = res.why ~= nil or (#res.steps == 0 and res.stuckAt ~= nil)
  A.Print((noPlan and L["level up: %s"] or L["Level up %s"]):format(LU.SummaryText(res)))
  if res.who then
    A.Print("  " .. L["you don't have %s: the plan starts from %s's skill"]:format(prof, A.Inventory.ShortName(res.who)))
  elseif res.fromOne then
    A.Print("  " .. L["nobody has %s yet: the plan starts at skill 1, on the recipes learned with it and the ones to learn"]:format(prof))
  end
  if res.replanned then
    A.Print("  " .. L["kept route dropped: planned again at today's prices"])
    local n, perr, _, skipped = LU.SyncList(db)
    A.Print("  " .. LU.ListText(n, perr, skipped))
  end
  if res.passed then A.Print("  " .. L["your skill passed the kept route: its reagents stay on \"%s\" until you update it"]:format(LU.LIST_NAME)) end
  if res.dropped then
    A.Print("  " .. L["%s left the kept route at %d (%s): planned again from there"]:format(res.dropped.name, res.dropped.at,
      DROPPED_TEXT[res.dropped.why] or res.dropped.why))
  end
  if res.kept > 0 then
    A.Print("  " .. L["kept: the route whose reagents you put on the list; /fal levelup replan plans again at today's prices"])
  end
  if noPlan then return end
  for _, st in ipairs(res.steps) do
    if st.train then A.Print("  " .. LU.TrainText(st.train)) end
    A.Print("  " .. LU.StepText(st))
  end
  if list then
    local n, perr, _, skipped = LU.ListPlan(db, res)
    A.Print(LU.ListText(n, perr, skipped))
  elseif #res.buy > 0 then
    A.Print(L["/fal levelup %s list puts the reagents on \"%s\""]:format((prof and prof .. " " or "") .. res.to, LU.LIST_NAME))
  end
end

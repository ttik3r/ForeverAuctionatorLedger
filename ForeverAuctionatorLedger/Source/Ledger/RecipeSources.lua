-- Recipe sources (AHL-220): for a recipe item, where to learn it, which of your characters know it or can learn
-- it, what one craft makes and after how many crafts the recipe has paid for itself. Pure Lua (offline tests).
--
-- The static rows (Data/RecipeSources.lua, generated) give each recipe item's profession, skill, the spell it
-- teaches (the recipe id), product and materials, and where original Classic sold or dropped it. Those Classic
-- sources are not checked in Forever: they read "Classic data" until the recipe is seen at a vendor in game. What
-- players recorded in Forever (EG Link, Polestar's recordings) is in the data too: the vendors seen selling a recipe
-- item (sold, read as if seen in game), the drops seen (forever = true) and each trainer recipe's fee.
-- Saved data:
--   AHLEDGER_DB.recipeSeen[recipe itemID][npcID] = { n = vendor name, z = zone, c = price in copper (nil when it
--     costs something else), cur = other currency name, amt = its amount, t = last seen }: filled on MERCHANT_SHOW
--     (Recorder/Recipes.lua); it overrides the static source. At most MAX_SEEN vendors per recipe, newest kept.
--   AHLEDGER_DB.knownRecipes[char][recipeID] = true: recipes the character has learned, from its profession
--     window scans (Recorder/Recipes.lua).
--   AHLEDGER_DB.reputation[char][factionID] = standing id (1 Hated .. 8 Exalted, the client's) with each faction a recipe
--     item needs (A.RecipeFactions): read at login and on UPDATE_FACTION (Recorder/Recipes.lua).
-- Trainer recipes (FAL-444): the data also lists the profession spells no recipe item teaches (the trainer's), with
-- their skill-up colours, product and materials. A trainer row's skill is SkillLineAbility's MinSkillLineRank where that is
-- a real value (FAL-498), else estimated from its colours (RS.TRAINER_GAP); the client has no trainer price.
-- Skill-up thresholds (FAL-498): the data has yellow and grey (and orange, the skill a recipe needs, where known) for every
-- recipe spell, recipe items' and trainer's (RS.StaticLevels): the level up planner's fallback for a recipe whose colours
-- no profession window gave.
-- Skill climb (FAL-446): a recipe above your best skill, or in a profession no character has, also costs the climb to its
-- skill. RS.Climbs prices it with the level up planner (Ledger/LevelUp.lua) over the cached recipes and the trainer's;
-- the cost is the planner's net (materials at your cost basis or market value, minus what the crafted items sell for
-- after the cut at your own sell chance), counted in the payback.
local A = FAL
local L = A.L
local RS = {}
A.RecipeSources = RS

RS.MAX_SEEN = 3
RS.KIND = { v = "vendor", d = "drop", q = "quest", f = "forever" }
-- A trainer recipe teaches at about this many skill points below the skill its yellow colour starts at: the usual gap
-- of the recipes a recipe item teaches (the mode, about 38%: 618 of 1,642), the only guide the client's tables give.
RS.TRAINER_GAP = 20
-- The client's names of the standings (FACTION_STANDING_LABEL1..8) when it has them, else these.
RS.STANDINGS = { "Hated", "Hostile", "Unfriendly", "Neutral", "Friendly", "Honored", "Revered", "Exalted" }

local decoded = {}

-- The static data table (Data/RecipeSources.lua), built on first use so that a session with the module off never
-- holds it: the data file only defines A.RecipeDataBuild, which is called once and dropped.
function RS.Data()
  local D = A.RecipeData
  if not D and A.RecipeDataBuild then
    D = A.RecipeDataBuild()
    A.RecipeData = D
    A.RecipeDataBuild = nil
  end
  return D
end

-- The static row of a recipe item, decoded: { itemID, prof, skill, kind, spell, out, outQty, reagents =
-- { { itemID, count } }, cost, vendors = { npcID }, mobs = { { npcID, chance % (0: not known) } }, mobCount, quest,
-- faction, rep, forever } or nil. faction = the faction id the item needs (RS.Factions) and rep = the standing id it needs,
-- when it needs one; forever = its drop was seen in Forever.
function RS.Static(itemID)
  local D = RS.Data()
  local raw = D and type(itemID) == "number" and D.recipes[itemID]
  if not raw then return nil end
  local row = decoded[itemID]
  if row then return row end
  row = { itemID = itemID, prof = D.profs[raw[1]], skill = raw[2], kind = RS.KIND[raw[3]], spell = raw[4],
    out = raw[5], outQty = raw[6], cost = raw[8], vendors = raw[9], mobCount = raw[11], quest = raw[12],
    faction = raw[13], rep = raw[14], forever = raw[15] == 1 }
  if raw[7] then
    row.reagents = {}
    for i = 1, #raw[7], 2 do row.reagents[#row.reagents + 1] = { raw[7][i], raw[7][i + 1] } end
  end
  if raw[10] then
    row.mobs = {}
    for i = 1, #raw[10], 2 do row.mobs[#row.mobs + 1] = { raw[10][i], raw[10][i + 1] } end
  end
  decoded[itemID] = row
  return row
end

local trainerDecoded = {}

-- The static row of a trainer recipe (a profession spell no recipe item teaches), decoded: { trainer = true, spell,
-- prof, skill (MinSkillLineRank, or the skill a Forever trainer asked, where the data has a real one, skillEst = false;
-- else an estimate: yellow - RS.TRAINER_GAP, at least 1, skillEst = true), yellow, grey, th = { orange (the real skill, or
-- nil), yellow, grey } (the colour thresholds as LevelUp.CleanThresholds reads them: green is their midpoint), out, outQty
-- (both nil for an enchant, which makes no item: FAL-572), reagents = { { itemID, count } }, cost and trainerFee (the
-- copper a Forever trainer asked, nil when no player saw it), kind = "trainer" } or nil. No itemID: no recipe item.
function RS.StaticTrainer(spell)
  local D = RS.Data()
  local raw = D and D.trainer and D.trainer[spell]
  if not raw then return nil end
  local row = trainerDecoded[spell]
  if row then return row end
  row = { trainer = true, kind = "trainer", spell = spell, prof = D.profs[raw[1]], yellow = raw[2], grey = raw[3],
    skill = raw[7] or math.max(1, raw[2] - RS.TRAINER_GAP), skillEst = raw[7] == nil, out = raw[4], outQty = raw[5],
    reagents = {}, th = { orange = raw[7], yellow = raw[2], grey = raw[3] }, cost = raw[8], trainerFee = raw[8] }
  for i = 1, #raw[6], 2 do row.reagents[#row.reagents + 1] = { raw[6][i], raw[6][i + 1] } end
  trainerDecoded[spell] = row
  return row
end

local levelsDecoded, levelsDecodedFor = {}, nil

-- The static skill-up thresholds of a recipe spell (the spell a recipe item teaches, a trainer's or one learned with the
-- profession), as LevelUp.CleanThresholds returns them: { orange (the skill it needs, nil where the data has only the
-- placeholder), yellow, green (the midpoint), grey }, or nil for a spell the data has no colours for. One shared table
-- per spell, do not change it.
function RS.StaticLevels(spell)
  local D = RS.Data()
  if not (D and type(spell) == "number") then return nil end
  if levelsDecodedFor ~= D then levelsDecoded, levelsDecodedFor = {}, D end
  local th = levelsDecoded[spell]
  if th == nil then
    local raw, t = D.levels and D.levels[spell], D.trainer and D.trainer[spell] or D.starter and D.starter[spell]
    if raw then th = A.LevelUp.CleanThresholds({ yellow = raw[1], grey = raw[2], orange = raw[3] })
    elseif t then th = A.LevelUp.CleanThresholds({ yellow = t[2], grey = t[3], orange = t[7] }) end
    levelsDecoded[spell] = th or false
  end
  return th or nil
end

-- The thresholds of a recipe spell: SkillUp Forever's (Integration/SkillUp.lua) when it is loaded and knows the spell, else
-- the static data's (RS.StaticLevels), else nil. As LevelUp.CleanThresholds returns them; a shared table, do not change it.
function RS.Levels(spell)
  return A.SkillUp.Levels(spell) or RS.StaticLevels(spell)
end

local overlay, overlayVersion = {}, nil

-- A trainer row as it is now: RS.StaticTrainer's, with what SkillUp Forever answers over it (FAL-497): the skill the trainer
-- asks (skill, skillEst false), the trainer's fee as cost and trainerFee, and its colour thresholds as th. The static row
-- itself when SkillUp answers nothing for the spell. A shared table per spell until SkillUp's answers change, do not
-- change it.
function RS.Trainer(spell)
  local st = RS.StaticTrainer(spell)
  if not st then return nil end
  local SU = A.SkillUp
  if overlayVersion ~= SU.Version() then overlay, overlayVersion = {}, SU.Version() end
  local row = overlay[spell]
  if row == nil then
    local req, th = SU.Requirement(spell), SU.Levels(spell)
    row = false
    if req or th then
      row = {}
      for k, v in pairs(st) do row[k] = v end
      if req then
        row.skill, row.skillEst = req.skill, false
        if req.fee then row.cost, row.trainerFee = req.fee, req.fee end
      end
      if th then row.th = th end
    end
    overlay[spell] = row
  end
  return row or st
end

local trainerPlanned, trainerPlannedFor = {}, nil
local starterPlanned, starterPlannedFor = {}, nil

local function ofProf(rows, prof)
  local out = {}
  for spell, rec in pairs(rows) do
    if not prof or rec.p == prof then out[spell] = rec end
  end
  return out
end

-- The trainer recipes of one profession as the level up planner reads recipes (LevelUp.Plan opts.recipes: [spell] =
-- { o = product (nil for an enchant), q = units per craft, r = { { itemID, count } }, p = profession, th = { orange (nil when unknown),
-- yellow, grey } (below yellow every craft is orange), tr = true }), skill-up colours known without the profession window ever opened. prof
-- nil: every profession. A fresh table each call; the rows inside are built once per data table and shared, do not
-- change them.
function RS.TrainerRecipes(prof)
  local D = RS.Data()
  if trainerPlannedFor ~= D then
    trainerPlanned, trainerPlannedFor = {}, D
    for spell in pairs(D and D.trainer or {}) do
      local row = RS.StaticTrainer(spell)
      trainerPlanned[spell] = { o = row.out, q = row.outQty, r = row.reagents, p = row.prof, th = row.th, tr = true }
    end
  end
  return ofProf(trainerPlanned, prof)
end

-- The recipes learned with a profession (the data's starter table, FAL-566), in the same shape with st = true in place of
-- tr: everyone with the profession knows them, so the climb from skill 1 starts on them. prof nil: every profession. A
-- fresh table each call; the rows inside are shared, do not change them.
function RS.StarterRecipes(prof)
  local D = RS.Data()
  if starterPlannedFor ~= D then
    starterPlanned, starterPlannedFor = {}, D
    for spell, raw in pairs(D and D.starter or {}) do
      local rec = { o = raw[4], q = raw[5], r = {}, p = D.profs[raw[1]], th = { orange = raw[7], yellow = raw[2], grey = raw[3] }, st = true }
      for i = 1, #raw[6], 2 do rec.r[#rec.r + 1] = { raw[6][i], raw[6][i + 1] } end
      starterPlanned[spell] = rec
    end
  end
  return ofProf(starterPlanned, prof)
end

local cdProducts, cdProductsFor = {}, nil

-- The products of the recipe data's cooldown crafts (FAL-562: a recipe item whose spell Cooldowns.IsCraft knows, such as
-- the transmutes and Mooncloth): { [itemID] = true }, built once per data table. The level up planner prices them as a
-- reagent at what you pay, never at what making one cost. Shared, do not change it.
function RS.CooldownProducts()
  local D = RS.Data()
  if cdProductsFor ~= D then
    cdProducts, cdProductsFor = {}, D
    for _, raw in pairs(D and D.recipes or {}) do
      if raw[5] and A.Cooldowns.IsCraft(raw[4]) then cdProducts[raw[5]] = true end
    end
  end
  return cdProducts
end

-- Product item -> the recipe item that teaches it (the lowest id when several do), from the static rows; built on
-- first use. Recipes with no product or no materials (enchants) are not in it.
local byProduct
function RS.StaticByProduct(itemID)
  if not byProduct then
    byProduct = {}
    local D = RS.Data()
    for rid, raw in pairs(D and D.recipes or {}) do
      local out = raw[5]
      if out and raw[7] and (not byProduct[out] or rid < byProduct[out]) then byProduct[out] = rid end
    end
  end
  local rid = byProduct[itemID]
  return rid and RS.Static(rid) or nil
end

-- The player's faction as the data writes it ("A", "H"), or nil.
local function myFaction()
  local f = A.Util.House():match("%-(%a+)$")
  return (f == "Alliance" and "A") or (f == "Horde" and "H") or nil
end

-- The name of what a shipped vendor asks besides gold (a currency id, or minus an item id): the client's own (its
-- language, as a merchant shows it), else the data's English one; second, true when it is the client's.
local function currencyName(D, id)
  local ok, name = false, nil
  if id > 0 then
    if C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo then ok, name = pcall(C_CurrencyInfo.GetCurrencyInfo, id) end
    name = type(name) == "table" and name.name
  elseif GetItemInfo then
    ok, name = pcall(GetItemInfo, -id)
  end
  if ok and type(name) == "string" and name ~= "" then return name, true end
  return D.currencies[id], false
end

local shipped, shippedFac, shippedData = {}, nil, nil

-- The vendors players saw selling a recipe item in Forever (the data's sold), as RS.Seen lists them with t = 0 and
-- shipped = true: the player's own side first, then both, then the other. One shared list per item and side, kept
-- only once every cost's name is the client's (an item the client has not cached yet reads English until it has).
local function shippedSeen(itemID)
  local D = RS.Data()
  local raw = D and D.sold and D.sold[itemID]
  if not raw then return nil end
  local fac = myFaction() or ""
  if shippedFac ~= fac or shippedData ~= D then shipped, shippedFac, shippedData = {}, fac, D end
  local out = shipped[itemID]
  if out then return out end
  out = {}
  local keep = true
  for i, v in ipairs(raw) do
    local r = (v[7] == fac and 0) or ((v[7] == "" or fac == "") and 1) or 2
    local cur, client
    if v[5] then
      cur, client = currencyName(D, v[5])
      keep = keep and client
    end
    out[i] = { npc = v[1], name = v[2], zone = D.zones[v[3]], price = v[4], currency = cur, amount = v[6], t = 0,
      shipped = true, r = r, i = i }
  end
  table.sort(out, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.i < b.i end)
  if keep then shipped[itemID] = out end
  return out
end

-- The vendors that sold a recipe item: those the player saw in game, newest first, then those players saw in Forever
-- (shippedSeen) at an NPC the player has not seen: { { npc, name, zone, price, currency, amount, t, shipped } }.
-- A list with no vendor of the player's own is shipped's shared one, do not change it.
function RS.Seen(db, itemID)
  local s = type(db.recipeSeen) == "table" and db.recipeSeen[itemID]
  local ship = shippedSeen(itemID)
  if type(s) ~= "table" or next(s) == nil then return ship end
  local out, mine = {}, {}
  for npc, e in pairs(s) do
    if type(e) == "table" then
      out[#out + 1] = { npc = npc, name = e.n, zone = e.z, price = e.c, currency = e.cur, amount = e.amt, t = e.t or 0 }
      mine[npc] = true
    end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t > b.t end return tostring(a.npc) < tostring(b.npc) end)
  for _, e in ipairs(ship or {}) do if not mine[e.npc] then out[#out + 1] = e end end
  if #out == 0 then return nil end
  return out
end

-- The recipe item as the summary shows it: the static row with what was seen in game over it. seen (when a
-- vendor sold it) makes it a vendor recipe at the highest gold price the player saw, else the highest a Forever
-- vendor asked (a reputation discount is not the price everyone pays, but a price the player saw is theirs);
-- confirmed = seen in game. nil when the item is neither in the data nor seen.
function RS.Get(db, itemID)
  local st, seen = RS.Static(itemID), RS.Seen(db, itemID)
  if not seen then return st end
  local row = {}
  for k, v in pairs(st or { itemID = itemID }) do row[k] = v end
  row.kind, row.seen, row.confirmed, row.cost = "vendor", seen, true, nil
  row.mobs, row.mobCount, row.quest, row.vendors = nil, nil, nil, nil
  local shippedCost
  for _, s in ipairs(seen) do
    local p = type(s.price) == "number" and s.price > 0 and s.price
    if p and s.shipped then
      if not shippedCost or p > shippedCost then shippedCost = p end
    elseif p and (not row.cost or p > row.cost) then
      row.cost = p
    end
  end
  row.cost = row.cost or shippedCost
  return row
end

-- Records one recipe item on a merchant's list. info: { name, zone, price, currency, amount }.
function RS.RecordSeen(db, itemID, npc, info, now)
  if type(itemID) ~= "number" or npc == nil or type(info) ~= "table" then return false end
  if type(db.recipeSeen) ~= "table" then db.recipeSeen = {} end
  local s = db.recipeSeen[itemID]
  if type(s) ~= "table" then s = {}; db.recipeSeen[itemID] = s end
  s[npc] = { n = info.name, z = info.zone, c = (type(info.price) == "number" and info.price > 0) and info.price or nil,
    cur = info.currency, amt = info.amount, t = now }
  local n, oldest, oldT = 0, nil, nil
  for k, e in pairs(s) do
    n = n + 1
    local t = type(e) == "table" and e.t or 0
    if k ~= npc and (not oldT or t < oldT) then oldest, oldT = k, t end
  end
  if n > RS.MAX_SEEN and oldest ~= nil then s[oldest] = nil end
  return true
end

function RS.MarkKnown(db, char, recipeID)
  if type(char) ~= "string" or type(recipeID) ~= "number" then return end
  if type(db.knownRecipes) ~= "table" then db.knownRecipes = {} end
  local k = db.knownRecipes[char]
  if type(k) ~= "table" then k = {}; db.knownRecipes[char] = k end
  k[recipeID] = true
end

-- ## Who knows it --------------------------------------------------------------------------------------------

-- SkillUp Forever's characters (FAL-503) as ours: { [our character] = SkillUp's key }. A SkillUp key is ours when it is
-- the key of a character we have anything on (a profession reading, a known recipe, an inventory, a gold or worth record), or
-- when its name part names exactly one of ours (the way DB.RepairKeys matches "First-Realm" to "First Surname-Realm");
-- a key no character of ours matches stands for itself, and is listed in `extra`. Read-only: nothing here is saved.
-- A memo per SkillUp stamp and data version.
local suMap
function RS.SkillUpChars(db)
  local SU = A.SkillUp
  local stamp, dv = SU.Stamp(), A.Data.version
  if suMap and suMap.db == db and suMap.stamp == stamp and suMap.dv == dv then return suMap end
  local m = { db = db, stamp = stamp, dv = dv, toSU = {}, extra = {} }
  suMap = m
  local list = SU.Characters()
  if not list or #list == 0 then return m end
  local ours = {}
  for _, store in ipairs({ db.profSkill, db.knownRecipes, db.inv, db.worth, db.gold }) do
    if type(store) == "table" then for c in pairs(store) do if type(c) == "string" then ours[c] = true end end end
  end
  local function nameOf(k) return k:match("^([^%-]*)%-") end
  for _, key in ipairs(list) do
    local mine = ours[key] and key
    if not mine then
      local n, found, count = nameOf(key), nil, 0
      if n and n ~= "" then
        for c in pairs(ours) do
          local cn = nameOf(c)
          if cn and (cn == n or cn:sub(1, #n + 1) == n .. " ") then found, count = c, count + 1 end
        end
      end
      if count == 1 then mine = found end
    end
    if mine and not m.toSU[mine] then
      m.toSU[mine] = key
    elseif not mine then
      m.toSU[key] = key
      m.extra[#m.extra + 1] = key
    end
  end
  return m
end

-- true when SkillUp Forever says character `char` (ours, RS.Chars form) learned the spell.
function RS.SkillUpKnows(db, char, spell)
  local key = RS.SkillUpChars(db).toSU[char]
  return key ~= nil and A.SkillUp.Knows(key, spell) == true
end

-- true when SkillUp Forever says some character learned the spell (not one this character can share nothing with,
-- Util.Unreachable: FAL-649).
function RS.SkillUpAnyKnows(db, spell)
  for c, key in pairs(RS.SkillUpChars(db).toSU) do
    if not A.Util.Unreachable(c) and A.SkillUp.Knows(key, spell) == true then return true end
  end
  return false
end

-- Your characters the summary asks about: those with a profession reading or a known recipe, and SkillUp Forever's
-- (RS.SkillUpChars), sorted. Not those this character can share nothing with (Util.Unreachable: the other side of the
-- Hardcore line, Self-Found).
function RS.Chars(db)
  local set, out = {}, {}
  for _, store in ipairs({ db.profSkill, db.knownRecipes }) do
    if type(store) == "table" then for c in pairs(store) do if type(c) == "string" then set[c] = true end end end
  end
  for c in pairs(RS.SkillUpChars(db).toSU) do set[c] = true end
  for c in pairs(set) do if not A.Util.Unreachable(c) then out[#out + 1] = c end end
  table.sort(out)
  return out
end

-- fn(row) -> true when char knows the row's recipe: our scans (knownRecipes, the recipe cache's knowers) or SkillUp Forever's
-- learned recipes, read at the time and never saved (FAL-503). A trainer row
-- also counts as known when the character knows another recipe that makes the same product (the set of those products
-- is built on the first trainer row asked, not for recipe items).
function RS.Knower(db, char)
  local own = type(db.knownRecipes) == "table" and db.knownRecipes[char]
  own = type(own) == "table" and own or nil
  local cache = type(db.recipes) == "table" and db.recipes or {}
  local products
  local function knows(id)
    if own and own[id] then return true end
    local rec = cache[id]
    if type(rec) == "table" and type(rec.kb) == "table" and rec.kb[char] == true then return true end
    return RS.SkillUpKnows(db, char, id)
  end
  return function(row)
    local id = row.spell
    if not id then return false end
    if knows(id) then return true end
    if row.trainer and row.out then
      if not products then
        products = {}
        for rid, rec in pairs(cache) do
          if type(rec) == "table" and type(rec.o) == "number" and knows(rid) then products[rec.o] = true end
        end
      end
      return products[row.out] == true
    end
    return false
  end
end

-- char's skill in prof (Crafting.Skill), memoised in skills = { [char] = { [prof] = skill or false } } when given:
-- a missing skill is looked up once per character and profession.
local function skillOf(db, char, prof, skills)
  if not skills then return A.Crafting.Skill(db, char, prof) end
  local per = skills[char]
  if not per then per = {}; skills[char] = per end
  local s = per[prof]
  if s == nil then
    s = A.Crafting.Skill(db, char, prof)
    s = type(s) == "number" and s or false
    per[prof] = s
  end
  return s or nil
end

-- known, can, short: the characters (of chars, default RS.Chars) that know the row's recipe, those that do not but
-- have its profession at the skill it needs, and those with the skill whose recorded standing is below the one the
-- recipe needs (a standing nobody recorded does not count against a character). knowers: optional { [char] = RS.Knower
-- fn }, skills: optional skill memo (skillOf), both reused across rows.
function RS.Who(db, row, chars, knowers, skills)
  local known, can, short = {}, {}, {}
  local rep = type(db.reputation) == "table" and row.faction and row.rep and db.reputation
  for _, c in ipairs(chars or RS.Chars(db)) do
    local k = knowers and knowers[c]
    if not k then k = RS.Knower(db, c); if knowers then knowers[c] = k end end
    if k(row) then known[#known + 1] = c
    elseif row.prof and row.skill then
      local s = skillOf(db, c, row.prof, skills)
      if s and s >= row.skill then
        local r = rep and rep[c]
        local st = type(r) == "table" and r[row.faction]
        if type(st) == "number" and st < row.rep then short[#short + 1] = c else can[#can + 1] = c end
      end
    end
  end
  return known, can, short
end

-- ## Profit and payback ----------------------------------------------------------------------------------------

-- The craft the recipe teaches as Crafting.Breakdown reads it: the recipe cache's copy when a profession window
-- stored it, else the static product and materials. nil for recipes with no product (enchants).
function RS.Recipe(db, row)
  local rec = row.spell and type(db.recipes) == "table" and db.recipes[row.spell]
  if type(rec) == "table" and type(rec.o) == "number" and type(rec.r) == "table" and #rec.r > 0 then return rec end
  if row.out and row.reagents and #row.reagents > 0 then
    return { o = row.out, q = row.outQty or 1, r = row.reagents, p = row.prof, th = row.th }
  end
  return nil
end

-- How a crafted item is made, for its tooltip: { rec (Crafting.Breakdown's recipe), spell (its recipe id, nil for none), prof, known = {chars that know the
-- recipe}, chars } or nil. The recipe cache first (Crafting.ByProduct), then, with useStatic, the static rows.
function RS.CraftOf(db, itemID, useStatic)
  local spell, rec, prof = A.Crafting.ByProduct(db, itemID)
  if spell then prof = rec.p
  elseif useStatic then
    local row = RS.StaticByProduct(itemID)
    rec = row and RS.Recipe(db, row)
    if rec and rec.o ~= itemID then rec = nil end
    if not rec then return nil end
    spell, prof = row.spell, row.prof
  else
    return nil
  end
  local chars, known = RS.Chars(db), {}
  if spell then
    for _, c in ipairs(chars) do
      if RS.Knower(db, c)({ spell = spell }) then known[#known + 1] = c end
    end
  end
  return { rec = rec, spell = spell, prof = prof, known = known, chars = chars }
end

local function lower(best, v)
  if type(v) == "number" and v > 0 and (not best or v < best) then return v end
  return best
end

-- What the recipe costs you: the lowest of its Auctionator price (ahPrice), the vendor's gold price and the gold its
-- Merchant's Favor costs (favorGold). nil without any.
function RS.Price(row, ahPrice, favorGold)
  return lower(lower(lower(nil, ahPrice), row.cost), favorGold)
end

RS.FAVOR_TTL = 60 -- seconds RS.FavorRate is kept
local favorRate, favorDB, favorT

-- Merchant's Favor as Crates prices it: { name = the currency's name as the merchant shows it, gold = copper per
-- Favor at the cheapest crate fill (Favor.Crates) }, or nil when no crate has a priced fill and a known Favor. Kept
-- RS.FAVOR_TTL seconds per db.
function RS.FavorRate(db, now)
  now = now or time()
  if favorDB == db and favorT and now - favorT < RS.FAVOR_TTL then return favorRate end
  favorDB, favorT, favorRate = db, now, nil
  local F = A.Favor
  local best = F and F.Crates(db, now)[1]
  if not (best and best.perFavor) then return nil end
  local info = C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo and select(2, pcall(C_CurrencyInfo.GetCurrencyInfo, F.CURRENCY))
  local name = type(info) == "table" and type(info.name) == "string" and info.name ~= "" and info.name or "Merchant's Favor"
  favorRate = { name = name, gold = best.perFavor }
  return favorRate
end

-- The Merchant's Favor a vendor seen in game asks for the row's recipe (the highest amount seen), or nil.
function RS.FavorCost(row, favorName)
  local amt
  for _, s in ipairs(row.seen or {}) do
    if s.currency == favorName and type(s.amount) == "number" and s.amount > 0 and (not amt or s.amount > amt) then amt = s.amount end
  end
  return amt
end

-- Crafts until the recipe has paid for itself, or nil (no price, or a craft makes nothing).
function RS.Payback(price, profit)
  if type(price) ~= "number" or price <= 0 or type(profit) ~= "number" or profit <= 0 then return nil end
  return math.ceil(price / profit)
end

-- ## Skill climb -----------------------------------------------------------------------------------------------

-- The cached recipe `rec` (keyed by its spell id) as the planner reads it: itself when it has thresholds of its own, else a
-- copy with SkillUp Forever's or the static ones (RS.Levels) when there are any, and levels = those thresholds (nil
-- otherwise).
local function withLevels(id, rec)
  if A.LevelUp.CleanThresholds(rec.th) then return rec end
  local levels = RS.Levels(id)
  if not levels then return rec end
  local copy = {}
  for k, v in pairs(rec) do copy[k] = v end
  copy.th = levels
  return copy, levels
end

-- The recipes of the recipe cache and the enchants (cached, default LevelUp.Recipes(db)) as LevelUp.Plan's opts.recipes reads them: a
-- recipe with no thresholds of its own takes SkillUp Forever's or the static ones (RS.Levels), so one seen only at some
-- colours, or at none, plans exactly. A recipe whose real orange threshold is above 1 and that has no lo of its own gets it
-- as lo, as ClimbRecipes does. A fresh table; the recipes with thresholds and no lo to add are the cache's own.
function RS.PlanRecipes(db, cached)
  local out = {}
  for id, rec in pairs(cached or A.LevelUp.Recipes(db)) do
    if type(rec) == "table" then
      local th = A.LevelUp.CleanThresholds(rec.th)
      local static
      rec, static = withLevels(id, rec)
      th = static or th
      if rec.lo == nil and th and th.orange and th.orange > 1 then
        local copy = {}
        for k, v in pairs(rec) do copy[k] = v end
        copy.lo = th.orange
        rec = copy
      end
    end
    out[id] = rec
  end
  return out
end

-- The spells some character of db knows: the recipe scans' knownRecipes and the recipe cache's knowers, those on the
-- other side of the Hardcore line left out (U.Unreachable). { [spell] = true }.
function RS.KnownSpells(db)
  local set = {}
  if type(db.knownRecipes) == "table" then
    for c, own in pairs(db.knownRecipes) do
      if type(own) == "table" and not A.Util.Unreachable(c) then for id, v in pairs(own) do if v then set[id] = true end end end
    end
  end
  if type(db.recipes) == "table" then
    for id, rec in pairs(db.recipes) do
      if type(rec) == "table" and type(rec.kb) == "table" then
        for c in pairs(rec.kb) do
          if not A.Util.Unreachable(c) then set[id] = true; break end
        end
      end
    end
  end
  return set
end

-- The lowest yellow skill of prof's trainer recipes (TrainerRecipes rows).
local function lowestYellow(trainer, prof)
  local lowest
  for _, rec in pairs(trainer) do
    if rec.p == prof and (not lowest or rec.th.yellow < lowest) then lowest = rec.th.yellow end
  end
  return lowest
end

-- A trainer recipe (a TrainerRecipes row) as a climb reads it: a copy with RS.Trainer's colours and its taught-at skill as
-- lo, loEst when that is an estimate (the profession's lowest-yellow recipes, at `lowest`, then lo 1: a new character
-- must be able to learn them). Also returns the trainer's fee: SkillUp Forever's, else the one players saw in Forever.
local function trainerClimbRow(spell, rec, lowest)
  local copy = {}
  for k, v in pairs(rec) do copy[k] = v end
  local row = RS.Trainer(spell)
  copy.th = row.th
  if not row.skillEst then copy.lo = row.skill
  else copy.lo, copy.loEst = rec.th.yellow <= lowest and 1 or math.max(1, rec.th.yellow - RS.TRAINER_GAP), true end
  return copy, row.trainerFee
end

-- The recipes the planner climbs prof with: the cached recipes of the profession (the recipe cache and the enchants,
-- LevelUp.Recipes) and the trainer's (TrainerRecipes). A
-- cached recipe wins over a trainer recipe of the same spell, or of the same product when it has colours to plan with.
-- A cached recipe whose orange threshold is known (the skill it is learned at), else the lowest skill a colour was seen
-- at (rec.d), gets it as lo, so the climb never crafts it below that. A cached recipe with no thresholds of its own gets
-- SkillUp Forever's or the static ones (RS.Levels): exact colours for a recipe whose colours no profession window gave.
-- A trainer recipe (RS.Trainer: SkillUp's answer over the static row) gets its taught-at skill as lo (loEst when that is an
-- estimate) and its colours from SkillUp when it answers, except the profession's
-- lowest-yellow recipes without a real skill, which a new character must be able to learn: lo 1 (also an estimate).
-- Without lo the plan from skill 1 would craft every recipe of the profession at once. The recipes learned with the
-- profession (StarterRecipes, FAL-566) come in too, unless cached: no lo and no fee (everyone with the profession knows
-- them), SkillUp's colours when it answers. cached: LevelUp.Recipes(db) (default), trainer: RS.TrainerRecipes()
-- (default), given once for several professions.
function RS.ClimbRecipes(db, prof, cached, trainer)
  local LU = A.LevelUp
  local out, made = {}, {}
  for id, rec in pairs(cached or A.LevelUp.Recipes(db)) do
    if type(rec) == "table" and rec.p == prof then
      local th = LU.CleanThresholds(rec.th)
      local levels
      rec, levels = withLevels(id, rec)
      if levels then th = levels end
      local lo = th and th.orange
      if not lo and type(rec.d) == "table" then -- no orange threshold: the lowest skill a colour was seen at
        for _, r in pairs(rec.d) do
          if type(r) == "table" and type(r[1]) == "number" and (not lo or r[1] < lo) then lo = r[1] end
        end
      end
      if lo and lo > 1 then
        local copy = {}
        for k, v in pairs(rec) do copy[k] = v end
        copy.lo = lo
        rec = copy
      end
      out[id] = rec
      if type(rec.o) == "number" and (th or (type(rec.d) == "table" and next(rec.d))) then made[rec.o] = true end
    end
  end
  trainer = trainer or RS.TrainerRecipes(prof)
  local known -- the spells some character knows, built when a trainer recipe has a fee to skip
  local lowest = lowestYellow(trainer, prof)
  for spell, rec in pairs(trainer) do
    if rec.p == prof and not out[spell] and not made[rec.o] then
      local copy, fee = trainerClimbRow(spell, rec, lowest)
      if fee then -- the trainer's price, paid once for a recipe nobody knows (the planner pays it with the first step)
        known = known or RS.KnownSpells(db)
        if not (known[spell] or RS.SkillUpAnyKnows(db, spell)) then copy.fee = fee end
      end
      out[spell] = copy
    end
  end
  for spell, rec in pairs(RS.StartRecipes(prof)) do
    if not out[spell] and not made[rec.o] then out[spell] = rec end
  end
  return out
end

-- The recipes learned with prof (StarterRecipes) with SkillUp Forever's colours when it answers: { [spell] = rec }. A
-- fresh table; a row SkillUp does not answer for is the shared one, do not change it.
function RS.StartRecipes(prof)
  local out = {}
  for spell, rec in pairs(RS.StarterRecipes(prof)) do
    local th = A.SkillUp.Levels(spell)
    if th then
      local copy = {}
      for k, v in pairs(rec) do copy[k] = v end
      copy.th, rec = th, copy
    end
    out[spell] = rec
  end
  return out
end

-- The recipes of prof (the data's English name) there is a way to learn, for the level up planner (FAL-608):
-- { [spell] = { rec, ways = { trainer = { cost }, vendor = { cost, itemID, classic }, ah = { cost, itemID } } } }. rec is
-- in the planner's shape (TrainerRecipes'), lo the skill it is learned at (loEst: an estimate). The trainer's way
-- (trainerClimbRow) costs its fee, nil when SkillUp Forever gave none. A recipe item has a vendor way when a vendor sells it
-- for gold (RS.Get: the highest price seen in game, else the Classic data's, classic = true) and it needs no standing,
-- and an AH way at ahPrice(itemID) -> its AH price; its colours are the recipe cache's, else RS.Levels'. A spell two recipe
-- items teach keeps the cheaper of each way. Memoised per db, prof and ahPrice until the data version, the recipe cache,
-- the price history or SkillUp Forever's data moves: the result is shared, do not change it.
function RS.LearnRecipes(db, prof, ahPrice)
  local D = RS.Data()
  if not D then return {} end
  local LU, H = A.LevelUp, A.History
  local memo = A.Data.Memo(db, "learnRecipes", function() return {} end)
  local stamp = table.concat({ LU.RecipesStamp(db), tostring(H.Stamp()), tostring(A.SkillUp.Version()) }, "|")
  local hit = memo[prof]
  if hit and hit.stamp == stamp and hit.ahPrice == ahPrice then return hit.out end
  local out = {}
  local trainer = RS.TrainerRecipes(prof)
  local lowest = lowestYellow(trainer, prof)
  for spell, rec in pairs(trainer) do
    local copy, fee = trainerClimbRow(spell, rec, lowest)
    out[spell] = { rec = copy, ways = { trainer = { cost = fee } } }
  end
  local cache = type(db.recipes) == "table" and db.recipes or {}
  for itemID, raw in pairs(D.recipes) do
    if D.profs[raw[1]] == prof then
      local row = RS.Get(db, itemID)
      local spell = row.spell
      local cached = spell and type(cache[spell]) == "table" and cache[spell] or nil
      local craft = RS.Recipe(db, row)
      local r = craft and craft.r or row.reagents
      local th = LU.CleanThresholds(cached and cached.th) or (spell and RS.Levels(spell))
      local seen = cached and type(cached.d) == "table" and next(cached.d) and cached.d or nil
      if spell and type(r) == "table" and #r > 0 and (th or seen) then
        local vendor = (row.seen or row.kind == "vendor") and not row.faction and type(row.cost) == "number" and row.cost > 0
          and row.cost or nil
        local ah = ahPrice and ahPrice(itemID)
        ah = type(ah) == "number" and ah > 0 and ah or nil
        if vendor or ah then
          local e = out[spell]
          if not e then
            e = { rec = { o = craft and craft.o, q = craft and craft.q, r = r, p = prof, th = th, d = seen, lo = tonumber(row.skill) },
              ways = {} }
            out[spell] = e
          end
          if vendor and not (e.ways.vendor and e.ways.vendor.cost <= vendor) then
            e.ways.vendor = { cost = vendor, itemID = itemID, classic = not row.confirmed }
          end
          if ah and not (e.ways.ah and e.ways.ah.cost <= ah) then e.ways.ah = { cost = ah, itemID = itemID } end
        end
      end
    end
  end
  memo[prof] = { stamp = stamp, ahPrice = ahPrice, out = out }
  return out
end

-- The climb curves of wants = { [prof] = { [from skill] = highest skill asked } }: one planner run per profession and
-- start, not per recipe: the plan to the highest skill passes every lower one, and LevelUp.Plan's opts.curve gives the
-- net cost at each. src: { costOf, marketOf, chanceOf, volumeOf, vendorOf, verdictOf, cut, now } (LevelUp.Sources); src.memo = true keeps the curves
-- until the data version, the recipes (LevelUp.RecipesStamp: the cache's count, the enchants and their colours), the price
-- data (History.Stamp), SkillUp's answers or the hour moves, per prof:from:top.
-- Returns { [prof] = { [from] = { net = { [skill] = copper }, est = { [skill] = true when a step is an estimate }, to
-- (highest skill reached), stuckAt, why, fee = { [skill] = the trainer fees in that net } } } }.
function RS.Climbs(db, wants, src, cached)
  local LU = A.LevelUp
  local memo
  if src.memo then
    local now = src.now or time()
    memo = A.Data.Memo(db, "recipeClimbs", function() return {} end)
    local stamp = table.concat({ LU.RecipesStamp(db), tostring(A.History.Stamp()), tostring(math.floor(now / 3600)),
      tostring(A.SkillUp.Version()) }, "|")
    if memo.stamp ~= stamp then memo.stamp, memo.curves = stamp, {} end
  end
  cached = cached or A.LevelUp.Recipes(db)
  local trainer = RS.TrainerRecipes()
  local out = {}
  for prof, froms in pairs(wants) do
    local recipes
    out[prof] = {}
    for from, top in pairs(froms) do
      local key = memo and (prof .. ":" .. from .. ":" .. top)
      local c = memo and memo.curves[key]
      if not c then
        recipes = recipes or RS.ClimbRecipes(db, prof, cached, trainer)
        local curve = {}
        local plan = LU.Plan(db, { prof = prof, current = from, target = top, recipes = recipes, held = {}, now = src.now,
          costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, volumeOf = src.volumeOf,
          vendorOf = src.vendorOf, verdictOf = src.verdictOf, cut = src.cut, curve = curve })
        c = { net = curve.net or {}, est = curve.est or {}, fee = curve.fee or {}, to = plan.to, stuckAt = plan.stuckAt, why = plan.why }
        if memo then memo.curves[key] = c end
      end
      out[prof][from] = c
    end
  end
  return out
end

-- What the climb to `skill` costs on a curve of RS.Climbs: net copper (at least 0: a climb that earns money costs
-- nothing), whether it holds an estimate step and the trainer fees in it (copper, 0 for none); or nil, the reason ("no
-- recipes" or "stuck") and the skill it stops at.
function RS.ClimbCost(curve, skill)
  if not curve then return nil end
  local net = curve.net[skill]
  if net then return math.max(0, net), curve.est[skill] == true, curve.fee and curve.fee[skill] or 0 end
  return nil, curve.why == "no recipes" and "no recipes" or "stuck", curve.stuckAt or curve.to
end

-- What getting the recipe item costs: { price, ah, favor, favorGold }. ah = the recipe item's Auctionator price when it
-- has one (ahPrice(itemID) -> that price); favor = the Merchant's Favor a vendor asks for it, favorGold = that Favor in
-- gold at favor.gold (RS.FavorRate); price = the lowest of them and the vendor's gold price (RS.Price), nil without one.
function RS.Offer(row, ahPrice, favor)
  local ah = ahPrice and row.itemID and ahPrice(row.itemID)
  ah = type(ah) == "number" and ah > 0 and ah or nil
  local amt = favor and RS.FavorCost(row, favor.name)
  local favorGold = amt and math.floor(amt * favor.gold + 0.5)
  return { price = RS.Price(row, ah, favorGold), ah = ah, favor = amt, favorGold = favorGold }
end

-- { profit, price, payback, ah, favor, favorGold, product, productQty, productValue, cost } of the row (price, ah, favor, favorGold:
-- RS.Offer); profit nil when a price is missing or it makes no item. product: the item one craft makes (the recipe cache's
-- over the static data's; nil for an enchant), productQty the units of it, productValue its price per unit by `sell` (nil
-- without a price), cost what one craft's materials cost by `buy` (the Crafts row's cost; nil when a material has no
-- price). buy, sell: Crafting.Chains.
function RS.Quote(db, row, buy, sell, ahPrice, favor)
  local rec = RS.Recipe(db, row)
  local profit, value, cost
  if rec then
    local spell = row.spell
    local bd = A.Crafting.Breakdown(rec, buy, nil, sell, spell and { parts = function() return A.Crafting.Parts(spell) end } or nil) -- the Crafts row's cost
    profit, value, cost = bd.profit, bd.unitSell, bd.cost
  end
  local o = RS.Offer(row, ahPrice, favor)
  local product = rec and rec.o or row.out
  return { profit = profit, price = o.price, payback = RS.Payback(o.price, profit), ah = o.ah, favor = o.favor, favorGold = o.favorGold,
    product = product, productQty = product and (rec and rec.q or row.outQty or 1) or nil, productValue = value, cost = cost }
end

-- ## Text ----------------------------------------------------------------------------------------------------

local function npcText(id)
  local D = RS.Data()
  local n = D and D.npcs[id]
  if not n then return nil end
  local zone = n[2] and D.zones[n[2]]
  return zone and (n[1] .. " (" .. zone .. ")") or n[1]
end

-- The row's vendors, those the player can use first: their own faction, then both (or unknown), then the other.
-- The data keeps each faction's vendors in turn, so the stable order inside a group is the data's.
function RS.Vendors(row, fac)
  local D = RS.Data()
  local function rank(id)
    local f = D and D.npcs[id] and D.npcs[id][3] or ""
    if fac and f == fac then return 0 end
    if f == "" or f == "AH" or not fac then return 1 end
    return 2
  end
  local out = {}
  for i, id in ipairs(row.vendors or {}) do out[i] = { id = id, r = rank(id), i = i } end
  table.sort(out, function(a, b) if a.r ~= b.r then return a.r < b.r end return a.i < b.i end)
  for i, v in ipairs(out) do out[i] = v.id end
  return out
end

local function costText(price, currency, amount)
  if type(price) == "number" and price > 0 then return L[" for %s"]:format(A.Util.CoinsShort(price)) end
  if currency then return L[" for %s"]:format((amount and (amount .. " ") or "") .. currency) end
  return ""
end

-- ## Reputation ---------------------------------------------------------------------------------------------------

-- The factions recipe items need: { [factionID] = English name } (Data/RecipeSources.lua defines it outside the built
-- table, so the reputation recorder never builds that).
function RS.Factions() return A.RecipeFactions or {} end

-- The client's own name of a faction, as the recorder read it this session (RS.SetFactionName); the English name
-- from the data until then.
local factionNames = {}
function RS.SetFactionName(id, name)
  if type(id) ~= "number" or type(name) ~= "string" or name == "" or factionNames[id] == name then return false end
  factionNames[id] = name
  return true
end
function RS.FactionName(id) return factionNames[id] or RS.Factions()[id] end

-- The name of a standing id: the client's own word (FACTION_STANDING_LABEL<id>, in its language) when it has one.
function RS.StandingLabel(id)
  local g = type(id) == "number" and _G["FACTION_STANDING_LABEL" .. id]
  return type(g) == "string" and g ~= "" and g or RS.STANDINGS[id] or tostring(id)
end

-- Records the character's standing (1..8) with a faction. Returns true when that changed what was recorded.
function RS.RecordStanding(db, char, faction, standing)
  if type(char) ~= "string" or type(faction) ~= "number" or type(standing) ~= "number" then return false end
  if standing < 1 or standing > #RS.STANDINGS then return false end
  if type(db.reputation) ~= "table" then db.reputation = {} end
  local r = db.reputation[char]
  if type(r) ~= "table" then r = {}; db.reputation[char] = r end
  if r[faction] == standing then return false end
  r[faction] = standing
  return true
end

-- "Needs Honored with Timbermaw Hold" for a row that needs a standing, else nil.
function RS.RepText(row)
  local name = row.faction and row.rep and RS.FactionName(row.faction)
  return name and L["Needs %s with %s"]:format(RS.StandingLabel(row.rep), name) or nil
end

-- What the row's standing asks and how far you are: { faction, name, need (standing id), label, best = { char,
-- standing, label } (the highest standing any of chars recorded), met (best >= need) } or nil for a row that needs none.
function RS.Rep(db, row, chars)
  local name = row.faction and row.rep and RS.FactionName(row.faction)
  if not name then return nil end
  local out = { faction = row.faction, name = name, need = row.rep, label = RS.StandingLabel(row.rep) }
  local all = type(db.reputation) == "table" and db.reputation or {}
  for _, c in ipairs(chars or RS.Chars(db)) do
    local r = all[c]
    local s = type(r) == "table" and r[row.faction]
    if type(s) == "number" and (not out.best or s > out.best.standing or (s == out.best.standing and c < out.best.char)) then
      out.best = { char = c, standing = s, label = RS.StandingLabel(s) }
    end
  end
  out.met = out.best ~= nil and out.best.standing >= row.rep
  return out
end

-- "Your best: Aldric, Friendly" for a row's RS.Rep; "Standing not recorded yet: counted as enough." when none is.
function RS.StandingText(rep, chars)
  if not rep then return nil end
  if not rep.best then return L["Standing not recorded yet: counted as enough."] end
  return L["Your best: %s, %s"]:format(RS.Names({ rep.best.char }, chars, 1), rep.best.label)
end

-- One line: where to learn it. classic = true when it is the Classic data's guess, not seen in Forever. A recipe item
-- that needs a standing says so after the source.
function RS.WhereText(row)
  local text, classic = RS.SourceText(row)
  local need = RS.RepText(row)
  return need and (text .. ". " .. need) or text, classic
end

-- WhereText without the standing.
function RS.SourceText(row)
  if row.kind == "trainer" then return L["Taught by a profession trainer"], false end
  if row.seen then
    local s = row.seen[1]
    local where = s.zone and (tostring(s.name or L["a vendor"]) .. " (" .. s.zone .. ")") or tostring(s.name or L["a vendor"])
    local more = #row.seen > 1 and L[", +%d more"]:format(#row.seen - 1) or ""
    return L["Sold by %s"]:format(where) .. costText(s.price, s.currency, s.amount) .. more, false
  end
  if row.kind == "vendor" then
    local names = {}
    for _, id in ipairs(RS.Vendors(row, myFaction())) do names[#names + 1] = npcText(id) end
    local first = names[1] or L["a vendor"]
    local more = #names > 1 and L[", +%d more"]:format(#names - 1) or ""
    return L["Sold by %s"]:format(first) .. costText(row.cost) .. more, true
  end
  if row.kind == "drop" then
    local classic = not row.forever
    local m = row.mobs and row.mobs[1]
    local who = m and npcText(m[1])
    if not who then return L["Drops in the world"], classic end
    local n = row.mobCount or #row.mobs
    local pct = m[2] > 0 and string.format(" %.1f%%", m[2]) or ""
    return L["Drops from %s"]:format(who) .. pct .. (n > 1 and L[", +%d more"]:format(n - 1) or ""), classic
  end
  if row.kind == "quest" then
    local q = RS.Data().quests[row.quest]
    local who = q and q[1] and npcText(q[1])
    return who and L["Quest from %s"]:format(who) or L["Quest reward"], true
  end
  return L["New in Forever: no vendor seen yet"], false
end

-- How the recipe item is got, in a word: "trainer", "vendor" (a vendor sells it, or one was seen selling it), "drop",
-- "quest", or nil (no source seen yet). Crafts > Can learn filters by it (FAL-611).
function RS.SourceKind(row)
  if row.kind == "trainer" then return "trainer" end
  if row.seen or row.kind == "vendor" then return "vendor" end
  if row.kind == "drop" or row.kind == "quest" then return row.kind end
  return nil
end

-- The source in a word, for a list column too narrow for WhereText (the row's tooltip has the whole line). onAH: the
-- recipe item has an Auctionator price, so it can be bought there too.
function RS.SourceLabel(row, onAH)
  local kind = RS.SourceKind(row)
  local s = kind and ({ trainer = L["Trainer"], vendor = L["Vendor"], drop = L["Drop"], quest = L["Quest"] })[kind]
  if onAH then return s and L["AH, %s"]:format(s) or L["AH"] end
  -- the standing goes after a known source ("Vendor, Honored"; the AH needs none); with no source seen yet the
  -- tooltip has it
  if s and RS.RepText(row) then return L["%s, %s"]:format(s, RS.StandingLabel(row.rep)) end
  return s or L["Not seen yet"]
end

-- Character list for a line: "A, B" or "A, B +3".
function RS.Names(chars, all, max)
  local names = {}
  max = max or 3
  for i, c in ipairs(chars) do
    if i > max then names[#names] = names[#names] .. " +" .. (#chars - max); break end
    names[#names + 1] = A.Inventory.ShortName(c, all)
  end
  return table.concat(names, ", ")
end

-- The same for a list cell, first names only ("Aldric, Bram +3"): Forever names are "Name Surname-Realm", and a row's
-- tooltip names each character in full (FAL-639: two full names did not fit a Known by cell). A first name two of all
-- (the account's characters; default chars) share shows as RS.Names would ("Kor-PvP", "Thalindra Moonwhisper").
local function firstName(c) return (c:match("^(.-)%-") or c):match("^%S+") or c end
function RS.FirstNames(chars, all, max)
  all, max = all or chars, max or 2
  local count = {}
  for _, c in ipairs(all) do local f = firstName(c); count[f] = (count[f] or 0) + 1 end
  local names = {}
  for i, c in ipairs(chars) do
    if i > max then names[#names] = names[#names] .. " +" .. (#chars - max); break end
    local f = firstName(c)
    names[#names + 1] = (count[f] or 0) > 1 and A.Inventory.ShortName(c, all) or f
  end
  return table.concat(names, ", ")
end

-- ## Views -------------------------------------------------------------------------------------------------------

-- What a recipe item's tooltip shows, or nil when it is not a profession recipe we know of: { row, where, classic,
-- known = {chars}, can = {chars}, chars, profit, price, payback, rep (RS.Rep, nil when it needs no standing) }.
function RS.ForTooltip(db, itemID, ahPrice)
  local row = RS.Get(db, itemID)
  if not row then return nil end
  local chars = RS.Chars(db)
  local known, can, short = RS.Who(db, row, chars)
  local where, classic = RS.WhereText(row)
  local buy, sell = A.Crafting.Chains(db)
  local q = RS.Quote(db, row, buy, sell, ahPrice, RS.FavorRate(db))
  return { row = row, where = where, classic = classic, known = known, can = can, short = short, chars = chars,
    profit = q.profit, price = q.price, payback = q.payback, rep = RS.Rep(db, row, chars) }
end

-- The recipe list (Crafts > Can learn): every recipe item none of your characters knows, in any profession, plus
-- those one character knows and another can learn now, and the trainer recipes (profession spells no recipe item
-- teaches) that make an item the same way (a trainer enchant makes none: no row; the climbs still count it). Rows
-- { id = itemID (a trainer row: minus its spell id), itemID (a trainer row: its product), itemName,
-- prof, skill, status, chars, best, who, where, source (SourceLabel), srcKind (SourceKind), classic, kind, ah, favor, favorGold, profit, price,
-- payback, cost (one craft's materials, RS.Quote), rep (RS.Rep, a recipe item that needs a standing), product (the item one craft makes, RS.Quote; nil for an enchant),
-- productQty (its units per craft) and productValue (its price per unit, nil without one) }, and for a trainer row trainer = true, spell and skillEst
-- (the skill is an estimate, RS.TRAINER_GAP, when neither SkillUp Forever nor the data has a real one) and trainerFee (the
-- trainer's fee from SkillUp, which is the row's price, so the payback counts it). status: "can" (chars = the characters with the profession at its skill),
-- "skill" (a character has the profession, below the skill: best = { char, skill } of the highest), "new" (no character
-- has the profession). nameOf(itemID) -> name or nil (loading); favor: RS.FavorRate, to price recipes sold for Merchant's
-- Favor. The rows have no climb yet: RS.AddClimbs gives it to those in the All recipes scope.
function RS.LearnRows(db, buy, sell, ahPrice, nameOf, favor)
  local D = RS.Data()
  local rows = {}
  if not D then return rows end
  local chars = RS.Chars(db)
  local best, knowers, skills = {}, {}, {}
  -- the Who cell has room for first names only ("Aldric 142/175"): Forever names are "Name Surname-Realm"; the
  -- row's tooltip names each character in full
  local first = {}
  for _, c in ipairs(chars) do first[c] = (c:match("^(.-)%-") or c):match("^%S+") or c end
  local function firstNames(list)
    local s = first[list[1]] or list[1]
    if list[2] then s = s .. ", " .. (first[list[2]] or list[2]) end
    if list[3] then s = s .. " +" .. (#list - 2) end
    return s
  end
  for _, c in ipairs(chars) do
    for _, p in ipairs(D.profs) do
      local s = skillOf(db, c, p, skills)
      if s and (not best[p] or s > best[p].skill) then best[p] = { char = c, skill = s } end
    end
  end
  -- status and who of a row for the characters that can learn it
  local function place(row)
    local known, can, short = RS.Who(db, row, chars, knowers, skills)
    if #can == 0 and #known > 0 then return nil end
    local b = best[row.prof]
    local status = #can > 0 and "can" or #short > 0 and "standing" or b and "skill" or "new"
    local who
    if status == "can" then who = firstNames(can)
    elseif status == "standing" then -- the character with the skill and the highest standing: "Aldric is Friendly"
      local top, topS = short[1], db.reputation[short[1]][row.faction]
      for i = 2, #short do
        local st = db.reputation[short[i]][row.faction]
        if st > topS then top, topS = short[i], st end
      end
      who = L["%s is %s"]:format(first[top] or top, RS.StandingLabel(topS))
    elseif status == "skill" then who = L["%s %d/%d"]:format(first[b.char] or b.char, b.skill, row.skill)
    else who = L["New profession"] end
    -- a trainer row's skill is an estimate: its number, the last in the text, reads ~N
    if row.skillEst and status == "skill" then who = (who:gsub("(%d+)$", "~%1")) end
    return status, who, can, b, short
  end
  for itemID in pairs(D.recipes) do
    local row = RS.Get(db, itemID)
    local status, who, can, b, short = place(row)
    if status then
      local q = RS.Quote(db, row, buy, sell, ahPrice, favor)
      local where, classic = RS.WhereText(row)
      rows[#rows + 1] = { id = itemID, itemID = itemID, itemName = nameOf and nameOf(itemID) or nil, prof = row.prof,
        skill = row.skill, status = status, chars = can, short = short, best = status == "skill" and b or nil, who = who, where = where,
        source = RS.SourceLabel(row, q.ah ~= nil), srcKind = RS.SourceKind(row), classic = classic, kind = row.kind, ah = q.ah,
        favor = q.favor, favorGold = q.favorGold, profit = q.profit, price = q.price, payback = q.payback, cost = q.cost,
        product = q.product, productQty = q.productQty, productValue = q.productValue,
        rep = RS.Rep(db, row, chars) }
    end
  end
  for spell in pairs(D.trainer or {}) do
    local row = RS.Trainer(spell)
    local status, who, can, b
    if row.out then status, who, can, b = place(row) end
    if status then
      local q = RS.Quote(db, row, buy, sell, nil, nil)
      rows[#rows + 1] = { id = -spell, itemID = row.out, itemName = nameOf and nameOf(row.out) or nil, prof = row.prof,
        skill = row.skill, skillEst = row.skillEst, status = status, chars = can, best = status == "skill" and b or nil, who = who,
        where = RS.WhereText(row), source = RS.SourceLabel(row), srcKind = "trainer", classic = false, kind = "trainer", trainer = true, spell = spell,
        trainerFee = row.trainerFee, profit = q.profit, price = q.price, payback = q.payback, cost = q.cost }
    end
  end
  return rows
end

-- Gives the "skill" and "new" rows of RS.LearnRows their climb: climb (the net cost to reach the row's skill from your best
-- skill or 1, RS.ClimbCost), climbFrom, climbTo, climbEst (a step is an estimate), climbFee (the trainer fees in the climb,
-- when SkillUp Forever gave a fee to a recipe the climb uses), and when the planner cannot price it
-- climbWhy ("stuck" or "no recipes") and climbStuck (the skill it stops at); payback then counts price + climb. The planner
-- runs once per profession and starting skill, up to the highest skill a row of it needs. src: RS.Climbs's. Call it once
-- per set of rows.
function RS.AddClimbs(db, rows, src)
  local wants = {}
  for _, r in ipairs(rows) do
    if r.status ~= "can" then
      r.climbFrom = r.status == "skill" and r.best.skill or 1
      local w = wants[r.prof]
      if not w then w = {}; wants[r.prof] = w end
      if r.skill > math.max(r.climbFrom, w[r.climbFrom] or 0) then w[r.climbFrom] = r.skill end
    end
  end
  local curves = RS.Climbs(db, wants, src)
  for _, r in ipairs(rows) do
    if r.status ~= "can" then
      r.climbTo = r.skill
      local net, est, extra -- extra: the trainer fees of a priced climb, the skill a stuck one stops at
      if r.skill <= r.climbFrom then net, est = 0, false
      else net, est, extra = RS.ClimbCost(curves[r.prof][r.climbFrom], r.skill) end
      if net then
        r.climb, r.climbEst = net, est
        r.climbFee = extra and extra > 0 and extra or nil
        if r.price then r.payback = RS.Payback(r.price + net, r.profit) end
      else
        r.climbWhy, r.climbStuck = est, extra
      end
    end
  end
end

-- The recipes none of your characters knows, as crafts the Crafts list can price (Crafting.Rows' unlearned): every
-- recipe item of the data that makes an item, whose recipe is not in the recipe cache (those are known: a profession
-- window listed them) and that no character is marked as knowing. Entries { id = the spell it teaches (the recipe id),
-- itemID = the recipe item, row = RS.Get, recipe = { o, q, r, p } the craft, can = the characters with the profession
-- at the skill it needs, nil when none }. Two recipe items that teach one spell give the lower item id's entry.
-- Kept for the data version (A.Data.Changed moves it when a window, a vendor or a setting changes what is known) and db.
local unlearnedMemo
function RS.Unlearned(db)
  local version = A.Data and A.Data.version
  if unlearnedMemo and unlearnedMemo.db == db and unlearnedMemo.version == version then return unlearnedMemo.out end
  local D = RS.Data()
  local out = {}
  if not D then return out end
  local cache = type(db.recipes) == "table" and db.recipes or {}
  local chars = RS.Chars(db)
  local knowers, skills, at = {}, {}, {}
  for itemID in pairs(D.recipes) do
    local row = RS.Get(db, itemID)
    local spell = row.spell
    local prev = spell and at[spell]
    if spell and not cache[spell] and (not prev or itemID < prev.itemID) then
      local rec = RS.Recipe(db, row)
      if rec then
        local known, can = RS.Who(db, row, chars, knowers, skills)
        if #known == 0 then
          local x = { id = spell, itemID = itemID, row = row, recipe = rec, can = #can > 0 and can or nil }
          if prev then
            for i, e in ipairs(out) do if e == prev then out[i] = x; break end end
          else
            out[#out + 1] = x
          end
          at[spell] = x
        end
      end
    end
  end
  unlearnedMemo = { db = db, version = version, out = out }
  return out
end

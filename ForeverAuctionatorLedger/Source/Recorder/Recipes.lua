-- Caches recipe schematics (output, reagents) into AHLEDGER_DB.recipes when a profession window is
-- opened: the profession APIs only return data once that window has loaded. Every call is guarded
-- because the C_TradeSkillUI names and shapes on Forever are unverified. Nothing is scanned from
-- the AH. See Ledger/Crafting.lua. The same pass records skill-up data (colour at the current skill,
-- numeric thresholds when the client has them, cooldowns) and the profession's skill for the level up
-- planner, see Ledger/LevelUp.lua; the classic GetTradeSkillInfo API adds colours when it exists.
-- Recipe sources (AHL-220, Ledger/RecipeSources.lua): the scan also records which recipes each character has
-- learned, and a merchant's recipe items are recorded when its window opens.
local A = AHLedger
local L = A.L
local R = {}
A.Recipes = R

R.BATCH = 100
R.DEBOUNCE = 1.0
R.state = { running = false, pending = false, timer = false, lastT = nil, lastAdded = 0, lastSeen = 0 }

function R.after(sec, fn)
  if C_Timer and C_Timer.After then C_Timer.After(sec, fn) else fn() end
end

local function basicType()
  return (Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic) or 1
end

-- Read one recipe with injectable API functions (tests). Returns rec, info (the recipe info table) or nil.
function R.Read(recipeID, getSchematic, getInfo, profession)
  local ok, schematic = pcall(getSchematic, recipeID, false)
  if not ok or type(schematic) ~= "table" then return nil end
  local name, recipeInfo
  if getInfo then
    local okI, info = pcall(getInfo, recipeID)
    if okI and type(info) == "table" then
      if info.learned == false then return nil end -- only recipes the character knows
      name, recipeInfo = info.name, info
    end
  end
  return A.Crafting.FromSchematic(schematic, name, profession, basicType()), recipeInfo
end

function R.Profession()
  local TS = C_TradeSkillUI
  if not (TS and TS.GetBaseProfessionInfo) then return nil end
  local ok, info = pcall(TS.GetBaseProfessionInfo)
  if ok and type(info) == "table" then return info.professionName end
  return nil
end

-- The skill line id of the open profession (R.ENCHANTING = 333, Enchanting), or nil.
R.ENCHANTING = 333
function R.ProfessionID()
  local TS = C_TradeSkillUI
  if not (TS and TS.GetBaseProfessionInfo) then return nil end
  local ok, info = pcall(TS.GetBaseProfessionInfo)
  return ok and type(info) == "table" and info.professionID or nil
end

-- Skill of the open profession: cur, max, profession name, or nil. C_TradeSkillUI's base profession,
-- then its child (expansion) line, then the classic GetTradeSkillLine.
function R.Skill()
  local TS = C_TradeSkillUI
  if type(TS) == "table" then
    for _, key in ipairs({ "GetBaseProfessionInfo", "GetChildProfessionInfo" }) do
      if type(TS[key]) == "function" then
        local ok, info = pcall(TS[key])
        local cur = ok and type(info) == "table" and tonumber(info.skillLevel)
        if cur and cur > 0 then return cur, tonumber(info.maxSkillLevel), R.Profession() or info.professionName end
      end
    end
  end
  if type(GetTradeSkillLine) == "function" then
    local ok, name, rank, maxRank = pcall(GetTradeSkillLine)
    if ok and type(name) == "string" and tonumber(rank) and tonumber(rank) > 0 then return tonumber(rank), tonumber(maxRank), name end
  end
end

-- A spell's base cooldown in seconds as the client gives it (GetSpellBaseCooldown), 0 when it has none or the API is missing.
function R.BaseSeconds(spellID)
  local base = (type(GetSpellBaseCooldown) == "function" and GetSpellBaseCooldown)
    or (type(C_Spell) == "table" and type(C_Spell.GetSpellBaseCooldown) == "function" and C_Spell.GetSpellBaseCooldown)
  if not base then return 0 end
  local ok, ms = pcall(base, spellID)
  ms = ok and tonumber(ms) or 0
  return ms > 0 and ms / 1000 or 0
end

-- The client's cooldown for the recipe: true when it reports one (on cooldown now, a daily cooldown,
-- charges, or a base spell cooldown), the seconds left on the recipe cooldown (0 when none) and the cooldown's length
-- in seconds when the client gives it (the base spell cooldown, a day for a daily one), else nil.
function R.Cooldown(recipeID)
  local TS = C_TradeSkillUI
  local left, daily, charges = 0, false, 0
  if type(TS) == "table" and type(TS.GetRecipeCooldown) == "function" then
    local ok, cd, isDay, _, maxCharges = pcall(TS.GetRecipeCooldown, recipeID)
    if ok then
      left, daily, charges = tonumber(cd) or 0, isDay == true, tonumber(maxCharges) or 0
    end
  end
  local len = R.BaseSeconds(recipeID)
  if len <= 0 and daily then len = 86400 end
  if left > 0 or daily or charges > 0 or len > 0 then return true, left, len > 0 and len or nil end
  return false, left
end

-- Classic tradeskill API: colour of every listed recipe at the current skill, stored on recipes already in
-- the cache or the enchants (db.enchants, Ledger/Services.lua; matched by the spell id in the recipe link, else by name).
-- Returns how many were recorded.
function R.CaptureClassic()
  if not A.DB.ready or type(GetNumTradeSkills) ~= "function" or type(GetTradeSkillInfo) ~= "function" then return 0 end
  local okN, n = pcall(GetNumTradeSkills)
  n = okN and tonumber(n) or 0
  if n <= 0 then return 0 end
  local db = A.DB.Get()
  db.recipes = db.recipes or {}
  local skill, maxSkill, prof = R.Skill()
  local char = A.Util.Char()
  if skill and prof then A.LevelUp.RecordSkill(db, char, prof, skill, maxSkill) end
  local byName, enchants = {}, type(db.enchants) == "table" and db.enchants or {}
  for id, rec in pairs(db.recipes) do
    if type(rec) == "table" and type(rec.n) == "string" and (not prof or not rec.p or rec.p == prof) then byName[rec.n] = id end
  end
  local enchantByName = {}
  for id, e in pairs(enchants) do
    if type(e) == "table" and type(e.n) == "string" and (not prof or not e.p or e.p == prof) then enchantByName[e.n] = id end
  end
  local seen = 0
  for i = 1, n do
    local ok, name, skillType = pcall(GetTradeSkillInfo, i)
    if ok and type(name) == "string" and A.LevelUp.Colour(skillType) then
      local id
      if type(GetTradeSkillRecipeLink) == "function" then
        local okL, link = pcall(GetTradeSkillRecipeLink, i)
        if okL and type(link) == "string" then id = tonumber(link:match("enchant:(%d+)") or link:match("spell:(%d+)")) end
      end
      local rec = (id and (db.recipes[id] or enchants[id])) or (byName[name] and db.recipes[byName[name]])
        or (enchantByName[name] and enchants[enchantByName[name]])
      local cd, left = false, 0
      if type(GetTradeSkillCooldown) == "function" then
        local okC, secs = pcall(GetTradeSkillCooldown, i)
        left = okC and tonumber(secs) or 0
        cd = left > 0
      end
      if A.Cooldowns.Enabled() then
        local len = id and R.BaseSeconds(id) or 0
        A.Cooldowns.Record(db, char, id or name, name, left, time(), len > 0 and len or nil)
      end
      if id and A.Modules.On("recipes") then A.RecipeSources.MarkKnown(db, char, id) end
      if rec then
        if type(rec.kb) ~= "table" then rec.kb = {} end
        rec.kb[char] = true -- listed in this character's profession window: it knows the recipe
        if A.LevelUp.Capture(rec, { skillType = skillType }, skill, cd) then seen = seen + 1 end
      end
    end
  end
  return seen
end

-- Scan every recipe the open profession window offers, in batches across frames.
function R.Scan()
  if not A.DB.ready then return false, L["not ready"] end
  -- The recipe cache is shared: Crafts, the cooldown alerts and Recipe sources read it, so it is kept while one is on.
  if not A.Modules.AnyOn("crafts", "cooldowns", "recipes") then return false, L["Crafts, Profession cooldown alerts and Recipe sources are off"] end
  local TS = C_TradeSkillUI
  if not (TS and TS.GetAllRecipeIDs and TS.GetRecipeSchematic) then return false, L["profession API missing"] end
  if R.state.running then R.state.pending = true; return true end
  local ok, ids = pcall(TS.GetAllRecipeIDs)
  if not ok or type(ids) ~= "table" then return false, L["no recipe list"] end
  local db, st = A.DB.Get(), R.state
  db.recipes = db.recipes or {}
  local prof = R.Profession()
  local enchanting = R.ProfessionID() == R.ENCHANTING
  local skill, maxSkill, skillProf = R.Skill()
  prof = prof or skillProf
  local char = A.Util.Char()
  if skill and prof then A.LevelUp.RecordSkill(db, char, prof, skill, maxSkill) end
  st.running, st.lastAdded, st.lastSeen = true, 0, #ids
  local i = 1
  local function one(id)
    local rec, info = R.Read(id, TS.GetRecipeSchematic, TS.GetRecipeInfo, prof)
    -- an enchant has no product, so the recipe cache skips it: the enchants (Services price list) keep its materials,
    -- and its skill-up colours for the level up planner
    if info and not rec and enchanting then
      local okS, schematic = pcall(TS.GetRecipeSchematic, id, false)
      local e = okS and A.Services.Remember(db, id, schematic, info.name, char, basicType(), prof) or nil
      if e then A.LevelUp.Capture(e, info, skill) end
    end
    if rec and A.Crafting.Add(db, id, rec, char) then st.lastAdded = st.lastAdded + 1 end
    -- info is the recipe info of a recipe not marked unlearned (R.Read drops those); a failed GetRecipeInfo gives no
    -- info, and a recipe we could not check is not marked known
    if info and A.Modules.On("recipes") then A.RecipeSources.MarkKnown(db, char, id) end
    local stored = rec and db.recipes[id]
    if stored then
      local cdOn, left, len = R.Cooldown(id)
      A.LevelUp.Capture(stored, info, skill, cdOn)
      if A.Cooldowns.Enabled() then A.Cooldowns.Record(db, char, id, stored.n or (info and info.name), left, time(), len) end
    end
  end
  -- A recipe that fails (an odd cached record, an API returning the wrong type) is skipped and logged;
  -- the scan still ends, so `running` never sticks.
  local function step()
    if not A.Modules.AnyOn("crafts", "cooldowns", "recipes") then st.running, st.pending = false, false; return end
    local last = math.min(i + R.BATCH - 1, #ids)
    for j = i, last do
      local ok, err = pcall(one, ids[j])
      if not ok then A.LogError("recipe recorder", err) end
    end
    i = last + 1
    if i > #ids then
      st.running, st.lastT = false, time()
      if prof then A.LevelUp.MarkScanned(db, char, prof) end -- every recipe of it this character knows now names it
      if st.pending then st.pending = false; R.after(0, R.Scan) end
      A.Data.Changed()
    else
      R.after(0, step)
    end
  end
  step()
  return true
end

-- Window events come in bursts: scan once after they stop.
function R.OnWindow()
  if not A.Modules.AnyOn("crafts", "cooldowns", "recipes") then return end
  if R.state.timer then return end
  R.state.timer = true
  R.after(R.DEBOUNCE, function()
    R.state.timer = false
    if not A.Modules.AnyOn("crafts", "cooldowns", "recipes") then return end
    pcall(R.Scan)
    pcall(R.CaptureClassic)
  end)
end

-- ## Merchant recipes (AHL-220) -----------------------------------------------------------------------------

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
  return nil
end

-- The npc id of a creature GUID ("Creature-0-1-2-3-<npcID>-<spawn>"), or nil (secret, a player, missing).
function R.NpcID(guid)
  if type(guid) ~= "string" or not A.Util.Readable(guid) then return nil end
  local id = guid:match("^Creature%-%d+%-%d+%-%d+%-%d+%-(%d+)%-") or guid:match("^Vehicle%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  return tonumber(id)
end

local function readable(v) if type(v) == "string" and A.Util.Readable(v) and v ~= "" then return v end end

-- One merchant slot: itemID, price in copper (nil when it costs something else), other currency name, amount.
local function slot(i)
  local id = call(GetMerchantItemID, i)
  if type(id) ~= "number" then id = A.Util.ItemIDFromLink(call(GetMerchantItemLink, i)) end
  if type(id) ~= "number" then return nil end
  local price, extended
  local info = C_MerchantFrame and call(C_MerchantFrame.GetItemInfo, i)
  if type(info) == "table" then
    price, extended = info.price, info.hasExtendedCost
  else
    local _, _, p, _, _, _, _, ext = call(GetMerchantItemInfo, i)
    price, extended = p, ext
  end
  local currency, amount
  if extended and (tonumber(call(GetMerchantItemCostInfo, i)) or 0) > 0 then
    local _, value, link, name = call(GetMerchantItemCostItem, i, 1)
    currency = readable(name) or (type(link) == "string" and A.Util.NameFromLink(link)) or nil
    amount = tonumber(value)
  end
  return id, type(price) == "number" and price or nil, currency, amount
end

-- On MERCHANT_SHOW: every recipe item the merchant sells, with its npc, zone and price (Ledger/RecipeSources.lua).
-- Returns how many were recorded.
function R.OnMerchant()
  if not A.DB.ready or not A.Modules.On("recipes") then return 0 end
  local npc = R.NpcID(call(UnitGUID, "npc"))
  local n = tonumber(call(GetMerchantNumItems)) or 0
  if not npc or n <= 0 then return 0 end
  local db, RS, now = A.DB.Get(), A.RecipeSources, time()
  local name, zone = readable(call(UnitName, "npc")), readable(call(GetRealZoneText))
  local instant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  local seen = 0
  for i = 1, n do
    local id, price, currency, amount = slot(i)
    local recipe = id and (RS.Static(id) or select(6, call(instant, id)) == 9) -- 9: Enum.ItemClass.Recipe
    if recipe and RS.RecordSeen(db, id, npc, { name = name, zone = zone, price = price, currency = currency, amount = amount }, now) then
      seen = seen + 1
    end
  end
  if seen > 0 then A.Data.Changed() end
  return seen
end

-- Standing with a faction, 1 Hated .. 8 Exalted, and the faction's name in the client's language, or nil:
-- C_Reputation's faction data, else GetFactionInfoByID.
local function standingOf(id)
  local data = C_Reputation and call(C_Reputation.GetFactionDataByID, id)
  local s = type(data) == "table" and tonumber(data.reaction) or nil
  local name = type(data) == "table" and data.name or nil
  if not s then
    local n, _, standing = call(GetFactionInfoByID, id)
    s, name = tonumber(standing), n
  end
  return s, name
end

-- Records this character's standing with the factions recipe items need (Ledger/RecipeSources.lua, RS.Factions: about
-- ten), which the Can learn list and the recipe tooltips show next to the standing a recipe asks. Returns how many
-- standings changed.
function R.OnReputation()
  if not A.DB.ready or not A.Modules.On("recipes") then return 0 end
  local char = A.Util.Char()
  if char:find("^Unknown%-") then return 0 end
  local db, RS, changed, renamed = A.DB.Get(), A.RecipeSources, 0, false
  for id in pairs(RS.Factions()) do
    local s, name = standingOf(id)
    if s and RS.RecordStanding(db, char, id, s) then changed = changed + 1 end
    if s and RS.SetFactionName(id, name) then renamed = true end
  end
  if changed > 0 or renamed then A.Data.Changed() end
  return changed
end

-- A reputation gain fires UPDATE_FACTION many times in a row: one pass REP_DELAY seconds after the first. The first
-- pass of a session comes at the first PLAYER_ENTERING_WORLD, when the standings have loaded.
R.REP_DELAY = 3
local repPending, repLogin = false, false
local function scheduleReputation()
  if repPending then return end
  repPending = true
  R.after(R.REP_DELAY, function()
    repPending = false
    local ok, err = pcall(R.OnReputation)
    if not ok then A.LogError("recipe reputation", err) end
  end)
end
A.Events.Register("PLAYER_ENTERING_WORLD", function()
  if repLogin then return end
  repLogin = true
  scheduleReputation()
end)
A.Events.Register("UPDATE_FACTION", scheduleReputation)
-- Switching Recipe sources on mid-session records the standings now, not at the next login.
A.Modules.Subscribe(function(key)
  if (key == nil or key == "recipes") and A.Modules.On("recipes") then scheduleReputation() end
end)

A.Events.Register("TRADE_SKILL_SHOW", R.OnWindow)
A.Events.Register("TRADE_SKILL_LIST_UPDATE", R.OnWindow)
A.Events.Register("MERCHANT_SHOW", function()
  local ok, err = pcall(R.OnMerchant)
  if not ok then A.LogError("recipe vendors", err) end
end)

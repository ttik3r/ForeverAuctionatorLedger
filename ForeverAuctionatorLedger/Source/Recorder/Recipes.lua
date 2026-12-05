-- Caches recipe schematics (output, reagents) into AHLEDGER_DB.recipes when a profession window is
-- opened: the profession APIs only return data once that window has loaded. Every call is guarded
-- because the C_TradeSkillUI names and shapes on Forever are unverified. Nothing is scanned from
-- the AH. See Ledger/Crafting.lua. The same pass records skill-up data (colour at the current skill,
-- numeric thresholds when the client has them, cooldowns) and the profession's skill for the level up
-- planner, see Ledger/LevelUp.lua; the classic GetTradeSkillInfo API adds colours when it exists.
local A = AHLedger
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

-- The client's cooldown for the recipe: true when it reports one (on cooldown now, a daily cooldown,
-- charges, or a base spell cooldown), and the seconds left on the recipe cooldown (0 when none).
function R.Cooldown(recipeID)
  local TS = C_TradeSkillUI
  local left = 0
  if type(TS) == "table" and type(TS.GetRecipeCooldown) == "function" then
    local ok, cd, isDay, _, maxCharges = pcall(TS.GetRecipeCooldown, recipeID)
    if ok then
      left = tonumber(cd) or 0
      if left > 0 or isDay == true or (tonumber(maxCharges) or 0) > 0 then return true, left end
    end
  end
  local base = (type(GetSpellBaseCooldown) == "function" and GetSpellBaseCooldown)
    or (type(C_Spell) == "table" and type(C_Spell.GetSpellBaseCooldown) == "function" and C_Spell.GetSpellBaseCooldown)
  if base then
    local ok, ms = pcall(base, recipeID)
    if ok and (tonumber(ms) or 0) > 0 then return true, left end
  end
  return false, left
end

-- Classic tradeskill API: colour of every listed recipe at the current skill, stored on recipes already in
-- the cache (matched by the spell id in the recipe link, else by name). Returns how many were recorded.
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
  local byName = {}
  for id, rec in pairs(db.recipes) do
    if type(rec) == "table" and type(rec.n) == "string" and (not prof or not rec.p or rec.p == prof) then byName[rec.n] = id end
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
      local rec = (id and db.recipes[id]) or (byName[name] and db.recipes[byName[name]])
      local cd, left = false, 0
      if type(GetTradeSkillCooldown) == "function" then
        local okC, secs = pcall(GetTradeSkillCooldown, i)
        left = okC and tonumber(secs) or 0
        cd = left > 0
      end
      if A.Cooldowns.Enabled() then A.Cooldowns.Record(db, char, id or name, name, left, time()) end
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
  if not A.DB.ready then return false, "not ready" end
  -- The recipe cache is shared: Crafts and the cooldown alerts both read it, so it is kept while either is on.
  if not A.Modules.AnyOn("crafts", "cooldowns") then return false, "Crafts and Profession cooldown alerts are off" end
  local TS = C_TradeSkillUI
  if not (TS and TS.GetAllRecipeIDs and TS.GetRecipeSchematic) then return false, "profession API missing" end
  if R.state.running then R.state.pending = true; return true end
  local ok, ids = pcall(TS.GetAllRecipeIDs)
  if not ok or type(ids) ~= "table" then return false, "no recipe list" end
  local db, st = A.DB.Get(), R.state
  db.recipes = db.recipes or {}
  local prof = R.Profession()
  local skill, maxSkill, skillProf = R.Skill()
  prof = prof or skillProf
  local char = A.Util.Char()
  if skill and prof then A.LevelUp.RecordSkill(db, char, prof, skill, maxSkill) end
  st.running, st.lastAdded, st.lastSeen = true, 0, #ids
  local i = 1
  local function one(id)
    local rec, info = R.Read(id, TS.GetRecipeSchematic, TS.GetRecipeInfo, prof)
    if rec and A.Crafting.Add(db, id, rec, char) then st.lastAdded = st.lastAdded + 1 end
    local stored = rec and db.recipes[id]
    if stored then
      local cdOn, left = R.Cooldown(id)
      A.LevelUp.Capture(stored, info, skill, cdOn)
      if A.Cooldowns.Enabled() then A.Cooldowns.Record(db, char, id, stored.n or (info and info.name), left, time()) end
    end
  end
  -- A recipe that fails (an odd cached record, an API returning the wrong type) is skipped and logged;
  -- the scan still ends, so `running` never sticks.
  local function step()
    if not A.Modules.AnyOn("crafts", "cooldowns") then st.running, st.pending = false, false; return end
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
  if not A.Modules.AnyOn("crafts", "cooldowns") then return end
  if R.state.timer then return end
  R.state.timer = true
  R.after(R.DEBOUNCE, function()
    R.state.timer = false
    if not A.Modules.AnyOn("crafts", "cooldowns") then return end
    pcall(R.Scan)
    pcall(R.CaptureClassic)
  end)
end

A.Events.Register("TRADE_SKILL_SHOW", R.OnWindow)
A.Events.Register("TRADE_SKILL_LIST_UPDATE", R.OnWindow)

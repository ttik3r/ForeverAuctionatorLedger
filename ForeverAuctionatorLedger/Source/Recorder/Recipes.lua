-- Caches recipe schematics (output, reagents) into AHLEDGER_DB.recipes when a profession window is
-- opened: the profession APIs only return data once that window has loaded. Every call is guarded
-- because the C_TradeSkillUI names and shapes on Forever are unverified. Nothing is scanned from
-- the AH. See Ledger/Crafting.lua.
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

-- Read one recipe with injectable API functions (tests). Returns rec or nil.
function R.Read(recipeID, getSchematic, getInfo, profession)
  local ok, schematic = pcall(getSchematic, recipeID, false)
  if not ok or type(schematic) ~= "table" then return nil end
  local name
  if getInfo then
    local okI, info = pcall(getInfo, recipeID)
    if okI and type(info) == "table" then
      if info.learned == false then return nil end -- only recipes the character knows
      name = info.name
    end
  end
  return A.Crafting.FromSchematic(schematic, name, profession, basicType())
end

function R.Profession()
  local TS = C_TradeSkillUI
  if not (TS and TS.GetBaseProfessionInfo) then return nil end
  local ok, info = pcall(TS.GetBaseProfessionInfo)
  if ok and type(info) == "table" then return info.professionName end
  return nil
end

-- Scan every recipe the open profession window offers, in batches across frames.
function R.Scan()
  if not A.DB.ready then return false, "not ready" end
  local TS = C_TradeSkillUI
  if not (TS and TS.GetAllRecipeIDs and TS.GetRecipeSchematic) then return false, "profession API missing" end
  if R.state.running then R.state.pending = true; return true end
  local ok, ids = pcall(TS.GetAllRecipeIDs)
  if not ok or type(ids) ~= "table" then return false, "no recipe list" end
  local db, st = A.DB.Get(), R.state
  db.recipes = db.recipes or {}
  local prof = R.Profession()
  st.running, st.lastAdded, st.lastSeen = true, 0, #ids
  local i = 1
  local function step()
    local last = math.min(i + R.BATCH - 1, #ids)
    for j = i, last do
      local rec = R.Read(ids[j], TS.GetRecipeSchematic, TS.GetRecipeInfo, prof)
      if rec and A.Crafting.Add(db, ids[j], rec) then st.lastAdded = st.lastAdded + 1 end
    end
    i = last + 1
    if i > #ids then
      st.running, st.lastT = false, time()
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
  if R.state.timer then return end
  R.state.timer = true
  R.after(R.DEBOUNCE, function()
    R.state.timer = false
    pcall(R.Scan)
  end)
end

A.Events.Register("TRADE_SKILL_SHOW", R.OnWindow)
A.Events.Register("TRADE_SKILL_LIST_UPDATE", R.OnWindow)

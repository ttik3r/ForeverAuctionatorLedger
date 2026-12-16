-- The internal name was AHLedger up to 0.1.6.1 (FAL-571); it is FAL now, except the saved variables, which keep their
-- AHLEDGER_ names. This file is the only code that still names the old key bindings and globals, so the rename script
-- leaves it alone. It goes, with the old entries in the .toc and Bindings.xml, in 0.1.7 (docs/design.md, "Rename to FAL").
local A = FAL
local R = {}
A.Rename = R

-- Other addons, WeakAuras and macros written against the old globals keep working through 0.1.6.2: the whole table, and
-- the binding functions /run macros call. Each looks the new function up when called: the UI files that define them
-- load after this one.
AHLedger = A
AHLedger_ToggleWindow = function(...) return FAL_ToggleWindow(...) end
AHLedger_ToggleHelper = function(...) return FAL_ToggleHelper(...) end
AHLedger_SnipeScan = function(...) return FAL_SnipeScan(...) end
AHLedger_SnipeBuy = function(...) return FAL_SnipeBuy(...) end
AHLedger_MassBuy = function(...) return FAL_MassBuy(...) end

-- { kept, from } saved variables. The data stays under AHLEDGER_*: new names would leave a player who goes back to
-- 0.1.6.1 without what was recorded since, and the file at twice its size while it kept both. Test builds of next
-- between #533 and FAL-578 wrote FAL_* instead; the .toc still lists them so such a save loads.
R.SAVES = { { "AHLEDGER_DB", "FAL_DB" }, { "AHLEDGER_META", "FAL_META" }, { "AHLEDGER_BAK", "FAL_BAK" } }

-- Run at ADDON_LOADED before DB.Init. A save from a test build holds FAL_*, and those builds never wrote AHLEDGER_*,
-- so FAL_* is the newer data: each moves back to its kept name, a missing one too (a FAL_DB missing beside FAL_META is
-- a blank load, which DB.Init restores from the backup, never from the older AHLEDGER_DB), and FAL_* is cleared so the
-- client leaves it out of the file. Returns whether it moved.
function R.Saves()
  if FAL_DB == nil and FAL_META == nil and FAL_BAK == nil then return false end
  for _, p in ipairs(R.SAVES) do
    _G[p[1]] = _G[p[2]]
    _G[p[2]] = nil
  end
  return true
end

-- { old, new } key binding commands. Bindings.xml keeps the old ones, hidden, so the client keeps the keys bound to them.
-- Until they move, those keys run the new functions, except the old Disenchant next key: its frame is gone and a click
-- binding has no body to point elsewhere, so that one key does nothing until it moves at login.
R.BINDINGS = {
  { "AHLEDGER_TOGGLE", "FAL_TOGGLE" },
  { "AHLEDGER_SNIPE_SCAN", "FAL_SNIPE_SCAN" },
  { "AHLEDGER_SNIPE_BUY", "FAL_SNIPE_BUY" },
  { "AHLEDGER_MASS_BUY", "FAL_MASS_BUY" },
  { "CLICK AHLedgerDEButton:LeftButton", "CLICK FALDEButton:LeftButton" },
  { "AHLEDGER_HELPER_DISENCHANTING", "FAL_HELPER_DISENCHANTING" },
  { "AHLEDGER_HELPER_SERVICES", "FAL_HELPER_SERVICES" },
}

-- Moves every key bound to an old command to its new one and saves the binding set in use (account or character),
-- out of combat. Checked at each login, since each character can have its own set; a command with no key costs one
-- lookup. Returns false when combat held it back, true otherwise.
function R.Bindings()
  if not (GetBindingKey and SetBinding and SaveBindings and GetCurrentBindingSet) then return true end
  if InCombatLockdown and InCombatLockdown() then return false end
  local moved = false
  for _, p in ipairs(R.BINDINGS) do
    local keys = { pcall(GetBindingKey, p[1]) }
    if keys[1] then
      for i = 2, #keys do
        local key = keys[i]
        -- Some clients return nothing from SetBinding: a call that did not raise counts as moved.
        if type(key) == "string" and key ~= "" and pcall(SetBinding, key, p[2]) then moved = true end
      end
    end
  end
  if moved then pcall(SaveBindings, GetCurrentBindingSet()) end
  return true
end

-- Combat at login holds the move until combat ends.
local pending = false
function R.OnLogin() pending = not R.Bindings() end
function R.OnRegen() if pending then pending = not R.Bindings() end end
A.Events.Register("PLAYER_LOGIN", function() R.OnLogin() end)
A.Events.Register("PLAYER_REGEN_ENABLED", function() R.OnRegen() end)

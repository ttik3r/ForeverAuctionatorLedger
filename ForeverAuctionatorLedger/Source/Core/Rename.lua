-- The internal name was AHLedger up to 0.1.6.1 (FAL-571); it is FAL now. This file is the only code that still names the
-- old saved variables, key bindings and globals, so the rename script leaves it alone. It goes, with the old entries in
-- the .toc and Bindings.xml, in 0.1.8 (docs/design.md, "Rename to FAL").
local A = FAL
local R = {}
A.Rename = R

-- Other addons, WeakAuras and macros written against the old globals keep working through 0.1.7: the whole table, and
-- the binding functions /run macros call. Each looks the new function up when called: the UI files that define them
-- load after this one.
AHLedger = A
AHLedger_ToggleWindow = function(...) return FAL_ToggleWindow(...) end
AHLedger_ToggleHelper = function(...) return FAL_ToggleHelper(...) end
AHLedger_SnipeScan = function(...) return FAL_SnipeScan(...) end
AHLedger_SnipeBuy = function(...) return FAL_SnipeBuy(...) end
AHLedger_MassBuy = function(...) return FAL_MassBuy(...) end

-- { new, old } saved variables. The .toc lists both, so the client loads a save written under the old names.
R.SAVES = { { "FAL_DB", "AHLEDGER_DB" }, { "FAL_META", "AHLEDGER_META" }, { "FAL_BAK", "AHLEDGER_BAK" } }

-- A copy that keeps tables shared within the source shared in the copy too (none are in a loaded save, but one cost
-- nothing to keep).
local function copy(v, seen)
  if type(v) ~= "table" then return v end
  if seen[v] then return seen[v] end
  local t = {}
  seen[v] = t
  for k, x in pairs(v) do
    if type(x) == "table" then t[k] = copy(x, seen) else t[k] = x end
  end
  return t
end

-- Run at ADDON_LOADED before DB.Init. Nothing saved under the new names yet (first login after the update): each old
-- variable is copied to its new name. The old ones stay as they were loaded and the client writes them back unchanged,
-- so going back to 0.1.6.1 finds its data; they are copies, never the same tables, or every change would be written
-- twice. Once FAL_META exists (every login writes it) the new names win: a FAL_DB missing then is a blank load, which
-- DB.Init restores from FAL_BAK, never from the older copy. Returns whether it copied.
function R.Saves()
  if FAL_DB ~= nil or FAL_META ~= nil or FAL_BAK ~= nil then return false end
  local copied = false
  for _, p in ipairs(R.SAVES) do
    local old = _G[p[2]]
    if old ~= nil then
      _G[p[1]] = copy(old, {})
      copied = true
    end
  end
  return copied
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

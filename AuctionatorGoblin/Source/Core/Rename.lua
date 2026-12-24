-- The addon was Forever Auctionator Ledger (FAL, folder ForeverAuctionatorLedger, saves AHLEDGER_*) up to 0.1.8; it is
-- Auctionator Goblin (AGB) from the rename release (AGB-709). The client keeps a save in WTF/.../SavedVariables/<AddonFolder>.lua,
-- so the new folder would start players empty. The stub folder ForeverAuctionatorLedger/ (a .toc and Bindings.xml, no
-- code) still lists the old saved variables, so the client loads them; this file moves them to the new names. It is the
-- only code that names the old saves and key binding commands, so scripts/rename-agb.sh leaves it alone. It goes, with
-- the stub folder and its hidden commands, one release later (docs/design.md, "Rename to AGB").
local A = AGB
local R = {}
A.Rename = R

-- { new, old } saved variables.
R.SAVES = { { "AGB_DB", "AHLEDGER_DB" }, { "AGB_META", "AHLEDGER_META" }, { "AGB_BAK", "AHLEDGER_BAK" } } -- rename-agb: keep

-- Run at ADDON_LOADED before DB.Init. Nothing saved under the new names yet (first login after the update) and
-- something under the old: each old variable becomes the new one, the same table (no copy), and the old name is set
-- to nil so the stub's save file is written empty at logout (the data is stored once). Existing AGB_* data is never
-- overwritten. Returns whether it moved.
function R.Saves()
  if AGB_DB ~= nil or AGB_META ~= nil or AGB_BAK ~= nil then return false end
  local moved = false
  for _, p in ipairs(R.SAVES) do
    local old = _G[p[2]]
    if old ~= nil then
      _G[p[1]] = old
      _G[p[2]] = nil
      moved = true
    end
  end
  return moved
end

-- { old, new } key binding commands. The stub's Bindings.xml declares the old ones, hidden, so the client keeps the
-- keys bound to them and they still work until they move.
R.BINDINGS = { -- rename-agb: keep
  { "FAL_TOGGLE", "AGB_TOGGLE" }, -- rename-agb: keep
  { "FAL_SNIPE_SCAN", "AGB_SNIPE_SCAN" }, -- rename-agb: keep
  { "FAL_SNIPE_BUY", "AGB_SNIPE_BUY" }, -- rename-agb: keep
  { "FAL_MASS_BUY", "AGB_MASS_BUY" }, -- rename-agb: keep
  { "CLICK FALDEButton:LeftButton", "CLICK AGBDEButton:LeftButton" }, -- rename-agb: keep
  { "FAL_HELPER_DISENCHANTING", "AGB_HELPER_DISENCHANTING" }, -- rename-agb: keep
  { "FAL_HELPER_SERVICES", "AGB_HELPER_SERVICES" }, -- rename-agb: keep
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

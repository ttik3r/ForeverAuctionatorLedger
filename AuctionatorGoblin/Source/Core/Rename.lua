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

-- Whether a save holds records: live ones, ones its meta counts (a blank load, which DB.Init restores or warns about) or
-- ones in a backup (taken before Reset or erasing records).
local function holds(db, meta, bak)
  local counts = type(meta) == "table" and type(meta.counts) == "table" and tonumber(meta.counts.total) or 0
  if counts > 0 or A.DB.Counts(db).total > 0 then return true end
  for _, which in ipairs({ "prev", "safety" }) do
    local e = type(bak) == "table" and bak[which]
    if type(e) == "table" and A.DB.Counts(e.data).total > 0 then return true end
  end
  return false
end

-- Run at ADDON_LOADED before DB.Init. Each old variable becomes the new one, the same table (no copy), and the old name
-- is set to nil so the stub's save file is written empty at logout (the data is stored once). That happens when nothing
-- is saved under the new names (first login after the update), and when what is there holds no records but the old save
-- does: a login without the stub folder made an empty AGB_DB. When both hold records neither is touched and the player
-- is told where the old ones are (R.OnLogin). Returns whether it moved.
R.both = false
function R.Saves()
  R.both = false
  if AHLEDGER_DB == nil and AHLEDGER_META == nil and AHLEDGER_BAK == nil then return false end -- rename-agb: keep
  if AGB_DB ~= nil or AGB_META ~= nil or AGB_BAK ~= nil then
    if not holds(AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK) then return false end -- rename-agb: keep
    if holds(AGB_DB, AGB_META, AGB_BAK) then R.both = true; return false end
  end
  for _, p in ipairs(R.SAVES) do _G[p[1]], _G[p[2]] = _G[p[2]], nil end
  return true
end

-- Told once per save (AGB_DB.oldSaveTold).
local function tellBoth()
  local db = R.both and A.DB.Get()
  if not db or db.oldSaveTold then return end
  db.oldSaveTold = true
  A.Print(A.L["Your records from Forever Auctionator Ledger were not moved: Auctionator Goblin already has records of its own. The old ones are still in WTF\\Account\\<account>\\SavedVariables\\ForeverAuctionatorLedger.lua."]) -- rename-agb: keep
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
function R.OnLogin() tellBoth(); pending = not R.Bindings() end
function R.OnRegen() if pending then pending = not R.Bindings() end end
A.Events.Register("PLAYER_LOGIN", function() R.OnLogin() end)
A.Events.Register("PLAYER_REGEN_ENABLED", function() R.OnRegen() end)

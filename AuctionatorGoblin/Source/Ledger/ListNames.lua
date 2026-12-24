-- The names of the Auctionator shopping lists the Ledger writes, in one place (AGB-536). Every name starts with "(AGB)":
-- Auctionator sorts its list of lists by lower-cased name and "(" comes before every letter and digit, so the Ledger's
-- lists sit together at the top whatever else the player has. They used to be "Ledger Plan" and so on (N.RENAMES): a
-- player's old lists move to the new names once (N.Migrate), entry by entry, so nothing the player put on one is lost.
-- These are Auctionator's lists. The Ledger's own list, the Ledger Shopping list window, is a different thing
-- (Ledger/Shopping.lua).
local A = AGB
local L = A.L
local N = {}
A.ListNames = N

N.PLAN = "(AGB) Plan"
N.SNIPER = "(AGB) Sniper"
N.CRAFTS = "(AGB) Crafts"
N.DISENCHANT = "(AGB) Disenchant"
N.CRATES = "(AGB) Crates"
N.WRITS = "(AGB) Writs"
N.VENDOR = "(AGB) Vendor"
N.CRAFT_VENDOR = "(AGB) Craft Vendor"
N.VENDOR_TO_AH = "(AGB) Vendor to AH" -- Goblinomics > Vendor > Vendor to AH (AGB-702)
N.LEVEL_UP = "(AGB) Level up"
N.PANEL = "(AGB) AH panel" -- the AH panel's Recent and Undercut rows, shift-clicked
-- The add-on name every Auctionator API call carries. Auctionator names its one temporary list for searches
-- "<caller> (temporary)" (MultiSearch) and drops temporary lists at load, so it is the "(AGB) Search (temporary)" list.
N.SEARCH = "(AGB) Search"

-- { old name, new name, flag }: lists the Ledger wrote under another name, and the AGB_DB key that says their move is
-- done (listsRenamed when nil). The AH panel's list used to be just "Ledger": a name a player may have for a list of
-- their own, and the Ledger left no mark of having made it, so it is not moved.
N.RENAMES = {
  { "Ledger Plan", N.PLAN },
  { "Ledger Sniper", N.SNIPER },
  { "Ledger Crafts", N.CRAFTS },
  { "Ledger Disenchant", N.DISENCHANT },
  { "Ledger Crates", N.CRATES },
  { "Ledger Writs", N.WRITS },
  { "Ledger Vendor", N.VENDOR },
  { "Ledger Craft Vendor", N.CRAFT_VENDOR },
  { "AHLedger Level up", N.LEVEL_UP },
  -- Before the rename to Auctionator Goblin every name started with "(FAL)". A move of their own: a save that did -- rename-agb: keep
  -- the one above has listsRenamed set.
  { "(FAL) Plan", N.PLAN, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Sniper", N.SNIPER, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Crafts", N.CRAFTS, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Disenchant", N.DISENCHANT, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Crates", N.CRATES, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Writs", N.WRITS, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Vendor", N.VENDOR, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Craft Vendor", N.CRAFT_VENDOR, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Vendor to AH", N.VENDOR_TO_AH, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) Level up", N.LEVEL_UP, "listsToAGB" }, -- rename-agb: keep
  { "(FAL) AH panel", N.PANEL, "listsToAGB" }, -- rename-agb: keep
}

-- Is it the name of a list the Ledger fills on its own?
function N.IsOurs(listName)
  if listName == N.SEARCH then return true end
  for _, r in ipairs(N.RENAMES) do
    if listName == r[2] then return true end
  end
  return false
end

-- Is it one of the earlier names of a list of ours (N.RENAMES)?
function N.IsOld(listName)
  for _, r in ipairs(N.RENAMES) do
    if listName == r[1] then return true end
  end
  return false
end

N.told = false -- the player was told about a list that would not move this session

-- Moves each old list to its new name (History.RenameShoppingList), once per save: the row's flag (AGB_DB.listsRenamed,
-- AGB_DB.listsToAGB) is set when every list of that flag is done. A list the Auction House being open or an Auctionator
-- that cannot delete lists holds back stays as it is and is tried again when the AH closes or at the next login; the
-- player is told once a session when one fails.
function N.Migrate()
  if not (A.DB and A.DB.ready) then return end
  local db, H = A.DB.Get(), A.History
  if db.listsRenamed and db.listsToAGB then return true end
  if InCombatLockdown and InCombatLockdown() then return end
  if not (H and H.CanCreateShoppingList()) then return end
  local waiting = {} -- [flag] = whether a list of it is still to move
  for _, r in ipairs(N.RENAMES) do
    local flag = r[3] or "listsRenamed"
    if not db[flag] then
      local ok, why = H.RenameShoppingList(r[1], r[2], { background = true })
      waiting[flag] = waiting[flag] or not ok
      if not ok and why ~= H.WAIT_AH and not N.told then
        N.told = true
        A.Print(L["The Auctionator List \"%s\" could not be moved to \"%s\": %s"]:format(r[1], r[2], tostring(why)))
      end
    end
  end
  local pending = false
  for flag, wait in pairs(waiting) do
    if wait then pending = true else db[flag] = true end
  end
  return not pending
end

-- Every list of ours exists once: a second list of one of the names is merged into it (History.DedupeShoppingList), at
-- login and when the AH closes, and by each write to the list. Told once a session when it could not be merged.
N.toldDupes = false
function N.Tidy()
  local H = A.History
  if not (H and H.DedupeShoppingList) then return end
  local seen = {}
  local names = { N.PANEL }
  for _, r in ipairs(N.RENAMES) do names[#names + 1] = r[2] end
  for _, name in ipairs(names) do
    if not seen[name] then
      seen[name] = true
      local ok, why = H.DedupeShoppingList(name, { background = true })
      if not ok and why ~= H.WAIT_AH and not N.toldDupes then
        N.toldDupes = true
        A.Print(L["Auctionator has the list \"%s\" more than once and it could not be merged: %s"]:format(name, tostring(why)))
      end
    end
  end
end

-- Lists of features the Ledger no longer has: Targets (AGB-621), with its earlier names. Deleted from Auctionator once
-- per save: AGB_DB.listsDropped is set once each list is known gone (deleted or not there). Any other answer is
-- tried again when the AH closes or at the next login: the AH open or Auctionator unable to tell whether the list
-- exists (its lists not loaded yet) quietly; a deletion Auctionator refuses tells the player once a session to delete
-- it by hand.
N.GONE = { "(AGB) Targets", "(FAL) Targets", "Ledger Targets", "AHLedger Crafts" } -- rename-agb: keep
N.toldGone = false
function N.DropGone()
  if not (A.DB and A.DB.ready) then return end
  local db, H = A.DB.Get(), A.History
  if db.listsDropped then return true end
  if InCombatLockdown and InCombatLockdown() then return end
  if not (H and H.CanCreateShoppingList()) then return end
  local pending = false
  for _, name in ipairs(N.GONE) do
    local ok, why = H.DeleteShoppingList(name, { background = true })
    if ok == nil then
      pending = true
      if why ~= H.WAIT_AH and why ~= L["Auctionator could not tell whether \"%s\" exists"]:format(name) and not N.toldGone then
        N.toldGone = true
        A.Print(L["The old \"%s\" Auctionator List could not be removed; delete it on Auctionator's Shopping tab."]:format(name))
      end
    end
  end
  if not pending then db.listsDropped = true end
  return not pending
end

local function retry() N.Migrate(); N.DropGone(); N.Tidy() end
A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  if C_Timer and C_Timer.After then C_Timer.After(0, retry) else retry() end
end)
A.Events.Register("PLAYER_LOGIN", retry)

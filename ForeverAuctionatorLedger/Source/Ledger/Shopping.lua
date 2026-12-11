-- The Ledger's own shopping list (FAL-321): items the player collects from the right-click menu of any item row, kept in
-- AHLEDGER_DB.shopping and mirrored to the Auctionator shopping list "Ledger Shopping" so they show on its Shopping tab.
--   AHLEDGER_DB.shopping = { { itemID = n, name = "Exact name" }, ... }   -- in the order they were added
-- Account-wide, outside settings (neither Reset touches it), in backups and the export string. It is a separate list from the
-- Targets list ("Ledger Targets" is rewritten whenever Targets refresh): the two never mix.
-- Nothing here buys or posts. An item is searched by its exact name with no price cap; the Auctionator list is only a list.
local A = AHLedger
local L = A.L
local S = {}
A.Shopping = S

S.LIST_NAME = "Ledger Shopping"

-- Changes with every add, remove and clear: the window and the menus read it to know when to paint again.
local version = 0
function S.Version() return version end

local function store(db)
  if type(db.shopping) ~= "table" then db.shopping = {} end
  return db.shopping
end

-- The entries in the order they were added. Shared with the save: callers must not modify it.
function S.Items(db)
  return store(db)
end

function S.Count(db) return #store(db) end

local function indexOf(db, itemID)
  for i, e in ipairs(store(db)) do if e.itemID == itemID then return i end end
end

function S.Has(db, itemID)
  return type(itemID) == "number" and indexOf(db, itemID) ~= nil
end

-- Auctionator's spec for an entry: its exact name, no price cap. nil while the name is unknown (a placeholder name
-- would search for nothing).
function S.Spec(e)
  if type(e.name) ~= "string" or e.name == "" then return nil end
  return { searchString = e.name, isExact = true }
end

function S.Specs(db)
  local specs = {}
  for _, e in ipairs(store(db)) do specs[#specs + 1] = S.Spec(e) end
  return specs
end

-- Puts the named list on Auctionator's side: an empty specs list deletes it (or, when Auctionator cannot delete one, empties
-- it), otherwise the list holds exactly the specs (what is no longer wanted leaves it, DeleteShoppingListItem when
-- Auctionator has it). Without Auctionator's shopping list API nothing happens. A background push: while the Auction
-- House is open the list is never created, recreated or deleted (Auctionator's Shopping tab would open and search it,
-- replacing what the player is looking at). Returns true (in sync, or no API), or nil and a reason (A.History.WAIT_AH
-- while the AH is open).
function S.Push(listName, specs)
  local H = A.History
  if not (H and H.CanCreateShoppingList()) then return true end
  if #specs == 0 then
    local done, delWhy = H.DeleteShoppingList(listName, { background = true })
    if done ~= nil then return true end
    if delWhy == H.WAIT_AH then return nil, delWhy end
    -- Auctionator cannot delete a list: empty it entry by entry instead
    local n, why2 = H.UpdateShoppingList(listName, specs, { remove = true, background = true })
    if n then return true end
    return nil, why2 or delWhy
  end
  local n, why = H.UpdateShoppingList(listName, specs, { remove = true, background = true })
  if n then return true end
  return nil, why
end

-- Puts the Ledger Shopping list on Auctionator's side (S.Push). A push that has to wait for the Auction House waits
-- (db.shoppingPending, saved so a /reload or logout with the AH open loses nothing) and runs again when the AH closes or
-- at the next login.
function S.Sync(db)
  local ok, why = S.Push(S.LIST_NAME, S.Specs(db))
  db.shoppingPending = why == A.History.WAIT_AH or nil
  if ok then return true end
  return nil, why
end

-- Any other named list (FAL-366: a Market watch group): the same push, whose waiting state is kept per list name in
-- db.shoppingLists[name] = specs (saved too), so several lists wait at once without overwriting each other or the Ledger
-- Shopping list. A newer send for the same name replaces its waiting specs. A name pushed or queued is kept in
-- db.shoppingSent[name] = true: the Ledger owns that list from then on (S.WasSent). Same return as S.Push.
function S.SendList(db, listName, specs)
  local ok, why = S.Push(listName, specs)
  if why == A.History.WAIT_AH then
    db.shoppingLists = db.shoppingLists or {}
    db.shoppingLists[listName] = specs
  elseif db.shoppingLists then
    db.shoppingLists[listName] = nil
  end
  if ok or why == A.History.WAIT_AH then
    db.shoppingSent = db.shoppingSent or {}
    db.shoppingSent[listName] = true
  end
  if ok then return true end
  return nil, why
end

-- Has S.SendList written (or queued) the named list before? A name it has not is the player's, if Auctionator has it.
function S.WasSent(db, listName)
  return type(db.shoppingSent) == "table" and db.shoppingSent[listName] == true
end

-- Is it the name of a list the Ledger fills on its own (Ledger Shopping, Targets, Crafts, Disenchant, Vendor, Craft
-- Vendor, Level up, the AH panel's "Ledger")? S.SendList never takes one of those.
function S.OwnList(listName)
  if listName == S.LIST_NAME then return true end
  for _, key in ipairs({ "Targets", "Crafting", "DEDeals", "LevelUp", "VendorDeals" }) do
    local m = A[key]
    if m and (listName == m.LIST_NAME or listName == m.CRAFT_LIST_NAME) then return true end
  end
  return A.UI ~= nil and listName == A.UI.AH_LIST_NAME
end

-- Is a push waiting for the Auction House to close?
function S.Pending(db, listName)
  if listName and listName ~= S.LIST_NAME then return type(db.shoppingLists) == "table" and db.shoppingLists[listName] ~= nil end
  return db.shoppingPending == true
end

-- A push that waited for the Auction House runs once it closes (a frame later, so the AH frame is hidden by then), or at
-- the next login when the game ended with the AH open; a failure then is said in chat.
local function retry()
  if not A.DB.ready then return end
  local db = A.DB.Get()
  local function failed(ok, why)
    if not ok and why ~= A.History.WAIT_AH then A.Print(L["shopping list not saved: %s"]:format(tostring(why))) end
  end
  if db.shoppingPending then failed(S.Sync(db)) end
  if type(db.shoppingLists) == "table" then
    local names = {}
    for name in pairs(db.shoppingLists) do names[#names + 1] = name end
    table.sort(names)
    for _, name in ipairs(names) do failed(S.SendList(db, name, db.shoppingLists[name])) end
  end
end
A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  if C_Timer and C_Timer.After then C_Timer.After(0, retry) else retry() end
end)
A.Events.Register("PLAYER_LOGIN", retry)

local function changed(db)
  version = version + 1
  local ok, why = S.Sync(db)
  if A.Data and A.Data.Changed then A.Data.Changed() end
  return ok, why
end

-- Puts the item on the list. name: its exact name (nil: the client's name for it). Returns true (added) or false (it was
-- on it already), then a reason when the Auctionator side could not be written (the Ledger's list is kept anyway);
-- nil and a reason when the item has no name yet.
function S.Add(db, itemID, name)
  if type(itemID) ~= "number" then return nil, L["nothing to put on a shopping list for %s"]:format(L["this row"]) end
  if indexOf(db, itemID) then return false end
  name = name or A.Market.NameOf(itemID)
  if type(name) ~= "string" or name == "" then return nil, L["name not loaded yet"] end
  local list = store(db)
  list[#list + 1] = { itemID = itemID, name = name }
  local _, why = changed(db)
  return true, why
end

-- Takes the item off the list. Returns whether it was on it, then the Auctionator side's reason when it failed.
function S.Remove(db, itemID)
  local i = type(itemID) == "number" and indexOf(db, itemID)
  if not i then return false end
  table.remove(store(db), i)
  local _, why = changed(db)
  return true, why
end

-- On the list: off it; else on it. Returns true (now on it), false (now off it), or nil and a reason.
function S.Toggle(db, itemID, name)
  if S.Has(db, itemID) then
    S.Remove(db, itemID)
    return false
  end
  local ok, why = S.Add(db, itemID, name)
  if ok == nil then return nil, why end
  return true
end

-- Drops every entry (and Auctionator's list); returns how many there were.
function S.Clear(db)
  local n = S.Count(db)
  if n == 0 then return 0 end
  db.shopping = {}
  changed(db)
  return n
end

-- /fal shopping: opens the window.
function S.Slash()
  if A.UI and A.UI.OpenShopping then A.UI.OpenShopping() else A.Print(L["window not available"]) end
end

-- The Ledger's own shopping list (FAL-321, FAL-373): items the player collects from the right-click menu of any item row,
-- kept in AHLEDGER_DB.shopping, with how many of each to buy.
--   AHLEDGER_DB.shopping = { { itemID = n, name = "Exact name", qty = 1..9999 }, ... }   -- in the order they were added
-- Account-wide, outside settings (neither Reset touches it), in backups and the export string. Nothing is mirrored to
-- Auctionator any more: the Shopping list window's Search on AH button starts a temporary Auctionator search with every
-- entry (S.Terms, History.SearchAdvanced). The old permanent Auctionator list "Ledger Shopping" is deleted once
-- (S.CleanupMirror, db.shoppingMirrorGone). The Targets list ("Ledger Targets") is a different list; the two never mix.
-- Nothing here buys or posts. An item is searched by its exact name with no price cap.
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

S.MAX_QTY = 9999

-- How many of the entry to buy: its saved quantity, 1 when it has none (or a bad one), at most MAX_QTY.
function S.Qty(e)
  local q = type(e) == "table" and tonumber(e.qty)
  if not q then return 1 end
  return math.max(1, math.min(S.MAX_QTY, math.floor(q)))
end

-- How many items to buy in all: the sum of the entries' quantities (what the main window's badge shows).
function S.TotalQty(db)
  local n = 0
  for _, e in ipairs(store(db)) do n = n + S.Qty(e) end
  return n
end

-- The terms of Auctionator's temporary search (Auctionator.API.v1.MultiSearchAdvanced): one per entry with a loaded name,
-- its exact name and quantity. Second result: how many entries had no name and were left out.
function S.Terms(db)
  local terms, skipped = {}, 0
  for _, e in ipairs(store(db)) do
    local spec = S.Spec(e)
    if spec then
      spec.quantity = S.Qty(e)
      terms[#terms + 1] = spec
    else
      skipped = skipped + 1
    end
  end
  return terms, skipped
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

-- The old permanent Auctionator list "Ledger Shopping" (written before FAL-373) is deleted once, and only on a save where
-- the Ledger wrote it: one with shopping entries or an old waiting push (db.shoppingPending). On any other save a list of
-- that name is the player's own and stays; the cleanup is marked done at once. db.shoppingPending then means "ours, not
-- deleted yet", so the decision holds while the delete waits for the Auction House (S.Push) and runs again when the AH
-- closes or at the next login, until Auctionator has no such list (db.shoppingMirrorGone, saved). Without Auctionator's
-- shopping list API nothing happens and nothing is marked.
function S.CleanupMirror(db)
  if db.shoppingMirrorGone then db.shoppingPending = nil; return true end
  if not (db.shoppingPending or #store(db) > 0) then db.shoppingMirrorGone = true; return true end
  db.shoppingPending = true
  local H = A.History
  if not (H and H.CanCreateShoppingList()) then return true end
  local ok, why = S.Push(S.LIST_NAME, {})
  if ok then db.shoppingMirrorGone, db.shoppingPending = true, nil; return true end
  return nil, why
end

-- Any other named list (FAL-366: a Market watch group): the same push, whose waiting state is kept per list name in
-- db.shoppingLists[name] = specs (saved too), so several lists wait at once without overwriting each other. A newer send
-- for the same name replaces its waiting specs. A name pushed or queued is kept in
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

-- Is it the name of a list the Ledger fills on its own (the old Ledger Shopping, Targets, Crafts, Disenchant, Vendor, Craft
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
  return type(db.shoppingLists) == "table" and db.shoppingLists[listName] ~= nil
end

-- A push that waited for the Auction House runs once it closes (a frame later, so the AH frame is hidden by then), or at
-- the next login when the game ended with the AH open; a failure then is said in chat.
local function retry()
  if not A.DB.ready then return end
  local db = A.DB.Get()
  local function failed(ok, why)
    if not ok and why ~= A.History.WAIT_AH then A.Print(L["Auctionator list not saved: %s"]:format(tostring(why))) end
  end
  S.CleanupMirror(db) -- a failure is tried again at the next close or login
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

local function changed()
  version = version + 1
  if A.Data and A.Data.Changed then A.Data.Changed() end
end

-- Puts the item on the list. name: its exact name (nil: the client's name for it). Returns true (added) or false (it was
-- on it already); nil and a reason when the item has no name yet.
function S.Add(db, itemID, name)
  if type(itemID) ~= "number" then return nil, L["nothing to put on a Shopping list for %s"]:format(L["this row"]) end
  if indexOf(db, itemID) then return false end
  name = name or A.Market.NameOf(itemID)
  if type(name) ~= "string" or name == "" then return nil, L["name not loaded yet"] end
  local list = store(db)
  list[#list + 1] = { itemID = itemID, name = name, qty = 1 }
  changed()
  return true
end

-- Sets how many of the item to buy (clamped to 1..MAX_QTY, whole numbers; anything else reads as 1). Returns the saved
-- quantity, or nil when the item is not on the list.
function S.SetQty(db, itemID, qty)
  local i = type(itemID) == "number" and indexOf(db, itemID)
  if not i then return nil end
  local e = store(db)[i]
  local q = S.Qty({ qty = qty })
  if e.qty ~= q then
    e.qty = q
    changed()
  end
  return q
end

-- Takes the item off the list. Returns whether it was on it.
function S.Remove(db, itemID)
  local i = type(itemID) == "number" and indexOf(db, itemID)
  if not i then return false end
  table.remove(store(db), i)
  changed()
  return true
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

-- Drops every entry; returns how many there were.
function S.Clear(db)
  local n = S.Count(db)
  if n == 0 then return 0 end
  db.shopping = {}
  changed()
  return n
end

-- /fal shopping: opens the window.
function S.Slash()
  if A.UI and A.UI.OpenShopping then A.UI.OpenShopping() else A.Print(L["window not available"]) end
end

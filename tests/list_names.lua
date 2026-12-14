-- Tests for Ledger/ListNames.lua (FAL-536): the names of the Auctionator lists the Ledger writes, and the one-time move
-- of a player's lists from the old names ("Ledger Plan", ...) to the "(FAL) ..." ones. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local N, H = A.ListNames, A.History
  local function lower(s) return s:lower() end

  -- every name sorts before a list starting with a letter or digit, whether Auctionator compares case or not
  for _, r in ipairs(N.RENAMES) do
    eq(r[2]:sub(1, 6), "(FAL) ", "new name starts with the prefix: " .. r[2])
    eq(lower(r[2]) < "0" and r[2] < "0", true, "sorts before every digit and letter: " .. r[2])
    eq(N.IsOurs(r[2]), true, "is ours: " .. r[2]); eq(N.IsOurs(r[1]), false, "the old name is not: " .. r[1])
  end
  eq(N.SEARCH, "(FAL) Search", "the search list's name")

  local lists, order, deleted = {}, {}, {}
  local function put(n, items) if not lists[n] then order[#order + 1] = n end; lists[n] = items end
  local function newAPI()
    return {
      ConvertToSearchString = function(_, t) return t.searchString end,
      CreateShoppingList = function(_, n, s) put(n, { unpack(s) }) end,
      GetShoppingListItems = function(_, n) assert(lists[n], "List does not exist: " .. n); return { unpack(lists[n]) } end,
      GetAllShoppingListNames = function() local o = {}; for _, n in ipairs(order) do if lists[n] then o[#o + 1] = n end end; return o end,
      AlterShoppingListItem = function() end,
      DeleteShoppingListItem = function() end,
    }
  end
  local manager = { Delete = function(_, n) assert(lists[n], "List doesn't exist"); lists[n] = nil; deleted[#deleted + 1] = n end }
  local oldAPI, oldShopping, oldPrint = Auctionator and Auctionator.API, Auctionator and Auctionator.Shopping, A.Print
  Auctionator = Auctionator or {}
  local printed = {}
  A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
  local function setup(api, mgr)
    fresh()
    lists, order, deleted, printed = {}, {}, {}, {}
    N.told = {}
    Auctionator.API, Auctionator.Shopping = { v1 = api or newAPI() }, { ListManager = mgr or manager }
  end

  -- ## the old lists move, entries the player added by hand included; the new list's own entries stay first
  setup()
  put("Ledger Plan", { "Linen", "By hand" })
  put("Ledger Vendor", { "Cloth" })
  put("(FAL) Vendor", { "Already" })
  put("Mine", { "Keep me" })
  eq(N.Migrate(), true, "migrated")
  eq(lists["Ledger Plan"], nil, "the old list is gone"); eq(table.concat(lists["(FAL) Plan"] or {}, ","), "Linen,By hand", "all its entries on the new one")
  eq(table.concat(lists["(FAL) Vendor"] or {}, ","), "Already,Cloth", "a new list that exists is merged, not replaced")
  eq(table.concat(lists["Mine"] or {}, ","), "Keep me", "a list of the player's own is not touched")
  eq(A.DB.Get().listsRenamed, true, "marked done"); eq(#printed, 0, "nothing said")
  local before = #deleted
  put("Ledger Sniper", { "Late" })
  N.Migrate()
  eq(lists["Ledger Sniper"] ~= nil and #deleted == before, true, "once per save: a later old-named list is left alone")

  -- ## the AH open: nothing is touched and it is tried again; a failed delete leaves the old list and tells once
  setup()
  put("Ledger Plan", { "Linen" })
  local realShown = AuctionHouseFrame
  AuctionHouseFrame = { IsShown = function() return true end }
  eq(N.Migrate(), false, "AH open: waits"); eq(lists["Ledger Plan"] ~= nil and lists["(FAL) Plan"] == nil, true, "nothing changed")
  eq(#printed, 0, "waiting is not said"); eq(A.DB.Get().listsRenamed, nil, "not marked")
  AuctionHouseFrame = realShown
  local api = newAPI()
  local deadMgr = { Delete = function() error("boom") end }
  setup(api, deadMgr)
  put("Ledger Plan", { "Linen" })
  N.Migrate(); N.Migrate()
  eq(lists["Ledger Plan"] ~= nil, true, "a list that cannot be deleted stays")
  eq(#printed, 1, "and the player is told once")
  eq(A.DB.Get().listsRenamed, nil, "not marked, so it is tried again")

  Auctionator.API, Auctionator.Shopping, A.Print = oldAPI, oldShopping, oldPrint
end

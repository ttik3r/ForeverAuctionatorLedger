-- Tests for the Ledger's shopping list (Source/Ledger/Shopping.lua, FAL-321): add, remove, clear, the Auctionator list
-- "Ledger Shopping" kept in step with remove = true, the saved data and the shared item menu's entries. The window and the
-- real right-clicks are in tests/ui_smoke.lua.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local Sh, H = A.Shopping, A.History
  local names = { [100] = "Linen Cloth", [101] = "Silk Cloth" }
  local realNameOf, realCan, realUpdate, realDelete = A.Market.NameOf, H.CanCreateShoppingList, H.UpdateShoppingList, H.DeleteShoppingList
  A.Market.NameOf = function(id) return names[id] end
  local pushes, deletes, canCreate, pushError = {}, {}, true, nil
  H.CanCreateShoppingList = function() return canCreate end
  H.UpdateShoppingList = function(list, specs, opts)
    if pushError then return nil, pushError end
    pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
    return #specs
  end
  local deleteOpts
  H.DeleteShoppingList = function(list, opts) deletes[#deletes + 1] = list; deleteOpts = opts; return true end

  fresh()
  local db = A.DB.Get()
  local n
  eq(type(db.shopping) == "table" and #db.shopping, 0, "a new save has an empty shopping list")
  eq(Sh.LIST_NAME, "Ledger Shopping", "the list has its own name, apart from Ledger Targets")
  eq(Sh.LIST_NAME ~= A.Targets.LIST_NAME, true, "it is not the Targets list")

  -- ## Add
  eq(Sh.Has(db, 100), false, "not on the list")
  eq(Sh.Add(db, 100), true, "adding says so")
  eq(Sh.Has(db, 100), true, "on the list")
  eq(db.shopping[1].name, "Linen Cloth", "the name of the client is stored")
  eq(#pushes, 1, "an add pushes the list to Auctionator")
  eq(pushes[1].list, "Ledger Shopping", "to the Ledger Shopping list")
  eq(pushes[1].opts.remove, true, "with remove = true: what is no longer wanted leaves it")
  eq(pushes[1].opts.background, true, "as a background push: it never makes Auctionator open its Shopping tab while the AH is open")
  eq(#pushes[1].specs, 1, "one spec"); eq(pushes[1].specs[1].searchString, "Linen Cloth", "searched by its name")
  eq(pushes[1].specs[1].isExact, true, "exactly"); eq(pushes[1].specs[1].maxPrice, nil, "with no price cap")
  eq(Sh.Add(db, 100), false, "adding twice changes nothing"); eq(#pushes, 1, "and pushes nothing")
  local ok, why = Sh.Add(db, 999)
  eq(ok == nil and type(why) == "string", true, "an item with no name yet is refused with a reason")
  eq(Sh.Has(db, 999), false, "and is not added")
  ok = Sh.Add(db, "x")
  eq(ok, nil, "only item IDs are added")
  eq(Sh.Add(db, 101), true, "a second item")
  eq(#pushes[#pushes].specs, 2, "the push holds both"); eq(pushes[#pushes].specs[2].searchString, "Silk Cloth", "in the order they were added")
  eq(Sh.Count(db), 2, "count")

  -- ## Remove, toggle
  eq(Sh.Remove(db, 100), true, "remove")
  eq(Sh.Has(db, 100), false, "off the list"); eq(#pushes[#pushes].specs, 1, "the push holds what is left")
  eq(Sh.Remove(db, 100), false, "removing what is not on it changes nothing")
  eq(Sh.Toggle(db, 100), true, "toggle puts it on"); eq(Sh.Toggle(db, 100), false, "toggle takes it off")
  eq(Sh.Toggle(db, 999), nil, "toggle of an item with no name says why")

  -- ## Clear deletes the Auctionator list
  eq(Sh.Add(db, 100), true, "back on")
  eq(Sh.Clear(db), 2, "clear says how many went"); eq(Sh.Count(db), 0, "empty")
  eq(deletes[#deletes], "Ledger Shopping", "the Auctionator list is deleted with it")
  eq(deleteOpts and deleteOpts.background, true, "as a background delete: it waits while the AH is open")
  eq(Sh.Clear(db), 0, "clearing an empty list does nothing")
  eq(Sh.Add(db, 100), true, "add"); local before = #deletes
  Sh.Remove(db, 100)
  eq(#deletes, before + 1, "taking off the last item deletes the list")

  -- Auctionator that cannot delete a list: the list is emptied entry by entry instead
  H.DeleteShoppingList = function() return nil, "cannot delete" end
  Sh.Add(db, 100)
  n = #pushes
  Sh.Remove(db, 100)
  eq(#pushes == n + 1 and #pushes[#pushes].specs == 0 and pushes[#pushes].opts.remove == true and pushes[#pushes].opts.background == true, true,
    "an empty list is emptied with remove = true (a background push) when it cannot be deleted")
  H.DeleteShoppingList = function(list, opts) deletes[#deletes + 1] = list; deleteOpts = opts; return true end

  -- ## The Ledger's list survives what Auctionator cannot do
  pushError = "no api"
  ok, why = Sh.Add(db, 101)
  eq(ok, true, "the item is on the Ledger's list even when the push fails"); eq(why, "no api", "and the reason comes back")
  pushError = nil
  canCreate = false
  n = #pushes
  Sh.Remove(db, 101); Sh.Add(db, 101)
  eq(#pushes, n, "no shopping list API: nothing is pushed"); eq(Sh.Has(db, 101), true, "the list works without it")
  canCreate = true

  -- ## While the AH is open a push that would create the list waits, and runs once the AH closes
  -- C_Timer stub: frame() runs every callback queued since the last frame (A.Data.Changed coalesces through it too)
  local ahWait, timers, ran, realTimer = true, {}, 0, C_Timer
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  local function frame() while timers[ran + 1] do ran = ran + 1; timers[ran]() end end
  H.UpdateShoppingList = function(list, specs, opts)
    if ahWait and opts.background then return nil, H.WAIT_AH end
    pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
    return #specs
  end
  Sh.Remove(db, 101)
  ok, why = Sh.Add(db, 101)
  eq(ok, true, "the item goes on the Ledger's list while the AH is open"); eq(why, H.WAIT_AH, "and the reason says the push waits")
  eq(Sh.Pending(db), true, "the push is pending"); eq(db.shoppingPending, true, "in the save: a /reload or logout keeps it")
  n = #pushes
  ahWait = false
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(#pushes, n, "not on the close event itself: a frame later, once the AH frame is hidden")
  frame()
  eq(#pushes, n + 1, "the waiting push runs once the AH closed")
  eq(pushes[#pushes].specs[#pushes[#pushes].specs].searchString, "Silk Cloth", "with the item added while it was open")
  eq(Sh.Pending(db), false, "nothing waits any more")
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame()
  eq(#pushes, n + 1, "a close with nothing waiting pushes nothing")
  -- the game ends with the AH open: the next login pushes what waited
  Sh.Remove(db, 101)
  ahWait = true
  Sh.Add(db, 101)
  eq(Sh.Pending(db), true, "an add with the AH open waits")
  n = #pushes
  ahWait = false
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#pushes, n + 1, "the next login pushes the list that waited"); eq(Sh.Pending(db), false, "and nothing waits after it")
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#pushes, n + 1, "a login with nothing waiting pushes nothing")
  -- the delete of an emptied list waits too while the AH is open
  H.DeleteShoppingList = function(list, opts)
    if ahWait and opts and opts.background then return nil, H.WAIT_AH end
    deletes[#deletes + 1] = list; return true
  end
  ahWait = true
  local d0 = #deletes
  Sh.Remove(db, 101)
  eq(#deletes == d0 and Sh.Pending(db), true, "taking off the last item with the AH open: the delete waits")
  ahWait = false
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame()
  eq(#deletes == d0 + 1 and deletes[#deletes] == "Ledger Shopping" and not Sh.Pending(db), true, "and runs once the AH closed")
  H.DeleteShoppingList = function(list, opts) deletes[#deletes + 1] = list; deleteOpts = opts; return true end
  frame()
  C_Timer = realTimer
  H.UpdateShoppingList = function(list, specs, opts)
    if pushError then return nil, pushError end
    pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
    return #specs
  end

  -- ## Any named list (FAL-366, a Market watch group): A.UI.SendToShoppingList through Sh.SendList
  do
    names[102] = "Mageweave Cloth"
    local lists, ahOpen, said = {}, false, {}
    local realPrint, realTimer2 = A.Print, C_Timer
    A.Print = function(msg) said[#said + 1] = msg end
    local ran2, timers2 = 0, {}
    C_Timer = { After = function(_, fn) timers2[#timers2 + 1] = fn end }
    local function frame2() while timers2[ran2 + 1] do ran2 = ran2 + 1; timers2[ran2]() end end
    H.UpdateShoppingList = function(list, specs, opts)
      if ahOpen and opts.background and not lists[list] then return nil, H.WAIT_AH end
      local c = {}
      for i, sp in ipairs(specs) do c[i] = sp.searchString end
      lists[list] = c
      return #specs
    end
    H.DeleteShoppingList = function(list, opts)
      if ahOpen and opts and opts.background then return nil, H.WAIT_AH end
      lists[list] = nil; return true
    end
    local realExists, realShow = H.ShoppingListExists, StaticPopup_Show
    H.ShoppingListExists = function(list) return lists[list] ~= nil end
    local asked
    StaticPopup_Show = function(which, text, _, data) asked = { which = which, text = text, data = data } end
    fresh(); db = A.DB.Get()
    local function joined() return table.concat(said, "\n") end

    A.UI.SendToShoppingList("Raid prep", { "100", "101" })
    eq(table.concat(lists["Raid prep"] or {}, ","), "Linen Cloth,Silk Cloth", "a group's items make the list named after it (create)")
    eq(joined():find('2 items sent to Auctionator\'s "Raid prep" shopping list', 1, true) ~= nil, true, "the chat says what was sent")
    eq(Sh.Count(db), 0, "the Ledger Shopping list is untouched"); eq(lists["Ledger Shopping"], nil, "and so is its Auctionator list")
    A.UI.SendToShoppingList("Raid prep", { "102" })
    eq(table.concat(lists["Raid prep"], ","), "Mageweave Cloth", "sending again replaces the contents (update)")

    -- names not loaded are skipped and counted; a key that is not an item ID too
    said = {}
    A.UI.SendToShoppingList("Raid prep", { "100", "999", "g:abc" })
    eq(table.concat(lists["Raid prep"], ","), "Linen Cloth", "items with no loaded name are skipped")
    eq(joined():find("2 skipped: item names not loaded yet", 1, true) ~= nil, true, "the chat says how many were skipped")
    said = {}
    A.UI.SendToShoppingList("Empty", { "999" })
    eq(lists["Empty"], nil, "a group with no named item creates no list"); eq(#said, 1, "and says so")
    -- every list the Ledger fills on its own is refused, whatever group carries its name
    for _, own in ipairs({ "Ledger Shopping", "Ledger Targets", "Ledger", "Ledger Crafts", "Ledger Disenchant", "Ledger Vendor",
      "Ledger Craft Vendor", "AHLedger Level up" }) do
      said = {}
      A.UI.SendToShoppingList(own, { "100" })
      eq(lists[own], nil, "a group cannot take over the Ledger's own list " .. own)
      eq(joined():find("used by the Ledger's own list", 1, true) ~= nil, true, "the chat says why for " .. own)
    end
    eq(asked, nil, "a list name new to Auctionator asks nothing")

    -- a list the player made in Auctionator is replaced only after a yes; once sent, the name is the Ledger's
    lists["Mine"] = { "Hand Picked" }
    A.UI.SendToShoppingList("Mine", { "100" })
    eq(table.concat(lists["Mine"], ","), "Hand Picked", "the player's own list is untouched before the confirm")
    eq(asked and asked.which, "AHLEDGER_REPLACE_LIST", "the player is asked first"); eq(asked and asked.text, "Mine", "naming the list")
    local dialog = StaticPopupDialogs and StaticPopupDialogs.AHLEDGER_REPLACE_LIST
    if dialog then dialog.OnAccept(nil, asked.data) else A.UI.SendToShoppingList(asked.data.name, asked.data.keys, true) end
    eq(table.concat(lists["Mine"], ","), "Linen Cloth", "a yes replaces it with the group's items")
    asked = nil
    A.UI.SendToShoppingList("Mine", { "101" })
    eq(asked, nil, "a list the Ledger sent before is updated without asking again")
    eq(table.concat(lists["Mine"], ","), "Silk Cloth", "and holds the new items")
    lists["Theirs"] = { "Hand Picked" }
    H.ShoppingListExists = function() return nil end
    A.UI.SendToShoppingList("Theirs", { "100" })
    eq(asked and asked.text, "Theirs", "a list Auctionator cannot say exists is asked about too")
    eq(table.concat(lists["Theirs"], ","), "Hand Picked", "and left alone without a yes")
    H.ShoppingListExists = function(list) return lists[list] ~= nil end

    -- AH open: the lists wait, each under its own name, and are pushed when the AH closes
    ahOpen = true; said = {}
    A.UI.SendToShoppingList("Group A", { "100" })
    A.UI.SendToShoppingList("Group B", { "101", "102" })
    Sh.Add(db, 100)
    eq(lists["Group A"] == nil and lists["Group B"] == nil, true, "nothing is created while the AH is open")
    eq(Sh.Pending(db, "Group A") and Sh.Pending(db, "Group B") and Sh.Pending(db), true, "both groups and the Ledger list wait at once")
    eq(joined():find('Auctionator\'s "Group A" list updates when you close the Auction House', 1, true) ~= nil, true, "the chat says it follows the AH closing")
    A.UI.SendToShoppingList("Group A", { "102" })
    eq(#db.shoppingLists["Group A"], 1, "a newer send for the same group replaces its waiting items")
    ahOpen = false
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame2()
    eq(table.concat(lists["Group A"] or {}, ","), "Mageweave Cloth", "Group A is pushed with its newest items once the AH closed")
    eq(table.concat(lists["Group B"] or {}, ","), "Silk Cloth,Mageweave Cloth", "Group B is pushed too, not overwritten by A")
    eq(table.concat(lists["Ledger Shopping"] or {}, ","), "Linen Cloth", "and the Ledger Shopping list")
    eq(Sh.Pending(db, "Group A") or Sh.Pending(db, "Group B") or Sh.Pending(db), false, "nothing waits any more")
    -- the game ended with the AH open: the next login pushes
    ahOpen = true
    A.UI.SendToShoppingList("Group C", { "100" })
    ahOpen = false
    A.Events.Dispatch("PLAYER_LOGIN")
    eq(table.concat(lists["Group C"] or {}, ","), "Linen Cloth", "a waiting group list is pushed at the next login")
    -- no Auctionator list API: nothing is pushed, nothing errors
    canCreate = false
    A.UI.SendToShoppingList("Group D", { "100" })
    eq(lists["Group D"], nil, "no shopping list API: nothing is pushed")
    canCreate = true
    A.Print, C_Timer = realPrint, realTimer2
    H.ShoppingListExists, StaticPopup_Show = realExists, realShow
    H.UpdateShoppingList = function(list, specs, opts)
      if pushError then return nil, pushError end
      pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
      return #specs
    end
    H.DeleteShoppingList = function(list, opts) deletes[#deletes + 1] = list; deleteOpts = opts; return true end
  end

  -- ## Saved data: backups, export and merge import
  Sh.Clear(db); Sh.Add(db, 100); Sh.Add(db, 101)
  local str = A.Export.Build(db, NOW)
  local parsed = A.Export.Parse(str)
  eq(parsed.data.shopping and #parsed.data.shopping, 2, "the export string holds the list")
  fresh()
  db = A.DB.Get()
  Sh.Add(db, 101)
  A.Export.Merge(db, parsed.data)
  eq(Sh.Count(db), 2, "a merge import adds the items it brings")
  eq(db.shopping[1].itemID, 101, "the list the player has stays first")
  eq(db.shopping[2].itemID, 100, "the new item follows")
  A.Export.Merge(db, parsed.data)
  eq(Sh.Count(db), 2, "a second merge adds nothing")

  A.Market.NameOf, H.CanCreateShoppingList, H.UpdateShoppingList, H.DeleteShoppingList = realNameOf, realCan, realUpdate, realDelete
end

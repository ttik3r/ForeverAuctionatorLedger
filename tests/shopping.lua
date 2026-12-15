-- Tests for the Ledger's shopping list (Source/Ledger/Shopping.lua, FAL-321, FAL-373): add, remove, clear, the quantity of each
-- entry, the terms of Auctionator's temporary search, the one-time delete of the old Auctionator list "Ledger Shopping", the
-- named lists a Market watch group sends, the saved data and the shared item menu's entries. The window and the real clicks
-- are in tests/ui_smoke.lua.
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
  eq(Sh.LIST_NAME, "Ledger Shopping", "the old Auctionator List has its own name, apart from (FAL) Targets")
  eq(Sh.LIST_NAME ~= A.Targets.LIST_NAME, true, "it is not the Targets list")
  local v0 = Sh.Version()

  -- ## Add, remove, toggle, clear change only the saved list: nothing goes to Auctionator
  eq(Sh.Has(db, 100), false, "not on the list")
  eq(Sh.Add(db, 100), true, "adding says so")
  eq(Sh.Has(db, 100), true, "on the list")
  eq(db.shopping[1].name, "Linen Cloth", "the name of the client is stored")
  eq(db.shopping[1].qty, 1, "a new entry wants one")
  eq(Sh.Version() > v0, true, "the version moves")
  eq(Sh.Add(db, 100), false, "adding twice changes nothing")
  local ok, why = Sh.Add(db, 999)
  eq(ok == nil and type(why) == "string", true, "an item with no name yet is refused with a reason")
  eq(Sh.Has(db, 999), false, "and is not added")
  ok = Sh.Add(db, "x")
  eq(ok, nil, "only item IDs are added")
  eq(Sh.Add(db, 101), true, "a second item")
  eq(Sh.Count(db), 2, "count")
  eq(Sh.Remove(db, 100), true, "remove")
  eq(Sh.Has(db, 100), false, "off the list")
  eq(Sh.Remove(db, 100), false, "removing what is not on it changes nothing")
  eq(Sh.Toggle(db, 100), true, "toggle puts it on"); eq(Sh.Toggle(db, 100), false, "toggle takes it off")
  eq(Sh.Toggle(db, 999), nil, "toggle of an item with no name says why")
  eq(Sh.Add(db, 100), true, "back on")
  local v1 = Sh.Version()
  eq(Sh.TotalQty(db), Sh.Count(db), "one of each: the total is the count")
  Sh.SetQty(db, 100, 10); Sh.SetQty(db, 101, 4)
  eq(Sh.TotalQty(db), 14, "the total is the sum of the quantities")
  db.shopping[1].qty = "junk"; db.shopping[2].qty = 4
  eq(Sh.TotalQty(db), 5, "a bad saved quantity counts as one")
  eq(Sh.Clear(db), 2, "clear says how many went"); eq(Sh.Count(db), 0, "empty")
  eq(Sh.Version() > v1, true, "clear moves the version")
  eq(Sh.Clear(db), 0, "clearing an empty list does nothing")
  eq(#pushes + #deletes, 0, "none of it touched Auctionator")

  -- ## Quantity: saved per entry, 1 to 9999, 1 when there is none
  Sh.Add(db, 100); Sh.Add(db, 101)
  eq(Sh.Qty(db.shopping[1]), 1, "an entry starts at one")
  eq(Sh.SetQty(db, 100, 5), 5, "setting a quantity says what was saved"); eq(db.shopping[1].qty, 5, "it is saved on the entry")
  eq(Sh.Qty(db.shopping[1]), 5, "and read back")
  eq(Sh.SetQty(db, 100, 0), 1, "zero is one"); eq(Sh.SetQty(db, 100, -3), 1, "so is a negative number")
  eq(Sh.SetQty(db, 100, 12000), 9999, "more than 9999 is 9999"); eq(db.shopping[1].qty, 9999, "saved clamped")
  eq(Sh.SetQty(db, 100, 7.9), 7, "a fraction is cut"); eq(Sh.SetQty(db, 100, "12"), 12, "a number typed as text counts")
  eq(Sh.SetQty(db, 100, "abc"), 1, "text is one")
  eq(Sh.SetQty(db, 555, 3), nil, "an item that is not on the list has no quantity")
  db.shopping[2].qty = nil
  eq(Sh.Qty(db.shopping[2]), 1, "an entry saved without a quantity reads as one")
  db.shopping[2].qty = "junk"
  eq(Sh.Qty(db.shopping[2]), 1, "so does a bad one")
  local vq = Sh.Version()
  Sh.SetQty(db, 100, 3)
  eq(Sh.Version() > vq, true, "a new quantity moves the version")
  vq = Sh.Version()
  Sh.SetQty(db, 100, 3)
  eq(Sh.Version(), vq, "the same quantity again changes nothing")

  -- ## The terms of Auctionator's temporary search: every entry with a loaded name, exact, with its quantity
  Sh.SetQty(db, 100, 4); Sh.SetQty(db, 101, 2)
  local terms, skipped = Sh.Terms(db)
  eq(#terms, 2, "one term per entry"); eq(skipped, 0, "none skipped")
  eq(terms[1].searchString, "Linen Cloth", "the exact name"); eq(terms[1].isExact, true, "searched exactly")
  eq(terms[1].quantity, 4, "with its quantity"); eq(terms[2].searchString, "Silk Cloth", "in the order they were added")
  eq(terms[2].quantity, 2, "each its own"); eq(terms[1].maxPrice, nil, "no price cap")
  db.shopping[#db.shopping + 1] = { itemID = 300, name = "" }
  db.shopping[#db.shopping + 1] = { itemID = 301 }
  terms, skipped = Sh.Terms(db)
  eq(#terms, 2, "entries without a name are left out"); eq(skipped, 2, "and counted")
  db.shopping[3], db.shopping[4] = nil, nil
  db.shopping[2].qty = nil
  eq(Sh.Terms(db)[2].quantity, 1, "an entry without a quantity searches for one")

  -- ## The old Auctionator list "Ledger Shopping" is deleted once; it waits while the AH is open
  -- C_Timer stub: frame() runs every callback queued since the last frame
  local ahWait, timers, ran, realTimer = true, {}, 0, C_Timer
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  local function frame() while timers[ran + 1] do ran = ran + 1; timers[ran]() end end
  local existing = true
  H.DeleteShoppingList = function(list, opts)
    if ahWait and opts and opts.background then return nil, H.WAIT_AH end
    deletes[#deletes + 1] = list; deleteOpts = opts
    if existing then existing = false; return true end
    return false
  end
  db.shoppingPending = true -- what an older version saved
  eq(db.shoppingMirrorGone, nil, "not deleted yet")
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#deletes, 0, "with the AH open the delete waits"); eq(db.shoppingMirrorGone, nil, "and is not marked done")
  A.Events.Dispatch("PLAYER_LOGIN"); eq(#deletes, 0, "every login asks again, still waiting")
  ahWait = false
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(#deletes, 0, "not on the close event itself: a frame later, once the AH frame is hidden")
  frame()
  eq(#deletes, 1, "it runs once the AH closed"); eq(deletes[1], "Ledger Shopping", "on the old list")
  eq(deleteOpts and deleteOpts.background, true, "as a background delete")
  eq(db.shoppingMirrorGone, true, "and is marked done in the save"); eq(db.shoppingPending, nil, "the old waiting flag is gone")
  A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame()
  eq(#deletes, 1, "it never runs again")
  Sh.Add(db, 100); Sh.Remove(db, 100); Sh.Clear(db)
  eq(#deletes, 1, "and adding, removing and clearing delete nothing")
  -- a save with no Ledger shopping data (no entries, no old waiting push): the Ledger never wrote "Ledger Shopping", so a
  -- list of that name is the player's; nothing is deleted, and the cleanup is marked done for good
  fresh(); db = A.DB.Get()
  deletes, existing = {}, true
  n = #pushes
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#deletes, 0, "a save with no Ledger shopping data deletes nothing"); eq(#pushes, n, "and empties nothing")
  eq(db.shoppingMirrorGone, true, "it is marked done at once"); eq(db.shoppingPending, nil, "with no waiting flag")
  Sh.Add(db, 100, "Linen Cloth")
  A.Events.Dispatch("PLAYER_LOGIN"); A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame()
  eq(#deletes, 0, "entries added later never delete the player's list")
  -- a save with entries (the Ledger mirrored them) and no old flag: deleted once; Auctionator without such a list: done
  fresh(); db = A.DB.Get()
  db.shopping = { { itemID = 100, name = "Linen Cloth" } }
  deletes, existing = {}, false
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#deletes, 1, "a save with entries asks Auctionator once"); eq(db.shoppingMirrorGone, true, "no such list: done")
  -- the decision holds while the delete waits: emptying the list meanwhile still deletes the Ledger's old list
  fresh(); db = A.DB.Get()
  db.shopping = { { itemID = 100, name = "Linen Cloth" } }
  deletes, existing, ahWait = {}, true, true
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#deletes, 0, "waiting for the AH"); eq(db.shoppingPending, true, "the list is remembered as the Ledger's")
  Sh.Clear(db); ahWait = false
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame()
  eq(#deletes, 1, "the delete runs once the AH closed, though the entries are gone"); eq(db.shoppingMirrorGone, true, "done")
  -- Auctionator that cannot delete: the list is emptied instead, once; without the shopping list API nothing is saved
  fresh(); db = A.DB.Get()
  db.shoppingPending = true
  H.DeleteShoppingList = function() return nil, "cannot delete" end
  n = #pushes
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(#pushes == n + 1 and #pushes[#pushes].specs == 0 and pushes[#pushes].list == "Ledger Shopping" and pushes[#pushes].opts.background == true, true,
    "when it cannot be deleted it is emptied (a background push)")
  eq(db.shoppingMirrorGone, true, "done")
  fresh(); db = A.DB.Get()
  db.shoppingPending = true
  canCreate = false
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(db.shoppingMirrorGone, nil, "without Auctionator's shopping list API nothing happens and nothing is marked")
  canCreate = true
  pushError = "no api"
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(db.shoppingMirrorGone, nil, "a failed delete is tried again later")
  pushError = nil
  A.Events.Dispatch("PLAYER_LOGIN")
  eq(db.shoppingMirrorGone, true, "and marked once it worked")
  H.DeleteShoppingList = function(list, opts) deletes[#deletes + 1] = list; deleteOpts = opts; return true end
  frame()
  C_Timer = realTimer
  H.UpdateShoppingList = function(list, specs, opts)
    if pushError then return nil, pushError end
    pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
    return #specs
  end
  fresh(); db = A.DB.Get()
  db.shoppingMirrorGone = true -- what the rest of this file assumes: the cleanup is done
  names[100], names[101] = "Linen Cloth", "Silk Cloth"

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
    eq(joined():find('2 items sent to the Auctionator List "Raid prep"', 1, true) ~= nil, true, "the chat says what was sent")
    eq(Sh.Count(db), 0, "the shopping list is untouched"); eq(lists["Ledger Shopping"], nil, "and no Ledger Shopping List is made")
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
    for _, own in ipairs({ "Ledger Shopping", "(FAL) Targets", "(FAL) AH panel", "(FAL) Crafts", "(FAL) Disenchant", "(FAL) Vendor",
      "(FAL) Craft Vendor", "(FAL) Level up" }) do
      said = {}
      A.UI.SendToShoppingList(own, { "100" })
      eq(lists[own], nil, "a group cannot take over the Ledger's own list " .. own)
      eq(joined():find("used by the Ledger Shopping List", 1, true) ~= nil, true, "the chat says why for " .. own)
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
    eq(lists["Group A"] == nil and lists["Group B"] == nil, true, "nothing is created while the AH is open")
    eq(Sh.Pending(db, "Group A") and Sh.Pending(db, "Group B"), true, "both groups wait at once")
    eq(joined():find('Auctionator List "Group A" updates when you close the AH', 1, true) ~= nil, true, "the chat says it follows the AH closing")
    A.UI.SendToShoppingList("Group A", { "102" })
    eq(#db.shoppingLists["Group A"], 1, "a newer send for the same group replaces its waiting items")
    ahOpen = false
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); frame2()
    eq(table.concat(lists["Group A"] or {}, ","), "Mageweave Cloth", "Group A is pushed with its newest items once the AH closed")
    eq(table.concat(lists["Group B"] or {}, ","), "Silk Cloth,Mageweave Cloth", "Group B is pushed too, not overwritten by A")
    eq(lists["Ledger Shopping"], nil, "and nothing is written to the old Ledger Shopping List")
    eq(Sh.Pending(db, "Group A") or Sh.Pending(db, "Group B"), false, "nothing waits any more")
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

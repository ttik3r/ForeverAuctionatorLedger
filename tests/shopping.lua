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
  H.DeleteShoppingList = function(list) deletes[#deletes + 1] = list; return true end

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
  eq(Sh.Clear(db), 0, "clearing an empty list does nothing")
  eq(Sh.Add(db, 100), true, "add"); local before = #deletes
  Sh.Remove(db, 100)
  eq(#deletes, before + 1, "taking off the last item deletes the list")

  -- Auctionator that cannot delete a list: the list is emptied entry by entry instead
  H.DeleteShoppingList = function() return nil, "cannot delete" end
  Sh.Add(db, 100)
  n = #pushes
  Sh.Remove(db, 100)
  eq(#pushes == n + 1 and #pushes[#pushes].specs == 0 and pushes[#pushes].opts.remove == true, true, "an empty list is emptied with remove = true when it cannot be deleted")
  H.DeleteShoppingList = function(list) deletes[#deletes + 1] = list; return true end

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
  local ahWait, timers, realTimer = true, {}, C_Timer
  C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
  H.UpdateShoppingList = function(list, specs, opts)
    if ahWait and opts.background then return nil, H.WAIT_AH end
    pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
    return #specs
  end
  Sh.Remove(db, 101)
  ok, why = Sh.Add(db, 101)
  eq(ok, true, "the item goes on the Ledger's list while the AH is open"); eq(why, H.WAIT_AH, "and the reason says the push waits")
  eq(Sh.pending, true, "the push is pending")
  n = #pushes
  ahWait = false
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(#pushes, n, "not on the close event itself: a frame later, once the AH frame is hidden")
  for _, fn in ipairs(timers) do fn() end
  eq(#pushes, n + 1, "the waiting push runs once the AH closed")
  eq(pushes[#pushes].specs[#pushes[#pushes].specs].searchString, "Silk Cloth", "with the item added while it was open")
  eq(Sh.pending, false, "nothing waits any more")
  timers = {}
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); for _, fn in ipairs(timers) do fn() end
  eq(#pushes, n + 1, "a close with nothing waiting pushes nothing")
  C_Timer = realTimer
  H.UpdateShoppingList = function(list, specs, opts)
    if pushError then return nil, pushError end
    pushes[#pushes + 1] = { list = list, specs = specs, opts = opts }
    return #specs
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

-- Craft stocks (Ledger/CraftStock.lua, the craft rows of Ledger/Targets.lua): stock counting, missing crafts, held
-- reagents, the profit gate, extra crafts (x1 / x5), the in-place "Ledger Targets" list (the old "AHLedger Crafts"
-- list deleted) and the slash commands.
return function(A, eq, fresh, NOW)
  local CS, T = A.CraftStock, A.Targets
  local M, U = A.Market, A.Util
  local oldAfter, oldFair, oldName, oldPrint = T.after, M.FairPrice, M.NameOf, A.Print
  local pending = {}
  T.after = function(_, fn) pending[#pending + 1] = fn end
  T.state.lastSig, T.state.gen = nil, 0

  local price = { [100] = 1000, [10] = 100, [11] = 50, [200] = 300, [300] = 100, [12] = 500 }
  local names = { [100] = "Bolt", [200] = "Gem", [300] = "Dud", [10] = "Iron", [11] = "Coal", [12] = "Ruby", [13] = "Mystery" }
  M.FairPrice = function(id) return price[id] end
  M.NameOf = function(id) return names[id] end
  local opts = { loop = false, cut = 0.05, marketOf = function(id) return price[id] end, costOf = function() return nil end }

  local function setup()
    fresh()
    local db = A.DB.Get()
    db.recipes[500] = { n = "Bolt", o = 100, q = 1, r = { { 10, 2 }, { 11, 1 } } }
    db.recipes[501] = { n = "Gem", o = 200, q = 2, r = { { 10, 3 } } }
    db.recipes[502] = { n = "Dud", o = 300, q = 1, r = { { 12, 1 } } }
    db.recipes[503] = { n = "Odd", o = 600, q = 1, r = { { 13, 1 } } }
    db.inv["Hero-Realm"] = { bags = { [100] = 2, [10] = 3 }, bank = { [100] = 1 }, mail = { [11] = 1 } }
    db.inv["Alt-Realm"] = { bags = { [100] = 1, [10] = 1 } }
    db.inv["Ignored-Realm"] = { bags = { [100] = 50, [10] = 50, [11] = 50 } }
    db.settings.ignoredChars = { ["Ignored-Realm"] = true }
    A.Posting.Add({ itemID = 100, link = "|cffffffff|Hitem:100::::::::|h[Bolt]|h|r", qty = 2, unit = 900, duration = 3, deposit = 1 })
    A.Posting.OnCreated(7001)
    A.Posting.Add({ itemID = 10, link = "|cffffffff|Hitem:10::::::::|h[Iron]|h|r", qty = 5, unit = 90, duration = 3, deposit = 1 })
    A.Posting.OnCreated(7002)
    return db
  end
  local function rowsOf(res) local by = {}; for _, r in ipairs(res.rows) do by[r.itemID] = r end; return by end
  local function needOf(res) local by = {}; for _, g in ipairs(res.reagents) do by[g.itemID] = g.need end; return by end

  -- ## Stock, missing crafts, held reagents
  local db = setup()
  local inv, listed = CS.Holdings(db, NOW)
  eq(inv[100], 4, "held: bags + bank of this character and the alt, ignored character left out")
  eq(listed[100], 2, "open AH postings counted"); eq(inv[10], 4, "reagents held across characters")
  T.SetKeep(db, 100, 10, { recipe = 500 })
  T.SetKeep(db, 200, 5, { recipe = 501 })
  local res = CS.Compute(db, NOW, opts)
  local by, need = rowsOf(res), needOf(res)
  eq(by[100].stock, 6, "stock = held + listed"); eq(by[100].missing, 4, "missing = keep - stock"); eq(by[100].crafts, 4, "one unit a craft")
  eq(by[200].stock, 0, "nothing held"); eq(by[200].crafts, 3, "5 missing at 2 a craft: 3 crafts")
  eq(by[100].profit, 950 - 250, "estimate: market after the cut - reagents at market"); eq(by[100].source, "estimate", "estimate source")
  eq(by[200].profit, 570 - 300, "estimate with 2 units a craft")
  eq(need[10], 8 + 9 - 4, "Iron: merged across recipes minus held (listed units do not count)")
  eq(need[11], 4 - 1, "Coal: minus the unit in the mail")
  eq(by[100].onList, true, "on the list"); eq(CS.Status(by[100]), "yes", "status yes")

  T.SetKeep(db, 200, nil)
  eq(T.Items(db)[200], nil, "cleared target drops the entry")
  T.SetKeep(db, 100, 7)
  eq(T.Items(db)[100].recipe, 500, "recipe kept when not given")
  res = CS.Compute(db, NOW, opts)
  by = rowsOf(res)
  eq(#res.reagents, 0, "1 craft: 2 Iron and 1 Coal are already held"); eq(by[100].onList, nil, "not on the list")
  eq(by[100].why, "reagents held", "why: reagents held")
  T.SetKeep(db, 100, 3)
  eq(rowsOf(CS.Compute(db, NOW, opts))[100].why, "stocked", "why: stocked")

  -- ## Profit gate
  T.SetKeep(db, 300, 3, { recipe = 502 })
  T.SetKeep(db, 600, 2, { recipe = 503 })
  T.SetKeep(db, 400, 2)
  by = rowsOf(CS.Compute(db, NOW, opts))
  eq(by[300].profit, 95 - 500, "negative estimate"); eq(by[300].make, 0, "losing craft not refilled"); eq(by[300].why, "no profit", "why: no profit")
  eq(by[600].profit, nil, "reagent without a price: unknown"); eq(by[600].why, "no price", "why: no price"); eq(by[600].make, 0, "unknown not refilled")
  eq(by[400].why, "no recipe", "why: no recipe")
  T.SetKeep(db, 100, 10)
  local o2 = { loop = { byID = { [100] = { profit = 1000, made = 5, sold = 4 } } }, cut = 0.05, marketOf = opts.marketOf, costOf = opts.costOf }
  by = rowsOf(CS.Compute(db, NOW, o2))
  eq(by[100].profit, 250, "realised profit per craft from the craft loop"); eq(by[100].source, "realised", "realised source")
  o2.loop.byID[100].profit = -400
  by = rowsOf(CS.Compute(db, NOW, o2))
  eq(by[100].why, "no profit", "realised loss blocks the refill even when the estimate is positive")
  o2.costOf = function(id) return id == 10 and 600 or nil end
  o2.loop = false
  eq(rowsOf(CS.Compute(db, NOW, o2))[100].profit, 950 - 1250, "cost basis used before market for reagents")

  -- ## Extra crafts (x1 / x5) on top of the gate, used up by crafts
  eq(CS.AddCrafts(db, 300, 1, 502, NOW), 1, "x1"); eq(CS.AddCrafts(db, 300, 5, nil, NOW), 6, "x5 adds to x1")
  by = rowsOf(CS.Compute(db, NOW, opts))
  eq(by[300].make, 6, "extra crafts bypass the profit gate"); eq(by[300].onList, true, "extras on the list")
  eq(CS.Status(by[300]), "extra only (craft loses money)", "status shows the gate")
  A.Crafts.Add(db, A.Crafts.Record("Hero-Realm", 502, { 300, 2 }, { { 12, 2 } }, NOW + 10))
  eq(CS.Extra(db, 300, T.Items(db)[300], 1), 4, "crafts made since count against the extras")
  eq(CS.AddCrafts(db, 300, 1, nil, NOW + 20), 5, "x1 after crafting: remaining + 1")
  eq(CS.ClearExtras(db), 1, "extras cleared"); eq(T.Items(db)[300].keep, 3, "target survives clearing extras")

  -- ## Cached compute: reused until a record, target or inventory snapshot changes
  local c1 = CS.Compute(db, NOW)
  eq(CS.Compute(db, NOW) == c1, true, "nothing changed: the cached result")
  A.Inventory.Set(db, "Alt-Realm", "bags", { [100] = 1, [10] = 1 }, NOW + 1)
  eq(CS.Compute(db, NOW) == c1, true, "identical bag snapshot: still cached")
  A.Inventory.Set(db, "Alt-Realm", "bags", { [100] = 1, [10] = 2 }, NOW + 2)
  local c2 = CS.Compute(db, NOW)
  eq(c2 ~= c1, true, "inventory change: recomputed")
  T.SetKeep(db, 300, 4)
  eq(CS.Compute(db, NOW) ~= c2, true, "target change: recomputed")

  -- ## Shopping list updated in place
  local lists, calls = {}, { alter = 0, create = 0, remove = 0, delete = 0 }
  local api = {
    ConvertToSearchString = function(_, t) return string.format('"%s";;%d;%d', t.searchString, t.maxPrice or 0, t.quantity or 0) end,
    CreateShoppingList = function(_, n, s) calls.create = calls.create + 1; lists[n] = s end,
    GetShoppingListItems = function(_, n) assert(lists[n], "no list"); local o = {}; for i, v in ipairs(lists[n]) do o[i] = v end; return o end,
    AlterShoppingListItem = function(_, n, old, new)
      calls.alter = calls.alter + 1
      for i, v in ipairs(lists[n]) do if v == old then lists[n][i] = new; return end end
      error("no entry")
    end,
    DeleteShoppingListItem = function(_, n, item)
      calls.remove = calls.remove + 1
      for i, v in ipairs(lists[n]) do if v == item then table.remove(lists[n], i); return end end
      error("no entry")
    end,
    DeleteShoppingList = function(_, n) calls.delete = calls.delete + 1; lists[n] = nil end,
  }
  Auctionator = Auctionator or {}
  local oldAPI = Auctionator.API
  Auctionator.API = { v1 = api }
  db = setup()
  T.state.lastSig, T.state.oldGone = nil, nil
  lists["AHLedger Crafts"] = { '"Iron";;0;3' }
  lists["Ledger Raid prep"] = { '"Flask";;0;1' }
  T.SetKeep(db, 100, 10, { recipe = 500 })
  T.SetKeep(db, 200, 5, { recipe = 501 })
  local L = T.LIST_NAME
  eq(L, "Ledger Targets", "one list, Ledger prefix")
  local n = T.Refresh()
  eq(n, 2, "two reagents to buy"); eq(calls.create, 1, "list created once")
  eq(lists[L][1], '"Iron";;0;13', "Iron count"); eq(lists[L][2], '"Coal";;0;3', "Coal count")
  eq(lists["AHLedger Crafts"], nil, "the old craft stock list is deleted"); eq(calls.delete, 1, "deleted once")
  eq(lists["Ledger Raid prep"] ~= nil, true, "the raid prep list (made on request, maybe edited) stays")
  eq(T.state.oldGone, true, "old list gone: not asked again this session")
  A.Inventory.Set(db, "Alt-Realm", "bags", { [100] = 1, [10] = 6 }, NOW)
  T.Refresh()
  eq(lists[L][1], '"Iron";;0;8', "count altered after an inventory change"); eq(calls.alter, 1, "one alter"); eq(calls.create, 1, "no recreate")
  T.Refresh()
  eq(calls.alter, 1, "unchanged list: no calls")
  CS.AddCrafts(db, 100, 1, 500, NOW); T.Refresh()
  eq(lists[L][1], '"Iron";;0;10', "x1 adds 2 Iron on top of the targets"); eq(lists[L][2], '"Coal";;0;4', "x1 adds 1 Coal")
  CS.AddCrafts(db, 100, 5, 500, NOW); T.Refresh()
  eq(lists[L][1], '"Iron";;0;20', "x5 adds 10 more Iron"); eq(lists[L][2], '"Coal";;0;9', "x5 adds 5 more Coal")
  eq(calls.create, 1, "still created once")
  CS.ClearExtras(db); T.SetKeep(db, 200, nil)
  local _, _, st = T.Refresh()
  eq(#lists[L], 1, "Iron no longer needed: removed"); eq(lists[L][1], '"Coal";;0;3', "Coal kept"); eq(st.removed, 1, "removed stat")
  eq(calls.remove, 1, "DeleteShoppingListItem used"); eq(calls.create, 1, "no recreate on removal"); eq(calls.delete, 1, "only the old list was deleted")
  T.SetKeep(db, 100, nil)
  n = T.Refresh()
  eq(n, 0, "no targets: nothing to buy"); eq(#lists[L], 0, "list emptied in place"); eq(calls.create, 1, "not recreated")
  local before = calls.remove + calls.alter
  T.Refresh()
  eq(calls.remove + calls.alter, before, "nothing pushed when there is nothing to change")

  -- ## Debounced refresh
  local refreshes, oldRefresh, bgSeen = 0, T.Refresh, nil
  T.Refresh = function(_, bg) refreshes = refreshes + 1; bgSeen = bg end
  pending = {}
  T.Schedule(); T.Schedule(); A.Data.Changed()
  for _, fn in ipairs(pending) do fn() end
  eq(refreshes, 1, "several triggers: one refresh after the last")
  eq(bgSeen, true, "a scheduled push is a background push (waits while the AH is open)")
  pending = {}
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  for _, fn in ipairs(pending) do fn() end
  eq(refreshes, 2, "the AH closing runs a waiting push")
  T.Refresh = oldRefresh

  -- ## Slash commands
  local printed = {}
  A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
  db = setup()
  T.state.lastSig = nil
  A.SlashHandler("target 100 12")
  eq(T.Items(db)[100].keep, 12, "/fal target <id> <n>"); eq(T.Items(db)[100].recipe, 500, "recipe found for the item")
  eq(printed[#printed]:find("Bolt: target 12, have 6, short 6, craft", 1, true) ~= nil, true, "target prints the row")
  A.SlashHandler("target bolt 3")
  eq(T.Items(db)[100].keep, 3, "/fal target by recipe output name, any case")
  A.SlashHandler("keep bolt 5")
  eq(T.Items(db)[100].keep, 5, "/fal keep, the old name, still sets the target")
  eq(printed[#printed]:find("target 5", 1, true) ~= nil and printed[#printed]:find("keep", 1, true) == nil, true, "and answers with target, not keep")
  A.SlashHandler("target |cffffffff|Hitem:200::::::::|h[Gem]|h|r 4")
  eq(T.Items(db)[200].keep, 4, "/fal target by link")
  printed = {}
  A.SlashHandler("target")
  eq(#printed, 2, "/fal target lists every target")
  A.SlashHandler("target 200 clear")
  eq(T.Items(db)[200], nil, "/fal target <item> clear")
  A.SlashHandler("target 100 0")
  eq(T.Items(db)[100], nil, "/fal target <item> 0 clears")
  A.SlashHandler("target nothing")
  eq(printed[#printed]:find("/fal target", 1, true) ~= nil, true, "bad input prints usage")
  A.SlashHandler("craftlist 100 2")
  eq(T.Items(db)[100].extra, 2, "/fal craftlist <item> <n> adds crafts")
  eq(#lists[L], 1, "list pushed: 2 crafts need 4 Iron (4 held) and 2 Coal (1 held)"); eq(lists[L][1], '"Coal";;0;1', "Coal count")
  A.SlashHandler("craftlist 300 1")
  eq(T.Items(db)[300].extra, 1, "craftlist on a recipe output")
  A.SlashHandler("craftlist 999 1")
  eq(T.Items(db)[999], nil, "no recipe: nothing stored")
  eq(printed[#printed]:find("no recipe cached", 1, true) ~= nil, true, "no recipe message")
  A.SlashHandler("craftlist CLEAR")
  eq(next(T.Items(db)), nil, "/fal craftlist clear (any case) drops extras-only entries")
  for _, line in ipairs(printed) do
    local l = line:lower()
    eq(l:find("error", 1, true) or l:find("failed", 1, true) or l:find("could not", 1, true), nil, "slash output reads clean: " .. line)
  end

  Auctionator.API = oldAPI
  T.after, M.FairPrice, M.NameOf, A.Print = oldAfter, oldFair, oldName, oldPrint
  T.state.lastSig, T.state.last = nil, nil
  fresh()
end

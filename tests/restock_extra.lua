-- Tests for per-AH cut in Restock/Crafts, the in-place shopping list update and the break-even nudge.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local R, H, Q = A.Restock, A.History, A.Query

  -- ## Cut per AH
  local rows = {
    { itemName = "Fac", itemID = 1, saleRate = 0.9, soldQty = 10, gross = 1000, cut = 300, perDay = 1 }, -- recorded ratio is ignored
    { itemName = "Bw", itemID = 2, saleRate = 0.9, soldQty = 10, ah = "blackwater", perDay = 1 },
    { itemName = "Bw2", itemID = 3, saleRate = 0.9, soldQty = 10, perDay = 1 },
  }
  local c = R.Candidates(rows, function() return 1000 end, function() return 500 end, {})
  local by = {}
  for _, x in ipairs(c) do by[x.itemName] = x end
  eq(by.Fac.afterCut, 950, "faction item: 5% cut"); eq(by.Bw.afterCut, 850, "blackwater item: 15% cut")
  eq(by.Bw2.afterCut, 950, "no ah: faction cut")
  c = R.Candidates({ rows[3] }, function() return 1000 end, function() return 500 end, { ah = "blackwater" })
  eq(c[1].afterCut, 850, "cfg.ah wins over the default")
  eq(A.Market.FALLBACK_CUT, nil, "blended fallback cut is gone")

  -- Query.Items carries the AH most units sold through
  fresh()
  local db = A.DB.Get()
  local function sale(name, id, ah, qty, gross)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 100, itemID = id, itemName = name, qty = qty, gross = gross,
      cut = ah == "blackwater" and gross * 0.15 or gross * 0.05, ah = ah, char = "Jandro", house = "R-A" }
  end
  sale("Mix", 7, "faction", 2, 200); sale("Mix", 7, "blackwater", 5, 500); sale("Solo", 8, "faction", 1, 100)
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 100, itemID = 9, itemName = "NoAH", qty = 1, gross = 5, cut = 0, char = "Jandro", house = "R-A" }
  local items = {}
  for _, it in ipairs(Q.Items(db, "all", nil, NOW, nil, "net", false)) do items[it.itemName] = it end
  eq(items.Mix.ah, "blackwater", "Items: dominant AH by units"); eq(items.Solo.ah, "faction", "Items: faction")
  eq(items.NoAH.ah, nil, "Items: thin evidence leaves ah nil")

  -- ## Shopping list updated in place
  local lists, calls = {}, { alter = 0, create = 0, delete = 0 }
  local api = {
    ConvertToSearchString = function(_, t) return string.format('"%s";;%d;%d', t.searchString, t.maxPrice or 0, t.quantity or 0) end,
    CreateShoppingList = function(_, n, s) calls.create = calls.create + 1; lists[n] = s end,
    GetShoppingListItems = function(_, n) assert(lists[n], "no list"); local o = {}; for i, v in ipairs(lists[n]) do o[i] = v end; return o end,
    AlterShoppingListItem = function(_, n, old, new)
      calls.alter = calls.alter + 1
      for i, v in ipairs(lists[n]) do if v == old then lists[n][i] = new; return end end
      error("no entry")
    end,
    DeleteShoppingList = function(_, n) calls.delete = calls.delete + 1; lists[n] = nil end,
  }
  Auctionator = Auctionator or {}
  local oldAPI = Auctionator.API
  Auctionator.API = { v1 = api }
  local function spec(n, max, q) return { searchString = n, isExact = true, maxPrice = max, quantity = q } end
  local n, err, st = H.UpdateShoppingList("L", { spec("A", 10, 1), spec("B", 20, 2) })
  eq(n, 2, "new list: count"); eq(st.created, 2, "missing list is created"); eq(calls.create, 1, "created once")
  n, err, st = H.UpdateShoppingList("L", { spec("A", 15, 1), spec("B", 20, 2) })
  eq(calls.create, 1, "existing list is not recreated"); eq(calls.alter, 1, "only the changed entry is altered")
  eq(st.altered, 1, "altered stat"); eq(lists.L[1], '"A";;15;1', "A updated in place"); eq(lists.L[2], '"B";;20;2', "B untouched")
  n, err, st = H.UpdateShoppingList("L", { spec("C", 5, 1), spec("B", 20, 2) })
  eq(lists.L[1], '"C";;5;1', "freed entry reused for a new item"); eq(calls.create, 1, "still no recreate")
  n, err, st = H.UpdateShoppingList("L", { spec("C", 5, 1) })
  eq(st.left, 1, "unwanted entry left alone"); eq(#lists.L, 2, "list keeps its entries")
  n, err, st = H.UpdateShoppingList("L", { spec("C", 5, 1), spec("D", 5, 1), spec("E", 5, 1) })
  eq(st.recreated, true, "more items than entries: recreated through delete"); eq(calls.delete, 1, "delete used"); eq(#lists.L, 3, "all items present")
  -- a background push with the AH open never creates or recreates the list (Auctionator would open and search it)
  local oldAH = AuctionHouseFrame
  AuctionHouseFrame = { IsShown = function() return true end }
  local before = { create = calls.create, alter = calls.alter, delete = calls.delete }
  local bg = { background = true }
  n, err = H.UpdateShoppingList("New", { spec("A", 1, 1) }, bg)
  eq(n, nil, "AH open: no new list"); eq(err, H.WAIT_AH, "AH open: waits for it to close"); eq(lists.New, nil, "nothing created")
  n, err = H.UpdateShoppingList("L", { spec("C", 5, 1), spec("D", 6, 1), spec("E", 5, 1), spec("F", 5, 1) }, bg)
  eq(err, H.WAIT_AH, "AH open: no recreate"); eq(lists.L[2], '"D";;5;1', "nothing altered before the wait")
  eq(calls.create + calls.alter + calls.delete, before.create + before.alter + before.delete, "no list calls while waiting")
  n, err, st = H.UpdateShoppingList("L", { spec("C", 5, 1), spec("D", 6, 1), spec("E", 5, 1) }, bg)
  eq(n, 3, "AH open: an in-place update still goes through"); eq(st.altered, 1, "D altered"); eq(lists.L[2], '"D";;6;1', "D updated")
  AuctionHouseFrame = { IsShown = function() return false end }
  n, err, st = H.UpdateShoppingList("New", { spec("A", 1, 1) }, bg)
  eq(n, 1, "AH closed: the background push creates the list"); eq(st.created, 1, "created stat")
  AuctionHouseFrame = oldAH
  api.AlterShoppingListItem = nil
  eq(H.CanAlterShoppingList(), false, "alter API missing detected")
  n, err, st = H.UpdateShoppingList("L2", { spec("A", 1, 1) })
  eq(n, 1, "without the alter API the list is created"); eq(st.created, 1, "created stat")
  Auctionator.API = oldAPI

  -- ## Break-even nudge
  fresh()
  db = A.DB.Get()
  db.inv["Jandro-R"] = { bags = { [100] = 10, [101] = 5, [102] = 4 }, bank = { [100] = 5 } }
  local cost = { [100] = 1000, [101] = 1000 }
  local value = { [100] = 1500, [101] = 1040, [102] = 3000 }
  local pos = { [102] = { qty = 4, cost = 4 * 1200, dep = 40 } }
  local out, total = R.BreakEven(db, NOW, function(id) return cost[id] end, pos, function(id) return value[id] end, function(id) return "I" .. id end, {})
  eq(#out, 2, "101 does not beat cost after the 5% cut (988 < 1000)")
  eq(out[1].itemID, 102, "best total profit first"); eq(out[1].costSource, "flips", "cost from the open Flips position")
  eq(out[1].profitUnit, 2850 - 10 - 1200, "profit per unit: after cut, minus deposit, minus cost")
  eq(out[2].itemID, 100, "100 qualifies"); eq(out[2].held, 15, "held counts bags and bank"); eq(out[2].profitUnit, 1425 - 1000, "profit per unit 100")
  eq(total, out[1].profit + out[2].profit, "total")
  out = R.BreakEven(db, NOW, function(id) return cost[id] end, pos, function(id) return value[id] end, nil, { ah = "blackwater" })
  eq(#out, 2, "15% cut: 101 (884) still below cost, 100 and 102 qualify"); eq(out[2].profitUnit, 1275 - 1000, "blackwater cut applied")
  out = R.BreakEven(db, NOW, function() return nil end, nil, function(id) return value[id] end, nil, {})
  eq(#out, 0, "no cost known: no nudge")
  db.inv["Jandro-R"].bags[100] = nil; db.inv["Jandro-R"].bank[100] = nil
  out = R.BreakEven(db, NOW, function(id) return cost[id] end, pos, function(id) return value[id] end, nil, {})
  eq(#out, 1, "nothing held: only 102 left")

  eq(type(R.OpenPositions(db, NOW)), "table", "OpenPositions returns a table")
end

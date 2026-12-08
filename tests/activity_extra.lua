-- Tests for Activity multi-select sums, manual entries / corrections (Ledger/Manual.lua) and the import
-- undo button path. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local Q, M, L = A.Query, A.Manual, A.ImportLog

  -- ## Selection sums (pure)
  local rows = {
    { id = 10, inn = 500, out = 0 }, { id = 11, inn = 0, out = 200 }, { id = 12, inn = 100, out = 30 },
    { id = 13, inn = 0, out = 0 }, { id = 14, inn = 40, out = 0 },
  }
  local sum = Q.SumSelected(rows, { [10] = true, [11] = true, [99] = true })
  eq(sum.n, 2, "sum counts only visible selected rows"); eq(sum.inn, 500, "sum in"); eq(sum.out, 200, "sum out"); eq(sum.net, 300, "sum net")
  eq(Q.SumSelected(rows, {}).n, 0, "empty selection")
  eq(Q.SumSelected({ { inn = 5, out = 0 } }, { [1] = true }).n, 0, "rows without id are never selected")
  local sel = {}
  eq(Q.SelectRange(rows, sel, 11, 14), 4, "range size")
  eq(sel[10], nil, "range starts at the anchor"); eq(sel[11] and sel[12] and sel[13] and sel[14], true, "range covers the rows")
  sel = {}
  Q.SelectRange(rows, sel, 14, 12)
  eq(sel[12] and sel[13] and sel[14] and not sel[11], true, "range works upwards")
  sel = {}
  eq(Q.SelectRange(rows, sel, 77, 13), 1, "range with a hidden anchor selects the clicked row"); eq(sel[13], true, "clicked row")
  eq(Q.SelectRange(rows, {}, 10, 77), 0, "range to a hidden row selects nothing")

  -- ## Parsing
  local f = M.Parse("Linen Cloth 20 12g 5s")
  eq(f.name, "Linen Cloth", "parse name"); eq(f.qty, 20, "parse qty"); eq(f.amount, 120500, "parse amount")
  f = M.Parse("Elixir 2 20 5g")
  eq(f.name, "Elixir 2", "parse name ending in a number"); eq(f.qty, 20, "qty before gold"); eq(f.amount, 50000, "plain gold")
  f = M.Parse("Linen Cloth 3 12.5")
  eq(f.amount, 125000, "plain number is gold")
  f = M.Parse("Repair bill 1 -3g")
  eq(f.amount, -30000, "negative amount parses")
  eq(M.Parse("Linen Cloth 12g"), nil, "no quantity")
  eq(M.Parse("Linen"), nil, "too short")
  eq(M.Parse("Linen 0 5g"), nil, "zero quantity")
  f = M.Parse("|cff1eff00|Hitem:2453::::::::|h[Bruiseweed]|h|r 4 2g")
  eq(f.name, "Bruiseweed", "link name"); eq(f.itemID, 2453, "link id"); eq(f.qty, 4, "link qty")
  eq(M.GoldText(125000), "12g50s", "gold text"); eq(M.ParseGold(M.GoldText(123456)), 123456, "gold text round trip")
  eq(M.ParseGold("-1g", false), nil, "negative refused unless allowed")
  eq(M.FromFields("  Foo ", "3", "1g").name, "Foo", "dialog fields")
  eq(M.FromFields("Foo", "1.5", "1g"), nil, "fractional quantity refused")

  -- ## Manual entries
  fresh()
  local db = A.DB.Get()
  local function sale(t, gross)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemName = "Foo", itemID = 100, qty = 5, gross = gross,
      cut = math.floor(gross / 20), depositBack = 10, char = "Jandro-Realm", house = "Realm-Alliance" }
    return db.sales[#db.sales]
  end
  local s1, s2 = sale(NOW - 7200, 1000), sale(NOW - 3600, 2000)
  local v0 = A.Data.version
  local rec = M.Add(db, "sale", { name = "Bar", qty = 2, amount = 5000 })
  eq(rec.manual, true, "manual flag"); eq(rec.gross, 5000, "manual sale gross"); eq(rec.cut, 0, "manual sale cut"); eq(rec.char, "Jandro-Realm", "stamped char")
  eq(A.Data.version > v0, true, "add drops the caches")
  eq(db.sales[#db.sales], rec, "new entry goes last")
  local old = M.Add(db, "sale", { name = "Old", qty = 1, amount = 700 }, NOW - 5000)
  eq(db.sales[2], old, "older entry is inserted in time order")
  for i = 2, #db.sales do eq(db.sales[i - 1].t <= db.sales[i].t, true, "sales stay time sorted " .. i) end
  local buy = M.Add(db, "purchase", { name = "Baz", qty = 4, amount = 4001 })
  eq(buy.price, 4001, "purchase price"); eq(buy.unit, 1000, "purchase unit"); eq(#db.purchases, 1, "purchase listed")
  local other = M.Add(db, "other", { name = "Guild bank refund", qty = 1, amount = -2500 })
  eq(other.kind, "other", "other kind"); eq(other.source, "Guild bank refund", "other source"); eq(other.amount, -2500, "other amount")
  eq(M.Edit(db, rec.id, { name = "  Renamed " }).itemName, "Renamed", "an edit saves a manual sale's new name")
  do
    local link = "|cff1eff00|Hitem:2592::::::::60:::::|h[Wool Cloth]|h|r"
    local e = M.Edit(db, rec.id, { name = link })
    eq(e.itemName, "Wool Cloth", "a pasted item link names the entry"); eq(e.itemID, 2592, "and keeps the item id"); eq(e.link, link, "and the link")
    M.Edit(db, rec.id, { name = "Renamed" })
    eq(rec.itemID, nil, "plain text clears the item id")
  end
  eq(M.Edit(db, other.id, { name = "Bank" }).source, "Bank", "an edit saves a manual other entry's new name")
  eq(M.Edit(db, rec.id, { name = " " }), nil, "an empty name is refused"); eq(rec.itemName, "Renamed", "and keeps the old name")
  eq(M.Edit(db, s1.id, { name = "Hacked" }).itemName, "Foo", "a recorded entry keeps its name")
  do
    local printed, realPrint = {}, A.Print
    A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    A.SlashHandler("counts")
    A.Print = realPrint
    eq(printed[1] and printed[1]:find("postings, %d+ sales") ~= nil, true, "/fal counts prints the record counts")
  end
  eq(M.Add(db, "sale", { name = "X", qty = 1, amount = -5 }), nil, "negative sale refused")
  eq(M.Add(db, "bogus", { name = "X", qty = 1, amount = 5 }), nil, "bad kind refused")

  local ev, byId = Q.Activity(db, "all", nil, NOW), {}
  for _, e in ipairs(ev) do byId[e.id] = e end
  eq(byId[rec.id].manual, true, "activity row carries manual"); eq(byId[rec.id].inn, 5000, "manual sale in the feed")
  eq(byId[buy.id].out, 4001, "manual purchase in the feed")
  eq(#Q.Filter(db.sales, "all", nil, NOW), 4, "Q.Filter still finds every sale")
  local o = A.Other.Rows(db, "all", nil, NOW)
  eq(o[1].manual, true, "other row carries manual"); eq(o[1].amount, -2500, "other row amount")
  eq(M.Mark(byId[rec.id]), " (manual)", "manual mark")

  -- ## Corrections with an audit trail
  local before = Q.Totals(db, "all", nil, NOW).net
  local r = M.Edit(db, s1.id, { qty = 4, amount = 1500 })
  eq(r.edited, true, "edited flag"); eq(r.orig.qty, 5, "orig qty"); eq(r.orig.gross, 1000, "orig gross"); eq(s1.gross, 1500, "gross changed"); eq(s1.qty, 4, "qty changed")
  M.Edit(db, s1.id, { amount = 1800 })
  eq(s1.orig.gross, 1000, "orig keeps the first value")
  eq(Q.Totals(db, "all", nil, NOW).net, before + 800, "totals follow the correction")
  ev = Q.Activity(db, "all", nil, NOW)
  local row
  for _, e in ipairs(ev) do if e.id == s1.id then row = e end end
  eq(row.edited, true, "activity row edited"); eq(row.orig.gross, 1000, "activity row orig"); eq(M.Mark(row), " (edited)", "edited mark")
  local lines = M.OrigLines(row.orig)
  eq(#lines, 2, "tooltip shows the originals"); eq(lines[1], "Quantity was 5", "orig qty line")
  M.Edit(db, s1.id, { qty = 5, amount = 1000 })
  eq(s1.edited, nil, "reverting clears the mark"); eq(s1.orig, nil, "reverting clears orig")
  local p = db.purchases[1]
  M.Edit(db, p.id, { qty = 2 })
  eq(p.manual, true, "still manual"); eq(p.edited, nil, "manual records are edited in place"); eq(p.unit, 2000, "unit follows qty")
  eq(M.Edit(db, 99999, { qty = 1 }), nil, "unknown record")
  eq(M.Edit(db, s1.id, { amount = -1 }), nil, "negative amount refused")
  local fail = { id = A.DB.NextId(), t = NOW - 100, itemName = "Foo", qty = 1, kind = "expired", depositLost = 5, char = "Jandro-Realm" }
  db.failures[#db.failures + 1] = fail
  eq(M.Edit(db, fail.id, { amount = 3 }), nil, "failures have no amount to edit")
  eq(M.Edit(db, fail.id, { qty = 2 }).edited, true, "failure quantity can be corrected")

  -- ## Delete: manual only
  local n = #db.sales
  local okDel = M.Delete(db, s2.id)
  eq(okDel, false, "recorded rows cannot be deleted"); eq(#db.sales, n, "recorded row kept")
  v0 = A.Data.version
  eq(M.Delete(db, rec.id), true, "manual row deleted"); eq(#db.sales, n - 1, "manual row gone")
  eq(A.Data.version > v0, true, "delete drops the caches")
  eq(M.Delete(db, other.id), true, "manual other deleted"); eq(#db.other, 0, "other list empty")

  -- Archived records can be corrected too
  local arch = { sales = { { id = A.DB.NextId(), t = 5, itemName = "Old", qty = 1, gross = 10, cut = 0, depositBack = 0 } },
    purchases = {}, failures = {}, postings = {}, other = {} }
  db.archive = { ["1970-01"] = arch }
  eq(M.Edit(db, arch.sales[1].id, { amount = 20 }).orig.gross, 10, "archived record corrected")
  db.archive = nil

  -- ## Slash command
  fresh()
  db = A.DB.Get()
  A.SlashHandler("add purchase Linen Cloth 20 12g 5s")
  eq(#db.purchases, 1, "slash add purchase"); eq(db.purchases[1].price, 120500, "slash price"); eq(db.purchases[1].qty, 20, "slash qty")
  A.SlashHandler("add other Weekly tip 1 -1g")
  eq(db.other[1].amount, -10000, "slash add other")
  A.SlashHandler("add sale nonsense")
  eq(#db.sales, 0, "bad slash add adds nothing")

  -- ## Undo last import through the button path
  fresh()
  db = A.DB.Get()
  local id = L.Begin(db, "journalator", 3, NOW - 60)
  db.sales[1] = { id = A.DB.NextId(), t = NOW - 100, itemName = "Foo", qty = 1, gross = 100, cut = 5, depositBack = 0, imp = id, key = "k1", char = "Jandro-Realm" }
  db.sales[2] = { id = A.DB.NextId(), t = NOW - 90, itemName = "Foo", qty = 1, gross = 100, cut = 5, depositBack = 0, char = "Jandro-Realm" }
  db.purchases[1] = { id = A.DB.NextId(), t = NOW - 80, itemName = "Bar", qty = 1, price = 50, imp = id, key = "k2", char = "Jandro-Realm" }
  db.importedKeys = { k1 = true, k2 = true }
  local pre = L.Preview(db)
  eq(pre.sales, 1, "preview sales"); eq(pre.purchases, 1, "preview purchases"); eq(#db.sales, 2, "preview removes nothing")
  eq(L.CountsText(pre), "1 sales, 1 purchases", "counts text")

  local shown, savedShow, savedDialogs = {}, StaticPopup_Show, StaticPopupDialogs
  StaticPopupDialogs = StaticPopupDialogs or {}
  StaticPopupDialogs[L.POPUP] = StaticPopupDialogs[L.POPUP] or {
    text = "%s", OnAccept = function(_, data)
      L.UndoAndReport(A.DB.Get())
      if type(data) == "table" and data.onDone then data.onDone() end
    end }
  StaticPopup_Show = function(which, text, _, data) shown = { which = which, text = text, data = data } end
  local done = false
  L.RequestUndo(function() done = true end)
  eq(shown.which, L.POPUP, "button asks through the popup")
  eq(shown.text:find("Journalator", 1, true) ~= nil, true, "popup names the source")
  eq(shown.text:find("1 sales, 1 purchases", 1, true) ~= nil, true, "popup lists the counts")
  eq(#db.sales, 2, "nothing removed before the user confirms")
  StaticPopupDialogs[L.POPUP].OnAccept(nil, shown.data)
  eq(#db.sales, 1, "confirmed undo removes the imported sale"); eq(db.sales[1].imp, nil, "native sale stays")
  eq(#db.purchases, 0, "imported purchase removed"); eq(db.importedKeys.k1, nil, "dedupe key forgotten"); eq(done, true, "onDone called")
  shown = {}
  L.RequestUndo()
  eq(shown.which, nil, "no popup without an import to undo")
  StaticPopup_Show, StaticPopupDialogs = savedShow, savedDialogs
end

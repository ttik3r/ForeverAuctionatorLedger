-- Tests for FAL-425: runs of one character's looting, group shares, unexplained gold, vendor sales, trainers and
-- repairs fold into one row in the Activity Other list and the Recent activity list (Other.Fold, Other.Recent); the
-- records, totals, exports and the selection sum stay one per record. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local O, Q = A.Other, A.Query
  local MIN = 60

  local db
  local function start() fresh(); db = A.DB.Get() end
  -- one record `ago` seconds before NOW
  local function rec(kind, ago, amount, source, char, more)
    local r = { id = A.DB.NextId(), t = NOW - ago, char = char or "Hero-Realm", kind = kind, amount = amount, source = source }
    for k, v in pairs(more or {}) do r[k] = v end
    db.other[#db.other + 1] = r
    return r
  end
  local function shown()
    A.Data.Changed()
    return O.Fold(O.Rows(db, "all", nil, NOW))
  end
  -- the shown rows as "source" (plain) or "source=n" (folded), joined by ";"
  local function shape(rows)
    local t = {}
    for i, r in ipairs(rows) do t[i] = r.n and (r.source .. "=" .. r.n) or r.source end
    return table.concat(t, ";")
  end

  -- ## Each fold group
  start()
  rec("loot", 1 * MIN, 30, "Kobold Miner"); rec("loot", 10 * MIN, 20, "Loot"); rec("loot", 20 * MIN, 10, "Old Chest")
  local rows = shown()
  eq(shape(rows), "Looted \195\151 3=3", "three corpse coins in 30 minutes are one Looted row")
  local f = rows[1]
  eq(f.amount, 60, "the folded row sums the amounts"); eq(f.inn, 60, "the folded row sums what came in"); eq(f.out, 0, "nothing out")
  eq(f.t, NOW - MIN, "t is the newest"); eq(f.first, NOW - 20 * MIN, "first is the oldest")
  eq(f.id, nil, "a folded row has no id, so no single record is edited through it")
  eq(#f.ids, 3, "the folded row lists every record's id"); eq(f.parts[1].source, "Kobold Miner", "the parts keep their sources, newest first")
  eq(f.parts[3].source, "Old Chest", "the oldest part last")
  eq(O.SourceText(f.source, f.kind), "Looted \195\151 3", "the folded row reads Looted x 3")

  start()
  for i = 1, 4 do rec("loot", i * 5 * MIN, 7, "group share") end
  for i = 1, 3 do rec("loot", i * 5 * MIN + 30, 9, "Wolf") end
  eq(shape(shown()), "Group share \195\151 4=4;Looted \195\151 3=3", "group shares fold apart from the corpse coin they interleave with")

  start()
  for i = 1, 3 do rec("other", i * MIN, -100, "Unexplained (restricted)") end
  rec("other", 2 * MIN + 1, -5000, "Unattributed", nil, { detail = "Bank" })
  eq(shape(shown()), "Unexplained (restricted) \195\151 3=3;Unattributed: Bank", "unexplained gold folds, Unattributed does not")

  start()
  rec("vendor", 10, 50, "Linen Cloth \195\151 5"); rec("vendor", 20, -25, "Thread \195\151 5"); rec("vendor", 30, 70, "Vendor")
  rec("vendor", 40, 90, "Copper Ore")
  rows = shown()
  eq(shape(rows), "Sold \195\151 3=3;Thread \195\151 5", "sales at a merchant fold, the purchase between them stays its own row")
  eq(rows[1].amount, 210, "Sold sums the sales only")
  rec("vendor", 50, -30, "Buyback: Copper Ore"); rec("vendor", 60, -10, "Thread")
  rows = shown()
  eq(shape(rows), "Sold \195\151 3=3;Bought \195\151 3=3", "purchases and buybacks fold apart from the sales")
  eq(rows[2].amount, -65, "Bought sums the purchases only"); eq(rows[2].inn, 0, "Bought has nothing in")
  eq(O.SourceText(rows[2].source, rows[2].kind), "Bought \195\151 3", "the folded purchases read Bought x 3")
  eq(rows[2].parts[2].source, "Buyback: Copper Ore", "a buyback is one of the purchases, named in the tooltip")

  start()
  for i = 1, 3 do rec("trainer", i * MIN, -1000, "Riding") end
  eq(shape(shown()), "Trained \195\151 3=3", "trainer visits fold")

  start()
  for i = 1, 3 do rec("repair", i * 30, -40, "Repair") end
  eq(shape(shown()), "Repair \195\151 3=3", "repairs fold")

  -- ## Runs of two stay plain rows
  start()
  rec("repair", 10, -40, "Repair"); rec("repair", 20, -40, "Repair")
  rec("loot", 10, 5, "Boar"); rec("loot", 20, 5, "Boar")
  eq(#shown(), 4, "two repairs and two coins stay four rows")

  -- ## Gap edges: exactly at the window folds, a second over it does not
  start()
  for i = 0, 2 do rec("loot", i * 1800, 1, "Boar") end
  eq(shape(shown()), "Looted \195\151 3=3", "loot 30 minutes apart folds")
  start()
  rec("loot", 0, 1, "Boar"); rec("loot", 1800, 1, "Boar"); rec("loot", 3601, 1, "Boar")
  eq(#shown(), 3, "loot 30 minutes and a second apart breaks the run")
  for _, kind in ipairs({ "vendor", "trainer", "repair" }) do
    start()
    for i = 0, 2 do rec(kind, i * 300, kind == "vendor" and 1 or -1, "X") end
    eq(#shown(), 1, kind .. " 5 minutes apart folds")
    start()
    rec(kind, 0, kind == "vendor" and 1 or -1, "X"); rec(kind, 300, kind == "vendor" and 1 or -1, "X")
    rec(kind, 601, kind == "vendor" and 1 or -1, "X")
    eq(#shown(), 3, kind .. " 5 minutes and a second apart breaks the run")
  end
  start()
  for i = 0, 2 do rec("other", i * 300, -1, "Unexplained (restricted)") end
  eq(#shown(), 1, "unexplained 5 minutes apart folds")
  start()
  rec("other", 0, -1, "Unexplained (restricted)"); rec("other", 300, -1, "Unexplained (restricted)")
  rec("other", 601, -1, "Unexplained (restricted)")
  eq(#shown(), 3, "unexplained 5 minutes and a second apart breaks the run")

  -- ## Rows between do not break a run and keep their place; other characters never merge
  start()
  rec("loot", 1 * MIN, 1, "Boar"); rec("quest", 2 * MIN, 500, "A quest"); rec("loot", 3 * MIN, 1, "Boar", "Alt-Realm")
  rec("loot", 4 * MIN, 1, "Boar"); rec("mail", 5 * MIN, 10, "Bob: hi"); rec("loot", 6 * MIN, 1, "Boar")
  rec("loot", 7 * MIN, 1, "Boar", "Alt-Realm")
  rows = shown()
  eq(shape(rows), "Looted \195\151 3=3;A quest;Boar;Bob: hi;Boar", "interleaved rows stay in place, the run shows at its newest")
  eq(rows[3].char, "Alt-Realm", "the other character's two coins stay plain rows")

  -- ## Mail, manual and edited records never fold
  start()
  for i = 1, 5 do rec("mail", i * 10, -30, "Postage to Bob") end
  for i = 1, 3 do rec("loot", 100 + i, 5, "Boar", nil, { manual = true }) end
  rec("trainer", 200, -1, "Riding", nil, { edited = true }); rec("trainer", 201, -1, "Riding"); rec("trainer", 202, -1, "Riding")
  eq(#shown(), 11, "mail, manual and edited lines stay their own rows")

  -- ## Group by None still folds through the same rows; totals, CSV and the selection sum stay per record
  start()
  for i = 1, 3 do rec("repair", i * 30, -40, "Repair") end
  rec("quest", 200, 1000, "A quest")
  A.Data.Changed()
  rows = O.Rows(db, "all", nil, NOW)
  eq(#rows, 4, "Rows has one row per record")
  local t = O.Totals(rows)
  eq(t.count, 4, "totals count every record"); eq(t.out, 120, "totals out"); eq(t.net, 880, "totals net")
  local _, csvRepairs = O.CSV(rows):gsub(",Repairs,", "")
  eq(csvRepairs, 3, "the export has one line per repair")
  local list = O.Fold(rows)
  eq(#list, 2, "the list shows the repairs as one row")
  local sum = 0
  for _, r in ipairs(list) do sum = sum + r.amount end
  eq(sum, t.net, "the shown rows add up to the totals")
  local sel = {}
  eq(Q.SelectRange(list, sel, list[1].ids[2], list[2].id), 2, "a range from inside a folded row reaches the next row")
  local s = Q.SumSelected(rows, sel)
  eq(s.n, 4, "selecting the folded row selects each of its records"); eq(s.net, 880, "the selection sums every record")
  sel = {}
  Q.SelectRange(list, sel, nil, list[1].ids[1])
  eq(Q.SumSelected(rows, sel).n, 3, "a range ending on a folded row selects all of it")

  -- ## Recent: the newest rows, folded, read only as far as the kept runs need
  start()
  -- Hero loots every 20 minutes for 10 hours while Alt turns in a quest every minute
  for i = 0, 29 do rec("loot", i * 20 * MIN + 30, 10, "Boar") end
  for i = 0, 599 do rec("quest", i * MIN, 1, "Q" .. i, "Alt-Realm") end
  table.sort(db.other, function(a, b) return a.t < b.t end)
  A.Data.Changed()
  rows = O.Recent(db, nil, NOW, 5)
  eq(#rows, 5, "the limit holds")
  local loot
  for _, r in ipairs(rows) do if r.kind == "loot" then loot = r end end
  eq(loot and loot.n, 30, "a run that reaches back past the newest records is read whole")
  eq(loot and loot.amount, 300, "every coin in it is summed")

  -- generated data: Recent is always the head of the full folded list
  start()
  local seed = 42
  local function rand(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
  local kinds = { { "loot", "Boar" }, { "loot", "group share" }, { "vendor", "Item" }, { "trainer", "Riding" },
    { "repair", "Repair" }, { "other", "Unexplained (restricted)" }, { "mail", "Postage to Bob" }, { "quest", "Q" } }
  local ago = 0
  for _ = 1, 400 do
    ago = ago + rand(rand(4) == 0 and 2400 or 400)
    local k = kinds[rand(#kinds) + 1]
    rec(k[1], ago, (k[1] == "repair" or k[1] == "trainer" or k[1] == "mail") and -(1 + rand(50)) or (1 + rand(50)), k[2],
      rand(3) == 0 and "Alt-Realm" or nil)
  end
  table.sort(db.other, function(a, b) return a.t < b.t end)
  A.Data.Changed()
  local full = shape(O.Fold(O.Rows(db, "all", nil, NOW)))
  for _, limit in ipairs({ 1, 3, 10, 40, 500 }) do
    local head = {}
    for _, r in ipairs(O.Fold(O.Rows(db, "all", nil, NOW))) do if #head < limit then head[#head + 1] = r end end
    eq(shape(O.Recent(db, nil, NOW, limit)), shape(head), "Recent " .. limit .. " is the head of the folded list")
  end
  eq(full:find("=", 1, true) ~= nil, true, "the generated data has folded runs")
  for _, who in ipairs({ "Hero-Realm", "Alt-Realm" }) do
    local head = {}
    for _, r in ipairs(O.Fold(O.Rows(db, "all", who, NOW))) do if #head < 10 then head[#head + 1] = r end end
    eq(shape(O.Recent(db, who, NOW, 10)), shape(head), "Recent for " .. who .. " is the head of their folded list")
  end
end

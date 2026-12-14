-- Tests for Ledger/Targets.lua (AHL-177): the v5 migration of craft stocks, raid prep and the Sniper's stock cap
-- into one store, export merges of old and new data, dated sets, the rows, the Sniper's keep and the one shopping
-- list "Ledger Targets". Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local DB, T, X = A.DB, A.Targets, A.Export
  local function load(tbl) AHLEDGER_DB = tbl; DB.Init(); return AHLEDGER_DB end
  local function v4(settings, extra)
    local t = { version = 4, settings = settings or {}, sales = {}, purchases = {}, failures = {}, other = {}, postings = {}, nextId = 1 }
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
  end
  local function count(t) local n = 0; for _ in pairs(t) do n = n + 1 end; return n end
  local RAID_OPEN = "Raids open (Onyxia, Hyjal, Barrow Deeps)"

  -- ## Migration: a fresh save gets nothing, an old one everything it had, once
  fresh()
  local db = AHLEDGER_DB
  eq(count(db.targets.items) + count(db.targets.sets), 0, "fresh save: no targets, no raid set")
  eq(db.settings.phaseMarkers, nil, "fresh save: no marker")

  -- craft stocks only, raid prep never used: the rows move over as they were, and no raid set is made
  fresh()
  db = load(v4({}, { craftStock = { [100] = { keep = 6, recipe = 500, extra = 2, extraT = NOW - 10 } } }))
  local it = db.targets.items
  eq(db.craftStock, nil, "craftStock is gone")
  eq(it[100].keep, 6, "craft keep kept"); eq(it[100].recipe, 500, "craft recipe kept"); eq(it[100].extra, 2, "extra crafts kept")
  eq(it[100].set, nil, "a craft row is in no set")
  eq(count(it), 1, "raid prep never used: only the craft row"); eq(next(db.targets.sets), nil, "and no raid set")
  eq(db.targets.cap, nil, "no cap set: the default")
  eq(#A.Phases.Markers(db.settings), 1, "the raid unlock marker comes over anyway")

  -- the "Raid prep" watch group alone (from /fal phase watch) means raid prep was used: the built-in list
  fresh()
  db = load(v4({ watchGroups = { { id = "g1", name = "Raid prep", items = { "13510" } } } }))
  it = db.targets.items
  eq(count(it), 15, "the 15 built-in raid items")
  eq(db.targets.sets.raid.name, "Raid", "raid set name"); eq(db.targets.sets.raid.day, "2026-12-09", "raid set dated 9 Dec 2026")
  eq(it[13452].keep, 10, "built-in default count"); eq(it[13452].set, "raid", "built-in item in the raid set")
  eq(it[13452].t, NOW, "seeded rows are stamped now")

  -- raid prep overrides (0 was "no target"), the stock cap, the marker in every profile
  fresh()
  db = load(v4({ raidTargets = { [13457] = 5, [6049] = 0, [777] = 3 }, sniperStockCap = 40 },
    { profiles = { Alt = { skin = "stone", sniperStockCap = 5, raidTargets = { [13457] = 2, [13510] = 8, [888] = 4 } } } }))
  it = db.targets.items
  eq(it[13457].keep, 5, "raid override replaces the default (another profile's smaller count loses)"); eq(it[6049], nil, "override 0: no row")
  eq(it[13510].keep, 8, "another profile's larger count wins"); eq(it[888].keep, 4, "another profile's own raid item")
  eq(db.profiles.Alt.raidTargets == nil and db.profiles.Alt.sniperStockCap == nil, true, "the old keys leave every profile")
  eq(it[777].keep, 3, "a raid item of the player's own"); eq(it[777].set, "raid", "in the raid set")
  eq(db.targets.cap, 40, "stock cap moved, the active profile's"); eq(T.Cap(db), 40, "cap read back")
  eq(db.settings.raidTargets, nil, "raidTargets setting gone"); eq(db.settings.sniperStockCap, nil, "sniperStockCap setting gone")
  eq(#A.Phases.Markers(db.settings), 1, "the raid unlock marker is now data")
  eq(A.Phases.Markers(db.settings)[1].label, RAID_OPEN, "marker label")
  eq(#A.Phases.Markers(db.profiles.Alt), 1, "every profile gets the marker")
  fresh()
  db = load(v4({ sniperStockCap = 0 }))
  eq(T.Cap(db), 0, "cap 0 (off) survives")

  -- craft and raid on the same item: the craft row stays as it was
  fresh()
  db = load(v4({ raidTargets = { [13446] = 30 } }, { craftStock = { [13457] = { keep = 30, recipe = 1 }, [13446] = { keep = 5, recipe = 2 } } }))
  it = db.targets.items
  eq(it[13457].keep, 30, "craft keep kept"); eq(it[13457].set, nil, "stays a craft row")
  eq(it[13446].keep, 5, "a larger raid count does not change the craft keep"); eq(it[13446].recipe, 2, "the craft row keeps its recipe")

  -- once: loading again changes nothing, a deleted raid set and marker stay deleted
  local before = count(db.targets.items)
  DB.Init()
  eq(count(AHLEDGER_DB.targets.items), before, "second load: no rows added")
  eq(#A.Phases.Markers(AHLEDGER_DB.settings), 1, "second load: one marker")
  T.RemoveSet(AHLEDGER_DB, "raid")
  A.Phases.Remove(AHLEDGER_DB.settings, A.Phases.Markers(AHLEDGER_DB.settings)[1].id)
  DB.Init()
  eq(AHLEDGER_DB.targets.sets.raid, nil, "a deleted raid set is not brought back")
  eq(AHLEDGER_DB.settings.phaseMarkers, nil, "a deleted marker is not brought back")
  eq(AHLEDGER_DB.targets.items[13457].keep, 30, "craft rows survive deleting the raid set")

  -- an older build loads the v5 save and writes version 4 back: no raid set, marker or count comes back over edits
  fresh()
  db = load(v4({ raidTargets = { [13510] = 4 } }))
  T.SetKeep(db, 13510, 1, { set = "raid" }); T.SetKeep(db, 13468, nil, { set = "raid" })
  A.Phases.Remove(db.settings, A.Phases.Markers(db.settings)[1].id)
  before = count(db.targets.items)
  db.version, db.craftStock = 4, { [100] = { keep = 3, recipe = 500 } }
  db.settings.raidTargets, db.settings.sniperStockCap = { [13510] = 4 }, 40
  db = load(db)
  eq(db.targets.items[13510].keep, 1, "re-upgrade: your edit stays"); eq(db.targets.items[13468], nil, "re-upgrade: a removed row stays removed")
  eq(count(db.targets.items), before + 1, "re-upgrade: only the older build's craft row is added"); eq(db.targets.items[100].keep, 3, "that craft row")
  eq(db.settings.phaseMarkers, nil, "re-upgrade: a deleted marker stays deleted"); eq(db.targets.cap, nil, "re-upgrade: the old cap key is not taken")
  eq(db.settings.raidTargets == nil and db.settings.sniperStockCap == nil, true, "re-upgrade: the old keys go")
  -- everything cleared, then an older build writes version 4 back: still nothing is seeded again
  fresh()
  db = load(v4({ watchGroups = { { id = "g1", name = "Raid prep", items = { "13510" } } } }))
  eq(count(db.targets.items), 15, "raid prep user: seeded")
  T.RemoveSet(db, "raid")
  eq(count(db.targets.items) + count(db.targets.sets), 0, "everything cleared")
  db.version = 4
  db = load(db)
  eq(count(db.targets.items) + count(db.targets.sets), 0, "re-upgrade after clearing everything: nothing seeded again")

  -- ## Backup and export carry the store
  fresh()
  db = AHLEDGER_DB
  db.sales[1] = { id = 1, t = NOW, qty = 1, gross = 100, itemID = 10, itemName = "X", char = "Ann-Realm", house = "Realm-Alliance" }
  T.SetKeep(db, 200, 8)
  DB.Safety("test")
  eq(AHLEDGER_BAK.safety.data.targets.items[200].keep, 8, "a backup carries targets")
  T.SetKeep(db, 200, nil)
  DB.Restore("safety")
  eq(AHLEDGER_DB.targets.items[200] and AHLEDGER_DB.targets.items[200].keep, 8, "a restore brings them back")
  fresh()
  db = AHLEDGER_DB
  local sid = T.AddSet(db, "Raid night", "2027-02-01")
  T.SetKeep(db, 200, 8, { set = sid }); T.SetCap(db, 15)
  local str = X.Build(db, NOW)
  fresh()
  X.Import(str, "merge")
  db = AHLEDGER_DB
  eq(db.targets.items[200].keep, 8, "export round trip: row"); eq(db.targets.items[200].set, sid, "export round trip: set")
  eq(db.targets.sets[sid].name, "Raid night", "export round trip: set name"); eq(db.targets.cap, 15, "export round trip: cap")

  -- merge of a v4 export: migrated first (its own raid counts only), the local cap kept
  fresh()
  db = AHLEDGER_DB
  X.Merge(db, { version = 4, settings = { raidTargets = { [13457] = 0, [999] = 7 }, sniperStockCap = 40 },
    craftStock = { [100] = { keep = 5, recipe = 500, t = 1 } } })
  it = db.targets.items
  eq(it[100].keep, 5, "v4 merge: craft row"); eq(it[999].keep, 7, "v4 merge: raid override"); eq(it[999].set, "raid", "v4 merge: raid set")
  eq(it[999].t, 0, "v4 merge: migrated raid rows are stamped 0")
  eq(it[13457], nil, "v4 merge: 0 is no row, no built-in defaults"); eq(db.targets.sets.raid.day, "2026-12-09", "v4 merge: raid set day")
  eq(db.targets.cap, 40, "v4 merge: cap fills an unset cap")
  eq(db.settings.raidTargets, nil, "v4 merge: no old key copied"); eq(db.settings.sniperStockCap, nil, "v4 merge: no old cap key copied")
  eq(db.craftStock, nil, "v4 merge: no craftStock table")
  -- merging the same old export again after an edit keeps the edit (its rows are older than any row you have)
  T.SetKeep(db, 999, 3)
  X.Merge(db, { version = 4, settings = { raidTargets = { [999] = 7 } } })
  eq(db.targets.items[999].keep, 3, "v4 merge again: your keep stays")
  fresh()
  db = AHLEDGER_DB
  T.SetKeep(db, 13446, 5, { recipe = 2 }); T.SetKeep(db, 13446, 7)
  local realTime = time
  time = function(t) if t then return realTime(t) end return NOW + 100 end -- the merges come later than the edit
  X.Merge(db, { version = 4, settings = { raidTargets = { [13446] = 30 } } })
  X.Merge(db, { version = 4, settings = { raidTargets = { [13446] = 30 } } })
  time = realTime
  eq(db.targets.items[13446].keep, 7, "an old export merged twice never beats the keep of 7"); eq(db.targets.items[13446].set, nil, "nor moves it into the raid set")
  eq(db.targets.sets.raid, nil, "and makes no empty raid set")

  -- merge of v5 data: an id taken by another set gets a new one, the newer row wins, the local cap stays
  fresh()
  db = AHLEDGER_DB
  sid = T.AddSet(db, "Raid night", "2027-02-01")
  T.SetKeep(db, 200, 8, { set = sid }); T.SetCap(db, 15)
  X.Merge(db, { version = 5, targets = { cap = 50,
    sets = { [sid] = { name = "Farm week", day = "2027-03-01" }, s9 = { name = "Raid night", day = "2027-02-01" } },
    items = { [300] = { keep = 4, set = sid, t = NOW + 5 }, [200] = { keep = 99, t = 0 }, [301] = { keep = 2, set = "s9", t = 1 } } } })
  local farm
  for id, s in pairs(db.targets.sets) do if s.name == "Farm week" then farm = id end end
  eq(farm ~= nil and farm ~= sid, true, "clashing set id: a new id")
  eq(db.targets.items[300].set, farm, "its rows follow the new id")
  eq(db.targets.sets[sid].name, "Raid night", "the local set is untouched")
  eq(db.targets.items[200].keep, 8, "older incoming row loses"); eq(db.targets.items[301].set, "s9", "a free id is kept")
  eq(db.targets.cap, 15, "local cap kept")
  -- a clash renamed to an id another incoming set has: each set keeps its own rows, name and day
  fresh()
  db = AHLEDGER_DB
  local mine = T.AddSet(db, "Mine", "2027-01-01")
  eq(mine, "s1", "the local set is s1")
  X.Merge(db, { version = 5, targets = {
    sets = { s1 = { name = "A", day = "2027-02-01" }, s2 = { name = "B", day = "2027-03-01" } },
    items = { [401] = { keep = 1, set = "s1", t = NOW }, [402] = { keep = 2, set = "s2", t = NOW } } } })
  local a, b = db.targets.sets[db.targets.items[401].set], db.targets.sets[db.targets.items[402].set]
  eq(a and a.name .. " " .. a.day, "A 2027-02-01", "A's rows stay with A"); eq(b and b.name .. " " .. b.day, "B 2027-03-01", "B's rows stay with B")
  eq(db.targets.items[401].set ~= db.targets.items[402].set, true, "two sets, not one"); eq(db.targets.sets.s1.name, "Mine", "the local s1 is untouched")
  fresh()
  db = AHLEDGER_DB
  sid = T.AddSet(db, "Raid night", "2027-02-01")
  T.SetKeep(db, 200, 8, { set = sid })
  -- a clashing set whose rows all lose makes no empty copy
  local nsets = count(db.targets.sets)
  X.Merge(db, { version = 5, targets = { sets = { [sid] = { name = "Old raid", day = "2026-01-01" } }, items = { [200] = { keep = 1, set = sid, t = 1 } } } })
  eq(count(db.targets.sets), nsets, "a renamed set whose rows lose is not created")
  eq(db.targets.items[200].keep, 8, "its row lost")

  -- ## Sets: dated, ending after their day, editable
  fresh()
  db = AHLEDGER_DB
  eq(select(2, T.AddSet(db, "  ", "2027-02-01")), "a name is needed", "set needs a name")
  eq(select(2, T.AddSet(db, "X", "soon")), "date must be YYYY-MM-DD", "set needs a day")
  local old = T.AddSet(db, "Raid", "2026-12-09")
  local today = date("%Y-%m-%d", NOW)
  local live = T.AddSet(db, "Raid night", today) -- NOW's day: still on
  eq(old, "s1", "first set id"); eq(live, "s2", "second set id")
  eq(T.SetLabel(db.targets.sets[old]), "Raid · 9 Dec", "set label: name and short day")
  local sets = T.Sets(db, NOW)
  eq(sets[1].id, old, "sets oldest first"); eq(sets[1].ended, true, "a past day has ended"); eq(sets[2].ended, false, "today has not")
  eq(T.Ended(db.targets.sets[live], NOW + 86400), true, "ends after its day")
  T.SetKeep(db, 13457, 20, { set = old }); T.SetKeep(db, 13444, 10, { set = live }); T.SetKeep(db, 500, 3)
  eq(T.Keep(db, 13457, NOW), nil, "ended set: no keep"); eq(T.Keep(db, 13444, NOW), 10, "live set: keep")
  eq(T.Room(db, 13444, NOW), 10, "room = keep - have"); eq(T.Room(db, 9999, NOW), nil, "no row: no room")
  local rows = T.Compute(db, NOW).rows
  local byID = {}
  for _, r in ipairs(rows) do byID[r.itemID] = r end
  eq(byID[13457], nil, "an ended set's rows leave the table")
  eq(byID[13444].source, "Raid night · " .. T.DayLabel(today), "set source")
  eq(byID[500].source, "keep", "plain keep source")
  local only = T.Compute(db, NOW, old).rows
  eq(#only, 1, "picking a set shows its rows, ended or not"); eq(only[1].ended, true, "marked ended"); eq(T.Status(only[1]), "the set has ended", "ended status")
  eq(T.EditSet(db, old, nil, "2027-02-01"), true, "move the day")
  eq(T.Keep(db, 13457, NOW), 20, "moved day: counts again")
  eq(select(2, T.EditSet(db, old, nil, "2027-02-30")), "not a real date", "bad day refused")
  eq(T.EditSet(db, old, "Raid prep"), true, "rename")
  eq(db.targets.sets[old].name, "Raid prep", "renamed"); eq(db.targets.sets[old].day, "2027-02-01", "day kept on rename")
  T.SetKeep(db, 13457, 25)
  eq(db.targets.items[13457].set, old, "a new keep stays in its set")
  T.SetKeep(db, 13457, 25, { set = false })
  eq(db.targets.items[13457].set, nil, "set = false takes it out")
  T.SetKeep(db, 13457, 25, { set = old })
  eq(T.RemoveSet(db, old), 1, "removing a set deletes its rows"); eq(db.targets.items[13457], nil, "row gone")
  eq(T.RemoveSet(db, old), nil, "no such set")
  eq(T.SetKeep(db, 500, 0), nil, "keep 0 clears"); eq(db.targets.items[500], nil, "row gone")

  -- ## The Sniper's keep: an item's row, else the cap
  db.sniper = { { itemID = 13444, mode = "pct" }, { itemID = 4000, mode = "pct" } }
  A.Data.Changed()
  eq(T.SniperKeep(db, 13444, NOW), 10, "a row overrides the cap"); eq(T.SniperKeep(db, 4000, NOW), 20, "default cap")
  byID = {}
  for _, r in ipairs(T.Compute(db, NOW).rows) do byID[r.itemID] = r end
  eq(byID[4000] and byID[4000].source, "sniper cap", "snipe list items without a row show the cap")
  eq(byID[4000].onList, nil, "cap rows are not pushed"); eq(T.Status(byID[4000]), "the Sniper buys up to it", "cap status")
  eq(byID[13444].kind, "set", "an item with a row is listed once, by its row")
  T.SetCap(db, 0)
  eq(T.SniperKeep(db, 4000, NOW), nil, "cap 0: no limit")
  A.Data.Changed()
  byID = {}
  for _, r in ipairs(T.Compute(db, NOW).rows) do byID[r.itemID] = r end
  eq(byID[4000], nil, "cap off: no cap rows")
  T.SetCap(db, nil)

  -- ## The one list: keep and set rows push the item, reagents come from craft rows, cap rows never
  local lists, deleted = {}, 0
  local api = {
    ConvertToSearchString = function(_, t) return string.format('"%s";;%d;%d', t.searchString, t.maxPrice or 0, t.quantity or 0) end,
    CreateShoppingList = function(_, n, s) lists[n] = s end,
    GetShoppingListItems = function(_, n) assert(lists[n], "no list"); local o = {}; for i, v in ipairs(lists[n]) do o[i] = v end; return o end,
    AlterShoppingListItem = function(_, n, o, new) for i, v in ipairs(lists[n]) do if v == o then lists[n][i] = new; return end end end,
    DeleteShoppingListItem = function(_, n, item) for i, v in ipairs(lists[n]) do if v == item then table.remove(lists[n], i); return end end end,
    DeleteShoppingList = function(_, n) deleted = deleted + 1; lists[n] = nil end,
  }
  Auctionator = Auctionator or {}
  local oldAPI, oldName, oldAfter = Auctionator.API, A.Market.NameOf, T.after
  Auctionator.API = { v1 = api }
  local names = { [13444] = "Elixir", [4000] = "Ore", [600] = "Cloth" }
  A.Market.NameOf = function(id) return names[id] end
  T.after = function() end
  T.state.lastSig, T.state.oldGone = nil, nil
  lists["AHLedger Crafts"] = { '"Cloth";;0;1' }
  lists["Ledger Raid prep"] = { '"Flask";;0;1' }
  A.Inventory.Set(db, "Hero-Realm", "bags", { [13444] = 4 }, NOW)
  T.SetKeep(db, 600, 2)
  T.Refresh(true)
  local L = lists["Ledger Targets"]
  eq(L and table.concat(L, " | "), '"Cloth";;0;2 | "Elixir";;0;6', "set and keep rows push their shortage, the cap row nothing")
  eq(lists["AHLedger Crafts"], nil, "the old craft list is deleted"); eq(lists["Ledger Raid prep"] ~= nil, true, "the raid prep list stays")
  eq(deleted, 1, "deleted once")
  T.Refresh(true)
  eq(deleted, 1, "not again in the session")
  T.SlashKeep("600 clear")
  T.Refresh()
  eq(table.concat(lists["Ledger Targets"], " | "), '"Elixir";;0;6', "/fal target clear: the item leaves the list")
  T.SlashKeep("13444 4")
  T.Refresh()
  eq(#lists["Ledger Targets"], 0, "stocked: the list empties in place")
  eq(db.targets.items[13444].set, live, "/fal target keeps the row in its set")

  Auctionator.API, A.Market.NameOf, T.after = oldAPI, oldName, oldAfter
  T.state.lastSig, T.state.last, T.state.oldGone = nil, nil, nil
  -- ## An item that is a reagent and a row of its own is bought once: the crafts' units + its keep - what you hold
  fresh()
  db = AHLEDGER_DB
  local oldFair, oldName2 = A.Market.FairPrice, A.Market.NameOf
  local price = { [100] = 1000, [10] = 100 }
  A.Market.FairPrice = function(id) return price[id] end
  A.Market.NameOf = function(id) return ({ [100] = "Bolt", [10] = "Iron" })[id] end
  db.recipes[500] = { n = "Bolt", o = 100, q = 1, r = { { 10, 2 } } }
  A.Inventory.Set(db, "Hero-Realm", "bags", { [10] = 5 }, NOW)
  local raid = T.AddSet(db, "Raid", "2027-02-01")
  T.SetKeep(db, 100, 5, { recipe = 500 }) -- 5 Bolts: 10 Iron
  T.SetKeep(db, 10, 20, { set = raid })   -- and keep 20 Iron
  local copts = { loop = false, cut = 0.05, marketOf = function(id) return price[id] end, costOf = function() return nil end }
  local function buyOf(id, R) for _, b in ipairs(R.buy) do if b.itemID == id then return b.need end end end
  eq(buyOf(10, T.Compute(db, NOW, nil, copts)), 25, "need 10 + keep 20 - held 5: buy 25")
  -- Crafts off: the recipe row is neither crafted (no reagents) nor bought as the item itself
  A.Modules.Set("crafts", false); A.Data.Changed()
  local off = T.Compute(db, NOW, nil, copts)
  eq(buyOf(100, off), nil, "Crafts off: the craft product is not bought"); eq(buyOf(10, off), 15, "Crafts off: only the set's 20 - 5 Iron")
  local shown = false
  for _, r in ipairs(off.rows) do if r.itemID == 100 then shown = true end end
  eq(shown, false, "Crafts off: the recipe row leaves the table")
  A.Modules.Set("crafts", true)
  A.Market.FairPrice, A.Market.NameOf = oldFair, oldName2

  -- ## The old list without the API's DeleteShoppingList (Auctionator v358): its list manager deletes it; with no list
  -- manager it is emptied; when nothing works the player is told once. Tried once a session either way.
  do
    local lists, calls = {}, 0
    local function newAPI()
      return {
        ConvertToSearchString = function(_, t) return string.format('"%s";;0;%d', t.searchString, t.quantity or 0) end,
        CreateShoppingList = function(_, n, s) lists[n] = s end,
        GetShoppingListItems = function(_, n) if n == "AHLedger Crafts" then calls = calls + 1 end; assert(lists[n], "List does not exist"); local o = {}; for i, v in ipairs(lists[n]) do o[i] = v end; return o end,
        AlterShoppingListItem = function(_, n, o, new) for i, v in ipairs(lists[n]) do if v == o then lists[n][i] = new; return end end end,
        DeleteShoppingListItem = function(_, n, item) for i, v in ipairs(lists[n]) do if v == item then table.remove(lists[n], i); return end end end,
      }
    end
    local oldAPI, oldShopping, oldPrint = Auctionator and Auctionator.API, Auctionator and Auctionator.Shopping, A.Print
    Auctionator = Auctionator or {}
    local printed = {}
    A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
    local function run(api, manager)
      Auctionator.API, Auctionator.Shopping = { v1 = api }, manager and { ListManager = manager } or nil
      T.state.lastSig, T.state.oldGone = nil, nil
      lists["AHLedger Crafts"] = { '"Cloth";;0;1', '"Ore";;0;2' }
      calls = 0
      T.Refresh(true); T.Refresh(true)
    end
    local manager = { Delete = function(self, n) assert(lists[n], "List doesn't exist"); lists[n] = nil end }
    run(newAPI(), manager)
    eq(lists["AHLedger Crafts"], nil, "no API delete: the list manager deletes the old list")
    eq(T.state.oldGone, true, "and it is not tried again"); eq(calls, 1, "one look at the old list a session")
    run(newAPI(), nil)
    eq(lists["AHLedger Crafts"] and #lists["AHLedger Crafts"], 0, "no way to delete: the old list is emptied")
    eq(T.state.oldGone, true, "emptied: not tried again"); eq(#printed, 0, "emptied: nothing to tell")
    local bare = newAPI(); bare.DeleteShoppingListItem = nil
    run(bare, nil)
    eq(#printed, 1, "neither works: the player is told once")
    eq(printed[1] and printed[1]:find("AHLedger Crafts", 1, true) ~= nil, true, "naming the list")
    Auctionator.API, Auctionator.Shopping, A.Print = oldAPI, oldShopping, oldPrint
    T.state.lastSig, T.state.last, T.state.oldGone = nil, nil, nil
  end

  -- ## A v3 save that used raid prep, logged in with the AH open and the raid items' names not loaded yet: the first
  -- push has nothing to write; each name's arrival pushes again, which waits for the AH to close, then lands
  do
    local lists = {}
    local api = {
      ConvertToSearchString = function(_, t) return string.format('"%s";;0;%d', t.searchString, t.quantity or 0) end,
      CreateShoppingList = function(_, n, s) lists[n] = s end,
      GetShoppingListItems = function(_, n) assert(lists[n], "List does not exist"); local o = {}; for i, v in ipairs(lists[n]) do o[i] = v end; return o end,
      AlterShoppingListItem = function(_, n, o, new) for i, v in ipairs(lists[n]) do if v == o then lists[n][i] = new; return end end end,
      DeleteShoppingListItem = function(_, n, item) for i, v in ipairs(lists[n]) do if v == item then table.remove(lists[n], i); return end end end,
    }
    local realTime, oldAPI, oldName, oldAfter, oldFrame = time, Auctionator and Auctionator.API, A.Market.NameOf, T.after, AuctionHouseFrame
    time = function(t) if t then return realTime(t) end return NOW - 50 * 86400 end -- before the raid set's day
    local names, pending, open = {}, {}, true
    Auctionator = Auctionator or {}
    Auctionator.API = { v1 = api }
    A.Market.NameOf = function(id) return names[id] end
    T.after = function(_, fn) pending[#pending + 1] = fn end
    AuctionHouseFrame = { IsShown = function() return open end }
    local function runPending() local fns = pending; pending = {}; for _, fn in ipairs(fns) do fn() end end
    fresh()
    local v3 = v4({ watchGroups = { { id = "g1", name = "Raid prep", items = { "13510" } } } })
    v3.version = 3
    db = load(v3)
    eq(count(db.targets.items), 15, "v3 raid prep save: 15 raid rows")
    T.state.lastSig, T.state.last, T.state.oldGone, T.state.waitName = nil, nil, true, nil
    pending = {}
    T.Refresh(false, true)
    eq(T.state.last and T.state.last.skipped, 15, "no names loaded: all 15 left off"); eq(lists["Ledger Targets"], nil, "nothing to write yet")
    for id in pairs(db.targets.items) do
      names[id] = "Item " .. id
      A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", id, true)
    end
    runPending()
    eq(T.state.last and T.state.last.err, A.History.WAIT_AH, "the names loaded: a background push, waiting for the AH")
    eq(lists["Ledger Targets"], nil, "no list while the AH is open")
    open = false
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
    runPending()
    eq(lists["Ledger Targets"] and #lists["Ledger Targets"], 15, "the AH closed: the 15 raid items land")
    time, A.Market.NameOf, T.after, AuctionHouseFrame = realTime, oldName, oldAfter, oldFrame
    Auctionator.API = oldAPI
    T.state.lastSig, T.state.last, T.state.oldGone, T.state.waitName = nil, nil, nil, nil
  end

  -- ## After a set's day its rows are no targets: a keep without a set makes a live one, clearing leaves the set's row
  fresh()
  db = AHLEDGER_DB
  local gone = T.AddSet(db, "Raid", "2026-12-09")
  for _, id in ipairs({ 13510, 13511, 13512, 13513 }) do T.SetKeep(db, id, 2, { set = gone }) end
  eq(T.Keep(db, 13510, NOW), nil, "an ended set's row is no target"); eq(T.SniperKeep(db, 13510, NOW), 20, "so the Sniper has the cap")
  T.SetKeep(db, 13510, 5)
  eq(T.Keep(db, 13510, NOW), 5, "a keep moves it out of the ended set"); eq(T.SniperKeep(db, 13510, NOW), 5, "and the Sniper reads it")
  eq(db.targets.items[13510].set, nil, "no set")
  T.SlashKeep("13511 5")
  eq(T.Keep(db, 13511, NOW), 5, "/fal target after the day: a live target")
  T.SetKeep(db, 13512, nil)
  eq(db.targets.items[13512] and db.targets.items[13512].set, gone, "clearing leaves the ended set's row")
  T.SetKeep(db, 13513, 3, { set = gone })
  eq(db.targets.items[13513].set, gone, "an explicit set keeps it there"); eq(db.targets.items[13513].keep, 3, "with the new keep")

  fresh()
end

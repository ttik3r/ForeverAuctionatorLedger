-- Tests for Ledger/ListNames.lua (AGB-536): the names of the Auctionator lists the Ledger writes, and the one-time move
-- of a player's lists from the old names ("Ledger Plan", ...) to the "(AGB) ..." ones, and the one-time deletion of the lists of removed features. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local N, H = A.ListNames, A.History
  local function lower(s) return s:lower() end

  -- every name sorts before a list starting with a letter or digit, whether Auctionator compares case or not
  for _, r in ipairs(N.RENAMES) do
    eq(r[2]:sub(1, 6), "(AGB) ", "new name starts with the prefix: " .. r[2])
    eq(lower(r[2]) < "0" and r[2] < "0", true, "sorts before every digit and letter: " .. r[2])
    eq(N.IsOurs(r[2]), true, "is ours: " .. r[2]); eq(N.IsOurs(r[1]), false, "the old name is not: " .. r[1])
  end
  eq(N.SEARCH, "(AGB) Search", "the search list's name"); eq(N.IsOurs(N.PANEL), true, "the AH panel list is ours")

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
    N.told = false
    Auctionator.API, Auctionator.Shopping = { v1 = api or newAPI() }, { ListManager = mgr or manager }
  end

  -- ## the old lists move, entries the player added by hand included; the new list's own entries stay first
  setup()
  put("Ledger Plan", { "Linen", "By hand" })
  put("Ledger Vendor", { "Cloth" })
  put("(AGB) Vendor", { "Already" })
  put("Mine", { "Keep me" })
  put("Ledger", { "A list of the player's own" })
  eq(N.Migrate(), true, "migrated")
  eq(lists["Ledger Plan"], nil, "the old list is gone"); eq(table.concat(lists["(AGB) Plan"] or {}, ","), "Linen,By hand", "all its entries on the new one")
  eq(table.concat(lists["(AGB) Vendor"] or {}, ","), "Already,Cloth", "a new list that exists is merged, not replaced")
  eq(table.concat(lists["Mine"] or {}, ","), "Keep me", "a list of the player's own is not touched")
  eq(table.concat(lists["Ledger"] or {}, ","), "A list of the player's own", "so is one called just Ledger: the Ledger left no mark of making it")
  eq(A.DB.Get().listsRenamed and A.DB.Get().listsToAGB, true, "marked done"); eq(#printed, 0, "nothing said")
  local before = #deleted
  put("Ledger Sniper", { "Late" })
  N.Migrate()
  eq(lists["Ledger Sniper"] ~= nil and #deleted == before, true, "once per save: a later old-named list is left alone")

  -- ## a save that did the "Ledger ..." move before the rename to AGB (listsRenamed set) still gets its "(FAL)" lists moved, once -- rename-agb: keep
  setup()
  A.DB.Get().listsRenamed = true
  put("(FAL) Plan", { "Linen", "By hand" }) -- rename-agb: keep
  put("(FAL) AH panel", { "Wool" }); put("(FAL) Vendor to AH", { "Silk" }) -- rename-agb: keep
  put("Ledger Sniper", { "Late" })
  eq(N.Migrate(), true, "the (FAL) lists moved") -- rename-agb: keep
  eq(table.concat(lists["(AGB) Plan"] or {}, ","), "Linen,By hand", "with every entry")
  eq(lists["(AGB) AH panel"] ~= nil and lists["(AGB) Vendor to AH"] ~= nil, true, "the AH panel and Vendor to AH lists too")
  eq(lists["(FAL) Plan"] == nil and lists["(FAL) AH panel"] == nil and lists["(FAL) Vendor to AH"] == nil, true, "the old ones are gone") -- rename-agb: keep
  eq(lists["Ledger Sniper"] ~= nil, true, "the earlier move is not run again")
  eq(A.DB.Get().listsToAGB, true, "marked done")
  A.DB.ApplyData({ version = A.DB.VERSION })
  eq(A.DB.Get().listsToAGB, true, "an import keeps the mark")
  A.DB.EraseRecords()
  eq(A.DB.Get().listsToAGB, true, "so does erasing the records")
  put("(FAL) Plan", { "Late" }); N.Migrate() -- rename-agb: keep
  eq(lists["(FAL) Plan"] ~= nil, true, "once per save") -- rename-agb: keep

  -- ## the AH open: nothing is touched and it is tried again; a failed delete leaves the old list and tells once
  setup()
  put("Ledger Plan", { "Linen" })
  local realShown = AuctionHouseFrame
  AuctionHouseFrame = { IsShown = function() return true end }
  eq(N.Migrate(), false, "AH open: waits"); eq(lists["Ledger Plan"] ~= nil and lists["(AGB) Plan"] == nil, true, "nothing changed")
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

  -- ## a create that silently drops an entry: the old list stays, and the player is told once for all the lists
  local dropping = newAPI()
  dropping.CreateShoppingList = function(_, n, st) local c = { unpack(st) }; table.remove(c); put(n, c) end
  setup(dropping)
  put("Ledger Plan", { "Linen", "Cloth" })
  put("Ledger Vendor", { "Wool", "Silk" })
  eq(N.Migrate(), false, "not done")
  eq(table.concat(lists["Ledger Plan"] or {}, ","), "Linen,Cloth", "the old list is kept whole")
  eq(table.concat(lists["Ledger Vendor"] or {}, ","), "Wool,Silk", "every old list is kept")
  eq(#deleted, 0, "nothing deleted"); eq(#printed, 1, "one notice for all of them"); eq(A.DB.Get().listsRenamed, nil, "tried again later")

  -- ## in combat nothing is done
  setup()
  put("Ledger Plan", { "Linen" })
  local realCombat = InCombatLockdown
  InCombatLockdown = function() return true end
  N.Migrate()
  InCombatLockdown = realCombat
  eq(lists["Ledger Plan"] ~= nil and lists["(AGB) Plan"] == nil, true, "in combat the lists are left as they are")

  -- ## the lists of a removed feature (Targets, AGB-621) are deleted once per save, quietly; the AH open holds them back
  setup()
  N.toldGone = false
  put("(AGB) Targets", { "Linen" }); put("AHLedger Crafts", { "Iron" }); put("Mine", { "Keep me" })
  AuctionHouseFrame = { IsShown = function() return true end }
  eq(N.DropGone(), false, "removed lists, AH open: waits")
  eq(lists["(AGB) Targets"] ~= nil and A.DB.Get().listsDropped == nil, true, "nothing deleted, not marked")
  AuctionHouseFrame = realShown
  eq(N.DropGone(), true, "AH closed: done")
  eq(lists["(AGB) Targets"] == nil and lists["AHLedger Crafts"] == nil, true, "the Targets lists are gone")
  eq(table.concat(lists["Mine"] or {}, ","), "Keep me", "a list of the player's own stays")
  eq(#printed, 0, "nothing said"); eq(A.DB.Get().listsDropped, true, "marked done")
  put("(AGB) Targets", { "Late" }); N.DropGone()
  eq(lists["(AGB) Targets"] ~= nil, true, "once per save: a later list of that name is left alone")
  setup(newAPI(), deadMgr)
  N.toldGone = false
  put("(AGB) Targets", { "Linen" }); put("Ledger Targets", { "Cloth" })
  eq(N.DropGone(), false, "a delete Auctionator refuses is not marked done")
  eq(lists["(AGB) Targets"] ~= nil and lists["Ledger Targets"] ~= nil, true, "the lists stay for the player to delete")
  eq(#printed, 1, "the player is told once, for every list")
  eq(N.DropGone(), false, "it is tried again"); eq(#printed, 1, "told once a session")
  eq(A.DB.Get().listsDropped, nil, "and never marked done")
  -- Auctionator unable to tell whether a list exists (its lists not loaded yet at login): tried again, quietly
  setup()
  N.toldGone = false
  put("(AGB) Targets", { "Linen" })
  local realDelete = H.DeleteShoppingList
  H.DeleteShoppingList = function(name) return nil, A.L["Auctionator could not tell whether \"%s\" exists"]:format(name) end
  eq(N.DropGone(), false, "cannot tell: not done"); eq(A.DB.Get().listsDropped, nil, "not marked")
  eq(#printed, 0, "nothing said")
  H.DeleteShoppingList = realDelete
  eq(N.DropGone(), true, "once Auctionator can tell, the list goes")
  eq(lists["(AGB) Targets"] == nil and A.DB.Get().listsDropped == true, true, "deleted and marked done")

  -- ## the same list twice in Auctionator (AGB-536): one is left, holding every entry, and using the Vendor action
  -- again and again keeps it one. Auctionator's API replaces only the first list of a name, so a second one stays for good.
  do
    local data = {}
    local function count(n) local c = 0; for _, l in ipairs(data) do if l.name == n then c = c + 1 end end; return c end
    local function first(n) for i, l in ipairs(data) do if l.name == n then return i, l end end end
    local failCreate, dropEntry
    local dm = {
      GetCount = function() return #data end,
      GetByIndex = function(_, i)
        local l = assert(data[i], "List index doesn't exist")
        return { GetName = function() return l.name end, GetAllItems = function() return { unpack(l.items) } end }
      end,
      Delete = function(_, n) local i = assert(first(n), "List doesn't exist"); table.remove(data, i) end,
      Create = function(_, n) data[#data + 1] = { name = n, items = {} } end,
    }
    local dapi = {
      ConvertToSearchString = function(_, t) return t.searchString end,
      GetShoppingListItems = function(_, n) local _, l = first(n); assert(l, "List does not exist: " .. n); return { unpack(l.items) } end,
      CreateShoppingList = function(_, n, st)
        if failCreate and failCreate(n, st) then error("boom") end
        if dropEntry then st = { unpack(st) }; table.remove(st) end
        if first(n) then dm:Delete(n) end
        data[#data + 1] = { name = n, items = { unpack(st) } }
      end,
      AlterShoppingListItem = function(_, n, old, new)
        local _, l = first(n); for i, e in ipairs(l.items) do if e == old then l.items[i] = new end end
      end,
    }
    setup(dapi, dm)
    data[#data + 1] = { name = "(AGB) Vendor", items = { "Cloth", "Silk" } }
    data[#data + 1] = { name = "Mine", items = { "Keep me" } }
    data[#data + 1] = { name = "(AGB) Vendor", items = { "Cloth", "Wool" } }
    eq(count(N.VENDOR), 2, "two lists of the same name to begin with")
    N.Tidy()
    eq(count(N.VENDOR), 1, "tidied: one is left")
    local _, kept = first(N.VENDOR)
    eq(table.concat(kept.items, ","), "Cloth,Silk,Wool", "with the entries of both, none twice")
    eq(count("Mine"), 1, "a list that is not ours is not touched")
    -- the Vendor action twice: still one list, and the item is on it once
    local spec = { searchString = "Linen", isExact = true }
    eq(H.AddToShoppingList(N.VENDOR, spec) ~= nil, true, "the Vendor action adds")
    eq(H.AddToShoppingList(N.VENDOR, spec) ~= nil, true, "and again")
    eq(count(N.VENDOR), 1, "still one list")
    local _, now = first(N.VENDOR)
    eq(table.concat(now.items, ","), "Cloth,Silk,Wool,Linen", "the item is on it once")
    -- a duplicate that appears later is merged by the next write, with no Tidy
    data[#data + 1] = { name = N.VENDOR, items = { "Late" } }
    eq(H.CreateShoppingList(N.VENDOR, { spec }), 1, "the whole-page button writes the list")
    eq(count(N.VENDOR), 1, "and leaves one")
    local _, whole = first(N.VENDOR)
    eq(table.concat(whole.items, ","), "Linen", "holding what the button wrote")
    data[#data + 1] = { name = N.VENDOR, items = { "Late" } }
    local n = H.UpdateShoppingList(N.VENDOR, { spec })
    eq(n, 1, "updating the list works with a duplicate"); eq(count(N.VENDOR), 1, "and leaves one")
    -- in combat, or at the AH, nothing is merged
    data[#data + 1] = { name = N.VENDOR, items = { "Late" } }
    local realCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    N.Tidy()
    InCombatLockdown = realCombat
    eq(count(N.VENDOR), 2, "in combat the duplicate waits")
    N.Tidy()
    eq(count(N.VENDOR), 1, "and goes at the next chance")

    -- a create that fails (the list manager or the API raising) never costs a list: the originals stay, for a (AGB) list
    -- and for the AH panel list the player fills by hand, and the player is told once
    for _, name in ipairs({ N.VENDOR, N.PANEL }) do
      while #data > 0 do table.remove(data) end
      printed = {}; N.toldDupes = false
      data[#data + 1] = { name = name, items = { "By hand", "Two" } }
      data[#data + 1] = { name = name, items = { "Three" } }
      failCreate = function() return true end
      N.Tidy(); N.Tidy()
      eq(count(name), 2, name .. ": the create failed, both originals stay")
      local _, a = first(name)
      eq(table.concat(a.items, ","), "By hand,Two", name .. ": untouched")
      eq(count(name .. " (merging)"), 0, name .. ": no half-made copy")
      eq(#printed, 1, name .. ": the player is told once")
      -- the copy comes out short: the originals are left and the copy is not kept as the list
      failCreate = nil; dropEntry = true
      N.Tidy()
      eq(count(name), 2, name .. ": a copy that lost an entry leaves the originals")
      dropEntry = false
      -- the final create fails after the originals went: the verified copy holds the entries, the next Tidy finishes
      failCreate = function(n) return n == name end
      N.Tidy()
      eq(count(name), 0, name .. ": the originals are gone only once the copy is verified")
      eq(count(name .. " (merging)"), 1, name .. ": and the verified copy is there")
      failCreate = nil
      N.Tidy()
      eq(count(name), 1, name .. ": the next Tidy makes the list again")
      local _, done = first(name)
      eq(table.concat(done.items, ","), "By hand,Two,Three", name .. ": with every entry")
      eq(count(name .. " (merging)"), 0, name .. ": and the copy is gone")
    end
    -- a list the player named (a Market watch group's) is never merged, two of them are theirs: sending the group
    -- writes the first and leaves the second whole
    while #data > 0 do table.remove(data) end
    failCreate = nil; dropEntry = false
    data[#data + 1] = { name = "Watch group", items = { "Mine one", "Mine two" } }
    data[#data + 1] = { name = "Watch group", items = { "Also mine" } }
    N.Tidy()
    eq(count("Watch group"), 2, "Tidy leaves the player's lists alone")
    local wspec = { searchString = "Linen", isExact = true }
    H.UpdateShoppingList("Watch group", { wspec }, { remove = true })
    H.AddToShoppingList("Watch group", wspec)
    H.CreateShoppingList("Watch group", { wspec })
    eq(count("Watch group"), 2, "writing it keeps both lists")
    local seen = {}
    for _, l in ipairs(data) do seen[#seen + 1] = table.concat(l.items, ",") end
    table.sort(seen)
    eq(table.concat(seen, "|"), "Also mine|Linen", "the second list keeps its entries")
    eq(H.DedupeShoppingList("Watch group"), true, "asking to merge it does nothing")
    eq(count("Watch group"), 2, "still two")
    -- deleting one of our own lists takes every copy
    data[#data + 1] = { name = N.VENDOR, items = { "A" } }
    data[#data + 1] = { name = N.VENDOR, items = { "B" } }
    eq(H.DeleteShoppingList(N.VENDOR), true, "deleted")
    eq(count(N.VENDOR), 0, "and no copy is left")
    eq(count("Watch group"), 2, "a list of the player's is not touched by it")

  end

  Auctionator.API, Auctionator.Shopping, A.Print = oldAPI, oldShopping, oldPrint
end

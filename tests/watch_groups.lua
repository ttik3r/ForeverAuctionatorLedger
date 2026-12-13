-- Tests for Ledger/Watch.lua (AHL-92 watchlist groups): groups, items, export merge, reset, slash. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local W, M, DB, X = A.Watch, A.Market, A.DB, A.Export

  local function listOf(list) return table.concat(list, ",") end
  local function groupsOf(s)
    local out = {}
    for _, g in ipairs(W.Groups(s)) do out[#out + 1] = g.id .. "=" .. g.name end
    return table.concat(out, " ")
  end

  -- fresh save: Ungrouped only
  fresh()
  local s = DB.Get().settings
  eq(groupsOf(s), "ungrouped=Ungrouped", "fresh save has Ungrouped only")
  eq(#M.WatchItems(s), 0, "fresh save watches nothing")

  -- create: trimmed, unique case-insensitively, empty refused
  local raid = W.Create(s, "  Raid prep ")
  eq(raid, "g1", "first group id")
  eq(groupsOf(s), "ungrouped=Ungrouped g1=Raid prep", "created group is trimmed")
  local id, err = W.Create(s, "RAID prep")
  eq(id, nil, "duplicate name refused (case-insensitive)"); eq(err, "a group named RAID prep already exists", "duplicate reason")
  eq(W.Create(s, "   "), nil, "blank name refused")
  eq(W.Create(s, "Farm"), "g2", "next id is one past the highest")

  -- rename: Ungrouped keeps its name, uniqueness excludes the group itself
  eq(W.Rename(s, "ungrouped", "Loose"), nil, "Ungrouped cannot be renamed")
  eq(W.Rename(s, raid, "Farm"), nil, "rename into an existing name refused")
  eq(W.Rename(s, raid, "Raid prep"), true, "renaming a group to its own name is fine")
  eq(W.Rename(s, raid, "Raid"), true, "rename works")
  eq(W.Find(s, "raid"), raid, "Find is case-insensitive")

  -- add / move / dedupe
  W.Add(s, 100); W.Add(s, "200", raid)
  eq(W.GroupOf(s, "100"), "ungrouped", "add without a group goes to Ungrouped")
  W.Add(s, 100, raid)
  eq(W.GroupOf(s, "100"), raid, "adding to another group moves the item")
  eq(listOf(W.Items(s, "ungrouped")), "", "moved item left Ungrouped")
  W.Add(s, "200", raid)
  eq(listOf(W.Items(s, raid)), "200,100", "re-adding an item in its group does not duplicate it")
  eq(W.Move(s, "999", raid), nil, "move refuses an item that is not watched")
  eq(W.Move(s, "100", "ungrouped") , true, "move puts a watched item in another group")
  eq(W.GroupOf(s, "100"), "ungrouped", "moved item is in the target group")
  eq(W.Items(s, "nope"), nil, "unknown group has no items")

  -- flat union: group order, deduped across groups (a hand-made overlap)
  W.Add(s, "100", raid)
  s.watchGroups[#s.watchGroups].items[#s.watchGroups[#s.watchGroups].items + 1] = "100"
  eq(listOf(M.WatchItems(s)), "200,100", "union is deduped and follows group order")
  eq(listOf(W.All(s)), "200,100", "W.All is the same union")

  -- remove
  eq(W.Remove(s, "200"), true, "remove takes a watched item off")
  eq(W.Remove(s, "200"), false, "remove of an unwatched item is false")
  eq(W.GroupOf(s, "200"), nil, "removed item is in no group")

  -- delete: items go to the end of Ungrouped, Ungrouped refuses
  W.Add(s, "300", raid); W.Add(s, "400")
  eq(W.Delete(s, "ungrouped"), nil, "Ungrouped cannot be deleted")
  eq(W.Delete(s, "nope"), nil, "deleting an unknown group fails")
  eq(W.Delete(s, raid), true, "delete works")
  eq(groupsOf(s), "ungrouped=Ungrouped g2=Farm", "deleted group is gone")
  eq(listOf(W.Items(s, "ungrouped")), "400,100,300", "deleted group's items went to Ungrouped")

  -- TogglePin on the groups: pin, unpin
  fresh()
  s = DB.Get().settings
  eq(M.TogglePin(s, "100", DB.Get(), NOW), true, "toggle pins an unwatched item")
  eq(W.GroupOf(s, "100"), "ungrouped", "pin lands in Ungrouped")
  eq(M.TogglePin(s, "100", DB.Get(), NOW), false, "toggle unpins it again")
  eq(W.GroupOf(s, "100"), nil, "unpinned item is in no group")

  -- Targets: a set's items go to a watch group of the set's name, once
  fresh()
  local db = DB.Get()
  s = db.settings
  local T = A.Targets
  local sid = T.AddSet(db, "Raid prep", "2027-02-01")
  T.SetKeep(db, 13457, 20, { set = sid }); T.SetKeep(db, 13444, 10, { set = sid }); T.SetKeep(db, 500, 5)
  W.Add(s, "13457")
  local added = T.WatchSet(db, s, sid, NOW)
  local rg = W.Find(s, "Raid prep")
  eq(rg ~= nil, true, "set group created")
  eq(added, 2, "every item of the set added (the first one moved from Ungrouped), none outside it")
  eq(W.GroupOf(s, "13457"), rg, "first item moved into the group")
  eq(T.WatchSet(db, s, sid, NOW), 0, "second pin adds nothing")
  eq(groupsOf(s), "ungrouped=Ungrouped g1=Raid prep", "one Raid prep group only")

  -- export round trip keeps the groups; merge: local wins, missing groups are created
  fresh()
  s = DB.Get().settings
  local farm = W.Create(s, "Farm")
  W.Add(s, "300", farm); W.Add(s, "301")
  local str = X.Build(DB.Get(), NOW)

  fresh()
  s = DB.Get().settings
  eq(X.Import(str, "replace") ~= nil, true, "replace import reads the string")
  s = DB.Get().settings
  eq(groupsOf(s), "ungrouped=Ungrouped g1=Farm", "replace keeps the group ids and names")
  eq(W.GroupOf(s, "300"), "g1", "replace keeps item placement")

  fresh()
  s = DB.Get().settings
  W.Add(s, "300")
  eq(X.Import(str, "merge") ~= nil, true, "merge import reads the string")
  s = DB.Get().settings
  eq(W.GroupOf(s, "300"), "ungrouped", "merge: a local placement wins over the incoming group")
  eq(W.GroupOf(s, "301"), "ungrouped", "merge: an incoming item joins the matching Ungrouped")
  eq(W.Find(s, "Farm") ~= nil, true, "merge creates the missing group")
  eq(listOf(W.Items(s, W.Find(s, "Farm"))), "", "merge: the local placement of 300 keeps it out of Farm")

  -- reset: Reset settings keeps the groups; Reset everything goes back to Ungrouped only, via the settings migration
  fresh()
  s = DB.Get().settings
  W.Create(s, "Farm"); W.Add(s, "300")
  A.Settings.Reset(s)
  eq(groupsOf(s), "ungrouped=Ungrouped g1=Farm", "reset settings keeps the groups")
  A.Settings.Reset(s, true)
  DB.MigrateSettings(s)
  eq(groupsOf(s), "ungrouped=Ungrouped", "reset everything clears groups back to Ungrouped")
  eq(#M.WatchItems(s), 0, "reset everything clears the watched items")

  -- slash: group new / list / rename / move / delete
  fresh()
  s = DB.Get().settings
  local said, oldPrint = {}, A.Print
  A.Print = function(m) said[#said + 1] = m end
  A.SlashHandler("group new Farm")
  eq(W.Find(s, "Farm") ~= nil, true, "slash new creates the group")
  A.SlashHandler("group rename Farm Farm Hills")
  eq(W.Find(s, "Farm Hills") ~= nil, true, "slash rename: the longest group name is the old one")
  eq(W.Find(s, "Farm"), nil, "old name is gone after rename")
  W.Add(s, "300"); W.Add(s, "2453")
  A.SlashHandler("group move 300 Farm Hills")
  eq(W.GroupOf(s, "300"), W.Find(s, "Farm Hills"), "slash move by itemID")
  A.SlashHandler("group move |cffffffff|Hitem:2453::::::::80:::::|h[Linen Cloth]|h|r Farm Hills")
  eq(W.GroupOf(s, "2453"), W.Find(s, "Farm Hills"), "slash move by item link")
  A.SlashHandler("group")
  eq(said[#said], "watch groups: Ungrouped 0, Farm Hills 2", "slash list shows counts")
  A.SlashHandler("group delete Farm Hills")
  eq(W.Find(s, "Farm Hills"), nil, "slash delete removes the group")
  eq(W.GroupOf(s, "300"), "ungrouped", "slash delete moves items to Ungrouped")
  A.SlashHandler("group delete Ungrouped")
  eq(said[#said], "/fal group delete: Ungrouped cannot be deleted", "slash delete refuses Ungrouped")
  A.Print = oldPrint

  -- FAL-481: a group made for a material kind stores it; it is found by it, and renaming or reordering keeps it
  fresh()
  s = DB.Get().settings
  local mine = W.Create(s, "Targets")
  local herbs = W.Create(s, "Herbs", "herb")
  eq(W.IsDefault(s.watchGroups[2]), false, "a group made by name only is the player's")
  eq(W.IsDefault(s.watchGroups[3]), true, "a group made with a kind is a default group")
  eq(s.watchGroups[3].kind, "herb", "the kind is stored on the group")
  eq(W.FindKind(s, "herb"), herbs, "FindKind returns the group of the kind")
  eq(W.FindKind(s, "ore"), nil, "FindKind is nil for a kind with no group")
  eq(W.Rename(s, herbs, "Flowers"), true, "a default group can be renamed")
  eq(W.FindKind(s, "herb"), herbs, "a renamed default group is still found by its kind")
  eq(W.IsDefault(s.watchGroups[3]), true, "and is still a default group")
  eq(W.Delete(s, herbs), true, "a default group can be deleted")
  eq(W.FindKind(s, "herb"), nil, "a deleted default group is not found")
  -- an import creates a missing group with its kind, and ignores a kind it does not know
  local before = #s.watchGroups
  W.Merge(s, { { id = "g7", name = "Mining", items = { "1" }, kind = "ore" }, { id = "g8", name = "Odd", items = {}, kind = "nonsense" } })
  eq(W.FindKind(s, "ore") ~= nil and s.watchGroups[before + 1].kind, "ore", "merge keeps a known kind on the group it creates")
  eq(s.watchGroups[before + 2].kind, nil, "merge drops an unknown kind")
  -- an export from before kinds: a new group named like a kind is taken as that kind; one named like an existing group matches it
  local n0 = #s.watchGroups
  W.Merge(s, { { id = "g9", name = "herbs", items = {} }, { id = "g10", name = "Mining", items = {} }, { id = "g11", name = "Cloth", items = {} } })
  eq(s.watchGroups[n0 + 1].kind, "herb", "merge takes an old group named like a kind as that kind")
  eq(#s.watchGroups, n0 + 2, "an old group named like an existing group matches it, not a new group")
  eq(s.watchGroups[n0 + 2].kind, "cloth", "and each new one gets its own kind")
  -- Reset settings keeps the groups and the mark that they were migrated: a hand-made group named like a kind stays the player's
  fresh()
  s = DB.Get().settings
  W.Create(s, "Cloth")
  A.Settings.Reset(s)
  eq(s.watchGroups[2].kind, nil, "reset settings does not turn a hand-made Cloth group into a default group")
  eq(s.watchKindsV, 1, "and keeps the migration mark")

  -- migration: once, a group named like a material kind (English or the client's language) gets the kind
  local function migrated(groups, v)
    local t = { watchGroups = groups, watchKindsV = v }
    DB.MigrateSettings(t)
    return t
  end
  local function kinds(t)
    local out = {}
    for _, g in ipairs(t.watchGroups) do out[#out + 1] = g.id .. "=" .. tostring(g.kind) end
    return table.concat(out, " ")
  end
  local t = migrated({ { id = "ungrouped", name = "Ungrouped", items = {} }, { id = "g1", name = "herbs", items = {} },
    { id = "g2", name = "Fish & meat", items = {} }, { id = "g3", name = "My herbs", items = {} }, { id = "g4", name = "Herbs", items = {} } })
  eq(kinds(t), "ungrouped=nil g1=herb g2=fish g3=nil g4=nil", "English names get their kind; the first group of a kind keeps it; other names stay the player's")
  eq(t.watchKindsV, 1, "the migration marks itself done")
  t.watchGroups[#t.watchGroups + 1] = { id = "g5", name = "Mining", items = {} }
  DB.MigrateSettings(t)
  eq(t.watchGroups[5].kind, nil, "the migration does not run again: a group made later by hand stays the player's")
  local oldLocal = W.KIND_LOCAL.skin
  W.KIND_LOCAL.skin = "Desollar"
  t = migrated({ { id = "ungrouped", name = "Ungrouped", items = {} }, { id = "g1", name = "desollar", items = {} } })
  W.KIND_LOCAL.skin = oldLocal
  eq(kinds(t), "ungrouped=nil g1=skin", "a name in the client's language gets its kind too")
  t = migrated({ { id = "ungrouped", name = "Ungrouped", items = {} }, { id = "g1", name = "Cloth", items = {}, kind = "ore" } })
  eq(kinds(t), "ungrouped=nil g1=ore", "a group that has a kind keeps it")
end

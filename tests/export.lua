-- Tests for Ledger/Export.lua (export / import strings, size estimate). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local X, DB = A.Export, A.DB

  local function deq(a, b)
    if type(a) ~= type(b) then return false end
    if type(a) ~= "table" then return a == b end
    for k, v in pairs(a) do if not deq(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
  end
  local function seed()
    fresh()
    local db = DB.Get()
    db.settings.skin = "blizzard"; db.settings.flipsSameChar = true
    for i = 1, 6 do
      local p = { id = DB.NextId(), t = NOW - i * 3600, char = "Ann-Realm", house = "Realm-Alliance", itemID = 100 + i, itemName = "Item \"" .. i .. "\"\n",
        qty = 2, unit = 1000 * i, deposit = 50, state = i % 2 == 0 and "sold" or "open", ah = "faction" }
      db.postings[p.id] = p
      if i % 2 == 0 then
        db.sales[#db.sales + 1] = { id = DB.NextId(), t = p.t + 60, char = "Ann-Realm", house = p.house, itemID = p.itemID, itemName = p.itemName,
          qty = 2, gross = 2000 * i, cut = 100 * i, postingId = p.id, depositBack = 50 }
      end
    end
    db.purchases[1] = { id = DB.NextId(), t = NOW - 10, char = "Ann-Realm", itemID = 100, itemName = "Café ünï", qty = 1, price = 123.5 }
    db.failures[1] = { id = DB.NextId(), t = NOW - 20, char = "Ann-Realm", kind = "expired", lost = true, depositLost = 7, qty = 2, postingId = 1 }
    db.other[1] = { id = DB.NextId(), t = NOW - 30, char = "Ann-Realm", kind = "quest", amount = -400, source = "Q" }
    db.tags.Flip = { ["100"] = true }
    db.costOverrides["100"] = 99
    db.candles["100"] = { [1] = { c = 5, n = 1 } }
    -- one archived month with its own posting and sale
    local ap = { id = DB.NextId(), t = NOW - 400 * 86400, char = "Ann-Realm", itemID = 7, itemName = "Old", qty = 1, unit = 10, state = "sold" }
    local as = { id = DB.NextId(), t = NOW - 400 * 86400 + 5, char = "Ann-Realm", itemID = 7, itemName = "Old", qty = 1, gross = 10, postingId = ap.id }
    db.archive["2025-10"] = { sales = { as }, purchases = {}, failures = {}, postings = { [ap.id] = ap } }
    DB.MigrateAH(db) -- the shape a loaded ledger has
    A.Query.SortByTime(db.sales) -- lists are kept in time order
    return db
  end
  local function records(db)
    return { postings = db.postings, sales = db.sales, purchases = db.purchases, failures = db.failures, other = db.other,
      archive = db.archive, tags = db.tags, costOverrides = db.costOverrides, settings = db.settings }
  end

  -- codec
  local v = { 1, 2.25, -3, "a", true, false, { x = 1, y = { "s", "s", "s" } }, s = "line\nbreak:;]}" }
  local back = X.Deserialize(X.Serialize(v))
  eq(deq(back, v), true, "serialize roundtrip")
  eq(X.Base64Decode(X.Base64Encode("abc")), "abc", "base64 3 bytes")
  eq(X.Base64Decode(X.Base64Encode("abcd")), "abcd", "base64 4 bytes")
  eq(X.Base64Decode(X.Base64Encode("abcde")), "abcde", "base64 5 bytes")
  eq(X.Base64Encode("Man"), "TWFu", "base64 known value")
  eq(X.Base64Encode("Ma"), "TWE=", "base64 padding")
  eq(X.Adler32("Wikipedia"), 0x11E60398, "adler32 known value")
  eq(X.Deserialize("D0;[n1;"), nil, "truncated payload rejected")

  -- export -> import into a fresh db: replace and merge give the same records
  local db = seed()
  local str, counts = X.Build(db, NOW)
  eq(str:find("^AHLX1:%x%x%x%x%x%x%x%x:%d+:[%w%+/=]+$") ~= nil, true, "string shape: versioned, checksummed, printable")
  eq(counts.total, DB.Counts(db).total, "export counts")
  eq(str:find("candles", 1, true), nil, "no candles in the string")
  local want = records(db)

  fresh()
  local res = X.Import(str, "replace")
  eq(res.replaced, true, "replace result")
  eq(deq(records(DB.Get()), want), true, "replace roundtrip gives equal records")
  eq(DB.Get().candles["100"], nil, "candles are not part of the export")

  fresh()
  res = X.Import(str, "merge")
  eq(res.skipped, 0, "merge into empty skips nothing")
  want.settings = DB.Get().settings -- a fresh ledger has its own settings; merge only fills the missing ones
  eq(deq(records(DB.Get()), want), true, "merge into a fresh db gives equal records (ids kept)")
  eq(DB.Get().nextId > 12, true, "nextId moves past imported ids")

  -- merging the same string again adds nothing (dedupe by identity)
  local before = DB.Counts(DB.Get()).total
  res = X.Import(str, "merge")
  eq(res.total, 0, "second merge adds nothing")
  eq(DB.Counts(DB.Get()).total, before, "second merge leaves the counts")
  eq(res.skipped > 0, true, "second merge counts duplicates")

  -- merge into a db with other records: ids remap, links follow, settings stay
  fresh()
  local mine = DB.Get()
  mine.settings.skin = "stone"
  for i = 1, 3 do -- ids 1..3 collide with the string's
    local p = { id = DB.NextId(), t = NOW - 99999 - i, char = "Bob-Realm", itemID = 900 + i, itemName = "Mine", qty = 1, unit = 5, state = "open" }
    mine.postings[p.id] = p
  end
  mine.sales[1] = { id = DB.NextId(), t = NOW - 5, char = "Bob-Realm", itemID = 900, itemName = "Mine", qty = 1, gross = 9, postingId = 1 }
  res = X.Import(str, "merge")
  local m = DB.Get()
  eq(res.added.sales, 4, "merged sales added (3 live + 1 archived)")
  eq(m.settings.skin, "stone", "merge keeps my settings")
  eq(m.settings.flipsSameChar, true, "merge fills missing settings")
  eq(m.tags.Flip["100"], true, "merge adds tags")
  local ids, dup = {}, false
  for id, p in pairs(m.postings) do if ids[id] or p.id ~= id then dup = true end; ids[id] = true end
  eq(dup, false, "posting ids unique and match their keys")
  local linked = 0
  for _, s in ipairs(m.sales) do
    if s.itemID == 102 then
      local p = m.postings[s.postingId]
      if p and p.itemID == 102 then linked = linked + 1 end
    end
  end
  eq(linked, 1, "merged sale points at its merged posting")
  for _, s in ipairs(m.sales) do if s.itemName == "Mine" then eq(s.postingId, 1, "my own sale keeps its link") end end
  eq(m.archive["2025-10"].sales[1].postingId ~= nil and m.archive["2025-10"].postings[m.archive["2025-10"].sales[1].postingId].itemID, 7, "archived link remapped")
  local used = {}
  local clash = false
  for _, s in ipairs(m.sales) do if used[s.id] then clash = true end; used[s.id] = true end
  eq(clash, false, "sale ids unique")
  local top = 0
  for id in pairs(m.postings) do top = math.max(top, id) end
  for _, s in ipairs(m.sales) do top = math.max(top, s.id) end
  eq(m.nextId > top, true, "nextId above every id")

  -- the import takes a safety copy first
  eq(AHLEDGER_BAK ~= nil and AHLEDGER_BAK.safety ~= nil and AHLEDGER_BAK.safety.reason, "before import", "safety copy before import")
  eq(AHLEDGER_BAK.safety.counts.total, 4, "safety copy holds the old records")

  -- validation: version, checksum, damage
  local p, why = X.Parse(str)
  eq(p ~= nil and p.counts.total, counts.total, "parse reads counts")
  p, why = X.Parse(str:gsub("^AHLX1", "AHLX2"))
  eq(p, nil, "newer version rejected"); eq(why:find("version 2", 1, true) ~= nil, true, "version message")
  local flip = str:sub(1, -12) .. (str:sub(-11, -11) == "A" and "B" or "A") .. str:sub(-10)
  p, why = X.Parse(flip)
  eq(p, nil, "changed payload rejected"); eq(why:find("checksum", 1, true) ~= nil, true, "checksum message")
  p, why = X.Parse(str:sub(1, #str - 40))
  eq(p, nil, "cut string rejected")
  p = X.Parse("hello")
  eq(p, nil, "junk rejected")
  eq(X.Parse("  " .. str:sub(1, 30) .. "\n" .. str:sub(31) .. " \n") ~= nil, true, "whitespace and line breaks tolerated")
  local before2 = DB.Counts(DB.Get()).total
  eq(select(1, X.Import("AHLX1:zz", "replace")), nil, "bad string imports nothing")
  eq(DB.Counts(DB.Get()).total, before2, "bad string leaves the ledger")

  -- replace then restore the safety copy brings the old records back
  fresh()
  DB.Get().sales[1] = { id = DB.NextId(), t = NOW, char = "Cy-Realm", itemID = 1, itemName = "Keep", qty = 1, gross = 1 }
  X.Import(str, "replace")
  eq(#DB.Get().sales, 3, "replace swaps the records")
  DB.Restore("safety")
  eq(DB.Get().sales[1].itemName, "Keep", "safety copy restores the replaced ledger")

  -- targets and AH visits travel in the string: replace keeps them, merge combines them
  fresh()
  local d = DB.Get()
  d.targets = { items = { [100] = { keep = 5, recipe = 500, t = NOW - 100 }, [200] = { keep = 2, t = NOW - 50 } }, sets = {} }
  d.ahVisits = { { t = NOW - 300, stop = NOW - 200, char = "Ann-Realm" }, { t = NOW - 100, stop = NOW - 90, char = "Ann-Realm" } }
  local s2 = X.Build(d, NOW)
  fresh()
  X.Import(s2, "replace")
  eq((DB.Get().targets.items[100] or {}).recipe, 500, "replace import keeps targets")
  eq(#DB.Get().ahVisits, 2, "replace import keeps AH visits")
  fresh()
  d = DB.Get()
  d.targets = { items = { [100] = { keep = 9, t = NOW - 10 }, [200] = { keep = 7, t = NOW - 500 } }, sets = {} }
  d.ahVisits = { { t = NOW - 100, stop = NOW - 90, char = "Ann-Realm" }, { t = NOW - 100, stop = NOW - 95, char = "Bob-Realm" } }
  res = X.Import(s2, "merge")
  eq(d.targets.items[100].keep, 9, "merge keeps my newer target")
  eq(d.targets.items[200].keep, 2, "merge takes the newer imported target")
  eq(#d.ahVisits, 3, "AH visits merged by start and character, the duplicate skipped")
  eq(d.ahVisits[1].t, NOW - 300, "merged visits in time order"); eq(res.added.ahVisits, 1, "one visit added")
  local oldKeep = A.AHVisits.MAX_KEEP
  A.AHVisits.MAX_KEEP = 3
  X.Merge(d, { ahVisits = { { t = NOW, stop = NOW, char = "Cy-Realm" } } })
  A.AHVisits.MAX_KEEP = oldKeep
  eq(#d.ahVisits, 3, "merged visits capped at MAX_KEEP"); eq(d.ahVisits[3].t, NOW, "newest visit kept")
  eq(d.ahVisits[1].t, NOW - 100, "oldest visit dropped")

  -- size estimate
  seed()
  local sdb = DB.Get()
  for i = 1, 300 do sdb.sales[#sdb.sales + 1] = { id = DB.NextId(), t = NOW - i, itemName = "Item", qty = 1, gross = i } end
  for i = 1, 40 do sdb.candles[tostring(i)] = { [1] = { c = 1, n = 1 }, [2] = { c = 2, n = 1 } } end
  AHLEDGER_BAK = { safety = { data = { sales = sdb.sales } } }
  local s = X.Size(sdb, AHLEDGER_BAK)
  eq(s.records > 0 and s.candles > 0 and s.archive > 0 and s.backups > 0, true, "every part has a size")
  eq(s.candlesBW < s.candles, true, "empty candlesBW is smaller than candles")
  eq(s.total, s.records + s.candles + s.candlesBW + s.scans + s.archive + s.backups + s.rest, "total is the sum")
  local rest0, scans0 = s.rest, s.scans
  sdb.scanDiff = { house = { [1] = { { NOW, 5, 10 }, { NOW + 3600, 4, 11 } } } }
  local s2 = X.Size(sdb, AHLEDGER_BAK)
  eq(s2.scans > scans0 and s2.rest == rest0, true, "scan rings count on their own line, not under Other")
  local small = X.Size(DB.Get(), nil).records
  for i = 1, 300 do sdb.sales[#sdb.sales + 1] = { id = DB.NextId(), t = NOW - i, itemName = "Item", qty = 1, gross = i } end
  eq(X.Size(DB.Get(), nil).records > small, true, "more records, bigger estimate")
  -- the estimate is in the ballpark of the real serialisation
  local actual = #X.Serialize(sdb.sales)
  local est = X.Estimate(sdb.sales, 1)
  eq(est > actual * 0.5 and est < actual * 4, true, "estimate within a factor of the real size (" .. est .. " vs " .. actual .. ")")
  eq(X.Bytes(500), "500 B", "bytes"); eq(X.Bytes(2048), "2 KB", "kilobytes"); eq(X.Bytes(3 * 1048576), "3.0 MB", "megabytes")

  -- FAL-381: what an import, erase or reset keeps, and what it must not redo
  local RESTRICTED = "Unexplained (restricted)"
  do -- the once-per-save cleanups do not run again over a replace-imported ledger
    fresh()
    local db = DB.Get()
    db.restrictedFixed, db.twinsFixed = true, true
    db.other = { { id = DB.NextId(), t = NOW - 120, char = "Ann-Realm", kind = "other", source = RESTRICTED, amount = -5000 },
      { id = DB.NextId(), t = NOW - 60, char = "Ann-Realm", kind = "other", source = RESTRICTED, amount = 5000 } }
    X.Import((X.Build(db, NOW)), "replace")
    eq(#DB.Get().other, 2, "replace import: a fixed save's restricted lines are not dropped again")
    eq(DB.Get().twinsFixed, true, "replace import: the twin failure fix stays done")
    DB.EraseRecords()
    eq(tostring(DB.Get().restrictedFixed) .. "," .. tostring(DB.Get().twinsFixed), "true,true", "erase: the cleanups stay done")
    DB.Reset()
    eq(tostring(DB.Get().restrictedFixed) .. "," .. tostring(DB.Get().twinsFixed), "true,true", "reset: the cleanups stay done")
  end
  do -- a replace import keeps this machine's state; destroy results travel with the string
    fresh()
    local db = DB.Get()
    local here = { t = NOW - 50, method = "mill", srcItemID = 765, srcQty = 5, results = { { 39151, 3 } } }
    local there = { t = NOW - 90, method = "prospect", srcItemID = 2770, srcQty = 5, results = { { 774, 1 } } }
    db.destroys = { there }
    local str = X.Build(db, NOW)
    db.destroys = { here }
    db.owned = { ["Ann-Realm"] = { { itemID = 1 } } }; db.cooldowns = { ["Ann-Realm"] = { [1] = NOW } }
    db.shoppingLists = { ["Ledger Targets"] = true }; db.shoppingSent = { ["Ledger Targets"] = "x" }
    db.shoppingPending = { ["Ledger Targets"] = true }; db.shoppingMirrorGone = { ["Ledger Shopping"] = true }
    X.Import(str, "replace")
    db = DB.Get()
    eq(#db.destroys, 2, "replace import: the destroy results measured here stay and the string's are added")
    eq(db.destroys[1].srcItemID .. "," .. db.destroys[2].srcItemID, "2770,765", "replace import: destroy results oldest first")
    eq(type(db.owned) == "table" and type(db.cooldowns) == "table" and db.shoppingLists["Ledger Targets"] and db.shoppingSent["Ledger Targets"]
      and db.shoppingPending["Ledger Targets"] and db.shoppingMirrorGone["Ledger Shopping"], true, "replace import: own auctions, cooldowns and list state stay")
    db.destroys = {}
    local res = X.Import(str, "merge")
    eq(#DB.Get().destroys, 1, "merge: the string's destroy results are added")
    eq(X.Import(str, "merge").skipped >= 1 and #DB.Get().destroys, 1, "merge: destroy results are not added twice")
    eq(res.total >= 1, true, "merge counts the destroy results")
  end
  do -- archived Other lines and loot get the same repairs as live ones
    fresh()
    local db = DB.Get()
    db.archive = { ["2025-01"] = { sales = {}, purchases = {}, failures = {}, postings = {},
      other = { { id = DB.NextId(), t = NOW - 400 * 86400, char = "Ann-Realm", kind = "vendor", source = "Repair", amount = -60 } },
      loot = { { t = NOW - 400 * 86400, char = "Ann-Unknown", itemID = 2770, qty = 1 } } } }
    db.sales = { { id = DB.NextId(), t = NOW - 10, char = "Ann-Realm", house = "Realm-Alliance", itemID = 1, itemName = "A", qty = 1, gross = 10, cut = 1 } }
    DB.Remigrate(); DB.Init()
    eq(DB.Get().archive["2025-01"].other[1].kind, "repair", "an archived repair line gets its own kind")
    eq(DB.Get().archive["2025-01"].loot[1].char, "Ann-Realm", "archived loot gets its character's realm")
  end
  do -- a progressed posting is the same posting as the export taken while it was open
    fresh()
    local db = DB.Get()
    local p = { id = DB.NextId(), t = NOW - 3600, char = "Ann-Realm", house = "Realm-Alliance", itemID = 2770, itemName = "Copper Ore",
      qty = 4, remaining = 4, unit = 100, deposit = 5, duration = 12, state = "open" }
    db.postings[p.id] = p
    local str = X.Build(db, NOW)
    p.remaining, p.soldQty, p.state, p.endT, p.ah, p.auctionID, p.cancelFee = 0, 4, "sold", NOW - 60, "faction", 77, nil
    local res = X.Import(str, "merge")
    local n = 0
    for _ in pairs(DB.Get().postings) do n = n + 1 end
    eq(n, 1, "merge: a posting that sold since the export is not added again")
    eq(res.added.postings, nil, "merge: no posting counted as added")
    db.sales = { { id = DB.NextId(), t = NOW - 30, char = "Ann-Realm", house = "Realm-Alliance", itemID = 2770, itemName = "Copper Ore",
      qty = 1, gross = 100, cut = 5 } }
    str = X.Build(db, NOW)
    db.sales[1].ah = "faction" -- filled by the next migration
    res = X.Import(str, "merge")
    eq(#DB.Get().sales .. "," .. tostring(res.added.sales), "1,nil", "merge: a sale whose AH was filled since the export is not added again")
  end
  do -- records with wrongly typed fields are left out of an import
    fresh()
    local db = DB.Get()
    db.sales = { { id = DB.NextId(), t = NOW - 30, char = "Ann-Realm", itemID = 1, itemName = "A", qty = "lots", gross = 10, cut = 1 },
      { id = DB.NextId(), t = NOW - 20, char = "Ann-Realm", itemID = 2, itemName = "B", qty = 1, gross = 20, cut = 1 } }
    db.other = { { id = DB.NextId(), t = "yesterday", char = "Ann-Realm", kind = "quest", amount = 5 } }
    db.archive = { ["2025-01"] = { sales = {}, purchases = { { id = DB.NextId(), t = NOW - 400 * 86400, char = 7, itemName = "C", qty = 1, price = 5 } },
      failures = {}, postings = {} } }
    local str = X.Build(db, NOW)
    fresh()
    local res = X.Import(str, "merge")
    eq(res.dropped, 3, "merge import: three badly typed records dropped")
    eq(#DB.Get().sales .. "," .. #DB.Get().other, "1,0", "merge import: only the well typed sale is added")
    eq(pcall(A.Query.Totals, DB.Get(), "all", nil, NOW), true, "the totals still compute")
    fresh()
    res = X.Import(str, "replace")
    eq(res.dropped, 3, "replace import: three badly typed records dropped")
    eq(#DB.Get().sales .. "," .. #DB.Get().other .. "," .. #((DB.Get().archive["2025-01"] or {}).purchases or {}), "1,0,0",
      "replace import: only the well typed sale is kept")
  end
  do -- a TSM row whose item name is not loaded yet is still matched to the sale the recorder logged
    fresh()
    local db = DB.Get()
    db.sales = { { id = DB.NextId(), t = 1799990000, char = "Hero-Realm", house = "Realm-Alliance", itemID = 765, itemName = "Silverleaf",
      qty = 2, gross = 120, cut = 6 } }
    local was = C_Item
    C_Item = { GetItemNameByID = function() return nil end }
    local plan = A.TSMImport.Map("i:765,1,2,60,Other,Hero,1799990100,Auction", "sale")
    C_Item = was
    eq(plan.stats.native .. "," .. plan.stats.sales, "1,0", "tsm: an unnamed row matches the recorded sale by item id")
  end
  fresh()
end

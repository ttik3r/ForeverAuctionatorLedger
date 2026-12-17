-- Tests for Core/Mode.lua and the DB.VERSION 2 migration (AHL-85). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local DB, X, Mode = A.DB, A.Export, A.Mode

  local function load(tbl) AHLEDGER_DB = tbl; DB.Init() end
  -- A version 1 save: old key names, the flat watchlist, a few records.
  local function v1(settings, extra)
    local t = { version = 1, settings = settings or {}, sales = {}, purchases = {}, failures = {}, other = {}, postings = {} }
    for i = 1, 3 do t.sales[i] = { id = i, t = NOW - i, qty = 1, gross = 100, itemID = 10 + i, itemName = "Item" .. i, char = "Ann-Realm", house = "Realm-Alliance" } end
    t.purchases[1] = { id = 4, t = NOW - 5, qty = 1, price = 40, itemID = 11, itemName = "Item1", char = "Ann-Realm", house = "Realm-Alliance" }
    t.failures[1] = { id = 5, t = NOW - 6, kind = "expired", qty = 1, depositLost = 3, itemID = 12, itemName = "Item2", char = "Ann-Realm", house = "Realm-Alliance" }
    t.nextId = 6
    for k, v in pairs(extra or {}) do t[k] = v end
    return t
  end
  local function loadV1(settings, extra)
    fresh()
    local t = v1(settings, extra)
    local before = DB.Counts(t)
    load(t)
    return AHLEDGER_DB, before
  end

  -- fresh save: off, no migration ran, Ungrouped exists
  fresh()
  eq(Mode.Pro(), false, "fresh save is Ledger mode")
  eq(AHLEDGER_DB.settings.goblinomics, nil, "fresh save stores nothing")
  eq(AHLEDGER_DB.version, DB.VERSION, "fresh save is the current version")
  eq(AHLEDGER_DB.settings.watchGroups[1].id, "ungrouped", "fresh save has an Ungrouped group")
  eq(#A.Market.WatchItems(AHLEDGER_DB.settings), 0, "fresh save watches nothing")

  -- v1 saves: on only when they already use goldmaking
  local db, before = loadV1({ skin = "blizzard" }, { sniper = { { itemID = 100, mode = "pct", pct = 0.7 } } })
  eq(Mode.Pro(), true, "v1 save with a snipe list starts in Goblinomics")
  eq(db.version, DB.VERSION, "v1 save migrated")
  local after = DB.Counts(db)
  for _, k in ipairs({ "total", "sales", "purchases", "failures", "other", "postings", "archive" }) do eq(after[k], before[k], "count " .. k .. " equal after migration") end
  eq(AHLEDGER_BAK.safety and AHLEDGER_BAK.safety.reason, "before migration", "safety backup taken before the migration")
  eq(AHLEDGER_BAK.safety.counts.total, before.total, "safety backup holds every record")
  eq(AHLEDGER_BAK.safety.data.settings.goblinomics, nil, "safety backup is the pre-migration state")
  eq(AHLEDGER_BAK.safety.data.version, 1, "safety backup remembers version 1")

  -- no version key and no records, but goldmaking data: still a v1 save
  fresh()
  load({ sniper = { { itemID = 100, mode = "pct", pct = 0.7 } } })
  eq(Mode.Pro(), true, "unversioned save without records but with a snipe list starts in Goblinomics")
  fresh()
  load({ craftStock = { [200] = { keep = 5 } } })
  eq(Mode.Pro(), true, "unversioned save without records but with a craft stock starts in Goblinomics")
  fresh()
  load({ settings = { skin = "stone" } })
  eq(Mode.Pro(), false, "unversioned save without records or goldmaking data starts in Ledger mode")

  loadV1({}, { craftStock = { [200] = { keep = 5 } } })
  eq(Mode.Pro(), true, "v1 save with a craft stock target starts in Goblinomics")
  loadV1({ defaultTab = "sniper" })
  eq(Mode.Pro(), true, "v1 save opening on Sniper starts in Goblinomics")
  loadV1({ sniperMode = "restock" })
  eq(Mode.Pro(), true, "v1 save with a Sniper mode starts in Goblinomics")
  loadV1({ skin = "stone", defaultTab = "desk" }, { sniper = {}, craftStock = {} })
  eq(Mode.Pro(), false, "plain v1 save starts in Ledger mode")
  eq(AHLEDGER_DB.settings.goblinomics, false, "plain v1 save stores false")

  -- a second Init (reload) keeps the value, whatever the data says
  loadV1({}, { sniper = { { itemID = 100, mode = "pct", pct = 0.7 } } })
  Mode.Set(false)
  DB.Init()
  eq(Mode.Pro(), false, "reload keeps Ledger mode on a save that has a snipe list")
  Mode.Set(true)
  DB.Init()
  eq(Mode.Pro(), true, "reload keeps Goblinomics")
  loadV1({})
  Mode.Set(true)
  DB.Init()
  eq(Mode.Pro(), true, "reload keeps Goblinomics on a save without goldmaking data")

  -- watchlist -> Ungrouped, flat accessor equals the old list
  local old = { "100", "gr:200:5", "n:Foo", "100" }
  db = loadV1({ watchlist = { "100", "gr:200:5", "n:Foo", "100" } })
  eq(db.settings.watchlist, nil, "old watchlist key removed")
  eq(#db.settings.watchGroups, 1, "one group")
  eq(db.settings.watchGroups[1].id, "ungrouped", "group id"); eq(db.settings.watchGroups[1].name, "Ungrouped", "group name")
  local flat = A.Market.WatchItems(db.settings)
  eq(#flat, 3, "flat union drops the duplicate pin")
  for i = 1, 3 do eq(flat[i], old[i], "flat watchlist item " .. i) end
  eq(#db.settings.watchGroups[1].items, 4, "the old list moved as it was")
  DB.Init()
  eq(#AHLEDGER_DB.settings.watchGroups, 1, "watchlist migration is idempotent")
  eq(#AHLEDGER_DB.settings.watchGroups[1].items, 4, "watchlist migration does not repeat items")
  -- groups: the accessor is the union, in group order
  db.settings.watchGroups[2] = { id = "g2", name = "Raid prep", items = { "7", "100", "8" } }
  flat = A.Market.WatchItems(db.settings)
  eq(table.concat(flat, ","), "100,gr:200:5,n:Foo,7,8", "union over groups, deduped")

  -- defaultTab and sniperMode
  db = loadV1({ defaultTab = "desk", sniperMode = "snipe" })
  eq(db.settings.defaultTab, "ledger", "desk -> ledger"); eq(db.settings.goldTab, "sniper", "snipe -> sniper"); eq(db.settings.sniperMode, nil, "sniperMode removed")
  db = loadV1({ defaultTab = "sniper", sniperMode = "plan" })
  eq(db.settings.defaultTab, "goldmaking", "sniper -> goldmaking"); eq(db.settings.goldTab, "plan", "other modes keep their names")
  db = loadV1({ defaultTab = "market" })
  eq(db.settings.defaultTab, "market", "other pages keep their keys"); eq(db.settings.goldTab, nil, "no mode, no goldTab")
  local s = { defaultTab = "ledger", goldTab = "de" }
  DB.MigrateSettings(s)
  eq(s.defaultTab, "ledger", "MigrateSettings is idempotent on new names"); eq(s.goldTab, "de", "goldTab untouched")
  s = { defaultTab = "bags", goldTab = "bags" }
  DB.MigrateSettings(s)
  eq(s.defaultTab, "bags", "Bags is a page now"); eq(s.goldTab, nil, "a saved Bags tool falls back to the default Goldmaking tool")
  -- skins: a removed skin becomes the closest one left, an unknown one the default
  for _, case in ipairs({ { "classicdark", "blizzard" }, { "tritone", "stone" }, { "nope", "stone" }, { "terminal", "terminal" } }) do
    s = { skin = case[1] }
    DB.MigrateSettings(s)
    eq(s.skin, case[2], "a saved " .. case[1] .. " skin opens as " .. case[2])
  end

  -- importing an old (v1) export string migrates it
  local oldDb = v1({ skin = "terminal", defaultTab = "sniper", sniperMode = "snipe", watchlist = { "5", "6" } },
    { sniper = { { itemID = 100, mode = "pct", pct = 0.7 } } })
  oldDb.version = nil -- strings written before version 2 carry no schema version
  local str = X.Build(oldDb, NOW)
  fresh()
  eq(Mode.Pro(), false, "import target starts in Ledger mode")
  local res = X.Import(str, "replace")
  eq(res and res.replaced, true, "old string imported")
  db = AHLEDGER_DB
  eq(db.version, DB.VERSION, "imported db at the current version")
  eq(Mode.Pro(), true, "an old string that used the Sniper turns Goblinomics on")
  eq(db.settings.defaultTab, "goldmaking", "imported defaultTab mapped"); eq(db.settings.goldTab, "sniper", "imported sniperMode mapped")
  eq(db.settings.watchlist, nil, "imported watchlist moved"); eq(table.concat(A.Market.WatchItems(db.settings), ","), "5,6", "imported watchlist in Ungrouped")
  eq(#db.sales, 3, "imported records kept")
  -- a plain old string leaves Ledger mode
  oldDb = v1({ watchlist = { "5" } }); oldDb.version = nil
  fresh()
  X.Import(X.Build(oldDb, NOW), "replace")
  eq(Mode.Pro(), false, "a plain old string imports in Ledger mode")
  -- merge: the current mode stays, the old keys are migrated into the current settings
  fresh()
  AHLEDGER_DB.settings.watchGroups[1].items = { "9" }
  X.Import(str, "merge")
  eq(Mode.Pro(), false, "merging an old string never flips the mode")
  eq(AHLEDGER_DB.settings.watchlist, nil, "merge leaves no flat watchlist")
  eq(table.concat(A.Market.WatchItems(AHLEDGER_DB.settings), ","), "9,5,6", "merge adds the old pins to Ungrouped")
  -- a current export round-trips the mode
  fresh(); Mode.Set(true)
  local mine = X.Build(AHLEDGER_DB, NOW)
  fresh()
  X.Import(mine, "replace")
  eq(Mode.Pro(), true, "export string carries the mode")
  fresh(); Mode.Set(false)
  mine = X.Build(AHLEDGER_DB, NOW)
  fresh(); Mode.Set(true)
  X.Import(mine, "replace")
  eq(Mode.Pro(), false, "export string carries Ledger mode")

  -- backups: restoring the previous-session copy of a v1 save migrates it too
  loadV1({}, { sniper = { { itemID = 100, mode = "pct", pct = 0.7 } } })
  AHLEDGER_BAK.prev.data.version = nil -- a backup written before version 2
  AHLEDGER_BAK.prev.data.settings.goblinomics = nil
  Mode.Set(false)
  DB.Restore("prev")
  eq(Mode.Pro(), true, "an old backup that used the Sniper restores in Goblinomics")

  -- Mode.Set: synchronous subscribers, no Data.Changed
  fresh()
  local seen = {}
  Mode.Subscribe(function(pro) seen[#seen + 1] = pro end)
  local ver = A.Data.version
  local nid = AHLEDGER_DB.nextId
  Mode.Set(true)
  eq(#seen, 1, "subscriber called synchronously"); eq(seen[1], true, "subscriber gets the new mode")
  eq(Mode.Pro(), true, "Set(true)"); eq(AHLEDGER_DB.settings.goblinomics, true, "stored as a boolean")
  Mode.Set(false)
  eq(#seen, 2, "subscriber called again"); eq(seen[2], false, "subscriber gets off")
  eq(A.Data.version, ver, "Mode.Set does not bump Data.version")
  eq(AHLEDGER_DB.nextId, nid, "Mode.Set creates no records")
  Mode.Set(1)
  eq(AHLEDGER_DB.settings.goblinomics, true, "Set takes any truthy value as on")
  Mode.Set(nil)
  eq(AHLEDGER_DB.settings.goblinomics, false, "Set(nil) is off")
  local broken = false
  Mode.Subscribe(function() broken = true; error("boom") end)
  Mode.Subscribe(function(pro) seen[#seen + 1] = pro end)
  local n = #seen
  Mode.Set(true)
  eq(broken and #seen == n + 2, true, "a failing subscriber does not stop the others")
  Mode.Set(false)

  -- Reset settings keeps the mode and watch groups; Reset everything I made goes back to Ledger mode; both keep records
  fresh()
  db = AHLEDGER_DB
  db.sales[1] = { id = 1, t = NOW }
  Mode.Set(true)
  db.settings.watchGroups[1].items = { "1", "2" }
  A.Settings.Reset(db.settings)
  eq(Mode.Pro(), true, "Reset settings keeps Goblinomics")
  eq(#A.Market.WatchItems(db.settings), 2, "Reset settings keeps the watch groups")
  A.Settings.Reset(db.settings, true)
  eq(Mode.Pro(), false, "Reset everything is Ledger mode")
  eq(db.settings.goblinomics, nil, "Reset everything clears the setting")
  eq(#A.Market.WatchItems(db.settings), 0, "Reset everything clears the watch groups")
  eq(db.settings.watchGroups[1].id, "ungrouped", "Reset everything leaves the Ungrouped group")
  eq(#db.sales, 1, "Reset everything keeps records")
  -- Notify tells the switches about a change made outside Set
  seen = {}
  Mode.Subscribe(function(pro) seen[#seen + 1] = pro end)
  db.settings.goblinomics = true
  Mode.Notify()
  eq(seen[#seen], true, "Notify reports the stored mode")
  db.settings.goblinomics = nil

  -- Mode.Used (the window's first-run pointer): set by turning it on with no window, kept by Reset settings
  fresh()
  db = AHLEDGER_DB
  eq(Mode.Used(), false, "a fresh save has not used Goblinomics")
  Mode.Set(true); Mode.Set(false)
  eq(db.settings.goblinHintSeen, true, "turning it on marks it used, with no window open")
  eq(Mode.Used(), true, "used after on, then off")
  A.Settings.Reset(db.settings)
  eq(db.settings.goblinHintSeen, true, "Reset settings keeps it used")
  fresh()
  AHLEDGER_DB.settings.goldTab = "sniper"
  eq(Mode.Used(), true, "a Goldmaking tool pick counts as used")
  fresh()
  AHLEDGER_DB.settings.settingsGoblinTab = "sniper"
  eq(Mode.Used(), true, "a Goblinomics settings tab counts as used")
  -- a save already in Goblinomics from before the flag: login marks it used, so neither turning it off nor Reset
  -- settings (which clears goblinomics without Mode.Set) shows the pointer
  for _, path in ipairs({ "off", "reset" }) do
    fresh()
    AHLEDGER_DB = { version = 3, settings = { goblinomics = true } }
    DB.Init()
    eq(AHLEDGER_DB.settings.goblinHintSeen, true, "login in Goblinomics marks it used (" .. path .. ")")
    if path == "off" then Mode.Set(false) else A.Settings.Reset(AHLEDGER_DB.settings, true) end
    eq(Mode.Pro() == false and Mode.Used(), true, "still used after " .. path)
  end
  local migrated = loadV1({}, { sniper = { { itemID = 100, mode = "pct", pct = 0.7 } } })
  eq(migrated.settings.goblinomics == true and migrated.settings.goblinHintSeen, true, "a v1 Goldmaking save migrates into Goblinomics, used")

  -- slash: /fal pro
  fresh()
  local out = {}
  local realPrint = A.Print
  A.Print = function(m) out[#out + 1] = m end
  A.SlashHandler("pro on"); eq(Mode.Pro(), true, "/fal pro on"); eq(out[#out], "Goblinomics on", "pro on confirms")
  A.SlashHandler("pro"); eq(Mode.Pro(), false, "/fal pro toggles off"); eq(out[#out], "Goblinomics off", "pro off confirms")
  A.SlashHandler("pro"); eq(Mode.Pro(), true, "/fal pro toggles on")
  A.SlashHandler("pro off"); eq(Mode.Pro(), false, "/fal pro off")
  A.SlashHandler("pro maybe"); eq(Mode.Pro(), false, "/fal pro with nonsense changes nothing"); eq(out[#out]:find("/fal pro on", 1, true) ~= nil, true, "pro usage")
  for _, cmd in ipairs({ "sniper", "goldmaking", "plan" }) do
    out = {}
    A.SlashHandler(cmd)
    eq(Mode.Pro(), false, "/fal " .. cmd .. " never flips the mode")
    eq(out[1], "Goblinomics only: click the goblin to turn it on.", "/fal " .. cmd .. " says how to turn it on")
  end
  A.Print = realPrint
  fresh()

  -- v3: 0 gold snapshots (written while loading or logging out before #32) are dropped once, beside real gold only
  local g = loadV1(nil, { gold = { ["Ann-Realm"] = { [10] = 0, [11] = 500 }, ["Bob-Realm"] = { [12] = 0 } } })
  eq(g.gold["Ann-Realm"][10], nil, "v3 drops a 0 gold snapshot"); eq(g.gold["Ann-Realm"][11], 500, "v3 keeps real gold")
  eq(g.gold["Bob-Realm"][12], 0, "v3 keeps an all-0 history (an item mule)")
  fresh()
  load({ version = DB.VERSION, gold = { ["Ann-Realm"] = { [10] = 0 } } })
  eq(AHLEDGER_DB.gold["Ann-Realm"][10], 0, "a current save keeps a 0 balance")
  DB.ApplyData({ version = 2, records = {} })
  eq(AHLEDGER_DB.gold["Ann-Realm"][10], 0, "restoring an older copy keeps the live 0 balances")
  fresh()

  -- FAL-290: Goblinomics while the AH is open (settings.ahGoblinomics, off by default)
  local function openAH() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function closeAH() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  eq(AHLEDGER_DB.settings.ahGoblinomics, nil, "the AH switch is off in a fresh save")
  openAH(); eq(Mode.Pro(), false, "off: opening the AH leaves Ledger mode"); closeAH(); eq(Mode.Pro(), false, "off: closing changes nothing")
  Mode.Set(true); openAH(); closeAH(); eq(Mode.Pro(), true, "off: a manual Goblinomics stays through a visit")
  Mode.Set(false)
  AHLEDGER_DB.settings.ahGoblinomics = true
  openAH(); eq(Mode.Pro(), true, "on: opening the AH switches to Goblinomics")
  closeAH(); eq(Mode.Pro(), false, "on: closing the AH switches back")
  closeAH(); eq(Mode.Pro(), false, "a second close does nothing")
  Mode.Set(true); openAH(); closeAH(); eq(Mode.Pro(), true, "on: already in Goblinomics before the visit, it stays")
  Mode.Set(false)
  openAH(); Mode.Set(false); Mode.Set(true); closeAH()
  eq(Mode.Pro(), true, "a manual switch during the visit wins: nothing switches back")
  Mode.Set(false)
  openAH(); Mode.Set(false); openAH(); closeAH()
  eq(Mode.Pro(), false, "a switch off and a re-open during the visit: the AH switches again and back")
  closeAH(); eq(Mode.Pro(), false, "no stale switch left over")
  Mode.Set(false)
  fresh()

  -- FAL-314: a profile switch, a settings reset or an import during the visit is the player's: closing does not flip back
  local P = A.Profiles
  for _, case in ipairs({
    { "a profile switch", function() P.Create("Other", "copy"); eq(P.Switch("Other"), true, "switch profile") end },
    { "a settings reset", function() A.Settings.ResetNow(false) end },
    { "an import", function() eq(A.Export.Import(A.Export.Build(AHLEDGER_DB, NOW), "replace") ~= nil, true, "import") end },
    { "a plain Notify", function() Mode.Notify() end },
  }) do
    fresh()
    local s = AHLEDGER_DB.settings
    s.ahGoblinomics = true
    openAH(); eq(Mode.Pro(), true, case[1] .. ": the AH switched on")
    case[2]()
    eq(Mode.Pro(), true, case[1] .. ": Goblinomics is still on, so a stale AH switch would turn it off")
    closeAH()
    eq(Mode.Pro(), true, case[1] .. " during the visit: closing the AH leaves the mode alone")
  end
  fresh()
end

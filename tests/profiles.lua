-- Tests for Core/Profiles.lua (AHL-188): named settings profiles, the v4 setup flag and the data paths that keep
-- profiles. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local P, DB, Mode = A.Profiles, A.DB, A.Mode
  local function names() return table.concat(P.List(), ",") end
  local function fails(label, ok, why)
    eq(ok, nil, label .. ": refused")
    eq(type(why), "string", label .. ": with a reason")
  end
  local function sale(i) return { id = i, t = NOW - i, qty = 1, gross = 100, itemID = 10 + i, itemName = "Item" .. i, char = "Ann-Realm", house = "Realm-Alliance" } end

  -- ## Create, switch, rename, delete
  fresh()
  local db = AHLEDGER_DB
  db.sales[1] = sale(1)
  eq(P.Active(), "Default", "fresh: Default is active")
  eq(names(), "Default", "fresh: one profile")

  eq(P.Create("Test", "blank"), true, "create blank")
  eq(names(), "Default,Test", "list: active first")
  eq(P.Active(), "Default", "create does not switch")
  fails("blank name", P.Create("  ", "blank"))
  fails("same name in another case", P.Create("test", "copy"))
  fails("name too long", P.Create(string.rep("x", 25), "blank"))
  eq(P.Create("Red|cffff0000\n", "blank"), true, "a name with escape codes is cleaned")
  eq(names(), "Default,Redcffff0000,Test", "escape codes and control characters leave the name")
  P.Delete("Redcffff0000")
  fails("unknown source", P.Create("Nope", "bad"))
  eq(P.Create(" Spaced ", "blank"), true, "a name is trimmed")
  eq(db.profiles.Spaced ~= nil, true, "the trimmed name is stored")
  P.Delete("Spaced")

  local s = db.settings
  s.skin, s.goblinomics, s.settingsSection, s.setupDone = "terminal", true, "data", true
  local before = DB.Counts(db).total
  eq(P.Switch("Test"), true, "switch to the blank profile")
  eq(rawequal(db.settings, s), true, "switch keeps the settings table")
  eq(P.Active(), "Test", "switched")
  eq(s.skin, "stone", "blank profile: default skin (migrated)")
  eq(s.goblinomics, nil, "blank profile: Ledger mode")
  eq(Mode.Pro(), false, "blank profile: Mode follows")
  eq(s.setupDone, nil, "blank profile: not set up")
  eq(s.settingsSection, "data", "the Settings page section stays across a switch")
  eq(db.profiles.Test, nil, "the active profile is not also stored")
  eq(db.profiles.Default.skin, "terminal", "the old profile is stored")
  eq(db.profiles.Default.settingsSection, nil, "the page memory is not stored with a profile")
  eq(DB.Counts(db).total, before, "a switch keeps every record")

  eq(P.Switch("default"), true, "switch back, any case")
  eq(rawequal(db.settings, s), true, "switch back keeps the settings table")
  eq(s.skin, "terminal", "switch back: skin restored")
  eq(Mode.Pro(), true, "switch back: Goblinomics restored")
  eq(s.setupDone, true, "switch back: setup flag restored")
  eq(P.Switch("Default"), true, "switch to the active profile")
  eq(s.skin, "terminal", "switch to the active profile changes nothing")
  fails("switch to an unknown profile", P.Switch("Nope"))

  eq(P.Create("Copy", "copy"), true, "create a copy")
  db.settings.skin = "blizzard"
  eq(db.profiles.Copy.skin, "terminal", "a copy does not share tables with the active profile")
  db.settings.skin = "terminal"
  P.Switch("Copy")
  eq(db.settings.skin, "terminal", "copy: skin copied")
  eq(db.settings.setupDone, true, "copy: set up like its source")

  eq(P.Rename("Copy", "copy"), true, "rename: a case change of the same profile")
  eq(P.Active(), "copy", "rename the active profile: db.profile follows")
  fails("rename onto another profile", P.Rename("copy", "Test"))
  eq(P.Rename("Test", "Trial"), true, "rename an inactive profile")
  eq(db.profiles.Trial ~= nil and db.profiles.Test == nil, true, "rename moves the stored profile")
  fails("rename an unknown profile", P.Rename("Nope", "Other"))

  fails("delete the active profile", P.Delete("copy"))
  eq(P.Delete("Trial"), true, "delete an inactive profile")
  eq(names(), "copy,Default", "deleted")
  fails("delete an unknown profile", P.Delete("Nope"))

  -- setup hook: only for a profile that is not set up
  do
    local UI0 = A.UI
    local opened = 0
    A.UI = A.UI or {}
    local saved = A.UI.OpenSetup
    A.UI.OpenSetup = function() opened = opened + 1 end
    db.settings.setupDone = nil
    P.CheckSetup()
    eq(opened, 1, "setup opens for a profile that is not set up")
    db.settings.setupDone = true
    P.CheckSetup()
    eq(opened, 1, "setup does not open once set up")
    P.Create("Fresh", "blank")
    P.Switch("Fresh")
    eq(opened, 2, "switching to a blank profile opens setup")
    A.UI.OpenSetup = saved
    A.UI = UI0
  end

  -- ## Settings that trim shared data stay the same across a switch (Reset still clears them)
  fresh()
  db = AHLEDGER_DB
  db.settings.candleDays, db.settings.candleWeeks, db.settings.archiveMonths = 1000, 300, 24
  local today = A.Market.DayOf(time())
  db.candles = { ["i:1"] = { [today - 800] = { o = 1, h = 1, l = 1, c = 1, n = 1 }, [today] = { o = 2, h = 2, l = 2, c = 2, n = 1 } } }
  P.Create("Small", "blank")
  db.profiles.Small.candleDays = 30 -- written by a build that still stored it per profile
  P.Switch("Small")
  eq(db.settings.candleDays, 1000, "switch: days kept carry over")
  eq(db.settings.candleWeeks, 300, "switch: weeks kept carry over")
  eq(db.settings.archiveMonths, 24, "switch: archive months carry over")
  A.Prices.PruneAll(db)
  eq(db.candles["i:1"][today - 800] ~= nil, true, "prune on the other profile keeps the old daily candle")
  P.Create("Twin", "copy")
  eq(db.profiles.Twin.candleDays, nil, "a copy does not store the shared settings")
  P.Switch("Default")
  eq(db.profiles.Small.candleDays, nil, "a stored profile does not keep the shared settings")
  A.Settings.Reset(db.settings); A.Settings.Reset(db.settings, true)
  eq(db.settings.candleDays, 1000, "both resets keep the shared data settings (they trim shared candles)")

  -- ## Character key repairs reach every profile's ignored characters
  local repaired = { settings = { ignoredChars = { ["Ann-PvE"] = true } }, sales = { { char = "Ann-PvE", house = "PvE-Alliance" } },
    profiles = { Other = { ignoredChars = { ["Ann-PvE"] = true } }, Plain = { skin = "stone" } } }
  DB.MigrateRuleset(repaired)
  eq(repaired.profiles.Other.ignoredChars["Ann-Normal"], true, "ruleset: a stored profile's ignored key is renamed")
  eq(repaired.profiles.Other.ignoredChars["Ann-PvE"], nil, "ruleset: the old key is gone from the stored profile")
  eq(DB.MigrateRuleset(repaired), 0, "ruleset: second run changes nothing")
  repaired = { settings = {}, sales = { { char = "Aldric Stonehand-Normal-Alliance" } },
    profiles = { Other = { ignoredChars = { ["Aldric-Stonehand"] = true } } } }
  DB.RepairKeys(repaired)
  eq(repaired.profiles.Other.ignoredChars["Aldric Stonehand-Normal-Alliance"], true, "repair: a stored profile's ignored key is fixed")
  eq(repaired.profiles.Other.ignoredChars["Aldric-Stonehand"], nil, "repair: the bad key is gone from the stored profile")
  repaired = { settings = {}, sales = { { char = "Aldric Stonehand-Normal-Alliance" } },
    reputation = { ["Aldric-Stonehand"] = { [576] = 6, [609] = 5 }, ["Aldric Stonehand-Normal-Alliance"] = { [576] = 5 } } }
  DB.RepairKeys(repaired)
  eq(repaired.reputation["Aldric-Stonehand"], nil, "repair: the bad reputation key is gone")
  eq(repaired.reputation["Aldric Stonehand-Normal-Alliance"][576], 6, "repair: the reputation keeps the higher standing")
  eq(repaired.reputation["Aldric Stonehand-Normal-Alliance"][609], 5, "repair: the other standings move over")

  -- ## Save v4: the setup flag, and the data paths keep the profiles
  fresh()
  eq(AHLEDGER_DB.version, DB.VERSION, "fresh save is the current version")
  eq(AHLEDGER_DB.settings.setupDone, nil, "fresh save: setup not done")

  fresh()
  AHLEDGER_DB = { version = 3, nextId = 2, settings = { skin = "stone" }, sales = { sale(1) }, purchases = {}, failures = {}, postings = {},
    profiles = { Old = { defaultTab = "desk" } } }
  local v3count = DB.Counts(AHLEDGER_DB).total
  DB.Init()
  db = AHLEDGER_DB
  eq(db.settings.setupDone, true, "v3 save: marked as set up")
  eq(DB.Counts(db).total, v3count, "v3 save: records kept")
  eq(db.profiles.Old.defaultTab, "ledger", "a stored profile is migrated at login")
  eq(db.profiles.Old.setupDone, nil, "a stored profile keeps its own setup flag")

  fresh()
  db = AHLEDGER_DB
  db.sales[1], db.nextId = sale(1), 2
  DB.Safety("before profiles") -- a backup without profiles
  local plain = A.Export.Build(db, NOW)
  P.Create("Keep", "copy")
  P.Switch("Keep")
  local function kept(label)
    eq(AHLEDGER_DB.profile, "Keep", label .. ": active profile kept")
    eq(type(AHLEDGER_DB.profiles) == "table" and AHLEDGER_DB.profiles.Default ~= nil, true, label .. ": stored profile kept")
  end
  eq(A.Export.Import(plain, "replace") ~= nil, true, "replace import ran")
  kept("replace import")
  DB.Restore("safety")
  kept("restore of a backup from before profiles")
  DB.EraseRecords()
  kept("erase records")
  AHLEDGER_DB.sales[1] = sale(1)
  DB.Safety("with profiles")
  P.Delete("Default")
  DB.Restore("safety")
  eq(AHLEDGER_DB.profiles.Default ~= nil, true, "restore brings back a profile deleted after the backup")
  DB.Reset()
  eq(next(AHLEDGER_DB.profiles or {}), nil, "erase everything drops the profiles")
  eq(P.Active(), "Default", "erase everything: back to Default")

  -- a backup taken on another profile: the restore makes its active profile active again, never both copies
  fresh()
  AHLEDGER_DB.sales[1], AHLEDGER_DB.nextId = sale(1), 2
  P.Create("B", "blank")
  DB.Safety("on Default")
  P.Switch("B")
  DB.Restore("safety")
  eq(P.Active(), "Default", "restore: the backup's active profile")
  eq(AHLEDGER_DB.profiles.B ~= nil and AHLEDGER_DB.profiles.Default == nil, true, "restore: the others stored, the active one not")

  -- reading the profiles (Settings, /fal profile) never creates db.profiles, so a backup with only Default stays a
  -- backup "without profiles" and its restore keeps the profiles made since
  fresh()
  AHLEDGER_DB.sales[1], AHLEDGER_DB.nextId = sale(1), 2
  P.List(); P.Switch("nope"); P.Delete("nope"); P.Rename("nope", "x")
  eq(AHLEDGER_DB.profiles, nil, "reading the profiles does not create the table")
  DB.Safety("only Default")
  P.Create("Later", "copy")
  DB.Restore("safety")
  eq(names(), "Default,Later", "restore of a backup with only Default keeps the profiles made since")
  P.Delete("Later")
  eq(AHLEDGER_DB.profiles, nil, "deleting the last stored profile drops the table")
  -- backups written while an empty table could still be saved
  fresh()
  AHLEDGER_DB.sales[1], AHLEDGER_DB.nextId = sale(1), 2
  AHLEDGER_DB.profiles = {}
  DB.Safety("empty profiles table")
  AHLEDGER_DB.profiles = nil
  P.Create("Later", "copy")
  DB.Restore("safety")
  eq(names(), "Default,Later", "restore of a backup with an empty profiles table keeps the profiles made since")

  -- ## /fal profile: list, create and switch (names match in any case)
  fresh()
  local said = {}
  local print0 = A.Print
  A.Print = function(s) said[#said + 1] = s end
  local function last() return said[#said] end
  A.SlashHandler("profile")
  eq(last(), "profiles: Default (active)", "/fal profile lists")
  A.SlashHandler("profile new Alt")
  eq(P.Active(), "Alt", "/fal profile new creates and switches")
  eq(last(), "profile Alt created and active", "/fal profile new says so")
  eq(AHLEDGER_DB.settings.setupDone, nil, "/fal profile new makes a blank profile")
  A.SlashHandler("profile")
  eq(last(), "profiles: Alt (active), Default", "/fal profile lists the active one first")
  A.SlashHandler("profile default")
  eq(P.Active(), "Default", "/fal profile <name> matches in any case")
  eq(last(), "profile Default active", "/fal profile <name> says so")
  A.SlashHandler("profile Nope")
  eq(P.Active(), "Default", "an unknown name does not switch")
  eq(said[#said - 1], "No profile named Nope.", "an unknown name says so")
  eq(last(), "profiles: Default (active), Alt", "an unknown name lists the profiles")
  A.SlashHandler("profile new alt")
  eq(P.Active(), "Default", "a taken name does not switch")
  eq(last():find("^/fal profile new <name>: ") ~= nil, true, "a taken name says why")
  A.Print = print0
end

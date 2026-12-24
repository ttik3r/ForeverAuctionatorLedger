-- Tests for the saved-data safety in Core/DB.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DB = A.DB
  local function load(tbl) AGB_DB = tbl; DB.Init() end
  local function seed(n)
    local t = { version = DB.VERSION, sales = {}, settings = { skin = "blizzard" }, candles = { ["1"] = { [1] = { c = 5 } } } }
    for i = 1, n do t.sales[i] = { id = i, t = NOW, qty = 1, gross = 100, char = "Ann-Realm", house = "Realm-Alliance" } end
    return t
  end

  -- a normal load writes meta and a previous-session backup without candles
  fresh()
  load(seed(3))
  eq(AGB_META.counts.total, 3, "meta counts after load")
  eq(AGB_BAK.prev.counts.total, 3, "prev backup counts")
  eq(AGB_BAK.prev.data.candles, nil, "backup leaves out candles")
  eq(AGB_BAK.prev.data.settings.skin, "blizzard", "backup keeps settings")
  eq(DB.blank, nil, "sane load is not blank")

  -- new install: empty db and no meta is not a blank load
  fresh()
  eq(DB.blank, nil, "fresh install not blank"); eq(DB.notice, nil, "fresh install no warning")
  eq(AGB_BAK, nil, "empty load makes no backup")

  -- blank load with a backup restores it and warns
  fresh(); load(seed(4))
  local meta, bak = AGB_META, AGB_BAK
  AGB_DB = nil -- client loaded nothing
  AGB_META, AGB_BAK = meta, bak
  DB.Init()
  eq(#AGB_DB.sales, 4, "blank load restored from backup")
  eq(AGB_DB.settings.skin, "blizzard", "settings restored")
  eq(DB.notice ~= nil, true, "blank load warns")
  eq(AGB_BAK.prev.counts.total, 4, "backup not overwritten by the empty table")
  eq(AGB_META.counts.total, 4, "meta counts after restore")

  -- blank load with no backup: warn, keep meta, refuse to save over it
  fresh(); load(seed(5))
  meta = AGB_META
  AGB_DB, AGB_BAK, AGB_META = nil, nil, meta
  DB.Init()
  eq(DB.blank, true, "blank without backup flagged"); eq(DB.notice ~= nil, true, "blank without backup warns")
  DB.SaveMeta()
  eq(AGB_META.counts.total, 5, "logout keeps meta while still blank")
  AGB_DB.sales[1] = { id = 1, t = NOW }
  DB.SaveMeta()
  eq(AGB_META.counts.total, 1, "meta updates once records exist again")
  eq(DB.blank, nil, "blank flag cleared")

  -- an empty load never replaces a backup that holds records
  fresh(); load(seed(2))
  AGB_META.counts.total = 0 -- meta says empty too: no restore, but the backup must stay
  AGB_DB = nil; DB.Init()
  eq(AGB_BAK.prev.counts.total, 2, "empty load keeps prev backup")

  -- logout event saves meta
  fresh(); load(seed(2)); AGB_DB.sales[3] = { id = 3, t = NOW }
  A.Events.Dispatch("PLAYER_LOGOUT")
  eq(AGB_META.counts.total, 3, "logout updates meta")

  -- safety copies before Reset and EraseRecords; meta then says empty so the next load is not blank
  fresh(); load(seed(3))
  DB.Reset()
  eq(AGB_BAK.safety.counts.total, 3, "safety copy before reset")
  eq(AGB_META.counts.total, 0, "meta empty after reset")
  eq(DB.BackupInfo().safety ~= nil, true, "safety listed")
  DB.Init()
  eq(DB.blank, nil, "reset then load is not a blank load")
  eq(AGB_BAK.safety.counts.total, 3, "safety copy survives next load")
  fresh(); load(seed(2))
  DB.EraseRecords()
  eq(AGB_BAK.safety.counts.total, 2, "safety copy before erase records")
  eq(AGB_BAK.safety.reason, "before erasing records", "safety reason")
  eq(AGB_DB.settings.skin, "blizzard", "erase keeps settings")

  -- restore from safety
  eq(DB.Restore("safety"), true, "restore returns true")
  eq(#AGB_DB.sales, 2, "restore from safety")
  fresh()
  eq(DB.Restore("prev"), false, "nothing to restore")

  -- restoring the previous backup keeps current candles and saves the current state as safety
  fresh(); load(seed(3))
  AGB_DB.candles["9"] = { [1] = { c = 1 } }
  AGB_DB.sales[4] = { id = 4, t = NOW }
  DB.Restore("prev")
  eq(#AGB_DB.sales, 3, "prev restore replaces records")
  eq(AGB_DB.candles["9"] ~= nil, true, "prev restore keeps candles")
  eq(AGB_BAK.safety.counts.total, 4, "current data saved as safety before restore")

  -- migration copy: an old-version save gets a safety copy; a current one does not
  fresh()
  local old = seed(2); old.version = 0
  load(old)
  eq(AGB_BAK.safety and AGB_BAK.safety.reason, "before migration", "safety before migration")
  eq(AGB_DB.version, DB.VERSION, "migrated")
  local migrationCopy = AGB_BAK.safety
  eq(migrationCopy.keepUntil, NOW + 7 * 86400, "the migration copy is kept for 7 days")
  AGB_DB = nil
  DB.Init()
  eq(AGB_BAK.safety, migrationCopy, "recovered blank load keeps the migration copy")
  DB.Init(); DB.Init()
  eq(AGB_BAK.safety, migrationCopy, "clean logins keep the migration copy within 7 days")
  AGB_DB.sales[#AGB_DB.sales + 1] = { id = DB.NextId(), t = NOW, qty = 1, gross = 7, char = "Ann-Realm", house = "Realm-Alliance" }
  AGB_DB.settings.skin = "terminal"
  DB.Init(); DB.Init()
  eq(AGB_BAK.safety, migrationCopy, "records and settings changing between logins do not drop it")
  eq(#AGB_BAK.prev.data.sales, 3, "prev rotates normally beside it")
  eq(#migrationCopy.data.sales, 2, "the migration copy still holds the pre-upgrade records")
  eq(migrationCopy.data.settings.skin, "blizzard", "and the pre-upgrade settings")
  eq(DB.Restore("safety"), true, "the migration copy is restorable at the third login")
  eq(#AGB_DB.sales, 2, "restore brings the pre-upgrade records back")
  local keepUntil, realTime = migrationCopy.keepUntil, time
  time = function() return keepUntil - 1 end -- the suite's clock is a captured value; move the client clock itself
  DB.Init()
  eq(AGB_BAK.safety ~= nil and AGB_BAK.safety.reason, "before migration", "still there the last second")
  time = function() return keepUntil end
  DB.Init()
  eq(AGB_BAK.safety, nil, "a login 7 days after the upgrade drops the migration copy")
  time = realTime
  eq(DB.Restore("prev"), true, "a usable previous copy remains")

  -- a reset, import or restore inside the week replaces the migration copy: that copy is newer and user-requested
  fresh(); old = seed(2); old.version = 0; load(old)
  DB.Reset()
  eq(AGB_BAK.safety.reason, "before reset", "a reset replaces the migration copy")
  eq(AGB_BAK.safety.keepUntil, nil, "and it has no expiry")
  fresh(); load(seed(2)); DB.Init()

  -- a "before migration" copy from a build before keepUntil (it has none) also goes 7 days after it was taken;
  -- a copy made for another reason has no expiry
  do
    local function legacyCopy(age, reason)
      fresh(); load(seed(2))
      AGB_BAK.safety = { t = time() - age, reason = reason, counts = DB.Counts(AGB_DB), data = AGB_BAK.prev.data }
      DB.Init()
      return AGB_BAK.safety
    end
    eq(legacyCopy(7 * 86400, "before migration"), nil, "a login drops a legacy migration copy 7 days old")
    eq(legacyCopy(7 * 86400 - 600, "before migration") ~= nil, true, "a younger legacy migration copy stays")
    eq(legacyCopy(30 * 86400, "before reset") ~= nil, true, "a legacy copy of another reason stays")
  end

  fresh(); load(seed(2)); DB.Init()

  -- A login only replaces the previous copy when a backed-up field changes, even at the same record count.
  local previous = AGB_BAK.prev
  DB.Init()
  eq(AGB_BAK.prev, previous, "unchanged login does not rotate prev")
  AGB_DB.sales[1].gross = 110
  DB.Init()
  eq(DB.BackupInfo().prev.data.sales[1].gross, 110, "login records in-place edits in prev")
  eq(previous.data.sales[1].gross, 100, "backups never alias live records")
  DB.Reset()
  eq(DB.BackupInfo().safety.reason, "before reset", "reset rotates safety independently of prev")
  eq(DB.BackupInfo().prev.data.sales[1].gross, 110, "reset keeps the previous login copy")

  -- Use a legacy save and instrument the real migration functions.
  local originals, runs = {}, {}
  for _, name in ipairs({ "RepairKeys", "MigrateRuleset", "MigrateAH", "CompactCandles" }) do
    originals[name] = DB[name]
    DB[name] = function(...)
      runs[name] = (runs[name] or 0) + 1
      return originals[name](...)
    end
  end
  old = seed(2)
  old.version = 1
  load(old)
  eq(runs.RepairKeys, 1, "legacy save runs key migration")
  eq(runs.MigrateRuleset, 1, "legacy save runs ruleset migration")
  eq(runs.MigrateAH, 1, "legacy save runs AH migration")
  eq(runs.CompactCandles, 2, "legacy save compacts both candle tables")
  runs = {}
  DB.Init()
  for name, migrate in pairs(originals) do
    eq(runs[name], nil, "second login skips " .. name)
    DB[name] = migrate
  end

  -- an older build's save (downgrade, then upgrade again) runs every step again, whatever marks it carries
  old = seed(2)
  old.version = DB.VERSION - 1
  old.applied = { repairKeys = true, ruleset = true, ah = true, seenMail = true, repairKind = true }
  old.other = { { id = 1, kind = "vendor", source = "Repair", amount = -5, t = NOW, char = "Ann-Realm" } }
  load(old)
  eq(AGB_DB.other[1].kind, "repair", "an older save's marks are ignored: the steps run again")

  -- a good key learned after the first login lets the repairs fix keys written before it (Name-Unknown)
  do
    local oName, oRealm, oFull = UnitName, GetRealmName, UnitFullName
    fresh()
    UnitName = function() return "Ann" end
    GetRealmName = function() return "" end
    UnitFullName = nil
    A.Util.ResetCharCache()
    local bad = A.Util.Char()
    eq(bad, "Ann-Unknown", "client without a realm gives an Unknown key")
    AGB_DB.sales[1] = { id = DB.NextId(), t = NOW, qty = 1, gross = 5, char = bad, house = "Unknown-Alliance" }
    DB.Init()
    GetRealmName = function() return "Realm" end
    A.Util.ResetCharCache()
    local good = A.Util.Char()
    eq(good, "Ann-Realm", "the realm arrives")
    AGB_DB.sales[2] = { id = DB.NextId(), t = NOW, qty = 1, gross = 6, char = good, house = "Realm-Alliance" }
    DB.Init(); DB.Init()
    eq(AGB_DB.sales[1].char, "Ann-Realm", "a key learned after the first login repairs the earlier Unknown key")
    UnitName, GetRealmName, UnitFullName = oName, oRealm, oFull
    A.Util.ResetCharCache()
  end

  -- an import string's other rows get the repair-kind step at the next login
  do
    local X = A.Export
    fresh()
    AGB_DB.other[1] = { id = DB.NextId(), t = NOW - 30, char = "Ann-Realm", kind = "vendor", source = "Repair", amount = -5 }
    local str = X.Build(AGB_DB, NOW)
    fresh()
    DB.Init() -- marks every step
    local res = X.Import(str, "merge")
    eq(res and res.added and res.added.other, 1, "the merge adds the other row")
    DB.Init()
    eq(AGB_DB.other[1].kind, "repair", "a merged old repair row is repaired at the next login")
  end

  -- restoring a copy never lets live edits reach the backups, including a migration copy that shares prev's data
  do
    local function untouched(label)
      local info = DB.BackupInfo()
      for _, which in ipairs({ "prev", "safety" }) do
        local e = info[which]
        if e then
          eq(e.data.sales[1].gross, 100, label .. ": " .. which .. " sales")
          eq(e.data.settings.skin, "blizzard", label .. ": " .. which .. " settings")
        end
      end
    end
    fresh(); load(seed(3)); DB.Init()
    DB.Restore("prev")
    AGB_DB.sales[1].gross, AGB_DB.settings.skin = 999, "terminal"
    untouched("restore prev")
    old = seed(3); old.version = 1
    fresh(); load(old)
    eq(AGB_BAK.safety.data, AGB_BAK.prev.data, "the migration copy shares prev's data")
    DB.Restore("safety")
    AGB_DB.sales[1].gross, AGB_DB.settings.skin = 999, "terminal"
    untouched("restore safety")
  end

  -- a login that changed only the records carries settings over unchanged, yet never as the live table
  fresh(); load(seed(2)); DB.Init()
  AGB_DB.sales[#AGB_DB.sales + 1] = { id = DB.NextId(), t = NOW, qty = 1, gross = 7, char = "Ann-Realm", house = "Realm-Alliance" }
  DB.Init()
  eq(#AGB_BAK.prev.data.sales, 3, "the records-only login is backed up")
  eq(AGB_BAK.prev.data.settings == AGB_DB.settings, false, "the backup's settings are not the live table")
  AGB_DB.settings.skin = "terminal"
  eq(AGB_BAK.prev.data.settings.skin, "blizzard", "live settings edits never reach the backup")

  local oldAuctionator = Auctionator
  local keys = {}
  for i = 1, 1000 do keys[tostring(i)] = {} end
  Auctionator = { Database = { db = keys } }
  if DB.RecordAllWarning then
    eq(DB.RecordAllWarning():find("0.04 MB per day for 1000 Auctionator items", 1, true) ~= nil, true, "warning scales to the local price list")
  end
  Auctionator = nil
  local warning = DB.RecordAllWarning and DB.RecordAllWarning() or ""
  eq(warning:find("2.39 MB per day for 58525 Auctionator items", 1, true) ~= nil, true, "warning shows the measured example without a price list")
  eq(A.Prices.CandleDays(), 365, "default candle retention is still a year")
  Auctionator = oldAuctionator

  fresh(); load(seed(2))
  eq(AGB_BAK.safety, nil, "no migration copy for current version")
  load(AGB_DB) -- idempotent reload
  eq(#AGB_DB.sales, 2, "reload idempotent")

  -- slash command: needs confirm
  fresh(); load(seed(3))
  local oldPrint, message = A.Print
  A.Print = function(text) message = text end
  A.SlashHandler("reset")
  eq(message:find("price history, inventory", 1, true) ~= nil, true, "reset prompt names data that is lost")
  eq(message:find("get a safety copy", 1, true) ~= nil, true, "reset prompt promises a safety copy when there are records")
  A.SlashHandler("reset confirm")
  eq(message:find("safety copy can restore", 1, true) ~= nil, true, "reset names the safety copy when one was made")
  eq(next(AGB_DB.candles), nil, "reset clears candles")
  A.SlashHandler("restore safety")
  eq(#AGB_DB.sales, 0, "restore needs confirm")
  A.SlashHandler("restore safety confirm")
  eq(#AGB_DB.sales, 3, "restore safety confirm")
  fresh()
  A.SlashHandler("reset")
  eq(message:find("no safety copy is made", 1, true) ~= nil and message:find("get a safety copy", 1, true) == nil, true,
    "reset prompt promises no safety copy without records")
  A.SlashHandler("reset confirm")
  eq(message:find("no safety copy", 1, true) ~= nil, true, "reset of an empty save says no safety copy was made")
  eq(DB.Reset(), false, "Reset returns false without records")
  load(seed(1))
  eq(DB.Reset(), true, "Reset returns true with a safety copy")
  A.Print = oldPrint
end

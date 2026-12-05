-- Tests for the saved-data safety in Core/DB.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DB = A.DB
  local function load(tbl) AHLEDGER_DB = tbl; DB.Init() end
  local function seed(n)
    local t = { version = DB.VERSION, sales = {}, settings = { skin = "blizzard" }, candles = { ["1"] = { [1] = { c = 5 } } } }
    for i = 1, n do t.sales[i] = { id = i, t = NOW, qty = 1, gross = 100, char = "Ann-Realm", house = "Realm-Alliance" } end
    return t
  end

  -- a normal load writes meta and a previous-session backup without candles
  fresh()
  load(seed(3))
  eq(AHLEDGER_META.counts.total, 3, "meta counts after load")
  eq(AHLEDGER_BAK.prev.counts.total, 3, "prev backup counts")
  eq(AHLEDGER_BAK.prev.data.candles, nil, "backup leaves out candles")
  eq(AHLEDGER_BAK.prev.data.settings.skin, "blizzard", "backup keeps settings")
  eq(DB.blank, nil, "sane load is not blank")

  -- new install: empty db and no meta is not a blank load
  fresh()
  eq(DB.blank, nil, "fresh install not blank"); eq(DB.notice, nil, "fresh install no warning")
  eq(AHLEDGER_BAK, nil, "empty load makes no backup")

  -- blank load with a backup restores it and warns
  fresh(); load(seed(4))
  local meta, bak = AHLEDGER_META, AHLEDGER_BAK
  AHLEDGER_DB = nil -- client loaded nothing
  AHLEDGER_META, AHLEDGER_BAK = meta, bak
  DB.Init()
  eq(#AHLEDGER_DB.sales, 4, "blank load restored from backup")
  eq(AHLEDGER_DB.settings.skin, "blizzard", "settings restored")
  eq(DB.notice ~= nil, true, "blank load warns")
  eq(AHLEDGER_BAK.prev.counts.total, 4, "backup not overwritten by the empty table")
  eq(AHLEDGER_META.counts.total, 4, "meta counts after restore")

  -- blank load with no backup: warn, keep meta, refuse to save over it
  fresh(); load(seed(5))
  meta = AHLEDGER_META
  AHLEDGER_DB, AHLEDGER_BAK, AHLEDGER_META = nil, nil, meta
  DB.Init()
  eq(DB.blank, true, "blank without backup flagged"); eq(DB.notice ~= nil, true, "blank without backup warns")
  DB.SaveMeta()
  eq(AHLEDGER_META.counts.total, 5, "logout keeps meta while still blank")
  AHLEDGER_DB.sales[1] = { id = 1, t = NOW }
  DB.SaveMeta()
  eq(AHLEDGER_META.counts.total, 1, "meta updates once records exist again")
  eq(DB.blank, nil, "blank flag cleared")

  -- an empty load never replaces a backup that holds records
  fresh(); load(seed(2))
  AHLEDGER_META.counts.total = 0 -- meta says empty too: no restore, but the backup must stay
  AHLEDGER_DB = nil; DB.Init()
  eq(AHLEDGER_BAK.prev.counts.total, 2, "empty load keeps prev backup")

  -- logout event saves meta
  fresh(); load(seed(2)); AHLEDGER_DB.sales[3] = { id = 3, t = NOW }
  A.Events.Dispatch("PLAYER_LOGOUT")
  eq(AHLEDGER_META.counts.total, 3, "logout updates meta")

  -- safety copies before Reset and EraseRecords; meta then says empty so the next load is not blank
  fresh(); load(seed(3))
  DB.Reset()
  eq(AHLEDGER_BAK.safety.counts.total, 3, "safety copy before reset")
  eq(AHLEDGER_META.counts.total, 0, "meta empty after reset")
  eq(DB.BackupInfo().safety ~= nil, true, "safety listed")
  DB.Init()
  eq(DB.blank, nil, "reset then load is not a blank load")
  eq(AHLEDGER_BAK.safety.counts.total, 3, "safety copy survives next load")
  fresh(); load(seed(2))
  DB.EraseRecords()
  eq(AHLEDGER_BAK.safety.counts.total, 2, "safety copy before erase records")
  eq(AHLEDGER_BAK.safety.reason, "before erasing records", "safety reason")
  eq(AHLEDGER_DB.settings.skin, "blizzard", "erase keeps settings")

  -- restore from safety
  eq(DB.Restore("safety"), true, "restore returns true")
  eq(#AHLEDGER_DB.sales, 2, "restore from safety")
  fresh()
  eq(DB.Restore("prev"), false, "nothing to restore")

  -- restoring the previous backup keeps current candles and saves the current state as safety
  fresh(); load(seed(3))
  AHLEDGER_DB.candles["9"] = { [1] = { c = 1 } }
  AHLEDGER_DB.sales[4] = { id = 4, t = NOW }
  DB.Restore("prev")
  eq(#AHLEDGER_DB.sales, 3, "prev restore replaces records")
  eq(AHLEDGER_DB.candles["9"] ~= nil, true, "prev restore keeps candles")
  eq(AHLEDGER_BAK.safety.counts.total, 4, "current data saved as safety before restore")

  -- migration copy: an old-version save gets a safety copy; a current one does not
  fresh()
  local old = seed(2); old.version = 0
  load(old)
  eq(AHLEDGER_BAK.safety and AHLEDGER_BAK.safety.reason, "before migration", "safety before migration")
  eq(AHLEDGER_DB.version, DB.VERSION, "migrated")
  local migrationCopy = AHLEDGER_BAK.safety
  AHLEDGER_DB = nil
  DB.Init()
  eq(AHLEDGER_BAK.safety, migrationCopy, "recovered blank load keeps the migration copy")
  DB.Init()
  eq(AHLEDGER_BAK.safety, nil, "the next clean login discards the migration copy")
  eq(DB.Restore("prev"), true, "a clean login keeps a usable previous copy")

  -- A login only replaces the previous copy when a backed-up field changes, even at the same record count.
  local previous = AHLEDGER_BAK.prev
  DB.Init()
  eq(AHLEDGER_BAK.prev, previous, "unchanged login does not rotate prev")
  AHLEDGER_DB.sales[1].gross = 110
  DB.Init()
  eq(DB.BackupInfo().prev.data.sales[1].gross, 110, "login records in-place edits in prev")
  eq(previous.data.sales[1].gross, 100, "backups never alias live records")
  DB.Reset()
  eq(DB.BackupInfo().safety.reason, "before reset", "reset rotates safety independently of prev")
  eq(DB.BackupInfo().prev.data.sales[1].gross, 110, "reset keeps the previous login copy")

  -- Use a legacy save and instrument the real migration functions.
  local originals, runs = {}, {}
  for _, name in ipairs({ "MigrateSettings", "RepairKeys", "MigrateRuleset", "MigrateAH", "CompactCandles" }) do
    originals[name] = DB[name]
    DB[name] = function(...)
      runs[name] = (runs[name] or 0) + 1
      return originals[name](...)
    end
  end
  old = seed(2)
  old.version = 1
  load(old)
  eq(runs.MigrateSettings, 1, "legacy save migrates settings")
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
  eq(AHLEDGER_BAK.safety, nil, "no migration copy for current version")
  load(AHLEDGER_DB) -- idempotent reload
  eq(#AHLEDGER_DB.sales, 2, "reload idempotent")

  -- slash command: needs confirm
  fresh(); load(seed(3))
  local oldPrint, message = A.Print
  A.Print = function(text) message = text end
  A.SlashHandler("reset")
  eq(message:find("price history, inventory", 1, true) ~= nil, true, "reset prompt names data that is lost")
  A.SlashHandler("reset confirm")
  eq(next(AHLEDGER_DB.candles), nil, "reset clears candles")
  A.SlashHandler("restore safety")
  eq(#AHLEDGER_DB.sales, 0, "restore needs confirm")
  A.SlashHandler("restore safety confirm")
  eq(#AHLEDGER_DB.sales, 3, "restore safety confirm")
  A.Print = oldPrint
end

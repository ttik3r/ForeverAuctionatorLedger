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
  eq(migrationCopy.keepUntil, NOW + 7 * 86400, "the migration copy is kept for 7 days")
  AHLEDGER_DB = nil
  DB.Init()
  eq(AHLEDGER_BAK.safety, migrationCopy, "recovered blank load keeps the migration copy")
  DB.Init(); DB.Init()
  eq(AHLEDGER_BAK.safety, migrationCopy, "clean logins keep the migration copy within 7 days")
  AHLEDGER_DB.sales[#AHLEDGER_DB.sales + 1] = { id = DB.NextId(), t = NOW, qty = 1, gross = 7, char = "Ann-Realm", house = "Realm-Alliance" }
  AHLEDGER_DB.settings.skin = "terminal"
  DB.Init(); DB.Init()
  eq(AHLEDGER_BAK.safety, migrationCopy, "records and settings changing between logins do not drop it")
  eq(#AHLEDGER_BAK.prev.data.sales, 3, "prev rotates normally beside it")
  eq(#migrationCopy.data.sales, 2, "the migration copy still holds the pre-upgrade records")
  eq(migrationCopy.data.settings.skin, "blizzard", "and the pre-upgrade settings")
  eq(DB.Restore("safety"), true, "the migration copy is restorable at the third login")
  eq(#AHLEDGER_DB.sales, 2, "restore brings the pre-upgrade records back")
  local keepUntil, realTime = migrationCopy.keepUntil, time
  time = function() return keepUntil - 1 end -- the suite's clock is a captured value; move the client clock itself
  DB.Init()
  eq(AHLEDGER_BAK.safety ~= nil and AHLEDGER_BAK.safety.reason, "before migration", "still there the last second")
  time = function() return keepUntil end
  DB.Init()
  eq(AHLEDGER_BAK.safety, nil, "a login 7 days after the upgrade drops the migration copy")
  time = realTime
  eq(DB.Restore("prev"), true, "a usable previous copy remains")

  -- a reset, import or restore inside the week replaces the migration copy: that copy is newer and user-requested
  fresh(); old = seed(2); old.version = 0; load(old)
  DB.Reset()
  eq(AHLEDGER_BAK.safety.reason, "before reset", "a reset replaces the migration copy")
  eq(AHLEDGER_BAK.safety.keepUntil, nil, "and it has no expiry")
  fresh(); load(seed(2)); DB.Init()

  -- a "before migration" copy from a build before keepUntil (it has none) also goes 7 days after it was taken;
  -- a copy made for another reason has no expiry
  do
    local function legacyCopy(age, reason)
      fresh(); load(seed(2))
      AHLEDGER_BAK.safety = { t = time() - age, reason = reason, counts = DB.Counts(AHLEDGER_DB), data = AHLEDGER_BAK.prev.data }
      DB.Init()
      return AHLEDGER_BAK.safety
    end
    eq(legacyCopy(7 * 86400, "before migration"), nil, "a login drops a legacy migration copy 7 days old")
    eq(legacyCopy(7 * 86400 - 600, "before migration") ~= nil, true, "a younger legacy migration copy stays")
    eq(legacyCopy(30 * 86400, "before reset") ~= nil, true, "a legacy copy of another reason stays")
  end

  fresh(); load(seed(2)); DB.Init()

  -- A login only replaces the previous copy when a backed-up field changes, even at the same record count.
  local previous = AHLEDGER_BAK.prev
  DB.Init()
  eq(AHLEDGER_BAK.prev, previous, "unchanged login does not rotate prev")
  AHLEDGER_DB.sales[1].gross = 110; A.Data.Changed() -- an in-place edit, as a recorder makes it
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
  eq(AHLEDGER_DB.other[1].kind, "repair", "an older save's marks are ignored: the steps run again")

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
    AHLEDGER_DB.sales[1] = { id = DB.NextId(), t = NOW, qty = 1, gross = 5, char = bad, house = "Unknown-Alliance" }
    DB.Init()
    GetRealmName = function() return "Realm" end
    A.Util.ResetCharCache()
    local good = A.Util.Char()
    eq(good, "Ann-Realm", "the realm arrives")
    AHLEDGER_DB.sales[2] = { id = DB.NextId(), t = NOW, qty = 1, gross = 6, char = good, house = "Realm-Alliance" }
    DB.Init(); DB.Init()
    eq(AHLEDGER_DB.sales[1].char, "Ann-Realm", "a key learned after the first login repairs the earlier Unknown key")
    UnitName, GetRealmName, UnitFullName = oName, oRealm, oFull
    A.Util.ResetCharCache()
  end

  -- an import string's other rows get the repair-kind step at the next login
  do
    local X = A.Export
    fresh()
    AHLEDGER_DB.other[1] = { id = DB.NextId(), t = NOW - 30, char = "Ann-Realm", kind = "vendor", source = "Repair", amount = -5 }
    local str = X.Build(AHLEDGER_DB, NOW)
    fresh()
    DB.Init() -- marks every step
    local res = X.Import(str, "merge")
    eq(res and res.added and res.added.other, 1, "the merge adds the other row")
    DB.Init()
    eq(AHLEDGER_DB.other[1].kind, "repair", "a merged old repair row is repaired at the next login")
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
    AHLEDGER_DB.sales[1].gross, AHLEDGER_DB.settings.skin = 999, "terminal"
    untouched("restore prev")
    old = seed(3); old.version = 1
    fresh(); load(old)
    eq(AHLEDGER_BAK.safety.data, AHLEDGER_BAK.prev.data, "the migration copy shares prev's data")
    DB.Restore("safety")
    AHLEDGER_DB.sales[1].gross, AHLEDGER_DB.settings.skin = 999, "terminal"
    untouched("restore safety")
  end

  -- a login that changed only the records carries settings over unchanged, yet never as the live table
  fresh(); load(seed(2)); DB.Init()
  AHLEDGER_DB.sales[#AHLEDGER_DB.sales + 1] = { id = DB.NextId(), t = NOW, qty = 1, gross = 7, char = "Ann-Realm", house = "Realm-Alliance" }
  DB.Init()
  eq(#AHLEDGER_BAK.prev.data.sales, 3, "the records-only login is backed up")
  eq(AHLEDGER_BAK.prev.data.settings == AHLEDGER_DB.settings, false, "the backup's settings are not the live table")
  AHLEDGER_DB.settings.skin = "terminal"
  eq(AHLEDGER_BAK.prev.data.settings.skin, "blizzard", "live settings edits never reach the backup")

  -- a login backs up what the recorders changed since the last one: a new posting, its state and its cancel fee
  -- (edits in place), a new sale, and loot moved into a month the archive already holds
  do
    fresh(); load(seed(2))
    local oldMoney, money = GetMoney, 100000
    GetMoney = function() return money end
    local p = A.Posting.Add({ itemID = 9, link = "|Hitem:9::|h[Bud]|h", qty = 2, unit = 10, duration = 1, deposit = 6 })
    DB.Init()
    local function backed() return DB.BackupInfo().prev.data.postings[p.id] end
    eq(backed() and backed().state, "pending", "a new posting reaches the login copy")
    A.Posting.OnCreated(888)
    DB.Init()
    eq(backed().state, "open", "a posting's state change reaches the login copy")
    A.Posting.OnCancel(888)
    money = 99800
    A.Posting.OnMoney()
    eq(p.cancelFee, 200, "the cancel fee is recorded")
    DB.Init()
    eq(backed().cancelFee, 200, "a cancel fee reaches the login copy")
    A.Match.RecordSale({ itemName = "Bud", qty = 1, gross = 20, cut = 1, t = NOW })
    DB.Init()
    eq(#DB.BackupInfo().prev.data.sales, 3, "a new sale reaches the login copy")
    GetMoney = oldMoney

    local db, old = AHLEDGER_DB, NOW - (A.Loot.KEEP_DAYS + 1) * 86400
    local month = date("%Y-%m", old)
    db.archive[month] = { sales = {}, purchases = {}, failures = {}, postings = {} }
    db.loot[1] = { t = old, char = "Ann-Realm", itemID = 2589, qty = 3, source = "mob" }
    A.Data.Changed()
    DB.Init()
    eq(A.Loot.Prune(db, NOW), 1, "the old loot moves to the archive")
    DB.Init()
    local arch = DB.BackupInfo().prev.data.archive[month]
    eq(arch.loot and #arch.loot, 1, "loot archived into an existing month reaches the login copy")
    eq(#DB.BackupInfo().prev.data.loot, 0, "and leaves the live loot list of the copy")
  end

  -- a session of a build that does not count edits (its logout writes the meta without them) gets a full compare
  do
    fresh(); load(seed(2))
    local p = A.Posting.Add({ itemID = 9, link = "|Hitem:9::|h[Bud]|h", qty = 2, unit = 10, duration = 1, deposit = 6 })
    DB.Init()
    p.state = "open" -- an in-place edit without A.Data.Changed
    AHLEDGER_META = { t = NOW, counts = DB.Counts(AHLEDGER_DB), version = DB.VERSION }
    DB.Init()
    eq(DB.BackupInfo().prev.data.postings[p.id].state, "open", "a login after another build's session compares in full")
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
  eq(message:find("get a safety copy", 1, true) ~= nil, true, "reset prompt promises a safety copy when there are records")
  A.SlashHandler("reset confirm")
  eq(message:find("safety copy can restore", 1, true) ~= nil, true, "reset names the safety copy when one was made")
  eq(next(AHLEDGER_DB.candles), nil, "reset clears candles")
  A.SlashHandler("restore safety")
  eq(#AHLEDGER_DB.sales, 0, "restore needs confirm")
  A.SlashHandler("restore safety confirm")
  eq(#AHLEDGER_DB.sales, 3, "restore safety confirm")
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

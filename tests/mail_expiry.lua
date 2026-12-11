-- Tests for Source/Recorder/MailExpiry.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local ME, DAY = A.MailExpiry, 86400
  local saved = { n = GetInboxNumItems, h = GetInboxHeaderInfo, print = A.Print }
  local box = {}
  GetInboxNumItems = function() return #box end
  -- GetInboxHeaderInfo: packageIcon, stationeryIcon, sender, subject, money, COD, daysLeft, itemCount, wasRead
  GetInboxHeaderInfo = function(i)
    local m = box[i]
    return nil, nil, m.sender, m.subject, m.money, 0, m.daysLeft, m.items, false
  end
  local printed = {}
  A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
  local function warn(now) printed = {}; return ME.Warn(now) end

  -- ## Items vs gold-only vs plain text: plain mail is not stored
  fresh()
  local db = A.DB.Get()
  box = {
    { sender = "Tharok", subject = "Herbs", money = 0, daysLeft = 1 + 4 / 24, items = 2 },
    { sender = "Auction House", subject = "Auction successful: Silk Cloth (17)", money = 5000, daysLeft = 2.5, items = nil },
    { sender = "Bob", subject = "hi there", money = 0, daysLeft = 0.5, items = nil },
  }
  ME.Snapshot("MAIL_INBOX_UPDATE")
  local snap = db.mailExpiry["Hero-Realm"]
  eq(snap and #snap.mails, 2, "items and gold mail stored, plain text ignored")
  eq(snap.mails[1].n, 2, "item count stored"); eq(snap.mails[1].m, nil, "no money on item mail")
  eq(snap.mails[1].x, NOW + DAY + 4 * 3600, "absolute expiry from daysLeft")
  eq(snap.mails[1].f, "Tharok", "sender stored"); eq(snap.mails[2].m, 5000, "gold stored")
  eq(snap.mails[2].n, nil, "gold-only mail has no items")
  -- FAL-380: a player's mail (canReply) with an AH subject is not AH mail
  local fake = ME.Entry("Griefer", "Auction successful: Silk Cloth (17)", 5000, 2.5, nil, NOW, true)
  eq(fake and fake.k, nil, "a player's mail with an AH subject has no AH kind")
  eq(ME.Entry("Auction House", "Auction successful: Silk Cloth (17)", 5000, 2.5, nil, NOW, false).k, "sold",
    "the AH's own mail keeps its kind")

  -- ## Within the window: one line, both kinds counted
  eq(warn(NOW), 1, "one character warned")
  eq(printed[1], "Hero has 2 mails with items or gold expiring, the first in 1d 4h.", "login line text")
  local due = ME.Due(db, NOW, 3)
  eq(due[1].items, 1, "one item mail due"); eq(due[1].gold, 1, "one gold-only mail due"); eq(due[1].money, 5000, "due money")

  -- ## Outside the window: only mail within N days counts
  eq(warn(NOW - 2 * DAY), 0, "two days earlier both mails are more than 3 days out")
  db.settings.mailExpiryDays = 1
  eq(warn(NOW), 0, "nothing within 1 day")
  db.settings.mailExpiryDays = 2
  eq(warn(NOW), 1, "item mail within 2 days")
  eq(printed[1], "Hero has 1 mail with items expiring in 1d 4h.", "single item mail line")
  db.settings.mailExpiryDays = nil

  -- ## Already expired: skipped
  eq(warn(NOW + 2 * DAY), 1, "item mail expired, gold mail still due")
  eq(printed[1], "Hero has 1 mail with gold expiring in 12h 0m.", "only the gold mail left")
  eq(warn(NOW + 3 * DAY), 0, "everything expired: no line")

  -- ## Module off: no line, no snapshot, and the stored snapshots go
  A.Modules.Set("mailexpiry", false)
  eq(warn(NOW), 0, "module off: nothing printed"); eq(#printed, 0, "module off: no chat line")
  eq(db.mailExpiry, nil, "module off: the stored snapshots are dropped")
  ME.Snapshot("MAIL_INBOX_UPDATE")
  eq(db.mailExpiry, nil, "module off: no snapshot is taken")
  A.Modules.Set("mailexpiry", true)
  ME.Snapshot("MAIL_INBOX_UPDATE")

  -- ## Snapshot replaced, not appended; other characters kept
  db.mailExpiry["Alt-Realm"] = { t = NOW - DAY, mails = { { n = 1, x = NOW + 3600 } } }
  db.mailExpiry["Far-Other"] = { t = NOW - DAY, mails = { { m = 100, x = NOW + 7200 } } }
  box = { { sender = "Tharok", subject = "Ore", money = 0, daysLeft = 0.25, items = 1 } }
  ME.Snapshot("MAIL_INBOX_UPDATE")
  snap = db.mailExpiry["Hero-Realm"]
  eq(#snap.mails, 1, "snapshot replaced on the next read"); eq(snap.mails[1].s, "Ore", "new mail in snapshot")
  eq(#db.mailExpiry["Alt-Realm"].mails, 1, "other character's snapshot untouched")
  eq(warn(NOW), 3, "one count per character")
  eq(#printed, 1, "one chat line for all characters")
  eq(printed[1], "Alt has 1 mail with items expiring in 1h 0m. Far-Other has 1 mail with gold expiring in 2h 0m. Hero has 1 mail with items expiring in 6h 0m.", "same realm: bare name, soonest first; other realm: full key")
  A.Query.SetIgnored(db.settings, "Alt-Realm", true)
  eq(warn(NOW), 2, "ignored character left out")
  db.settings.ignoredChars = nil

  -- ## Rows still loading leave the snapshot alone; an empty inbox clears it
  box = { { sender = nil, subject = RETRIEVING_DATA, money = 0, daysLeft = 30, items = 1 } }
  ME.Snapshot("MAIL_INBOX_UPDATE")
  eq(#db.mailExpiry["Hero-Realm"].mails, 1, "retrieving row: snapshot kept")
  box = { { sender = "Tharok", subject = "Ore", money = 0, daysLeft = nil, items = 1 } }
  ME.Snapshot("MAIL_INBOX_UPDATE")
  eq(#db.mailExpiry["Hero-Realm"].mails, 1, "nil daysLeft: snapshot kept")
  box = {}
  ME.Snapshot("MAIL_SHOW")
  eq(db.mailExpiry["Hero-Realm"] ~= nil, true, "empty inbox at MAIL_SHOW (not loaded yet) keeps the snapshot")
  ME.Snapshot("MAIL_INBOX_UPDATE")
  eq(db.mailExpiry["Hero-Realm"], nil, "empty inbox after an update clears the snapshot")

  -- ## Long subjects are shortened
  box = { { sender = "Tharok", subject = string.rep("x", 60), money = 1, daysLeft = 5, items = nil } }
  ME.Snapshot("MAIL_INBOX_UPDATE")
  eq(db.mailExpiry["Hero-Realm"].mails[1].s, string.rep("x", 40) .. "...", "subject shortened")

  eq(ME.Left(59), "1m", "left under a minute"); eq(ME.Left(3 * DAY + 3600), "3d 1h", "left days")

  GetInboxNumItems, GetInboxHeaderInfo, A.Print = saved.n, saved.h, saved.print
end

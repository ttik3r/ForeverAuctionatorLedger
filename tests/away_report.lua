-- Tests for Source/Ledger/AwayReport.lua and the pending-invoice ETA (Recorder/Mail.lua, MailSummary.lua).
return function(A, eq, fresh, NOW)
  local AR, U, HOUR = A.AwayReport, A.Util, 3600
  local printed = {}
  local realPrint = A.Print
  A.Print = function(...) printed[#printed + 1] = table.concat({ ... }, " ") end
  local function enter(initial, reload) A.Events.Dispatch("PLAYER_ENTERING_WORLD", initial, reload) end
  local function login(reload)
    printed = {}; AR.Reset()
    if reload then enter(false, true) else enter(true, false) end
  end
  local me = U.Char()

  local function sold(m, x) return { k = "sold", i = "Silk Cloth", m = m, x = x or NOW + 86400 } end

  -- ## fresh save: silent, and the logout stamp is set
  fresh()
  local db = A.DB.Get()
  login(false)
  eq(#printed, 0, "empty: silent")
  eq(db.away[me], NOW, "login stamps the time")

  -- ## unclaimed sale mail: count and sum; other characters not counted; expired and non-sale mail left out
  db.mailExpiry[me] = { t = NOW, mails = { sold(10000), sold(2000), { k = "expired", i = "X", n = 1, x = NOW + 100 },
    sold(5000, NOW - 1) } }
  db.mailExpiry["Other-Realm"] = { t = NOW, mails = { sold(99999) } }
  login(false)
  eq(printed[1], "2 sales waiting in your mailbox: " .. U.Coins(12000) .. ".", "sales count and sum")

  -- ## ended postings: "ended", never "sold"
  db.mailExpiry[me] = nil
  db.mailExpiry["Other-Realm"] = nil
  db.away[me] = NOW - 10 * HOUR
  db.owned[me] = { t = NOW - 9 * HOUR, list = {
    { auctionID = 1, itemID = 1, qty = 1, timeLeftSeconds = 2 * HOUR },  -- ended 7h ago
    { auctionID = 2, itemID = 2, qty = 1, timeLeftSeconds = 5 * HOUR },  -- ended 4h ago
    { auctionID = 3, itemID = 3, qty = 1, timeLeftSeconds = 20 * HOUR }, -- still open
    { auctionID = 4, itemID = 4, qty = 1, timeLeftSeconds = 1 * HOUR, status = 1 }, -- sold: not an ended row
  } }
  db.owned["Other-Realm"] = { t = NOW - 9 * HOUR, list = { { auctionID = 9, itemID = 9, timeLeftSeconds = HOUR } } }
  login(false)
  eq(printed[1], "2 auctions ended while you were away (sold or expired). Open your mailbox to see.", "ended line")
  eq(printed[1]:find("sold") == printed[1]:find("%(sold or expired%)") + 1, true, "'sold' only inside the sold-or-expired note")

  -- ended before the last logout: not news again
  db.away[me] = NOW - 5 * HOUR
  login(false)
  eq(printed[1], "1 auction ended while you were away (sold or expired). Open your mailbox to see.", "only what ended since logout")

  -- ## both in one line
  db.away[me] = NOW - 10 * HOUR
  db.mailExpiry[me] = { t = NOW, mails = { sold(10000) } }
  login(false)
  eq(#printed, 1, "one line for both")
  eq(printed[1], "1 sale waiting in your mailbox: " .. U.Coins(10000) .. ". 2 auctions ended while you were away (sold or expired). That may include those sales.", "both parts")

  -- ## no owned snapshot: open postings after the logout
  db.owned[me] = nil
  db.mailExpiry[me] = nil
  db.away[me] = NOW - 10 * HOUR
  db.postings[1] = { id = 1, state = "open", char = me, t = NOW - 12 * HOUR, duration = 1, itemID = 5, qty = 1, unit = 10 } -- ends 10h ago
  db.postings[2] = { id = 2, state = "open", char = me, t = NOW - 9 * HOUR, duration = 1, itemID = 6, qty = 1, unit = 10 } -- ended 7h ago
  db.postings[3] = { id = 3, state = "open", char = "Other-Realm", t = NOW - 9 * HOUR, duration = 1, itemID = 6, qty = 1, unit = 10 }
  A.Data.Invalidate()
  eq(AR.Ended(db, me, NOW, NOW - 10 * HOUR), 1, "open postings: only this character's, ended since logout")

  -- ## no logout stamp (first login after the update): an old snapshot is not "away"
  db.owned[me] = { t = NOW - 5 * 86400, list = { { auctionID = 1, itemID = 1, timeLeftSeconds = HOUR } } }
  db.away[me] = nil
  eq(AR.Ended(db, me, NOW, nil), 0, "no stamp: no ended count")
  db.owned[me] = nil
  eq(AR.Ended(db, me, NOW, nil), 0, "no stamp, postings: no ended count")
  login(false)
  eq(#printed, 0, "no stamp: silent")
  eq(db.away[me], NOW, "no stamp: login stamps the time")

  -- ## reload: silent and the stamp is kept
  db.mailExpiry[me] = { t = NOW, mails = { sold(10000) } }
  db.away[me] = NOW - 10 * HOUR
  login(true)
  eq(#printed, 0, "reload is silent")
  eq(db.away[me], NOW, "reload only refreshes the stamp")

  -- ## zone changes after the login stay silent and keep the stamp fresh
  db.away[me] = NOW - 10 * HOUR
  login(false)
  eq(#printed, 1, "login prints")
  printed = {}
  db.away[me] = NOW - 5
  enter(false, false); enter(false, false)
  eq(#printed, 0, "zone changes are silent")
  eq(db.away[me], NOW, "a zone change refreshes the stamp")
  db.away[me] = 1; A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(db.away[me], NOW, "AH close refreshes the stamp")
  db.away[me] = 1; A.Events.Dispatch("MAIL_CLOSED")
  eq(db.away[me], NOW, "mailbox close refreshes the stamp")

  -- ## switched off: silent, and no stamp written
  A.Modules.Set("awayreport", false)
  db.away[me] = 7
  login(false)
  eq(#printed, 0, "module off is silent")
  eq(db.away[me], 7, "module off writes no stamp")
  A.Modules.Set("awayreport", true)

  -- ## pending seller invoice ETA is read, nothing guessed
  local inv = { "seller", "Silk Cloth", "Buyer", 1000, 1, 50, 50, 600, 14, 30, 1 }
  local ev = A.Mail.Classify({ subject = "Auction successful: Silk Cloth", invoice = inv })
  eq(ev.delay, 600, "moneyDelay read"); eq(ev.etaHour, 14, "etaHour read"); eq(ev.etaMin, 30, "etaMin read")
  ev = A.Mail.Classify({ subject = "Auction successful: Silk Cloth", invoice = { "seller", "Silk Cloth", "B", 1000, 1, 50, 50 } })
  eq(ev.delay, nil, "no delay field: none")
  ev = A.Mail.Classify({ subject = "Auction won: Silk Cloth", invoice = { "buyer", "Silk Cloth", "B", 1000, 1, 0, 0, 600 } })
  eq(ev.delay, nil, "buyer invoices carry no delay")

  A.MailSummary.Reset()
  eq(A.MailSummary.Summary().etaMin, nil, "no waiting invoice: no eta")
  A.MailSummary.NoteWaiting("old", 60); A.MailSummary.ClearWaiting()
  eq(A.MailSummary.Summary().etaMin, nil, "a new inbox read drops invoices no longer pending")
  A.MailSummary.NoteWaiting("a", 590); A.MailSummary.NoteWaiting("b", 1500)
  eq(A.MailSummary.Summary().etaMin, 10, "soonest delay in minutes, rounded up")
  A.MailSummary.NoteWaiting("c", 0)
  eq(A.MailSummary.Summary().etaMin, 10, "a zero delay is ignored")
  A.MailSummary.Reset()

  A.Print = realPrint
end

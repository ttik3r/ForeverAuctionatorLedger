-- Tests for AHL-48 capture upgrades. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local H = A.History
  local realHome = H.HomePrice
  local function market(v) H.HomePrice = function() return v end end
  local CHAR = "Hero-Realm-Alliance"

  -- ## mkt on postings and purchases
  fresh(); market(1234)
  A.Posting.Add({ itemID = 10, link = "|Hitem:10::|h[Rose]|h", qty = 5, unit = 900, duration = 2, deposit = 10 })
  local p = A.DB.Get().postings
  local first
  for _, v in pairs(p) do first = v end
  eq(first.mkt, 1234, "posting mkt from home price")
  eq(A.Posting.Add({ itemID = 10, qty = 1, unit = 1, mkt = 77 }).mkt, 77, "explicit mkt wins")
  market(nil)
  eq(A.Posting.Add({ itemID = 10, qty = 1, unit = 1 }).mkt, nil, "mkt nil when unknown")
  market(500)
  A.Events.Dispatch("ITEM_PURCHASED", 10)
  local pe = A.DB.Get().pendingPurchase
  eq(pe[#pe].mkt, 500, "purchase event keeps mkt")
  market(nil)

  -- ## purchase: itemID from the mail link, mkt from the event
  local inv = { "buyer", "Rose", "Bob", 100, 0, 0, 0, 0, 0, 0, 2 }
  local link = "|cff1eff00|Hitem:555::::|h[Rose]|h|r"
  eq(A.Mail.Classify({ subject = "Auction won: Rose", invoice = inv, link = link }).itemID, 555, "classify reads id from link")
  eq(A.Mail.Classify({ subject = "Auction won: Rose", invoice = inv }).itemID, nil, "no link no id")
  A.Mail.Handle({ subject = "Auction won: Rose", daysLeft = 30, invoice = inv, link = link }, {})
  local purs = A.DB.Get().purchases
  eq(purs[#purs].itemID, 555, "purchase itemID from link")
  eq(purs[#purs].mkt, nil, "no event for that id: mkt nil")
  A.DB.Get().pendingPurchase[1] = { t = NOW, event = "ITEM_PURCHASED", char = A.Util.Char(), itemID = 777, mkt = 321 }
  eq(A.Purchase.Record({ itemName = "X", qty = 1, price = 10, t = NOW, itemID = 777 }).mkt, 321, "purchase mkt from matching event")
  issecretvalue = function(v) return v == "SECRET" end
  eq(A.Mail.Classify({ subject = "Auction won: Rose", invoice = inv, link = "SECRET" }).itemID, nil, "secret link ignored")
  issecretvalue = nil

  -- ## itemID fallback
  fresh()
  local realID = A.Purchase.IDForName
  A.Purchase.IDForName = function(n) return n == "Fern" and 42 or nil end
  eq(A.Match.RecordSale({ itemName = "Fern", qty = 1, gross = 100, cut = 5, depositBack = 0, t = NOW }).itemID, 42, "sale itemID fallback")
  eq(A.Match.RecordFailure("expired", { itemName = "Fern", qty = 1, t = NOW }).itemID, 42, "failure itemID fallback")
  eq(A.Match.RecordFailure("expired", { itemName = "Nope", qty = 1, t = NOW }).itemID, nil, "unknown stays nil")
  A.Purchase.IDForName = realID

  -- ## endT / soldQty
  fresh()
  local post = A.Posting.Add({ itemID = 5, link = "|Hitem:5::|h[Herb]|h", qty = 10, unit = 10, duration = 1, deposit = 20 })
  post.state = "open"
  A.Match.RecordSale({ itemName = "Herb", qty = 4, gross = 40, cut = 2, depositBack = 8, t = NOW + 100 })
  eq(post.soldQty, 4, "soldQty partial"); eq(post.endT, nil, "open: no endT"); eq(post.state, "open", "still open")
  A.Match.RecordSale({ itemName = "Herb", qty = 6, gross = 60, cut = 3, depositBack = 12, t = NOW + 200 })
  eq(post.soldQty, 10, "soldQty total"); eq(post.endT, NOW + 200, "endT at last sale"); eq(post.state, "sold", "sold")
  local p2 = A.Posting.Add({ itemID = 6, link = "|Hitem:6::|h[Moss]|h", qty = 3, unit = 10, duration = 1, deposit = 6 })
  p2.state = "open"
  A.Match.RecordFailure("expired", { itemName = "Moss", qty = 3, t = NOW + 50 })
  eq(p2.endT, NOW + 50, "endT on expiry"); eq(p2.soldQty, nil, "no soldQty on expiry")
  local p3 = A.Posting.Add({ itemID = 7, link = "|Hitem:7::|h[Ash]|h", qty = 1, unit = 10, duration = 1, deposit = 6 })
  p3.state = "open"; p3.t = NOW - 40 * 86400
  A.Match.MarkLost(NOW)
  eq(p3.state, "lost", "lost"); eq(p3.endT, NOW - 40 * 86400 + 2 * 3600, "endT on lost")

  -- ## Q.Items groups by itemID
  fresh()
  local db = A.DB.Get()
  table.insert(db.sales, { itemName = "Twin", itemID = 1, qty = 1, gross = 10, cut = 0, t = NOW, char = CHAR })
  table.insert(db.sales, { itemName = "Twin", itemID = 2, qty = 2, gross = 30, cut = 0, t = NOW, char = CHAR })
  table.insert(db.sales, { itemName = "Solo", itemID = 3, qty = 1, gross = 5, cut = 0, t = NOW, char = CHAR })
  table.insert(db.failures, { itemName = "Solo", kind = "expired", qty = 4, t = NOW, char = CHAR })
  local rows = A.Query.Items(db, "all", nil, NOW, nil, "net", false)
  local byID = {}
  for _, r in ipairs(rows) do byID[r.itemID or 0] = r end
  eq(#rows, 2 + 1, "same-name different ids stay apart")
  eq(byID[1].soldQty, 1, "twin 1"); eq(byID[2].soldQty, 2, "twin 2")
  eq(byID[3].soldQty, 1, "solo sold"); eq(byID[3].expiredQty, 4, "name-only record joins its single id")
  table.insert(db.failures, { itemName = "Twin", kind = "expired", qty = 1, t = NOW, char = CHAR })
  eq(#A.Query.Items(db, "all", nil, NOW, nil, "net", false), 4, "ambiguous name-only record stays by name")

  -- ## cancel fee
  fresh()
  local money = 100000
  GetMoney = function() return money end
  local cp = A.Posting.Add({ itemID = 9, link = "|Hitem:9::|h[Bud]|h", qty = 2, unit = 1000, duration = 1, deposit = 6 })
  cp.state = "open"; cp.auctionID = 888
  A.Posting.OnCancel(888)
  money = 99800
  local v = A.Data.version
  A.Posting.OnMoney()
  eq(cp.cancelFee, 200, "cancel fee from money change")
  eq(A.Data.version > v, true, "the cancel fee refreshes the views")
  eq(A.Match.RecordFailure("cancelled", { itemName = "Bud", qty = 2, t = NOW }).fee, 200, "failure record carries the fee")
  local cp2 = A.Posting.Add({ itemID = 11, link = "|Hitem:11::|h[Leaf]|h", qty = 1, unit = 10, duration = 1 })
  cp2.state = "open"; cp2.auctionID = 889
  A.Posting.OnCancel(889); A.Posting.OnMoney()
  eq(cp2.cancelFee, nil, "no money change, no fee")
  eq(A.Match.RecordFailure("cancelled", { itemName = "Leaf", qty = 1, t = NOW }).fee, nil, "fee nil when unknown")
  eq(A.Match.RecordFailure("expired", { itemName = "Bud", qty = 1, t = NOW }).fee, nil, "no fee on expiry")
  -- AHL-162: two cancels before either fee lands each get their own fee, in order
  local realTime = time
  time = function() return NOW + 60 end -- the cancel above, which cost nothing, has expired
  local ca = A.Posting.Add({ itemID = 12, link = "|Hitem:12::|h[Root]|h", qty = 1, unit = 1000, duration = 1 })
  local cb = A.Posting.Add({ itemID = 13, link = "|Hitem:13::|h[Stem]|h", qty = 1, unit = 1000, duration = 1 })
  ca.state, ca.auctionID, cb.state, cb.auctionID = "open", 901, "open", 902
  money = 100000
  A.Posting.OnCancel(901); A.Posting.OnCancel(902)
  money = 99700; A.Posting.OnMoney()
  money = 99200; A.Posting.OnMoney()
  eq(ca.cancelFee, 300, "two cancels: first fee to the first cancel")
  eq(cb.cancelFee, 500, "two cancels: second fee to the second cancel")
  -- cancel, then repost: the repost's deposit is not a fee; a real fee after it still is
  local cc = A.Posting.Add({ itemID = 14, link = "|Hitem:14::|h[Twig]|h", qty = 1, unit = 1000, duration = 1 })
  cc.state, cc.auctionID = "open", 903
  A.Posting.OnCancel(903)
  A.Posting.Add({ itemID = 15, link = "|Hitem:15::|h[Bark]|h", qty = 1, unit = 10, duration = 1, deposit = 40 })
  money = 99160; A.Posting.OnMoney()
  eq(cc.cancelFee, nil, "repost after a cancel: its deposit is not a fee")
  money = 99010; A.Posting.OnMoney()
  eq(cc.cancelFee, 150, "repost after a cancel: the fee after it still counts")
  -- FAL-305: the money of a purchase made after a cancel is not its fee
  local cd = A.Posting.Add({ itemID = 16, link = "|Hitem:16::|h[Fern]|h", qty = 2, unit = 500, duration = 1 })
  cd.state, cd.auctionID = "open", 904
  A.DB.Get().pendingPurchase = {}
  money = 100000
  A.Posting.OnCancel(904)
  A.Purchase.BuyIntent() -- the confirm went out before the money moved; no purchase event yet
  money = 99700; A.Posting.OnMoney()
  eq(cd.cancelFee, nil, "a drop after a buy confirm is the purchase, not a fee")
  A.DB.Get().pendingPurchase[1] = { t = time(), event = "ITEM_PURCHASED", char = A.Util.Char(), itemID = 20 }
  money = 99400; A.Posting.OnMoney() -- the purchase event came first this time
  eq(cd.cancelFee, nil, "a drop beside a purchase event is the purchase, not a fee")
  A.DB.Get().pendingPurchase = {}
  time = function() return NOW + 600 end -- the buy window is over
  A.Posting.OnCancel(904)
  money = 99350; A.Posting.OnMoney()
  eq(cd.cancelFee, 50, "a real fee after the purchase still counts")
  -- FAL-380: the cancel mail closes the auction the player cancelled, not the oldest posting of the same stack, and
  -- its record carries that auction's fee
  time = function() return NOW + 1200 end
  local older = A.Posting.Add({ itemID = 17, link = "|Hitem:17::|h[Moss]|h", qty = 5, unit = 300, duration = 1 })
  local newer = A.Posting.Add({ itemID = 17, link = "|Hitem:17::|h[Moss]|h", qty = 5, unit = 300, duration = 1 })
  older.state, older.auctionID, newer.state, newer.auctionID = "open", 905, "open", 906
  money = 100000
  A.Posting.OnCancel(906)
  money = 99750; A.Posting.OnMoney()
  local moss = A.Match.RecordFailure("cancelled", { itemName = "Moss", itemID = 17, qty = 5, t = NOW + 1260 })
  eq(moss.postingId, newer.id, "a cancel mail closes the cancelled auction, not the older twin")
  eq(moss.fee, 250, "the cancel record carries the cancelled auction's fee")
  eq(older.state, "open", "the older twin stays open")
  -- two twins cancelled in a row, in the same second, the newer first: the mails close them in that order
  local c1 = A.Posting.Add({ itemID = 18, link = "|Hitem:18::|h[Clover]|h", qty = 5, unit = 300, duration = 1 })
  local c2 = A.Posting.Add({ itemID = 18, link = "|Hitem:18::|h[Clover]|h", qty = 5, unit = 300, duration = 1 })
  local c3 = A.Posting.Add({ itemID = 18, link = "|Hitem:18::|h[Clover]|h", qty = 5, unit = 300, duration = 1 })
  c1.state, c1.auctionID, c2.state, c2.auctionID, c3.state, c3.auctionID = "open", 907, "open", 908, "open", 909
  time = function() return NOW + 1300 end
  money = 100000
  A.Posting.OnCancel(909)
  money = 99750; A.Posting.OnMoney()
  A.Posting.OnCancel(907)
  money = 99650; A.Posting.OnMoney()
  local first = A.Match.RecordFailure("cancelled", { itemName = "Clover", itemID = 18, qty = 5, t = NOW + 1360 })
  local second = A.Match.RecordFailure("cancelled", { itemName = "Clover", itemID = 18, qty = 5, t = NOW + 1361 })
  eq(first.postingId, c3.id, "the first cancel mail closes the auction cancelled first")
  eq(first.fee, 250, "the first cancel mail carries the first cancel's fee")
  eq(second.postingId, c1.id, "the second cancel mail closes the auction cancelled second")
  eq(second.fee, 100, "the second cancel mail carries the second cancel's fee")
  eq(c2.state, "open", "the twin nobody cancelled stays open")

  -- the migration clears a fee that is a purchase's price, and the failure that copied it
  local mdb = { version = 0, settings = {},
    postings = { [7] = { cancelFee = 4000 }, [8] = { cancelFee = 4000 }, [9] = { cancelFee = 25 }, [10] = { cancelFee = 700 },
                 [11] = { cancelFee = 600 }, [12] = { cancelFee = 700 } },
    purchases = { { price = 4000, t = 1000 }, { price = 10, t = 2000 },
                  { price = 300, t = 3000, itemID = 5, char = "A" }, { price = 400, t = 3010, itemID = 5, char = "A" },
                  { price = 500, t = 4000, itemID = 5, char = "A" }, { price = 100, t = 4005, itemID = 5, char = "B" },
                  -- read out of time order: 200 came first, then the 300 + 400 run the fee took
                  { price = 400, t = 5110, itemID = 6, char = "A" }, { price = 200, t = 5050, itemID = 6, char = "A" },
                  { price = 300, t = 5100, itemID = 6, char = "A" } },
    failures = { { kind = "cancelled", fee = 4000, t = 1005, postingId = 7 },
                 { kind = "cancelled", fee = 4000, t = 90000, postingId = 8 },
                 { kind = "cancelled", fee = 25, t = 2005, postingId = 9 },
                 { kind = "cancelled", fee = 700, t = 3015, postingId = 10 },
                 { kind = "cancelled", fee = 600, t = 4010, postingId = 11 },
                 { kind = "cancelled", fee = 350, t = 3016 },
                 { kind = "cancelled", fee = 25, t = 1005 },
                 { kind = "cancelled", fee = 700, t = 5105, postingId = 12 },
                 { kind = "cancelled", fee = 600, t = 5105 } } }
  AHLEDGER_DB = mdb
  A.DB.Init()
  eq(AHLEDGER_DB.failures[1].fee, nil, "migration: fee equal to a purchase beside it is cleared")
  eq(AHLEDGER_DB.postings[7].cancelFee, nil, "migration: and the posting's copy")
  eq(AHLEDGER_DB.failures[2].fee, 4000, "migration: the same sum far from a purchase stays")
  eq(AHLEDGER_DB.postings[8].cancelFee, 4000, "migration: and its posting")
  eq(AHLEDGER_DB.failures[3].fee, 25, "migration: a fee next to a cheaper purchase stays")
  eq(AHLEDGER_DB.postings[9].cancelFee, 25, "migration: and its posting")
  eq(AHLEDGER_DB.failures[4].fee, nil, "migration: a fee that is the sum of two price tiers is cleared")
  eq(AHLEDGER_DB.postings[10].cancelFee, nil, "migration: and its posting")
  eq(AHLEDGER_DB.failures[5].fee, 600, "migration: a sum over two characters' purchases is no match")
  eq(AHLEDGER_DB.failures[6].fee, 350, "migration: a fee between two partial sums stays")
  eq(AHLEDGER_DB.failures[7].fee, 25, "migration: another fee stays")
  eq(AHLEDGER_DB.failures[8].fee, nil, "migration: a run that starts after an earlier purchase, read out of order, is cleared")
  eq(AHLEDGER_DB.postings[12].cancelFee, nil, "migration: and its posting")
  eq(AHLEDGER_DB.failures[9].fee, 600, "migration: a sum that skips a purchase (200 + 400) is no run")
  time = realTime
  GetMoney = nil

  -- ## duration check
  A.Util.ResetDebugLog()
  local dp = A.Posting.Add({ itemID = 12, link = "|Hitem:12::|h[Oak]|h", qty = 1, unit = 10, duration = 3 })
  dp.state = "open"; dp.auctionID = 900; dp.t = NOW
  eq(A.Posting.CheckDurations({ { auctionID = 900, timeLeftSeconds = 24 * 3600 - 60 } }, NOW), false, "matching duration is quiet")
  eq(#A.debugLog, 0, "no log on match")
  eq(A.Posting.CheckDurations({ { auctionID = 900, timeLeftSeconds = 12 * 3600 } }, NOW), true, "mismatch over 1 h")
  eq(#A.debugLog, 1, "mismatch logged")
  A.Posting.CheckDurations({ { auctionID = 900, timeLeftSeconds = 12 * 3600 } }, NOW)
  eq(#A.debugLog, 1, "logged once per session")
  eq(A.Posting.CheckDurations({ { auctionID = 900 } }, NOW), false, "no timeLeftSeconds ignored")

  H.HomePrice = realHome
end

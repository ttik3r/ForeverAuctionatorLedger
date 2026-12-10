-- FAL-306: a sale read from the mailbox days after it sold is dated no later than its auction's end.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DAY, H = 86400, 3600
  local saved = { n = GetInboxNumItems, h = GetInboxHeaderInfo, i = GetInboxInvoiceInfo }
  local box = {}
  GetInboxNumItems = function() return #box end
  GetInboxHeaderInfo = function(i) local m = box[i]; return nil, nil, "AH", m.subject, m.money, 0, m.daysLeft, false, m.wasRead end
  GetInboxInvoiceInfo = function(i) return unpack(box[i].invoice or {}, 1, 12) end
  local link = "|cff1eff00|Hitem:2452::::::::|h[Swiftthistle]|h|r"
  -- a 2 h posting (duration 1) made `ago` seconds before now
  local function post(ago, qty)
    local p = A.Posting.Add({ itemID = 2452, link = link, qty = qty or 1, unit = 100, duration = 1, deposit = 2 })
    A.Posting.OnCreated(p.id + 500)
    p.t = NOW - ago
    return p
  end
  local function soldMail(qty, daysLeft)
    return { subject = "Auction successful: Swiftthistle" .. (qty > 1 and (" (" .. qty .. ")") or ""), money = 95 * qty,
      daysLeft = daysLeft or 30, wasRead = true, invoice = { "seller", "Swiftthistle", "Bob", 100 * qty, qty, 0, 5 * qty, 0, 0, 0, qty, false } }
  end

  -- ## Mail read three days after a 2 h auction: the sale is dated at the auction's end
  fresh()
  local p = post(3 * DAY)
  box = { soldMail(1) }
  A.Mail.Scan()
  local db = A.DB.Get()
  local s = db.sales[1]
  eq(s and s.postingId, p.id, "late mail: linked to its posting")
  eq(s and s.t, p.t + 2 * H, "late mail: dated at the posting's end")
  eq(s and s.mailT, NOW, "late mail: the mail time kept apart")
  eq(p.endT, p.t + 2 * H, "late mail: the posting closed at its end")
  -- the time to sell and the sell chance's exposure read the moved time
  local x = A.SellChance.Exposure(p, A.SellChance.Outcomes(db.sales, db.failures), NOW)
  eq(x and x.unitDays, 2 * H / DAY, "late mail: exposure ends at the auction's end, not at the mail")
  -- a rescan of the same mail is the same mail (seen by its mail time)
  A.Mail.Scan()
  eq(#db.sales, 1, "late mail: rescan deduped")

  -- ## Mail inside the auction's run: the time stays the mail time
  fresh()
  p = post(H)
  box = { soldMail(1) }
  A.Mail.Scan()
  s = A.DB.Get().sales[1]
  eq(s and s.t, NOW, "mail during the run: mail time kept"); eq(s and s.mailT, nil, "mail during the run: no mailT")

  -- ## Posting without a known duration (import): nothing to clamp to
  fresh()
  p = post(3 * DAY); p.duration = nil
  box = { soldMail(1) }
  A.Mail.Scan()
  s = A.DB.Get().sales[1]
  eq(s and s.t, NOW, "no duration: mail time kept"); eq(p.endT, NOW, "no duration: posting closes at the mail")

  -- ## A moved sale goes in time order, before a later unlinked sale already recorded
  fresh()
  db = A.DB.Get()
  A.Match.RecordSale({ itemName = "Silk Cloth", qty = 1, gross = 100, cut = 5, depositBack = 0, t = NOW - DAY })
  p = post(3 * DAY)
  s = A.Match.RecordSale({ itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, depositBack = 0, t = NOW })
  eq(db.sales[1], s, "moved sale: inserted before the newer sale")
  eq(A.Query.SortByTime(db.sales), false, "moved sale: the list is still in time order")

  -- ## A provisional sale moved back is still upgraded by its invoice (matched by the mail time)
  fresh()
  db = A.DB.Get()
  post(3 * DAY)
  s = A.Match.RecordSale({ itemName = "Swiftthistle", qty = 1, gross = 95, cut = 0, depositBack = 0, t = NOW })
  s.provisional = true
  eq(A.Mail.Upgrade({ kind = "sale", itemName = "Swiftthistle", qty = 1, bid = 100, cut = 5, deposit = 0, who = "Bob" }, NOW), true,
    "provisional moved sale: upgraded by its invoice")
  eq(#db.sales, 1, "provisional moved sale: no second row"); eq(s.gross, 100, "provisional moved sale: invoice numbers")

  -- ## An import of the same sale (Journalator's mail time) is the native record, not a new sale
  fresh()
  db = A.DB.Get()
  post(3 * DAY)
  A.Match.RecordSale({ itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, depositBack = 0, t = NOW })
  local J = A.JImport
  local idx = J.NativeIndex(db)
  eq(J.ClaimNative(idx, "sale", "Swiftthistle", NOW + 60, 2 * H, function(n) return n.gross == 100 end, 31 * DAY), true,
    "import: Journalator's copy of a moved sale is matched to it")

  -- ## Migration: existing linked sales move back to their posting's end, live and archived, once
  fresh()
  db = A.DB.Get()
  local live = post(3 * DAY)
  live.state, live.remaining, live.soldQty, live.endT = "sold", 0, 1, NOW
  local inRun = post(H)
  inRun.state, inRun.remaining, inRun.endT = "sold", 0, NOW
  local newer = { itemName = "Silk Cloth", qty = 1, gross = 1, cut = 0, t = NOW - DAY, char = "Hero-Realm" }
  local late = { itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, t = NOW, postingId = live.id, char = "Hero-Realm" }
  local ok = { itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, t = NOW, postingId = inRun.id, char = "Hero-Realm" }
  db.sales = { newer, late, ok }
  local old = { id = 9001, t = NOW - 60 * DAY, duration = 3, state = "sold", endT = NOW - 50 * DAY, qty = 1 }
  local oldSale = { itemName = "Old", qty = 1, gross = 1, cut = 0, t = NOW - 50 * DAY, postingId = 9001 }
  db.archive = { ["2026-10"] = { postings = { [9001] = old }, sales = { oldSale }, purchases = {}, failures = {} } }
  db.applied.saleClamp = nil
  A.DB.Init()
  db = A.DB.Get()
  eq(late.t, live.t + 2 * H, "migration: late sale moved to the posting's end"); eq(late.mailT, NOW, "migration: mail time kept")
  eq(live.endT, live.t + 2 * H, "migration: posting closed at its end")
  eq(ok.t, NOW, "migration: a sale inside its run stays"); eq(ok.mailT, nil, "migration: no mailT on a sale inside its run")
  eq(oldSale.t, old.t + 24 * H, "migration: archived sale moved"); eq(old.endT, old.t + 24 * H, "migration: archived posting closed at its end")
  eq(db.sales[1], late, "migration: the list is put back in time order")
  eq(db.applied.saleClamp, true, "migration: marked done")
  late.t = NOW - 1 -- a second run does not touch a record again (the mark holds)
  A.DB.Init()
  eq(late.t, NOW - 1, "migration: runs once")

  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo = saved.n, saved.h, saved.i
  fresh()
end

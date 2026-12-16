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

  -- ## DB.Remigrate reruns every step: a moved sale keeps its first mail time
  fresh()
  p = post(3 * DAY)
  box = { soldMail(1) }
  A.Mail.Scan()
  s = A.DB.Get().sales[1]
  A.DB.Remigrate()
  A.DB.Init()
  eq(s.t, p.t + 2 * H, "remigrate: still at the posting's end"); eq(s.mailT, NOW, "remigrate: the mail time kept, not the end")
  eq(p.endT, p.t + 2 * H, "remigrate: posting still closed at its end")

  -- ## TSM import: its row of a moved 2 h sale (TSM's time is the mail time) is our sale, not a new one
  eq(A.TSMImport.Map("item,quantity,price,time\nSwiftthistle,1,100," .. (NOW + 60), "sale").stats.native, 1,
    "tsm: the row of a moved 2 h sale is claimed by its mail time")

  -- ## Relink: a sale it newly ties to a 2 h posting moves back to that posting's end
  fresh()
  db = A.DB.Get()
  p = post(3 * DAY)
  local silk = { itemName = "Silk Cloth", qty = 1, gross = 1, cut = 0, t = NOW - DAY, char = p.char }
  s = { itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, depositBack = 0, t = NOW, char = p.char }
  db.sales = { silk, s }
  eq(A.Query.SortByTime(db.sales), false, "relink: the list starts in time order (its sorted check is cached)")
  eq(A.Match.Relink(db), 1, "relink: the sale is linked")
  eq(s.postingId, p.id, "relink: to its posting"); eq(s.t, p.t + 2 * H, "relink: moved to the posting's end")
  eq(s.mailT, NOW, "relink: mail time kept"); eq(p.endT, p.t + 2 * H, "relink: posting closed at its end")
  eq(db.sales[1], s, "relink: the list is put back in time order")

  -- ## ClampSales on a list whose sorted check is cached: the moved sale still goes back in order
  fresh()
  db = A.DB.Get()
  p = post(3 * DAY)
  p.state, p.remaining, p.soldQty, p.endT = "sold", 0, 1, NOW
  silk = { itemName = "Silk Cloth", qty = 1, gross = 1, cut = 0, t = NOW - DAY, char = p.char }
  s = { itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, t = NOW, postingId = p.id, char = p.char }
  db.sales = { silk, s }
  eq(A.Query.SortByTime(db.sales), false, "clamp: the list starts in time order (its sorted check is cached)")
  A.Match.ClampSales(db)
  eq(s.t, p.t + 2 * H, "clamp: moved to the posting's end"); eq(db.sales[1], s, "clamp: the list is put back in time order")

  -- ## A sale no posting takes is not moved, even with a timed posting of the same item on another character
  fresh()
  db = A.DB.Get()
  p = post(3 * DAY)
  s = A.Match.RecordSale({ itemName = "Swiftthistle", qty = 1, gross = 100, cut = 5, depositBack = 0, t = NOW,
    char = "Alt-Realm" })
  eq(s.postingId, nil, "unlinked: another character's posting is not taken")
  eq(s.t, NOW, "unlinked: the mail time kept"); eq(s.mailT, nil, "unlinked: no mailT")
  eq(p.state, "open", "unlinked: the posting stays open"); eq(db.sales[#db.sales], s, "unlinked: appended last")

  -- ## Merge: an export from before the clamp and the clamped save hold the same records, either way round.
  -- The save also has an unlinked sale of the same item, character, numbers and mail time: no clamp moves it,
  -- and the merge still counts the two copies apart.
  local X = A.Export
  local function preClamp()
    fresh()
    local d = A.DB.Get()
    local q = post(3 * DAY)
    q.state, q.remaining, q.soldQty, q.endT = "sold", 0, 1, NOW
    local function sale(pid) return { id = A.DB.NextId(), itemName = "Swiftthistle", itemID = 2452, qty = 1, gross = 100,
      cut = 5, depositBack = 0, t = NOW, postingId = pid, char = q.char } end
    d.sales = { sale(q.id), sale(nil) }
    return d, q
  end
  local function records(d) return X.Serialize({ d.sales, d.postings, d.archive }) end
  local function merged(d, data, what)
    local inBefore, mineBefore = X.Serialize(data), records(d)
    local res = X.Merge(d, data)
    eq(res.total, 0, what .. ": nothing added"); eq(res.added.sales, nil, what .. ": no sale added")
    eq(res.added.postings, nil, what .. ": no posting added")
    eq(#d.sales, 2, what .. ": still two sales"); eq(X.Serialize(data), inBefore, what .. ": the import is untouched")
    eq(records(d), mineBefore, what .. ": the save is untouched")
  end
  -- an old export into the clamped save
  local q
  db, q = preClamp()
  local oldData = X.Parse((X.Build(db, NOW))).data
  local unlinked = db.sales[2]
  A.Match.ClampSales(db)
  eq(unlinked.t, NOW, "merge: the unlinked same-name sale is not moved"); eq(unlinked.mailT, nil, "merge: nor given a mail time")
  eq(db.sales[1].t, q.t + 2 * H, "merge: the linked sale is moved")
  merged(db, oldData, "old export into a clamped save")
  -- a clamped export into a save from before the clamp
  db, q = preClamp()
  local newData = X.Parse((X.Build(db, NOW))).data
  A.Match.ClampSales(newData)
  eq(newData.sales[1].mailT, NOW, "merge: the export is clamped")
  merged(db, newData, "clamped export into an old save")
  -- an export taken while a sale's money waited in the mail, into the save after it was taken (and the other way round)
  db, q = preClamp()
  db.sales[1].inMail = NOW
  local waitData = X.Parse((X.Build(db, NOW))).data
  db.sales[1].inMail, db.sales[1].takenT = nil, NOW + 600
  merged(db, waitData, "export from before the take into the save after it")
  local takenData = X.Parse((X.Build(db, NOW))).data
  db.sales[1].takenT, db.sales[1].inMail = nil, NOW
  merged(db, takenData, "export from after the take into the save before it")

  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo = saved.n, saved.h, saved.i
  fresh()
end

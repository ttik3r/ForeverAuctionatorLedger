-- Tests for linking sales and failures to their postings (FAL-304): the best fitting posting, imported postings,
-- the item id of a failure mail, and the relink migration. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local H, D = 3600, 86400
  local char = A.Util.Char()
  local M = A.Match

  local function post(extra)
    local p = { id = A.DB.NextId(), t = NOW - 30 * H, state = "open", char = char, house = "Realm-Alliance",
      itemName = "Linen Cloth", itemID = 2589, qty = 5, remaining = 5, unit = 100, deposit = 10, duration = 3 }
    for k, v in pairs(extra or {}) do p[k] = v end
    AHLEDGER_DB.postings[p.id] = p
    return p
  end
  -- a post from Journalator whose outcome nobody recorded
  local function imported(extra)
    local p = post({ state = "imported", remaining = 0, src = "journalator", qty = 4, unit = 30, deposit = 8 })
    p.duration = nil -- Journalator knows none
    for k, v in pairs(extra or {}) do p[k] = v end
    return p
  end
  local function sale(extra) -- a native sale that matched no posting
    local s = { id = A.DB.NextId(), t = NOW - 10 * H, itemName = "Linen Cloth", qty = 5, gross = 500, cut = 25,
      depositBack = 10, char = char, house = "Realm-Alliance" }
    for k, v in pairs(extra or {}) do s[k] = v end
    table.insert(AHLEDGER_DB.sales, s)
    return s
  end
  local function failure(extra) -- a native failure that matched no posting, just after its posting ran out
    local f = { id = A.DB.NextId(), t = NOW - 6 * H + 600, itemName = "Linen Cloth", qty = 5, kind = "expired",
      char = char, house = "Realm-Alliance" }
    for k, v in pairs(extra or {}) do f[k] = v end
    table.insert(AHLEDGER_DB.failures, f)
    return f
  end
  local function recordSale(qty, gross, t)
    return M.RecordSale({ itemName = "Linen Cloth", qty = qty, gross = gross, cut = 5, depositBack = 0, t = t or NOW, char = char })
  end
  local function recordFailure(kind, qty, extra)
    local info = { itemName = "Linen Cloth", qty = qty, t = NOW, char = char }
    for k, v in pairs(extra or {}) do info[k] = v end
    return M.RecordFailure(kind, info)
  end

  -- ## Record path: the posting that fits wins over the oldest
  fresh()
  local cheap, dear = post({ unit = 100 }), post({ unit = 200 })
  local s = recordSale(5, 1000)
  eq(s.postingId, dear.id, "a sale at 200 each goes to the posting at 200, not the older one at 100")
  eq(dear.state, "sold", "the fitting posting closes"); eq(cheap.state, "open", "the other stays open")
  s = recordSale(5, 505)
  eq(s.postingId, cheap.id, "the price within 2% still fits (101 against 100)")
  fresh()
  cheap, dear = post({ unit = 100 }), post({ unit = 200 })
  eq(recordSale(5, 700).postingId, cheap.id, "no price fits: the oldest posting")

  fresh()
  local big, small = post({ qty = 20, remaining = 20, deposit = 40 }), post({ qty = 5, remaining = 5, deposit = 10 })
  local f = recordFailure("expired", 5)
  eq(f.postingId, small.id, "an expiry of 5 goes to the posting of 5, not the older one of 20")
  eq(small.state, "expired", "the whole posting closed"); eq(f.depositLost, 10, "its whole deposit")
  eq(big.remaining, 20, "the posting of 20 is untouched")

  fresh()
  local running = post({ t = NOW - 2 * H, duration = 2 }) -- 8 hours, ends in 6 hours: cannot have expired yet
  local ended = post({ t = NOW - 10 * H, duration = 2 }) -- ended 2 hours ago
  eq(recordFailure("expired", 5).postingId, ended.id, "an expiry goes to the posting that has run out")
  eq(running.state, "open", "the posting still running stays open")

  fresh()
  local newer, older = post({ t = NOW + 2 * H }), post({ t = NOW - 2 * H }) -- the future one has the lower id
  eq(recordSale(5, 500, NOW).postingId, older.id, "a sale before a posting does not take it")

  -- ## Record path: by item id when both sides know it
  fresh()
  local variant = post({ itemName = "Fern", itemID = 43, qty = 1, remaining = 1, deposit = 3 })
  eq(M.RecordFailure("expired", { itemName = "Fern", itemID = 42, qty = 1, t = NOW, char = char }).postingId, nil,
    "the same name with another item id is another item")
  eq(M.RecordFailure("expired", { itemName = "Fern", qty = 1, t = NOW, char = char }).postingId, variant.id,
    "a record without an id goes by name")

  -- ## Record path: a post from Journalator with no recorded outcome
  fresh()
  local imp = imported({ t = NOW - 6000 })
  s = recordSale(4, 100)
  eq(s.postingId, nil, "a price that does not fit leaves the imported posting alone")
  s = recordSale(3, 90)
  eq(s.postingId, nil, "another quantity leaves it alone")
  s = recordSale(4, 120)
  eq(s.postingId, imp.id, "same quantity and price: the sale closes the imported posting")
  eq(imp.state, "sold", "state sold"); eq(imp.soldQty, 4, "soldQty"); eq(imp.endT, NOW, "endT"); eq(imp.remaining, 0, "remaining")
  eq(s.ah, "faction", "the sale's cut names the faction AH"); eq(imp.ah, "faction", "and the imported posting takes it")
  eq(s.itemID, 2589, "the sale takes the item id of the posting")
  eq(recordSale(4, 120).postingId, nil, "a closed posting takes no second sale")

  fresh()
  imp = imported({ t = NOW - 40 * D })
  eq(recordSale(4, 120).postingId, nil, "a posting from before a mail is kept cannot own the sale")
  fresh()
  imp = imported({ char = "Other-Realm" })
  eq(recordSale(4, 120).postingId, nil, "another character's posting")

  fresh()
  imp = imported({ deposit = 8 })
  f = recordFailure("expired", 4)
  eq(f.postingId, imp.id, "an expiry closes the imported posting of that quantity")
  eq(imp.state, "expired", "state expired"); eq(imp.endT, NOW, "endT"); eq(imp.soldQty, nil, "no soldQty on an expiry")
  eq(f.depositLost, 8, "depositLost is its deposit")
  fresh()
  imp = imported()
  eq(recordFailure("cancelled", 3).postingId, nil, "another quantity")

  fresh()
  imp = imported({ qty = 4, unit = 30, t = NOW - 6000 })
  local open = post({ qty = 4, remaining = 4, unit = 30, t = NOW - 5000 })
  eq(recordSale(4, 120).postingId, open.id, "an open posting wins a tie against an imported one")
  eq(imp.state, "imported", "the imported posting stays")

  -- an open posting that can cover the record outranks an imported one of exactly the quantity, however old
  fresh()
  imp = imported({ qty = 50, unit = 10, t = NOW - 10 * D })
  local native200 = post({ qty = 200, remaining = 200, unit = 10, deposit = 40 })
  s = recordSale(50, 500)
  eq(s.postingId, native200.id, "a partial sale goes to the open posting that holds it, not the imported one of 50")
  eq(native200.remaining, 150, "the open posting sells 50"); eq(imp.state, "imported", "the imported posting stays")
  fresh()
  imp = imported({ qty = 50, unit = 10, t = NOW - 10 * D })
  native200 = post({ qty = 200, remaining = 200, unit = 10, deposit = 40 })
  f = recordFailure("expired", 50)
  eq(f.postingId, native200.id, "so does an expiry"); eq(imp.state, "imported", "the imported posting stays")
  fresh()
  imp = imported({ qty = 50, unit = 10, t = NOW - 10 * D })
  native200 = post({ qty = 200, remaining = 20, unit = 10, deposit = 40 })
  s = recordSale(50, 500)
  eq(s.postingId, imp.id, "no open posting covers it: the imported posting is the fallback")
  eq(native200.remaining, 20, "and the open one is untouched")
  -- ...but only one that can have produced it: a still-running posting did not expire, a later one did not sell
  fresh()
  imp = imported({ qty = 4, unit = 30, t = NOW - 30 * H })
  local runningPost = post({ qty = 4, remaining = 4, unit = 30, t = NOW - 2 * H }) -- 24 h, ends in 22 h
  f = recordFailure("expired", 4)
  eq(f.postingId, imp.id, "an expiry goes to the imported posting that ran out, not an open one still running")
  eq(runningPost.state, "open", "the running posting stays open"); eq(runningPost.remaining, 4, "with all its units")
  fresh()
  imp = imported({ qty = 4, unit = 30, t = NOW - 6000 })
  local later = post({ qty = 4, remaining = 4, unit = 60, t = NOW + 2 * H })
  s = recordSale(4, 120)
  eq(s.postingId, imp.id, "a sale at the imported price goes to it, not a posting from after the sale at another price")
  eq(later.state, "open", "the later posting stays open")

  -- ## Item id of a failure that matches no posting: the mail's attached link
  fresh()
  local realID = A.Purchase.IDForName
  A.Purchase.IDForName = function() return nil end
  local fernLink = "|cffffffff|Hitem:42::::::::|h[Fern]|h|r"
  local ev = A.Mail.Classify({ subject = "Auction expired: Fern (2)", link = fernLink })
  eq(ev.itemID, 42, "Classify reads the item id of an expired mail"); eq(ev.link, fernLink, "and its link")
  eq(A.Mail.Classify({ subject = "Auction canceled: Fern", link = fernLink }).itemID, 42, "a cancelled mail too")
  eq(A.Mail.Classify({ subject = "Auction expired: Fern" }).itemID, nil, "no attachment, no id")
  eq(recordFailure("expired", 1, { itemName = "Fern", itemID = 42, link = fernLink }).itemID, 42, "RecordFailure keeps the mail's id")
  local savedMail = { GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItemLink }
  local box = { { subject = "Auction expired: Fern (2)", money = 0, daysLeft = 30, itemLink = fernLink } }
  GetInboxNumItems = function() return #box end
  GetInboxHeaderInfo = function(i) local m = box[i]; return nil, nil, "AH", m.subject, m.money, 0, m.daysLeft, false, m.wasRead end
  GetInboxInvoiceInfo = function() end
  GetInboxItemLink = function(i) return box[i].itemLink end
  A.Mail.Scan()
  local last = AHLEDGER_DB.failures[#AHLEDGER_DB.failures]
  eq(last.itemName, "Fern", "the scanned mail is the failure"); eq(last.postingId, nil, "it matches no posting")
  eq(last.itemID, 42, "a scanned failure that matches no posting still gets its item id")
  eq(last.link, fernLink, "and its link")
  GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItemLink = unpack(savedMail, 1, 4)
  A.Purchase.IDForName = realID

  -- ## Migration
  local function ends(p) return p.t + ({ [1] = 2, [2] = 8, [3] = 24 })[p.duration] * H end

  fresh()
  local db = AHLEDGER_DB
  local pOpen = post({ link = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r" })
  local sOpen = sale({ itemID = nil })
  local linked, dropped = M.Relink(db, false)
  eq(linked, 1, "one record linked"); eq(dropped, 0, "none dropped")
  eq(sOpen.postingId, pOpen.id, "the sale is linked to its open posting"); eq(sOpen.itemID, 2589, "and takes its item id")
  eq(sOpen.link, pOpen.link, "and its link")
  eq(pOpen.state, "sold", "the posting closes"); eq(pOpen.soldQty, 5, "soldQty"); eq(pOpen.endT, sOpen.t, "endT at the sale")
  eq(pOpen.remaining, 0, "remaining")
  linked, dropped = M.Relink(db, false)
  eq(linked, 0, "a second run changes nothing"); eq(dropped, 0, "and drops nothing")
  eq(sOpen.postingId, pOpen.id, "the link stays")

  -- an imported posting, a sale and an expiry and a cancel
  fresh(); db = AHLEDGER_DB
  local ip = imported({ t = NOW - 6000 })
  local ipE = imported({ t = NOW - 6000, qty = 7, unit = 50, deposit = 14, itemName = "Copper Ore", itemID = 2770 })
  local ipC = imported({ t = NOW - 6000, qty = 1, unit = 900, deposit = 7, itemName = "Rune Sword", itemID = 3000, cancelFee = 70 })
  local sImp = sale({ qty = 4, gross = 120, t = NOW - 100 })
  local fExp = failure({ itemName = "Copper Ore", qty = 7, t = NOW - 90 })
  local fCan = failure({ itemName = "Rune Sword", qty = 1, kind = "cancelled", t = NOW - 80 })
  eq(M.Relink(db, false), 3, "an imported posting takes a sale, an expiry and a cancel")
  eq(sImp.postingId, ip.id, "sale linked to the imported posting"); eq(ip.state, "sold", "state sold"); eq(ip.soldQty, 4, "soldQty")
  eq(ip.endT, sImp.t, "endT")
  eq(sImp.ah, "blackwater", "a relinked sale with no AH takes the one its cut names")
  eq(ip.ah, "blackwater", "and the imported posting it closes takes it too")
  eq(fExp.ah, nil, "an expiry names no AH for an imported posting")
  eq(fExp.postingId, ipE.id, "expiry linked"); eq(ipE.state, "expired", "state expired"); eq(fExp.depositLost, 14, "depositLost like RecordFailure")
  eq(fExp.itemID, 2770, "item id from the posting")
  eq(fCan.postingId, ipC.id, "cancel linked"); eq(ipC.state, "cancelled", "state cancelled"); eq(fCan.depositLost, 7, "cancel deposit")
  eq(fCan.fee, 70, "the cancel fee of the posting")

  -- a partial expiry takes its deposit share and leaves the posting open
  fresh(); db = AHLEDGER_DB
  pOpen = post({ qty = 5, remaining = 5, deposit = 10 })
  local f1 = failure({ qty = 2, t = ends(pOpen) + 60 })
  local f2 = failure({ qty = 3, t = ends(pOpen) + 120 })
  eq(M.Relink(db, false), 2, "both parts linked")
  eq(f1.depositLost, 4, "deposit share 2 of 5"); eq(f2.depositLost, 6, "deposit share 3 of 5")
  -- its mail came after the auction ran out: the posting closes at that end, not at the mail (FAL-306)
  eq(pOpen.state, "expired", "closed by the last part"); eq(pOpen.endT, ends(pOpen), "endT at the auction's end")
  fresh(); db = AHLEDGER_DB
  pOpen = post({ qty = 5, remaining = 5, deposit = 10 })
  f1 = failure({ qty = 2, t = ends(pOpen) + 60 })
  M.Relink(db, false)
  eq(pOpen.state, "open", "a partial expiry leaves the posting open"); eq(pOpen.remaining, 3, "remaining 3")

  -- the price picks the posting, not the order
  fresh(); db = AHLEDGER_DB
  cheap, dear = post({ unit = 100 }), post({ unit = 200 })
  s = sale({ gross = 1000 })
  M.Relink(db, false)
  eq(s.postingId, dear.id, "the migration links by price as the recorder does"); eq(cheap.state, "open", "the older one stays open")

  -- time decides what cannot be: not a posting made after the record, not an expiry before the end, not a mail
  -- later than a mail is kept (each on its own, since a link would close the posting for the next)
  for _, case in ipairs({
    { "a sale a day before its posting", function(p) return sale({ t = p.t - D }) end },
    { "an expiry before the posting could run out", function(p) return failure({ t = p.t + 2 * H }) end },
    { "a sale after its mail would be gone", function(p) return sale({ t = ends(p) + 33 * D }) end },
  }) do
    fresh(); db = AHLEDGER_DB
    pOpen = post({ t = NOW - 30 * H })
    local r = case[2](pOpen)
    M.Relink(db, false)
    eq(r.postingId, nil, case[1] .. " is not linked"); eq(pOpen.state, "open", "the posting is untouched")
  end
  fresh(); db = AHLEDGER_DB
  pOpen = post({ t = NOW - 30 * H })
  local justIn = failure({ t = ends(pOpen) + 600 })
  M.Relink(db, false)
  eq(justIn.postingId, pOpen.id, "an expiry just after the posting ran out is linked")

  -- oldest first: the earlier record gets the only posting
  fresh(); db = AHLEDGER_DB
  pOpen = post()
  local second = sale({ t = NOW - 5 * H })
  local first = sale({ t = NOW - 9 * H })
  M.Relink(db, false)
  eq(first.postingId, pOpen.id, "the earlier sale takes the posting"); eq(second.postingId, nil, "the later one finds it gone")

  -- what is not ours or already linked stays as it is; a posting that is not open or imported is not a target
  fresh(); db = AHLEDGER_DB
  pOpen = post()
  local journalator = sale({ src = "journalator" })
  local manual = sale({ src = "manual", manual = true })
  local linkedSale = sale({ postingId = 999 })
  local markLost = failure({ lost = true })
  local closed = post({ state = "sold", remaining = 0 })
  local lostPost = post({ state = "lost", remaining = 0 })
  eq(M.Relink(db, false), 0, "nothing to link")
  eq(journalator.postingId, nil, "an imported record is left alone"); eq(manual.postingId, nil, "so is a manual one")
  eq(linkedSale.postingId, 999, "a linked record keeps its link"); eq(markLost.postingId, nil, "a lost marker has none to find")
  eq(pOpen.state, "open", "the open posting is still open")

  -- a failure that already has a posting keeps it, whatever else fits
  fresh(); db = AHLEDGER_DB
  local doneOne = post({ state = "expired", remaining = 0 })
  pOpen = post()
  local keeps = failure({ postingId = doneOne.id })
  M.Relink(db, false)
  eq(keeps.postingId, doneOne.id, "a linked failure keeps its posting"); eq(pOpen.state, "open", "the other posting stays open")

  -- as in the recorder, an open posting that can cover the record comes before an imported one
  fresh(); db = AHLEDGER_DB
  imp = imported({ qty = 50, unit = 10, t = NOW - 10 * D })
  local covers = post({ qty = 200, remaining = 200, unit = 10, deposit = 40 })
  local part = sale({ qty = 50, gross = 500 })
  M.Relink(db, false)
  eq(part.postingId, covers.id, "the open posting that holds a partial sale takes it"); eq(imp.state, "imported", "not the imported one")

  -- the Journalator twin of a native failure
  fresh(); db = AHLEDGER_DB
  local target = imported({ qty = 3, unit = 10, deposit = 6, t = NOW - 12 * H })
  local other = imported({ qty = 9, t = NOW - 12 * H })
  local native = failure({ qty = 3, t = NOW - 100 })
  local function twin(extra)
    local j = { id = A.DB.NextId(), t = native.t + 12240, itemName = "Linen Cloth", qty = 3, kind = "expired", char = char,
      src = "journalator", imp = 1 }
    for k, v in pairs(extra or {}) do j[k] = v end
    table.insert(db.failures, j)
    return j
  end
  local j1 = twin()                                  -- 3.4 hours after ours: the same mail
  local j2 = twin({ t = native.t - 8 * H })          -- 8 hours before ours: outside the dedupe window
  local j3 = twin({ t = native.t + H, postingId = other.id }) -- linked to a posting: it is the record of that posting
  local j4 = twin({ kind = "cancelled" })            -- another kind
  local j5 = twin({ t = native.t + 4 * H })          -- ours is taken by the first
  local j6 = twin({ qty = 4 })                       -- another quantity
  local j7 = twin({ char = "Other-Realm" })          -- another character
  eq(#db.failures, 8, "setup: one native failure and seven imported")
  db.twinsFixed = nil -- a save from before this build: the twin pass has not run yet
  linked, dropped = M.Relink(db, false)
  eq(dropped, 1, "one twin dropped"); eq(#db.failures, 7, "the list shrank by one")
  local kept = {}
  for _, r in ipairs(db.failures) do kept[r.id] = true end
  eq(kept[j1.id], nil, "the twin went"); eq(kept[native.id], true, "the native failure stays")
  for i, j in ipairs({ j2, j3, j4, j5, j6, j7 }) do eq(kept[j.id], true, "imported failure " .. i .. " stays") end
  eq(linked, 1, "the native failure is linked"); eq(native.postingId, target.id, "to the posting of its quantity")
  eq(native.depositLost, 6, "with its deposit"); eq(target.state, "expired", "and the posting is closed")
  eq(other.state, "imported", "another quantity's posting untouched")
  linked, dropped = M.Relink(db, false)
  eq(linked + dropped, 0, "a second run does nothing")
  eq(#db.failures, 7, "and takes no second imported failure beside the native one (j5)")

  -- each difference on its own: the native failure has no other twin to take, so only the rule decides
  for _, case in ipairs({
    { "another quantity", function() return { qty = 4 } end },
    { "another kind", function() return { kind = "cancelled" } end },
    { "another character", function() return { char = "Other-Realm" } end },
    { "another item", function() return { itemName = "Silk Cloth" } end },
    { "8 hours before ours", function(n) return { t = n.t - 8 * H } end },
    { "a real second expiry 5 days after ours", function(n) return { t = n.t + 5 * D } end },
  }) do
    fresh(); db = AHLEDGER_DB
    native = failure({ qty = 3, t = NOW - 10 * D })
    twin(case[2](native))
    db.twinsFixed = nil
    linked, dropped = M.Relink(db, false)
    eq(dropped, 0, case[1] .. " is not a twin"); eq(#db.failures, 2, case[1] .. ": both records stay")
  end
  fresh(); db = AHLEDGER_DB
  native = failure({ qty = 3, t = NOW - 10 * D })
  twin(); twin({ t = native.t + 5 * D })
  db.twinsFixed = nil
  linked, dropped = M.Relink(db, false)
  eq(dropped, 1, "of a twin and a real expiry days later, only the twin goes"); eq(#db.failures, 2, "the real one stays")
  eq(db.failures[2].t, native.t + 5 * D, "it is the later one")

  -- the safety copy: before dropping at login, not otherwise
  fresh(); db = AHLEDGER_DB
  native = failure({ qty = 3, t = NOW - 100 })
  twin()
  AHLEDGER_BAK, db.twinsFixed = nil, nil
  M.Relink(db, false)
  eq(AHLEDGER_BAK, nil, "no copy when a restore or an import ran it")
  eq(#db.failures, 1, "the twin is dropped all the same")
  fresh(); db = AHLEDGER_DB
  native = failure({ qty = 3, t = NOW - 100 })
  twin()
  db.twinsFixed = nil
  M.Relink(db, true)
  eq(AHLEDGER_BAK and AHLEDGER_BAK.safety and AHLEDGER_BAK.safety.reason, "before migration", "a safety copy before records are dropped")
  eq(AHLEDGER_BAK.safety.counts.failures, 2, "it holds the twin")
  eq(#db.failures, 1, "and the twin is gone")
  fresh(); db = AHLEDGER_DB
  post(); sale({ itemID = nil })
  AHLEDGER_BAK, db.twinsFixed = nil, nil
  M.Relink(db, true)
  eq(AHLEDGER_BAK, nil, "linking drops nothing: no copy")

  -- at login the step takes the copy; the twin pass runs once per save, not after an import or merge
  fresh(); db = AHLEDGER_DB
  native = failure({ qty = 3, t = NOW - 100 })
  twin()
  db.applied.relink, db.twinsFixed = nil, nil
  AHLEDGER_BAK = nil
  A.DB.Init()
  eq(#AHLEDGER_DB.failures, 1, "the login step dropped the twin")
  eq(AHLEDGER_BAK and AHLEDGER_BAK.safety and AHLEDGER_BAK.safety.reason, "before migration", "after a safety copy")
  eq(AHLEDGER_DB.twinsFixed, true, "and marked the pass done")
  db = AHLEDGER_DB
  twin({ t = native.t + 4 * H })
  A.DB.Remigrate(db)
  A.DB.Init()
  eq(#AHLEDGER_DB.failures, 2, "a later run (Remigrate) leaves the next imported failure alone")

  -- two steps of one login that drop records (the twin pass and the restricted pairs) share one copy, taken first
  fresh(); db = AHLEDGER_DB
  native = failure({ qty = 3, t = NOW - 100 })
  twin()
  table.insert(db.other, { id = A.DB.NextId(), t = NOW - 2 * D, kind = "other", source = "Unexplained (restricted)", amount = -5000, char = char })
  table.insert(db.other, { id = A.DB.NextId(), t = NOW - 2 * D + 60, kind = "other", source = "Unexplained (restricted)", amount = 5000, char = char })
  db.applied.relink, db.twinsFixed, db.restrictedFixed = nil, nil, nil
  AHLEDGER_BAK = nil
  A.DB.Init()
  eq(#AHLEDGER_DB.failures, 1, "the twin went"); eq(#AHLEDGER_DB.other, 0, "and so did the restricted pair")
  local both = AHLEDGER_BAK and AHLEDGER_BAK.safety
  eq(both and both.reason, "before migration", "one copy before migration")
  eq(both and #both.data.failures, 2, "it still holds the twin"); eq(both and #both.data.other, 2, "and the pair")

  -- the login step: runs once, again after an import or merge, and after a key repair
  fresh(); db = AHLEDGER_DB
  pOpen = post(); sOpen = sale()
  eq(db.applied.relink, true, "a login marks the step")
  db.applied.relink = nil
  A.DB.Init()
  eq(AHLEDGER_DB.sales[1].postingId, pOpen.id, "the login step links the sale")
  eq(AHLEDGER_DB.applied.relink, true, "and marks itself")
  local again = sale({ t = NOW - 9 * H })
  A.DB.Init()
  eq(again.postingId, nil, "a marked step does not run again")
  A.DB.Remigrate(AHLEDGER_DB)
  pOpen = post({ t = NOW - 40 * H })
  A.DB.Init()
  eq(again.postingId, pOpen.id, "an import or merge (Remigrate) runs it again")

  -- a cancel fee that is really a purchase's price (FAL-305) is not carried over to a relinked cancel
  fresh(); db = AHLEDGER_DB
  local feePost = imported({ qty = 1, unit = 900, deposit = 7, itemName = "Rune Sword", itemID = 3000, cancelFee = 500 })
  local cancel = failure({ itemName = "Rune Sword", qty = 1, kind = "cancelled", t = NOW - 80 })
  table.insert(db.purchases, { id = A.DB.NextId(), t = NOW - 85, itemName = "Silk Cloth", itemID = 77, qty = 1, price = 500, char = char })
  db.applied.relink = nil
  A.DB.Init()
  eq(cancel.postingId, feePost.id, "the cancel is linked")
  eq(cancel.fee, nil, "a fee equal to a purchase made seconds before is not kept"); eq(feePost.cancelFee, nil, "nor on the posting")
  fresh(); db = AHLEDGER_DB
  feePost = imported({ qty = 1, unit = 900, deposit = 7, itemName = "Rune Sword", itemID = 3000, cancelFee = 70 })
  cancel = failure({ itemName = "Rune Sword", qty = 1, kind = "cancelled", t = NOW - 80 })
  db.applied.relink = nil
  A.DB.Init()
  eq(cancel.fee, 70, "a real cancel fee is kept")

  do -- a key learned after the record: the repair fixes the character, then the relink finds the posting
    local oName, oRealm, oFull = UnitName, GetRealmName, UnitFullName
    fresh()
    UnitName = function() return "Ann" end
    GetRealmName = function() return "" end
    UnitFullName = nil
    A.Util.ResetCharCache()
    local bad = A.Util.Char()
    eq(bad, "Ann-Unknown", "client without a realm gives an Unknown key")
    local badSale = sale({ char = bad, house = "Unknown-Alliance" })
    A.DB.Init()
    GetRealmName = function() return "Realm" end
    A.Util.ResetCharCache()
    local good = A.Util.Char()
    local p = post({ char = good })
    A.DB.Init(); A.DB.Init()
    eq(badSale.char, good, "the key repair fixes the record")
    eq(badSale.postingId, p.id, "and the relink ties it to the posting of the good key")
    eq(p.state, "sold", "the posting closed")
    UnitName, GetRealmName, UnitFullName = oName, oRealm, oFull
    A.Util.ResetCharCache()
  end

  -- ## MarkLost: a posting a relinked sale closed is not booked as lost
  fresh(); db = AHLEDGER_DB
  local aged = post({ t = NOW - 50 * D })
  sale({ t = aged.t + 3 * H })
  eq(M.MarkLost(NOW), 1, "without the link the old posting is booked as lost")
  eq(db.failures[#db.failures].lost, true, "a lost expiry with its deposit")
  fresh(); db = AHLEDGER_DB
  aged = post({ t = NOW - 50 * D })
  local closedBy = sale({ t = aged.t + 3 * H })
  M.Relink(db, false)
  eq(M.MarkLost(NOW), 0, "the relinked sale closed the posting: nothing lost")
  eq(#db.failures, 0, "no lost expiry"); eq(closedBy.postingId, aged.id, "the sale keeps its link")
  fresh(); db = AHLEDGER_DB
  aged = post({ t = NOW - 50 * D })
  sale({ t = aged.t + 3 * H, qty = 2, gross = 200 })
  M.Relink(db, false)
  eq(M.MarkLost(NOW), 1, "a posting sold in part: the rest is lost")
  local lostRec = db.failures[#db.failures]
  eq(lostRec.qty, 3, "three units"); eq(lostRec.depositLost, 6, "and 3 of 5 of the deposit")
end

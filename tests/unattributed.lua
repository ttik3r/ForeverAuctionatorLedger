-- Tests for AGB-308: money no recorder explains is booked as kind "other", source "Unattributed", with what was open.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local O, OG = A.Other, A.OtherGold
  local GOLD = 10000

  -- ## The tracker: a claim and a change meet in either order; below the threshold nothing shows
  do
    local u = O.NewUnattributedTracker()
    eq(u:Money(-5 * GOLD, 100, "Bank", 1000), true, "tracker: a drop of 5g waits")
    eq(u:Settle(100 + O.UNATTRIBUTED_HOLD - 0.1), nil, "tracker: still held")
    local out = u:Settle(100 + O.UNATTRIBUTED_HOLD)
    eq(#out, 1, "tracker: settled once the hold is over")
    eq(out[1].kind, "other", "tracker: kind"); eq(out[1].source, "Unattributed", "tracker: source")
    eq(out[1].amount, -5 * GOLD, "tracker: amount"); eq(out[1].detail, "Bank", "tracker: detail"); eq(out[1].t, 1000, "tracker: wall time")
    eq(u:Settle(200), nil, "tracker: booked once")

    u = O.NewUnattributedTracker()
    eq(u:Money(-(O.UNATTRIBUTED_MIN - 1), 100), true, "tracker: a change under the threshold waits for its claim")
    eq(u:Money(O.UNATTRIBUTED_MIN - 1, 100), true, "tracker: a gain under the threshold waits too")
    eq(u:Settle(100 + O.UNATTRIBUTED_HOLD), nil, "tracker: under the threshold nothing is booked")
    eq(u:Money(-O.UNATTRIBUTED_MIN, 100), true, "tracker: exactly the threshold is kept")
    eq(u:Money(0, 100), false, "tracker: no change")

    -- claimed after the change, inside the hold
    u = O.NewUnattributedTracker()
    u:Money(3 * GOLD, 100); u:Claim(3 * GOLD, 101)
    eq(u:Settle(110), nil, "tracker: a claim inside the hold takes the change")
    -- claimed before the change
    u = O.NewUnattributedTracker()
    u:Claim(-3 * GOLD, 100)
    eq(u:Money(-3 * GOLD, 101), false, "tracker: a claim just before takes the change")
    -- a claim of the other sign explains nothing
    u = O.NewUnattributedTracker()
    u:Claim(3 * GOLD, 100)
    eq(u:Money(-3 * GOLD, 101), true, "tracker: a gain claim does not explain a drop")
    -- a claim too old
    u = O.NewUnattributedTracker()
    u:Claim(-3 * GOLD, 100)
    eq(u:Money(-3 * GOLD, 100 + O.PENDING + 1), true, "tracker: an old claim is forgotten")
    -- a claim taken back no longer explains a change
    u = O.NewUnattributedTracker()
    u:Claim(-3 * GOLD, 100); u:Unclaim(-3 * GOLD, 100.5)
    eq(u:Money(-3 * GOLD, 101), true, "tracker: an unclaimed claim explains nothing")
    -- partial: postage and gold in one drop, a claim for part of it leaves the rest above the threshold
    u = O.NewUnattributedTracker()
    u:Money(-5 * GOLD, 100); u:Claim(-2 * GOLD, 100.5)
    local left = u:Settle(110)
    eq(left and left[1].amount, -3 * GOLD, "tracker: the part nobody claimed is booked")
    u = O.NewUnattributedTracker()
    u:Money(-5 * GOLD, 100); u:Claim(-5 * GOLD + 5000, 100.5)
    eq(u:Settle(110), nil, "tracker: what is left under the threshold is not booked")
  end

  -- ## The open tracker
  do
    local o = O.NewOpenTracker()
    eq(o:Get(1), nil, "open: nothing")
    o:Open("gossip", "Test Trainer", 10)
    eq(o:Get(11).name, "Test Trainer", "open: the gossip NPC")
    o:Open("bank", "Bank", 12)
    eq(o:Get(13).name, "Bank", "open: the newest window")
    o:Close("bank", 14)
    eq(o:Get(14 + O.OPEN_GRACE).name, "Bank", "open: still named in the grace after it closes")
    eq(o:Get(14 + O.OPEN_GRACE + 0.1).name, "Test Trainer", "open: the earlier window again after the grace")
    o:Open("gossip", nil, 20)
    eq(o:Get(21).name, nil, "open: an unreadable NPC name is no name")
  end

  -- ## The recorder
  fresh()
  local saved = { GetTime = GetTime, GetMoney = GetMoney, C_Timer = C_Timer, UnitName = UnitName, time = time }
  local clock, money, wall = 100000, 1000 * GOLD, 1700000000
  local queue = {}
  GetTime = function() return clock end
  GetMoney = function() return money end
  time = function() return wall end
  C_Timer = { After = function(sec, fn) queue[#queue + 1] = { at = clock + sec, fn = fn } end }
  local npc = "Test Trainer"
  UnitName = function(unit) if unit == "npc" then return npc, nil end end
  local db = A.DB.Get()
  local function pm(delta) money = money + delta; A.Events.Dispatch("PLAYER_MONEY") end
  local function advance(sec) -- run the timers due by then, in order
    clock = clock + sec; wall = wall + sec
    table.sort(queue, function(a, b) return a.at < b.at end)
    while queue[1] and queue[1].at <= clock do table.remove(queue, 1).fn() end
  end
  local function lines()
    local out = {}
    for _, r in ipairs(db.other) do out[#out + 1] = r.kind .. ":" .. r.source .. ":" .. r.amount .. ":" .. tostring(r.detail) end
    return table.concat(out, ";")
  end
  local function reset() advance(20); db.other = {} end
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); A.Events.Dispatch("MERCHANT_CLOSED") -- earlier tests may leave them open
  A.Events.Dispatch("PLAYER_LOGIN")
  advance(10)

  -- nothing open
  pm(-50 * GOLD)
  eq(#db.other, 0, "a drop waits before it is decided")
  advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -50 * GOLD .. ":nil", "a drop with nothing open is Unattributed")
  eq(db.other[1].t, wall - O.UNATTRIBUTED_HOLD - 0.2, "the line carries the time of the change")

  -- a gain works the same way
  reset(); pm(20 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. 20 * GOLD .. ":nil", "a gain nothing explains is Unattributed")

  -- below the threshold: nothing, even long after
  reset(); pm(-(GOLD - 1)); pm(GOLD - 1); pm(-5000); advance(30)
  eq(#db.other, 0, "a change under 1 gold is never recorded")
  pm(-GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -GOLD .. ":nil", "1 gold exactly is recorded")

  -- a small change meets its own claim: the loot chat line after its PLAYER_MONEY does not eat the next change
  reset()
  pm(5000); OG.Add({ kind = "loot", amount = 5000, source = "Loot" }); advance(1)
  pm(12000); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "loot:Loot:5000:nil;other:Unattributed:12000:nil", "a 50s loot's claim leaves the next 1.2g gain whole")

  -- GetMoney reading 0 at login is no baseline: the first change does not book the whole balance
  reset()
  local real = money
  money = 0; A.Events.Dispatch("PLAYER_LOGIN"); money = real
  pm(5 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 0, "a 0 read at login: the next change starts over")
  pm(-5 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":nil", "after that, changes are measured again")

  -- what was open
  reset()
  A.Events.Dispatch("GOSSIP_SHOW"); pm(-30 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -30 * GOLD .. ":Test Trainer", "the gossip NPC is the detail")
  A.Events.Dispatch("GOSSIP_CLOSED"); reset()
  A.Events.Dispatch("BANKFRAME_OPENED"); pm(-5 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":Bank", "the bank is the detail")
  A.Events.Dispatch("BANKFRAME_CLOSED"); reset()
  A.Events.Dispatch("GUILDBANKFRAME_OPENED"); pm(-5 * GOLD); A.Events.Dispatch("GUILDBANKFRAME_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":Guild bank", "the guild bank is the detail, read when the money moved")
  reset()
  A.Events.Dispatch("PET_STABLE_SHOW"); pm(-5 * GOLD); A.Events.Dispatch("PET_STABLE_CLOSED")
  A.Events.Dispatch("BARBER_SHOP_OPEN"); pm(-6 * GOLD); A.Events.Dispatch("BARBER_SHOP_CLOSE"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":Stable master;other:Unattributed:" .. -6 * GOLD .. ":Barber", "stable and barber")
  reset(); advance(5)
  pm(-5 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":nil", "windows closed: no detail left")
  npc = ""; reset()
  A.Events.Dispatch("GOSSIP_SHOW"); pm(-5 * GOLD); A.Events.Dispatch("GOSSIP_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":nil", "an NPC with no name gives no detail")
  npc = "Test Trainer"

  -- claimed by another record inside the hold, in either order: nothing extra
  reset()
  pm(-7 * GOLD); advance(0.5)
  OG.Add({ kind = "mail", amount = -7 * GOLD, source = "COD to Bob: Axe" })
  advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 1, "a mail record that comes within the hold claims the drop")
  reset()
  OG.Add({ kind = "trade", amount = 40 * GOLD, source = "Bob" }); pm(40 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 1, "a trade record that came just before claims the gain")
  reset()
  pm(12 * GOLD); advance(1.0); OG.Add({ kind = "loot", amount = 12 * GOLD, source = "Loot" }); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 1, "a loot record late in the hold claims the gain")
  -- one gold of postage in a 51g drop: the sent gold is a record, the postage another
  reset()
  pm(-51 * GOLD)
  OG.Add({ kind = "mail", amount = -50 * GOLD, source = "To Bob" }); OG.Add({ kind = "mail", amount = -1 * GOLD, source = "Postage to Bob" })
  advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 2, "sent gold and postage claim the whole drop")
  -- a claim does not hide a different change
  reset()
  OG.Add({ kind = "mail", amount = 10 * GOLD, source = "Bob" }); pm(-10 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "mail:Bob:" .. 10 * GOLD .. ":nil;other:Unattributed:" .. -10 * GOLD .. ":nil", "a gain record does not explain a drop")

  -- AH mail money (the AH recorder books it) explains the change through the mail hook
  reset()
  local hooks = {}
  local rawHook, rawHeader, rawInvoice, rawTake, rawSend = hooksecurefunc, GetInboxHeaderInfo, GetInboxInvoiceInfo, TakeInboxMoney, SendMail
  TakeInboxMoney, SendMail = function() end, function() end
  hooksecurefunc = function(owner, name, fn) hooks[name] = fn end
  GetInboxHeaderInfo = function() return nil, nil, "Auction House", "Auction successful: Linen Cloth", 95 * GOLD, 0 end
  GetInboxInvoiceInfo = function() return "seller" end
  OG.InstallHooks()
  hooks.TakeInboxMoney(1); pm(95 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 0, "money from an AH sale mail is the AH recorder's: not Unattributed")
  hooks.TakeInboxMoney(1); advance(0.2) -- hooked twice by the client: still one claim
  pm(95 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 1, "a second change is not explained by the same mail taken twice")
  -- two identical AH mails, one after the other at the same index (an open-all): each claims its own change
  reset(); A.Events.Dispatch("MAIL_INBOX_UPDATE")
  hooks.TakeInboxMoney(1); pm(95 * GOLD); A.Events.Dispatch("MAIL_INBOX_UPDATE")
  hooks.TakeInboxMoney(1); pm(95 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 0, "the second identical AH mail after an inbox update claims its change too")
  -- an AH take the server refuses at the gold cap claims nothing, so the retry that gets through still claims its change
  reset(); A.Events.Dispatch("MAIL_INBOX_UPDATE")
  local cap, money0 = A.MailHelper.GoldCap(), money
  money = cap - 10 * GOLD; A.Events.Dispatch("PLAYER_MONEY"); reset() -- near the cap; that jump is not under test
  hooks.TakeInboxMoney(1); advance(O.PENDING + 1) -- refused: no money change, and its claim would have run out
  OG.Add({ kind = "mail", amount = -150 * GOLD, source = "Bob" }); pm(-150 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  hooks.TakeInboxMoney(1); pm(95 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2) -- the same mail, room now
  eq(lines(), "mail:Bob:" .. -150 * GOLD .. ":nil", "a refused AH take at the cap leaves no claim that skips the retry")
  reset(); money = money0; A.Events.Dispatch("PLAYER_MONEY"); reset()
  -- two identical gold mails from an alt, taken at the same index by an open-all: the inbox updated in between, so the
  -- second is another mail and books too (AGB-379); the same take hooked twice before the update still books once
  GetInboxHeaderInfo = function() return nil, nil, "Altone", "Gold", 10 * GOLD, 0 end
  GetInboxInvoiceInfo = function() return nil end
  hooks.TakeInboxMoney(1); hooks.TakeInboxMoney(1); pm(10 * GOLD); A.Events.Dispatch("MAIL_INBOX_UPDATE")
  hooks.TakeInboxMoney(1); pm(10 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  local mails, others = 0, 0
  for _, r in ipairs(db.other) do
    if r.kind == "mail" and r.amount == 10 * GOLD then mails = mails + 1 elseif r.kind == "other" then others = others + 1 end
  end
  eq(mails, 2, "both identical gold mails are booked"); eq(others, 0, "and nothing is left Unattributed")
  reset()
  -- a send that failed takes its claim back with its records
  reset()
  local rawMoney, rawCOD, rawPrice = GetSendMailMoney, GetSendMailCOD, GetSendMailPrice
  GetSendMailMoney, GetSendMailCOD, GetSendMailPrice = function() return 10 * GOLD end, function() return 0 end, function() return 30 end
  hooks.SendMail("Bob", "Gift"); advance(0.2)
  A.Events.Dispatch("MAIL_FAILED")
  pm(-10 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "other:Unattributed:" .. -10 * GOLD .. ":nil", "a failed send's records and claims are gone")
  -- AGB-577: a send to a stranger waits for the secure-transfer dialog. Its Cancel only hides the dialog (no
  -- MAIL_FAILED), so the send books when the mail goes out (MAIL_SEND_SUCCESS), never at SendMail alone.
  reset()
  hooks.SendMail("Bob", "Gift"); A.Events.Dispatch("MAIL_SEND_SUCCESS"); pm(-10 * GOLD - 30); advance(O.UNATTRIBUTED_HOLD + 0.2)
  local sent = lines()
  eq(#db.other, 2, "a send to an alt books its gold and postage at SendMail")
  reset()
  hooks.SendMail("Bob", "Gift"); A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "", "a stranger send cancelled at the secure-transfer dialog books nothing")
  GetSendMailMoney = function() return 0 end
  hooks.SendMail("Alt", "Hi"); A.Events.Dispatch("MAIL_SEND_SUCCESS"); pm(-30); advance(1)
  eq(lines(), "mail:Postage to Alt:-30:nil", "the next letter's MAIL_SEND_SUCCESS books that letter, not the cancelled send")
  -- the event is synchronous and can come inside SendMail, before the hook: the take-back still finds this send,
  -- never the one before it
  reset()
  hooks.SendMail("Alt", "Hi"); pm(-30); advance(5)
  GetSendMailMoney = function() return 10 * GOLD end
  A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); hooks.SendMail("Bob", "Gift"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "mail:Postage to Alt:-30:nil", "event before the hook: the cancelled stranger send is gone, the letter before stays")
  reset()
  A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); hooks.SendMail("Bob", "Gift"); advance(3)
  A.Events.Dispatch("MAIL_SEND_SUCCESS"); pm(-10 * GOLD - 30); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), sent, "event before the hook: an accepted stranger send books once")
  reset()
  hooks.SendMail("Bob", "Gift"); A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); advance(3)
  A.Events.Dispatch("MAIL_SEND_SUCCESS"); pm(-10 * GOLD - 30); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), sent, "a stranger send accepted at the dialog books once it goes out, nothing Unattributed")
  reset()
  hooks.SendMail("Bob", "Gift"); A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); advance(3)
  pm(-10 * GOLD - 30); A.Events.Dispatch("MAIL_SEND_SUCCESS"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), sent, "the money change before MAIL_SEND_SUCCESS is claimed by the send, not Unattributed")
  reset()
  hooks.SendMail("Bob", "Gift"); A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); A.Events.Dispatch("MAIL_FAILED")
  A.Events.Dispatch("MAIL_SEND_SUCCESS"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "", "a stranger send the server refused after the dialog books nothing")
  -- a Cancel, then the same send again within the dedupe's second: the resend still books (review of #578)
  reset()
  hooks.SendMail("Bob", "Gift"); hooks.SendMail("Bob", "Gift") -- the global and C_Mail hooks of one send
  A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); advance(0.1)
  hooks.SendMail("Bob", "Gift"); A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); advance(3)
  A.Events.Dispatch("MAIL_SEND_SUCCESS"); pm(-10 * GOLD - 30); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), sent, "a resend within a second of a Cancel books once it goes out")
  -- a stranger send that books nothing leaves the letter before it alone (review of #578)
  reset()
  GetSendMailMoney = function() return 0 end
  hooks.SendMail("Alt", "Hi"); pm(-30); advance(5)
  GetSendMailPrice = function() return 0 end
  hooks.SendMail("Bob", "Pattern")
  eq(#db.other, 1, "an item send with no readable postage books nothing")
  A.Events.Dispatch("SECURE_TRANSFER_CONFIRM_SEND_MAIL"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "mail:Postage to Alt:-30:nil", "its confirm does not take back the letter before it")
  GetSendMailMoney, GetSendMailCOD, GetSendMailPrice = rawMoney, rawCOD, rawPrice
  hooksecurefunc, GetInboxHeaderInfo, GetInboxInvoiceInfo, TakeInboxMoney, SendMail = rawHook, rawHeader, rawInvoice, rawTake, rawSend

  -- a quest reward found by the money change is the quest's
  reset()
  OG.quest:Complete("A Quest", 80 * GOLD, clock); pm(80 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "quest:A Quest:" .. 80 * GOLD .. ":nil", "a quest reward by its money change is not also Unattributed")

  -- a merchant window books its own
  reset()
  A.Events.Dispatch("MERCHANT_SHOW"); pm(-20 * GOLD); A.Events.Dispatch("MERCHANT_CLOSED"); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(lines(), "vendor:Vendor:" .. -20 * GOLD .. ":nil", "a change at a merchant is Vendor, not Unattributed")

  -- the auction house books its own, and for the hold after it closes
  reset()
  A.Events.Dispatch("AUCTION_HOUSE_SHOW"); pm(-5 * GOLD); advance(1)
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); pm(-5 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 0, "a change while the AH is open, or just after, is the AH's")
  pm(-5 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 1, "a change after the AH hold is Unattributed again")

  -- a restriction: the reconcile books the whole change, no double count with a change that waited before it
  reset()
  pm(-5 * GOLD) -- waiting
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  money = money - 3 * GOLD
  A.Events.Dispatch("PLAYER_MONEY")
  eq(#db.other, 0, "nothing is booked inside the restriction")
  advance(O.UNATTRIBUTED_HOLD + 0.2) -- the waiting change settles inside it
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":nil", "the change from before the restriction settles")
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  advance(O.LOOT_WINDOW + 0.7)
  eq(lines(), "other:Unattributed:" .. -5 * GOLD .. ":nil;other:Unexplained (restricted):" .. -3 * GOLD .. ":nil",
    "the reconcile books only the restriction's own change")
  local sum = 0
  for _, r in ipairs(db.other) do sum = sum + r.amount end
  eq(sum, -8 * GOLD, "every copper that moved is booked once")
  -- the reconcile's own line is money the balance shows: it claims nothing, so the same drop just after is booked
  pm(-3 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 3, "a drop the size of the reconcile's line, right after it, is Unattributed")
  -- gold looted inside the restriction is held out of the reconcile, and claims nothing afterwards
  reset()
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 1)
  money = money + 4 * GOLD; A.Events.Dispatch("PLAYER_MONEY")
  OG.Add({ kind = "loot", amount = 4 * GOLD, source = "Loot" })
  A.Events.Dispatch("ADDON_RESTRICTION_STATE_CHANGED", 1, 0)
  advance(O.LOOT_WINDOW + 0.7)
  eq(lines(), "loot:Loot:" .. 4 * GOLD .. ":nil", "restricted loot is not booked twice")
  pm(4 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  eq(#db.other, 2, "the restriction's loot claims nothing: a later gain of the same size is Unattributed")

  -- shown: label, detail in the player's words, counted in the totals
  reset()
  A.Events.Dispatch("BANKFRAME_OPENED"); pm(-25 * GOLD); A.Events.Dispatch("BANKFRAME_CLOSED")
  advance(O.UNATTRIBUTED_HOLD + 0.2)
  pm(15 * GOLD); advance(O.UNATTRIBUTED_HOLD + 0.2)
  local rows = O.Rows(db, "all", nil, wall + 100, { other = true })
  eq(#rows, 2, "two Other rows")
  eq(rows[2].source, "Unattributed: Bank", "row source carries the detail"); eq(rows[1].source, "Unattributed", "no detail: just the label")
  eq(O.SourceText(rows[2].source, rows[2].kind), "Unattributed: Bank", "label in English")
  local flow = A.StatsMore.GoldFlow(db, "all", nil, wall + 100)
  local other
  for _, r in ipairs(flow.rows) do if r.key == "other" then other = r end end
  eq(other.out, 25 * GOLD, "Stats counts the money out"); eq(other.inn, 15 * GOLD, "Stats counts the money in")
  eq(flow.total.net, -10 * GOLD, "it counts in the net")
  eq(O.Totals(rows).net, -10 * GOLD, "Activity totals count it")

  GetTime, GetMoney, C_Timer, UnitName, time = saved.GetTime, saved.GetMoney, saved.C_Timer, saved.UnitName, saved.time
  A.Events.Dispatch("MERCHANT_CLOSED"); A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  OG.vendor.open, OG.vendor.closedAt = false, nil -- later tests run on an earlier clock
  fresh()
end

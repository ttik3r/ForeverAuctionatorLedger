-- AGB-588: identical AH mails (buyout invoices, sales, expiries) sent within a minute of each other are each recorded
-- once, however they are taken and scanned. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local saved = { time = time, n = GetInboxNumItems, h = GetInboxHeaderInfo, i = GetInboxInvoiceInfo, g = GetTime }
  local clock, box = NOW, {}
  function time() return clock end
  function GetTime() return clock end
  function GetInboxNumItems() return #box, #box end
  -- a client that serves fresh values: daysLeft follows the clock (the half second keeps the estimate off a second edge)
  function GetInboxHeaderInfo(i)
    local m = box[i]
    return nil, nil, "AH", m.subject, m.money, 0, 30 - (clock - m.sent - 0.5) / 86400, false, true
  end
  function GetInboxInvoiceInfo(i) return unpack(box[i].invoice or {}, 1, 12) end

  local T0 = NOW + 1000
  -- the six buyouts of one audit: seconds after T0 that each was sent
  local SENT = { 0, 2, 11, 12, 49, 51 }

  local kinds = {
    purchase = {
      mail = function(sent) return { sent = sent, subject = "Auction won: Linen Cloth (1)", money = 0,
        invoice = { "buyer", "Linen Cloth", "Rowan", 350, 350, 0, 0, 0, 0, 0, 1, false } } end,
      count = function(db) return #db.purchases end,
    },
    sale = {
      mail = function(sent) return { sent = sent, subject = "Auction successful: Linen Cloth (1)", money = 332,
        invoice = { "seller", "Linen Cloth", "Rowan", 350, 350, 0, 18, 0, 0, 0, 1, false } } end,
      count = function(db) return #db.sales end,
    },
    expiry = {
      mail = function(sent) return { sent = sent, subject = "Auction expired: Linen Cloth (1)", money = 0 } end,
      count = function(db) return #db.failures end,
    },
  }

  -- a sold mail whose invoice never loads, taken by an opener
  kinds.unread = {
    mail = function(sent) return { sent = sent, subject = "Auction successful: Linen Cloth (2)", money = 190 } end,
    count = function(db) return #db.sales end,
  }

  -- a play: the player's moves, each a function of the scenario's tools
  local function scenario(kind, label, play)
    fresh(); A.Mail.Reset()
    box, clock = {}, T0
    local k = kinds[kind]
    local S = { kind = kind }
    local function at(sec) clock = math.max(clock, T0 + sec) end
    -- mail n arrives (the clock moves on to just after its send time); front: the newest at the top of the inbox
    function S.arrive(n, front, shift)
      shift = shift or 0 -- the mail's send time reads this many seconds later than it did
      at(SENT[n] + shift + 1)
      local m = k.mail(T0 + SENT[n] + shift); m.n = n
      if front then table.insert(box, 1, m) else box[#box + 1] = m end
    end
    function S.arriveAll(first, last, front) for n = first, last do S.arrive(n, front) end end
    function S.update() clock = clock + 1; A.Events.Dispatch("MAIL_INBOX_UPDATE") end
    function S.show() clock = clock + 1; A.Events.Dispatch("MAIL_SHOW") end
    function S.close() clock = clock + 1; A.Events.Dispatch("MAIL_CLOSED") end
    function S.wait(sec) clock = clock + sec end
    -- an opener takes mails n.. in one burst: the hooks run per call, the server removes them at the next update
    function S.takeBurst(...)
      clock = clock + 1
      local idx = {}
      for _, n in ipairs({ ... }) do for i, m in ipairs(box) do if m.n == n then idx[#idx + 1] = i end end end
      for _, i in ipairs(idx) do A.Mail.Prescan(i) end
    end
    -- the server's answer: those mails are gone from the inbox
    function S.removed(...)
      local gone = {}
      for _, n in ipairs({ ... }) do gone[n] = true end
      for i = #box, 1, -1 do if gone[box[i].n] then table.remove(box, i) end end
    end
    function S.take(...) S.takeBurst(...); S.removed(...) end
    function S.recorded() return k.count(A.DB.Get()) end
    play(S)
    return S
  end

  local function sixOf(kind)
    local function name(label) return kind .. ": " .. label end
    -- the opener takes the first four, the server confirms, then two more arrive
    local S = scenario(kind, "", function(S)
      S.arriveAll(1, 4); S.show(); S.take(1, 2, 3, 4); S.update()
      S.arriveAll(5, 6); S.update(); S.take(5, 6); S.update()
    end)
    eq(S.recorded(), 6, name("taken, confirmed, then two more: six recorded"))
    if kind == "sale" then
      local waiting = 0
      for _, r in ipairs(A.DB.Get().sales) do if r.inMail or not r.takenT then waiting = waiting + 1 end end
      eq(waiting, 0, "sales: every one of the six is marked taken, none left waiting")
    end

    -- the mailbox is left after the takes; the next visit's first scan sees the two new mails
    S = scenario(kind, "", function(S)
      S.arriveAll(1, 4); S.show(); S.take(1, 2, 3, 4); S.update(); S.close()
      S.arriveAll(5, 6); S.show(); S.take(5, 6); S.update(); S.close()
    end)
    eq(S.recorded(), 6, name("the next visit: six recorded"))

    -- the first four left without a take hook (deleted by hand): the scan that finds them gone is enough
    S = scenario(kind, "", function(S)
      S.arriveAll(1, 4); S.show(); S.removed(1, 2, 3, 4); S.update()
      S.arriveAll(5, 6); S.update()
    end)
    eq(S.recorded(), 6, name("gone found by a scan, no take hook: six recorded"))

    -- one at a time, a scan after each arrival and each take (mails sent a second apart reach the inbox together)
    S = scenario(kind, "", function(S)
      S.show()
      for _, group in ipairs({ { 1 }, { 2 }, { 3, 4 }, { 5 }, { 6 } }) do
        for _, n in ipairs(group) do S.arrive(n) end
        S.update()
        for _, n in ipairs(group) do S.take(n); S.update() end
      end
    end)
    eq(S.recorded(), 6, name("one at a time: six recorded"))

    -- later mails arrive while earlier ones still wait; some are taken in between, the newest at the top
    S = scenario(kind, "", function(S)
      S.arriveAll(1, 4, true); S.show()
      S.arrive(5, true); S.update()
      S.take(1, 2); S.update()
      S.arrive(6, true); S.update()
      S.take(3, 4, 5); S.update(); S.take(6); S.update()
    end)
    eq(S.recorded(), 6, name("arrivals while others wait, newest first: six recorded"))

    -- all six wait in the inbox, scanned many times, the inbox in another order each time, with visits and a reload
    S = scenario(kind, "", function(S)
      S.arriveAll(1, 6); S.show()
      for round = 1, 4 do
        S.wait(7); S.update()
        local first = table.remove(box, 1); box[#box + 1] = first -- another order
        S.wait(3); A.Mail.Scan()
      end
      S.close(); S.wait(40); S.show(); S.update()
      A.Mail.Reset() -- a reload: the save keeps the lists, memory starts empty
      S.show(); S.update(); S.update(); S.close()
      S.show(); S.update()
    end)
    eq(S.recorded(), 6, name("six mails over many scans, orders and a reload: recorded once each"))

    -- the four taken in one session, a reload, then the next two (the first complete scan after it found them gone)
    S = scenario(kind, "", function(S)
      S.arriveAll(1, 4); S.show(); S.take(1, 2, 3, 4); S.update(); S.close()
      A.Mail.Reset()
      S.wait(5); S.show(); S.update()
      S.arriveAll(5, 6); S.update()
    end)
    eq(S.recorded(), 6, name("a reload between the takes and the new mail: six recorded"))
  end

  for _, kind in ipairs({ "purchase", "sale", "expiry" }) do sixOf(kind) end

  -- an opener takes sold mails before their invoices load, so each leaves a row from its subject and money: two
  -- identical ones that arrive 40 s apart are two rows, and one that shows again and leaves again is not a third
  do
    local S = scenario("unread", "", function(S)
      S.arrive(1); S.show(); S.take(1); S.update()
      S.arrive(5); S.update(); S.take(5); S.update()
    end)
    eq(S.recorded(), 2, "two identical unread sales taken in turn: two rows")
    S = scenario("unread", "", function(S)
      S.arrive(1); S.show(); S.take(1); S.update()
      S.arrive(1); S.update(); S.take(1); S.update()
    end)
    eq(S.recorded(), 1, "the same unread sale shown again and taken again: one row")
  end

  -- the records keep each mail's own send time
  do
    local S = scenario("purchase", "", function(S)
      S.arriveAll(1, 4); S.show(); S.take(1, 2, 3, 4); S.update()
      S.arriveAll(5, 6); S.update()
    end)
    local ts = {}
    for _, r in ipairs(A.DB.Get().purchases) do ts[#ts + 1] = r.t - T0 end
    table.sort(ts)
    eq(table.concat(ts, ","), table.concat(SENT, ","), "each purchase carries its own send time")
  end

  -- a mail taken whose take failed shows again, the same mail: still recorded once (a gone time matches its own mail)
  do
    local S = scenario("purchase", "", function(S)
      S.arriveAll(1, 3); S.show(); S.takeBurst(1, 2, 3)
      S.update() -- the server did not remove them: they are still there
      S.wait(30); S.update(); S.removed(1, 2, 3); S.update()
      S.arrive(5); S.update()
    end)
    eq(S.recorded(), 4, "a failed take: the mails stay recorded once, the next mail is recorded")
  end

  -- identical mails of one scan are told apart by count, whatever their send times
  do
    for _, gap in ipairs({ 0, 1, 5 }) do
      fresh(); A.Mail.Reset()
      box, clock = {}, T0
      for n = 1, 5 do box[n] = kinds.expiry.mail(T0 + (n - 1) * gap) end
      clock = T0 + 10
      A.Mail.Scan(); A.Mail.Scan()
      eq(#A.DB.Get().failures, 5, "five identical mails " .. gap .. " s apart in one scan: five recorded")
      box[6] = kinds.expiry.mail(T0 + 8); clock = clock + 2
      A.Mail.Scan()
      eq(#A.DB.Get().failures, 6, "a sixth in a later scan, five still waiting: recorded")
      A.Mail.Scan(); A.Mail.Scan()
      eq(#A.DB.Get().failures, 6, "...and not again")
    end
  end

  -- the gone marks are saved: taken, a reload, and the new mail is the first thing the mailbox shows
  for _, kind in ipairs({ "purchase", "sale", "expiry" }) do
    local S = scenario(kind, "", function(S)
      S.arriveAll(1, 4); S.show(); S.take(1, 2, 3, 4); S.update(); S.close()
      A.Mail.Reset() -- a reload
      S.arriveAll(5, 6); S.show(); S.take(5, 6); S.update()
    end)
    eq(S.recorded(), 6, kind .. ": taken, a reload, then the first scan sees two new mails: six recorded")
  end

  -- a mail that left and shows again reads a second or so off (a fresh client moves its estimate by a second between
  -- reads): the same mail, recorded once; a mail sent seconds later is another
  for _, shift in ipairs({ -1, 1 }) do
    local S = scenario("purchase", "", function(S)
      S.arrive(1); S.show(); S.take(1); S.update()
      S.arrive(1, false, shift); S.update(); S.update()
    end)
    eq(S.recorded(), 1, "a gone mail read again " .. shift .. " s off: still one record")
  end
  do
    local S = scenario("purchase", "", function(S)
      S.arrive(1); S.show(); S.take(1); S.update()
      S.arrive(1, false, 3); S.update()
    end)
    eq(S.recorded(), 2, "a mail sent 3 s after a gone one is another mail")
  end

  -- an unread mail that left and shows again reads seconds off: the same row; one sent much later is another
  for _, shift in ipairs({ 1, 3, -3 }) do
    local S = scenario("unread", "", function(S)
      S.arrive(2); S.show(); S.take(2); S.update()
      S.arrive(2, false, shift); S.update(); S.take(2); S.update()
    end)
    eq(S.recorded(), 1, "the same unread sale read again " .. shift .. " s off, taken again: one row")
  end

  time, GetInboxNumItems, GetInboxHeaderInfo, GetInboxInvoiceInfo, GetTime = saved.time, saved.n, saved.h, saved.i, saved.g
  A.Mail.Reset()
end

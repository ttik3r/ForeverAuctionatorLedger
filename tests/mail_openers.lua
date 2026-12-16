-- Mass mail openers (AHL-8): bursts of take calls, provisional rows. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local inbox = {}
  local rawHeader, rawInvoice, rawHook = GetInboxHeaderInfo, GetInboxInvoiceInfo, hooksecurefunc
  function GetInboxNumItems() return #inbox end
  function GetInboxHeaderInfo(i) local m = inbox[i]; return nil, nil, "AH", m.subject, m.money, 0, m.daysLeft, false, m.wasRead end
  function GetInboxInvoiceInfo(i) local inv = inbox[i].invoice; if not inv then return end return unpack(inv, 1, 12) end
  local clock = 1000
  function GetTime() return clock end
  local function sale(name, bid, loaded)
    return { subject = "Auction successful: " .. name .. " (2)", money = bid - 5, daysLeft = 30, wasRead = false,
      invoice = loaded ~= false and { "seller", name, "Bob", bid, 1, 0, 5, 0, 0, 0, 2, false } or nil }
  end
  local function won(name, loaded)
    return { subject = "Auction won: " .. name .. " (1)", money = 0, daysLeft = 30, wasRead = false,
      invoice = loaded ~= false and { "buyer", name, "Ann", 700, 1, 0, 0, 0, 0, 0, 1, false } or nil }
  end

  -- hooks as an opener sees them: it calls the functions through _G
  local function install()
    rawset(_G, "TakeInboxMoney", function() end)
    rawset(_G, "AutoLootMailItem", function() end)
    function hooksecurefunc(owner, name, fn)
      local orig = owner[name]
      owner[name] = function(...) local r = orig(...); fn(...); return r end
    end
    A.Mail.InstallHooks()
  end

  fresh(); install()
  -- the won item's purchase event saw a home market price of 650 (C_Item names its id)
  local rawItem = C_Item
  C_Item = { GetItemNameByID = function(id) return id == 777 and "Opener C" or nil end }
  A.DB.Get().pendingPurchase = { { t = NOW - 60, event = "ITEM_PURCHASED", char = "Hero-Realm", itemID = 777, mkt = 650 } }
  -- Burst in one frame, inbox emptied before any update event; two mails have unreadable invoices.
  inbox = { sale("Opener A", 100), sale("Opener B", 200, false), won("Opener C", false), sale("Opener D", 400) }
  A.Events.Dispatch("MAIL_SHOW")
  for i = 1, 4 do
    if i % 2 == 0 then AutoLootMailItem(i) else TakeInboxMoney(i) end
  end
  inbox = {}
  A.Events.Dispatch("MAIL_INBOX_UPDATE")
  local db = A.DB.Get()
  eq(#db.sales, 3, "burst: every sale recorded once")
  eq(#db.purchases, 1, "burst: won mail without its invoice recorded once")
  local est = db.purchases[1]
  eq(est and est.price, 650, "won estimate: market price"); eq(est and est.itemID, 777, "won estimate: item id")
  eq(est and est.provisional, true, "won estimate: provisional"); eq(est and est.estimated, true, "won estimate: marked estimated")
  local prov
  for _, r in ipairs(db.sales) do if r.itemName == "Opener B" then prov = r end end
  eq(prov and prov.provisional, true, "provisional sale flagged")
  eq(prov and prov.gross, 195, "provisional gross = money taken")
  eq(prov and prov.qty, 2, "provisional count from subject")
  -- idempotent
  A.Events.Dispatch("MAIL_INBOX_UPDATE"); A.Mail.Scan(); A.Mail.Scan()
  eq(#db.sales, 3, "burst: scans add nothing"); eq(#db.purchases, 1, "burst: scans add nothing (purchases)")
  -- mark in the Activity feed
  local rows = A.Query.Activity(db, "all", nil, NOW)
  local marked = 0
  for _, r in ipairs(rows) do
    if r.provisional then marked = marked + 1; eq(A.Manual.Mark(r), " (estimated)", "mark") end
  end
  eq(marked, 2, "provisional rows reach Activity")

  -- The invoice becomes readable for the same mail (take failed, mail still there): row replaced.
  inbox = { sale("Opener B", 200) }
  A.Mail.Scan(); A.Mail.Scan()
  eq(#db.sales, 3, "upgrade: no extra row")
  eq(prov.provisional, nil, "upgrade: flag cleared"); eq(prov.gross, 200, "upgrade: real gross"); eq(prov.cut, 5, "upgrade: cut")
  eq(prov.buyer, "Bob", "upgrade: buyer")
  -- the won mail shows again with a readable invoice: the estimate takes the price paid, no second row
  inbox = { won("Opener C") }
  A.Mail.Scan(); A.Mail.Scan()
  eq(#db.purchases, 1, "won upgrade: no extra row")
  eq(est.price, 700, "won upgrade: price paid"); eq(est.unit, 700, "won upgrade: unit")
  eq(est.provisional, nil, "won upgrade: not provisional"); eq(est.estimated, nil, "won upgrade: not estimated")
  eq(est.seller, "Ann", "won upgrade: seller")
  inbox = {}
  C_Item = rawItem

  -- no market price anywhere: a won mail that leaves without its invoice records nothing
  fresh(); install()
  inbox = { won("Nopriced", false) }
  A.Mail.Scan()
  TakeInboxMoney(1)
  inbox = {}
  A.Events.Dispatch("MAIL_INBOX_UPDATE")
  eq(#A.DB.Get().purchases, 0, "won without a market price: nothing recorded")
  -- it shows again with its invoice: recorded at the price paid
  inbox = { won("Nopriced") }
  A.Mail.Scan()
  eq(#A.DB.Get().purchases, 1, "won without a market price: recorded from its invoice later")
  eq(A.DB.Get().purchases[1].price, 700, "won without a market price: price paid")
  inbox = {}

  -- two sold mails of one subject at different prices, both taken before their invoices load: two rows
  for _, gap in ipairs({ 0, 600 }) do
    fresh(); install()
    local a, b = sale("Twin", 100, false), sale("Twin", 300, false)
    b.daysLeft = 30 - gap / 86400
    inbox = { a, b }
    A.Mail.Scan()
    TakeInboxMoney(1); TakeInboxMoney(2)
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(#A.DB.Get().sales, 2, "same subject, other price, " .. gap .. " s apart: two rows")
    -- the first shows again, still unreadable, and leaves again: no extra row
    inbox = { sale("Twin", 100, false) }
    A.Mail.Scan(); TakeInboxMoney(1)
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(#A.DB.Get().sales, 2, "same subject, " .. gap .. " s apart: a rescan of one adds no row")
  end
  inbox = {}

  -- The same, wherever the clock sits in the hour: pending mails are told apart by send time, not by the
  -- clock-hour bucket their send time rounds to, so no offset merges two sales or splits one.
  local rawTime = time
  local at
  function time() return at end
  local offsets = { 1800, 1830, 1859, 1860 } -- just before and after the xx:30 rounding point
  for k = -8, 8 do offsets[#offsets + 1] = k * 300 end
  for _, off in ipairs(offsets) do
    for _, gap in ipairs({ 0, 60, 600, 1500 }) do
      for _, prices in ipairs({ { 100, 300 }, { 100, 100 } }) do
        at = NOW + off
        local label = " (clock +" .. off .. " s, " .. gap .. " s apart, prices " .. prices[1] .. "/" .. prices[2] .. ")"
        local function pair()
          local a, b = sale("Twin", prices[1], false), sale("Twin", prices[2], false)
          b.daysLeft = 30 - gap / 86400
          return { a, b }
        end
        fresh(); install()
        inbox = pair()
        A.Mail.Scan()
        TakeInboxMoney(1); TakeInboxMoney(2)
        inbox = {}
        A.Events.Dispatch("MAIL_INBOX_UPDATE")
        eq(#A.DB.Get().sales, 2, "two sales, taken unread: two rows" .. label)
        -- the same two show again unread, are taken again: no extra row
        inbox = pair()
        A.Mail.Scan(); TakeInboxMoney(1); TakeInboxMoney(2)
        inbox = {}
        A.Events.Dispatch("MAIL_INBOX_UPDATE")
        eq(#A.DB.Get().sales, 2, "shown and taken again: still two rows" .. label)

        -- a readable mail listed beside an unread one of its subject, which an opener took: both recorded,
        -- whichever is listed first
        -- (a readable and an unread mail of one subject and price cannot be told apart: the readable
        -- one may be the unread one back with a corrected send time, which Mail.lua prefers)
        for order = 1, prices[1] ~= prices[2] and 2 or 0 do
          at = NOW + off
          fresh(); install()
          local x, y = sale("Twin", prices[2], true), sale("Twin", prices[1], false)
          y.daysLeft = 30 - gap / 86400
          inbox = order == 1 and { x, y } or { y, x }
          A.Mail.Scan()
          TakeInboxMoney(order == 1 and 2 or 1)
          inbox = { x }
          A.Events.Dispatch("MAIL_INBOX_UPDATE")
          eq(#A.DB.Get().sales, 2, "readable mail beside a vanished unread one: two rows, order " .. order .. label)
        end
      end

      -- an unread mail with a stale daysLeft, seconds later the same mail readable with a corrected one:
      -- the real sale only, no provisional row left behind
      for _, shift in ipairs({ -6000, -3700, -600, 600, 3700, 6000 }) do
        at = NOW + off
        fresh(); install()
        local stale, good = sale("Solo", 100, false), sale("Solo", 100, true)
        stale.daysLeft = 30 - shift / 86400
        inbox = { stale }
        A.Mail.Scan()
        at = at + 5
        inbox = { good }
        A.Mail.Scan()
        inbox = {}
        A.Events.Dispatch("MAIL_INBOX_UPDATE"); A.Mail.Scan()
        eq(#A.DB.Get().sales, 1, "unread stale (" .. shift .. " s), then readable corrected: one row (clock +" .. off .. " s)")
        eq(A.DB.Get().sales[1].provisional, nil, "unread stale (" .. shift .. " s), then readable: the real row (clock +" .. off .. " s)")
      end

      -- one mail alone, shown again with its send time estimate moved by a cached inbox (daysLeft not
      -- refreshed, so it moves with the clock, even by more than an hour): one row
      for _, drift in ipairs({ 600, 3700, 6000 }) do
        at = NOW + off
        fresh(); install()
        inbox = { sale("Solo", 100, false) }
        A.Mail.Scan()
        at = at + drift
        A.Events.Dispatch("MAIL_SHOW")
        A.Mail.Scan(); TakeInboxMoney(1)
        inbox = {}
        A.Events.Dispatch("MAIL_INBOX_UPDATE")
        eq(#A.DB.Get().sales, 1, "one mail, stale daysLeft by " .. drift .. " s, taken: one row (clock +" .. off .. " s)")
      end
    end
  end
  time = rawTime
  inbox = {}
  inbox = {}

  -- MAIL_SHOW on a not yet loaded (empty) inbox must not turn untaken pending mail into rows.
  fresh(); install()
  inbox = { sale("Late", 300, false) }
  A.Mail.Scan()
  inbox = {}
  A.Events.Dispatch("MAIL_SHOW")
  eq(#A.DB.Get().sales, 0, "MAIL_SHOW with empty inbox records nothing")

  -- MAIL_SHOW scan alone records readable mail
  fresh(); install()
  inbox = { sale("Show", 100) }
  A.Events.Dispatch("MAIL_SHOW")
  eq(#A.DB.Get().sales, 1, "MAIL_SHOW scan records mail")

  -- A scan reads each mail once, and expired postings are still marked lost by a later scan.
  fresh(); install()
  do
    local classified, rawClassify = 0, A.Mail.Classify
    A.Mail.Classify = function(m) classified = classified + 1; return rawClassify(m) end
    inbox = { sale("Once A", 100), won("Once B"), { subject = "Hello friend", money = 0, daysLeft = 30 } }
    A.Mail.Scan()
    eq(classified, 3, "scan: each mail classified once")
    eq(#A.DB.Get().sales, 1, "scan: classified once, sale still recorded")
    eq(#A.DB.Get().purchases, 1, "scan: classified once, purchase still recorded")
    classified = 0
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(classified, 3, "update: each mail classified once")
    A.Mail.Classify = rawClassify

    -- an open posting past its mail window: MAIL_INBOX_UPDATE inside the maintenance gap leaves it,
    -- the first one after the gap marks it lost
    local db = A.DB.Get()
    local rawT = time
    time = function() return NOW end
    local id = A.DB.NextId()
    db.postings[id] = { id = id, t = NOW - 40 * 86400, char = A.Util.Char(), itemName = "Old", qty = 1, remaining = 1,
      duration = 1, deposit = 5, state = "open" }
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(db.postings[id].state, "open", "update inside the gap does not repeat the lost pass")
    time = function() return NOW + 301 end
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(db.postings[id].state, "lost", "an update after the gap marks the old posting lost")
    time = rawT
  end
  inbox = {}

  -- ## When a sale's money was taken (takenT): a sale booked from a mail that still holds its money waits (inMail);
  -- the first complete scan that no longer finds the mail holding money marks it taken, at that time.
  do
    local at = NOW
    local rawT2 = time
    function time() return at end
    local function sales() return A.DB.Get().sales end
    local function paid(name, bid, delay)
      local m = sale(name, bid)
      if delay then m.money = 0; m.invoice[8] = delay end
      return m
    end

    at = NOW; fresh(); install()
    inbox = { sale("Wait", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    eq(#sales(), 1, "takenT: the sale is booked")
    eq(sales()[1].inMail, NOW, "takenT: money still in the mail: waiting, by its send time")
    eq(sales()[1].takenT, nil, "takenT: not taken yet")
    at = NOW + 60; A.Mail.Scan(); A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].inMail, NOW, "takenT: still in the inbox with its money: still waiting")
    at = NOW + 600
    TakeInboxMoney(1)
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, NOW + 600, "takenT: the scan that finds the mail gone marks the time")
    eq(sales()[1].inMail, nil, "takenT: and nothing waits any more")
    local snapshot = sales()[1].takenT
    at = NOW + 900; A.Mail.Scan(); A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, snapshot, "takenT: a later scan changes nothing")

    -- money already taken when the mail is first seen (an empty header): no marker, the sale keeps its old behaviour
    at = NOW; fresh(); install()
    inbox = { paid("Empty", 100) }
    inbox[1].money = 0
    A.Events.Dispatch("MAIL_SHOW")
    eq(sales()[1].inMail, nil, "takenT: a mail with no money left has nothing waiting")
    eq(sales()[1].takenT, nil, "takenT: and no take time is invented")

    -- the invoice says the money comes later (moneyDelay): it is still to come
    at = NOW; fresh(); install()
    inbox = { paid("Delayed", 100, 3600) }
    A.Events.Dispatch("MAIL_SHOW")
    eq(sales()[1].inMail, NOW, "takenT: money delayed by the AH is waiting too")

    -- two identical mails, one taken: one take time
    at = NOW; fresh(); install()
    inbox = { sale("Twin", 100), sale("Twin", 100) }
    inbox[2].daysLeft = 30 - 300 / 86400
    A.Events.Dispatch("MAIL_SHOW")
    eq(#sales(), 2, "takenT: two identical sales")
    at = NOW + 400
    inbox = { inbox[2] }
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    local taken, waiting = 0, 0
    for _, r in ipairs(sales()) do
      if r.takenT then taken = taken + 1 end
      if r.inMail then waiting = waiting + 1 end
    end
    eq(taken, 1, "takenT: one of two identical mails left: one marked taken"); eq(waiting, 1, "takenT: the other still waits")

    -- an inbox that cannot be trusted marks nothing: a mail whose invoice has not loaded, or more mail than the list shows
    at = NOW; fresh(); install()
    inbox = { sale("Safe", 100), won("Unread", false) }
    A.Events.Dispatch("MAIL_SHOW")
    inbox = { won("Unread", false) }
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, nil, "takenT: a scan with an unread mail marks nothing"); eq(sales()[1].inMail, NOW, "takenT: still waiting")
    local rawNum = GetInboxNumItems
    at = NOW; fresh(); install()
    inbox = { sale("Many", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    function GetInboxNumItems() return #inbox, #inbox + 40 end
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, nil, "takenT: a list with more mail than it shows marks nothing")
    GetInboxNumItems = rawNum
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, NOW, "takenT: a complete list marks it")

    -- after a reload nothing is in memory: the stored marker alone is enough
    at = NOW; fresh(); install()
    inbox = { sale("Reload", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    A.Mail.Reset()
    at = NOW + 3000
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, NOW + 3000, "takenT: found again after a reload")

    -- another character's mail is not this character's: its sale keeps waiting
    at = NOW; fresh(); install()
    inbox = { sale("Other", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    sales()[1].char = "Elsewhere-Realm"
    A.Mail.Reset()
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, nil, "takenT: only the logged-in character's sales are marked")

    -- money that was never taken: a mail past its 30 days is gone without a take
    at = NOW; fresh(); install()
    inbox = { sale("Expired", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    at = NOW + 30 * 86400 + 3600 + 60
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, nil, "takenT: an expired mail has no take time"); eq(sales()[1].inMail, nil, "takenT: and no longer waits")

    -- the send time is an estimate: a mail taken a little before its 30 days are up is not taken to be expired
    at = NOW; fresh(); install()
    inbox = { sale("Late", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    at = NOW + 30 * 86400 + 60
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, NOW + 30 * 86400 + 60, "takenT: a mail gone at its 30 days by the estimate was taken")

    -- a cached inbox serves a stale daysLeft: hours later its send time estimate is hours off, and the mail is still there
    at = NOW; fresh(); install()
    inbox = { sale("Stale", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    at = NOW + 3 * 3600
    A.Mail.Scan()
    eq(#sales(), 1, "takenT: the stale inbox books no second sale")
    eq(sales()[1].inMail, NOW, "takenT: a mail 3 h off its estimate is still the sale's, still waiting")
    eq(sales()[1].takenT, nil, "takenT: and not taken")
    at = NOW + 3 * 3600 + 60
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1].takenT, NOW + 3 * 3600 + 60, "takenT: it is taken when the mail is gone")

    -- two identical sales five days apart: the mail left is the later sale's, whatever drift its estimate has
    at = NOW; fresh(); install()
    inbox = { sale("Twin", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    at = NOW + 5 * 86400
    local older, newer = inbox[1], sale("Twin", 100)
    older.daysLeft = 25 -- five days on, the first letter was sent at NOW
    inbox = { older, newer }
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(#sales(), 2, "takenT: two sales for two mails five days apart")
    at = NOW + 5 * 86400 + 3 * 3600 -- the cached inbox is 3 h stale by now
    inbox = { newer }
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    local waits, takenOld = 0, false
    for _, r in ipairs(sales()) do
      if r.inMail then waits = waits + 1; eq(r.inMail, NOW + 5 * 86400, "takenT: the sale that waits is the later one") end
      if r.takenT then takenOld = true end
    end
    eq(waits, 1, "takenT: one mail left: one sale waits"); eq(takenOld, true, "takenT: and the other was taken")

    -- a mail whose Classify throws is not read: the inbox is not the whole truth, so nothing is marked taken
    at = NOW; fresh(); install()
    inbox = { sale("Thrown", 100) }
    A.Events.Dispatch("MAIL_SHOW")
    local rawClassify2 = A.Mail.Classify
    A.Mail.Classify = function() error("boom") end
    at = NOW + 60
    A.Mail.Scan()
    A.Mail.Classify = rawClassify2
    eq(sales()[1].takenT, nil, "takenT: a mail that could not be classified marks nothing taken")
    eq(sales()[1].inMail, NOW, "takenT: the sale still waits")
    at = NOW + 120
    A.Mail.Scan()
    eq(sales()[1].inMail, NOW, "takenT: the next scan still finds the mail")

    -- a sale recorded from a mail an opener took before its invoice loaded: taken when it was recorded
    at = NOW; fresh(); install()
    inbox = { sale("Opener", 200, false) }
    A.Mail.Scan()
    at = NOW + 30
    TakeInboxMoney(1)
    inbox = {}
    A.Events.Dispatch("MAIL_INBOX_UPDATE")
    eq(sales()[1] and sales()[1].takenT, NOW + 30, "takenT: a provisional row is taken when its mail left")
    eq(sales()[1] and sales()[1].inMail, nil, "takenT: and is not waiting")
    time = rawT2
    inbox = {}
  end

  rawset(_G, "TakeInboxMoney", nil); rawset(_G, "AutoLootMailItem", nil)
  hooksecurefunc, GetTime = rawHook, nil
  GetInboxHeaderInfo, GetInboxInvoiceInfo = rawHeader, rawInvoice
  inbox = {}
end

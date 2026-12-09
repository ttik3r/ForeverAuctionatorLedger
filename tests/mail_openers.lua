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
  for k = -8, 8 do
    for _, gap in ipairs({ 0, 600, 1500 }) do
      local at = NOW + k * 300
      function time() return at end
      local label = " (clock " .. k * 300 .. " s, " .. gap .. " s apart)"
      fresh(); install()
      local a, b = sale("Twin", 100, false), sale("Twin", 300, false)
      b.daysLeft = 30 - gap / 86400
      inbox = { a, b }
      A.Mail.Scan()
      TakeInboxMoney(1); TakeInboxMoney(2)
      inbox = {}
      A.Events.Dispatch("MAIL_INBOX_UPDATE")
      eq(#A.DB.Get().sales, 2, "two prices, taken unread: two rows" .. label)
      -- the same two show again unread, are taken again: no extra row
      inbox = { sale("Twin", 100, false), sale("Twin", 300, false) }
      inbox[2].daysLeft = 30 - gap / 86400
      A.Mail.Scan(); TakeInboxMoney(1); TakeInboxMoney(2)
      inbox = {}
      A.Events.Dispatch("MAIL_INBOX_UPDATE")
      eq(#A.DB.Get().sales, 2, "shown and taken again: still two rows" .. label)

      -- one mail alone, shown again with its send time estimate moved by a cached inbox: one row
      fresh(); install()
      inbox = { sale("Solo", 100, false) }
      A.Mail.Scan()
      at = at + 600 -- cached inbox: daysLeft not refreshed, so the estimate moves
      A.Mail.Scan(); TakeInboxMoney(1)
      inbox = {}
      A.Events.Dispatch("MAIL_INBOX_UPDATE")
      eq(#A.DB.Get().sales, 1, "one mail, shown twice, taken: one row" .. label)
    end
  end
  time = rawTime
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

  rawset(_G, "TakeInboxMoney", nil); rawset(_G, "AutoLootMailItem", nil)
  hooksecurefunc, GetTime = rawHook, nil
  GetInboxHeaderInfo, GetInboxInvoiceInfo = rawHeader, rawInvoice
  inbox = {}
end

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
  eq(#db.purchases, 1, "burst: won mail recorded once")
  local prov
  for _, r in ipairs(db.sales) do if r.itemName == "Opener B" then prov = r end end
  eq(prov and prov.provisional, true, "provisional sale flagged")
  eq(prov and prov.gross, 195, "provisional gross = money taken")
  eq(prov and prov.qty, 2, "provisional count from subject")
  eq(db.purchases[1].provisional, true, "provisional purchase flagged")
  eq(db.purchases[1].itemName, "Opener C", "provisional purchase item")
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
  inbox = { won("Opener C") }
  A.Mail.Scan(); A.Mail.Scan()
  eq(#db.purchases, 1, "upgrade: purchase not duplicated")
  eq(db.purchases[1].provisional, nil, "upgrade: purchase flag cleared"); eq(db.purchases[1].price, 700, "upgrade: purchase price")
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

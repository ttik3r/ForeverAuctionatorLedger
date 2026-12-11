-- Summary toast after collecting mail (AHL-186): what one visit took, when the toast shows. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local MS = A.MailSummary
  local inbox = {}
  local raw = { GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItem, hooksecurefunc, C_Timer }
  function GetInboxHeaderInfo(i)
    local m = inbox[i]
    return nil, nil, m.sender, m.subject, m.money or 0, m.cod or 0, m.daysLeft or 29.5, false, false
  end
  function GetInboxInvoiceInfo(i) return inbox[i].invoice end
  function GetInboxItem(i) local m = inbox[i]; if m.item then return m.item, 1, nil, m.qty or 1 end end
  local timers = {}
  C_Timer = { NewTimer = function(sec, fn)
    local t = { sec = sec, fn = fn, Cancel = function(self) self.cancelled = true end }
    timers[#timers + 1] = t
    return t
  end }
  -- the idle timer elapses: run the live ones
  local function elapse() for _, t in ipairs(timers) do if not t.cancelled then t.cancelled = true; t.fn() end end end
  local function live() local n = 0; for _, t in ipairs(timers) do if not t.cancelled then n = n + 1 end end; return n end

  rawset(_G, "TakeInboxMoney", function() end)
  rawset(_G, "TakeInboxItem", function() end)
  rawset(_G, "AutoLootMailItem", function() end)
  function hooksecurefunc(owner, name, fn)
    local orig = owner[name]
    owner[name] = function(...) local r = orig(...); fn(...); return r end
  end
  fresh()
  MS.InstallHooks()
  local shown = {}
  local rawShow = MS.Show
  MS.Show = function(s) shown[#shown + 1] = s end

  local function sold(name, n, money, d) return { sender = "Auction House", subject = "Auction successful: " .. name .. (n and (" (" .. n .. ")") or ""), money = money, daysLeft = d } end
  local function back(kind, name, d) return { sender = "Auction House", subject = (kind == "expired" and "Auction expired: " or "Auction canceled: ") .. name, daysLeft = d } end
  local function rowOf(s, kind) for _, r in ipairs(s.rows) do if r.kind == kind then return r end end end

  -- A visit: two sales of one item, gold from an alt (money and item taken separately), a COD, a won item, one expired,
  -- one cancelled and a plain letter.
  A.Events.Dispatch("MAIL_SHOW")
  inbox = {
    sold("Linen Cloth", 20, 50000, 29.1), sold("Linen Cloth", 20, 50000, 29.2), sold("Rosecap", nil, 12345, 29.3),
    { sender = "Alt", subject = "gold", money = 1000000, item = "Bag", daysLeft = 29.4 },
    { sender = "Vendor", subject = "ore", cod = 30000, item = "Thorium Ore", qty = 20, daysLeft = 29.5 },
    { sender = "Auction House", subject = "Auction won: Silk Cloth (5)", daysLeft = 29.6 },
    back("expired", "Peacebloom", 29.7), back("cancelled", "Earthroot", 29.8),
    { sender = "Friend", subject = "hi", daysLeft = 29.9 },
  }
  TakeInboxMoney(1); TakeInboxMoney(2); TakeInboxMoney(3)
  TakeInboxMoney(4); TakeInboxItem(4, 1)
  TakeInboxItem(5, 1)
  AutoLootMailItem(6); AutoLootMailItem(7); AutoLootMailItem(8); AutoLootMailItem(9)
  eq(#shown, 0, "summary: nothing shown during the burst")
  eq(live(), 1, "summary: one idle timer for the burst")
  eq(timers[#timers].sec, MS.IDLE, "summary: timer waits the idle time")
  elapse()
  eq(#shown, 1, "summary: shown once after the burst")
  local s = shown[1]
  eq(s.mails, 9, "summary: every mail counted, the letter too")
  eq(#s.rows, 6, "summary: one row per kind, none for the letter")
  local order = {}
  for i, r in ipairs(s.rows) do order[i] = r.kind end
  eq(table.concat(order, ","), "sold,gold,cod,won,expired,cancelled", "summary: row order")
  local r = rowOf(s, "sold")
  eq(r.count, 3, "sold: count"); eq(r.money, 112345, "sold: money as taken")
  eq(#r.names, 2, "sold: same item merged"); eq(r.names[1].name, "Linen Cloth", "sold: first name"); eq(r.names[1].count, 40, "sold: counts summed")
  r = rowOf(s, "gold")
  eq(r.count, 1, "gold: money and item take count one mail"); eq(r.money, 1000000, "gold: money once"); eq(r.names[1].name, "Alt", "gold: sender")
  r = rowOf(s, "cod")
  eq(r.money, -30000, "cod: paid amount negative"); eq(r.names[1].name, "Thorium Ore", "cod: item"); eq(r.names[1].count, 20, "cod: item count")
  eq(rowOf(s, "won").money, nil, "won: no money"); eq(rowOf(s, "won").names[1].count, 5, "won: count from subject")
  eq(s.net, 112345 + 1000000 - 30000, "net: sold + gold - COD"); eq(s.cash, 3, "cash rows")

  -- the same take hooked twice (an opener calls _G and C_Mail) and a take after an inbox reload (new daysLeft,
  -- money already gone) add nothing
  TakeInboxMoney(1)
  inbox[4] = { sender = "Alt", subject = "gold", money = 0, item = "Bag", daysLeft = 29.35 }
  TakeInboxItem(4, 1)
  eq(live(), 0, "repeat takes: no new toast")
  eq(MS.Summary().mails, 9, "repeat takes: mail count unchanged")

  -- later takes in the same visit: the toast shows the visit so far
  inbox = { sold("Earthroot", nil, 2000, 28.0) }
  TakeInboxMoney(1)
  elapse()
  eq(#shown, 2, "second burst: shown again")
  eq(rowOf(shown[2], "sold").count, 4, "second burst: visit total")

  -- MAIL_CLOSED with a pending burst shows at once; without one it shows nothing
  inbox = { sold("Briarthorn", nil, 3000, 27.0) }
  TakeInboxMoney(1)
  A.Events.Dispatch("MAIL_CLOSED")
  eq(#shown, 3, "MAIL_CLOSED: pending burst shown at once")
  eq(live(), 0, "MAIL_CLOSED: idle timer cancelled")
  A.Events.Dispatch("MAIL_CLOSED")
  eq(#shown, 3, "MAIL_CLOSED: nothing pending, nothing shown")

  -- a new visit starts from zero; letters alone show nothing
  A.Events.Dispatch("MAIL_SHOW")
  eq(MS.Summary().mails, 0, "MAIL_SHOW: visit reset")
  inbox = { { sender = "Friend", subject = "hi", daysLeft = 20 }, { sender = "Friend", subject = "again", item = "Note", daysLeft = 21 } }
  AutoLootMailItem(1); TakeInboxItem(2, 1)
  A.Events.Dispatch("MAIL_CLOSED"); elapse()
  eq(#shown, 3, "letters only: no toast")

  -- one money row: its value equals the total
  A.Events.Dispatch("MAIL_SHOW")
  inbox = { sold("Mageroyal", nil, 5000, 25.0), { sender = "Auction House", subject = "Auction won: Swiftthistle", daysLeft = 25.1 } }
  TakeInboxMoney(1); AutoLootMailItem(2); elapse()
  eq(shown[4].cash, 1, "one money row"); eq(shown[4].net, 5000, "one money row: net")

  -- the setting off: no toast
  A.Events.Dispatch("MAIL_SHOW")
  A.DB.Get().settings.mailSummary = false
  inbox = { sold("Fadeleaf", nil, 7000, 24.0) }
  TakeInboxMoney(1); elapse()
  eq(#shown, 4, "setting off: no toast")
  A.DB.Get().settings.mailSummary = nil
  eq(MS.Enabled(A.DB.Get().settings), true, "setting: on by default")

  -- FAL-380: a player's mail (canReply) with an AH subject is gold, not a sale
  eq(MS.Classify({ subject = "Auction successful: Rosecap", money = 500, canReply = true }), "gold",
    "a player's mail with an AH subject is gold")
  eq(MS.Classify({ subject = "Auction successful: Rosecap", money = 500, canReply = false }), "sold",
    "the AH's own mail is a sale")

  -- invoice type names a sale whose subject is not readable as one
  A.Events.Dispatch("MAIL_SHOW")
  inbox = { { sender = "Auction House", subject = "???", money = 900, daysLeft = 23, invoice = "seller" } }
  TakeInboxMoney(1); elapse()
  eq(rowOf(shown[5], "sold").money, 900, "invoice seller: counted as sold")

  MS.Show = rawShow
  MS.Reset()
  rawset(_G, "TakeInboxMoney", nil); rawset(_G, "TakeInboxItem", nil); rawset(_G, "AutoLootMailItem", nil)
  GetInboxHeaderInfo, GetInboxInvoiceInfo, GetInboxItem, hooksecurefunc, C_Timer = raw[1], raw[2], raw[3], raw[4], raw[5]
  inbox = {}
end

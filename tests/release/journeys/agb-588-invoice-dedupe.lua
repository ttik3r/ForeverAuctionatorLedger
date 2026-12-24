-- Identical Auction House letters sent within a minute of each other are each recorded once (AGB-588): six buyouts
-- of the same stack at the same price, taken in two trips to the mailbox, are six purchases, and reading the mail
-- again over many scans does not add more.
local LINEN, PRICE = 2589, 350

-- A buyer invoice that reached the mailbox secs ago (the client shows days left, so the send time follows).
local function invoice(P, secs)
  local name = C_Item.GetItemNameByID(LINEN)
  P.mail.add { sender = "Auction House", subject = AUCTION_WON_MAIL_SUBJECT:format(name), items = { { LINEN, 1 } },
    daysLeft = 30 - secs / 86400, invoice = { "buyer", name, "Rowan", PRICE, PRICE, 0, 0, 0, 0, 0, 1 } }
end

-- The player reads every letter and takes what is attached, then leaves the mailbox.
local function collect(P)
  P.escape()
  P.mail.open()
  P.wait(0.2)
  local seen = {}
  for _, letter in ipairs(P.mail.list()) do
    seen[letter.subject] = (seen[letter.subject] or 0) + 1
    P.click({ text = letter.subject, within = InboxFrame, n = seen[letter.subject] })
  end
  P.wait(0.2)
  for i = #P.mail.list(), 1, -1 do
    local m = P.mail.list()[i]
    if m.money > 0 or #m.items > 0 then P.mail.clickTake(i); P.wait(0.2) end
  end
  P.mail.close()
end

return {
  name = "agb-588-invoice-dedupe",
  title = "Six identical buyouts taken in two trips to the mailbox are six purchases, and a mail read again is not recorded twice",
  covers = { "agb-588-invoice-dedupe" },
  features = { "What gets counted", "Activity" },
  boot = { data = "empty", pro = false },
  run = function(P)
    local db = P.db()
    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("Four buyouts of the same stack arrive within 12 seconds; the player takes them")
    for _, secs in ipairs({ 12, 10, 1, 0 }) do invoice(P, secs) end
    collect(P)
    P.eq(#db.purchases, 4, "the four invoices are four purchases")
    P.eq(#P.mail.list(), 0, "every letter was taken")

    P.step("Forty seconds later two more of them arrive, sent 37 and 39 seconds after the fourth; the player takes them")
    P.wait(40)
    invoice(P, 3); invoice(P, 1)
    collect(P)
    P.eq(#db.purchases, 6, "the two later invoices are recorded: six purchases, one per mail")

    P.step("Six more arrive and wait in the mailbox through repeated visits: each is recorded once")
    for _, secs in ipairs({ 30, 28, 19, 18, 3, 1 }) do invoice(P, secs) end
    P.mail.open(); P.wait(5); P.mail.close()
    P.mail.open(); P.wait(20); P.mail.close()
    P.eq(#db.purchases, 6, "letters left unread are not purchases yet")
    collect(P)
    P.eq(#db.purchases, 12, "each of the six is one purchase, none twice and none lost")
    local costs = 0
    for _, r in ipairs(db.purchases) do costs = costs + (r.price or 0) end
    P.eq(costs, 12 * PRICE, "every purchase keeps its own price")
  end,
}

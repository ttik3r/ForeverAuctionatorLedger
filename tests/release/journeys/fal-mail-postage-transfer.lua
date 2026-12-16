-- Gold mailed to one of your own characters: the postage is the postage (the client's price can count the gold in), and
-- the gold is a transfer even when the alt is known by its first name only and the mail goes to "First Surname". A save
-- the old recorder wrote (the postage line equal to the gold) is repaired at the next login.
local function plain(P, s) return (P.Ids.plain(s or "")) end

local function sourceRow(P, key)
  for _, r in ipairs(P.view().pages.ledger.sourceRows) do
    if r:IsShown() and r.d and r.d.key == key then return r end
  end
end

return {
  name = "fal-mail-postage-transfer",
  title = "A player mails gold to an alt with its surname: one transfer and the postage, no gold counted twice",
  covers = { "fal-mail-postage-transfer" },
  features = { "What gets counted", "Activity" },
  boot = { data = "empty", pro = false },
  phases = { function(P)
    local A = P.A
    local gold, postage = 70000, 30

    P.step("Finish first login; an alt the ledger knows by its first name only")
    P.wait(3.5)
    P.click("Skip setup")
    -- the client answered the alt's surname as its realm when it logged in, before any record had its full name
    P.game("the alt Corin logged in once", function() P.db().gold["Corin-Duskmane"] = { [A.Wallet.DayOf(time())] = 1 } end)
    P.game("the send window holds 7g and no item; the client's price counts the gold in", function()
      rawset(_G, "GetSendMailMoney", function() return gold end)
      rawset(_G, "GetSendMailCOD", function() return 0 end)
      rawset(_G, "GetSendMailPrice", function() return gold end)
      rawset(_G, "HasSendMailItem", function() return false end)
    end)

    P.step("Mail 7g to the alt by its full name")
    P.escape()
    P.mail.open()
    P.click({ text = "Send Mail", within = MailFrame })
    P.type(SendMailNameEditBox, "Corin Duskmane")
    P.press("send the mail", SendMail, "Corin Duskmane", "Gold for you", "")
    P.money(-(gold + postage))
    P.mail.close()
    local by = {}
    for _, r in ipairs(P.db().other) do by[r.source] = r.amount end
    P.eq(by["To Corin Duskmane: Gold for you"], -gold, "the gold sent is recorded once")
    P.eq(by["Postage to Corin Duskmane"], -postage, "the postage is 30c, not the gold sent")
    local kinds = {}
    for _, r in ipairs(A.Other.Rows(P.db(), "all", nil, time())) do kinds[r.source] = r.kind end
    P.eq(kinds["To Corin Duskmane: Gold for you"], "transfer", "gold to the alt by its full name is a transfer")
    P.eq(kinds["Postage to Corin Duskmane"], "mail", "its postage stays mail")

    P.step("Activity shows the two lines")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.other)
    P.see("To Corin Duskmane: Gold for you")
    P.see("Postage to Corin Duskmane")
    P.look("Other activity after mailing an alt")

    P.step("Where gold came from: the postage is the only mail spending")
    P.open("ledger")
    P.see("Where gold came from")
    local mail = sourceRow(P, "mail")
    if P.expect(mail, "a Mail row is listed") then
      P.eq(mail.d.out, postage, "Mail OUT is the postage alone")
      P.eq(plain(P, mail.out:GetText()), plain(P, A.Util.CoinsShort(-postage)), "the Mail row shows the postage")
    end
    local transfer = sourceRow(P, "transfer")
    if P.expect(transfer, "a Transfers row is listed") then
      P.eq(transfer.d.out, gold, "Transfers OUT is the gold sent")
    end
    P.look("Where gold came from after mailing an alt")

    P.step("A save from the old version: an earlier send's postage line holds the gold")
    P.game("the old recorder saved a 5g send to the alt as two 5g mail lines", function()
      local db, t = P.db(), time() - 3600
      local me = A.Util.Char()
      local function put(char, amount, source)
        local r = A.DB.Stamp({ kind = "mail", amount = amount, source = source, t = t })
        r.char = char
        db.other[#db.other + 1] = r
      end
      put(me, -50000, "To Corin Duskmane: older")
      put(me, -50000, "Postage to Corin Duskmane")
      put("Corin-Duskmane", 50000, me:match("^[^%-]+") .. ": older")
      put("Corin-Duskmane", gold, me:match("^[^%-]+") .. ": Gold for you")
      db.applied.sendPostage2 = nil -- the repair has not run on this save yet
    end)
  end, function(P)
    local gold, older, postage = 70000, 50000, 30
    P.step("After the reload: Where gold came from over 7 days")
    P.open("ledger")
    P.choose(P.view().rangeDrop, "7 days")
    P.see("Where gold came from")
    P.eq(P.db().applied.sendPostage2, true, "the login repair ran")
    local mail = sourceRow(P, "mail")
    if P.expect(mail, "a Mail row is listed") then
      P.eq(mail.d.out, 2 * postage, "Mail OUT is the two postages alone, the old one repaired")
    end
    local transfer = sourceRow(P, "transfer")
    if P.expect(transfer, "a Transfers row is listed") then
      P.eq(transfer.d.out, gold + older, "Transfers OUT is the gold sent")
      P.eq(transfer.d.inn, gold + older, "Transfers IN balances it")
    end
    P.look("Where gold came from after the login repair")
  end },
}

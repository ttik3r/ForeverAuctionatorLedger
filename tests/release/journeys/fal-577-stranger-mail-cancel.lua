-- Gold mailed to a stranger: the client asks to confirm (the secure-transfer dialog). Cancel there sends nothing and
-- books nothing; Accept sends the mail, which books once, with nothing left Unattributed.
local function mailLines(P)
  local n, unattributed = 0, 0
  for _, r in ipairs(P.db().other) do
    if r.source == "Unattributed" then unattributed = unattributed + 1
    elseif r.kind == "mail" then n = n + 1 end
  end
  return n, unattributed
end

return {
  name = "fal-577-stranger-mail-cancel",
  title = "A player mails gold to a stranger, cancels at the confirm dialog, then sends it: booked once, after the send",
  covers = { "fal-577-stranger-mail-cancel" },
  features = { "What gets counted", "Activity" },
  boot = { data = "empty", pro = false },
  phases = { function(P)
    local gold, postage = 50000, 30

    P.step("Finish first login; the send window holds 5g and no item")
    P.wait(3.5)
    P.click("Skip setup")
    P.game("the send window holds 5g and no item", function()
      rawset(_G, "GetSendMailMoney", function() return gold end)
      rawset(_G, "GetSendMailCOD", function() return 0 end)
      rawset(_G, "GetSendMailPrice", function() return postage end)
      rawset(_G, "HasSendMailItem", function() return false end)
    end)

    P.step("Mail 5g to a stranger and press Cancel at the confirm dialog")
    P.escape()
    P.mail.open()
    P.click({ text = "Send Mail", within = MailFrame })
    P.type(SendMailNameEditBox, "Strangerguy")
    P.press("send the mail", SendMail, "Strangerguy", "Thanks", "")
    P.event("SECURE_TRANSFER_CONFIRM_SEND_MAIL") -- the dialog shows; Cancel only hides it, no event
    P.wait(10)
    local n, unattributed = mailLines(P)
    P.eq(n, 0, "the cancelled send books no mail line")
    P.eq(unattributed, 0, "and nothing is Unattributed: no money moved")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.other)
    P.notSee("To Strangerguy: Thanks")
    P.notSee("Postage to Strangerguy")
    P.look("Other activity after a cancelled send to a stranger")

    P.step("Send it again and press Accept")
    P.press("send the mail", SendMail, "Strangerguy", "Thanks", "")
    P.event("SECURE_TRANSFER_CONFIRM_SEND_MAIL")
    P.wait(4) -- Accept unlocks after 3 s
    P.event("MAIL_SEND_SUCCESS")
    P.money(-(gold + postage))
    P.wait(10)
    P.mail.close()
    n, unattributed = mailLines(P)
    P.eq(n, 2, "the accepted send books the gold and the postage once")
    P.eq(unattributed, 0, "its money change is the send's, not Unattributed")
    P.open("activity")
    P.click(P.view().pages.activity.viewButtons.other)
    P.see("To Strangerguy: Thanks")
    P.see("Postage to Strangerguy")
    P.look("Other activity after an accepted send to a stranger")
  end },
}

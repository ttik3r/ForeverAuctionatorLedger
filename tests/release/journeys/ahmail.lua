-- Auction House mail: only the Auction House's own letters move the ledger (FAL-380).
local function posting(P, auctionID)
  for _, p in pairs(P.db().postings) do if p.auctionID == auctionID then return p end end
end

return {
  {
    name = "ah-mail-only-from-the-ah",
    title = "A cancel lands on the stack the player cancelled; a player's fake AH letter and an outbid refund are not AH records or mail income",
    covers = { "fal-380-ah-mail" },
    features = { "Selling", "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local db = P.db()
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.escape()

      P.step("Post two identical Runecloth stacks and cancel the second one, for a 2s fee")
      P.bagAdd(14047, 2)
      P.ah(true)
      local first = P.ahPost(14047, 1, 30000, { deposit = 150 })
      P.wait(1)
      local second = P.ahPost(14047, 1, 30000, { deposit = 150 })
      P.wait(1)
      local pFirst, pSecond = posting(P, first), posting(P, second)
      if not P.expect(pFirst and pSecond, "both posts are recorded") then return end
      P.ahCancel(second, { fee = 200 })
      P.wait(1)
      P.ah(false)

      P.step("A player mails fake Auction House letters with gold, and a bid comes back as an outbid refund")
      P.mail.add { sender = "Griefer", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Runecloth"), money = 50000 }
      P.mail.add { sender = "Griefer", subject = AUCTION_SOLD_MAIL_SUBJECT:format("Runecloth"), money = 30000 }
      P.mail.add { sender = "Auction House", subject = AUCTION_OUTBID_MAIL_SUBJECT:format("Silk Cloth"), money = 12000 }

      P.step("Take everything from the mailbox")
      P.escape()
      P.mail.open()
      P.wait(0.2)
      for i = #P.mail.list(), 1, -1 do
        local m = P.mail.list()[i]
        if m.money > 0 or #m.items > 0 then P.mail.clickTake(i); P.wait(0.2) end
      end
      P.mail.close()
      P.eq(#P.mail.list(), 0, "every letter was taken")

      P.step("The ledger holds the real cancel only, on the cancelled stack, with its fee")
      P.eq(#db.failures, 1, "one failure: the real cancel, not the player's fake expiry")
      local f = db.failures[1]
      P.expect(f and f.kind == "cancelled" and f.postingId == pSecond.id, "the cancel closes the stack the player cancelled")
      P.eq(f and f.fee, 200, "the cancel carries its 2s fee")
      P.eq(pFirst.state, "open", "the other Runecloth stack is still on the AH")
      P.eq(#db.sales, 0, "the player's fake sold letter records no sale")

      P.step("Other activity: the player's gold is mail income, the outbid refund is not")
      local mail, refund = 0, false
      for _, r in ipairs(db.other) do
        if r.kind == "mail" then mail = mail + r.amount end
        if r.amount == 12000 then refund = true end
      end
      P.eq(mail, 80000, "both of the player's letters count as mail gold")
      P.expect(not refund, "the outbid refund is not income")
      P.open("activity")
      P.click(P.view().pages.activity.viewButtons.other)
      P.see("Griefer: " .. AUCTION_EXPIRED_MAIL_SUBJECT:format("Runecloth"), "the fake expiry letter reads as mail")
      P.notSee("Outbid on Silk Cloth", "no row for the outbid refund")
      P.look("Other activity after the mailbox")
    end,
  },
}

-- The Ledger's Gold on hand footer compares each character's wallet with its own records over one span: a character
-- first seen inside the range adds nothing, a sale's money counts when it is taken from the mail, and a sale still
-- in the mailbox shows as "In the mail" instead of as gold nobody explains.
local function plain(P, s) return (P.Ids.plain(s or "")) end

local function tipHas(P, f, label)
  local tip = P.hover(f)
  P.expect(tip and tip:find(label, 1, true), "the tooltip says " .. label, tip)
end

return {
  name = "agb-gold-footer",
  title = "A player sells on the AH and meets a new alt: Not explained stays 0, the mail's gold is named, then taken",
  covers = { "agb-gold-footer", "agb-589-footer-old-sales" },
  features = { "What gets counted", "Selling" },
  boot = { data = "empty", pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local page = view.pages.ledger
    local db = P.db()
    local suffix = A.Util.Char():match("%-(.*)$")
    local today = A.Wallet.DayOf(time())
    local function sources()
      return A.DeskData.Sources(db, "7d", nil, time(), A.UI.Extra())
    end

    P.step("Finish first login; the wallet had this much a week ago")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    P.game("the character's gold from before the range", function() db.gold[A.Util.Char()][today - 8] = GetMoney() end)

    P.step("A buyer wins a Runecloth sale; the letter holds the money and the player opens the mailbox")
    P.ahSell(14047, 1, 30000, 150)
    P.escape()
    P.mail.open()
    P.wait(0.2)
    P.click({ text = P.mail.list()[1].subject, within = InboxFrame })
    P.wait(1)
    local sale = db.sales[1]
    if not P.expect(sale, "the sale is booked from the letter") then return end
    P.expect(type(sale.inMail) == "number" and sale.takenT == nil, "its money is marked as waiting in the mail")
    local cash = 30000 - 1500 + 150

    P.step("A new alt logged in today with a first reading and 47000 copper of records the reading already holds")
    P.game("the alt's first snapshot and its first-day records", function()
      local alt = "Newalt-" .. suffix
      db.gold[alt] = { [today] = 46000 }
      local r = A.DB.Stamp({ kind = "loot", amount = 47000, source = "First day loot", char = alt, t = time() - 60 })
      db.other[#db.other + 1] = r
      A.Data.Changed()
    end)
    P.open("ledger")
    P.choose(view.rangeDrop, "7 days")
    local S = sources()
    P.eq(S.unexplained, 0, "Not explained is 0: the alt adds nothing and the mailbox money is not a gap")
    P.eq(S.inMail, cash, "the sale money in the mail is reported")
    if P.expect(page.sourceFoot:IsVisible(), "the footer is drawn") then
      P.expect(plain(P, page.sourceFoot.text:GetText()):find("in the mail", 1, true), "the footer says what is in the mail",
        page.sourceFoot.text:GetText())
      tipHas(P, page.sourceFoot, "In the mail")
    end
    P.look("Gold on hand with sale money in the mail")

    P.step("The player goes back to the mailbox and takes the money")
    P.mail.close()
    P.escape()
    P.mail.open()
    P.wait(0.2)
    P.expect(sale.inMail ~= nil and sale.takenT == nil, "a scan that still finds the letter with its money takes nothing")
    P.mail.clickTake(1)
    P.wait(1)
    P.mail.close()
    P.open("ledger")
    P.expect(sale.inMail == nil and type(sale.takenT) == "number", "the sale now carries the time its money was taken")
    S = sources()
    P.eq(S.held, cash, "the wallet holds the sale money")
    P.eq(S.unexplained, 0, "Not explained is still 0")
    P.eq(S.inMail, nil, "nothing is in the mail any more")
    P.expect(not plain(P, page.sourceFoot.text:GetText()):find("in the mail", 1, true), "the footer no longer names the mail")
    P.look("Gold on hand after the mail was taken")
  end,
}

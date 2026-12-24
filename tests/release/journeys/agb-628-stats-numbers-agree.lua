-- AGB-628: Stats numbers match the pages they open. Postings shows the sale rate with its formula and no Expiry bar
-- (it was 100% minus the sale rate), the Money list figure is the all-gold total the page leads with, and the
-- waterfall's deposits row reads refunded - paid.
local RUNECLOTH, DEPOSIT = 14047, 1000

return {
  name = "agb-628-stats-numbers-agree",
  title = "A player who sold one Runecloth and saw two expire reads the same numbers in the Stats list and on its pages",
  covers = { "agb-628-stats-numbers-agree" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    local L = A.L

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("Post three Runecloth; one sells and two expire, all mail taken")
    P.bagAdd(RUNECLOTH, 3)
    P.ah(true)
    for _ = 1, 3 do
      P.ahPost(RUNECLOTH, 1, 30000, { deposit = DEPOSIT })
      P.wait(1)
    end
    P.ahSell(RUNECLOTH, 1, 30000, DEPOSIT)
    P.ah(false)
    for _ = 1, 2 do
      P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Runecloth"), items = { { RUNECLOTH, 1 } } }
    end
    P.mail.open()
    P.wait(0.2)
    for i = #P.mail.list(), 1, -1 do P.mail.clickTake(i); P.wait(0.2) end
    P.mail.close()
    P.eq(#P.db().sales, 1, "one sale recorded"); P.eq(#P.db().failures, 2, "two expiries recorded")

    P.step("Stats > Postings: the sale rate with its formula, no Expiry bar")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.listings)
    P.wait(0.2)
    P.see(L["Sale rate"], "the sale rate bar is there")
    P.see(L["Cancelled / closed"], "the cancel bar says what it divides by")
    P.notSee("Expiry rate", "no Expiry bar: it only mirrored the sale rate")
    P.see(L["Sale rate = sold / (sold + expired); cancels don't count."], "the note gives the formula")
    P.look("Postings rates")

    P.step("Stats > Money: the list figure is the page's all-gold total; deposits read refunded - paid")
    local flow = A.StatsMore.GoldFlow(A.DB.Get(), A.UI.Range(), A.UI.state.char, time(), nil)
    P.eq(P.Ids.plain(page.rows.money.head:GetText() or ""), P.Ids.plain((A.Stats.SignedCoins(flow.total.net))),
      "the Money list figure is the all-gold total")
    P.click(page.rows.money)
    P.wait(0.2)
    P.see(L["Deposits (refunded - paid)"], "the deposits row says which way it counts")
    P.look("Money waterfall")
  end,
}

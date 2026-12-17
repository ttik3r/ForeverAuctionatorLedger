-- The Stats section list's Results figure (the top change's impact) fits its narrow cell at the smallest window and the
-- largest text: under 1g it shows whole silver, as the Crafts figure does, and the Results page keeps the copper.
local RUNECLOTH, DEPOSIT, POSTS = 14047, 1000, 5

return {
  name = "stats-results-headline",
  title = "A player whose Runecloth keeps expiring reads the Results figure in the Stats list whole at the largest text",
  covers = { "rel-017-stats-head-trunc" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A, U = P.A, P.A.Util
    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("Post Runecloth five times at a 10s deposit; every auction expires and comes back by mail")
    P.bagAdd(RUNECLOTH, POSTS)
    P.ah(true)
    for _ = 1, POSTS do
      P.ahPost(RUNECLOTH, 1, 30000, { deposit = DEPOSIT })
      P.wait(1)
    end
    P.ah(false)
    for _ = 1, POSTS do
      P.mail.add { sender = "Auction House", subject = AUCTION_EXPIRED_MAIL_SUBJECT:format("Runecloth"), items = { { RUNECLOTH, 1 } } }
    end
    P.mail.open()
    P.wait(0.2)
    for i = #P.mail.list(), 1, -1 do P.mail.clickTake(i); P.wait(0.2) end
    P.mail.close()
    P.eq(#P.db().failures, POSTS, "five expiries recorded")

    P.step("Stats: the Results figure is the weekly deposit loss in whole silver")
    P.open("stats")
    local page = P.view().pages.stats
    local c = A.Results.Cached(A.DB.Get(), A.UI.Range(), A.UI.state.char, time(), nil).changes[1]
    if not P.expect(c and c.perWeek and c.impact > 0 and c.impact < 10000, "the top change is a weekly loss under 1g", c and tostring(c.impact)) then return end
    local head = page.rows.results.head
    local want = U.CoinsUnit(c.impact) .. A.L["/week"]
    P.eq(P.Ids.plain(head:GetText() or ""), P.Ids.plain(want), "the list shows whole silver a week")
    P.expect(not tostring(head:GetText()):find("Copper", 1, true), "and no copper coin", tostring(head:GetText()))

    P.step("the figure is whole at the smallest window and the largest text")
    P.size(840, 498)
    P.textSize("largest")
    P.look("Stats list, smallest window, largest text")
    local lay = P.PG.textLayout(head, head:GetWidth())
    P.expect(lay and not lay.cut, "the Results figure is cut: " .. P.Ids.plain(head:GetText() or ""))

    P.step("the Results page keeps the copper")
    P.click(page.rows.results)
    local top = page.sections.results.changes[1]
    P.expect(top and top:IsVisible(), "the top change is on the Results page")
    P.eq(P.Ids.plain(top.impact:GetText() or ""), P.Ids.plain(U.CoinsShort(c.impact) .. A.L["/week"]), "its impact keeps the copper")
  end,
}

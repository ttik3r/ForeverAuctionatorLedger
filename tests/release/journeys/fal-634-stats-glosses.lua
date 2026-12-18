-- FAL-634: Stats says what its figures are. A list row's tooltip glosses its figure, sections not opened yet say so
-- instead of "-", Failed postings leads with its total, By item explains its * and ! marks.
local RUNECLOTH, DEPOSIT = 14047, 1000

return {
  name = "fal-634-stats-glosses",
  title = "A player who sold one Runecloth and saw two expire can tell what each Stats figure and mark means",
  covers = { "fal-634-stats-glosses" },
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

    P.step("Stats list: hovering a row says what its figure is; each row has its own gloss")
    P.open("stats")
    local page = P.view().pages.stats
    P.eq(P.hover(page.rows.money):find(L["Net gold in this range, all sources"], 1, true) ~= nil, true, "Money's row glosses its figure")
    P.eq(P.hover(page.rows.fees):find(L["Fees paid: AH cut, lost deposits and cancel fees"], 1, true) ~= nil, true, "Fees' row glosses its figure")
    P.unhover()
    for _, d in ipairs(A.Stats.SECTIONS) do -- every figure on the list says what it is
      local row = page.rows[d.key]
      local head = P.Ids.plain(row.head:GetText() or "")
      if row:IsShown() and head ~= "" and head ~= "-" then
        local tip = P.hover(row) or ""
        P.expect(row.headTip ~= nil and tip:find(row.headTip, 1, true) ~= nil, "the " .. d.key .. " row's tooltip says what '" .. head .. "' is", tip .. " || " .. tostring(row.headTip))
      end
    end
    P.unhover()

    P.step("Overview counts days with activity; Postings names what it matched")
    P.click(page.rows.overview)
    P.wait(0.2)
    P.click(page.rows.listings)
    P.wait(0.2)
    P.see(L["Sales matched to a posting"], "Postings says the sales are matched to a posting")

    P.step("Failed postings leads with its total, deposits and cancel fees")
    P.click(page.rows.losses)
    P.wait(0.2)
    P.see(L["%s expired, %s cancelled"]:format(2, 0), "the counts sit under the total")
    P.look("Failed postings")

    P.step("By item explains its marks")
    P.click(page.rows.items)
    P.wait(0.2)
    P.see(L["* cost is not from your purchases (set by you or estimated).   ! stop posting: it keeps losing deposits (30 days)."], "the legend names * and !")
  end,
}

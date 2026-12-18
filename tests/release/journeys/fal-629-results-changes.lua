-- FAL-629: Stats > Results keeps weekly leaks and aged stock apart. "What to change, last 30 days" ranks only gold lost
-- per week; "Aged stock to sell, held now" ranks stock by its value, and leaves out bound units (they can never go on
-- the AH) while the Drains aging rows still count them.
local RUNECLOTH = 14047
local SWORD = 15210 -- Raider Shortsword: gear with an Auctionator price and a vendor price in the playground world
local DAY = 86400

return {
  name = "fal-629-results-changes",
  title = "A player holding old Runecloth and a worn sword reads what to sell on Stats > Results, apart from the weekly leaks",
  covers = { "fal-629-results-changes" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("Bought 20 Runecloth and the swords three weeks ago; the newest sword is worn, so it is soulbound")
    P.open("bags")
    P.wait(4) -- the login bag scan
    local free = (P.db().inv[A.Util.Char()].bags or {})[SWORD] or 0 -- swords already carried, never worn
    P.bagAdd(RUNECLOTH, 20)
    P.bagAdd(SWORD, 1, nil, true)
    P.wait(1)
    P.eq(((P.db().inv[A.Util.Char()].bound or {}).bags or {})[SWORD], 1, "the bag scan counts the worn sword as bound")
    P.game("the purchases three weeks ago", function()
      local t = time() - 21 * DAY
      A.Purchase.Record({ itemName = "Runecloth", itemID = RUNECLOTH, qty = 20, price = 20 * 1500, t = t })
      A.Purchase.Record({ itemName = "Raider Shortsword", itemID = SWORD, qty = free + 1, price = (free + 1) * 900000, t = t })
    end)
    P.wait(0.5)

    P.step("Stats > Results: nothing leaks gold weekly, and the Runecloth is the aged stock to sell")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.results)
    local rs = page.sections.results
    P.see("What to change, last 30 days")
    P.see("Nothing to change")
    P.see("Aged stock to sell, held now")
    P.see("Aging stock held now")
    local R = rs.Data()
    P.eq(#R.changes, 0, "no weekly leak")
    P.eq(R.aged[1] and R.aged[1].itemID, RUNECLOTH, "the Runecloth tops the aged stock to sell")
    P.expect(rs.aged[1]:IsVisible(), "its row is on the page")
    P.expect(not (rs.aged[1].impact:GetText() or ""):find(A.L["/week"], 1, true), "its figure is a value, not per week",
      rs.aged[1].impact:GetText())

    P.step("the worn sword is aging stock in Drains, never stock to sell")
    local bound
    for _, r in ipairs(R.drains.aging.rows) do if r.bound and r.itemID == SWORD then bound = r end end
    P.expect(bound, "the soulbound sword counts as aging stock")
    local freeRows, listed = 0, 0
    for _, r in ipairs(R.drains.aging.rows) do if r.itemID == SWORD and not r.bound then freeRows = freeRows + 1 end end
    for _, c in ipairs(R.aged) do if c.itemID == SWORD then listed = listed + 1 end end
    P.eq(listed, freeRows, "only the swords never worn can be aged stock to sell")
    P.look("Stats > Results with aged stock and no weekly leak")

    P.step("the Desk's next-move tile falls back to the aged stock")
    P.open("ledger")
    P.see("Runecloth")
    local page = P.view().pages.ledger
    local title = P.Ids.plain(page.tiles[5].label:GetText() or "")
    P.expect(title:find("Next move", 1, true) and not title:find(" · ", 1, true),
      "the tile names no range: its lists are the last 30 days and the stock held now", title)
    local tip = P.hover(page.change)
    P.expect(tip and tip:find("Aged stock to sell, held now", 1, true) and not tip:find(" · ", 1, true),
      "hovering it lists the aged stock under its heading, with no range in the title", tip)
    P.unhover()
  end,
}

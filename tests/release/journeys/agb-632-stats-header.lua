-- AGB-632: the Stats header names the auction house picked in Filters, the Filters menu has Character and Auction
-- house headings, and Capital, Characters and Before & after say what they cover instead of a range and character they ignore.
local RUNECLOTH, DEPOSIT = 14047, 1000

return {
  name = "agb-632-stats-header",
  title = "A player who sold on the AH picks it in Filters and reads it in the Stats header, and sees Capital, Characters and Before & after name their own scope",
  covers = { "agb-632-stats-header" },
  features = { "Stats" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    local L = A.L

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("Post one Runecloth and sell it")
    P.bagAdd(RUNECLOTH, 1)
    P.ah(true)
    P.ahPost(RUNECLOTH, 1, 30000, { deposit = DEPOSIT })
    P.wait(1)
    P.ahSell(RUNECLOTH, 1, 30000, DEPOSIT)
    P.ah(false)
    P.mail.open()
    P.wait(0.2)
    for i = #P.mail.list(), 1, -1 do P.mail.clickTake(i); P.wait(0.2) end
    P.mail.close()
    P.eq(#P.db().sales, 1, "one sale recorded")

    P.step("Stats > Money: the header reads the range and all characters")
    P.open("stats")
    local page = P.view().pages.stats
    local function header() return P.Ids.plain(page.header.sub:GetText() or "") end
    P.click(page.rows.money)
    P.wait(0.2)
    local range = A.UI.RANGE_NAME[A.UI.Range()]
    P.expect(header():find(range, 1, true) and header():find(L["all characters"], 1, true), "range and all characters", header())
    P.expect(not header():find(" AH", 1, true), "no auction house named yet", header())

    P.step("Filters: the menu has a Character and an Auction house heading; pick the auction house")
    P.click(P.view().filters)
    local labels = {}
    for _, e in ipairs(P.menu()) do labels[#labels + 1] = e.label end
    P.expect(labels[1] == L["Character"], "the menu opens on the Character heading", table.concat(labels, " | "))
    local at
    for i, l in ipairs(labels) do if l == L["Auction house"] then at = i end end
    P.expect(at ~= nil and labels[at + 1] == L["All available"], "the Auction house heading sits over its choices", table.concat(labels, " | "))
    local house = at and labels[at + 2]
    if not P.expect(house ~= nil, "Filters lists an auction house", table.concat(labels, " | ")) then P.escape(); return end
    P.pick(house)
    P.wait(0.3)
    local chip = L["%s AH"]:format(house)
    P.expect(header():find(chip, 1, true), "the header names the auction house", header())
    P.expect(header():find(range, 1, true) and header():find(L["all characters"], 1, true), "and keeps the range and the character", header())
    P.look("Stats header with an auction house")

    P.step("Capital, Characters and Before & after say what they cover")
    P.click(page.rows.capital); P.wait(0.2)
    P.expect(header():find(L["Stock now"], 1, true) and header():find(L["all characters"], 1, true), "Capital: Stock now and the character", header())
    P.expect(not header():find(range, 1, true) and not header():find(chip, 1, true), "Capital: no range, no auction house", header())
    P.click(page.rows.chars); P.wait(0.2)
    P.expect(header():find(L["Net worth now"], 1, true) and header():find(chip, 1, true), "Characters: Net worth now, and the auction house its AH part follows", header())
    P.click(page.rows.flips); P.wait(0.2)
    P.expect(header():find(range, 1, true) and not header():find(chip, 1, true), "Flips: the range, no auction house", header())
    P.click(page.rows.crafts); P.wait(0.2)
    P.expect(header():find(range, 1, true) and header():find(chip, 1, true), "Crafts: the range and the auction house", header())
    P.click(page.rows.phases); P.wait(0.2)
    P.expect(header():find(L["Account-wide"], 1, true), "Before & after: account-wide", header())
    P.expect(not header():find(L["all characters"], 1, true) and not header():find(chip, 1, true), "Before & after: no character, no auction house", header())
    P.look("Stats before & after header")
  end,
}

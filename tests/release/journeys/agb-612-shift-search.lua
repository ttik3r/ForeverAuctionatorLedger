-- AGB-612: with the Auction House open, a Shift-click on an item in the window (an Activity row) or on a bag or chat link
-- while the window is open searches it on Auctionator's Shopping tab and the page stays. A plain click still opens the
-- item beside the window; with the AH closed a Shift-click searches nothing.
local LINEN = "|cffffffff|Hitem:2589::::::::|h[Linen Cloth]|h|r"

local function itemRow(P, list)
  local best
  for _, c in ipairs(P.all({ within = list.frame })) do
    local d = c.f.data
    if d and type(d.itemID) == "number" and d.itemName and (not best or c.y > best.y) then best = { f = c.f, d = d, y = c.y } end
  end
  return best
end

local function closePeek(P)
  local peek = P.window().peek
  if peek and peek.frame:IsVisible() then P.click(peek.closeButton) end
end

return {
  name = "agb-612-shift-search",
  title = "A player at the Auction House shift-clicks an item in the Ledger window and Auctionator searches it",
  covers = { "agb-612-shift-search" },
  features = { "Activity", "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local searches = {}
    P.game("Auctionator records the AH searches", function()
      Auctionator.API.v1.MultiSearchExact = function(_, names) searches[#searches + 1] = names end
    end)

    P.step("with the AH closed a Shift-click on an Activity row searches nothing")
    P.ah(false)
    P.open("activity")
    local feed = P.view().pages.activity.feed
    local row = itemRow(P, feed)
    if not P.expect(row, "the Activity feed shows an item row") then return end
    local want = A.Util.NameFromLink(row.d.link) or A.Market.NameOf(row.d.itemID) or row.d.itemName
    P.shiftClick(row.f)
    P.eq(#searches, 0, "no AH search with the AH closed")
    closePeek(P)

    P.step("with the AH open a Shift-click on the row searches it on the Shopping tab")
    P.ah(true)
    P.open("activity")
    row = itemRow(P, feed)
    if not P.expect(row, "the Activity feed still shows an item row") then return end
    P.shiftClick(row.f)
    P.eq(#searches, 1, "one AH search")
    P.eq(searches[1] and searches[1][1], want, "the search is for the row's item")
    P.eq(P.view().page, "activity", "the page stays on Activity")
    local peek = P.window().peek
    P.expect(not (peek and peek.frame:IsVisible()), "the Shift-click does not open the item peek")

    P.step("a plain click still opens the item beside the window")
    P.click(row.f)
    peek = P.window().peek
    P.expect(peek and peek.frame:IsVisible(), "a plain click opens the item peek")
    P.eq(#searches, 1, "a plain click does not search")
    closePeek(P)

    P.step("a shift-clicked bag or chat link searches it too")
    P.PG.mods.shift = true
    P.press("shift-click Linen Cloth in the bags", HandleModifiedItemClick, LINEN)
    P.PG.mods.shift = false
    P.eq(#searches, 2, "the link makes one more AH search")
    P.eq(searches[2] and searches[2][1], "Linen Cloth", "the search is for the clicked item")
    P.eq(P.view().page, "activity", "the window stays on Activity, not Market")
    P.ah(false)
  end,
}

-- FAL-536: the Ledger Shopping list (ours) and the Auctionator lists (the ones written into Auctionator) have one name each,
-- and the Auctionator lists sit at the top of Auctionator's list of lists under "(FAL) ...", old lists moved over.
return {
  name = "fal-536-shopping-names",
  title = "A player sees the Ledger Shopping list and the Auctionator lists named apart, and an old Ledger Vendor list moves to (FAL) Vendor",
  covers = { "fal-536-shopping-names" },
  features = { "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local lists = P.PG.data.shoppingLists

    P.step("the Ledger Shopping list is named in its window, its menu entry and the AH panel")
    P.game("an empty Ledger Shopping list", function() A.Shopping.Clear(P.db()) end)
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    P.click(panel.shopTab)
    P.eq(panel.section.name:GetText(), "Ledger Shopping list", "the AH panel's side tab is the Ledger Shopping list")
    P.expect(panel.empty:GetText():find("Nothing on the Ledger Shopping list", 1, true), "and says so when empty")
    P.click(panel.shopTab)

    P.step("a tool tab's button puts its rows on the Auctionator list")
    for _, tab in ipairs(panel.tabs) do
      if tab.key == "vendor" and tab:IsVisible() then P.click(tab) end
    end
    P.eq(panel.listBtn:GetText(), "To Auctionator list", "the button says where the rows go")
    local tip = P.hover(panel.listBtn)
    P.expect(tip and tip:find('Auctionator list "(FAL) Vendor"', 1, true), "its tooltip names the Auctionator list", tip)
    P.unhover()
    P.expect(panel.listBtn:GetWidth() >= 110, "and the button is at least its old width")

    P.step("every list the add-on writes starts with (FAL) and sorts before any letter")
    for _, r in ipairs(A.ListNames.RENAMES) do
      P.expect(r[2]:sub(1, 6) == "(FAL) " and r[2]:lower() < "a", "the list " .. r[2] .. " sorts first")
    end

    P.ah(false)
    P.step("an old Ledger Vendor list with an item added by hand moves to (FAL) Vendor")
    P.game("the old list is there", function()
      lists["Ledger Vendor"] = { '"Hand picked";;0;1' }
      lists["Mine"] = { '"Not ours";;0;1' }
      P.db().listsRenamed = nil
      A.ListNames.Migrate()
    end)
    P.expect(lists["Ledger Vendor"] == nil, "the old list is gone")
    P.expect(lists["(FAL) Vendor"] and lists["(FAL) Vendor"][1] == '"Hand picked";;0;1', "its entry, added by hand, is on (FAL) Vendor")
    P.expect(lists["Mine"] and #lists["Mine"] == 1, "the player's own list is untouched")
  end,
}

-- Item names arriving while the Vendor deals are up: the Sniper's Min profit and Max price boxes stay hidden, and
-- do not sit over the section buttons of the Vendor list (or the Crates list).
return {
  name = "agb-0.1.6-deals-toolbar-overlap",
  title = "Item names arriving on the Vendor tab do not bring the Min profit and Max price boxes over its buttons",
  covers = { "agb-0.1.6-deals-toolbar-overlap" },
  features = { "Goblinomics tools" },
  run = function(P)
    local A = P.A
    P.skin("ellesmere")
    P.size(840, 498)
    P.open("snipe")
    P.wait(3)
    local dp = P.view().pages.goldmaking
    P.expect(dp.minProfitBox:IsShown(), "the Min profit box is part of the Sniper's Recommended view")
    for _, tool in ipairs({ "vendor", "crates" }) do
      P.step("an item name is asked for, then the " .. tool .. " tool is picked and the name arrives")
      P.game("the page asks the client for an item name", function() A.Market.RequestName(900000 + #tool) end)
      P.open(tool)
      P.wait(3)
      P.event("GET_ITEM_INFO_RECEIVED", 900000 + #tool, true)
      P.wait(3)
      P.expect(not dp.minProfitBox:IsShown(), "the Min profit box stays hidden on the " .. tool .. " tool")
      P.expect(not dp.maxPriceBox:IsShown(), "the Max price box stays hidden on the " .. tool .. " tool")
      P.look(tool .. " chips after an item name arrived", { P.window() })
    end
  end,
}

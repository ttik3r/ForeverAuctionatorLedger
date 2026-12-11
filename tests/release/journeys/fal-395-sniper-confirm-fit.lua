-- The Sniper's Confirm button names the quantity and the exact unit price: at the largest text size the whole label
-- still shows.
return {
  name = "fal-395-sniper-confirm-fit",
  title = "A Sniper player at the largest text size reads the whole Confirm label of a purchase",
  covers = { "fal-395-sniper-confirm-fit" },
  features = { "Goblinomics tools" },
  boot = { pro = true, text = "largest" },
  run = function(P)
    local A, Sn = P.A, P.A.Sniper
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "snipe" then P.click(tab); break end end
    P.click(panel.scanBtn)
    P.wait(1)
    P.click(panel.open)
    P.open("snipe")
    local dp = P.view().pages.goldmaking
    local row
    for _, c in ipairs(P.all({ kind = "Button", within = dp.rlist.frame })) do
      local d = c.f.data
      if d and d.commodity and d.rank == 1 then row = c.f end
    end
    if not P.expect(row ~= nil, "the scan ranked a commodity listing first") then return end
    local real = StaticPopup_Show
    StaticPopup_Show = function() end
    P.step("Buy quotes the units and the Confirm button shows in full")
    P.click({ text = A.L["Buy"], within = row })
    local quote = Sn.Pending()
    if not P.expect(quote and quote.status == "confirm", "Buy quotes the commodity") then StaticPopup_Show = real; return end
    P.event("COMMODITY_PRICE_UPDATED", row.data.unitPrice, row.data.unitPrice * quote.qty)
    P.wait(1)
    P.expect(P.has({ pattern = "^" .. A.L["Confirm %d\195\151 @ %s"]:match("^(.-)%%d"), within = dp.rlist.frame }), "the listing offers Confirm at the quoted price")
    P.look("the Confirm button at the largest text", { dp.rlist.frame })
    StaticPopup_Show = real
  end,
}

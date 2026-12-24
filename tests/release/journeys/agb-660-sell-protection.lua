-- AGB-660: Settings > Selling > At the Auction House > Sell protection > "Also cover posts under what I paid" (off by
-- default). With it on, a post that beats the vendor but pays less than the player paid, after the AH cut and the
-- deposit, gets the cover on Post: "Below what you paid: post at X or more", its tooltip naming the cost and its
-- source. Alt-click lets Post through; nothing posts without the press. With the switch off, the same post is not covered.

return {
  name = "agb-660-sell-protection",
  title = "A player who paid 5g for a breastplate turns on the paid cover, is stopped posting it at 1g, Alt-clicks through, then turns the cover off",
  covers = { "agb-660-sell-protection" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local U = A.Util
    local L = A.L
    local BREASTPLATE, PAID, PRICE = 6731, 50000, 10000 -- a vendor pays 62s; the player paid 5g and posts at 1g
    local function coins(c) return P.Ids.plain(U.Coins(c, true)) end

    P.game("the player bought an Ironforge Breastplate on the AH an hour ago for 5g", function()
      local db = A.DB.Get()
      db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = time() - 3600, itemID = BREASTPLATE,
        itemName = A.Market.NameOf(BREASTPLATE), qty = 1, price = PAID, unit = PAID, char = U.Char(), house = "R-A", ah = "faction" }
      A.Data.Changed()
    end)

    local function switch(on)
      P.open("settings")
      P.settingsCard("selling", "sellguard")
      local label = L["Also cover posts under what I paid"]
      local found = P.find({ text = label })
      local box = found and found.f
      if not P.expect(box, "the Sell protection card has the '" .. label .. "' check box") then return false end
      P.eq(box:GetChecked() and true or false, not on, on and "the check box is off by default" or "the check box is on")
      P.click(box)
      P.eq(box:GetChecked() and true or false, on, on and "a click turns it on" or "a click turns it off")
      P.eq(A.DB.Get().settings.sellGuardPaid, on and true or nil, "the setting is saved")
      P.look(on and "Sell protection card with the paid cover on" or "Sell protection card with the paid cover off")
      P.slash("/agb") -- close the Ledger window: the AH is back in reach
      return true
    end

    local function sellAt(price)
      P.ah(true)
      local ah = AuctionHouseFrame
      P.click(ah.Tabs[2])
      P.press("pick the Ironforge Breastplate from the bags", ah.SetPostItem, ah, { itemID = BREASTPLATE })
      local sell = ah.ItemSellFrame
      P.type({ kind = "EditBox", within = sell, n = 1 }, tostring(price))
      P.wait(0.5) -- the add-on's sell protection re-reads the form five times a second
      return sell
    end

    P.step("Settings > Selling > Sell protection: turn on Also cover posts under what I paid")
    if not switch(true) then return end

    P.step("Post the breastplate at 1g: more than a vendor pays, less than the 5g paid")
    local sell = sellAt(PRICE)
    local overlay = A.UI.SellGuardOverlay("item")
    if not P.expect(overlay and overlay:IsShown() and overlay.res, "Post is covered") then return end
    P.eq(overlay.res.kind, "paid", "what the player paid is the floor, not the vendor")
    P.see(L["Below what you paid"], "the line above Post says the post is below what was paid")
    P.expect((overlay.text:GetText() or "") == L["Below what you paid: post at %s or more"]:format(U.Coins(overlay.res.breakEven, true)),
      "and names the price that covers it", overlay.text:GetText())
    P.expect(overlay.res.breakEven > PAID, "that price is over 5g: the cut and the deposit come on top")
    local tip = P.hover(overlay)
    P.expect(tip and tip:find(L["Below what you paid"], 1, true), "the tooltip says the post is below what was paid", tip)
    P.expect(tip and tip:find(L["You paid each"] .. "  " .. coins(PAID), 1, true) and tip:find(L["Source"] .. "  " .. L["purchases"], 1, true), "it names the 5g paid and that it comes from purchases", tip)
    P.expect(tip and tip:find(L["post anyway"], 1, true), "and says Alt-click posts anyway", tip)
    P.look("Post covered below what was paid", { overlay })
    P.unhover()

    P.step("A plain click on Post posts nothing; Alt-click lets it through, then Post posts")
    local mark = P.mark()
    P.click(overlay)
    P.eq(P.calls("PostItem", mark + 1), 0, "a plain click on the cover posts nothing")
    P.expect(overlay:IsShown(), "the cover stays")
    P.altClick(overlay)
    P.wait(0.3)
    P.expect(not overlay:IsShown(), "Alt-click lifts the cover")
    P.eq(P.calls("PostItem", mark + 1), 0, "Alt-click itself posts nothing")
    P.click(sell.PostButton)
    P.eq(P.calls("PostItem", mark + 1), 1, "the player's press on Post makes one PostItem call")
    P.ah(false)

    P.step("Turn the paid cover off: the same 1g post is not covered")
    if not switch(false) then return end
    sellAt(PRICE)
    overlay = A.UI.SellGuardOverlay("item")
    P.expect(not (overlay and overlay:IsShown()), "Post is not covered: 1g beats the vendor")
    P.notSee(L["Below what you paid"], "no line about what was paid")
    P.look("Post free at 1g with the paid cover off", { A.UI.AHPanelFrame() })
    P.ah(false)
  end,
}

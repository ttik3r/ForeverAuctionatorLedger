-- FAL-659: on the AH panel's Undercut tab, an auction nobody undercuts but other sellers list at the very same price
-- reads "Matched: N more at your price" in yellow (N = their units, never the player's own); someone cheaper still reads
-- Undercut. Matched is display only: Cancel undercut passes over it.

local function plain(P, s) return P.Ids.plain(s or "") end

return {
  name = "fal-659-undercut-matched",
  title = "A player scans their auctions, sees one matched at the lowest price and one undercut, and Cancel undercut leaves the matched one up",
  covers = { "fal-659-undercut-matched" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local U = A.Util
    local L = A.L
    local LEATHER, POTION = 4234, 6149

    -- The player's two auctions (commodity stacks): the leather at 50 each, the potions at 30 each.
    local live = {
      { auctionID = 91101, itemKey = { itemID = LEATHER, itemLevel = 0, itemSuffix = 0 }, quantity = 5, buyoutAmount = 25000, status = 0, timeLeftSeconds = 3600 * 20 },
      { auctionID = 91102, itemKey = { itemID = POTION, itemLevel = 0, itemSuffix = 0 }, quantity = 4, buyoutAmount = 12000, status = 0, timeLeftSeconds = 3600 * 20 },
    }
    local others = { -- cheapest first; numOwnerItems are the player's own units in a row, never counted
      [LEATHER] = { { unitPrice = 5000, quantity = 7, numOwnerItems = 5 }, { unitPrice = 5500, quantity = 20, numOwnerItems = 0 } },
      [POTION] = { { unitPrice = 2900, quantity = 1, numOwnerItems = 0 }, { unitPrice = 3000, quantity = 4, numOwnerItems = 4 } },
    }

    local searched, cancelled, saved = {}, {}, {}
    P.game("the auctioneer holds the two auctions and the other sellers' listings", function()
      local C = C_AuctionHouse
      for _, n in ipairs({ "GetOwnedAuctions", "SendSearchQuery", "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo",
        "CancelAuction", "CanCancelAuction" }) do saved[n] = C[n] end
      C.GetOwnedAuctions = function() local t = {} for i, a in ipairs(live) do t[i] = a end return t end
      C.CanCancelAuction = function(id) for _, a in ipairs(live) do if a.auctionID == id then return true end end return false end
      C.SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end
      C.GetNumCommoditySearchResults = function(id) return #others[id] end
      C.GetCommoditySearchResultInfo = function(id, i) return others[id][i] end
      local cancel = saved.CancelAuction
      C.CancelAuction = function(id) cancelled[#cancelled + 1] = id; return cancel(id) end
    end)

    P.step("open the Undercut tab and scan: the potions read Undercut, the leather Matched with 2 more at its price")
    local start = P.mark()
    P.ah(true)
    P.event("OWNED_AUCTIONS_UPDATED")
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "undercut" then P.click(tab) end end
    P.eq(panel.section.name:GetText(), "Undercut", "the panel opens the Undercut tab")
    for _ = 1, 2 do
      P.click(panel.undercutScanBtn)
      P.event("COMMODITY_SEARCH_RESULTS_UPDATED", searched[#searched])
    end
    P.eq(#searched, 2, "two items, two searches")
    P.eq(plain(P, panel.section.desc:GetText()), L["Checked %d of %d · %s ago"]:format(2, 2, "1m"), "the scan checked both auctions")

    local potion, leather = panel.rows[1], panel.rows[2]
    local function itemOf(r) return plain(P, r.name:GetText()) end
    P.eq(itemOf(potion), A.Market.NameOf(POTION), "the undercut potions come first")
    P.eq(itemOf(leather), A.Market.NameOf(LEATHER), "the matched leather comes second")
    P.eq(plain(P, potion.kind:GetText()), L["Undercut by %s"]:format(plain(P, U.CoinsShort(100))) .. " · " .. L["%d ahead"]:format(1),
      "the potions read undercut by 1 with 1 ahead")
    P.eq(plain(P, leather.kind:GetText()), L["Matched: %d more at your price"]:format(2) .. " x5",
      "the leather reads Matched with the other sellers' 2 units, the player's own 5 not counted")
    P.expect((leather.kind:GetText() or ""):find("|cffffd100", 1, true), "Matched is yellow", leather.kind:GetText())
    P.expect(not leather.skip:IsShown() and not leather.detail:IsShown(), "the matched row has no Leave it up button or deposit line")
    local tip = P.hover(leather)
    P.expect(tip and tip:find(L["Checked %s ago: none cheaper; other sellers list %d at your price, which buyers may take first"]:format("1m", 2), 1, true),
      "the matched row's tooltip says nobody is cheaper and 2 more are listed at its price", tip)
    P.unhover()
    P.look("Undercut tab with an undercut and a matched auction", { panel })

    P.step("Cancel undercut takes the potions and leaves the matched leather up")
    tip = P.hover(panel.cancelBtn)
    P.expect(tip and tip:find(A.Market.NameOf(POTION), 1, true) and not tip:find(A.Market.NameOf(LEATHER), 1, true),
      "the button names the potions, never the matched leather", tip)
    P.unhover()
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 1, "one press cancels one auction")
    P.eq(cancelled[1], 91102, "the potions")
    P.expect(not panel.cancelBtn:IsEnabled(), "only the matched leather is left, and the button is off")
    P.click(panel.cancelBtn)
    P.eq(#cancelled, 1, "a press on the off button cancels nothing: the matched leather stays up")
    P.eq(P.calls("CancelAuction", start + 1), 1, "one CancelAuction call; the matched auction was never cancelled")

    P.game("the real auctioneer is back", function() for n, f in pairs(saved) do C_AuctionHouse[n] = f end end)
  end,
}

-- Sold, won and undercut cards (AGB-297): the AH's own notification pops a card when a posting sells (with the money
-- after the cut), when an auction is won, and an Auctionator scan that finds an own posting undercut pops one too.
-- Each plays a sound; Settings > Selling > Auction cards turns the cards and the sound off. A click closes a card, a card fades
-- on its own unless the mouse rests on it, a drag moves the stack and the spot is kept. The stack is centred on its
-- spot, so a wider card grows the same on both sides (AGB-599).
local SILK, LINEN = 4306, 2589
local EV = "AUCTION_HOUSE_SHOW_FORMATTED_NOTIFICATION"

-- The cards on screen as text: "Sold: Silk Cloth x20 / 38g..." per card, plain.
local function cards(P)
  local out = {}
  for _, f in ipairs(P.A.UI.AlertCard.Shown()) do
    out[#out + 1] = { f = f, title = P.Ids.plain(f.title:GetText() or ""), detail = P.Ids.plain(f.detail:GetText() or "") }
  end
  return out
end

-- The check labelled `label` on the open Settings tab, scrolled into view and clicked.
local function toggle(P, label)
  local page = P.view().pages.settings
  local c = P.find({ text = label, within = page.scroll })
  while not c and page.scroll:GetVerticalScroll() < (page.scroll:GetVerticalScrollRange() or 0) do
    P.wheel(page.scroll, -2)
    c = P.find({ text = label, within = page.scroll })
  end
  if P.expect(c, "Settings shows \"" .. label .. "\"") then P.click(c.f) end
end

return {
  name = "agb-297-alert-cards",
  title = "A player gets a sold, a won and an undercut card with a sound, closes them, and turns them off in Settings",
  covers = { "agb-297-alert-cards", "agb-599-alert-centre" },
  features = { "Alerts and chat" },
  boot = { pro = false },
  run = function(P)
    local A, L = P.A, P.A.L
    local AC = A.UI.AlertCard
    local U = A.Util
    local sounds = {}

    P.game("two own auctions, one of Silk Cloth (20 for 4g 2s) and one of Linen Cloth (10 for 30s); sounds are recorded", function()
      local me = U.Char()
      P.db().owned = { [me] = { t = time(), list = {
        { auctionID = 77, itemID = SILK, qty = 20, buyout = 40200, status = 0, ilvl = 0, suffix = 0 },
        { auctionID = 31, itemID = LINEN, qty = 10, buyout = 3000, status = 0, ilvl = 0, suffix = 0 },
      } } }
      local kit = { LOOT_WINDOW_COIN_SOUND = 891, TELL_MESSAGE = 3081 }
      SOUNDKIT = kit
      PlaySound = function(id) sounds[#sounds + 1] = id end
      A.Alerts.Reset()
    end)

    P.step("an auction sells: a card with the item, its count and the money after the cut, and the coin sound")
    P.event(EV, 4, "Silk Cloth", 77)
    local list = cards(P)
    if not P.expect(#list == 1, "one card shows for the sale: " .. #list) then return end
    P.expect(list[1].title:find("^Sold: Silk Cloth x20$"), "the title names the sale, the item and its count", list[1].title)
    P.eq(list[1].detail, P.Ids.plain(("%s · mail in ~1h"):format(U.Coins(math.floor(A.Market.AfterCut(40200))))),
      "the line under it is the money after the AH cut")
    P.eq(sounds[1], 891, "the coin sound plays")
    P.see("Sold:", "the card is on screen")
    P.see("mail in ~1h", "with its money line")
    P.look("Sold card")

    P.step("a click closes the card")
    P.click(list[1].f)
    P.eq(#cards(P), 0, "the card is gone")

    P.step("a won auction: a card with what the bid cost")
    P.press("place a bid of 1g 20s on auction 50", C_AuctionHouse.PlaceBid, 50, 12000)
    P.wait(3) -- past the gap between two sounds
    P.event(EV, 2, "Expert Cookbook", 50)
    list = cards(P)
    if not P.expect(#list == 1, "one card shows for the win") then return end
    P.eq(list[1].title, "Won: Expert Cookbook", "the title names the win and the item")
    P.eq(list[1].detail, P.Ids.plain(("%s paid"):format(U.Coins(12000))), "the line under it is what the bid paid")
    P.eq(sounds[2], 891, "the coin sound plays again")
    P.click(list[1].f, { button = "RightButton" })
    P.eq(#cards(P), 0, "a right-click closes it too")

    P.step("a scan at the AH finds the Linen Cloth undercut: a card with the lower price and the gap")
    local function scan(unit)
      P.game("Auctionator finishes a scan: the lowest Linen Cloth is " .. unit .. " copper", function()
        local row = { replicateInfo = {} }
        row.replicateInfo[3], row.replicateInfo[10], row.replicateInfo[17] = 1, unit, LINEN
        Auctionator.EventBus:Fire(nil, Auctionator.FullScan.Events.ScanComplete, { row })
      end)
    end
    P.wait(3)
    scan(200)
    list = cards(P)
    if not P.expect(#list == 1, "one card shows for the undercut: " .. #list) then return end
    P.eq(list[1].title, "Undercut: Linen Cloth", "the title names the undercut item")
    P.eq(list[1].detail, P.Ids.plain(L["Someone lists it at %s, %s under yours"]:format(U.Coins(200), U.Coins(100))),
      "the line under it is their price and the gap")
    P.eq(sounds[3], 3081, "the undercut has its own sound")
    P.click(list[1].f)
    scan(200)
    P.eq(#cards(P), 0, "the same price never raises the card twice")
    scan(150)
    P.eq(#cards(P), 1, "a lower price raises it again")

    P.step("a card fades on its own after a while, unless the mouse rests on it")
    P.hover(cards(P)[1].f)
    P.wait(AC.SHOW + 4)
    P.eq(#cards(P), 1, "the card holds still under the mouse")
    P.unhover()
    P.wait(AC.SHOW + 1)
    P.eq(#cards(P), 0, "it fades once the mouse leaves")

    -- The Undercut tab's scan: the AH panel, one search per press; Linen Cloth is cheaper at `unit` copper, Silk Cloth is not.
    local saved, searched = {}, {}
    local price = { [LINEN] = 120, [SILK] = 90000 }
    local panel
    local function undercutScan()
      local guard = 0
      repeat
        local n = #searched
        P.click(panel.undercutScanBtn)
        if #searched > n then P.event("COMMODITY_SEARCH_RESULTS_UPDATED", searched[#searched]) end
        guard = guard + 1
      until panel.undercutScanBtn:GetText() == L["Rescan"] or guard > 6
      P.expect(guard <= 6, "the scan ends within a press for each item")
    end

    P.step("an Undercut scan press at the AH finds Linen Cloth undercut: the same card, the lower price and the gap")
    P.game("the auctioneer lists the player's two auctions; a search of an item answers with the price in the table", function()
      local C = C_AuctionHouse
      for _, n in ipairs({ "GetOwnedAuctions", "SendSearchQuery", "GetNumCommoditySearchResults", "GetCommoditySearchResultInfo" }) do saved[n] = C[n] end
      C.GetOwnedAuctions = function()
        return {
          { auctionID = 77, itemKey = { itemID = SILK, itemLevel = 0, itemSuffix = 0 }, quantity = 20, buyoutAmount = 40200, status = 0, timeLeftSeconds = 3600 * 20 },
          { auctionID = 31, itemKey = { itemID = LINEN, itemLevel = 0, itemSuffix = 0 }, quantity = 10, buyoutAmount = 3000, status = 0, timeLeftSeconds = 3600 * 20 },
        }
      end
      C.SendSearchQuery = function(key) searched[#searched + 1] = key.itemID end
      C.GetNumCommoditySearchResults = function() return 1 end
      C.GetCommoditySearchResultInfo = function(id) return { unitPrice = price[id], quantity = 5, numOwnerItems = 0 } end
    end)
    P.wait(3)
    P.ah(true)
    P.event("OWNED_AUCTIONS_UPDATED")
    panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do if tab.key == "undercut" then P.click(tab) end end
    P.eq(#cards(P), 0, "opening the Undercut tab raises no card")
    undercutScan()
    list = cards(P)
    if not P.expect(#list == 1, "one card shows for the Undercut scan: " .. #list) then return end
    P.eq(list[1].title, "Undercut: Linen Cloth", "the title names the undercut item")
    P.eq(list[1].detail, P.Ids.plain(L["Someone lists it at %s, %s under yours"]:format(U.Coins(120), U.Coins(180))),
      "the line under it is their price and the gap")
    P.eq(sounds[4], 3081, "with the undercut sound")
    P.click(list[1].f)
    P.look("Undercut scan card", { panel })
    P.ah(false)

    P.step("dragging a card moves the stack and the spot is kept for the next card")
    P.event(EV, 4, "Silk Cloth", 77)
    local f = cards(P)[1].f
    local x0, y0 = f:GetLeft(), f:GetTop()
    P.drag(f, 150, 120)
    P.expect(type(P.db().settings.alertPos) == "table", "the spot is saved")
    local x1, y1 = f:GetLeft(), f:GetTop()
    P.expect(x1 > x0 + 100 and y1 > y0 + 80, "the card went where it was dragged (right and up)",
      ("from %d,%d to %d,%d"):format(x0, y0, x1, y1))
    P.eq(#cards(P), 1, "a drag does not close the card")
    P.click(f)
    P.wait(3)
    P.event(EV, 4, "Silk Cloth", 77)
    P.expect(math.abs(cards(P)[1].f:GetLeft() - x1) < 2 and math.abs(cards(P)[1].f:GetTop() - y1) < 2,
      "the next card pops up at the new spot")
    P.click(cards(P)[1].f)
    P.wait(3)
    P.step("a wider card at the saved spot grows the same amount on both sides")
    P.event(EV, 4, "Silk Cloth", 77)
    local narrow = cards(P)[1].f
    local nl, nr = narrow:GetLeft(), narrow:GetRight()
    P.click(narrow)
    P.wait(3)
    P.event(EV, 4, "Hand-Stitched Enchanted Mageweave Bolt of the Eternal Winter Spirit Which Never Fits", 77)
    local wide = cards(P)[1].f
    P.expect(wide:GetWidth() > nr - nl + 20, "the long item makes a wider card")
    P.expect(math.abs((nl - wide:GetLeft()) - (wide:GetRight() - nr)) < 1.5, "it grew equally left and right",
      ("left %d, right %d"):format(nl - wide:GetLeft(), wide:GetRight() - nr))
    P.click(wide)

    P.step("Settings > Selling > Auction cards: the sold switch turns its card off")
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("selling", "cards")
    P.see(L["Auction cards"], "the Auction cards card")
    toggle(P, L["Card when a posting sells"])
    P.eq(P.db().settings.alertSold, false, "the switch is saved off")
    local before = #sounds
    P.event(EV, 4, "Silk Cloth", 77)
    P.eq(#cards(P), 0, "a sale shows no card")
    P.eq(#sounds, before, "and plays no sound")
    toggle(P, L["Card when a posting sells"])
    P.eq(P.db().settings.alertSold, true, "switched back on")

    P.step("the sound switch keeps the card and silences it")
    toggle(P, L["Sound with each card"])
    P.eq(P.db().settings.alertSound, false, "the sound is saved off")
    P.wait(3)
    before = #sounds
    P.event(EV, 4, "Silk Cloth", 77)
    P.eq(#cards(P), 1, "the card still shows")
    P.eq(#sounds, before, "without a sound")
    toggle(P, L["Sound with each card"])

    P.step("the won and undercut switches turn their cards off")
    toggle(P, L["Card when you win an auction"])
    P.event(EV, 2, "Expert Cookbook", 51)
    toggle(P, L["Card when a scan at the AH finds you undercut"])
    P.eq(P.db().settings.alertWon, false, "the won switch is saved off")
    P.eq(P.db().settings.alertUndercut, false, "the undercut switch is saved off")
    for _, c in ipairs(cards(P)) do P.expect(not c.title:find("^Won"), "no won card shows", c.title) end

    P.look("Settings > Selling > Auction cards")

    P.step("with the undercut switch off, an Undercut scan finds a lower price and raises no card")
    P.wait(3)
    price[LINEN] = 60
    before = #sounds
    P.ah(true)
    P.event("OWNED_AUCTIONS_UPDATED")
    for _, tab in ipairs(panel.tabs) do if tab.key == "undercut" then P.click(tab) end end
    local searches = #searched
    undercutScan()
    P.expect(#searched > searches, "the scan searched again: " .. searches .. " then " .. #searched)
    P.eq(#cards(P), 0, "no undercut card shows")
    P.eq(#sounds, before, "and no sound plays")
    P.game("the real auctioneer is back", function() for n, f in pairs(saved) do C_AuctionHouse[n] = f end end)
  end,
}

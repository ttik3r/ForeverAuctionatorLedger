-- Mass buy (FAL-489): in Goblinomics the AH panel's Mass buy tab buys a quantity of one item within a price range. The
-- player opens it from an item's right-click menu, sets the quantity and the most they pay each, presses Start, and every
-- Buy next press does one step (search, buy, confirm). Nothing is searched or bought without a press, a price above the
-- max is never bought, and Min applies to single auctions while commodities buy cheapest first. The item is picked from
-- name suggestions or Auctionator's last search (FAL-534); a run can be paused, and nothing buys while it is.
local LINEN, SWORD = 2589, 15210 -- a commodity, and gear that is sold as single auctions

local function plain(P, s) return P.Ids.plain(s or "") end
-- A finished run stays on show until New run; Start is under it.
local function fresh(P, m) if m.newBtn:IsVisible() then P.click(m.newBtn) end end

return {
  name = "fal-489-mass-buy",
  title = "A Goblinomics player mass-buys Linen Cloth one press at a time, and a sword within a Min and a Max",
  covers = { "fal-489-mass-buy", "fal-528-massbuy-item-box", "fal-534-massbuy-min-optional", "fal-534-item-picking", "fal-534-massbuy-pane", "fal-534-massbuy-caret", "fal-534-massbuy-max-price" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local MB = A.MassBuy
    local start = P.mark()

    P.step("the Mass buy tab opens from a Recent row's menu with the item")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    local m = panel.mass
    local tab
    for _, t in ipairs(panel.tabs) do if t.key == "massbuy" then tab = t end end
    if not P.expect(tab and tab:IsVisible(), "the AH panel has a Mass buy tab in Goblinomics") then return end
    for _, t in ipairs(panel.tabs) do if t.key == "recent" then P.click(t) end end
    local row
    for _, r in ipairs(panel.rows) do
      if r:IsVisible() and r.e and r.e.itemID and r.e.itemName then row = r; break end
    end
    if not P.expect(row, "Recent lists an item") then return end
    local pickedName = row.e.itemName
    P.rightClick(row)
    P.pick("Mass buy")
    P.expect(m.frame:IsVisible() and not panel.list:IsShown(), "the Mass buy form shows in place of the list")
    P.eq(m.itemBox:GetText(), pickedName, "the menu put the item in the Item box")
    P.expect(m.startBtn:IsVisible() and not m.buyBtn:IsVisible(), "only Start is on the bottom bar before a run")
    P.see("Quantity"); P.see("Max each"); P.see("optional")
    P.notSee("Commodities buy cheapest first", "the pane has no explanatory lines")
    P.notSee("press Start", "the pane has no empty-state line")
    P.expect(m.icon:IsShown() and m.itemBox:GetText() == pickedName, "the picked item shows its icon in the Item box")
    P.look("mass buy tab", { panel })

    P.step("Start without a quantity or a max refuses and searches nothing")
    P.click(m.startBtn)
    P.expect(plain(P, m.state:GetText()) ~= "", "a refusal is shown")
    P.expect(m.startBtn:IsVisible() and not m.stopBtn:IsVisible(), "no run began")
    P.expect(not MB.Status().active, "no run is active")
    P.expect(not m.buyBtn:IsVisible(), "Buy next is not on the bar without a run")

    local searches = 0
    P.game("count the AH searches", function()
      local AH = C_AuctionHouse
      local search = AH.SendSearchQuery
      AH.SendSearchQuery = function(...) searches = searches + 1; return search(...) end
    end)

    P.step("type the order and press Start: one search, nothing bought")
    P.type(m.itemBox, "Linen Cloth")
    P.type(m.qtyBox, "30")
    P.type(m.maxBox, "40c")
    P.click(m.startBtn)
    P.eq(searches, 1, "Start sends one search")
    P.expect(not m.startBtn:IsVisible() and m.pauseBtn:IsVisible() and m.stopBtn:IsVisible() and m.buyBtn:IsVisible(), "Pause, Stop and Buy next replace Start")
    P.expect(not m.itemBox:IsEnabled() and not m.qtyBox:IsEnabled(), "the order is locked while the run is on")
    P.eq(plain(P, m.prog:GetText()), "0 / 30 bought", "the progress bar says how many are bought")
    P.expect(plain(P, m.range:GetText()):find("45 in range from 23", 1, true), "45 units are within 40c each, from 23c", plain(P, m.range:GetText()))
    P.eq(m.buyBtn:GetText(), "Buy next 30", "Buy next offers the 30 ordered")
    P.expect(plain(P, m.state:GetText()):find("Next: buy 30 at about 27", 1, true), "the next step is 30 at about 27c", plain(P, m.state:GetText()))
    P.wait(5)
    P.eq(searches, 1, "no second search without a press")
    P.eq(P.calls(nil, start + 1), 0, "nothing is bought or confirmed on its own")
    P.look("mass buy run ready", { panel })

    P.step("the Sniper's bag check holds here too: 30 do not fit in the free slots")
    P.click(m.buyBtn)
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), 0, "a press with too few bag slots asks for no quote")
    P.expect(plain(P, m.state:GetText()):find("free bag slots", 1, true), "the pane says the bags are too full", plain(P, m.state:GetText()))
    P.click(m.stopBtn)
    P.expect(m.newBtn:IsVisible() and not m.stopBtn:IsVisible(), "Stop ends the run: New run is on the bar")
    P.click(m.newBtn)
    P.expect(m.startBtn:IsVisible(), "New run brings Start back")
    P.type(m.qtyBox, "20")
    P.click(m.startBtn)
    P.eq(searches, 2, "Start searches again")
    P.expect(plain(P, m.range:GetText()):find("45 in range from 23", 1, true), "the same 45 units are in range", plain(P, m.range:GetText()))
    P.expect(plain(P, m.state:GetText()):find("Next: buy 20 at about 24", 1, true), "the next step is 20 at about 24c", plain(P, m.state:GetText()))

    P.step("Buy next quotes 20, but the quote is over the max: dropped, never confirmed")
    -- the market moved between the search and the quote: the server quotes 45c each, in the same press
    P.press("press Buy next while the server quotes 45c each", function()
      m.buyBtn:GetScript("OnClick")(m.buyBtn)
      P.PG.fireEvent("COMMODITY_PRICE_UPDATED", 45, 45 * 20)
    end)
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), 1, "one press asks for one quote")
    P.wait(1)
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 0, "a price above the max is never confirmed")
    P.expect(plain(P, m.state:GetText()):lower():find("max", 1, true), "the pane says why", plain(P, m.state:GetText()))
    P.eq(m.buyBtn:GetText(), "Search", "the next press searches again")
    P.eq(MB.Status().bought, 0, "nothing is bought")
    P.wait(5)
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 0, "waiting confirms nothing")

    P.step("the next press searches, the one after quotes a fair price: Confirm needs its own press")
    P.click(m.buyBtn)
    P.eq(searches, 3, "the press searches again")
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), 1, "and buys nothing yet")
    P.click(m.buyBtn)
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), 2, "this press asks for a quote")
    P.wait(1)
    P.eq(m.buyBtn:GetText(), "Confirm 20", "the fair quote waits for a press to confirm")
    P.wait(10)
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 0, "time alone does not confirm")
    -- the key under Key bindings runs the pane's global: it is a player press like a click, and one step like it
    P.press("press the Mass buy key binding", AHLedger_MassBuy)
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 1, "the key press confirms the quote, once")
    P.press("press the Mass buy key binding again after the run ended", AHLedger_MassBuy)
    P.eq(P.calls("ConfirmCommoditiesPurchase", start + 1), 1, "a second key press confirms nothing more")
    P.wait(1)
    P.eq(plain(P, m.prog:GetText()), "20 / 20 bought", "the progress bar is full")
    P.expect(plain(P, m.state:GetText()):find("Done: bought 20", 1, true), "the run ends at the target", plain(P, m.state:GetText()))
    P.expect(m.newBtn:IsVisible() and not m.buyBtn:IsVisible() and not m.pauseBtn:IsVisible(), "a finished run offers New run only")
    P.expect(m.itemBox:IsEnabled(), "the order is editable again")
    P.eq(P.calls("PlaceBid", start + 1), 0, "a commodity is never bought as an auction")
    P.look("mass buy done", { panel })

    P.step("Pause holds the run: no Buy next, key or wheel step does anything until Resume, which searches again")
    P.game("the Sniper's wheel buying is on", function() A.UI.Settings().sniperWheel = true end)
    fresh(P, m)
    P.type(m.itemBox, "Linen Cloth")
    P.type(m.qtyBox, "5")
    P.type(m.maxBox, "40c")
    P.click(m.startBtn)
    P.eq(MB.Status().step, "buy", "ready to buy")
    P.click(m.pauseBtn)
    P.expect(MB.Status().paused and m.resumeBtn:IsVisible() and m.stopBtn:IsVisible() and not m.buyBtn:IsVisible() and not m.pauseBtn:IsVisible(), "Pause leaves Resume and Stop on the bar")
    P.eq(plain(P, m.state:GetText()), "Paused", "the pane says it is paused")
    local quotes0, seen = P.calls("StartCommoditiesPurchase", start + 1), searches
    P.press("press the Mass buy key binding while paused", AHLedger_MassBuy)
    P.wheel(m.frame, 1)
    P.wait(5)
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), quotes0, "the key and the wheel ask for no quote while paused")
    P.eq(searches, seen, "and search nothing")
    P.expect(plain(P, m.state:GetText()):find("Resume", 1, true), "the key says why nothing happened", plain(P, m.state:GetText()))
    P.look("mass buy paused", { panel })
    P.click(m.resumeBtn)
    P.eq(searches, seen + 1, "Resume searches again")
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), quotes0, "and buys nothing")
    P.expect(not MB.Status().paused and m.buyBtn:IsVisible(), "the run goes on: Buy next is back")
    P.click(m.buyBtn)
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), quotes0 + 1, "a press asks for the quote")
    P.click(m.stopBtn)
    P.expect(not MB.Status().active and not MB.Status().inflight, "Stop ends the run")

    P.step("name suggestions: typing 2 letters lists names; a click picks one, Up and Enter pick another")
    fresh(P, m)
    P.type(m.itemBox, "")
    P.type(m.itemBox, "l")
    P.expect(not m.itemBox.suggest:IsOpen(), "one letter lists nothing")
    P.type(m.itemBox, "inen", { keep = true })
    P.expect(m.itemBox.suggest:IsOpen() and m.itemBox.suggest.rows[1]:IsVisible(), "typing 'linen' lists names")
    P.expect(P.sees("Linen Cloth"), "the list names Linen Cloth") -- no look: the list is a popover over the boxes under it
    P.click(m.itemBox.suggest.rows[1])
    P.eq(m.itemBox:GetText(), "Linen Cloth", "a click on a suggestion fills the Item box")
    P.expect(m.icon:IsShown() and not m.itemBox.suggest:IsOpen(), "the box shows the item's icon and the list closes")
    P.expect((m.lowest:GetText() or ""):find("Lowest", 1, true), "the lowest price shows under the box", tostring(m.lowest:GetText()))
    P.type(m.itemBox, "wool")
    P.key("Down"); P.key("Down")
    P.key("Enter")
    P.expect(m.icon:IsShown() and m.itemBox:GetText() ~= "wool", "Down and Enter pick a name from the list: " .. tostring(m.itemBox:GetText()))
    P.type(m.itemBox, "zzzz")
    P.expect(not m.itemBox.suggest:IsOpen() and not m.icon:IsShown(), "a name nothing has lists no names and shows no icon")

    P.step("the last Auctionator search button takes the item Auctionator was last asked for")
    P.game("Auctionator searched Wool Cloth last", function() P.PG.data.recentSearches = { "\"Wool Cloth\"", "\"Linen Cloth\"" } end)
    P.expect(m.lastBtn:IsVisible(), "the last-search button is on the Item row")
    P.click(m.lastBtn)
    P.eq(m.itemBox:GetText(), "Wool Cloth", "the button took the item of the last search")
    P.expect(m.icon:IsShown(), "and shows its icon")

    P.step("Max each starts at the picked item's lowest price, and keeps a price you typed")
    local woolPrice = P.game("the lowest price of Wool Cloth", function() return A.ItemPick.Info(2592).price end)
    P.expect(woolPrice ~= nil, "Wool Cloth has a price to start from")
    P.type(m.maxBox, "")
    P.click(m.lastBtn)
    P.eq(A.Cost.ParseMoney(m.maxBox:GetText()), woolPrice, "a picked item fills the empty Max each with its lowest price")
    P.type(m.maxBox, "12s")
    P.game("Auctionator searched Linen Cloth last", function() P.PG.data.recentSearches = { "\"Linen Cloth\"" } end)
    P.click(m.lastBtn)
    P.eq(m.maxBox:GetText(), "12s", "a Max you typed stays when another item is picked")

    P.step("shift-click items you don't own into the Item box: a chat link, and an Auctionator browse row")
    P.type(m.itemBox, "")
    P.expect(m.placeholder:GetText() == "Item" and not m.placeholder:IsShown(), "the focused empty Item box shows no placeholder over its typing bar")
    P.escape()
    P.expect(m.placeholder:IsShown(), "the empty Item box shows its placeholder once it has no focus")
    P.click(m.itemBox)
    P.expect(m.itemBox:HasFocus(), "the Item box has the focus a shift-click needs")
    local snapper = "|cffffffff|Hitem:6289::::::::|h[Longjaw Mud Snapper]|h|r" -- in no bag of this player
    P.press("shift-click a Longjaw Mud Snapper link in chat", HandleModifiedItemClick, snapper)
    P.eq(m.itemBox:GetText(), "Longjaw Mud Snapper", "a shift-clicked chat link fills the Item box")
    P.expect(not m.placeholder:IsShown(), "the placeholder goes once the box has an item")
    local smallfish = "|cffffffff|Hitem:6291::::::::|h[Brilliant Smallfish]|h|r"
    P.press("shift-click Brilliant Smallfish in an Auctionator browse row (it calls ChatFrameUtil.InsertLink)", ChatFrameUtil.InsertLink, smallfish)
    P.eq(m.itemBox:GetText(), "Brilliant Smallfish", "a shift-clicked Auctionator browse row fills the Item box")
    P.press("shift-click Longjaw Mud Snapper in chat again", HandleModifiedItemClick, snapper)
    P.type(m.qtyBox, "2")
    P.type(m.maxBox, "9s")
    P.type(m.minBox, "0")
    fresh(P, m)
    P.click(m.startBtn)
    P.eq(MB.Status().itemID, 6289, "Start orders the item that was shift-clicked, with Min 0 meaning no minimum")
    if m.stopBtn:IsVisible() then P.click(m.stopBtn) end -- the mock AH lists none of it: the run may have ended itself
    if MB.Status().ended == "none" then
      P.expect(not m.itemBox:IsEnabled() and not m.qtyBox:IsEnabled(), "a run with no more listings still holds its order: Buy next would use it")
      P.click(m.newBtn)
      P.eq(MB.Status().ended, "stopped", "New run ends a run that found no more listings")
      local before = P.calls(nil, start + 1)
      P.press("press the Mass buy key binding after New run", AHLedger_MassBuy)
      P.eq(P.calls(nil, start + 1), before, "the key does nothing for the run New run ended")
    end
    P.expect(not MB.Status().active, "the run is over")
    fresh(P, m)
    P.type(m.minBox, "")

    P.step("single auctions: Min and Max bound the price, and the cheapest listing in range is bought first")
    P.click(m.itemBox)
    local sword = select(2, C_Item.GetItemInfo(SWORD))
    P.press("shift-click Raider Shortsword in the bags", HandleModifiedItemClick, sword)
    P.eq(m.itemBox:GetText(), "Raider Shortsword", "a shift-clicked item fills the Item box")
    P.type(m.qtyBox, "2")
    P.type(m.maxBox, "9s")
    P.type(m.minBox, "5s")
    local before = searches
    fresh(P, m)
    P.click(m.startBtn)
    P.eq(searches, before + 1, "Start sends one search")
    P.expect(plain(P, m.range:GetText()):find("3 in range from 5", 1, true), "three listings are between 5s and 9s, from 5s 32c (the 3s 89c one is under Min)", plain(P, m.range:GetText()))
    P.eq(P.calls("PlaceBid", start + 1), 0, "starting bids on nothing")
    P.wait(5)
    P.eq(P.calls("PlaceBid", start + 1), 0, "nor does waiting")
    local presses, bids = 0, {}
    while MB.Status().active and presses < 10 do
      presses = presses + 1
      local n = P.calls("PlaceBid", start + 1)
      P.click(m.buyBtn)
      P.wait(1)
      P.expect(P.calls("PlaceBid", start + 1) <= n + 1, "a press makes at most one bid")
    end
    for i, c in ipairs(P.Guard.calls) do
      if i > start and c.name == "PlaceBid" then bids[#bids + 1] = c.args[1] .. ":" .. c.args[2] end
    end
    P.eq(table.concat(bids, ","), "1521002:532,1521003:599", "the two cheapest listings in range are bought, one bid each")
    P.expect(presses >= 4, "each purchase took more than one press (search, then buy)", tostring(presses))
    P.expect(plain(P, m.state:GetText()):find("Done: bought 2", 1, true), "the run ends at the target", plain(P, m.state:GetText()))
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), quotes0 + 1, "no commodity purchase was started for the sword")
    P.look("mass buy single auctions done", { panel })

    P.step("Min each is optional: empty, the run buys the cheapest listings first, still never above Max")
    P.expect(not m.minHint:IsShown(), "the hint is off while Min still holds the last run's 5s")
    P.type(m.minBox, "")
    P.expect(m.minHint:GetText() == "optional" and not m.minHint:IsShown(), "the focused empty Min box keeps its hint off the typing bar")
    P.escape()
    P.expect(m.minHint:IsShown(), "the empty Min box says it is optional")
    P.see("optional")
    P.type(m.minBox, "5s")
    P.expect(not m.minHint:IsShown(), "the hint goes once Min has a price")
    P.type(m.minBox, "")
    P.escape()
    P.expect(m.minHint:IsShown(), "the hint comes back with an empty box")
    P.click(m.itemBox)
    P.press("shift-click Raider Shortsword in the bags again", HandleModifiedItemClick, sword)
    P.type(m.qtyBox, "2")
    P.type(m.maxBox, "9s")
    local first = P.calls("PlaceBid", start + 1)
    fresh(P, m)
    P.click(m.startBtn)
    P.expect(MB.Status().active, "Start with Min empty begins a run", plain(P, m.state:GetText()))
    P.expect(plain(P, m.range:GetText()):find("4 in range from 3", 1, true), "all four listings up to 9s are in range, from 3s 89c", plain(P, m.range:GetText()))
    P.eq(P.calls("PlaceBid", start + 1), first, "starting bids on nothing")
    local presses2 = 0
    while MB.Status().active and presses2 < 10 do
      presses2 = presses2 + 1
      P.click(m.buyBtn)
      P.wait(1)
    end
    local bids2 = {}
    for i, c in ipairs(P.Guard.calls) do
      if i > start and c.name == "PlaceBid" then bids2[#bids2 + 1] = c.args[1] .. ":" .. c.args[2] end
    end
    P.eq(table.concat(bids2, ",", first + 1), "1521001:389,1521002:532", "the two cheapest listings are bought, the 3s 89c one the Min 5s run skipped first")
    P.expect(plain(P, m.state:GetText()):find("Done: bought 2", 1, true), "the run ends at the target", plain(P, m.state:GetText()))

    P.step("the Sniper's gold check holds too: with too little gold a press asks for no quote")
    local wallet = GetMoney()
    P.money(10 - wallet) -- 10 copper left
    P.type(m.itemBox, "Linen Cloth")
    P.type(m.qtyBox, "2")
    P.type(m.maxBox, "40c")
    P.type(m.minBox, "")
    fresh(P, m)
    P.click(m.startBtn)
    local quotes = P.calls("StartCommoditiesPurchase", start + 1)
    P.click(m.buyBtn)
    P.eq(P.calls("StartCommoditiesPurchase", start + 1), quotes, "a press with too little gold asks for no quote")
    P.expect(plain(P, m.state:GetText()):find("you have", 1, true), "the pane says what it costs and what the player has", plain(P, m.state:GetText()))
    P.click(m.stopBtn)
    P.money(wallet - GetMoney())
  end,
}

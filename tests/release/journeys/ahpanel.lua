local function sideTabs(panel)
  local tabs = {}
  for _, tab in ipairs(panel.tabs) do tabs[tab.key] = tab end
  return tabs
end

local function selectTab(P, panel, tab, label)
  local tip = P.hover(tab)
  P.expect(tip and tip:find(label, 1, true), "the side tab identifies itself as " .. label)
  P.click(tab)
  P.eq(panel.section.name:GetText(), label, "the panel opens " .. label)
  P.unhover()
  P.look(label, { panel })
end

return {
  {
    name = "ahpanel-selling",
    title = "A player inspects the Ledger and Goblinomics panels, selects gear, and posts three at a unit price",
    covers = { "fal-228-postitem-unit", "fal-526-ah-mode-tab", "fal-535-gob-tab-glow" },
    features = { "Selling", "Goblinomics tools" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      P.step("Ledger panel at the auctioneer")
      local start = P.mark()
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      local ah = AuctionHouseFrame
      local tabs = sideTabs(panel)
      P.expect(panel:IsVisible(), "the panel is visible at the AH")
      P.eq(P.pro(), false, "an ordinary AH visit starts in Ledger mode")
      P.eq(panel.section.name:GetText(), "Bags", "the panel opens on Bags, its top tab")
      P.look("Ledger Bags", { panel })
      P.expect(not tabs.snipe:IsShown(), "Ledger-only panel does not show Goldmaking tabs")
      selectTab(P, panel, tabs.undercut, "Undercut")
      selectTab(P, panel, tabs.recent, "Recent")
      P.see("Sales, buys, postings")
      selectTab(P, panel, tabs.bags, "Bags")

      P.step("toggle Goblinomics with the goblin tab at the bottom of the side tabs")
      local tip = P.hover(panel.gob)
      P.expect(tip and tip:find("Goblinomics off", 1, true), "the goblin tab says Ledger mode is on", tip)
      P.click(panel.gob)
      local after = P.tooltip()
      P.expect(after and after:find("Goblinomics on", 1, true), "after the click the goblin tab's hover says Goblinomics is on", after)
      P.unhover()
      P.expect(not panel.gob.sel:IsShown() and not panel.gob.icon:IsDesaturated(), "the goblin tab is in colour, with no glow, in Goblinomics")
      P.eq(P.pro(), true, "the AH switch enables Goblinomics")
      for _, pair in ipairs({ { "plan", "Plan" }, { "snipe", "Sniper" }, { "crafts", "Crafts" },
        { "de", "Disenchant" }, { "vendor", "Vendor" }, { "crates", "Crates" } }) do
        selectTab(P, panel, tabs[pair[1]], pair[2])
      end
      P.click(panel.gob)
      P.eq(P.pro(), false, "the AH switch restores Ledger mode")
      P.eq(panel.section.name:GetText(), "Bags", "a hidden tool tab falls back to Bags, the top tab")
      P.expect(not tabs.crates:IsVisible(), "Crates is hidden again")
      selectTab(P, panel, tabs.recent, "Recent")

      P.step("the header is the AH summary: Today and Listed, whatever item is picked")
      local function plain(fs) return P.Ids.plain(fs:GetText() or "") end
      local function header()
        return table.concat({ plain(panel.todayLabel), plain(panel.today), plain(panel.onAHLabel), plain(panel.onAH) }, " | ")
      end
      P.eq(plain(panel.todayLabel), "Today", "the first row is labelled Today")
      P.eq(plain(panel.onAHLabel), "Listed", "the second row is labelled Listed")
      P.expect(panel.hint == nil and panel.advice == nil, "the header has no per-item post hint or price points")
      P.look("the panel header", { panel })
      local headerBefore = header()
      local listedBefore = tonumber(plain(panel.onAH):match("^(%d+) on the AH"))

      P.step("choose gear on the Sell tab")
      P.click(ah.Tabs[2])
      local id = 15210 -- Raider Shortsword from the generated item catalogue, a non-commodity
      -- The default playground Sell tab has no bag picker. This is the client's action for choosing the bag item.
      P.press("select Raider Shortsword from the bags for sale", ah.SetPostItem, ah, { itemID = id })
      local sell = ah.ItemSellFrame
      P.expect(sell:IsVisible(), "the equipment sell frame shows the selected item")
      P.see("Raider Shortsword")
      P.notSee("Post at", "selecting gear puts no post hint in the Ledger AH panel's header")
      P.notSee("sell chance in", "nor a sell chance")
      P.eq(header(), headerBefore, "the header still says only Today and Listed, as before the item was picked")
      P.look("selected gear, panel header", { panel })
      P.click(panel.gob)
      P.eq(header(), headerBefore, "the header is the same in Goblinomics")
      P.notSee("Post at", "nor does Goblinomics add price points")
      P.look("selected gear, Goblinomics panel header", { panel })
      P.click(ah.Tabs[1])
      P.expect(not sell:IsVisible(), "Buy replaces the sell frame")
      P.click(ah.Tabs[3])
      P.expect(not sell:IsVisible(), "the other AH tab does not show the sell frame")
      P.click(ah.Tabs[2])
      P.expect(sell:IsVisible(), "returning to Sell shows the item again")
      P.eq(P.calls(nil, start + 1), 0, "selecting gear, changing mode, and changing tabs never posts or spends")

      P.step("post three equipment items at the unit buyout")
      P.type(sell.QuantityInput.InputBox, "3")
      P.type({ kind = "EditBox", within = sell, n = 1 }, "12345")
      P.eq(sell.PriceInput:GetAmount(), 12345, "the sell frame shows the unit buyout in copper")
      local before = P.mark()
      P.click(sell.PostButton)
      P.eq(P.calls("PostItem", before + 1), 1, "only pressing Post makes one PostItem call")
      P.event("AUCTION_HOUSE_AUCTION_CREATED", 8000001)
      local record
      for _, p in pairs(A.DB.Get().postings) do
        if p.itemID == id and p.qty == 3 and (not record or p.t > record.t) then record = p end
      end
      if P.expect(record ~= nil, "the posting is recorded with quantity three") then
        P.eq(record.unit, 12345, "a multi-item equipment post keeps its per-unit buyout (not divided by three)")
      end
      P.expect(panel.rows[1].e and panel.rows[1].e.itemID == id, "Recent shows the equipment just posted first")
      P.expect(panel.rows[1].kind:GetText():find("x3", 1, true), "Recent displays the posted quantity")

      P.step("close and reopen the panel")
      P.click(panel.CloseButton)
      P.expect(not panel:IsVisible(), "the panel X closes just the panel")
      P.expect(ah:IsVisible(), "the Auction House stayed open")
      P.click("Ledger")
      P.expect(panel:IsVisible(), "the Ledger tab brings the panel back")
      P.ah(false)
      P.expect(not panel:IsVisible(), "closing the AH closes the panel")
      P.ah(true)
      P.eq(tonumber(plain(panel.onAH):match("^(%d+) on the AH")), (listedBefore or 0) + 1, "the next visit's header counts the posting")
    end,
  },
  {
    name = "ahpanel-mode-switch",
    title = "A player enables the AH mode switch, overrides it by hand, then changes profile during a visit",
    covers = { "fal-290-mode-split", "fal-314-ah-switch-followup" },
    features = { "Goblinomics tools", "Selling", "Setup, profiles and settings" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      P.step("an ordinary Auction House visit does not switch")
      P.ah(true)
      P.eq(P.pro(), false, "Goblinomics while the AH is open is off by default")
      P.ah(false)
      P.open("settings")
      -- FAL-299 put the switch behind the cog of the Goblinomics mode row (a less common setting)
      local sp = P.view().pages.settings
      local ctl = sp.keys.ahGoblinomics.control
      for _, g in ipairs(sp.gears) do
        if ctl:GetParent() == g.block.frame or ctl:GetParent():GetParent() == g.block.frame then P.click(g.cog) end
      end
      local setting = "Goblinomics while the AH is open"
      P.click(setting)
      P.eq(A.DB.Get().settings.ahGoblinomics, true, "the General switch is saved")
      P.look("General mode settings")

      P.step("automatic switch at the start and end of a visit")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      P.eq(P.pro(), true, "opening the AH automatically switches to Goblinomics")
      P.expect(sideTabs(panel).snipe:IsVisible(), "the panel reflects the automatic switch")
      P.ah(false)
      P.eq(P.pro(), false, "closing the AH restores Ledger")

      P.step("manual switch wins")
      P.ah(true)
      P.click(panel.gob)
      P.eq(P.pro(), false, "the player can turn Goblinomics off during the visit")
      P.click(panel.gob)
      P.eq(P.pro(), true, "the player explicitly turns Goblinomics back on")
      P.ah(false)
      P.eq(P.pro(), true, "the explicit choice wins when the AH closes")
      P.slash("/fal")
      P.mode(false)

      P.step("switch profile on a visit that automatically switched mode")
      -- The second profile already has Goblinomics and the auto-switch option on. Switching from Goblinomics
      -- to Goblinomics still counts as the player's choice, even though there is no visible mode change.
      P.game("load saved Goblinomics profile", function()
        A.Profiles.Create("Trade profile", "copy")
        A.DB.Get().profiles["Trade profile"].goblinomics = true
        A.DB.Get().profiles["Trade profile"].setupDone = true
      end)
      P.ah(true)
      P.eq(P.pro(), true, "the visit started with the automatic switch")
      P.click(panel.open)
      P.open("settings")
      local page = P.view().pages.settings
      P.type(page.search.edit, "New blank profile")
      P.click({ pattern = "^New blank profile", within = page.hits })
      P.see("Trade profile")
      P.click("Use")
      P.eq(A.Profiles.Active(), "Trade profile", "the player switched to the saved profile")
      P.eq(P.pro(), true, "the new profile is in Goblinomics")
      P.ah(false)
      P.eq(P.pro(), true, "closing the AH does not override the profile's mode")

      -- Reset settings keeps the mode, and an import brings back a save that was in Goblinomics: either is the player's own
      -- doing during the visit, so closing the AH must not flip back to Ledger.
      local function dataPage(tab)
        P.open("settings")
        local pg = P.view().pages.settings
        P.click(pg.rows.data)
        P.click(pg.tabBars.data.buttons[tab]) -- FAL-299 split Data & backups into tabs
        return pg
      end
      local function action(pg, label)
        local target = { text = A.L[label], within = pg.scroll }
        while not P.has(target) do
          local before = pg.scroll:GetVerticalScroll()
          P.wheel(pg.scroll, -4)
          if pg.scroll:GetVerticalScroll() == before then break end
        end
        P.click(target)
      end
      local function startVisit()
        P.mode(false)
        P.game("the profile switches to Goblinomics while the AH is open", function() A.DB.Get().settings.ahGoblinomics = true end)
        P.ah(true)
        P.eq(P.pro(), true, "the visit starts with the automatic switch")
        P.click(panel.open)
      end

      P.step("export a Goblinomics save for the import")
      P.mode(true)
      local pg = dataPage("export")
      action(pg, "Export string...")
      local box = AHLedgerExportFrame
      P.expect(box and box:IsShown(), "the export opens a copyable window")
      local text = box and box.edit:GetText() or ""
      P.expect(#text > 0, "the export box holds the save")
      P.escape()

      P.step("reset settings during a visit that automatically switched mode")
      startVisit()
      pg = dataPage("danger")
      action(pg, "Reset settings...")
      local d = AHLedgerResetDialog
      if P.expect(d and d:IsShown(), "Reset settings asks first") then
        P.click(d.go)
        P.eq(P.pro(), true, "Reset settings keeps Goblinomics mode")
        P.ah(false)
        P.eq(P.pro(), true, "closing the AH after a reset does not flip back to Ledger")
      end
      local toast = AHLedgerResetToast
      if toast and toast:IsShown() then P.click(toast.ok) end

      P.step("import a save during a visit that automatically switched mode")
      startVisit()
      pg = dataPage("import")
      action(pg, "Import string...")
      local dlg = AHLedgerDataImportFrame
      if P.expect(dlg and dlg:IsShown(), "Import string opens the paste dialog") then
        P.press("paste into the import box", dlg.edit.SetText, dlg.edit, text)
        P.click(dlg.replace)
        P.click(dlg.replace)
        P.eq(P.pro(), true, "the imported save is in Goblinomics")
        P.escape()
        P.ah(false)
        P.eq(P.pro(), true, "closing the AH after an import does not flip back to Ledger")
        P.look("after import in a visit")
      end
    end,
  },
  {
    name = "ahpanel-header",
    title = "A player with nothing recorded opens the AH panel: Today says no sales and Listed says nothing on the AH, then a posting is counted",
    covers = { "ahpanel-header-summary" },
    features = { "Selling" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A = P.A
      local function plain(fs) return P.Ids.plain(fs:GetText() or "") end
      P.step("an empty ledger at the auctioneer")
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      if not P.expect(panel and panel:IsVisible(), "the panel is visible at the AH") then return end
      P.eq(plain(panel.todayLabel), "Today", "the first row is labelled Today")
      P.eq(plain(panel.onAHLabel), "Listed", "the second row is labelled Listed")
      P.eq(plain(panel.today), "no sales", "a day with nothing sold reads no sales, not a bare 0")
      P.eq(plain(panel.onAH), "nothing on the AH", "an empty AH reads nothing on the AH, not 0")
      P.see("Today")
      P.see("Listed")
      P.notSee("Post at", "the header has no post hint")
      P.expect(panel.hint == nil and panel.advice == nil, "the header has no per-item post hint or price points")
      P.look("header of an empty ledger", { panel })

      P.step("the player posts four Runecloth")
      P.ahPost(14047, 4, 30000, { deposit = 150 })
      P.wait(3)
      P.eq(plain(panel.onAH), "1 on the AH · none end in 2h", "the auction is counted, none ends within 2h")
      local today = plain(panel.today)
      P.expect(today:find("^%-") and today:find("no sales", 1, true), "the deposit shows as a loss with no sales: " .. today)
      P.expect(panel.today:GetText():find("|cffff4040", 1, true), "the loss is red")
      P.expect(panel.today:GetLeft() == panel.onAH:GetLeft(), "both values start in one column")
      P.look("header with one auction", { panel })
    end,
  },
  {
    name = "ahpanel-tabs",
    title = "A player opens every side tab of the AH panel in Ledger and in Goblinomics with an item selected",
    covers = {},
    features = { "Selling", "Goblinomics tools" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local start = P.mark()
      P.ah(true)
      local panel = A.UI.AHPanelFrame()
      P.click(AuctionHouseFrame.Tabs[2])
      P.press("select Raider Shortsword from the bags for sale", AuctionHouseFrame.SetPostItem, AuctionHouseFrame, { itemID = 15210 })
      P.notSee("Post at", "an item picked for sale puts no post hint in the panel header")
      for _, pro in ipairs({ false, true }) do
        P.step(pro and "every Goblinomics tab" or "every Ledger tab")
        if P.pro() ~= pro then P.click(panel.gob) end
        P.eq(P.pro(), pro, "the AH switch shows the mode under test")
        local shown = 0
        for _, tab in ipairs(panel.tabs) do
          if tab:IsVisible() then
            shown = shown + 1
            P.click(tab)
            P.expect(panel.section.name:GetText() == tab.text, "the " .. tab.key .. " tab opens its own section")
            P.look((pro and "Goblinomics " or "Ledger ") .. tab.key, { panel })
          end
        end
        P.expect(shown == (pro and 10 or 3), "the mode shows its own tabs (" .. shown .. ")")
      end
      P.eq(P.calls(nil, start + 1), 0, "opening every panel tab never posts or spends")
    end,
  },
}

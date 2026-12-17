-- A player picks a home layout for each mode, changes it in the page header, and opens Stash from Detailed.
return {
  name = "fal-402-home-layouts",
  title = "A player switches layouts, shares a mode's pick and opens Stash from Held stock",
  covers = { "fal-402-home-layouts" },
  features = { "How it works", "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local v = P.view()
    local lp = v.pages.ledger
    local function homeSettings()
      P.open("settings")
      local sp = v.pages.settings
      P.settingsCard("everyday", "window")
      return sp
    end
    -- The Net worth panel is Simple's; Detailed has Wealth instead. The chart's Profit | Gold | Net worth switch keeps a
    -- "Net worth" button in both layouts (FAL-434) and panel titles are sentence case (FAL-459), so the words alone
    -- no longer tell the panel from the button: ask for the panel itself (found by its title while Simple shows it).
    local worth
    local function worthPanelShown()
      for _, panel in ipairs(not worth and lp.panels or {}) do
        if panel.title and P.Ids.plain(panel.title:GetText() or "") == "Net worth" then worth = panel end
      end
      if not P.expect(worth, "the Ledger page has a Net worth panel") then return false end
      return worth:IsVisible()
    end
    P.step("Ledger starts with Simple")
    P.open("ledger")
    P.see("Net worth")
    P.expect(worthPanelShown(), "Simple shows the Net worth panel")
    P.see("AH")
    P.notSee("Next move")

    P.step("choose Detailed in Ledger Settings")
    local sp = homeSettings()
    P.click(sp.homePicks.homeLedger.detailed)
    P.open("ledger")
    P.see("Wealth")
    P.see("Held stock")
    P.expect(not worthPanelShown(), "Detailed shows Wealth, not the Net worth panel")
    P.expect(not lp.ribbon.frame:IsVisible(), "Ledger mode has no tools ribbon")
    P.click(lp.wealth.stashLink)
    P.eq(v.page, "bags", "Held stock opens Bags")
    P.eq(v.pages.bags.columns:View(), "stash", "Bags opens in Stash")

    P.step("choose Simple in Goblinomics without changing Ledger mode")
    P.mode(true)
    sp = homeSettings()
    P.click(sp.homePicks.homeGob.simple)
    P.open("ledger")
    P.see("Net worth")
    P.expect(worthPanelShown(), "Simple in Goblinomics shows the Net worth panel")
    P.expect(lp.ribbon.frame:IsVisible(), "Goblinomics shows the ribbon in Simple")
    P.mode(false)
    P.open("ledger")
    P.see("Wealth")

    P.step("link both modes and switch to Simple from the page header")
    sp = homeSettings()
    P.click(sp.homeSame)
    P.open("ledger")
    P.click(lp.layoutButtons.simple)
    P.see("Net worth")
    P.expect(worthPanelShown(), "the page header's Simple brings the Net worth panel back")
    P.mode(true)
    P.open("ledger")
    P.see("Net worth")
    P.expect(worthPanelShown(), "the shared Simple layout shows the Net worth panel in Goblinomics")
    P.notSee("Next move")
    P.look("shared Simple in Goblinomics")
  end,
}

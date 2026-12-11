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
      P.click(sp.rows.home)
      return sp
    end
    P.step("Ledger starts with Simple")
    P.open("ledger")
    P.see("NET WORTH")
    P.see("Auction house")
    P.notSee("NEXT MOVE")

    P.step("choose Detailed in Ledger Settings")
    local sp = homeSettings()
    P.click(sp.homePicks.homeLedger.detailed)
    P.open("ledger")
    P.see("WEALTH")
    P.see("HELD STOCK")
    P.notSee("NET WORTH")
    P.expect(not lp.ribbon.frame:IsVisible(), "Ledger mode has no tools ribbon")
    P.click(lp.wealth.stashLink)
    P.eq(v.page, "bags", "Held stock opens Bags")
    P.eq(v.pages.bags.columns:View(), "stash", "Bags opens in Stash")

    P.step("choose Simple in Goblinomics without changing Ledger mode")
    P.mode(true)
    sp = homeSettings()
    P.click(sp.homePicks.homeGob.simple)
    P.open("ledger")
    P.see("NET WORTH")
    P.expect(lp.ribbon.frame:IsVisible(), "Goblinomics shows the ribbon in Simple")
    P.mode(false)
    P.open("ledger")
    P.see("WEALTH")

    P.step("link both modes and switch to Simple from the page header")
    sp = homeSettings()
    P.click(sp.homeSame)
    P.open("ledger")
    P.click(lp.layoutButtons.simple)
    P.see("NET WORTH")
    P.mode(true)
    P.open("ledger")
    P.see("NET WORTH")
    P.notSee("NEXT MOVE")
    P.look("shared Simple in Goblinomics")
  end,
}

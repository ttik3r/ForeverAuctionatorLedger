return {
  {
    name = "setup-first-run",
    title = "A fresh install walks through setup and opens the Ledger",
    covers = {},
    features = { "Setup, profiles and settings", "Installing and where data lives" },
    boot = { data = "empty" },
    run = function(P)
      local A, L = P.A, P.A.L
      P.step("wait for setup after login")
      P.wait(4)
      P.eq(P.view().page, "setup", "setup opens on its own on the first login")
      local page = P.view().pages.setup
      P.eq(page.step, "mode", "setup starts with the choice of modes")
      P.look("first login")

      P.step("choose Ledger and walk through every applicable step")
      P.click(page.cards[1])
      P.eq(P.pro(), false, "the Ledger choice leaves Goblinomics off")
      local steps = A.Setup.Steps()
      for i = 2, #steps - 1 do
        P.eq(page.step, steps[i], "setup reaches " .. steps[i])
        P.look("setup " .. steps[i])
        P.click(L["Continue"])
      end
      P.eq(page.step, "start", "setup reaches its final page")
      P.look("ready to open the Ledger")
      P.click(L["Open the Ledger"])
      P.eq(A.DB.Get().settings.setupDone, true, "setup is complete")
      P.eq(P.view().page, "ledger", "the setup button opens the Ledger")
      P.look("the new Ledger")
    end,
  },
  {
    name = "setup-shortcuts",
    title = "A player skips setup, reopens it and uses the usual settings for the remaining steps",
    covers = {},
    features = { "Setup, profiles and settings" },
    boot = { data = "empty" },
    run = function(P)
      local A, L = P.A, P.A.L
      P.step("skip setup on the first login")
      P.wait(4)
      P.click(L["Skip setup"])
      P.eq(A.DB.Get().settings.setupDone, true, "skipping dismisses first-run setup")
      P.eq(P.view().page, "ledger", "skip opens the Ledger")

      P.step("reopen setup from the Profiles section")
      P.open("settings")
      local settings = P.view().pages.settings
      P.click(settings.rows.general)
      P.settingsTab("profiles")
      local again = { text = L["Run setup again"], within = settings.scroll }
      for _ = 1, 30 do
        if P.has(again) then break end
        P.wheel(settings.scroll, -2)
      end
      P.click(again)
      P.eq(P.view().page, "setup", "Run setup again reopens the wizard")
      local page = P.view().pages.setup
      P.click(page.cards[2])
      P.eq(P.pro(), true, "the second mode card chooses Goblinomics")
      P.click(L["Back"])
      P.eq(page.step, "mode", "Back returns to the mode cards")
      P.click(page.cards[2])
      P.click(L["Use the usual for the rest"])
      P.eq(page.step, "start", "the usual settings skip to the last step")
      P.look("Goblinomics setup summary")
      P.click(L["Open Plan"])
      P.eq(P.view().page, "goldmaking", "setup opens the Goblinomics page")
      P.eq(A.DB.Get().settings.goldTab, "plan", "Plan is selected")
    end,
  },
}

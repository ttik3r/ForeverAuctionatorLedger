-- A Ledger player opens the window and looks around every tab, then the Goblinomics player does the same.
return {
  title = "A player opens the window and looks around every tab in both modes",
  features = { "How it works", "Activity", "Stats" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    P.step("Ledger tabs")
    P.see("Forever Auctionator Ledger")
    for _, key in ipairs({ "activity", "market", "bags", "stats", "ledger" }) do
      P.open(key)
      P.eq(P.view().page, key, "the " .. key .. " tab opens its page")
      P.look(key)
    end
    P.step("switch to Goblinomics")
    P.mode(true)
    P.look("goblinomics " .. tostring(P.view().page))
    P.step("Goblinomics tools")
    for _, m in ipairs(A.UI.GOLD_MODES or {}) do
      local tab = P.view().tradeTabs and P.view().tradeTabs[m[1]]
      if tab and tab:IsVisible() then
        P.click(tab)
        P.look("tool " .. m[1])
      end
    end
    P.step("back to Ledger")
    P.mode(false)
    P.eq(P.pro(), false, "the logo switches back to Ledger")
  end,
}

-- Goldmaking lists emptied by a threshold: Plan, Sniper results and Recommended show the active value in a second line.
return {
  name = "fal-398-empty-hints-gold",
  title = "A Plan emptied by Min profit shows the current Min profit",
  covers = { "fal-398-empty-hints-gold" },
  features = { "Goblinomics tools" },
  run = function(P)
    local A = P.A
    local st = A.DB.Get().settings
    P.open("plan")
    local pv = P.view().pages.goldmaking.planView
    P.step("Min profit 999999g: no action clears it")
    st.planMinProfit = 9999990000
    P.view().pages.goldmaking:RefreshPlan(); P.wait(5); P.view().pages.goldmaking:RefreshPlan()
    local text = pv.list.empty:GetText() or ""
    P.expect(text:find("\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(9999990000)), 1, true) ~= nil,
      "a second line shows the current min profit: " .. text)
    P.look("plan under min profit", { P.window() })
    st.planMinProfit = nil
    P.view().pages.goldmaking:RefreshPlan()
  end,
}

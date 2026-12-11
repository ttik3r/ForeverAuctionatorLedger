-- Disenchant and Vendor deals with every deal under Min profit: each empty list names the floor on a second line.
return {
  name = "fal-399-empty-hints-deals",
  title = "With Min profit over every deal, Disenchant and Vendor deals show the current min profit",
  covers = { "fal-399-empty-hints-deals" },
  features = { "Goblinomics tools" },
  run = function(P)
    local A = P.A
    local st = A.DB.Get().settings
    local want = "\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(1000000000))
    P.step("Min profit per deal 100000g: no disenchant or vendor deal clears it")
    st.dealMinProfit = 1000000000
    P.open("crafts")
    P.open("de")
    P.wait(3)
    local dp = P.view().pages.goldmaking
    P.eq(#dp.de.rows, 0, "no disenchant deal shows")
    local text = dp.de.list.empty:GetText() or ""
    P.expect(text:find(want, 1, true) ~= nil, "Disenchant shows the current min profit on a second line: " .. text)
    P.look("disenchant under min profit", { P.window() })
    P.open("vendor")
    P.wait(3)
    P.eq(#dp.vd.rows, 0, "no vendor deal shows")
    text = dp.vd.list.empty:GetText() or ""
    P.expect(text:find(want, 1, true) ~= nil, "Vendor deals show the current min profit on a second line: " .. text)
    st.dealMinProfit = nil
  end,
}

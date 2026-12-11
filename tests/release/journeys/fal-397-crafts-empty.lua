-- Crafts with every recipe under Min profit: the empty list says how many recipes make money and names the floor,
-- instead of saying that none does.
return {
  name = "fal-397-crafts-empty",
  title = "With Min profit over every recipe, Crafts says how many recipes make money under it",
  covers = { "fal-397-crafts-empty" },
  features = { "Goblinomics tools" },
  run = function(P)
    local A = P.A
    local st = A.DB.Get().settings
    P.open("crafts")
    local page = P.view().pages.goldmaking
    local all = #page.rows
    P.expect(all > 0, "the player has recipes that make money: " .. all)
    P.step("Min profit per deal 1000g: no recipe clears it")
    st.dealMinProfit = 10000000
    page:Refresh()
    P.eq(#page.rows, 0, "no recipe shows")
    local text = page.clist.empty:GetText() or ""
    P.expect(text:find(("%d recipes make money, none %s+ per craft"):format(all, A.Util.CoinsShort(10000000)), 1, true) ~= nil,
      "the list counts the recipes under Min profit: " .. text)
    P.expect(text:find("Min profit per deal", 1, true) ~= nil, "it names the setting that hides them: " .. text)
    P.expect(text:find("\n" .. A.L["Current min profit: %s"]:format(A.Util.CoinsShort(10000000)), 1, true) ~= nil,
      "a second line shows the current min profit: " .. text)
    P.look("crafts all under min profit", { P.window() })
    st.dealMinProfit = nil
    page:Refresh()
    P.eq(#page.rows, all, "Min profit off brings every recipe back")
  end,
}

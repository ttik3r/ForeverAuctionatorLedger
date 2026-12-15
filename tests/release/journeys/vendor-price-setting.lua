-- Settings > Tooltips: "Hide the vendor sell price line" sits under What shows and works with the Tooltips module off.
return {
  name = "vendor-price-setting",
  title = "A player hides the vendor sell price line from Settings > Tooltips with the Tooltips module off",
  covers = { "fal-392-vendor-price-setting" },
  features = { "Setup, profiles and settings" },
  boot = {},
  run = function(P)
    local A, L = P.A, P.A.L
    P.game("the Tooltips module is off", function() A.Modules.Set("tooltip", false) end)
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.tooltips)
    P.step("the check sits under What shows, with no Vendor price heading")
    P.see(L["What shows"], "the What shows heading")
    P.notSee(L["Vendor price"]:upper(), "no separate Vendor price heading (the editor's Vendor price chip is no heading)")
    local hide = P.find({ text = L["Hide the vendor sell price line"], within = page.scroll })
    P.expect(hide and hide.f:IsEnabled(), "the check stays live with the module off")
    P.step("tick it")
    P.click({ text = L["Hide the vendor sell price line"], within = page.scroll })
    P.expect(A.Tooltip.Config().hideSellPrice == true, "the sell price line is hidden")
    P.click({ text = L["Hide the vendor sell price line"], within = page.scroll })
    P.expect(A.Tooltip.Config().hideSellPrice == false, "unticking shows it again")
  end,
}

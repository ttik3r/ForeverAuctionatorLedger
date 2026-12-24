-- The Tooltip Editor's game sell price line (AGB-392, AGB-552): its Off button hides the game's own Sell Price line, and
-- it works with the Tooltips module off.
return {
  name = "vendor-price-setting",
  title = "A player hides the game's sell price line in the Tooltip Editor with the Tooltips module off",
  covers = { "agb-392-vendor-price-setting" },
  features = { "Setup, profiles and settings" },
  boot = {},
  run = function(P)
    local A = P.A
    P.game("the Tooltips module is off", function() A.Modules.Set("tooltip", false) end)
    P.step("the editor's button stays live with the module off")
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("tooltips", "tooltip")
    P.expect(page.tipEditorBtn and page.tipEditorBtn:IsEnabled(), "Open Tooltip Editor stays live with the module off")
    P.step("turn the game sell price line Off")
    P.tipLine("sellPrice", "off")
    P.expect(A.Tooltip.Config().hideSellPrice == true, "the sell price line is hidden")
    P.tipLine("sellPrice", "always")
    P.expect(A.Tooltip.Config().hideSellPrice == false, "On shows it again")
    P.press("close the Tooltip Editor", A.UI.TooltipEditor.Close)
  end,
}

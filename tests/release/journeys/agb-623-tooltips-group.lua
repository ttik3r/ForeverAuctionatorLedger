-- AGB-623: the item tooltip settings have a group of their own. Settings lists Tooltips right after Prices and deals,
-- with one tab, Tooltip Editor, that holds the switch and the Open Tooltip Editor button; Prices and deals lost the tab;
-- a search for a tooltip line lands there, /agb tooltips opens the editor, and the editor's back link returns to the tab.

return {
  name = "agb-623-tooltips-group",
  title = "A player finds the item tooltip settings in Settings > Tooltips > Tooltip Editor, by the tree, by search and by the editor's back link",
  covers = { "agb-623-tooltips-group" },
  features = { "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local L, SE = A.L, A.Settings
    local st = function() return A.DB.Get().settings end

    P.step("the list reads Tooltips right after Prices and deals, then Crafting")
    P.open("settings")
    local page = P.view().pages.settings
    local order = {}
    for _, d in ipairs(SE.SECTIONS) do order[#order + 1] = d.key end
    P.eq(table.concat(order, ","), "everyday,selling,mail,bags,market,tooltips,crafting,yours,about", "the group order")
    local row = page.rows.tooltips
    P.expect(row and row:IsVisible() and row.name:GetText() == L["Tooltips"], "the tree has a Tooltips row")
    P.expect(page.rows.market:GetTop() > row:GetTop() and row:GetTop() > page.rows.crafting:GetTop(), "Tooltips sits between Prices and deals and Crafting")

    P.step("Tooltips opens on its one tab, Tooltip Editor; Prices and deals has no such tab")
    P.click(row)
    local tabs = SE.Tabs("tooltips")
    P.eq(#tabs, 1, "Tooltips has one tab")
    P.eq(tabs[1].key, "tooltip", "the tab is the tooltip tab")
    P.expect(page.tabRows.tooltips.tooltip:IsVisible(), "the tab row shows under the group")
    P.eq(page.tabRows.tooltips.tooltip.name:GetText(), L["Tooltip Editor"], "the tab reads Tooltip Editor")
    for _, t in ipairs(SE.Tabs("market")) do P.expect(t.key ~= "tooltip", "Prices and deals has no tooltip tab") end
    local card = page.cards.tooltip
    P.expect(card and card.frame:IsVisible() and card.switch and card.switch:IsVisible(), "the tab shows the card with its switch")
    P.expect(page.tipEditorBtn and page.tipEditorBtn:IsVisible(), "the Open Tooltip Editor button is on the tab")

    P.step("the button opens the editor and its back link returns to Tooltips > Tooltip Editor")
    P.click(page.tipEditorBtn)
    local TE = A.UI.TooltipEditor
    P.expect(TE.Shown(), "the button opens the Tooltip Editor")
    P.press("close the editor", TE.Close)
    P.slash("/agb tooltips")
    P.expect(TE.Shown(), "/agb tooltips opens the editor")
    P.press("close the editor", TE.Close)

    P.step("a search for a tooltip line lands under Tooltips")
    P.click(page.rows.market)
    P.type(page.search.edit, "Item tooltip lines")
    local hit
    for _, b in ipairs(page.hits.bars) do if b:IsShown() and b.rec.section == "tooltips" then hit = b; break end end
    P.eq(#page.hits.bars > 0 and page.hits.bars[1].rec.section, "tooltips", "the first place found is in the Tooltips group")
    P.expect(hit ~= nil, "the hit is in the Tooltips group")
    if hit then P.click(hit) end
    P.eq(page.section, "tooltips", "the hit opens Tooltips")

    P.step("a tab saved from before the move opens the new group")
    st().settingsSection, st().settingsTab = "market", "tooltip"
    page:Refresh()
    P.eq(page.section, "tooltips", "the saved section is Tooltips now")
    P.eq(page.tab, "tooltip", "and its tab")
  end,
}

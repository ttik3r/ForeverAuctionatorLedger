-- FAL-411: the Auction House panel opens on Bags, and a ribbon right of its X swaps the list for the shopping list.
-- The playground does not draw Blizzard StaticPopup frames, so the Clear confirmation is pressed through its real Accept.
local function popupPress(P, name, click)
  local pending, show = nil, StaticPopup_Show
  StaticPopup_Show = function(which, text, arg, data)
    if which == name then pending = { data = data } end
  end
  click()
  StaticPopup_Show = show
  if not P.expect(pending, name .. " asks to confirm") then return function() end end
  return function() P.press("confirm " .. name, StaticPopupDialogs[name].OnAccept, nil, pending.data) end
end

return {
  name = "fal-411-helper-shopping",
  title = "A player opens the Auction House on Bags, swaps the panel's list for the shopping list with the ribbon, and back",
  covers = { "fal-411-helper-shopping" },
  features = { "Selling", "Activity" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local rec = { searches = {}, advanced = {} }

    P.step("the panel opens on Bags")
    P.game("Auctionator records the AH searches", function()
      local api = Auctionator.API.v1
      api.MultiSearchExact = function(_, names) rec.searches[#rec.searches + 1] = names end
      api.MultiSearchAdvanced = function(_, terms) rec.advanced[#rec.advanced + 1] = terms end
    end)
    P.game("an empty shopping list", function() A.Shopping.Clear(P.db()) end)
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    local rib = panel.shopTab
    P.expect(panel:IsVisible(), "the Ledger panel is at the AH")
    P.eq(panel.tabs[1].key, "bags", "Bags is the top tab")
    P.eq(panel.section.name:GetText(), "Bags", "the panel opens on Bags")
    P.expect(panel.bags.frame:IsShown() and not panel.list:IsShown(), "the Bags list shows, not the activity list")
    P.expect(panel.tabs[1].sel:IsShown(), "the top tab is the selected one")
    P.expect(not panel.shopSearch:IsShown() and not panel.shopClear:IsShown(), "Search on AH and Clear are not shown on Bags")

    P.step("the ribbon sits right of the X")
    P.expect(rib:IsVisible(), "the shopping list ribbon is shown on the panel")
    local rl, rb, rw, rh = rib:GetRect()
    local pl, _, pw = panel:GetRect()
    local xl, xb, xw, xh = panel.CloseButton:GetRect()
    P.expect(math.abs(rl - (pl + pw)) < 1 and rl >= xl + xw - 0.5 and rb < xb + xh and rb + rh > xb,
      "the ribbon hangs off the panel's edge, level with and right of the X")
    P.expect(rw < panel.tabs[1]:GetWidth(), "the ribbon is smaller than the side tabs")
    local tip = P.hover(rib)
    P.expect(tip and tip:find("Ledger Shopping List", 1, true) and tip:find("click again to go back", 1, true),
      "the ribbon's tooltip names the shopping list and says a second click goes back", tip)
    P.unhover()

    P.step("put two items on the shopping list from the Recent rows' menu")
    P.click(panel.tabs[2])
    P.eq(panel.section.name:GetText(), "Recent", "the Recent tab lists the activity")
    local added = {}
    for _ = 1, 2 do
      local row
      for _, r in ipairs(panel.rows) do
        if r:IsVisible() and r.e and r.e.itemID and not A.Shopping.Has(P.db(), r.e.itemID) then row = r; break end
      end
      if not P.expect(row, "Recent has an item that is not on the shopping list yet") then return end
      local id, name = row.e.itemID, row.e.itemName
      P.rightClick(row)
      P.pick("Add to Ledger Shopping List")
      P.expect(A.Shopping.Has(P.db(), id), "the item menu put " .. tostring(name) .. " on the shopping list")
      added[#added + 1] = { id = id, name = name }
    end
    P.game("the first item set to three", function() A.Shopping.SetQty(P.db(), added[1].id, 3) end)
    P.click(panel.tabs[1])
    P.eq(panel.section.name:GetText(), "Bags", "back on Bags before the ribbon")

    P.step("the ribbon shows the shopping list")
    P.click(rib)
    P.eq(panel.section.name:GetText(), "Ledger Shopping List", "the panel header names the shopping list")
    P.expect(panel.list:IsShown() and not panel.bags.frame:IsShown(), "the shopping rows replace the Bags list")
    P.expect(rib.sel:IsShown(), "the ribbon shows as selected")
    P.expect(not panel.empty:IsShown(), "the list is not empty")
    local shown = {}
    for _, r in ipairs(panel.rows) do
      if r:IsVisible() and r.e and r.e.itemID then shown[r.e.itemID] = r end
    end
    for i, it in ipairs(added) do
      local r = shown[it.id]
      if P.expect(r, "the shopping list shows " .. tostring(it.name)) then
        P.expect((r.name:GetText() or ""):find(it.name, 1, true), "the row names " .. tostring(it.name))
        P.expect((r.kind:GetText() or ""):find("x" .. (i == 1 and 3 or 1), 1, true), "the row shows the quantity set for " .. tostring(it.name))
      end
    end
    P.see("Total:", "the header gives the list's total")
    P.expect(panel.shopSearch:IsVisible() and panel.shopClear:IsVisible(), "Search on AH and Clear show under the rows")
    P.eq(panel.shopSearch:GetText(), "Search on AH", "the search button's label")
    P.eq(panel.shopClear:GetText(), "Clear", "the clear button's label")
    P.expect(panel.shopSearch:GetTop() <= panel.list:GetBottom() + 4 and panel.shopClear:GetTop() <= panel.list:GetBottom() + 4,
      "the buttons sit under the rows")
    P.expect(panel.shopSearch:IsEnabled() and panel.shopClear:IsEnabled(), "both buttons work with items on the list")
    P.look("shopping list in the AH panel", { panel })

    P.step("Search on AH searches the list")
    local n = #rec.advanced
    P.click(panel.shopSearch)
    P.eq(#rec.advanced, n + 1, "Search on AH makes one search with the whole list")
    P.expect(rec.advanced[#rec.advanced] and #rec.advanced[#rec.advanced] == #added, "the search holds every entry")
    P.eq(panel.section.name:GetText(), "Ledger Shopping List", "a search leaves the shopping list showing")

    P.step("the ribbon again brings Bags back")
    P.click(rib)
    P.eq(panel.section.name:GetText(), "Bags", "the second click goes back to Bags")
    P.expect(panel.bags.frame:IsShown() and not panel.list:IsShown(), "the Bags list is back")
    P.expect(not rib.sel:IsShown(), "the ribbon is not selected")
    P.expect(not panel.shopSearch:IsShown() and not panel.shopClear:IsShown(), "Search on AH and Clear are gone")
    P.look("Bags after the ribbon", { panel })

    P.step("the ribbon goes back to the tab the player came from")
    P.click(panel.tabs[2])
    P.click(rib)
    P.eq(panel.section.name:GetText(), "Ledger Shopping List", "the ribbon shows the list from Recent too")
    P.click(rib)
    P.eq(panel.section.name:GetText(), "Recent", "the second click returns to Recent")

    P.step("Clear empties the list")
    P.click(rib)
    local accept = popupPress(P, "AHLEDGER_CLEAR_SHOPPING", function() P.click(panel.shopClear) end)
    P.eq(A.Shopping.Count(P.db()), #added, "Clear asks first and takes nothing off")
    accept()
    P.eq(A.Shopping.Count(P.db()), 0, "the confirmed Clear empties the shopping list")
    P.expect(panel.empty:IsShown() and panel.empty:GetText():find("Nothing on the Ledger Shopping List", 1, true), "the empty list says so")
    P.expect(not panel.shopSearch:IsEnabled() and not panel.shopClear:IsEnabled(), "Search on AH and Clear wait for an item")
    P.click(rib)
    P.eq(panel.section.name:GetText(), "Recent", "the ribbon goes back once more")
  end,
}

-- Market's Groups list in sections, and Category under Filters (FAL-481): All watched and Ungrouped, then My groups (the
-- ones the player made) and Default groups (the ones Watch these on the Farming page made). The Category tree moved
-- into the Filters tab under the other filters, and the tab's count includes the category the player picked.

local function mkt(P) return P.view().pages.market end

-- Answers the add-on's popups: catches StaticPopup_Show, then accept(which, text) presses the popup's Accept with the text
-- typed into its edit box (the mock draws no popup frame).
local function popups(P)
  local shown, real = {}, StaticPopup_Show
  StaticPopup_Show = function(which, text1, text2, data) shown[#shown + 1] = { which = which, text1 = text1, data = data } end
  local pop = { shown = shown }
  function pop.accept(which, text)
    local s = shown[#shown]
    if not P.expect(s and s.which == which, "the popup " .. which .. " was not asked (last: " .. tostring(s and s.which) .. ")") then return false end
    local box = { GetText = function() return text end }
    P.press("press Accept on " .. which .. (text and (' with "' .. text .. '"') or ""), function()
      StaticPopupDialogs[which].OnAccept({ editBox = box, EditBox = box, GetEditBox = function() return box end }, s.data)
    end)
    return true
  end
  function pop.restore() StaticPopup_Show = real end
  return pop
end

-- The rows of the groups list as the player reads it, top to bottom: headings as "#NAME", groups by name.
local function groupRows(P, mv)
  local out = {}
  mv.groupBox:ForEachFrame(function(row)
    if row.data and row:IsVisible() then out[#out + 1] = { top = row:GetTop(), d = row.data, frame = row } end
  end)
  table.sort(out, function(a, b) return a.top > b.top end)
  local names = {}
  for i, r in ipairs(out) do names[i] = r.d.header and ("#" .. r.d.name) or r.d.name end
  return names, out
end

local KINDS = { "Herbs", "Mining", "Skinning", "Cloth", "Fish & meat", "Elementals" }

return {
  name = "fal-481-market-groups",
  title = "A player reads Market's groups in My groups and Default groups sections, and finds Category under Filters",
  covers = { "fal-481-market-groups" },
  features = { "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local s = A.UI.Settings()
    local pop = popups(P)

    P.game("the player has made no watch groups yet", function()
      local ids = {}
      for _, g in ipairs(A.Watch.Groups(s)) do if g.id ~= A.Watch.UNGROUPED then ids[#ids + 1] = g.id end end
      for _, id in ipairs(ids) do A.Watch.Delete(s, id) end
    end)
    P.step("with only Ungrouped the list has no section heading")
    P.open("market")
    local mv = mkt(P)
    local names = groupRows(P, mv)
    P.eq(table.concat(names, "|"), "All watched|Ungrouped", "All watched and Ungrouped, nothing else")
    P.notSee("MY GROUPS")
    P.notSee("DEFAULT GROUPS")

    P.step("a group the player makes sits under My groups")
    P.click(mv.buttons.new)
    pop.accept("AHLEDGER_NEW_GROUP", "My herbs")
    names = groupRows(P, mv)
    P.eq(table.concat(names, "|"), "All watched|Ungrouped|#My groups|My herbs", "the player's group is under the My groups heading")
    P.see("MY GROUPS", "the heading is drawn in capitals, like the pane's other labels")
    P.notSee("DEFAULT GROUPS")

    P.step("Watch these on the Farming page makes the Default groups")
    P.open("farming")
    local fp = P.view().pages.farming
    P.click("Materials")
    P.click(fp.watchButton)
    P.open("market")
    names = groupRows(P, mv)
    local want = { "All watched", "Ungrouped", "#My groups", "My herbs", "#Default groups" }
    for _, g in ipairs(A.Watch.Groups(s)) do -- each in the order they were made
      if A.Watch.IsDefault(g) then want[#want + 1] = g.name end
    end
    P.eq(#want, 5 + #KINDS, "Watch these made a group for each kind")
    for _, k in ipairs(KINDS) do
      local found
      for _, n in ipairs(want) do if n == k then found = true end end
      P.expect(found, "the " .. k .. " group is a default group")
    end
    P.eq(table.concat(names, "|"), table.concat(want, "|"), "My groups, then Default groups in the order they were made")
    P.see("DEFAULT GROUPS")
    P.look("Market groups in sections")

    P.step("a heading is no button; a group of either section opens, and a default group can be renamed or deleted")
    local _, rows = groupRows(P, mv)
    local head, herbs
    for _, r in ipairs(rows) do
      if r.d.header and r.d.name == A.L["My groups"] then head = r.frame end
      if r.d.name == "Herbs" then herbs = r.frame end
    end
    local open = mv:Group()
    P.expect(head and not head:IsMouseEnabled(), "a section heading takes no mouse: it is no button")
    P.eq(mv:Group(), open, "so the open group stays")
    P.click(herbs)
    P.eq(mv:Group(), herbs.data.id, "a click on a default group opens it")
    P.expect(mv.buttons.rename:IsEnabled() and mv.buttons.delete:IsEnabled(), "Rename and Delete work on a default group")
    P.click({ text = "My herbs", within = mv.groupList })
    P.expect(mv.buttons.rename:IsEnabled(), "and on the player's own group")

    P.step("Category sits in the Filters tab under the other filters, not in a tab of its own")
    P.expect(not P.has({ kind = "Button", text = "Category" }), "the pane has no Category tab")
    P.eq(mv.buttons.category, nil, "no Category tab exists")
    P.click(mv.buttons.filters)
    P.eq(mv.pane, "filters", "the Filters tab opens")
    P.expect(mv.catList:IsVisible() and mv.buttons.owned:IsVisible() and not mv.groupList:IsVisible(), "the category tree shows with the filters")
    P.see("CATEGORY", "the Category label heads the tree")
    P.expect(mv.catList:GetTop() <= mv.buttons.clear:GetBottom() + 1 and mv.catList:GetBottom() >= mv.filters:GetBottom() - 1,
      "the tree sits under the filters and inside the pane")
    P.look("Market Filters with the category tree")

    P.step("the Filters count includes the category the player picks")
    P.eq(mv.buttons.filters:GetText(), "Filters", "no filter is on")
    local consumables
    for _, c in ipairs(P.all({ kind = "Button", within = mv.catList })) do
      local d = c.f.data
      if d and d.class == 0 and d.sub == nil then consumables = c.f end
    end
    if not P.expect(consumables, "the tree lists Consumables") then return end
    P.click(consumables)
    P.eq(mv.cat, 0, "the category is picked")
    P.eq(mv.buttons.filters:GetText(), "Filters (1)", "the Filters tab counts the category pick")
    P.click(mv.buttons.owned)
    P.eq(mv.buttons.filters:GetText(), "Filters (2)", "the category and the Owned filter count together")
    P.look("Market Filters with a category and a filter")
    pop.restore()
  end,
}

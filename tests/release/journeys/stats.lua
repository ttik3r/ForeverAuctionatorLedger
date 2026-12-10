local function section(P, page, key)
  P.click(page.rows[key])
  P.eq(page.section, key, "clicking the section entry selects " .. key)
  P.expect(page.sections[key]:IsVisible(), "the selected report is visible")
end

-- Every shown, non-empty FontString under a frame (the report's own content), as { fs, text }.
local function shownTexts(f, out)
  out = out or {}
  for _, r in ipairs({ f:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() then
      local t = r:GetText()
      if t and t ~= "" then out[#out + 1] = { fs = r, text = t } end
    end
  end
  for _, c in ipairs({ f:GetChildren() }) do
    if c:IsVisible() then shownTexts(c, out) end
  end
  return out
end

-- The report's title: a shown text reading `label` that sits in the right panel, not in the navigation list.
local function titleShown(page, label, left)
  for _, e in ipairs(shownTexts(page.frame)) do
    if e.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == label and e.fs:GetLeft() >= left - 1 then return true end
  end
  return false
end

local function pickRange(P, range)
  P.click(P.view().rangeDrop)
  P.pick(range.full or range.label)
  P.eq(P.A.UI.Range(), range.key, "the picked range applies to Stats")
  P.eq(P.view().rangeDrop:GetText(), range.label, "the range button shows the selected range")
end

return {
  {
    name = "stats-sections",
    title = "Read each Stats report from its navigation entry, and switch the reporting range",
    covers = { "fal-254-stats-refresh" },
    features = { "Stats" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      P.open("stats")
      local page = P.view().pages.stats
      P.step("the optional reports wait to be opened")
      for _, key in ipairs({ "flips", "crafts", "blackwater" }) do
        P.eq(page.rows[key].head:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "-",
          "the unopened " .. key .. " entry shows a dash")
      end
      P.look("stats overview before opening optional reports")
      for _, d in ipairs(A.Stats.SECTIONS) do
        P.step("open " .. d.label)
        section(P, page, d.key)
        P.expect(titleShown(page, d.label, page.sections[d.key]:GetLeft()),
          d.label .. " report shows its own title above the report")
        P.expect(#shownTexts(page.sections[d.key]) > 0, d.label .. " report draws its own content")
        P.look("stats " .. d.key)
      end
      P.step("change range through the range menu")
      section(P, page, "money")
      local money = page.stats.money
      for _, range in ipairs(A.Market.RANGES) do pickRange(P, range) end
      P.expect(page.stats.money.activeDays ~= money.activeDays, "a different range changes the days counted")
      P.eq(page.section, "money", "changing the range keeps the current report open")
      P.look("stats money after a range change")
    end,
  },
  {
    name = "stats-by-item",
    title = "Search and sort By item without recounting, then record a sale and tag the item",
    covers = { "fal-254-stats-refresh", "fal-294-ignored-items" },
    features = { "Stats", "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      P.open("stats")
      local page = P.view().pages.stats
      P.step("open By item in Ledger mode")
      for _, d in ipairs(A.Stats.SECTIONS) do
        if d.pro then P.expect(not page.rows[d.key]:IsVisible(), d.label .. " is not shown in Ledger mode") end
      end
      section(P, page, "items")
      P.look("stats by item")
      local count, queryItems = 0, A.Query.Items
      A.Query.Items = function(...) count = count + 1; return queryItems(...) end
      P.step("filter to Linen Cloth and sort the result")
      P.type(page.searchBox.edit, "Linen Cloth")
      local list = page.itemList
      local function linen()
        local frame
        list.scrollBox:ForEachFrame(function(r)
          if r.data and r.data.itemName == "Linen Cloth" then frame = r end
        end)
        return frame or { text = "Linen Cloth", within = list.frame }
      end
      local results = page:ItemRows()
      P.eq(#results, 1, "only Linen Cloth matches")
      P.eq(results[1].itemName, "Linen Cloth", "the match is Linen Cloth")
      P.see("1 item")
      P.click({ text = "Sold", within = list.frame })
      P.eq(list.sortKey, "soldQty", "the Sold column sorts the result")
      P.eq(count, 0, "search and sort do not recount the same records")
      A.Query.Items = queryItems

      P.step("record another sale while the filtered report is open")
      local before = page:ItemRows()[1].soldQty
      P.slash("/fal add sale Linen Cloth 11 2")
      P.wait(1)
      P.eq(page:ItemRows()[1].soldQty, before + 11, "By item includes the eleven newly recorded units")
      P.eq(page.section, "items", "the current report stays open")
      P.see("1 item", "the search remains applied after the data changes")
      P.look("stats after recording a sale")

      P.step("create a tag from the row menu and read its totals")
      local real, popup = StaticPopup_Show, nil
      StaticPopup_Show = function(which, _, _, data) popup = { which = which, item = data } end
      P.rightClick(linen())
      P.pick("New tag...")
      StaticPopup_Show = real
      if P.expect(popup and popup.which == "AHLEDGER_NEW_TAG", "New tag opens the name popup") then
        local editBox = { GetText = function() return "Cloth sales" end }
        P.press("type Cloth sales and press Accept", function()
          StaticPopupDialogs[popup.which].OnAccept({ editBox = editBox, EditBox = editBox,
            GetEditBox = function() return editBox end }, popup.item)
        end)
      end
      P.hover(linen())
      P.expect((P.tooltip() or ""):find("Tags: Cloth sales", 1, true), "the Linen Cloth row tooltip shows its new tag")
      P.unhover()
      section(P, page, "tags")
      P.see("Cloth sales", "the new tag appears in Stats > Tags")
      P.look("stats cloth tag")

      P.step("ignore Linen Cloth without hiding its trade record")
      section(P, page, "items")
      P.rightClick(linen())
      P.pick("Ignore this item")
      P.expect(A.IgnoredItems.Is(P.db(), 2589), "the Stats item menu marks Linen Cloth ignored")
      P.eq(page:ItemRows()[1].soldQty, before + 11, "ignored items keep their trade records")
      P.open("bags")
      P.wait(1)
      P.notSee("Linen Cloth", "the ignored item is not offered for sale in Bags")
    end,
  },
}

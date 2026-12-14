-- The Disenchant helper lays out with the skin's button, spacing and measured text: the next item shows under the button
-- with its icon, name and quality, the window grows with the text size instead of clipping, has no empty space when there
-- is nothing to list, and a column header wraps between words, never inside one (the Russian ones used to).
local SIZES = { "smaller", "normal", "large" }

-- The lowest edge and the widest right edge of what the window shows, and whether any of it pokes out of the window.
local function extent(helper)
  local lowest, outside = math.huge, {}
  local wl, wb, ww, wh = helper:GetRect()
  local function visit(f)
    for _, r in ipairs({ f:GetRegions() }) do
      if r:GetObjectType() == "FontString" and r:IsVisible() and (r:GetText() or "") ~= "" and r:GetWidth() > 0 then
        local l, b, w, h = r:GetRect()
        if l then
          lowest = math.min(lowest, b)
          if l < wl - 0.5 or l + w > wl + ww + 0.5 or b < wb - 0.5 or b + h > wb + wh + 0.5 then outside[#outside + 1] = r:GetText() end
        end
      end
    end
    for _, c in ipairs({ f:GetChildren() }) do if c:IsVisible() then visit(c) end end
  end
  visit(helper)
  return lowest, outside
end

return {
  name = "fal-de-helper-layout",
  title = "An enchanter opens the Disenchant helper at every text size: the next item under the button, nothing clipped, no empty space with an empty list",
  covers = { "fal-de-helper-layout", "fal-431-de-helper-band" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local UI, S = A.UI, A.UI.Skin
    local db = P.db()

    P.step("open the helper from Bags")
    P.open("bags")
    P.wait(1)
    P.click(P.view().pages.bags.columns.de)
    local helper, btn = UI.DisenchantFrame(), UI.DisenchantButton()
    P.expect(helper and helper:IsVisible(), "the Bags button opens the helper")

    local width, height = {}, {}
    for _, size in ipairs(SIZES) do
      P.step(size .. " text: the pick shows under the button, the window holds everything")
      P.textSize(size)
      P.game("every item is back on the list", function() db.ignoredItems = {}; A.Data.Changed(); UI.RefreshDisenchant() end)
      P.wait(1)
      local target = UI.DisenchantTarget()
      if not P.expect(target, size .. ": a pick is queued") then return end
      local pick = helper.pick
      P.expect(pick.icon:IsShown() and pick.name:IsShown() and pick.sub:IsShown(), size .. ": the next item shows its icon, name and quality line")
      P.eq(P.Ids.plain(pick.name:GetText()), UI.RecordItemName(target), size .. ": the pick names the item")
      P.eq(P.Ids.plain(pick.sub:GetText()), A.DEHelper.QualityName(target.quality) .. ", " .. (target.bound and A.L["Soulbound"] or A.L["Not soulbound"]),
        size .. ": with its quality and bound state")
      P.expect(pick:GetTop() < btn:GetBottom() + 0.5 and pick:GetTop() > btn:GetBottom() - 12, size .. ": the pick sits under the button")
      P.eq(btn:GetHeight(), S.theme.btnH, size .. ": the button has the skin's height")
      local lowest, outside = extent(helper)
      P.eq(#outside, 0, size .. ": nothing pokes out of the window: " .. table.concat(outside, ", "))
      P.expect(lowest - helper:GetBottom() < 30, size .. ": no empty space under the last line", lowest - helper:GetBottom())
      width[size], height[size] = helper:GetWidth(), helper:GetHeight()
      for _, row in ipairs(helper.rows) do
        if row:IsShown() then
          P.expect(row:GetHeight() >= 22, size .. ": a row is at least 22 high")
          P.expect(row.name:GetRight() <= row:GetRight() + 0.5, size .. ": a long name stays inside its row", row.name:GetRight() .. " vs " .. row:GetRight())
        end
      end
      for _, key in ipairs({ "faction", "bw" }) do
        local fs = helper.head[key]
        for word in (fs:GetText() or ""):gmatch("%S+") do
          local probe = helper.probe
          probe:SetText(word)
          P.expect(probe:GetStringWidth() <= fs:GetWidth() + 0.5, size .. ": the header \"" .. word .. "\" fits its column whole", probe:GetStringWidth() .. " > " .. fs:GetWidth())
        end
      end
      -- a header row is as tall as its text: one list row while neither header wraps, so no band sits above it (FAL-431)
      local rowH, wraps = helper.rows[1]:GetHeight(), false
      for _, key in ipairs({ "faction", "bw" }) do
        local fs = helper.head[key]
        local full = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
        if full > fs:GetWidth() + 0.5 then wraps = true end
      end
      if not wraps then
        P.eq(helper.head:GetHeight(), rowH, size .. ": with one-line headers the header row is one list row high")
      else
        P.expect(helper.head:GetHeight() >= helper.head.faction:GetStringHeight() and helper.head:GetHeight() >= helper.head.bw:GetStringHeight(),
          size .. ": a wrapped header gets the room of its lines")
      end
      P.look(size .. ": Disenchant helper", { helper })

      P.step(size .. " text: with nothing to list there is no empty space")
      P.game("everything is ignored", function()
        for _, r in ipairs(A.DEHelper.Build(db, time()).list) do db.ignoredItems[r.itemID] = true end
        A.Data.Changed()
        UI.RefreshDisenchant()
      end)
      P.wait(1)
      P.expect(not helper.head:IsShown() and not helper.intro:IsShown(), size .. ": the column header and its note are gone")
      for _, row in ipairs(helper.rows) do P.expect(not row:IsShown(), size .. ": no list row shows") end
      P.expect(helper:GetHeight() < height[size] - 60, size .. ": the window shrank to what shows", helper:GetHeight() .. " vs " .. height[size])
      lowest, outside = extent(helper)
      P.eq(#outside, 0, size .. ": nothing pokes out with the empty list: " .. table.concat(outside, ", "))
      P.expect(lowest - helper:GetBottom() < 30, size .. ": no empty space under the message", lowest - helper:GetBottom())
      P.look(size .. ": Disenchant helper with nothing to list", { helper })
    end
    P.expect(width.large > width.smaller or height.large > height.smaller, "the window grows with the text size",
      string.format("%.0fx%.0f at smaller, %.0fx%.0f at large", width.smaller, height.smaller, width.large, height.large))
    P.expect(height.large > height.smaller, "the window is taller at the large text size", height.large .. " vs " .. height.smaller)
  end,
}

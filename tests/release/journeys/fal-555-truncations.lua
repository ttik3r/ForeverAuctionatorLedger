-- FAL-555: long names and dates fit the smallest window at the largest text. Farming's Dropped by rows name their mob
-- whole in a tooltip (the narrow list cuts a long one), a Level up To learn line with a long vendor and zone takes a
-- second line instead of being cut, and the Before & after picker shows a date's short label while its whole entry does
-- not fit (the menu keeps the whole entry). Level up stacks its sections at 840x498, which leaves To learn the whole
-- width: its narrowest To learn column is at 960x588, where the long line is checked.

local function cut(P, fs)
  local lay = P.PG.textLayout(fs, fs:GetWidth())
  return lay.cut or lay.h > fs:GetHeight() + 0.5, lay
end

return {
  name = "fal-555-truncations",
  title = "A player on the smallest window with the largest text reads long mob names, vendor lines and dates whole",
  covers = { "fal-555-truncations" },
  features = { "What gets counted", "Goblinomics tools", "Stats" },
  boot = { pro = false },
  run = function(P)
    local A = P.A

    P.step("The smallest window and the largest text")
    P.size(840, 498)
    P.textSize("largest")

    P.step("Farming > Mobs & Drops: an item's Dropped by rows name each mob whole on hover")
    P.open("farming")
    P.click("Mobs & Drops")
    local fp = P.view().pages.farming
    local item
    for _, c in ipairs(P.all({ within = fp.mobLoot.frame })) do
      if not item and c.f.data and c.f.data.itemID then item = c.f end
    end
    if P.expect(item, "the picked mob's loot lists an item") then
      P.click(item)
      P.wait(0.2)
      P.expect(fp.pick and fp.pick.kind == "item" and fp.itemDrops.frame:IsVisible(), "the item shows who dropped it")
      local hovered = 0
      for _, c in ipairs(P.all({ within = fp.itemDrops.frame })) do
        local d = c.f.data
        local name = d and not d.span and (d.classic and d.name or d.mob and d.mob.name)
        if name and hovered < 4 then
          hovered = hovered + 1
          local tip = P.hover(c.f) or ""
          P.expect(tip:find(name, 1, true), "a Dropped by row's tooltip names its mob whole", name .. " / " .. tip)
        end
      end
      P.unhover()
      P.expect(hovered > 0, "the item has Dropped by rows to hover")
      P.look("Farming item Dropped by, smallest window, largest text")
    end

    P.step("Level up: First Aid from skill 1 to 300 learns recipes; one vendor has a long name in a long zone")
    P.size(960, 588)
    P.open("levelup")
    local lp = P.view().pages.levelup
    P.game("the recipe data names a vendor with a long name in a long zone", function()
      local RS = A.RecipeSources
      RS.SourceText = function() return "Sold by Archmage Ansirem Runeweaver's Apprentice (Alterac Mountains, Dalaran ruins) for 22, +1 more" end
    end)
    local first
    for _, r in ipairs(lp.railRows.items) do if r:IsVisible() and r.sel then first = first or r end end
    for _ = 1, 10 do P.wheel(first, -1) end -- the rail scrolled to its end, where Not learned is
    P.choose(lp.notLearnedDrop.frame, "First Aid")
    for _, b in ipairs(lp.capButtons) do
      if b:IsVisible() and P.Ids.plain(b:GetText() or "") == "300" then P.click(b) end
    end
    local sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("First Aid 1 to 300", 1, true), "the plan goes to 300", sum)
    local vendorRow, nextRow
    for _, r in ipairs(lp.learnRows.items) do
      if r:IsVisible() and r.lr then
        if vendorRow and not nextRow then nextRow = r end
        if not vendorRow and r.lr.how == "vendor" then vendorRow = r end
      end
    end
    if P.expect(vendorRow, "To learn lists a recipe a vendor sells") then
      local where = P.Ids.plain(vendorRow.sub:GetText() or "")
      P.expect(where:find("Archmage Ansirem Runeweaver's Apprentice (Alterac Mountains, Dalaran ruins)", 1, true),
        "the row says where to buy it", where)
      local isCut, lay = cut(P, vendorRow.sub)
      P.expect(not isCut and #lay.lines >= 2, "the long line takes a second line, whole", #lay.lines .. " lines")
      P.expect(vendorRow.sub:GetBottom() >= vendorRow:GetBottom() - 0.5, "the row grows to hold both lines")
      if nextRow then P.expect(nextRow:GetTop() <= vendorRow:GetBottom() + 0.5, "the next row starts below it") end
    end
    -- To learn alone: the route steps above it are not what this checks
    P.look("Level up To learn with a long vendor line, 960x588, largest text", { lp.routeSections[3] })

    P.step("Stats > Before & after: a long date shows its short label on the picker, the menu keeps the whole entry")
    P.size(840, 498)
    P.mode(true)
    P.open("stats")
    local page = P.view().pages.stats
    local row = page.rows.phases
    P.wheel(page.railScroll, 100)
    local guard = 0
    while not P.has(row) and guard < 30 do P.wheel(page.railScroll, -1); guard = guard + 1 end
    P.click(row)
    P.wait(0.2)
    local ph = page.sections.phases
    local face = ph.picker.frame
    local function entry(m) return date("%Y-%m-%d", m.t) .. "  ·  " .. m.label end
    local function fits() return (face.fs:GetUnboundedStringWidth() or 0) <= face.fs:GetWidth() + 0.5 end
    local long
    for _, m in ipairs(A.Phases.All(P.db().settings, time())) do
      if m.short and (not long or #m.label > #long.label) then long = m end
    end
    if P.expect(long, "a date has a short label") then
      P.choose(face, entry(long))
      P.wait(0.2)
      P.eq(P.Ids.plain(face:GetText() or ""), date("%Y-%m-%d", long.t) .. "  ·  " .. long.short, "the picker shows the date and its short label")
      P.expect(fits(), "the short label fits the picker")
      P.look("Before & after with a long date, smallest window, largest text")

      P.step("A wide window shows the whole entry again")
      P.size(1400, 900)
      P.wait(0.2)
      P.eq(P.Ids.plain(face:GetText() or ""), entry(long), "the picker shows the whole entry where it fits")
      P.expect(fits(), "the whole entry fits the wide picker")
    end
  end,
}

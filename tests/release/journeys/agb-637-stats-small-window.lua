-- AGB-637: at the smallest window and the largest text, the Stats section list keeps its group headers and scrolls,
-- and Results (best earners), Capital (items) and Before & after show at least 5 rows of their list; the
-- section scrolls to the rest.
local MIN_ROWS = 5

-- rows of the list shown whole inside its frame
local function rowsShown(list)
  local n = 0
  list.scrollBox:ForEachFrame(function(r)
    if r:IsVisible() and r.data and r:GetTop() <= list.frame:GetTop() + 1 and r:GetBottom() >= list.frame:GetBottom() - 1 then n = n + 1 end
  end)
  return n
end

return {
  name = "agb-637-stats-small-window",
  title = "A player on the smallest window with the largest text still sees the section groups and five rows of each Stats list",
  covers = { "agb-637-stats-small-window" },
  features = { "Stats" },
  boot = { pro = true },
  run = function(P)
    P.step("Open Stats, shrink the window to its smallest and set the largest text")
    P.open("stats")
    P.size(840, 498)
    P.textSize("largest")
    local page = P.view().pages.stats

    local function openSection(key)
      local row = page.rows[key]
      P.wheel(page.railScroll, 100)
      local guard = 0
      while not P.has(row) and guard < 30 do P.wheel(page.railScroll, -1); guard = guard + 1 end
      P.click(row)
      P.wait(0.2)
      P.eq(page.section, key, "the " .. key .. " row opened its section")
    end

    P.step("The section list keeps every group header and scrolls to the rest")
    openSection("money")
    for _, h in ipairs(page.headers) do
      if h:IsShown() then P.expect(h.label:IsShown() and (h.label:GetText() or "") ~= "", "a group header is shown: " .. tostring(h.label:GetText())) end
    end
    P.expect((page.railScroll:GetVerticalScrollRange() or 0) > 0, "the section list scrolls at this size")
    P.look("Stats section list")

    for _, e in ipairs({
      { "results", "Best earners", function(s) return s.earnList end },
      { "capital", "Capital items", function(s) return s.itemList end },
      { "phases", "Before & after", function(s) return s.list end },
    }) do
      P.step("Stats > " .. e[2] .. ": at least " .. MIN_ROWS .. " rows, the section scrolls to the rest")
      openSection(e[1])
      local s = page.sections[e[1]]
      local list = e[3](s)
      P.expect(rowsShown(list) >= MIN_ROWS, e[2] .. " shows at least " .. MIN_ROWS .. " rows", rowsShown(list) .. " shown")
      if e[1] ~= "phases" then -- Before & after's compact header leaves its list the room already
        P.expect((s.scroll:GetVerticalScrollRange() or 0) > 0, e[2] .. ": the section scrolls")
      end
      P.look(e[2] .. " at the top")
      local guard = 0
      while s.scroll:GetVerticalScroll() < s.scroll:GetVerticalScrollRange() and guard < 30 do
        local before = s.scroll:GetVerticalScroll()
        s.scroll:GetScript("OnMouseWheel")(s.scroll, -1) -- a notch over the section outside its list
        P.wait(0.05)
        guard = guard + 1
        if s.scroll:GetVerticalScroll() == before then break end
      end
      P.expect(list.frame:GetBottom() >= s.scroll:GetBottom() - 1, e[2] .. ": the list is whole in view at the end of the section")
      P.look(e[2] .. " scrolled to the end")
    end
  end,
}

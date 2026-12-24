-- List and Market-header journeys: what a player sees when a list opens or scrolls, and when the window is resized
-- under the Market item header.

-- Every shown line of the Market item header, whole and inside the header, and the lines in the name column each
-- under the one above. Reports through P.expect in player terms.
local function headWhole(P, det, where, least)
  local head, col = det.nameFS:GetParent(), {}
  for _, r in ipairs({ head:GetRegions() }) do
    if r:GetObjectType() == "FontString" and r:IsVisible() and (r:GetText() or "") ~= "" then
      local lay = P.PG.textLayout(r, r:GetWidth())
      local text = r:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|T.-|t", "")
      P.expect(not lay.cut and lay.h <= r:GetHeight() + 0.5,
        where .. ": the header line \"" .. text .. "\" is cut at " .. math.floor(r:GetWidth()) .. " px wide")
      P.expect(r:GetBottom() >= head:GetBottom() - 0.5, where .. ": \"" .. text .. "\" hangs below the item header")
      if math.abs(r:GetLeft() - (head:GetLeft() + 54)) < 1 then col[#col + 1] = { fs = r, text = text } end
    end
  end
  table.sort(col, function(a, b) return a.fs:GetTop() > b.fs:GetTop() end)
  P.expect(#col >= (least or 3), where .. ": the header shows its name, value and range lines (" .. #col .. " lines)")
  for i = 2, #col do
    -- 2 px: a line box's leading may touch the next one; a line left unstacked overlaps by a whole line
    P.expect(col[i].fs:GetTop() <= col[i - 1].fs:GetBottom() + 2,
      where .. ": \"" .. col[i].text .. "\" overlaps \"" .. col[i - 1].text .. "\" in the item header")
  end
  return col
end

-- The drawn, visible row of `list` whose data passes pred, or nil (a row scrolled out of the list is not drawn).
local function rowOf(list, pred)
  local found
  list.scrollBox:ForEachFrame(function(row)
    if row.data and row:IsVisible() and pred(row.data) then found = row end
  end)
  return found
end

return {
  {
    name = "list-first-layout",
    title = "A list opened before the client has given it a width (Activity, Stats By item) still draws its headers and rows",
    covers = { "agb-124-activity-blank" },
    features = { "Activity", "Stats" },
    boot = { pro = false, size = "960x588" },
    run = function(P)
      local A, PG = P.A, P.PG
      local frame = 0
      P.step("the game builds lists with no width until their first frame, and sends no size change")
      -- The client resolves a new frame's rect on the next frame and sends OnSizeChanged only for a real change: a
      -- list shown at the size it already reported hears nothing. The mock resolves a rect at once and reports any
      -- change, so a list's content frame is held at 0 wide until a frame has passed and its size event is dropped.
      P.game("the client holds each new list at width 0 until its first frame", function()
        local realTick, realCreate = PG.tick, A.UI.CreateList
        PG.tick = function(dt) realTick(dt); frame = frame + 1 end
        A.UI.CreateList = function(parent, cols, opts)
          local list = realCreate(parent, cols, opts)
          local content, width, born = list.content, list.content.GetWidth, frame
          content.GetWidth = function(self) if frame <= born then return 0 end return width(self) end
          content:SetScript("OnSizeChanged", nil)
          return list
        end
      end)

      -- Whole columns on screen: headers with a width, and rows with a cell that has text and room.
      local function drawn(list, what)
        local headers = 0
        for _, b in ipairs(list.headers) do if b:IsVisible() and b:GetWidth() > 0 then headers = headers + 1 end end
        P.expect(headers >= 4, what .. " shows " .. headers .. " column headers, want at least 4")
        local rows = 0
        list.scrollBox:ForEachFrame(function(row)
          if row:IsVisible() and row.data and row.cells then
            for i = 1, #list.columns do
              local cell = row.cells[i]
              if cell.fs and cell.fs:IsVisible() and cell.frame:GetWidth() > 0 and (cell.fs:GetText() or "") ~= "" then
                rows = rows + 1; break
              end
            end
          end
        end)
        P.expect(rows >= 5, what .. " draws " .. rows .. " rows with text, want at least 5")
      end

      P.step("open Activity")
      P.open("activity")
      P.eq(P.view().page, "activity", "the Activity tab opens its page")
      local feed = P.view().pages.activity.feed
      P.expect(feed.frame:IsVisible(), "the Activity feed is on screen")
      drawn(feed, "Activity")
      for _, h in ipairs({ "WHEN", "TYPE", "ITEM", "AMOUNT" }) do P.see(h, "the Activity feed has its " .. h .. " column header") end
      P.look("activity first opened")

      P.step("open Stats By item")
      P.open("stats")
      local page = P.view().pages.stats
      P.click(page.rows.items)
      P.eq(page.section, "items", "By item opens")
      drawn(page.itemList, "Stats By item")
      P.look("stats by item first opened")
    end,
  },
  {
    name = "list-scroll-widths",
    title = "A player scrolls Stats > Characters at the smallest window and largest text: amounts that come into view show whole",
    covers = { "agb-349-list-scroll-widths" },
    features = { "Stats" },
    boot = { pro = false, size = "840x498", text = "largest" },
    run = function(P)
      local view = P.view()
      local page = view.pages.stats
      -- The one alt whose Gear and Other are under a gold, in silver and copper
      local function underGold(r) return r.char:find("^Elowen") ~= nil end
      P.step("open Stats > Characters")
      P.open("stats")
      P.click(page.rows.chars)
      P.eq(page.section, "chars", "the Characters report opens")
      local worth = page.sections.chars.worthList
      P.eq(P.window():GetWidth(), 840, "the window is at its smallest width")
      P.look("characters before scrolling")

      P.step("scroll down to the alt with silver and copper amounts")
      P.expect(not rowOf(worth, underGold), "the alt starts below the fold")
      for _ = 1, #worth.rows do
        if rowOf(worth, underGold) then break end
        P.wheel(worth.frame, -1)
      end
      local row = rowOf(worth, underGold)
      if not P.expect(row, "scrolling brings the alt's row into view") then return end
      for i, c in ipairs(worth.columns) do
        local fs = row.cells[i].fs
        if not worth.off[i] and fs:GetText() and fs:GetText() ~= "" and fs:IsVisible() then
          local lay = P.PG.textLayout(fs, fs:GetWidth())
          P.expect(not lay.cut and lay.h <= fs:GetHeight() + 0.5,
            "the " .. tostring(c.key) .. " amount \"" .. P.Ids.plain(fs:GetText()) .. "\" is cut in a " .. math.floor(fs:GetWidth()) .. " px column")
        end
      end
      local gearAt
      for i, c in ipairs(worth.columns) do if c.key == "gear" then gearAt = i end end
      P.expect(gearAt and not worth.off[gearAt], "the Gear column stays on screen")
      local gear = gearAt and row.cells[gearAt].fs
      P.expect(gear and P.Ids.plain(gear:GetText() or ""):find("%d+%s*%a*%s*%d+"), "Gear reads its silver and copper amounts", gear and gear:GetText())
      P.look("characters scrolled to the alt")
    end,
  },
  {
    name = "market-detail-resize",
    title = "A player drags the window's grip from large to smallest and back: the Market item header restacks its wrapped lines",
    covers = { "agb-360-detail-resize" },
    features = { "How it works" },
    boot = { pro = false, text = "largest" },
    run = function(P)
      local A = P.A
      P.step("open Market and an item at a large window")
      P.open("market")
      local mv = P.view().pages.market
      local det = mv.detail
      P.size(1280, 760)
      P.type(mv.searchBox.edit, "padded glo", { enter = true })
      P.eq(mv.sel, "gr:15150:2", "Enter opens Padded Gloves of Fortitude, the long name")
      P.see("Padded Gloves of Fortitude", "the header names the item")
      local wide = headWhole(P, det, "item at 1280x760")
      local wideName = wide[1] and wide[1].fs:GetTop() - wide[1].fs:GetBottom()
      P.look("market item header large")

      P.step("drag the grip to the smallest window")
      P.drag(P.window().grip, -440, 262)
      P.eq(P.window():GetWidth(), 840, "the window stops at its smallest width")
      P.eq(P.window():GetHeight(), 498, "the window stops at its smallest height")
      local narrow = headWhole(P, det, "item at 840x498")
      P.expect(narrow[1] and wideName and narrow[1].fs:GetTop() - narrow[1].fs:GetBottom() > wideName + 4, "the long name wraps to a second line in the narrow window")
      P.look("market item header smallest")

      P.step("drag the grip back out")
      P.drag(P.window().grip, 440, -262)
      P.eq(P.window():GetWidth(), 1280, "the window is large again")
      headWhole(P, det, "item back at 1280x760")

      P.step("the same on AH Gold Gains")
      mv:Select(A.Market.GOLD_KEY)
      P.eq(mv.sel, A.Market.GOLD_KEY, "AH Gold Gains opens")
      headWhole(P, det, "AH Gold Gains at 1280x760", 2)
      P.drag(P.window().grip, -440, 262)
      P.eq(P.window():GetWidth(), 840, "the window is at its smallest again")
      headWhole(P, det, "AH Gold Gains at 840x498", 2)
      P.look("market gold header smallest")
      P.drag(P.window().grip, 440, -262)
      headWhole(P, det, "AH Gold Gains back at 1280x760", 2)
    end,
  },
}

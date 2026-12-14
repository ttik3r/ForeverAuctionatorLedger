-- Recent activity on the Ledger page scrolls (FAL-426): the mouse wheel and the scroll bar go back through the newest 100
-- events, in the Simple and the Detailed layout, and All activity > still opens the full list.
local TOTAL = 120 -- more sales than the list holds
local KEPT = 100  -- the newest events the list scrolls through

return {
  name = "fal-426-recent-scroll",
  title = "A player scrolls Recent activity on the Ledger with the wheel and the bar, in both layouts, to the 100th event",
  covers = { "fal-426-recent-scroll" },
  features = { "Activity" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local lp = P.view().pages.ledger

    P.game(TOTAL .. " sales in the last two minutes, a few seconds apart", function()
      local db = P.db()
      for i = 1, TOTAL do
        db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = time() - 5 * i, itemName = "Scroll item " .. i, qty = 1, gross = 1000 + i,
          cut = 0, depositBack = 0, char = A.Util.Char(), house = "Normal-Alliance" }
      end
      A.Data.Changed()
    end)
    P.open("ledger")
    P.wait(1)

    -- The first and last of the data provider's events a row shows, by position (1 is the newest).
    local function shown()
      local data = lp.recentBox:GetDataProvider()
      local lo, hi = math.huge, 0
      for _, r in ipairs(lp.recentRows) do
        if r:IsVisible() and r.e then
          for i = 1, data:GetSize() do
            if data:GetEntryAtIndex(i) == r.e then lo, hi = math.min(lo, i), math.max(hi, i) end
          end
        end
      end
      return lo, hi, data:GetSize()
    end

    for _, layout in ipairs({ "simple", "detailed" }) do
      P.step(layout .. ": Recent activity starts at the newest event")
      P.click(lp.layoutButtons[layout])
      P.wheel(lp.recentBox, 100) -- back to the top (the position is kept across layouts)
      local lo0, hi0, size = shown()
      P.eq(size, KEPT, layout .. ": the list holds the newest " .. KEPT .. " events")
      P.eq(lo0, 1, layout .. ": the first row is the newest event")
      P.expect(hi0 < size, layout .. ": the list does not fit every event, so there is something to scroll to (" .. hi0 .. " rows)")

      P.step(layout .. ": the wheel goes back through the events")
      for _ = 1, 3 do P.wheel(lp.recentBox, -1) end
      local lo1, hi1 = shown()
      P.expect(lo1 > lo0 and hi1 > hi0, layout .. ": the wheel scrolled the list (" .. lo1 .. ".." .. hi1 .. ")")
      P.look("Recent activity scrolled by the wheel, " .. layout)

      P.step(layout .. ": the scroll bar goes to the oldest event")
      local bar
      for _, c in ipairs({ lp.recent:GetChildren() }) do if c._cname == "ScrollBar" or c.Thumb then bar = c end end
      if P.expect(bar and bar:IsVisible(), layout .. ": the list has a scroll bar") then
        local l, b, w, h = bar:GetRect()
        P.drag(bar.Thumb or bar, 0, -(h + 20))
        local lo2, hi2 = shown()
        P.eq(hi2, size, layout .. ": dragging the bar down reaches the oldest event")
        P.expect(lo2 > lo1, layout .. ": the list moved on (" .. lo2 .. ".." .. hi2 .. ")")
        -- the newest events include a few that are not sales, so the 100th is not "Scroll item 100"
        local data = lp.recentBox:GetDataProvider()
        local last, lowest, lowY, names = data:GetEntryAtIndex(size), nil, math.huge, {}
        for _, r in ipairs(lp.recentRows) do
          if r:IsVisible() and r.e then
            names[#names + 1] = P.Ids.plain(r.name:GetText() or "")
            if r:GetBottom() < lowY then lowest, lowY = r.e, r:GetBottom() end
          end
        end
        P.expect(lowest == last, "the last row on screen is the " .. KEPT .. "th event")
        local n = tonumber((last.itemName or ""):match("^Scroll item (%d+)$"))
        P.expect(n and n < TOTAL, "the " .. KEPT .. "th event is a sale from the list (" .. tostring(last.itemName) .. ")")
        P.expect(not ("|" .. table.concat(names, "|") .. "|"):find("|Scroll item " .. ((n or 0) + 1) .. "|", 1, true), "nothing older than the newest " .. KEPT .. " is listed")
        P.look("Recent activity at the oldest event, " .. layout)
      end

      P.step(layout .. ": All activity > still opens the full list")
      P.click(lp.allActivity)
      P.eq(P.view().page, "activity", layout .. ": All activity > opens Activity after scrolling")
      P.open("ledger")
    end
  end,
}

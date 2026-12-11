-- Market chart with a range of under two priced days (Today, 24 hours): the chart widens to the last 7 days instead of
-- going empty, says why in a grey note above the plot, and the plot runs to the chart's right edge, with and without
-- Supply, also at the smallest window and the largest text.
return {
  name = "fal-396-market-chart-gap",
  title = "A player picks 24 hours on an item with weeks of history: the chart shows the last 7 days and says why",
  covers = { "fal-396-market-chart-gap" },
  features = { "How it works" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    P.step("open Market and pick 24 hours")
    P.open("market")
    local mv = P.view().pages.market
    local ch = mv.detail.chart
    P.click(P.view().rangeDrop)
    P.pick("24 hours")
    local label = P.view().rangeDrop:GetText()

    local rows = {} -- the items on screen
    for _, r in ipairs(mv.results.rows or {}) do
      if r.kind == "item" and #rows < 6 then rows[#rows + 1] = r end
    end
    P.expect(#rows >= 4, "the watchlist has items")

    local function look(where)
      local plotRight, plotTop, note = 0, -1e9, nil
      local axis = {}
      for _, r in ipairs({ ch.canvas:GetRegions() }) do
        if r:IsShown() then
          if r._cname == "FontString" then
            if r:GetText() == ch.spec.note then note = r end
          elseif (r:GetWidth() or 0) > 100 then
            plotRight = math.max(plotRight, r:GetRight()); plotTop = math.max(plotTop, r:GetTop())
          end
        end
      end
      for _, r in ipairs({ ch.canvas:GetRegions() }) do
        if r:IsShown() and r._cname == "FontString" and (r:GetText() or "") ~= "" and r:GetLeft() >= plotRight - 1 then axis[#axis + 1] = r end
      end
      if #axis == 0 then
        P.expect(ch.frame:GetRight() - plotRight <= 12, where .. ": the plot runs to the chart's edge")
      end
      if #(A.History.History(P.view().pages.market.sel) or {}) < 2 then return end
      P.expect(not ch.spec.message, where .. ": the chart is not empty (" .. tostring(ch.spec.message) .. ")")
      P.expect(ch.spec.price and #ch.spec.price.pts >= 2, where .. ": the chart draws a line")
      P.expect(ch.spec.note and ch.spec.note:find(label, 1, true), where .. ": the note names " .. label)
      P.expect(note and note:GetBottom() >= plotTop - 0.5, where .. ": the note sits above the plot")
    end

    P.step("every item at 24 hours, Supply on and off")
    for _, supply in ipairs({ true, false }) do
      if A.Indicators.Config(P.db().settings).supply ~= supply then P.click(mv.detail.toggles.supply) end
      for _, row in ipairs(rows) do
        P.click({ text = row.displayName, within = mv.results.frame })
        look(row.displayName .. " supply " .. tostring(supply))
      end
    end
    P.look("market item at 24 hours")

    P.step("the smallest window at the largest text")
    P.size(840, 498)
    P.textSize("largest")
    for _, row in ipairs(rows) do
      P.click({ text = row.displayName, within = mv.results.frame })
      look(row.displayName .. " smallest window")
    end
  end,
}

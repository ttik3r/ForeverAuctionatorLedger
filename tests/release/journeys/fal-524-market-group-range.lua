-- The percent beside each group in Market's Groups list follows the range button (FAL-524): it was always the 24 hour
-- change. Each range shows the change of the group's items over it, the row's tooltip names the range, and a range with
-- under two priced days (24 hours: Auctionator keeps one price a day) shows a dash, not a 0%. The Trend column and the
-- header of the opened item read the same rule.

local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end

-- The visible row of the Groups list with this id (all, ungrouped, g<n>).
local function groupRow(mv, id)
  local found
  mv.groupBox:ForEachFrame(function(row)
    if row.data and row.data.id == id and row:IsVisible() then found = row end
  end)
  return found
end

-- The data of the item row with this key in the results list.
local function itemRow(mv, key)
  for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" and r.key == key then return r end end
end

return {
  name = "fal-524-market-group-range",
  title = "A player picks another range on Market and reads every group's percent, the Trend column and the item header follow it",
  covers = { "fal-524-market-group-range" },
  features = { "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    P.open("market")
    local mv = P.view().pages.market
    local seen = {}
    local function shown(id) local r = groupRow(mv, id); return r and plain(r.pct:GetText()) end

    P.step("the player opens the first item of the list")
    local first
    for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" and not first then first = r end end
    if not P.expect(first, "Market lists an item") then return end
    local key = first.key
    P.click({ text = first.displayName, within = mv.results.frame })
    P.eq(mv.sel, key, "the item is opened")

    for _, r in ipairs({ { "7 days", "7d" }, { "30 days", "30d" }, { "All time", "all" }, { "24 hours", "1d" } }) do
      P.step("the player picks " .. r[1] .. " on the range button")
      P.choose(P.view().rangeDrop, r[1])
      P.eq(A.UI.Range(), r[2], "the range button sets " .. r[1])
      local pct = shown("all")
      if not P.expect(pct, "All watched is in the list at " .. r[2]) then return end
      seen[r[2]] = pct
      for _, g in ipairs(mv.groupRows or {}) do
        if not g.header then
          P.expect(shown(g.id) == plain(A.UI.MarketRow.ChangeText(g.change)), g.name .. " shows the change its row carries at " .. r[2])
        end
      end
      local tip = P.hover(groupRow(mv, "all")) or ""
      P.expect(tip:find("Range: " .. r[1], 1, true), "the All watched tooltip names the range " .. r[1], tip)
      if pct == "-" then
        P.expect(tip:find("priced days", 1, true), "a dash says why in the tooltip", tip)
      else
        P.expect(tip:find("Price change of the group's items, summed", 1, true), "the tooltip says what the percent is", tip)
      end
      P.unhover()

      -- the opened item: its Trend and its header percent are the change over the range, or a dash under two priced days
      local row = itemRow(mv, key)
      if P.expect(row, "the opened item is still listed at " .. r[2]) then
        local head, want = plain(mv.detail.changeFS:GetText()), plain(A.UI.MarketRow.ChangeText(row.change))
        P.expect(head:sub(-#want) == want, "the item header ends with the Trend " .. want .. " at " .. r[2] .. ": " .. head)
        if r[2] == "1d" then
          P.eq(row.change, nil, "one priced day in 24 hours is no Trend")
          P.eq(want, "-", "the Trend cell is a dash at 24 hours")
          P.expect(not head:find("%", 1, true), "the item header has no percent at 24 hours: " .. head)
        else
          P.expect(row.change ~= nil, "the item has a Trend over " .. r[1])
        end
      end
    end

    P.step("each range gave the groups its own change")
    P.expect(seen["7d"] ~= seen["30d"] or seen["30d"] ~= seen["all"], "the percent moved between 7 days, 30 days and all time: " ..
      table.concat({ seen["7d"], seen["30d"], seen["all"] }, " / "))
    P.eq(seen["1d"], "-", "24 hours has one priced day per item: a dash, not 0%")
    P.look("Market item header at 24 hours")

    P.step("back on 7 days the percents come back")
    P.choose(P.view().rangeDrop, "7 days")
    P.eq(shown("all"), seen["7d"], "All watched at 7 days again")
    P.look("Market groups at 7 days")
  end,
}

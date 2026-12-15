-- The percent beside each group in Market's Groups list follows the range button (FAL-524): it was always the 24 hour
-- change. Each range shows the change of the group's items over it and the row's tooltip names the range. The Change
-- column and the header of the opened item read the same rule. A range of a day or less (24 hours, Today) holds one of
-- Auctionator's daily prices at most, so it reads the 24 hour change, as the 24h column does; an item with nothing to
-- compare, or no price in the range, shows a dash, not a 0%.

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
  title = "A player picks another range on Market and reads every group's percent, the Change column and the item header follow it",
  covers = { "fal-524-market-group-range" },
  features = { "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local RANGES = { { "7 days", "7d" }, { "30 days", "30d" }, { "All time", "all" }, { "24 hours", "1d" }, { "Today", "today" } }
    local DAY = { ["1d"] = true, today = true }
    P.open("market")
    local mv = P.view().pages.market
    local seen = {}
    local function shown(id) local r = groupRow(mv, id); return r and plain(r.pct:GetText()) end
    local function pick(r)
      P.step("the player picks " .. r[1] .. " on the range button")
      P.choose(P.view().rangeDrop, r[1])
      P.eq(A.UI.Range(), r[2], "the range button sets " .. r[1])
    end

    P.step("the player opens the first item of the list")
    local first
    for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" and not first then first = r end end
    if not P.expect(first, "Market lists an item") then return end
    local key = first.key
    P.click({ text = first.displayName, within = mv.results.frame })
    P.eq(mv.sel, key, "the item is opened")

    -- what the group tooltip, the opened item's Change and its header show
    local function readItem(r, wantDash)
      local row = itemRow(mv, key)
      if not P.expect(row, "the opened item is still listed at " .. r[2]) then return end
      local head, want = plain(mv.detail.changeFS:GetText()), plain(A.UI.MarketRow.ChangeText(row.change))
      P.expect(head:sub(-#want) == want, "the item header ends with the Change " .. want .. " at " .. r[2] .. ": " .. head)
      if wantDash then
        P.eq(row.change, nil, "nothing to compare at " .. r[2] .. " is no Change")
        P.eq(want, "-", "the Change cell is a dash at " .. r[2])
        P.expect(not head:find("%", 1, true), "the item header has no percent at " .. r[2] .. ": " .. head)
      else
        P.expect(row.change ~= nil, "the item has a Change over " .. r[1])
        if DAY[r[2]] then
          P.eq(row.change.pct, row.change24.pct, "the Change at " .. r[2] .. " is the 24h column's change")
          P.expect(want ~= "-", "the header shows a change at " .. r[2] .. ": " .. head)
        end
      end
    end
    local function readGroups(r, wantDash)
      local pct = shown("all")
      if not P.expect(pct, "All watched is in the list at " .. r[2]) then return end
      seen[r[2]] = pct
      for _, g in ipairs(mv.groupRows or {}) do
        if not g.header then
          P.expect(shown(g.id) == plain(A.UI.MarketRow.ChangeText(g.change)), g.name .. " shows the change its row carries at " .. r[2])
        end
      end
      local tip = P.hover(groupRow(mv, "all")) or ""
      P.expect(tip:find("Range: " .. A.UI.RANGE_NAME[r[2]], 1, true), "the All watched tooltip names the range " .. A.UI.RANGE_NAME[r[2]], tip)
      if wantDash then
        P.eq(pct, "-", "All watched has nothing to compare at " .. r[2])
        P.expect(tip:find("two priced days to compare", 1, true), "a dash says why in the tooltip", tip)
      else
        P.expect(pct ~= "-", "All watched has a change at " .. r[2])
        P.expect(tip:find("Price change of the group's items, summed", 1, true), "the tooltip says what the percent is", tip)
      end
      P.unhover()
    end

    for _, r in ipairs(RANGES) do
      pick(r)
      readGroups(r, false)
      readItem(r, false)
    end

    P.step("each range gave the groups its own change")
    P.expect(seen["7d"] ~= seen["30d"] or seen["30d"] ~= seen["all"], "the percent moved between 7 days, 30 days and all time: " ..
      table.concat({ seen["7d"], seen["30d"], seen["all"] }, " / "))
    P.expect(seen["1d"] ~= "-" and seen["1d"] == seen["today"], "24 hours and Today read the 24h change: " .. tostring(seen["1d"]) .. " / " .. tostring(seen["today"]))
    P.look("Market item header at 24 hours")

    P.step("Auctionator has no price of the listed items from the last week")
    local keys = {}
    for _, row in ipairs(mv.results.rows or {}) do if row.kind == "item" then keys[#keys + 1] = row.key end end
    P.game("Auctionator's history of every listed item has two priced days, 40 and 30 days ago", function()
      local D = P.PG.data
      local today = D.today()
      for _, k in ipairs(keys) do
        D.hist[k] = { { rawDay = today - 40, minSeen = 1000, maxSeen = 1100, available = 5 },
          { rawDay = today - 30, minSeen = 1010, maxSeen = 1110, available = 5 } }
        P.db().candles[k] = nil
      end
      A.History.Bump()
      A.Data.Changed()
    end)
    for _, r in ipairs({ { "24 hours", "1d" }, { "7 days", "7d" } }) do
      pick(r)
      readGroups(r, true)
      readItem(r, true)
    end
    P.look("Market with no price from the last week")
  end,
}

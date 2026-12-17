-- Item tooltips: Trend 7d and Trend 30d are lines of their own beside Trend 1d, each On, Shift, Alt or Off, both Off to
-- start, so one tooltip can show the day's move and the week's together (FAL-600). The Period help under Settings > Prices
-- and deals > Item tooltip lines says each Trend line keeps its own span, 1d, 7d or 30d (FAL-602).
local LINEN = 2589

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
local function hoverItem(P, id, shift)
  P.press(shift and "hold Shift" or "release Shift", P.PG.setMods, shift and true or false, false, false)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
  end)
end

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end

local function rowStarting(P, label)
  for _, r in ipairs(rows(P)) do if r:sub(1, #label) == label then return r end end
end

local function plainText(P, f) return P.Ids.plain(f:GetText() or "") end

local function textIn(P, frame, text)
  for _, r in ipairs({ frame:GetRegions() }) do
    if r:GetObjectType() == "FontString" and plainText(P, r) == text then return r end
  end
  for _, c in ipairs({ frame:GetChildren() }) do
    local found = textIn(P, c, text)
    if found then return found end
  end
end

local function setLine(P, key, mode)
  P.tipLine(key, mode)
  P.press("close the Tooltip Editor", P.A.UI.TooltipEditor.Close)
end

return {
  name = "fal-600-trend-windows",
  title = "A player turns on Trend 7d and Trend 30d beside Trend 1d, reads the week's and the month's move on an item tooltip, and finds the Period help naming the windows",
  covers = { "fal-600-trend-windows", "fal-602-period-help" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A

    P.step("the item has a month of Auctionator price days: dear a month ago, flat last week, up in the last three days")
    P.game("Auctionator holds 30 days of price history for Linen Cloth", function()
      local adb = Auctionator.Database
      local priceHistory = adb.GetPriceHistory
      local day = math.floor((time() - Auctionator.Constants.SCAN_DAY_0) / 86400)
      function adb:GetPriceHistory(key)
        if tostring(key) ~= tostring(LINEN) then return priceHistory(self, key) end
        local out = {}
        for ago = 29, 0, -1 do
          local price = ago >= 14 and 2000 or (ago >= 3 and 1000 or 1100)
          out[#out + 1] = { rawDay = day - ago, minSeen = price, maxSeen = price, available = 20 }
        end
        return out
      end
      A.History.Bump()
      A.ItemStats.Invalidate()
    end)
    local want = {}
    local cfg = A.Tooltip.Config()
    for _, w in ipairs({ "1d", "7d", "30d" }) do
      want[w] = A.ItemStats.MarketFor(tostring(LINEN), w, cfg, time())
      P.expect(want[w] and want[w].enough, "the item has enough history for the " .. w .. " window")
    end
    P.eq(want["1d"].dir, "stable", "the last day is flat")
    P.eq(want["7d"].dir, "up", "the week rose")
    P.eq(want["30d"].dir, "down", "the month fell")

    P.step("both new lines start Off: the tooltip shows no Trend 7d or Trend 30d")
    P.eq(A.Tooltip.Config().lines.trend7d, "off", "Trend 7d starts Off")
    P.eq(A.Tooltip.Config().lines.trend30d, "off", "Trend 30d starts Off")
    P.game("Trend 1d shows on On", function() A.Tooltip.Config().lines.trendVol = "always" end)
    hoverItem(P, LINEN)
    P.expect(rowStarting(P, "Trend 1d"), "Trend 1d shows", P.tooltip())
    P.expect(not rowStarting(P, "Trend 7d") and not rowStarting(P, "Trend 30d"), "no Trend 7d or Trend 30d by default", P.tooltip())

    P.step("the Tooltip Editor lists Trend 7d and Trend 30d next to Trend 1d, each with On, Shift, Alt and Off")
    local TE = P.tipEditor()
    if not TE then return end
    P.press("list every line", TE.SetOnlyItem, false)
    local seen = {}
    for _, key in ipairs({ "trendVol", "trend7d", "trend30d" }) do
      local r = TE.Rows()[key]
      if P.expect(r and r.modes, key .. " has a row with mode buttons") then
        seen[key] = {}
        for _, m in ipairs(A.Tooltip.MODES) do seen[key][#seen[key] + 1] = plainText(P, r.modes[m].fs) end
        P.eq(table.concat(seen[key], ","), "On,Shift,Alt,Off", key .. "'s buttons read On, Shift, Alt, Off")
        P.expect(r.frame:IsShown(), key .. "'s row is listed")
      end
    end
    local function top(k) return TE.Rows()[k].frame:GetTop() end
    P.expect(top("trendVol") > top("trend7d") and top("trend7d") > top("trend30d"), "Trend 7d and Trend 30d follow Trend 1d in the list")
    P.press("close the Tooltip Editor", TE.Close)

    P.step("Trend 7d On: the tooltip shows the week's move beside the day's")
    setLine(P, "trend7d", "always")
    P.eq(A.Tooltip.Config().lines.trend7d, "always", "Trend 7d stores On")
    hoverItem(P, LINEN)
    local d1, d7 = rowStarting(P, "Trend 1d"), rowStarting(P, "Trend 7d")
    P.expect(d1 and d1:find("Stable", 1, true), "Trend 1d reads Stable", d1 or P.tooltip())
    P.expect(d7 and d7:find("Up", 1, true) and d7:find(string.format("%+.1f%%", want["7d"].pct), 1, true), "Trend 7d reads Up with the week's change", d7 or P.tooltip())
    P.expect(not rowStarting(P, "Trend 30d"), "Trend 30d is still Off", P.tooltip())

    P.step("Trend 30d on Shift waits for the key, then shows the month's move")
    setLine(P, "trend30d", "shift")
    hoverItem(P, LINEN)
    P.expect(not rowStarting(P, "Trend 30d"), "no Trend 30d without Shift", P.tooltip())
    hoverItem(P, LINEN, true)
    local d30 = rowStarting(P, "Trend 30d")
    P.expect(d30 and d30:find("Down", 1, true) and d30:find(string.format("%+.1f%%", want["30d"].pct), 1, true), "Trend 30d reads Down with the month's change", d30 or P.tooltip())
    P.expect(rowStarting(P, "Trend 1d") and rowStarting(P, "Trend 7d"), "the day's and the week's move are still there", P.tooltip())

    P.step("Off takes a Trend line away and leaves the others")
    setLine(P, "trend7d", "off")
    hoverItem(P, LINEN, true)
    P.expect(not rowStarting(P, "Trend 7d"), "Trend 7d is gone", P.tooltip())
    P.expect(rowStarting(P, "Trend 1d") and rowStarting(P, "Trend 30d"), "Trend 1d and Trend 30d stay", P.tooltip())

    P.step("Settings > Prices and deals > Item tooltip lines: the Period help names each Trend line's own span")
    P.open("settings")
    local card = P.settingsCard("market", "tooltip")
    if not card then return end
    local tip
    local label = textIn(P, card.frame, "Period")
    if P.expect(label, "the card has a Period setting") then tip = P.hover(label) end
    P.expect(tip, "hovering Period shows its help")
    tip = (tip or ""):gsub("%s+", " ")
    P.expect(tip:find("Each Trend line keeps its own span: 1d, 7d or 30d.", 1, true), "the help says each Trend line keeps its own span, 1d, 7d or 30d", tip)
    P.expect(not tip:find("The trend reads the last day", 1, true), "it no longer says the trend reads the last day", tip)
    P.unhover()
  end,
}

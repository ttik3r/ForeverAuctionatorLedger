-- Market value after a price step (FAL-645): an item whose price fell and held for 3 days, with plenty listed, shows the
-- new price as its Market value in the item tooltip; a one- or two-day spike, or a cheap listing on a thin market,
-- leaves the 14-day median.
local LINEN, KEY = 2589, "2589"
local OLD, NEW = 10000, 2000

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
local function hoverItem(P, id)
  P.press("hold Shift", P.PG.setMods, true, false, false)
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

-- The tooltip row that starts with label, as the player reads it: the left text, two spaces, the right text.
local function rowStarting(P, label)
  for _, ln in ipairs(GameTooltip._lines or {}) do
    local r = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
    if r:sub(1, #label) == label then return r end
  end
end

return {
  name = "fal-645-usual-price-step",
  title = "A player hovers an item whose price fell and held: the Market value is the new price; a short spike or one cheap listing leaves it",
  covers = { "fal-645-usual-price-step" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local M = A.Market
    local realHistory = A.History.History
    local candles = P.db().candles or {}
    local keptCandles = candles[KEY]
    -- Auctionator's last 14 days for Linen Cloth: `before` days at OLD, then the latest days given, `listed` units a day
    local function prices(latest, listed, before)
      P.game("Auctionator's prices for Linen Cloth change", function()
        local today = M.DayOf(time(), M.Day0())
        local list = {}
        for i = 1, before do list[#list + 1] = { day = today - before - #latest + i, low = OLD, available = 30 } end
        for i, low in ipairs(latest) do list[#list + 1] = { day = today - #latest + i, low = low, available = listed } end
        A.History.History = function(key, fromDay)
          if tostring(key) ~= KEY then return realHistory(key, fromDay) end
          local out = {}
          for _, h in ipairs(list) do if not fromDay or h.day >= fromDay then out[#out + 1] = h end end
          return out
        end
        candles[KEY] = nil
        A.History.Bump()
        A.ItemStats.Invalidate()
      end)
    end
    local function shows(want, why)
      hoverItem(P, LINEN)
      local row = rowStarting(P, "Market value")
      local text = P.Ids.plain(A.Tooltip.MarketText({ value = want, source = "median", days = 14 }).right)
      P.expect(row and row:find(text, 1, true), why .. ": the tooltip's Market value reads " .. text, row or P.tooltip())
      P.eq(M.ValueOf(KEY).value, want, why)
    end

    local ok, err = pcall(function()
      P.step("the price fell to a fifth 3 days ago and held, with 30 listed a day")
      prices({ NEW, NEW, NEW }, 30, 11)
      shows(NEW, "a price that fell and held is the new price")
      P.look("market value after a step", { GameTooltip })

      P.step("a fall of 2 days is not yet a step")
      prices({ NEW, NEW }, 30, 12)
      shows(OLD, "a two-day dip leaves the 14-day median")

      P.step("a two-day spike up leaves the value")
      prices({ OLD * 5, OLD * 5 }, 30, 12)
      shows(OLD, "a two-day spike leaves the 14-day median")

      P.step("one cheap listing on a thin market, 3 days running")
      prices({ NEW, NEW, NEW }, 1, 11)
      shows(OLD, "a cheap listing with 1 listed a day does not lower the value")

      P.step("the price rose 5 times and held")
      prices({ OLD * 5, OLD * 5, OLD * 5 }, 1, 11)
      shows(OLD * 5, "a price that rose and held is the new price")
    end)
    A.History.History = realHistory
    candles[KEY] = keptCandles
    A.History.Bump()
    P.press("release Shift", P.PG.setMods, false, false, false)
    if not ok then error(err, 0) end
  end,
}

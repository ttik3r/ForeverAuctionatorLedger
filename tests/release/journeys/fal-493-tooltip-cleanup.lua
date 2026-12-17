-- A shorter item tooltip: by default the Ledger block shows only the verdict on its header; the rest waits behind
-- Shift or Alt and the hint shows only while rows are hidden. The AH lowest price is a
-- row of the market value, the vendor row is left to the game's Sell Price line, the AH net sits beside it, and every row
-- is a grey label with its value on the right. A line the player changed keeps its mode after the update. The equipped
-- comparison gets no Ledger block, and Settings > Prices and deals > Item tooltip lines turns the block off in Ledger's own lists.
local SWORD, LINEN = 15210, 2589

local post
local function install(P)
  if post then return end
  local processor, enums = TooltipDataProcessor, Enum
  TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
  Enum = { TooltipDataType = { Item = 0 } }
  P.A.Tooltip.Install()
  TooltipDataProcessor, Enum = processor, enums
end

-- The game fills a tooltip with an item and runs the add-on's post call, then the tooltip's next frame.
local function hoverItem(P, id, o)
  o = o or {}
  P.press(o.shift and "hold Shift" or "release Shift", P.PG.setMods, o.shift and true or false, false, false)
  P.game("the game shows the item tooltip", function()
    install(P)
    local tip = o.tip or GameTooltip
    tip.IsForbidden = function() return false end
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

local function linesOf(tip)
  local out = {}
  for _, ln in ipairs((tip or GameTooltip)._lines or {}) do out[#out + 1] = ln end
  return out
end

local function plain(P, s) return P.Ids.plain(s or "") end

-- The index of the first line whose plain text starts with label.
local function find(P, label, tip)
  for i, ln in ipairs(linesOf(tip)) do if plain(P, ln.text):find(label, 1, true) == 1 then return i, ln end end
end

local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

local function reach(P, page, f)
  if onScreen(P, f) then return true end
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = page.scroll:GetVerticalScroll()
      P.wheel(page.scroll, delta)
      if onScreen(P, f) then return true end
      if page.scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view")
  return false
end

return {
  name = "fal-493-tooltip-cleanup",
  title = "A player reads the short default item tooltip, holds Shift for the rest, keeps a line she changed after the update, and turns the block off in Ledger's own lists",
  covers = { "fal-493-tooltip-cleanup", "fal-537-tooltip-defaults", "fal-559-trend-volume" },
  features = { "Selling" },
  boot = { pro = false },
  phases = {
    function(P)
      local A = P.A
      local me = A.Util.Char()
      local PG = P.PG

      P.step("a fresh install: every line has the short default")
      local lines = A.Tooltip.Config().lines
      for key, mode in pairs({ verdict = "always", market = "shift", disenchant = "shift", trendVol = "shift",
        marketVolatility = "shift", marketVolume = "shift", rateStop = "shift",
        rate = "off", sellThrough = "off", rateSpeed = "off", marketLowest = "off", vendorPrice = "off" }) do
        P.eq(lines[key], mode, key .. " defaults to " .. mode)
      end

      P.step("without Shift: only the verdict on the header, and the hint")
      hoverItem(P, SWORD)
      P.expect(find(P, "Ledger"), "the block has its Ledger header", P.tooltip())
      P.expect(plain(P, linesOf()[find(P, "Ledger")].right):find("DISENCHANT", 1, true), "the verdict is on the header", P.tooltip())
      for _, label in ipairs({ "Sell chance", "Market value", "Disenchant (", "Strange Dust", "Volatility", "Listed", "Trend", "AH lowest", "AH net", "Owned" }) do
        P.expect(not find(P, label), "the default block hides " .. label .. " behind Shift", P.tooltip())
      end
      P.expect(find(P, "Hold Shift for more"), "the hint shows while rows are hidden", P.tooltip())

      P.step("with Shift: the rest, the AH lowest price right under the market value, the AH net, no hint")
      P.game("the lines that are Off by default are put on Shift", function()
        local l = A.Tooltip.Config().lines
        l.marketLowest, l.vendorPrice, l.rate = "shift", "shift", "shift"
        A.ItemStats.Invalidate()
      end)
      hoverItem(P, SWORD, { shift = true })
      for _, label in ipairs({ "Disenchant (", "Strange Dust", "Volatility", "Listed", "Trend", "AH lowest", "AH net" }) do
        P.expect(find(P, label), "Shift shows " .. label, P.tooltip())
      end
      local market, lowest = find(P, "Market value"), find(P, "AH lowest")
      P.expect(market and lowest == market + 1, "the AH lowest price is the row after the market value", tostring(market) .. "/" .. tostring(lowest))
      P.expect(plain(P, linesOf()[lowest].right):find("listed", 1, true), "it says how many are listed", P.tooltip())
      local net = find(P, "AH net")
      P.expect(net, "the AH net row shows")
      P.expect(not find(P, "Vendor"), "the vendor row is left to the game's Sell Price line", P.tooltip())
      P.expect(not find(P, "Hold Shift for more"), "no hint once nothing is hidden by Shift", P.tooltip())
      for _, label in ipairs({ "Market value", "AH lowest", "Volatility", "Listed", "Sell chance" }) do
        local _, ln = find(P, label)
        P.expect(ln and ln.text:find("^|cff9d9d9d") and ln.right and ln.right ~= "", label .. " is a grey label with its value on the right", ln and ln.text)
      end

      P.step("no scan today: the Trend reads yesterday against the day before and says how old it is, and the units row is listings")
      local realHistory = A.History.History
      P.game("Auctionator has price points for two days ago and yesterday and none today", function()
        local now = time()
        A.History.History = function()
          return { { day = 1, t = now - 3600 - 2 * 86400, low = 100, available = 8 }, { day = 2, t = now - 3600 - 86400, low = 100, available = 9 } }
        end
        A.ItemStats.Invalidate()
      end)
      hoverItem(P, SWORD, { shift = true })
      local ti = find(P, "Trend")
      P.expect(ti and plain(P, linesOf()[ti].right):find("Stable +0.0% (1d ago)", 1, true), "the Trend reads a trend with its age", P.tooltip())
      P.expect(not P.tooltip():find("Not enough history", 1, true), "no 'Not enough history'", P.tooltip())
      P.expect(not find(P, "Volume"), "no row calls the listed units a volume", P.tooltip())
      P.game("the real price history is back", function() A.History.History = realHistory; A.ItemStats.Invalidate() end)

      P.game("back to the defaults", function()
        local d = A.Tooltip.Defaults().lines
        for k in pairs(A.Tooltip.Config().lines) do A.Tooltip.Config().lines[k] = d[k] end
        A.ItemStats.Invalidate()
      end)

      P.step("a line that waits behind Shift: Linen's stop-posting warning")
      hoverItem(P, LINEN)
      P.expect(not find(P, "Stop posting"), "no stop-posting warning without Shift", P.tooltip())
      hoverItem(P, LINEN, { shift = true })
      P.expect(find(P, "Stop posting"), "Shift shows it", P.tooltip())

      P.step("with every line on, nothing is hidden, so there is no hint")
      P.game("every line is switched on", function()
        for k in pairs(A.Tooltip.Config().lines) do A.Tooltip.Config().lines[k] = "always" end
        A.ItemStats.Invalidate()
      end)
      hoverItem(P, SWORD)
      P.expect(find(P, "Volatility"), "Volatility shows without Shift", P.tooltip())
      P.expect(not find(P, "Hold Shift for more"), "and the hint is gone", P.tooltip())
      P.game("back to the defaults", function()
        local d = A.Tooltip.Defaults().lines
        for k in pairs(A.Tooltip.Config().lines) do A.Tooltip.Config().lines[k] = d[k] end
        A.ItemStats.Invalidate()
      end)

      P.step("the equipped comparison tooltip gets no Ledger block")
      P.game("the client has a ShoppingTooltip1 next to the item tooltip", function()
        ShoppingTooltip1 = CreateFrame("GameTooltip", "ShoppingTooltip1", UIParent)
      end)
      hoverItem(P, SWORD, { tip = ShoppingTooltip1 })
      P.expect(not find(P, "Ledger", ShoppingTooltip1) and not find(P, "Market value", ShoppingTooltip1), "the comparison has no Ledger rows")
      P.expect(find(P, "Raider Shortsword", ShoppingTooltip1), "but it shows the item")

      P.step("Ledger's own lists: the Stash row's tooltip carries the block until Settings turns it off")
      P.game("the character holds Linen; the game dispatches post calls for SetItemByID", function()
        local now = time()
        P.db().inv = { [me] = { bags = { [LINEN] = 10 }, bank = {}, mail = {}, t = { bags = now - 60, bank = now - 120, mail = now - 180 } } }
        A.Inventory.rev = A.Inventory.rev + 1
        A.Data.Changed()
        install(P)
        local setItem = GameTooltip.SetItemByID
        function GameTooltip:SetItemByID(id)
          PG.fire(self, "OnTooltipCleared") -- the client clears the tooltip before it fills it
          setItem(self, id)
          local link = select(2, C_Item.GetItemInfo(id))
          self.GetItem = function() return C_Item.GetItemNameByID(id), link end
          local data = { id = id, hyperlink = link }
          post(self, data)
          A.Tooltip.Process(self, data) -- the tooltip's next frame
        end
      end)
      P.open("bags")
      P.wait(4)
      local bc = P.view().pages.bags.columns
      P.click(bc.viewButtons.stash)
      P.choose(bc.dropdown.frame, "All characters")
      local function stashRow()
        for _, col in ipairs(bc.cols) do
          for _, r in ipairs(col.rows) do
            if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == LINEN then return r end
          end
        end
      end
      local row = stashRow()
      if not P.expect(row, "Linen has a row in the Stash") then return end
      P.hover(row)
      P.expect(find(P, "Price now"), "the Stash tooltip is Ledger's own", P.tooltip())
      P.expect(find(P, "Ledger"), "it carries the Ledger block", P.tooltip())
      P.unhover()
      P.open("settings")
      local page = P.view().pages.settings
      P.settingsCard("market", "tooltip")
      local check = P.find({ text = "Ledger rows in the item tooltips of Ledger's own lists", within = page.scroll })
      if P.expect(check, "Settings > Prices and deals > Item tooltip lines has the check") then
        reach(P, page, check.f)
        P.click(check.f)
      end
      P.eq(A.Tooltip.Config().listRows, false, "the check is saved off")
      P.open("bags")
      bc = P.view().pages.bags.columns
      row = stashRow()
      if P.expect(row, "the Stash row is still there") then
        P.hover(row)
        P.expect(find(P, "Price now"), "the Stash tooltip still shows", P.tooltip())
        P.expect(not find(P, "Market value") and not find(P, "Ledger") and not find(P, "Sell chance"), "but without the Ledger block", P.tooltip())
        P.unhover()
      end
      P.step("a hover anywhere else still gets the block")
      hoverItem(P, SWORD)
      P.expect(find(P, "Ledger"), "the item tooltip elsewhere keeps its block", P.tooltip())

      P.step("a save from the version before: the player had turned Market value and the AH lowest line off, Disenchant sat on Shift, Exact on On")
      P.game("write the old save: no linesV mark, every line the old build wrote", function()
        local s = P.db().settings
        s.tooltip = { period = "7d", hint = true, lastTrades = true, listRows = true,
          lines = { verdict = "always", disenchant = "shift", rate = "always", market = "off", ahLowest = "off", exact = "always",
            flips = "shift" } }
      end)
    end,
    function(P)
      local A = P.A
      P.step("after the reload each line the player left alone takes today's minimal default; the ones she changed keep their mode")
      local lines = A.Tooltip.Config().lines
      P.eq(lines.disenchant, "shift", "Disenchant was left alone: it is on Shift, today's default")
      P.eq(lines.exact, nil, "the removed Exact line is gone from the save")
      P.eq(lines.market, "off", "the Market value line she turned off stays off")
      P.eq(lines.marketVolatility, "off", "its volatility part follows it")
      P.eq(lines.marketVolume, "off", "and its volume part")
      P.eq(lines.marketLowest, "off", "the AH lowest line she turned off stays off")
      P.eq(lines.rate, "off", "the untouched Sell chance line is off, today's default")
      P.eq(lines.rateSpeed, "off", "so is its speed part")
      P.eq(lines.rateStop, "shift", "its stop part waits behind Shift")
      P.eq(A.Tooltip.Config().lastTrades, false, "Last sold / Last bought, left on, take today's default: off")
      P.eq(A.Tooltip.Config().linesV, A.DB.TOOLTIP_LINES_V, "the update runs once")

      P.step("what the player reads: nothing but the verdict without Shift; Disenchant with Shift, still nothing from the Market lines")
      local post
      P.game("the add-on hooks the tooltip", function()
        local processor, enums = TooltipDataProcessor, Enum
        TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
        Enum = { TooltipDataType = { Item = 0 } }
        A.Tooltip.Install()
        TooltipDataProcessor, Enum = processor, enums
      end)
      local function look(shift)
        P.press(shift and "hold Shift" or "release Shift", P.PG.setMods, shift, false, false)
        P.game("the game shows the sword's tooltip", function()
          local tip = GameTooltip
          tip.IsForbidden = function() return false end
          P.PG.fire(tip, "OnTooltipCleared")
          tip:Hide()
          tip:SetOwner(UIParent, "ANCHOR_RIGHT")
          local data = { id = SWORD, hyperlink = select(2, C_Item.GetItemInfo(SWORD)) }
          tip:SetHyperlink(data.hyperlink)
          tip.GetItem = function() return C_Item.GetItemNameByID(SWORD), data.hyperlink end
          post(tip, data)
          P.PG.fire(tip, "OnTooltipCleared")
          A.Tooltip.Process(tip, data)
        end)
        return P.tooltip() or ""
      end
      local tip = look(false)
      P.expect(not tip:find("Disenchant (", 1, true), "Disenchant waits for Shift", tip)
      tip = look(true)
      P.expect(tip:find("Disenchant (", 1, true) and tip:find("Strange Dust", 1, true), "Disenchant shows with Shift", tip)
      P.expect(not tip:find("Market value", 1, true), "no Market value row", tip)
      P.expect(not tip:find("Volatility", 1, true) and not tip:find("AH lowest", 1, true), "no volatility or AH lowest rows", tip)
      P.expect(not tip:find("Sell chance", 1, true), "no Sell chance row", tip)
    end,
  },
}

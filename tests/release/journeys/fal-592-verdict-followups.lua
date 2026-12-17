-- FAL-592, the sell verdict's follow-ups: a save that applied the Trader or Full tooltip preset before Convert first turned On
-- takes On too and the Tooltip Editor names its preset again (a customised save keeps its own mode); an item the game had not
-- loaded yet gets its junk check once it loads; when disenchanting beats the vendor and the AH was held back, the tooltip
-- and the My Bags hover show both lines.
local MAGEWEAVE, SCRAPS, SWORD = 4338, 2934, 15210 -- an item with a convert verdict, a grey item, a green weapon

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

-- The tooltip's rows as the player reads them: the left text, two spaces, the right text.
local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end
local function rowWith(P, text)
  for _, r in ipairs(rows(P)) do if r:find(text, 1, true) then return r end end
end

-- The bag row of an item on the Bags page: the player wheels each column (a long one lists the cheap items last) until the
-- item's row shows. Returns the row and its column's index.
local function bagRow(P, id)
  for ci, col in ipairs(P.view().pages.bags.columns.cols) do
    for _ = 0, 30 do
      for _, r in ipairs(col.rows) do
        if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r, ci end
      end
      local before = col.offset
      P.wheel(col.frame, -1)
      if col.offset == before then break end
    end
    for _ = 0, 30 do
      if col.offset == 0 then break end
      P.wheel(col.frame, 1)
    end
  end
end

-- What the game saved before this release: the tooltip lines as the Trader (or Full) preset left them when Convert first was on
-- Shift, under the old lines version. The add-on reads the save at the next login.
local function saveAsOldRelease(P)
  P.game("the save is as the game kept it before this release: Convert first on Shift, lines version 2", function()
    local c = P.A.Tooltip.Config()
    c.lines.convert, c.linesV = "shift", 2
  end)
end

local function convertShown(P)
  return rowWith(P, "Worth more as") ~= nil
end

return {
  {
    name = "fal-592-convert-presets",
    title = "A player who applied the Trader or Full tooltip preset before Convert first turned On finds it On, and the editor names her preset again",
    covers = { "fal-592-verdict-followups" },
    features = { "Selling" },
    boot = { pro = false },
    phases = {
      function(P)
        local T = P.A.Tooltip
        P.step("Tooltip Editor: apply the Trader preset")
        local TE = P.tipEditor()
        if not TE then return end
        P.click(TE.Presets().trader)
        P.eq(T.PresetOf(T.Config()), "trader", "Trader is the preset")
        P.eq(T.Config().lines.convert, "always", "Trader has Convert first On")
        saveAsOldRelease(P)
        P.escape()
      end,
      function(P)
        local T = P.A.Tooltip
        P.step("after the update her Trader save has Convert first On")
        P.eq(T.Config().lines.convert, "always", "Convert first is On")
        hoverItem(P, MAGEWEAVE)
        P.expect(convertShown(P), "the Mageweave tooltip shows its Convert first row without Shift", P.tooltip())
        P.step("the Tooltip Editor names her preset")
        local TE = P.tipEditor()
        if not TE then return end
        P.expect(TE.Presets().trader.selected, "the Trader button is marked")
        P.expect(not TE.Presets().minimal.selected, "and Minimal is not")
        P.step("the same for a Full save: apply Full, then save as the old release did")
        P.click(TE.Presets().full)
        P.eq(T.PresetOf(T.Config()), "full", "Full is the preset")
        saveAsOldRelease(P)
        P.escape()
      end,
      function(P)
        local T = P.A.Tooltip
        P.step("after the update her Full save has Convert first On")
        P.eq(T.Config().lines.convert, "always", "Convert first is On")
        local TE = P.tipEditor()
        if not TE then return end
        P.expect(TE.Presets().full.selected, "the Full button is marked")
        P.step("a save she customised is left alone: Convert first stays on Shift")
        P.tipLine("market", "alt")
        P.tipLine("convert", "shift")
        P.eq(T.PresetOf(T.Config()), nil, "no preset names this save")
        saveAsOldRelease(P)
        P.escape()
      end,
      function(P)
        local T = P.A.Tooltip
        P.step("after the update her own save keeps Convert first on Shift")
        P.eq(T.Config().lines.convert, "shift", "Convert first is on Shift")
        hoverItem(P, MAGEWEAVE)
        P.expect(not convertShown(P), "no Convert first row without Shift", P.tooltip())
        hoverItem(P, MAGEWEAVE, true)
        P.expect(convertShown(P), "Shift brings it", P.tooltip())
        P.press("release Shift", P.PG.setMods, false, false, false)
        local TE = P.tipEditor()
        if not TE then return end
        for _, name in ipairs({ "minimal", "trader", "full" }) do
          P.expect(not TE.Presets()[name].selected, "no preset button is marked: " .. name)
        end
      end,
    },
  },
  {
    name = "fal-592-late-item",
    title = "A player opens My Bags before the game has loaded a grey item: it is priced again when it loads and says vendor",
    covers = { "fal-592-verdict-followups" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local loaded = false
      P.game("the client has not loaded the scraps: it knows nothing of them until the server answers", function()
        local info, instant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant
        local function scraps(x)
          return type(x) == "number" and x == SCRAPS or (type(x) == "string" and x:find("item:" .. SCRAPS .. "[:|]") ~= nil)
        end
        function C_Item.GetItemInfo(x) if not loaded and scraps(x) then return nil end return info(x) end
        function C_Item.GetItemInfoInstant(x) if not loaded and scraps(x) then return nil end return instant(x) end
      end)

      P.step("My Bags lists the scraps before the item has loaded")
      P.bagAdd(SCRAPS, 5)
      P.open("bags")
      P.wait(4)
      local row, ci = bagRow(P, SCRAPS)
      if not P.expect(row, "the bags list the scraps") then return end
      local verdict = row.e.it.verdict
      P.expect(not (verdict and verdict.best == "vendor"), "the scraps are not given to the vendor yet: nothing is known of them", tostring(verdict and verdict.best))

      P.step("the game loads the item")
      P.game("the server answers for the scraps", function() loaded = true end)
      P.event("GET_ITEM_INFO_RECEIVED", SCRAPS, true)
      P.wait(2)
      row = bagRow(P, SCRAPS)
      if not P.expect(row, "the scraps are still listed") then return end
      P.eq(row.e.it.verdict.best, "vendor", "the grey item says vendor now")
      local tip = P.hover(row) or ""
      P.expect(tip:find("Vendor x%d+"), "the hover names the vendor", tip)
      P.expect(tip:find("but you never sold one", 1, true), "and says the AH was held back because she never sold one", tip)
      P.unhover()
    end,
  },
  {
    name = "fal-592-held-both-rows",
    title = "A player hovers a green sword that disenchants for more than the vendor pays while the AH is held back: the tooltip and My Bags show both rows",
    covers = { "fal-592-verdict-followups" },
    features = { "Selling" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      P.step("Settings > Prices and deals > Item tooltip lines: show the runner-up row")
      P.tipLine("runnerUp", "always")
      P.escape()

      P.step("the sword's AH price pays a little more than the vendor, but under the margin")
      P.game("Auctionator prices the sword at 19s 50c", function()
        local data, key = P.PG.data, tostring(SWORD)
        for _, e in ipairs(data.hist[key]) do e.minSeen, e.maxSeen = 1950, 1950 end
        data.cur[key] = 1950
        Auctionator.Database.db[key].m = 1950
        A.History.Bump(); A.ItemStats.Invalidate()
      end)
      local v = A.SellAdvisor.ForItem({ itemID = SWORD, link = select(2, C_Item.GetItemInfo(SWORD)), name = C_Item.GetItemNameByID(SWORD), held = "bags" }, time())
      if not P.expect(v and v.best == "de" and v.runner == "vendor" and v.ahHeld and v.ahHeld.why == "margin", "setup: disenchant beats the vendor and the AH is held for its margin",
        v and (tostring(v.best) .. "/" .. tostring(v.runner) .. "/" .. tostring(v.ahHeld and v.ahHeld.why))) then return end

      P.step("the tooltip's runner-up row says disenchant beats the vendor, a second row says what the AH would net")
      hoverItem(P, SWORD)
      local beats, held = rowWith(P, "beats"), rowWith(P, "AH would net")
      P.expect(rowWith(P, "Ledger") and rowWith(P, "Ledger"):find("DISENCHANT", 1, true), "the verdict is DISENCHANT", P.tooltip())
      P.expect(beats and beats:find("vendor", 1, true), "the first row: disenchant beats the vendor", P.tooltip())
      P.expect(held and held:find("under your margin", 1, true) and held:find("+%d+"), "the second row: the AH would net more than the vendor, under her margin", P.tooltip())
      P.look("the sword's tooltip with both rows", { GameTooltip })

      P.step("the My Bags hover shows both too")
      P.bagAdd(SWORD, 1)
      P.open("bags")
      P.wait(4)
      local row = bagRow(P, SWORD)
      if not P.expect(row, "the bags list the sword") then return end
      local tip = P.hover(row) or ""
      P.expect(tip:find("Disenchant x%d+"), "the hover's first line is Disenchant", tip)
      P.expect(tip:find("over vendor", 1, true), "the next line is the gain over the vendor", tip)
      P.expect(tip:find("AH would net", 1, true) and tip:find("under your margin", 1, true), "and the AH row says what it would net, under her margin", tip)
      P.unhover()
    end,
  },
}

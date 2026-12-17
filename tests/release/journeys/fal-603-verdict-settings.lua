-- FAL-603, the sell verdict's rules and the Settings > Selling > Sell verdict card that sets them: the AH has to pay 25% more
-- than the vendor to win (the margin is a field; 0% turns it off), disenchanting needs the same margin unless its switch is off,
-- the AH is priced at today's listings, an item that rarely sells counts the deposits of every repost, a grey item she never sold
-- says vendor, a stack counts only the units expected to sell at the AH price in My Bags, and trend rows no longer read one 1c
-- listing as +900%. Each switch turns its rule off and on again.
local TIN, BOOTS, IRON, SCRAPS, SILK, LINEN, STONE = 2771, 15215, 2772, 2934, 4306, 2589, 2836

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
local function hoverItem(P, id)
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
-- The verdict word in the Ledger header: VENDOR, AH or DISENCHANT.
local function verdict(P)
  local header = rowWith(P, "Ledger")
  return header and (header:match("Ledger%s+(%u+)")) or nil
end

-- The verdict card of the Settings page, scrolled to; the control of a settings key on it.
local function openCard(P)
  P.open("settings")
  return P.settingsCard("selling", "verdict")
end
local function control(P, key)
  local rec = P.view().pages.settings.keys[key]
  if not P.expect(rec and rec.control, "the Sell verdict card has a control for " .. key) then return nil end
  P.settingsReach(rec.control.edit or rec.control)
  return rec.control
end
-- Types a margin in the AH must beat vendor by field and presses Enter.
local function typeMargin(P, text)
  local box = control(P, "verdictMargin")
  if box then P.type(box.edit, text, { enter = true }) end
  return box
end
-- Clicks the switch of a settings key on the card.
local function flip(P, key)
  local box = control(P, key)
  if box then P.click(box) end
end

-- The bag row of an item on the Bags page: the player wheels each column (a long one lists the cheap items last) until the
-- item's row shows.
local function bagRow(P, id)
  for _, col in ipairs(P.view().pages.bags.columns.cols) do
    for _ = 0, 30 do
      for _, r in ipairs(col.rows) do
        if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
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

return {
  {
    name = "fal-603-margin",
    title = "A player whose AH and vendor pay about the same reads VENDOR, then sets the AH must beat vendor by field and the Disenchant switch on the Sell verdict card",
    covers = { "fal-603-verdict-settings" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local sets = function() return P.db().settings end
      P.step("Settings > Prices and deals > Item tooltip lines: show the runner-up row")
      P.tipLine("runnerUp", "always")
      P.escape()

      P.step("Tin Ore: the AH nets 112 and the vendor pays 90, 24% more, under the 25% margin: the verdict says VENDOR")
      hoverItem(P, TIN)
      P.eq(verdict(P), "VENDOR", "the header says VENDOR, not AH")
      local held = rowWith(P, "AH would net")
      P.expect(held and held:find("under your margin", 1, true), "a row says what the AH would net, under her margin", P.tooltip())

      P.step("Settings > Selling > Sell verdict: the margin field and the switches")
      if not openCard(P) then return end
      local box = control(P, "verdictMargin")
      if box then P.eq(box.edit:GetText(), "25%", "the margin field says 25%") end
      P.see("AH must beat vendor by")
      for _, label in ipairs({ "Disenchant needs the same margin", "Price the AH at today's listings", "Count relisting for items that rarely sell",
          "Grey items and white gear you never sold say vendor", "Trend rows ignore one-day misprices", "My Bags: not every unit of a stack sells" }) do
        P.see(label)
      end
      P.look("the Sell verdict card")

      P.step("0% turns the margin off: the AH wins whenever it pays a copper more")
      typeMargin(P, "0")
      P.eq(sets().verdictMargin, 0, "0 is saved")
      P.eq(control(P, "verdictMargin").edit:GetText(), "0%", "the field reads 0%")
      hoverItem(P, TIN)
      P.eq(verdict(P), "AH", "Tin Ore says AH now")
      P.expect(not rowWith(P, "under your margin"), "no held-back row", P.tooltip())

      P.step("text that is no percent is dropped, the field shows the saved value again")
      typeMargin(P, "lots")
      P.eq(sets().verdictMargin, 0, "the saved margin is unchanged")
      P.eq(control(P, "verdictMargin").edit:GetText(), "0%", "the field shows 0% again")

      P.step("an empty field goes back to the 25% default")
      typeMargin(P, "")
      P.eq(sets().verdictMargin, nil, "the default is stored as nothing")
      P.eq(control(P, "verdictMargin").edit:GetText(), "25%", "the field reads 25%")
      hoverItem(P, TIN)
      P.eq(verdict(P), "VENDOR", "Tin Ore says VENDOR again")

      P.step("a margin of 10% lets the AH win")
      typeMargin(P, "10%")
      P.eq(sets().verdictMargin, 10, "10 is saved")
      hoverItem(P, TIN)
      P.eq(verdict(P), "AH", "112 beats 90 by 24%: AH")

      P.step("disenchanting needs the same margin: at 100% the boots' disenchant, which beats the vendor by 37%, is held back")
      typeMargin(P, "100")
      hoverItem(P, BOOTS)
      P.eq(verdict(P), "VENDOR", "the boots say VENDOR")
      local de = rowWith(P, "Disenchant would net")
      P.expect(de and de:find("under your margin", 1, true), "a row says what disenchanting would net, under her margin", P.tooltip())
      P.step("the Disenchant needs the same margin switch off: disenchanting wins whenever it pays more")
      flip(P, "verdictDEMargin")
      P.eq(sets().verdictDEMargin, false, "the switch is stored off")
      hoverItem(P, BOOTS)
      P.eq(verdict(P), "DISENCHANT", "the boots say DISENCHANT")
      P.expect(not rowWith(P, "Disenchant would net"), "no held-back row", P.tooltip())
      flip(P, "verdictDEMargin")
      P.eq(sets().verdictDEMargin, nil, "on again stores nothing")
      hoverItem(P, BOOTS)
      P.eq(verdict(P), "VENDOR", "the boots say VENDOR again")
      typeMargin(P, "25")
      P.eq(sets().verdictMargin, nil, "back to the default margin")

      P.step("a Linen Bandage case: Coarse Stone's AH price rises to 34c, so the AH nets about what the vendor pays (20c)")
      P.game("Auctionator prices Coarse Stone at 34c", function()
        local data, key = P.PG.data, tostring(STONE)
        for _, e in ipairs(data.hist[key]) do e.minSeen, e.maxSeen = 34, 34 end
        data.cur[key] = 34
        Auctionator.Database.db[key].m = 34
        A.History.Bump(); A.ItemStats.Invalidate()
      end)
      local v = A.SellAdvisor.ForItem({ itemID = STONE, link = select(2, C_Item.GetItemInfo(STONE)), name = C_Item.GetItemNameByID(STONE), held = "bags" }, time())
      P.expect(v and v.options.ah.net >= v.options.vendor.net and v.options.ah.net < v.options.vendor.net * 1.25,
        "setup: the AH nets about what the vendor pays (" .. tostring(v and v.options.ah.net) .. " against " .. tostring(v and v.options.vendor.net) .. ")")
      hoverItem(P, STONE)
      P.eq(verdict(P), "VENDOR", "the verdict is VENDOR, not AH")
      held = rowWith(P, "AH would net")
      P.expect(held and held:find("under your margin", 1, true), "the row says what the AH would net, under her margin", P.tooltip())
    end,
  },
  {
    name = "fal-603-rules",
    title = "A player turns the Sell verdict switches off one at a time: today's price, relisting, junk, and the My Bags stacks",
    covers = { "fal-603-verdict-settings" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local sets = function() return P.db().settings end
      P.tipLine("runnerUp", "always")
      P.escape()
      local function ahOf(id) return A.SellAdvisor.ForItem({ itemID = id, link = select(2, C_Item.GetItemInfo(id)), name = C_Item.GetItemInfo(id), held = "bags" }, time()) end

      P.step("Iron Ore sells once in a hundred posts: the deposits of every repost eat the AH price, the tooltip says nothing for it")
      hoverItem(P, IRON)
      P.expect(verdict(P) == nil, "no AH verdict: the sell chance is far too low", P.tooltip())
      P.expect(ahOf(IRON).options.ah.net < 0, "the AH would lose money")
      P.step("Settings > Selling > Sell verdict: Count relisting for items that rarely sell off")
      if not openCard(P) then return end
      flip(P, "verdictRelist")
      P.eq(sets().verdictRelist, false, "the switch is stored off")
      hoverItem(P, IRON)
      P.eq(verdict(P), "AH", "Iron Ore says AH: one deposit and the price")
      flip(P, "verdictRelist")
      P.eq(sets().verdictRelist, nil, "on again stores nothing")
      hoverItem(P, IRON)
      P.expect(verdict(P) == nil, "no AH verdict again", P.tooltip())

      P.step("a grey item you never sold says VENDOR with the AH held back")
      hoverItem(P, SCRAPS)
      P.eq(verdict(P), "VENDOR", "the scraps say VENDOR")
      P.step("Grey items and white gear you never sold say vendor off: the scraps get their AH verdict")
      openCard(P)
      flip(P, "verdictJunk")
      P.eq(sets().verdictJunk, false, "the switch is stored off")
      hoverItem(P, SCRAPS)
      P.eq(verdict(P), "AH", "the scraps say AH")
      P.expect(not rowWith(P, "never sold one"), "no never sold row", P.tooltip())
      flip(P, "verdictJunk")
      P.eq(sets().verdictJunk, nil, "on again stores nothing")
      hoverItem(P, SCRAPS)
      P.eq(verdict(P), "VENDOR", "the scraps say VENDOR again")

      P.step("Silk Cloth: the AH is priced at today's listings, a little under the usual price")
      hoverItem(P, SILK)
      local marginRow = rowWith(P, "beats vendor")
      local priceOn = ahOf(SILK).options.ah.price
      local market = ahOf(SILK).options.ah.market
      P.expect(marginRow, "the runner-up row names the AH's margin", P.tooltip())
      P.expect(priceOn < market, "the AH price (" .. priceOn .. ") is under the usual price (" .. market .. ")")
      P.step("Price the AH at today's listings off: the usual price, a bigger margin")
      openCard(P)
      flip(P, "verdictPriceNow")
      P.eq(sets().verdictPriceNow, false, "the switch is stored off")
      hoverItem(P, SILK)
      P.eq(ahOf(SILK).options.ah.price, market, "the AH price is the usual price")
      P.expect(rowWith(P, "beats vendor") ~= marginRow, "the margin on the row changed", P.tooltip())
      flip(P, "verdictPriceNow")
      P.eq(sets().verdictPriceNow, nil, "on again stores nothing")

      P.step("My Bags: only the units of a stack expected to sell count at the AH price")
      P.open("bags"); P.wait(4)
      local rowOn = bagRow(P, LINEN)
      if not P.expect(rowOn, "the Linen Cloth stack is in the bags") then return end
      local on = rowOn.e.it
      local tipOn = P.hover(rowOn) or ""
      P.unhover()
      local plain = function(n) return P.Ids.plain(A.Util.CoinsShort(n)) end
      P.expect(tipOn:find("x" .. on.count .. ": " .. plain(on.total), 1, true), "the hover gives the stack's total " .. plain(on.total), tipOn)
      local totalOn = on.total
      P.step("My Bags: not every unit of a stack sells off: every unit counts at the AH price")
      openCard(P)
      flip(P, "verdictStackChance")
      P.eq(sets().verdictStackChance, false, "the switch is stored off")
      P.open("bags"); P.wait(4)
      local off = bagRow(P, LINEN).e.it
      P.expect(off.total > totalOn, "the stack counts for more: " .. off.total .. " against " .. totalOn)
      local tipOff = P.hover(bagRow(P, LINEN)) or ""
      P.unhover()
      P.expect(tipOff:find("x" .. off.count .. ": " .. plain(off.total), 1, true), "the hover gives the new total " .. plain(off.total), tipOff)
      openCard(P)
      flip(P, "verdictStackChance")
      P.eq(sets().verdictStackChance, nil, "on again stores nothing")
      P.open("bags"); P.wait(4)
      P.eq(bagRow(P, LINEN).e.it.total, totalOn, "the stack counts as before")
    end,
  },
  {
    name = "fal-603-trend",
    title = "A trend row no longer reads one 1c listing as +1900%, and the Trend rows ignore one-day misprices switch brings the old reading back",
    covers = { "fal-603-verdict-settings" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local sets = function() return P.db().settings end
      P.step("Settings > Prices and deals > Item tooltip lines: show the 7 day trend")
      P.tipLine("trend7d", "always")
      P.escape()

      P.step("Linen Cloth costs 20c every day, but the first day of the 7 day window was listed at 1c (the vendor pays 13c)")
      local key = tostring(LINEN)
      P.game("Auctionator's history for Linen Cloth has one 1c day", function()
        local now = time()
        local hist = P.A.History.History(key)
        local startT = A.ItemStats.MarketStartT("7d", now, hist[#hist].t)
        local first
        for _, h in ipairs(hist) do if h.t >= startT then first = h.day; break end end
        for _, e in ipairs(P.PG.data.hist[key]) do
          e.minSeen, e.maxSeen = 20, 20
          if tonumber(e.rawDay) == first then e.minSeen, e.maxSeen = 1, 1 end
        end
        A.History.Bump(); A.ItemStats.Invalidate()
      end)
      hoverItem(P, LINEN)
      local row = rowWith(P, "Trend 7d")
      P.expect(row and row:find("Stable", 1, true) and row:find("+0.0%", 1, true), "the 7 day trend row reads Stable +0.0%", P.tooltip())
      P.expect(not (row and row:find("+1900", 1, true)), "no +1900% on the row", P.tooltip())

      P.step("Settings > Selling > Sell verdict: Trend rows ignore one-day misprices off")
      if not openCard(P) then return end
      flip(P, "trendSmooth")
      P.eq(sets().trendSmooth, false, "the switch is stored off")
      hoverItem(P, LINEN)
      row = rowWith(P, "Trend 7d")
      P.expect(row and row:find("Up", 1, true) and row:find("+1900.0%", 1, true), "the row reads Up +1900.0% as before", P.tooltip())
      P.look("the trend row with the switch off")

      P.step("on again: the misprice is ignored")
      openCard(P)
      flip(P, "trendSmooth")
      P.eq(sets().trendSmooth, nil, "on again stores nothing")
      hoverItem(P, LINEN)
      row = rowWith(P, "Trend 7d")
      P.expect(row and row:find("Stable", 1, true), "the row reads Stable again", P.tooltip())
    end,
  },
}

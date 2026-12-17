-- Disenchant values count an essence as the better of its two sizes (FAL-560): a lesser at least a third of the greater's
-- price, a greater at least three lessers, on the item tooltip and the Disenchant deals tooltip; Market keeps each
-- essence's own price, and an essence worth more on its own counts at its own price.
local SWORD, GLOVES = 15210, 15234
local LESSER, GREATER = 10998, 11082

local post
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

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = { left = P.Ids.plain(ln.text or ""), right = P.Ids.plain(ln.right or "") }
  end
  return out
end

-- A Disenchant deals row of an item (a Button of the list with the item's data).
local function dealRow(P, id)
  local list = P.view().pages.goldmaking.de.list
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    if c.f.data and c.f.data.itemID == id then return c.f end
  end
end

return {
  name = "fal-560-essence-value",
  title = "A player sees a disenchant value count each essence as the better of its two sizes, on the item tooltip and in the Disenchant deals tooltip, while Market keeps the essence's own price",
  covers = { "fal-560-essence-value" },
  features = { "Selling", "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A, D = P.A, P.PG.data
    local IS, U = A.ItemStats, A.Util
    local LMAGIC, GMAGIC = 10938, 10939
    local keep = 1 - U.Cut(U.AH() or "faction")
    local function plainCoins(c) return P.Ids.plain(U.CoinsShort(c)) end

    -- Auctionator's price of each item set to the copper given (its history moves with it, so the market stays steady)
    local function setPrices(desc, prices)
      P.game(desc, function()
        for id, p in pairs(prices) do
          local k = tostring(id)
          local was = D.cur[k]
          for _, e in ipairs(D.hist[k]) do
            e.minSeen, e.maxSeen = math.floor(e.minSeen * p / was), math.floor(e.maxSeen * p / was)
          end
          D.cur[k] = p
          Auctionator.Database.db[k] = { m = p }
        end
        A.DEDeals.ResetCache(); IS.Invalidate(); A.History.Bump(); A.Data.Changed()
      end)
    end
    -- The right-hand amount of the tooltip's row for a material of the hovered item
    local function matRow(label)
      for _, r in ipairs(rows(P)) do if r.left:find(label, 1, true) == 1 then return r end end
    end
    -- What the item's yield gives for a material: its mean count and chance
    local function yield(itemID, matID)
      local d = IS.Destroy({ itemID = itemID, link = select(2, C_Item.GetItemInfo(itemID)) }, time())
      for _, m in ipairs(d and d.mats or {}) do
        if m.id == matID then return (m.low + m.high) / 2 * m.chance end
      end
    end
    local function marketPrice(name, id)
      local mv = P.view().pages.market
      P.type(mv.searchBox.edit, name, { enter = true })
      for _, r in ipairs(mv.results.frame and P.all({ kind = "Button", within = mv.results.frame }) or {}) do
        if r.f.data and r.f.data.key == tostring(id) and r.f.price then return P.Ids.plain(r.f.price:GetText() or "") end
      end
    end
    local function tipOf(itemID)
      P.open("crafts")
      P.open("de")
      P.wait(3)
      local row = dealRow(P, itemID)
      if not row then return nil end
      local tip = (P.hover(row) or ""):gsub("%s+", " ")
      P.unhover()
      return tip
    end

    P.step("a lesser essence far under a third of the greater, a greater under three lessers")
    setPrices("the lesser Astral Essence sells for 3s, the greater for 90s; the lesser Magic Essence for 20s, the greater for 25s", {
      [LESSER] = 300, [GREATER] = 9000, [LMAGIC] = 2000, [GMAGIC] = 2500 })

    P.step("hover the sword: its Lesser Astral Essence counts at a third of the greater's price")
    hoverItem(P, SWORD)
    local ess = matRow("Lesser Astral Essence")
    if not P.expect(ess, "the tooltip lists the Lesser Astral Essence", P.tooltip()) then return end
    local per = yield(SWORD, LESSER)
    P.eq(ess.right, plainCoins(U.Round(3000 * per * keep)), "the essence's value is a third of 90s per lesser, after the cut")
    P.expect(ess.right ~= plainCoins(U.Round(300 * per * keep)), "not its own 3s price per lesser")

    P.step("hover the gloves: their Greater Magic Essence counts at three lessers")
    hoverItem(P, GLOVES)
    ess = matRow("Greater Magic Essence")
    if not P.expect(ess, "the tooltip lists the Greater Magic Essence", P.tooltip()) then return end
    per = yield(GLOVES, GMAGIC)
    P.eq(ess.right, plainCoins(U.Round(6000 * per * keep)), "the essence's value is three lessers at 20s, after the cut")
    P.expect(ess.right ~= plainCoins(U.Round(2500 * per * keep)), "not its own 25s price")

    P.step("the Disenchant tab's tooltip prices the sword's lesser essences as the greater it sells them as")
    local tip = tipOf(SWORD)
    if not P.expect(tip, "the sword is a Disenchant deal") then return end
    P.expect(tip:find("Lesser Astral Essence: [^,]*, %d+%% sell, sold as Greater Astral Essence"), "the essence is sold as the Greater Astral Essence", tip)
    local gold, silver = tip:match("Lesser Astral Essence: [%d%.]+%% x [%d%.]+ (%d+) (%d+),")
    local silverOnly = tip:match("Lesser Astral Essence: [%d%.]+%% x [%d%.]+ (%d+),")
    P.expect((gold and tonumber(gold) * 100 + tonumber(silver)) or (silverOnly and tonumber(silverOnly)) > 1000,
      "a lesser counts for well over its own 3s, not 3 x its price", tip)

    P.step("Market still shows each essence at its own price")
    P.open("market")
    P.eq(marketPrice("Lesser Astral Essence", LESSER), plainCoins(300), "the Lesser Astral Essence row shows 3s")
    P.eq(marketPrice("Greater Magic Essence", GMAGIC), plainCoins(2500), "the Greater Magic Essence row shows 25s")

    P.step("a lesser over a third of the greater and a greater over three lessers count at their own prices")
    setPrices("the lesser Astral Essence sells for 40s, the greater Magic Essence for 70s", { [LESSER] = 4000, [GMAGIC] = 7000 })
    hoverItem(P, SWORD)
    ess = matRow("Lesser Astral Essence")
    if not P.expect(ess, "the tooltip lists the Lesser Astral Essence", P.tooltip()) then return end
    P.eq(ess.right, plainCoins(U.Round(4000 * yield(SWORD, LESSER) * keep)), "the lesser counts at its own 40s")
    hoverItem(P, GLOVES)
    ess = matRow("Greater Magic Essence")
    if not P.expect(ess, "the tooltip lists the Greater Magic Essence", P.tooltip()) then return end
    P.eq(ess.right, plainCoins(U.Round(7000 * yield(GLOVES, GMAGIC) * keep)), "the greater counts at its own 70s")
    tip = tipOf(SWORD)
    P.expect(tip and not tip:find("sold as", 1, true), "the Disenchant tab no longer sells the lesser as the greater", tip)
    P.expect(tip and tip:find("Lesser Astral Essence", 1, true), "and still lists the Lesser Astral Essence", tip)
  end,
}

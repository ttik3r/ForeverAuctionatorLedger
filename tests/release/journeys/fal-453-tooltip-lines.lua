-- Item tooltips: with Shift held a crafted item says what it costs to make, who knows the recipe and the profit after the
-- cut; every item says how many are listed at the AH and how old that price is, and shows its vendor price. Each line has
-- its own mode under Settings > Tooltips.
local POTION, LINEN = 13446, 2589

local post
-- The game fills an item tooltip, then runs the add-on's post call (the toolkit mock does not dispatch it).
local function hoverItem(P, id, shift)
  -- a click on a control lets go of the keys: Shift is held again for each look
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

local function rowStarting(P, label)
  for _, r in ipairs(rows(P)) do if r:sub(1, #label) == label then return r end end
end

-- Is the frame on screen where a click can reach it (not scrolled out of the page)?
local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

local function reach(P, page, f)
  if onScreen(P, f) then return true end
  local scroll = page.scroll
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = scroll:GetVerticalScroll()
      P.wheel(scroll, delta)
      if onScreen(P, f) then return true end
      if scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view")
  return false
end

return {
  name = "fal-453-tooltip-lines",
  title = "A player holds Shift over a crafted item and reads its cost to make, the AH listing with its age, and the vendor price, then switches lines off",
  covers = { "fal-453-tooltip-lines" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local me = A.Util.Char()
    local myName = me:match("^(.-)%-")
    local PG = P.PG

    P.step("the character knows the recipe, and Auctionator's price is two days old")
    P.game("the recipe is known and the price has an age", function()
      local spell = A.Crafting.ByProduct(P.db(), POTION) or A.RecipeSources.StaticByProduct(POTION).spell
      P.db().knownRecipes = P.db().knownRecipes or {}
      P.db().knownRecipes[me] = { [spell] = true }
      local api = Auctionator.API.v1
      api.GetAuctionAgeByItemID = function() return 2 end
      Auctionator.Database.GetPriceAge = function() return 2 end
      A.History.Bump()
      local lines = A.Tooltip.Config().lines
      lines.craftCost, lines.marketLowest, lines.vendorPrice = "shift", "shift", "shift" -- the three lines this journey reads, on Shift
      A.ItemStats.Invalidate()
    end)

    P.step("without Shift the crafted item's cost waits")
    hoverItem(P, POTION)
    P.expect(not rowStarting(P, "Cost to make"), "no cost to make without Shift", P.tooltip())
    P.expect(rowStarting(P, "Hold Shift"), "the hint names Shift", P.tooltip())

    P.step("Shift shows the cost to make, who knows the recipe and the profit")
    hoverItem(P, POTION, true)
    local cost = rowStarting(P, "Cost to make")
    P.expect(cost, "a Cost to make row shows with Shift", P.tooltip())
    P.expect(cost and cost:find("Alchemy", 1, true) and cost:find("known by " .. myName, 1, true), "it names the profession and who knows the recipe", cost)
    local profit = rowStarting(P, "Profit if made and sold")
    P.expect(profit and profit:find("net", 1, true), "a profit row says it is net of the cut", profit)
    local craft = A.Tooltip.CraftFor(P.db(), POTION)
    P.expect(craft and craft.cost, "the recipe has a cost")
    P.expect(cost and craft and cost:find(P.Ids.plain(A.Util.CoinsShort(craft.cost)), 1, true), "the cost is what the materials cost", cost)
    local want = craft and craft.profit and P.Ids.plain(A.Util.CoinsShort(math.abs(craft.profit))) or "?"
    P.expect(profit and profit:find((craft and craft.profit and craft.profit < 0) and "-" or "+", 1, true) and profit:find(want, 1, true), "the profit is the market value after the AH cut less the cost", profit)

    P.step("every item says how many are listed at the AH and how old that price is")
    for _, id in ipairs({ POTION, LINEN }) do
      hoverItem(P, id, true)
      local low = rowStarting(P, "AH lowest")
      P.expect(low and low:find("%d+ listed") and low:find("2d ago", 1, true), C_Item.GetItemNameByID(id) .. ": the AH lowest row has the units listed and the price's age", low or P.tooltip())
    end

    P.step("the vendor price shows once the game's own Sell Price line is hidden")
    hoverItem(P, LINEN, true)
    P.expect(not rowStarting(P, "Vendor"), "the game's own line says the vendor price: no second row", P.tooltip())
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.tooltips)
    local hide = P.find({ text = "Hide the vendor sell price line", within = page.scroll })
    P.expect(hide, "Settings > Tooltips has the hide check")
    if hide then P.click(hide.f) end
    hoverItem(P, LINEN, true)
    local vendor = rowStarting(P, "Vendor")
    local unit = A.History.VendorPrice(LINEN)
    P.expect(vendor and unit and unit > 0 and vendor:find(P.Ids.plain(A.Util.CoinsShort(unit)), 1, true), "a single item shows its vendor price", vendor or P.tooltip())

    P.step("each line has its own setting")
    P.expect(page.tipLines.marketLowest and page.tipLines.craftCost and page.tipLines.vendorPrice, "the page has a button for each of the three lines")
    local function setOff(key)
      local b = page.tipLines[key]
      reach(P, page, b)
      for _ = 1, 5 do
        if A.Tooltip.Config().lines[key] == "off" then break end
        P.click(b)
      end
      P.eq(A.Tooltip.Config().lines[key], "off", key .. " goes Off")
    end
    setOff("marketLowest")
    hoverItem(P, POTION, true)
    P.expect(not rowStarting(P, "AH lowest"), "the AH lowest row is gone", P.tooltip())
    P.expect(rowStarting(P, "Cost to make"), "the cost to make stays", P.tooltip())
    setOff("craftCost")
    hoverItem(P, POTION, true)
    P.expect(not rowStarting(P, "Cost to make") and not rowStarting(P, "Profit if made"), "the cost to make and its profit go", P.tooltip())
    P.expect(rowStarting(P, "Vendor"), "the vendor row stays", P.tooltip())
    setOff("vendorPrice")
    hoverItem(P, POTION, true)
    P.expect(not rowStarting(P, "Vendor") and not rowStarting(P, "AH net"), "the vendor price goes", P.tooltip())
  end,
}

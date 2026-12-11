local POTION, BOLT = 13446, 4339
local MADE = 3 -- units one craft makes

-- The profession window as the game draws it: lightweight playground leaves it out. Its crafted item icon calls the
-- tooltip's fill from its own OnUpdate every frame while it is the tooltip's owner, after the tooltip's own OnUpdate
-- (TradeSkillItem_OnEnter), and Auctionator's post call puts the price of what one craft makes first.
local function professionWindow(P)
  local PG, A = P.PG, P.A
  local post
  local win = { recipe = POTION }
  local processor, enums = TooltipDataProcessor, Enum
  TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
  Enum = { TooltipDataType = { Item = 0 } }
  A.Tooltip.Install()
  TooltipDataProcessor, Enum = processor, enums
  local tip = GameTooltip
  tip.IsForbidden = function() return false end
  tip:SetScript("OnUpdate", function() end) -- the tooltip's own OnUpdate, which the add-on's hook follows
  local frame = CreateFrame("Frame", nil, UIParent)
  frame:SetFrameStrata("DIALOG"); frame:SetSize(300, 200); frame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
  win.frame = frame
  win.icon = CreateFrame("Button", nil, frame)
  win.icon:SetSize(40, 40); win.icon:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -20)
  win.icon:EnableMouse(true)
  local function fill(self)
    local id = win.recipe
    local link = select(2, C_Item.GetItemInfo(id))
    PG.fire(tip, "OnTooltipCleared")
    tip:SetOwner(self, "ANCHOR_RIGHT")
    tip:SetHyperlink(link)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), link end
    tip:AddDoubleLine("Auction value", A.Util.CoinsShort((A.Market.ValueOf(tostring(id)).value or 0) * MADE))
    post(tip, { id = id, hyperlink = link })
    tip:Show()
  end
  win.icon:SetScript("OnEnter", fill)
  win.icon:SetScript("OnLeave", function() tip:Hide() end)
  win.icon:SetScript("OnUpdate", function(self) if tip:IsShown() and tip:GetOwner() == self then fill(self) end end)
  win.rows = {}
  for i, id in ipairs({ POTION, BOLT }) do
    local row = CreateFrame("Button", nil, frame)
    row:SetSize(200, 20); row:SetPoint("TOPLEFT", frame, "TOPLEFT", 20, -80 - (i - 1) * 24)
    row:EnableMouse(true)
    local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    fs:SetPoint("LEFT", row, "LEFT", 0, 0)
    fs:SetText(C_Item.GetItemNameByID(id))
    row:SetScript("OnClick", function() win.recipe = id end)
    win.rows[id] = row
  end
  frame:Show()
  return win
end

-- The tooltip's lines as the player reads them, the right side of a double line after the left.
local function lines(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end

local function count(P, text)
  local n = 0
  for _, l in ipairs(lines(P)) do if l:find(text, 1, true) then n = n + 1 end end
  return n
end

local function unitValue(P, id)
  local v = P.A.Market.ValueOf(tostring(id))
  return v and v.value
end

-- What the block shows for the item, once, per unit, with the Auction line before it: asserts on the tooltip now.
local function blockIsThere(P, id, what)
  local tip = P.tooltip() or ""
  local value = unitValue(P, id)
  P.expect(value, what .. ": the item has a market value to show")
  P.eq(count(P, "Ledger"), 1, what .. ": the Ledger block is on the tooltip once")
  P.eq(count(P, "Market value"), 1, what .. ": the market value shows once")
  P.eq(count(P, "/day"), 1, what .. ": the daily volume shows once")
  P.eq(count(P, "Sell chance"), 1, what .. ": the sell chance shows once")
  if value then
    local unit = P.Ids.plain("Market value " .. P.A.Util.CoinsShort(value))
    local crafted = P.Ids.plain("Market value " .. P.A.Util.CoinsShort(value * MADE))
    P.expect(tip:find(unit, 1, true), what .. ": the market value is the price of one unit", tip)
    P.expect(not tip:find(crafted, 1, true), what .. ": the market value is not multiplied by what one craft makes", tip)
  end
  P.expect(count(P, "Auction value") == 1, what .. ": Auctionator's price for the whole craft stays on the tooltip", tip)
  local ledgerAt, auctionAt
  for i, l in ipairs(lines(P)) do
    if l:find("Ledger", 1, true) and not ledgerAt then ledgerAt = i end
    if l:find("Auction value", 1, true) then auctionAt = i end
  end
  P.expect(ledgerAt and auctionAt and ledgerAt > auctionAt, what .. ": the Ledger block comes after Auctionator's line", tip)
end

return {
  {
    name = "profession-tooltip",
    title = "The Ledger block on the item a recipe makes, while the profession window redraws the tooltip every frame",
    covers = { "fal-376-tooltip-refresh-block" },
    features = { "Selling" },
    boot = { pro = true },
    run = function(P)
      local PG = P.PG
      local win
      P.step("open the profession window and hover the crafted item")
      P.game("the game opens the profession window, whose crafted item icon redraws its tooltip every frame", function() win = professionWindow(P) end)
      P.hover(win.icon)
      P.wait(1)
      P.see("Major Healing Potion", "the tooltip names the crafted item")
      blockIsThere(P, POTION, "after the first frames")
      P.expect(count(P, "Hold Shift for more") == 1, "without Shift the block says how to see more", P.tooltip())
      P.expect(count(P, "Post near") == 0, "the Shift lines wait for Shift", P.tooltip())
      P.look("profession tooltip", { GameTooltip })

      P.step("keep hovering while many frames pass")
      P.wait(10)
      blockIsThere(P, POTION, "after many frames")
      P.eq(count(P, "Last sold"), 1, "Last sold shows once after many frames")

      P.step("hold Shift over the crafted item")
      P.press("hold Shift", PG.setMods, true, false, false)
      P.wait(1)
      blockIsThere(P, POTION, "with Shift held")
      P.expect(count(P, "Post near") == 1, "the Post near line shows while Shift is held", P.tooltip())
      P.expect(count(P, "Owned") == 1, "the Owned line shows while Shift is held", P.tooltip())
      P.expect(count(P, "Hold Shift for more") == 0, "the hint to hold Shift goes while Shift is held", P.tooltip())
      P.look("profession tooltip with Shift", { GameTooltip })
      P.wait(10)
      blockIsThere(P, POTION, "with Shift held for many frames")
      P.eq(count(P, "Post near"), 1, "the Shift lines show once after many frames")

      P.step("release Shift")
      P.press("release Shift", PG.setMods, false, false, false)
      P.wait(1)
      blockIsThere(P, POTION, "after Shift is released")
      P.expect(count(P, "Post near") == 0, "the Shift lines go with Shift", P.tooltip())

      P.step("pick another recipe and hover what it makes")
      P.unhover()
      P.expect(P.tooltip() == nil, "the tooltip goes when the mouse leaves the icon")
      P.click(win.rows[BOLT])
      P.hover(win.icon)
      P.wait(1)
      P.see("Bolt of Mageweave", "the tooltip names the other recipe's item")
      P.expect(count(P, "Major Healing Potion") == 0, "the first item's tooltip is gone", P.tooltip())
      blockIsThere(P, BOLT, "for the second recipe")
      P.wait(10)
      blockIsThere(P, BOLT, "for the second recipe after many frames")
      P.unhover()
    end,
  },
}

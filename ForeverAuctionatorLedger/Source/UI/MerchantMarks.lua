-- Merchant window marks (FAL-698): while a merchant's window is open and the Vendor module is on, each item worth buying
-- to resell on the AH at any profit (MerchantItems.Advice: Plan's merchant rule, sized by the AH's sales) carries a coin
-- on its button, and its tooltip says why: the merchant's price, the AH value after the cut, the profit a unit and as a
-- percent, how many are worth buying, the expected profit of those and the AH's sales a day. Advice only: nothing here
-- buys. The advice is read on MERCHANT_SHOW and MERCHANT_UPDATE (a purchase, a stock change). The game's
-- frames are hooked once each, the first time the window opens with Vendor on: MerchantFrame_UpdateMerchantInfo (a page
-- drawn) and MerchantFrame_UpdateBuybackInfo (the buyback tab: no marks), GameTooltip's SetMerchantItem (an item
-- hovered) and RefreshData (a modifier key re-fills the tooltip). Every hook runs under pcall.
local A = FAL
local L = A.L
local MM = {}
A.MerchantMarks = MM

MM.ICON = "Interface\\MoneyFrame\\UI-GoldIcon"
MM.ICON_SIZE = 14
MM.PAGE = 12 -- item buttons looked for when the client has no MERCHANT_ITEMS_PER_PAGE

local advice, bySlot = {}, {} -- the open merchant's: [itemID] = MerchantItems.Advice entry; [slot] = itemID
local hooked = {}
local tipSlot -- the merchant slot GameTooltip shows, while it does

local function on() return A.DB.ready and A.Modules.On("vendor") end

local function guarded(fn)
  return function(...)
    local ok, err = pcall(fn, ...)
    if not ok then A.LogError("merchant marks", err) end
  end
end

-- The advice of a merchant slot: the MerchantItems.Advice entry of its item, nil when it is not worth buying.
function MM.At(slot)
  local id = bySlot[slot]
  return id and advice[id] or nil
end

-- "+4c (+90%)": the profit of one unit (its AH net less the merchant's price), and as a percent of that price.
function MM.ProfitText(a)
  return L["%s (%s)"]:format(A.Util.SignedMoney(A.Util.Round(a.profit)), string.format("%+.0f%%", a.profit / a.unitPrice * 100))
end
-- "400 (80 purchases)" for a pack, "400" for single units.
function MM.QtyText(a)
  return a.stack > 1 and L["%d (%d purchases)"]:format(a.qty, math.ceil(a.qty / a.stack)) or tostring(a.qty)
end
-- Units a day, one decimal under 10.
function MM.UnitsText(v)
  v = v or 0
  return v < 10 and string.format("%.1f", v) or tostring(math.floor(v + 0.5))
end

local function mark(btn, show)
  local t = btn.falMerchantMark
  if not show then
    if t then t:Hide() end
    return
  end
  if not t then
    if type(btn.CreateTexture) ~= "function" then return end
    t = btn:CreateTexture(nil, "OVERLAY")
    t:SetTexture(MM.ICON)
    t:SetSize(MM.ICON_SIZE, MM.ICON_SIZE)
    t:SetPoint("TOPLEFT", btn, "TOPLEFT", -2, 2)
    btn.falMerchantMark = t
  end
  t:Show()
end

-- Marks the item buttons of the page shown: a button's ID is its merchant slot. The buyback tab and Vendor off show none.
function MM.Draw()
  local buyback = MerchantFrame and MerchantFrame.selectedTab ~= nil and MerchantFrame.selectedTab ~= 1
  local live = on() and not buyback
  for i = 1, tonumber(MERCHANT_ITEMS_PER_PAGE) or MM.PAGE do
    local b = _G["MerchantItem" .. i .. "ItemButton"]
    if b then mark(b, live and b:IsShown() and MM.At(b:GetID()) ~= nil) end
  end
end

-- Does the tooltip show a line with this text (its left column)?
local function hasLine(tt, text)
  local name = tt.GetName and tt:GetName()
  if type(name) ~= "string" then return false end
  for i = 1, tt:NumLines() do
    local fs = _G[name .. "TextLeft" .. i]
    if fs and fs.GetText and fs:GetText() == text then return true end
  end
  return false
end

-- The resale lines of a MerchantItems.Advice or Resale entry, in the Tip style (tip: Skin.TipOn's), shared by the coins'
-- tooltip and Goblinomics' Vendor to AH rows (FAL-702). recorded: the stock is the one seen at the last visit.
function MM.TipLines(tip, a, recorded)
  local U = A.Util
  tip:Money(L["Merchant price"], U.Round(a.unitPrice))
  tip:Money(L["AH net after the cut and deposit"], U.Round(a.sellNet))
  tip:Data(L["Profit per unit"], MM.ProfitText(a), "green")
  tip:Data(L["Worth buying"], MM.QtyText(a))
  tip:Money(L["Total profit"], U.Round(a.profit * a.qty), true)
  tip:Data(L["AH sales"], L["%s a day"]:format(MM.UnitsText(a.demand)))
  if a.stock then tip:Data(recorded and L["Stock at the last visit"] or L["In stock"], tostring(a.stock * a.stack)) end
  tip:Foot(L["AH net: the lower of the safe price and today's lowest, less the AH cut and one deposit. Worth buying: what the AH sells in your Plan horizon, less what you hold and list."])
end

-- The lines of a marked item under its tooltip; none for an item not worth buying.
function MM.AddTip(tt, slot)
  local a = on() and MM.At(slot)
  if not a then return end
  local heading = L["Worth buying to resell on the AH"]
  if hasLine(tt, heading) then return end
  local tip = A.UI.Skin.TipOn(tt)
  tip:Heading(heading)
  MM.TipLines(tip, a)
  tt:Show()
end

local function hook(owner, name, key, fn)
  if hooked[key] or type(owner) ~= "table" or type(owner[name]) ~= "function" then return end
  if pcall(hooksecurefunc, owner, name, guarded(fn)) then hooked[key] = true end
end

-- Hooks what exists of the game's merchant frame and tooltip, each once.
local function install()
  if type(hooksecurefunc) ~= "function" then return end
  hook(_G, "MerchantFrame_UpdateMerchantInfo", "info", MM.Draw)
  hook(_G, "MerchantFrame_UpdateBuybackInfo", "buyback", MM.Draw)
  local gt = GameTooltip
  if not gt then return end
  hook(gt, "SetMerchantItem", "tip", function(tt, slot) tipSlot = slot; MM.AddTip(tt, slot) end)
  hook(gt, "RefreshData", "refresh", function(tt) if tipSlot then MM.AddTip(tt, tipSlot) end end)
  hook(gt, "SetOwner", "owner", function() tipSlot = nil end)
  if not hooked.hide and gt.HookScript and pcall(gt.HookScript, gt, "OnHide", function() tipSlot = nil end) then hooked.hide = true end
end

-- Reads the open window's advice again and redraws the marks.
function MM.Refresh()
  advice, bySlot = {}, {}
  if on() then
    local wares = A.Merchant.Wares()
    for _, w in ipairs(wares) do bySlot[w.slot] = w.itemID end
    advice = A.MerchantItems.Advice(A.DB.Get(), time(), wares)
    install()
  end
  MM.Draw()
end

A.Events.Register("MERCHANT_SHOW", guarded(MM.Refresh))
A.Events.Register("MERCHANT_UPDATE", guarded(MM.Refresh))
A.Events.Register("MERCHANT_CLOSED", function() advice, bySlot, tipSlot = {}, {}, nil end)

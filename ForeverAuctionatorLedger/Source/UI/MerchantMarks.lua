-- Merchant window marks (FAL-698): while a merchant's window is open and the Vendor module is on, each item worth buying
-- to resell on the AH (MerchantItems.Advice: Plan's merchant rule) carries a coin on its button, and its tooltip says
-- why: the merchant's price, the AH value after the cut, the profit a unit and how many are worth buying. Advice only:
-- nothing here buys. The advice is read on MERCHANT_SHOW and MERCHANT_UPDATE (a purchase, a stock change). The game's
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

-- The lines of a marked item under its tooltip; none for an item not worth buying.
function MM.AddTip(tt, slot)
  local a = on() and MM.At(slot)
  if not a then return end
  local heading = L["Worth buying to resell on the AH"]
  if hasLine(tt, heading) then return end
  local U = A.Util
  local tip = A.UI.Skin.TipOn(tt)
  tip:Heading(heading)
  tip:Money(L["Merchant price"], U.Round(a.unitPrice))
  tip:Money(L["AH value after the cut"], U.Round(a.sellNet))
  tip:Money(L["Profit per unit"], U.Round(a.sellNet - a.unitPrice), true)
  tip:Data(L["Worth buying"], a.stack > 1 and L["%d (%d purchases)"]:format(a.qty, a.qty / a.stack) or tostring(a.qty))
  if a.stock then tip:Data(L["In stock"], tostring(a.stock * a.stack)) end
  tip:Foot(L["AH value: the lower of the safe price and today's lowest. How many: while the next one still sells at a profit, as in Plan."])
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

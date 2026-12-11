-- Shopping list window (FAL-321): a small movable window with the items on the Ledger's shopping list (Ledger/Shopping.lua,
-- mirrored to the Auctionator list "Ledger Shopping"). Opens from the minimap button's right-click menu, the Shopping list button at the right end of the nav row (both modes) and /fal shopping;
-- adding an item from the item menu never opens it. Each row: click = search the item on the Auction House (a chat line
-- says so when it is closed, no other window opens), right-click = the shared item menu, x = take it off. Clear empties the
-- list after a confirmation. The mouse wheel scrolls a list longer than the window. Nothing here buys or posts.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local Sh = A.Shopping

local W, TOP, ROWS, ROW_H = 320, 26, 10, 22
local HINT_H, FOOT_H = 60, 28
local win
local failed
local offset = 0 -- the first row shown, when the list is longer than ROWS

StaticPopupDialogs["AHLEDGER_CLEAR_SHOPPING"] = {
  text = L["Take every item off the shopping list? The Auctionator list \"%s\" is deleted with it."],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  OnAccept = function() Sh.Clear(A.DB.Get()) end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function paint()
  if not (win and win:IsShown() and A.DB.ready) then return end
  local items = Sh.Items(A.DB.Get())
  local n = #items
  offset = math.max(0, math.min(offset, n - ROWS))
  for i = 1, ROWS do
    local row, e = win.rows[i], items[offset + i]
    if e then
      row.e = e
      row.icon:Set(e.itemID, e.name)
      row.name:SetText(S.ItemName(e.name, e.itemID))
      row:Show()
    else
      row.e = nil
      row:Hide()
    end
  end
  win.empty:SetShown(n == 0)
  win.hint:SetShown(n > 0)
  local below = n - offset - ROWS
  win.more:SetText(below > 0 and L["+%d more"]:format(below) or "")
  if win.clear.SetEnabled then win.clear:SetEnabled(n > 0) end
end

local function savePosition(f)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then UI.Settings().shoppingPos = { point = point, relPoint = relPoint, x = x, y = y } end
end

local function place(f)
  local p = UI.Settings().shoppingPos
  f:ClearAllPoints()
  if type(p) == "table" and p.point then f:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 80) end
end

local function rowTip(self)
  local e = self.e
  if not (e and GameTooltip) then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(e.name, 1, 1, 1)
  GameTooltip:AddLine(UI.AHOpen() and L["Click: search the Auction House"] or L["Click: search the Auction House (closed now)"], 0.7, 0.7, 0.7)
  GameTooltip:AddLine(L["Right-click: the item menu"], 0.7, 0.7, 0.7)
  GameTooltip:Show()
end

local function build()
  local f = UI.MailPanel(L["Shopping list"], TOP)
  f:SetWidth(W)
  f:SetHeight(TOP + 10 + ROWS * ROW_H + 18 + HINT_H + FOOT_H + 16)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition(self) end)
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, delta) offset = math.max(0, offset - delta); paint() end)
  f:SetScript("OnShow", paint)
  f:Hide()
  local inset = f.Inset or f

  f.rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Button", nil, inset)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8 - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = r:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    r.icon = S.Icon(r, 18)
    r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.remove = S.Button(r, "x", 24, 20, function() if r.e then Sh.Remove(A.DB.Get(), r.e.itemID) end end)
    r.remove:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.name = S.Text(r, S.FONT_SMALL, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.remove, "LEFT", -4, 0)
    r:SetScript("OnClick", function(self, button)
      local e = self.e
      if not e then return end
      if button == "RightButton" then
        if GameTooltip then GameTooltip:Hide() end
        return UI.OpenItemMenu(self, e.itemID, e.name)
      end
      UI.SearchOnAH(e.name)
    end)
    r:SetScript("OnEnter", rowTip)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    r:Hide()
    f.rows[i] = r
  end

  f.more = S.Text(inset, S.FONT_SMALL, "LEFT", C.muted)
  f.more:SetPoint("TOPLEFT", inset, "TOPLEFT", 12, -8 - ROWS * ROW_H - 2)
  f.empty = S.Text(inset, S.FONT_SMALL, "CENTER", C.muted)
  f.empty:SetWordWrap(true)
  f.empty:SetPoint("TOPLEFT", inset, "TOPLEFT", 14, -28)
  f.empty:SetPoint("RIGHT", inset, "RIGHT", -14, 0)
  f.empty:SetText(L["Nothing on the shopping list. Right-click an item anywhere in the Ledger and pick Add to shopping list."])
  f.hint = S.Text(inset, S.FONT_SMALL, "LEFT", C.muted)
  f.hint:SetWordWrap(true)
  f.hint:SetJustifyV("TOP")
  f.hint:SetHeight(HINT_H)
  f.hint:SetPoint("TOPLEFT", inset, "TOPLEFT", 12, -8 - ROWS * ROW_H - 18)
  f.hint:SetPoint("RIGHT", inset, "RIGHT", -12, 0)
  f.hint:SetText(L["Click an item to search it on the Auction House. The same list is on Auctionator's Shopping tab as \"%s\"."]:format(Sh.LIST_NAME))
  f.clear = S.Button(inset, L["Clear"], 90, 22, function()
    if StaticPopup_Show then StaticPopup_Show("AHLEDGER_CLEAR_SHOPPING", Sh.LIST_NAME) end
  end)
  f.clear:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -10, 8)
  return f
end

local function ensure()
  if win then return true end
  if failed then return false end
  local ok, res = pcall(build)
  if not ok then
    failed = true
    UI.LogOnce("shoppinglist", "could not build the Shopping list window: " .. tostring(res))
    return false
  end
  win = res
  return true
end

function UI.OpenShopping()
  if not A.Modules.On("shopping") then A.Modules.Tell("shopping"); return false end
  if not ensure() then return false end
  win:SetFrameStrata("DIALOG")
  win:SetScale(A.Settings.Scale(UI.Settings()))
  place(win)
  win:Show()
  paint()
  return true
end

function UI.CloseShopping()
  if win then win:Hide() end
end

function UI.ShoppingFrame() return win end

A.OnReady(function()
  A.Data.Subscribe(paint)
end)
A.Modules.Subscribe(function(key)
  if (key == nil or key == "shopping") and win and not A.Modules.On("shopping") then win:Hide() end
end)

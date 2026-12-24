-- Shopping list window (FAL-321, FAL-373): a small movable window with the items on the Ledger's shopping list (Ledger/Shopping.lua,
-- saved in AHLEDGER_DB.shopping; nothing is written to Auctionator's lists). Opens from the minimap button's right-click menu,
-- the Shopping list button at the right end of the nav row (both modes) and /fal shopping; adding an item from the item menu
-- never opens it. Each row: the item, a quantity box (1 to 9999, saved with the entry), the unit price (Auctionator's AH price,
-- History.HomePriceOf), the total (unit x quantity) and an x. A price Auctionator does not have shows a dash. Click on the row
-- = search the item on the Auction House (a chat line says so when it is closed, no other window opens), right-click = the
-- shared item menu, x = take it off. The footer shows the list total (the known row totals), Clear (after a confirmation) and
-- Search on AH: Auctionator's temporary search with every entry and its quantity (History.SearchAdvanced), only while the AH
-- is open and only on the player's press. The mouse wheel scrolls a list longer than the window. Nothing here buys or posts.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local Sh = A.Shopping

local TOP, ROWS, ROW_H = 26, 10, 26
local FOOT_H = 28
local ICON_W, NAME_MIN, QTY_W, X_W, GAP = 18, 120, 46, 24, 6
local MARGIN = 8 -- the rows' margin inside the inset
local win
local failed
local painting
local relayout -- set below: the widths follow the text size and what the rows show
local offset = 0 -- the first row shown, when the list is longer than ROWS

StaticPopupDialogs["FAL_CLEAR_SHOPPING"] = {
  text = L["Take every item off the Ledger Shopping List?"],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  OnAccept = function() Sh.Clear(A.DB.Get()) end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- Auctionator's AH price for one unit of the item, nil when it has none.
local function unitPrice(itemID)
  local H = A.History
  if not (H and H.HomePriceOf) then return nil end
  local ok, p = pcall(H.HomePriceOf, itemID)
  return ok and type(p) == "number" and p > 0 and p or nil
end

local function dash() return S.Color("-", "muted") end

local function paint()
  if not (win and win:IsShown() and A.DB.ready) then return end
  painting = true
  local items = Sh.Items(A.DB.Get())
  local n = #items
  offset = math.max(0, math.min(offset, n - ROWS))
  for i = 1, ROWS do
    local row, e = win.rows[i], items[offset + i]
    if e then
      row.e = e
      row.icon:Set(e.itemID, e.name)
      row.name:SetText(S.ItemName(e.name, e.itemID))
      local qty = Sh.Qty(e)
      if not row.qty.edit:HasFocus() then row.qty:SetText(tostring(qty)) end
      local unit = unitPrice(e.itemID)
      row.unit:SetText(unit and S.Money(unit) or dash())
      row.total:SetText(unit and S.Money(unit * qty) or dash())
      row:Show()
    else
      row.e = nil
      row:Hide()
    end
  end
  local sum, known = 0, false
  for _, e in ipairs(items) do
    local unit = unitPrice(e.itemID)
    if unit then sum = sum + unit * Sh.Qty(e); known = true end
  end
  win.empty:SetShown(n == 0)
  win.total:SetText(n > 0 and L["Total: %s"]:format(known and S.Money(sum) or dash()) or "")
  local below = n - offset - ROWS
  win.more:SetText(below > 0 and L["+%d more"]:format(below) or "")
  if win.clear.SetEnabled then win.clear:SetEnabled(n > 0) end
  local open = UI.AHOpen()
  win.search:SetLabel(L["Search on AH"])
  if win.search.SetEnabled then win.search:SetEnabled(n > 0 and open) end
  painting = false
  relayout()
end

-- Search on AH: Auctionator's temporary search with every entry that has a loaded name, each with its quantity.
function UI.SearchShoppingList()
  if not UI.AHOpen() then return A.Print(L["can't search the AH: %s"]:format(L["AH closed"])) end
  local terms, skipped = Sh.Terms(A.DB.Get())
  if #terms == 0 then return A.Print(L["item name not loaded"]) end
  local ok, why = A.History.SearchAdvanced(terms)
  if not ok then return A.Print(L["can't search the AH: %s"]:format(tostring(why))) end
  if skipped > 0 then A.Print(L["%d skipped: item names not loaded yet"]:format(skipped)) end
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
  if not e then return end
  local tip = S.Tip(self, "ANCHOR_RIGHT")
  if not tip then return end
  tip:Title(e.name)
  tip:Hint("click", UI.AHOpen() and L["search the AH"] or L["search the AH (closed now)"])
  tip:Hint("right", L["open the item menu"])
  tip:Show()
end

-- Column and window widths follow the text size: the money columns hold the widest unit price (9,999,999g) and total
-- (99,999,999g), the window holds the row (name at least NAME_MIN) and the footer.
function relayout()
  if not win then return end
  local probe = win.probe
  local function widthOf(copper)
    probe:SetText(S.Money(copper))
    return math.ceil((probe.GetUnboundedStringWidth and probe:GetUnboundedStringWidth() or probe:GetStringWidth()) or 0) + 6
  end
  local unitW, totalW = math.max(56, widthOf(99999990000)), math.max(56, widthOf(999999990000)) -- 9,999,999g and 99,999,999g
  local qp = win.qtyProbe
  qp:SetText("9999")
  local qw = math.max(QTY_W, math.ceil((qp.GetUnboundedStringWidth and qp:GetUnboundedStringWidth() or qp:GetStringWidth()) or 0) + 30)
  for _, r in ipairs(win.rows) do
    r.unit:SetWidth(unitW)
    r.total:SetWidth(totalW)
    r.qty:SetWidth(qw)
  end
  local row = 2 * MARGIN + 2 + ICON_W + GAP + NAME_MIN + 3 * GAP + qw + unitW + totalW + X_W + GAP
  local tw = win.total.GetUnboundedStringWidth and win.total:GetUnboundedStringWidth() or win.total:GetStringWidth() or 0
  win.total:SetWidth(math.ceil(tw) + 2)
  local foot = 2 * MARGIN + 4 + math.ceil(tw) + win.search:GetWidth() + GAP + win.clear:GetWidth() + 2 * GAP
  win:SetWidth(math.max(row, foot) + 12)
end

local function build()
  local f = UI.MailPanel(L["Ledger Shopping List"], TOP)
  f:SetWidth(420)
  f:SetHeight(TOP + 10 + ROWS * ROW_H + 18 + FOOT_H + 16)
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
  f.probe = S.Text(inset, S.FONT_SMALL, "LEFT")
  f.probe:Hide()
  f.qtyProbe = S.Text(inset, S.FONT, "LEFT") -- the quantity box's own font
  f.qtyProbe:Hide()

  f.rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Button", nil, inset)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", inset, "TOPLEFT", MARGIN, -MARGIN - (i - 1) * ROW_H)
    r:SetPoint("RIGHT", inset, "RIGHT", -MARGIN, 0)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = r:GetHighlightTexture()
    if hl then S.SetColor(hl, C.hi) end
    r.icon = S.Icon(r, ICON_W)
    r.icon:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.remove = S.Button(r, "x", X_W, nil, function() if r.e then Sh.Remove(A.DB.Get(), r.e.itemID) end end)
    r.remove:SetPoint("RIGHT", r, "RIGHT", 0, 0)
    r.total = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.total:SetPoint("RIGHT", r.remove, "LEFT", -GAP, 0)
    r.unit = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.unit:SetPoint("RIGHT", r.total, "LEFT", -GAP, 0)
    -- the quantity box: typing saves it (a click in it never searches); an empty or zero box is put back on leaving it
    r.qty = S.SearchBox(r, "1", function(text)
      local e, n = r.e, tonumber(text)
      if painting or not (e and n and n >= 1) then return end
      if Sh.Qty({ qty = n }) ~= Sh.Qty(e) then Sh.SetQty(A.DB.Get(), e.itemID, n) end
    end, 0.3)
    r.qty:SetWidth(QTY_W) -- wider with the text size, see relayout
    r.qty:EnableMouse(true)
    r.qty:SetPoint("RIGHT", r.unit, "LEFT", -GAP, 0)
    r.qty.edit:SetNumeric(true)
    r.qty.edit:SetMaxLetters(4)
    local function settle() if r.e then r.qty:SetText(tostring(Sh.Qty(r.e))) end end
    r.qty.edit:HookScript("OnEditFocusLost", function() settle(); paint() end)
    r.qty.edit:HookScript("OnEnterPressed", function(self) self:ClearFocus() end)
    r.name = S.Text(r, S.FONT_SMALL, "LEFT")
    r.name:SetPoint("LEFT", r.icon, "RIGHT", GAP, 0)
    r.name:SetPoint("RIGHT", r.qty, "LEFT", -GAP, 0)
    r:SetScript("OnClick", function(self, button)
      local e = self.e
      if not e then return end
      if button == "RightButton" then
        if GameTooltip then GameTooltip:Hide() end
        return UI.OpenItemMenu(self, e.itemID, e.name)
      end
      if UI.TakeItemClick(e.itemID) then return end -- an item box with focus takes it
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
  f.empty:SetText(L["Nothing on the Ledger Shopping List"])
  f.clear = S.Button(inset, L["Clear"], 90, nil, function()
    if StaticPopup_Show then StaticPopup_Show("FAL_CLEAR_SHOPPING") end
  end)
  f.clear:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -10, 8)
  f.search = S.FitWidth(S.Button(inset, L["Search on AH"], 110, nil, UI.SearchShoppingList), 110)
  f.search:SetPoint("RIGHT", f.clear, "LEFT", -GAP, 0)
  f.search:SetMotionScriptsWhileDisabled(true) -- the disabled button still says why
  f.search:HookScript("OnEnter", function(self)
    if self:IsEnabled() or UI.AHOpen() or not GameTooltip then return end
    S.Tip(self, "ANCHOR_TOP"):Title(self:GetText() or ""):Warn(L["Open the AH first"]):Show()
  end)
  f.search:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  f.total = S.Text(inset, S.FONT_SMALL, "LEFT")
  f.total:SetPoint("LEFT", inset, "BOTTOMLEFT", 12, 19)
  return f
end

local function ensure()
  if win then return true end
  if failed then return false end
  local ok, res = pcall(build)
  if not ok then
    failed = true
    UI.LogOnce("shoppinglist", "could not build the Ledger Shopping List window: " .. tostring(res))
    return false
  end
  win = res
  S.OnTextSize(paint)
  relayout()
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
-- Search on AH follows the Auction House opening and closing (a frame later, once its frame has shown or hidden).
for _, ev in ipairs({ "AUCTION_HOUSE_SHOW", "AUCTION_HOUSE_CLOSED" }) do
  A.Events.Register(ev, function()
    if C_Timer and C_Timer.After then C_Timer.After(0, paint) else paint() end
  end)
end
A.Modules.Subscribe(function(key)
  if (key == nil or key == "shopping") and win and not A.Modules.On("shopping") then win:Hide() end
end)

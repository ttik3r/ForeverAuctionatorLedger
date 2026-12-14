-- Sold, won and undercut cards (FAL-297; the cards come from Recorder/Alerts.lua): the item's icon, a coloured title
-- with the item and its count, and one line under it, in the Ledger skin. Cards stack down from one spot, the newest
-- last, at most AC.MAX. Each fades after AC.SHOW seconds unless the mouse is over it; a click or right-click closes
-- it. The stack holds still while the mouse is over a card, so a card never slides away from the cursor; it closes
-- its gaps once the mouse leaves. A drag moves the whole stack and saves the spot (settings.alertPos).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local AC = {}
UI.AlertCard = AC

AC.SHOW = 8
AC.MAX = 5
AC.W = 400 -- the widest a card gets; narrower when its text is
local PAD, GAP, STACK, LINE_GAP = 8, 8, 4, 3
local FADE, DRAG_PX = 0.2, 4
local TITLE = { sold = { L["Sold:"], "green" }, won = { L["Won:"], "gold" }, undercut = { L["Undercut:"], "red" } }

local anchor
local shown = {} -- the cards on screen, top first
local pool = {}
local gaps -- a card closed while the mouse was over another: the stack closes up once the mouse leaves

local function settings() return UI.Settings() end

local function place()
  anchor:ClearAllPoints()
  local p = settings().alertPos
  if p and p.x and p.y then anchor:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p.x, p.y)
  else anchor:SetPoint("TOP", UIParent, "TOP", 0, -190) end
end

local function savePos()
  local l, t, top = anchor:GetLeft(), anchor:GetTop(), UIParent:GetTop()
  if not (l and t and top) then return end
  settings().alertPos = { x = math.floor(l + 0.5), y = math.floor(t - top + 0.5) }
  place()
end

function AC.ResetPosition()
  settings().alertPos = nil
  if anchor then place() end
end

local function restack()
  local y = 0
  for _, f in ipairs(shown) do
    f:ClearAllPoints()
    f:SetPoint("TOP", anchor, "TOP", 0, -y)
    y = y + f:GetHeight() + STACK
  end
end

local function hovered()
  for _, f in ipairs(shown) do if f:IsMouseOver() then return true end end
  return false
end

local function settle()
  if hovered() then gaps = true else gaps = nil; restack() end
end

local function sw(fs) return math.ceil(fs:GetUnboundedStringWidth()) + 2 end

-- Size the card to its text: one title line (cut when too long), the detail wrapped at the widest, the icon as tall
-- as both lines.
local function layout(f)
  local th = math.ceil(select(2, f.title:GetFont()) or 12) + 2
  local lh = math.ceil(select(2, f.detail:GetFont()) or 10) + 2
  local icon = th + LINE_GAP + lh
  local room = AC.W - 2 * PAD - icon - GAP
  local tw = math.min(room, math.max(sw(f.title), sw(f.detail)))
  f.icon:SetSize(icon, icon)
  f.icon:ClearAllPoints(); f.icon:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -PAD)
  f.title:ClearAllPoints(); f.title:SetPoint("TOPLEFT", f.icon, "TOPRIGHT", GAP, 0)
  f.title:SetSize(tw, th)
  f.detail:ClearAllPoints(); f.detail:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -LINE_GAP)
  f.detail:SetWidth(tw) -- placed, then measured: a string measured without a place reads as one line
  local dh = math.max(lh, math.ceil(f.detail:GetStringHeight()))
  f.detail:SetHeight(dh)
  f:SetSize(PAD + icon + GAP + tw + PAD, PAD + math.max(icon, th + LINE_GAP + dh) + PAD)
end

local function remove(f)
  for i, g in ipairs(shown) do
    if g == f then table.remove(shown, i); break end
  end
  f.card = nil
  pool[#pool + 1] = f
  settle()
end

function AC.Close(f)
  f:Hide()
  if f.card then remove(f) end
end

local function onUpdate(self, el)
  if gaps and not hovered() then gaps = nil; restack() end
  if self.alphaIn and self.alphaIn < 1 then
    self.alphaIn = math.min(1, self.alphaIn + el / FADE)
    self:SetAlpha(self.alphaIn)
  end
  if self.fading then
    self.fading = self.fading - el / FADE
    if self.fading <= 0 then self.fading = nil; AC.Close(self); return end
    self:SetAlpha(self.fading)
  elseif not self:IsMouseOver() then
    self.left = self.left - el
    if self.left <= 0 then self.fading = 1 end
  end
end

local function build()
  local f = CreateFrame("Frame", nil, anchor)
  f:SetFrameStrata("DIALOG") -- above the Ledger window (HIGH), beside the mail summary
  f:SetToplevel(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f.panel = S.Panel(f, { bg = C.dialog, border = C.accent })
  f.panel:SetAllPoints(f)
  f.panel:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.title = S.Text(f, S.FONT, "LEFT", C.text)
  f.title:SetWordWrap(false)
  f.detail = S.Text(f, S.FONT_SMALL, "LEFT", C.muted)
  f.detail:SetWordWrap(true); f.detail:SetJustifyV("TOP")

  -- a press that moves the cursor less than DRAG_PX is a click and closes the card; more is a drag of the stack
  f:SetScript("OnMouseDown", function(self) self.downX, self.downY = GetCursorPosition() end)
  f:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then AC.Close(self); return end
    if button ~= "LeftButton" or not self.downX then return end
    local x, y = GetCursorPosition()
    local moved = math.max(math.abs(x - self.downX), math.abs(y - self.downY)) / self:GetEffectiveScale()
    self.downX = nil
    if moved < DRAG_PX then AC.Close(self) end
  end)
  f:SetScript("OnDragStart", function() anchor:StartMoving() end)
  f:SetScript("OnDragStop", function() anchor:StopMovingOrSizing(); savePos() end)
  f:SetScript("OnUpdate", onUpdate)
  -- a hidden UIParent (Alt-Z) hides the cards without closing them: IsShown stays true
  f:SetScript("OnHide", function(self) anchor:StopMovingOrSizing(); if self.card and not self:IsShown() then remove(self) end end)
  return f
end

-- "Sold: Silk Cloth x20": the kind in its colour, the item in its quality colour, the count dim.
function AC.Title(card)
  local t = TITLE[card.kind] or TITLE.sold
  local item = (card.itemID or card.link) and S.ItemName(card.name, card.itemID, card.link) or card.name
  local count = card.count and card.count > 1 and S.Color(" x" .. card.count, "muted") or ""
  return S.Color(t[1], t[2]) .. " " .. item .. count
end

function AC.Show(card)
  if not anchor then
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetSize(AC.W, 1)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true)
    place()
    S.OnTextSize(function()
      for _, f in ipairs(shown) do layout(f) end
      restack()
    end)
  end
  while #shown >= AC.MAX do AC.Close(shown[1]) end
  local still = hovered()
  local f = table.remove(pool) or build()
  f.card = card
  f.icon:SetTexture(card.icon or S.IconFor(card.link or card.itemID, card.name))
  f.title:SetText(AC.Title(card))
  f.detail:SetText(card.detail or "")
  f.left, f.fading, f.alphaIn = AC.SHOW, nil, 0
  f:SetAlpha(0)
  shown[#shown + 1] = f
  layout(f)
  if still then -- below the last card, the others stay where they are
    gaps = true
    local prev = shown[#shown - 1]
    f:ClearAllPoints()
    if prev then f:SetPoint("TOP", prev, "BOTTOM", 0, -STACK) else f:SetPoint("TOP", anchor, "TOP") end
  else
    restack()
  end
  f:Show()
  return f
end

function AC.Shown() return shown end

A.Alerts.Show = AC.Show

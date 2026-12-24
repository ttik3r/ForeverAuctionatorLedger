-- Sold, won, undercut and drop cards (AGB-297; the cards come from Recorder/Alerts.lua): the item's icon, a coloured title
-- with the item and its count, and one line under it, framed like the skin's title plaque (AGB-607). Cards stack down from one spot, the newest
-- last, at most AC.MAX. Each fades after AC.SHOW seconds unless the mouse is over it; a click or right-click closes
-- it. The stack holds still while the mouse is over a card, so a card never slides away from the cursor; it closes
-- its gaps once the mouse leaves. A drag moves the whole stack and saves the spot (settings.alertPos).
-- The anchor frame is the stack's own box, kept on the screen, so the cards sit flush at any edge or corner. Horizontally
-- the stack is centred on a line: every card is centred on it, so a wider or narrower card grows or shrinks the same
-- amount on both sides. The saved spot (settings.alertPos = { point = "TOP" | "BOTTOM", x, y }) is that line's offset
-- from the screen's centre (x) and the stack's offset from the nearer top or bottom edge (y); the stack stacks away from
-- that edge. Near a side edge a card too wide to stay centred shifts inward just enough to stay on the screen; the
-- saved centre does not change. Without a saved spot they hang from the top, centred. A spot saved as a corner
-- (TOPLEFT and so on: x from that corner's side) is turned into a centre once, using the stack's width at that time.
local A = AGB
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local AC = {}
UI.AlertCard = AC

AC.SHOW = 8
AC.MAX = 5
AC.W = 500 -- the widest a card gets; narrower when its text is
local PAD, GAP, STACK, LINE_GAP = 10, 10, 5, 4
local FADE, DRAG_PX = 0.2, 4
local TITLE = { sold = { L["Sold:"], "green" }, won = { L["Won:"], "gold" }, undercut = { L["Undercut:"], "red" },
  drop = { L["Valuable drop:"], "orange" } }

-- the corners an earlier version saved a spot against: the vertical and horizontal side
local CORNERS = { TOPLEFT = { "TOP", "LEFT" }, TOPRIGHT = { "TOP", "RIGHT" }, BOTTOMLEFT = { "BOTTOM", "LEFT" },
  BOTTOMRIGHT = { "BOTTOM", "RIGHT" } }
local DEFAULT_Y = -190

local anchor
local moving -- the card whose drag is moving the stack
local shown = {} -- the cards on screen, top first
local pool = {}
local gaps -- a card closed while the mouse was over another: the stack closes up once the mouse leaves

local function settings() return UI.Settings() end

-- A corner spot from an earlier version becomes a centre, kept where it was: the pinned side's x plus or minus half the
-- width of the stack on screen now (AC.W when none is, the widest a card gets), the vertical side and y kept.
local function convert(p)
  local corner = CORNERS[p.point] or CORNERS.TOPLEFT
  local w = #shown > 0 and anchor:GetWidth() or AC.W
  local half = UIParent:GetWidth() / 2
  p.point = corner[1]
  p.x = corner[2] == "RIGHT" and p.x + half - w / 2 or p.x + w / 2 - half
  return p
end

-- where the stack hangs from: the vertical side (the anchor point) and the offsets of its centre line and edge
local function pin()
  local p = settings().alertPos
  if type(p) == "table" and type(p.x) == "number" and type(p.y) == "number" then
    if p.point ~= "TOP" and p.point ~= "BOTTOM" then p = convert(p) end
    return p.point, p.x, p.y
  end
  return "TOP", 0, DEFAULT_Y
end

local function clamp(v, lo, hi) return math.max(lo, math.min(hi, v)) end

-- The anchor is the stack's box: as wide as the widest card and as tall as the farthest card's far side from the pinned
-- edge (f.off is its distance from it), so a gap the hovered stack holds stays inside the box.
local function fit()
  local w, h = 0, 0
  for _, f in ipairs(shown) do
    w = math.max(w, f:GetWidth())
    h = math.max(h, f.off + f:GetHeight())
  end
  anchor:SetSize(w > 0 and w or AC.W, math.max(h, 1))
end

-- Hang the stack from its edge, centred on its line, its box kept inside the screen (whatever size the cards or the
-- screen have now). The saved centre is not changed by the clamp.
local function place()
  if moving then return end
  local v, x, y = pin()
  local room_x, room_y = math.max(0, UIParent:GetWidth() - anchor:GetWidth()), math.max(0, UIParent:GetHeight() - anchor:GetHeight())
  x = clamp(x, -room_x / 2, room_x / 2)
  if v == "TOP" then y = clamp(y, -room_y, 0) else y = clamp(y, 0, room_y) end
  anchor:ClearAllPoints()
  anchor:SetPoint(v, UIParent, v, x, y)
end

-- Save the stack's spot: the centre of its box and the nearer top or bottom edge, flush when it was dropped against it.
local function savePos()
  local l, r, t, b = anchor:GetLeft(), anchor:GetRight(), anchor:GetTop(), anchor:GetBottom()
  local ul, ur, ut, ub = UIParent:GetLeft(), UIParent:GetRight(), UIParent:GetTop(), UIParent:GetBottom()
  if not (l and r and t and b and ul and ur and ut and ub) then return end
  local bottom = (t + b) < (ut + ub)
  settings().alertPos = { point = bottom and "BOTTOM" or "TOP", x = math.floor(((l + r) - (ul + ur)) / 2 + 0.5),
    y = math.floor((bottom and b - ub or t - ut) + 0.5) }
  AC.Restack()
end

function AC.ResetPosition()
  settings().alertPos = nil
  if anchor then AC.Restack() end
end

-- The cards one under the other from the pinned edge, away from it, each centred on the stack's line.
local function restack()
  local y = 0
  for _, f in ipairs(shown) do
    f.off = y
    y = y + f:GetHeight() + STACK
  end
  fit()
  local v = pin() -- after the box has its size: an old corner spot is converted by it
  place()
  for _, f in ipairs(shown) do
    f:ClearAllPoints()
    f:SetPoint(v, anchor, v, 0, v == "TOP" and -f.off or f.off)
  end
end
AC.Restack = restack

local function hovered()
  for _, f in ipairs(shown) do if f:IsMouseOver() then return true end end
  return false
end

local function settle()
  if hovered() then gaps = true else gaps = nil; restack() end
end

local function sw(fs) return math.ceil(fs:GetUnboundedStringWidth()) + 2 end

-- Size the card to its text: the title and the detail wrapped at the widest, the icon as tall as one line of each.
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
  local nh = math.max(th, math.ceil(f.title:GetStringHeight())) -- a long item name wraps onto a second line
  f.title:SetHeight(nh)
  f.detail:ClearAllPoints(); f.detail:SetPoint("TOPLEFT", f.title, "BOTTOMLEFT", 0, -LINE_GAP)
  f.detail:SetWidth(tw) -- placed, then measured: a string measured without a place reads as one line
  local dh = math.max(lh, math.ceil(f.detail:GetStringHeight()))
  f.detail:SetHeight(dh)
  f:SetSize(PAD + icon + GAP + tw + PAD, PAD + math.max(icon, nh + LINE_GAP + dh) + PAD)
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
  f:SetPoint("TOP", anchor, "TOP") -- placed before its text is measured; the stack puts it where it goes
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f.panel = S.PlaqueFrame(f)
  f.panel:SetAllPoints(f)
  f.panel:SetFrameLevel(math.max(0, f:GetFrameLevel() - 1))
  f.icon = f:CreateTexture(nil, "ARTWORK")
  f.title = S.Text(f, S.FONT_TOAST, "LEFT", C.text)
  f.title:SetWordWrap(true); f.title:SetJustifyV("TOP")
  f.detail = S.Text(f, S.FONT_TOAST_SMALL, "LEFT", C.muted)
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
  f:SetScript("OnDragStart", function(self) moving = self; anchor:StartMoving() end)
  f:SetScript("OnDragStop", function(self)
    if moving ~= self then return end -- its drag already ended when it went away
    anchor:StopMovingOrSizing(); moving = nil; savePos()
  end)
  f:SetScript("OnUpdate", onUpdate)
  -- a hidden UIParent (Alt-Z) hides the cards without closing them: IsShown stays true
  -- the card being dragged going away ends the drag where it is; another card going away leaves the drag alone
  f:SetScript("OnHide", function(self)
    if moving == self then anchor:StopMovingOrSizing(); moving = nil; savePos() end
    if self.card and not self:IsShown() then remove(self) end
  end)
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
  S.Activate() -- the chosen skin and text size, also before the Ledger window was ever opened
  if not anchor then
    anchor = CreateFrame("Frame", nil, UIParent)
    anchor:SetMovable(true)
    anchor:SetClampedToScreen(true) -- the anchor is the stack's box
    fit()
    place()
    S.OnRelayout(function() -- the title's colours are baked into its text
      for _, f in ipairs(shown) do f.title:SetText(AC.Title(f.card)); layout(f) end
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
  if still then -- past the last card, the others stay where they are
    gaps = true
    local prev = shown[#shown - 1]
    local v = pin()
    f.off = prev and prev.off + prev:GetHeight() + STACK or 0
    fit()
    place()
    f:ClearAllPoints()
    f:SetPoint(v, anchor, v, 0, v == "TOP" and -f.off or f.off)
  else
    restack()
  end
  f:Show()
  return f
end

function AC.Shown() return shown end

A.Alerts.Show = AC.Show

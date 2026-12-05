-- The collection summary: a compact box in the Classic tooltip look (near-black fill, grey studded border), Classic
-- colours and stock buttons whatever Ledger skin is active. Text size follows Ledger.
local A = AHLedger
local UI = A.UI
local U = A.Util
local S = UI.Skin
local K = UI.Themes.blizzard.c -- the Classic theme's colour tokens, read directly so a skin switch never touches them
local MS = A.MailSummary
local MT = {}
UI.MailToast = MT

MT.W = 300
MT.SHOW = 8
local PLAQUE = UI.Themes.blizzard.plaque -- the Classic theme's tooltip-bordered plaque: fill and border colours
local EDGE = 4 -- the tooltip border's width; the body sits inside it
local PAD, VP, GAP, TY, MAX_NAMES = 6, 4, 6, 3, 2 -- body side padding, top/bottom padding, gap, text inset in a line
local BODY_W = MT.W - 2 * EDGE
local CHEV, CLOSE = 12, 20
local FADE, GROW = 0.2, 0.18
local DRAG_PX = 4
local ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"
local BAR_W = BODY_W - 2

local WORDS = {
  sold = function() return "sold" end,
  gold = function(n) return n == 1 and "gold mail" or "gold mails" end,
  cod = function() return "COD paid" end,
  won = function() return "won" end,
  expired = function() return "expired" end,
  cancelled = function() return "cancelled" end,
}
local SHORT = { cod = "COD" }
local ITEM_VALUE = { won = "in bags", expired = "to relist", cancelled = "to relist" }
local BACK = { expired = true, cancelled = true }

local f, sum

-- Classic colours, whatever skin is active (S.Color and S.Signed follow the skin).
local function col(text, name) return "|c" .. S.Hex(K[name]) .. text .. "|r" end
local function num(n) return col(tostring(n), "num") end
local function signed(v)
  v = v or 0
  if v > 0 then return col("+" .. U.CoinsShort(v), "green") end
  if v < 0 then return col(U.CoinsShort(v), "red") end
  return col("0", "muted")
end

-- "Linen Cloth x20, Peacebloom +3 more"
local function namesText(names)
  local t = {}
  for i = 1, math.min(MAX_NAMES, #names) do
    local e = names[i]
    t[i] = e.count > 1 and (e.name .. " x" .. e.count) or e.name
  end
  local s = table.concat(t, ", ")
  if #names > MAX_NAMES then s = s .. " +" .. (#names - MAX_NAMES) .. " more" end
  return s
end

-- Closed line: each kind's count once, expired and cancelled as one "back" count.
function MT.CountsText(s)
  local parts, back = {}, 0
  for _, r in ipairs(s.rows) do
    if BACK[r.kind] then back = back + r.count
    else parts[#parts + 1] = num(r.count) .. " " .. (SHORT[r.kind] or WORDS[r.kind](r.count)) end
  end
  if back > 0 then parts[#parts + 1] = num(back) .. " back" end
  return table.concat(parts, col(" · ", "dim"))
end

-- Card rows: { label, detail, value }. A money row's value is blank when it is the only one (the total says it).
function MT.Rows(s)
  local out = {}
  for _, r in ipairs(s.rows) do
    local v = ITEM_VALUE[r.kind] and col(ITEM_VALUE[r.kind], "muted") or (s.cash > 1 and signed(r.money) or "")
    out[#out + 1] = { num(r.count) .. " " .. WORDS[r.kind](r.count), namesText(r.names), v }
  end
  return out
end

local function settings() return UI.Settings() end

local function place()
  f:ClearAllPoints()
  local p = settings().mailToastPos
  if p and p.x and p.y then f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p.x, p.y)
  else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
end

local function savePos()
  local l, t, top = f:GetLeft(), f:GetTop(), UIParent:GetTop()
  if not (l and t and top) then return end
  settings().mailToastPos = { x = math.floor(l + 0.5), y = math.floor(t - top + 0.5) }
  place()
end

function MT.ResetPosition()
  settings().mailToastPos = nil
  if f then place() end
end

local function rowH() return math.ceil(select(2, S.Fonts.base:GetFont()) or 12) + 6 end

-- Lay the text out for the current summary, open state and text size. Everything is placed from the body's top left,
-- y running down; the frame's height follows (f.closedH one line, f.openH the card).
local function layout()
  if not (f and sum) then return end
  local rh = rowH()
  local total = sum.cash > 0
  local lw = math.ceil(f.label:GetUnboundedStringWidth()) + 2
  f.label:SetSize(lw, rh)
  f.total:SetText(total and signed(sum.net) or "")
  f.total:SetShown(total)
  local tw = total and math.ceil(f.total:GetUnboundedStringWidth()) + 2 or 0
  f.total:SetSize(math.max(1, tw), rh)
  local xt = PAD + lw + GAP
  local x0 = xt + (total and tw + GAP or 0)
  local avail = BODY_W - x0 - CLOSE - CHEV - 6 -- up to the arrow left of the x
  local multi = #sum.rows > 1
  f.mails:SetText(num(sum.mails) .. " " .. (sum.mails == 1 and "mail" or "mails"))
  f.counts:SetWidth(avail)
  f.counts:SetText(MT.CountsText(sum))
  local ch = math.ceil(f.counts:GetStringHeight())
  f.counts:SetHeight(ch)
  local hhClosed, hhOpen = math.max(rh, ch + 2 * TY), rh
  local hh = f.open and hhOpen or hhClosed
  f.counts:SetShown(not f.open)
  f.mails:SetShown(f.open and multi)
  f.label:ClearAllPoints(); f.label:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -VP)
  f.total:ClearAllPoints(); f.total:SetPoint("TOPLEFT", f.body, "TOPLEFT", xt, -VP)
  f.counts:ClearAllPoints(); f.counts:SetPoint("TOPLEFT", f.body, "TOPLEFT", x0, -(VP + TY))
  f.mails:ClearAllPoints(); f.mails:SetPoint("TOPLEFT", f.body, "TOPLEFT", x0, -VP); f.mails:SetSize(avail, rh)
  f.CloseButton:ClearAllPoints()
  f.CloseButton:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", 0, -(VP + math.floor((rh - CLOSE) / 2)))
  pcall(f.chev.SetRotation, f.chev, f.open and -math.pi / 2 or 0)

  -- rows: label and value on one line, the items wrapped below at the full width
  local rows = MT.Rows(sum)
  f.shown = rows
  local cw = BODY_W - 2 * PAD
  local vw = 0
  for i, r in ipairs(rows) do
    local w = f.rows[i]
    if not w then
      w = { l = S.Text(f.body, S.FONT, "LEFT", K.text), d = S.Text(f.body, S.FONT_SMALL, "LEFT", K.muted),
        v = S.Text(f.body, S.FONT, "RIGHT", K.text) }
      w.d:SetWordWrap(true); w.d:SetJustifyV("TOP")
      f.rows[i] = w
    end
    w.l:SetText(r[1]); w.v:SetText(r[3])
    vw = math.max(vw, math.ceil(w.v:GetUnboundedStringWidth()))
    w.d:SetWidth(cw); w.d:SetText(r[2])
  end
  local show = (f.open or f.growing) and true or false -- the card's rows and footer, kept while it closes
  local y = VP + hh + 2
  for i, w in ipairs(f.rows) do
    local on = i <= #rows and show
    w.l:SetShown(on); w.d:SetShown(on); w.v:SetShown(on)
    if i <= #rows then
      local dh = rows[i][2] ~= "" and math.ceil(w.d:GetStringHeight()) or 0
      if on then
        w.l:ClearAllPoints(); w.l:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -y)
        w.l:SetSize(math.max(10, cw - vw - 2 - GAP), rh)
        w.v:ClearAllPoints(); w.v:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -PAD, -y); w.v:SetSize(vw + 2, rh)
        w.d:ClearAllPoints(); w.d:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -(y + rh)); w.d:SetHeight(math.max(1, dh))
      end
      y = y + rh + (dh > 0 and dh + 4 or 0)
    end
  end

  -- footer: the hint wraps left of the button
  local font = select(2, S.Fonts.normal:GetFont()) or 12
  local bh = math.max(22, math.ceil(font) + 10)
  local bw = math.ceil(f.act.fs:GetStringWidth()) + 24
  f.act:SetSize(bw, bh)
  f.hint:SetWidth(math.max(40, cw - bw - GAP))
  local hhint = math.ceil(f.hint:GetStringHeight())
  f.hint:SetHeight(hhint)
  local fh = math.max(bh, hhint)
  local ruleY, footY = y + 2, y + 2 + 1 + 5
  f.rule:ClearAllPoints()
  f.rule:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -ruleY)
  f.rule:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -PAD, -ruleY)
  f.hint:ClearAllPoints(); f.hint:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -(footY + math.floor((fh - hhint) / 2)))
  f.act:ClearAllPoints(); f.act:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -PAD, -(footY + math.floor((fh - bh) / 2)))
  f.rule:SetShown(show); f.hint:SetShown(show); f.act:SetShown(show)
  f.bar:SetShown(not f.open)

  f.closedH = 2 * EDGE + 2 * VP + hhClosed
  f.openH = 2 * EDGE + (footY + fh + VP) - hh + hhOpen
  if not f.growing then f:SetHeight(f.open and f.openH or f.closedH) end
end

local function setOpen(open)
  f.open = open
  f.growFrom, f.growT, f.growing = f:GetHeight(), 0, true
  layout()
end

local function fadeOut() f.fading = f.fading or 1 end

local function onUpdate(self, el)
  if self.alphaIn and self.alphaIn < 1 then
    self.alphaIn = math.min(1, self.alphaIn + el / FADE)
    self:SetAlpha(self.alphaIn)
  end
  if self.fading then
    self.fading = self.fading - el / FADE
    if self.fading <= 0 then self.fading = nil; self:Hide(); return end
    self:SetAlpha(self.fading)
  end
  if self.growing then
    self.growT = self.growT + el / GROW
    local to = self.open and self.openH or self.closedH
    if self.growT >= 1 then self.growing = nil; self:SetHeight(to); if not self.open then layout() end
    else
      local e = 1 - (1 - self.growT) ^ 3
      self:SetHeight(self.growFrom + (to - self.growFrom) * e)
    end
  end
  if not self.open and not self.fading and not self:IsMouseOver() then
    self.left = self.left - el
    if self.left <= 0 then fadeOut() end
  end
  self.bar:SetWidth(math.max(1, BAR_W * math.max(0, self.left) / MT.SHOW))
end

local function build()
  f = CreateFrame("Frame", nil, UIParent)
  f:SetFrameStrata("DIALOG") -- above the Ledger window (HIGH), below the addon dialogs
  f:SetToplevel(true)
  f:SetSize(MT.W, 2 * EDGE + 2 * VP + 20)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:Hide()
  f.rows = {}

  -- the plaque's vertical near-black gradient inside the stock tooltip border
  local top, bottom = PLAQUE.fill[1], PLAQUE.fill[2]
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetPoint("TOPLEFT", f, "TOPLEFT", 3, -3); f.bg:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
  f.bg:SetColorTexture(1, 1, 1, 1)
  local grad = f.bg.SetGradient and CreateColor and pcall(f.bg.SetGradient, f.bg, "VERTICAL",
    CreateColor(bottom[1], bottom[2], bottom[3], 0.96), CreateColor(top[1], top[2], top[3], 0.96))
  if not grad then f.bg:SetColorTexture(bottom[1], bottom[2], bottom[3], 0.96) end
  if BackdropTemplateMixin then
    f.tip = CreateFrame("Frame", nil, f, "BackdropTemplate")
    f.tip:SetAllPoints()
    f.tip:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
    f.tip:SetBackdropBorderColor(PLAQUE.border[1], PLAQUE.border[2], PLAQUE.border[3], PLAQUE.border[4] or 1)
  end

  -- the body fills the border; it clips the card's rows while the frame grows and shrinks
  f.body = CreateFrame("Frame", nil, f)
  f.body:SetPoint("TOPLEFT", f, "TOPLEFT", EDGE, -EDGE)
  f.body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -EDGE, EDGE)
  f.body:SetFrameLevel(f:GetFrameLevel() + 2)
  f.body:SetClipsChildren(true)
  local body = f.body

  f.label = S.Text(body, S.FONT, "LEFT", K.gold)
  f.label:SetText("Mail")
  f.total = S.Text(body, S.FONT, "LEFT", K.text)
  f.counts = S.Text(body, S.FONT, "LEFT", K.text)
  f.counts:SetWordWrap(true); f.counts:SetJustifyV("TOP")
  f.mails = S.Text(body, S.FONT_SMALL, "LEFT", K.muted)

  f.CloseButton = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  f.CloseButton:SetSize(CLOSE, CLOSE)
  f.CloseButton:SetFrameLevel(body:GetFrameLevel() + 1)
  f.CloseButton:SetScript("OnClick", function() f:Hide() end)

  f.chev = f:CreateTexture(nil, "OVERLAY")
  f.chev:SetSize(CHEV, CHEV)
  f.chev:SetPoint("RIGHT", f.CloseButton, "LEFT", -2, 0)
  f.chev:SetTexture(ARROW)
  f.chev:SetVertexColor(K.muted[1], K.muted[2], K.muted[3])

  f.rule = body:CreateTexture(nil, "ARTWORK")
  f.rule:SetHeight(1)
  f.rule:SetColorTexture(K.gold[1], K.gold[2], K.gold[3], 0.3)
  f.hint = S.Text(body, S.FONT_SMALL, "LEFT", K.dim)
  f.hint:SetWordWrap(true); f.hint:SetJustifyV("TOP")
  f.hint:SetText("Drag to move · right-click to close")
  f.act = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
  f.act.fs = S.ButtonText(f.act, S.Fonts.normal, "Open Activity")
  f.act:SetHighlightFontObject(S.Fonts.base) -- the template swaps to a fixed-size font on hover otherwise
  f.act:SetScript("OnClick", function() f:Hide(); UI.OpenPage("activity") end)

  f.bar = body:CreateTexture(nil, "OVERLAY")
  f.bar:SetHeight(2)
  f.bar:SetPoint("BOTTOMLEFT", body, "BOTTOMLEFT", 1, 1)
  f.bar:SetColorTexture(K.gold[1], K.gold[2], K.gold[3], 0.55)

  -- a press that moves the cursor less than DRAG_PX is a click (opens or closes the card); more is a drag
  f:SetScript("OnMouseDown", function(self) self.downX, self.downY = GetCursorPosition() end)
  f:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then self:Hide(); return end
    if button ~= "LeftButton" or not self.downX then return end
    local x, y = GetCursorPosition()
    local sc = self:GetEffectiveScale()
    local moved = math.max(math.abs(x - self.downX), math.abs(y - self.downY)) / sc
    self.downX = nil
    if moved < DRAG_PX then setOpen(not self.open) end
  end)
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePos() end)
  f:SetScript("OnUpdate", onUpdate)
  f:SetScript("OnHide", function(self) self:StopMovingOrSizing() end)

  S.OnTextSize(function() if f:IsShown() then layout() end end)
  place()
end

-- Show the toast for summary s (MailSummary.Summary()). An open card stays open and takes the new numbers.
function MT.Show(s)
  if not f then build() end
  sum = s
  local wasShown = f:IsShown()
  f.left, f.fading = MT.SHOW, nil
  if not wasShown then
    f.open, f.growing = false, nil
    f.alphaIn = 0
    f:SetAlpha(0)
  else
    f:SetAlpha(1)
  end
  layout()
  f:Show()
end

function MT.Frame() return f end

MS.Show = MT.Show

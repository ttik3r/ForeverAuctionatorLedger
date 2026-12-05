-- Summary toast after collecting mail (Recorder/MailSummary.lua). Closed: one line, "MAIL +total  7 sold · 1 COD ·
-- 3 back", fading after SHOW seconds (hover pauses it, a bar shows the time left). A click opens the card: one row per
-- kind with its items and value; open, it stays until the x or a right-click. Left-drag moves it; the spot is saved
-- as the top-left corner from UIParent's top left (settings.mailToastPos).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local MS = A.MailSummary
local MT = {}
UI.MailToast = MT

MT.W = 400
MT.SHOW = 8
local PAD, GAP, MAX_NAMES = 10, 10, 2
local FADE, GROW = 0.2, 0.18
local DRAG_PX = 4
local ARROW = "Interface\\ChatFrame\\ChatFrameExpandArrow"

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

local function num(n) return S.Color(tostring(n), "num") end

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
  return table.concat(parts, S.Color(" · ", "dim"))
end

-- Card rows: { label, detail, value }. A money row's value is blank when it is the only one (the total says it).
function MT.Rows(s)
  local out = {}
  for _, r in ipairs(s.rows) do
    local v = ITEM_VALUE[r.kind] and S.Color(ITEM_VALUE[r.kind], "muted") or (s.cash > 1 and S.Signed(r.money) or "")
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
local function headH() return rowH() + 10 end
local function footH() return math.ceil(select(2, S.Fonts.small:GetFont()) or 10) + 14 end

local function openH() return headH() + #f.shown * rowH() + 6 + footH() end

-- Lay the text out for the current summary, open state and text size.
local function layout()
  if not (f and sum) then return end
  local rh, hh = rowH(), headH()
  f.total:SetText(sum.cash > 0 and S.Signed(sum.net) or "")
  f.total:SetShown(sum.cash > 0)
  f.counts:SetText(MT.CountsText(sum))
  local multi = #sum.rows > 1
  f.mails:SetText(num(sum.mails) .. " " .. (sum.mails == 1 and "mail" or "mails"))
  f.counts:SetShown(not f.open)
  f.mails:SetShown(f.open and multi)
  local after = sum.cash > 0 and f.total or f.title
  f.counts:ClearAllPoints()
  f.counts:SetPoint("LEFT", after, "RIGHT", GAP, 0)
  f.counts:SetPoint("RIGHT", f.chev, "LEFT", -6, 0)
  f.mails:ClearAllPoints()
  f.mails:SetPoint("LEFT", after, "RIGHT", GAP, 0)
  pcall(f.chev.SetRotation, f.chev, f.open and -math.pi / 2 or 0)

  -- rows: label column as wide as its widest label, value column as wide as its widest value
  local rows = MT.Rows(sum)
  f.shown = rows
  local lw, vw = 0, 0
  for i, r in ipairs(rows) do
    local w = f.rows[i]
    if not w then
      w = { l = S.Text(f, S.FONT, "LEFT", C.text), d = S.Text(f, S.FONT, "LEFT", C.muted), v = S.Text(f, S.FONT, "RIGHT", C.text) }
      f.rows[i] = w
    end
    w.l:SetText(r[1]); w.d:SetText(r[2]); w.v:SetText(r[3])
    lw = math.max(lw, w.l:GetStringWidth())
    vw = math.max(vw, w.v:GetStringWidth())
  end
  local body = (f.open or f.growing) and true or false -- the card's rows and footer, kept while it closes
  lw, vw = math.ceil(lw), math.ceil(vw)
  for i, w in ipairs(f.rows) do
    local on = i <= #rows and body
    w.l:SetShown(on); w.d:SetShown(on); w.v:SetShown(on)
    if on then
      local y = -(hh + (i - 1) * rh)
      w.l:ClearAllPoints(); w.l:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, y); w.l:SetHeight(rh); w.l:SetWidth(lw + 2)
      w.v:ClearAllPoints(); w.v:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, y); w.v:SetHeight(rh); w.v:SetWidth(vw + 2)
      w.d:ClearAllPoints(); w.d:SetPoint("TOPLEFT", f, "TOPLEFT", PAD + lw + GAP, y); w.d:SetHeight(rh)
      w.d:SetWidth(math.max(10, MT.W - 2 * PAD - lw - vw - 2 * GAP))
    end
  end
  f.rule:SetShown(body); f.hint:SetShown(body); f.act:SetShown(body)
  f.rule:ClearAllPoints()
  f.rule:SetPoint("TOPLEFT", f, "TOPLEFT", PAD, -(hh + #rows * rh + 6))
  f.rule:SetPoint("TOPRIGHT", f, "TOPRIGHT", -PAD, -(hh + #rows * rh + 6))
  f.hint:ClearAllPoints(); f.hint:SetPoint("TOPLEFT", f.rule, "BOTTOMLEFT", 0, -1); f.hint:SetHeight(footH() - 2)
  f.act:ClearAllPoints(); f.act:SetPoint("TOPRIGHT", f.rule, "BOTTOMRIGHT", 0, -1)
  f.act:SetSize(math.ceil(f.act.text:GetStringWidth()) + 4, footH() - 2)
  f.head:SetHeight(hh)
  f.bar:SetShown(not f.open)
  if not f.growing then f:SetHeight(f.open and openH() or hh) end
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
    local to = self.open and openH() or headH()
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
  self.bar:SetWidth(math.max(1, (MT.W - 2) * math.max(0, self.left) / MT.SHOW))
end

local function build()
  f = S.Panel(UIParent)
  S.Backdrop(f)
  S.SkinRoot(f)
  f:SetFrameStrata("DIALOG") -- above the Ledger window (HIGH), below the addon dialogs
  f:SetToplevel(true)
  f:SetSize(MT.W, 30)
  f:SetClampedToScreen(true)
  f:SetClipsChildren(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:Hide()
  f.rows = {}

  f.head = CreateFrame("Frame", nil, f) -- the header strip (anchor for the one-line text)
  f.head:SetPoint("TOPLEFT"); f.head:SetPoint("TOPRIGHT")
  f.title = S.Label(f.head, "Mail")
  f.title:SetPoint("LEFT", f.head, "LEFT", PAD, 0)
  f.total = S.Text(f.head, S.FONT, "LEFT", C.text)
  f.total:SetPoint("LEFT", f.title, "RIGHT", GAP, 0)
  f.counts = S.Text(f.head, S.FONT, "LEFT", C.text)
  f.mails = S.Text(f.head, S.FONT_SMALL, "LEFT", C.muted)

  f.close = CreateFrame("Button", nil, f.head)
  f.close:SetSize(18, 18)
  f.close:SetPoint("RIGHT", f.head, "RIGHT", -6, 0)
  f.close.text = S.Text(f.close, S.FONT, "CENTER", C.dim)
  f.close.text:SetAllPoints()
  f.close.text:SetText("x")
  f.close:SetScript("OnClick", function() f:Hide() end)
  f.close:SetScript("OnEnter", function(b) b.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
  f.close:SetScript("OnLeave", function(b) b.text:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) end)

  f.chev = f.head:CreateTexture(nil, "OVERLAY")
  f.chev:SetSize(12, 12)
  f.chev:SetPoint("RIGHT", f.close, "LEFT", -4, 0)
  f.chev:SetTexture(ARROW)
  S.Track(f.chev, function(t) t:SetVertexColor(C.dim[1], C.dim[2], C.dim[3]) end)

  f.rule = S.Divider(f, C.border, 1)
  f.hint = S.Text(f, S.FONT_SMALL, "LEFT", C.dim)
  f.hint:SetText("Drag to move · right-click to close")
  f.act = CreateFrame("Button", nil, f)
  f.act.text = S.Text(f.act, S.FONT_SMALL, "RIGHT", C.label)
  f.act.text:SetAllPoints()
  f.act.text:SetText("Open Activity")
  f.act:SetScript("OnClick", function() f:Hide(); UI.OpenPage("activity") end)
  f.act:SetScript("OnEnter", function(b) b.text:SetTextColor(C.text[1], C.text[2], C.text[3]) end)
  f.act:SetScript("OnLeave", function(b) b.text:SetTextColor(C.label[1], C.label[2], C.label[3]) end)

  f.bar = f:CreateTexture(nil, "OVERLAY")
  f.bar:SetHeight(2)
  f.bar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 1, 1)
  S.SetColor(f.bar, C.gold, 0.55)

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

  S.OnRelayout(function() if f:IsShown() then layout() end end)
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

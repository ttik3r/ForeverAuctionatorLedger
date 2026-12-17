-- The collection summary: frameless shadowed text, like the game's loot and money messages. Closed it is one line
-- ("Mail +5s 64c  1 sold"); a click opens the rows under it, still without a frame. Classic colours whatever Ledger
-- skin is active. Text size follows Ledger.
local A = FAL
local L = A.L
local UI = A.UI
local U = A.Util
local S = UI.Skin
local K = UI.Themes.blizzard.c -- the Classic theme's colour tokens, read directly so a skin switch never touches them
local MS = A.MailSummary
local MT = {}
UI.MailToast = MT

MT.W = 300 -- the widest it gets; narrower when the text is
MT.SHOW = 8
local PAD, VP, GAP, TY, MAX_NAMES = 2, 2, 6, 3, 2 -- side and top/bottom room for the shadow, gap, text inset in a line
local MIN_W = 60
local FADE, GROW = 0.2, 0.18
local DRAG_PX = 4

local WORDS = {
  sold = function() return L["sold"] end,
  gold = function(n) return n == 1 and L["gold mail"] or L["gold mails"] end,
  cod = function() return L["COD paid"] end,
  won = function() return L["won"] end,
  expired = function() return L["expired"] end,
  cancelled = function() return L["cancelled"] end,
}
local SHORT = { cod = L["COD"] }
local ITEM_VALUE = { won = L["in bags"], expired = L["to relist"], cancelled = L["to relist"] }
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
  if #names > MAX_NAMES then s = s .. " " .. L["+%s more"]:format(#names - MAX_NAMES) end
  return s
end

-- Closed line: each kind's count once, expired and cancelled as one "back" count. n (nil = all): the first n kinds,
-- the rest folded into "+N more" (the card lists them all).
function MT.CountsText(s, n)
  local parts, back = {}, 0
  for _, r in ipairs(s.rows) do
    if BACK[r.kind] then back = back + r.count
    else parts[#parts + 1] = num(r.count) .. " " .. (SHORT[r.kind] or WORDS[r.kind](r.count)) end
  end
  if back > 0 then parts[#parts + 1] = num(back) .. " " .. L["back"] end
  local all = #parts
  if n and n < all then
    for i = all, n + 1, -1 do parts[i] = nil end
    parts[#parts + 1] = col(L["+%s more"]:format(all - n), "muted")
  end
  return table.concat(parts, col(" · ", "dim")), all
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

-- At the mailbox (MAIL_SHOW to MAIL_CLOSED) the toast docks under the Take gold button, or where it would be
-- (UI.MailToastDock, Mail helper), shifted by settings.mailToastDock, the offset a drag there left. Closed, or with the
-- mailbox shut, it sits at the floating spot settings.mailToastPos.
local mailOpen

local function place(noOffset)
  f:ClearAllPoints()
  local rel, relPoint, dx, dy
  if mailOpen and UI.MailToastDock then rel, relPoint, dx, dy = UI.MailToastDock() end
  if rel then
    local d = not noOffset and settings().mailToastDock
    if type(d) ~= "table" then d = nil end
    f:SetPoint("TOPLEFT", rel, relPoint, dx + (d and d.x or 0), dy + (d and d.y or 0))
    return true
  end
  local p = settings().mailToastPos
  if p and p.x and p.y then f:SetPoint("TOPLEFT", UIParent, "TOPLEFT", p.x, p.y)
  else f:SetPoint("TOP", UIParent, "TOP", 0, -140) end
end

-- dock0 = { left, top } of the dock point when the drag began docked: the mailbox may have closed since, and the
-- offset is still the one from that point.
local function savePos(dock0)
  local l, t, top = f:GetLeft(), f:GetTop(), UIParent:GetTop()
  if not (l and t and top) then return end
  if dock0 then -- began docked: the offset from the dock point, the floating spot stays
    settings().mailToastDock = { x = math.floor(l - dock0[1] + 0.5), y = math.floor(t - dock0[2] + 0.5) }
  else
    settings().mailToastPos = { x = math.floor(l + 0.5), y = math.floor(t - top + 0.5) }
  end
  place()
end

function MT.ResetPosition()
  settings().mailToastPos = nil
  settings().mailToastDock = nil
  if f then place() end
end

-- The mailbox opened or closed, or its frames changed (Mail helper): move a shown toast to where it belongs.
function MT.Redock()
  if f and f:IsShown() and not f.dragging then place() end
end
local function rowH() return math.ceil(select(2, S.Fonts.base:GetFont()) or 12) + 6 end

-- Text with a fixed black shadow (the theme's shadow setting would leave Terminal text unreadable on the world).
local function text(parent, font, justify, color)
  local fs = S.Text(parent, font, justify, color)
  fs:SetShadowOffset(1, -1)
  fs:SetShadowColor(0, 0, 0, 1)
  return fs
end

local function sw(fs) return math.ceil(fs:GetUnboundedStringWidth()) + 2 end

-- Lay the text out for the current summary, open state and text size. Everything is placed from the body's top left,
-- y running down. The frame hugs the text (an invisible frame wider than its text would catch clicks meant for the
-- world); its height follows (f.closedH one line, f.openH the rows).
local function layout()
  if not (f and sum) then return end
  local rh = rowH()
  local total = sum.cash > 0
  local show = (f.open or f.growing) and true or false -- the rows and hint, kept while it closes
  local multi = #sum.rows > 1
  local lw = sw(f.label)
  f.label:SetSize(lw, rh)
  f.total:SetText(total and signed(sum.net) or "")
  f.total:SetShown(total)
  local tw = total and sw(f.total) or 0
  f.total:SetSize(math.max(1, tw), rh)
  local xt = PAD + lw + GAP
  local x0 = xt + (total and tw + GAP or 0)
  f.mails:SetText((sum.mails == 1 and L["%s mail"] or L["%s mails"]):format(num(sum.mails)))
  -- the closed line stays one line (FAL-340): as many kinds as fit at the widest, the rest as "+N more"
  local room = MT.W - x0 - PAD
  local counts, kinds = MT.CountsText(sum)
  f.counts:SetText(counts)
  for n = kinds - 1, 1, -1 do
    if sw(f.counts) <= room then break end
    f.counts:SetText((MT.CountsText(sum, n)))
  end
  f.hint:SetText((sum.etaMin and (L["Gold arrives in about %s min"]:format(sum.etaMin) .. "\n") or "")
    .. L["<Click for Activity · right-click to close>"])

  local rows = MT.Rows(sum)
  f.shown = rows
  local want = x0 + (f.open and (multi and sw(f.mails) or 0) or sw(f.counts)) + PAD
  local vw = 0
  for i, r in ipairs(rows) do
    local w = f.rows[i]
    if not w then
      w = { l = text(f.body, S.FONT, "LEFT", K.text), d = text(f.body, S.FONT_SMALL, "LEFT", K.muted),
        v = text(f.body, S.FONT, "RIGHT", K.text) }
      w.d:SetWordWrap(true); w.d:SetJustifyV("TOP")
      f.rows[i] = w
    end
    w.l:SetText(r[1]); w.v:SetText(r[3]); w.d:SetText(r[2])
    vw = math.max(vw, r[3] ~= "" and sw(w.v) or 0)
  end
  if show then
    for i = 1, #rows do
      local w = f.rows[i]
      want = math.max(want, PAD + sw(w.l) + GAP + vw + PAD, PAD + sw(w.d) + PAD)
    end
    want = math.max(want, PAD + sw(f.hint) + PAD)
  end
  local W = math.min(MT.W, math.max(MIN_W, want))
  f:SetWidth(W)
  local cw = W - 2 * PAD

  f.counts:SetWidth(math.max(10, W - x0 - PAD))
  -- anchored before it is measured: a label measured without a place reads as one line on its first show
  f.counts:ClearAllPoints(); f.counts:SetPoint("TOPLEFT", f.body, "TOPLEFT", x0, -(VP + TY))
  local ch = math.ceil(f.counts:GetStringHeight())
  f.counts:SetHeight(ch)
  local hhClosed, hhOpen = math.max(rh, ch + 2 * TY), rh
  local hh = f.open and hhOpen or hhClosed
  f.counts:SetShown(not f.open)
  f.mails:SetShown(f.open and multi)
  f.label:ClearAllPoints(); f.label:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -VP)
  f.total:ClearAllPoints(); f.total:SetPoint("TOPLEFT", f.body, "TOPLEFT", xt, -VP)
  f.mails:ClearAllPoints(); f.mails:SetPoint("TOPLEFT", f.body, "TOPLEFT", x0, -VP)
  f.mails:SetSize(math.max(10, W - x0 - PAD), rh)
  f.headH = VP + hh
  f.barW = cw
  f.bar:ClearAllPoints(); f.bar:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -(VP + hh + 1))
  f.bar:SetShown(not f.open)

  -- rows: label and value on one line, the items wrapped below at the full width
  local y = VP + hh + 4
  for i, w in ipairs(f.rows) do
    local on = i <= #rows and show
    w.l:SetShown(on); w.d:SetShown(on); w.v:SetShown(on)
    if i <= #rows then
      w.d:SetWidth(cw)
      w.d:ClearAllPoints(); w.d:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -(y + rh)) -- placed, then measured
      local dh = rows[i][2] ~= "" and math.ceil(w.d:GetStringHeight()) or 0
      w.d:SetHeight(math.max(1, dh))
      if on then
        w.l:ClearAllPoints(); w.l:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -y)
        w.l:SetSize(math.max(10, cw - vw - GAP), rh)
        w.v:ClearAllPoints(); w.v:SetPoint("TOPRIGHT", f.body, "TOPRIGHT", -PAD, -y); w.v:SetSize(math.max(1, vw), rh)
      end
      y = y + rh + (dh > 0 and dh + 4 or 0)
    end
  end

  f.hint:SetWidth(cw)
  f.hint:ClearAllPoints(); f.hint:SetPoint("TOPLEFT", f.body, "TOPLEFT", PAD, -(y + 2))
  local hhint = math.ceil(f.hint:GetStringHeight())
  f.hint:SetHeight(hhint)
  f.hint:SetShown(show)

  f.closedH = 2 * VP + hhClosed + 3
  f.openH = y + 2 + hhint + VP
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
  self.bar:SetWidth(math.max(1, (self.barW or 1) * math.max(0, self.left) / MT.SHOW))
end

local function build()
  f = CreateFrame("Frame", nil, UIParent)
  f:SetFrameStrata("DIALOG") -- above the Ledger window (HIGH), below the addon dialogs
  f:SetToplevel(true)
  f:SetSize(MT.W, 2 * VP + 20)
  f:SetClampedToScreen(true)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:RegisterForDrag("LeftButton")
  f:Hide()
  f.rows = {}

  -- the body clips the rows while the frame grows and shrinks
  f.body = CreateFrame("Frame", nil, f)
  f.body:SetAllPoints()
  f.body:SetClipsChildren(true)
  local body = f.body

  f.label = text(body, S.FONT, "LEFT", K.gold)
  f.label:SetText(L["Mail"])
  f.total = text(body, S.FONT, "LEFT", K.text)
  f.counts = text(body, S.FONT, "LEFT", K.text)
  f.counts:SetWordWrap(true); f.counts:SetJustifyV("TOP")
  f.mails = text(body, S.FONT_SMALL, "LEFT", K.muted)
  f.hint = text(body, S.FONT_SMALL, "LEFT", K.green)
  f.hint:SetWordWrap(true); f.hint:SetJustifyV("TOP")
  f.hint:SetText(L["<Click for Activity · right-click to close>"])

  -- the timer: a thin gold line under the closed line, shrinking until it fades
  f.bar = body:CreateTexture(nil, "OVERLAY")
  f.bar:SetHeight(1)
  f.bar:SetColorTexture(K.gold[1], K.gold[2], K.gold[3], 0.5)

  -- a press that moves the cursor less than DRAG_PX is a click; more is a drag. Closed, a click opens the rows;
  -- open, a click on the top line closes them and a click below opens the Activity page.
  f:SetScript("OnMouseDown", function(self) self.downX, self.downY = GetCursorPosition() end)
  f:SetScript("OnMouseUp", function(self, button)
    if button == "RightButton" then self:Hide(); return end
    if button ~= "LeftButton" or not self.downX then return end
    local x, y = GetCursorPosition()
    local sc = self:GetEffectiveScale()
    local moved = math.max(math.abs(x - self.downX), math.abs(y - self.downY)) / sc
    self.downX = nil
    if moved >= DRAG_PX then return end
    if not self.open then setOpen(true)
    elseif self:GetTop() - y / sc <= (self.headH or 0) + 2 then setOpen(false)
    else self:Hide(); UI.OpenPage("activity") end
  end)
  f:SetScript("OnDragStart", function(self)
    self.dragging, self.dock0 = true, nil
    if place(true) then -- docked: the dock point, without the saved offset
      local l0, t0 = self:GetLeft(), self:GetTop()
      if l0 and t0 then self.dock0 = { l0, t0 } end
      place()
    end
    self:StartMoving()
  end)
  f:SetScript("OnDragStop", function(self)
    local dock0 = self.dock0
    self.dragging, self.dock0 = nil, nil
    self:StopMovingOrSizing(); savePos(dock0)
  end)
  f:SetScript("OnUpdate", onUpdate)
  f:SetScript("OnHide", function(self) self.dragging, self.dock0 = nil, nil; self:StopMovingOrSizing() end)

  S.OnTextSize(function() if f:IsShown() then layout() end end)
  place()
end

-- Show the toast for summary s (MailSummary.Summary()). An open card stays open and takes the new numbers.
function MT.Show(s)
  S.Activate() -- the chosen text size, also before the Ledger window was ever opened
  if not f then build() end
  sum = s
  local wasShown = f:IsShown()
  f.left, f.fading = MT.SHOW, nil
  if not wasShown then
    place()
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

-- The mailbox may already be open when this loads (a /reload there sends no MAIL_SHOW).
function MT.SyncMailbox()
  mailOpen = type(MailFrame) == "table" and MailFrame.IsShown and MailFrame:IsShown() and true or false
  MT.Redock()
end

A.OnReady(function()
  MT.SyncMailbox()
  A.Events.Register("MAIL_SHOW", function() mailOpen = true; MT.Redock() end)
  A.Events.Register("MAIL_CLOSED", function() mailOpen = false; MT.Redock() end)
end)

MS.Show = MT.Show

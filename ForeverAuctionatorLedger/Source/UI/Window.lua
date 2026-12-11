-- Standalone movable, resizable window hosting the ledger view.
local A = AHLedger
local L = A.L
local UI = A.UI

local FRAME_NAME = "AHLedgerWindow"
-- Smallest window that shows every page without overlaps at the stock text size (AHL-110 sweep, all skins).
local MIN_W, MIN_H = 840, 498
local window, failed

local function savePosition(f)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then UI.Settings().window = { point = point, relPoint = relPoint, x = x, y = y } end
end

local function saveSize(f)
  UI.Settings().windowSize = { w = math.floor(f:GetWidth() + 0.5), h = math.floor(f:GetHeight() + 0.5) }
end

local function restorePosition(f)
  local w = UI.Settings().window
  f:ClearAllPoints()
  if w and w.point then
    f:SetPoint(w.point, UIParent, w.relPoint or w.point, w.x or 0, w.y or 0)
  else
    f:SetPoint("CENTER")
  end
end

local fitTitle
-- The mode pill beside the title: "Goblinomics" while that mode is on, in every skin. Built on first use.
local PILL_GAP = 8
local function modePill(f)
  local p = f.modePill
  if not p then
    local S = UI.Skin
    p = CreateFrame("Frame", nil, f)
    p.bg = p:CreateTexture(nil, "BACKGROUND")
    p.bg:SetAllPoints()
    p.text = p:CreateFontString(nil, "OVERLAY", S.FONT_NORMAL)
    p.text:SetPoint("CENTER")
    p.text:SetText("Goblinomics")
    f.modePill = p
  end
  local S = UI.Skin
  S.SetColor(p.bg, S.C.gold, 0.22)
  if S.C.gold and p.text.SetTextColor then p.text:SetTextColor(S.C.gold[1], S.C.gold[2], S.C.gold[3], 1) end
  p:SetSize(math.ceil(p.text:GetStringWidth()) + 14, math.max(14, math.ceil(p.text:GetStringHeight()) + 4))
  return p
end

local function setTitle(f, text)
  f.titleText = text
  if f.plaque then f.plaque:SetText(text) end
  if f.flatTitle then f.flatTitle:SetText(text) end
  if f.SetTitle then f:SetTitle(text)
  elseif f.TitleText then f.TitleText:SetText(text)
  elseif f.TitleContainer and f.TitleContainer.TitleText then f.TitleContainer.TitleText:SetText(text) end
  fitTitle(f)
end

-- The title must fit between the logo (the Goblinomics switch, left; its first-run pointer while shown; the last scan)
-- or cog (right): the title text is the longest of the full title, the title without the addon name and the page
-- name alone that fits (centered plaque: twice the smaller side room around its centre; flat title: from its left
-- edge to the cog), or none at all.
function fitTitle(f)
  local full = f.titleText
  local plaque = f.plaque and f.plaque:IsShown() and f.plaque
  local flat = not plaque and f.flatTitle and f.flatTitle:IsShown() and f.flatTitle
  local fs = plaque and plaque.text or flat or f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
  if not full or not fs then return end
  f.titleFS, f.titleFlat = fs, flat and true or false -- (the smoke test measures what is drawn)
  local gob, gear = f.gob, f.gear
  local right = f.gold and f.gold:IsShown() and f.gold or f.help and f.help:IsShown() and f.help or gear
  local fl, gearL = f:GetLeft(), right and right:GetLeft()
  if not fl or not gearL then return end
  local gobR = gob and gob:GetLeft() and gob:GetLeft() + gob:GetWidth() or fl -- the logo's right edge
  local hint = f.gobHint
  if hint and hint:IsShown() and hint:GetRight() then gobR = math.max(gobR, hint:GetRight()) end
  local ls = f.lastScan
  if ls and ls.shown ~= "" and ls:GetRight() then gobR = math.max(gobR, ls:GetRight()) end
  local host = (not plaque and not flat and f.TitleContainer) or f
  local center = (host:GetLeft() or fl) + host:GetWidth() / 2
  local pill = A.Mode.Pro() and modePill(f)
  local pw = pill and pill:GetWidth() + PILL_GAP or 0
  local titleLeft = flat and (flat:GetLeft() or gobR)
  local room
  if flat then room = gearL - 8 - titleLeft - pw
  else room = 2 * math.min(center - gobR - 8, gearL - center - 8 - pw) end
  local function put(t)
    if plaque then plaque:SetText(t) else fs:SetText(t) end
  end
  local pick = ""
  for _, cand in ipairs({ full, (full:gsub("^Forever Auctionator ", "")), full:match(" %- (.+)$") or "" }) do
    if pill and plaque then plaque:SetText(cand) else fs:SetText(cand) end
    local width = pill and plaque and plaque:GetWidth() or fs:GetStringWidth()
    if cand ~= "" and (width or 0) <= room then pick = cand; break end
  end
  put(pick)
  if plaque then plaque:SetWidth(math.max(1, math.min(plaque:GetWidth(), room))) end
  if f.modePill then f.modePill:SetShown(not not pill and pick ~= "") end
  if pill and pick ~= "" then
    local tw = fs:GetStringWidth() or 0
    -- The plaque straddles the top edge. Align horizontally to its border, but vertically to the title band.
    local metric = UI.Skin.Metric
    local band = flat and metric("titleH") or (metric("winTop") or 28)
    local titleRight = plaque and plaque:GetRight() or (flat and titleLeft + tw or center + tw / 2)
    pill:SetHeight(math.min(pill:GetHeight(), band - 4))
    pill:ClearAllPoints()
    pill:SetPoint("LEFT", f, "TOPLEFT", titleRight - fl + PILL_GAP, -band / 2)
    pill:SetFrameLevel(f:GetFrameLevel() + 20)
  end
end

-- The logo is the Goblinomics switch: the portrait medallion (portrait skins: the head is part of the window's
-- PortraitContainer under the frame's own ring, the button only sits over it), the corner medallion of the flat
-- chrome (a disc over the window's top-left corner), or a small circle at the left of a plain title bar. The title
-- starts after it, and the nav tabs start right of it (the view's nav inset). At the right, the settings cog sits
-- left of close, so the nav row is left to the tabs and range buttons. Runs at build, after a skin change and on
-- every mode switch (the window keeps its size).
local PORTRAIT_RIGHT = 56 -- the portrait medallion's right edge, from the window's left edge
local NAV_GAP = 2 -- between the flat corner medallion's right edge and the first tab

-- First-run pointer at the logo: "<--- click me for Goblinomics mode" right of the medallion on a dark strip, its
-- text nudging toward the medallion, until the player has used Goblinomics (A.Mode.Used: the medallion, the pointer
-- itself, /fal pro on, the Options check box or the AH panel switch set settings.goblinHintSeen). The strip stays in
-- the title bar: in the flat bar, with the title moved right of it; else in the band above the nav tabs, its bottom
-- on their top, and fitTitle keeps the plaque right of it. Runs from dock and on a text size change.
local HINT_TEXT = L["<--- click me for Goblinomics mode"]
local HINT_NUDGE, HINT_PERIOD = 4, 1.4 -- px toward the medallion, seconds per nudge
local HINT_PAD = 10 -- the text's inset in the strip; the nudge moves the text, the strip holds still under the mouse

local function placeHintText(h, dx)
  dx = math.floor(dx * 4 + 0.5) / 4 -- quarter pixels: the nudge re-anchors only when it moves enough to show
  if h.dx == dx then return end
  h.dx = dx
  h.text:ClearAllPoints()
  h.text:SetPoint("LEFT", h, "LEFT", HINT_PAD - dx, 0)
end

local placeLastScan -- below: the last scan, right of the pointer
local function updateHint(f)
  local h, gob = f.gobHint, f.gob
  local flat = f.flatChrome and f.flatChrome.close:IsShown()
  local show = gob and f.hintX and not A.Mode.Used()
  if show then
    local S = UI.Skin
    if not h then
      h = CreateFrame("Button", nil, f)
      h.bg = h:CreateTexture(nil, "BACKGROUND")
      h.bg:SetAllPoints()
      h.bg:SetColorTexture(0, 0, 0, 0.82)
      h.text = h:CreateFontString(nil, "OVERLAY", S.FONT_NORMAL) -- the game's gold
      h.text:SetText(HINT_TEXT)
      placeHintText(h, 0)
      h.t = 0
      h:SetScript("OnClick", function() A.Mode.Set(true) end)
      h:SetScript("OnUpdate", function(self, dt)
        self.t = (self.t + (dt or 0)) % HINT_PERIOD
        placeHintText(self, HINT_NUDGE * (1 - math.cos(self.t / HINT_PERIOD * 2 * math.pi)) / 2)
      end)
      f.gobHint = h
    end
    local w = math.ceil(h.text:GetStringWidth()) + 2 * HINT_PAD
    h:ClearAllPoints()
    if flat then
      local bar = S.Metric("titleH")
      h:SetSize(w, bar - 4)
      h:SetPoint("LEFT", f, "TOPLEFT", f.hintX, -bar / 2)
    else
      local top = S.Metric("winTop") or 28
      h:SetSize(w, math.min(math.ceil(h.text:GetStringHeight()) + 8, top - 4))
      h:SetPoint("BOTTOMLEFT", f, "TOPLEFT", f.hintX, 2 - top)
    end
    h:SetFrameLevel(gob:GetFrameLevel() + 2)
    h:Show()
  elseif h then
    h:Hide()
  end
  placeLastScan(f)
end

-- "Last scan 10 min" in the title bar, right of the logo and of its first-run pointer while that shows, in the gold
-- amount's font and colour and centred on the same line as the right-hand group (gold, ?, cog): how long ago
-- Auctionator last started a scan (History.LastScanTime), in minutes under an hour, else in whole hours; empty when
-- Auctionator never scanned. Read again when the window shows, every SCAN_TICK seconds while it does and after each
-- Auctionator scan; the title keeps clear of it (fitTitle). Placed by updateHint.
local SCAN_TICK = 15

local function lastScanText()
  local t = A.History.LastScanTime()
  if not t then return "" end
  local m = math.max(0, math.floor((time() - t) / 60))
  return L["Last scan %s"]:format(m < 60 and L["%d min"]:format(m) or L["%s h"]:format(tostring(math.floor(m / 60))))
end

local function refreshLastScan(f)
  if lastScanText() ~= f.lastScan.shown then placeLastScan(f) end
end

function placeLastScan(f)
  local gob, h, S = f.gob, f.gobHint, UI.Skin
  if not gob then return end
  local ls = f.lastScan
  if not ls then
    ls = CreateFrame("Frame", nil, f)
    ls.text = S.Text(ls, S.FONT_SMALL, "LEFT", S.C.text) -- as the gold amount (LedgerView)
    ls.text:SetPoint("LEFT", ls, "LEFT", 0, 0)
    ls.t = 0
    ls:SetScript("OnUpdate", function(self, dt)
      self.t = self.t + (dt or 0)
      if self.t >= SCAN_TICK then self.t = 0; refreshLastScan(f) end
    end)
    f.lastScan = ls
    f:HookScript("OnShow", function() refreshLastScan(f) end)
    A.History.RegisterForScanComplete(function() refreshLastScan(f) end)
  end
  ls.shown = lastScanText()
  ls.text:SetText(ls.shown)
  ls:SetWidth(math.max(1, math.ceil(ls.text:GetStringWidth())))
  local hint = h and h:IsShown() and h
  local flat = f.flatChrome and f.flatChrome.close:IsShown()
  ls:ClearAllPoints()
  ls:SetFrameLevel(gob:GetFrameLevel() + 2)
  -- the right-hand group's line: the cog's centre (dock anchors the ? and the gold to it), from the window's top;
  -- before the window has a position, the middle of the bar
  local gear, top = f.gear, flat and S.Metric("titleH") or S.Metric("winTop") or 28
  local ft, gt, gb = f:GetTop(), gear and gear:GetTop(), gear and gear:GetBottom()
  local mid = (ft and gt and gb) and (gt + gb) / 2 - ft or -top / 2
  ls:SetHeight(math.min(math.ceil(ls.text:GetStringHeight()) + 8, top - 4))
  ls:SetPoint("LEFT", f, "TOPLEFT", hint and f.hintX + hint:GetWidth() + 8 or f.hintX or 36, mid)
  if flat then
    f.flatTitle:ClearAllPoints()
    if ls.shown ~= "" then f.flatTitle:SetPoint("LEFT", ls, "RIGHT", 8, 0)
    elseif hint then f.flatTitle:SetPoint("LEFT", hint, "RIGHT", 8, 0)
    else f.flatTitle:SetPoint("LEFT", gob, "RIGHT", 6, 0) end
  end
  fitTitle(f)
end

local function dock(f)
  local gob = f.gob
  if not gob then return end
  local fc = f.flatChrome
  local flat = fc and fc.close:IsShown()
  local close = (flat and fc.close) or f.CloseButton
  -- above the frame's own chrome (NineSlice border, title bar), which sits on child frames
  local lvl = f:GetFrameLevel()
  for _, k in ipairs({ "NineSlice", "TitleContainer", "PortraitContainer", "CloseButton", "Bg", "TopTileStreaks" }) do
    local c = f[k]
    if c and c.GetFrameLevel then lvl = math.max(lvl, c:GetFrameLevel()) end
  end
  gob:SetFrameLevel(lvl + 5)
  gob:ClearAllPoints()
  local S = UI.Skin
  local right = 0 -- the medallion's right edge from the window's left edge; the nav tabs start NAV_GAP after it
  local hintX = 36 -- the first-run pointer's left edge (updateHint): past the plain circle
  if flat then
    local titleH = S.Metric("titleH")
    local d, c = S.CornerGeometry(titleH)
    gob:SetCorner(titleH)
    gob:SetPoint("CENTER", f, "TOPLEFT", c, -c)
    right = c + d / 2 + NAV_GAP
    hintX = right + 4
  elseif S.theme.chrome.portrait then
    local pt = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
    if pt then gob:SetPortrait(pt:GetParent(), pt) -- older templates keep the portrait on the frame itself
      right = PORTRAIT_RIGHT
      hintX = right + 10 -- past the frame's ring art
    else
      gob:SetDiameter(56)
      gob:SetPoint("CENTER", f, "TOPLEFT", 24, -22)
      right = PORTRAIT_RIGHT
      hintX = right + 4
    end
  else
    gob:SetDiameter(22)
    gob:SetPoint("LEFT", f, "TOPLEFT", 10, -12)
  end
  f.hintX = hintX
  if f.view then f.view:SetNavInset(math.max(0, right - S.Metric("winPad"))) end
  local gear = f.gear
  if gear then
    gear:ClearAllPoints()
    if close then gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
    else gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -32, -4) end
    gear:SetFrameLevel(lvl + 5)
    local edge = gear
    if f.help then -- Help (?) left of the cog
      f.help:ClearAllPoints()
      f.help:SetPoint("RIGHT", gear, "LEFT", -2, 0)
      f.help:SetFrameLevel(lvl + 5)
      edge = f.help
    end
    if f.gold then
      f.gold:ClearAllPoints()
      f.gold:SetPoint("RIGHT", edge, "LEFT", -8, 0)
      f.gold:SetFrameLevel(lvl + 5)
    end
  end
  updateHint(f)
  fitTitle(f)
end

-- Portrait/plaque (or flat chrome) per the theme, the window's size and the view's insets to match (Skin.Metric:
-- winTop, winPad, winBottom). The size is the one the player dragged it to (settings.windowSize), else 960 x
-- (560 + title bar), never under MIN_W x MIN_H. The view starts right under the title bar; with the portrait shown its
-- nav tabs start right of the medallion instead (dock). Runs at build and again whenever the skin changes.
local function layout(f)
  local S = UI.Skin
  S.DecorateWindow(f)
  local top = S.Metric("winTop") or 28
  local pad = S.Metric("winPad")
  local size = UI.Settings().windowSize
  f:SetSize(math.max(MIN_W, size and size.w or 960), math.max(MIN_H, size and size.h or 560 + top))
  setTitle(f, f.titleText or "Forever Auctionator Ledger")
  if f.view then
    f.view.frame:ClearAllPoints()
    f.view.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -top)
    f.view.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, S.Metric("winBottom"))
  end
  dock(f)
end

local function create()
  local f
  for _, template in ipairs({ "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
    local ok, frame = pcall(CreateFrame, "Frame", FRAME_NAME, UIParent, template)
    if ok and frame then f = frame; break end
  end
  if not f then error("no usable frame template") end

  f:SetFrameStrata("HIGH")
  -- Toplevel: comes to the front when shown or clicked, so other addon windows in the
  -- same strata don't interleave with ours (their text showing through our panels).
  f:SetToplevel(true)
  f:HookScript("OnShow", function(self) self:Raise() end)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing(); savePosition(self)
  end)
  pcall(ButtonFrameTemplate_HidePortrait, f)
  pcall(ButtonFrameTemplate_HideButtonBar, f)
  UI.Skin.Activate()
  layout(f)
  f:SetScale(A.Settings.Scale(UI.Settings()))
  restorePosition(f)
  local close = f.CloseButton or (f.TitleContainer and f.TitleContainer.CloseButton)
  if close then close:SetScript("OnClick", function() f:Hide() end) end
  if f.Inset then f.Inset:Hide() end -- the pages draw their own dark panels

  local view = UI.CreateLedgerView(f, {
    onTitle = function(t) setTitle(f, t) end,
    placeMode = function(gob) gob:SetParent(f); f.gob = gob end,
    placeGear = function(gear, help) f.gear, f.help = gear, help end,
    placeGold = function(gold) f.gold = gold; gold:HookScript("OnShow", function() fitTitle(f) end)
      gold:HookScript("OnHide", function() fitTitle(f) end) end,
    onPage = function(key) if key == "market" and f.peek then f.peek:Close() end end, -- Market shows the item itself
  })
  f.view = view
  layout(f)
  -- Resize grip in the bottom-right corner: a triangle of dots in the theme's label colour (gold on hover). Dragging
  -- it keeps the top-left corner in place; the new size and position are saved when the drag ends.
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
  local grip = CreateFrame("Button", nil, f)
  grip:SetSize(14, 14)
  grip:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
  grip:SetFrameLevel(f:GetFrameLevel() + 50)
  grip.dots = {}
  for col = 0, 2 do
    for row = 0, 2 do
      if col + row >= 2 then
        local dot = grip:CreateTexture(nil, "OVERLAY")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", grip, "BOTTOMRIGHT", -2 - (2 - col) * 4, 2 + (2 - row) * 4)
        UI.Skin.SetColor(dot, UI.Skin.C.label, 0.8)
        grip.dots[#grip.dots + 1] = dot
      end
    end
  end
  local function tint(c, a) for _, dot in ipairs(grip.dots) do UI.Skin.SetColor(dot, c, a) end end
  grip:SetScript("OnEnter", function() tint(UI.Skin.C.gold, 1) end)
  grip:SetScript("OnLeave", function() tint(UI.Skin.C.label, 0.8) end)
  grip:RegisterForDrag("LeftButton")
  grip:SetScript("OnDragStart", function() f:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnDragStop", function()
    f:StopMovingOrSizing(); saveSize(f); savePosition(f)
  end)
  f.grip = grip
  UI.Skin.OnSkin(function() layout(f) end)
  UI.Skin.OnTextSize(function() updateHint(f); setTitle(f, f.titleText) end) -- the pointer and title measured again
  f:HookScript("OnSizeChanged", function() fitTitle(f) end)
  A.Mode.Subscribe(function() dock(f) end) -- after the view's own subscriber, which moves the gear
  f:Hide()
  UI.Skin.EscapeCloses(FRAME_NAME)
  UI.WindowFade.Watch(f)
  return f
end

function UI.GetWindow()
  if not window and not failed then
    local ok, res = pcall(create)
    if ok then window = res
    else
      failed = true
      local half = _G[FRAME_NAME] -- created before the error: don't leave an empty frame on screen
      if half then half:Hide() end
      UI.LogOnce("window", "could not build the window: " .. tostring(res))
    end
  end
  return window
end

-- Shift-click on an item link (bags, chat) while the window is open opens Market on that item. Skipped while
-- an edit box (chat or any other) has the keyboard, since the link goes into it then. A post-hook: the client's own handling runs first.
local function onItemClick(link)
  if not (window and window:IsShown() and window.view) then return end
  if not (IsShiftKeyDown and IsShiftKeyDown()) or UI.ChatBoxActive() or not A.Modules.On("market") then return end
  if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil then return end -- any edit box: the link goes into it
  local id = type(link) == "string" and A.Util.ItemIDFromLink(link)
  if id then window.view:SetPage("market", tostring(id)) end
end
do
  local name = (HandleModifiedItemClick and "HandleModifiedItemClick") or (ChatEdit_InsertLink and "ChatEdit_InsertLink")
  if name and hooksecurefunc then pcall(hooksecurefunc, name, function(link) pcall(onItemClick, link) end) end
end

function UI.Toggle()
  local f = UI.GetWindow()
  if not f then return end
  if f:IsShown() then f:Hide() else f:Show() end
end

-- Open the standalone window on one of the nav pages (UI.PAGES keys). Returns false for an unknown page.
function UI.OpenPage(key)
  local sniper = key == "sniper"
  local mod = sniper and "sniper" or A.Modules.ForPage(UI.PageKey(key))
  if mod and not A.Modules.On(mod) then A.Modules.Tell(mod); return true end
  key = UI.PageKey(key)
  local f = UI.GetWindow()
  if not (f and f.view and f.view:HasPage(key)) then return false end -- SetPage builds the page, and only when the mode shows it
  f:Show()
  if sniper then f.view:SetTrade("snipe") else f.view:SetPage(key) end
  return true
end

-- Open the window on an item (Market view). key: a Market key ("2589", "n:Linen Cloth") or an itemID. The AH panel
-- rows, the peek's Open in Market and Shift-click on an item row (UI.ShowItem) call this.
function UI.OpenItem(key)
  if not A.Modules.On("market") then return A.Modules.TellOnce("market") end
  local f = UI.GetWindow()
  if not (f and f.view) then return end
  f:Show()
  f.view:SetPage("market", key and tostring(key) or nil)
end

-- Show an item in the peek beside the window (UI/ItemPeek.lua); the page stays. On the Market page it selects the
-- item there instead.
function UI.PeekItem(key)
  if not A.Modules.On("market") then return A.Modules.TellOnce("market") end
  local f = UI.GetWindow()
  if not (f and f.view) then return end
  f:Show()
  if f.view.page == "market" then return f.view:SetPage("market", tostring(key)) end
  f.peek = f.peek or UI.CreateItemPeek(f)
  f.peek:Open(tostring(key))
end

-- An item row's click (Bags, Activity, Stats, Goldmaking lists): Shift-click opens Market on the item, a plain
-- click peeks at it.
function UI.ShowItem(key)
  if IsShiftKeyDown and IsShiftKeyDown() then return UI.OpenItem(key) end
  UI.PeekItem(key)
end

-- Window back to its default size in the centre of the screen.
function UI.ResetWindow()
  local s = UI.Settings()
  s.window, s.windowSize = nil, nil
  UI.ApplyWindow()
end

-- Window scale, size and position from the settings (after a reset, a restore or a profile switch). The scale comes
-- first: the saved position is in the window's own scale.
function UI.ApplyWindow()
  if not window then return end
  window:SetScale(A.Settings.Scale(UI.Settings()))
  layout(window); restorePosition(window)
end

-- Apply settings.scale to the window (it keeps its centre where it was on screen) and the Auction
-- House side panel.
function UI.ApplyScale()
  local scale = A.Settings.Scale(UI.Settings())
  if window and window:GetScale() ~= scale then
    local cx, cy = window:GetCenter()
    local old = window:GetScale()
    window:SetScale(scale)
    if cx and cy and old and old > 0 then
      window:ClearAllPoints()
      window:SetPoint("CENTER", UIParent, "BOTTOMLEFT", cx * old / scale, cy * old / scale)
      savePosition(window)
    end
  end
  UI.ApplyAHPanelScale()
end

-- Key binding target (Bindings.xml).
function AHLedger_ToggleWindow() UI.Toggle() end


-- Standalone movable, resizable window hosting the ledger view.
local A = AHLedger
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
local function setTitle(f, text)
  f.titleText = text
  if f.plaque then f.plaque:SetText(text) end
  if f.flatTitle then f.flatTitle:SetText(text) end
  if f.SetTitle then f:SetTitle(text)
  elseif f.TitleText then f.TitleText:SetText(text)
  elseif f.TitleContainer and f.TitleContainer.TitleText then f.TitleContainer.TitleText:SetText(text) end
  fitTitle(f)
end

-- The title must fit between the logo (the Goblinomics switch, left) and the gold or cog (right): the title
-- text is the longest of the full title, the title without the addon name and the page name alone that fits (centered
-- plaque: twice the smaller side room around its centre; flat title: from its left edge to the cog), or none at all.
function fitTitle(f)
  local full = f.titleText
  local plaque = f.plaque and f.plaque:IsShown() and f.plaque
  local flat = not plaque and f.flatTitle and f.flatTitle:IsShown() and f.flatTitle
  local fs = plaque and plaque.text or flat or f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
  if not full or not fs then return end
  f.titleFS, f.titleFlat = fs, flat and true or false -- (the smoke test measures what is drawn)
  local gob, gear = f.gob, f.gear
  local right = f.gold and f.gold:IsShown() and f.gold or gear
  local fl, gearL = f:GetLeft(), right and right:GetLeft()
  if not fl or not gearL then return end
  local gobR = gob and gob:GetLeft() and gob:GetLeft() + gob:GetWidth() or fl -- the logo's right edge
  local host = (not plaque and not flat and f.TitleContainer) or f
  local center = (host:GetLeft() or fl) + host:GetWidth() / 2
  local room
  if flat then room = gearL - 8 - (flat:GetLeft() or gobR)
  else room = 2 * math.min(center - gobR, gearL - center) - 16 end
  local function put(t)
    if plaque then plaque:SetText(t) else fs:SetText(t) end
  end
  local pick = ""
  for _, cand in ipairs({ full, (full:gsub("^Forever Auctionator ", "")), full:match(" %- (.+)$") or "" }) do
    fs:SetText(cand)
    if cand ~= "" and (fs:GetStringWidth() or 0) <= room then pick = cand; break end
  end
  put(pick)
  if plaque then plaque:SetWidth(math.max(1, math.min(plaque:GetWidth(), room))) end
end

-- The logo is the Goblinomics switch: the portrait medallion (portrait skins: the head is part of the window's
-- PortraitContainer, the button sits over it and draws the base ring that hides the frame's square corner), the corner
-- medallion of the flat chrome (a disc over the window's top-left corner), or a small circle at the left of a plain
-- title bar. The title starts after it, and the nav tabs start right of it (the view's nav inset). At the right, the
-- settings cog sits left of close, so the nav row is left to the tabs and range buttons. Runs at build, after a skin
-- change, on every mode switch and when the window is shown (the window keeps its size).
local PORTRAIT_RIGHT = 56 -- the least room the portrait medallion leaves at the nav's left, from the window's left edge
local NAV_GAP = 2 -- between the medallion's right edge and the first tab

-- Room the nav leaves at its left for the medallion: the right edge of its base ring at the nav's top row (the ring
-- is widest at the portrait's centre line, above the nav), never under PORTRAIT_RIGHT.
local function portraitRight(f, pt, gob)
  local ro = gob.ringOuter
  local fl, ft, pl, pb, pw, ph = f:GetLeft(), f:GetTop(), pt:GetRect()
  if not (ro and fl and ft and pl and pw) then return PORTRAIT_RIGHT end
  local cx, depth = pl + pw / 2 - fl, ft - (pb + ph / 2) -- the centre, from the window's left and top
  local dy = math.max(0, (UI.Skin.Metric("winTop") or 28) - depth)
  if dy >= ro then return PORTRAIT_RIGHT end
  return math.max(PORTRAIT_RIGHT, math.ceil(cx + math.sqrt(ro * ro - dy * dy)) + NAV_GAP)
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
  if flat then
    local titleH = S.Metric("titleH")
    local d, c = S.CornerGeometry(titleH)
    gob:SetCorner(titleH)
    gob:SetPoint("CENTER", f, "TOPLEFT", c, -c)
    right = c + d / 2 + NAV_GAP
    f.flatTitle:ClearAllPoints()
    f.flatTitle:SetPoint("LEFT", gob, "RIGHT", 6, 0)
  elseif S.theme.chrome.portrait then
    local pt = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
    if pt then -- older templates keep the portrait on the frame itself
      gob:SetPortrait(pt:GetParent(), pt, f.NineSlice or f)
      right = portraitRight(f, pt, gob)
    else
      gob:SetDiameter(56)
      gob:SetPoint("CENTER", f, "TOPLEFT", 24, -22)
      right = PORTRAIT_RIGHT
    end
  else
    gob:SetDiameter(22)
    gob:SetPoint("LEFT", f, "TOPLEFT", 10, -12)
  end
  if f.view then f.view:SetNavInset(math.max(0, right - S.Metric("winPad"))) end
  local gear = f.gear
  if gear then
    gear:ClearAllPoints()
    if close then gear:SetPoint("RIGHT", close, "LEFT", -6, 0)
    else gear:SetPoint("TOPRIGHT", f, "TOPRIGHT", -32, -4) end
    gear:SetFrameLevel(lvl + 5)
    if f.gold then
      f.gold:ClearAllPoints()
      f.gold:SetPoint("RIGHT", gear, "LEFT", -8, 0)
      f.gold:SetFrameLevel(lvl + 5)
    end
  end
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
    placeGear = function(gear) f.gear = gear end,
    placeGold = function(gold) f.gold = gold; gold:HookScript("OnShow", function() fitTitle(f) end)
      gold:HookScript("OnHide", function() fitTitle(f) end) end,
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
  UI.Skin.OnTextSize(function() setTitle(f, f.titleText) end) -- the title is measured again at the new size
  f:HookScript("OnSizeChanged", function() fitTitle(f) end)
  f:HookScript("OnShow", function() dock(f) end) -- the portrait ring is sized from rectangles a hidden window lacks
  A.Mode.Subscribe(function() dock(f) end) -- after the view's own subscriber, which moves the gear
  f:Hide()
  table.insert(UISpecialFrames, FRAME_NAME)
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
-- a chat edit box is open, since the link goes into it then. A post-hook: the client's own handling runs first.
local function onItemClick(link)
  if not (window and window:IsShown() and window.view) then return end
  if not (IsShiftKeyDown and IsShiftKeyDown()) or UI.ChatBoxActive() then return end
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
  key = UI.PageKey(key)
  local f = UI.GetWindow()
  if not (f and f.view and f.view.pages[key]) then return false end
  f:Show()
  f.view:SetPage(key)
  return true
end

-- Window back to its default size in the centre of the screen.
function UI.ResetWindow()
  local s = UI.Settings()
  s.window, s.windowSize = nil, nil
  if window then layout(window); restorePosition(window) end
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


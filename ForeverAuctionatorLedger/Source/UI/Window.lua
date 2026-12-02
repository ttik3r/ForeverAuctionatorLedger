-- Standalone movable window hosting the ledger view.
local A = AHLedger
local UI = A.UI

local FRAME_NAME = "AHLedgerWindow"
local window, failed

local function savePosition(f)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then UI.Settings().window = { point = point, relPoint = relPoint, x = x, y = y } end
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

local function setTitle(f, text)
  f.titleText = text
  if f.plaque then f.plaque:SetText(text) end
  if f.flatTitle then f.flatTitle:SetText(text) end
  if f.SetTitle then f:SetTitle(text)
  elseif f.TitleText then f.TitleText:SetText(text)
  elseif f.TitleContainer and f.TitleContainer.TitleText then f.TitleContainer.TitleText:SetText(text) end
end

-- Portrait/plaque (or flat chrome) per the theme, window height and the view's insets to match (Skin.Metric:
-- winTop, winPad, winBottom). Runs at build and again whenever the skin changes.
local function layout(f)
  local S = UI.Skin
  local portrait = S.DecorateWindow(f)
  local top = S.Metric("winTop") or (portrait and 62 or 30) -- room for the portrait medallion
  local pad = S.Metric("winPad")
  f:SetSize(960, 530 + top)
  setTitle(f, f.titleText or "Forever Auctionator Ledger")
  if f.view then
    f.view.frame:ClearAllPoints()
    f.view.frame:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -top)
    f.view.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, S.Metric("winBottom"))
  end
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

  local view = UI.CreateLedgerView(f, { onTitle = function(t) setTitle(f, t) end })
  f.view = view
  layout(f)
  UI.Skin.OnSkin(function() layout(f) end)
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

-- Window back to the centre of the screen.
function UI.ResetPosition()
  UI.Settings().window = nil
  if window then restorePosition(window) end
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


-- Tiny draggable minimap button (no libraries). Angle and visibility live in
-- AHLEDGER_DB.settings.minimap. Clients with the Addon Compartment already list the addon there
-- (.toc AddonCompartmentFunc), so the button is hidden by default on them; the setting overrides.
local A = AHLedger
local UI = A.UI

local button

local function settings()
  local s = UI.Settings()
  s.minimap = s.minimap or {}
  local m = s.minimap
  -- Before the compartment default, Settings saved hide = false for everyone who opened it.
  -- Drop that once so the default applies; an explicit choice made after this is kept.
  if not m.v2 then
    if m.hide == false then m.hide = nil end
    m.v2 = true
  end
  return m
end

local function place()
  local angle = math.rad(settings().angle or 215)
  local radius = Minimap:GetWidth() / 2 + 5
  button:ClearAllPoints()
  button:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * radius, math.sin(angle) * radius)
end

local function onDragUpdate()
  local cx, cy = Minimap:GetCenter()
  local scale = Minimap:GetEffectiveScale()
  local mx, my = GetCursorPosition()
  settings().angle = math.deg(math.atan2(my / scale - cy, mx / scale - cx))
  place()
end

local function create()
  local b = CreateFrame("Button", "AHLedgerMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp")
  b:RegisterForDrag("LeftButton")
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  local icon = b:CreateTexture(nil, "BACKGROUND")
  icon:SetTexture(UI.LOGO) -- already round: no crop, fills the ring
  icon:SetSize(25, 25)
  icon:SetPoint("TOPLEFT", 4, -3)
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b:SetScript("OnClick", function()
    if IsShiftKeyDown() then UI.ToggleSettings() else UI.Toggle() end
  end)
  b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", onDragUpdate) end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Forever Auctionator Ledger")
    GameTooltip:AddLine("Click: open the ledger", 1, 1, 1)
    GameTooltip:AddLine("Shift-click: settings", 1, 1, 1)
    GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

function UI.MinimapHidden()
  local h = settings().hide
  if h == nil then return AddonCompartmentFrame ~= nil end
  return h
end

function UI.SetMinimapShown(shown)
  settings().hide = not shown
  UI.UpdateMinimap()
end

function UI.UpdateMinimap()
  if not button then return end
  if UI.MinimapHidden() then button:Hide() else button:Show(); place() end
end

function UI.ToggleMinimap()
  UI.SetMinimapShown(UI.MinimapHidden())
  A.Print(UI.MinimapHidden() and "minimap button hidden" or "minimap button shown")
end

A.OnReady(function()
  button = create()
  UI.UpdateMinimap()
end)

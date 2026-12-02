-- Tiny draggable minimap button (no libraries), the addon's only minimap icon (no Addon
-- Compartment entry). Angle and visibility live in AHLEDGER_DB.settings.minimap.
local A = AHLedger
local UI = A.UI

local button

local function settings()
  local s = UI.Settings()
  s.minimap = s.minimap or {}
  s.minimap.v2 = nil -- left by an earlier build
  return s.minimap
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
  icon:SetTexture(UI.MINIMAP_ICON)
  icon:SetSize(20, 20)
  icon:SetPoint("TOPLEFT", 7, -5)
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b:SetScript("OnClick", function()
    if IsShiftKeyDown() then UI.ToggleSettings() else UI.Toggle() end
  end)
  b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", onDragUpdate) end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Forever Auctionator Ledger")
    -- AH profit (net cash flow, as the Ledger page shows it) over the same ranges as the range chips
    if A.DB.ready then
      local db, now = A.DB.Get(), time()
      for _, r in ipairs({ { "today", "Today" }, { "7d", "Last 7 days" }, { "30d", "Last 30 days" } }) do
        local ok, T = pcall(A.Query.Totals, db, r[1], nil, now)
        local net = ok and T and T.net
        if net then
          local g = net >= 0 and { 0.3, 1, 0.4 } or { 1, 0.35, 0.3 }
          GameTooltip:AddDoubleLine(r[2] .. " profit", (net < 0 and "-" or "") .. A.Util.Coins(math.abs(net), true), 1, 1, 1, g[1], g[2], g[3])
        end
      end
      -- mail with items or gold about to expire, per character (Recorder/MailExpiry)
      local ME = A.MailExpiry
      if ME.Enabled(db.settings) then
        local ok, due = pcall(ME.Due, db, now, ME.Days(db.settings))
        for _, d in ipairs(ok and due or {}) do
          GameTooltip:AddDoubleLine(ME.Name(d.char) .. ": " .. ME.What(d), (d.count == 1 and "expires in " or "first in ") .. ME.Left(d.first), 1, 1, 1, 1, 0.6, 0.2)
        end
      end
      GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine("Click: open the ledger", 1, 1, 1)
    GameTooltip:AddLine("Shift-click: settings", 1, 1, 1)
    GameTooltip:AddLine("Drag: move this button", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

function UI.MinimapHidden()
  return settings().hide == true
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

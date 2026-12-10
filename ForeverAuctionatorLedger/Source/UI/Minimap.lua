-- Tiny draggable minimap button (no libraries), the addon's only minimap icon (no Addon
-- Compartment entry). The angle lives in AHLEDGER_DB.settings.minimap; whether it shows is the Minimap button module.
local A = AHLedger
local L = A.L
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
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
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
  b:SetScript("OnClick", function(self, mouse)
    if mouse == "RightButton" then
      UI.OpenMenu(self, function(_, root)
        root:CreateTitle("Forever Auctionator Ledger")
        root:CreateButton(L["Ledger"], function() UI.Toggle() end)
        root:CreateButton(L["Disenchant helper"], function() UI.OpenDisenchant() end)
        if A.Modules.On("shopping") then root:CreateButton(L["Shopping list"], function() UI.OpenShopping() end) end
        root:CreateButton(L["Settings"], function() UI.ToggleSettings() end)
      end)
      return
    end
    if IsShiftKeyDown() then UI.ToggleSettings() else UI.Toggle() end
  end)
  b:SetScript("OnDragStart", function(self) self:SetScript("OnUpdate", onDragUpdate) end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Forever Auctionator Ledger")
    -- AH net (cash flow, as the Ledger page shows it) over the same ranges as the range chips
    if A.DB.ready then
      local db, now = A.DB.Get(), time()
      for _, r in ipairs({ { "today", L["%s net"]:format(L["Today"]) }, { "1d", L["%s net"]:format(L["Last 24 hours"]) }, { "7d", L["%s net"]:format(L["Last 7 days"]) }, { "30d", L["%s net"]:format(L["Last 30 days"]) } }) do
        local ok, T = pcall(A.Query.Totals, db, r[1], nil, now)
        local net = ok and T and T.net
        if net then
          local g = net >= 0 and { 0.3, 1, 0.4 } or { 1, 0.35, 0.3 }
          GameTooltip:AddDoubleLine(r[2], (net < 0 and "-" or "") .. A.Util.Coins(math.abs(net), true), 1, 1, 1, g[1], g[2], g[3])
        end
      end
      -- mail with items or gold about to expire, per character (Recorder/MailExpiry)
      local ME = A.MailExpiry
      if A.Modules.On("mailexpiry") then
        local ok, due = pcall(ME.Due, db, now, ME.Days(db.settings))
        for _, d in ipairs(ok and due or {}) do
          GameTooltip:AddDoubleLine(ME.Name(d.char) .. ": " .. ME.What(d), (d.count == 1 and L["expires in %s"] or L["first in %s"]):format(ME.Left(d.first)), 1, 1, 1, 1, 0.6, 0.2)
        end
      end
      GameTooltip:AddLine(" ")
    end
    GameTooltip:AddLine(L["Click: open the ledger"], 1, 1, 1)
    GameTooltip:AddLine(L["Shift-click: settings"], 1, 1, 1)
    GameTooltip:AddLine(L["Right-click: menu"], 1, 1, 1)
    GameTooltip:AddLine(L["Drag: move this button"], 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return b
end

function UI.UpdateMinimap()
  if not button then return end
  if A.Modules.On("minimap") then button:Show(); place() else button:Hide() end
end

function UI.ToggleMinimap()
  local on = not A.Modules.On("minimap")
  A.Modules.Set("minimap", on)
  A.Print(on and L["minimap button shown"] or L["minimap button hidden"])
end

A.OnReady(function()
  button = create()
  UI.UpdateMinimap()
end)
A.Modules.Subscribe(function() UI.UpdateMinimap() end)

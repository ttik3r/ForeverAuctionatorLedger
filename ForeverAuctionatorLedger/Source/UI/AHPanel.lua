-- Side panel docked to the right edge of the Auction House window: today's net, open postings and
-- the latest activity. Its own frame on UIParent, anchored to the AH frame (the AH frame is only
-- read and hooked, never written to). Closed with its X until the next AH visit; switched off with
-- settings.ahPanel.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U = A.Query, A.Util

local PANEL_W, GAP = 240, 2
local MAX_ROWS, ROW_H = 24, 34
local TOP_H, KPI_H, BTN_H = 30, 72, 24

local panel, failed
local dismissed, hooked = false, false

local function ahFrame() return type(AuctionHouseFrame) == "table" and AuctionHouseFrame or nil end

local function build()
  local f = S.Panel(UIParent, { title = "Ledger", tex = true })
  f:SetWidth(PANEL_W)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:Hide()
  f.rows, f.events = {}, {}

  local close = S.Button(f, "X", 20, 18, function() dismissed = true; f:Hide() end)
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -6)

  f.today = S.Kpi(f)
  f.today:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -TOP_H)
  f.today:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -TOP_H)
  f.today:SetHeight(KPI_H)
  f.onAH = S.Kpi(f)
  f.onAH:SetPoint("TOPLEFT", f.today, "BOTTOMLEFT", 0, -4)
  f.onAH:SetPoint("TOPRIGHT", f.today, "BOTTOMRIGHT", 0, -4)
  f.onAH:SetHeight(KPI_H)

  f.head = S.Label(f, "Recent activity")
  f.head:SetPoint("TOPLEFT", f.onAH, "BOTTOMLEFT", 4, -10)
  local rule = S.Divider(f, C.gold, 0.28)
  rule:SetPoint("TOPLEFT", f.head, "BOTTOMLEFT", -4, -4)
  rule:SetPoint("RIGHT", f, "RIGHT", -6, 0)

  local open = S.Button(f, "Open Ledger", 100, BTN_H, function() UI.Toggle() end)
  open:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 6)
  open:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)

  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -2)
  f.list:SetPoint("BOTTOMRIGHT", open, "TOPRIGHT", 0, 6)

  for i = 1, MAX_ROWS do
    local r = CreateFrame("Button", nil, f.list)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    r:GetHighlightTexture():SetVertexColor(C.hi[1], C.hi[2], C.hi[3], C.hi[4])
    r.icon = S.Icon(r, 18)
    r.icon:SetPoint("TOPLEFT", r, "TOPLEFT", 4, -3)
    r.ago = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.ago:SetPoint("TOPRIGHT", r, "TOPRIGHT", -4, -5)
    r.ago:SetWidth(48)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.ago, "LEFT", -4, 0)
    r.name:SetPoint("TOP", r, "TOP", 0, -5)
    r.badge = S.Badge(r, 52)
    r.badge:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 28, 2)
    r.amount = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.amount:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -4, 4)
    r.qty = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.qty:SetPoint("LEFT", r.badge, "RIGHT", 6, 0)
    r:SetScript("OnClick", function(self)
      local e = self.e
      if not e then return end
      if e.itemID then UI.OpenItem(e.itemID) else UI.OpenPage("activity") end
    end)
    r:SetScript("OnEnter", function(self)
      local e = self.e
      if not (e and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      local shown = e.link and pcall(GameTooltip.SetHyperlink, GameTooltip, e.link)
      if not shown then GameTooltip:SetText(e.itemName or "?") end
      GameTooltip:AddLine("Click to open in the Ledger", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    r:Hide()
    f.rows[i] = r
  end
  f.empty = S.Text(f.list, S.FONT_DISABLE, "CENTER")
  f.empty:SetPoint("TOP", f.list, "TOP", 0, -24)
  f.empty:SetWidth(PANEL_W - 40)
  f.empty:SetWordWrap(true)
  f.empty:SetText("No activity recorded yet")
  return f
end

local function render(f)
  local now = time()
  local n = math.max(0, math.min(MAX_ROWS, math.floor(((f.list:GetHeight() or 0) + 0.5) / ROW_H)))
  if (f.list:GetHeight() or 0) <= 0 then n = 8 end
  for i, r in ipairs(f.rows) do
    local e = i <= n and f.events[i] or nil
    r.e = e
    r:SetShown(e ~= nil)
    if e then
      r.ago:SetText(U.Ago(now - (e.t or now)))
      r.badge:SetKind(e.kind)
      r.icon:Set(e.itemID or e.link, e.itemName)
      r.name:SetText(S.ItemName(e.itemName, e.itemID, e.link))
      r.qty:SetText("x" .. (e.qty or 1))
      r.amount:SetText(e.amount and S.Signed(e.amount) or S.Color("-", "dim"))
    end
  end
  f.empty:SetShown(#f.events == 0)
end

function UI.RefreshAHPanel()
  local f = panel
  if not (f and f:IsShown() and A.DB.ready) then return end
  local db, now = A.DB.Get(), time()
  local char, extra = UI.state.char, { house = UI.state.house, tagMatch = UI.TagMatcher() }
  local T = Q.Totals(db, "today", char, now, extra)
  local L = Q.OpenListings(db, now, char, extra)
  f.today:Set("Today", S.Signed(T.net), string.format("%d %s", T.soldCount, T.soldCount == 1 and "sale" or "sales"),
    T.net >= 0 and "green" or "red")
  local soon = L.soon > 0 and S.Color(string.format("%d expire within 2h", L.soon), "orange")
    or S.Color("none expire within 2h", "muted")
  f.onAH:Set("On the AH", string.format("%d %s", L.count, L.count == 1 and "posting" or "postings"), soon, "gold")
  f.events = Q.Activity(db, "all", char, now, extra)
  render(f)
end

-- Show or hide to match the AH window, the setting and the X.
function UI.UpdateAHPanel()
  local ah = ahFrame()
  local want = ah ~= nil and ah:IsShown() and not dismissed and UI.Settings().ahPanel ~= false
  if not want then
    if panel then panel:Hide() end
    return
  end
  if not panel and not failed then
    local ok, res = pcall(build)
    if ok then
      panel = res
      panel:SetScript("OnSizeChanged", function(self) render(self) end)
      panel:SetScript("OnShow", function() UI.RefreshAHPanel() end)
      S.OnSkin(function() UI.RefreshAHPanel() end)
    else
      failed = true
      UI.LogOnce("ahpanel", "could not build the Auction House panel: " .. tostring(res))
    end
  end
  if not panel then return end
  panel:SetScale(A.Settings.Scale(UI.Settings()))
  panel:SetFrameStrata(ah:GetFrameStrata())
  panel:ClearAllPoints()
  panel:SetPoint("TOPLEFT", ah, "TOPRIGHT", GAP, 0)
  panel:SetPoint("BOTTOMLEFT", ah, "BOTTOMRIGHT", GAP, 0)
  panel:Show()
  UI.RefreshAHPanel()
end

function UI.ApplyAHPanelScale()
  if panel then panel:SetScale(A.Settings.Scale(UI.Settings())) end
end

function UI.AHPanelFrame() return panel end

local function hookFrame()
  local ah = ahFrame()
  if hooked or not ah then return end
  hooked = true
  ah:HookScript("OnShow", function() dismissed = false; UI.UpdateAHPanel() end)
  ah:HookScript("OnHide", function() UI.UpdateAHPanel() end)
end

A.OnReady(function()
  A.Events.Register("AUCTION_HOUSE_SHOW", function() hookFrame(); dismissed = false; UI.UpdateAHPanel() end)
  A.Events.Register("AUCTION_HOUSE_CLOSED", function() UI.UpdateAHPanel() end)
  hookFrame()
  local pending = false
  A.Data.Subscribe(function()
    if not (panel and panel:IsShown()) or pending then return end
    pending = true -- throttle bursts of records to one refresh
    local function run() pending = false; UI.RefreshAHPanel() end
    if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
  end)
end)

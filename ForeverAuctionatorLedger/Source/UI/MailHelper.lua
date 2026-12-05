-- Mail helper panel (AHL-187): a small frame beside the mailbox's Send Mail tab with one line per route ("Send 14
-- Auction items to Goldbank"; Ledger/MailHelper.lua). A click fills the mail: To: and up to 12 of the route's items;
-- the player presses Send, then clicks the line again for the rest. Shown only while the mailbox is open on its
-- Send Mail tab (MH.SendOpen) and the Mail helper module is on; its X hides it until the mailbox is opened again.
-- Drag it anywhere: the spot is saved (settings.mailPanel), Settings > Mail helper puts it back beside the mail
-- frame. Hover a line for its items; the cog opens Settings > Mail helper.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local MH = A.MailHelper

local W, LINE_H, LINE_GAP, TOP = 300, 24, 4, 26
local panel, failed, hooked
local dismissed = false
local scan

local function sendFrame() return type(SendMailFrame) == "table" and SendMailFrame or nil end
local function mailFrame() return type(MailFrame) == "table" and MailFrame or nil end

-- The saved spot (UIParent), else beside the mail frame's right edge.
local function place(f)
  local p = UI.Settings().mailPanel
  f:ClearAllPoints()
  if type(p) == "table" and p.point then
    f:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
  elseif mailFrame() then
    f:SetPoint("TOPLEFT", mailFrame(), "TOPRIGHT", 2, -24)
  else
    f:SetPoint("CENTER")
  end
end

local function savePosition(f)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then UI.Settings().mailPanel = { point = point, relPoint = relPoint, x = x, y = y } end
end

local function openSettings() if UI.OpenSettings then UI.OpenSettings("mail") end end

local function lineEnter(self)
  if not (GameTooltip and scan) then return end
  local i = self.route
  local r = scan.routes[i]
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText((scan.source and MH.Word(i) or MH.ROUTES[i].label) .. " items")
  for k, e in ipairs(r.items) do
    if k > 12 then GameTooltip:AddLine(string.format("+%d more", #r.items - 12), 0.7, 0.7, 0.7); break end
    GameTooltip:AddLine((e.link or ("item " .. e.itemID)) .. (e.count > 1 and (" x" .. e.count) or ""), 1, 1, 1)
  end
  if #r.items == 0 then GameTooltip:AddLine("None in your bags.", 0.7, 0.7, 0.7) end
  local from = scan.source and ("From your " .. MH.SOURCE_LABEL[scan.source] .. ".")
    or (scan.decides and "No bag addon: the Ledger's sell verdict picks." or "No bag addon found.")
  GameTooltip:AddLine(from, 0.7, 0.7, 0.7, true)
  if self.action == "alt" then GameTooltip:AddLine("Click: pick the alt in Settings", 0.7, 0.7, 0.7)
  else GameTooltip:AddLine("Click: fill the mail (To: and up to 12 items). You press Send.", 0.7, 0.7, 0.7, true) end
  GameTooltip:Show()
end

local function build()
  local f, inset
  local ok, fr = pcall(CreateFrame, "Frame", nil, UIParent, "ButtonFrameTemplate")
  if ok and fr then
    f = fr
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
    if ButtonFrameTemplate_HideButtonBar then pcall(ButtonFrameTemplate_HideButtonBar, f) end
    if f.SetTitle then f:SetTitle("Ledger Mail") end
    inset = f.Inset or f
    if f.Inset then
      inset:ClearAllPoints()
      inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -TOP)
      inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6)
    end
  else
    f = S.Panel(UIParent, { title = "Ledger Mail", tex = true })
    inset = f
    local okc, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
    if not okc then close = S.Button(f, "x", 22, 20) end
    close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
    f.CloseButton = close
  end
  if f.CloseButton then f.CloseButton:SetScript("OnClick", function() dismissed = true; UI.UpdateMailHelper() end) end
  f:SetWidth(W)
  f:SetHeight(TOP + 6 + #MH.ROUTES * (LINE_H + LINE_GAP) - LINE_GAP + 6 + 6)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition(self) end)
  f:Hide()

  local cog = CreateFrame("Button", nil, f)
  cog:SetSize(14, 14)
  cog:SetPoint("TOPRIGHT", f, "TOPRIGHT", f.CloseButton and -26 or -6, -5)
  cog.icon = cog:CreateTexture(nil, "ARTWORK")
  cog.icon:SetAllPoints()
  cog.icon:SetTexture(UI.COG)
  cog.icon:SetVertexColor(0.8, 0.8, 0.8)
  cog:SetScript("OnClick", openSettings)
  cog:SetScript("OnEnter", function(self)
    self.icon:SetVertexColor(1, 0.82, 0)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText("Mail helper settings")
      GameTooltip:AddLine("Drag the panel to move it.", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end
  end)
  cog:SetScript("OnLeave", function(self) self.icon:SetVertexColor(0.8, 0.8, 0.8); if GameTooltip then GameTooltip:Hide() end end)
  f.cog = cog

  f.lines = {}
  for i = 1, #MH.ROUTES do
    local b = S.Button(inset, "", W - 24, LINE_H, function(self)
      if self.action == "alt" then return openSettings() end
      if self.action ~= "fill" then return end
      local n, why = MH.Fill(self.route)
      if not n then A.Print("Mail helper: " .. tostring(why) .. ".") end
      UI.RefreshMailHelper()
    end)
    b.route = i
    b:SetPoint("TOPLEFT", inset, "TOPLEFT", 6, -6 - (i - 1) * (LINE_H + LINE_GAP))
    b:HookScript("OnEnter", lineEnter)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    f.lines[i] = b
  end
  return f
end

function UI.RefreshMailHelper()
  if not (panel and panel:IsShown()) then return end
  scan = MH.Scan()
  for i, b in ipairs(panel.lines) do
    local text, action = MH.Line(i, scan)
    b.action = action
    b:SetLabel(text)
    b:SetEnabled(action ~= nil)
  end
end

-- Show or hide to match the Send Mail tab, the module and the X.
function UI.UpdateMailHelper()
  local on = MH.SendOpen() and A.Modules.On("mailhelper") and not dismissed
  if not on then
    if panel then panel:Hide() end
    return
  end
  if not panel and not failed then
    local ok, res = pcall(build)
    if ok then panel = res
    else
      failed = true
      UI.LogOnce("mailhelper", "could not build the Mail helper panel: " .. tostring(res))
    end
  end
  if not panel then return end
  local mf = mailFrame()
  if mf then
    panel:SetFrameStrata(mf:GetFrameStrata())
    panel:SetFrameLevel((mf:GetFrameLevel() or 1) + 10)
  end
  panel:SetScale(A.Settings.Scale(UI.Settings()))
  place(panel)
  panel:Show()
  UI.RefreshMailHelper()
end

-- Back beside the mail frame (Settings > Mail helper).
function UI.ResetMailHelperPosition()
  UI.Settings().mailPanel = nil
  if panel then place(panel) end
end

function UI.MailHelperFrame() return panel end

local pending = false
local function throttled()
  if not (panel and panel:IsShown()) or pending then return end
  pending = true -- a bag sort or a stack of attachments fires a burst of events: one scan
  local function run() pending = false; UI.RefreshMailHelper() end
  if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end

local function hook()
  if hooked then return end
  local sf = sendFrame()
  if not sf then return end
  hooked = true
  sf:HookScript("OnShow", function() UI.UpdateMailHelper() end)
  sf:HookScript("OnHide", function() UI.UpdateMailHelper() end)
  local mf = mailFrame()
  if mf then
    mf:HookScript("OnShow", function() UI.UpdateMailHelper() end)
    mf:HookScript("OnHide", function() UI.UpdateMailHelper() end)
  end
  if type(SendMailNameEditBox) == "table" and SendMailNameEditBox.HookScript then
    SendMailNameEditBox:HookScript("OnTextChanged", throttled)
  end
  -- BetterBags files new items into categories after the bag event: refresh when it is done drawing
  local _, bb = MH.BetterBags()
  if bb then
    pcall(function()
      local events = bb:GetModule("Events", true)
      events:RegisterMessage("bags/Draw/Backpack/Done", throttled)
      events:RegisterMessage("categories/Changed", throttled)
    end)
  end
end

A.OnReady(function()
  A.Events.Register("MAIL_SHOW", function() hook(); dismissed = false; UI.UpdateMailHelper() end)
  A.Events.Register("MAIL_CLOSED", function() UI.UpdateMailHelper() end)
  for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED" }) do
    A.Events.Register(ev, throttled)
  end
end)

A.Modules.Subscribe(function() UI.UpdateMailHelper() end)

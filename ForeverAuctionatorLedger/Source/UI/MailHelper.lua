-- Mail helper panel (AHL-187): a small frame beside the mailbox's Send Mail tab with one row per route: a button
-- ("Send 14 Auction"; the tooltip has the full line and the items; Ledger/MailHelper.lua) and a paper plane. A click on
-- the button fills the mail: To: and up to 12 of the route's items; the player presses Send, then clicks the line again
-- for the rest. The paper plane writes only To: (FAL-362, MH.FillTo), for a mail the player fills by hand. Shown only
-- while the mailbox is open on its Send Mail tab (MH.SendOpen) and the Mail helper module is on; its X hides it until
-- the mailbox is opened again. Drag it anywhere: the spot is saved (settings.mailPanel), Settings > Chat & alerts >
-- Mail helper puts it back beside the mail frame. Hover a line for its items; the cog opens Settings > Chat & alerts >
-- Mail helper.
-- To: alt menu (FAL-362): an arrow beside Send Mail's To: box, while the module is on, lists this realm's alts
-- (MH.Alts) in their class colours; a pick writes To: (MH.SetTo). Postal's BlackBook button takes the spot right of
-- the To: box, so while that button is shown the arrow sits right of it (FAL-369).
-- Gold only button (FAL-283): beside the Inbox tab, on that tab only, while the module and settings.mailGold are on. A
-- press takes the gold of every mail (MH.GoldStart: items, letters and C.O.D. mail stay); a press while it runs stops
-- it. With no gold in the mail it is drawn greyed out and a press does nothing (FAL-351); it stays enabled, so its
-- tooltip and drag work as ever. Drag it anywhere: the spot is saved (settings.mailGoldPos), the same Settings block
-- puts it back.
local A = AHLedger
local L = A.L
local UI = A.UI
local MH = A.MailHelper

local W, LINE_H, LINE_GAP, TOP, LINE_X = 208, 24, 4, 26, 12 -- LINE_X: each side of a row, from the panel's edge
local TO_GAP, PLANE = 4, 14 -- between a line and its paper plane (a LINE_H square), and the plane's size
local GOLD_W, GOLD_H = 130, 24
local panel, failed, hooked
local toMenu, toMenuFailed
local goldBtn, goldFailed
local dismissed = false
local scan

local function sendFrame() return type(SendMailFrame) == "table" and SendMailFrame or nil end
local function mailFrame() return type(MailFrame) == "table" and MailFrame or nil end

-- The saved spot (UIParent) under settings[key], else beside the mail frame's right edge.
local function place(f, key)
  local p = UI.Settings()[key]
  f:ClearAllPoints()
  if type(p) == "table" and p.point then
    f:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
  elseif mailFrame() then
    f:SetPoint("TOPLEFT", mailFrame(), "TOPRIGHT", 2, -24)
  else
    f:SetPoint("CENTER")
  end
end

local function savePosition(f, key)
  local point, _, relPoint, x, y = f:GetPoint(1)
  if point then UI.Settings()[key] = { point = point, relPoint = relPoint, x = x, y = y } end
end

local function openSettings() if UI.OpenSettings then UI.OpenSettings("mail") end end

local function lineEnter(self)
  if not (GameTooltip and scan) then return end
  local i = self.route
  local r = scan.routes[i]
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText((MH.Line(i, scan)), 1, 0.82, 0, 1, true)
  for k, e in ipairs(r.items) do
    if k > 12 then GameTooltip:AddLine(L["+%d more"]:format(#r.items - 12), 0.7, 0.7, 0.7); break end
    GameTooltip:AddLine((e.link or L["item %s"]:format(e.itemID)) .. (e.count > 1 and (" x" .. e.count) or ""), 1, 1, 1)
  end
  if #r.items == 0 then GameTooltip:AddLine(L["None in your bags."], 0.7, 0.7, 0.7) end
  local from = scan.source and L["From your %s."]:format(MH.SOURCE_LABEL[scan.source])
    or (scan.decides and L["No bag addon: the Ledger's sell verdict picks."] or L["No bag addon found."])
  GameTooltip:AddLine(from, 0.7, 0.7, 0.7, true)
  if self.action == "alt" then GameTooltip:AddLine(L["Click: pick the alt in Settings"], 0.7, 0.7, 0.7)
  else GameTooltip:AddLine(L["Click: fill the mail (To: and up to 12 items). You press Send."], 0.7, 0.7, 0.7, true) end
  GameTooltip:Show()
end

-- The paper plane: To: becomes the route's alt, or the tooltip says why it cannot.
local function toEnter(self)
  if not GameTooltip then return end
  local alt = MH.ToAlt(self.route)
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  if alt then
    GameTooltip:SetText(L["To: %s"]:format(MH.ClassName(alt)), 1, 0.82, 0)
    GameTooltip:AddLine(L["Click: fill only To:, nothing attached. You add the items and press Send."], 0.7, 0.7, 0.7, true)
  else
    GameTooltip:SetText((MH.Line(self.route, scan or MH.Scan())), 1, 0.82, 0, 1, true)
  end
  GameTooltip:Show()
end

local function mailError(ok, why) if not ok then A.Print(L["Mail helper: %s."]:format(tostring(why))) end end

-- The label's full width: GetTextWidth can return the width cut to the button.
local function labelWidth(b)
  local fs = b:GetFontString()
  if not fs then return 0 end
  return (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0
end

local function build()
  local f = UI.MailPanel(L["Ledger Mail"], TOP)
  local inset = f.Inset or f
  if f.CloseButton then f.CloseButton:SetScript("OnClick", function() dismissed = true; UI.UpdateMailHelper() end) end
  f:SetWidth(W)
  UI.Skin.OnTextSize(function() UI.RefreshMailHelper() end) -- the panel fits its labels at the new size
  f:SetHeight(TOP + 6 + #MH.ROUTES * (LINE_H + LINE_GAP) - LINE_GAP + 6 + 6)
  f:EnableMouse(true)
  f:SetMovable(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition(self, "mailPanel") end)
  f:Hide()

  local cog = CreateFrame("Button", nil, f)
  cog:SetSize(14, 14)
  cog:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -5) -- the title fills the middle of the narrow bar
  cog.icon = cog:CreateTexture(nil, "ARTWORK")
  cog.icon:SetAllPoints()
  cog.icon:SetTexture(UI.COG)
  cog.icon:SetVertexColor(0.8, 0.8, 0.8)
  cog:SetScript("OnClick", openSettings)
  cog:SetScript("OnEnter", function(self)
    self.icon:SetVertexColor(1, 0.82, 0)
    if GameTooltip then
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(L["Mail helper settings"])
      GameTooltip:AddLine(L["Drag the panel to move it."], 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end
  end)
  cog:SetScript("OnLeave", function(self) self.icon:SetVertexColor(0.8, 0.8, 0.8); if GameTooltip then GameTooltip:Hide() end end)
  f.cog = cog

  f.lines = {}
  for i = 1, #MH.ROUTES do
    local b = CreateFrame("Button", nil, inset, "UIPanelButtonTemplate")
    b:SetHeight(LINE_H)
    b:SetNormalFontObject(UI.Skin.Fonts.normal)
    b:SetHighlightFontObject(UI.Skin.Fonts.base)
    b:SetDisabledFontObject(UI.Skin.Fonts.disable)
    b:SetText(" ")
    -- the label spans the button less its caps, centred, on one line: a longer one ends in "..."
    local fs = b:GetFontString()
    fs:ClearAllPoints()
    fs:SetPoint("LEFT", b, "LEFT", 8, 0); fs:SetPoint("RIGHT", b, "RIGHT", -8, 0)
    fs:SetJustifyH("CENTER")
    fs:SetWordWrap(false)
    b:SetScript("OnClick", function(self)
      if self.action == "alt" then return openSettings() end
      if self.action ~= "fill" then return end
      local n, why = MH.Fill(self.route)
      if not n then A.Print(L["Mail helper: %s."]:format(tostring(why))) end
      UI.RefreshMailHelper()
    end)
    b.route = i
    -- equal margins from the panel's edges (the inset sits 4 from the left and 6 from the right: FAL-351)
    local y = -TOP - 6 - (i - 1) * (LINE_H + LINE_GAP)
    b:SetPoint("TOPLEFT", f, "TOPLEFT", LINE_X, y)
    b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -(LINE_X + LINE_H + TO_GAP), y)
    b:HookScript("OnEnter", lineEnter)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    local to = CreateFrame("Button", nil, inset, "UIPanelButtonTemplate")
    to:SetSize(LINE_H, LINE_H)
    to:SetPoint("TOPRIGHT", f, "TOPRIGHT", -LINE_X, y)
    to.icon = to:CreateTexture(nil, "OVERLAY")
    to.icon:SetSize(PLANE, PLANE)
    to.icon:SetPoint("CENTER")
    to.icon:SetTexture(UI.PAPER_PLANE)
    to.route = i
    to:SetScript("OnClick", function(self) mailError(MH.FillTo(self.route)) end)
    to:HookScript("OnEnter", toEnter)
    to:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    b.to = to
    f.lines[i] = b
  end
  return f
end

function UI.RefreshMailHelper()
  if not (panel and panel:IsShown()) then return end
  scan = MH.Scan()
  local widest = 0
  for i, b in ipairs(panel.lines) do
    local text, action = MH.Label(i, scan), select(2, MH.Line(i, scan))
    b.action = action
    b:SetText(text)
    b:SetEnabled(action ~= nil)
    widest = math.max(widest, labelWidth(b))
    local can = MH.ToAlt(i) ~= nil
    b.to:SetEnabled(can)
    b.to.icon:SetDesaturated(not can)
    if can then b.to.icon:SetVertexColor(1, 0.82, 0) else b.to.icon:SetVertexColor(0.5, 0.5, 0.5) end
  end
  -- a longer translation or a bigger text size widens the panel, the rows keep their margins
  panel:SetWidth(math.max(W, math.ceil(widest) + 24 + 2 * LINE_X + LINE_H + TO_GAP))
end

-- ## To: alt menu (FAL-362) ---------------------------------------------------------------------

local function toBox() return type(SendMailNameEditBox) == "table" and SendMailNameEditBox or nil end

local function toMenuEnter(self)
  if not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(L["Pick an alt for To:"], 1, 0.82, 0)
  GameTooltip:Show()
end

-- Read when it opens, so an alt picked or seen since is in it.
local function openToMenu(self)
  UI.OpenMenu(self, function(_, root)
    root:CreateTitle(L["Send to"])
    local alts = MH.Alts(A.DB.Get())
    for _, name in ipairs(alts) do
      root:CreateButton(MH.ClassName(name), function() mailError(MH.SetTo(name)) end)
    end
    if #alts == 0 then
      local none = root:CreateButton(L["No alts on this realm seen yet."], function() end)
      if none and none.SetEnabled then none:SetEnabled(false) end
    end
  end)
end

local function buildToMenu(box)
  local b = CreateFrame("Button", nil, box)
  b:SetSize(22, 22)
  b:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
  b:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Down")
  b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  b:SetScript("OnClick", openToMenu)
  b:SetScript("OnEnter", toMenuEnter)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  return b
end

-- Postal's BlackBook button (Postal_BlackBookButton, LEFT on the To: box's RIGHT, 2 px up) while it is shown, else the box.
local function placeToMenu(b, box)
  local bb = rawget(_G, "Postal_BlackBookButton")
  b:ClearAllPoints()
  if type(bb) == "table" and bb.IsShown and bb:IsShown() then b:SetPoint("LEFT", bb, "RIGHT", 0, -2)
  else b:SetPoint("LEFT", box, "RIGHT", 2, 0) end
end

-- Shown with the module on; it sits on the To: box, so it leaves with the Send Mail tab.
local function updateToMenu()
  local box = toBox()
  if not (box and A.Modules.On("mailhelper")) then
    if toMenu then toMenu:Hide() end
    return
  end
  if not toMenu and not toMenuFailed then
    local ok, res = pcall(buildToMenu, box)
    if ok then toMenu = res
    else
      toMenuFailed = true
      UI.LogOnce("mailtomenu", "could not build the To: alt menu: " .. tostring(res))
    end
  end
  if not toMenu then return end
  placeToMenu(toMenu, box)
  toMenu:Show()
end

-- In front of the mail frame, at the Ledger's scale.
local function front(f)
  local mf = mailFrame()
  if mf then
    f:SetFrameStrata(mf:GetFrameStrata())
    f:SetFrameLevel((mf:GetFrameLevel() or 1) + 10)
  end
  f:SetScale(A.Settings.Scale(UI.Settings()))
end

local function goldEnter(self, scan)
  if not GameTooltip then return end
  GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
  GameTooltip:SetText(L["Gold only"], 1, 0.82, 0)
  if MH.GoldRunning() then
    local n = MH.GoldTaken()
    GameTooltip:AddLine((n == 1 and L["Taking the gold: %d mail so far. Click to stop."]
      or L["Taking the gold: %d mails so far. Click to stop."]):format(n), 1, 1, 1, true)
  else
    local g = scan or MH.GoldScan()
    if g.n == 0 then GameTooltip:AddLine(L["No gold in your mail."], 1, 1, 1)
    else
      GameTooltip:AddLine((g.n == 1 and L["Click: take %s from %d mail."] or L["Click: take %s from %d mails."])
        :format(A.Util.Coins(g.money), g.n), 1, 1, 1, true)
    end
  end
  GameTooltip:AddLine(L["Items, letters and C.O.D. mail stay in your inbox."], 0.7, 0.7, 0.7, true)
  GameTooltip:AddLine(L["Drag to move it. Settings > Chat & alerts > Mail helper turns it off."], 0.7, 0.7, 0.7, true)
  GameTooltip:Show()
end

local function buildGold()
  local b = CreateFrame("Button", nil, UIParent, "UIPanelButtonTemplate")
  b:SetSize(GOLD_W, GOLD_H)
  b:SetNormalFontObject(UI.Skin.Fonts.normal)
  b:SetHighlightFontObject(UI.Skin.Fonts.base)
  b:SetDisabledFontObject(UI.Skin.Fonts.disable)
  b:SetText(L["Gold only"])
  b:SetMovable(true)
  UI.Skin.OnTextSize(function() UI.RefreshMailGold() end)
  b:SetClampedToScreen(true)
  b:RegisterForDrag("LeftButton")
  b:SetScript("OnDragStart", b.StartMoving)
  b:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); savePosition(self, "mailGoldPos") end)
  b:SetScript("OnClick", function(self)
    if self.grey then return end -- no gold to take
    if MH.GoldRunning() then MH.GoldStop()
    else
      local ok, why = MH.GoldStart()
      if not ok and why ~= "no gold in your mail" then A.Print(L["Gold only: %s."]:format(MH.WHY_TEXT[why] or tostring(why))) end
    end
    UI.RefreshMailGold()
  end)
  b:HookScript("OnEnter", function(self) goldEnter(self) end)
  b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  b:Hide()
  return b
end
-- No gold: the label in the disabled font, the art desaturated and no hover glow. The button stays enabled: a disabled
-- one gets no drag in the client.
local function setGrey(b, on)
  if b.grey == on then return end
  b.grey = on
  b:SetNormalFontObject(on and UI.Skin.Fonts.disable or UI.Skin.Fonts.normal)
  b:SetHighlightFontObject(on and UI.Skin.Fonts.disable or UI.Skin.Fonts.base)
  for _, r in ipairs({ b:GetRegions() }) do
    if r.SetDesaturated and r:GetObjectType() == "Texture" then r:SetDesaturated(on) end
  end
  local hl = b:GetHighlightTexture()
  if hl then hl:SetAlpha(on and 0 or 1) end
end

function UI.RefreshMailGold()
  if not (goldBtn and goldBtn:IsShown()) then return end
  local scan
  if MH.GoldRunning() then goldBtn:SetText(L["Stop"])
  else
    scan = MH.GoldScan()
    goldBtn:SetText(scan.n > 0 and L["Gold only (%d)"]:format(scan.n) or L["Gold Only Open"])
  end
  setGrey(goldBtn, scan ~= nil and scan.n == 0)
  -- a longer translation or a bigger text size widens it
  goldBtn:SetWidth(math.max(GOLD_W, math.ceil(labelWidth(goldBtn)) + 24))
  if GameTooltip and GameTooltip:GetOwner() == goldBtn and GameTooltip:IsShown() then goldEnter(goldBtn, scan) end
end
MH.OnGold = function() UI.RefreshMailGold() end

-- Show or hide the Gold only button to match the Inbox tab, the module and its setting.
local function updateGold()
  if not (MH.InboxOpen() and A.Modules.On("mailhelper") and MH.GoldOn()) then
    if goldBtn then goldBtn:Hide() end
    return
  end
  if not goldBtn and not goldFailed then
    local ok, res = pcall(buildGold)
    if ok then goldBtn = res
    else
      goldFailed = true
      UI.LogOnce("mailgold", "could not build the Gold only button: " .. tostring(res))
    end
  end
  if not goldBtn then return end
  front(goldBtn)
  place(goldBtn, "mailGoldPos")
  goldBtn:Show()
  UI.RefreshMailGold()
end

-- Show or hide to match the Send Mail tab, the module and the X (and the Gold only button to match the Inbox tab).
function UI.UpdateMailHelper()
  updateGold()
  updateToMenu()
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
  front(panel)
  place(panel, "mailPanel")
  panel:Show()
  UI.RefreshMailHelper()
end

-- Back beside the mail frame (Settings > Chat & alerts > Mail helper).
function UI.ResetMailHelperPosition()
  UI.Settings().mailPanel = nil
  if panel then place(panel, "mailPanel") end
end

function UI.ResetMailGoldPosition()
  UI.Settings().mailGoldPos = nil
  if goldBtn then place(goldBtn, "mailGoldPos") end
end

function UI.MailHelperFrame() return panel end
function UI.MailGoldButton() return goldBtn end
function UI.MailToMenuButton() return toMenu end

local pending = false
local function throttled()
  local shown = (panel and panel:IsShown()) or (goldBtn and goldBtn:IsShown())
  if not shown or pending then return end
  pending = true -- a bag sort or a stack of attachments fires a burst of events: one scan
  local function run() pending = false; UI.RefreshMailHelper(); UI.RefreshMailGold() end
  if C_Timer and C_Timer.After then C_Timer.After(0.2, run) else run() end
end

local inboxHooked
local function hook()
  -- the Inbox tab shows and hides the Gold only button, whichever of InboxFrame and SendMailFrame changes first
  if not inboxHooked and type(InboxFrame) == "table" and InboxFrame.HookScript then
    inboxHooked = true
    InboxFrame:HookScript("OnShow", function() UI.UpdateMailHelper() end)
    InboxFrame:HookScript("OnHide", function() UI.UpdateMailHelper() end)
  end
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
  for _, ev in ipairs({ "BAG_UPDATE_DELAYED", "ITEM_LOCK_CHANGED", "MAIL_SEND_INFO_UPDATE", "MAIL_SEND_SUCCESS", "MAIL_FAILED",
    "MAIL_INBOX_UPDATE" }) do
    A.Events.Register(ev, throttled)
  end
end)

A.Modules.Subscribe(function() UI.UpdateMailHelper() end)

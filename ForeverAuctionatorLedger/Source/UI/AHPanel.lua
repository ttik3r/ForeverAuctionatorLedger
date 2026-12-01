-- Side panel docked to the right edge of the Auction House window: today's net, open postings and
-- the latest activity. Its own frame on UIParent, anchored to the AH frame (the AH frame is only
-- read and hooked, never written to). Built from Blizzard's ButtonFrameTemplate like the AH window (flat skin panel when the template is missing).
-- Closed with its X until the next AH visit; switched off with
-- settings.ahPanel. Two extras: a post price hint under the headline while an item is selected on
-- the Auctionator Selling tab or in the AH sell frame, and an Undercut tab (read-only list of your
-- auctions against the current lowest price, with time left); data in Ledger/PanelHints.lua.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U = A.Query, A.Util

local PANEL_W, GAP = 250, 0
local MAX_ROWS, ROW_H = 30, 30
local BTN_H = 22

-- Blizzard-style colours, fixed so the panel reads like the Auction House whatever the addon skin.
local KIND = {
  sold = { "Sold", "|cff40ff40" }, bought = { "Bought", "|cff69ccf0" }, posted = { "Posted", "|cffffd100" },
  expired = { "Expired", "|cff9d9d9d" }, cancelled = { "Cancelled", "|cffff6060" },
}
local GREEN, RED, GREY, WHITE = "|cff40ff40", "|cffff4040", "|cff9d9d9d", "|cffffffff"

local panel, failed
local dismissed, hooked = false, false
local selected -- { itemID, link } of the item being posted
local tab = "recent" -- "recent" | "undercut"

local function ahFrame() return type(AuctionHouseFrame) == "table" and AuctionHouseFrame or nil end

local function fs(parent, font, justify)
  local t = parent:CreateFontString(nil, "OVERLAY", font)
  if justify then t:SetJustifyH(justify) end
  return t
end

-- Frame in the AH's own template (gold-trimmed, parchment inset, title bar, close button); the
-- addon's flat panel when the client has no such template. Returns frame, content inset.
local function newFrame()
  local ok, f = pcall(CreateFrame, "Frame", nil, UIParent, "ButtonFrameTemplate")
  if ok and f then
    if ButtonFrameTemplate_HidePortrait then pcall(ButtonFrameTemplate_HidePortrait, f) end
    if f.SetTitle then f:SetTitle("Ledger") end
    local inset = f.Inset
    if inset then
      inset:ClearAllPoints()
      inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -26)
      inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 28)
    else
      inset = f
    end
    if f.CloseButton then
      f.CloseButton:SetScript("OnClick", function() dismissed = true; f:Hide() end)
    end
    return f, inset
  end
  f = S.Panel(UIParent, { title = "Ledger", tex = true })
  local inset = CreateFrame("Frame", nil, f)
  inset:SetPoint("TOPLEFT", f, "TOPLEFT", 4, -26)
  inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -4, 30)
  local okc, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
  if not okc then close = S.Button(f, "x", 22, 20) end
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
  close:SetScript("OnClick", function() dismissed = true; f:Hide() end)
  f.CloseButton = close
  return f, inset
end

-- "Open Ledger": a tab hanging under the panel in the row of the AH's own tabs (Buy, Sell, Auctionator...),
-- in the AH tab template; a plain button inside the panel's bottom edge when no tab template exists.
local TAB_W = PANEL_W - 12
local function newOpenTab(f)
  for _, tpl in ipairs({ "AuctionHouseFrameDisplayModeTabTemplate", "PanelTabButtonTemplate" }) do
    local ok, t = pcall(CreateFrame, "Button", nil, f, tpl)
    if ok and t then
      t.isTab = true
      t:SetText("Open Ledger")
      local function size(self)
        if PanelTemplates_TabResize then pcall(PanelTemplates_TabResize, self, 0, TAB_W) else self:SetWidth(TAB_W) end
        if PanelTemplates_DeselectTab then pcall(PanelTemplates_DeselectTab, self) end
      end
      t:SetScript("OnClick", function() UI.Toggle() end)
      t:HookScript("OnShow", size)
      size(t)
      return t
    end
  end
  local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
  b:SetHeight(BTN_H)
  b:SetText("Open Ledger")
  b:SetScript("OnClick", function() UI.Toggle() end)
  return b
end

-- Tab tops line up with the AH's first tab (its offset under the AH frame), else just under the panel.
local function placeOpenTab(f, ah)
  local t = f.open
  t:ClearAllPoints()
  if not t.isTab then
    t:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 6, 4)
    t:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 4)
    return
  end
  local dy = 1
  local first = ah and ((ah.Tabs and ah.Tabs[1]) or _G[(ah.GetName and ah:GetName() or "") .. "Tab1"])
  if first and first.GetTop and first:GetTop() and ah:GetBottom() then
    dy = (first:GetTop() * first:GetEffectiveScale() - ah:GetBottom() * ah:GetEffectiveScale()) / t:GetEffectiveScale()
  end
  t:SetPoint("TOP", f, "BOTTOM", 0, dy)
end

local function build()
  local f, inset = newFrame()
  f:SetWidth(PANEL_W)
  f:SetFrameStrata("HIGH")
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:Hide()
  f.rows, f.events = {}, {}

  f.today = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.today:SetPoint("TOPLEFT", inset, "TOPLEFT", 8, -8)
  f.today:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.onAH = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.onAH:SetPoint("TOPLEFT", f.today, "BOTTOMLEFT", 0, -4)
  f.onAH:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.hint = fs(inset, "GameFontHighlightSmall", "LEFT")
  f.hint:SetPoint("TOPLEFT", f.onAH, "BOTTOMLEFT", 0, -6)
  f.hint:SetPoint("RIGHT", inset, "RIGHT", -8, 0)
  f.hint:SetWordWrap(true)
  f.hint:Hide()
  local rule = inset:CreateTexture(nil, "ARTWORK")
  rule:SetHeight(1)
  rule:SetColorTexture(1, 0.82, 0, 0.35)
  rule:SetPoint("TOPLEFT", f.onAH, "BOTTOMLEFT", -4, -6)
  rule:SetPoint("RIGHT", inset, "RIGHT", -4, 0)
  f.rule = rule

  f.tabs = {}
  local tabBar = CreateFrame("Frame", nil, f)
  tabBar:SetHeight(20)
  tabBar:SetPoint("TOPLEFT", rule, "BOTTOMLEFT", 0, -2)
  tabBar:SetPoint("RIGHT", inset, "RIGHT", -2, 0)
  f.tabBar = tabBar
  for i, d in ipairs({ { "recent", "Recent" }, { "undercut", "Undercut" } }) do
    local b = CreateFrame("Button", nil, tabBar)
    b:SetHeight(18)
    b:SetPoint("TOPLEFT", tabBar, "TOPLEFT", (i - 1) * 100, 0)
    b:SetWidth(98)
    b.label = fs(b, "GameFontNormalSmall", "CENTER")
    b.label:SetAllPoints(b)
    b.label:SetText(d[2])
    b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    b.key = d[1]
    b:SetScript("OnClick", function(self)
      tab = self.key
      UI.RefreshAHPanel()
    end)
    f.tabs[i] = b
  end

  f.open = newOpenTab(f)
  -- The tab hangs outside the frame, so the list runs down to the bottom edge.
  if f.open.isTab and inset ~= f then inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 6) end

  f.list = CreateFrame("Frame", nil, f)
  f.list:SetPoint("TOPLEFT", tabBar, "BOTTOMLEFT", 0, -2)
  f.list:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -2, 2)

  for i = 1, MAX_ROWS do
    local r = CreateFrame("Button", nil, f.list)
    r:SetHeight(ROW_H)
    r:SetPoint("TOPLEFT", f.list, "TOPLEFT", 0, -(i - 1) * ROW_H)
    r:SetPoint("TOPRIGHT", f.list, "TOPRIGHT", 0, -(i - 1) * ROW_H)
    r:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    r.icon = S.Icon(r, 24)
    r.icon:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.ago = fs(r, "GameFontDisableSmall", "RIGHT")
    r.ago:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -4)
    r.ago:SetWidth(44)
    r.name = fs(r, "GameFontHighlightSmall", "LEFT")
    r.name:SetPoint("TOPLEFT", r.icon, "TOPRIGHT", 6, -1)
    r.name:SetPoint("RIGHT", r.ago, "LEFT", -4, 0)
    r.name:SetWordWrap(false)
    r.kind = fs(r, "GameFontNormalSmall", "LEFT")
    r.kind:SetPoint("BOTTOMLEFT", r.icon, "BOTTOMRIGHT", 6, 0)
    r.amount = fs(r, "GameFontHighlightSmall", "RIGHT")
    r.amount:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -6, 3)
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
  f.empty = fs(f.list, "GameFontDisable", "CENTER")
  f.empty:SetPoint("TOP", f.list, "TOP", 0, -24)
  f.empty:SetWidth(PANEL_W - 40)
  f.empty:SetWordWrap(true)
  f.empty:SetText("No activity recorded yet")
  return f
end

local function money(v)
  if not v or v == 0 then return GREY .. "0|r" end
  if v > 0 then return GREEN .. "+" .. U.CoinsShort(v) .. "|r" end
  return RED .. U.CoinsShort(v) .. "|r"
end

-- Name from the client cache when the record has none (uncached items fill in on GET_ITEM_INFO_RECEIVED).
local function nameOf(e)
  if e.itemName then return e.itemName end
  if e.link then local n = U.NameFromLink and U.NameFromLink(e.link); if n then return n end end
  if e.itemID and C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, e.itemID)
    if ok and n then return n end
  end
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
      local k = KIND[e.kind]
      local name = nameOf(e)
      if e.itemID and C_Item and C_Item.RequestLoadItemDataByID and not name then
        pcall(C_Item.RequestLoadItemDataByID, e.itemID)
      end
      r.ago:SetText(e.agoText or U.Ago(now - (e.t or now)))
      r.icon:Set(e.itemID or e.link, name)
      r.name:SetText(S.ItemName(name, e.itemID, e.link))
      local qty = (e.qty or 1) > 1 and (GREY .. " x" .. e.qty .. "|r") or ""
      r.kind:SetText(e.kindText or ((k and (k[2] .. k[1] .. "|r") or tostring(e.kind or "")) .. qty))
      r.amount:SetText(e.amountText or (e.amount and money(e.amount) or (GREY .. "-|r")))
    end
  end
  f.empty:SetText(tab == "undercut" and "No open auctions recorded" or "No activity recorded yet")
  f.empty:SetShown(#f.events == 0)
end

local COLOR = { high = "|cff40ff40", medium = "|cffffd100", low = "|cffff8040", stale = "|cff9d9d9d" }

local function homePrice(itemID)
  local H = A.History
  if not (H and H.HomePrice) then return nil end
  local ok, p = pcall(H.HomePrice, itemID)
  return ok and type(p) == "number" and p > 0 and p or nil
end

local function hintText(h)
  local lines = {}
  local vs = ""
  if h.ratio then vs = string.format("  |cff9d9d9d·|r  %d%% of market", math.floor(h.ratio * 100 + 0.5)) end
  lines[1] = string.format("|cffffd100Post at|r %s%s", U.CoinsShort(h.price), vs)
  lines[2] = string.format("%d%% sells in %dh  |cff9d9d9d·|r  %.1f/day  %s[%s]|r  |cff9d9d9d%d sold, %dh listed|r",
    math.floor(h.chance * 100 + 0.5), h.targetH, h.rate, COLOR[h.conf] or GREY, h.conf, h.n, math.floor(h.days * 24 + 0.5))
  return table.concat(lines, "\n")
end

-- Hint block under the headline for the selected item; the rule below moves with it.
local function updateHint(f, db, now, char, extra)
  local text
  if selected and selected.itemID then
    local ok, h = pcall(A.PanelHints.Hint, db, { itemID = selected.itemID, name = nameOf(selected) },
      now, homePrice(selected.itemID))
    if ok and h then text = hintText(h)
    elseif ok then text = "|cffffd100Post at|r " .. GREY .. "no sales recorded|r" end
  end
  f.hint:SetText(text or "")
  f.hint:SetShown(text ~= nil)
  f.rule:ClearAllPoints()
  f.rule:SetPoint("TOPLEFT", text and f.hint or f.onAH, "BOTTOMLEFT", -4, -6)
  f.rule:SetPoint("RIGHT", f.rule:GetParent(), "RIGHT", -4, 0)
end

local function undercutEvents(db, now, char)
  local out = {}
  for i, r in ipairs(A.PanelHints.Undercuts(db, char or U.Char(), now, homePrice)) do
    local e = { itemID = r.itemID, link = r.link, qty = r.qty }

    e.agoText = r.left and (r.left >= 3600 and (math.floor(r.left / 3600) .. "h") or (math.max(1, math.floor(r.left / 60)) .. "m")) or "?"
    if r.soon then e.agoText = "|cffff8040" .. e.agoText .. "|r" end
    if r.status == "undercut" then
      e.kindText = RED .. "Undercut|r" .. ((r.qty or 1) > 1 and (GREY .. " x" .. r.qty .. "|r") or "")
      e.amountText = RED .. "-" .. U.CoinsShort(r.under) .. "|r"
    elseif r.status == "lowest" then
      e.kindText = GREEN .. "Lowest|r" .. ((r.qty or 1) > 1 and (GREY .. " x" .. r.qty .. "|r") or "")
      e.amountText = GREY .. U.CoinsShort(r.unit) .. "|r"
    else
      e.kindText = GREY .. "No price|r"
      e.amountText = r.unit and (GREY .. U.CoinsShort(r.unit) .. "|r") or (GREY .. "-|r")
    end
    out[i] = e
  end
  return out
end

function UI.RefreshAHPanel()
  local f = panel
  if not (f and f:IsShown() and A.DB.ready) then return end
  local db, now = A.DB.Get(), time()
  local char, extra = UI.state.char, { house = UI.state.house, ah = UI.AHFilter(), tagMatch = UI.TagMatcher() }
  local T = Q.Totals(db, "today", char, now, extra)
  local L = Q.OpenListings(db, now, char, extra)
  f.today:SetText(string.format("|cffffd100Today|r  %s  |cff9d9d9d·|r  %d %s", money(T.net), T.soldCount,
    T.soldCount == 1 and "sale" or "sales"))
  local soon = L.soon > 0 and string.format("|cffff8040%d expire within 2h|r", L.soon) or (GREY .. "none expire within 2h|r")
  f.onAH:SetText(string.format("|cffffd100%d|r on the AH  |cff9d9d9d·|r  %s", L.count, soon))
  updateHint(f, db, now, char, extra)
  for _, b in ipairs(f.tabs) do
    b.label:SetText((b.key == tab and "|cffffffff" or "|cffffd100") .. (b.key == "recent" and "Recent" or "Undercut") .. "|r")
  end
  if tab == "undercut" then f.events = undercutEvents(db, now, char)
  else f.events = Q.Activity(db, "all", char, now, extra, MAX_ROWS) end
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
  placeOpenTab(panel, ah)
  UI.RefreshAHPanel()
end

function UI.ApplyAHPanelScale()
  if panel then panel:SetScale(A.Settings.Scale(UI.Settings())) end
end

function UI.AHPanelFrame() return panel end

-- The item being posted (nil clears the hint).
function UI.AHPanelSelect(itemID, link)
  if type(itemID) ~= "number" then itemID = link and U.ItemIDFromLink(link) or nil end
  selected = itemID and { itemID = itemID, link = link } or nil
  if panel and panel:IsShown() then UI.RefreshAHPanel() end
end

-- Selection sources, each feature-detected: Auctionator's Selling tab (event bus, BagItemClicked)
-- and the Blizzard sell frame (AuctionHouseFrame:SetPostItem(itemLocation)).
local hookedA, hookedB = false, false
local function hookSelection(ah)
  if not hookedA then hookedA = pcall(function()
    local bus, ev = Auctionator.EventBus, Auctionator.Selling.Events.BagItemClicked
    local listener = { ReceiveEvent = function(_, _, info)
      if type(info) == "table" then UI.AHPanelSelect(info.itemID, info.itemLink or info.link) end
    end }
    bus:Register(listener, { ev })
  end) end
  if not hookedB and ah and type(ah.SetPostItem) == "function" and hooksecurefunc then
    hookedB = pcall(hooksecurefunc, ah, "SetPostItem", function(_, loc)
      if not loc then UI.AHPanelSelect(nil); return end
      local id, link
      if C_Item then
        if C_Item.GetItemID then local ok, v = pcall(C_Item.GetItemID, loc); if ok then id = v end end
        if C_Item.GetItemLink then local ok, v = pcall(C_Item.GetItemLink, loc); if ok then link = v end end
      end
      UI.AHPanelSelect(id, link)
    end)
  end
end

local function hookFrame()
  local ah = ahFrame()
  if hooked or not ah then return end
  hooked = true
  ah:HookScript("OnShow", function() dismissed = false; UI.UpdateAHPanel() end)
  ah:HookScript("OnHide", function() selected = nil; UI.UpdateAHPanel() end)
  hookSelection(ah)
end

A.OnReady(function()
  A.Events.Register("AUCTION_HOUSE_SHOW", function() hookFrame(); dismissed = false; UI.UpdateAHPanel() end)
  A.Events.Register("AUCTION_HOUSE_CLOSED", function() UI.UpdateAHPanel() end)
  hookFrame()
  hookSelection(ahFrame())
  local pending = false
  local function throttled()
    if not (panel and panel:IsShown()) or pending then return end
    pending = true -- throttle bursts of records or item data to one refresh
    local function run() pending = false; UI.RefreshAHPanel() end
    if C_Timer and C_Timer.After then C_Timer.After(0.25, run) else run() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", throttled)
  A.Data.Subscribe(throttled)
end)

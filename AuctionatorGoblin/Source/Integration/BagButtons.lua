-- Bag badges on the item buttons (AGB-563; the codes and verdicts: Ledger/BagBadges.lua). The game's bags (the classic
-- ContainerFrame_Update, or each container frame's UpdateItems), its bank slots while the bank is open
-- (BankFrameItemButton_Update; the bank bags are container frames), Baganator through its public corner widget API
-- (Baganator.API.RegisterCornerWidget and RequestItemButtonsRefresh, API/Main.lua in Baganator), and BetterBags (AGB-585)
-- through its ItemFrame module (frames/item.lua in BetterBags): each call runs under pcall with type checks, and a
-- Baganator or BetterBags without them gets no badge.
-- Nothing is hooked or registered until the badges are first on. A badge is one font string per button, made the
-- first time that button has one, at settings.bagBadgeCorner; it is redrawn when the game redraws the button and on
-- BagBadges.Notify, and hidden when the badges go off. Reads only; no OnUpdate.
local A = AGB
local L = A.L
local BI = {}
A.BagButtons = BI

-- Inset of the badge from its corner, in pixels: x, y.
BI.OFFSET = { TOPLEFT = { 2, -2 }, TOPRIGHT = { -2, -2 }, BOTTOMLEFT = { 2, 2 }, BOTTOMRIGHT = { -2, 2 } }
-- Baganator's name for each corner, for the corner its settings first give the badge.
BI.BAGANATOR_CORNER = { TOPLEFT = "top_left", TOPRIGHT = "top_right", BOTTOMLEFT = "bottom_left",
  BOTTOMRIGHT = "bottom_right" }
BI.BAGANATOR_ID = "agb_sell_badge"
-- The badge font (AGB-699): its template's face at BI.FONT_SCALE of the template's size, thick-outlined so it reads bold.
BI.FONT_SCALE = 0.8
BI.FONT_FLAGS = "THICKOUTLINE"

local hooked = {}                                  -- what is hooked: hook names, and frames by themselves
local marked = setmetatable({}, { __mode = "k" }) -- buttons that have a badge font string

local function settings() return A.DB.Get().settings end

local function styleBadge(fs)
  local face, size = fs:GetFont()
  if face then fs:SetFont(face, size * BI.FONT_SCALE, BI.FONT_FLAGS) end
end

-- The link in a bag slot and whether that copy is bound (nil when the old container API cannot say).
local function slotLink(bag, slot)
  local C = C_Container
  if C and C.GetContainerItemInfo then
    local ok, v = pcall(C.GetContainerItemInfo, bag, slot)
    if ok and type(v) == "table" then return v.hyperlink, v.isBound == true end
    return nil
  end
  if type(GetContainerItemLink) == "function" then
    local ok, link = pcall(GetContainerItemLink, bag, slot)
    if ok then return link, nil end
  end
  return nil
end

-- Show a way's badge on a button, or hide its badge (way nil).
local function draw(btn, way)
  local b = way and A.BagBadges.Badge(way, A.Util.AH())
  local fs = btn.agbBadge
  if not b then
    if fs then fs:Hide() end
    return
  end
  if not fs then
    if type(btn.CreateFontString) ~= "function" then return end
    fs = btn:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    styleBadge(fs)
    btn.agbBadge = fs
    marked[btn] = true
  end
  local corner = A.BagBadges.Corner(settings())
  if fs.agbCorner ~= corner then
    local o = BI.OFFSET[corner]
    fs:ClearAllPoints()
    fs:SetPoint(corner, btn, corner, o[1], o[2])
    fs.agbCorner = corner
  end
  fs:SetText(b.text)
  fs:SetTextColor(b.r, b.g, b.b)
  fs:Show()
end

-- One item button at bag, slot.
function BI.UpdateButton(btn, bag, slot)
  if type(btn) ~= "table" then return end
  if not A.BagBadges.On() then
    if btn.agbBadge then btn.agbBadge:Hide() end
    return
  end
  local link, bound
  if type(bag) == "number" and type(slot) == "number" then link, bound = slotLink(bag, slot) end
  draw(btn, link and A.BagBadges.Action(link, bound, bag, slot) or nil)
end

-- The newer clients' bag frames and item buttons get their methods (EnumerateValidItems, UpdateItems, GetBagID) from
-- a mixin, which copies them into the frame's own table: read there, never from the widget's metatable.
local function mixin(f, name)
  local fn = rawget(f, name)
  return type(fn) == "function" and fn or nil
end

-- Each item button of a container frame: its EnumerateValidItems, else the named <frame>Item1 .. Item<size>.
local function eachButton(frame, fn)
  local enum = mixin(frame, "EnumerateValidItems")
  if enum then
    local ok, iter, st, init = pcall(enum, frame)
    if ok and type(iter) == "function" then
      for _, b in iter, st, init do fn(b) end
    end
    return
  end
  local name = type(frame.GetName) == "function" and frame:GetName()
  if type(name) ~= "string" then return end
  for i = 1, tonumber(rawget(frame, "size")) or 0 do
    local b = _G[name .. "Item" .. i]
    if b then fn(b) end
  end
end

-- Every item button of a container frame; a button's bag is its GetBagID, else the frame's ID.
function BI.UpdateFrame(frame)
  if type(frame) ~= "table" or not A.BagBadges.On() then return end
  local id = type(frame.GetID) == "function" and frame:GetID() or nil
  eachButton(frame, function(b)
    local getBag = mixin(b, "GetBagID")
    local bag = getBag and getBag(b) or id
    BI.UpdateButton(b, bag, type(b.GetID) == "function" and b:GetID() or nil)
  end)
end

local function bankID() return (Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1 end

-- One slot of the bank's main container (the bank's bag slots have no item).
function BI.UpdateBankButton(btn)
  if type(btn) ~= "table" or rawget(btn, "isBag") then return end
  BI.UpdateButton(btn, bankID(), type(btn.GetID) == "function" and btn:GetID() or nil)
end

-- The container frames the game has made.
local function containerFrames()
  local out = {}
  for i = 1, NUM_CONTAINER_FRAMES or 13 do
    local f = _G["ContainerFrame" .. i]
    if type(f) == "table" then out[#out + 1] = f end
  end
  if type(ContainerFrameCombinedBags) == "table" then out[#out + 1] = ContainerFrameCombinedBags end
  return out
end

local function shown(f) return type(f) == "table" and type(f.IsShown) == "function" and f:IsShown() end

-- Baganator.API when it has the corner widget calls, else nil.
local function baganator()
  local ok, api = pcall(function()
    local b = Baganator
    local api = type(b) == "table" and b.API
    if type(api) == "table" and type(api.RegisterCornerWidget) == "function" then return api end
    return nil
  end)
  return ok and api or nil
end

-- BetterBags' ItemFrame module when its item buttons have the methods hooked here, else nil. Every bag and bank item
-- button of both its designs (classic and Next, next/content.lua Bind) is an ItemFrame item: a table whose methods come
-- from ItemFrame.itemProto (frames/item.lua: itemFrame.itemProto = {} at line 95, _DoCreate's setmetatable), drawn by
-- itemProto:SetItemFromData(ctx, data) (line 635) for an item or an empty slot, every draw including one whose inputs
-- did not change (its item/Updated message, line 740, skips that draw and empty slots), and blanked by
-- itemProto:ResetVisuals (line 1119: a release, a free-slot stack, a change of what the button shows). item.button is
-- the interaction button over the drawn one (_DoCreate, line 1333: BetterBags puts its item level text on it too),
-- item.frame its holder, item.currentData the ItemData drawn (bagid, slotid, isItemEmpty, itemInfo.itemLink and
-- isBound, data/items.lua), ItemFrame.activeItems every item button made (weak keys; its RefreshItemLevelColors walks it).
local function betterBags()
  local ok, f = pcall(function()
    local ace = type(LibStub) ~= "nil" and LibStub("AceAddon-3.0", true)
    if type(ace) ~= "table" or type(ace.GetAddon) ~= "function" then return nil end
    local addon = ace:GetAddon("BetterBags", true)
    if type(addon) ~= "table" or type(addon.GetModule) ~= "function" then return nil end
    local f = addon:GetModule("ItemFrame", true)
    local proto = type(f) == "table" and f.itemProto
    if type(proto) == "table" and type(proto.SetItemFromData) == "function" then return f end
    return nil
  end)
  return ok and f or nil
end

-- One BetterBags item button, from the item data it shows (data, else the one it drew last).
function BI.UpdateBetterBags(item, data)
  if type(item) ~= "table" or type(item.button) ~= "table" then return end
  local btn = item.button
  if not A.BagBadges.On() then
    if btn.agbBadge then btn.agbBadge:Hide() end
    return
  end
  if type(data) ~= "table" then data = item.currentData end
  local info = type(data) == "table" and not data.isItemEmpty and data.itemInfo
  local link = type(info) == "table" and info.itemLink
  draw(btn, type(link) == "string" and A.BagBadges.Action(link, info.isBound == true, data.bagid, data.slotid) or nil)
end

local function hideBetterBags(item)
  local btn = type(item) == "table" and item.button
  if type(btn) == "table" and btn.agbBadge then btn.agbBadge:Hide() end
end

-- Post-hook BetterBags' item draw (and its reset) on the prototype every item button reads its methods from.
local function registerBetterBags()
  if hooked.betterbags then return end
  local f = betterBags()
  if not f then return end
  hooked.betterbags = f
  hooksecurefunc(f.itemProto, "SetItemFromData", function(item, _, data) BI.UpdateBetterBags(item, data) end)
  if type(f.itemProto.ResetVisuals) == "function" then hooksecurefunc(f.itemProto, "ResetVisuals", hideBetterBags) end
end

-- Redraw the BetterBags item buttons it has put in a bag window (shown holders, open or closed bags: one it shows
-- again unchanged is not drawn again).
local function refreshBetterBags()
  local items = hooked.betterbags.activeItems
  if type(items) ~= "table" then return end
  for item in pairs(items) do
    if type(item) == "table" and shown(item.frame) then BI.UpdateBetterBags(item) end
  end
end

-- Baganator's corner widget: its own settings place it (first in the corner of settings.bagBadgeCorner) and its item
-- details (link, bound) price it.
local function registerBaganator()
  if hooked.baganator then return end
  local api = baganator()
  if not api then return end
  hooked.baganator = true
  local corner = BI.BAGANATOR_CORNER[A.BagBadges.Corner(settings())]
  pcall(api.RegisterCornerWidget, L["Ledger sell badge"], BI.BAGANATOR_ID, function(fs, details)
    if not A.BagBadges.On() or type(details) ~= "table" or type(details.itemLink) ~= "string" then return false end
    local way = A.BagBadges.Action(details.itemLink, details.isBound == true)
    local b = way and A.BagBadges.Badge(way, A.Util.AH())
    if not b then return false end
    fs:SetText(b.text)
    fs:SetTextColor(b.r, b.g, b.b)
    return true
  end, function(itemButton)
    local fs = itemButton:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    styleBadge(fs)
    fs.sizeFont = true
    return fs
  end, { corner = corner, priority = 1 })
end

-- Hook the game's bag and bank redraws and register with Baganator, each once (and a container frame made later on
-- the next call).
function BI.Install()
  if type(hooksecurefunc) ~= "function" then return end
  if not hooked.container and type(ContainerFrame_Update) == "function" then
    hooksecurefunc("ContainerFrame_Update", BI.UpdateFrame)
    hooked.container = true
  end
  for _, f in ipairs(containerFrames()) do
    if not hooked[f] and mixin(f, "UpdateItems") then
      hooksecurefunc(f, "UpdateItems", BI.UpdateFrame)
      hooked[f] = true
    end
  end
  if not hooked.bank and type(BankFrameItemButton_Update) == "function" then
    hooksecurefunc("BankFrameItemButton_Update", BI.UpdateBankButton)
    hooked.bank = true
  end
  registerBaganator()
  registerBetterBags()
end

-- Ask Baganator to redraw its corner widgets: only while our widget sits in one of its corners, and only the widgets
-- (RefreshReason.ItemWidgets, where its version has it) rather than a full content refresh.
local function refreshBaganator()
  local api = baganator()
  if not (api and type(api.RequestItemButtonsRefresh) == "function") then return end
  if type(api.IsCornerWidgetActive) == "function" then
    local ok, active = pcall(api.IsCornerWidgetActive, BI.BAGANATOR_ID)
    if ok and active == false then return end
  end
  local ok, reason = pcall(function() return Baganator.Constants.RefreshReason.ItemWidgets end)
  if ok and reason ~= nil then pcall(api.RequestItemButtonsRefresh, { reason }) else pcall(api.RequestItemButtonsRefresh) end
end

-- Redraw the badges on what is open (BagBadges.Notify): the shown container frames, the bank's slots while it is
-- open, Baganator's and BetterBags' buttons; when the badges are off, hide every badge made.
function BI.Refresh()
  if A.BagBadges.On() then
    BI.Install()
    for _, f in ipairs(containerFrames()) do
      if shown(f) then BI.UpdateFrame(f) end
    end
    if shown(BankFrame) then
      for i = 1, NUM_BANKGENERIC_SLOTS or 28 do
        local b = _G["BankFrameItem" .. i]
        if b then BI.UpdateBankButton(b) end
      end
    end
    if hooked.betterbags then refreshBetterBags() end
  else
    for btn in pairs(marked) do btn.agbBadge:Hide() end
  end
  if hooked.baganator then refreshBaganator() end
end

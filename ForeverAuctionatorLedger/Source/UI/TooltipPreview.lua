-- The tooltip editor's preview (FAL-538): a panel beside the window while Settings > Tooltips is on screen. It shows a real
-- item tooltip of the addon's own (GameTooltipTemplate) with the Ledger block the current settings build, for the key the
-- switch (No key / Shift / Alt) names, never the keys held on the keyboard. The sample items are one of your bags' BoE and
-- bound items, Light Leather and a recipe; an item shift-clicked or dropped on the panel joins them until it closes.
-- A click on a Ledger row turns its line off. The tooltip hooks (T.SkipTooltip) leave this tooltip alone: the block is
-- drawn here, once. It docks like the item peek: outside the window's right edge, else its left, else over the page.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local T = A.Tooltip
local U = A.Util
local IS = A.ItemStats

local TP = {}
UI.TooltipPreview = TP

local WIDTH = 300 -- the panel, frame included
local GAP = 4     -- between the window and the docked panel
local PAD = 8
local ICON = 32

-- Fixed items for a bag without a match: a BoE green (Forest Leather Bracers), a vendor recipe (Recipe: Goretusk Liver Pie)
-- and Light Leather. All three are in the Classic data the addon ships (tests/tooltip_editor.lua pins them).
TP.FIXED = { boe = 3202, recipe = 2697, leather = 2318 }
local CHEST, MAIN_HAND = 5, 16 -- inventory slots
local RECIPE_CLASS, BIND_ON_EQUIP = 9, 2

local view = "always" -- the key the switch shows: a T.VIEWS key
local samples, selected = {}, 1
local f, body, tabs, row, slot, tip, note
local sampleButtons = {}
local overlays = {}
local listeners, placeListeners = {}, {} -- fn(): a settings page re-reads its chips and redraws; fn(side): the panel was placed
local side = nil -- "right" | "left" | "inside" once placed
local win

function TP.View() return view end
function TP.Side() return side end
function TP.Samples() return samples, selected end
function TP.Frame() return f end
function TP.Tooltip() return tip end
function TP.Overlays() return overlays end
function TP.Shown() return f ~= nil and f:IsShown() and f:IsVisible() end

-- fn() runs after the switch or a click on a preview row changed what the settings page shows.
function TP.OnEdit(fn) listeners[#listeners + 1] = fn end
-- fn(side) runs when the panel is placed or hidden (side nil).
function TP.OnPlace(fn) placeListeners[#placeListeners + 1] = fn end
function TP.Width() return WIDTH + GAP end

local function edited()
  if #listeners == 0 then return TP.Refresh() end
  for _, fn in ipairs(listeners) do fn() end
end

-- ## Items ------------------------------------------------------------------------

local function nameOf(id)
  if C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, id)
    if ok and type(n) == "string" then return n end
  end
  if GetItemInfo then
    local ok, n = pcall(GetItemInfo, id)
    if ok and type(n) == "string" then return n end
  end
  return A.Market and A.Market.NameOf and A.Market.NameOf(id) or nil
end

local function linkOf(id)
  return ("|cffffffff|Hitem:%d::::::::|h[%s]|h|r"):format(id, nameOf(id) or "?")
end

local function classAndBind(link)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not fn then return nil end
  local ok, a, _, _, _, _, _, _, _, _, _, _, classID, _, bindType = pcall(fn, link)
  if ok and type(a) == "string" then return classID, bindType end
end

-- Sample entries from what is in the bags and worn: boe, soulbound and recipe, each nil when none is found.
local function scanBags()
  local found = {}
  local get = C_Container and C_Container.GetContainerItemInfo
  local count = C_Container and C_Container.GetContainerNumSlots
  if not (get and count) then return found end
  for bag = 0, 4 do
    local ok, n = pcall(count, bag)
    for slotN = 1, (ok and tonumber(n)) or 0 do
      local okI, info = pcall(get, bag, slotN)
      if okI and type(info) == "table" and info.itemID and info.hyperlink then
        local classID, bindType = classAndBind(info.hyperlink)
        local entry = { bag = bag, slot = slotN, id = info.itemID, link = info.hyperlink }
        if info.isBound then
          found.bound = found.bound or entry
        elseif bindType == BIND_ON_EQUIP then
          found.boe = found.boe or entry
        end
        if classID == RECIPE_CLASS then found.recipe = found.recipe or entry end
      end
    end
  end
  return found
end

local function worn()
  if not GetInventoryItemLink then return nil end
  for _, inv in ipairs({ CHEST, MAIN_HAND }) do
    local ok, link = pcall(GetInventoryItemLink, "player", inv)
    if ok and type(link) == "string" then return { inv = inv, id = U.ItemIDFromLink(link), link = link } end
  end
end

local function fixed(id) return { id = id, link = linkOf(id), fixed = true } end

-- The samples: BoE, Soulbound, Light Leather, Recipe.
function TP.FindSamples()
  local found = scanBags()
  local list = {}
  local function add(key, label, e) e.key, e.label = key, label; list[#list + 1] = e end
  add("boe", L["BoE item"], found.boe or fixed(TP.FIXED.boe))
  add("bound", L["Soulbound item"], found.bound or worn() or fixed(TP.FIXED.boe))
  add("leather", L["Light Leather"], fixed(TP.FIXED.leather))
  add("recipe", L["Recipe"], found.recipe or fixed(TP.FIXED.recipe))
  return list
end

-- Adds an item (a link) as the "Your item" button and selects it.
function TP.AddItem(link)
  if type(link) ~= "string" then return false end
  local id = U.ItemIDFromLink(link)
  if not id then return false end
  local entry = { key = "own", label = L["Your item"], id = id, link = link }
  if samples[#samples] and samples[#samples].key == "own" then samples[#samples] = entry else samples[#samples + 1] = entry end
  selected = #samples
  TP.Refresh()
  return true
end

-- ## Drawing ----------------------------------------------------------------------

-- The item still in the bag slot or worn slot it was found in; else nil, and the sample falls back to its link.
local function stillThere(s)
  if s.bag then
    local get = C_Container and C_Container.GetContainerItemInfo
    local ok, info = pcall(get, s.bag, s.slot)
    return ok and type(info) == "table" and info.itemID == s.id
  end
  if s.inv then
    local ok, link = pcall(GetInventoryItemLink, "player", s.inv)
    return ok and type(link) == "string" and U.ItemIDFromLink(link) == s.id
  end
end

local function setLines(s)
  tip:SetOwner(slot, "ANCHOR_NONE")
  tip:ClearAllPoints()
  tip:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
  if (s.bag or s.inv) and not stillThere(s) then s.bag, s.slot, s.inv = nil, nil, nil end -- moved, sold or swapped since
  if s.bag then tip:SetBagItem(s.bag, s.slot)
  elseif s.inv then tip:SetInventoryItem("player", s.inv)
  else tip:SetHyperlink(s.link) end
end

local function tipData()
  if not tip.GetTooltipData then return nil end
  local ok, d = pcall(tip.GetTooltipData, tip)
  return ok and type(d) == "table" and d or nil
end

-- The tooltip's own text lines, for the flags when the client gives no tooltip data.
local function textLines()
  local out, name = {}, tip:GetName()
  if not name then return out end
  for i = 1, tip:NumLines() do
    local fs = _G[name .. "TextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" then out[#out + 1] = t end
  end
  return out
end

local function clearOverlays()
  for _, ov in ipairs(overlays) do ov:Hide(); ov.key = nil end
end

local function overlay(i)
  local ov = overlays[i]
  if ov then return ov end
  ov = CreateFrame("Button", nil, tip)
  ov:SetFrameLevel(tip:GetFrameLevel() + 5)
  ov:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  local hl = ov:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 0.82, 0, 0.18) end
  ov:SetScript("OnClick", function(self)
    if not (self.key and A.DB.ready) then return end
    T.Config().lines[self.key] = "off"
    IS.Invalidate()
    edited()
  end)
  overlays[i] = ov
  return ov
end

local function placeOverlays(marks)
  local name = tip:GetName()
  clearOverlays()
  for i, m in ipairs(marks) do
    local fs = name and _G[name .. "TextLeft" .. m.line]
    if fs then
      local ov = overlay(i)
      ov.key = m.key
      ov:ClearAllPoints()
      ov:SetPoint("TOPLEFT", fs, "TOPLEFT", -4, 1)
      ov:SetPoint("BOTTOMLEFT", fs, "BOTTOMLEFT", -4, -1)
      ov:SetPoint("RIGHT", tip, "RIGHT", -4, 0)
      ov:Show()
    end
  end
end

local function fit()
  if not f then return end
  local th = math.max(20, math.ceil(tip:GetHeight() or 20))
  slot:SetHeight(th)
  local top = S.Metric("winTop") or 28
  local h = top + PAD + tabs[1]:GetHeight() + 6 + ICON + 8 + th + 8 + math.ceil(note:GetStringHeight() or 12)
    + PAD + (S.Metric("winBottom") or 6)
  local limit = win and win:GetHeight() or h
  f:SetHeight(math.min(h, math.max(limit, 120)))
end

local function item(s)
  local data = tipData()
  local link = s.link
  local id = s.id
  local it = { itemID = id, link = link, name = U.NameFromLink(link or "") or nameOf(id) }
  it.flags = A.SellAdvisor.TooltipFlags(data or textLines())
  it.held = T.HeldAt(data, id)
  it.stack = T.StackOf(data)
  return it, data
end

-- The tooltip for the selected sample under the switch's key.
local drawN = 0   -- each Draw's number: the next frame's overlay pass only belongs to the newest one
local waitingID   -- the sample item whose name the client has not sent yet (GET_ITEM_INFO_RECEIVED redraws for it)
function TP.Draw()
  if not (f and tip and A.DB.ready) then return end
  local s = samples[selected]
  if not s then return end
  drawN = drawN + 1
  local mine = drawN
  local marks = {}
  waitingID = nil
  if not s.id or not nameOf(s.id) and not s.bag and not s.inv then
    -- the client has not loaded it: its name comes with GET_ITEM_INFO_RECEIVED
    waitingID = s.id
    tip:SetOwner(slot, "ANCHOR_NONE")
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
    tip:SetText(L["Loading..."])
    if s.id and C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, s.id) end
    tip:Show()
    clearOverlays()
    fit()
    return
  end
  if s.fixed then s.link = linkOf(s.id) end -- built before its name arrived: "[?]"
  setLines(s)
  if A.Modules.On("tooltip") then
    local cfg = T.Config()
    local now = time()
    local it = item(s)
    local dbKey = A.History and A.History.DBKeyForItem(it.link or it.itemID)
    if cfg.lines.bagSlot ~= "off" then it.slots = A.BagSlots.Seen(A.DB.Get(), it.itemID, tipData()) end
    T.AddLastTrades(tip, it, cfg)
    local St, Mk = T.Gather(it, dbKey, cfg, now)
    T.AddBlock(tip, St, Mk, cfg, { shift = view == "shift", alt = view == "alt" }, now, false, marks)
  end
  tip:Show()
  placeOverlays(marks)
  fit()
  if C_Timer and C_Timer.After then
    C_Timer.After(0, function() -- the tooltip sizes itself a frame late
      if mine == drawN and f:IsVisible() then fit(); placeOverlays(marks) end
    end)
  end
end

-- ## Panel ------------------------------------------------------------------------

local function paintTabs()
  for _, b in ipairs(tabs) do b:SetSelected(b.view == view) end
end

local function paintSamples()
  for i, b in ipairs(sampleButtons) do
    local s = samples[i]
    b:SetShown(s ~= nil)
    if s then
      b.icon:Set(s.id, nil)
      b.sel:SetShown(i == selected)
      b.sample = s
    end
  end
end

function TP.Refresh()
  if not TP.Shown() then return end
  paintTabs()
  paintSamples()
  TP.Draw()
  TP.Place()
end

function TP.SetView(v)
  if view == v then return end
  view = v
  edited()
end

local function build()
  for _, template in ipairs({ "ButtonFrameTemplate", "BasicFrameTemplateWithInset" }) do
    local ok, frame = pcall(CreateFrame, "Frame", nil, win, template)
    if ok and frame then f = frame; break end
  end
  if not f then error("no usable frame template") end
  pcall(ButtonFrameTemplate_HidePortrait, f)
  pcall(ButtonFrameTemplate_HideButtonBar, f)
  if f.Inset then f.Inset:Hide() end
  local lvl = win:GetFrameLevel() + 100
  f:SetFrameLevel(lvl)
  if f.NineSlice then f.NineSlice:SetFrameLevel(lvl) end
  f:EnableMouse(true)
  S.SkinRoot(f)
  f:Hide()

  body = S.Panel(f, { role = "side" })
  S.Backdrop(body)
  local function dress()
    S.DecorateDrawer(f)
    local pad, top = S.Metric("winPad"), S.Metric("winTop") or 28
    f:SetWidth(WIDTH)
    body:ClearAllPoints()
    body:SetPoint("TOPLEFT", f, "TOPLEFT", pad, -top)
    body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -pad, S.Metric("winBottom"))
  end
  TP.dress = dress

  -- the switch
  tabs = {}
  for i, v in ipairs(T.VIEWS) do
    local b = S.Button(body, T.VIEW_LABEL[v], 80, nil, function() TP.SetView(v) end)
    b.view = v
    tabs[i] = b
  end

  -- the samples
  for i = 1, 5 do
    local b = CreateFrame("Button", nil, body)
    b:SetSize(ICON, ICON)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetPoint("TOPLEFT", b, "TOPLEFT", -2, 2)
    b.sel:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", 2, -2)
    S.SetColor(b.sel, C.gold, 0.9)
    b.icon = S.Icon(b, ICON)
    b.icon:SetAllPoints(b)
    b:SetScript("OnClick", function()
      if samples[i] then selected = i; TP.Refresh() end
    end)
    b:SetScript("OnEnter", function(self_)
      local s = samples[i]
      local g = S.Tip(self_, "ANCHOR_BOTTOM")
      if not (g and s) then return end
      g:Title(s.label)
      g:Line(nameOf(s.id) or L["Loading..."])
      g:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    sampleButtons[i] = b
  end

  -- the tooltip: its own, owned by the slot
  slot = CreateFrame("Frame", nil, body)
  local ok, g = pcall(CreateFrame, "GameTooltip", "AHLedgerPreviewTooltip", body, "GameTooltipTemplate")
  if not (ok and g) then error("no tooltip frame: " .. tostring(g)) end
  tip = g
  T.SkipTooltip(tip)
  tip:SetFrameStrata(f:GetFrameStrata())
  tip:SetFrameLevel(lvl + 10)

  note = S.Text(body, S.FONT_SMALL, "LEFT", C.dim)
  note:SetWordWrap(true)
  note:SetText(L["Click a Ledger line to turn it off. Shift-click an item or drop it here to preview it."])

  local function drop()
    local kind, id, link = GetCursorInfo()
    if kind == "item" and type(id) == "number" and TP.AddItem(link or linkOf(id)) and ClearCursor then ClearCursor() end
  end
  for _, fr in ipairs({ f, body, slot }) do fr:SetScript("OnReceiveDrag", drop) end

  local function layout()
    dress()
    local w = WIDTH - 2 * S.Metric("winPad") - 2 * PAD
    -- each segment fits its label ("Без клавиши" is longer than Shift and Alt); the room left is shared out evenly
    local need, sum = {}, 0
    for i, b in ipairs(tabs) do
      local fs = b.fs
      local tw = fs and (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0
      need[i] = math.ceil(tw or 0) + 16
      sum = sum + need[i]
    end
    local gaps = 4 * (#tabs - 1)
    local extra = math.floor((w - gaps - sum) / #tabs)
    local x = PAD
    for i, b in ipairs(tabs) do
      local bw = extra >= 0 and need[i] + extra or math.floor((w - gaps) / #tabs)
      b:SetWidth(bw)
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", body, "TOPLEFT", x, -PAD)
      x = x + bw + 4
    end
    local y = PAD + tabs[1]:GetHeight() + 6
    for i, b in ipairs(sampleButtons) do
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", body, "TOPLEFT", PAD + 2 + (i - 1) * (ICON + 6), -y)
    end
    y = y + ICON + 8
    slot:ClearAllPoints()
    slot:SetPoint("TOPLEFT", body, "TOPLEFT", PAD, -y)
    slot:SetWidth(w)
    note:ClearAllPoints()
    note:SetPoint("TOPLEFT", slot, "BOTTOMLEFT", 0, -8)
    note:SetWidth(w)
  end
  TP.layout = layout

  win:HookScript("OnHide", function() TP.SetActive(false) end)
  win:HookScript("OnDragStop", function() if f:IsShown() then TP.Place() end end)
  win:HookScript("OnSizeChanged", function() if f:IsShown() then TP.Place() end end)
  S.OnRelayout(function() if f:IsVisible() then layout(); TP.Refresh() end end)
  A.Data.Subscribe(function() TP.Refresh() end)
  A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, id)
    if waitingID and (id == nil or id == waitingID) then TP.Refresh() end
  end)
  if hooksecurefunc and HandleModifiedItemClick then
    pcall(hooksecurefunc, "HandleModifiedItemClick", function(link)
      if not TP.Shown() or not (IsShiftKeyDown and IsShiftKeyDown()) then return end
      if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil then return end
      pcall(TP.AddItem, link)
    end)
  end
  layout()
end

-- "right" | "left" | "inside": the panel next to the window's right edge, else its left, else over the page's right part.
function TP.Place()
  if not f then return end
  TP.dress()
  local scale = win:GetEffectiveScale()
  local l, r = win:GetLeft(), win:GetRight()
  local screenW = UIParent:GetRight() * UIParent:GetEffectiveScale()
  local need = (f:GetWidth() + GAP) * scale
  local where = "inside"
  if r and r * scale + need <= screenW then where = "right"
  elseif l and l * scale - need >= 0 then where = "left" end
  f:ClearAllPoints()
  if where == "right" then
    f:SetPoint("TOPLEFT", win, "TOPRIGHT", GAP, 0)
  elseif where == "left" then
    f:SetPoint("TOPRIGHT", win, "TOPLEFT", -GAP, 0)
  else
    local pad = S.Metric("winPad")
    local nav = win.view and win.view.nav
    if nav then f:SetPoint("TOPRIGHT", nav, "BOTTOMRIGHT", 0, -GAP) else f:SetPoint("TOPRIGHT", win, "TOPRIGHT", -pad, -(S.Metric("winTop") or 28)) end
  end
  if where ~= side then
    side = where
    for _, fn in ipairs(placeListeners) do fn(where) end
  end
end

-- on: Settings > Tooltips is the page on screen (the window and the page shown); the panel follows. It opens on No key.
function TP.SetActive(on)
  if on then
    win = win or UI.GetWindow()
    if not win then return end
    if not f then build() end
    if not f:IsShown() then
      view = "always"
      samples = TP.FindSamples()
      selected = 1
      if win.peek and win.peek.Close then win.peek:Close() end -- the preview takes the item peek's place beside the window
      f:Show()
    end
    TP.layout()
    TP.Refresh()
  elseif f and f:IsShown() then
    f:Hide()
    tip:Hide()
    clearOverlays()
    side = nil
    for _, fn in ipairs(placeListeners) do fn(nil) end
  end
end

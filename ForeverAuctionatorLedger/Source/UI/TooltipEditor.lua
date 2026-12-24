-- The Tooltip Editor (FAL-552): a window of its own, opened from Settings > Tooltips > Tooltip Editor. Left, every Ledger line with its
-- On / Shift / Alt / Off buttons, the presets, a filter, the switches around the block and Reset. Right, a live preview:
-- a real tooltip of the addon's own (GameTooltipTemplate, T.SkipTooltip: the hooks leave it alone) for one of eight
-- samples (soulbound gear, BoE, trade good, consumable, recipe, crate, a mob, a node) or an item shift-clicked or dropped on it, under
-- the key its On / Shift / Alt chips name, or the Shift or Alt key the player holds while the editor is shown (a
-- release goes back to the chip). The edit view also draws the lines that are off
-- or wait for another key, dimmed; the player view is exactly what the player sees. A click on a preview row cycles its
-- mode, a drag (or Alt+Up / Alt+Down over it) moves it inside its block, and hovering a row lights its row in the list
-- and back. Every edit is saved at once.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local T = A.Tooltip
local U = A.Util
local IS = A.ItemStats

local TE = {}
UI.TooltipEditor = TE

local NAME = "FALTooltipEditor"
local DEFAULT_W, DEFAULT_H, MIN_W, MIN_H = 1000, 620, 840, 498
local TOP, PAD, GAP = 30, 8, 10
local MARGIN = 70  -- left of the tooltip: each row's pill and grip
local ICON = 28
local MAX_OWN = 4  -- items added by a shift-click or a drop, newest kept

-- Fixed samples when the bags hold no match (tests/tooltip_editor.lua pins them): a soulbound dungeon boss drop (Cruel Barb,
-- Edwin VanCleef), a BoE green (Forest Leather Bracers) and a vendor recipe (Recipe: Goretusk Liver Pie) from the data the
-- addon ships, Peacebloom (a Crates bundle), Superior Mana Potion and a Waylaid Crate (Apprentice Herbs).
TE.FIXED = { gear = 5191, boe = 3202, trade = 2447, consumable = 13443, recipe = 2697, crate = 248682 }
local CONSUMABLE_CLASS, WEAPON_CLASS, ARMOR_CLASS, TRADE_CLASS, RECIPE_CLASS, BIND_ON_EQUIP = 0, 2, 4, 7, 9, 2
local UNIT_ICON = { mob = "Interface\\Icons\\Ability_Hunter_Pet_Wolf", node = "Interface\\Icons\\INV_Ore_Copper_01" }
local MODE_COLOR = { always = "green", shift = "blue", alt = "orange", off = "grey" }
local SELL_PRICE_TEXT = rawget(_G, "SELL_PRICE")

local view, edit = "always", true -- view: the key of the clicked chip
local held             -- "shift" / "alt" while the player holds that key, over the clicked chip
local samples, selected = {}, 1
local filter, onlyItem = "", true
local f, left, right, tip, slot, scroll, content, list, listContent, insert
local master, presetBtns, presetLabel, search, onlyCheck, resetBtn, summary, presetHead
local nameFs, sampleFlow, sampleHost, sampleBtns, viewBtns, pills, viewNote, helpFs, doneBtn, backBtn
local rows, heads, extras, noMatch, listNote = {}, {}, {}, nil, nil
local overlays, marks = {}, {}
local hovered          -- the key lit in the list and the preview
local hasMemo = {}     -- [sample] = { [key] = true }: the lines it has
local drag             -- { key, group } while a row is dragged
local justDragged

function TE.Frame() return f end
function TE.Shown() return f ~= nil and f:IsShown() end
-- The key the preview reads: the one held, else the clicked chip's.
local function shownView() return held or view end
function TE.View() return shownView() end
function TE.Edit() return edit end
function TE.Samples() return samples, selected end
function TE.Tooltip() return tip end
function TE.Overlays() return overlays end
function TE.Rows() return rows end
function TE.Presets() return presetBtns end
function TE.PresetLabel() return presetLabel end
function TE.Extras() return extras end
-- The window's own controls, for the tests: master, search (its .edit), only, reset, done, back, keys[i] (the chips
-- that switch the key, .view "always" / "shift" / "alt"), chips (all four, Off last), views[1] edit / views[2] player, note (the line under them).
function TE.Controls()
  local keys = {}
  for _, p in ipairs(pills or {}) do if p.view then keys[#keys + 1] = p end end
  return { master = master, search = search, only = onlyCheck, reset = resetBtn, done = doneBtn, back = backBtn,
    keys = keys, chips = pills, views = viewBtns, note = viewNote }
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

local function itemInfo(link)
  local fn = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not fn then return nil end
  local ok, a, _, _, _, _, _, _, _, _, _, _, classID, subID, bindType = pcall(fn, link)
  if ok and type(a) == "string" then return classID, subID, bindType end
end

-- The first soulbound gear, BoE item, trade good, consumable and recipe in the bags, each nil when there is none.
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
        local classID, _, bindType = itemInfo(info.hyperlink)
        local entry = { bag = bag, slot = slotN, id = info.itemID, link = info.hyperlink }
        local gear = classID == WEAPON_CLASS or classID == ARMOR_CLASS -- Gear and BoE: weapons and armour only, so no
        if gear and info.isBound then found.gear = found.gear or entry end -- item fills two samples
        if gear and not info.isBound and bindType == BIND_ON_EQUIP then found.boe = found.boe or entry end
        if classID == TRADE_CLASS then found.trade = found.trade or entry end
        if classID == CONSUMABLE_CLASS then found.consumable = found.consumable or entry end
        if classID == RECIPE_CLASS then found.recipe = found.recipe or entry end
      end
    end
  end
  return found
end

local function fixed(id) return { id = id, link = linkOf(id), fixed = true } end

-- The eight samples: Gear, BoE, Trade good, Consumable, Recipe (from the bags, else fixed), Crate, then the mob and the node.
local BAG_SAMPLES = { { "gear", L["Gear"] }, { "boe", L["BoE"] }, { "trade", L["Trade good"] }, { "consumable", L["Consumable"] },
  { "recipe", L["Recipe"] } }
function TE.FindSamples()
  local found = scanBags()
  local out = {}
  local function add(key, label, e) e.key, e.label = key, label; out[#out + 1] = e end
  for _, k in ipairs(BAG_SAMPLES) do add(k[1], k[2], found[k[1]] or fixed(TE.FIXED[k[1]])) end
  add("crate", L["Crate"], fixed(TE.FIXED.crate))
  add("mob", L["Mob"], { unit = "mob" })
  add("node", L["Node"], { unit = "node" })
  return out
end

-- ## Drawing ----------------------------------------------------------------------

local function stillThere(s)
  if not s.bag then return false end
  local get = C_Container and C_Container.GetContainerItemInfo
  local ok, info = pcall(get, s.bag, s.slot)
  return ok and type(info) == "table" and info.itemID == s.id
end

local function own()
  tip:SetOwner(slot, "ANCHOR_NONE")
  tip:ClearAllPoints()
  tip:SetPoint("TOPLEFT", slot, "TOPLEFT", 0, 0)
end

local function tipData()
  if not tip.GetTooltipData then return nil end
  local ok, d = pcall(tip.GetTooltipData, tip)
  return ok and type(d) == "table" and d or nil
end

local function textLines()
  local out, name = {}, tip:GetName()
  for i = 1, tip:NumLines() do
    local fs = _G[name .. "TextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if type(t) == "string" then out[#out + 1] = t end
  end
  return out
end

local function line(i, side) return _G[tip:GetName() .. (side or "TextLeft") .. i] end

local function itemOf(s, data)
  local it = { itemID = s.id, link = s.link, name = U.NameFromLink(s.link or "") or nameOf(s.id) }
  it.flags = A.SellAdvisor.TooltipFlags(data or {})
  it.held = T.HeldAt(data, s.id)
  -- the fixed gear's link reads "Binds when picked up" until it is looted: preview it as the soulbound copy in your bags
  -- it stands for (SellAdvisor.ForItem gives a bound item a verdict only there)
  if s.key == "gear" and s.fixed then it.flags.bound, it.flags.soul, it.held = true, true, "bags" end
  it.stack = T.StackOf(data)
  return it
end

local function modeOf(key)
  local cfg = T.Config()
  if key == "lastTrades" then return cfg.lastTrades and "always" or "off" end
  if key == "hint" then return cfg.hint and "always" or "off" end
  if key == "groupHeads" then return cfg.groupHeads and "always" or "off" end
  if key == "sellPrice" then return cfg.hideSellPrice and "off" or "always" end
  return cfg.lines[key]
end

-- The lines sample s has (whatever their modes), by key; kept until the samples or a switch changes. A data change drops
-- the selected sample's memo and marks the others stale: they are read again at most every STALE_AFTER seconds, and only
-- when a greyed row asks which samples have its line.
local STALE_AFTER = 30
local function hasOf(s)
  local memo = hasMemo[s]
  local now = time()
  if memo and not (memo._stale and now - memo._t >= STALE_AFTER) then return memo end
  memo = { _t = now }
  local cfg = T.Config()
  if s.unit then
    local data, unit = T.SampleUnit(s.unit)
    for _, l in ipairs(T.LINES) do memo[l.key] = T.HasLine(data, nil, cfg, l.key, now, unit) end
  elseif s.id then
    local it = s.it or itemOf(s, nil)
    local dbKey = A.History and A.History.DBKeyForItem(it.link or it.itemID)
    local on = T.AllOn(cfg)
    it.slots = it.slots or A.BagSlots.Seen(A.DB.Get(), it.itemID, nil)
    local St, Mk = T.Gather(it, dbKey, on, now)
    for _, l in ipairs(T.LINES) do memo[l.key] = T.HasLine(St, Mk, cfg, l.key, now) end
  end
  hasMemo[s] = memo
  return memo
end

local function clearHas() hasMemo = {} end

local function staleHas()
  for s, memo in pairs(hasMemo) do
    if s == samples[selected] then hasMemo[s] = nil else memo._stale = true end
  end
end

local function color(key) return C[MODE_COLOR[key] or "grey"] or C.text end

-- Whether a preview row can be dragged: a line's row, but not the verdict while it sits in the header.
local function movable(key)
  return T.LINE[key] ~= nil and not (key == "verdict" and T.Config().verdictAt == "header")
end

local function paintOverlay(ov)
  local lit = hovered ~= nil and ov.key == hovered
  ov.hl:SetShown(lit)
  local m = modeOf(ov.key)
  local c = color(m)
  S.SetColor(ov.edge, c, 0.9)
  if ov.first then
    ov.pill:Show()
    ov.pillText:SetText(T.MODE_LABEL[m] or "")
    ov.pillText:SetTextColor(c[1], c[2], c[3])
    S.SetColor(ov.pillBg, c, 0.18)
    ov.pill:SetWidth(math.ceil(ov.pillText:GetStringWidth() or 20) + 10)
    ov.grip:SetShown(movable(ov.key))
  else
    ov.pill:Hide()
    ov.grip:Hide()
  end
end

local function paintHover()
  for _, ov in ipairs(overlays) do if ov:IsShown() then paintOverlay(ov) end end
  for key, r in pairs(rows) do r.hl:SetShown(key == hovered) end
  for key, r in pairs(extras) do if r.hl then r.hl:SetShown(r.hover == hovered) end end
end

-- Scrolls the list so the row of `key` shows.
local function reveal(key)
  local r = rows[key]
  if not (r and r.frame:IsShown() and r.y) then
    for _, e in pairs(extras) do if e.hover == key and e.frame:IsShown() then r = e end end
  end
  if not (r and r.y) then return end
  local top, h = list:GetVerticalScroll() or 0, list:GetHeight() or 0
  local rh = r.frame:GetHeight() or 0
  local range = list:GetVerticalScrollRange() or 0
  if r.y < top then list:SetVerticalScroll(math.max(0, r.y))
  elseif r.y + rh > top + h then list:SetVerticalScroll(math.min(range, r.y + rh - h)) end
end

local function setHover(key, show)
  hovered = key
  paintHover()
  if key and show then reveal(key) end
end

local edited -- forward

local function setMode(key, mode)
  local cfg = T.Config()
  if key == "lastTrades" then cfg.lastTrades = mode ~= "off"
  elseif key == "hint" then cfg.hint = mode ~= "off"
  elseif key == "groupHeads" then cfg.groupHeads = mode ~= "off"
  elseif key == "sellPrice" then cfg.hideSellPrice = mode == "off"; clearHas()
  elseif T.LINE[key] then cfg.lines[key] = mode
  else return end
  edited()
end

-- A click on a preview row: a line goes On, Shift, Alt, Off, On; a switch goes On, Off.
local function cycle(key)
  local m = modeOf(key)
  if not m then return end
  if not T.LINE[key] then return setMode(key, m == "off" and "always" or "off") end
  for i, v in ipairs(T.MODES) do
    if v == m then return setMode(key, T.MODES[i % #T.MODES + 1]) end
  end
end

-- The first rows of group g's movable lines in the preview, top to bottom.
local function firstRows(g)
  local out = {}
  for _, ov in ipairs(overlays) do
    if ov:IsShown() and ov.first and ov.group == g and movable(ov.key) then out[#out + 1] = ov end
  end
  return out
end

-- A short message over the preview ("A line moves only inside its block."), gone after a few seconds.
local noticeFs, noticeN = nil, 0
local function notify(text)
  if not noticeFs then return end
  noticeN = noticeN + 1
  local mine = noticeN
  noticeFs:SetText(text)
  noticeFs:Show()
  if C_Timer and C_Timer.After then
    C_Timer.After(3, function() if noticeN == mine then noticeFs:Hide() end end)
  end
end
function TE.Notice() return noticeFs and noticeFs:IsShown() and noticeFs:GetText() or nil end

-- The shown line line `key` would swap with going up (dir -1) or down (dir 1) in its block, or nil at the block's edge.
local function neighbour(key, dir)
  local l = T.LINE[key]
  if not l then return nil end
  local list_ = firstRows(l.group)
  for i, ov in ipairs(list_) do
    if ov.key == key then return list_[i + dir] end
  end
end

-- Moves line `key` one shown place up (dir -1) or down (dir 1) in its block; at the edge it says why it does not.
local function moveBy(key, dir)
  local t = neighbour(key, dir)
  if not t then
    if T.LINE[key] then notify(L["A line moves only inside its block."]) end
    return false
  end
  if T.MoveLine(T.Config(), key, t.key, dir > 0) then edited(); return true end
  return false
end
TE.MoveBy = moveBy

local function cursor()
  local x, y = GetCursorPosition()
  return x or 0, y or 0
end

-- Where a dragged line would go: the row it would sit before (or after the block's last row), only while the cursor is
-- over the preview and inside the block's span (a few pixels of slack); nil elsewhere, and a drop there does nothing.
local SLACK = 6
local function dropTarget()
  if not (scroll:IsMouseOver() and drag) then return nil end
  local list_ = firstRows(drag.group)
  if #list_ == 0 then return nil end
  local last
  for _, ov in ipairs(overlays) do if ov:IsShown() and ov.group == drag.group and movable(ov.key) then last = ov end end
  local _, cy = cursor()
  local y = cy / (content:GetEffectiveScale() or 1)
  local top, bottom = list_[1]:GetTop(), (last or list_[#list_]):GetBottom()
  if not (top and bottom) or y > top + SLACK or y < bottom - SLACK then return nil end
  for _, ov in ipairs(list_) do
    local t, b = ov:GetTop(), ov:GetBottom()
    if t and b and y > (t + b) / 2 then return ov, false end
  end
  return list_[#list_], true, last
end

local function trackDrag()
  local t, after, last = dropTarget()
  if not t then
    if drag then drag.target = nil end
    insert:Hide()
    return
  end
  drag.target, drag.after = t.key, after
  insert:ClearAllPoints()
  local ref = after and (last or t) or t
  insert:SetPoint("LEFT", content, "LEFT", 4, 0)
  insert:SetPoint("RIGHT", tip, "RIGHT", 0, 0)
  if after then insert:SetPoint("TOP", ref, "BOTTOM", 0, 1) else insert:SetPoint("TOP", ref, "TOP", 0, 1) end
  insert:Show()
end

-- Alt+Up / Alt+Down: the keyboard is the hovered row's (out of combat only) and passes every other key on. After a move
-- the moved line keeps the keys while the cursor stays where it was, so a second Alt+Up moves it again.
local kb -- { key, x, y }
local function keyboardOn(ov, on)
  if InCombatLockdown and InCombatLockdown() then return end
  if not ov.EnableKeyboard then return end
  ov:EnableKeyboard(on)
  if ov.SetPropagateKeyboardInput then ov:SetPropagateKeyboardInput(true) end
end
local function releaseKeyboard()
  for _, ov in ipairs(overlays) do keyboardOn(ov, false) end
end
TE.ReleaseKeyboard = releaseKeyboard

local function keyOf(ov)
  if kb then
    local x, y = cursor()
    if x == kb.x and y == kb.y then return kb.key end
    kb = nil
  end
  return ov.key
end

local function overlay(i)
  local ov = overlays[i]
  if ov then return ov end
  ov = CreateFrame("Button", nil, content)
  ov:SetFrameLevel(tip:GetFrameLevel() + 5)
  ov.hl = ov:CreateTexture(nil, "BACKGROUND")
  ov.hl:SetPoint("TOPLEFT", ov, "TOPLEFT", MARGIN - 2, 0)
  ov.hl:SetPoint("BOTTOMRIGHT", ov, "BOTTOMRIGHT", 0, 0)
  S.SetColor(ov.hl, C.gold, 0.16)
  ov.hl:SetBlendMode("ADD")
  ov.edge = ov:CreateTexture(nil, "ARTWORK")
  ov.edge:SetWidth(2)
  ov.edge:SetPoint("TOPLEFT", ov, "TOPLEFT", MARGIN - 4, 0)
  ov.edge:SetPoint("BOTTOMLEFT", ov, "BOTTOMLEFT", MARGIN - 4, 0)
  ov.pill = CreateFrame("Frame", nil, ov)
  ov.pill:SetHeight(14)
  ov.pill:SetPoint("RIGHT", ov, "LEFT", MARGIN - 8, 0)
  ov.pillBg = ov.pill:CreateTexture(nil, "BACKGROUND")
  ov.pillBg:SetAllPoints()
  ov.pillText = S.Text(ov.pill, S.FONT_TINY, "CENTER")
  ov.pillText:SetPoint("CENTER", ov.pill, "CENTER", 0, 0)
  ov.grip = ov:CreateFontString(nil, "OVERLAY", S.FONT_SMALL)
  ov.grip:SetText(":")
  ov.grip:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
  ov.grip:SetPoint("RIGHT", ov.pill, "LEFT", -4, 0)
  ov:RegisterForDrag("LeftButton")
  ov:SetScript("OnMouseDown", function() justDragged = false end)
  ov:SetScript("OnClick", function(self)
    if justDragged then justDragged = false; return end
    if self.key and A.DB.ready then cycle(self.key) end
  end)
  ov:SetScript("OnEnter", function(self)
    setHover(keyOf(self), true)
    keyboardOn(self, true)
  end)
  ov:SetScript("OnLeave", function(self)
    setHover(nil)
    keyboardOn(self, false)
  end)
  ov:SetScript("OnKeyDown", function(self, key)
    if InCombatLockdown and InCombatLockdown() then return end
    if not self:IsMouseOver() then keyboardOn(self, false); return end
    local dir = (key == "UP" and -1) or (key == "DOWN" and 1) or nil
    local moving = dir and IsAltKeyDown and IsAltKeyDown() and keyOf(self)
    if moving and movable(moving) then
      local can = neighbour(moving, dir) ~= nil
      if self.SetPropagateKeyboardInput then self:SetPropagateKeyboardInput(not can) end
      if moveBy(moving, dir) then
        local x, y = cursor()
        kb = { key = moving, x = x, y = y }
        setHover(moving)
      end
    elseif self.SetPropagateKeyboardInput then
      self:SetPropagateKeyboardInput(true)
    end
  end)
  ov:SetScript("OnDragStart", function(self)
    local l = movable(self.key) and T.LINE[self.key]
    if not l then return end
    drag = { key = self.key, group = l.group }
    trackDrag()
  end)
  ov:SetScript("OnDragStop", function()
    local d = drag
    drag = nil
    insert:Hide()
    justDragged = true
    if not d then return end
    if not d.target then notify(L["A line moves only inside its block."]); return end
    if T.MoveLine(T.Config(), d.key, d.target, d.after) then edited() end
  end)
  ov:SetScript("OnReceiveDrag", function() TE.Drop() end)
  overlays[i] = ov
  return ov
end

-- Overlays are reused in place: one that stays is never hidden, so the row under the cursor keeps its hover and its
-- Alt+Up/Down keyboard across a redraw (a Hide fires OnLeave in game; pressing Alt redraws the preview). The row under
-- the cursor may now be another line: the hover follows it.
local function placeOverlays()
  local n = 0
  for _, m in ipairs(marks) do
    local fs = line(m.line)
    if fs then
      n = n + 1
      local ov = overlay(n)
      ov.key, ov.group, ov.first = m.key, m.group, m.first
      ov:ClearAllPoints()
      ov:SetPoint("TOP", fs, "TOP", 0, 1)
      ov:SetPoint("BOTTOM", fs, "BOTTOM", 0, -1)
      ov:SetPoint("LEFT", content, "LEFT", 0, 0)
      ov:SetPoint("RIGHT", tip, "RIGHT", -4, 0)
      ov:Show()
      paintOverlay(ov)
    end
  end
  for i = n + 1, #overlays do overlays[i]:Hide(); overlays[i].key = nil end
  for i = 1, n do
    local ov = overlays[i]
    if ov:IsMouseOver() and keyOf(ov) ~= hovered then setHover(keyOf(ov)) end
  end
end

-- The tooltip fits the pane: scaled down when it is wider than the room beside the pills.
local function fit()
  local room = math.max(120, (scroll:GetWidth() or 300) - MARGIN - 6)
  tip:SetScale(1)
  local w = tip:GetWidth() or room
  local sc = w > room and room / w or 1
  tip:SetScale(sc)
  content:SetWidth(math.max(1, scroll:GetWidth() or 1))
  content:SetHeight(math.max(20, math.ceil((tip:GetHeight() or 20) * sc) + 8))
end

-- Marks the client's Sell Price line (key "sellPrice") when it is drawn and found by its label.
local function markSellPrice(upTo)
  if type(SELL_PRICE_TEXT) ~= "string" then return end
  for i = 1, upTo do
    local t = line(i) and line(i):GetText()
    if type(t) == "string" and t:sub(1, #SELL_PRICE_TEXT) == SELL_PRICE_TEXT then
      marks[#marks + 1] = { line = i, key = "sellPrice", first = true }
      return
    end
  end
end

local function dimLines(from, to)
  for i = from, to do
    for _, side in ipairs({ "TextLeft", "TextRight" }) do
      local fs = line(i, side)
      local t = fs and fs:GetText()
      if type(t) == "string" then fs:SetText(T.Plain(t)); fs:SetTextColor(0.5, 0.5, 0.5) end
    end
  end
end

local drawN = 0
local waitingID
-- T.AddBlock into the preview. In the player view the hint row carries no mark from AddBlock: it gets one here, so a
-- click turns it off there too.
local function addBlock(St, Mk, cfg, mods, now, unit, opts)
  local n0 = tip:NumLines()
  if not T.AddBlock(tip, St, Mk, cfg, mods, now, unit, marks, opts) or opts then return end
  local n, last = tip:NumLines(), marks[#marks]
  if cfg.hint and n > n0 + 1 and (not last or last.line < n) then
    marks[#marks + 1] = { line = n, key = "hint", first = true }
  end
end

function TE.Draw()
  if not (TE.Shown() and A.DB.ready) then return end
  local s = samples[selected]
  if not s then return end
  drawN = drawN + 1
  local mine = drawN
  marks = {}
  waitingID = nil
  local cfg = T.Config()
  local now = time()
  local v = shownView()
  local mods = { shift = v == "shift", alt = v == "alt" }
  local opts = edit and { all = true } or nil
  local on = A.Modules.On("tooltip")
  own()
  if s.unit then
    local data, unit, sub = T.SampleUnit(s.unit)
    tip:SetText(data.name, 1, unit == "mob" and 0.82 or 1, unit == "mob" and 0 or 1)
    tip:AddLine(sub, 1, 1, 1)
    if on then addBlock(data, nil, cfg, mods, now, unit, opts) end
  elseif not nameOf(s.id) and not s.bag then
    waitingID = s.id -- the client has not loaded it: its name comes with GET_ITEM_INFO_RECEIVED
    tip:SetText(L["Loading..."])
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, s.id) end
  else
    if s.fixed then s.link = linkOf(s.id) end
    if s.bag and not stillThere(s) then s.bag, s.slot = nil, nil end
    if s.bag then tip:SetBagItem(s.bag, s.slot) else tip:SetHyperlink(s.link) end
    local data = tipData()
    local it = itemOf(s, data or textLines())
    if not s.it then hasMemo[s] = nil end -- a memo built before the first draw had no tooltip data
    s.it = it
    local n0 = tip:NumLines()
    markSellPrice(n0)
    if on then
      local dbKey = A.History and A.History.DBKeyForItem(it.link or it.itemID)
      local use = cfg
      if edit then use = T.AllOn(cfg); use.lastTrades = true end
      if use.lines.bagSlot ~= "off" then it.slots = A.BagSlots.Seen(A.DB.Get(), it.itemID, data) end
      if T.AddLastTrades(tip, it, use) then
        local n1 = tip:NumLines()
        for i = n0 + 1, n1 do marks[#marks + 1] = { line = i, key = "lastTrades", first = i == n0 + 1 } end
        if not cfg.lastTrades then dimLines(n0 + 1, n1) end
      end
      local St, Mk = T.Gather(it, dbKey, use, now)
      addBlock(St, Mk, cfg, mods, now, false, opts)
    end
  end
  local prev
  for _, m in ipairs(marks) do -- the player view's marks carry the key alone
    if m.first == nil then m.first = m.key ~= prev end
    if m.group == nil and T.LINE[m.key] then m.group = T.LINE[m.key].group end
    prev = m.key
  end
  tip:Show()
  fit()
  placeOverlays()
  if C_Timer and C_Timer.After then
    C_Timer.After(0, function() -- the tooltip sizes itself a frame late
      if mine == drawN and TE.Shown() then fit(); placeOverlays() end
    end)
  end
end

-- ## The list ---------------------------------------------------------------------

local function matches(...)
  if filter == "" then return true end
  local q = filter:lower()
  for i = 1, select("#", ...) do
    local t = select(i, ...)
    if type(t) == "string" and t:lower():find(q, 1, true) then return true end
  end
  return false
end

local function isPro() return A.Mode and A.Mode.Pro() end

-- The samples that show line `key`, by label.
local function where(key)
  local out = {}
  for i, s in ipairs(samples) do
    if i ~= selected and hasOf(s)[key] then out[#out + 1] = s end
  end
  return out
end

local function rowTip(owner, title, text)
  local g = S.Tip(owner, "ANCHOR_RIGHT")
  if not g then return end
  g:Title(title)
  if text then g:Line(text, "white", true) end
  g:Show()
end

local function hideTip() if GameTooltip then GameTooltip:Hide() end end

local function segButtons(parent, key, modes)
  local out = {}
  for _, m in ipairs(modes) do
    local b = S.Button(parent, T.MODE_LABEL[m], 36, nil, function() setMode(key, m) end)
    b.mode = m
    b:HookScript("OnEnter", function() setHover(key) end)
    b:HookScript("OnLeave", function() if hovered == key then setHover(nil) end end)
    out[m] = b
  end
  return out
end

local function newRow(key, title, long, help, modes, hoverKey)
  local r = { key = key, hover = hoverKey or key, modesList = modes }
  local fr = CreateFrame("Button", nil, listContent)
  r.frame = fr
  r.hl = fr:CreateTexture(nil, "BACKGROUND")
  r.hl:SetAllPoints()
  S.SetColor(r.hl, C.gold, 0.12)
  r.hl:Hide()
  r.label = S.Text(fr, S.FONT, "LEFT", C.text)
  r.label:SetWordWrap(false)
  r.label:SetText(title)
  r.sub = S.Text(fr, S.FONT_SMALL, "LEFT", C.dim)
  r.sub:SetWordWrap(true)
  r.title, r.long, r.help = title, long, help
  if modes then r.modes = segButtons(fr, key, modes) end
  fr:SetScript("OnEnter", function(self)
    setHover(r.hover)
    rowTip(self, long or title, help)
  end)
  fr:SetScript("OnLeave", function() if hovered == r.hover then setHover(nil) end; hideTip() end)
  fr:SetScript("OnClick", function()
    if not r.lacking then return end
    local w = where(key)
    if w[1] then
      for i, s in ipairs(samples) do if s == w[1] then TE.Select(i) end end
    end
  end)
  return r
end

local function newDropdown(key, hoverKey, title, help, items, get, set)
  local r = { key = key, hover = hoverKey, title = title, long = title, help = help }
  local fr = CreateFrame("Button", nil, listContent)
  r.frame = fr
  r.hl = fr:CreateTexture(nil, "BACKGROUND")
  r.hl:SetAllPoints()
  S.SetColor(r.hl, C.gold, 0.12)
  r.hl:Hide()
  r.label = S.Text(fr, S.FONT, "LEFT", C.text)
  r.label:SetWordWrap(false)
  r.label:SetText(title)
  r.dd = S.Dropdown(fr, { width = 120, fit = true, items = function() return items end, get = get,
    set = function(v) set(v); clearHas(); edited() end })
  r.control = r.dd.frame
  fr:SetScript("OnEnter", function(self) setHover(hoverKey); rowTip(self, title, help) end)
  fr:SetScript("OnLeave", function() if hovered == hoverKey then setHover(nil) end; hideTip() end)
  return r
end

local function buildList()
  for _, g in ipairs(T.GROUPS) do
    local h = S.Text(listContent, S.FONT_LABEL, "LEFT", C.label)
    h:SetText((g.key == "mobs" and L["Mob and node tooltips"] or g.label):upper())
    h.count = S.Text(listContent, S.FONT_SMALL, "RIGHT", C.dim)
    heads[g.key] = h
  end
  for _, l in ipairs(T.LINES) do
    rows[l.key] = newRow(l.key, T.CHIP_LABEL[l.key] or l.label, l.label, l.help, T.MODES)
  end
  local around = S.Text(listContent, S.FONT_LABEL, "LEFT", C.label)
  around:SetText(L["Around the block"]:upper())
  around.count = S.Text(listContent, S.FONT_SMALL, "RIGHT", C.dim)
  heads.around = around
  local two = { "always", "off" }
  extras.lastTrades = newRow("lastTrades", L["Last sold and last bought"], L["Last sold and last bought under Auctionator's prices"],
    L["Two lines with the price and age of your last sale and your last purchase."], two)
  extras.hint = newRow("hint", L["Hold-key hint"], L["Show the \"Hold <key> for more\" hint"],
    L["A last line that names the key which shows the lines still hidden."], two)
  extras.groupHeads = newRow("groupHeads", L["Category headers"], L["A header for each category: Ledger Market, Ledger Values and so on"],
    L["Off puts every line under the one Ledger header."], two)
  extras.sellPrice = newRow("sellPrice", L["Game sell price line"], L["Game sell price line"],
    L["The game's own Sell Price line. Off takes it off every item tooltip, with the Ledger lines off too."], two)
  extras.verdictAt = newDropdown("verdictAt", "verdict", L["Sell verdict goes"],
    L["Where the sell verdict word goes: on the Ledger header or on a line of its own."], T.VERDICT_AT,
    function() return T.Config().verdictAt end, function(v) T.Config().verdictAt = v end)
  local ahs = {}
  for _, a in ipairs(T.DE_AH) do ahs[#ahs + 1] = { value = a.key, text = a.label } end
  extras.deAH = newDropdown("deAH", "disenchant", L["Disenchant priced at"],
    L["Which AH's prices value the materials: yours now, Blackwater, or the better of the two for each."], ahs,
    function() return T.Config().deAH end, function(v) T.Config().deAH = v end)
  noMatch = S.Text(listContent, S.FONT_SMALL, "LEFT", C.dim)
  noMatch:SetWordWrap(true)
  listNote = S.Text(listContent, S.FONT_SMALL, "LEFT", C.dim)
  listNote:SetWordWrap(true)
  listNote:SetText(L["Period, Trend threshold, Low supply and the other numbers stay on the Settings page."])
end

local function textW(fs)
  return math.ceil((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0)
end

-- Each mode button as wide as its own label; fills r.segW and returns the buttons' total width.
local function segWidths(r)
  local ws, total = r.segW or {}, 0
  r.segW = ws
  for i, m in ipairs(r.modesList) do
    ws[i] = math.max(34, textW(r.modes[m].fs) + 12)
    total = total + ws[i]
  end
  return total
end

-- Places row r at y (down from the list's top) across width w; returns its height. A label that does not fit beside
-- its buttons (a long translation, the largest text) takes the row's first line and the buttons go below it.
local function placeRow(r, y, w)
  local fr = r.frame
  local bh = S.theme.btnH
  local cw = 0
  if r.modes then
    cw = segWidths(r)
  elseif r.control then
    r.dd.Update()
    cw = math.min(r.control:GetWidth(), math.floor(w * 0.55))
    r.control:SetWidth(cw)
  end
  local stacked = textW(r.label) + 8 > w - cw - 10
  r.label:ClearAllPoints()
  r.label:SetWordWrap(stacked)
  local top
  if stacked then
    r.label:SetWidth(w - 8)
    r.label:SetPoint("TOPLEFT", fr, "TOPLEFT", 4, -4)
    top = 4 + math.ceil(r.label:GetStringHeight() or 12) + 2
  else
    r.label:SetWidth(math.max(36, w - cw - 14))
    r.label:SetPoint("TOPLEFT", fr, "TOPLEFT", 4, -2 - math.floor((bh - (r.label:GetStringHeight() or 12)) / 2))
    top = 2
  end
  if r.modes then
    local x = w - cw
    for i, m in ipairs(r.modesList) do
      local b = r.modes[m]
      b:SetWidth(r.segW[i])
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", fr, "TOPLEFT", x, -top)
      x = x + r.segW[i]
    end
  elseif r.control then
    r.control:ClearAllPoints()
    r.control:SetPoint("TOPRIGHT", fr, "TOPRIGHT", 0, -top)
  end
  local h = top + bh + 2
  if r.sub and r.sub:IsShown() then
    r.sub:ClearAllPoints()
    r.sub:SetPoint("TOPLEFT", fr, "TOPLEFT", 8, -h)
    r.sub:SetWidth(math.max(40, w - 12))
    h = h + math.ceil(r.sub:GetStringHeight() or 10) + 2
  end
  fr:ClearAllPoints()
  fr:SetPoint("TOPLEFT", listContent, "TOPLEFT", 0, -y)
  fr:SetSize(w, h)
  r.y = y
  fr:Show()
  return h
end

local function paintModes(r)
  if not r.modes then return end
  local m = modeOf(r.key)
  for mode, b in pairs(r.modes) do
    b:SetAccent(MODE_COLOR[mode])
    b:SetSelected(mode == m)
  end
end

function TE.LayoutList()
  if not list then return end
  local w = math.max(120, math.floor(list:GetWidth() or 300) - 8)
  listContent:SetWidth(w)
  local s = samples[selected]
  local has = s and hasOf(s) or {}
  local unitSample = s and s.unit
  local cfg = T.Config()
  local y, shown = 0, 0
  for _, r in pairs(rows) do r.frame:Hide() end
  for _, r in pairs(extras) do r.frame:Hide() end
  local function head(h, n)
    h:ClearAllPoints()
    h:SetPoint("TOPLEFT", listContent, "TOPLEFT", 4, -(y + 6))
    h.count:ClearAllPoints()
    h.count:SetPoint("TOPRIGHT", listContent, "TOPRIGHT", -4, -(y + 6))
    h.count:SetText(n)
    h:Show(); h.count:Show()
    y = y + math.ceil(h:GetStringHeight() or 12) + 10
  end
  for _, g in ipairs(T.GROUPS) do
    local keys = {}
    for _, key in ipairs(T.OrderOf(cfg, g.key)) do
      local l, r = T.LINE[key], rows[key]
      if matches(r.title, l.label) and (not onlyItem or has[key]) then keys[#keys + 1] = key end
    end
    local h = heads[g.key]
    if #keys == 0 then h:Hide(); h.count:Hide() else
      head(h, #keys)
      for _, key in ipairs(keys) do
        local r = rows[key]
        r.lacking = not has[key]
        local pro = key == "flips" and not isPro()
        r.label:SetText(r.title .. (key == "flips" and (" " .. S.Color("(Goblinomics)", "dim")) or ""))
        if r.lacking then
          local w_ = where(key)
          local names = {}
          for _, x in ipairs(w_) do names[#names + 1] = x.label end
          if pro and #names == 0 then r.sub:SetText(L["Goblinomics mode only"])
          elseif #names > 0 then r.sub:SetText(L["Not on this item. See it on %s"]:format(table.concat(names, ", ")))
          else r.sub:SetText(L["Not on this item"]) end
          r.sub:Show()
          r.label:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
        else
          r.sub:Hide()
          r.label:SetTextColor(C.text[1], C.text[2], C.text[3])
        end
        paintModes(r)
        y = y + placeRow(r, y, w)
        shown = shown + 1
      end
    end
  end
  -- around the block
  local ex = {}
  local function take(key)
    local r = extras[key]
    if not matches(r.title, r.long) then return end
    if unitSample and onlyItem and key ~= "hint" and key ~= "groupHeads" then return end
    if key == "deAH" and onlyItem and not has.disenchant then return end
    ex[#ex + 1] = r
  end
  for _, key in ipairs({ "lastTrades", "hint", "groupHeads", "sellPrice", "verdictAt", "deAH" }) do take(key) end
  if #ex == 0 then heads.around:Hide(); heads.around.count:Hide() else
    head(heads.around, #ex)
    for _, r in ipairs(ex) do
      if r.sub then r.sub:Hide() end
      if r.modes then paintModes(r) end
      y = y + placeRow(r, y, w)
      shown = shown + 1
    end
  end
  if shown == 0 then
    noMatch:SetText(L["No line matches \"%s\"."]:format(filter))
    noMatch:ClearAllPoints()
    noMatch:SetPoint("TOPLEFT", listContent, "TOPLEFT", 4, -(y + 8))
    noMatch:SetWidth(w - 8)
    noMatch:Show()
    y = y + math.ceil(noMatch:GetStringHeight() or 12) + 12
  else
    noMatch:Hide()
  end
  listNote:ClearAllPoints()
  listNote:SetPoint("TOPLEFT", listContent, "TOPLEFT", 4, -(y + 10))
  listNote:SetWidth(w - 8)
  y = y + math.ceil(listNote:GetStringHeight() or 12) + 16
  listContent:SetHeight(math.max(1, y))
  local range = list:GetVerticalScrollRange() or 0
  if (list:GetVerticalScroll() or 0) > range then list:SetVerticalScroll(range) end
  -- the presets and the summary
  local p = T.PresetOf(cfg)
  for name, b in pairs(presetBtns) do b:SetSelected(p == name) end
  presetLabel:SetText(p == "minimal" and T.OrderIsDefault(cfg) and L["Default"] or (p == nil and L["Custom"] or ""))
  local n, total = 0, 0
  for _, l in ipairs(T.LINES) do
    if not l.unit then
      total = total + 1
      if cfg.lines[l.key] ~= "off" then n = n + 1 end
    end
  end
  summary:SetText(L["%d of %d item lines on"]:format(n, total))
  master:SetChecked(A.Modules.On("tooltip"))
  onlyCheck:SetChecked(onlyItem)
  paintHover()
end

-- ## The window -------------------------------------------------------------------

-- A chip in its mode's colour; the one whose key the preview reads is filled and framed. Off names no key: in the edit
-- view it stays as the legend of the rows' pills, the player view hides it.
local function paintChip(p)
  local c = C[MODE_COLOR[p.mode]] or C.text
  local on = p.view ~= nil and p.view == shownView()
  p.selected = on
  S.SetColor(p.bg, c, on and 0.6 or 0.18)
  p.edge.SetColor(c)
  p.edge.SetShown(on)
  local t = on and C.text or c
  p.fs:SetTextColor(t[1], t[2], t[3])
  p:SetShown(p.view ~= nil or edit)
end

local function paintRight()
  local s = samples[selected]
  if s then nameFs:SetText(s.unit and (T.SampleUnit(s.unit)).name or nameOf(s.id) or L["Loading..."]) end
  viewBtns[1]:SetSelected(edit)
  viewBtns[2]:SetSelected(not edit)
  local v = shownView()
  local keyName = v ~= "always" and T.MODE_LABEL[v] or nil
  for _, p in ipairs(pills) do paintChip(p) end
  if edit then
    viewNote:SetText(keyName and L["Dimmed lines do not show while %s is held."]:format(keyName) or L["Dimmed lines do not show while no key is held."])
  else
    viewNote:SetText(keyName and L["Exactly what a player sees holding %s. Lines that are off or wait for another key are gone."]:format(keyName)
      or L["Exactly what a player sees holding no key. Lines that are off or wait for another key are gone."])
  end
  for i, b in ipairs(sampleBtns) do
    local x = samples[i]
    b:SetShown(x ~= nil)
    if x then
      if x.unit then b.icon:SetPath(UNIT_ICON[x.unit]) else b.icon:Set(x.id, nil) end
      b.label:SetText(x.label)
      b.sel:SetShown(i == selected)
    end
  end
end

local layout -- forward

function TE.Refresh()
  if not TE.Shown() then return end
  paintRight()
  if layout then layout() end
  TE.Draw()
  TE.LayoutList()
end

edited = function()
  IS.Invalidate()
  TE.Refresh()
end

function TE.Select(i)
  if not samples[i] then return end
  selected = i
  TE.Refresh()
end

function TE.SetView(v)
  view = v
  TE.Refresh()
end

function TE.SetEdit(on)
  edit = on and true or false
  TE.Refresh()
end

function TE.SetFilter(text)
  filter = tostring(text or ""):match("^%s*(.-)%s*$")
  if search and search:GetText() ~= (text or "") then search:SetText(text or "") end
  TE.LayoutList()
end

function TE.SetOnlyItem(on)
  onlyItem = on and true or false
  TE.LayoutList()
end

-- Reset: every line (the mob and node ones too), the order and the switches around the block back to their defaults;
-- the numbers (period, trend, low supply) and the list rows stay.
function TE.Reset()
  local cfg, d = T.Config(), T.Defaults()
  for k, v in pairs(d.lines) do cfg.lines[k] = v end
  cfg.order = nil
  cfg.lastTrades, cfg.hint, cfg.hideSellPrice, cfg.verdictAt, cfg.deAH = d.lastTrades, d.hint, d.hideSellPrice, d.verdictAt, d.deAH
  cfg.groupHeads = d.groupHeads
  T.Config()
  clearHas()
  edited()
end

-- Adds an item (a link) to the samples and selects it.
function TE.AddItem(link)
  if type(link) ~= "string" then return false end
  local id = U.ItemIDFromLink(link)
  if not id then return false end
  for i, s in ipairs(samples) do
    if s.key == "own" and s.id == id then selected = i; TE.Refresh(); return true end
  end
  local n = 0
  for _, s in ipairs(samples) do if s.key == "own" then n = n + 1 end end
  if n >= MAX_OWN then
    for i, s in ipairs(samples) do if s.key == "own" then table.remove(samples, i); break end end
  end
  samples[#samples + 1] = { key = "own", label = U.NameFromLink(link) or nameOf(id) or L["Your item"], id = id, link = link }
  selected = #samples
  TE.Refresh()
  return true
end

function TE.Drop()
  if not GetCursorInfo then return end
  local kind, id, link = GetCursorInfo()
  if kind == "item" and type(id) == "number" and TE.AddItem(link or linkOf(id)) and ClearCursor then ClearCursor() end
end

local function saved()
  local p = UI.Settings().tipEditorWin
  return type(p) == "table" and p or nil
end

local function save(fr)
  local point, _, relPoint, x, y = fr:GetPoint(1)
  UI.Settings().tipEditorWin = { point = point, relPoint = relPoint, x = x, y = y,
    w = math.floor(fr:GetWidth() + 0.5), h = math.floor(fr:GetHeight() + 0.5) }
end

local function place()
  local p = saved()
  f:SetSize(math.max(MIN_W, p and tonumber(p.w) or DEFAULT_W), math.max(MIN_H, p and tonumber(p.h) or DEFAULT_H))
  f:ClearAllPoints()
  if p and p.point then f:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 20) end
end

local function newScroll(parent)
  local sf = CreateFrame("ScrollFrame", nil, parent)
  sf:EnableMouseWheel(true)
  local c = CreateFrame("Frame", nil, sf)
  c:SetSize(10, 10)
  sf:SetScrollChild(c)
  sf:SetScript("OnMouseWheel", function(self, d)
    local range = self:GetVerticalScrollRange() or 0
    self:SetVerticalScroll(math.max(0, math.min(range, (self:GetVerticalScroll() or 0) - d * 40)))
  end)
  return sf, c
end

local function fitBtn(b, minW) S.FitWidth(b, minW, 16); return b end

layout = function()
  local inset = f.Inset or f
  local W, H = f:GetWidth() or DEFAULT_W, f:GetHeight() or DEFAULT_H
  local bh = S.theme.btnH
  backBtn:ClearAllPoints()
  backBtn:SetPoint("TOPLEFT", f, "TOPLEFT", 60, -3)
  backBtn:SetHeight(math.min(bh, TOP - 8))
  -- the left pane: as wide as its widest row needs, never over 46% of the window
  local seg = segWidths(rows.verdict)
  local need = 0
  for _, r in pairs(rows) do
    local fs = r.label
    need = math.max(need, math.ceil((fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0))
  end
  local lw = math.min(math.floor(W * 0.46), math.max(320, need + seg + 30))
  left:ClearAllPoints()
  left:SetPoint("TOPLEFT", inset, "TOPLEFT", PAD, -PAD)
  left:SetPoint("BOTTOMLEFT", inset, "BOTTOMLEFT", PAD, PAD + 6)
  left:SetWidth(lw)
  right:ClearAllPoints()
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", GAP, 0)
  right:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -PAD, PAD + 6)
  -- left, top down
  master:SetWrapWidth(lw)
  master:ClearAllPoints()
  master:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  local y = master:GetHeight() + 4
  presetHead:ClearAllPoints()
  presetHead:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -y)
  y = y + math.ceil(presetHead:GetStringHeight() or 12) + 4
  local x = 0
  for _, name in ipairs(T.PRESET_ORDER) do
    local b = presetBtns[name]
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", left, "TOPLEFT", x, -y)
    x = x + b:GetWidth() + 6
  end
  presetLabel:ClearAllPoints()
  presetLabel:SetPoint("LEFT", presetBtns[T.PRESET_ORDER[#T.PRESET_ORDER]], "RIGHT", 8, 0)
  presetLabel:SetPoint("RIGHT", left, "RIGHT", 0, 0)
  y = y + bh + 10
  local ow = onlyCheck:GetWidth()
  search:ClearAllPoints()
  search:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -y)
  onlyCheck:ClearAllPoints()
  if lw - ow - 8 >= 140 then
    search:SetWidth(lw - ow - 8)
    onlyCheck:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, -y)
    y = y + bh + 8
  else
    search:SetWidth(lw)
    onlyCheck:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -(y + bh + 4))
    y = y + 2 * bh + 12
  end
  resetBtn:ClearAllPoints()
  resetBtn:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 0, 0)
  summary:ClearAllPoints()
  summary:SetPoint("LEFT", resetBtn, "RIGHT", 8, 0)
  summary:SetPoint("RIGHT", left, "RIGHT", -2, 0)
  list:ClearAllPoints()
  list:SetPoint("TOPLEFT", left, "TOPLEFT", 0, -y)
  list:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, bh + 8)
  -- right, top down
  local rw = math.max(100, right:GetWidth() or (W - lw - 40))
  nameFs:ClearAllPoints()
  nameFs:SetWidth(rw - 4)
  nameFs:SetPoint("TOPLEFT", right, "TOPLEFT", 2, 0)
  local ry = math.max(bh, math.ceil(nameFs:GetStringHeight() or bh)) + 8
  local items = {}
  for i, b in ipairs(sampleBtns) do
    if samples[i] then
      b:SetWidth(math.max(62, textW(b.label) + 8))
      items[#items + 1] = { b = b }
    end
  end
  sampleFlow:Set(items)
  sampleHost:ClearAllPoints()
  sampleHost:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -ry)
  sampleHost:SetWidth(rw)
  local sh = sampleFlow:Fit(rw)
  sampleHost:SetHeight(math.max(1, sh))
  ry = ry + sh + 8
  local vx = 0
  for _, b in ipairs(viewBtns) do
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", right, "TOPLEFT", vx, -ry)
    vx = vx + b:GetWidth()
  end
  vx = vx + 10
  local pillH = math.max(18, math.ceil(pills[1].fs:GetStringHeight() or 10) + 8)
  for _, p in ipairs(pills) do
    if p:IsShown() then
      local pw = textW(p.fs) + 16
      if vx + pw > rw then vx = 0; ry = ry + bh + 4 end
      p:SetSize(pw, pillH)
      p:ClearAllPoints()
      p:SetPoint("LEFT", right, "TOPLEFT", vx, -(ry + bh / 2))
      vx = vx + pw + 4
    end
  end
  ry = ry + bh + 4
  viewNote:ClearAllPoints()
  viewNote:SetPoint("TOPLEFT", right, "TOPLEFT", 2, -ry)
  viewNote:SetWidth(rw - 4)
  ry = ry + math.ceil(viewNote:GetStringHeight() or 12) + 6
  doneBtn:ClearAllPoints()
  doneBtn:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  helpFs:ClearAllPoints()
  helpFs:SetWidth(math.max(60, rw - doneBtn:GetWidth() - 12))
  helpFs:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 2, 0)
  local footH = math.max(bh, math.ceil(helpFs:GetStringHeight() or 12))
  scroll:ClearAllPoints()
  scroll:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -ry)
  scroll:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -8, footH + 8)
end


-- The notice line, the resize, hide, data and combat hooks and the shift-click hook (out of build: Lua 5.1 caps a
-- function at 60 upvalues).
local function wire()
  -- the notice sits on a frame of its own above the preview's rows
  local nf = CreateFrame("Frame", nil, right)
  nf:SetFrameLevel(tip:GetFrameLevel() + 10)
  nf:SetAllPoints(scroll)
  noticeFs = S.Text(nf, S.FONT_SMALL, "CENTER", C.gold)
  noticeFs:SetPoint("BOTTOMLEFT", scroll, "BOTTOMLEFT", 4, 4)
  noticeFs:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", -4, 4)
  noticeFs:SetWordWrap(true)
  noticeFs:Hide()
  for _, fr in ipairs({ f, right, scroll, content, slot }) do fr:SetScript("OnReceiveDrag", function() TE.Drop() end) end
  f:SetScript("OnUpdate", function() if drag then trackDrag() end end)

  -- Resizing only lays out again; the grip's release redraws once.
  f:HookScript("OnSizeChanged", function()
    if not f:IsShown() then return end
    if layout then layout() end
    fit()
    placeOverlays()
    TE.LayoutList()
  end)
  f:HookScript("OnHide", function()
    tip:Hide()
    drag, kb, held = nil, nil, nil
    if insert then insert:Hide() end
    if noticeFs then noticeFs:Hide() end
    releaseKeyboard()
  end)
  S.OnRelayout(function() if TE.Shown() then TE.Refresh() end end)
  A.Data.Subscribe(function() if TE.Shown() then staleHas(); TE.Refresh() end end)
  A.Events.Register("GET_ITEM_INFO_RECEIVED", function(_, id)
    if waitingID and (id == nil or id == waitingID) and TE.Shown() then staleHas(); TE.Refresh() end
  end)
  -- InCombatLockdown is still false here: the last chance to hand the keyboard back before combat.
  A.Events.Register("PLAYER_REGEN_DISABLED", function() kb = nil; releaseKeyboard() end)
  -- Holding Shift or Alt shows that key's preview, as its chip would; a release goes back to the clicked chip. Not while
  -- typing in a box (Shift for a capital). A shift-click on a bag item still previews it (the hook below).
  A.Events.Register("MODIFIER_STATE_CHANGED", function()
    if not TE.Shown() then return end
    local h
    if not (GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus()) then
      h = IsAltKeyDown and IsAltKeyDown() and "alt" or IsShiftKeyDown and IsShiftKeyDown() and "shift" or nil
    end
    if h ~= held then held = h; TE.Refresh() end
  end)
  if hooksecurefunc and HandleModifiedItemClick then
    pcall(hooksecurefunc, "HandleModifiedItemClick", function(link)
      if not TE.Shown() or not (IsShiftKeyDown and IsShiftKeyDown()) then return end
      if GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil then return end
      pcall(TE.AddItem, link)
    end)
  end
end

local function build()
  f = UI.MailPanel(L["Tooltip Editor"], TOP, NAME)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); save(self) end)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
  f.grip = UI.ResizeGrip(f, function(self) save(self); TE.Refresh() end)
  f:Hide()
  S.EscapeClosesAlone(f, NAME)

  backBtn = fitBtn(S.Button(f, L["‹ Settings"], 80, nil, function() TE.Close(); UI.OpenSettings("tooltips", "tooltip") end), 80)
  backBtn:HookScript("OnEnter", function(self) rowTip(self, L["Back to Settings > Tooltips > Tooltip Editor"]) end)
  backBtn:HookScript("OnLeave", hideTip)

  left = CreateFrame("Frame", nil, f)
  right = CreateFrame("Frame", nil, f)
  local rule = S.Divider(f, C.border, 0.8)
  rule:SetWidth(1)
  rule:SetPoint("TOP", left, "TOPRIGHT", GAP / 2, 0)
  rule:SetPoint("BOTTOM", left, "BOTTOMRIGHT", GAP / 2, 0)

  -- left: the master switch, presets, filter, list, footer
  master = S.Check(left, L["Show Ledger lines on item tooltips"], function(self)
    A.Modules.Set("tooltip", not self:GetChecked())
    edited()
  end, nil, 300)
  presetHead = S.Text(left, S.FONT_LABEL, "LEFT", C.label)
  presetHead:SetText(L["Presets"])
  presetBtns = {}
  for _, name in ipairs(T.PRESET_ORDER) do
    local b = fitBtn(S.Button(left, T.PRESET_LABEL[name], 70, nil, function()
      T.ApplyPreset(T.Config(), name)
      edited()
    end), 70)
    presetBtns[name] = b
  end
  presetLabel = S.Text(left, S.FONT_SMALL, "LEFT", C.dim)
  search = S.SearchBox(left, L["Filter lines"], function(text) TE.SetFilter(text) end)
  onlyCheck = S.Check(left, L["Only this item's lines"], function(self) TE.SetOnlyItem(not self:GetChecked()) end)
  list, listContent = newScroll(left)
  list.sync = S.ScrollIndicator(left, list, listContent, 4)
  resetBtn = fitBtn(S.Button(left, L["Reset"], 70, nil, function() TE.Reset() end), 70)
  resetBtn:HookScript("OnEnter", function(self)
    rowTip(self, L["Reset"], L["Every line, the order and the choices around the block go back to their defaults. The numbers on the Settings page stay."])
  end)
  resetBtn:HookScript("OnLeave", hideTip)
  summary = S.Text(left, S.FONT_SMALL, "RIGHT", C.muted)
  buildList()

  -- right: name, samples, view switch with the key chips, preview, help and Done
  nameFs = S.Text(right, S.FONT_TITLE, "LEFT", C.head or C.gold)
  nameFs:SetWordWrap(true)
  sampleHost = CreateFrame("Frame", nil, right)
  sampleFlow = S.Flow(sampleHost, { wrap = true, gap = 6, rowGap = 6 })
  sampleBtns = {}
  for i = 1, 8 + MAX_OWN do
    local b = CreateFrame("Button", nil, sampleHost)
    b:SetSize(62, ICON + 20)
    b.sel = b:CreateTexture(nil, "BACKGROUND")
    b.sel:SetAllPoints()
    S.SetColor(b.sel, C.gold, 0.25)
    b.icon = S.Icon(b, ICON)
    b.icon:SetPoint("TOP", b, "TOP", 0, -2)
    b.label = S.Text(b, S.FONT_TINY, "CENTER", C.text)
    b.label:SetPoint("TOPLEFT", b, "TOPLEFT", 1, -(ICON + 4))
    b.label:SetPoint("TOPRIGHT", b, "TOPRIGHT", -1, -(ICON + 4))
    b.label:SetWordWrap(false)
    b.teSample = i -- tests/ui_smoke.lua finds the sample buttons by it
    b:SetScript("OnClick", function() TE.Select(i) end)
    b:SetScript("OnEnter", function(self)
      local s = samples[i]
      if not s then return end
      rowTip(self, s.label, s.unit and (T.SampleUnit(s.unit)).name or nameOf(s.id) or L["Loading..."])
    end)
    b:SetScript("OnLeave", hideTip)
    b:SetScript("OnReceiveDrag", function() TE.Drop() end)
    sampleBtns[i] = b
  end
  viewBtns = {
    fitBtn(S.Button(right, L["Edit view"], 70, nil, function() TE.SetEdit(true) end), 70),
    fitBtn(S.Button(right, L["Player view"], 70, nil, function() TE.SetEdit(false) end), 70),
  }
  -- the chips: On / Shift / Alt switch the key the preview reads (On = no key); Off is the legend of the rows' pills
  pills = {}
  for i, m in ipairs(T.MODES) do
    local p = CreateFrame("Button", nil, right)
    p.bg = p:CreateTexture(nil, "BACKGROUND")
    p.bg:SetAllPoints()
    p.edge = S.Border(p, C.text)
    p.fs = S.Text(p, S.FONT_SMALL, "CENTER")
    p.fs:SetPoint("CENTER", p, "CENTER", 0, 0)
    p.fs:SetText(T.MODE_LABEL[m])
    p.mode = m
    if m ~= "off" then
      p.view = m
      p:SetScript("OnClick", function() TE.SetView(m) end)
      p:SetScript("OnEnter", function(self)
        if not self.selected then S.SetColor(self.bg, C[MODE_COLOR[m]] or C.text, 0.35) end
        rowTip(self, T.MODE_LABEL[m], m == "always" and L["The tooltip with no key held."]
          or L["The tooltip with %s held. Holding the key while the editor is open shows it too."]:format(T.MODE_LABEL[m]))
      end)
      p:SetScript("OnLeave", function(self) paintChip(self); hideTip() end)
    else
      p:EnableMouse(false)
    end
    pills[i] = p
  end
  viewNote = S.Text(right, S.FONT_SMALL, "LEFT", C.muted)
  viewNote:SetWordWrap(true)
  scroll, content = newScroll(right)
  scroll.sync = S.ScrollIndicator(right, scroll, content, 4)
  slot = CreateFrame("Frame", nil, content)
  slot:SetSize(10, 10)
  slot:SetPoint("TOPLEFT", content, "TOPLEFT", MARGIN, -4)
  local ok, g = pcall(CreateFrame, "GameTooltip", "FALPreviewTooltip", content, "GameTooltipTemplate")
  if not (ok and g) then error("no tooltip frame: " .. tostring(g)) end
  tip = g
  T.SkipTooltip(tip)
  tip:SetFrameStrata("DIALOG")
  insert = content:CreateTexture(nil, "OVERLAY")
  insert:SetHeight(2)
  S.SetColor(insert, C.gold, 1)
  insert:Hide()
  helpFs = S.Text(right, S.FONT_SMALL, "LEFT", C.muted)
  helpFs:SetWordWrap(true)
  helpFs:SetText(L["Click a line to cycle On, Shift, Alt, Off. Drag a line to move it inside its block. Shift-click an item in your bags, or drop it here, to preview it."])
  doneBtn = fitBtn(S.ActionButton(right, L["Done"], 70, nil, function() TE.Close() end), 70)
  wire()
end

-- Opens the editor on Gear, No key and the edit view; a second call raises it.
function TE.Open()
  if not A.DB.ready then return false end
  if not f then build() end
  f:SetFrameStrata("DIALOG")
  f:SetScale(A.Settings.Scale(UI.Settings()))
  if not f:IsShown() then
    place()
    view, edit, filter, onlyItem, held = "always", true, "", true, nil
    search:SetText("")
    samples, selected = TE.FindSamples(), 1
    clearHas()
    f:Show()
  end
  f:Raise()
  TE.Refresh()
  return true
end

function TE.Close()
  if f and f:IsShown() then f:Hide() end
end

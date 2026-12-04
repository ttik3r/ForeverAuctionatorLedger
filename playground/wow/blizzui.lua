-- Blizzard SharedXML widgets and templates other add-ons build on (only loaded when an add-on runs, PG.CLIENT_FILES):
-- fonts, button/check/radio extras, money inputs and displays, column headers, TableBuilder, the non-list ScrollBox,
-- ScrollBox callbacks and data provider events, ScrollingEditBox, MenuUtil radio/checkbox menus.
-- Look-alikes in the mock's own style; behaviour follows the client API.
local PG = PG
local noop = PG.noop
local rect = PG.rect
local Frame, Button, Texture = PG.Frame, PG.Button, PG.Texture
local ScrollBox, ScrollBar = PG.classes.ScrollBox, PG.classes.ScrollBar

local function T(name, apply, inherits, ftype)
  PG.templates[name] = { apply = apply, inherits = inherits and { inherits } or nil, ftype = ftype }
end
local function bg(f, r, g, b, a, layer)
  local t = f:CreateTexture(nil, layer or "BACKGROUND")
  t:SetAllPoints(); t:SetColorTexture(r, g, b, a)
  return t
end

-- ## fonts
for _, d in ipairs({
  { "GameFontNormalMed1", "GameFontNormal", 13 }, { "GameFontNormalMed2", "GameFontNormal", 14 },
  { "GameFontNormalMed3", "GameFontNormal", 15 }, { "GameFontHighlightMedium", "GameFontHighlight", 14 },
  { "GameFontHighlightMed2", "GameFontHighlight", 14 }, { "GameFontNormalLeft", "GameFontNormal" },
  { "GameFontHighlightLeft", "GameFontHighlight" }, { "GameFontHighlightRight", "GameFontHighlight" },
  { "GameFontHighlightCenter", "GameFontHighlight" }, { "GameFontNormalOutline", "GameFontNormal" },
  { "GameFontHighlightOutline", "GameFontHighlight" }, { "GameFontDisableMed3", "GameFontDisable", 15 },
  { "GameFontRed", "GameFontNormal", nil, { 1, 0.1, 0.1 } }, { "GameFontGreen", "GameFontNormal", nil, { 0.1, 1, 0.1 } },
  { "GameFontRedSmall", "GameFontNormalSmall", nil, { 1, 0.1, 0.1 } },
  { "GameFontHighlightSmallLeft", "GameFontHighlightSmall" }, { "GameFontNormalSmallLeft", "GameFontNormalSmall" },
  { "GameFontHighlightExtraSmall", "GameFontHighlightSmall", 9 }, { "GameFontNormalTiny", "GameFontNormalSmall", 9 },
  { "NumberFontNormal", "GameFontHighlight", 12 }, { "NumberFontNormalSmall", "GameFontHighlightSmall", 10 },
  { "NumberFontNormalLarge", "GameFontHighlight", 14 }, { "NumberFontNormalRight", "GameFontHighlight", 12 },
  { "NumberFont_Outline_Med", "GameFontHighlight", 12 }, { "SystemFont_Med1", "GameFontHighlight", 12 },
  { "SystemFont_Small", "GameFontHighlightSmall", 10 }, { "Game12Font", "GameFontHighlight", 12 },
  { "PriceFont", "GameFontHighlight", 12 }, { "PriceFontWhite", "GameFontHighlight", 12 },
  { "ChatFontSmall", "ChatFontNormal", 12 } }) do
  if not _G[d[1]] then
    local f = CreateFont(d[1])
    f:CopyFontObject(d[2])
    if d[3] then f.size = d[3] end
    if d[4] then f.r, f.g, f.b = d[4][1], d[4][2], d[4][3] end
  end
end

-- ## Button extras: checked textures, pushed/disabled getters, font getters
function Button:SetCheckedTexture(f) self._ct = self._ct or self:_stateTex("checked"); if f then self._ct:SetTexture(f) end; return self._ct end
function Button:GetCheckedTexture() return self._ct end
function Button:SetDisabledCheckedTexture(f) self._dct = self._dct or self:_stateTex("disabled"); if f then self._dct:SetTexture(f) end; self._dct._state = "dchecked"; return self._dct end
function Button:GetDisabledCheckedTexture() return self._dct end
function Button:GetPushedTexture() return self._pt end
function Button:GetDisabledTexture() return self._dt end
function Button:GetNormalFontObject() return self._nfont and (type(self._nfont) == "string" and _G[self._nfont] or self._nfont) end
function Button:GetHighlightFontObject() return self._hfont end
function Button:GetDisabledFontObject() return self._dfont end
function Button:SetMotionScriptsWhileDisabled(b) self._motionDisabled = b end
function Button:SetFormattedText(fmt, ...) self:SetText(string.format(fmt, ...)) end
function Button:GetButtonState() return PG.pressed == self and "PUSHED" or (self._enabled == false and "DISABLED" or "NORMAL") end
function Button:SetButtonState() end
function Button:GetTextHeight() return self._fs and self._fs:GetStringHeight() or 0 end
function Frame:RegisterForClicks() end -- the client allows it on any frame type; only buttons click
Texture.SetHorizTile, Texture.SetVertTile, Texture.SetSnapToPixelGrid = noop, noop, noop
function Texture:SetAtlasSize() end

-- ## simple panels and buttons
local GOLD = { 0.62, 0.5, 0.22, 1 }
T("NineSlicePanelTemplate", function(f) PG.border(f, 1, { 0.45, 0.4, 0.3, 0.9 }) end)
T("ResizeLayoutFrame", function(f)
  function f:MarkDirty() self._dirtyLayout = true; if self.Layout then self:Layout() end end
  function f:Layout()
    self._dirtyLayout = false
    if self.OnCleaned then self:OnCleaned() end
  end
  function f:MarkClean() self._dirtyLayout = false end
  function f:IsDirty() return self._dirtyLayout end
end)
T("UIMenuButtonStretchTemplate", PG.templates.UIPanelButtonTemplate.apply)
-- The client's tab buttons join their parent's Tabs array (parentArray="Tabs") and carry the six edge textures
-- (TabTextures); here they are empty, the mock look stays the plain tab.
local plainTab = PG.templates.PanelTabButtonTemplate.apply
local function blizzTab(b)
  plainTab(b)
  local p = b:GetParent()
  if p then p.Tabs = p.Tabs or {}; table.insert(p.Tabs, b) end
  b.TabTextures = {}
  for _, k in ipairs({ "Left", "Middle", "Right", "LeftActive", "MiddleActive", "RightActive", "LeftHighlight", "MiddleHighlight", "RightHighlight" }) do
    local t = b:CreateTexture(nil, "BACKGROUND")
    t:SetSize(k:find("Middle") and 20 or 10, 32)
    b[k] = t
    if not k:find("Highlight") then b.TabTextures[#b.TabTextures + 1] = t end
  end
end
T("PanelTabButtonTemplate", blizzTab)
T("PanelTopTabButtonTemplate", blizzTab)
T("UIRadioButtonTemplate", function(b)
  b._isCheck = true
  bg(b, 0.04, 0.04, 0.05, 0.95)
  PG.border(b, 1, GOLD)
  local dot = b:CreateTexture(nil, "OVERLAY")
  dot:SetPoint("TOPLEFT", b, "TOPLEFT", 4, -4); dot:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -4, 4)
  dot:SetColorTexture(1, 0.82, 0, 1); dot._state = "checked"
  b._ct = dot
  b.text = b:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
  b.text:SetPoint("LEFT", b, "RIGHT", 4, 0)
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); b:GetHighlightTexture():SetVertexColor(1, 0.9, 0.5, 0.18)
  b:SetSize(16, 16)
end)
T("RefreshButtonTemplate", function(b)
  PG.templates.UIPanelButtonTemplate.apply(b)
  b:SetText("\226\134\187") -- ↻
  b:SetSize(32, 32)
end)
-- A header button of a results table: label on the left, sort arrow on the right (ColumnDisplayButtonShortTemplate).
T("ColumnDisplayButtonShortTemplate", function(b)
  local t = bg(b, 0.16, 0.13, 0.09, 0.95)
  PG.border(b, 1, { 0.35, 0.3, 0.2, 1 })
  b._nfont = "GameFontHighlightSmall"
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  fs:SetPoint("LEFT", b, "LEFT", 8, 0)
  fs._justH, fs._wrap = "LEFT", false
  b:SetFontString(fs)
  b.Text, b.Middle = fs, t
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
  b:SetSize(10, 19)
end)
T("AuctionCategoryButtonTemplate", function(b)
  bg(b, 0.12, 0.09, 0.05, 0.9)
  b._nfont = "GameFontNormalSmall"
  local fs = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  fs:SetPoint("LEFT", b, "LEFT", 8, 0); fs:SetPoint("RIGHT", b, "RIGHT", -8, 0)
  fs._justH, fs._wrap = "LEFT", false
  b:SetFontString(fs)
  b.Text = fs
  b.SelectedTexture = b:CreateTexture(nil, "ARTWORK"); b.SelectedTexture:SetAllPoints()
  b.SelectedTexture:SetColorTexture(1, 0.82, 0, 0.15); b.SelectedTexture:Hide()
  b.NormalTexture = b:SetNormalTexture(nil)
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); b.HighlightTexture = b:GetHighlightTexture()
  b.HighlightTexture:SetVertexColor(1, 1, 1, 0.1)
  b:SetSize(136, 20)
end)
-- Blizzard's category button set-up (AuctionHouseCategoriesList): the art is already in the template above.
function AuctionFrameFilter_OnLoad(b) b.NormalTexture = b.NormalTexture or b:GetNormalTexture() end
function AuctionHouseFilterButton_SetUp(b, info) if info and info.name then b:SetText(info.name) end end

-- ## animation groups: timing and the OnPlay/OnFinished/OnLoop scripts; nothing moves on screen (the mock draws no
-- rotation, translation or scale; an Alpha animation sets its end alpha when it finishes).
local AnimationGroup = PG.mkclass("AnimationGroup")
local Animation = PG.mkclass("Animation")
function Frame:CreateAnimationGroup(name, template)
  local g = { _parent = self, _anims = {}, _scripts = {}, _looping = "NONE", _seq = 0 }
  PG.become(g, "AnimationGroup")
  if name then _G[name] = g end
  return g
end
Texture.CreateAnimationGroup = Frame.CreateAnimationGroup
PG.FontString.CreateAnimationGroup = Frame.CreateAnimationGroup
function AnimationGroup:GetParent() return self._parent end
function AnimationGroup:CreateAnimation(kind, name)
  local a = { _group = self, _kind = kind or "Animation", _duration = 0, _order = 1, _delay = 0, _endDelay = 0, _scripts = {} }
  PG.become(a, "Animation")
  table.insert(self._anims, a)
  if name then _G[name] = a end
  return a
end
function AnimationGroup:GetAnimations() return unpack(self._anims) end
function AnimationGroup:SetLooping(l) self._looping = l or "NONE" end
function AnimationGroup:GetLooping() return self._looping end
function AnimationGroup:SetScript(n, fn) self._scripts[n] = fn end
function AnimationGroup:GetScript(n) return self._scripts[n] end
function AnimationGroup:HookScript(n, fn)
  local old = self._scripts[n]
  self._scripts[n] = old and function(...) old(...); fn(...) end or fn
end
function AnimationGroup:SetToFinalAlpha(b) self._final = b end
function AnimationGroup:IsPlaying() return self._playing == true end
function AnimationGroup:IsPaused() return false end
function AnimationGroup:IsDone() return not self._playing end
function AnimationGroup:GetDuration()
  local byOrder = {}
  for _, a in ipairs(self._anims) do
    local t = a._delay + a._duration + a._endDelay
    byOrder[a._order] = math.max(byOrder[a._order] or 0, t)
  end
  local d = 0
  for _, t in pairs(byOrder) do d = d + t end
  return d
end
local function runScript(o, n, ...) local s = o._scripts[n]; if s then PG.safecall(s, o, ...) end end
local function finishAnims(g)
  for _, a in ipairs(g._anims) do
    if a._kind == "Alpha" and a._toAlpha then
      local t = a:GetTarget()
      if t and t.SetAlpha then t:SetAlpha(a._toAlpha) end
    end
    runScript(a, "OnFinished", false)
  end
end
function AnimationGroup:Play(reverse)
  self._seq = self._seq + 1
  local seq = self._seq
  self._playing = true
  runScript(self, "OnPlay")
  for _, a in ipairs(self._anims) do runScript(a, "OnPlay") end
  local d = self:GetDuration()
  local function tick()
    if self._seq ~= seq or not self._playing then return end
    if self._looping ~= "NONE" then runScript(self, "OnLoop", "FORWARD"); C_Timer.After(math.max(d, 0.05), tick); return end
    self._playing = false
    finishAnims(self)
    runScript(self, "OnFinished", false)
  end
  C_Timer.After(math.max(d, 0.01), tick)
end
function AnimationGroup:Restart() self:Stop(); self:Play() end
function AnimationGroup:Stop() if self._playing then self._playing = false; self._seq = self._seq + 1; runScript(self, "OnStop", true) end end
function AnimationGroup:Finish()
  if self._playing then self._playing = false; self._seq = self._seq + 1; finishAnims(self); runScript(self, "OnFinished", false) end
end
function AnimationGroup:Pause() end
function AnimationGroup:GetProgress() return 0 end
function Animation:GetParent() return self._group end
function Animation:GetRegionParent() return self._group._parent end
function Animation:SetTarget(t) self._target = t end
function Animation:SetTargetKey(k) self._childKey = k end
function Animation:SetChildKey(k) self._childKey = k end
function Animation:GetTarget()
  if self._target then return self._target end
  local p = self._group._parent
  if self._childKey then return p and p[self._childKey] end
  return p
end
function Animation:SetDuration(d) self._duration = d or 0 end
function Animation:GetDuration() return self._duration end
function Animation:SetOrder(o) self._order = o or 1 end
function Animation:GetOrder() return self._order end
function Animation:SetStartDelay(d) self._delay = d or 0 end
function Animation:SetEndDelay(d) self._endDelay = d or 0 end
function Animation:SetFromAlpha(a) self._fromAlpha = a end
function Animation:SetToAlpha(a) self._toAlpha = a end
function Animation:SetScript(n, fn) self._scripts[n] = fn end
function Animation:GetScript(n) return self._scripts[n] end
function Animation:IsPlaying() return self._group._playing == true end
function Animation:Play() self._group:Play() end
function Animation:Stop() self._group:Stop() end
function Animation:GetProgress() return 0 end
function Animation:GetElapsed() return 0 end
-- Remaining Set* calls (offsets, degrees, origins, smoothing, scale) only shape the motion the mock does not draw.
for _, k in ipairs({ "SetOffset", "SetDegrees", "SetRadians", "SetOrigin", "SetSmoothing", "SetSmoothProgress", "SetScale",
  "SetScaleFrom", "SetScaleTo", "SetFromScale", "SetToScale", "SetChange", "SetParent", "SetPlaying", "SetStartTime" }) do
  Animation[k] = noop
end
PG.AnimationGroup, PG.Animation = AnimationGroup, Animation
T("TemplatedListTemplate", function() end)
T("TemplatedListElementTemplate", function() end, nil, "Button")

-- ## edit boxes and money
T("LargeInputBoxTemplate", PG.templates.InputBoxTemplate.apply)
T("LargeMoneyInputBoxTemplate", function(e)
  PG.templates.InputBoxTemplate.apply(e)
  e:SetNumeric(true)
  e:SetTextInsets(6, 18, 0, 0)
  e._fs:SetJustifyH("RIGHT")
  e.Icon = e:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  e.Icon:SetPoint("RIGHT", e, "RIGHT", -5, 0)
  e:SetSize(50, 22)
end, nil, "EditBox")

-- LargeMoneyInputFrameTemplate: gold, silver and copper boxes; GetAmount/SetAmount in copper.
local MoneyInput = {}
function MoneyInput:GetAmount()
  local g, s, c = self.GoldBox:GetNumber(), self.SilverBox:GetNumber(), self.CopperBox:GetNumber()
  return g * 10000 + s * 100 + c
end
function MoneyInput:SetAmount(amount)
  amount = math.floor(tonumber(amount) or 0)
  local g, s, c = math.floor(amount / 10000), math.floor(amount / 100) % 100, amount % 100
  self._setting = true
  self.GoldBox:SetText(g > 0 and tostring(g) or "")
  self.SilverBox:SetText((g > 0 or s > 0) and tostring(s) or "")
  self.CopperBox:SetText(tostring(c))
  self._setting = false
end
function MoneyInput:Clear() self._setting = true; self.GoldBox:SetText(""); self.SilverBox:SetText(""); self.CopperBox:SetText(""); self._setting = false end
function MoneyInput:SetOnValueChangedCallback(cb) self.onValueChangedCallback = cb end
function MoneyInput:SetNextEditBox(nextBox) self.nextEditBox = nextBox end
function MoneyInput:SetEnabled(b) for _, k in ipairs({ "GoldBox", "SilverBox", "CopperBox" }) do self[k]:SetEnabled(b) end end
function MoneyInput:OnAmountChanged() if not self._setting and self.onValueChangedCallback then self.onValueChangedCallback() end end
LargeMoneyInputFrameMixin = MoneyInput
T("LargeMoneyInputFrameTemplate", function(f)
  Mixin(f, MoneyInput)
  f:SetSize(176, 22)
  local prev
  for _, d in ipairs({ { "GoldBox", "g", 70, 6 }, { "SilverBox", "s", 44, 2 }, { "CopperBox", "c", 44, 2 } }) do
    local e = CreateFrame("EditBox", nil, f, "LargeMoneyInputBoxTemplate")
    e:SetSize(d[3], 22)
    e:SetMaxLetters(d[4])
    e.Icon:SetText(d[2])
    if prev then e:SetPoint("LEFT", prev, "RIGHT", 4, 0) else e:SetPoint("LEFT", f, "LEFT", 0, 0) end
    e:HookScript("OnTextChanged", function() f:OnAmountChanged() end)
    e:SetScript("OnTabPressed", function(self)
      local order = { f.GoldBox, f.SilverBox, f.CopperBox, f.nextEditBox }
      for i, b in ipairs(order) do if b == self and order[i + 1] then order[i + 1]:SetFocus(); return end end
    end)
    f[d[1]] = e
    prev = e
  end
end)

-- MoneyDisplayFrameTemplate: an amount drawn as gold/silver/copper text.
local MoneyDisplay = {}
function MoneyDisplay:SetAmount(amount)
  self.amount = amount
  local copper = math.floor(tonumber(amount) or 0)
  if self.hideCopper then copper = copper - copper % 100 end
  self.Text:SetText(GetMoneyString(copper, true))
  if self.resizeToFit then self:SetWidth(self.Text:GetStringWidth()) end
end
function MoneyDisplay:GetAmount() return self.amount or 0 end
function MoneyDisplay:SetResizeToFit(b) self.resizeToFit = b end
function MoneyDisplay:SetFontObject(o) self.Text:SetFontObject(o) end
function MoneyDisplay:SetFontAndIconDisabled() end
function MoneyDisplay:OnLoad() self:SetAmount(self.amount or 0) end
function MoneyDisplay:UpdateAnchoring() end
function MoneyDisplay:UpdateWidth() if self.resizeToFit then self:SetWidth(self.Text:GetStringWidth()) end end
function MoneyDisplay:GetFontObject() return self.Text:GetFontObject() end
function MoneyDisplay:SetTextColor(...) self.Text:SetTextColor(...) end
MoneyDisplayFrameMixin = MoneyDisplay
T("MoneyDisplayFrameTemplate", function(f)
  Mixin(f, MoneyDisplay)
  f.Text = f:CreateFontString(nil, "ARTWORK", "PriceFont")
  f.Text:SetPoint("RIGHT", f, "RIGHT", 0, 0)
  f.Text._justH, f.Text._wrap = "RIGHT", false
  f:SetSize(120, 16)
end)
T("MoneyDenominationDisplayTemplate", function(f)
  f.Text = f:CreateFontString(nil, "ARTWORK", "PriceFont")
  f.Text:SetPoint("RIGHT")
  function f:SetAmount(n) self.Text:SetText(tostring(n or 0)) end
end)

-- ## non-list ScrollBox (WowScrollBox): children with scrollable=true scroll as one canvas.
local Plain = PG.mkclass("ScrollBoxCanvas", Frame)
function Plain:_setup() self._off, self._clip, self._wheel, self._mouse = 0, true, true, true; PG.scrollBoxes[self] = true end
function Plain:_target()
  for _, c in ipairs(self._children) do if c.scrollable then return c end end
end
function Plain:_total() local t = self:_target(); return t and t:GetHeight() or 0 end
function Plain:_maxOff() return math.max(0, self:_total() - self:GetHeight()) end
function Plain:_sync()
  local l, _, w, h = rect(self)
  self._dirty = false
  if not l then return end
  self._lw, self._lh = w, h
  self._off = math.max(0, math.min(self._off, self:_maxOff()))
  for _, c in ipairs(self._children) do
    if c.scrollable then
      c:ClearAllPoints()
      c:SetPoint("TOPLEFT", self, "TOPLEFT", 0, self._off)
      c:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, self._off)
    end
  end
  if self._bar then self._bar:_syncThumb() end
  PG.touchLayout()
end
function Plain:_onWheel(d)
  local pan = self._view and self._view._pan or 20
  self._off = math.max(0, math.min(self:_maxOff(), self._off - d * pan)); self:_sync()
end
function Plain:FullUpdate() self:_sync() end
function Plain:GetView() return self._view end
function Plain:GetScrollTarget() return self:_target() end
function Plain:GetDerivedScrollOffset() return self._off end
function Plain:ScrollToOffset(off) self._off = off or 0; self:_sync() end
function Plain:GetScrollPercentage() local m = self:_maxOff(); return m > 0 and self._off / m or 0 end
function Plain:SetScrollPercentage(p) self._off = math.max(0, math.min(1, p)) * self:_maxOff(); self:_sync() end
function Plain:ScrollToBegin() self._off = 0; self:_sync() end
function Plain:ScrollToEnd() self._off = self:_maxOff(); self:_sync() end
function Plain:HasScrollableExtent() return self:_maxOff() > 0 end
function Plain:GetVisibleExtent() return self:GetHeight() end
function Plain:GetDerivedExtent() return self:_total() end
function Plain:RegisterCallback() end
function Plain:SetPanExtent(n) if self._view then self._view._pan = n end end
T("WowScrollBox", function(f) PG.become(f, "ScrollBoxCanvas"); f:_setup() end)
T("WowTrimScrollBar", PG.templates.MinimalScrollBar.apply, nil, "EventFrame")

-- ## list ScrollBox extras: callbacks, offsets, data provider events, frames of any template type
ScrollBoxListMixin = ScrollBoxListMixin or {}
ScrollBoxListMixin.Event = { OnDataRangeChanged = "OnDataRangeChanged", OnInitializedFrame = "OnInitializedFrame",
  OnAcquiredFrame = "OnAcquiredFrame", OnReleasedFrame = "OnReleasedFrame", OnScroll = "OnScroll", OnLayout = "OnLayout",
  OnDataProviderReassigned = "OnDataProviderReassigned", OnUpdate = "OnUpdate", OnSizeChanged = "OnSizeChanged" }
ScrollBoxBaseMixin = ScrollBoxBaseMixin or { Event = ScrollBoxListMixin.Event }
ScrollBoxConstants.UpdateImmediately = true
ScrollBoxConstants.UpdateQueued = false
ScrollBoxConstants.AlignBegin, ScrollBoxConstants.AlignCenter, ScrollBoxConstants.AlignEnd = 0, 0.5, 1
ScrollBoxConstants.NoScrollInterpolation = true

function ScrollBox:RegisterCallback(event, fn, owner)
  self._cbs = self._cbs or {}
  self._cbs[event] = self._cbs[event] or {}
  table.insert(self._cbs[event], { fn = fn, owner = owner })
end
function ScrollBox:UnregisterCallback(event, owner)
  local list = self._cbs and self._cbs[event]
  if not list then return end
  for i = #list, 1, -1 do if list[i].owner == owner then table.remove(list, i) end end
end
function ScrollBox:_trigger(event, ...)
  local list = self._cbs and self._cbs[event]
  if not list then return end
  for _, cb in ipairs(list) do
    if cb.owner ~= nil then PG.safecall(cb.fn, cb.owner, ...) else PG.safecall(cb.fn, ...) end
  end
end
local baseSetDP = ScrollBox.SetDataProvider
function ScrollBox:SetDataProvider(dp, retain)
  if dp then dp._sbs = dp._sbs or {}; dp._sbs[self] = true end
  baseSetDP(self, dp, retain)
end
function ScrollBox:RemoveDataProvider() self:SetDataProvider(CreateDataProvider()) end
function ScrollBox:ClearDataProvider() self:RemoveDataProvider() end
function ScrollBox:GetView() return self._view end
function ScrollBox:GetDerivedScrollOffset() return self._off end
function ScrollBox:ScrollToOffset(off) self._off = off or 0; self:_sync() end
function ScrollBox:GetVisibleExtent() return self:GetHeight() end
function ScrollBox:GetDerivedExtent() return self:_total() end
function ScrollBox:GetExtentUntil(i) return ((i or 1) - 1) * (self._view and self._view._extent or 20) end
function ScrollBox:ScrollToNearest(i) self:ScrollToElementDataIndex(i) end
function ScrollBox:ScrollToElementData(data)
  local i = self:FindElementDataIndexByPredicate(function(d) return d == data end)
  if i then self:ScrollToElementDataIndex(i) end
end
function ScrollBox:FindElementDataIndexByPredicate(pred)
  local dp = self._dp
  if not dp then return nil end
  for i = 1, dp:GetSize() do if pred(dp:GetEntryAtIndex(i)) then return i end end
end
function ScrollBox:FindElementDataByPredicate(pred)
  local i = self:FindElementDataIndexByPredicate(pred)
  return i and self._dp:GetEntryAtIndex(i)
end
function ScrollBox:FindFrameByPredicate(pred) for _, r in ipairs(self._active) do if pred(r, r._pgData) then return r end end end
function ScrollBox:EnumerateFrames() local i = 0; return function() i = i + 1; local r = self._active[i]; if r then return r end end end
function ScrollBox:GetFrames() return self._active end
function ScrollBox:FullUpdate() self._dirty = true; self:_sync() end
function ScrollBox:Rebuild() self:FullUpdate() end
function ScrollBox:Layout() self:FullUpdate() end
function ScrollBox:HasDataProvider() return self._dp ~= nil end
function ScrollBox:IsAtBegin() return self._off <= 0 end
function ScrollBox:IsAtEnd() return self._off >= self:_maxOff() end
function ScrollBox:SetPanExtent(n) if self._view then self._view._pan = n end end

-- Rows are made from the view's template (its frame type comes from the template, or the "template" is a frame type),
-- initialised with their element data, then handed to OnInitializedFrame listeners (ScrollUtil.RegisterTableBuilder).
function ScrollBox:_sync()
  local view = self._view
  local l, _, w, h = rect(self)
  if not (view and l) then return end
  local ext = view._extent
  self._off = math.max(0, math.min(self._off, self:_maxOff()))
  self._lw, self._lh = w, h
  local n = self._dp and self._dp:GetSize() or 0
  local first = math.floor(self._off / ext) + 1
  local last = math.min(n, math.ceil((self._off + h) / ext))
  self._dirty = false
  local used = 0
  for i = first, last do
    used = used + 1
    local row = self._pool[used]
    if not row then
      local tpl = view._tpl
      local ftype, template = "Button", tpl
      if PG.frameType(tpl) then ftype, template = PG.frameType(tpl), nil
      else
        local first = tpl and tostring(tpl):match("^[^,%s]+")
        local t = first and PG.templates[first]
        if t and t.ftype then ftype = t.ftype end
      end
      row = CreateFrame(ftype, nil, self, template)
      self._pool[used] = row
      self:_trigger("OnAcquiredFrame", row, nil, true)
    end
    row:Show()
    row:ClearAllPoints()
    local y = -((i - 1) * ext - self._off)
    row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, y)
    row:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, y)
    row:SetHeight(ext)
    row._pgData = self._dp:GetEntryAtIndex(i)
    row._pgIndex = i
    self._active[used] = row
    if view._init then PG.safecall(view._init, row, row._pgData, i) end
    self:_trigger("OnInitializedFrame", row, row._pgData)
  end
  for i = used + 1, #self._pool do self._pool[i]:Hide(); self._active[i] = nil end
  if self._bar then self._bar:_syncThumb() end
  self:_trigger("OnDataRangeChanged", false)
  PG.touchLayout()
end
function ScrollBar:SetHideIfUnscrollable() end
function ScrollBar:SetPanExtent() end

local baseDP = CreateDataProvider
local function dirty(dp)
  if dp._sbs then for sb in pairs(dp._sbs) do sb._dirty = true end; PG.touchLayout() end
  if dp._cb then for _, cb in ipairs(dp._cb) do PG.safecall(cb.fn, cb.owner, dp) end end
end
function CreateDataProvider(t)
  local dp = baseDP(t)
  function dp:Insert(...) for i = 1, select("#", ...) do self._t[#self._t + 1] = (select(i, ...)) end; if self._cmp then self:Sort() end; dirty(self) end
  function dp:InsertTable(t2) for _, x in ipairs(t2) do self._t[#self._t + 1] = x end; if self._cmp then self:Sort() end; dirty(self) end
  function dp:InsertAtIndex(x, i) table.insert(self._t, i, x); dirty(self) end
  function dp:Remove(x) for i, y in ipairs(self._t) do if y == x then table.remove(self._t, i); break end end; dirty(self) end
  function dp:RemoveIndex(i) table.remove(self._t, i); dirty(self) end
  function dp:Flush() self._t = {}; dirty(self) end
  function dp:GetCollection() return self._t end
  function dp:FindIndex(x) for i, y in ipairs(self._t) do if y == x then return i end end end
  function dp:FindByPredicate(p) for i, y in ipairs(self._t) do if p(y) then return i, y end end end
  function dp:FindElementDataByPredicate(p) local _, y = self:FindByPredicate(p); return y end
  function dp:FindIndexByPredicate(p) return (self:FindByPredicate(p)) end
  function dp:ContainsByPredicate(p) return self:FindByPredicate(p) ~= nil end
  function dp:ForEach(fn) for _, y in ipairs(self._t) do fn(y) end end
  function dp:SetSortComparator(cmp, skip) self._cmp = cmp; if not skip then self:Sort() end end
  function dp:HasSortComparator() return self._cmp ~= nil end
  function dp:Sort() if self._cmp then table.sort(self._t, self._cmp) end; dirty(self) end
  function dp:RegisterCallback(event, fn, owner) self._cb = self._cb or {}; table.insert(self._cb, { fn = fn, owner = owner }) end
  function dp:UnregisterCallback() end
  function dp:TriggerEvent() end
  return dp
end
function CreateIndexRangeDataProvider(n)
  local dp = { _n = n or 0 }
  function dp:GetSize() return self._n end
  function dp:GetEntryAtIndex(i) if i >= 1 and i <= self._n then return i end end
  function dp:Find(i) return self:GetEntryAtIndex(i) end
  function dp:Enumerate() local i = 0; return function() i = i + 1; if i <= self._n then return i, i end end end
  function dp:IsEmpty() return self._n == 0 end
  function dp:GetCollection() local t = {} for i = 1, self._n do t[i] = i end return t end
  function dp:RegisterCallback() end
  function dp:UnregisterCallback() end
  return dp
end

local baseListView = CreateScrollBoxListLinearView
function CreateScrollBoxListLinearView(top, bottom, left, right, spacing)
  local v = baseListView()
  function v:SetPanExtent(n) self._pan = n end
  function v:GetElementExtent() return self._extent end
  function v:SetElementFactory(fn)
    -- factory(factory(template, initializer), elementData): the first template it names wins
    self._factory = fn
    local probe
    PG.safecall(fn, function(tpl, init) probe = probe or { tpl, init } end, nil)
    if probe then self._tpl = probe[1]; self._init = probe[2] end
  end
  function v:SetElementExtentCalculator(fn) self._calc = fn end
  function v:SetElementResetter() end
  function v:SetElementIndentCalculator() end
  function v:GetPadding() return 0 end
  return v
end
function CreateScrollBoxLinearView()
  local v = { _pan = 20 }
  function v:SetPanExtent(n) self._pan = n end
  function v:SetPadding() end
  function v:SetHorizontal() end
  return v
end
function ScrollUtil.InitScrollBoxWithScrollBar(sb, bar, view)
  sb._view, sb._bar = view, bar
  if bar then bar._sb = sb end
  sb:_sync()
end
function ScrollUtil.RegisterScrollBoxWithScrollBar(sb, bar)
  sb._bar = bar
  if bar then bar._sb = sb end
end
ScrollUtil.InitScrollBoxListWithScrollBar = ScrollUtil.InitScrollBoxListWithScrollBar
function ScrollUtil.AddManagedScrollBarVisibilityBehavior() end
function ScrollUtil.AddInitializedFrameCallback(sb, fn, owner) sb:RegisterCallback("OnInitializedFrame", function(o, frame, data) if owner ~= nil then fn(o, frame, data) else fn(frame, data) end end, owner) end
function ScrollUtil.AddAcquiredFrameCallback(sb, fn, owner) sb:RegisterCallback("OnAcquiredFrame", fn, owner) end
function ScrollUtil.AddReleasedFrameCallback() end
function ScrollUtil.RegisterTableBuilder(sb, builder, translator)
  sb:RegisterCallback("OnInitializedFrame", function(frame, data)
    builder:AddRow(frame, translator and translator(data) or data)
  end)
end

-- ## ScrollingEditBoxTemplate: a multi-line edit box in a canvas scroll box.
local ScrollingEditBox = {}
function ScrollingEditBox:GetScrollBox() return self.ScrollBox end
function ScrollingEditBox:GetEditBox() return self.ScrollBox.EditBox end
function ScrollingEditBox:SetText(t) self:GetEditBox():SetText(t) end
function ScrollingEditBox:GetInputText() return self:GetEditBox():GetText() end
function ScrollingEditBox:ClearText() self:GetEditBox():SetText("") end
function ScrollingEditBox:SetDefaultText() end
function ScrollingEditBox:SetFocus() self:GetEditBox():SetFocus() end
function ScrollingEditBox:RegisterCallback() end
ScrollingEditBoxMixin = ScrollingEditBox
T("ScrollingEditBoxTemplate", function(f)
  Mixin(f, ScrollingEditBox)
  bg(f, 0, 0, 0, 0.5)
  local sb = CreateFrame("Frame", nil, f, "WowScrollBox")
  sb:SetAllPoints()
  sb._view = CreateScrollBoxLinearView()
  f.ScrollBox = sb
  local e = CreateFrame("EditBox", nil, sb)
  e.scrollable = true
  e:SetMultiLine(true)
  e:SetAutoFocus(false)
  e:SetFontObject(f.fontName or "ChatFontNormal")
  e:SetTextInsets(4, 4, 4, 4)
  e:SetHeight(200)
  e:HookScript("OnTextChanged", function(self) self:SetHeight(math.max(sb:GetHeight(), self:AutoHeight(sb:GetWidth()) + 8)); sb:_sync() end)
  sb.EditBox = e
end)

-- ## TableBuilder (Blizzard_SharedXML TableBuilder): columns of header and cell frames over a list ScrollBox.
TableBuilderElementMixin = {}
function TableBuilderElementMixin:Init(...) end
function TableBuilderElementMixin:Populate(rowData, dataIndex) end
TableBuilderCellMixin = CreateFromMixins(TableBuilderElementMixin)
function TableBuilderCellMixin:OnLineEnter() end
function TableBuilderCellMixin:OnLineLeave() end

local Column = {}
function Column:Init(builder) self.builder, self.cells, self.padL, self.padR = builder, {}, 0, 0 end
function Column:ConstructHeader(ftype, tpl, ...)
  local container = self.builder.headerContainer
  local h = CreateFrame(ftype, nil, container, tpl)
  h:Show()
  self.headerFrame = h
  if h.Init then h:Init(...) end
  self.builder:_arrange()
  return h
end
function Column:ConstructCells(ftype, tpl, ...) self.cellType, self.cellTemplate, self.cellArgs = ftype, tpl, { n = select("#", ...), ... } end
function Column:GetHeaderFrame() return self.headerFrame end
function Column:SetCellPadding(l, r) self.padL, self.padR = l or 0, r or 0 end
function Column:GetCellPadding() return self.padL, self.padR end
function Column:SetFixedConstraints(w, pad) self.fixed, self.fill, self.pad = w, nil, pad or 0 end
function Column:SetFillConstraints(c, pad) self.fill, self.fixed, self.pad = c, nil, pad or 0 end
function Column:SetFixedWidth(w) self:SetFixedConstraints(w, 0) end
function Column:SetDisplayUnderPreviousHeader() end
function Column:GetCellByRowIndex(i) return self.cells[i] end

TableBuilderMixin = {}
PG.tableBuilders = setmetatable({}, { __mode = "k" })
function TableBuilderMixin:Init() self.columns, self.rows, self.marginL, self.marginR = {}, {}, 0, 0; PG.tableBuilders[self] = true end
function TableBuilderMixin:SetHeaderContainer(c) self.headerContainer = c end
function TableBuilderMixin:GetHeaderContainer() return self.headerContainer end
function TableBuilderMixin:SetTableMargins(l, r) self.marginL, self.marginR = l or 0, r or l or 0 end
function TableBuilderMixin:SetColumnHeaderOverlap(n) self.overlap = n end
function TableBuilderMixin:SetTableWidth(w) self.tableWidth = w end
function TableBuilderMixin:SetDataProvider(fn) self.dataProvider = fn end
function TableBuilderMixin:GetDataProvider() return self.dataProvider end
function TableBuilderMixin:GetDataProviderData(i) return self.dataProvider and self.dataProvider(i) end
function TableBuilderMixin:GetColumns() return self.columns end
function TableBuilderMixin:GetHeaders() local t = {} for i, c in ipairs(self.columns) do t[i] = c.headerFrame end return t end
function TableBuilderMixin:EnumerateHeaders() local t = self:GetHeaders(); local i = 0; return function() i = i + 1; return t[i] end end
function TableBuilderMixin:Reset()
  for _, c in ipairs(self.columns) do
    if c.headerFrame then c.headerFrame:Hide() end
    for _, cell in pairs(c.cells) do cell:Hide() end
  end
  self.columns = {}
  for row in pairs(self.rows) do row._pgCells = nil end
  self.rows = {}
end
function TableBuilderMixin:AddColumn()
  local c = CreateFromMixins(Column)
  c:Init(self)
  table.insert(self.columns, c)
  return c
end
-- Column widths: fixed ones first, fill ones share what is left (by coefficient). Returns x offsets and widths.
function TableBuilderMixin:_widths()
  local total = (self.tableWidth or (self.headerContainer and self.headerContainer:GetWidth()) or 0) - self.marginL - self.marginR
  local fixed, fill = 0, 0
  for _, c in ipairs(self.columns) do
    if c.fill then fill = fill + c.fill; fixed = fixed + (c.pad or 0) else fixed = fixed + (c.fixed or 0) + (c.pad or 0) end
  end
  local spare = math.max(0, total - fixed)
  local out, x = {}, 0
  for i, c in ipairs(self.columns) do
    local w = c.fill and (fill > 0 and spare * c.fill / fill or 0) or (c.fixed or 0)
    out[i] = { x = x, w = w }
    x = x + w + (c.pad or 0)
  end
  return out
end
function TableBuilderMixin:_arrange()
  local ws = self:_widths()
  self._lastW = self.headerContainer and self.headerContainer:GetWidth()
  for i, c in ipairs(self.columns) do
    local h = c.headerFrame
    if h then
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", self.headerContainer, "TOPLEFT", self.marginL + ws[i].x, 0)
      h:SetPoint("BOTTOMLEFT", self.headerContainer, "BOTTOMLEFT", self.marginL + ws[i].x, 0)
      h:SetWidth(math.max(0.001, ws[i].w))
    end
  end
  for row in pairs(self.rows) do self:_arrangeRow(row, ws) end
end
function TableBuilderMixin:Arrange() self:_arrange() end
function TableBuilderMixin:ArrangeHeaders() self:_arrange() end
function TableBuilderMixin:_arrangeRow(row, ws)
  for i, c in ipairs(self.columns) do
    local cell = row._pgCells and row._pgCells[i]
    if cell then
      cell:ClearAllPoints()
      cell:SetPoint("TOPLEFT", row, "TOPLEFT", ws[i].x + c.padL, 0)
      cell:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", ws[i].x + c.padL, 0)
      cell:SetWidth(math.max(0.001, ws[i].w - c.padL - c.padR))
    end
  end
end
-- Cells are made once per row frame and filled from the data provider each time the row shows a new element.
function TableBuilderMixin:AddRow(row, dataIndex)
  if not row._pgCells then
    row._pgCells = {}
    for i, c in ipairs(self.columns) do
      if c.cellTemplate or c.cellType then
        local cell = CreateFrame(c.cellType or "Frame", nil, row, c.cellTemplate)
        if cell.Init then cell:Init(unpack(c.cellArgs, 1, c.cellArgs.n)) end
        row._pgCells[i] = cell
        table.insert(c.cells, cell)
      end
    end
    self.rows[row] = true
    self:_arrangeRow(row, self:_widths())
  end
  local data = self:GetDataProviderData(dataIndex)
  for i in ipairs(self.columns) do
    local cell = row._pgCells[i]
    if cell then
      cell.rowData = data
      if cell.Populate then PG.safecall(cell.Populate, cell, data, dataIndex) end
    end
  end
end
function CreateTableBuilder(rows, mixin)
  local b = CreateFromMixins(mixin or TableBuilderMixin)
  b:Init()
  return b
end
-- Re-arrange when a header container changes width (the client lays columns out in its layout pass).
local prevLayout = PG.layoutPass
function PG.layoutPass()
  prevLayout()
  for b in pairs(PG.tableBuilders) do
    local c = b.headerContainer
    if c and c:IsVisible() and c:GetWidth() ~= b._lastW then b:_arrange() end
  end
end

-- ## MenuUtil radio and checkbox menus
local Dropdown = PG.classes.DropdownButton
function MenuUtil.CreateRadioMenu(dropdown, isSelected, setSelected, ...)
  local entries = { ... }
  dropdown:SetupMenu(function(_, root)
    for _, e in ipairs(entries) do root:CreateRadio(e[1], isSelected, setSelected, e[2]) end
  end)
end
function MenuUtil.CreateCheckboxMenu(dropdown, isSelected, setSelected, ...)
  local entries = { ... }
  dropdown:SetupMenu(function(_, root)
    for _, e in ipairs(entries) do root:CreateCheckbox(e[1], isSelected, setSelected, e[2]) end
  end)
end
local function contextMenu(kind, owner, isSelected, setSelected, ...)
  local entries = { ... }
  local host = { _gen = function(_, root)
    for _, e in ipairs(entries) do root[kind](root, e[1], isSelected, setSelected, e[2]) end
  end }
  PG.openMenu(owner, Dropdown._build(host))
  return { Close = function() PG.closeMenu() end }
end
function MenuUtil.CreateCheckboxContextMenu(owner, ...) return contextMenu("CreateCheckbox", owner, ...) end
function MenuUtil.CreateRadioContextMenu(owner, ...) return contextMenu("CreateRadio", owner, ...) end
function MenuUtil.CreateButtonMenu(dropdown, ...)
  local entries = { ... }
  dropdown:SetupMenu(function(_, root) for _, e in ipairs(entries) do root:CreateButton(e[1], e[2]) end end)
end
function Dropdown:SetSelectionText(fn) self._selText = fn end
function Dropdown:SetSelectionTranslator(fn) self._selText = fn end
function Dropdown:OverrideText(t) if self.Text then self.Text:SetText(t) end end
function Dropdown:IsMenuOpen() return PG.menu and PG.menu:IsShown() and PG.menuOwner == self end
function Dropdown:Update() self:GenerateMenu() end

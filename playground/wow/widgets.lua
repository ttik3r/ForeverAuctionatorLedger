-- Regions (Texture, FontString, Line) and widgets (Button, EditBox, ScrollFrame, ScrollBox, Dropdown, Tooltip).
local PG = PG
local noop = PG.noop
local Region, Frame, Texture, FontString, Line, Button, EditBox, ScrollFrame =
  PG.Region, PG.Frame, PG.Texture, PG.FontString, PG.Line, PG.Button, PG.EditBox, PG.ScrollFrame
local rect = PG.rect

-- ## font objects
PG.fonts = {}
local function defFont(name, size, r, g, b)
  local f = { _isFont = true, name = name, size = size, r = r, g = g, b = b }
  function f:GetFont() return "Fonts\\FRIZQT__.TTF", self.size, "" end
  function f:GetTextColor() return self.r, self.g, self.b, 1 end
  f.SetTextColor = function(s, r2, g2, b2) s.r, s.g, s.b = r2, g2, b2 end
  f.SetFont = function(s, _, sz) s.size = sz end
  PG.fonts[name] = f
  _G[name] = f
end
for _, d in ipairs({
  { "GameFontNormal", 12, 1, .82, 0 }, { "GameFontNormalSmall", 10, 1, .82, 0 }, { "GameFontNormalLarge", 16, 1, .82, 0 },
  { "GameFontHighlight", 12, 1, 1, 1 }, { "GameFontHighlightSmall", 10, 1, 1, 1 }, { "GameFontHighlightLarge", 16, 1, 1, 1 },
  { "GameFontNormalHuge", 20, 1, .82, 0 }, { "GameFontHighlightHuge", 20, 1, 1, 1 },
  { "GameFontDisable", 12, .5, .5, .5 }, { "GameFontDisableSmall", 10, .5, .5, .5 }, { "GameFontDisableLarge", 16, .5, .5, .5 },
  { "ChatFontNormal", 14, 1, 1, 1 }, { "GameTooltipText", 12, 1, 1, 1 }, { "GameTooltipHeaderText", 14, 1, 1, 1 },
  { "SystemFont_Shadow_Med1", 12, 1, 1, 1 }, { "GameFontWhite", 12, 1, 1, 1 } }) do defFont(unpack(d)) end
-- Font files the game can load: SetFont with any other returns false and changes nothing (a test adds an addon's file)
PG.fontFiles = { ["Fonts\\FRIZQT__.TTF"] = true, ["Fonts\\ARIALN.TTF"] = true, ["Fonts\\skurri.ttf"] = true, ["Fonts\\MORPHEUS.ttf"] = true }
-- a font object keeps its file (path, nil = the stock FRIZQT__) so tests can tell which face it has
CreateFont = function(name) local f = { _isFont = true, size = 12, r = 1, g = 1, b = 1 }
  f.SetFont = function(s, path, sz) if not PG.fontFiles[path] then return false end; s.path, s.size = path, sz; return true end
  f.CopyFontObject = function(s, o) o = type(o) == "string" and _G[o] or o; s.path, s.size, s.r, s.g, s.b = o.path, o.size, o.r, o.g, o.b end
  f.SetTextColor = function(s, r, g, b) s.r, s.g, s.b = r, g, b end
  f.GetTextColor = function(s) return s.r, s.g, s.b, 1 end; f.GetFont = function(s) return s.path or "Fonts\\FRIZQT__.TTF", s.size, "" end
  f.SetFontObject = function(s, o) f.CopyFontObject(s, o) end
  if name then _G[name] = f; PG.fonts[name] = f end
  return f end

-- ## FontString
local function resolveFont(o) if type(o) == "string" then return _G[o] end return o end
function FontString:SetFontObject(o) self._font = resolveFont(o); self._size, self._path = nil, nil; PG.touchLayout() end
function FontString:GetFontObject() return self._font end
function FontString:SetFont(path, size, flags)
  if not PG.fontFiles[path] then return false end
  self._path, self._size, self._flags = path, size, flags; PG.touchLayout(); return true
end
function FontString:GetFont()
  local f = self._font
  return self._path or (f and f.path) or "Fonts\\FRIZQT__.TTF", self._size or (f and f.size) or 12, self._flags or ""
end
function FontString:SetText(t) if t == nil then t = "" end; t = tostring(t); if t ~= self._text then self._text = t; PG.touchLayout() end end
function FontString:SetFormattedText(fmt, ...) self:SetText(string.format(fmt, ...)) end
function FontString:GetText() return self._text end
function FontString:SetTextColor(r, g, b, a) self._color = { r, g, b, a or 1 }; PG.touch() end
function FontString:GetTextColor() local c = self._color or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end
function FontString:SetJustifyH(j) self._justH = j; PG.touch() end
function FontString:SetJustifyV(j) self._justV = j; PG.touch() end
function FontString:SetWordWrap(b) self._wrap = b and true or false; PG.touchLayout() end
function FontString:SetMaxLines(n) self._maxLines = n; PG.touchLayout() end
function FontString:CanWordWrap() return self._wrap end
function FontString:GetStringWidth() local lay = PG.textLayout(self, nil); return lay.w end
function FontString:GetStringHeight() local _, _, w = rect(self); return PG.textLayout(self, w and w > 0 and w or nil).h end
FontString.GetUnboundedStringWidth = FontString.GetStringWidth
FontString.GetWrappedWidth = FontString.GetStringWidth
function FontString:GetNumLines() local _, _, w = rect(self); return #PG.textLayout(self, w).lines end
function FontString:AutoWidth() return PG.textLayout(self, nil).w end
function FontString:AutoHeight(w) return PG.textLayout(self, w).h end

-- ## Texture / Line
-- A number is a file data id (as in the real client); item icons come from C_Item.GetItemIconByID.
function Texture:SetTexture(a)
  if type(a) == "number" then self._file = "fileid:" .. a
  else self._file = a end
  self._color, self._atlas = nil, nil
  PG.touch()
end
function Texture:GetTexture() return self._file end
function Texture:SetColorTexture(r, g, b, a) self._color = { r, g, b, a or 1 }; self._file, self._atlas = nil, nil; PG.touch() end
function Texture:SetAtlas(name) self._atlas = name; self._file, self._color = nil, nil; PG.touch() end
function Texture:GetAtlas() return self._atlas end
-- A texture has one alpha: SetVertexColor's replaces what SetAlpha set and SetAlpha replaces the vertex colour's, so
-- SetAlpha(1) on a highlight tinted with alpha 0.06 is a solid highlight in the client (AGB-484). A colour texture
-- keeps its own alpha apart.
function Texture:SetVertexColor(r, g, b, a) self._vc = { r, g, b, a or 1 }; self._alpha = nil; PG.touch() end
function Texture:SetAlpha(a)
  if self._color then self._alpha = a
  else local c = self._vc or { 1, 1, 1, 1 }; self._vc = { c[1], c[2], c[3], a }; self._alpha = nil end
  PG.touch()
end
function Texture:GetAlpha() if self._color then return self._alpha or 1 end return self._vc and self._vc[4] or 1 end
function Texture:SetRotation(r) self._rot = r; PG.touch() end
function Texture:SetTexCoord(a, b, c, d, ...)
  if select("#", ...) > 0 then self._flipY = a and c and (b > d) else self._flipY = c ~= nil and d ~= nil and c > d end
  self._tc = select("#", ...) == 0 and type(a) == "number" and type(d) == "number" and { a, b, c, d } or nil -- left, right, top, bottom
  PG.touch()
end
function Texture:GetDrawLayer() return self._layer, self._sub or 0 end
function Texture:SetBlendMode(m) self._add = (m == "ADD"); PG.touch() end
function Texture:GetVertexColor() local c = self._vc or { 1, 1, 1, 1 }; return c[1], c[2], c[3], c[4] end
function Texture:SetGradient(dir, lo, hi)
  self._grad = lo and hi and { lo, hi } or nil
  self._gradV = dir == "VERTICAL" or nil
  PG.touch()
end
function Texture:SetStartPoint(point, rel, x, y)
  if type(rel) == "number" then x, y, rel = rel, x, nil end
  self._sp = { point = point, rel = rel, x = x or 0, y = y or 0 }; PG.touch()
end
function Texture:SetEndPoint(point, rel, x, y)
  if type(rel) == "number" then x, y, rel = rel, x, nil end
  self._ep = { point = point, rel = rel, x = x or 0, y = y or 0 }; PG.touch()
end
function Texture:SetThickness(t) self._thick = t; PG.touch() end
function Texture:GetThickness() return self._thick or 1 end
function Texture:SetShown(s) if s then self._shown = true else self._shown = false end; PG.touch() end

-- ## Button
function Button:_init() self._enabled = true; self._clicks = { LeftButtonUp = true }; self._mouse = true end
-- Like WoW: a plain Button has no font string until it is given non-empty text
-- (templates create theirs up front via _ensureFS).
function Button:_ensureFS()
  if not self._fs then
    local fs = self:CreateFontString(nil, "OVERLAY", self._nfont or "GameFontNormal")
    fs:SetPoint("CENTER")
    self._fs = fs
  end
  return self._fs
end
function Button:GetFontString() return self._fs end
function Button:SetText(t)
  if self._fs then self._fs:SetText(t)
  elseif t ~= nil and t ~= "" then self:_ensureFS():SetText(t) end
end
function Button:GetText() return self._fs and self._fs:GetText() or "" end
function Button:GetTextWidth() return self._fs and self._fs:GetStringWidth() or 0 end
function Button:SetNormalFontObject(o) self._nfont = o; if self._fs then self._fs:SetFontObject(o) end end
function Button:SetHighlightFontObject(o) self._hfont = o end
function Button:SetDisabledFontObject(o) self._dfont = o end
function Button:SetNormalTexture(f) self._nt = self._nt or self:_stateTex("normal"); self._nt:SetTexture(f); return self._nt end
function Button:SetPushedTexture(f) self._pt = self._pt or self:_stateTex("pushed"); self._pt:SetTexture(f) end
function Button:SetDisabledTexture(f) self._dt = self._dt or self:_stateTex("disabled"); self._dt:SetTexture(f) end
function Button:GetNormalTexture() return self._nt end
function Button:_stateTex(state)
  local t = self:CreateTexture(nil, state == "normal" and "ARTWORK" or "OVERLAY")
  t:SetAllPoints(); t._state = state
  return t
end
function Button:SetHighlightTexture(file, blend)
  if not self._hl then
    self._hl = self:CreateTexture(nil, "HIGHLIGHT"); self._hl:SetAllPoints()
  end
  if file then self._hl:SetTexture(file) end
  self._hl._add = (blend == nil or blend == "ADD")
  return self._hl
end
function Button:GetHighlightTexture() return self._hl end
function Button:Enable() self._enabled = true; PG.touch() end
function Button:Disable() self._enabled = false; PG.touch() end
function Button:SetEnabled(b) self._enabled = b and true or false; PG.touch() end
function Button:IsEnabled() return self._enabled end
function Button:SetMotionScriptsWhileDisabled(b) self._motionDisabled = b end
function Button:LockHighlight() self._locked = true; PG.touch() end
function Button:UnlockHighlight() self._locked = false; PG.touch() end
function Button:RegisterForClicks(...)
  self._clicks = {}
  for _, c in ipairs({ ... }) do
    if c == "AnyUp" or c == "AnyDown" then self._clicks.LeftButtonUp, self._clicks.RightButtonUp = true, true
    else self._clicks[c] = true end
  end
end
-- One click: PreClick, the secure action (PG.secureClicks gets the attributes the client would act on), OnClick, PostClick.
function Button:_click(btn, down)
  btn = btn or "LeftButton"
  if self._scripts.PreClick then PG.safecall(self._scripts.PreClick, self, btn, down) end
  if self._secure and self._attrs and self._attrs.type then
    local a = {}
    for k, v in pairs(self._attrs) do a[k] = v end
    PG.secureClicks[#PG.secureClicks + 1] = a
  end
  PG.fire(self, "OnClick", btn, down)
  if self._scripts.PostClick then PG.safecall(self._scripts.PostClick, self, btn, down) end
end
PG.secureClicks = {}
function Button:Click(btn)
  if not self._enabled then return end
  if self._isCheck then self._checked = not self._checked end
  self:_click(btn, false)
end
function Button:SetFontString(fs) self._fs = fs end
function Button:SetPushedTextOffset() end
function Button:SetChecked(b) self._checked = b and true or false; PG.touch() end
function Button:GetChecked() return self._checked == true end

-- ## EditBox
function EditBox:_init()
  self._text, self._mouse = "", true
  self._fs = self:CreateFontString(nil, "OVERLAY", "ChatFontNormal")
  self._fs._justH = "LEFT"
  self:_anchorFS()
end
function EditBox:_anchorFS()
  local fs, ins = self._fs, self._ins or { 6, 6, 0, 0 }
  fs:ClearAllPoints()
  if self._multi then
    fs:SetPoint("TOPLEFT", self, "TOPLEFT", ins[1], -2); fs:SetPoint("TOPRIGHT", self, "TOPRIGHT", -ins[2], -2)
    fs._wrap, fs._justV = true, "TOP"
  else
    fs:SetPoint("LEFT", self, "LEFT", ins[1], 0); fs:SetPoint("RIGHT", self, "RIGHT", -ins[2], 0)
    fs._wrap, fs._justV = false, "MIDDLE"
  end
end
function EditBox:SetEnabled(b) self._enabled = b and true or false; PG.touch() end
function EditBox:SetTextColor(r, g, b, a) self._textColor = { r, g, b, a } end
function EditBox:IsEnabled() if self._enabled == nil then return true end return self._enabled end
function EditBox:SetTextInsets(l, r, t, b) self._ins = { l, r, t, b }; self:_anchorFS() end
function EditBox:GetTextInsets() local i = self._ins or { 6, 6, 0, 0 }; return i[1], i[2], i[3], i[4] end
function EditBox:SetMultiLine(b) self._multi = b and true or false; self:_anchorFS() end
function EditBox:IsMultiLine() return self._multi end
function EditBox:SetFontObject(o) self._fs:SetFontObject(o) end
function EditBox:SetFont(...) return self._fs:SetFont(...) end
function EditBox:SetAutoFocus(b) self._auto = b end
function EditBox:SetMaxLetters(n) self._max = n end
-- A limit in bytes (the client cuts on a whole character); SetMaxLetters counts characters.
function EditBox:SetMaxBytes(n) self._maxBytes = n end
function EditBox:SetNumeric(b) self._numeric = b end
function EditBox:SetBlinkSpeed() end
function EditBox:SetText(t)
  t = t == nil and "" or tostring(t)
  if self._max and self._max > 0 and #t > self._max then t = t:sub(1, self._max) end
  local mb = self._maxBytes
  if mb and mb > 0 and #t > mb then
    local cut = mb
    while cut > 0 do
      local b = t:byte(cut + 1)
      if b and b >= 0x80 and b < 0xC0 then cut = cut - 1 else break end
    end
    t = t:sub(1, cut)
  end
  self._text = t
  self._fs:SetText(t)
  self:_changed(false)
end
function EditBox:GetText() return self._text end
function EditBox:SetNumber(n) self:SetText(tostring(n or 0)) end
function EditBox:GetNumber() return tonumber(self._text) or 0 end
function EditBox:Insert(s) self:SetText(self._text .. s) end
function EditBox:HighlightText() self._hl = true; PG.touch() end
function EditBox:SetCursorPosition() end
function EditBox:GetCursorPosition() return #self._text end
function EditBox:HasFocus() return PG.focus == self end
function EditBox:SetFocus()
  if PG.focus == self or self._enabled == false then return end -- a disabled box takes no focus, as in the client
  if PG.focus then PG.focus:ClearFocus() end
  PG.focus = self
  PG.touch()
  PG.fire(self, "OnEditFocusGained")
  if self.Instructions then self.Instructions:SetShown(false) end
end
function EditBox:ClearFocus()
  if PG.focus ~= self then return end
  PG.focus = nil
  self._hl = false
  PG.touch()
  PG.fire(self, "OnEditFocusLost")
  self:_changed(nil)
end
function EditBox:_changed(user)
  -- rawget: plain EditBoxes have neither field (the proxy would hand back a no-op method)
  local ins, clear = rawget(self, "Instructions"), rawget(self, "ClearButton")
  if ins then ins:SetShown(self._text == "" and PG.focus ~= self) end
  if clear then clear:SetShown(self._text ~= "") end
  if user ~= nil then PG.fire(self, "OnTextChanged", user) end
  PG.touch()
end
function EditBox:AutoHeight(w)
  if not self._multi then return 22 end
  return PG.textLayout(self._fs, (w or 100) - 12).h + 4
end
function EditBox:_char(ch)
  if self._numeric and not ch:match("%d") then return end
  local t = self._hl and "" or self._text
  self._hl = false
  if self._max and self._max > 0 and #t >= self._max then return end
  if self._maxBytes and self._maxBytes > 0 and #t + #ch > self._maxBytes then return end
  self._text = t .. ch
  self._fs:SetText(self._text)
  self:_changed(true)
end
function EditBox:_key(name)
  if name == "Backspace" then
    if self._hl then self._text = "" else self._text = self._text:gsub("[%z\1-\127\194-\244][\128-\191]*$", "") end
    self._hl = false
    self._fs:SetText(self._text)
    self:_changed(true)
  elseif name == "Enter" then
    if self._multi then self:_char("\n") else PG.fire(self, "OnEnterPressed") end
  elseif name == "Escape" then
    PG.fire(self, "OnEscapePressed")
    self:ClearFocus()
  elseif name == "Up" or name == "Down" or name == "Left" or name == "Right" then
    PG.fire(self, "OnArrowPressed", name:upper()) -- the client's key names for an edit box's arrows
  end
end

-- ## ScrollFrame
function ScrollFrame:_init() self._clip, self._scroll, self._wheel, self._mouse = true, 0, true, true end
function ScrollFrame:SetScrollChild(c)
  self._child = c
  c._scrollOf = self
  if c._parent ~= self then c:SetParent(self) end
  c:ClearAllPoints()
  c:SetPoint("TOPLEFT", self, "TOPLEFT", 0, 0)
end
function ScrollFrame:GetScrollChild() return self._child end
function ScrollFrame:GetVerticalScrollRange()
  if not self._child then return 0 end
  return math.max(0, self._child:GetHeight() - self:GetHeight())
end
function ScrollFrame:SetVerticalScroll(v)
  self._scroll = math.max(0, math.min(v, self:GetVerticalScrollRange()))
  PG.touchLayout()
end
function ScrollFrame:GetVerticalScroll() return self._scroll end
function ScrollFrame:GetHorizontalScroll() return 0 end
function ScrollFrame:SetHorizontalScroll() end
function ScrollFrame:_onWheel(d) self:SetVerticalScroll(self._scroll - d * 24) end

-- ## ScrollBox (WowScrollBoxList) + DataProvider + MinimalScrollBar
local ScrollBox = PG.mkclass("ScrollBox", Frame)
local ScrollBar = PG.mkclass("ScrollBar", Frame)
PG.scrollBoxes = {}
ScrollBoxConstants = { RetainScrollPosition = true, DiscardScrollPosition = false }

function CreateDataProvider(t)
  local dp = { _t = t or {} }
  function dp:GetSize() return #self._t end
  function dp:Enumerate() local i = 0; return function() i = i + 1; if self._t[i] ~= nil then return i, self._t[i] end end end
  function dp:Find(i) return self._t[i] end
  function dp:GetEntryAtIndex(i) return self._t[i] end
  function dp:Insert(x) self._t[#self._t + 1] = x end
  function dp:IsEmpty() return #self._t == 0 end
  return dp
end
function CreateScrollBoxListLinearView()
  local v = { _extent = 20 }
  function v:SetElementExtent(n) self._extent = n end
  function v:SetElementInitializer(tpl, fn) self._tpl, self._init = tpl, fn end
  function v:SetPadding() end
  return v
end
ScrollUtil = { InitScrollBoxListWithScrollBar = function(sb, bar, view)
  sb._view, sb._bar, bar._sb = view, bar, sb
  sb:_sync()
end }

function ScrollBox:_setup() self._off, self._active, self._pool = 0, {}, {}; self._clip, self._wheel = true, true; PG.scrollBoxes[self] = true end
function ScrollBox:SetDataProvider(dp, retain)
  self._dp = dp
  if not retain then self._off = 0 end
  self._dirty = true
  self:_sync()
end
function ScrollBox:GetDataProvider() return self._dp end
function ScrollBox:ForEachFrame(fn) for _, r in ipairs(self._active) do fn(r) end end
function ScrollBox:FindFrame(data) for _, r in ipairs(self._active) do if r._pgData == data then return r end end end
function ScrollBox:_total() return (self._dp and self._dp:GetSize() or 0) * (self._view and self._view._extent or 20) end
function ScrollBox:_maxOff() return math.max(0, self:_total() - self:GetHeight()) end
function ScrollBox:GetScrollPercentage() local m = self:_maxOff(); return m > 0 and self._off / m or 0 end
function ScrollBox:SetScrollPercentage(p) self._off = math.max(0, math.min(1, p)) * self:_maxOff(); self:_sync() end
function ScrollBox:ScrollToElementDataIndex(i)
  local ext = self._view and self._view._extent or 20
  local top, bottom = (i - 1) * ext, i * ext
  if top < self._off then self._off = top elseif bottom > self._off + self:GetHeight() then self._off = bottom - self:GetHeight() end
  self:_sync()
end
function ScrollBox:ScrollToBegin() self._off = 0; self:_sync() end
function ScrollBox:ScrollToEnd() self._off = self:_maxOff(); self:_sync() end
function ScrollBox:HasScrollableExtent() return self:_maxOff() > 0 end
function ScrollBox:_onWheel(d) self._off = math.max(0, math.min(self:_maxOff(), self._off - d * (self._view._extent * 2))); self:_sync() end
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
      row = CreateFrame("Button", nil, self, view._tpl)
      self._pool[used] = row
    end
    row:Show()
    row:ClearAllPoints()
    local y = -((i - 1) * ext - self._off)
    row:SetPoint("TOPLEFT", self, "TOPLEFT", 0, y)
    row:SetPoint("TOPRIGHT", self, "TOPRIGHT", 0, y)
    row:SetHeight(ext)
    row._pgData = self._dp:GetEntryAtIndex(i)
    self._active[used] = row
    if view._init then PG.safecall(view._init, row, row._pgData, i) end
  end
  for i = used + 1, #self._pool do self._pool[i]:Hide(); self._active[i] = nil end
  if self._bar then self._bar:_syncThumb() end
  PG.touchLayout()
end
function ScrollBar:_syncThumb()
  local sb = self._sb
  local thumb, track = self.Thumb, self.Track
  if not (sb and thumb) then return end
  local h = self:GetHeight()
  local total, vis = sb:_total(), sb:GetHeight()
  if total <= vis or h <= 0 then thumb:Hide(); return end
  thumb:Show()
  local th = math.max(20, h * vis / total)
  local pos = (sb._off / sb:_maxOff()) * (h - th)
  thumb:ClearAllPoints()
  thumb:SetPoint("TOP", self, "TOP", 0, -pos)
  thumb:SetSize(6, th)
  self._th = th
end
function ScrollBar:_seek(x, y)
  local sb = self._sb
  if not sb then return end
  local _, b, _, h = rect(self)
  local th = self._th or 20
  local p = ((b + h - y) - th / 2) / math.max(1, h - th)
  sb:SetScrollPercentage(p)
end
ScrollBar._pgMouseDown = ScrollBar._seek
ScrollBar._pgDrag = ScrollBar._seek
local oldLayout = PG.layoutPass
function PG.layoutPass()
  oldLayout()
  for sb in pairs(PG.scrollBoxes) do
    local l, _, w, h = rect(sb)
    if l and (sb._dirty or sb._lw ~= w or sb._lh ~= h) then sb:_sync() end
  end
end

-- ## Dropdown (WowStyle1DropdownTemplate + SetupMenu / MenuUtil-style builder)
local Dropdown = PG.mkclass("DropdownButton", Button)
function Dropdown:SetupMenu(gen) self._gen = gen; self:GenerateMenu() end
function Dropdown:_build()
  local entries = {}
  -- An entry can hold sub entries (root:CreateButton("Move to group"):CreateRadio(...)); the mock lists them
  -- flat, right after their parent, which is marked as a submenu.
  local function mk(kind, text, isSel, setSel, data)
    local e = { kind = kind, text = text, isSel = isSel, set = setSel, data = data, kids = {} }
    local function kid(k) return function(_, t, a, b, d) local c = mk(k, t, a, b, d); e.kids[#e.kids + 1] = c; return c end end
    e.CreateRadio, e.CreateCheckbox, e.CreateButton = kid("radio"), kid("check"), kid("button")
    -- real MenuUtil elements: SetEnabled(false) greys an entry out and stops its click; SetTooltip(fn) is its hover text
    e.SetEnabled = function(self, on) e.disabled = on == false; return self end
    e.SetTooltip = function(self, fn) e.tooltip = fn; return self end
    e.CreateTitle = function(_, t) local c = mk("title", t); e.kids[#e.kids + 1] = c; return c end
    e.CreateDivider = function() e.kids[#e.kids + 1] = mk("divider") end
    return e
  end
  local root, scroll = {}, nil
  local function add(...) local e = mk(...); entries[#entries + 1] = e; return e end
  function root:CreateRadio(text, isSel, setSel, data) return add("radio", text, isSel, setSel, data) end
  function root:CreateCheckbox(text, isSel, setSel, data) return add("check", text, isSel, setSel, data) end
  function root:CreateButton(text, fn) return add("button", text, nil, fn) end
  function root:CreateTitle(text) return add("title", text) end
  function root:CreateDivider() add("divider") end
  -- real Blizzard_Menu: a menu taller than extent px scrolls; the mock shows extent px of rows and the wheel moves them
  function root:SetScrollMode(extent) scroll = extent end
  if self._gen then PG.safecall(self._gen, self, root) end
  local flat = {}
  local function walk(list)
    for _, e in ipairs(list) do
      if #e.kids > 0 then e.submenu = true end
      flat[#flat + 1] = e
      walk(e.kids)
    end
  end
  walk(entries)
  flat.scroll = scroll
  return flat
end
function Dropdown:GenerateMenu()
  local label
  for _, e in ipairs(self:_build()) do
    if e.kind == "radio" and e.isSel and e.isSel(e.data) then label = e.text; break end
  end
  if self.Text then self.Text:SetText(label or self._default or "") end
end
function Dropdown:SetDefaultText(t) self._default = t; if self.Text and self.Text:GetText() == "" then self.Text:SetText(t) end end
function Dropdown:CloseMenu() PG.closeMenu() end
function PG.closeMenu() if PG.menu then PG.menu:Hide(); PG.menuOwner = nil end end
function Dropdown:_toggle()
  if PG.menu and PG.menu:IsShown() and PG.menuOwner == self then PG.closeMenu(); return end
  PG.openMenu(self, self:_build(), function() self:GenerateMenu() end)
end

-- Shared by dropdown buttons and MenuUtil.CreateContextMenu: list entries under owner.
function PG.openMenu(owner, entries, afterPick)
  local self = owner
  local m = PG.menu
  if not m then
    m = CreateFrame("Frame", "PGDropdownMenu", UIParent, "PGMenuTemplate")
    m:SetFrameStrata("FULLSCREEN_DIALOG"); m:SetFrameLevel(50)
    m._rows = {}
    PG.menu = m
  end
  PG.menuOwner = self
  local rowH, maxW = 20, self:GetWidth()
  local owner = self
  local vis = entries.scroll and math.min(#entries, math.max(1, math.floor(entries.scroll / rowH))) or #entries
  m._entries, m._off, m._vis = entries, 0, vis
  local function draw()
    for i = 1, vis do
      local e = entries[m._off + i]
      local r = m._rows[i]
      if not r then
        r = CreateFrame("Button", nil, m)
        r:SetHeight(rowH)
        r.mark = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); r.mark:SetPoint("LEFT", 6, 0)
        r.txt = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); r.txt:SetPoint("LEFT", 20, 0); r.txt._justH = "LEFT"; r.txt._wrap = false
        r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); r:GetHighlightTexture():SetVertexColor(1, 0.82, 0, 0.25)
        m._rows[i] = r
      end
      r:Show(); r:ClearAllPoints()
      r:SetPoint("TOPLEFT", m, "TOPLEFT", 3, -3 - (i - 1) * rowH); r:SetPoint("TOPRIGHT", m, "TOPRIGHT", -3, -3 - (i - 1) * rowH)
      r.txt:SetText(e.kind == "divider" and "------------" or (e.text or ""))
      if r.txt.SetTextColor then if e.disabled then r.txt:SetTextColor(0.5, 0.5, 0.5) else r.txt:SetTextColor(1, 1, 1) end end
      local sel = e.isSel and e.isSel(e.data)
      r.mark:SetText(e.submenu and ">" or (sel and (e.kind == "radio" and "\226\151\143" or "x") or ""))
      r.txt:SetFontObject(e.kind == "title" and "GameFontNormal" or "GameFontHighlight")
      r:SetScript("OnClick", function()
        if e.disabled then return end
        PG.closeMenu()
        if e.set then PG.safecall(e.set, e.data) end
        if afterPick then afterPick() end
      end)
    end
    for i = vis + 1, #m._rows do m._rows[i]:Hide() end
  end
  function m:_onWheel(delta)
    local off = math.max(0, math.min(#entries - vis, m._off - delta))
    if off ~= m._off then m._off = off; draw() end
  end
  draw()
  for i = 1, #entries do -- the widest entry, scrolled into view or not
    m._rows[1].txt:SetText(entries[i].text or "")
    m._rows[1].txt:SetFontObject(entries[i].kind == "title" and "GameFontNormal" or "GameFontHighlight")
    maxW = math.max(maxW, m._rows[1].txt:GetStringWidth() + 34)
  end
  if vis > 0 then draw() end
  local w, h = maxW + 6, vis * rowH + 6
  m:SetSize(w, h)
  m:ClearAllPoints()
  local l, b, _, ownerH = rect(self)
  local x = math.max(0, math.min(l, UIParent:GetWidth() - w))
  local y = b >= h and b or b + ownerH + h -- open above near the bottom edge
  m:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x, math.min(y, UIParent:GetHeight()))
  m:Show()
end

-- ## Tooltip
local Tooltip = PG.mkclass("Tooltip", Frame)
function Tooltip:_init()
  self._lines = {}
  self._shown = false
  self._strata = "TOOLTIP"
  self._level = 100
end
function Tooltip:SetOwner(owner, anchor) self._owner, self._anchor = owner, anchor or "ANCHOR_RIGHT"; self._lines = {}; self._unit = nil; self._link = nil end
function Tooltip:GetOwner() return self._owner end
function Tooltip:ClearLines() self._lines = {}; self._unit = nil; self._link = nil end
-- The item SetHyperlink (and the setters built on it) put on the tooltip: its name and link, nothing for a unit or text.
function Tooltip:GetItem()
  if self._link then return self._link:match("%[(.-)%]"), self._link end
end
function Tooltip:NumLines() return #self._lines end
function Tooltip:AddLine(text, r, g, b, wrap) self._lines[#self._lines + 1] = { text = tostring(text or ""), r = r or 1, g = g or 0.82, b = b or 0, wrap = wrap } end
function Tooltip:AddDoubleLine(l, rt, lr, lg, lb, rr, rg, rb)
  self._lines[#self._lines + 1] = { text = tostring(l or ""), right = tostring(rt or ""), r = lr or 1, g = lg or 1, b = lb or 1, rr = rr or 1, rg = rg or 1, rb = rb or 1 }
end
function Tooltip:SetText(text, r, g, b, a, wrap)
  self._lines = { { text = tostring(text or ""), r = r or 1, g = g or 1, b = b or 1, wrap = wrap, header = true } }
  self._link = nil
end
function Tooltip:SetItemByID(id)
  local info = PG.itemInfo and PG.itemInfo(id)
  if not info then error("SetItemByID: unknown item " .. tostring(id), 2) end
  local c = ITEM_QUALITY_COLORS[info.quality]
  self._lines = { { text = info.name, r = c.r, g = c.g, b = c.b, header = true },
    { text = "Item ID " .. id, r = 0.6, g = 0.6, b = 0.6 } }
end
function Tooltip:SetHyperlink(link)
  local name = type(link) == "string" and link:match("%[(.-)%]")
  if not name then error("SetHyperlink: bad link", 2) end
  local col = link:match("^|c%x%x(%x%x)(%x%x)(%x%x)")
  local r, g, b = 1, 1, 1
  if col then r, g, b = tonumber(link:match("^|c%x%x(%x%x)"), 16) / 255, tonumber(link:match("^|c%x%x%x%x(%x%x)"), 16) / 255, tonumber(link:match("^|c%x%x%x%x%x%x(%x%x)"), 16) / 255 end
  self._lines = { { text = name, r = r, g = g, b = b, header = true } }
  self._link = link
end
function Tooltip:SetBagItem(bag, slot)
  local item = C_Container.GetContainerItemInfo(bag, slot)
  if item and item.hyperlink then self:SetHyperlink(item.hyperlink) end
end
-- A merchant slot's item (the merchant window's item buttons): the link GetMerchantItemLink gives.
function Tooltip:SetMerchantItem(slot)
  local link = GetMerchantItemLink and GetMerchantItemLink(slot)
  if link then self:SetHyperlink(link) end
end
-- A unit's tooltip: its name as the header; GetUnit gives the name and the unit token back.
function Tooltip:SetInventoryItem(unit, slot)
  local link = GetInventoryItemLink and GetInventoryItemLink(unit, slot)
  if link then self:SetHyperlink(link) end
end
function Tooltip:GetTooltipData() return { lines = self._lines and (function() local t = {}; for i, l in ipairs(self._lines) do t[i] = { leftText = l.text } end; return t end)() } end
function Tooltip:SetUnit(unit)
  self._lines = { { text = tostring(UnitName(unit) or ""), r = 1, g = 0.82, b = 0, header = true } }
  self._unit, self._link = unit, nil
end
function Tooltip:GetUnit()
  if self._unit then return UnitName(self._unit), self._unit end
end
function Tooltip:IsForbidden() return false end
function Tooltip:SetPadding() end
function Tooltip:Show()
  local m = self
  m._shown = true
  if not m._built then
    m._built = true
    m._fs = {}
    local bg = m:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0.04, 0.04, 0.08, 0.96)
    PG.border(m, 1, { 0.6, 0.6, 0.65, 1 })
  end
  local maxW, y = 0, 10
  for i, ln in ipairs(m._lines) do
    local fs = m._fs[i]
    if not fs then
      fs = m:CreateFontString(nil, "OVERLAY"); fs._justH = "LEFT"; fs._wrap = false
      fs.rt = m:CreateFontString(nil, "OVERLAY"); fs.rt._justH = "RIGHT"; fs.rt._wrap = false
      m._fs[i] = fs
    end
    if m._name then _G[m._name .. "TextLeft" .. i] = fs; _G[m._name .. "TextRight" .. i] = fs.rt end
    fs:SetFontObject(ln.header and "GameTooltipHeaderText" or "GameTooltipText")
    fs.rt:SetFontObject("GameTooltipText")
    fs._wrap = ln.wrap and true or false
    fs._w = nil; PG.touchLayout() -- no fixed width (SetWidth takes numbers only)
    fs:SetText(ln.text); fs:SetTextColor(ln.r, ln.g, ln.b)
    fs.rt:SetText(ln.right or ""); fs.rt:SetTextColor(ln.rr or 1, ln.rg or 1, ln.rb or 1)
    local w = fs:GetStringWidth()
    if ln.wrap and w > 260 then w = 260; fs:SetWidth(260) end
    if ln.right then w = w + 20 + fs.rt:GetStringWidth() end
    maxW = math.max(maxW, w)
    fs._y = y
    y = y + PG.textLayout(fs, fs._w).h + 2 -- at the line's own width: rect() still holds the last layout's size
  end
  maxW = math.max(maxW, 40)
  for i, fs in ipairs(m._fs) do
    local on = m._lines[i] ~= nil
    fs:SetShown(on); fs.rt:SetShown(on)
    if on then
      fs:ClearAllPoints(); fs:SetPoint("TOPLEFT", m, "TOPLEFT", 10, -fs._y)
      fs.rt:ClearAllPoints(); fs.rt:SetPoint("TOPRIGHT", m, "TOPRIGHT", -10, -fs._y)
    end
  end
  local W, H = maxW + 20, y + 8
  m:SetSize(W, H)
  if m._anchor == "ANCHOR_NONE" then Frame.Show(m); PG.touchLayout(); return end -- placed by its own points
  local o = m._owner
  local ol, ob, ow, oh = rect(o or UIParent)
  local a, x0, y0 = m._anchor or "ANCHOR_RIGHT", 0, 0
  if a == "ANCHOR_LEFT" then x0, y0 = ol - W, ob + oh
  elseif a == "ANCHOR_TOP" then x0, y0 = ol + ow / 2 - W / 2, ob + oh
  elseif a == "ANCHOR_BOTTOM" then x0, y0 = ol + ow / 2 - W / 2, ob - H
  elseif a == "ANCHOR_CURSOR" then x0, y0 = (PG.mx or 0) + 12, (PG.my or 0) - H - 8
  else x0, y0 = ol + ow, ob + oh end
  x0 = math.max(0, math.min(PG.SW - W, x0)); y0 = math.max(0, math.min(PG.SH - H, y0))
  m:ClearAllPoints(); m:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x0, y0)
  Frame.Show(m)
  PG.touchLayout()
end
function Tooltip:Hide() Frame.Hide(self); self._owner = nil end

-- ## helpers shared with templates
function PG.border(frame, thick, color, layer, inset)
  inset = inset or 0
  local function edge(p1, p2, w, h)
    local t = frame:CreateTexture(nil, layer or "BORDER", nil, 2)
    t:SetColorTexture(color[1], color[2], color[3], color[4] or 1)
    t:SetPoint(p1, frame, p1, inset * (p1:find("LEFT") and 1 or -1), inset * (p1:find("TOP") and -1 or 1))
    t:SetPoint(p2, frame, p2, inset * (p2:find("LEFT") and 1 or -1), inset * (p2:find("TOP") and -1 or 1))
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    return t
  end
  return { edge("TOPLEFT", "TOPRIGHT", nil, thick), edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, thick),
    edge("TOPLEFT", "BOTTOMLEFT", thick), edge("TOPRIGHT", "BOTTOMRIGHT", thick) }
end

-- Panel tabs
function PanelTemplates_SetNumTabs(frame, n) frame.numTabs = n end
function PanelTemplates_SelectTab(tab) tab._selected = true; PG.touch() end
function PanelTemplates_DeselectTab(tab) tab._selected = false; PG.touch() end
function PanelTemplates_SetTab(frame, id)
  frame.selectedTab = id
  for i = 1, frame.numTabs or 0 do
    local t = frame.Tabs and frame.Tabs[i] or (frame.GetName and _G[(frame:GetName() or "") .. "Tab" .. i])
    if t then if i == id then PanelTemplates_SelectTab(t) else PanelTemplates_DeselectTab(t) end end
  end
end
function PanelTemplates_TabResize(tab, padding, absoluteSize, minWidth, maxWidth)
  local w = absoluteSize or (tab:GetTextWidth() + (padding or 0) * 2)
  if minWidth then w = math.max(w, minWidth) end
  if maxWidth then w = math.min(w, maxWidth) end
  tab:SetWidth(w)
end
function PanelTemplates_UpdateTabs() end
function ButtonFrameTemplate_HidePortrait(f) if f and f.PortraitContainer then f.PortraitContainer:Hide(); f.NineSlice:Hide() end end
function ButtonFrameTemplate_ShowPortrait(f) if f and f.PortraitContainer then f.PortraitContainer:Show(); f.NineSlice:Show() end end
function ButtonFrameTemplate_HideButtonBar() end
function ButtonFrameTemplate_ShowButtonBar() end

C_Texture = { GetAtlasInfo = function(name)
  if name == "auctionhouse-icon-favorite" or name == "PetJournal-FavoritesIcon" then return { width = 12, height = 12 } end
end }

-- MenuUtil.CreateContextMenu(owner, generator): same entry builder as DropdownButton:SetupMenu.
MenuUtil = MenuUtil or {}
function MenuUtil.CreateContextMenu(owner, gen)
  local host = { _gen = gen }
  local entries = Dropdown._build(host)
  PG.openMenu(owner, entries)
end

-- ## animation groups: timing and the OnPlay/OnFinished/OnLoop scripts; nothing moves on screen (the mock draws no
-- rotation, translation or scale; an Alpha animation sets its end alpha when it finishes). The Scale from, to, smoothing
-- and origin are kept for tests to read.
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
function Animation:SetSmoothing(s) self._smoothing = s end
function Animation:GetSmoothing() return self._smoothing end
function Animation:SetScaleFrom(x, y) self._scaleFrom = { x, y } end
function Animation:SetScaleTo(x, y) self._scaleTo = { x, y } end
function Animation:SetOrigin(point, x, y) self._origin = { point, x, y } end
for _, k in ipairs({ "SetOffset", "SetDegrees", "SetRadians", "SetSmoothProgress", "SetScale",
  "SetFromScale", "SetToScale", "SetChange", "SetParent", "SetPlaying", "SetStartTime" }) do
  Animation[k] = noop
end

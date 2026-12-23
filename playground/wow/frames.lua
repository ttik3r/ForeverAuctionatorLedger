-- Frame/region object model and the anchor layout resolver.
-- Coordinates are WoW's: origin bottom-left, y grows up. UIParent is 1280x800.
local PG = PG
PG.SW, PG.SH = 1280, 800
local noop = PG.noop

local ANCHOR = { TOPLEFT = { 0, 1 }, TOP = { .5, 1 }, TOPRIGHT = { 1, 1 }, LEFT = { 0, .5 }, CENTER = { .5, .5 },
  RIGHT = { 1, .5 }, BOTTOMLEFT = { 0, 0 }, BOTTOM = { .5, 0 }, BOTTOMRIGHT = { 1, 0 } }
PG.ANCHOR = ANCHOR
PG.STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }
PG.LAYER = { BACKGROUND = 1, BORDER = 2, ARTWORK = 3, OVERLAY = 4, HIGHLIGHT = 5 }

-- ## classes. Methods resolve up the base chain; unknown verbs warn once and no-op.
local VERBS = "^(Set|Get|Is|Has|Enable|Disable|Show|Hide|Register|Unregister|Create|Clear|Add|Can|Lock|Unlock|Start|Stop|Fit|Highlight|Click|Update|Hook|Run|Raise|Lower|Make|Rotate|Apply|Fill|Pause|Play|Insert|Find|Equals|Cancel|Toggle|Reset|Generate|Scroll|Release|Acquire|Enumerate|For)"
local verbSet = {}
for v in VERBS:match("%((.-)%)"):gmatch("[^|]+") do verbSet[v] = true end
function PG.missing(cname, k)
  if type(k) == "string" then
    local verb = k:match("^(%u%l+)")
    if verb and verbSet[verb] then
      PG.warn("missing API: " .. cname .. ":" .. k)
      return noop
    end
  end
  return nil
end

local classes = {}
local function mkclass(name, base)
  local cls = { _cname = name }
  if base then setmetatable(cls, { __index = base }) end
  cls._mt = { __index = function(t, k)
    local v = cls[k]
    if v ~= nil then return v end
    return PG.missing(rawget(t, "_ctype") or name, k)
  end }
  classes[name] = cls
  return cls
end
PG.classes, PG.mkclass = classes, mkclass

local Region = mkclass("Region")
local Frame = mkclass("Frame", Region)
local Texture = mkclass("Texture", Region)
local FontString = mkclass("FontString", Region)
local Line = mkclass("Line", Texture)
local Button = mkclass("Button", Frame)
local EditBox = mkclass("EditBox", Frame)
local ScrollFrame = mkclass("ScrollFrame", Frame)
mkclass("EventFrame", Frame)
PG.Region, PG.Frame, PG.Texture, PG.FontString, PG.Line, PG.Button, PG.EditBox, PG.ScrollFrame =
  Region, Frame, Texture, FontString, Line, Button, EditBox, ScrollFrame

function PG.become(obj, cname)
  local cls = classes[cname]
  setmetatable(obj, cls._mt)
  obj._cname = cname
end

PG.seq = 0
PG.frames = {}        -- every frame, creation order
PG.sizeWatch = {}     -- frames that need OnSizeChanged checks
local function newObj(cls, ctype)
  PG.seq = PG.seq + 1
  local o = setmetatable({ _ctype = ctype, _seq = PG.seq, _points = {}, _shown = true }, cls._mt)
  return o
end
PG.newObj = newObj

-- ## names and parents
function Region:GetName() return self._name end
function Region:GetParent() return self._parent end
function Region:GetObjectType() return self._ctype end
function Region:IsObjectType(t) return self._ctype == t or self._cname == t end
function Region:IsForbidden() return false end -- no forbidden frames here (nameplates: UI/Nameplates.lua)
function Region:SetID(i) self._id = i end
function Region:GetID() return self._id or 0 end
function Region:GetScale() return self._scale or 1 end
function Region:SetScale(v) self._scale = v; PG.touchLayout() end
function Region:GetEffectiveScale() return 1 end
for _, n in ipairs({ "SetClampedToScreen", "SetShadowOffset", "SetShadowColor", "SetSpacing", "SetNonSpaceWrap",
  "SetIndentedWordWrap", "SetSnapToPixelGrid", "SetTexelSnappingBias", "SetToplevel", "SetFlattensRenderLayers",
  "SetIgnoreParentAlpha", "SetIgnoreParentScale", "SetDontSavePosition", "SetUserPlaced", "SetResizable",
  "SetHitRectInsets", "SetClampRectInsets",
  "SetHorizTile", "SetVertTile", "SetBlockingLoadsAllowed",
  "SetMaxResize", "SetFixedFrameStrata", "SetFixedFrameLevel", "SetClampRectInsets", "SetWindow", "SetMouseMotionEnabled",
  "SetMouseClickEnabled", "RegisterForClicksNoop", "SetHighlightFontObject_", "SetTextInsets" }) do
  Region[n] = noop
end

-- Keyboard state only: no key reaches a frame by itself (a test calls its OnKeyDown script).
function Region:EnableKeyboard(on) self._kb = on and true or nil end
function Region:IsKeyboardEnabled() return self._kb == true end
function Region:SetPropagateKeyboardInput(on) self._kbProp = on and true or nil end
function Region:GetPropagateKeyboardInput() return self._kbProp == true end

function Region:SetDesaturated(v) self._desat = v and true or nil; PG.touch() end
function Region:IsDesaturated() return self._desat == true end

function Region:SetParent(p)
  local old = self._parent
  if old and old._children then
    for i, c in ipairs(old._children) do if c == self then table.remove(old._children, i); break end end
  end
  if old and old._regions then
    for i, c in ipairs(old._regions) do if c == self then table.remove(old._regions, i); break end end
  end
  self._parent = p
  if p then
    local list = self._children and p._children or p._regions
    if list then list[#list + 1] = self end
  end
  PG.touchLayout()
end

-- ## anchors
function Region:SetPoint(point, a, b, c, d)
  if not ANCHOR[point] then error("SetPoint: Unknown anchor point '" .. tostring(point) .. "'", 2) end
  local rel, rp, x, y
  if type(a) == "number" then x, y = a, b
  else
    rel = a
    if type(rel) == "string" then rel = _G[rel] end
    rp, x, y = b, c, d
  end
  if type(rp) == "number" then x, y, rp = rp, x, nil end
  local pt = { point = point, rel = rel, rp = rp or point, x = x or 0, y = y or 0 }
  for i, p in ipairs(self._points) do
    if p.point == point then self._points[i] = pt; PG.touchLayout(); return end
  end
  self._points[#self._points + 1] = pt
  PG.touchLayout()
end
function Region:ClearAllPoints() self._points = {}; PG.touchLayout() end
function Region:SetAllPoints(rel)
  if rel == true or rel == nil then rel = nil elseif type(rel) == "string" then rel = _G[rel] end
  self._points = { { point = "TOPLEFT", rel = rel, rp = "TOPLEFT", x = 0, y = 0 },
    { point = "BOTTOMRIGHT", rel = rel, rp = "BOTTOMRIGHT", x = 0, y = 0 } }
  PG.touchLayout()
end
function Region:GetPoint(i)
  local p = self._points[i or 1]
  if not p then return end
  return p.point, p.rel or self._parent or UIParent, p.rp, p.x, p.y
end
function Region:GetNumPoints() return #self._points end
function Region:GetPointByName(point)
  for i, p in ipairs(self._points) do if p.point == point then return self:GetPoint(i) end end
end
function Region:ClearPoint(point)
  for i, p in ipairs(self._points) do if p.point == point then table.remove(self._points, i); break end end
  PG.touchLayout()
end

-- Resolved rect: left, bottom, width, height (nil when not anchored).
local rect
local function relOf(o, pt)
  local rel = pt.rel or o._parent or UIParent
  if rel == o then return nil end
  return rel
end
rect = function(o)
  if o._fixed then return o._fixed[1], o._fixed[2], o._fixed[3], o._fixed[4] end
  local c = o._rc
  if c and o._rv == PG.lver then return c[1], c[2], c[3], c[4] end
  if o._busy then return nil end
  local pts = o._points
  if #pts == 0 then o._rc, o._rv = { }, PG.lver; return nil end
  o._busy = true
  local X, Y, ok = {}, {}, true
  for _, pt in ipairs(pts) do
    local rel = relOf(o, pt)
    local rl, rb, rw, rh
    if rel then rl, rb, rw, rh = rect(rel) end
    if not rl then ok = false; break end
    local a = ANCHOR[pt.rp]
    local x, y = rl + a[1] * rw + pt.x, rb + a[2] * rh + pt.y
    local own = ANCHOR[pt.point]
    if X[own[1]] == nil then X[own[1]] = x end
    if Y[own[2]] == nil then Y[own[2]] = y end
  end
  o._busy = nil
  if not ok then o._rc, o._rv = {}, PG.lver; return nil end
  local w, h
  if X[0] and X[1] then w = math.max(0, X[1] - X[0]) else w = o._w or (o.AutoWidth and o:AutoWidth()) or 0 end
  local left = X[0] or (X[1] and X[1] - w) or (X[.5] - w / 2)
  if Y[0] and Y[1] then h = math.max(0, Y[1] - Y[0]) else h = o._h or (o.AutoHeight and o:AutoHeight(w)) or 0 end
  local bottom = Y[0] or (Y[1] and Y[1] - h) or (Y[.5] - h / 2)
  local sp = o._scrollOf
  if sp then bottom = bottom + (sp._scroll or 0); left = left - (sp._hscroll or 0) end
  o._rc, o._rv = { left, bottom, w, h }, PG.lver
  return left, bottom, w, h
end
PG.rect = rect

function Region:GetRect() local l, b, w, h = rect(self); if l then return l, b, w, h end end
function Region:GetLeft() local l = rect(self); return l end
function Region:GetBottom() local _, b = rect(self); return b end
function Region:GetRight() local l, _, w = rect(self); return l and l + w end
function Region:GetTop() local _, b, _, h = rect(self); return b and b + h end
function Region:GetCenter() local l, b, w, h = rect(self); if l then return l + w / 2, b + h / 2 end end
function Region:GetWidth() local _, _, w = rect(self); return w or self._w or 0 end
function Region:GetHeight() local _, _, _, h = rect(self); return h or self._h or 0 end
function Region:GetSize() return self:GetWidth(), self:GetHeight() end
-- The client rejects a size that is not a number (nil included): "bad argument #1 to 'SetWidth'".
local function size(v, fn, i)
  if type(v) ~= "number" then error(("bad argument #%d to '%s' (Usage: self:%s)"):format(i, fn, fn), 3) end
end
function Region:SetWidth(w) size(w, "SetWidth", 1); self._w = w; PG.touchLayout() end
function Region:SetHeight(h) size(h, "SetHeight", 1); self._h = h; PG.touchLayout() end
function Region:SetSize(w, h) size(w, "SetSize", 1); size(h, "SetSize", 2); self._w, self._h = w, h; PG.touchLayout() end
function Region:IsRectValid() return rect(self) ~= nil end

-- ## visibility
local function visible(o)
  while o do
    if not o._shown then return false end
    o = o._parent
  end
  return true
end
PG.visible = visible
function Region:IsShown() return self._shown end
function Region:IsVisible() return visible(self) end
function Region:SetAlpha(a) self._alpha = a; PG.touch() end
function Region:GetAlpha() return self._alpha or 1 end
function Region:SetShown(s) if s then self:Show() else self:Hide() end end
function Region:Show() if not self._shown then self._shown = true; PG.touch() end end
function Region:Hide() if self._shown then self._shown = false; PG.touch() end end

-- ## scripts and events (frames)
function PG.fire(o, name, ...)
  local s = o._scripts and o._scripts[name]
  if s then PG.safecall(s, o, ...) end
  local h = o._hooks and o._hooks[name]
  if h then for i = 1, #h do PG.safecall(h[i], o, ...) end end
end
local function cascade(f, name)
  for _, c in ipairs(f._children or {}) do
    if c._shown then
      PG.fire(c, name)
      cascade(c, name)
    end
  end
end
function Frame:Show()
  if self._shown then return end
  self._shown = true
  PG.touchLayout()
  if not self._parent or visible(self._parent) then
    PG.fire(self, "OnShow")
    cascade(self, "OnShow")
  end
end
function Frame:Hide()
  if not self._shown then return end
  local was = visible(self)
  self._shown = false
  PG.touchLayout()
  if was then
    if PG.focus and PG.focus ~= self and not visible(PG.focus) then PG.focus:ClearFocus() end
    PG.fire(self, "OnHide")
    cascade(self, "OnHide")
  end
end
function Frame:SetScript(name, fn)
  self._scripts = self._scripts or {}
  self._scripts[name] = fn
  if name == "OnSizeChanged" then PG.sizeWatch[self] = true end
end
function Frame:GetScript(name) return self._scripts and self._scripts[name] end
function Frame:HasScript() return true end
-- Attributes. A secure frame's change in combat is what the client blocks (ADDON_ACTION_BLOCKED), so the mock errors on it.
function Frame:SetAttribute(k, v)
  if self._secure and InCombatLockdown() then error("ADDON_ACTION_BLOCKED: SetAttribute(" .. tostring(k) .. ") on a secure frame in combat", 2) end
  self._attrs = self._attrs or {}
  self._attrs[k] = v
end
function Frame:GetAttribute(k) return self._attrs and self._attrs[k] end
function Frame:HookScript(name, fn)
  self._hooks = self._hooks or {}
  self._hooks[name] = self._hooks[name] or {}
  table.insert(self._hooks[name], fn)
  if name == "OnSizeChanged" then PG.sizeWatch[self] = true end
end
function Frame:RegisterEvent(e) self._events = self._events or {}; self._events[e] = true; PG.evFrames[e] = PG.evFrames[e] or {}; PG.evFrames[e][self] = true; return true end
function Frame:RegisterUnitEvent(e) return self:RegisterEvent(e) end
function Frame:UnregisterEvent(e) if self._events then self._events[e] = nil end; if PG.evFrames[e] then PG.evFrames[e][self] = nil end end
function Frame:UnregisterAllEvents() for e in pairs(self._events or {}) do self:UnregisterEvent(e) end end
function Frame:IsEventRegistered(e) return self._events and self._events[e] == true end
PG.evFrames = {}
function PG.fireEvent(event, ...)
  local list = {}
  for f in pairs(PG.evFrames[event] or {}) do list[#list + 1] = f end
  table.sort(list, function(a, b) return a._seq < b._seq end)
  for _, f in ipairs(list) do if f._events and f._events[event] then PG.fire(f, "OnEvent", event, ...) end end
end

-- ## frame properties
function Frame:SetFrameStrata(s) self._strata = s; PG.touch() end
function Frame:GetFrameStrata()
  local o = self
  while o do if o._strata then return o._strata end; o = o._parent end
  return "MEDIUM"
end
function Frame:SetFrameLevel(l)
  local delta = l - (self._level or 0)
  self._level = l
  if delta ~= 0 then
    local function shift(f) for _, c in ipairs(f._children) do c._level = (c._level or 0) + delta; shift(c) end end
    shift(self)
  end
  PG.touch()
end
function Frame:GetFrameLevel() return self._level or 0 end
function Frame:Raise() self:SetFrameLevel((self._level or 0) + 1) end -- children follow, as in the client
function Frame:EnableMouse(b) self._mouse = b ~= false end
function Frame:IsMouseEnabled() return self._mouse == true end
function Frame:EnableMouseWheel(b) self._wheel = b ~= false end
function Frame:RegisterForDrag(...) self._drag = { ... } end
function Frame:SetMovable(b) self._movable = b end
function Frame:IsMovable() return self._movable == true end
function Frame:SetClipsChildren(b) self._clip = b end
function Frame:GetNumChildren() return #self._children end
function Frame:GetChildren() return unpack(self._children) end
function Frame:GetRegions() return unpack(self._regions) end
function Frame:IsMouseOver()
  local l, b, w, h = self:GetRect()
  return l ~= nil and PG.mx ~= nil and PG.mx >= l and PG.mx <= l + w and PG.my >= b and PG.my <= b + h
end
function Frame:StartMoving()
  local l, b = rect(self)
  if l then PG.moving = { f = self, ox = PG.mx - l, oy = PG.my - b } end
end
function Frame:StopMovingOrSizing() PG.moving, PG.sizing = nil, nil end
-- Resizing: SetResizeBounds/SetMinResize keep the minimum; StartSizing("BOTTOMRIGHT") keeps the top-left corner where it
-- is while the mouse moves (input.lua), clamped to the minimum.
function Frame:SetResizeBounds(minW, minH, maxW, maxH) self._resize = { minW or 0, minH or 0, maxW, maxH } end
function Frame:GetResizeBounds() local r = self._resize or {}; return r[1] or 0, r[2] or 0, r[3] or 0, r[4] or 0 end
function Frame:SetMinResize(w, h) local r = self._resize or {}; self._resize = { w or 0, h or 0, r[3], r[4] } end
function Frame:StartSizing()
  local l, b, w, h = rect(self)
  local from = PG.down or { x = PG.mx, y = PG.my } -- from a drag: measured from where the press started
  if l then PG.sizing = { f = self, l = l, top = b + h, w = self:GetWidth(), h = self:GetHeight(), mx = from.x, my = from.y } end
end
function Frame:SetBackdrop() end
function Frame:SetBackdropColor() end
function Frame:SetBackdropBorderColor() end

-- ## region creation
local function addRegion(frame, o, layer, sub)
  o._parent = frame
  o._layer = layer or "ARTWORK"
  o._sub = sub or 0
  frame._regions[#frame._regions + 1] = o
  if PG.LAYER[o._layer] == nil then error("CreateTexture: invalid draw layer " .. tostring(layer), 3) end
  PG.touchLayout()
  return o
end
function Frame:CreateTexture(name, layer, template, sub)
  local t = addRegion(self, newObj(Texture, "Texture"), layer, sub)
  if name then t._name = name; _G[name] = t end
  return t
end
function Frame:CreateLine(name, layer, template, sub)
  local t = addRegion(self, newObj(Line, "Line"), layer, sub)
  if name then t._name = name; _G[name] = t end
  return t
end
function Frame:CreateFontString(name, layer, fontObj)
  local fs = addRegion(self, newObj(FontString, "FontString"), layer or "OVERLAY", 0)
  fs._text, fs._wrap, fs._justH, fs._justV = "", true, "CENTER", "MIDDLE"
  if fontObj then fs:SetFontObject(fontObj) end
  if name then fs._name = name; _G[name] = fs end
  return fs
end

-- ## CreateFrame
PG.templates = {}
local typeToClass = { Frame = "Frame", Button = "Button", CheckButton = "Button", EditBox = "EditBox",
  ScrollFrame = "ScrollFrame", EventFrame = "EventFrame", DropdownButton = "DropdownButton",
  GameTooltip = "Tooltip", Slider = "Frame", StatusBar = "Frame", Cooldown = "Frame", Model = "Frame",
  MessageFrame = "Frame", SimpleHTML = "Frame", ColorSelect = "Frame" }
local typeByLower = {} -- frame types are case-insensitive: CreateFrame("FRAME")
for t in pairs(typeToClass) do typeByLower[t:lower()] = t end
function PG.frameType(ftype) return type(ftype) == "string" and typeByLower[ftype:lower()] or nil end
function PG.newFrame(ftype, name, parent)
  ftype = PG.frameType(ftype) or ftype
  local cname = typeToClass[ftype]
  if not cname or not classes[cname] then error("CreateFrame: Unknown frame type '" .. tostring(ftype) .. "'", 3) end
  local f = newObj(classes[cname], ftype)
  f._cname = cname
  f._children, f._regions, f._scripts, f._hooks = {}, {}, {}, {}
  f._level = parent and ((parent._level or 0) + 1) or 1
  f._parent = parent
  if parent then parent._children[#parent._children + 1] = f end
  if name then f._name = name; _G[name] = f end
  PG.frames[#PG.frames + 1] = f
  if f._init then f:_init() end
  return f
end

-- Templates (inherited ones first) and, from XML, the frame's own node: see xml.lua.
function CreateFrame(ftype, name, parent, template, id)
  local f = PG.xml.createFrame(ftype, name, parent, template, nil, id)
  return f
end

-- Applies a template chain: every template's pre step (mixins, KeyValues) first, then each one's body; own is the
-- frame's own XML node, applied last.
function PG.applyTemplates(f, list, own)
  local chain, seen = {}, {}
  local function walk(names)
    for _, t in ipairs(names) do
      local tpl = PG.templates[t]
      if tpl and not seen[t] then
        seen[t] = true
        if tpl.inherits then walk(tpl.inherits) end
        chain[#chain + 1] = tpl
      end
    end
  end
  walk(list)
  if own then chain[#chain + 1] = own end
  for _, tpl in ipairs(chain) do if tpl.pre then tpl.pre(f) end end
  for _, tpl in ipairs(chain) do if tpl.apply then tpl.apply(f) end end
end

-- A new frame's OnLoad runs once its templates are applied, then OnShow when it is visible.
function PG.finishFrame(f)
  local s = f._scripts.OnLoad
  if s then PG.safecall(s, f) end
  if f._scripts.OnShow and visible(f) then PG.fire(f, "OnShow") end
end

-- ## UIParent and world
UIParent = newObj(Frame, "Frame")
UIParent._cname = "Frame"
UIParent._children, UIParent._regions, UIParent._scripts, UIParent._hooks = {}, {}, {}, {}
UIParent._fixed = { 0, 0, PG.SW, PG.SH }
UIParent._level = 0
UIParent._name = "UIParent"
PG.frames[1] = UIParent
WorldFrame = UIParent
UISpecialFrames = {}
StaticPopupDialogs = {}
function StaticPopup_Show(which, ...)
  local d = StaticPopupDialogs[which]
  if d and d.OnAccept and WOW_MOCK_AUTO_ACCEPT then d.OnAccept() end
end

-- ## timers
C_Timer = {}
PG.timers = {}
local function addTimer(sec, fn, interval, iterations)
  local t = { at = PG.clock + math.max(0, sec or 0), fn = fn, interval = interval, left = iterations }
  PG.timers[#PG.timers + 1] = t
  t.Cancel = function(self) self.cancelled = true end
  t.IsCancelled = function(self) return self.cancelled == true end
  return t
end
function C_Timer.After(sec, fn) addTimer(sec, fn) end
function C_Timer.NewTimer(sec, fn) return addTimer(sec, fn) end
function C_Timer.NewTicker(sec, fn, n) return addTimer(sec, fn, sec, n) end
function PG.runTimers()
  local guard = 0
  while guard < 1000 do
    guard = guard + 1
    local due, di
    for i, t in ipairs(PG.timers) do
      if not t.cancelled and t.at <= PG.clock and (not due or t.at < due.at) then due, di = t, i end
    end
    if not due then break end
    if due.interval then
      due.at = due.at + math.max(due.interval, 0.01)
      if due.left then due.left = due.left - 1; if due.left <= 0 then due.cancelled = true end end
    else due.cancelled = true end
    PG.safecall(due.fn, due)
  end
  for i = #PG.timers, 1, -1 do if PG.timers[i].cancelled then table.remove(PG.timers, i) end end
end

-- ## per-frame tick: timers, OnUpdate, size-changed notifications, scroll boxes
function PG.layoutPass()
  for _ = 1, 4 do
    local changed = false
    local list = {}
    for f in pairs(PG.sizeWatch) do list[#list + 1] = f end
    table.sort(list, function(a, b) return a._seq < b._seq end)
    for _, f in ipairs(list) do
      local l, _, w, h = rect(f)
      if l and (f._lw ~= w or f._lh ~= h) then
        f._lw, f._lh = w, h
        changed = true
        if (f._scripts and f._scripts.OnSizeChanged) or (f._hooks and f._hooks.OnSizeChanged) then PG.fire(f, "OnSizeChanged", w, h) end
      end
    end
    if not changed then break end
  end
end
function PG.tick(dt)
  dt = dt or 0
  PG.clock = PG.clock + dt
  PG.runTimers()
  for _, f in ipairs(PG.frames) do
    if f._scripts.OnUpdate and visible(f) then PG.fire(f, "OnUpdate", dt) end
  end
  PG.layoutPass()
  if PG.refreshHover then PG.refreshHover() end
end

-- Reader for the subset of Blizzard UI XML add-ons use: virtual frame and region templates (mixin, inherits,
-- parentKey/parentArray, hidden, Size, Anchors, Scripts, KeyValues, Layers with Texture/FontString, child Frames,
-- button textures and fonts), Script and Include files. Everything else warns once.
-- Creation follows the client: the mixins and KeyValues of the whole inheritance chain first, then each template's
-- regions, child frames and scripts (base first; a derived script replaces the base one unless inherit="prepend" or
-- "append"), then OnLoad once, then OnShow when the new frame is visible.
local PG = PG
PG.xml = {}
PG.xml.regionTemplates = {} -- name -> node of a virtual Texture/FontString

local function parseAttrs(s)
  local a = {}
  for k, v in s:gmatch('([%w_:%.%-]+)%s*=%s*"([^"]*)"') do a[k] = v end
  for k, v in s:gmatch("([%w_:%.%-]+)%s*=%s*'([^']*)'") do a[k] = v end
  return a
end

local ENT = { lt = "<", gt = ">", amp = "&", quot = '"', apos = "'" }
local function unescape(s) return (s:gsub("&(%a+);", function(e) return ENT[e] end)) end

function PG.xml.parse(src)
  local root = { tag = "#root", attrs = {}, kids = {} }
  local stack, cur, pos = { root }, root, 1
  local function addText(t)
    if t:find("%S") then cur.parts = cur.parts or {}; cur.parts[#cur.parts + 1] = t end
  end
  while true do
    local a = src:find("<", pos, true)
    if not a then break end
    if a > pos then addText(src:sub(pos, a - 1)) end
    if src:sub(a, a + 3) == "<!--" then
      local _, e = src:find("-->", a, true); pos = (e or #src) + 1
    elseif src:sub(a, a + 8) == "<![CDATA[" then
      local e = src:find("]]>", a, true)
      cur.parts = cur.parts or {}
      cur.parts[#cur.parts + 1] = { raw = src:sub(a + 9, (e or #src + 1) - 1) }
      pos = (e and e + 3 or #src + 1)
    elseif src:sub(a, a + 1) == "<?" then
      local _, e = src:find("?>", a, true); pos = (e or #src) + 1
    else
      local b = src:find(">", a, true)
      if not b then break end
      local inner = src:sub(a + 1, b - 1)
      pos = b + 1
      if inner:sub(1, 1) == "/" then
        table.remove(stack); cur = stack[#stack] or root
      else
        local selfClose = inner:sub(-1) == "/"
        if selfClose then inner = inner:sub(1, -2) end
        local tag, rest = inner:match("^([%w_]+)%s*(.*)$")
        local attrs = parseAttrs(rest or "")
        for k, v in pairs(attrs) do if v:find("&", 1, true) then attrs[k] = unescape(v) end end
        local node = { tag = tag, attrs = attrs, kids = {} }
        cur.kids[#cur.kids + 1] = node
        if not selfClose then stack[#stack + 1] = node; cur = node end
      end
    end
  end
  return root
end

-- Text content of a node (inline script code), entities decoded; CDATA kept as is.
local function textOf(node)
  if node.text == nil then
    local out = {}
    for i, p in ipairs(node.parts or {}) do out[i] = type(p) == "table" and p.raw or unescape(p) end
    node.text = table.concat(out)
  end
  return node.text
end

local FRAME_TAGS = { Frame = true, Button = true, EditBox = true, ScrollFrame = true, CheckButton = true,
  Slider = true, StatusBar = true, GameTooltip = true, EventFrame = true, DropdownButton = true, MessageFrame = true,
  Cooldown = true, Model = true, SimpleHTML = true, ColorSelect = true }
PG.xml.FRAME_TAGS = FRAME_TAGS

local function kid(node, tag) for _, k in ipairs(node.kids) do if k.tag == tag then return k end end end
local function kids(node, tag) local out = {} for _, k in ipairs(node.kids) do if k.tag == tag then out[#out + 1] = k end end return out end
local function split(s) local t = {} for x in (s or ""):gmatch("[^,%s]+") do t[#t + 1] = x end return t end

local function dims(node)
  local d = kid(node, "AbsDimension")
  local at = d and d.attrs or node.attrs
  return tonumber(at.x), tonumber(at.y)
end

-- "$parent" in a name: the name of the nearest named ancestor.
local function parentName(parent)
  local p = parent
  while p do
    local n = p.GetName and p:GetName()
    if n then return n end
    p = p._parent
  end
  return ""
end
local function expandName(name, parent)
  if not name then return nil end
  if name:find("$parent", 1, true) then return (name:gsub("%$[pP]arent", function() return parentName(parent) end)) end
  return name
end
PG.xml.expandName = expandName

-- relativeKey="$parent.$parent.Foo"; relativeTo="$parentFoo" or a global name.
local function resolveKey(obj, key)
  local o = obj
  for part in key:gmatch("[^%.]+") do
    if part == "$parent" or part == "$Parent" then o = o and o._parent
    else o = o and o[part] end
  end
  return o
end
local function resolveRel(obj, at)
  if at.relativeKey then return resolveKey(obj, at.relativeKey), true end
  local name = at.relativeTo
  if not name then return nil, false end
  if name == "$parent" then return obj._parent, true end
  return _G[expandName(name, obj._parent)], true
end

local function applyAnchors(obj, node)
  local pend
  for _, a in ipairs(kids(node, "Anchor")) do
    local at = a.attrs
    local ox, oy = tonumber(at.x), tonumber(at.y)
    local off = kid(a, "Offset")
    if off then ox, oy = dims(off) end
    local rel, named = resolveRel(obj, at)
    if named and not rel then
      -- a sibling defined further down: anchor once the enclosing frame is complete
      pend = pend or {}
      pend[#pend + 1] = { obj = obj, at = at, x = ox or 0, y = oy or 0 }
    else
      obj:SetPoint(at.point, rel, at.relativePoint or at.point, ox or 0, oy or 0)
    end
  end
  if pend then
    local list = PG.xml.pendingAnchors
    for _, p in ipairs(pend) do list[#list + 1] = p end
  end
end
PG.xml.pendingAnchors = {}
local function flushAnchors()
  local list = PG.xml.pendingAnchors
  PG.xml.pendingAnchors = {}
  for _, p in ipairs(list) do
    local rel = resolveRel(p.obj, p.at)
    if rel then p.obj:SetPoint(p.at.point, rel, p.at.relativePoint or p.at.point, p.x, p.y)
    else PG.warn("xml: anchor target " .. tostring(p.at.relativeKey or p.at.relativeTo) .. " not found") end
  end
end

local function convert(v, t)
  if t == "number" then return tonumber(v) end
  if t == "boolean" then return v == "true" end
  if t == "global" then return _G[v] end
  return v
end

-- A text attribute names a global string when one exists (text="AUCTIONATOR_L_SEARCH"), else it is the text itself.
local function textAttr(v)
  local g = _G[v]
  if type(g) == "string" then return g end
  return v
end

local ARGS = { OnEvent = "event", OnClick = "button, down", OnUpdate = "elapsed", OnEnter = "motion", OnLeave = "motion",
  OnMouseDown = "button", OnMouseUp = "button, upInside", OnMouseWheel = "delta", OnTextChanged = "userInput", OnChar = "text",
  OnKeyDown = "key", OnKeyUp = "key", OnValueChanged = "value, userInput", OnSizeChanged = "width, height",
  OnDragStart = "button", OnAttributeChanged = "name, value", OnHyperlinkClick = "link, text, button",
  OnHyperlinkEnter = "link, text", OnCursorChanged = "x, y, w, h", OnVerticalScroll = "offset" }

local function scriptFn(node)
  if node.fn ~= nil then return node.fn or nil end
  local a = node.attrs
  local fn = false
  if a.method then
    local m = a.method
    fn = function(self, ...) local f = self[m]; if f then return f(self, ...) end end
  elseif a["function"] then
    local g = a["function"]
    fn = function(...) local f = _G[g]; if f then return f(...) end end
  else
    local code = textOf(node)
    if code:match("%S") then
      local names = ARGS[node.tag]
      local src = "return function(self, ...) " .. (names and ("local " .. names .. " = ...; ") or "") .. code .. "\nend"
      local file = tostring(node.file or PG.xml.file or "xml")
      if #file > 44 then file = "..." .. file:sub(-41) end -- Lua keeps about 60 characters of a chunk name
      local chunk, err = PG.loadstring(src, "=" .. file .. ":" .. node.tag)
      if not chunk then PG.reportError({ msg = err, tb = "" })
      else fn = chunk() end
    end
  end
  node.fn = fn
  return fn or nil
end

-- Mouse handlers set in XML make a frame take the mouse, as in the client (unless enableMouse="false").
local MOUSE_SCRIPTS = { OnEnter = true, OnLeave = true, OnMouseDown = true, OnMouseUp = true, OnMouseWheel = true,
  OnDragStart = true, OnReceiveDrag = true }
local function setScript(frame, name, fn, inherit)
  local old = frame._scripts[name]
  local new = fn
  if old and inherit == "prepend" then new = function(...) fn(...); return old(...) end
  elseif old and inherit == "append" then new = function(...) old(...); return fn(...) end end
  frame:SetScript(name, new)
  if MOUSE_SCRIPTS[name] and frame._mouse == nil then frame._mouse = true end
  if name == "OnMouseWheel" and frame._wheel == nil then frame._wheel = true end
end

local function applyMixins(obj, list, what)
  for _, m in ipairs(split(list)) do
    if type(_G[m]) == "table" then Mixin(obj, _G[m])
    else PG.warn("xml: mixin '" .. m .. "' not defined when " .. tostring(what) .. " was created") end
  end
end

local function keyValues(obj, node)
  for _, kvs in ipairs(kids(node, "KeyValues")) do
    for _, kv in ipairs(kids(kvs, "KeyValue")) do obj[kv.attrs.key] = convert(kv.attrs.value, kv.attrs.type) end
  end
end

local function color(n) local a = n.attrs; return tonumber(a.r) or 1, tonumber(a.g) or 1, tonumber(a.b) or 1, tonumber(a.a) or 1 end

-- ## regions
local function regionSpec(r, n, isFont)
  local at = n.attrs
  for _, name in ipairs(split(at.inherits)) do
    local tpl = PG.xml.regionTemplates[name]
    if tpl then regionSpec(r, tpl, isFont)
    elseif isFont and _G[name] then r:SetFontObject(name)
    else PG.warn("xml: region template " .. name .. " not found") end
  end
  if at.mixin then applyMixins(r, at.mixin, at.name or at.parentKey) end
  if isFont then
    if at.font then r:SetFontObject(at.font) end
    if at.text then r:SetText(textAttr(at.text)) end
    if at.justifyH then r:SetJustifyH(at.justifyH) end
    if at.justifyV then r:SetJustifyV(at.justifyV) end
    if at.maxLines then r:SetMaxLines(tonumber(at.maxLines)) end
    if at.wordwrap then r:SetWordWrap(at.wordwrap == "true") end
  else
    if at.file then r:SetTexture(at.file) end
    if at.atlas then
      r:SetAtlas(at.atlas)
      if at.useAtlasSize == "true" then
        local info = C_Texture.GetAtlasInfo(at.atlas)
        if info and info.width then r:SetSize(info.width, info.height) end
      end
    end
    if at.alphaMode then r:SetBlendMode(at.alphaMode) end
  end
  if at.alpha then r:SetAlpha(tonumber(at.alpha)) end
  if at.hidden == "true" then r:Hide() elseif at.hidden == "false" then r:Show() end
  for _, k in ipairs(n.kids) do
    local t = k.tag
    if t == "Size" then
      local x, y = dims(k); if x then r:SetWidth(x) end; if y then r:SetHeight(y) end
    elseif t == "Anchors" then applyAnchors(r, k)
    elseif t == "Color" then
      if isFont then r:SetTextColor(color(k))
      elseif r._file or r._atlas then r:SetVertexColor(color(k))
      else r:SetColorTexture(color(k)) end
    elseif t == "TexCoords" then
      local a = k.attrs
      r:SetTexCoord(tonumber(a.left) or 0, tonumber(a.right) or 1, tonumber(a.top) or 0, tonumber(a.bottom) or 1)
    elseif t == "KeyValues" then keyValues(r, { kids = { k } })
    elseif t == "Shadow" or t == "Gradient" or t == "Animations" or t == "FontHeight" then -- look only
    else PG.warn("xml: unsupported <" .. t .. "> in <" .. n.tag .. ">") end
  end
  if at.setAllPoints == "true" then r:SetAllPoints() end
end

local function placeRegion(frame, r, at)
  if at.parentKey then frame[at.parentKey] = r end
  if at.parentArray then
    frame[at.parentArray] = frame[at.parentArray] or {}
    table.insert(frame[at.parentArray], r)
  end
end

local function applyLayers(frame, node)
  for _, layers in ipairs(kids(node, "Layers")) do
    for _, layer in ipairs(kids(layers, "Layer")) do
      local level, sub = layer.attrs.level or "ARTWORK", tonumber(layer.attrs.textureSubLevel)
      for _, n in ipairs(layer.kids) do
        local at = n.attrs
        local name = expandName(at.name, frame)
        local r
        if n.tag == "Texture" or n.tag == "MaskTexture" then r = frame:CreateTexture(name, level, nil, sub)
        elseif n.tag == "FontString" then r = frame:CreateFontString(name, level)
        elseif n.tag == "Line" then r = frame:CreateLine(name, level, nil, sub)
        else PG.warn("xml: unsupported <" .. n.tag .. "> in Layer") end
        if r then
          placeRegion(frame, r, at)
          regionSpec(r, n, n.tag == "FontString")
        end
      end
    end
  end
end

-- Button art and fonts: <NormalTexture>, <ButtonText>, <NormalFont style=...>, ...
local BUTTON_TEX = { NormalTexture = "SetNormalTexture", PushedTexture = "SetPushedTexture", DisabledTexture = "SetDisabledTexture",
  HighlightTexture = "SetHighlightTexture", CheckedTexture = "SetCheckedTexture", DisabledCheckedTexture = "SetDisabledCheckedTexture",
  ThumbTexture = "SetThumbTexture", BarTexture = "SetStatusBarTexture" }
local BUTTON_TEX_GET = { NormalTexture = "GetNormalTexture", PushedTexture = "GetPushedTexture", DisabledTexture = "GetDisabledTexture",
  HighlightTexture = "GetHighlightTexture", CheckedTexture = "GetCheckedTexture", DisabledCheckedTexture = "GetDisabledCheckedTexture",
  ThumbTexture = "GetThumbTexture", BarTexture = "GetStatusBarTexture" }
local FONT_SET = { NormalFont = "SetNormalFontObject", HighlightFont = "SetHighlightFontObject", DisabledFont = "SetDisabledFontObject" }

local function buttonTexture(frame, n)
  local at = n.attrs
  frame[BUTTON_TEX[n.tag]](frame, at.file, n.tag == "HighlightTexture" and at.alphaMode or nil)
  local t = frame[BUTTON_TEX_GET[n.tag]](frame)
  if not t then return end
  if kid(n, "Anchors") or kid(n, "Size") then t:ClearAllPoints() end
  local copy = { tag = n.tag, kids = n.kids, attrs = {} }
  for k, v in pairs(at) do if k ~= "file" then copy.attrs[k] = v end end
  regionSpec(t, copy, false)
  if not t._points[1] then t:SetAllPoints() end
  placeRegion(frame, t, at)
end

local function buttonText(frame, n)
  local fs = frame:CreateFontString(expandName(n.attrs.name, frame), "OVERLAY", frame._nfont or "GameFontNormal")
  frame:SetFontString(fs)
  regionSpec(fs, n, true)
  if not fs._points[1] then fs:SetPoint("CENTER") end
  placeRegion(frame, fs, n.attrs)
end

-- ## frames
local applyAttrs, applyBody, animations

-- Attributes that come first: mixins, KeyValues, parentKey (so a child's OnLoad finds its parent's keys).
local function applyPre(frame, node, what)
  local at = node.attrs
  if at.mixin then applyMixins(frame, at.mixin, what) end
  if at.secureMixin then applyMixins(frame, at.secureMixin, what) end
  keyValues(frame, node)
end

applyAttrs = function(frame, node)
  local at = node.attrs
  if at.parentKey and frame._parent then frame._parent[at.parentKey] = frame end
  if at.parentArray and frame._parent then
    local p = frame._parent
    p[at.parentArray] = p[at.parentArray] or {}
    table.insert(p[at.parentArray], frame)
  end
  if at.hidden == "true" then frame._shown = false elseif at.hidden == "false" then frame._shown = true end
  if at.alpha then frame:SetAlpha(tonumber(at.alpha)) end
  if at.id then frame:SetID(tonumber(at.id)) end
  if at.frameStrata then frame:SetFrameStrata(at.frameStrata) end
  if at.useParentLevel == "true" and frame._parent then frame._level = frame._parent._level or 0 end
  if at.frameLevel then frame:SetFrameLevel(tonumber(at.frameLevel)) end
  if at.enableMouse == "true" then frame:EnableMouse(true) elseif at.enableMouse == "false" then frame:EnableMouse(false) end
  if at.movable == "true" then frame:SetMovable(true) end
  if at.toplevel == "true" then frame._toplevel = true end
  if at.scale then frame:SetScale(tonumber(at.scale)) end
  if frame._cname == "EditBox" then
    if at.autoFocus then frame:SetAutoFocus(at.autoFocus == "true") end
    if at.letters then frame:SetMaxLetters(tonumber(at.letters)) end
    if at.numeric then frame:SetNumeric(at.numeric == "true") end
    if at.multiLine then frame:SetMultiLine(at.multiLine == "true") end
  end
  if at.registerForClicks and frame.RegisterForClicks then frame:RegisterForClicks(unpack(split(at.registerForClicks))) end
  if at.motionScriptsWhileDisabled == "true" then frame._motionDisabled = true end
end

-- <Animations>: groups (parentKey, looping, setToFinalAlpha, scripts) of timed animations (childKey/target, order,
-- duration, delays, alpha ends); wow/blizzui.lua's AnimationGroup.
local ANIM_TAGS = { Alpha = true, Rotation = true, Translation = true, Scale = true, Animation = true, LineScale = true,
  LineTranslation = true, Path = true, FlipBook = true, TextureCoordTranslation = true, VertexColor = true }
animations = function(frame, node)
  for _, gn in ipairs(kids(node, "AnimationGroup")) do
    local ga = gn.attrs
    local g = frame:CreateAnimationGroup(expandName(ga.name, frame))
    if ga.parentKey then frame[ga.parentKey] = g end
    if ga.looping then g:SetLooping(ga.looping) end
    if ga.setToFinalAlpha == "true" then g:SetToFinalAlpha(true) end
    if ga.mixin then applyMixins(g, ga.mixin, ga.parentKey) end
    for _, an in ipairs(gn.kids) do
      local aa = an.attrs
      if ANIM_TAGS[an.tag] then
        local a = g:CreateAnimation(an.tag, expandName(aa.name, frame))
        if aa.parentKey then g[aa.parentKey] = a end
        if aa.childKey then a:SetChildKey(aa.childKey) end
        if aa.targetKey then a:SetChildKey(aa.targetKey:gsub("^%$parent%.", "")) end
        if aa.target then a:SetTarget(_G[expandName(aa.target, frame)]) end
        a:SetOrder(tonumber(aa.order) or 1)
        a:SetDuration(tonumber(aa.duration) or 0)
        a:SetStartDelay(tonumber(aa.startDelay) or 0)
        a:SetEndDelay(tonumber(aa.endDelay) or 0)
        if aa.fromAlpha then a:SetFromAlpha(tonumber(aa.fromAlpha)) end
        if aa.toAlpha then a:SetToAlpha(tonumber(aa.toAlpha)) end
        for _, sc in ipairs(kids(an, "Scripts")) do
          for _, h in ipairs(sc.kids) do local fn = scriptFn(h); if fn then a:SetScript(h.tag, fn) end end
        end
      elseif an.tag == "Scripts" then
        for _, h in ipairs(an.kids) do local fn = scriptFn(h); if fn then g:SetScript(h.tag, fn) end end
      elseif an.tag ~= "KeyValues" then
        PG.warn("xml: unsupported <" .. an.tag .. "> in <AnimationGroup>")
      end
    end
    keyValues(g, gn)
  end
end

applyBody = function(frame, node)
  local at = node.attrs
  applyAttrs(frame, node)
  applyLayers(frame, node)
  for _, n in ipairs(node.kids) do
    local t = n.tag
    if t == "Size" then
      local x, y = dims(n); if x then frame:SetWidth(x) end; if y then frame:SetHeight(y) end
    elseif t == "Anchors" then applyAnchors(frame, n)
    elseif t == "Frames" then
      for _, c in ipairs(n.kids) do
        if FRAME_TAGS[c.tag] then PG.xml.createFrame(c.tag, c.attrs.name, frame, c.attrs.inherits, c)
        else PG.warn("xml: unsupported <" .. c.tag .. "> in Frames") end
      end
    elseif BUTTON_TEX[t] then buttonTexture(frame, n)
    elseif t == "ButtonText" then buttonText(frame, n)
    elseif FONT_SET[t] then if frame[FONT_SET[t]] then frame[FONT_SET[t]](frame, n.attrs.style) end
    elseif t == "FontString" and frame._cname == "EditBox" then
      for _, name in ipairs(split(n.attrs.inherits)) do if _G[name] then frame:SetFontObject(name) end end
      if n.attrs.justifyH and frame._fs then frame._fs:SetJustifyH(n.attrs.justifyH) end
    elseif t == "TextInsets" then
      local a = n.attrs
      frame:SetTextInsets(tonumber(a.left) or 0, tonumber(a.right) or 0, tonumber(a.top) or 0, tonumber(a.bottom) or 0)
    elseif t == "Animations" then if frame.CreateAnimationGroup then animations(frame, n) end
    elseif t == "HitRectInsets" or t == "Attributes" or t == "ResizeBounds" or t == "PushedTextOffset"
      or t == "Layers" or t == "KeyValues" or t == "Scripts" or t == "NormalColor" or t == "HighlightColor" or t == "DisabledColor" then
    else
      PG.warn("xml: unsupported <" .. t .. "> in <" .. node.tag .. ">")
    end
  end
  if at.text and frame.SetText then frame:SetText(textAttr(at.text)) end
  if at.setAllPoints == "true" then frame:SetAllPoints() end
  for _, sc in ipairs(kids(node, "Scripts")) do
    for _, h in ipairs(sc.kids) do
      local fn = scriptFn(h)
      if fn then setScript(frame, h.tag, fn, h.attrs.inherit) end
    end
  end
end

-- PG.templates entry of a virtual XML frame.
local function xmlTemplate(node)
  local at = node.attrs
  return {
    inherits = #split(at.inherits) > 0 and split(at.inherits) or nil,
    ftype = node.tag,
    node = node,
    pre = function(f) applyPre(f, node, at.name) end,
    apply = function(f) applyBody(f, node) end,
  }
end

-- Creates a frame from its XML node (nil for CreateFrame): templates and node applied, then OnLoad and OnShow.
local depth = 0
function PG.xml.createFrame(tag, name, parent, inherits, node, id)
  if type(parent) == "string" then parent = _G[parent] end
  parent = parent or UIParent
  local list = split(inherits)
  for _, t in ipairs(list) do
    if not PG.templates[t] then
      PG.warn("missing template: " .. t)
      error("CreateFrame: Couldn't find inherited node \"" .. t .. "\"", 3)
    end
  end
  depth = depth + 1
  local f = PG.newFrame(tag, expandName(name, parent), parent)
  if id then f._id = id end
  local ok, err = pcall(PG.applyTemplates, f, list, node and {
    pre = function(o) applyPre(o, node, name or node.attrs.parentKey) end,
    apply = function(o) applyBody(o, node) end,
  })
  depth = depth - 1
  if not ok then error(err, 0) end
  if depth == 0 then flushAnchors() end
  PG.finishFrame(f)
  PG.touchLayout()
  return f
end

-- File paths an XML file names in <Script file=...> and <Include file=...>, in order (relative to the XML file).
function PG.xml.includes(src)
  local out = {}
  local function walk(node)
    for _, n in ipairs(node.kids) do
      if n.tag == "Ui" then walk(n)
      elseif (n.tag == "Script" or n.tag == "Include") and n.attrs.file then out[#out + 1] = n.attrs.file end
    end
  end
  walk(PG.xml.parse(src))
  return out
end

-- Register every named template (virtual) in the tree; create non-virtual named frames now; run Script and Include
-- files (and inline Script code) where they stand, as the client does.
function PG.xml.load(src, path)
  local root = PG.xml.parse(src)
  -- handlers compile when a frame is made, often long after this file: they keep its name for error messages
  local function stamp(n) n.file = path; for _, k in ipairs(n.kids) do stamp(k) end end
  stamp(root)
  local dir = (path or ""):match("^(.*/)") or ""
  local prevFile = PG.xml.file
  PG.xml.file = path
  local function walk(node)
    for _, n in ipairs(node.kids) do
      local at = n.attrs
      if n.tag == "Ui" then walk(n)
      elseif FRAME_TAGS[n.tag] then
        if at.virtual == "true" then
          if at.name then PG.templates[at.name] = xmlTemplate(n) end
        else
          PG.safecall(PG.xml.createFrame, n.tag, at.name, at.parent and _G[at.parent] or UIParent, at.inherits, n)
        end
      elseif n.tag == "Texture" or n.tag == "FontString" then
        if at.virtual == "true" and at.name then PG.xml.regionTemplates[at.name] = n
        else PG.warn("xml: unsupported top-level <" .. n.tag .. "> in " .. tostring(path)) end
      elseif n.tag == "Font" and at.name then
        local f = CreateFont(at.name)
        if at.inherits and _G[at.inherits] then f:SetFontObject(_G[at.inherits]) end
        local c = kid(n, "Color"); if c then f:SetTextColor(color(c)) end
      elseif (n.tag == "Script" or n.tag == "Include") and at.file then
        PG.runAddonFile(PG.joinPath(dir, at.file))
      elseif n.tag == "Script" and textOf(n):match("%S") then
        local ctx = PG.loading
        local fn, err = PG.loadstring(textOf(n), "@" .. tostring(path))
        if not fn then PG.reportError({ msg = err, tb = "" }) else PG.safecall(fn, ctx and ctx.name, ctx and ctx.ns) end
      elseif n.tag ~= "#root" then
        PG.warn("xml: unsupported top-level <" .. n.tag .. "> in " .. tostring(path))
      end
    end
  end
  walk(root)
  PG.xml.file = prevFile
end

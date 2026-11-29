-- Tiny XML reader for the subset of Blizzard UI XML the addon uses: virtual
-- templates (mixin, inherits, parentKey, hidden, Size, Anchors, Scripts, KeyValues,
-- Layers with Texture/FontString, child Frames). Everything else warns once.
local PG = PG
PG.xml = {}

local function parseAttrs(s)
  local a = {}
  for k, v in s:gmatch('([%w_:%.%-]+)%s*=%s*"([^"]*)"') do a[k] = v end
  for k, v in s:gmatch("([%w_:%.%-]+)%s*=%s*'([^']*)'") do a[k] = v end
  return a
end

function PG.xml.parse(src)
  local root = { tag = "#root", attrs = {}, kids = {}, text = "" }
  local stack, cur, pos = { root }, root, 1
  while true do
    local a = src:find("<", pos, true)
    if not a then break end
    cur.text = cur.text .. src:sub(pos, a - 1)
    if src:sub(a, a + 3) == "<!--" then
      local _, e = src:find("-->", a, true); pos = (e or #src) + 1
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
        local node = { tag = tag, attrs = parseAttrs(rest or ""), kids = {}, text = "" }
        cur.kids[#cur.kids + 1] = node
        if not selfClose then stack[#stack + 1] = node; cur = node end
      end
    end
  end
  return root
end

local FRAME_TAGS = { Frame = true, Button = true, EditBox = true, ScrollFrame = true, CheckButton = true,
  Slider = true, StatusBar = true, GameTooltip = true, EventFrame = true, DropdownButton = true, MessageFrame = true }

local function kid(node, tag) for _, k in ipairs(node.kids) do if k.tag == tag then return k end end end
local function kids(node, tag) local out = {} for _, k in ipairs(node.kids) do if k.tag == tag then out[#out + 1] = k end end return out end

local function dims(node)
  local d = kid(node, "AbsDimension")
  local at = d and d.attrs or node.attrs
  return tonumber(at.x), tonumber(at.y)
end

local function resolveRel(obj, name)
  if not name then return nil end
  if name == "$parent" then return obj._parent end
  local key = name:match("^%$parent%.(.+)$")
  if key then return obj._parent and obj._parent[key] end
  return _G[name]
end

local function applyAnchors(obj, node)
  for _, a in ipairs(kids(node, "Anchor")) do
    local at = a.attrs
    local ox, oy = tonumber(at.x), tonumber(at.y)
    local off = kid(a, "Offset")
    if off then ox, oy = dims(off) end
    local rel = resolveRel(obj, at.relativeTo)
    if at.relativeKey then
      local k = at.relativeKey:match("^%$parent%.(.+)$")
      rel = k and obj._parent and obj._parent[k] or obj._parent
    end
    obj:SetPoint(at.point, rel, at.relativePoint or at.point, ox or 0, oy or 0)
  end
end

local function convert(v, t)
  if t == "number" then return tonumber(v) end
  if t == "boolean" then return v == "true" end
  if t == "global" then return _G[v] end
  return v
end

local function scriptFn(node)
  local a = node.attrs
  if a.method then
    local m = a.method
    return function(self, ...) local f = self[m]; if f then return f(self, ...) end end
  elseif a["function"] then
    local g = a["function"]
    return function(...) local f = _G[g]; if f then return f(...) end end
  elseif node.text:match("%S") then
    local fn, err = PG.loadstring("local self, arg1, arg2, arg3 = ... \n" .. node.text, "=xml-script")
    if not fn then PG.warn("xml script error: " .. tostring(err)); return nil end
    return function(...) return fn(...) end
  end
end

local applySpec
local function applyRegion(frame, n)
  local at = n.attrs
  local r
  if n.tag == "Texture" then r = frame:CreateTexture(at.name, nil, nil, tonumber(at.textureSubLevel))
  elseif n.tag == "FontString" then r = frame:CreateFontString(at.name, nil, at.inherits)
  else r = frame:CreateLine(at.name) end
  return r
end
local function applyLayers(frame, node)
  for _, layers in ipairs(kids(node, "Layers")) do
    for _, layer in ipairs(kids(layers, "Layer")) do
      for _, n in ipairs(layer.kids) do
        if n.tag == "Texture" or n.tag == "FontString" or n.tag == "Line" then
          local at = n.attrs
          local r = applyRegion(frame, n)
          r._layer = layer.attrs.level or "ARTWORK"
          if at.parentKey then frame[at.parentKey] = r end
          if at.file then r:SetTexture(at.file) end
          if at.atlas then r:SetAtlas(at.atlas) end
          if at.text and r.SetText then r:SetText(at.text) end
          if at.justifyH and r.SetJustifyH then r:SetJustifyH(at.justifyH) end
          if at.hidden == "true" then r:Hide() end
          local sz = kid(n, "Size"); if sz then local x, y = dims(sz); r:SetSize(x, y) end
          local c = kid(n, "Color"); if c and r.SetColorTexture and n.tag == "Texture" then r:SetColorTexture(tonumber(c.attrs.r) or 1, tonumber(c.attrs.g) or 1, tonumber(c.attrs.b) or 1, tonumber(c.attrs.a) or 1) end
          local an = kid(n, "Anchors"); if an then applyAnchors(r, an) end
          if at.setAllPoints == "true" then r:SetAllPoints() end
        else
          PG.warn("xml: unsupported <" .. n.tag .. "> in Layer")
        end
      end
    end
  end
end

applySpec = function(frame, node, tplName)
  local at = node.attrs
  if at.parentKey and frame._parent then frame._parent[at.parentKey] = frame end
  if at.hidden == "true" then frame._shown = false end
  if at.alpha then frame:SetAlpha(tonumber(at.alpha)) end
  if at.mixin then
    for m in at.mixin:gmatch("[^,%s]+") do
      if _G[m] then Mixin(frame, _G[m]) else PG.warn("xml: mixin '" .. m .. "' not defined when " .. tostring(tplName or at.name) .. " was created") end
    end
  end
  for _, n in ipairs(node.kids) do
    local t = n.tag
    if t == "Size" then
      local x, y = dims(n); if x then frame:SetWidth(x) end; if y then frame:SetHeight(y) end
    elseif t == "Anchors" then applyAnchors(frame, n)
    elseif t == "KeyValues" then
      for _, kv in ipairs(kids(n, "KeyValue")) do frame[kv.attrs.key] = convert(kv.attrs.value, kv.attrs.type) end
    elseif t == "Layers" then -- handled once after the loop
    elseif t == "Frames" then
      for _, c in ipairs(n.kids) do
        if FRAME_TAGS[c.tag] then
          local child = CreateFrame(c.tag, c.attrs.name, frame, c.attrs.inherits)
          applySpec(child, c)
        else PG.warn("xml: unsupported <" .. c.tag .. "> in Frames") end
      end
    elseif t == "Scripts" or t == "Attributes" or t == "Animations" then -- scripts are collected by the template
    else
      PG.warn("xml: unsupported <" .. t .. ">")
    end
  end
  applyLayers(frame, node)
  if at.setAllPoints == "true" then frame:SetAllPoints() end
  if at.enableMouse == "true" then frame:EnableMouse(true) end
  for _, sc in ipairs(kids(node, "Scripts")) do
    for _, h in ipairs(sc.kids) do
      if h.tag ~= "OnLoad" then
        local fn = scriptFn(h)
        if fn then frame:SetScript(h.tag, fn) end
      end
    end
  end
end

-- Register every named template (virtual) in the tree; create non-virtual named frames now.
function PG.xml.load(src, path)
  local root = PG.xml.parse(src)
  local function walk(node)
    for _, n in ipairs(node.kids) do
      if n.tag == "Ui" then walk(n)
      elseif FRAME_TAGS[n.tag] then
        local at = n.attrs
        local inh = {}
        for t in (at.inherits or ""):gmatch("[^,%s]+") do inh[#inh + 1] = t end
        local onload
        for _, sc in ipairs(kids(n, "Scripts")) do
          local h = kid(sc, "OnLoad"); if h then onload = scriptFn(h) end
        end
        if at.virtual == "true" then
          PG.templates[at.name] = {
            inherits = #inh > 0 and inh or nil,
            apply = function(f) applySpec(f, n, at.name) end,
            onload = onload and function(f) PG.safecall(onload, f) end or nil,
          }
        else
          local f = CreateFrame(n.tag, at.name, UIParent, at.inherits)
          applySpec(f, n)
          if onload then PG.safecall(onload, f) end
        end
      elseif n.tag == "Script" or n.tag == "Include" then
        PG.warn("xml: <" .. n.tag .. " file=...> not followed (" .. tostring(n.attrs.file) .. ")")
      elseif n.tag ~= "#root" then
        PG.warn("xml: unsupported top-level <" .. n.tag .. "> in " .. tostring(path))
      end
    end
  end
  walk(root)
end

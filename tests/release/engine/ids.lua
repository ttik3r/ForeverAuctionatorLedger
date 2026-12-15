-- What the engine needs to read the mock's frames like a player sees them: plain text, a control's label, a stable
-- identity for a widget (its path of named ancestors, as tests/layout_scan.lua builds it) and the controls on screen.
local Ids = {}

function Ids.plain(s)
  if type(s) ~= "string" then return "" end
  return (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h", ""):gsub("|h", "")
    :gsub("|T.-|t", ""):gsub("|A.-|a", ""):gsub("[%c]+", " "):gsub("^%s+", ""):gsub("%s+$", ""))
end

function Ids.under(f, anc)
  while f do
    if f == anc then return true end
    f = f._parent
  end
  return false
end

-- The direct child of `root` that f hangs under (f itself when it is one), or nil when f is not under root.
function Ids.surface(f, root)
  while f and f._parent ~= root do f = f._parent end
  return f
end

-- Is `top` a surface drawn over `other` (a popover, menu or dialog): a different direct child of the window that
-- takes the mouse and sits at a higher frame level? Controls it hides are covered by design, not overlapped.
function Ids.overlays(top, other)
  if not top or not other or top == other or not top._mouse then return false end
  return (top:GetFrameLevel() or 0) > (other:GetFrameLevel() or 0)
end

local STRATA = { BACKGROUND = 1, LOW = 2, MEDIUM = 3, HIGH = 4, DIALOG = 5, FULLSCREEN = 6, FULLSCREEN_DIALOG = 7, TOOLTIP = 8 }

-- Is control `top` drawn in a higher strata than `other`, under a frame that sets it and takes the mouse: a popover
-- hung under a control of the page (the item name suggestions under an edit box) rather than a child of the window?
-- The WoW client draws a higher strata over a lower one whatever their frames' parents, so it covers by design.
function Ids.overlaysByStrata(top, other)
  if not top or not other then return false end
  if (STRATA[top:GetFrameStrata()] or 0) <= (STRATA[other:GetFrameStrata()] or 0) then return false end
  local f = top
  while f and not rawget(f, "_strata") do f = f._parent end
  return f ~= nil and f._mouse == true
end

function Ids.effectiveAlpha(f)
  local a = 1
  while f do a = a * (f._alpha or 1); f = f._parent end
  return a
end

-- The text a control shows: its button text, an edit box's text or placeholder, a check button's label.
function Ids.text(f)
  if not f then return "" end
  local fs = rawget(f, "_fs")
  if fs and rawget(fs, "_text") then return Ids.plain(fs._text) end
  if f._cname == "EditBox" then
    local t = rawget(f, "_text")
    if t and t ~= "" then return Ids.plain(t) end
    local ph = rawget(f, "placeholder")
    if ph and rawget(ph, "_text") then return Ids.plain(ph._text) end
  end
  for _, key in ipairs({ "text", "Text", "label", "txt", "name" }) do
    local r = rawget(f, key)
    if type(r) == "table" and rawget(r, "_ctype") == "FontString" and rawget(r, "_text") then return Ids.plain(r._text) end
  end
  return ""
end

local function fieldName(parent, f)
  local best
  for k, v in pairs(parent) do
    if v == f and type(k) == "string" and k:sub(1, 1) ~= "_" and (not best or k < best) then best = k end
  end
  return best
end
local function ownName(f, parent)
  if f._name then return f._name end
  local cells = rawget(parent, "cells")
  if type(cells) == "table" then
    for i, cell in ipairs(cells) do if type(cell) == "table" and cell.frame == f then return "cell" .. i end end
  end
  return fieldName(parent, f)
end

-- A widget's step in its path: the field its parent keeps it under or its frame name, else its type and place among
-- its shown siblings of that type ("Button3"; hidden ones left out, so a rebuilt page in the old one's place keeps
-- the ids).
local function segment(f)
  local parent = f._parent
  if not parent then return f._name or "screen" end
  local name = ownName(f, parent)
  if name then return name end
  local siblings = (f._children and parent._children or parent._regions) or {}
  local kind, n = f._cname or f._ctype, 0
  for _, other in ipairs(siblings) do
    if (other._cname or other._ctype) == kind and (other._shown ~= false or other == f) then n = n + 1 end
    if f == other then break end
  end
  return (kind or "?") .. n
end

-- "AHLedgerWindow/view/Frame2/Button3": each ancestor's step (segment above) from the top frame down, UIParent left
-- out. Unique among the shown widgets, and stable from one run to the next on the same data.
function Ids.path(f, memo)
  memo = memo or {}
  if memo[f] then return memo[f] end
  local parent = f._parent
  local id
  if not parent or parent == UIParent then
    id = segment(f)
  else
    id = Ids.path(parent, memo) .. "/" .. segment(f)
  end
  memo[f] = id
  return id
end

-- A short human label: type, path tail and text.
function Ids.label(f)
  if not f then return "nothing" end
  local text = Ids.text(f)
  local p = Ids.path(f)
  local tail = p:match("([^/]+/[^/]+)$") or p
  return (f._cname or f._ctype or "?") .. " " .. tail .. (text ~= "" and (" '" .. text:sub(1, 40) .. "'") or "")
end

-- Is f a control a player can click: a mouse-enabled frame that does something on a click.
function Ids.clickable(f)
  if not f._mouse then return false end
  local c = f._cname
  if c == "Button" or c == "CheckButton" or c == "DropdownButton" then return f._enabled ~= false end
  if c == "EditBox" then return true end
  local s = f._scripts
  return s and (s.OnMouseUp or s.OnMouseDown or s.OnClick) and true or false
end

-- Visible controls under any of `roots` (all of UIParent when nil), top-most first, each { f, x, y, id }: x, y the
-- point a click would use (the visible part's centre, inside clip rects). `exclude` frames and their children are
-- left out. A control under another mouse-enabled frame at its click point (a dialog over a list, a popover over a
-- row) is left out too, or with `all` kept and marked `covered` (the frame on top).
function Ids.controls(PG, roots, exclude, filter, all)
  local out, memo, mice = {}, {}, {}
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    local ok = Ids.clickable(f) and (not filter or filter(f))
    if ok and roots then
      ok = false
      for _, r in ipairs(roots) do if Ids.under(f, r) then ok = true; break end end
    end
    if ok and exclude then
      for _, x in ipairs(exclude) do if x and Ids.under(f, x) then ok = false; break end end
    end
    local l, b, w, h
    if f._mouse then l, b, w, h = f:GetRect() end
    if ok and Ids.effectiveAlpha(f) > 0.05 and l and w > 1 and h > 1 then
      local r, t = l + w, b + h
      if e.clip then
        l, b = math.max(l, e.clip[1]), math.max(b, e.clip[2])
        r, t = math.min(r, e.clip[1] + e.clip[3]), math.min(t, e.clip[2] + e.clip[4])
      end
      if r - l > 1 and t - b > 1 then
        local x, y = (l + r) / 2, (b + t) / 2
        local covered
        for _, m in ipairs(mice) do
          if x >= m[2] and x <= m[4] and y >= m[3] and y <= m[5] and not Ids.under(m[1], f) then covered = m[1]; break end
        end
        if all or not covered then
          out[#out + 1] = { f = f, x = x, y = y, id = Ids.path(f, memo), covered = covered, l = l, b = b, r = r, t = t }
        end
      end
      l, b, w, h = f:GetRect()
    end
    if l and w > 0 and h > 0 then
      local r, t = l + w, b + h
      if e.clip then
        l, b = math.max(l, e.clip[1]), math.max(b, e.clip[2])
        r, t = math.min(r, e.clip[1] + e.clip[3]), math.min(t, e.clip[2] + e.clip[4])
      end
      if r > l and t > b then mice[#mice + 1] = { f, l, b, r, t } end
    end
  end
  return out
end

-- The id with list positions taken out of its last two steps, so the rows of one list (and the buttons in each row)
-- group together: "list/Frame#/del" for "list/Frame12/del".
function Ids.shape(id)
  local head, tail = id:match("^(.*/)([^/]+/[^/]+)$")
  if not head then return (id:gsub("%d+", "#")) end
  return head .. tail:gsub("%d+", "#")
end

return Ids

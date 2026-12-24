-- Mouse and keyboard input: hit-testing, hover/click/drag/wheel dispatch, edit box typing.
local PG = PG
local rect = PG.rect

local function inside(r, x, y) return x >= r[1] and x <= r[1] + r[3] and y >= r[2] and y <= r[2] + r[4] end

-- The part of rect a inside rect b; one that contains no point when they do not overlap (a frame scrolled out of its
-- scroll frame takes no click, not even on the edge it shares with it).
local function intersect(a, b)
  if not a then return b end
  local l, bt = math.max(a[1], b[1]), math.max(a[2], b[2])
  local r, t = math.min(a[1] + a[3], b[1] + b[3]), math.min(a[2] + a[4], b[2] + b[4])
  if r <= l or t <= bt then return { l, bt, -1, -1 } end
  return { l, bt, r - l, t - bt }
end

-- Visible frames, top-most first.
function PG.frameOrder()
  local list = {}
  local function walk(f, inh, clip)
    if not f._shown then return end
    local strata = f._strata or inh
    if f._clip then
      local l, b, w, h = rect(f)
      if not l then return end
      clip = intersect(clip, { l, b, w, h })
    end
    list[#list + 1] = { f = f, sk = PG.STRATA[strata] or 3, lv = f._level or 0, clip = clip }
    for _, c in ipairs(f._children) do walk(c, strata, clip) end
  end
  walk(UIParent, "MEDIUM", nil)
  table.sort(list, function(a, b)
    if a.sk ~= b.sk then return a.sk > b.sk end
    if a.lv ~= b.lv then return a.lv > b.lv end
    return a.f._seq > b.f._seq
  end)
  return list
end

function PG.hit(x, y)
  for _, e in ipairs(PG.frameOrder()) do
    local f = e.f
    if f._mouse then
      local l, b, w, h = rect(f)
      if l and inside({ l, b, w, h }, x, y) and (not e.clip or inside(e.clip, x, y)) then return f end
    end
  end
end

local function isDesc(f, anc)
  while f do if f == anc then return true end; f = f._parent end
  return false
end

function PG.updateHover()
  local t = PG.hit(PG.mx or -1, PG.my or -1)
  if t ~= PG.hover then
    local old = PG.hover
    PG.hover = t
    if old then PG.fire(old, "OnLeave", false) end
    if t then PG.fire(t, "OnEnter", true) end
    PG.touch()
  end
  PG.hoverVer = PG.version
end
function PG.refreshHover() if PG.hoverVer ~= PG.version then PG.updateHover() end end

function PG.mouseMove(sx, sy)
  PG.mx, PG.my = sx, PG.SH - sy
  local mv = PG.moving
  if mv then
    local f = mv.f
    f:ClearAllPoints()
    f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", PG.mx - mv.ox, PG.my - mv.oy)
  end
  local sz = PG.sizing
  if sz then
    local f = sz.f
    local minW, minH, maxW, maxH = f:GetResizeBounds()
    local w = math.max(minW, sz.w + PG.mx - sz.mx)
    local h = math.max(minH, sz.h - (PG.my - sz.my))
    if maxW and maxW > 0 then w = math.min(w, maxW) end
    if maxH and maxH > 0 then h = math.min(h, maxH) end
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", sz.l, sz.top)
    f:SetSize(w, h)
  end
  if PG.captured and PG.captured._pgDrag then PG.captured:_pgDrag(PG.mx, PG.my) end
  local d = PG.down
  if d and d.f and not d.dragging and d.f._drag and (math.abs(PG.mx - d.x) > 4 or math.abs(PG.my - d.y) > 4) then
    for _, b in ipairs(d.f._drag) do
      if b == d.btn then d.dragging = true; PG.fire(d.f, "OnDragStart", d.btn) end
    end
  end
  PG.updateHover()
end

function PG.mouseDown(sx, sy, button)
  PG.mouseMove(sx, sy)
  local bname = button == 2 and "RightButton" or "LeftButton"
  PG.fireEvent("GLOBAL_MOUSE_DOWN", bname)
  local t = PG.hover
  local swallow
  if PG.menu and PG.menu:IsShown() and not (t and isDesc(t, PG.menu)) then
    swallow = (t == PG.menuOwner)
    PG.closeMenu()
  end
  -- A click on anything but the focused box takes the focus away, unless PG.focusStaysOnButton is set: the client leaves the
  -- keyboard in the open edit box when a button is clicked (a shift-click on an item links it into that box).
  if PG.focus and t ~= PG.focus and not (PG.focusStaysOnButton and t and t._cname == "Button") then PG.focus:ClearFocus() end
  if t and t._cname == "EditBox" then t:SetFocus() end
  PG.down = { f = (not swallow) and t or nil, btn = bname, x = PG.mx, y = PG.my }
  if t and not swallow then
    PG.pressed = t
    PG.fire(t, "OnMouseDown", bname)
    if t._pgMouseDown then t:_pgMouseDown(PG.mx, PG.my); PG.captured = t end
  end
  PG.touch()
end

function PG.mouseUp(sx, sy, button)
  PG.mouseMove(sx, sy)
  local bname = button == 2 and "RightButton" or "LeftButton"
  PG.lastButton = bname -- GetMouseButtonClicked (wow/framexml.lua) during the OnClick below
  local d = PG.down
  PG.down, PG.captured, PG.pressed = nil, nil, nil
  PG.touch()
  if d and d.dragging then PG.fire(d.f, "OnDragStop"); PG.moving, PG.sizing = nil, nil; return end
  local t = PG.hover
  if not t then return end
  PG.fire(t, "OnMouseUp", bname)
  if d and d.f == t and (t._cname == "Button" or t._cname == "DropdownButton") and t._enabled ~= false and t._clicks[bname .. "Up"] then
    if t._isCheck then t._checked = not t._checked end
    if t._click then t:_click(bname, false) else PG.fire(t, "OnClick", bname, false) end
  end
end

function PG.wheel(sx, sy, delta)
  PG.mouseMove(sx, sy)
  local t = PG.hover
  while t do
    if t._onWheel then t:_onWheel(delta); return end
    if t._sb then t._sb:_onWheel(delta); return end
    if t._wheel and t._scripts.OnMouseWheel then PG.fire(t, "OnMouseWheel", delta); return end
    t = t._parent
  end
end

function PG.closeSpecialWindows()
  local closed = false
  for i = #UISpecialFrames, 1, -1 do
    local f = _G[UISpecialFrames[i]]
    if f and f:IsShown() then f:Hide(); closed = true end
  end
  return closed
end

function PG.char(ch) if PG.focus then PG.focus:_char(ch) end; PG.touch() end
function PG.key(name)
  if PG.focus then PG.focus:_key(name)
  elseif name == "Escape" then
    if PG.menu and PG.menu:IsShown() then PG.closeMenu() else PG.closeSpecialWindows() end
  end
  PG.touch()
end

-- ## test helpers: click through the real hit-test path
function PG.clickAt(wx, wy, button)
  local sx, sy = wx, PG.SH - wy
  PG.mouseDown(sx, sy, button or 1)
  PG.mouseUp(sx, sy, button or 1)
  PG.tick(0)
end
function PG.centerOf(f) local x, y = f:GetCenter(); return x, y end
-- Returns the frame that actually got the mouse at f's centre.
function PG.clickFrame(f, button)
  PG.tick(0)
  local x, y = f:GetCenter()
  assert(x, "frame has no rect")
  PG.mouseMove(x, PG.SH - y)
  local got = PG.hover
  PG.clickAt(x, y, button)
  return got
end

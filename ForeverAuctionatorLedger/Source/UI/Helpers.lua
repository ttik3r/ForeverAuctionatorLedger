-- The Helpers tab (FAL-490), between Crates and Bags in both modes: a switch at the top picks a helper, Pop out opens
-- that helper in its own floating window with the same content. Helpers follow the main window's range
-- (UI.Range) and character filter (UI.state.char); they have no period control of their own.
--
-- A helper is a def in UI.Helpers.LIST (another file adds its own with UI.Helpers.Register, loaded after this one):
--   { key, label, make = function(parent) return { frame, helpSpec, action, Refresh = function(self) end,
--     Layout = function(self) end } end, on = function() return <its modules are on> end }
-- The tab and each window call make() for their own instance; the host sizes the instance's frame and calls Layout
-- when that size changes, and Refresh when what it shows may have changed. On the tab's switch row, while the helper
-- is picked: the (?) shows helpSpec (a Tip:Help spec), and action ({ label, click, tip = function(tip) end }, optional)
-- is a button left of it. The windows have neither. The tab shows while the Helpers module is on (A.Modules: its
-- page), a helper while its on() is true too.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C

local H = { LIST = {
  { key = "disenchanting", label = L["Disenchanting"],
    make = function(parent) return UI.CreateDisenchantingHelper(parent) end,
    on = function() return A.Modules.On("disenchant") end },
} }
UI.Helpers = H

function H.Register(def) H.LIST[#H.LIST + 1] = def end

function H.Get(key)
  for _, d in ipairs(H.LIST) do if d.key == key then return d end end
end

-- The helpers that can show now: the Helpers module on and the helper's own modules on.
function H.Shown()
  local out = {}
  if not A.Modules.On("helpers") then return out end
  for _, d in ipairs(H.LIST) do if d.on() then out[#out + 1] = d end end
  return out
end

-- An instance of def in host (a frame that fills its space): its frame fills host and is laid out again with it.
local function instance(def, host)
  local inst = def.make(host)
  inst.frame:SetAllPoints(host)
  host:HookScript("OnSizeChanged", function() inst:Layout() end)
  inst:Layout()
  return inst
end

-- ## The tab ------------------------------------------------------------------------------------------------------

function UI.CreateHelpersPage(parent)
  local f = CreateFrame("Frame", nil, parent)
  local page = { frame = f, instances = {}, hosts = {}, switch = {} }

  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(S.Compact("barH"))
  local pop = S.FitWidth(S.Button(bar, L["Pop out"], 80, "compact", function()
    if page.key then UI.OpenHelperWindow(page.key) end
  end), 80)
  pop:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, 0)
  pop:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Title(L["Pop out"]):Line(L["Open this helper in its own window. It follows the range and character picked here."], nil, true):Show() end
  end)
  pop:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.popButton = pop
  -- (?): the picked helper's help, left of Pop out on the switch row
  local help = S.FitWidth(S.Button(bar, "(?)", 26, "compact", function() end), 26)
  help:SetPoint("RIGHT", pop, "LEFT", -6, 0)
  help:HookScript("OnEnter", function(self)
    local inst = page.key and page.instances[page.key]
    local tip = inst and inst.helpSpec and S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Help(inst.helpSpec):Show() end
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.helpButton = help
  page.actions = {}
  -- The picked helper's action button, left of the (?): one per helper, made the first time it is picked.
  local function actionButton(key, a)
    local b = page.actions[key]
    if b then return b end
    b = S.FitWidth(S.Button(bar, a.label, 80, "compact", a.click), 80)
    b:SetPoint("RIGHT", help, "LEFT", -6, 0)
    if a.tip then
      b:HookScript("OnEnter", function(self)
        local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
        if tip then a.tip(tip); tip:Show() end
      end)
      b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    page.actions[key] = b
    return b
  end

  local body = CreateFrame("Frame", nil, f)
  body:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -2 * S.Compact("gap"))
  body:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  local empty = S.Empty(f, body)
  empty:SetText(L["No helper is on."], L["Each helper needs its module: turn them on in Settings > Modules."])
  empty:SetShown(false)
  page.empty = empty

  local function switchButton(def)
    local b = page.switch[def.key]
    if b then return b end
    b = S.FitWidth(S.Button(bar, def.label, 80, "compact", function() page:Pick(def.key) end), 80)
    page.switch[def.key] = b
    return b
  end

  function page:Instance(def)
    local inst = self.instances[def.key]
    if inst then return inst end
    local host = CreateFrame("Frame", nil, body)
    host:SetAllPoints(body)
    self.hosts[def.key] = host
    inst = instance(def, host)
    self.instances[def.key] = inst
    return inst
  end

  function page:Pick(key)
    UI.Settings().helpersTab = key
    self:Refresh()
  end

  function page:Refresh()
    local shown = H.Shown()
    local want, pick = UI.Settings().helpersTab, nil
    for _, d in ipairs(shown) do if d.key == want then pick = d end end
    pick = pick or shown[1]
    local prev
    for _, d in ipairs(H.LIST) do
      local on = false
      for _, s in ipairs(shown) do on = on or s == d end
      local b = page.switch[d.key]
      if on then
        b = switchButton(d)
        b:ClearAllPoints()
        if prev then b:SetPoint("LEFT", prev, "RIGHT", 6, 0) else b:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, 0) end
        b:SetSelected(d == pick)
        b:Show()
        prev = b
      elseif b then
        b:Hide()
      end
    end
    self.key = pick and pick.key or nil
    pop:SetShown(pick ~= nil)
    help:SetShown(pick ~= nil)
    empty:SetShown(pick == nil)
    for key, host in pairs(self.hosts) do host:SetShown(pick ~= nil and key == pick.key) end
    for _, b in pairs(self.actions) do b:Hide() end
    if pick then
      local inst = self:Instance(pick)
      self.hosts[pick.key]:Show()
      if inst.action then actionButton(pick.key, inst.action):Show() end
      inst:Refresh()
    end
  end

  return page
end

-- ## The floating windows -----------------------------------------------------------------------------------------
-- One per helper (UI.MailPanel style), movable and resizable, Escape closes it (a named frame,
-- AHLedgerHelper_<key>). The title is the helper's name, the dim line under it the range and character it shows.
-- Its place and size are kept in settings.helperWin[key].

local DEFAULT_W, DEFAULT_H, MIN_W, MIN_H = 620, 420, 480, 320
local TOP, PAD = 44, 8
local wins = {}

local function saved(key)
  local all = UI.Settings().helperWin
  return type(all) == "table" and type(all[key]) == "table" and all[key] or nil
end

local function save(f)
  local s = UI.Settings()
  s.helperWin = type(s.helperWin) == "table" and s.helperWin or {}
  local point, _, relPoint, x, y = f:GetPoint(1)
  s.helperWin[f.key] = { point = point, relPoint = relPoint, x = x, y = y,
    w = math.floor(f:GetWidth() + 0.5), h = math.floor(f:GetHeight() + 0.5) }
end

local function place(f)
  local p = saved(f.key)
  f:SetSize(math.max(MIN_W, p and tonumber(p.w) or DEFAULT_W), math.max(MIN_H, p and tonumber(p.h) or DEFAULT_H))
  f:ClearAllPoints()
  if p and p.point then f:SetPoint(p.point, UIParent, p.relPoint or p.point, p.x or 0, p.y or 0)
  else f:SetPoint("CENTER", UIParent, "CENTER", 0, 40) end
end

local function infoText() -- the range as the main window's range menu names it, then the character
  local range, name = UI.Range(), nil
  for _, r in ipairs(A.Market.RANGES) do if r.key == range then name = r.full or r.label end end
  return (name or UI.RANGE_NAME[range] or tostring(range)) .. "  ·  " .. (UI.state.char or L["All characters"])
end

local function refresh(f)
  f.info:SetText(infoText())
  f.inst:Refresh()
end

local function grip(f)
  local g = CreateFrame("Button", nil, f)
  g:SetSize(14, 14)
  g:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -3, 3)
  g:SetFrameLevel(f:GetFrameLevel() + 50)
  g.dots = {}
  for col = 0, 2 do
    for row = 0, 2 do
      if col + row >= 2 then
        local dot = g:CreateTexture(nil, "OVERLAY")
        dot:SetSize(2, 2)
        dot:SetPoint("BOTTOMRIGHT", g, "BOTTOMRIGHT", -2 - (2 - col) * 4, 2 + (2 - row) * 4)
        S.SetColor(dot, C.label, 0.8)
        g.dots[#g.dots + 1] = dot
      end
    end
  end
  local function tint(c, a) for _, dot in ipairs(g.dots) do S.SetColor(dot, c, a) end end
  g:SetScript("OnEnter", function() tint(C.gold, 1) end)
  g:SetScript("OnLeave", function() tint(C.label, 0.8) end)
  g:RegisterForDrag("LeftButton")
  g:SetScript("OnDragStart", function() f:StartSizing("BOTTOMRIGHT") end)
  g:SetScript("OnDragStop", function() f:StopMovingOrSizing(); save(f) end)
  return g
end

local function build(def)
  local name = "AHLedgerHelper_" .. def.key
  local f = UI.MailPanel(def.label, TOP, name)
  f.key = def.key
  f:SetMovable(true)
  f:EnableMouse(true)
  f:SetClampedToScreen(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", function(self) self:StartMoving() end)
  f:SetScript("OnDragStop", function(self) self:StopMovingOrSizing(); save(self) end)
  f:SetResizable(true)
  if f.SetResizeBounds then f:SetResizeBounds(MIN_W, MIN_H) elseif f.SetMinResize then f:SetMinResize(MIN_W, MIN_H) end
  f.info = S.Text(f, S.FONT_SMALL, "LEFT", C.dim)
  f.info:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -28)
  f.info:SetPoint("RIGHT", f, "RIGHT", -12, 0)
  f.info:SetWordWrap(false)
  local inset = f.Inset or f
  local host = CreateFrame("Frame", nil, f)
  host:SetPoint("TOPLEFT", inset, "TOPLEFT", PAD, -PAD)
  host:SetPoint("BOTTOMRIGHT", inset, "BOTTOMRIGHT", -PAD, PAD + 8) -- clear of the resize grip
  f.inst = instance(def, host)
  f.grip = grip(f)
  f:SetScript("OnShow", function(self) refresh(self) end)
  f:Hide()
  S.EscapeCloses(name)
  wins[def.key] = f
  return f
end

-- The helper by key, or nil after a line in chat that says why it cannot open (unknown, or a module off).
local function usable(key)
  local def = H.Get(key)
  if not def then
    local keys = {}
    for _, d in ipairs(H.LIST) do keys[#keys + 1] = d.key end
    A.Print(L["No helper called %s. Helpers: %s"]:format(tostring(key), table.concat(keys, ", ")))
    return nil
  end
  if not A.Modules.On("helpers") then A.Modules.Tell("helpers"); return nil end
  if not def.on() then A.Print(L["The %s helper is off: turn its module on in Settings > Modules."]:format(def.label)); return nil end
  return def
end

function UI.OpenHelperWindow(key)
  local def = usable(key)
  if not def then return false end
  local f = wins[key] or build(def)
  f:SetFrameStrata("DIALOG")
  f:SetScale(A.Settings.Scale(UI.Settings()))
  if not f:IsShown() then place(f) end
  f:Show()
  f:Raise()
  return true
end

function UI.CloseHelperWindow(key)
  local f = wins[key]
  if f then f:Hide() end
end

function UI.ToggleHelperWindow(key)
  local f = wins[key]
  if f and f:IsShown() then f:Hide(); return false end
  return UI.OpenHelperWindow(key)
end

-- The window of a helper (nil before it was first opened); for tests.
function UI.HelperWindow(key) return wins[key] end

-- Key bindings (Bindings.xml): toggle a helper's window.
function AHLedger_ToggleHelper(key) UI.ToggleHelperWindow(key) end

-- A shown window refreshes as the Ledger window does: at once for a range or character pick (UI.ChangedNow), else at
-- most every UI.DATA_REFRESH seconds.
local seenNow, pending = UI.nowStamp, false
local function refreshShown()
  for _, f in pairs(wins) do if f:IsShown() then refresh(f) end end
end
A.OnReady(function()
  A.Data.Subscribe(function()
    local now = seenNow ~= UI.nowStamp
    seenNow = UI.nowStamp
    if now or (UI.DATA_REFRESH or 0) <= 0 or not (C_Timer and C_Timer.After) then refreshShown(); return end
    if pending then return end
    pending = true
    C_Timer.After(UI.DATA_REFRESH, function() pending = false; refreshShown() end)
  end)
end)
-- A helper whose module goes off closes its window.
A.Modules.Subscribe(function()
  for key, f in pairs(wins) do
    local def = H.Get(key)
    if f:IsShown() and not (A.Modules.On("helpers") and def and def.on()) then f:Hide() end
  end
end)

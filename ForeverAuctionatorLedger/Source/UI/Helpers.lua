-- The Services tab (FAL-490, flat in FAL-541), between Crates and Bags in both modes: one row of pages (Overview, one per
-- service the picked character offers, Disenchanting), drawn by the Services helper; Pop out opens the picked page in
-- its own floating window with the same content. Helpers follow the main window's range (UI.Range) and character filter
-- (UI.state.char); they have no period control of their own.
--
-- A helper is a def in UI.Helpers.LIST (another file adds its own with UI.Helpers.Register, loaded after this one):
--   { key, label, make = function(parent) return { frame, helpSpec, action, Refresh = function(self) end,
--     Layout = function(self) end } end, on = function() return <its modules are on> end }
-- The tab hosts the "services" helper; "disenchanting" is also a page of it and has a window of its own (key binding,
-- /fal services disenchanting). Each window calls make() for its own instance; the host sizes the instance's frame and
-- calls Layout when that size changes, and Refresh when what it shows may have changed. On the tab's top row the (?)
-- shows the instance's helpSpec (a Tip:Help spec) and action ({ label, click, tip = function(tip) end }, optional) is a
-- button left of it; the instance calls onPage when they change with its page. The windows have neither. The tab shows
-- while the Services module is on (A.Modules: its page).
local A = FAL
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
  local page = { frame = f, instances = {}, hosts = {} }

  -- The tab is the Services helper alone. Its one row of pages (Overview ... Disenchanting) is drawn by the helper itself
  -- along the top; the buttons that act on the picked page sit at the right end of that same row, in the order (?),
  -- the page's action (Disenchant helper) or the chat icon of the Trade message window (a page that posts; the helper builds
  -- it, this row places it), Pop out. The helper keeps its row clear of them (inst:SetBarInset), and when the
  -- page tabs no longer fit beside them it falls back to its dropdown of pages.
  local bar = f
  local function popKey() -- the window of the picked page: Disenchanting has its own, every other page opens in Services
    local inst = page.instances.services
    return inst and inst.page == "disenchanting" and "disenchanting" or "services", inst and inst.page
  end
  local pop = S.FitWidth(S.Button(bar, L["Pop out"], 80, "compact", function()
    local key, pg = popKey()
    UI.OpenHelperWindow(key, pg)
  end), 80)
  pop:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  pop:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Title(L["Pop out"]):Line(L["Open this page in its own window. It follows the range and character picked here."], "white", true):Show() end
  end)
  pop:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.popButton = pop
  -- (?): the picked page's help, left of Pop out
  local help = S.FitWidth(S.Button(bar, "(?)", 26, "compact", function() end), 26)
  help:SetPoint("RIGHT", pop, "LEFT", -6, 0) -- moved left of the action when the page has one (syncAction)
  help:HookScript("OnEnter", function(self)
    local inst = page.instances.services
    local tip = inst and inst.helpSpec and S.Tip(self, "ANCHOR_BOTTOMLEFT")
    if tip then tip:Help(inst.helpSpec):Show() end
  end)
  help:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.helpButton = help
  -- The picked page's action button (Disenchanting: the Disenchant helper), between the (?) and Pop out.
  local act
  local function msgButton()
    local inst = page.instances.services
    local m = inst and inst.msgButton
    return m and m:IsShown() and m or nil
  end
  -- Keeps the helper's row of pages clear of the buttons: from the left edge of the leftmost one.
  local function inset()
    local inst = page.instances.services
    if not (inst and inst.SetBarInset) then return end
    local w = pop:GetWidth()
    if help:IsShown() then w = w + 6 + help:GetWidth() end
    if act and act:IsShown() then w = w + 6 + act:GetWidth() end
    local m = msgButton()
    if m then w = w + 6 + m:GetWidth() end
    inst:SetBarInset(w + 6)
  end
  -- The buttons from the right: Pop out, then the action or the chat icon (a page has one of them), then the (?).
  local function place()
    local right = pop
    if act and act:IsShown() then
      act:ClearAllPoints(); act:SetPoint("RIGHT", pop, "LEFT", -6, 0)
      right = act
    end
    local m = msgButton()
    if m then
      m:ClearAllPoints(); m:SetPoint("RIGHT", right, "LEFT", -6, 0)
      right = m
    end
    help:ClearAllPoints(); help:SetPoint("RIGHT", right, "LEFT", -6, 0)
    inset()
  end
  local function syncAction(a)
    if not a then
      if act then act:Hide() end
      place()
      return
    end
    if not act then
      act = S.FitWidth(S.Button(bar, a.label, 80, "compact", a.click), 80)
      act:SetPoint("RIGHT", pop, "LEFT", -6, 0)
      act:HookScript("OnEnter", function(self)
        local tip = S.Tip(self, "ANCHOR_BOTTOMLEFT")
        if tip and page.action and page.action.tip then page.action.tip(tip); tip:Show() end
      end)
      act:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      page.actionButton = act
    end
    page.action = a
    act:Show()
    place()
  end

  local body = CreateFrame("Frame", nil, f)
  body:SetAllPoints(f) -- the helper's own row of pages runs along the top of it

  function page:Instance(def)
    local inst = self.instances[def.key]
    if inst then return inst end
    local host = CreateFrame("Frame", nil, body)
    host:SetAllPoints(body)
    self.hosts[def.key] = host
    inst = instance(def, host)
    inst.msgDocked = true -- the row below places the helper's chat icon (place)
    inst.onPage = function() syncAction(inst.action) end
    self.instances[def.key] = inst
    return inst
  end

  function page:Refresh()
    local def = H.Get("services")
    local on = A.Modules.On("helpers") and def and def.on()
    for key, host in pairs(self.hosts) do host:SetShown(on and key == def.key) end
    pop:SetShown(on)
    help:SetShown(on)
    if not on then syncAction(nil); return end
    local inst = self:Instance(def)
    self.hosts[def.key]:Show()
    inst:Refresh()
    syncAction(inst.action)
  end

  return page
end

-- ## The floating windows -----------------------------------------------------------------------------------------
-- One per helper (UI.MailPanel style), movable and resizable, Escape closes it (a named frame,
-- FALHelper_<key>). The title is the helper's name, the dim line under it the range and character it shows.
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

-- The resize grip of a movable window (bottom-right corner dots); onDone(f) runs when a resize ends (it saves the size).
function UI.ResizeGrip(f, onDone)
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
  g:SetScript("OnDragStop", function() f:StopMovingOrSizing(); onDone(f) end)
  return g
end

local function build(def)
  local name = "FALHelper_" .. def.key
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
  f.grip = UI.ResizeGrip(f, save)
  f:SetScript("OnShow", function(self) refresh(self) end)
  f:Hide()
  S.EscapeCloses(name)
  wins[def.key] = f
  return f
end

-- The helper by key, or nil (unknown, or after a line in chat that says its module is off).
local function usable(key)
  local def = H.Get(key)
  if not def then return nil end
  if not A.Modules.On("helpers") then A.Modules.Tell("helpers"); return nil end
  if not def.on() then A.Print(L["The %s window is off: turn it on in Settings."]:format(def.label)); return nil end
  return def
end

-- The window of a helper; page: a page of the Services window to show in it.
function UI.OpenHelperWindow(key, page)
  local def = usable(key)
  if not def then return false end
  local f = wins[key] or build(def)
  f:SetFrameStrata("DIALOG")
  f:SetScale(A.Settings.Scale(UI.Settings()))
  if not f:IsShown() then place(f) end
  f:Show()
  if page and f.inst.SetPage then f.inst:SetPage(page) end
  f:Raise()
  return true
end

function UI.CloseHelperWindow(key)
  local f = wins[key]
  if f then f:Hide() end
end

function UI.ToggleHelperWindow(key, page)
  local f = wins[key]
  if f and f:IsShown() then f:Hide(); return false end
  return UI.OpenHelperWindow(key, page)
end

-- The window of a helper (nil before it was first opened); for tests.
function UI.HelperWindow(key) return wins[key] end

-- Key bindings (Bindings.xml): toggle a helper's window.
function FAL_ToggleHelper(key) UI.ToggleHelperWindow(key) end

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

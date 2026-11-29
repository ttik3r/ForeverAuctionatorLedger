-- The in-addon settings panel: a skinned frame docked to the right edge of the standalone window
-- (or the Auction House frame in the AH tab), with collapsible sections in a scroll area and two
-- red buttons at the bottom. Every control writes straight to AHLEDGER_DB.settings and applies
-- live. Open/closed state is settings.settingsOpen, expanded sections settings.settingsSections.
-- The Blizzard Options page (UI/Options.lua) is only a small launcher.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local SE = A.Settings
local Q, IS, T, M = A.Query, A.ItemStats, A.Tooltip, A.Market

local PANEL_W, GAP = 300, 4
local CONTENT_W = 264 -- scroll area width inside the panel
local HEADER_H = 26

local panel, state
local function st() return A.DB.Get().settings end

-- ## Placement ------------------------------------------------------------------

-- Beside the dock frame when the panel fits on screen, else overlaid inside its right side.
local function place()
  if not (panel and panel.view) then return end
  local dock, host = panel.view.dock, panel.view.host
  panel:ClearAllPoints()
  local right = dock:GetRight()
  local fits = true
  if right and UIParent:GetRight() then
    local need = right * dock:GetEffectiveScale() + (GAP + PANEL_W) * host:GetEffectiveScale()
    fits = need <= UIParent:GetRight() * UIParent:GetEffectiveScale() + 0.5
  end
  panel:SetWidth(PANEL_W)
  if fits then
    panel:SetPoint("TOPLEFT", dock, "TOPRIGHT", GAP, 0)
    panel:SetPoint("BOTTOMLEFT", dock, "BOTTOMRIGHT", GAP, 0)
    panel.docked = true
  else
    panel:SetPoint("TOPRIGHT", dock, "TOPRIGHT", -8, -28)
    panel:SetPoint("BOTTOMRIGHT", dock, "BOTTOMRIGHT", -8, 30)
    panel.docked = false
  end
  panel:SetFrameLevel(host:GetFrameLevel() + 40)
end

function UI.RepositionSettings() if panel and panel:IsShown() then place() end end

-- ## Rows -----------------------------------------------------------------------

local refreshers
local function refreshAll()
  for _, f in ipairs(refreshers or {}) do pcall(f) end
end
local function reg(fn) refreshers[#refreshers + 1] = fn end

local Body = {}
Body.__index = Body
local function newBody(frame) return setmetatable({ f = frame, y = 0 }, Body) end

-- Wrapped text at the current row. Returns the font string; the row grows by its height.
function Body:text(str, font, x, w, color)
  local fs = S.Text(self.f, font or S.FONT, "LEFT", color)
  fs:SetWordWrap(true)
  fs:SetWidth(w or (CONTENT_W - x))
  fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", x, self.y)
  fs:SetText(str)
  return fs
end

function Body:note(str, color)
  local fs = self:text(str, S.FONT_SMALL, 2, CONTENT_W - 4, color or C.muted)
  self.y = self.y - (fs:GetStringHeight() + 6)
  return fs
end

function Body:check(label, get, set)
  local cb = CreateFrame("CheckButton", nil, self.f, "UICheckButtonTemplate")
  cb:SetSize(24, 24)
  cb:SetPoint("TOPLEFT", self.f, "TOPLEFT", -2, self.y)
  cb:SetHitRectInsets(0, -(CONTENT_W - 24), 0, 0)
  local fs = S.Text(self.f, S.FONT, "LEFT")
  fs:SetWordWrap(true)
  fs:SetWidth(CONTENT_W - 28)
  fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", 26, self.y - 5)
  fs:SetText(label)
  cb:SetScript("OnClick", function(self2) set(self2:GetChecked() and true or false); refreshAll() end)
  reg(function() cb:SetChecked(get() and true or false) end)
  self.y = self.y - math.max(26, fs:GetStringHeight() + 10)
  return cb
end

-- Label on the left, Blizzard dropdown on the right (stacked = label above a full-width dropdown).
function Body:dropdown(label, items, get, set, opts)
  opts = opts or {}
  local stacked = opts.stacked
  local ddw = stacked and CONTENT_W or (opts.width or 140)
  local lw = stacked and CONTENT_W or (CONTENT_W - ddw - 8)
  local fs = S.Text(self.f, S.FONT, "LEFT")
  fs:SetWordWrap(true)
  fs:SetWidth(lw)
  fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", 2, self.y - (stacked and 0 or 5))
  fs:SetText(label)
  local lh = fs:GetStringHeight()
  if stacked then self.y = self.y - lh - 3 end
  local dd = UI.CreateDropdown(self.f, { width = ddw, items = function() return items end, get = get,
    set = function(v) set(v); refreshAll() end })
  dd.frame:SetPoint("TOPRIGHT", self.f, "TOPRIGHT", 0, self.y)
  reg(dd.Update)
  self.y = self.y - (stacked and 30 or math.max(30, lh + 12))
  return dd
end

-- Small numeric field in the skin's input style.
local function field(parent, w)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, 22)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  S.SetColor(f.bg, C.field)
  f.edge = S.Border(f, C.fieldEdge)
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 6, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -6, 0)
  e:SetFontObject(S.Fonts.base)
  e:SetAutoFocus(false)
  e:SetNumeric(true)
  e:SetMaxLetters(4)
  f.edit = e
  return f
end

function Body:number(label, get, set)
  local fs = S.Text(self.f, S.FONT, "LEFT")
  fs:SetWordWrap(true)
  fs:SetWidth(CONTENT_W - 72)
  fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", 2, self.y - 4)
  fs:SetText(label)
  local box = field(self.f, 60)
  box:SetPoint("TOPRIGHT", self.f, "TOPRIGHT", 0, self.y)
  local eb = box.edit
  local function commit(e)
    local n = tonumber(e:GetText())
    if n then set(n) end
    refreshAll()
  end
  eb:SetScript("OnEnterPressed", function(e) commit(e); e:ClearFocus() end)
  eb:SetScript("OnEditFocusLost", commit)
  eb:SetScript("OnEscapePressed", function(e) e:ClearFocus() end)
  eb:HookScript("OnEditFocusGained", function() box.edge.SetColor(C.gold) end)
  eb:HookScript("OnEditFocusLost", function() box.edge.SetColor(C.fieldEdge) end)
  reg(function() if not eb:HasFocus() then eb:SetText(tostring(get())) end end)
  self.y = self.y - math.max(28, fs:GetStringHeight() + 10)
end

-- Row of equal chips; one is selected. options = { {key=, label=}, ... }. With a label the chips sit
-- on the right (labelled) or across the full width (stacked).
function Body:segments(label, options, get, set, opts)
  opts = opts or {}
  local n, gap = #options, opts.gap or 3
  local fs
  local x0, w = 0, CONTENT_W
  if label and opts.stacked ~= false and not opts.inline then
    fs = S.Text(self.f, S.FONT, "LEFT")
    fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", 2, self.y)
    fs:SetText(label)
    self.y = self.y - 20
  elseif label then
    fs = S.Text(self.f, opts.labelFont or S.FONT, "LEFT")
    fs:SetWordWrap(true)
    fs:SetWidth(opts.labelWidth)
    fs:SetPoint("TOPLEFT", self.f, "TOPLEFT", 2, self.y - 5)
    fs:SetText(label)
    x0 = opts.labelWidth + 6
    w = CONTENT_W - x0
  end
  local bw = math.floor((w - gap * (n - 1)) / n)
  local btns = {}
  for i, o in ipairs(options) do
    local b = S.Button(self.f, o.label, bw, 22, function() set(o.key); refreshAll() end)
    b:SetPoint("TOPLEFT", self.f, "TOPLEFT", x0 + (i - 1) * (bw + gap), self.y)
    if opts.buttonFont and b.fs then b.fs:SetFontObject(opts.buttonFont) end
    btns[o.key] = b
  end
  reg(function()
    local cur = get()
    for key, b in pairs(btns) do b:SetSelected(key == cur) end
  end)
  local h = 22
  if fs and (opts.inline) then h = math.max(26, fs:GetStringHeight() + 10) end
  self.y = self.y - h - 6
end

function Body:button(label, onClick)
  local b = S.Button(self.f, label, CONTENT_W, 24, onClick)
  b:SetPoint("TOPLEFT", self.f, "TOPLEFT", 0, self.y)
  self.y = self.y - 30
  return b
end

function Body:gap(n) self.y = self.y - n end

-- ## Sections -------------------------------------------------------------------

local function buildSections(add)
  -- Display ---------------------------------------------------------------------
  add("display", function(b)
    local skins = {}
    for _, k in ipairs(A.DB.SKIN_KEYS) do skins[#skins + 1] = { value = k, text = UI.Themes[k].label } end
    b:dropdown("Skin", skins, function() return st().skin or A.DB.DEFAULT_SKIN end, function(v)
      st().skin = v
      if S.locked and S.theme.name ~= v then StaticPopup_Show("AHLEDGER_RELOAD_SKIN") end
    end)
    local scales = {}
    for _, c in ipairs(SE.SCALES) do scales[#scales + 1] = { value = c, text = string.format("%d%%", math.floor(c * 100 + 0.5)) } end
    b:dropdown("Scale", scales, function() return SE.Scale(st()) end, function(v)
      SE.SetScale(st(), v)
      UI.ApplyScale()
    end)
    local sizes = {}
    for _, t in ipairs(SE.TEXT_SIZES) do sizes[#sizes + 1] = { key = t.key, label = t.label } end
    b:segments("Text size", sizes, function() return SE.TextSize(st()).key end, function(key)
      SE.SetTextSize(st(), key)
      S.ApplyTextSize(SE.TextOffset(st()))
      UI.RebuildSettings()
      A.Data.Changed()
    end)
  end)

  -- General ---------------------------------------------------------------------
  add("general", function(b)
    local pages = {}
    for _, t in ipairs(UI.PAGES) do pages[#pages + 1] = { value = t.key, text = t.label } end
    b:dropdown("Opens on", pages, function() return st().defaultTab or "desk" end, function(v) st().defaultTab = v end)
    local ranges = {}
    for _, r in ipairs(M.RANGES) do ranges[#ranges + 1] = { value = r.key, text = r.label } end
    b:dropdown("Time range", ranges, UI.Range, function(v) UI.SetRange(v); A.Data.Changed() end)
    local margins = {}
    for _, m in ipairs(A.Deals.MARGINS) do margins[#margins + 1] = { value = m, text = string.format("%.0f%%", m * 100) } end
    b:dropdown("Flip margin", margins, function() return A.Deals.Margin(st()) end,
      function(v) st().flipMargin = v; A.Data.Changed() end)
    b:check("Minimap button",
      function() return not (st().minimap and st().minimap.hide) end,
      function(v) st().minimap = st().minimap or {}; st().minimap.hide = not v; UI.UpdateMinimap() end)
    b:check("Ledger tab in the Auction House (needs /reload)",
      function() return st().showTab ~= false end, function(v) st().showTab = v end)
  end)

  -- Tooltips --------------------------------------------------------------------
  add("tooltips", function(b)
    local function tipSet(fn) return function(v) fn(T.Config(), v); IS.Invalidate() end end
    b:check("Show Ledger lines on item tooltips", function() return T.Config().enabled end,
      tipSet(function(cfg, v) cfg.enabled = v end))
    b:dropdown("Show the Ledger block", {
      { value = "shift", text = "Only while holding Shift" },
      { value = "always", text = "Always" },
    }, function() return T.Config().show end, tipSet(function(cfg, v) cfg.show = v end), { stacked = true })
    local periods = {}
    for _, p in ipairs(IS.PERIODS) do periods[#periods + 1] = { value = p.key, text = p.label } end
    b:dropdown("Period", periods, function() return T.Config().period end, tipSet(function(cfg, v) cfg.period = v end))
    b:number("Trend threshold (%)", function() return T.Config().trendThreshold end,
      tipSet(function(cfg, v) cfg.trendThreshold = v end))
    b:number("Low supply below (avg listed)", function() return T.Config().lowSupply end,
      tipSet(function(cfg, v) cfg.lowSupply = v end))
    b:check("Show \"Hold Shift for more\" hint", function() return T.Config().hint end,
      tipSet(function(cfg, v) cfg.hint = v end))
    b:gap(4)
    local lbl = S.Label(b.f, "Lines")
    lbl:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, b.y)
    b.y = b.y - 18
    local modes = {}
    for _, mode in ipairs(T.MODES) do modes[#modes + 1] = { key = mode, label = T.MODE_LABEL[mode] } end
    for _, line in ipairs(T.LINES) do
      b:segments(line.label, modes, function() return T.Config().lines[line.key] end, function(mode)
        T.Config().lines[line.key] = mode
        IS.Invalidate()
      end, { inline = true, labelWidth = 112, labelFont = S.FONT_SMALL, buttonFont = S.Fonts.small, gap = 2 })
    end
  end)

  -- Price recorder --------------------------------------------------------------
  add("recorder", function(b)
    b:check("Record prices after each Auctionator scan",
      function() return st().recordPrices ~= false end, function(v) st().recordPrices = v end)
    b:check("Record every Auctionator item",
      function() return st().recordAllPrices == true end, function(v) st().recordAllPrices = v end)
    b:note("Recording every item can add tens of thousands of entries to your saved variables and slow login.",
      C.orange)
    b:number("Days to keep price candles", function() return A.Prices.CandleDays() end, function(v)
      v = math.max(7, math.min(3650, v))
      st().candleDays = v
      A.Prices.Prune(A.DB.Get().candles or {}, M.DayOf(time()), v)
    end)
    local status = b:text("", S.FONT_SMALL, 2, CONTENT_W - 4, C.muted)
    reg(function()
      local p = A.Prices.Status()
      local s = string.format("%d items tracked, %d candles stored (%d items), %d passes.%s", p.tracked or 0,
        p.candles, p.items, p.passes or 0, A.Prices.registered and "" or " Auctionator hook not registered.")
      if p.lastT then
        s = s .. string.format(" Last pass %s, took %.2fs.", date("%Y-%m-%d %H:%M:%S", p.lastT), p.lastDuration or 0)
      else s = s .. " No pass yet this session (runs after an Auctionator scan)." end
      status:SetText(s)
    end)
    b.y = b.y - 56
  end)

  -- Characters ------------------------------------------------------------------
  add("characters", function(b, sec)
    b:note("Ticked characters are ignored in totals, lists and tooltips. Their records stay saved.")
    local MAX = 16
    local top = b.y
    local boxes = {}
    for i = 1, MAX do
      local cb = CreateFrame("CheckButton", nil, b.f, "UICheckButtonTemplate")
      cb:SetSize(24, 24)
      cb:SetPoint("TOPLEFT", b.f, "TOPLEFT", -2, top - (i - 1) * 24)
      cb:SetHitRectInsets(0, -(CONTENT_W - 24), 0, 0)
      cb.label = S.Text(b.f, S.FONT, "LEFT")
      cb.label:SetPoint("TOPLEFT", b.f, "TOPLEFT", 26, top - (i - 1) * 24 - 5)
      cb.label:SetWidth(CONTENT_W - 28)
      cb:SetScript("OnClick", function(self2)
        Q.SetIgnored(st(), self2.char, self2:GetChecked())
        A.Data.Changed()
      end)
      cb:Hide()
      boxes[i] = cb
    end
    local more = S.Text(b.f, S.FONT_SMALL, "LEFT", C.muted)
    more:SetWidth(CONTENT_W - 4)
    reg(function()
      local chars = Q.Chars(A.DB.Get())
      local shown = math.min(#chars, MAX)
      for i, cb in ipairs(boxes) do
        local ch = chars[i]
        cb:SetShown(ch ~= nil)
        cb.label:SetText(ch or "")
        cb.char = ch
        if ch then cb:SetChecked(Q.IsIgnored(ch)) end
      end
      more:ClearAllPoints()
      more:SetPoint("TOPLEFT", b.f, "TOPLEFT", 2, top - shown * 24 - 2)
      more:SetText(#chars > MAX and string.format("%d more characters not listed.", #chars - MAX)
        or (#chars == 0 and "No characters recorded yet." or ""))
      sec.setHeight(-top + shown * 24 + 22)
    end)
    b.y = top - 24 - 22
  end)

  -- Data ------------------------------------------------------------------------
  add("data", function(b)
    local counts = b:text("", S.FONT_SMALL, 2, CONTENT_W - 4, C.muted)
    reg(function()
      local db, np = A.DB.Get(), 0
      for _ in pairs(db.postings) do np = np + 1 end
      counts:SetText(string.format("%d postings, %d sales, %d purchases, %d failures", np, #db.sales,
        #db.purchases, #db.failures))
    end)
    b.y = b.y - 34
    local imp = b:button("Import Journalator history", function() A.JImport.Run() end)
    reg(function() imp:SetEnabled((A.JImport.Available()) and not A.JImport.running) end)
    b:note("Export CSV: use the menu button in the window's top bar.")
    b:button("Erase all records", function() StaticPopup_Show("AHLEDGER_ERASE_ALL") end)
  end)
end

-- ## Panel ----------------------------------------------------------------------

local function plusMinus(sec)
  local open = SE.SectionOpen(st(), sec.key)
  sec.icon:SetTexture(open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
end

local function relayout()
  local content = state.content
  local y = 0
  for _, sec in ipairs(state.sections) do
    sec.header:ClearAllPoints()
    sec.header:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y)
    y = y - HEADER_H
    if SE.SectionOpen(st(), sec.key) then
      sec.body:ClearAllPoints()
      sec.body:SetPoint("TOPLEFT", content, "TOPLEFT", 0, y - 4)
      sec.body:SetHeight(sec.height)
      sec.body:Show()
      y = y - sec.height - 10
    else
      sec.body:Hide()
      y = y - 4
    end
    plusMinus(sec)
  end
  content:SetHeight(-y + 8)
end

local function buildContent(f)
  refreshers = {}
  local scroll
  local ok, sf = pcall(CreateFrame, "ScrollFrame", nil, f, "UIPanelScrollFrameTemplate")
  if ok and sf then scroll = sf
  else
    scroll = CreateFrame("ScrollFrame", nil, f)
    scroll:EnableMouseWheel(true)
    scroll:SetScript("OnMouseWheel", function(self, d)
      self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange(), self:GetVerticalScroll() - d * 30)))
    end)
  end
  scroll:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -30)
  scroll:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -28, 50)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(CONTENT_W, 800)
  scroll:SetScrollChild(content)
  state = { scroll = scroll, content = content, sections = {} }

  local labels = {}
  for _, d in ipairs(SE.SECTIONS) do labels[d.key] = d.label end
  buildSections(function(key, build)
    local sec = { key = key }
    local h = CreateFrame("Button", nil, content)
    h:SetSize(CONTENT_W, HEADER_H)
    h.label = S.Text(h, S.FONT_NORMAL, "LEFT", C.gold)
    h.label:SetPoint("LEFT", h, "LEFT", 2, 0)
    h.label:SetText(labels[key])
    if S.theme.shadow then h.label:SetShadowOffset(1, -1); h.label:SetShadowColor(0, 0, 0, 1) end
    sec.icon = h:CreateTexture(nil, "ARTWORK")
    sec.icon:SetSize(18, 18)
    sec.icon:SetPoint("RIGHT", h, "RIGHT", -2, 0)
    local rule = S.Divider(h, C.gold, 0.28)
    rule:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 0, 1)
    rule:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", 0, 1)
    h:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = h:GetHighlightTexture()
    if hl then hl:SetVertexColor(1, 1, 1, 0.05) end
    h:SetScript("OnClick", function()
      SE.SetSectionOpen(st(), key, not SE.SectionOpen(st(), key))
      relayout()
      refreshAll()
    end)
    sec.header = h
    sec.body = CreateFrame("Frame", nil, content)
    sec.body:SetWidth(CONTENT_W)
    sec.setHeight = function(v) sec.height = v; if state.sections then relayout() end end
    local b = newBody(sec.body)
    build(b, sec)
    sec.height = -b.y + 4
    state.sections[#state.sections + 1] = sec
  end)
  relayout()
  return scroll
end

local function redButton(parent, text, w, onClick)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not (ok and b) then return S.Button(parent, text, w, 24, onClick) end
  b:SetSize(w, 24)
  b:SetText(text)
  b:SetScript("OnClick", function() onClick() end)
  return b
end

local function create()
  local f = S.Panel(UIParent)
  f:SetWidth(PANEL_W)
  f:EnableMouse(true)
  if S.theme.chrome.plaque then
    f.plaque = S.Plaque(f, 130)
    f.plaque:SetPoint("TOP", f, "TOP", 0, 10)
    f.plaque:SetText("Settings")
  else
    f.title = S.Label(f, "Settings")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 12, -10)
  end
  local okc, close = pcall(CreateFrame, "Button", nil, f, "UIPanelCloseButton")
  if not (okc and close) then close = S.Button(f, "x", 22, 22) end
  close:SetSize(24, 24)
  close:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
  close:SetScript("OnClick", function() UI.CloseSettings() end)
  f.close = close

  local rule = S.Divider(f, C.gold, 0.28)
  rule:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 44)
  rule:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 44)
  local half = math.floor((PANEL_W - 30) / 2)
  local reset = redButton(f, "Reset position", half, function() UI.ResetPosition() end)
  reset:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 12)
  local defaults = redButton(f, "Reset to defaults", half, function() StaticPopup_Show("AHLEDGER_RESET_DEFAULTS") end)
  defaults:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 12)
  f.resetPosition, f.resetDefaults = reset, defaults

  f.scroll = buildContent(f)
  f:SetScript("OnShow", refreshAll)
  A.Data.Subscribe(function() if panel and panel:IsVisible() then refreshAll() end end)
  f:Hide()
  return f
end

-- ## Public API -----------------------------------------------------------------

local function attach(view)
  if not panel then
    local ok, res = pcall(create)
    if not ok then UI.LogOnce("settings-panel", "could not build the settings panel: " .. tostring(res)); return end
    panel = res
    UI.settingsPanel = panel
  end
  panel:SetParent(view.host)
  panel.view = view
  place()
  panel:Show()
  refreshAll()
end

-- The view whose frame is on screen (window, else the Auction House tab), if any.
function UI.ActiveView()
  for _, v in ipairs(UI.views or {}) do
    if v.frame:IsVisible() then return v end
  end
end

-- Open the panel on `view` (default: the visible one; opens the window when none is).
function UI.ToggleSettings(view)
  local fresh = false
  if not view then
    view = UI.ActiveView()
    if not view then
      local w = UI.GetWindow()
      if not w then return end
      w:Show()
      view = w.view
      fresh = true
    end
  end
  if not view then return end
  local s = UI.Settings()
  if not fresh and s.settingsOpen and panel and panel:IsShown() and panel.view == view then
    UI.CloseSettings()
  else
    s.settingsOpen = true
    attach(view)
  end
end

function UI.CloseSettings()
  UI.Settings().settingsOpen = false
  if panel then panel:Hide() end
end

-- Called when a view is shown: show the panel there when it is meant to be open, else hide it.
function UI.SyncSettings(view)
  if UI.Settings().settingsOpen then attach(view)
  elseif panel and panel.view == view then panel:Hide() end
end

-- Rebuild the panel contents (after a text size change: row heights depend on the font).
function UI.RebuildSettings()
  if not (panel and state) then return end
  local keep = state.scroll:GetVerticalScroll()
  state.scroll:Hide()
  panel.scroll = buildContent(panel)
  refreshAll()
  panel.scroll:SetVerticalScroll(math.min(keep or 0, panel.scroll:GetVerticalScrollRange()))
end

-- Re-apply every setting that has a live effect (after Reset to defaults).
function UI.ApplyAll()
  local s = UI.Settings()
  S.ApplyTextSize(SE.TextOffset(s))
  UI.ApplyScale()
  UI.UpdateMinimap()
  UI.ResetPosition()
  if S.locked and S.theme.name ~= (s.skin or A.DB.DEFAULT_SKIN) then StaticPopup_Show("AHLEDGER_RELOAD_SKIN") end
  UI.RebuildSettings()
end

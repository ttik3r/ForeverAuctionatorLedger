-- The addon's own skin, drawn inside the Blizzard window chrome: near-black panels
-- with a 1 px muted-gold border, KPI tiles, type badges, flat nav tabs and chips,
-- sparklines, progress bars and item icons. Textures and font strings only; no
-- Blizzard templates, so the look is the same in the window and the AH tab.
local A = AHLedger
local UI = A.UI
local U = A.Util
local S = {}
UI.Skin = S

local WHITE = "Interface\\Buttons\\WHITE8X8"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local ICON = "Interface\\AddOns\\" .. A.name .. "\\Media\\Logo" -- round emblem on a dark disc
UI.LOGO = ICON
UI.COG = "Interface\\AddOns\\" .. A.name .. "\\Media\\Cog"

-- Colour tokens (S.C.gold, ...) come from the active theme (UI/Themes.lua). Applying a theme
-- copies the values into these same tables, so pages may capture S.C and its entries once.
S.THEMES = UI.Themes
S.C = {}
local C = S.C

function S.Apply(name)
  local th = UI.Themes.Get(name)
  S.theme = th
  for k, v in pairs(th.c) do
    local t = C[k]
    if not t then t = {}; C[k] = t end
    for i = 1, 4 do t[i] = v[i] end
  end
  -- optional tokens fall back to a base token
  for k, base in pairs({ side = "panel", sideBorder = "border", head = "text", accent = "blue" }) do
    if not th.c[k] then
      local t, v = C[k] or {}, th.c[base]
      C[k] = t
      for i = 1, 4 do t[i] = v[i] end
    end
  end
  return th
end

-- Theme for this session: settings.skin, read once when the first view is built. Later changes
-- apply after /reload (frames already built keep their look).
function S.Activate()
  if S.locked then return S.theme end
  S.locked = true
  local name = A.DB.ready and UI.Settings().skin or nil
  if A.DB.ready then S.ApplyTextSize(A.Settings.TextOffset(UI.Settings())) end
  return S.Apply(name)
end

S.Apply("stone")

-- Activity types: label and colour (Sold green, Bought blue, Posted gold, Expired grey, Cancelled orange).
S.KINDS = {
  sold = { label = "Sold", color = "green" },
  bought = { label = "Bought", color = "blue" },
  posted = { label = "Posted", color = "gold" },
  expired = { label = "Expired", color = "grey" },
  cancelled = { label = "Cancelled", color = "orange" },
}

-- The addon draws with its own font objects (copies of Blizzard's), so the text size can change live
-- (S.ApplyTextSize) without touching any Blizzard font. S.FONT* are the object names for
-- CreateFontString; S.Fonts holds the objects for SetFontObject and buttons.
local function fontName(name, fallback) return rawget(_G, name) and name or fallback end
local FONT_SPECS = {
  { key = "base", var = "FONT", name = "AHLedgerFont", base = "GameFontHighlight" },
  { key = "small", var = "FONT_SMALL", name = "AHLedgerFontSmall", base = "GameFontHighlightSmall" },
  { key = "label", var = "FONT_LABEL", name = "AHLedgerFontLabel", base = "GameFontNormalSmall" },
  { key = "big", var = "FONT_BIG", name = "AHLedgerFontBig", base = fontName("GameFontHighlightHuge", "GameFontHighlightLarge") },
  { key = "title", var = "FONT_TITLE", name = "AHLedgerFontTitle", base = "GameFontNormalLarge" },
  { key = "normal", var = "FONT_NORMAL", name = "AHLedgerFontNormal", base = "GameFontNormal" },
  { key = "disable", var = "FONT_DISABLE", name = "AHLedgerFontDisable", base = "GameFontDisable" },
  { key = "disableSmall", var = "FONT_DISABLE_SMALL", name = "AHLedgerFontDisableSmall", base = "GameFontDisableSmall" },
}
S.Fonts = {}
for _, spec in ipairs(FONT_SPECS) do
  local obj = CreateFont(spec.name)
  obj:CopyFontObject(spec.base)
  S.Fonts[spec.key] = obj
  S[spec.var] = spec.name
end

local textCallbacks = {}
-- fn() runs after the text size changes (for widgets sized from their text).
function S.OnTextSize(fn) textCallbacks[#textCallbacks + 1] = fn end

-- Every addon font = its Blizzard base plus `offset` points (live: font objects update their users).
function S.ApplyTextSize(offset)
  offset = offset or 0
  S.textOffset = offset
  for _, spec in ipairs(FONT_SPECS) do
    local obj, base = S.Fonts[spec.key], _G[spec.base]
    obj:CopyFontObject(base)
    if offset ~= 0 and base.GetFont then
      local path, size, flags = base:GetFont()
      if path and size then obj:SetFont(path, math.max(8, size + offset), flags or "") end
    end
  end
  for _, fn in ipairs(textCallbacks) do pcall(fn) end
end


local function setColor(tex, c, a) tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end
S.SetColor = setColor

function S.Hex(c)
  local function h(v) return math.floor(v * 255 + 0.5) end
  return string.format("ff%02x%02x%02x", h(c[1]), h(c[2]), h(c[3]))
end

-- Text wrapped in a skin colour name ("green", "muted", ...).
function S.Color(text, name) return "|c" .. S.Hex(C[name] or C.text) .. text .. "|r" end

function S.Money(v, name)
  local t = U.CoinsShort(v)
  return name and S.Color(t, name) or t
end

-- "+1g" green, "-1g" red, 0 muted.
function S.Signed(v)
  v = v or 0
  if v > 0 then return S.Color("+" .. U.CoinsShort(v), "green") end
  if v < 0 then return S.Color(U.CoinsShort(v), "red") end
  return S.Color("0", "muted")
end

function S.Pct(p, digits)
  if not p then return "" end
  return string.format("%s%." .. (digits or 1) .. "f%%", p > 0 and "+" or "", p)
end

-- ## Items ----------------------------------------------------------------------

function S.QualityColor(itemID, link)
  if itemID and C_Item and C_Item.GetItemQualityByID then
    local ok, q = pcall(C_Item.GetItemQualityByID, itemID)
    local c = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local hex = c and c.hex
    if hex then return hex:sub(1, 2) == "|c" and hex or ("|c" .. hex) end
  end
  return (link and link:match("^(|c%x%x%x%x%x%x%x%x)")) or "|cffffffff"
end

-- r, g, b of the item's quality when it is better than common; nil otherwise or when unknown.
function S.QualityRGB(x, name)
  local hex = S.QualityColor(type(x) == "number" and x or nil, type(x) == "string" and x or nil)
  if not hex or hex == "|cffffffff" or hex == "|cff9d9d9d" then return nil end
  local r, g, b = hex:match("|cff(%x%x)(%x%x)(%x%x)")
  if not r then return nil end
  return tonumber(r, 16) / 255, tonumber(g, 16) / 255, tonumber(b, 16) / 255
end

function S.ItemName(name, itemID, link)
  return S.QualityColor(itemID, link) .. (name or "?") .. "|r"
end

-- Icon texture for an item id or link; the question mark when unknown.
-- Mail-derived records carry only an item name: map names to ids from our postings
-- (recorded with item ids), rebuilt when the data changes.
local nameIDs
A.Data.Subscribe(function() nameIDs = nil end)
local function idForName(name)
  if not nameIDs then
    nameIDs = {}
    if A.DB.ready then
      for _, p in ipairs(A.Query.PostingList(A.DB.Get())) do
        local n = p.itemName or (p.link and U.NameFromLink(p.link))
        if n and p.itemID and not nameIDs[n] then nameIDs[n] = p.itemID end
      end
    end
  end
  return nameIDs[name]
end

local function iconOf(x)
  if not x or not C_Item then return nil end
  if C_Item.GetItemIconByID then
    local ok, icon = pcall(C_Item.GetItemIconByID, x)
    if ok and icon then return icon end
  end
  if type(x) == "string" and C_Item.GetItemInfoInstant then
    local ok, _, _, _, _, icon = pcall(C_Item.GetItemInfoInstant, x)
    if ok and icon then return icon end
  end
  return nil
end

-- Icon for an item id or link, else by name; the question mark when unknown.
function S.IconFor(x, name)
  return iconOf(x) or (name and (iconOf(idForName(name)) or iconOf(name))) or QUESTION
end

-- ## Frames ---------------------------------------------------------------------

-- Tiled Blizzard texture (theme.tex[key]) laid over a flat fill. The first path that loads wins;
-- SetTexture returns false for a missing file. Returns false (texture hidden) when there is none,
-- so the flat colour underneath is the fallback.
function S.Tile(tex, key)
  local spec = S.theme.tex and S.theme.tex[key]
  if spec then
    for _, path in ipairs(spec.paths) do
      local ok, res = pcall(tex.SetTexture, tex, path, "REPEAT", "REPEAT")
      if ok and res ~= false then
        tex:SetHorizTile(true)
        tex:SetVertTile(true)
        local t = spec.tint
        tex:SetVertexColor(t[1], t[2], t[3], t[4])
        tex:Show()
        return true
      end
    end
  end
  tex:Hide()
  return false
end

-- 1 px border from four textures. Returns { SetColor(c) }.
function S.Border(f, color, layer)
  local edges = {}
  local function edge(p1, p2, w, h)
    local t = f:CreateTexture(nil, layer or "BORDER", nil, 2)
    t:SetPoint(p1, f, p1, 0, 0)
    t:SetPoint(p2, f, p2, 0, 0)
    if w then t:SetWidth(w) end
    if h then t:SetHeight(h) end
    edges[#edges + 1] = t
  end
  edge("TOPLEFT", "TOPRIGHT", nil, 1)
  edge("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
  edge("TOPLEFT", "BOTTOMLEFT", 1)
  edge("TOPRIGHT", "BOTTOMRIGHT", 1)
  local b = {}
  function b.SetColor(c) for _, t in ipairs(edges) do setColor(t, c) end end
  b.SetColor(color or C.border)
  return b
end

-- Two-tone bevel, w px wide: `tl` on the top and left edges, `br` on the bottom and right.
-- Returns { SetColors(tl, br), SetColor(c) }.
function S.Bevel(f, tl, br, w, layer)
  w = w or 2
  local top, left, bottom, right
  local function edge(p1, x1, y1, p2, x2, y2, width, height)
    local t = f:CreateTexture(nil, layer or "BORDER", nil, 2)
    t:SetPoint(p1, f, p1, x1, y1)
    t:SetPoint(p2, f, p2, x2, y2)
    if width then t:SetWidth(width) end
    if height then t:SetHeight(height) end
    return t
  end
  top = edge("TOPLEFT", 0, 0, "TOPRIGHT", 0, 0, nil, w)
  bottom = edge("BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0, nil, w)
  left = edge("TOPLEFT", 0, -w, "BOTTOMLEFT", 0, w, w)
  right = edge("TOPRIGHT", 0, -w, "BOTTOMRIGHT", 0, w, w)
  local b = {}
  function b.SetColors(a, z)
    setColor(top, a); setColor(left, a)
    setColor(bottom, z); setColor(right, z)
  end
  function b.SetColor(c) b.SetColors(c, c) end
  b.SetColors(tl, br)
  return b
end

-- Panel border in the theme's style (bevel or flat line).
local function panelEdge(f, border)
  local pn = S.theme.panel
  if pn.kind == "inset" then return S.Bevel(f, pn.dark, pn.light, pn.w) end
  local edge = S.Border(f, border or C.border)
  if pn.kind == "thin" then
    -- faint lighter line just inside the dark one
    local inner = {}
    local function line(p1, p2, w, h)
      local t = f:CreateTexture(nil, "BORDER", nil, 3)
      t:SetPoint(p1, f, p1, w and (p1:find("RIGHT") and -1 or 1) or 1, h and (p1:find("BOTTOM") and 1 or -1) or -1)
      t:SetPoint(p2, f, p2, w and (p2:find("RIGHT") and -1 or 1) or -1, h and (p2:find("BOTTOM") and 1 or -1) or 1)
      if w then t:SetWidth(w) end
      if h then t:SetHeight(h) end
      setColor(t, pn.light)
      inner[#inner + 1] = t
    end
    line("TOPLEFT", "TOPRIGHT", nil, 1)
    line("BOTTOMLEFT", "BOTTOMRIGHT", nil, 1)
    line("TOPLEFT", "BOTTOMLEFT", 1)
    line("TOPRIGHT", "BOTTOMRIGHT", 1)
  end
  return edge
end

-- Page backdrop (behind the panels), from the theme's `bg` and `view` tile. Skipped when the theme
-- has no background colour.
function S.Backdrop(f)
  if (C.bg[4] or 1) <= 0 then return end
  f.skinBg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  f.skinBg:SetAllPoints()
  setColor(f.skinBg, C.bg)
  f.skinTile = f:CreateTexture(nil, "BACKGROUND", nil, -7)
  f.skinTile:SetAllPoints()
  S.Tile(f.skinTile, "view")
end

-- Dark panel. opts: bg (colour; flat, no tile unless opts.tex), border (colour), title (label top-left),
-- role ("main" default | "side": the theme's list-panel tone).
function S.Panel(parent, opts)
  opts = opts or {}
  if opts.role == "side" then
    opts.bg = opts.bg or C.side
    opts.border = opts.border or C.sideBorder
  end
  local f = CreateFrame("Frame", nil, parent)
  f.bg = f:CreateTexture(nil, "BACKGROUND", nil, 0)
  f.bg:SetAllPoints()
  setColor(f.bg, opts.bg or C.panel)
  if not opts.bg or opts.tex then
    f.tile = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.tile:SetAllPoints()
    S.Tile(f.tile, "panel")
  end
  f.edge = panelEdge(f, opts.border)
  if opts.title then
    f.title = S.Label(f, opts.title)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
  end
  return f
end

local function shadow(fs)
  if S.theme.shadow then
    fs:SetShadowOffset(1, -1)
    fs:SetShadowColor(0, 0, 0, 1)
  end
end

-- Small uppercase heading (theme label colour, shadowed when the theme says so).
function S.Label(parent, text, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  local c = color or C.label
  fs:SetTextColor(c[1], c[2], c[3])
  shadow(fs)
  fs:SetText((text or ""):upper())
  return fs
end

function S.Text(parent, font, justify, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or S.FONT_SMALL)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  if color then fs:SetTextColor(color[1], color[2], color[3])
  elseif not font or font == S.FONT or font == S.FONT_SMALL or font == S.FONT_BIG or font:find("Highlight") then fs:SetTextColor(C.text[1], C.text[2], C.text[3]) end
  return fs
end

function S.Divider(parent, color, a)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetHeight(1)
  setColor(t, color or C.gold, a or 0.25)
  return t
end

-- Fill for the selected row: gold gradient fading to the right, else a flat tint.
function S.SelectFill(tex)
  local c = C.gold
  if S.theme.rowSel == "gradient" and tex.SetGradient and CreateColor then
    tex:SetColorTexture(1, 1, 1, 1)
    local ok = pcall(tex.SetGradient, tex, "HORIZONTAL", CreateColor(c[1], c[2], c[3], 0.34), CreateColor(c[1], c[2], c[3], 0.02))
    if ok then return end
  end
  setColor(tex, c, 0.14)
end

-- Lay frames out left to right inside parent (full height) by weight, re-run on resize.
function S.SplitH(parent, frames, weights, gap)
  gap = gap or 6
  local function layout()
    local w = parent:GetWidth()
    if not w or w <= 0 then return end
    local total = 0
    for i = 1, #frames do total = total + (weights[i] or 1) end
    local avail = w - gap * (#frames - 1)
    local x = 0
    for i, fr in ipairs(frames) do
      local fw = math.floor(avail * (weights[i] or 1) / total)
      if i == #frames then fw = w - x end
      fr:ClearAllPoints()
      fr:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
      fr:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 0)
      fr:SetWidth(fw)
      x = x + fw + gap
    end
  end
  parent:SetScript("OnSizeChanged", layout)
  layout()
end

-- ## KPI tile -------------------------------------------------------------------

-- tile:Set(label, valueText, subText, accentColourName)
function S.Kpi(parent)
  local t = S.Panel(parent)
  t.accent = t:CreateTexture(nil, "ARTWORK")
  t.accent:SetPoint("TOPLEFT", t, "TOPLEFT", 1, -1)
  t.accent:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 1, 1)
  t.accent:SetWidth(2)
  setColor(t.accent, C.gold, 0.8)
  t.accent:SetShown(S.theme.kpiAccent and true or false)
  t.label = S.Label(t, "")
  t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -8)
  t.label:SetPoint("RIGHT", t, "RIGHT", -8, 0)
  t.value = S.Text(t, S.FONT_BIG, "LEFT", C.num)
  shadow(t.value)
  t.value:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -22)
  t.value:SetPoint("RIGHT", t, "RIGHT", -8, 0)
  t.sub = S.Text(t, S.FONT_LABEL)
  t.sub:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", 12, 8)
  t.sub:SetPoint("RIGHT", t, "RIGHT", -8, 0)
  t.sub:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
  function t:Set(label, value, sub, accent)
    self.label:SetText((label or ""):upper())
    self.value:SetText(value or "")
    self.sub:SetText(sub or "")
    setColor(self.accent, C[accent] or C.gold, 0.85)
  end
  return t
end

-- ## Badge ----------------------------------------------------------------------

-- Type pill. badge:SetKind("sold" | "bought" | "posted" | "expired" | "cancelled")
-- Themes draw it outlined (dark fill, coloured 1 px border) or as a tinted fill.
function S.Badge(parent, w)
  local b = CreateFrame("Frame", nil, parent)
  b:SetSize(w or 62, 16)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = S.Border(b, C.grey)
  b.text = S.Text(b, S.FONT_LABEL, "CENTER")
  b.text:SetAllPoints()
  function b:SetKind(kind)
    local k = S.KINDS[kind]
    local c = k and C[k.color] or C.grey
    if S.theme.badge == "outline" then
      setColor(self.bg, C.badgeBg)
      self.edge.SetColor(c)
    else
      setColor(self.bg, c, 0.20)
      self.edge.SetColor({ 0, 0, 0, 0 })
    end
    self.text:SetTextColor(c[1], c[2], c[3])
    self.text:SetText(k and k.label or tostring(kind or ""))
  end
  return b
end

-- ## Nav tab, buttons, chips ----------------------------------------------------

-- A plain Button only gets a font string once it is given non-empty text, so create
-- one explicitly (buttons with empty labels, like the gear, would otherwise have none).
function S.ButtonText(b, font, text)
  local fs = b:GetFontString()
  if not fs then
    fs = b:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(font)
    fs:SetPoint("CENTER") -- callers may re-anchor; never leave it without a position
    b:SetFontString(fs)
  end
  b:SetNormalFontObject(font)
  b:SetText(text or "")
  return fs
end

local function lit(b)
  b:SetHighlightTexture(WHITE, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
end

-- Top-level nav tab: raised bronze button (pressed and gold when selected) or flat text with an underline.
function S.NavTab(parent, text, onClick)
  local th = S.theme
  local b = CreateFrame("Button", nil, parent)
  if th.nav == "raised" then
    b.fs = S.ButtonText(b, S.Fonts.normal, text)
    b.fs:ClearAllPoints()
    b.fs:SetPoint("CENTER", b, "CENTER", 0, 0)
    shadow(b.fs)
    b:SetSize(math.max(54, b.fs:GetStringWidth() + 28), th.btnH)
    S.OnTextSize(function() b:SetWidth(math.max(54, b.fs:GetStringWidth() + 28)) end)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    b.edge = S.Bevel(b, C.btnLight, C.btnDark, 2)
    lit(b)
    function b:SetSelected(sel)
      self.selected = sel
      setColor(self.bg, sel and C.btnSelBg or C.btnBg)
      if sel then self.edge.SetColors(C.btnDark, C.btnLight) else self.edge.SetColors(C.btnLight, C.btnDark) end
      local c = sel and C.btnSelFg or C.btnFg
      self.fs:SetTextColor(c[1], c[2], c[3])
    end
  else
    b.fs = S.ButtonText(b, S.Fonts.normal, text)
    b.fs:ClearAllPoints()
    b.fs:SetPoint("CENTER", b, "CENTER", 0, 1)
    b:SetSize(math.max(54, b.fs:GetStringWidth() + 28), 30)
    S.OnTextSize(function() b:SetWidth(math.max(54, b.fs:GetStringWidth() + 28)) end)
    b.under = b:CreateTexture(nil, "ARTWORK")
    b.under:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 0)
    b.under:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 0)
    b.under:SetHeight(2)
    setColor(b.under, C.gold)
    lit(b)
    function b:SetSelected(sel)
      self.selected = sel
      self.under:SetShown(sel)
      local c = sel and C.text or C.muted
      self.fs:SetTextColor(c[1], c[2], c[3])
    end
  end
  b:SetSelected(false)
  b:SetScript("OnClick", function(self) if onClick then onClick(self) end end)
  return b
end

-- Stock red Blizzard button (UIPanelButtonTemplate) with the chip API (SetSelected, SetLabel, ...)
-- on top. Returns nil when the template is not available.
local function nativeButton(parent, text, w, h, onClick)
  local ok, b = pcall(CreateFrame, "Button", nil, parent, "UIPanelButtonTemplate")
  if not ok or not b then return nil end
  b:SetSize(w or 60, h or 22)
  b:SetText(text or "")
  b.fs = b:GetFontString()
  function b:SetSelected(sel)
    self.selected = sel and true or false
    if sel then self:LockHighlight() else self:UnlockHighlight() end
  end
  function b:SetAccent() end
  function b:SetLabel(t) self:SetText(t) end
  b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
  return b
end

-- Small button; doubles as a chip (SetSelected). Style comes from the theme: raised bronze, flat, or stock.
function S.Button(parent, text, w, h, onClick)
  local th = S.theme
  if th.btn == "native" then
    local nb = nativeButton(parent, text, w, h, onClick)
    if nb then return nb end
  end
  local raised = th.btn ~= "flat"
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 60, h or th.btnH)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  if raised then b.edge = S.Bevel(b, C.btnLight, C.btnDark, 2) else b.edge = S.Border(b, C.border) end
  b.fs = S.ButtonText(b, S.Fonts.base, text)
  b.fs:ClearAllPoints()
  b.fs:SetPoint("LEFT", b, "LEFT", 6, 0)
  b.fs:SetPoint("RIGHT", b, "RIGHT", -6, 0)
  b.fs:SetJustifyH("CENTER")
  lit(b)
  b.accent = "gold"
  function b:Restyle()
    local c = C[self.accent] or C.gold
    if raised then
      local on = self.selected or self.down
      if not self:IsEnabled() then
        setColor(self.bg, C.btnBg, 0.6); self.edge.SetColors(C.btnDark, C.btnDark)
        self.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
      else
        setColor(self.bg, on and C.btnSelBg or C.btnBg)
        if on then self.edge.SetColors(C.btnDark, C.btnLight) else self.edge.SetColors(C.btnLight, C.btnDark) end
        local f = self.selected and C.btnSelFg or C.btnFg
        self.fs:SetTextColor(f[1], f[2], f[3])
      end
    elseif not self:IsEnabled() then
      setColor(self.bg, C.text, 0.02); self.edge.SetColor({ 1, 1, 1, 0.08 })
      self.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
    elseif self.selected then
      setColor(self.bg, c, 0.20); self.edge.SetColor(c)
      self.fs:SetTextColor(1, 1, 1)
    else
      setColor(self.bg, C.btnBg); self.edge.SetColor(C.btnLight)
      self.fs:SetTextColor(C.btnFg[1], C.btnFg[2], C.btnFg[3])
    end
  end
  function b:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  function b:SetAccent(name) self.accent = name; self:Restyle() end
  function b:SetLabel(t) self:SetText(t) end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(on) setEnabled(self, on); self:Restyle() end
  if raised then
    b:SetScript("OnMouseDown", function(self) self.down = true; self:Restyle() end)
    b:SetScript("OnMouseUp", function(self) self.down = false; self:Restyle() end)
  end
  b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
  b:Restyle()
  return b
end

-- Primary action: the stock red button where the theme asks for it, else a selected chip.
function S.ActionButton(parent, text, w, h, onClick)
  if S.theme.chrome.redActions then
    local nb = nativeButton(parent, text, w, h, onClick)
    if nb then return nb end
  end
  local b = S.Button(parent, text, w, h, onClick)
  b:SetSelected(true)
  return b
end

-- Search box: dark field with a placeholder. box:SetText/GetText; box.edit is the EditBox.
function S.SearchBox(parent, placeholder, onChange)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(S.theme.btnH)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  setColor(f.bg, C.field)
  f.edge = S.Border(f, C.fieldEdge)
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 8, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 0)
  e:SetFontObject(S.Fonts.base)
  e:SetAutoFocus(false)
  e:SetMaxLetters(64)
  local ph = S.Text(f, S.FONT, "LEFT", C.dim)
  ph:SetPoint("LEFT", f, "LEFT", 8, 0)
  ph:SetText(placeholder or "Search")
  e.placeholder = ph
  local function sync()
    local has = (e:GetText() or "") ~= ""
    ph:SetShown(not has)
    f.edge.SetColor(e:HasFocus() and C.gold or C.fieldEdge)
  end
  e:HookScript("OnTextChanged", function(self)
    sync()
    if onChange then onChange(self:GetText() or "") end
  end)
  e:HookScript("OnEditFocusGained", sync)
  e:HookScript("OnEditFocusLost", sync)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.edit = e
  function f:SetText(t) e:SetText(t or ""); sync() end
  function f:GetText() return e:GetText() or "" end
  return f
end

-- ## Standalone window chrome ---------------------------------------------------

-- Gold title plaque (dark bevelled tab) that straddles the top edge of a frame. The caller anchors it.
-- plaque:SetText(t) sizes it to the text, at least minWidth wide.
function S.Plaque(f, minWidth)
  local p = CreateFrame("Frame", nil, f)
  p:SetFrameLevel(f:GetFrameLevel() + 10)
  p:SetHeight(26)
  p.bg = p:CreateTexture(nil, "BACKGROUND")
  p.bg:SetAllPoints()
  setColor(p.bg, { 0.08, 0.09, 0.10, 1 })
  p.edge = S.Bevel(p, C.btnLight, C.btnDark, 2)
  p.text = p:CreateFontString(nil, "OVERLAY", S.FONT_NORMAL)
  p.text:SetPoint("CENTER", p, "CENTER", 0, 0)
  p.text:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  shadow(p.text)
  function p:SetText(t)
    self.text:SetText(t or "")
    self:SetWidth(math.max(minWidth or 220, (self.text:GetStringWidth() or 0) + 56))
  end
  return p
end

-- Portrait medallion with the addon icon and a gold title plaque on the top edge, per the theme's
-- `chrome`. Returns true when the portrait is shown (the caller leaves room below it).
function S.DecorateWindow(f)
  local ch = S.theme.chrome
  if ch.portrait then
    pcall(ButtonFrameTemplate_ShowPortrait, f)
    local ok = f.SetPortraitToAsset and pcall(f.SetPortraitToAsset, f, ICON)
    if not ok then
      local pc = f.PortraitContainer
      if pc and pc.portrait then pc.portrait:SetTexture(ICON) end
    end
  else
    pcall(ButtonFrameTemplate_HidePortrait, f)
  end
  if ch.plaque then
    f.plaque = S.Plaque(f, 220)
    f.plaque:SetPoint("TOP", f, "TOP", 0, 10)
    -- above the frame's own chrome (NineSlice border, title bar), which sits on child frames
    local lvl = f:GetFrameLevel()
    for _, k in ipairs({ "NineSlice", "TitleContainer", "PortraitContainer", "CloseButton", "Bg", "TopTileStreaks" }) do
      local c = f[k]
      if c and c.GetFrameLevel then lvl = math.max(lvl, c:GetFrameLevel()) end
    end
    f.plaque:SetFrameLevel(lvl + 5)
    local title = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
    if title then title:SetAlpha(0) end
  end
  return ch.portrait and true or false
end

-- ## Sparkline and progress bar -------------------------------------------------

local function downsample(values, n)
  local c = #values
  if c <= n then return values end
  local out = {}
  for b = 1, n do
    local from, to = math.floor((b - 1) * c / n) + 1, math.floor(b * c / n)
    if to < from then to = from end
    local sum = 0
    for i = from, to do sum = sum + values[i] end
    out[b] = sum / (to - from + 1)
  end
  return out
end
S.Downsample = downsample

-- Polyline from CreateLine regions. sp:SetData(values, colourName|nil): green when the
-- last value is at or above the first, red otherwise.
function S.Sparkline(parent, w, h)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, h)
  local lines = {}
  local dot = f:CreateTexture(nil, "OVERLAY")
  dot:SetSize(3, 3)
  local function line(i)
    local l = lines[i]
    if not l then l = f:CreateLine(nil, "ARTWORK"); lines[i] = l end
    l:Show()
    return l
  end
  function f:SetData(values, colorName)
    for _, l in ipairs(lines) do l:Hide() end
    dot:Hide()
    local W, H = self:GetWidth(), self:GetHeight()
    if not W or W <= 0 then W, H = w, h end
    values = values and downsample(values, 28) or {}
    local n = #values
    if n < 2 then
      local l = line(1)
      l:SetThickness(1)
      l:SetColorTexture(C.dim[1], C.dim[2], C.dim[3], 0.8)
      l:SetStartPoint("TOPLEFT", self, 1, -H / 2)
      l:SetEndPoint("TOPLEFT", self, W - 1, -H / 2)
      return
    end
    local lo, hi = values[1], values[1]
    for _, v in ipairs(values) do lo = math.min(lo, v); hi = math.max(hi, v) end
    local span = hi - lo
    local pad = 2
    local function pos(i)
      local y = span > 0 and (values[i] - lo) / span or 0.5
      return pad + (i - 1) / (n - 1) * (W - 2 * pad), -(pad + (1 - y) * (H - 2 * pad))
    end
    local c = C[colorName or (values[n] >= values[1] and "green" or "red")] or C.green
    for i = 1, n - 1 do
      local x1, y1 = pos(i)
      local x2, y2 = pos(i + 1)
      local l = line(i)
      l:SetThickness(1.4)
      l:SetColorTexture(c[1], c[2], c[3], 1)
      l:SetStartPoint("TOPLEFT", self, x1, y1)
      l:SetEndPoint("TOPLEFT", self, x2, y2)
    end
    local x, y = pos(n)
    dot:ClearAllPoints()
    dot:SetPoint("CENTER", self, "TOPLEFT", x, y)
    setColor(dot, c)
    dot:Show()
  end
  return f
end

-- Thin progress bar: bar:SetValue(0..1, colourName)
function S.Bar(parent, w, h)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w or 80, h or 6)
  f.track = f:CreateTexture(nil, "BACKGROUND")
  f.track:SetAllPoints()
  setColor(f.track, C.text, 0.09)
  f.fill = f:CreateTexture(nil, "ARTWORK")
  f.fill:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  f.fill:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  f.frac = 0
  local function apply()
    local bw = f:GetWidth()
    if not bw or bw <= 0 then bw = w or 80 end
    f.fill:SetWidth(math.max(0.01, bw * f.frac))
    f.fill:SetShown(f.frac > 0)
  end
  function f:SetValue(frac, colorName)
    self.frac = math.max(0, math.min(1, frac or 0))
    local c = C[colorName or (self.frac >= 0.5 and "green" or self.frac >= 0.25 and "orange" or "red")]
    setColor(self.fill, c)
    apply()
  end
  f:SetScript("OnSizeChanged", apply)
  return f
end

-- ## Item icon ------------------------------------------------------------------

-- icon:Set(itemIDOrLink); a hairline border keeps flat icons readable on the dark panel.
function S.Icon(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
  f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
  f.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.edge = S.Border(f, { 1, 1, 1, 0.18 }, "OVERLAY")
  function f:Set(x, name)
    self.tex:SetTexture(S.IconFor(x, name))
    if S.theme.iconQuality then
      local r, g, b = S.QualityRGB(x, name)
      if r then self.edge.SetColor({ r, g, b, 0.95 }) else self.edge.SetColor({ 1, 1, 1, 0.18 }) end
    end
  end
  -- a fixed texture path (section icons)
  function f:SetPath(path) self.tex:SetTexture(path or QUESTION) end
  return f
end

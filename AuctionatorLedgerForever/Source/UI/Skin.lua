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

S.C = {
  bg = { 0.035, 0.045, 0.065, 0.86 },
  border = { 0.50, 0.42, 0.22, 0.85 },
  gold = { 0.93, 0.76, 0.33 },
  text = { 1, 1, 1 },
  muted = { 0.56, 0.59, 0.65 },
  dim = { 0.38, 0.40, 0.45 },
  green = { 0.31, 0.84, 0.47 },
  red = { 0.96, 0.40, 0.40 },
  blue = { 0.40, 0.66, 1.00 },
  orange = { 1.00, 0.63, 0.26 },
  grey = { 0.62, 0.64, 0.68 },
}
local C = S.C

-- Activity types: label and colour (Sold green, Bought blue, Posted gold, Expired grey, Cancelled orange).
S.KINDS = {
  sold = { label = "Sold", color = "green" },
  bought = { label = "Bought", color = "blue" },
  posted = { label = "Posted", color = "gold" },
  expired = { label = "Expired", color = "grey" },
  cancelled = { label = "Cancelled", color = "orange" },
}

local function fontName(name, fallback) return rawget(_G, name) and name or fallback end
S.FONT = "GameFontHighlight"
S.FONT_SMALL = "GameFontHighlightSmall"
S.FONT_LABEL = "GameFontNormalSmall"
S.FONT_BIG = fontName("GameFontHighlightHuge", "GameFontHighlightLarge")
S.FONT_TITLE = "GameFontNormalLarge"

local function setColor(tex, c, a) tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end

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

-- Dark panel. opts: bg, border (colour tables), title (uppercase label top-left).
function S.Panel(parent, opts)
  opts = opts or {}
  local f = CreateFrame("Frame", nil, parent)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  setColor(f.bg, opts.bg or C.bg)
  f.edge = S.Border(f, opts.border or C.border)
  if opts.title then
    f.title = S.Label(f, opts.title)
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -9)
  end
  return f
end

-- Small grey uppercase label.
function S.Label(parent, text, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  local c = color or C.muted
  fs:SetTextColor(c[1], c[2], c[3])
  fs:SetText((text or ""):upper())
  return fs
end

function S.Text(parent, font, justify, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or S.FONT_SMALL)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  if color then fs:SetTextColor(color[1], color[2], color[3]) end
  return fs
end

function S.Divider(parent, color, a)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetHeight(1)
  setColor(t, color or C.gold, a or 0.25)
  return t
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
  t.label = S.Label(t, "")
  t.label:SetPoint("TOPLEFT", t, "TOPLEFT", 12, -8)
  t.label:SetPoint("RIGHT", t, "RIGHT", -8, 0)
  t.value = S.Text(t, S.FONT_BIG)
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
function S.Badge(parent, w)
  local b = CreateFrame("Frame", nil, parent)
  b:SetSize(w or 62, 16)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.text = S.Text(b, S.FONT_LABEL, "CENTER")
  b.text:SetAllPoints()
  function b:SetKind(kind)
    local k = S.KINDS[kind]
    local c = k and C[k.color] or C.grey
    setColor(self.bg, c, 0.20)
    self.text:SetTextColor(c[1], c[2], c[3])
    self.text:SetText(k and k.label or tostring(kind or ""))
  end
  return b
end

-- ## Nav tab, buttons, chips ----------------------------------------------------

-- Flat text tab with a gold underline when selected.
-- A plain Button only gets a font string once it is given non-empty text, so create
-- one explicitly (buttons with empty labels, like the gear, would otherwise have none).
function S.ButtonText(b, font, text)
  local fs = b:GetFontString()
  if not fs then
    fs = b:CreateFontString(nil, "OVERLAY")
    fs:SetFontObject(font)
    b:SetFontString(fs)
  end
  b:SetNormalFontObject(font)
  b:SetText(text or "")
  return fs
end

function S.NavTab(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b.fs = S.ButtonText(b, GameFontNormal, text)
  b.fs:ClearAllPoints()
  b.fs:SetPoint("CENTER", b, "CENTER", 0, 1)
  b:SetSize(math.max(54, b.fs:GetStringWidth() + 28), 30)
  b.under = b:CreateTexture(nil, "ARTWORK")
  b.under:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 0)
  b.under:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 0)
  b.under:SetHeight(2)
  setColor(b.under, C.gold)
  b:SetHighlightTexture(WHITE, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 1, 1, 0.06) end
  function b:SetSelected(sel)
    self.selected = sel
    self.under:SetShown(sel)
    local c = sel and C.text or C.muted
    self.fs:SetTextColor(c[1], c[2], c[3])
  end
  b:SetSelected(false)
  b:SetScript("OnClick", function(self) if onClick then onClick(self) end end)
  return b
end

-- Small flat button; doubles as a chip (SetSelected). opts: accent colour name.
function S.Button(parent, text, w, h, onClick)
  local b = CreateFrame("Button", nil, parent)
  b:SetSize(w or 60, h or 22)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = S.Border(b, C.border)
  b.fs = S.ButtonText(b, GameFontHighlight, text)
  b.fs:ClearAllPoints()
  b.fs:SetPoint("LEFT", b, "LEFT", 6, 0)
  b.fs:SetPoint("RIGHT", b, "RIGHT", -6, 0)
  b.fs:SetJustifyH("CENTER")
  b:SetHighlightTexture(WHITE, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 1, 1, 0.08) end
  b.accent = "gold"
  function b:Restyle()
    local c = C[self.accent] or C.gold
    if not self:IsEnabled() then
      setColor(self.bg, C.text, 0.02); self.edge.SetColor({ 1, 1, 1, 0.08 })
      self.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
    elseif self.selected then
      setColor(self.bg, c, 0.20); self.edge.SetColor(c)
      self.fs:SetTextColor(1, 1, 1)
    else
      setColor(self.bg, C.text, 0.04); self.edge.SetColor({ 1, 1, 1, 0.14 })
      self.fs:SetTextColor(C.muted[1], C.muted[2], C.muted[3])
    end
  end
  function b:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  function b:SetAccent(name) self.accent = name; self:Restyle() end
  function b:SetLabel(t) self:SetText(t) end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(on) setEnabled(self, on); self:Restyle() end
  b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end)
  b:Restyle()
  return b
end

-- Search box: dark field with a placeholder. box:SetText/GetText; box.edit is the EditBox.
function S.SearchBox(parent, placeholder, onChange)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(22)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  setColor(f.bg, C.text, 0.05)
  f.edge = S.Border(f, { 1, 1, 1, 0.14 })
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 8, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 0)
  e:SetFontObject(GameFontHighlight)
  e:SetAutoFocus(false)
  e:SetMaxLetters(64)
  local ph = S.Text(f, S.FONT, "LEFT", C.dim)
  ph:SetPoint("LEFT", f, "LEFT", 8, 0)
  ph:SetText(placeholder or "Search")
  e.placeholder = ph
  local function sync()
    local has = (e:GetText() or "") ~= ""
    ph:SetShown(not has)
    f.edge.SetColor(e:HasFocus() and C.gold or { 1, 1, 1, 0.14 })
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
  function f:Set(x, name) self.tex:SetTexture(S.IconFor(x, name)) end
  return f
end

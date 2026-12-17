-- Hand-translated Blizzard templates (look: dark translucent panels, gold-ish borders).
local PG = PG
local rect = PG.rect

local GOLD = { 0.62, 0.5, 0.22, 1 }
local function T(name, apply, inherits) PG.templates[name] = { apply = apply, inherits = inherits } end

local function bg(f, r, g, b, a, layer)
  local t = f:CreateTexture(nil, layer or "BACKGROUND")
  t:SetAllPoints(); t:SetColorTexture(r, g, b, a)
  return t
end

-- ## panels
T("InsetFrameTemplate", function(f)
  bg(f, 0, 0, 0, 0.5)
  PG.border(f, 1, { 0.45, 0.4, 0.3, 0.9 })
end)

local function closeButton(f, tmpl)
  local b = CreateFrame("Button", nil, f, tmpl or "UIPanelCloseButton")
  b:SetPoint("TOPRIGHT", f, "TOPRIGHT", -3, -3)
  return b
end

local function titleBar(f, withInsetTop)
  local tb = f:CreateTexture(nil, "BACKGROUND", nil, 1)
  tb:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -2); tb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -2)
  tb:SetHeight(22); tb:SetColorTexture(0.2, 0.15, 0.07, 0.95)
  local sep = f:CreateTexture(nil, "BORDER")
  sep:SetPoint("TOPLEFT", f, "TOPLEFT", 2, -24); sep:SetPoint("TOPRIGHT", f, "TOPRIGHT", -2, -24)
  sep:SetHeight(1); sep:SetColorTexture(GOLD[1], GOLD[2], GOLD[3], 0.8)
  local c = CreateFrame("Frame", nil, f)
  c:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0); c:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0); c:SetHeight(24)
  c.TitleText = c:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  c.TitleText:SetPoint("CENTER", c, "CENTER", 0, -1)
  f.TitleContainer = c
  f.TitleText = c.TitleText
  function f:SetTitle(t) self.TitleText:SetText(t) end
end

local function framePanel(f, insetTL, insetBR)
  bg(f, 0.05, 0.05, 0.07, 0.95)
  PG.border(f, 2, GOLD)
  titleBar(f)
  f.CloseButton = closeButton(f)
  local inset = CreateFrame("Frame", nil, f, "InsetFrameTemplate")
  inset:SetPoint("TOPLEFT", f, "TOPLEFT", insetTL[1], insetTL[2])
  inset:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", insetBR[1], insetBR[2])
  f.Inset = inset
end
-- Portrait medallion (hidden until ButtonFrameTemplate_ShowPortrait), like PortraitFrameTemplate: the portrait texture
-- lives in PortraitContainer; the hollow metal ring is the frame's NineSlice-like art drawn on a frame above it, so the
-- ring overlaps the portrait's edge.
local function portrait(f)
  local pc = CreateFrame("Frame", nil, f)
  pc:SetSize(60, 60); pc:SetPoint("TOPLEFT", f, "TOPLEFT", -6, 8); pc:SetFrameLevel(f:GetFrameLevel() + 4)
  local ic = pc:CreateTexture(nil, "ARTWORK"); ic:SetSize(56, 56); ic:SetPoint("CENTER")
  pc.portrait = ic
  pc:Hide()
  f.PortraitContainer = pc
  local ns = CreateFrame("Frame", nil, f)
  ns:SetAllPoints(pc); ns:SetFrameLevel(f:GetFrameLevel() + 5)
  local ring = ns:CreateTexture(nil, "OVERLAY"); ring:SetAllPoints(); ring:SetAtlas("PG_RING")
  ns.TopLeftCorner = ring -- the client's ring art is the NineSlice's top-left corner piece
  f.NineSlice = ns
  ns:Hide()
  function f:SetPortraitToAsset(a) ic:SetTexture(a) end
end
T("ButtonFrameTemplate", function(f) framePanel(f, { 4, -60 }, { -6, 26 }); portrait(f) end)
T("BasicFrameTemplateWithInset", function(f) framePanel(f, { 4, -26 }, { -4, 4 }) end)
T("BasicFrameTemplate", function(f) framePanel(f, { 4, -26 }, { -4, 4 }); f.Inset:Hide() end)
T("PGMenuTemplate", function(f)
  bg(f, 0.05, 0.05, 0.08, 0.98); PG.border(f, 1, GOLD); f:EnableMouse(true)
end)

-- ## buttons
-- A click on a secure button does its action from its attributes: the mock logs what the client would cast, never casts.
T("SecureActionButtonTemplate", function(b) b._secure = true end)
local function buttonLook(b)
  local t = b:CreateTexture(nil, "BACKGROUND")
  t:SetAllPoints(); t._btnbg = true
  PG.border(b, 1, { 0.08, 0.04, 0.03, 1 }, "BORDER")
  b._nfont = "GameFontNormal"
  b.Text = b:_ensureFS()
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  -- the client's highlight art is faint in its own pixels, so SetAlpha(1) on it (a skin showing the stock look) keeps it
  -- faint: a colour texture keeps its alpha apart from SetAlpha, as a tint would not
  b:GetHighlightTexture():SetColorTexture(1, 0.9, 0.5, 0.18)
  b:SetSize(40, 22)
end
T("UIPanelButtonTemplate", buttonLook)
T("UIPanelDynamicResizeButtonTemplate", function(b)
  buttonLook(b)
  function b:FitToText(pad) self:SetWidth(math.max(40, self:GetTextWidth() + (pad or 24))) end
end)
T("UIPanelCloseButtonNoScripts", function(b)
  local t = b:CreateTexture(nil, "BACKGROUND"); t:SetAllPoints(); t._closebg = true
  PG.border(b, 1, { 0.1, 0.02, 0.02, 1 }, "BORDER")
  local x = b:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  x:SetPoint("CENTER", 0, 0); x:SetText("x")
  b._fs = x
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); b:GetHighlightTexture():SetVertexColor(1, 0.5, 0.4, 0.25)
  b:SetSize(24, 24)
end)
T("UIPanelCloseButton", function(b)
  PG.templates.UIPanelCloseButtonNoScripts.apply(b)
  b:SetScript("OnClick", function(self) self:GetParent():Hide() end)
end)
T("PanelTabButtonTemplate", function(b)
  local t = b:CreateTexture(nil, "BACKGROUND"); t:SetAllPoints(); t._tabbg = true
  PG.border(b, 1, { 0.45, 0.36, 0.17, 1 }, "BORDER")
  b._nfont = "GameFontNormalSmall"
  b.Text = b:_ensureFS()
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); b:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.12)
  b:SetSize(80, 26)
end)

-- The Auction House's own tab (Blizzard_AuctionHouseUI), which the ledger's Open Ledger tab asks for first: a panel
-- tab here; wow/auctionhouse.lua replaces it with the full one when other add-ons run.
T("AuctionHouseFrameDisplayModeTabTemplate", nil, { "PanelTabButtonTemplate" })

-- Check box: dark square with a gold border and a check mark while checked (UICheckButtonTemplate).
T("UICheckButtonTemplate", function(b)
  b._isCheck = true
  bg(b, 0.04, 0.04, 0.05, 0.95)
  PG.border(b, 1, { 0.62, 0.5, 0.22, 1 })
  local ck = b:CreateTexture(nil, "OVERLAY")
  ck:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -3); ck:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -3, 3)
  ck:SetTexture("Interface\\Buttons\\UI-CheckBox-Check"); ck._state = "checked"
  b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); b:GetHighlightTexture():SetVertexColor(1, 0.9, 0.5, 0.18)
  b:SetSize(26, 26)
end)

-- ## edit boxes
local function inputBox(e)
  bg(e, 0, 0, 0, 0.55)
  PG.border(e, 1, { 0.5, 0.42, 0.25, 1 })
  e:SetFontObject("ChatFontNormal")
  e:SetTextInsets(6, 6, 0, 0)
end
T("InputBoxTemplate", inputBox)
T("SearchBoxTemplate", function(e)
  inputBox(e)
  e:SetTextInsets(22, 22, 0, 0)
  local icon = e:CreateTexture(nil, "OVERLAY")
  icon:SetTexture("Interface\\Common\\UI-Searchbox-Icon"); icon:SetSize(12, 12); icon:SetPoint("LEFT", e, "LEFT", 6, -1)
  e.SearchIcon = icon
  local ins = e:CreateFontString(nil, "ARTWORK", "GameFontDisable")
  ins:SetPoint("LEFT", e, "LEFT", 22, 0); ins._justH = "LEFT"; ins._wrap = false
  ins:SetText("Search")
  e.Instructions = ins
  local c = CreateFrame("Button", nil, e)
  c:SetSize(14, 14); c:SetPoint("RIGHT", e, "RIGHT", -4, 0)
  local cx = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight"); cx:SetPoint("CENTER"); cx:SetText("x")
  c:SetScript("OnClick", function() e:SetText(""); e:ClearFocus(); PG.fire(e, "OnTextChanged", true) end)
  c:Hide()
  e.ClearButton = c
  e._fs:SetFontObject("GameFontHighlight")
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
end)

-- ## scrolling
T("UIPanelScrollFrameTemplate", function(sf)
  local sb = CreateFrame("Frame", nil, sf)
  sb:SetPoint("TOPLEFT", sf, "TOPRIGHT", 4, -16); sb:SetPoint("BOTTOMLEFT", sf, "BOTTOMRIGHT", 4, 16); sb:SetWidth(16)
  local tr = sb:CreateTexture(nil, "BACKGROUND"); tr:SetAllPoints(); tr:SetColorTexture(1, 1, 1, 0.08)
  sf.ScrollBar = sb
end)
T("WowScrollBoxList", function(f) PG.become(f, "ScrollBox"); f:_setup() end)
T("MinimalScrollBar", function(f)
  PG.become(f, "ScrollBar")
  f:SetWidth(8)
  local tr = f:CreateTexture(nil, "BACKGROUND"); tr:SetPoint("TOP"); tr:SetPoint("BOTTOM"); tr:SetWidth(4)
  tr:SetColorTexture(1, 1, 1, 0.1)
  f.Track = tr
  local th = f:CreateTexture(nil, "ARTWORK")
  th:SetColorTexture(0.75, 0.65, 0.4, 0.9); th:SetSize(6, 20); th:SetPoint("TOP")
  f.Thumb = th
  f:EnableMouse(true)
end)
T("WowStyle1DropdownTemplate", function(d)
  bg(d, 0.07, 0.06, 0.08, 0.95)
  PG.border(d, 1, { 0.5, 0.42, 0.25, 1 })
  d.Text = d:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  d.Text:SetPoint("LEFT", d, "LEFT", 8, 0); d.Text:SetPoint("RIGHT", d, "RIGHT", -20, 0)
  d.Text._justH, d.Text._wrap = "LEFT", false
  d._fs = d.Text
  local ar = d:CreateTexture(nil, "OVERLAY")
  ar:SetTexture("Interface\\Buttons\\UI-SortArrow"); ar:SetSize(10, 8); ar:SetPoint("RIGHT", d, "RIGHT", -6, 0)
  d:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); d:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.1)
  d:SetSize(120, 22)
  d:SetScript("OnClick", function(self) self:_toggle() end)
end)

-- ## globals: tooltip, minimap
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
GameTooltip:Hide()
Minimap = CreateFrame("Frame", "Minimap", UIParent)
Minimap:SetSize(140, 140)
Minimap:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -30, -30)
local mm = Minimap:CreateTexture(nil, "BACKGROUND"); mm:SetAllPoints(); mm:SetAtlas("PG_CIRCLE")

PG.mode = nil

-- The tooltip's own look comes from the GameTooltip frame type here.
T("GameTooltipTemplate", function() end)

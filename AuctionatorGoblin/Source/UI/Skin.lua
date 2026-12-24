-- The addon's own skin, drawn inside the Blizzard window chrome: near-black panels
-- with a 1 px muted-gold border, KPI tiles, type badges, flat nav tabs and chips,
-- sparklines, progress bars and item icons. Textures and font strings only, apart from the stock
-- button template that backs S.Button for the Classic theme, so the look is the same in the window
-- and the Auction House panel.
local A = AGB
local L = A.L
local UI = A.UI
local U = A.Util
local S = {}
UI.Skin = S

local WHITE = "Interface\\Buttons\\WHITE8X8"
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
-- True during the Feast of Winter Veil, December 16 to January 2 by the player's local date (`d`: a date("*t") table,
-- today when nil). The goblin swaps his top hat for a Santa hat then.
function S.WinterVeil(d)
  d = d or (date and date("*t"))
  return d ~= nil and ((d.month == 12 and d.day >= 16) or (d.month == 1 and d.day <= 2))
end
-- goblin head with a top hat (a Santa hat during Winter Veil, from the next load): the addon's logo and the Goblinomics switch
UI.GOBLIN = "Interface\\AddOns\\" .. A.name .. "\\Media\\" .. (S.WinterVeil() and "GoblinomicsSanta" or "Goblinomics")
UI.MINIMAP_ICON = UI.GOBLIN -- minimap button and AddOns list (.toc IconTexture)
UI.COG = "Interface\\AddOns\\" .. A.name .. "\\Media\\Cog"
UI.GOBLIN_RING = "Interface\\AddOns\\" .. A.name .. "\\Media\\GoblinRing" -- the portrait medallion's ring while Goblinomics is on (scripts/goblin_ring.lua)
UI.PAPER_PLANE = "Interface\\AddOns\\" .. A.name .. "\\Media\\PaperPlane" -- white, tinted: the Mail helper's To: button (scripts/paper_plane.lua)
UI.RESET = "Interface\\AddOns\\" .. A.name .. "\\Media\\Reset" -- a settings row's reset arrow (scripts/reset_arrow.lua)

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
  -- optional tokens fall back to a base token (or a fixed colour)
  for k, base in pairs({ side = "panel", sideBorder = "border", head = "text", accent = "blue", zebra = { 0, 0, 0, 0 },
    ring = S.GOBLIN_GREEN }) do
    if not th.c[k] then
      local t, v = C[k] or {}, type(base) == "table" and base or th.c[base]
      C[k] = t
      for i = 1, 4 do t[i] = v[i] end
    end
  end
  return th
end

-- ## Layout metrics -------------------------------------------------------------
-- The stock sizes; a theme's `layout` table overrides any of them (UI/Themes.lua). winTop nil: the view starts
-- right under the title bar (the nav tabs step right of the portrait when the theme shows one). rowH nil: list
-- rows keep their own heights.
S.LAYOUT = {
  winPad = 6, winBottom = 6, titleH = 24, navH = 32, navGap = 6, tabPad = 20, -- 20: Goblinomics' 11 tabs fit at 960 px
  pagePad = 8, -- the pages' inset left and right inside a view wider than the default (UI/LedgerView.lua; the nav row keeps winPad)
  headerH = 24, kpiH = 74,
}

-- The spacing scale (AGB-459): xs the gap inside a control and between a row's inner parts, s the gutter between
-- panels and tiles and the inset of a row's text from its frame, m the inset of a panel's content from its edge
-- (a title and the rows under it line up on it), l a row's space between two columns. HEAD_GAP is the fixed gap
-- between a panel title and its first content row (S.HeadH).
S.Space = { xs = 4, s = 8, m = 12, l = 16 }
S.HEAD_GAP = 10

function S.Metric(key)
  local l = S.theme.layout
  local v = l and l[key]
  if v == nil then v = S.LAYOUT[key] end
  return v
end

-- The denser sizes the Goldmaking pages use (a toolbar row, its buttons, the gap between stacked blocks, a list
-- row built 28 px tall elsewhere). Read through S.Compact; rows still go through S.RowH, which keeps them above the
-- text height.
S.COMPACT = { barH = 26, btnH = 22, gap = 3, rowH = 24 }
-- Goblinomics on: the switch's ring colour in the line-ring shapes (S.GoblinSwitch), unless the theme sets `ring`.
-- Goblin green, a different hue from the client's bronze ring art, so on and off never look alike (AHL-136).
-- Media/GoblinRing has it baked in.
S.GOBLIN_GREEN = { 0.55, 1, 0.33 }
function S.Compact(key)
  local l = S.theme.compact
  local v = l and l[key]
  if v == nil then v = S.COMPACT[key] end
  return v
end

-- Row height for a row built `base` px tall (lists use 28). A theme with layout.rowH scales it (rowH per 28 px)
-- but never below the text height plus 6 px, so a bigger text size grows the rows instead of clipping them.
-- font: the row's font object (default S.Fonts.base). Other themes get `base` unchanged.
function S.RowH(base, font)
  local r = S.theme.layout and S.theme.layout.rowH
  if not r then return base end
  local _, size = (font or S.Fonts.base):GetFont()
  return math.max(math.floor(base * r / 28 + 0.5), math.ceil(size or 12) + 6)
end

-- Row height of the rows inside a panel (the Ledger page's sources, net worth and recent lists, Wealth): 21 px, the
-- theme's own row height where it sets one (Terminal 20), never below the text height plus 6 px.
S.PANEL_ROW_H = 21
function S.PanelRowH(font)
  local l = S.theme.layout
  local _, size = (font or S.Fonts.small):GetFont()
  return math.max((l and l.rowH) or S.PANEL_ROW_H, math.ceil(size or 11) + 6)
end

-- ## Live re-skin --------------------------------------------------------------
-- Primitives register what they style with S.Track(obj, fn). S.SetTheme(name) swaps the colour tokens in
-- place (tables captured earlier stay valid), re-runs every apply fn, then the S.OnSkin callbacks (views
-- re-lay out and refresh). Apply fns take the object as an argument and reuse its regions; nothing is
-- created on a switch. Text with colour codes baked into the string refreshes when its page redraws.
local tracked = setmetatable({}, { __mode = "k" })
local skinCallbacks, skinRoots = {}, {}

local function protect(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok and UI.LogOnce then UI.LogOnce("skin-" .. tostring(err):sub(1, 60), "skin update failed: " .. tostring(err)) end
end

-- Run fn(obj) now and again on every theme change. One fn per object (a later call replaces it).
function S.Track(obj, fn)
  tracked[obj] = fn
  protect(fn, obj)
end

-- fn() runs after a theme change, once the tracked objects are updated (view layout, refresh).
function S.OnSkin(fn) skinCallbacks[#skinCallbacks + 1] = fn end
-- Frame whose font strings that carry a plain token colour should follow theme changes.
function S.SkinRoot(frame) skinRoots[#skinRoots + 1] = frame end

local NET_TOKENS = { "text", "muted", "dim", "gold", "green", "red", "blue", "orange", "grey", "accent", "head" }

-- Safety net for text that pages coloured with a raw SetTextColor(C.x[1], ...): a font string whose
-- colour equals an old token's gets the new token. Bound text (_ahlColor) and button labels
-- (_ahlOwnText) re-apply exactly and are skipped.
local function retint(frame, old, depth)
  if depth > 12 then return end
  for _, r in ipairs(frame._ahlOwnText and {} or { frame:GetRegions() }) do
    if r:GetObjectType() == "FontString" and not tracked[r] and r._ahlColor == nil then
      local cr, cg, cb = r:GetTextColor()
      for _, k in ipairs(NET_TOKENS) do
        local o = old[k]
        if o and cr and math.abs(cr - o[1]) < 0.004 and math.abs(cg - o[2]) < 0.004 and math.abs(cb - o[3]) < 0.004 then
          local n = C[k]
          r:SetTextColor(n[1], n[2], n[3])
          break
        end
      end
    end
  end
  for _, ch in ipairs({ frame:GetChildren() }) do retint(ch, old, depth + 1) end
end

-- Switch the theme live. Returns the theme.
function S.SetTheme(name)
  local old = {}
  for k, v in pairs(C) do old[k] = { v[1], v[2], v[3], v[4] } end
  local th = S.Apply(name)
  for _, root in ipairs(skinRoots) do protect(retint, root, old, 0) end
  for obj, fn in pairs(tracked) do protect(fn, obj) end
  for _, fn in ipairs(skinCallbacks) do protect(fn, th) end
  return th
end

-- Theme for this session: settings.skin, read once when the first view is built; later changes go
-- through S.SetTheme.
function S.Activate()
  if S.activated then return S.theme end
  S.activated = true
  local name = A.DB.ready and UI.Settings().skin or nil
  if A.DB.ready then S.ApplyTextSize(A.Settings.TextOffset(UI.Settings())) end
  return S.Apply(A.Ellesmere.SkinName(name))
end

S.Apply("stone")

-- Activity types: label and colour (Sold green, Bought blue, Posted gold, Expired grey, Cancelled orange).
S.KINDS = {
  sold = { label = L["Sold"], color = "green" },
  bought = { label = L["Bought"], color = "blue" },
  posted = { label = L["Posted"], color = "gold" },
  expired = { label = L["Expired"], color = "grey" },
  cancelled = { label = L["Cancelled"], color = "orange" },
}

-- Category colour (a cat* token) of an income source: the AH, "rest" (everything but the AH) and each Other kind (its
-- Other.KINDS colour, which UI/OtherActivity.lua copies into S.KINDS). The same source has this colour on every page:
-- badges, chips, legends, dots and chart parts. The tables are Skin.C's, which a theme change refills, so a held
-- colour follows the skin.
local CAT_OF = { ah = "catAh", rest = "catOther" }
function S.CatColor(key)
  local name = CAT_OF[key] or (S.KINDS[key] and S.KINDS[key].color)
  return C[name] or C.catOther
end
-- The same as a table keyed by source (a chart's colors).
S.CAT_COLORS = setmetatable({}, { __index = function(_, key) return S.CatColor(key) end })

-- Every chip on (what Shift-click does, and the empty list's Show all): keys, on and chips as in S.ChipClick.
function S.ChipsAll(keys, on, chips)
  for _, k in ipairs(keys) do
    on[k] = true
    if chips[k] then chips[k]:SetSelected(true) end
  end
end

-- Filter chips (one per type, on = shown). Click toggles the type; Shift-click shows every type;
-- Ctrl-click shows only this one; Alt-click flips every other type. keys: ordered list,
-- on: { [key] = bool }, chips: { [key] = button }.
function S.ChipClick(keys, on, chips, key)
  if IsShiftKeyDown and IsShiftKeyDown() then
    return S.ChipsAll(keys, on, chips)
  elseif IsControlKeyDown and IsControlKeyDown() then
    for _, k in ipairs(keys) do on[k] = k == key end
  elseif IsAltKeyDown and IsAltKeyDown() then
    for _, k in ipairs(keys) do if k ~= key then on[k] = not on[k] end end
  else
    on[key] = not on[key]
  end
  for _, k in ipairs(keys) do if chips[k] then chips[k]:SetSelected(on[k]) end end
end

-- ## Tooltips ------------------------------------------------------------------

-- GameTooltip is the client's own frame and looks the same in every skin, so its line colours are one fixed palette
-- defined here, not skin tokens: white titles and values, grey (0.8) plain lines and data labels, dim (0.55) hints and
-- side notes, gold for a title or a hint's key, green for a gain, orange for a warning, red for a loss, blue for a link
-- or a help section's heading, calc (pale lime) for a formula.
S.TIP = {
  white = { 1, 1, 1 }, grey = { 0.8, 0.8, 0.8 }, dim = { 0.55, 0.55, 0.55 },
  gold = { 1, 0.82, 0 }, green = { 0.4, 1, 0.4 }, orange = { 1, 0.5, 0.25 }, red = { 1, 0.4, 0.4 }, blue = { 0.5, 0.8, 1 },
  calc = { 0.75, 0.92, 0.5 },
}
local TIP = S.TIP
local TIP_KEY = "|cffffd100%s|r"

-- The mouse and key names a hint starts with (tip:Hint("ctrl", ...) or any other text as it is).
S.KEY = { click = L["Click"], shift = L["Shift-click"], ctrl = L["Ctrl-click"], alt = L["Alt-click"],
  right = L["Right-click"], drag = L["Drag"], press = L["Press"] }

local Tip = {}
Tip.__index = Tip

local function rgb(name, default)
  local c = TIP[name] or TIP[default]
  return c[1], c[2], c[3]
end

-- The first line (SetText, the tooltip's header font) when the tooltip is empty, else a line in that colour.
-- colour: a TIP name, gold when omitted.
function Tip:Title(text, colour)
  local r, g, b = rgb(colour, "gold")
  if self.gt:NumLines() == 0 then self.gt:SetText(text, r, g, b, 1, true) else self.gt:AddLine(text, r, g, b, true) end
  return self
end
-- A plain line in grey, or in the TIP colour `colour`; wrap lets a long one wrap inside the tooltip.
function Tip:Line(text, colour, wrap)
  local r, g, b = rgb(colour, "grey")
  self.gt:AddLine(text, r, g, b, wrap)
  return self
end
-- A label and its value, side by side: the label grey, the value white or in the TIP colour `valueColour`.
function Tip:Data(label, value, valueColour)
  local r, g, b = rgb(valueColour, "white")
  self.gt:AddDoubleLine(label, value, TIP.grey[1], TIP.grey[2], TIP.grey[3], r, g, b)
  return self
end
function Tip:Good(text, wrap) return self:Line(text, "green", wrap) end
function Tip:Warn(text, wrap) return self:Line(text, "orange", wrap) end
-- A blank line between two groups (the item and the rows under it, details and totals, figures and notes): none at
-- the top or right after another gap.
function Tip:Gap()
  local n = self.gt:NumLines()
  if n > 0 and n ~= self.gap then self.gt:AddLine(" "); self.gap = n + 1 end
  return self
end
-- A section's name in blue, after a gap.
function Tip:Heading(text) self:Gap(); return self:Line(text, "blue") end
-- A sum of money beside its label, with coin icons. signed: "+" or "-" in front, green for a gain, red for a loss.
function Tip:Money(label, copper, signed)
  copper = copper or 0
  if not signed then return self:Data(label, U.Coins(copper, true)) end
  return self:Data(label, U.SignedMoney(copper), copper > 0 and "green" or copper < 0 and "red" or nil)
end
-- A dim side note after a gap, before the hints: a source, a caveat, what a figure leaves out.
function Tip:Foot(text) self:Gap(); return self:Line(text, "dim", true) end
-- "<Key> action": the key in gold, the action dim. Hints come last, after a gap.
-- key: a S.KEY name ("click", "shift", "ctrl", "alt", "right", "drag") or the key's own text.
function Tip:Hint(key, action, wrap)
  if not self.hinted then self:Gap() end
  self.hinted = true
  return self:Line(TIP_KEY:format(S.KEY[key] or key) .. " " .. action, "dim", wrap ~= false)
end
function Tip:Show() self.gt:Show(); return self end
-- A small square in a colour ({ r, g, b }, 0 to 1) before a tooltip label: the key to a chart's colours.
function S.TipSwatch(c)
  return ("|TInterface\\Buttons\\WHITE8X8:10:10:0:0:8:8:0:8:0:8:%d:%d:%d|t "):format(math.floor(c[1] * 255 + 0.5),
    math.floor(c[2] * 255 + 0.5), math.floor(c[3] * 255 + 0.5))
end

-- ## Help tips: the (?) of a tool, drawn from a spec instead of one wall of text.
--   { title = "Plan",                          gold, the tooltip's header
--     intro = "What it is.",                   normal text; \n starts a new line
--     sections = { { heading = "How it is ranked", rows = {
--         { formula = "Net = chance x profit" },             one line in the formula colour
--         { term = "Invest", text = "the gold to plan" },    "Invest: the gold to plan", the term in gold
--         { key = "shift", text = "add to a list" },         the same, the term a mouse or key name (S.KEY)
--         "A plain line of text" } } },
--     foot = "A dim last line.",
--     status = { "What is going on now.", ... } } drawn first, right under the title, in orange; only when not empty
-- Every line is wrapped here, to S.HELP_WIDTH pixels measured in the tooltip's own font, and added without the client's
-- wrap, so a line never runs wider than that and a formula breaks only at a space (or between two CJK characters).
S.HELP_WIDTH = 300
local helpMeasure
function S.TipTextWidth(text)
  if not helpMeasure and UIParent and UIParent.CreateFontString then
    helpMeasure = UIParent:CreateFontString(nil, "OVERLAY")
    helpMeasure:SetFontObject(rawget(_G, "GameTooltipText") and "GameTooltipText" or "GameFontHighlight")
    helpMeasure:Hide()
  end
  if not helpMeasure then return #text * 6 end
  helpMeasure:SetText(text)
  return helpMeasure:GetStringWidth() or #text * 6
end

-- Words of a text as { word, spaceBefore }: a space-separated run is a word, each CJK character is a word of its own
-- (no space between). A closing mark (、。，：！？ ” ’ ） 」 》 】) stays with the character before it, an opening mark
-- (“ ‘ （ 「 《 【) goes with the word after it, so a line never starts with the first or ends with the second.
local CLOSING = { -- [lead byte * 65536 + second * 256 + third]
  E38081 = true, E38082 = true, E38089 = true, E3808B = true, E3808D = true, E3808F = true, E38091 = true, E38095 = true,
  E38097 = true, E38099 = true, E3809B = true, -- 、。〉》」』】〕〗〙〛
  E28099 = true, E2809D = true, -- ’ ”
  EFBC81 = true, EFBC89 = true, EFBC8C = true, EFBC8E = true, EFBC9A = true, EFBC9B = true, EFBC9F = true, -- ！），．：；？
}
local OPENING = {
  E38088 = true, E3808A = true, E3808C = true, E3808E = true, E38090 = true, E38094 = true, E38096 = true, E38098 = true,
  E3809A = true, -- 〈《「『【〔〖〘〚
  E28098 = true, E2809C = true, -- ‘ “
  EFBC88 = true, -- （
}
local function markKind(ch)
  if #ch ~= 3 then return nil end
  local key = ("%02X%02X%02X"):format(ch:byte(1, 3))
  return CLOSING[key] and "close" or OPENING[key] and "open" or nil
end
local function helpWords(text)
  local out, word, pre, space, i, n = {}, "", "", false, 1, #text
  while i <= n do
    local c = text:byte(i)
    local len = c < 0x80 and 1 or c >= 0xF0 and 4 or c >= 0xE0 and 3 or c >= 0xC0 and 2 or 1
    local ch = text:sub(i, i + len - 1)
    local kind = markKind(ch)
    if ch == " " then
      if word == "" and pre ~= "" then word, pre = pre, "" end
      if word ~= "" then out[#out + 1] = { word, space }; word, space = "", false end
      space = true
    elseif kind == "open" then
      if word ~= "" then out[#out + 1] = { word, space }; word, space = "", false end
      pre = pre .. ch
    elseif kind == "close" then
      if word ~= "" then word = word .. ch
      elseif pre == "" and #out > 0 then out[#out][1] = out[#out][1] .. ch
      else out[#out + 1] = { pre .. ch, space }; pre, space = "", false end
    elseif len == 3 and c >= 0xE3 and c <= 0xEF then -- a CJK character
      if word ~= "" then out[#out + 1] = { word, space }; word, space = "", false end
      out[#out + 1] = { pre .. ch, space }; pre, space = "", false
    else
      if word == "" then word, pre = pre .. ch, "" else word = word .. ch end
    end
    i = i + len
  end
  if word == "" and pre ~= "" then word, pre = pre, "" end
  if word ~= "" then out[#out + 1] = { word, space } end
  return out
end

-- The lines of a text (plain, no colour codes) no wider than `width` px; each line after the first starts with `hang`.
-- A word wider than the width stays whole on a line of its own.
function S.HelpWrap(text, width, hang)
  local lines = {}
  for para in (text .. "\n"):gmatch("(.-)\n") do
    local line = ""
    for _, w in ipairs(helpWords(para)) do
      local cand = line == "" and w[1] or (line .. (w[2] and " " or "") .. w[1])
      if line ~= "" and line ~= hang and S.TipTextWidth(cand) > width then
        lines[#lines + 1] = line
        line = (hang or "") .. w[1]
      else
        line = cand
      end
    end
    lines[#lines + 1] = line
  end
  return lines
end

-- "Term: " for a Latin term, "术语：" for one that ends in a CJK character (no space after the full-width colon).
local function termLabel(term)
  return term .. (term:find("[\227-\233][\128-\191][\128-\191]$") and "\239\188\154" or ": ")
end

local function stripCodes(text) return (tostring(text):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
local function rowParts(row)
  if type(row) == "string" then return nil, row end
  if row.formula then return nil, row.formula, true end
  return row.term or (row.key and (S.KEY[row.key] or row.key)), row.text or ""
end

-- The spec as plain text, one line per row ("Term: text"): what a player reads, for tests and the bug report.
function S.HelpPlain(spec)
  if not spec then return "" end
  local out = {}
  local function add(t) out[#out + 1] = stripCodes(t) end
  if spec.title then add(spec.title) end
  for _, t in ipairs(spec.status or {}) do add(t) end
  if spec.intro then add(spec.intro) end
  for _, sec in ipairs(spec.sections or {}) do
    if sec.heading then add(sec.heading) end
    for _, row in ipairs(sec.rows or {}) do
      local term, text = rowParts(row)
      add(term and (termLabel(term) .. text) or text)
    end
  end
  if spec.foot then add(spec.foot) end
  return table.concat(out, "\n")
end

-- Draws the help spec on the tooltip; spec.status (a list of sentences) goes under the title in orange.
function Tip:Help(spec)
  local W, gt = S.HELP_WIDTH, self.gt
  local function lines(text, colour, hang, label)
    local wrapped = S.HelpWrap(stripCodes(text), W, hang or "")
    local head = label and label:gsub(" +$", "")
    for i, l in ipairs(wrapped) do
      if i == 1 and head and l:sub(1, #head) == head then
        l = TIP_KEY:format(head) .. l:sub(#head + 1)
      end
      local r, g, b = rgb(colour, "grey")
      if gt:NumLines() == 0 then gt:SetText(l, r, g, b, 1, false) else gt:AddLine(l, r, g, b, false) end
    end
  end
  local function gap() self:Gap() end
  if spec.title then self:Title(spec.title, "gold") end
  for _, t in ipairs(spec.status or {}) do lines(t, "orange") end
  if spec.intro then lines(spec.intro, "white") end
  for _, sec in ipairs(spec.sections or {}) do
    if #(sec.rows or {}) > 0 then
      gap()
      if sec.heading then lines(sec.heading, "blue") end
      for _, row in ipairs(sec.rows) do
        local term, text, formula = rowParts(row)
        if formula then lines(text, "calc", "  ")
        elseif term then local label = termLabel(term); lines(label .. text, "grey", "  ", label)
        else lines(text, "grey") end
      end
    end
  end
  if spec.foot then gap(); lines(spec.foot, "dim") end
  return self
end

-- GameTooltip's own fill is see-through, so the list under an addon tooltip shows through its text. While the addon
-- owns the tooltip a solid fill in the tooltip's colour sits under the client's; the next SetOwner (a tooltip of the
-- game or another addon) hides it, so those keep the client's look.
local tipBacking
local function backTip(gt)
  if not tipBacking then
    local ns = gt.NineSlice
    tipBacking = (ns or gt):CreateTexture(nil, "BACKGROUND", nil, -8)
    if ns and ns.Center then
      tipBacking:SetAllPoints(ns.Center)
    else
      tipBacking:SetPoint("TOPLEFT", gt, "TOPLEFT", 4, -4)
      tipBacking:SetPoint("BOTTOMRIGHT", gt, "BOTTOMRIGHT", -4, 4)
    end
    local c = TOOLTIP_DEFAULT_BACKGROUND_COLOR or { r = 0.09, g = 0.09, b = 0.19 }
    tipBacking:SetColorTexture(c.r, c.g, c.b, 1)
    hooksecurefunc(gt, "SetOwner", function() tipBacking:Hide() end)
    S.tipBacking = tipBacking
  end
  tipBacking:Show()
end

-- A tooltip helper over an owned GameTooltip (a list row's onTooltip gets one already owned).
function S.TipOn(gt) return setmetatable({ gt = gt }, Tip) end
-- tip = S.Tip(owner, anchor): GameTooltip owned by `owner` (anchor "ANCHOR_RIGHT" when omitted), emptied, on a solid
-- fill. Nil without GameTooltip. Every addon tooltip on GameTooltip takes its owner here.
function S.Tip(owner, anchor)
  if not GameTooltip then return nil end
  GameTooltip:SetOwner(owner, anchor or "ANCHOR_RIGHT")
  backTip(GameTooltip)
  return S.TipOn(GameTooltip)
end

-- The click shortcuts of S.ChipClick, as tooltip hints.
function S.ChipHelp(tip, what)
  what = what or L["type"]
  tip:Hint("click", L["show or hide"])
  tip:Hint("shift", L["show every %s"]:format(what))
  tip:Hint("ctrl", L["show only this %s"]:format(what))
  tip:Hint("alt", L["flip every other %s"]:format(what))
end

-- Hover help for a filter chip: its label as the title, an optional note (what else the chip covers), then the click shortcuts.
function S.ChipTip(b, note)
  b:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    local label = self.GetText and self:GetText()
    if label and label ~= "" then tip:Title(label) end
    if note then tip:Line(note, nil, true) end
    S.ChipHelp(tip)
    tip:Show()
  end)
  b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
end

-- The addon draws with its own font objects (copies of Blizzard's), so the text size can change live
-- (S.ApplyTextSize) without touching any Blizzard font. S.FONT* are the object names for
-- CreateFontString; S.Fonts holds the objects for SetFontObject and buttons.
local function fontName(name, fallback) return rawget(_G, name) and name or fallback end
local FONT_SPECS = {
  { key = "base", var = "FONT", name = "AGBFont", base = "GameFontHighlight" },
  { key = "small", var = "FONT_SMALL", name = "AGBFontSmall", base = "GameFontHighlightSmall" },
  -- a word in a column sized for a number (the Stash's "vendor" in the % column): the small font a size down
  { key = "tiny", var = "FONT_TINY", name = "AGBFontTiny", base = "GameFontHighlightSmall", scale = 0.85 },
  { key = "label", var = "FONT_LABEL", name = "AGBFontLabel", base = "GameFontNormalSmall" },
  { key = "big", var = "FONT_BIG", name = "AGBFontBig", base = fontName("GameFontHighlightHuge", "GameFontHighlightLarge") },
  { key = "kpi", var = "FONT_KPI", name = "AGBFontKpi", base = fontName("GameFontHighlightHuge", "GameFontHighlightLarge"), plus = 2 },
  { key = "title", var = "FONT_TITLE", name = "AGBFontTitle", base = "GameFontNormalLarge" },
  { key = "normal", var = "FONT_NORMAL", name = "AGBFontNormal", base = "GameFontNormal" },
  { key = "disable", var = "FONT_DISABLE", name = "AGBFontDisable", base = "GameFontDisable" },
  { key = "disableSmall", var = "FONT_DISABLE_SMALL", name = "AGBFontDisableSmall", base = "GameFontDisableSmall" },
  -- the sale, won and undercut cards (UI/AlertCard.lua): the base and small fonts a quarter larger
  { key = "toast", var = "FONT_TOAST", name = "AGBFontToast", base = "GameFontHighlight", scale = 1.25 },
  { key = "toastSmall", var = "FONT_TOAST_SMALL", name = "AGBFontToastSmall", base = "GameFontHighlightSmall", scale = 1.25 },
}
-- A font spec's size: its base's, plus the text size offset, times its scale, plus its `plus`
local function specSize(spec, size, offset) return (size + offset) * (spec.scale or 1) + (spec.plus or 0) end
S.Fonts = {}
for _, spec in ipairs(FONT_SPECS) do
  local obj = CreateFont(spec.name)
  obj:CopyFontObject(spec.base)
  if (spec.plus or spec.scale) and _G[spec.base].GetFont then -- a size above its base (the KPI value: 2 px over the big font)
    local path, size, flags = _G[spec.base]:GetFont()
    if path and size then obj:SetFont(path, specSize(spec, size, 0), flags or "") end
  end
  S.Fonts[spec.key] = obj
  S[spec.var] = spec.name
end

local textCallbacks = {}
-- fn() runs after the text size changes (for widgets sized from their text).
function S.OnTextSize(fn) textCallbacks[#textCallbacks + 1] = fn end
-- fn() runs after a theme change and after a text size change: for layouts sized from S.Metric / S.RowH.
function S.OnRelayout(fn) S.OnSkin(fn); S.OnTextSize(fn) end

-- Every addon font = its Blizzard base plus `offset` points, in the base's own font file or, while Settings > Look > Font
-- picks EllesmereUI's (Integration/Ellesmere.lua), in that one; a file the game cannot load falls back to the base's
-- (live: font objects update their users).
function S.ApplyTextSize(offset)
  offset = offset or 0
  S.textOffset = offset
  local face = A.Ellesmere.FontPath()
  for _, spec in ipairs(FONT_SPECS) do
    local obj, base = S.Fonts[spec.key], _G[spec.base]
    obj:CopyFontObject(base)
    if (offset ~= 0 or face or spec.plus or spec.scale) and base.GetFont then
      local path, size, flags = base:GetFont()
      if path and size then
        size, flags = math.max(8, specSize(spec, size, offset)), flags or ""
        if obj:SetFont(face or path, size, flags) == false and face then obj:SetFont(path, size, flags) end
      end
    end
  end
  for _, fn in ipairs(textCallbacks) do pcall(fn) end
end


local function setColor(tex, c, a) tex:SetColorTexture(c[1], c[2], c[3], a or c[4] or 1) end
local function applyColor(t) setColor(t, t._ahlC, t._ahlA) end

-- Colour a texture and keep it on the theme: pass a token table (C.gold) and it follows theme changes.
function S.SetColor(tex, c, a)
  tex._ahlC, tex._ahlA = c, a
  S.Track(tex, applyColor)
end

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

-- "+1g" green, "-1g" red, 0 muted. fmt: the money formatter (U.CoinsShort; U.CoinsUnit for a narrow cell).
function S.Signed(v, fmt)
  v, fmt = v or 0, fmt or U.CoinsShort
  if v > 0 then return S.Color("+" .. fmt(v), "green") end
  if v < 0 then return S.Color(fmt(v), "red") end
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

-- The name of a vendor or mount line's item (Other.RowItem) as the auction rows show it, in the item's quality colour;
-- a buyback or a mount keeps its label ("Buyback: <item>").
function S.VendorItemName(name, itemID, prefix)
  local text = S.ItemName(name, itemID)
  if prefix == "Buyback" then return L["Buyback: %s"]:format(text) end
  if prefix == "Mount" then return L["Mount: %s"]:format(text) end
  return text
end

-- Icon texture for an item id or link; the question mark when unknown.
-- Mail-derived records carry only an item name: map names to ids from our postings
-- (recorded with item ids), rebuilt when a trade record changes (not for loot or other gold). A name the client does
-- not know yet is remembered as a miss for MISS_TTL seconds, so a list of such rows asks the client (by id and by name)
-- once, not once per draw, and still picks the item up when the client has cached it.
local MISS_TTL = 10
local nameIDs, nameMiss, nameIDsV
local function idForName(name)
  if not nameIDs or nameIDsV ~= A.Data.tradeVersion then
    nameIDs, nameMiss, nameIDsV = {}, {}, A.Data.tradeVersion
    if A.DB.ready then
      for _, p in ipairs(A.Query.PostingList(A.DB.Get(), nil, true)) do
        local n = p.itemName or (p.link and U.NameFromLink(p.link))
        if n and p.itemID and not nameIDs[n] then nameIDs[n] = p.itemID end
      end
      for _, r in ipairs(A.DB.Get().purchases or {}) do
        if r.itemName and r.itemID and not nameIDs[r.itemName] then nameIDs[r.itemName] = r.itemID end
      end
    end
  end
  local id = nameIDs[name]
  if id then return id end
  local now, asked = time(), nameMiss[name]
  if asked and now >= asked and now - asked < MISS_TTL then return nil, true end -- a fresh miss
  id = A.Purchase and A.Purchase.IDForName(name) -- cached by the client (bags, bank); old purchases carry no id
  if id then nameIDs[name] = id else nameMiss[name] = now end
  return id
end

-- The item id for a name: our trade history, else what the client has cached (idForName); nil when unknown.
function S.IDForName(name) return (idForName(name)) end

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
  local icon = iconOf(x)
  if icon or not name then return icon or QUESTION end
  local id, missed = idForName(name)
  icon = iconOf(id)
  if not icon and not missed then icon = iconOf(name) end -- the client's answer by name, once per miss
  return icon or QUESTION
end

-- ## Frames ---------------------------------------------------------------------

-- Tiled Blizzard texture from a { paths, tint } spec (nil: none). The first path that loads wins;
-- SetTexture returns false for a missing file. Returns false (texture hidden) when there is none,
-- so the flat colour underneath is the fallback.
local function tileSpec(tex, spec)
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
S.TileSpec = tileSpec

-- theme.tex[key]: "panel" (noise over the panel fill) or "view" (behind the pages).
function S.Tile(tex, key)
  return tileSpec(tex, S.theme.tex and S.theme.tex[key])
end

-- ## Edges ----------------------------------------------------------------------

-- Frame edge from four reusable textures (plus four more for an optional inner line). One object serves
-- every look, so a theme change only re-anchors and recolours:
--   e.Configure("line", w, c)            w px line of colour c
--   e.Configure("bevel", w, tl, br)      tl on the top and left edges, br on the bottom and right
--   optional 5th/6th args: inner line offset (px) and its colour
-- Colours are kept by reference, so token tables follow theme changes. SetColor(c) / SetColors(tl, br) /
-- SetShown(on) are for callers.
local function newEdge(f, layer)
  local e, out, inn = {}, {}, nil
  for i = 1, 4 do out[i] = f:CreateTexture(nil, layer or "BORDER", nil, 2) end
  local function place(t, p1, x1, y1, p2, x2, y2)
    t:ClearAllPoints()
    t:SetPoint(p1, f, p1, x1, y1)
    t:SetPoint(p2, f, p2, x2, y2)
  end
  function e.Refresh()
    local a, z = e.c1, e.kind == "bevel" and e.c2 or e.c1
    if not a then return end
    setColor(out[1], a); setColor(out[3], a)
    setColor(out[2], z); setColor(out[4], z)
    if inn and e.innerColor then for i = 1, 4 do setColor(inn[i], e.innerColor) end end
  end
  function e.Configure(kind, w, c1, c2, innerOff, innerColor)
    e.kind, e.c1, e.c2, e.innerColor = kind, c1, c2, innerColor
    place(out[1], "TOPLEFT", 0, 0, "TOPRIGHT", 0, 0); out[1]:SetHeight(w)
    place(out[2], "BOTTOMLEFT", 0, 0, "BOTTOMRIGHT", 0, 0); out[2]:SetHeight(w)
    place(out[3], "TOPLEFT", 0, -w, "BOTTOMLEFT", 0, w); out[3]:SetWidth(w)
    place(out[4], "TOPRIGHT", 0, -w, "BOTTOMRIGHT", 0, w); out[4]:SetWidth(w)
    if innerOff then
      if not inn then
        inn = {}
        for i = 1, 4 do inn[i] = f:CreateTexture(nil, layer or "BORDER", nil, 3) end
      end
      local o = innerOff
      place(inn[1], "TOPLEFT", o, -o, "TOPRIGHT", -o, -o); inn[1]:SetHeight(1)
      place(inn[2], "BOTTOMLEFT", o, o, "BOTTOMRIGHT", -o, o); inn[2]:SetHeight(1)
      place(inn[3], "TOPLEFT", o, -o - 1, "BOTTOMLEFT", o, o + 1); inn[3]:SetWidth(1)
      place(inn[4], "TOPRIGHT", -o, -o - 1, "BOTTOMRIGHT", -o, o + 1); inn[4]:SetWidth(1)
      for i = 1, 4 do inn[i]:Show() end
    elseif inn then
      for i = 1, 4 do inn[i]:Hide() end
    end
    e.Refresh()
  end
  function e.SetColors(a, z) e.c1, e.c2 = a, z; e.Refresh() end
  function e.SetColor(c) e.c1, e.c2 = c, c; e.Refresh() end
  function e.SetShown(on)
    for i = 1, 4 do out[i]:SetShown(on); if inn then inn[i]:SetShown(on and e.innerColor ~= nil) end end
  end
  S.Track(e, e.Refresh)
  return e
end

-- 1 px border. Returns the edge ({ SetColor(c), SetShown(on), ... }).
function S.Border(f, color, layer)
  local e = newEdge(f, layer)
  e.Configure("line", 1, color or C.border)
  return e
end

-- Two-tone bevel, w px wide: `tl` on the top and left edges, `br` on the bottom and right.
-- Returns the edge ({ SetColors(tl, br), SetColor(c), SetShown(on) }).
function S.Bevel(f, tl, br, w, layer)
  local e = newEdge(f, layer)
  e.Configure("bevel", w or 2, tl, br)
  return e
end

-- Page backdrop (behind the panels), from the theme's `bg` and `view` tile. Hidden when the theme
-- has no background colour.
local function applyBackdrop(f)
  local on = (C.bg[4] or 1) > 0
  f.skinBg:SetShown(on)
  if on then setColor(f.skinBg, C.bg) end
  if on then S.Tile(f.skinTile, "view") else f.skinTile:Hide() end
end

function S.Backdrop(f)
  f.skinBg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
  f.skinBg:SetAllPoints()
  f.skinTile = f:CreateTexture(nil, "BACKGROUND", nil, -7)
  f.skinTile:SetAllPoints()
  S.Track(f, applyBackdrop)
end

-- Panel colours, tile and border in the theme's style (bevel, flat line, or line plus a faint inner line).
local function applyPanel(f)
  setColor(f.bg, f._bgTok)
  if f.tile then S.Tile(f.tile, "panel") end
  local pn = S.theme.panel
  if f._line then f.edge.Configure("line", pn.w or 1, f._borderTok)
  elseif pn.kind == "inset" then f.edge.Configure("bevel", pn.w, pn.dark, pn.light)
  elseif pn.kind == "thin" then f.edge.Configure("line", pn.w or 1, f._borderTok, nil, 1, pn.light)
  else f.edge.Configure("line", pn.w or 1, f._borderTok) end
end

-- Dark panel. opts: bg (colour; flat, no tile unless opts.tex), border (colour), title (label top-left),
-- role ("main" default | "side": the theme's list-panel tone), line (true: an even line on all four sides in every
-- theme, for a panel that floats on its own; the default draws the theme's own edge, a sunken bevel in Stone).
function S.Panel(parent, opts)
  opts = opts or {}
  local side = opts.role == "side"
  local f = CreateFrame("Frame", nil, parent)
  f._bgTok = opts.bg or (side and C.side) or C.panel
  f._borderTok = opts.border or (side and C.sideBorder) or C.border
  f._line = opts.line
  f.bg = f:CreateTexture(nil, "BACKGROUND", nil, 0)
  f.bg:SetAllPoints()
  if (not opts.bg and not side) or opts.tex then
    f.tile = f:CreateTexture(nil, "BACKGROUND", nil, 1)
    f.tile:SetAllPoints()
  end
  f.edge = newEdge(f)
  S.Track(f, applyPanel)
  if opts.title then
    f.title = S.Heading(f, opts.title, "panel")
    f.title:SetPoint("TOPLEFT", f, "TOPLEFT", S.Space.m, -S.Space.s)
  end
  return f
end

-- ## Text -----------------------------------------------------------------------

local function applyText(fs)
  local c = fs._ahlColor
  if c then fs:SetTextColor(c[1], c[2], c[3]) end
  if fs._ahlShadow then
    if S.theme.shadow then
      fs:SetShadowOffset(1, -1)
      fs:SetShadowColor(0, 0, 0, 1)
    else
      fs:SetShadowOffset(0, 0)
    end
  end
end

-- Font string with a theme colour (a token table such as C.muted, or any colour) and, when `shadowed`,
-- the theme's text shadow; both follow theme changes.
local function bindText(fs, color, shadowed)
  fs._ahlColor, fs._ahlShadow = color, shadowed or nil
  S.Track(fs, applyText)
end
S.BindText = bindText

local function shadow(fs) bindText(fs, fs._ahlColor, true) end

-- Small uppercase heading (theme label colour, shadowed when the theme says so).
function S.Label(parent, text, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
  fs:SetJustifyH("LEFT")
  fs:SetWordWrap(false)
  bindText(fs, color or C.label, true)
  fs:SetText((text or ""):upper())
  return fs
end

-- Distance from a panel's top to its first content row: the title's top inset, its line, and the fixed gap under it
-- (S.HEAD_GAP). Follows the text size.
function S.HeadH()
  local _, size = S.Fonts.base:GetFont()
  return S.Space.s + math.ceil(size or 12) + 1 + S.HEAD_GAP
end

function S.Text(parent, font, justify, color)
  local fs = parent:CreateFontString(nil, "OVERLAY", font or S.FONT_SMALL)
  fs:SetJustifyH(justify or "LEFT")
  fs:SetWordWrap(false)
  if color then bindText(fs, color)
  elseif not font or font == S.FONT or font == S.FONT_SMALL or font == S.FONT_BIG or font:find("Highlight") then bindText(fs, C.text) end
  return fs
end

function S.Divider(parent, color, a)
  local t = parent:CreateTexture(nil, "ARTWORK")
  t:SetHeight(1)
  S.SetColor(t, color or C.gold, a or 0.25)
  return t
end

-- Heading of a block, one place for all three levels. Returns the font string, its rule (nil at "panel" and "sub") and
-- the height the heading takes (fs:BlockHeight() gives it again after a text size or theme change). opts: right (px the
-- rule stops short of the parent's right edge, default 0), rule = false (no rule), count (see SetCount). The caller
-- anchors the font string; the rule hangs 3 px under it and runs to the parent's right edge.
--   "panel"   sentence case in the base font and the label colour (AGB-460), no rule. fs.chip, a small muted font
--             string after it, holds the range or window ("· 30 days"); UI.FitRangeHeader fills it and UI.HeaderWidth
--             measures both.
--   "section" normal font in the head colour, a faint rule in the border colour; fs:SetCount(n) adds a muted count.
--   "sub"     label font in the accent colour, no rule.
function S.Heading(parent, text, level, opts)
  opts = opts or {}
  level = level or "panel"
  local fs, rule
  if level == "panel" then
    fs = parent:CreateFontString(nil, "OVERLAY", S.FONT)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    bindText(fs, C.label, true)
    fs:SetText(text or "")
    fs.chip = parent:CreateFontString(nil, "OVERLAY", S.FONT_SMALL)
    fs.chip:SetJustifyH("LEFT")
    fs.chip:SetWordWrap(false)
    bindText(fs.chip, C.muted)
    fs.chip:SetPoint("BOTTOMLEFT", fs, "BOTTOMRIGHT", 0, 1)
    fs.chip:SetText("")
  elseif level == "section" then
    fs = parent:CreateFontString(nil, "OVERLAY", S.FONT_NORMAL)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    bindText(fs, C.head, true)
    fs:SetText(text or "")
  else
    fs = parent:CreateFontString(nil, "OVERLAY", S.FONT_LABEL)
    fs:SetJustifyH("LEFT")
    fs:SetWordWrap(false)
    bindText(fs, C.accent, true)
    fs:SetText(text or "")
  end
  if level == "section" and opts.rule ~= false then
    rule = parent:CreateTexture(nil, "ARTWORK")
    rule:SetHeight(1)
    S.SetColor(rule, C.border, 0.5)
    rule:SetPoint("TOPLEFT", fs, "BOTTOMLEFT", 0, -3)
    rule:SetPoint("RIGHT", parent, "RIGHT", -(opts.right or 0), 0)
  end
  fs.rule = rule
  function fs:SetCount(n)
    if not self.count then
      self.count = S.Text(parent, S.FONT_SMALL, "LEFT", C.muted)
      self.count:SetPoint("LEFT", self, "RIGHT", 6, 0)
    end
    self.count:SetText(n ~= nil and ("· " .. tostring(n)) or "")
  end
  function fs:BlockHeight()
    local _, size = self:GetFont()
    return math.ceil((size or 12) * 1.2) + ((self.rule and self.rule:IsShown()) and 4 or 0)
  end
  if opts.count ~= nil then fs:SetCount(opts.count) end
  return fs, rule, fs:BlockHeight()
end

-- Fill for the selected row: gold gradient fading to the right, else a flat tint.
local function applySelectFill(tex)
  local c = C.gold
  if S.theme.rowSel == "gradient" and tex.SetGradient and CreateColor then
    tex:SetColorTexture(1, 1, 1, 1)
    local ok = pcall(tex.SetGradient, tex, "HORIZONTAL", CreateColor(c[1], c[2], c[3], 0.34), CreateColor(c[1], c[2], c[3], 0.02))
    if ok then return end
  end
  if tex.SetGradient and CreateColor then -- a flat gradient also replaces one left by a previous skin
    tex:SetColorTexture(1, 1, 1, 1)
    local flat = CreateColor(c[1], c[2], c[3], 0.14)
    if pcall(tex.SetGradient, tex, "HORIZONTAL", flat, flat) then return end
  end
  setColor(tex, c, 0.14)
end
function S.SelectFill(tex) S.Track(tex, applySelectFill) end

-- Lay frames out left to right inside parent (full height) by weight, re-run on resize. minW(i), when given, is the
-- least width frame i needs (px): a frame whose weighted share is narrower than that gets its minimum and the others
-- share what is left; when the minimums alone do not fit, every frame gets a part of the width in proportion to its
-- minimum. parent.Relayout() re-runs the layout (after the content changed); a text size change runs it too.
function S.SplitH(parent, frames, weights, gap, minW)
  gap = gap or 6
  local n = #frames
  local function layout()
    local w = parent:GetWidth()
    if not w or w <= 0 then return end
    local avail = w - gap * (n - 1)
    local fixed, need = {}, {}
    if minW then
      local sumNeed = 0
      for i = 1, n do need[i] = minW(i); sumNeed = sumNeed + need[i] end
      if sumNeed > avail then
        for i = 1, n do fixed[i] = math.floor(avail * need[i] / sumNeed) end
      else
        local changed = true
        while changed do
          changed = false
          local free, total = avail, 0
          for i = 1, n do
            if fixed[i] then free = free - fixed[i] else total = total + (weights[i] or 1) end
          end
          for i = 1, n do
            if not fixed[i] and free * (weights[i] or 1) / total < need[i] then fixed[i], changed = need[i], true end
          end
        end
      end
    end
    local free, total = avail, 0
    for i = 1, n do
      if fixed[i] then free = free - fixed[i] else total = total + (weights[i] or 1) end
    end
    local x = 0
    for i, fr in ipairs(frames) do
      local fw = fixed[i] or math.floor(free * (weights[i] or 1) / total)
      if i == n then fw = w - x end
      fr:ClearAllPoints()
      fr:SetPoint("TOPLEFT", parent, "TOPLEFT", x, 0)
      fr:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", x, 0)
      fr:SetWidth(fw)
      x = x + fw + gap
    end
  end
  parent:SetScript("OnSizeChanged", layout)
  parent.Relayout = layout
  if minW then S.OnTextSize(layout) end
  layout()
end

local CLEAR, DISABLED_EDGE = { 0, 0, 0, 0 }, { 1, 1, 1, 0.22 }

-- ## KPI tile -------------------------------------------------------------------

-- The accent bar sits inside the panel's border (2 px on an inset panel, 1 px on a flat one).
local function applyKpi(t)
  local w = S.theme.panel and S.theme.panel.w or 1
  t.accent:ClearAllPoints()
  t.accent:SetPoint("TOPLEFT", t, "TOPLEFT", w, -w)
  t.accent:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", w, w)
  setColor(t.accent, C[t._accent] or C.gold, 0.85)
end

-- tile:Set(label, valueText, subText, accentColourName)
-- Line height of a font object (the engine's 1.2 line spacing of its size).
local function lineH(font)
  local _, size = font:GetFont()
  return math.ceil((size or 12) * 1.2)
end

-- Label, value and sub line stack top to bottom: KPI_PAD (top, bottom, gap) for a stock tile, a short one and a
-- value-only one. Tile styles (tile:SetStyle): nil is the stock tile, "dense" the same lines with the short insets
-- whatever the height (a tile row), "value" a label and a value without the sub line (a narrow window).
-- The stock tile pads 10 top and bottom, 14 left and 12 right (AGB-459): the caption in the small font, the value in the kpi font.
local KPI_PAD = { full = { 10, 10, 2 }, short = { 6, 5, 1 }, value = { 5, 5, 1 } }
local KPI_LEFT, KPI_RIGHT = 14, 12
S.KPI_INSET = KPI_LEFT + KPI_RIGHT -- the text's room inside a tile is its width less this
local function kpiNeed(pad, noSub)
  return pad[1] + lineH(S.Fonts.small) + pad[3] + lineH(S.Fonts.kpi) + pad[2] + (noSub and 0 or pad[3] + lineH(S.Fonts.label))
end

-- Tile height that fits the text at the current text size: the theme's kpiH, taller when a bigger text size needs it.
-- style: see above; the dense and value styles are exactly as tall as their lines.
function S.KpiHeight(style)
  if style == "dense" then return kpiNeed(KPI_PAD.short) end
  if style == "value" then return kpiNeed(KPI_PAD.value, true) end
  local base = S.Metric("kpiH")
  if base < 70 then
    local need = kpiNeed(KPI_PAD.short)
    if need < 70 then return math.max(base, need) end
  end
  return math.max(base, kpiNeed(KPI_PAD.full))
end

function S.Kpi(parent)
  local t = S.Panel(parent)
  t.accent = t:CreateTexture(nil, "ARTWORK")
  t.accent:SetWidth(3)
  t.label = S.Text(t, S.FONT_SMALL, "LEFT", C.muted)
  t.value = S.Text(t, S.FONT_KPI, "LEFT", C.num)
  shadow(t.value)
  t.sub = S.Text(t, S.FONT_LABEL, "LEFT", C.muted)
  t.subMeasure = S.Text(t, S.FONT_LABEL) -- the short sub line's width, for MinWidth
  t.subMeasure:Hide()
  local function place() -- tighter insets on a short tile (layout.kpiH)
    local short = (t:GetHeight() or 0) > 0 and t:GetHeight() < 70
    local pad = t.style == "value" and KPI_PAD.value or (t.style == "dense" or short) and KPI_PAD.short or KPI_PAD.full
    local top, bottom, gap = unpack(pad)
    t.label:ClearAllPoints()
    t.label:SetPoint("TOPLEFT", t, "TOPLEFT", KPI_LEFT, -top)
    t.label:SetPoint("RIGHT", t, "RIGHT", -KPI_RIGHT, 0)
    t.value:ClearAllPoints()
    t.value:SetPoint("TOPLEFT", t, "TOPLEFT", KPI_LEFT, -(top + lineH(S.Fonts.small) + gap))
    t.value:SetPoint("RIGHT", t, "RIGHT", -KPI_RIGHT, 0)
    t.sub:ClearAllPoints()
    t.sub:SetPoint("BOTTOMLEFT", t, "BOTTOMLEFT", KPI_LEFT, bottom)
    t.sub:SetPoint("RIGHT", t, "RIGHT", -KPI_RIGHT, 0)
    t.sub:SetShown(t.style ~= "value")
    -- the short form of the sub line (Set's last argument) when the whole one is wider than the tile
    local sub = t._sub
    if sub then
      t.sub:SetText(sub)
      if t._shortSub and t.sub:GetUnboundedStringWidth() > (t:GetWidth() or 0) - KPI_LEFT - KPI_RIGHT then t.sub:SetText(t._shortSub) end
    end
  end
  place()
  t:SetScript("OnSizeChanged", place)
  function t:SetStyle(style)
    if self.style == style then return end
    self.style = style
    place()
  end
  function t:Set(label, value, sub, accent, shortSub)
    self.label:SetText(label or "")
    self.value:SetText(value or "")
    self._sub, self._shortSub = sub or "", shortSub
    self.sub:SetText(self._sub)
    if shortSub then place() end
    self._accent = accent
    setColor(self.accent, C[accent] or C.gold, 0.85)
    local row = self:GetParent()
    if row and row.Relayout then row.Relayout() end -- the row gives this tile the width its text needs
  end
  -- Width that shows the label, the value and the short sub line (Set's last argument) whole (the tile's insets
  -- included).
  function t:MinWidth()
    local function natural(fs) return (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0 end
    local short = 0
    if self._shortSub then self.subMeasure:SetText(self._shortSub); short = natural(self.subMeasure) end
    return math.ceil(math.max(natural(self.label), natural(self.value), short)) + KPI_LEFT + KPI_RIGHT + 1
  end
  S.Track(t.accent, function() applyKpi(t) end)
  return t
end

-- ## Badge ----------------------------------------------------------------------

-- Type pill, the label in the type's colour. The theme draws it outlined (badgeBg fill, a 1 px border in the colour)
-- or as a 20% tint of the colour with no border (theme.badge).
-- badge:SetKind("sold" | "bought" | ... | an Other kind ("quest", "loot", ...)).
function S.Badge(parent, w)
  local b = CreateFrame("Frame", nil, parent)
  b:SetSize(w or 62, 16)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = S.Border(b, C.grey)
  b.text = S.Text(b, S.FONT_LABEL, "CENTER")
  b.text:SetAllPoints()
  function b:SetKind(kind)
    self._kind = kind
    local k = S.KINDS[kind]
    local c = k and C[k.color] or C.grey
    if S.theme.badge == "outline" then
      setColor(self.bg, C.badgeBg)
      self.edge.SetColor(c)
    else
      setColor(self.bg, c, 0.20)
      self.edge.SetColor(CLEAR)
    end
    S.BindText(self.text, c)
    self.text:SetText(k and k.label or tostring(kind or ""))
  end
  S.Track(b, function(self) if self._kind ~= nil then self:SetKind(self._kind) end end)
  return b
end

-- Count badge on a button's top-right corner (AGB-482): the accent colour behind the number in the small font, sized
-- from the font height so it follows the text size and the skin. Hidden at 0, "99+" above 99. It rides the button's
-- top-right corner, within the room its row leaves above it, and its bottom edge stays above the middle of the button (the icon). badge:SetCount(n)
-- sets the number; badge:Pop() is the one-shot feedback for an add: the badge scales from 1.35 to 1 in 0.18 s (smoothing
-- OUT, about its centre) and a gold glow flashes over the button face (0 to 0.55 in 0.06 s, back to 0 in 0.24 s). A new Pop
-- while one runs starts over (Stop, Play), nothing queues; nothing loops.
function S.CountBadge(btn)
  local b = CreateFrame("Frame", nil, btn)
  b:SetFrameLevel(btn:GetFrameLevel() + 5)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = S.Border(b, C.bg)
  b.text = b:CreateFontString(nil, "OVERLAY", S.FONT_SMALL)
  b.text:SetPoint("CENTER", b, "CENTER", 0, 0)
  b.count = 0
  local function layout()
    local _, size = S.Fonts.small:GetFont()
    size = math.ceil(size or 11)
    -- How far the badge may rise above the button: the room its parent row leaves (2 px until it is laid out), at most 4.
    local parent, room = btn:GetParent(), 2
    local pt, bt = parent and parent.GetTop and parent:GetTop(), btn:GetTop()
    if pt and bt then room = math.max(0, math.min(4, math.floor(pt - bt + 0.5))) end
    -- Tall enough for the text, taller while the button's top half has room for it: its bottom edge stays above the
    -- middle of the button, where the icon is.
    local h = math.max(size, math.min(size + 4, math.floor((btn:GetHeight() or 22) / 2) - 1 + room))
    b:SetHeight(h)
    b:SetWidth(math.max(h, math.ceil(b.text:GetStringWidth() or 0) + 4))
    b:ClearAllPoints()
    b:SetPoint("TOPRIGHT", btn, "TOPRIGHT", 0, room)
  end
  function b:SetCount(n)
    self.count = n
    self:SetShown(n > 0)
    self.text:SetText(n > 99 and "99+" or tostring(n))
    layout()
  end
  S.OnTextSize(function() layout() end)
  btn:HookScript("OnSizeChanged", layout)
  S.Track(b, function(self)
    setColor(self.bg, C.gold)
    self.edge.SetColor(C.bg)
    self.text:SetTextColor(C.bg[1], C.bg[2], C.bg[3])
    layout()
  end)
  -- the pop: the badge's own scale, and a glow texture over the button face
  b.glow = btn:CreateTexture(nil, "OVERLAY", nil, 1)
  b.glow:SetAllPoints(btn)
  b.glow:SetBlendMode("ADD")
  b.glow:SetAlpha(0)
  S.Track(b.glow, function(g) g:SetColorTexture(C.gold[1], C.gold[2], C.gold[3], 1); g:SetAlpha(0) end)
  b.pop = b:CreateAnimationGroup()
  local sc = b.pop:CreateAnimation("Scale")
  sc:SetScaleFrom(1.35, 1.35)
  sc:SetScaleTo(1, 1)
  sc:SetDuration(0.18)
  sc:SetSmoothing("OUT")
  sc:SetOrigin("CENTER", 0, 0)
  b.flash = b.glow:CreateAnimationGroup()
  local up = b.flash:CreateAnimation("Alpha")
  up:SetFromAlpha(0); up:SetToAlpha(0.55); up:SetDuration(0.06); up:SetOrder(1)
  local down = b.flash:CreateAnimation("Alpha")
  down:SetFromAlpha(0.55); down:SetToAlpha(0); down:SetDuration(0.24); down:SetSmoothing("OUT"); down:SetOrder(2)
  function b:Pop()
    self.pop:Stop(); self.pop:Play()
    self.flash:Stop(); self.flash:Play()
  end
  b:Hide()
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

local LIT = 0.06
local function lit(b)
  b:SetHighlightTexture(WHITE, "ADD")
  local hl = b:GetHighlightTexture()
  if hl then hl:SetVertexColor(1, 1, 1, LIT) end
end

-- Height follows the theme's btnH while it still has the previous theme's value (callers that set their
-- own height keep it).
local function followHeight(b, new)
  local cur = b:GetHeight()
  if not b._skinH or not cur or math.abs(cur - b._skinH) < 0.5 then b:SetHeight(new) end
  b._skinH = new
end

-- Top-level nav tab: raised bronze button (pressed and gold when selected) or flat text with an underline.
local function navLook(b)
  local th = S.theme
  local raised = th.nav == "raised"
  b.fs:ClearAllPoints()
  b.fs:SetPoint("CENTER", b, "CENTER", 0, raised and 0 or 1)
  if raised and th.shadow then
    b.fs:SetShadowOffset(1, -1)
    b.fs:SetShadowColor(0, 0, 0, 1)
  else
    b.fs:SetShadowOffset(0, 0)
  end
  b:SetWidth(math.max(54, b.fs:GetStringWidth() + S.Metric("tabPad")))
  b:SetHeight(raised and th.btnH or (S.Metric("navH") - 2))
  local sel = b.selected
  b.bg:SetShown(raised)
  b.edge.SetShown(raised)
  if raised then
    setColor(b.bg, sel and C.btnSelBg or C.btnBg)
    if sel then b.edge.SetColors(C.btnDark, C.btnLight) else b.edge.SetColors(C.btnLight, C.btnDark) end
    b.under:Hide()
  else
    setColor(b.under, C.gold)
    b.under:SetShown(sel and true or false)
  end
  local c
  if raised then c = sel and C.btnSelFg or C.btnFg else c = sel and C.text or C.muted end
  b.fs:SetTextColor(c[1], c[2], c[3])
end

function S.NavTab(parent, text, onClick)
  local b = CreateFrame("Button", nil, parent)
  b._ahlOwnText = true
  b.fs = S.ButtonText(b, S.Fonts.normal, text)
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = newEdge(b)
  b.edge.Configure("bevel", 2, C.btnLight, C.btnDark)
  b.under = b:CreateTexture(nil, "ARTWORK")
  b.under:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 0)
  b.under:SetPoint("BOTTOMRIGHT", b, "BOTTOMRIGHT", -6, 0)
  b.under:SetHeight(2)
  lit(b)
  function b:SetSelected(sel) self.selected = sel and true or false; navLook(self) end
  S.OnTextSize(function() b:SetWidth(math.max(54, b.fs:GetStringWidth() + S.Metric("tabPad"))) end)
  S.Track(b, navLook)
  b:SetScript("OnClick", function(self) if onClick then onClick(self) end end)
  return b
end

-- Small button; doubles as a chip (SetSelected). One frame serves every theme: it is built from the stock
-- red template when the client has it (UIPanelButtonTemplate) and carries its own bevel/flat regions on
-- top. The theme's `btn` picks which set shows, for every button alike: "native" (the template's textures),
-- "raised" (bevelled bronze) or "flat". A primary action (S.ActionButton) is the same button drawn highlighted in
-- the theme's own style (raised: selected fill and gold text on a raised bevel; flat: accent fill; native: stock),
-- never another theme's look.
local function buttonLook(b)
  local th = S.theme
  local native = b.native and th.btn == "native" and true or false
  b.mode = native and "native" or (th.btn == "flat" and "flat" or "raised")
  for _, r in ipairs(b.nativeRegions) do r:SetAlpha(native and 1 or 0) end
  b.bg:SetShown(not native)
  b.edge.SetShown(not native)
  b.lit:SetShown(not native)
  if b.mode == "raised" then b.edge.Configure("bevel", 2, C.btnLight, C.btnDark)
  elseif b.mode == "flat" then b.edge.Configure("line", 1, C.border) end
  local font = native and S.Fonts.normal or S.Fonts.base
  b:SetNormalFontObject(font)
  -- The stock template swaps to its own fixed-size fonts on hover and when disabled: the label grew or shrank
  -- under the mouse and lost the text size. These are the addon's copies, at the text size.
  b:SetHighlightFontObject(S.Fonts.base)
  b:SetDisabledFontObject(S.Fonts.disable)
  b.fs:SetFontObject(font) -- also drops a colour set by a custom look
  b.fs:ClearAllPoints()
  b.fs:SetPoint("LEFT", b, "LEFT", b.padSide or 6, 0)
  b.fs:SetPoint("RIGHT", b, "RIGHT", -(b.padSide or 6), 0)
  b.fs:SetWordWrap(false) -- a label is one line: FitWidth widens the button, never a second line
  b.fs:SetJustifyH("CENTER")
  if b.autoH then followHeight(b, b.autoH == "compact" and S.Compact("btnH") or th.btnH) end
  if b.fit then b.fit() end -- the theme may swap the label font
  b:Restyle()
end

-- A secure button (the Disenchant helper's) is protected: the client blocks resizing it or moving its label in combat and
-- answers with ADDON_ACTION_BLOCKED ("Interface action failed because of an AddOn"). A skin change in a fight (Settings,
-- EllesmereUI changing its looks) leaves its look as it is; the end of the fight applies it.
local lookWaits = setmetatable({}, { __mode = "k" })
local function secureLook(b)
  if InCombatLockdown and InCombatLockdown() then lookWaits[b] = true; return end
  lookWaits[b] = nil
  buttonLook(b)
end
A.Events.Register("PLAYER_REGEN_ENABLED", function()
  for b in pairs(lookWaits) do protect(secureLook, b) end
end)

local function newButton(parent, text, w, h, onClick, action, secureName)
  local ok, b = pcall(CreateFrame, "Button", secureName, parent,
    secureName and "SecureActionButtonTemplate, UIPanelButtonTemplate" or "UIPanelButtonTemplate")
  b = ok and b or nil
  b = b or CreateFrame("Button", secureName, parent, secureName and "SecureActionButtonTemplate" or nil)
  b.native, b.action, b._ahlOwnText = ok and true or false, action, true
  b.nativeRegions = {}
  for _, r in ipairs({ b:GetRegions() }) do
    if r:GetObjectType() == "Texture" then b.nativeRegions[#b.nativeRegions + 1] = r end
  end
  -- h: nil follows the theme's btnH, "compact" the Goldmaking pages' S.Compact("btnH") (both re-height on a theme
  -- change); a number is fixed and needs a reason where it is passed.
  b.autoH = (h == nil and "theme") or (h == "compact" and "compact") or nil
  b:SetSize(w or 60, type(h) == "number" and h or (b.autoH == "compact" and S.Compact("btnH") or S.theme.btnH))
  b.bg = b:CreateTexture(nil, "BACKGROUND")
  b.bg:SetAllPoints()
  b.edge = newEdge(b)
  b.edge.Configure("bevel", 2, C.btnLight, C.btnDark)
  b.lit = b:CreateTexture(nil, "HIGHLIGHT")
  b.lit:SetAllPoints()
  b.lit:SetColorTexture(1, 1, 1, 0.06)
  b.lit:SetBlendMode("ADD")
  b.fs = S.ButtonText(b, S.Fonts.base, text)
  b.accent = "gold"
  function b:Restyle()
    local m = self.mode
    if m == "native" then
      if self.selected then self:LockHighlight() else self:UnlockHighlight() end
      if self.selected ~= nil and self.fs and self:IsEnabled() then -- a chip: off reads grey, on bright gold
        if self.selected then self.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) else self.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3]) end
      elseif self.tintSet and self.fs and self:IsEnabled() then -- see SetTint: the stock label is gold already
        local f = C[self.tint] or C[self.tintRest]
        if not f then
          local fo = S.Fonts.normal
          local r, g, b = fo and fo.GetTextColor and fo:GetTextColor()
          f = { r or C.gold[1], g or C.gold[2], b or C.gold[3] }
        end
        self.fs:SetTextColor(f[1], f[2], f[3])
      end
      return
    end
    self:UnlockHighlight()
    local c = C[self.accent] or C.gold
    local sel = self.selected or self.action
    if m == "raised" then
      local pressed = self.selected or self.down -- a chip that is on, or any button under the mouse, sits in
      if not self:IsEnabled() then
        setColor(self.bg, C.btnBg, 0.6); self.edge.SetColors(C.btnLight, C.btnDark) -- dim text, the frame stays
        self.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
      else
        setColor(self.bg, (sel or self.down) and C.btnSelBg or C.btnBg)
        if pressed then self.edge.SetColors(C.btnDark, C.btnLight) else self.edge.SetColors(C.btnLight, C.btnDark) end
        local f = sel and C.btnSelFg or (C[self.tint] or C.btnFg)
        self.fs:SetTextColor(f[1], f[2], f[3])
      end
    elseif not self:IsEnabled() then
      setColor(self.bg, C.text, 0.02); self.edge.SetColor(DISABLED_EDGE)
      self.fs:SetTextColor(C.dim[1], C.dim[2], C.dim[3])
    elseif sel then
      setColor(self.bg, c, 0.20); self.edge.SetColor(c)
      self.fs:SetTextColor(C.btnSelFg[1], C.btnSelFg[2], C.btnSelFg[3])
    else
      local f = C[self.tint] or C.btnFg
      setColor(self.bg, C.btnBg); self.edge.SetColor(C.btnLight)
      self.fs:SetTextColor(f[1], f[2], f[3])
    end
  end
  -- A colour for the label while the button is plain (a hint that something is waiting); nil: the theme's own.
  -- A native button's stock label is gold already, so a gold tint would show nothing there: `rest` is the colour it
  -- has while untinted (native only; the other styles' own plain colour stands out against the tint).
  function b:SetTint(name, rest) self.tint, self.tintRest, self.tintSet = name, rest, true; self:Restyle() end
  function b:SetSelected(sel) self.selected = sel and true or false; self:Restyle() end
  function b:SetAccent(name) self.accent = name; self:Restyle() end
  function b:SetLabel(t) self:SetText(t); if self.fit then self.fit() end end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(on) setEnabled(self, on); self:Restyle() end
  b:HookScript("OnMouseDown", function(self) self.down = true; if self.mode == "raised" then self:Restyle() end end)
  b:HookScript("OnMouseUp", function(self) self.down = false; if self.mode == "raised" then self:Restyle() end end)
  if not secureName then b:SetScript("OnClick", function(self, ...) if onClick then onClick(self, ...) end end) end -- a secure button keeps its own
  S.Track(b, secureName and secureLook or buttonLook)
  return b
end

function S.Button(parent, text, w, h, onClick) return newButton(parent, text, w, h, onClick, false) end

-- Primary action: a highlighted button in the theme's own button style (see newButton).
function S.ActionButton(parent, text, w, h, onClick) return newButton(parent, text, w, h, onClick, true) end

-- A primary action that is a secure button (SecureActionButtonTemplate, named so a key binding can click it): the same
-- look as S.ActionButton; its OnClick stays the template's, the caller sets attributes and PreClick/PostClick.
function S.SecureActionButton(parent, name, text, w, h) return newButton(parent, text, w, h, nil, true, name) end

-- Button width that follows its label: at least minW (the width it was designed at, so the normal text size
-- keeps it), wider when the label needs it (a bigger text size, a longer SetLabel). Re-fits after a text size
-- or theme change. The game can measure a label before its font is ready (first build, right after a text size
-- change) and report it short, so it is measured again on the next frame and whenever the button shows.
-- Returns the button.
function S.FitWidth(b, minW, pad)
  pad = pad or 16
  function b.fit()
    local fs = b.fs
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    b:SetWidth(math.max(minW, math.ceil(w or 0) + pad))
  end
  local function refit()
    b.fit()
    if C_Timer and C_Timer.After then C_Timer.After(0, b.fit) end
  end
  S.OnTextSize(refit)
  b:HookScript("OnShow", b.fit)
  refit()
  return b
end

-- The chevron (the down arrow): UI-SortArrow is 16 x 8 with the arrow in columns 1 to 7 and rows 0 to 6 (row 7 is a faint
-- fringe, the rest clear), pointing down as it is. The crop is the arrow's own 7 x 7 pixels, so it sits centred in its box
-- whatever the box is anchored to, and turns about its centre (AGB-617: the whole texture put the arrow low and left in an
-- 8 x 7 box). Returns the texture; the caller anchors it and colours it.
local CHEV_W, CHEV_H = 7, 7
function S.Chevron(parent)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetTexture("Interface\\Buttons\\UI-SortArrow")
  t:SetTexCoord(1 / 16, 8 / 16, 0, 7 / 8)
  t:SetSize(CHEV_W, CHEV_H)
  return t
end

-- Dropdown in the skin's button style: a button labelled with the picked entry that opens a radio menu. The label stays
-- centred, as on any button, in a box with the same room on both sides: the room the chevron (the down arrow, button
-- text colour; gold on a native button) takes at the right edge (AGB-476). So the text sits where it would without the
-- chevron and a long label truncates before it, on both sides. The chevron is inset from the edge by CHEV_PAD, more than
-- the skin's bevel: the native button's rounded red cap takes about 4 px, the bronze bevel 2 and the flat line 1 (AGB-617).
-- opts: width, items() -> { { value, text, short }, ... }, get() -> current value, set(value), fit (true: the button grows to its
-- widest choice and the chevron, never under width, so no label truncates in a longer locale or a bigger text size). An item
-- { title = text } is a heading in the menu, not a choice. An item's short (optional) is its label on the button while its
-- text does not fit there (measured again when the button's size or the text size changes); the menu keeps the text.
-- dd.frame is the button (dd.frame.chev the chevron) and dd.Update() redraws its label (call it when the value or the
-- choices changed elsewhere).
local CHEV_PAD = { native = 7, raised = 4, flat = 4 } -- by button mode (b.mode); the label's room is the same on every skin
local CHEV_SIDE = 16
function S.Dropdown(parent, opts)
  local dd = {}
  local b = S.Button(parent, "", opts.width, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, it in ipairs(opts.items()) do
        if it.title then root:CreateTitle(it.title)
        else root:CreateRadio(it.text, function() return opts.get() == it.value end, function() opts.set(it.value) end) end
      end
    end)
  end)
  dd.frame = b
  b.dropdown = dd
  b.chev = S.Chevron(b)
  local function place() -- the chevron's inset follows the skin's button style
    local pad = CHEV_PAD[b.mode] or CHEV_PAD.raised
    if b.chevPad == pad then return end
    b.chevPad = pad
    b.chev:ClearAllPoints()
    b.chev:SetPoint("RIGHT", b, "RIGHT", -pad, 0)
  end
  b.padSide = CHEV_SIDE -- the room each side of the label: clear of the chevron, and symmetric
  place()
  b.fs:ClearAllPoints()
  b.fs:SetPoint("LEFT", b, "LEFT", b.padSide, 0)
  b.fs:SetPoint("RIGHT", b, "RIGHT", -b.padSide, 0)
  b.fs:SetJustifyH("CENTER")
  local restyle = b.Restyle
  function b:Restyle() -- runs on every skin change and state change: the chevron follows the label
    restyle(self)
    place()
    local c = (not self:IsEnabled()) and C.dim or (self.mode == "native" and C.gold or C.btnFg)
    self.chev:SetVertexColor(c[1], c[2], c[3])
  end
  b:Restyle()
  local faceText, faceShort -- the picked item's text and short
  local function showFace()
    b:SetText(faceText)
    if not faceShort then return end
    local fs = b.fs
    local w = fs:GetWidth() or 0
    local tw = (fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()) or 0
    if w > 0 and tw > w then b:SetText(faceShort) end
  end
  local function refit() if faceShort then showFace() end end -- a caller's own SetText stays without a short
  function dd.Update()
    local cur, label, short, widest = opts.get(), "", nil, 0
    for _, it in ipairs(opts.items()) do
      if it.value ~= nil and it.value == cur then label, short = it.text, it.short end
      if opts.fit and it.text then
        b.fs:SetText(it.text)
        widest = math.max(widest, (b.fs.GetUnboundedStringWidth and b.fs:GetUnboundedStringWidth() or b.fs:GetStringWidth()) or 0)
      end
    end
    if opts.fit then b:SetWidth(math.max(opts.width or 0, math.ceil(widest) + 2 * b.padSide)) end
    faceText, faceShort = label, short
    showFace()
  end
  if opts.fit then
    S.OnTextSize(function()
      dd.Update()
      if C_Timer and C_Timer.After then C_Timer.After(0, dd.Update) end -- the font may measure short until it is ready
    end)
    b:HookScript("OnShow", dd.Update)
  else
    S.OnTextSize(function()
      refit()
      if C_Timer and C_Timer.After then C_Timer.After(0, refit) end -- the font may measure short until it is ready
    end)
  end
  b:HookScript("OnSizeChanged", refit)
  dd.Update()
  return dd
end

-- Esc: the client hides every shown frame named in UISpecialFrames at once. A frame that Esc closes and that dialogs
-- open over (the window) registers with S.EscapeCloses; while a named dialog is shown its slot names no frame, so Esc
-- closes the dialog alone. The slot is renamed in place, which leaves the other entries where they are, and named
-- again a frame after the last dialog hides: the same Esc is still walking the list when the dialog's OnHide runs.
local escNames, escShown = {}, {}
local function escOff(name) return "AGBEscOff" .. name end -- names no frame
local function escSlots(on)
  for name in pairs(escNames) do
    local from, to = on and escOff(name) or name, on and name or escOff(name)
    for i, v in ipairs(UISpecialFrames) do if v == from then UISpecialFrames[i] = to end end
  end
end
local function escRestore() if not next(escShown) then escSlots(true) end end
local function escTrack(d, shown)
  local was = next(escShown) ~= nil
  escShown[d] = shown or nil
  local now = next(escShown) ~= nil
  if now and not was then escSlots(false)
  elseif was and not now then
    if C_Timer and C_Timer.After then C_Timer.After(0, escRestore) else escRestore() end
  end
end

function S.EscapeCloses(name)
  escNames[name] = true
  table.insert(UISpecialFrames, next(escShown) and escOff(name) or name)
end

-- A named frame that opens over the window (a dialog, the Tooltip Editor): while it is shown, Esc closes it alone.
function S.EscapeClosesAlone(d, name)
  table.insert(UISpecialFrames, name)
  d:HookScript("OnShow", function(self) escTrack(self, true) end)
  d:HookScript("OnHide", function(self) escTrack(self, false) end)
  escTrack(d, d:IsShown())
end

-- Standalone dialog in the skin: a panel with a title (d:SetTitle) and a Close button over everything; Esc closes it
-- (and only it) when it has a name. Content anchors to d below the 30 px title row.
function S.Dialog(name, w, h, title)
  local d = CreateFrame("Frame", name, UIParent)
  d:SetSize(w, h)
  d:SetPoint("CENTER")
  d:SetFrameStrata("FULLSCREEN_DIALOG")
  d:EnableMouse(true)
  S.SkinRoot(d)
  -- A frame's own FontStrings draw under its child frames, so the panel sits one level below the dialog: callers'
  -- labels, help and error text (regions of d) draw over it, and their child frames start above d.
  d:SetFrameLevel(10)
  d.panel = S.Panel(d, { title = title or "", bg = C.dialog, tex = true })
  d.panel:SetAllPoints(d)
  d.panel:SetFrameLevel(d:GetFrameLevel() - 1)
  d.closeButton = S.Button(d, L["Close"], 70, nil, function() d:Hide() end)
  d.closeButton:SetPoint("TOPRIGHT", d, "TOPRIGHT", -8, -6)
  function d:SetTitle(t) self.panel.title:SetText(t or "") end
  if name then S.EscapeClosesAlone(d, name) end
  return d
end

-- Flow toolbar: the one layout for a row of buttons that may not fit its width (Goldmaking's sub-tabs, the nav's
-- time range, the Auction House panel's tabs, the Market filter block). Its More menu has no title row.
--   flow = S.Flow(host, { gap = 4, rowGap = 4, maxLines = 2, moreLabel = "More" })
--   flow:Set(items)       items in display order: { b = button (FitWidth), label = "Plan", selected = fn() -> bool
--                         (a radio entry in the menu) , pick = fn() (the menu entry's action), order = number (optional:
--                         the menu lists entries by it, folded and extra together), lead = number (optional: extra gap
--                         before the button when it is not first on its line, to set a different kind of button apart),
--                         rule = texture (optional: a divider centred in that gap, shown only while the gap is) }
--   flow:Fit(width, o)    lays the buttons out from the host's top left (o.x, o.y; o.align = "right" to end at the
--                         right edge) and returns the height used. Buttons that do not fit wrap onto the next line, up
--                         to maxLines; what does not fit even then folds into the flow.more button, whose menu lists
--                         it (flow.hidden), then o.extra (entries that are always in the menu, same shape as items
--                         without b; they keep the button up). o.reserve keeps that much of the first line's right end free (a
--                         primary action beside the buttons).
--   flow.lines, flow.hidden (folded items), flow.more (the button; selected while a folded or extra entry is)
function S.Flow(host, opts)
  opts = opts or {}
  local flow = { host = host, gap = opts.gap or 4, rowGap = opts.rowGap or 4, maxLines = opts.maxLines or 2, items = {},
    hidden = {}, extra = {}, lines = 0 }
  if opts.wrap then
    -- wrap only: any number of lines, no More button, nothing folds; a button (or check) wider than the line is cut
    -- to it. Visibility stays the caller's (hidden buttons take no room). Items need only `b`.
    flow.maxLines = math.huge
    flow.more = CreateFrame("Frame", nil, host)
    flow.more:Hide()
    function flow.more:SetSelected() end
  else
    flow.more = S.FitWidth(S.Button(host, opts.moreLabel or L["More"], 54, opts.btnH, function(self) flow:OpenMenu(self) end), 54)
    flow.more:Hide()
  end
  function flow:Set(items) self.items = items end

  function flow:OpenMenu(owner)
    local list = {}
    for _, e in ipairs(self.hidden) do list[#list + 1] = e end
    for _, e in ipairs(self.extra) do list[#list + 1] = e end
    if list[1] and list[1].order then table.sort(list, function(a, b) return a.order < b.order end) end
    UI.OpenMenu(owner, function(_, root)
      for _, e in ipairs(list) do
        if e.selected then root:CreateRadio(e.label, e.selected, e.pick) else root:CreateButton(e.label, e.pick) end
      end
    end)
  end

  function flow:Fit(width, o)
    o = o or {}
    if not width or width <= 0 then width = math.huge end -- not laid out yet: one wide line, fitted again on resize
    local gap, rowGap, maxLines = self.gap, self.rowGap, self.maxLines
    local items = self.items
    if opts.wrap then
      items = {}
      for _, it in ipairs(self.items) do
        if it.b:IsShown() then
          if it.b:GetWidth() > width then it.b:SetWidth(width) end
          items[#items + 1] = it
        end
      end
    end
    local more = self.more
    local moreW = more:GetWidth()
    self.extra = o.extra or {}
    local function try(reserveMore)
      local lines, cur, x, hiddenFrom = {}, {}, 0, nil
      local function limit(n)
        local lim = width
        if n == 1 then lim = lim - (o.reserve or 0) end
        if reserveMore and n == maxLines then lim = lim - moreW - gap end
        return lim
      end
      for i, it in ipairs(items) do
        local w = it.b:GetWidth()
        local n = #lines + 1
        if x + (#cur > 0 and gap + (it.lead or 0) or 0) + w > limit(n) then
          if #cur > 0 and n < maxLines then
            lines[n] = cur
            cur, x, n = {}, 0, n + 1
          end
          if x + (#cur > 0 and gap + (it.lead or 0) or 0) + w > limit(n) then hiddenFrom = i; break end -- not even alone on a fresh line, or no line left: fold
        end
        x = x + (#cur > 0 and gap + (it.lead or 0) or 0) + w
        cur[#cur + 1] = it
      end
      if #cur > 0 or hiddenFrom then lines[#lines + 1] = cur end -- an empty last line still carries the More button
      return lines, hiddenFrom
    end
    local needMore = #self.extra > 0
    local lines, hiddenFrom = try(needMore)
    if hiddenFrom and not needMore then lines, hiddenFrom = try(true) end
    self.hidden = {}
    for i, it in ipairs(items) do
      local folded = hiddenFrom ~= nil and i >= hiddenFrom
      it.b:SetShown(not folded)
      if folded then self.hidden[#self.hidden + 1] = it end
    end
    local showMore = hiddenFrom ~= nil or needMore
    local rowH = showMore and more:GetHeight() or 0
    for _, it in ipairs(items) do rowH = math.max(rowH, it.b:GetHeight()) end
    local selectedHidden = false
    for _, list in ipairs({ self.hidden, self.extra }) do
      for _, it in ipairs(list) do if it.selected and it.selected() then selectedHidden = true end end
    end
    more:SetSelected(selectedHidden)
    more:SetShown(showMore)
    if #lines == 0 then lines[1] = {} end
    local ox, oy = o.x or 0, o.y or 0
    for n, line in ipairs(lines) do
      local y = oy + (n - 1) * (rowH + rowGap)
      local lineW = 0
      for k, it in ipairs(line) do lineW = lineW + it.b:GetWidth() + gap + (k > 1 and it.lead or 0) end
      if showMore and n == #lines then lineW = lineW + moreW + gap end
      lineW = math.max(0, lineW - gap)
      local x = o.align == "right" and (ox + math.max(0, width - lineW)) or ox
      if width == math.huge and o.align == "right" then x = ox end
      local function put(b)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", host, "TOPLEFT", x, -(y + math.floor((rowH - b:GetHeight()) / 2)))
        x = x + b:GetWidth() + gap
      end
      for k, it in ipairs(line) do
        if k > 1 then x = x + (it.lead or 0) end
        put(it.b)
        if it.rule then
          it.rule:ClearAllPoints()
          it.rule:SetPoint("CENTER", it.b, "LEFT", -(gap + (it.lead or 0)) / 2, 0)
          it.rule:SetShown(k > 1)
        end
      end
      if showMore and n == #lines then put(more) end
    end
    self.lines = #lines
    self.rowH = rowH
    return #lines * rowH + (#lines - 1) * rowGap
  end

  return flow
end

-- Check button for toolbars, headers and the Settings page: a small box (field colours, the gold token as the tick)
-- and a label that fits it. b:SetChecked(on) / b:GetChecked() only draw; onClick(b) decides what a click means. The
-- width follows the label through text size and skin changes; font defaults to S.Fonts.base. wrapW: the button is
-- that wide and the label wraps inside it (the height follows the lines); b:SetWrapWidth(w, pad) changes it, pad
-- keeping that much room free left of the box. boxRight (with wrapW): a settings row, the label on the left in the
-- text colour and the box at the right edge. pill: the box is a switch instead, a track with a knob that sits right
-- (gold) while checked and left (dim) while not.
function S.Check(parent, text, onClick, font, wrapW, boxRight, pill)
  local b = CreateFrame("Button", nil, parent)
  b._ahlOwnText = true
  font = font or S.Fonts.base
  b.fs = S.ButtonText(b, font, text)
  b.box = CreateFrame("Frame", nil, b)
  b.box:SetSize(pill and 26 or 14, 14)
  b.box:SetPoint("LEFT", b, "LEFT", 3, 0)
  b.box.bg = b.box:CreateTexture(nil, "BACKGROUND")
  b.box.bg:SetAllPoints()
  S.SetColor(b.box.bg, C.field)
  b.box.edge = S.Border(b.box, C.fieldEdge)
  b.tick = b.box:CreateTexture(nil, "ARTWORK")
  if pill then b.tick:SetSize(8, 8) else
    b.tick:SetPoint("TOPLEFT", b.box, "TOPLEFT", 3, -3)
    b.tick:SetPoint("BOTTOMRIGHT", b.box, "BOTTOMRIGHT", -3, 3)
  end
  S.SetColor(b.tick, C.gold)
  b.pill = pill and true or nil
  b.fs:ClearAllPoints()
  b.fs:SetPoint("LEFT", b.box, "RIGHT", 5, 0)
  b.fs:SetJustifyH("LEFT")
  local padR, boxW = 0, pill and 26 or 14
  if wrapW then
    b.box:ClearAllPoints()
    b.fs:ClearAllPoints()
    if boxRight then
      b.box:SetPoint("TOPRIGHT", b, "TOPRIGHT", -3, -4)
      b.fs:SetPoint("TOPLEFT", b, "TOPLEFT", 2, -4)
    else
      b.box:SetPoint("TOPLEFT", b, "TOPLEFT", 3, -4)
      b.fs:SetPoint("TOPLEFT", b, "TOPLEFT", 22, -4)
    end
    b.fs:SetWidth(wrapW - 12 - boxW)
    b.fs:SetWordWrap(true)
  end
  lit(b)
  local function look()
    local on = b:IsEnabled()
    local c = on and C.fieldEdge or C.dim
    if pill then
      b.tick:Show()
      b.tick:ClearAllPoints()
      b.tick:SetPoint(b.checked and "RIGHT" or "LEFT", b.box, b.checked and "RIGHT" or "LEFT", b.checked and -3 or 3, 0)
      if b.checked then S.SetColor(b.box.bg, C.gold, on and 0.35 or 0.15) else S.SetColor(b.box.bg, C.field) end
      if b.checked and on then c = C.gold end
      S.SetColor(b.tick, on and (b.checked and C.gold or C.muted) or C.dim)
    else
      b.tick:SetShown(b.checked and true or false)
      S.SetColor(b.tick, on and C.gold or C.dim)
    end
    b.box.edge.SetColor(c)
    c = on and ((b.checked or boxRight) and C.text or C.muted) or C.dim
    b.fs:SetTextColor(c[1], c[2], c[3])
    local hl = b:GetHighlightTexture()
    -- the vertex colour's alpha, not SetAlpha: a texture has one alpha, and SetAlpha(1) makes the highlight a solid white bar
    if hl then hl:SetVertexColor(1, 1, 1, on and LIT or 0) end
    if not wrapW then followHeight(b, S.theme.btnH) end
  end
  local function fit()
    local fs = b.fs
    if wrapW then
      b:SetWidth(wrapW)
      b.fs:SetWidth(wrapW - 12 - boxW - padR)
      b:SetHeight(math.max(S.theme.btnH, math.ceil(fs:GetStringHeight() or 0) + 8))
      return
    end
    local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
    b:SetWidth(3 + boxW + 5 + math.ceil(w or 0) + 6)
  end
  function b:SetChecked(on) self.checked = on and true or false; look() end
  function b:GetChecked() return self.checked and true or false end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(on) setEnabled(self, on); look() end
  function b:SetLabel(t) self:SetText(t); fit() end
  function b:SetWrapWidth(w, pad) wrapW, padR = w, pad or 0; fit() end
  S.OnTextSize(fit)
  S.Track(b, function() look(); fit() end)
  b:SetScript("OnClick", function(self) if self:IsEnabled() and onClick then onClick(self) end end)
  return b
end

-- Icon button: a bare icon (texture path, file id or atlas name) of `size` px, no chrome. Tinted `dim` at rest, `gold`
-- while on (b:SetOn(true)) or hovered, `muted` at 40% when disabled (b:SetEnabled(false)); every tint is a token, re-applied
-- on a theme change. opts.fixed: the fixed Blizzard tints instead (grey at rest, Blizzard gold on or hovered), for a
-- helper under the Fixed Blizzard Rule. Pass `button` to dress an existing Button (it keeps its own size and look); the
-- icon is centred on it. b.icon is the texture. Add a tooltip with b:HookScript("OnEnter"/"OnLeave", ...), never
-- SetScript, which would drop the hover tint. Returns the button.
local ICON_FIXED = { rest = { 0.8, 0.8, 0.8 }, on = { 1, 0.82, 0 }, off = { 0.5, 0.5, 0.5 } }
function S.IconButton(parent, icon, size, onClick, button, opts)
  local b = button or CreateFrame("Button", nil, parent)
  if not button then b:SetSize(size, size) end
  b.icon = b:CreateTexture(nil, "OVERLAY")
  b.icon:SetSize(size, size)
  b.icon:SetPoint("CENTER", b, "CENTER", 0, 0)
  if type(icon) == "string" and not icon:find("[\\/]") and b.icon.SetAtlas then b.icon:SetAtlas(icon) else b.icon:SetTexture(icon) end
  local fixed = opts and opts.fixed
  local function look()
    local on = b:IsEnabled()
    local c
    if fixed then c = (not on) and ICON_FIXED.off or ((b.on or b.hover) and ICON_FIXED.on or ICON_FIXED.rest)
    else c = (not on) and C.muted or ((b.on or b.hover) and C.gold or C.dim) end
    b.icon:SetVertexColor(c[1], c[2], c[3])
    b.icon:SetAlpha((on or fixed) and 1 or 0.4) -- fixed: the stock grey, as Blizzard dims its own
  end
  function b:SetOn(on) self.on = on and true or false; look() end
  local setEnabled = b.SetEnabled
  function b:SetEnabled(on) setEnabled(self, on); look() end
  b:HookScript("OnEnter", function(self) self.hover = true; look() end)
  b:HookScript("OnLeave", function(self) self.hover = false; look() end)
  if onClick then b:SetScript("OnClick", function(self, ...) onClick(self, ...) end) end
  S.Track(b, look)
  return b
end

local SEARCH_DELAY = 0.15

-- Search box: dark field with a placeholder. box:SetText/GetText; box.edit is the EditBox.
-- onChange(text) runs `delay` seconds (default SEARCH_DELAY) after the last keystroke, so a page searches once per
-- pause instead of once per letter. It runs at once for Enter, a cleared box, text set by code (box:SetText) and
-- delay = 0.
function S.SearchBox(parent, placeholder, onChange, delay)
  local f = CreateFrame("Frame", nil, parent)
  f:SetHeight(S.theme.btnH)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  S.SetColor(f.bg, C.field)
  f.edge = S.Border(f, C.fieldEdge)
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 8, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 0)
  e:SetFontObject(S.Fonts.base)
  e:SetAutoFocus(false)
  e:SetMaxLetters(64)
  local ph = S.Text(f, S.FONT, "LEFT", C.dim)
  ph:SetPoint("LEFT", f, "LEFT", 8, 0)
  ph:SetText(placeholder or L["Search"])
  e.placeholder = ph
  local function sync()
    local has = (e:GetText() or "") ~= ""
    ph:SetShown(not has)
    f.edge.SetColor(e:HasFocus() and C.gold or C.fieldEdge)
  end
  local wait = delay or SEARCH_DELAY
  local stamp, pending = 0, false
  local function run()
    stamp, pending = stamp + 1, false
    onChange(e:GetText() or "")
  end
  e:HookScript("OnTextChanged", function(self, user)
    sync()
    if not onChange then return end
    if not user or wait <= 0 or (self:GetText() or "") == "" or not (C_Timer and C_Timer.After) then return run() end
    stamp, pending = stamp + 1, true
    local mine = stamp
    C_Timer.After(wait, function() if stamp == mine then run() end end)
  end)
  e:HookScript("OnEnterPressed", function() if pending then run() end end)
  e:HookScript("OnHide", function() if pending then run() end end) -- a hidden box keeps what was typed, not a timer
  e:HookScript("OnEditFocusGained", sync)
  e:HookScript("OnEditFocusLost", sync)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  f.edit = e
  function f:SetText(t) e:SetText(t or ""); sync() end
  function f:GetText() return e:GetText() or "" end
  S.Track(f, function(self) followHeight(self, S.theme.btnH) end)
  return f
end

-- A read-only one-line field holding text to copy (a link): clicking selects all, so Ctrl+C copies it, and typing
-- puts the text back. box.edit is the EditBox; box:SetValue(text) changes the text it holds.
function S.LinkBox(parent, w, text)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(w, S.theme.btnH)
  f.bg = f:CreateTexture(nil, "BACKGROUND")
  f.bg:SetAllPoints()
  S.SetColor(f.bg, C.field)
  f.edge = S.Border(f, C.fieldEdge)
  local e = CreateFrame("EditBox", nil, f)
  e:SetPoint("TOPLEFT", f, "TOPLEFT", 8, 0)
  e:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -8, 0)
  e:SetFontObject(S.Fonts.base)
  e:SetAutoFocus(false)
  e:SetText(text)
  e:SetCursorPosition(0)
  e:HookScript("OnEditFocusGained", function(self) f.edge.SetColor(C.gold); self:HighlightText() end)
  e:HookScript("OnEditFocusLost", function(self) f.edge.SetColor(C.fieldEdge); self:HighlightText(0, 0) end)
  e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
  e:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  e:SetScript("OnTextChanged", function(self, user)
    if user then self:SetText(text); self:HighlightText() end
  end)
  e.readOnly = true -- typing puts the text back; the layout scan lets its one line run past the box (it scrolls)
  f.edit = e
  function f:SetValue(t)
    text = t
    e:SetMaxLetters(0) -- no cap: a GitHub link runs to thousands of characters
    e:SetText(t)
    e:SetCursorPosition(0)
  end
  S.Track(f, function(self) followHeight(self, S.theme.btnH) end)
  return f
end

-- ## Standalone window chrome ---------------------------------------------------

-- Title plaque: a tab that straddles the top edge of a frame, styled by theme.plaque:
--   fill = { top, bottom }   vertical gradient (a flat colour when the client has no gradients)
--   tex = { paths, tint }    optional tiled Blizzard texture over the fill
--   edge = "bevel" | "line", light / dark (bevel) or border (line), w = px width (default 2 / 1)
--   trim                     optional inner hairline colour
--   text                     title colour; h = height
local PLAQUE_FALLBACK = {
  fill = { { 0.14, 0.15, 0.17, 1 }, { 0.07, 0.08, 0.09, 1 } }, edge = "line", border = { 0.5, 0.42, 0.22, 1 },
  text = { 0.93, 0.76, 0.33, 1 },
}

-- The plaque's frame look (fill, grain, edge) on p, which plaqueRegions built. p._inside: the stock tooltip border
-- sits on p's edges and the fill shrinks inside it; otherwise the fill covers p and the border reaches past it.
local function applyPlaqueLook(p)
  local sp = S.theme.plaque or PLAQUE_FALLBACK
  local top, bottom = sp.fill[1], sp.fill[2]
  setColor(p.bg, bottom)
  local grad = false
  if p.grad.SetGradient and CreateColor then
    p.grad:SetColorTexture(1, 1, 1, 1)
    grad = pcall(p.grad.SetGradient, p.grad, "VERTICAL", CreateColor(bottom[1], bottom[2], bottom[3], bottom[4] or 1),
      CreateColor(top[1], top[2], top[3], top[4] or 1))
  end
  if grad then p.grad:Show() else p.grad:Hide(); setColor(p.bg, top) end
  S.TileSpec(p.tile, sp.tex)
  local tip = sp.edge == "tooltip"
  if tip and not p.tip and BackdropTemplateMixin then -- the stock grey studded tooltip border, made once
    local o = p._inside and 0 or 3
    p.tip = CreateFrame("Frame", nil, p, "BackdropTemplate")
    p.tip:SetPoint("TOPLEFT", -o, o); p.tip:SetPoint("BOTTOMRIGHT", o, -o)
    p.tip:SetBackdrop({ edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border", edgeSize = 16 })
  end
  if p.tip then
    p.tip:SetShown(tip)
    if tip then local b = sp.border or { 0.6, 0.6, 0.6, 1 }; p.tip:SetBackdropBorderColor(b[1], b[2], b[3], b[4] or 1) end
  end
  if p._inside then
    local i = (tip and p.tip) and 3 or 0
    for _, t in ipairs({ p.bg, p.grad, p.tile }) do
      t:ClearAllPoints(); t:SetPoint("TOPLEFT", i, -i); t:SetPoint("BOTTOMRIGHT", -i, i)
    end
  end
  p.edge.SetShown(not (tip and p.tip))
  if tip and p.tip then
    -- border drawn by p.tip
  elseif sp.edge == "bevel" then
    p.edge.Configure("bevel", sp.w or 2, sp.light, sp.dark, sp.trim and (sp.w or 2) or nil, sp.trim)
  else
    p.edge.Configure("line", sp.w or 1, sp.border, nil, sp.trim and (sp.w or 1) or nil, sp.trim)
  end
  return sp
end

local function plaqueRegions(p)
  p.bg = p:CreateTexture(nil, "BACKGROUND", nil, 0)
  p.bg:SetAllPoints()
  p.grad = p:CreateTexture(nil, "BACKGROUND", nil, 1)
  p.grad:SetAllPoints()
  p.tile = p:CreateTexture(nil, "BACKGROUND", nil, 2)
  p.tile:SetAllPoints()
  p.edge = newEdge(p)
end

local function applyPlaque(p)
  local sp = applyPlaqueLook(p)
  p.text._ahlColor = sp.text
  p.text._ahlShadow = true
  applyText(p.text)
  p:SetHeight(sp.h or 26)
  if p.SetText and p.text:GetText() then p:SetText(p.text:GetText()) end -- re-size for this theme
end

-- The caller anchors it. plaque:SetText(t) sizes it to the text, at least minWidth wide.
function S.Plaque(f, minWidth)
  local p = CreateFrame("Frame", nil, f)
  p:SetFrameLevel(f:GetFrameLevel() + 10)
  plaqueRegions(p)
  p.text = p:CreateFontString(nil, "OVERLAY", S.FONT_NORMAL)
  p.text:SetPoint("CENTER", p, "CENTER", 0, 0)
  function p:SetText(t)
    self.text:SetText(t or "")
    local sp = S.theme.plaque or {}
    self:SetWidth(math.max(sp.minW or minWidth or 220, (self.text:GetStringWidth() or 0) + (sp.pad or 56)))
  end
  S.Track(p, applyPlaque)
  return p
end

-- A frame in the title plaque's look of the active skin, without its text, its border inside the frame (the alert
-- cards). Follows skin changes. The caller anchors it.
function S.PlaqueFrame(parent)
  local p = CreateFrame("Frame", nil, parent)
  p._inside = true
  plaqueRegions(p)
  S.Track(p, applyPlaqueLook)
  return p
end

-- Flat chrome (theme.chrome.flat): the template's own textures and chrome frames (border, backgrounds, title
-- bar, close button) fade out, and the window gets a flat fill, a 1 px edge and a slim title bar (layout.titleH)
-- with the logo (the corner medallion over the window's top-left corner, docked by the window), a left-aligned title
-- (f.flatTitle) and a flat close button. Built on first use, then shown or hidden; the faded regions come back when
-- the theme has no flat chrome.
local function applyFlatChrome(f, on)
  local fc = f.flatChrome
  if not fc then
    if not on then return end
    fc = { faded = {} }
    for _, r in ipairs({ f:GetRegions() }) do
      if r:GetObjectType() == "Texture" then fc.faded[#fc.faded + 1] = r end
    end
    for _, k in ipairs({ "NineSlice", "Bg", "TitleBg", "TopTileStreaks", "TitleContainer", "PortraitContainer" }) do
      if f[k] and f[k].SetAlpha then fc.faded[#fc.faded + 1] = f[k] end
    end
    fc.bg = f:CreateTexture(nil, "BACKGROUND", nil, -8)
    fc.bg:SetAllPoints()
    S.SetColor(fc.bg, C.bg)
    fc.bar = f:CreateTexture(nil, "BACKGROUND", nil, -7)
    fc.bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
    fc.bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
    S.SetColor(fc.bar, C.navBg)
    fc.rule = f:CreateTexture(nil, "BORDER")
    fc.rule:SetPoint("TOPLEFT", fc.bar, "BOTTOMLEFT", 0, 0)
    fc.rule:SetPoint("TOPRIGHT", fc.bar, "BOTTOMRIGHT", 0, 0)
    fc.rule:SetHeight(1)
    S.SetColor(fc.rule, C.border)
    fc.edge = S.Border(f, C.border, "OVERLAY")
    f.flatTitle = S.Text(f, S.FONT_NORMAL, "LEFT", C.text)
    f.flatTitle:SetPoint("LEFT", fc.bar, "LEFT", 32, 0) -- the window re-anchors it right of the logo (Window dock)
    -- 16 high on purpose: it sits in the flat title bar, which is shorter than a button
    fc.close = S.Button(f, "x", 20, 16, function() f:Hide() end)
    fc.close:SetPoint("RIGHT", fc.bar, "RIGHT", -4, 0)
    f.flatChrome = fc
  end
  for _, r in ipairs(fc.faded) do r:SetAlpha(on and 0 or 1) end
  fc.bar:SetHeight(S.Metric("titleH"))
  for _, r in ipairs({ fc.bg, fc.bar, fc.rule, f.flatTitle, fc.close }) do r:SetShown(on) end
  fc.edge.SetShown(on)
  if f.CloseButton then f.CloseButton:SetShown(not on) end
end

-- ## Goblinomics switch ---------------------------------------------------------
-- The addon's logo and the Goblinomics switch: the goblin head, always in colour. On, the ring is goblin green in every
-- shape (the theme's `ring` colour in the line rings: Terminal's cyan accent). Three shapes:
--  * SetDiameter(d): a Button with the head inside a 1 px CreateLine ring (dim off, ring colour on) - the plain bar and the nav.
--  * SetPortrait(pc, pt): the portrait medallion of a portrait skin. The head is a texture of the window's
--    PortraitContainer (above the dark disc `pt`, below the frame's own ring art, which is the medallion's border),
--    sized and centred from `pt`. The Button is the click/hover target over `pt`. Off: the client's ring art as is.
--    On: our own ring (UI.GOBLIN_RING, opaque green metal) drawn over the client's ring art, covering just that band.
--    The frame's art is never tinted: its ring piece (NineSlice TopLeftCorner) also holds the top and left border.
--  * SetCorner(h): the flat chrome's corner medallion (CornerGeometry): an opaque disc in the title bar's colour with
--    the head on it and a 2 px CreateLine ring (border colour off, green on), centred so the window's top-left corner
--    lies inside.
-- Hover brightens the head (and the green portrait ring). The owner sets the state (SetChecked), the hover flag and
-- the click/tooltip.
local RING_SEGMENTS = 40
local GOBLIN_FILL = 0.94 -- the head's size in the portrait hole, 1 = the hole's size (the ring overlaps the rim)
-- The client's portrait ring art covers 0.82 to 1.0 of the portrait's half width (measured on in-game screenshots,
-- stone and Classic). The green ring covers 0.80 to PORTRAIT_RING_OUT, a little more on both sides, so no bronze shows
-- at its edges; scripts/goblin_ring.lua draws the band at that ratio.
local PORTRAIT_RING_OUT = 1.03
local PORTRAIT_DISC = "Interface\\CharacterFrame\\TempPortraitAlphaMask" -- the client's white portrait disc, tinted
local CORNER_RING = 2 -- the flat corner medallion's ring width
local CORNER_INSIDE = 4 -- disc left between the window's corner point and the flat medallion's ring

-- The flat chrome's corner medallion for a title bar `h` tall: its centre on the bar's midline and as far in from the
-- window's left edge as down from its top, so the window's corner point lies on the 45 degree diagonal, CORNER_INSIDE
-- inside the ring. Returns the diameter and the centre's offset from the window's top-left corner.
function S.CornerGeometry(h)
  local c = h / 2
  return 2 * math.ceil(c * math.sqrt(2) + CORNER_RING + CORNER_INSIDE), c
end

local function newRing(f)
  local lines, ring = {}, {}
  for i = 1, RING_SEGMENTS do lines[i] = f:CreateLine(nil, "OVERLAY") end
  function ring.Layout(radius, width)
    for i, l in ipairs(lines) do
      local a, b = (i - 1) / RING_SEGMENTS * 2 * math.pi, i / RING_SEGMENTS * 2 * math.pi
      l:SetThickness(width)
      l:SetStartPoint("CENTER", f, math.cos(a) * radius, math.sin(a) * radius)
      l:SetEndPoint("CENTER", f, math.cos(b) * radius, math.sin(b) * radius)
    end
  end
  function ring.SetColor(c, a)
    for _, l in ipairs(lines) do l:SetColorTexture(c[1], c[2], c[3], a * (c[4] or 1)) end
  end
  function ring.SetShown(on)
    for _, l in ipairs(lines) do l:SetShown(on and true or false) end
  end
  return ring
end

function S.GoblinSwitch(parent, diameter)
  local b = CreateFrame("Button", nil, parent)
  b.btex = b:CreateTexture(nil, "ARTWORK", nil, 1)
  b.btex:SetPoint("CENTER")
  b.btex:SetTexture(UI.GOBLIN)
  b.tex = b.btex -- the head being drawn (the portrait's own texture while docked in the medallion)
  local core = newRing(b)
  function b:Restyle()
    local on, hover = self.checked, self.hover
    local v = hover and 1 or 0.88
    self.tex:SetVertexColor(v, v, v)
    if self.portrait then
      core.SetShown(false)
      self.ringTex:SetShown(on)
      local rv = hover and 1 or 0.92
      self.ringTex:SetVertexColor(rv, rv, rv)
    else
      core.SetShown(true)
      local g = C.ring
      if self.corner then
        core.SetColor(on and g or (hover and C.dim or C.border), 1)
        self.disc:SetVertexColor(C.navBg[1], C.navBg[2], C.navBg[3], 1)
      else
        core.SetColor(on and g or (hover and C.muted or C.dim), 1)
      end
    end
  end
  -- Back to a plain button: no medallion pieces.
  local function plain(self)
    self.portrait, self.corner = false, false
    if self.ringTex then self.ringTex:Hide() end
    if self.ptex then self.ptex:Hide() end
    if self.disc then self.disc:Hide() end
    self.tex = self.btex
    self.btex:Show()
  end
  -- A plain ringed button of diameter d.
  function b:SetDiameter(d)
    if self.diameter == d and not self.portrait and not self.corner then return end
    self.diameter = d
    plain(self)
    self:SetSize(d, d)
    local s = math.floor(d * 0.78 + 0.5)
    self.btex:SetSize(s, s)
    core.Layout(d / 2 - 0.5, 1)
    self:Restyle()
  end
  -- The flat chrome's corner medallion for a title bar h tall (S.CornerGeometry); the owner centres it.
  function b:SetCorner(h)
    local d = S.CornerGeometry(h)
    if self.diameter == d and self.corner then return end
    plain(self)
    self.diameter, self.corner = d, true
    if not self.disc then
      self.disc = self:CreateTexture(nil, "ARTWORK", nil, 0)
      self.disc:SetAllPoints()
      self.disc:SetTexture(PORTRAIT_DISC)
    end
    self.disc:Show()
    self:SetSize(d, d)
    local s = math.floor((d - 2 * CORNER_RING) * GOBLIN_FILL + 0.5)
    self.btex:SetSize(s, s)
    core.Layout(d / 2 - CORNER_RING / 2, CORNER_RING)
    self:Restyle()
  end
  -- The medallion: the head in `pc` over the disc `pt`, the button over `pt` and the green ring on the button.
  function b:SetPortrait(pc, pt)
    local w, h = pt:GetWidth(), pt:GetHeight()
    if not w or w <= 0 then w, h = 56, 56 end
    if not self.ptex then
      local layer, sub = "ARTWORK", 0
      if pt.GetDrawLayer then layer, sub = pt:GetDrawLayer() end
      self.ptex = pc:CreateTexture(nil, layer or "ARTWORK", nil, math.min((sub or 0) + 1, 7))
      self.ptex:SetTexture(UI.GOBLIN)
    end
    self.ptex:ClearAllPoints()
    self.ptex:SetPoint("CENTER", pt, "CENTER", 0, 0)
    self.ptex:SetSize(w * GOBLIN_FILL, h * GOBLIN_FILL)
    self.ptex:Show()
    self.btex:Hide()
    if self.disc then self.disc:Hide() end
    self.tex = self.ptex
    self:SetAllPoints(pt)
    if not self.ringTex then
      self.ringTex = self:CreateTexture(nil, "OVERLAY") -- the button sits above the frame's ring art (Window dock)
      self.ringTex:SetTexture(UI.GOBLIN_RING)
    end
    self.ringTex:ClearAllPoints()
    self.ringTex:SetPoint("CENTER", pt, "CENTER", 0, 0)
    self.ringTex:SetSize(w * PORTRAIT_RING_OUT, h * PORTRAIT_RING_OUT)
    self.portrait, self.corner = true, false
    self:Restyle()
  end
  function b:SetChecked(on) self.checked = on and true or false; self:Restyle() end
  function b:GetChecked() return self.checked and true or false end
  S.Track(b, b.Restyle)
  b:SetDiameter(diameter)
  return b
end

-- Flat chrome or the portrait medallion per the theme's `chrome`, and a title plaque on the top edge. The medallion
-- itself is the Goblinomics switch (S.GoblinSwitch:SetPortrait, docked by the window); the template's own portrait picture
-- becomes a dark disc that fills the ring's hole, so the window's square corner behind it never shows around the goblin. Safe to
-- call again after a theme change (the plaque is built once, then shown or hidden). Returns true when the portrait is
-- shown (the caller leaves room below it).
function S.DecorateWindow(f)
  local ch = S.theme.chrome
  applyFlatChrome(f, ch.flat and true or false)
  if ch.portrait then
    pcall(ButtonFrameTemplate_ShowPortrait, f)
    local pt = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
    if pt then
      pt:SetTexture(PORTRAIT_DISC)
      pt:SetTexCoord(0, 1, 0, 1)
      pt:SetVertexColor(0.07, 0.07, 0.08) -- the near-black ground of a portrait
      pt:SetAlpha(1)
    end
  else
    pcall(ButtonFrameTemplate_HidePortrait, f)
  end
  local title = f.TitleText or (f.TitleContainer and f.TitleContainer.TitleText)
  if ch.plaque then
    if not f.plaque then
      f.plaque = S.Plaque(f, 220)
      f.plaque:SetPoint("TOP", f, "TOP", 0, 10)
    end
    do -- the anchor height follows the theme on every call (a theme change re-runs this)
      f.plaque:ClearAllPoints()
      f.plaque:SetPoint("TOP", f, "TOP", 0, (S.theme.plaque or {}).y or 10)
      -- above the frame's own chrome (NineSlice border, title bar), which sits on child frames
      local lvl = f:GetFrameLevel()
      for _, k in ipairs({ "NineSlice", "TitleContainer", "PortraitContainer", "CloseButton", "Bg", "TopTileStreaks" }) do
        local c = f[k]
        if c and c.GetFrameLevel then lvl = math.max(lvl, c:GetFrameLevel()) end
      end
      f.plaque:SetFrameLevel(lvl + 5)
    end
    f.plaque:Show()
    if title then title:SetAlpha(0) end
  else
    if f.plaque then f.plaque:Hide() end
    if title then title:SetAlpha(1) end
  end
  return ch.portrait and true or false
end

-- A drawer beside the window (the item peek) in the window's frame: the template's border on a portrait skin, the
-- flat chrome's border and title bar on a flat one. No title, portrait or close button of its own (the drawer has
-- its own Close). Safe to call again after a theme change.
function S.DecorateDrawer(f)
  applyFlatChrome(f, S.theme.chrome.flat and true or false)
  local fc = f.flatChrome
  if fc then fc.close:Hide(); f.flatTitle:Hide() end
  local close = f.CloseButton or (f.TitleContainer and f.TitleContainer.CloseButton)
  if close then close:Hide() end
end

-- The logo in a window's top-left corner, in the theme's chrome (S.DecorateWindow first): the portrait medallion (the
-- head in the template's PortraitContainer under its own ring art), the flat chrome's corner medallion, or a small
-- circle at the left of a plain title bar. `logo` is an S.GoblinSwitch; it is raised above the frame's chrome. Returns
-- its right edge from the window's left edge (0 for the plain circle, which stays in the title bar), where text beside
-- it can start (past the portrait's ring art), and the frame level of the chrome (what docks over it goes above).
local PORTRAIT_RIGHT = 56 -- the portrait medallion's right edge, from the window's left edge
local LOGO_GAP = 2 -- between the flat corner medallion's right edge and what starts right of it
function S.DockLogo(f, logo)
  local fc = f.flatChrome
  local lvl = f:GetFrameLevel()
  for _, k in ipairs({ "NineSlice", "TitleContainer", "PortraitContainer", "CloseButton", "Bg", "TopTileStreaks" }) do
    local c = f[k]
    if c and c.GetFrameLevel then lvl = math.max(lvl, c:GetFrameLevel()) end
  end
  logo:SetFrameLevel(lvl + 5)
  logo:ClearAllPoints()
  if fc and fc.close:IsShown() then
    local titleH = S.Metric("titleH")
    local d, c = S.CornerGeometry(titleH)
    logo:SetCorner(titleH)
    logo:SetPoint("CENTER", f, "TOPLEFT", c, -c)
    local right = c + d / 2 + LOGO_GAP
    return right, right + 4, lvl
  elseif S.theme.chrome.portrait then
    local pt = (f.PortraitContainer and f.PortraitContainer.portrait) or f.portrait
    if pt then -- older templates keep the portrait on the frame itself
      logo:SetPortrait(pt:GetParent(), pt)
      return PORTRAIT_RIGHT, PORTRAIT_RIGHT + 10, lvl
    end
    logo:SetDiameter(56)
    logo:SetPoint("CENTER", f, "TOPLEFT", 24, -22)
    return PORTRAIT_RIGHT, PORTRAIT_RIGHT + 4, lvl
  end
  logo:SetDiameter(22)
  logo:SetPoint("LEFT", f, "TOPLEFT", 10, -12)
  return 0, 36, lvl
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
  S.SetColor(f.track, C.text, 0.09)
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
    S.SetColor(self.fill, c)
    apply()
  end
  f:SetScript("OnSizeChanged", apply)
  return f
end

-- Thin skin scroll indicator dx px right of the scroll frame's right edge (track and thumb on host, which gets the
-- OnUpdate that follows the scroll). Hidden while nothing scrolls. Returns sync() for after a jump.
function S.ScrollIndicator(host, scroll, content, dx)
  local track = host:CreateTexture(nil, "ARTWORK")
  track:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", dx, 0)
  track:SetPoint("BOTTOMRIGHT", scroll, "BOTTOMRIGHT", dx, 0)
  track:SetWidth(3)
  S.SetColor(track, C.text, 0.07)
  local thumb = host:CreateTexture(nil, "OVERLAY")
  thumb:SetWidth(3)
  S.SetColor(thumb, C.gold, 0.6)
  local shownOff, shownRange, shownH -- what the thumb shows; sync again when one changes
  local function sync()
    local range = scroll:GetVerticalScrollRange() or 0
    local h = scroll:GetHeight() or 0
    local off = scroll:GetVerticalScroll() or 0
    shownOff, shownRange, shownH = off, range, content:GetHeight()
    if range <= 0 or h <= 0 then thumb:Hide(); track:Hide(); return end
    track:Show(); thumb:Show()
    local ch = content:GetHeight() or h
    local th = math.max(24, h * h / math.max(ch, h))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", scroll, "TOPRIGHT", dx, -(off / range) * (h - th))
  end
  host:SetScript("OnUpdate", function()
    local off, range, ch = scroll:GetVerticalScroll() or 0, scroll:GetVerticalScrollRange() or 0, content:GetHeight()
    if shownOff ~= off or shownRange ~= range or shownH ~= ch then sync() end
  end)
  return sync
end

-- Row scrolling for a panel that draws only the rows that fit (AGB-639: the Ledger home's character lists): the wheel
-- over host moves the first row shown by one and runs onScroll (which lays the rows out again), a thin thumb dx px from
-- host's right edge shows where the rows sit. s:Set(total, shown) after a layout returns the offset to draw from (kept
-- in range); s:Place(top, h) puts the thumb beside the rows (top px under host's top edge, h px tall), hidden while
-- every row shows.
function S.RowScroller(host, onScroll, dx)
  local s = { offset = 0, total = 0, shown = 0 }
  local thumb = host:CreateTexture(nil, "OVERLAY")
  thumb:SetWidth(3)
  S.SetColor(thumb, C.gold, 0.45)
  thumb:Hide()
  s.thumb = thumb
  host:EnableMouseWheel(true)
  host:SetScript("OnMouseWheel", function(_, delta)
    local off = math.max(0, math.min(s.total - s.shown, s.offset - delta))
    if off == s.offset then return end
    s.offset = off
    if GameTooltip then GameTooltip:Hide() end -- a row's tooltip would name the character that scrolled away
    onScroll()
  end)
  function s:Set(total, shown)
    self.total, self.shown = total, shown
    self.offset = math.max(0, math.min(self.offset, total - shown))
    return self.offset
  end
  function s:Place(top, h)
    local more = self.total - self.shown
    if more <= 0 or self.shown <= 0 or h <= 0 then thumb:Hide(); return end
    local th = math.max(10, math.floor(h * self.shown / self.total))
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", host, "TOPRIGHT", dx or -1, -top - math.floor((h - th) * self.offset / more))
    thumb:SetHeight(th)
    thumb:Show()
  end
  return s
end

-- ## Item icon ------------------------------------------------------------------

-- icon:Set(itemIDOrLink); a hairline border keeps flat icons readable on the dark panel.
local ICON_EDGE = { 1, 1, 1, 0.18 }
function S.Icon(parent, size)
  local f = CreateFrame("Frame", nil, parent)
  f:SetSize(size, size)
  f.tex = f:CreateTexture(nil, "ARTWORK")
  f.tex:SetPoint("TOPLEFT", f, "TOPLEFT", 1, -1)
  f.tex:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -1, 1)
  f.tex:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  f.edge = S.Border(f, ICON_EDGE, "OVERLAY")
  function f:Set(x, name)
    self.tex:SetTexture(S.IconFor(x, name))
    if S.theme.iconQuality then
      local r, g, b = S.QualityRGB(x, name)
      if r then self.edge.SetColor({ r, g, b, 0.95 }) else self.edge.SetColor(ICON_EDGE) end
    else
      self.edge.SetColor(ICON_EDGE)
    end
  end
  -- a fixed texture path (section icons)
  function f:SetPath(path) self.tex:SetTexture(path or QUESTION) end
  return f
end

-- ## Empty state ----------------------------------------------------------------

-- The line of a list with nothing worth doing (Plan, Sniper deals): one of a few light ones, the same all day; its own
-- during Winter Veil. now: a time, the clock when nil.
local QUIPS = {
  L["Nothing to do right now. The goblins went for coffee, and so can you."],
  L["The market is quiet. A fine time to go fishing."],
  L["No deal is worth your gold right now. It stays in your pocket, where it is warm."],
  L["Nothing pays right now. Even the auctioneer is napping."],
  L["All quiet on the auction front. Go stretch your legs."],
  L["Your gold is resting. So could you."],
}
function S.Quip(now)
  now = now or time()
  if S.WinterVeil(date("*t", now)) then
    return L["Greatfather Winter has the auctioneers wrapping presents. Nothing worth buying until the feast is over."]
  end
  return QUIPS[math.floor(now / 86400) % #QUIPS + 1]
end

local EMPTY_GLYPH = "Interface\\Common\\UI-Searchbox-Icon"
local EMPTY_GLYPH_SIZE, EMPTY_GAP, EMPTY_INSET = 28, 6, 12

-- What a list or panel shows when it has no rows: a dim glyph, the line in muted (normal font), the reason it is empty
-- in dim (small font), and a button that clears what hides the rows. It is a child of `parent` and centres itself in
-- `anchor` (the parent when omitted) with 12 px side insets; both texts wrap.
--   empty:SetText(line, reason)   reason may be nil
--   empty:GetText()   the line, then the reason after a newline
--   empty:SetAction(text, onClick)   nil hides the button
--   empty:SetShown(on)
function S.Empty(parent, anchor)
  anchor = anchor or parent
  local e = CreateFrame("Frame", nil, parent)
  e:SetPoint("LEFT", anchor, "LEFT", EMPTY_INSET, 0)
  e:SetPoint("RIGHT", anchor, "RIGHT", -EMPTY_INSET, 0)
  e:SetHeight(EMPTY_GLYPH_SIZE)
  e.glyph = e:CreateTexture(nil, "ARTWORK")
  e.glyph:SetSize(EMPTY_GLYPH_SIZE, EMPTY_GLYPH_SIZE)
  e.glyph:SetTexture(EMPTY_GLYPH)
  S.Track(e.glyph, function(t) t:SetVertexColor(C.dim[1], C.dim[2], C.dim[3], 0.8) end)
  e.line = S.Text(e, S.FONT, "CENTER", C.muted)
  e.line:SetWordWrap(true)
  e.reason = S.Text(e, S.FONT_SMALL, "CENTER", C.dim)
  e.reason:SetWordWrap(true)
  e.button = S.FitWidth(S.Button(e, "", 80, nil, function() if e.onClick then e.onClick() end end), 80)
  e.button:Hide()

  local function layout()
    local w = math.max(40, (anchor:GetWidth() or 0) - 2 * EMPTY_INSET)
    e.line:SetWidth(w)
    e.reason:SetWidth(w)
    local y = EMPTY_GLYPH_SIZE + EMPTY_GAP
    e.glyph:ClearAllPoints()
    e.glyph:SetPoint("TOP", e, "TOP", 0, 0)
    e.line:ClearAllPoints()
    e.line:SetPoint("TOP", e, "TOP", 0, -y)
    y = y + math.ceil(e.line:GetStringHeight() or 0)
    if e.reason:GetText() ~= "" then
      y = y + 2
      e.reason:ClearAllPoints()
      e.reason:SetPoint("TOP", e, "TOP", 0, -y)
      y = y + math.ceil(e.reason:GetStringHeight() or 0)
    end
    if e.button:IsShown() then
      y = y + EMPTY_GAP
      e.button:ClearAllPoints()
      e.button:SetPoint("TOP", e, "TOP", 0, -y)
      y = y + e.button:GetHeight()
    end
    e:SetHeight(y)
  end
  function e:SetText(line, reason)
    self.line:SetText(line or "")
    self.reason:SetText(reason or "")
    self.reason:SetShown(reason ~= nil and reason ~= "")
    layout()
  end
  -- The line, and under it on a second line the reason: what the player reads.
  function e:GetText()
    local reason = self.reason:GetText()
    return self.line:GetText() .. (reason ~= "" and "\n" .. reason or "")
  end
  function e:SetAction(text, onClick)
    self.onClick = onClick
    self.button:SetShown(text ~= nil)
    if text then self.button:SetLabel(text) end
    layout()
  end
  e:SetScript("OnShow", layout)
  e:SetScript("OnSizeChanged", layout) -- the anchor resized: wrap at the new width
  S.OnRelayout(layout)
  e:Hide()
  return e
end

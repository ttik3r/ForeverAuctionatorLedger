-- Skin themes: plain data, read by UI/Skin.lua. Colours are { r, g, b, a } (0..1); a defaults to 1.
-- The chosen theme is settings.skin ("stone" default), applied when the first view is built;
-- changing it in Settings re-skins every built view live (Skin.SetTheme).
--
-- Fields
--   c        colour tokens (copied into Skin.C): bg (view), panel, border, gold, text, muted, dim, green,
--            red, blue, orange, grey, label (headings), num (big numbers), line + area (profit line),
--            grid, hi (row hover), rowline, btnBg/btnSelBg/btnFg/btnSelFg/btnLight/btnDark, navBg, badgeBg, field/fieldEdge (search boxes),
--            catAh/catMail/catTrade/catQuest/catVendor/catLoot/catSpend/catOther (category colours, set by cats() below)
--   panel    { kind = "inset" | "flat", w = px, light, dark }   border look
--   tex      Blizzard tiled textures; first path that loads wins, flat colour otherwise:
--            panel (noise over the panel fill) and view (backdrop behind the pages), each { paths, tint }
--   btn      "raised" (bevelled bronze) | "flat" | "native" (UIPanelButtonTemplate); btnH = height. One style for every
--            button: a primary action (Skin.ActionButton) is that style highlighted (raised: selected fill, gold text;
--            flat: accent fill; native: the stock button), so a theme never shows another theme's button
--   nav      "raised" (buttons in an inset bar) | "underline" | "fill" (selected tab gold-filled, text selFg)
--   headRule thin gold rule under panel headings; goldCheck gold check box edge; sideSel "solid" gold-filled selected sidebar item (text selFg)
--   badge    "outline" (badgeBg fill, a 1 px border and the label in the type's colour) | "fill" (a 20% tint of the colour)
--   shadow   dark text shadow on headings
--   rowSel   "gradient" | "flat" selected-row fill
--   Optional tokens (fall back to the main panel / border / text / blue / clear / goblin green): side + sideBorder
--   (list panels, role "side"), head (section headings), accent (sub-headings), chipOff (an unselected chip's label on a native button; dim), zebra (fill on every other list row),
--   ring (the Goblinomics switch's lit ring where it is drawn as a line; the portrait medallion keeps its green art).
--   panel.kind "thin": 1 px dark line plus a faint lighter inner line (panel.light).
--   iconQuality  item icons get a quality-coloured border
--   chrome   standalone window: portrait medallion, title plaque; flat = the template's border
--            and title bar give way to a flat panel with a slim title bar of our own (layout.titleH)
--   layout   optional size metrics, read through Skin.Metric; missing keys keep the stock layout (Skin.LAYOUT):
--            winTop/winPad/winBottom (view inset in the window), titleH (flat title bar), navH/navGap/tabPad (nav bar),
--            headerH (list header), kpiH (KPI tiles),
--            rowH (list row height for a stock 28 px row: other rows scale with it, never below the text height),
--   compact  optional dense sizes for the Goldmaking pages, read through Skin.Compact; missing keys keep Skin.COMPACT:
--            barH (toolbar row), btnH (its buttons), gap (between stacked blocks), rowH (list row for a stock 28 px row)
--   plaque   title plaque style (used when chrome.plaque): fill = { top, bottom } gradient, tex = { paths, tint }
--            overlay, edge = "bevel" (light, dark, w) | "line" (border, w), trim = inner hairline colour,
--            text = title colour, h = height
local A = AHLedger
local L = A.L
local UI = A.UI

local T = { order = { "stone", "blizzard", "classicdark", "terminal", "ellesmere" } }
UI.Themes = T

local function hex(s, a)
  return { tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255, a or 1 }
end

-- Category colours: one per income source group (Skin.CatColor maps the sources onto them), kept apart from green and
-- red (gain and loss), the accent and the AH badge colours (blue, orange, grey), so a colour never means both a
-- source and a result or an AH event.
local CAT_KEYS = { "catAh", "catMail", "catTrade", "catQuest", "catVendor", "catLoot", "catSpend", "catOther" }
local function cats(c, ...)
  for i, h in ipairs({ ... }) do c[CAT_KEYS[i]] = hex(h) end
end

local ROCK = "Interface\\FrameGeneral\\UI-Background-Rock"
local DARK = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark"
local MARBLE = "Interface\\FrameGeneral\\UI-Background-Marble"

-- Stone: dark slate panels, bronze bevels, gold Friz headings (the chosen skin).
T.stone = {
  name = "stone", label = L["Stone"],
  c = {
    bg = hex("2a2d33"), panel = hex("1b1d21"), dialog = hex("1b1d21"), border = hex("5e5238"),
    gold = hex("f0c24a"), text = hex("ebe3cf"), muted = hex("a39b88"), dim = hex("857f70"),
    green = hex("5fd678"), red = hex("f06a5a"), blue = hex("5aa0f0"), orange = hex("ee8a3a"), grey = hex("9a9588"),
    label = hex("f0c24a"), num = hex("f4ecd2"),
    line = hex("f2c94c"), area = hex("f2c94c", 0.09), grid = hex("34312a"), hi = { 1, 0.9, 0.6, 0.07 },
    rowline = hex("786440", 0.22),
    btnBg = hex("2a2418"), btnSelBg = hex("41361d"), btnFg = hex("e6d8b0"), btnSelFg = hex("ffd24a"),
    btnLight = hex("8a7444"), btnDark = hex("2a2112"), navBg = hex("14161a"), badgeBg = hex("121316"),
    field = { 0, 0, 0, 0.35 }, fieldEdge = hex("5e5238"),
  },
  panel = { kind = "inset", w = 2, light = hex("5e5238"), dark = hex("08080a") },
  tex = {
    panel = { paths = { ROCK, DARK }, tint = { 0.55, 0.57, 0.64, 0.20 } },
    view = { paths = { ROCK, DARK }, tint = { 0.50, 0.52, 0.60, 0.35 } },
  },
  btn = "raised", btnH = 24, nav = "raised", badge = "outline", shadow = true, rowSel = "gradient",
  chrome = { portrait = true, plaque = true },
  -- bronze-bevelled slate tab with a rock grain and a gold hairline
  plaque = {
    fill = { hex("3a3f48"), hex("1a1c20") }, tex = { paths = { ROCK, DARK }, tint = { 0.6, 0.62, 0.7, 0.25 } },
    edge = "bevel", light = hex("c4a257"), dark = hex("1c150a"), trim = hex("5e5238", 0.9), text = hex("f0c24a"), h = 28,
  },
}
cats(T.stone.c, "6cc3ef", "c08ae0", "5db7a9", "dcc77a", "b8c08e", "cc8868", "d47b9b", "b0b4c4")

-- Classic (key "blizzard", kept for saved settings): the game's light marble backdrop (as the classic AH frame), thin dark insets, stock red buttons, portrait and gold title plaque.
T.blizzard = {
  name = "blizzard", label = L["Classic"],
  c = {
    bg = hex("3a3833"), panel = { 0, 0, 0, 0.38 }, dialog = hex("15140f"), border = hex("6a5a34", 0.9),
    gold = { 1, 0.82, 0 }, text = { 1, 1, 1 }, muted = hex("b3ad9c"), dim = hex("8a8578"),
    green = hex("4fe070"), red = hex("ff6a5a"), blue = hex("5aa0f0"), orange = hex("ff9a3a"), grey = hex("b4afa2"),
    label = { 1, 0.82, 0 }, num = { 1, 1, 1 },
    line = { 1, 0.82, 0 }, area = { 1, 0.82, 0, 0.07 }, grid = { 1, 1, 1, 0.09 }, hi = { 1, 0.9, 0.6, 0.08 },
    rowline = { 1, 1, 1, 0.06 },
    btnBg = { 1, 1, 1, 0.04 }, btnSelBg = { 1, 0.82, 0, 0.2 }, btnFg = hex("b3ad9c"), btnSelFg = { 1, 1, 1 },
    btnLight = { 1, 1, 1, 0.14 }, btnDark = { 1, 1, 1, 0.14 }, navBg = { 0, 0, 0, 0.55 }, badgeBg = { 0, 0, 0, 0.5 },
    field = { 0, 0, 0, 0.5 }, fieldEdge = { 1, 1, 1, 0.18 },
  },
  panel = { kind = "flat", w = 1 },
  tex = { view = { paths = { MARBLE, ROCK }, tint = { 0.82, 0.82, 0.82, 1 } } },
  btn = "native", btnH = 22, nav = "underline", badge = "outline", shadow = true, rowSel = "gradient",
  chrome = { portrait = true, plaque = true },
  -- compact near-black tab in the stock grey studded tooltip border, gold title (the classic dialog look)
  plaque = {
    fill = { hex("1c1d22"), hex("0b0b0e") }, edge = "tooltip", border = { 0.62, 0.62, 0.64, 1 },
    text = { 1, 0.82, 0 }, h = 26, minW = 170, pad = 40, y = 13,
  },
}
cats(T.blizzard.c, "72c0f8", "d09cff", "5fd3c6", "e8d878", "c2cc8a", "db9470", "f07fae", "b8bccc")

-- Classic dark: Classic's code path (native red buttons, portrait and plaque) with the marble off: flat near-black panels,
-- gold headings over a thin gold rule, gold check boxes and a gold-filled selected nav tab and sidebar item.
T.classicdark = {}
for k, v in pairs(T.blizzard) do T.classicdark[k] = v end
do
  local c = {}
  for k, v in pairs(T.blizzard.c) do c[k] = v end
  c.bg = hex("0c0c0e"); c.panel = hex("141416"); c.side = hex("101012"); c.border = hex("3a3426"); c.sideBorder = hex("3a3426")
  c.accent = c.gold; c.chipOff = hex("e6dcc0"); c.navBg = hex("0a0a0c"); c.field = hex("08080a"); c.rowline = { 1, 1, 1, 0.05 }
  local d = T.classicdark
  d.name, d.label, d.c = "classicdark", L["Classic dark"], c
  d.tex = {}
  d.nav, d.headRule, d.goldCheck, d.sideSel, d.selFg = "fill", true, true, "solid", hex("120f08")
end

-- Terminal: dense and flat. Near-black blue-grey panels, 1 px low-contrast lines, one cyan accent (selected tab,
-- chips, headings, chart), compact rows with a faint zebra, a slim title bar and no textures.
local CYAN = "36bcd8"
T.terminal = {
  name = "terminal", label = L["Terminal"],
  c = {
    bg = hex("111116"), panel = hex("17171e"), dialog = hex("17171e"), border = hex("2a2b37"),
    gold = hex(CYAN), text = hex("dcdee6"), muted = hex("8b8fa2"), dim = hex("606478"),
    green = hex("4fd77c"), red = hex("ee5d55"), blue = hex("8e9cff"), orange = hex("f0a348"), grey = hex("8d909e"),
    label = hex(CYAN), num = hex("f2f3f7"),
    line = hex(CYAN), area = hex(CYAN, 0.10), grid = { 1, 1, 1, 0.05 }, hi = { 1, 1, 1, 0.05 },
    rowline = { 1, 1, 1, 0.035 }, zebra = { 1, 1, 1, 0.022 },
    btnBg = hex("1f2029"), btnSelBg = hex(CYAN, 0.22), btnFg = hex("b6b9c8"), btnSelFg = { 1, 1, 1 },
    btnLight = hex("30323f"), btnDark = hex("30323f"), navBg = hex("14141a"), badgeBg = { 0, 0, 0, 0 },
    field = hex("0e0e13"), fieldEdge = hex("2d2f3c"),
    side = hex("1a1a23"), sideBorder = hex("2a2b37"), head = hex("f2f3f7"), accent = hex(CYAN), ring = hex(CYAN),
  },
  panel = { kind = "flat", w = 1 },
  tex = {},
  btn = "flat", btnH = 20, nav = "underline", badge = "fill", shadow = false, rowSel = "flat",
  chrome = { flat = true },
  layout = {
    winTop = 26, winPad = 6, winBottom = 6, titleH = 22, navH = 26, navGap = 4,
    headerH = 20, kpiH = 62, rowH = 20,
  },
  compact = { barH = 24, btnH = 20, gap = 2, rowH = 20 },
  -- not shown (no plaque chrome); kept so code that reads theme.plaque always finds one
  plaque = { fill = { hex("17171e"), hex("111116") }, edge = "line", w = 1, border = hex("2a2b37"), text = hex(CYAN), h = 22 },
}
cats(T.terminal.c, "3c9add", "c991f0", "68c59a", "ebc65c", "cbbd96", "cf8a74", "e278ad", "bcc8d0")

-- EllesmereUI: the EllesmereUI suite's look (neutral dark greys, 1 px grey lines, one accent colour) on Terminal's flat
-- chrome and layout (the same tables, so Terminal's layout checks cover it). The accent and the panel tone come from
-- EllesmereUI while it is loaded (Integration/Ellesmere.lua calls T.TintEllesmere); otherwise T.TintEllesmere fills those
-- tokens with EllesmereUI's defaults below.
local function grey(v, a) return { v, v, v, a or 1 } end
T.ellesmere = {
  name = "ellesmere", label = "EllesmereUI",
  c = {
    border = grey(0.2), text = grey(0.92), muted = grey(0.62), dim = grey(0.42),
    green = hex("4fd77c"), red = hex("ee5d55"), blue = hex("8e9cff"), orange = hex("f0a348"), grey = grey(0.56),
    num = grey(0.96), head = grey(0.96), grid = { 1, 1, 1, 0.05 }, hi = { 1, 1, 1, 0.05 },
    rowline = { 1, 1, 1, 0.035 }, zebra = { 1, 1, 1, 0.022 },
    btnFg = grey(0.75), btnSelFg = { 1, 1, 1 }, btnLight = grey(0.2), btnDark = grey(0.2), badgeBg = { 0, 0, 0, 0 },
    fieldEdge = grey(0.2), sideBorder = grey(0.2),
  },
  panel = { kind = "flat", w = 1 },
  tex = {},
  btn = "flat", btnH = 20, nav = "underline", badge = "fill", shadow = false, rowSel = "flat",
  chrome = { flat = true },
  layout = T.terminal.layout,
  compact = T.terminal.compact,
  -- not shown (no plaque chrome); fill and text follow the tint
  plaque = { edge = "line", w = 1, border = grey(0.2), h = 22 },
}
cats(T.ellesmere.c, "3c9add", "c991f0", "68c59a", "ebc65c", "cbbd96", "cf8a74", "e278ad", "bcc8d0")

-- Tokens drawn in the accent colour, with their alpha, and tokens drawn in a shade of the panel tone (factor).
local ACCENT_TOKENS = { gold = 1, label = 1, line = 1, accent = 1, ring = 1, area = 0.10, btnSelBg = 0.22 }
local PANEL_TOKENS = { panel = 1, dialog = 1, btnBg = 1.375, side = 0.75, navBg = 0.75, bg = 0.5, field = 0.375 }

local EUI_ACCENT, EUI_PANEL = { 0.047, 0.824, 0.616 }, { 0.08, 0.08, 0.08 } -- EllesmereUI's defaults

-- Colour the EllesmereUI skin from an accent colour and a panel tone (r, g, b each; missing = EllesmereUI's default).
-- Skin.SetTheme applies it.
function T.TintEllesmere(ar, ag, ab, pr, pg, pb)
  if not ar then ar, ag, ab = EUI_ACCENT[1], EUI_ACCENT[2], EUI_ACCENT[3] end
  if not pr then pr, pg, pb = EUI_PANEL[1], EUI_PANEL[2], EUI_PANEL[3] end
  local th = T.ellesmere
  local c = th.c
  for k, a in pairs(ACCENT_TOKENS) do c[k] = { ar, ag, ab, a } end
  for k, f in pairs(PANEL_TOKENS) do c[k] = { math.min(1, pr * f), math.min(1, pg * f), math.min(1, pb * f), 1 } end
  th.plaque.fill = { c.panel, c.bg }
  th.plaque.text = c.gold
end
T.TintEllesmere()

-- Theme by name; unknown or missing names give the default.
function T.Get(name) return T[name] and T[name].c and T[name] or T.stone end

-- Skin themes: plain data, read by UI/Skin.lua. Colours are { r, g, b, a } (0..1); a defaults to 1.
-- The chosen theme is settings.skin ("stone" default), applied when the first view is built;
-- changing it in Settings re-skins every built view live (Skin.SetTheme).
--
-- Fields
--   c        colour tokens (copied into Skin.C): bg (view), panel, border, gold, text, muted, dim, green,
--            red, blue, orange, grey, label (headings), num (big numbers), line + area (profit line),
--            grid, hi (row hover), rowline, btnBg/btnSelBg/btnFg/btnSelFg/btnLight/btnDark, navBg, badgeBg, field/fieldEdge (search boxes)
--   panel    { kind = "inset" | "flat", w = px, light, dark }   border look
--   tex      Blizzard tiled textures; first path that loads wins, flat colour otherwise:
--            panel (noise over the panel fill) and view (backdrop behind the pages), each { paths, tint }
--   btn      "raised" (bevelled bronze) | "flat" | "native" (UIPanelButtonTemplate); btnH = height
--   nav      "raised" (buttons in an inset bar) | "underline"
--   badge    "outline" | "fill"
--   kpiAccent  coloured bar on the left of KPI tiles
--   shadow   dark text shadow on headings
--   rowSel   "gradient" | "flat" selected-row fill
--   Optional tokens (fall back to the main panel / border / text / blue): side + sideBorder (list panels, role
--   "side"), head (section headings), accent (sub-headings, lilac in tritone).
--   panel.kind "thin": 1 px dark line plus a faint lighter inner line (panel.light).
--   iconQuality  item icons get a quality-coloured border
--   chrome   standalone window: portrait medallion, title plaque, red action buttons
--   plaque   title plaque style (used when chrome.plaque): fill = { top, bottom } gradient, tex = { paths, tint }
--            overlay, edge = "bevel" (light, dark, w) | "line" (border, w), trim = inner hairline colour,
--            text = title colour, h = height
local A = AHLedger
local UI = A.UI

local T = { order = { "stone", "midnight", "blizzard", "tritone" } }
UI.Themes = T

local function hex(s, a)
  return { tonumber(s:sub(1, 2), 16) / 255, tonumber(s:sub(3, 4), 16) / 255, tonumber(s:sub(5, 6), 16) / 255, a or 1 }
end

local ROCK = "Interface\\FrameGeneral\\UI-Background-Rock"
local DARK = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark"
local MARBLE = "Interface\\FrameGeneral\\UI-Background-Marble"

-- Stone: dark slate panels, bronze bevels, gold Friz headings (the chosen skin).
T.stone = {
  name = "stone", label = "Stone",
  c = {
    bg = hex("2a2d33"), panel = hex("1b1d21"), border = hex("5e5238"),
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
  btn = "raised", btnH = 24, nav = "raised", badge = "outline", kpiAccent = false, shadow = true, rowSel = "gradient",
  chrome = { portrait = true, plaque = true, redActions = true },
  -- bronze-bevelled slate tab with a rock grain and a gold hairline
  plaque = {
    fill = { hex("3a3f48"), hex("1a1c20") }, tex = { paths = { ROCK, DARK }, tint = { 0.6, 0.62, 0.7, 0.25 } },
    edge = "bevel", light = hex("c4a257"), dark = hex("1c150a"), trim = hex("5e5238", 0.9), text = hex("f0c24a"), h = 28,
  },
}

-- Midnight: the previous look, near-black translucent panels with a 1 px muted-gold border.
T.midnight = {
  name = "midnight", label = "Midnight",
  c = {
    bg = { 0, 0, 0, 0 }, panel = { 0.035, 0.045, 0.065, 0.86 }, border = { 0.50, 0.42, 0.22, 0.85 },
    gold = { 0.93, 0.76, 0.33 }, text = { 1, 1, 1 }, muted = { 0.56, 0.59, 0.65 }, dim = { 0.38, 0.40, 0.45 },
    green = { 0.31, 0.84, 0.47 }, red = { 0.96, 0.40, 0.40 }, blue = { 0.40, 0.66, 1.00 },
    orange = { 1.00, 0.63, 0.26 }, grey = { 0.62, 0.64, 0.68 },
    label = { 0.56, 0.59, 0.65 }, num = { 1, 1, 1 },
    line = { 0.93, 0.76, 0.33 }, area = { 0.93, 0.76, 0.33, 0 }, grid = { 1, 1, 1, 0.08 }, hi = { 1, 0.9, 0.6, 0.07 },
    rowline = { 1, 1, 1, 0.05 },
    btnBg = { 1, 1, 1, 0.04 }, btnSelBg = { 0.93, 0.76, 0.33, 0.20 }, btnFg = { 0.56, 0.59, 0.65 }, btnSelFg = { 1, 1, 1 },
    btnLight = { 1, 1, 1, 0.14 }, btnDark = { 1, 1, 1, 0.14 }, navBg = { 0, 0, 0, 0 }, badgeBg = { 0, 0, 0, 0 },
    field = { 1, 1, 1, 0.05 }, fieldEdge = { 1, 1, 1, 0.14 },
  },
  panel = { kind = "flat", w = 1 },
  tex = {},
  btn = "flat", btnH = 22, nav = "underline", badge = "fill", kpiAccent = true, shadow = false, rowSel = "flat",
  chrome = {},
  -- slim flat tab, translucent near-black with the muted-gold hairline (not shown: this skin has no plaque chrome)
  plaque = {
    fill = { { 0.07, 0.09, 0.13, 0.96 }, { 0.03, 0.04, 0.06, 0.96 } }, edge = "line", w = 1,
    border = { 0.50, 0.42, 0.22, 0.85 }, text = { 0.93, 0.76, 0.33 }, h = 24,
  },
}

-- Classic (key "blizzard", kept for saved settings): the game's light marble backdrop (as the classic AH frame), thin dark insets, stock red buttons, portrait and gold title plaque.
T.blizzard = {
  name = "blizzard", label = "Classic",
  c = {
    bg = hex("3a3833"), panel = { 0, 0, 0, 0.38 }, border = hex("6a5a34", 0.9),
    gold = { 1, 0.82, 0 }, text = { 1, 1, 1 }, muted = hex("b3ad9c"), dim = hex("8a8578"),
    green = hex("4fe070"), red = hex("ff6a5a"), blue = hex("5aa0f0"), orange = hex("ff9a3a"), grey = hex("a09c90"),
    label = { 1, 0.82, 0 }, num = { 1, 1, 1 },
    line = { 1, 0.82, 0 }, area = { 1, 0.82, 0, 0.07 }, grid = { 1, 1, 1, 0.09 }, hi = { 1, 0.9, 0.6, 0.08 },
    rowline = { 1, 1, 1, 0.06 },
    btnBg = { 1, 1, 1, 0.04 }, btnSelBg = { 1, 0.82, 0, 0.2 }, btnFg = hex("b3ad9c"), btnSelFg = { 1, 1, 1 },
    btnLight = { 1, 1, 1, 0.14 }, btnDark = { 1, 1, 1, 0.14 }, navBg = { 0, 0, 0, 0.55 }, badgeBg = { 0, 0, 0, 0.5 },
    field = { 0, 0, 0, 0.5 }, fieldEdge = { 1, 1, 1, 0.18 },
  },
  panel = { kind = "flat", w = 1 },
  tex = { view = { paths = { MARBLE, ROCK }, tint = { 0.82, 0.82, 0.82, 1 } } },
  btn = "native", btnH = 22, nav = "underline", badge = "outline", kpiAccent = false, shadow = true, rowSel = "gradient",
  chrome = { portrait = true, plaque = true, redActions = true },
  -- compact near-black tab in the stock grey studded tooltip border, gold title (the classic dialog look)
  plaque = {
    fill = { hex("1c1d22"), hex("0b0b0e") }, edge = "tooltip", border = { 0.62, 0.62, 0.64, 1 },
    text = { 1, 0.82, 0 }, h = 26, minW = 170, pad = 40, y = 13,
  },
}

-- Theme by name; unknown or missing names give the default.
function T.Get(name) return T[name] and T[name].c and T[name] or T.stone end

-- Tri-tone: three tones on a rock frame. Tone 1 = the view backdrop (rock), tone 2 = side/list panels
-- (slate blue-grey), tone 3 = main content panels (near black). Thin dark borders, gold-gradient
-- selection, gold labels, stock red buttons, portrait and title plaque.
T.tritone = {
  name = "tritone", label = "Tri-tone",
  c = {
    bg = hex("23211e"), panel = hex("111214"), side = hex("252a33"), border = hex("050506"), sideBorder = hex("0b0c10"),
    gold = { 1, 0.82, 0 }, text = hex("f2f2f4"), muted = hex("aaaeb8"), dim = hex("737783"),
    green = hex("4fe070"), red = hex("ff6a5a"), blue = hex("4aa3ff"), orange = hex("ff9a3a"), grey = hex("a09c90"),
    head = hex("dcdde2"), accent = hex("b99cff"),
    label = { 1, 0.82, 0 }, num = hex("ffe14a"),
    line = { 1, 0.82, 0 }, area = { 1, 0.82, 0, 0.07 }, grid = { 1, 1, 1, 0.07 }, hi = { 1, 0.9, 0.6, 0.07 },
    rowline = { 1, 1, 1, 0.07 },
    btnBg = { 1, 1, 1, 0.04 }, btnSelBg = { 1, 0.82, 0, 0.2 }, btnFg = hex("b3b6c0"), btnSelFg = { 1, 1, 1 },
    btnLight = hex("6a5a34"), btnDark = hex("0a0a0c"), navBg = { 0, 0, 0, 0 }, badgeBg = { 0, 0, 0, 0.55 },
    field = { 0, 0, 0, 0.55 }, fieldEdge = hex("3b3f4a"),
  },
  panel = { kind = "thin", w = 1, light = { 1, 1, 1, 0.07 } },
  tex = { view = { paths = { ROCK, DARK }, tint = { 0.50, 0.48, 0.47, 1 } } },
  btn = "native", btnH = 22, nav = "underline", badge = "outline", kpiAccent = false, shadow = true, rowSel = "gradient",
  iconQuality = true,
  chrome = { portrait = true, plaque = true, redActions = true },
  -- tone-2 slate fading to tone-3 black, thin dark outline with a faint inner line and a gold title
  plaque = {
    fill = { hex("303642"), hex("0f1012") },
    edge = "line", w = 1, border = hex("050506"), trim = { 0.42, 0.35, 0.16, 0.9 }, text = { 1, 0.82, 0 }, h = 26,
  },
}

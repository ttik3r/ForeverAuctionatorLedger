---
name: Forever Auctionator Ledger
description: A WoW addon ledger window with live-switchable skins (Stone, Classic, Classic dark, Terminal, EllesmereUI) inside a Blizzard frame.
colors:
  stone-bg: "#2a2d33"
  stone-panel: "#1b1d21"
  stone-border: "#5e5238"
  stone-gold: "#f0c24a"
  stone-text: "#ebe3cf"
  stone-muted: "#a39b88"
  stone-dim: "#857f70"
  stone-num: "#f4ecd2"
  stone-nav-bg: "#14161a"
  stone-dialog: "#1b1d21"
  stone-btn-bg: "#2a2418"
  stone-btn-sel-bg: "#41361d"
  stone-btn-fg: "#e6d8b0"
  stone-btn-sel-fg: "#ffd24a"
  stone-btn-light: "#8a7444"
  stone-btn-dark: "#2a2112"
  stone-line: "#f2c94c"
  stone-grid: "#34312a"
  stone-green: "#5fd678"
  stone-red: "#f06a5a"
  stone-blue: "#5aa0f0"
  stone-orange: "#ee8a3a"
  stone-grey: "#9a9588"
  classic-bg: "#3a3833"
  classic-panel: "rgba(0, 0, 0, 0.38)"
  classic-dialog: "#15140f"
  classic-border: "rgba(106, 90, 52, 0.9)"
  classic-gold: "rgb(255, 209, 0)"
  classic-text: "#ffffff"
  classic-muted: "#b3ad9c"
  classic-dim: "#8a8578"
  classic-nav-bg: "rgba(0, 0, 0, 0.55)"
  classic-btn-bg: "rgba(255, 255, 255, 0.04)"
  classic-btn-sel-bg: "rgba(255, 209, 0, 0.2)"
  classic-btn-fg: "#b3ad9c"
  classic-btn-line: "rgba(255, 255, 255, 0.14)"
  classic-field: "rgba(0, 0, 0, 0.5)"
  classic-field-edge: "rgba(255, 255, 255, 0.18)"
  classic-grid: "rgba(255, 255, 255, 0.09)"
  classic-green: "#4fe070"
  classic-red: "#ff6a5a"
  classic-blue: "#5aa0f0"
  classic-orange: "#ff9a3a"
  classic-grey: "#b4afa2"
  classicdark-bg: "#0c0c0e"
  classicdark-panel: "#141416"
  classicdark-side: "#101012"
  classicdark-border: "#3a3426"
  classicdark-nav-bg: "#0a0a0c"
  classicdark-field: "#08080a"
  classicdark-chip-off: "#e6dcc0"
  classicdark-sel-fg: "#120f08"
  terminal-bg: "#111116"
  terminal-panel: "#17171e"
  terminal-side: "#1a1a23"
  terminal-border: "#2a2b37"
  terminal-cyan: "#36bcd8"
  terminal-text: "#dcdee6"
  terminal-head: "#f2f3f7"
  terminal-muted: "#8b8fa2"
  terminal-dim: "#606478"
  terminal-nav-bg: "#14141a"
  terminal-btn-bg: "#1f2029"
  terminal-btn-sel-bg: "rgba(54, 188, 216, 0.22)"
  terminal-btn-fg: "#b6b9c8"
  terminal-btn-line: "#30323f"
  terminal-field: "#0e0e13"
  terminal-field-edge: "#2d2f3c"
  terminal-green: "#4fd77c"
  terminal-red: "#ee5d55"
  terminal-blue: "#8e9cff"
  terminal-orange: "#f0a348"
  terminal-grey: "#8d909e"
  terminal-grid: "rgba(255, 255, 255, 0.05)"
  ellesmere-accent: "#0cd29d"
  ellesmere-panel: "#141414"
  ellesmere-border: "#333333"
  ellesmere-text: "#ebebeb"
  ellesmere-muted: "#9e9e9e"
  ellesmere-dim: "#6b6b6b"
typography:
  base:
    fontFamily: "GameFontHighlight"
  small:
    fontFamily: "GameFontHighlightSmall"
  label:
    fontFamily: "GameFontNormalSmall"
  big:
    fontFamily: "GameFontHighlightHuge"
  title:
    fontFamily: "GameFontNormalLarge"
  normal:
    fontFamily: "GameFontNormal"
spacing:
  win-top: "28px"
  win-pad: "6px"
  win-bottom: "6px"
  title-h: "24px"
  nav-h: "32px"
  nav-gap: "6px"
  tab-pad: "20px"
  header-h: "24px"
  kpi-h: "74px"
  terminal-win-top: "26px"
  terminal-title-h: "22px"
  terminal-nav-h: "26px"
  terminal-nav-gap: "4px"
  terminal-header-h: "20px"
  terminal-kpi-h: "62px"
  terminal-row-h: "20px"
rounded:
  none: "0px"
components:
  button-stone:
    backgroundColor: "{colors.stone-btn-bg}"
    textColor: "{colors.stone-btn-fg}"
    height: "24px"
  button-stone-selected:
    backgroundColor: "{colors.stone-btn-sel-bg}"
    textColor: "{colors.stone-btn-sel-fg}"
    height: "24px"
  button-classic:
    backgroundColor: "{colors.classic-btn-bg}"
    textColor: "{colors.classic-btn-fg}"
    height: "22px"
  button-terminal:
    backgroundColor: "{colors.terminal-btn-bg}"
    textColor: "{colors.terminal-btn-fg}"
    height: "20px"
  button-terminal-selected:
    backgroundColor: "{colors.terminal-btn-sel-bg}"
    textColor: "#ffffff"
    height: "20px"
  field-terminal:
    backgroundColor: "{colors.terminal-field}"
    textColor: "{colors.terminal-text}"
  panel-stone:
    backgroundColor: "{colors.stone-panel}"
    textColor: "{colors.stone-text}"
  panel-classic:
    backgroundColor: "{colors.classic-panel}"
    textColor: "{colors.classic-text}"
  panel-terminal:
    backgroundColor: "{colors.terminal-panel}"
    textColor: "{colors.terminal-text}"
---

# Design System: Forever Auctionator Ledger

Code-level detail (module layout, Skin API, how to add a theme) lives in [docs/design.md](docs/design.md). This file records the visual rules. Theme data is plain Lua in `ForeverAuctionatorLedger/Source/UI/Themes.lua`; metrics and components are built in `ForeverAuctionatorLedger/Source/UI/Skin.lua`. There is no CSS; the Lua tables are the tokens.

## Overview

**Creative North Star: "The Same Ledger in Many Lights"**

One ledger, several skins. Stone is dark slate with bronze bevels and gold headings. Classic is the game's own marble and stock red buttons, close to the Auction House. Classic dark is Classic with the marble off. Terminal is a dense, flat, near-black blue-grey sheet with one cyan accent; EllesmereUI is Terminal's shape in the EllesmereUI suite's greys and accent. Every screen reads colour, panel kind, button, nav and chrome style from the active theme, so no screen shows another theme's look.

**Key Characteristics:**
- Skins (`Themes.order`): Stone, Classic (theme key `blizzard`, kept for saved settings), Classic dark (`classicdark`), Terminal, EllesmereUI (`ellesmere`, offered only while EllesmereUI is loaded). Skins switch live; every built view re-skins at once.
- The standalone window follows the player's pick.
- Helpers attached to a default Blizzard window follow the Fixed Blizzard Rule below. Other helpers keep a fixed skin or follow the selected one.
- Blizzard frame outside, addon skin inside.
- Text size scales all UI. Layouts hold at minimum window size (840 x 498) and largest text size.
- Semantic colours (green gain, red loss, blue, orange, grey) are in every theme and carry meaning, not decoration. Category colours (below) name a source of gold and stay apart from green, red, the accent, the AH badge colours and each other.

## Colors

Each theme owns a full token set (`c` in Themes.lua), copied into `Skin.C`. Tokens: `bg` (view), `panel`, `dialog`, `border`, `gold`, `text`, `muted`, `dim`, `green`, `red`, `blue`, `orange`, `grey`, `label` (headings), `num` (big numbers), `line` and `area` (profit line), `grid`, `hi` (row hover), `rowline`, `btnBg/btnSelBg/btnFg/btnSelFg/btnLight/btnDark`, `navBg`, `field/fieldEdge`, and the category colours `catAh/catMail/catTrade/catQuest/catVendor/catLoot/catSpend/catOther`. Optional tokens and their fallbacks: `side` (panel), `sideBorder` (border), `head` (text), `accent` (blue), `zebra` (clear), `ring` (goblin green), `chipOff` (dim; an unselected chip's label on a native button). Theme field `selFg` is the text on a gold-filled tab or sidebar item.

### Category colours
One colour per source of gold, set per skin (`cats()` in Themes.lua) and read through `Skin.CatColor(key)` (`Skin.CAT_COLORS` for a chart's parts). A source has the same colour on every page: its Activity badge and chip, the dots of Where gold came from, the profit chart's parts and their legend.

| Token | Sources | Stone | Classic, Classic dark | Terminal, EllesmereUI |
|---|---|---|---|---|
| catAh | Auction house | #6cc3ef | #72c0f8 | #3c9add |
| catMail | Mail | #c08ae0 | #d09cff | #c991f0 |
| catTrade | Trades | #5db7a9 | #5fd3c6 | #68c59a |
| catQuest | Questing | #dcc77a | #e8d878 | #ebc65c |
| catVendor | Vendors | #b8c08e | #c2cc8a | #cbbd96 |
| catLoot | Looting | #cc8868 | #db9470 | #cf8a74 |
| catSpend | Repairs, taxis, trainers, respecs | #d47b9b | #f07fae | #e278ad |
| catOther | Transfers, other, everything but the AH | #b0b4c4 | #b8bccc | #bcc8d0 |

### Stone
- **Slate View** (#2a2d33): window view background, under a rock tile tinted (0.50, 0.52, 0.60, 0.35).
- **Deep Slate Panel** (#1b1d21): panels and dialogs; rock grain tinted (0.55, 0.57, 0.64, 0.20) over it.
- **Bronze Border** (#5e5238): panel border light edge, field edge; bevel dark is #08080a.
- **Ledger Gold** (#f0c24a): headings and `label`; chart line is #f2c94c with area at 9% alpha.
- **Parchment Text** (#ebe3cf), muted (#a39b88), dim (#857f70), big numbers (#f4ecd2).
- **Bar Black** nav (#14161a), search field rgba(0,0,0,0.35) with a bronze edge (#5e5238).
- **Bronze Button** fill (#2a2418), selected fill (#41361d), text (#e6d8b0), selected text (#ffd24a), bevel light (#8a7444), dark (#2a2112).
- Dialog fill is the panel colour; no `accent` token, so sub-headings fall back to blue (#5aa0f0).
- Grid (#34312a), row hover rgba(255,230,153,0.07), row line (#786440 at 22%).
- Semantic: green (#5fd678), red (#f06a5a), blue (#5aa0f0), orange (#ee8a3a), grey (#9a9588).

### Classic
- **Marble Grey** view (#3a3833) under a marble tile (Blizzard UI-Background-Marble, rock fallback) tinted (0.82, 0.82, 0.82, 1).
- **See-through Panel** rgba(0,0,0,0.38); dialog (#15140f); border rgba(106,90,52,0.9).
- **Blizzard Gold** rgb(255,209,0): `gold`, `label`, chart line (area at 7%).
- **White text** (#ffffff, also big numbers), muted (#b3ad9c), dim (#8a8578).
- Nav bar rgba(0,0,0,0.55), field rgba(0,0,0,0.5) with edge rgba(255,255,255,0.18).
- Button tints: fill rgba(255,255,255,0.04), selected rgba(255,209,0,0.2), text (#b3ad9c), selected text white, bevel light and dark rgba(255,255,255,0.14). Real buttons are the stock red `UIPanelButtonTemplate`.
- Grid rgba(255,255,255,0.09), row line 6% white, row hover rgba(255,230,153,0.08).
- Semantic: green (#4fe070), red (#ff6a5a), blue (#5aa0f0), orange (#ff9a3a), grey (#b4afa2).

### Classic dark
Classic's tables and code path (native red buttons, portrait, plaque) with the marble off.
- View (#0c0c0e), flat panel (#141416), side panel (#101012), border and side border (#3a3426), nav bar (#0a0a0c), field (#08080a), row line 5% white.
- `accent` is the gold; unselected chip labels (#e6dcc0).
- Gold-filled selected nav tab (`nav = "fill"`) and sidebar item (`sideSel = "solid"`), text on them #120f08; a gold rule under panel headings (`headRule`); gold check box edges (`goldCheck`).

### Terminal
- **Ink View** (#111116), **Terminal Panel** (#17171e), **Side Panel** (#1a1a23, list panels), border (#2a2b37).
- **Single Cyan** (#36bcd8): the only accent. `gold`, `label`, `accent`, `ring`, chart line (area at 10%), selected tab, chips.
- Text (#dcdee6), headings and big numbers (#f2f3f7), muted (#8b8fa2), dim (#606478).
- Nav bar (#14141a), field (#0e0e13) with edge (#2d2f3c).
- Button (#1f2029), selected rgba(54,188,216,0.22), text (#b6b9c8), selected text white, line (#30323f).
- Grid and row hover 5% white, row line 3.5% white, zebra 2.2% white on every other row.
- Semantic: green (#4fd77c), red (#ee5d55), blue (#8e9cff), orange (#f0a348), grey (#8d909e).

### EllesmereUI
Terminal's flags, layout and compact tables in neutral greys: border #333333, text #ebebeb, muted #9e9e9e, dim #6b6b6b, Terminal's semantic colours. `Themes.TintEllesmere(accent, panel)` takes the accent and panel tone from EllesmereUI while it is loaded (defaults #0cd29d and #141414): the accent fills `gold`, `label`, `line`, `accent`, `ring`, `area` (10%) and `btnSelBg` (22%); the panel tone sets `panel` and `dialog`, and darker or lighter shades for `bg`, `side`, `navBg`, `field` and `btnBg`.

### Named Rules
**The One Accent Rule.** Terminal and EllesmereUI use their accent for every accent and no gold. Stone and Classic use gold for money, selection and the chart line.
**The Quiet Gold Rule.** Gold marks money, a total in the gold-coin sense, and selection (the sorted column, the picked chip, a focused field). A heading, a caption, a link or a column head is not gold: panel titles are `label`, captions `muted`, column heads `muted`, links `accent`, a totals row `text`.
**The Token Rule.** Colour a texture or text through a skin token (`Skin.SetColor`, `Skin.Text`, `Skin.Color`) so it follows theme changes. No literal colours in views.
**The Fixed Blizzard Rule.** A helper attached to a default Blizzard window (the AH helper panel and any like it) uses the Classic look with fixed Blizzard-style colours, whatever the skin.

## Typography

Fonts are Blizzard font objects owned by the addon (names `AHLedgerFont*`), each a copy of a game font. No custom typefaces. Headings use the game's Friz Quadrata via the font objects.

**Roles:** base (`GameFontHighlight`; raised and flat button text), small (`GameFontHighlightSmall`; KPI captions, range chips), label (`GameFontNormalSmall`; small headings, column heads, badges), big (`GameFontHighlightHuge`, falling back to `GameFontHighlightLarge`; KPI values, 2 pt larger through the `kpi` font), title (`GameFontNormalLarge`), normal (`GameFontNormal`; native button text, flat title bar and panel text), disable and disableSmall (list empty text).

### Headings
- **Panel titles** (`Skin.Heading` at the panel level, used by `Skin.Panel` and its callers) are sentence case in the base font and the `label` colour, followed by a range chip: a second, small font string in `muted` (" · 30 days"). `UI.FitRangeHeader` shortens the chip, then the title, to the room; `UI.HeaderWidth` measures both.
- **KPI captions** are sentence case in the small font and `muted`.
- **Column heads** stay uppercase (the key is sentence case, the head `:upper()`s it) in `muted`; the sorted column is gold.
- **Unknown values** show a dim en dash (`UI.UNKNOWN`), never "?". A tooltip says why.
- Other small headings (`Skin.Label`) are uppercase.

### Text size
- `Skin.ApplyTextSize(offset)` sets every addon font to its Blizzard base size plus `offset` points (minimum 8 pt). It runs live; font objects update their users.
- Text size scales all UI. After a text-size or theme change, `Skin.OnRelayout` callbacks re-run layouts built from `Skin.Metric` and `Skin.RowH`.
- Row heights never fall below text height plus 6 px, so larger text grows rows instead of clipping.
- Layouts hold at the minimum window size (840 x 498) with the largest text size.
- Stone and Classic headings carry a dark text shadow (`shadow`); Terminal and EllesmereUI have none.

## Layout

### Spacing
One scale, `Skin.Space`: xs 4, s 8, m 12, l 16. Panels and tiles sit 8 apart (`Space.s`: the Ledger, Stats and Market gutters), a panel's contents 12 in (`Space.m`), a row's rows 4 in from the panel edge with 8 of text padding so the text lines up with the title. A panel's first row starts a fixed 10 px below the title line (`Skin.HEAD_GAP`; `Skin.HeadH()` is the whole head: 8 above, the title's height, the gap). Ledger panel rows are 21 px (`Skin.PanelRowH()`: the theme's `layout.rowH` where it sets one, Terminal 20, and never under the text height plus 6). KPI tiles pad 10 above and below, 14 left and 12 right (`Skin.KPI_INSET` 26 in all).

Window: Blizzard `ButtonFrameTemplate` outside; the skinned view inside. Minimum size 840 x 498, default 960 x 560 plus the title offset. Panels have roles `main` and `side` (`side` list panels use `side`/`sideBorder` where a theme defines them).

Metrics (`Skin.LAYOUT` stock values; a theme's `layout` table overrides; read through `Skin.Metric`):

| Metric | Stock (Stone, Classic, Classic dark) | Terminal, EllesmereUI |
|---|---|---|
| winTop (view top inset) | 28 (not in `Skin.LAYOUT`: the view starts under the template's title bar; a drawer reads `Metric("winTop") or 28`) | 26 |
| winPad (view side inset) | 6 | 6 |
| winBottom | 6 | 6 |
| titleH (flat title bar) | 24 | 22 |
| navH | 32 | 26 |
| navGap | 6 | 4 |
| tabPad | 20 (Goblinomics' 11 tabs fit at 960 px) | 20 |
| headerH (list header) | 24 | 20 |
| kpiH (KPI tile) | 74 | 62 |
| rowH (per 28 px stock row) | rows keep their own heights | 20 |

Compact metrics for the Goldmaking pages (`Skin.COMPACT`, theme `compact` overrides, read through `Skin.Compact`): barH 26, btnH 22, gap 3, rowH 24; Terminal and EllesmereUI: barH 24, btnH 20, gap 2, rowH 20.

With the portrait shown (Stone, Classic, Classic dark), the nav tabs step right of the portrait.

### Frames and drawers
- **The Frame Rule.** Blizzard frame outside, the addon's skin inside.
- **Drawers and side frames** that belong to the window (the item peek drawer) wear the window's own frame: the same Blizzard frame template on Classic and Stone, the flat chrome border and title bar on Terminal. They have no title, portrait or close X of their own; their hint and actions (Open in Market, Close) sit in the title strip, as the window's gold, gear and close do in its own.
- Drawer content box is inset like the window's view: winPad on the sides, winTop on top, winBottom on the bottom.
- Drawers sit on an opaque page backdrop (theme `bg` plus the view tile) under the panel fill, because a theme's panel fill may be see-through (Classic panel is 38% black).
- **AH helper panel** (`AHPanel.lua`): `ButtonFrameTemplate`, under the Fixed Blizzard Rule.

## Elevation & Depth

Depth comes from borders, bevels and tonal layers; there are no drop shadows on panels.
- **Stone:** inset panels (2 px border, bronze light edge #5e5238, dark edge #08080a), rock grain over the panel fill, raised bevelled buttons.
- **Classic:** flat 1 px panels at 38% black over the marble view; thin dark insets; native buttons. Classic dark: the same panels opaque (#141416) on a near-black view.
- **Terminal, EllesmereUI:** flat 1 px lines, no textures, tonal steps between view, panel and side (Terminal #111116, #17171e, #1a1a23).
- Panel kinds: `inset`, `flat`, and `thin` (1 px dark line plus a faint lighter inner line; supported by `Skin.Panel`, no theme uses it).
- Panel titles: the title style from Typography at (12, -8); themes with `headRule` draw a gold rule under them at 55%.
- Selected rows: `gradient` fill (Stone, Classic, Classic dark) or `flat` fill (Terminal, EllesmereUI).

## Shapes

Square corners throughout; the form language is rectangles with 1 to 2 px borders. Chrome per theme:
- **Stone:** portrait medallion plus title plaque. Plaque: gradient #3a3f48 to #1a1c20 with rock grain (0.6, 0.62, 0.7, 0.25), bevel edge light #c4a257 / dark #1c150a, inner trim #5e5238 at 90%, gold title (#f0c24a), height 28.
- **Classic:** portrait plus compact near-black plaque (gradient #1c1d22 to #0b0b0e) in the stock grey tooltip border (0.62, 0.62, 0.64), gold title (255, 209, 0), height 26, min width 170, pad 40, y 13.
- **Terminal, EllesmereUI:** `chrome.flat`: the template's border and title bar give way to a flat panel with a slim title bar of the addon's own (22 px), title in `normal` font. No portrait, no plaque.
- Item icons: 1 px white edge at 18%, texture cropped 7% on each side. (Themes.lua lists an `iconQuality` flag for a quality-coloured edge; no theme sets it.)
- Badges (`Skin.Badge`, 16 px high, 62 px wide by default): the kind's label in its colour. Stone and Classic draw it outlined (`badgeBg` fill, 1 px border in the colour); Terminal and EllesmereUI as a 20% tint of the colour with no border (theme `badge`). Kinds and colours (`Skin.KINDS`): Sold green, Bought blue, Posted gold, Expired grey, Cancelled orange; the Other kinds take their category colour.

## Components

### Buttons
One style per theme for every button; a primary action (`Skin.ActionButton`) is that style highlighted. Button heights come from `btnH`, or `Skin.Compact("btnH")` on the Goldmaking pages (pass `"compact"` as the height), never a literal; both re-height on a skin change. A height that is deliberately different (a title-bar close X, a row button capped at its row) is a number with a one-line reason beside it.
- **Stone (`raised`, 24 px):** bevelled bronze; selected fill #41361d with gold text #ffd24a; pressed flips the bevel.
- **Classic, Classic dark (`native`, 22 px):** stock `UIPanelButtonTemplate`; the primary action is the stock button; an unselected chip's label is `chipOff`.
- **Terminal, EllesmereUI (`flat`, 20 px):** flat fill, 1 px line (`btnLight`); primary action is the accent fill.
- Hover: a 6% white additive light on raised and flat buttons. Disabled: `dim` text; raised keeps its frame over a 60% fill, flat drops to a faint edge.
- Chips are buttons with a selected state (`SetSelected`). Selected: raised `btnSelBg` fill, `btnSelFg` text, bevel flipped; flat the accent at 20% with an accent edge and `btnSelFg` text; native the stock lit highlight with gold text (off: `chipOff`).

### Navigation
- **Stone:** `raised`, buttons in an inset bar (#14161a).
- **Classic:** `underline` on a rgba(0,0,0,0.55) bar.
- **Classic dark:** `fill`: the selected tab is filled gold with `selFg` text; the selected sidebar item too (`sideSel = "solid"`).
- **Terminal, EllesmereUI:** `underline`, selected tab in the accent.

### KPI tiles
Height 74 (Terminal and EllesmereUI 62), a small muted sentence-case caption, the `kpi` font (big plus 2 pt) for the value in `num`, muted sub-line; padding 10 / 12 / 10 / 14. A 3 px bar inside the left border, in the colour the tile passes (gain, loss, the AH, a warning), on every skin.

### Where gold came from
One row per source: a bar in its category colour at 30% behind the label, with a 2 px edge at 100%, as wide as the source's share of the largest in or out (never under 4 px; a "+N more" row and the total have none), In in the text colour, Out muted, Net signed green or red, so each row has one coloured amount. The total row is in `text`.

### Lists
Header 24 px (Terminal and EllesmereUI 20, column heads `muted`); rows 28 px stock (20) with `rowline` dividers, `hi` hover and a faint zebra where the theme has `zebra`. Row heights follow `Skin.RowH`.

An empty list shows `Skin.Empty`, centred with 12 px side insets: a dim glyph, the line in `muted` (normal font), the reason it is empty in `dim` (small font) and, when something hides the rows, a "Show all" button that clears it (`opts.emptyAction`, built by `UI.ShowAllAction`). The button clears exactly what the reason names, and nothing else. A list with an empty reason and no filter to clear shows the glyph and the line only.

### Tooltips
`Skin.Tip(owner, anchor)` builds every tooltip from line kinds; no view sets a tooltip colour itself. GameTooltip is the client's frame and looks the same in every skin, so the colours are one fixed palette (`Skin.TIP`), not theme tokens.
- **Title:** white, or gold for a heading. **Line:** grey (0.8), wrapped; `"dim"` for a side note. **Data:** a grey label with a white value on the right.
- **Good:** green. **Warn:** orange. A loss is a red line.
- **Hint:** `<Key> action`, the key in gold and the action in dim (0.55), for example "Click open it in Activity". Keys are the `Skin.KEY` labels: Click, Shift-click, Ctrl-click, Alt-click, Right-click, Drag, Press. Hints come last, after one blank line, one per line; the action has no trailing period.
- **Show** ends the chain. List `onTooltip` callbacks get the open GameTooltip and wrap it with `Skin.TipOn`.
- **Help** (`Tip:Help(spec, status)`, the bar's (?) and the other help tooltips): top to bottom a gold title, the orange status (what is going on now, only while there is any), a white intro, then per section a blank line, a blue heading and its rows, and last a dim foot. A row is a formula (light green, on its own line), a term (a gold "Term:" and grey text), a mouse or key name from `Skin.KEY` (Clicks sections) or a grey sentence. Every line is wrapped here to `Skin.HELP_WIDTH` (300 px) and never wider; a formula breaks only at a space.

### Fields
- Search boxes (`Skin.SearchBox`) use `field` fill and `fieldEdge` outline; the edge turns gold while the box has focus.
- Check boxes (`Skin.Check`): a 14 px box in `field` / `fieldEdge` with a gold tick; themes with `goldCheck` draw the box edge gold. Disabled (`SetEnabled(false)`): box edge, tick and label in `dim`, no hover light, clicks ignored.
- Dropdowns (`Skin.Dropdown`): a button in the skin's style, labelled with the picked entry (left-aligned) that opens a radio menu. A down chevron sits at the right edge (`btnFg`; gold on a native button; `dim` when disabled); the label truncates before it and `fit` grows the button to the widest choice plus the chevron.

### Headings
`Skin.Heading(parent, text, level)` is the one heading; levels:
- **panel:** `base` font, sentence case, `label` colour, a range chip after it (`fs.chip`, see Headings above; a panel's title, `Skin.Panel` uses it); a gold rule at 55% under it only in themes with `headRule`.
- **section:** `normal` font in `head`, a faint `border` rule under it (optional), a muted count (`SetCount`).
- **sub:** `label` font in `accent`, no rule.

### Icon buttons
`Skin.IconButton(parent, icon, size, onClick, button, opts)`: a bare icon (texture or atlas), no chrome. `dim` at rest, `gold` while on (`SetOn`) or hovered, `muted` at 40% when disabled; every tint is a token and follows the skin. `opts.fixed` (sixth argument, after an optional existing `button`) keeps the Blizzard grey and gold for a helper under the Fixed Blizzard Rule.

### Money
- `Skin.Money(v, colour)` formats with the short coin text; `Skin.Signed(v)` is "+1g" in green, "-1g" in red and "0" in muted.
- A price from another version of the item (not the exact suffix) carries an orange "~" in front (`Skin.InexactText`), explained on hover.

### Bars and scrolling
- `Skin.Bar`: a track in text colour at 9%; the fill is green from 50%, orange from 25%, red below, unless the caller names a colour.
- `Skin.ScrollIndicator`: a track at 7% text colour with a 60% gold thumb.

### Goblinomics switch
A lit ring in goblin green (0.55, 1, 0.33) where drawn as a line, or the theme's `ring`; the portrait medallion keeps its green art. On and off never look alike.

### Charts
`Chart.lua` colours its line and area from the `line` and `area` tokens and its grid from `grid`.

## Do's and Don'ts

### Do:
- **Do** read colours, metrics and styles from the active theme (`Skin.C`, `Skin.Metric`, `Skin.Compact`, `Skin.RowH`).
- **Do** verify every new layout at 840 x 498 with the largest text size, on every skin.
- **Do** put new window-owned drawers in the window's frame, inset by winPad / winTop / winBottom, over an opaque page backdrop.
- **Do** give a new helper attached to a default Blizzard window the Classic look.
- **Do** re-skin live: register view code with `Skin.OnSkin` / `Skin.OnRelayout`.
- **Do** make headings with `Skin.Heading` and icon-only buttons with `Skin.IconButton`.

### Don't:
- **Don't** give a drawer or side frame its own title, portrait or close X.
- **Don't** rely on a theme's panel fill for opacity; Classic's is 38% black.
- **Don't** add gold to Terminal or EllesmereUI, or a second accent colour.
- **Don't** hard-code a colour, font size or row height in a view, or a 6 / 10 / 14 gap where the spacing scale has a step.
- **Don't** pass a literal height to a button; it comes from `btnH` or `Skin.Compact("btnH")`.
- **Don't** colour an icon button with literals (grey at rest, gold on hover); use `Skin.IconButton`.
- **Don't** set a heading, caption or link in gold, or write a heading in capitals except a column head.
- **Don't** show one theme's button or nav style in another theme.
- **Don't** colour a source of gold green or red, or a gain or loss in a category colour.

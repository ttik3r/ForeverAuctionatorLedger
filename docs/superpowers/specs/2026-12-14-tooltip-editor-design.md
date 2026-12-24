# Tooltip editor (AGB-538)

The editor as built is the Tooltip Editor window (AGB-552, AGB-556), described in [docs/design.md](../../design.md),
"Tooltip editor": its key switch is the On / Shift / Alt chips beside Edit view / Player view, and holding Shift or Alt
while it is open switches the preview to that key. This spec keeps the AGB-538 design it started from.

Settings > Tooltips today is a long list of cycle buttons, one per line (On / Shift / Alt / Off), and the player can't
see what a setting does to a tooltip without closing Settings and hovering an item. AGB-538 turns the Lines part of the
page into an editor: presets, the lines as chips in their groups, and a live preview of a real item's tooltip beside
the Settings window.

Scope, from ttik3r on AGB-538: a switch for No key / Shift / Alt (no Ctrl; AGB-556 made it the On / Shift / Alt chips), a preview across sample items (a BoE item, a
soulbound item, Thin Leather), the preview in the empty space right of the Settings window, chips that edit the key the
switch shows, Minimal / Trader / Full presets, and the chips replace today's list of cycle buttons.

Builds on AGB-537: the line modes are On, Shift, Alt and Off (Ctrl is gone), and the defaults are Minimal (below).

## The page

Settings > Tooltips keeps its top part as it is: the module switch, What shows (hide the vendor sell price line, Last
sold and last bought, Ledger rows in Ledger's lists, the hint) and Numbers (Sell verdict placement, Period, Trend
threshold, Low supply). The Disenchant AH button moves from under the Disenchant line into Numbers.

The Lines heading and its cycle buttons are replaced by:

1. **Presets**: three buttons, Minimal, Trader, Full. A click sets every line's mode at once (table below) and the Last
   sold / Last bought switch. The button whose modes match the current ones shows as selected; none does once the
   player changes a line.
2. **Chips**, under the heading "Item lines" (one name for search and Jump to) and a note "Shown with no key
   held", "Shown while Shift is held" or "Shown while Alt is held", following the switch. One chip per item line of `T.LINES` (every line without `unit = true`), grouped under the
   `T.GROUPS` headings, laid out left to right
   and wrapped to the page width. A chip is a check box with a short label ("Sell chance", "Volatility", "Who knows
   it"); its hover is the line's `help` text and its mode.
3. **Mob tooltips**, a section of its own under the item editor, with its own heading and a line saying it sets what
   hovering a mob you have looted shows. It holds the mob lines (`unit = true`: mobWorth, mobMore) as today's cycle
   buttons (On / Shift / Alt / Off), each with its help. The item presets, the switch and the item preview don't touch
   or show them; the Mobs group gets no chips.

The page's Reset (the section reset, `SE.ResetSectionNow`) goes back to Minimal and the default options, as today.

## Chips and the switch

The switch (AGB-556: the On / Shift / Alt chips beside Edit view / Player view, On for no key) picks the key being
edited and previewed; holding Shift or Alt while the editor is open picks that key until it is released. With the
switch on key K (On edits `always`, Shift `shift`, Alt `alt`):

| Line's mode | Chip shows | A click sets the mode to |
|---|---|---|
| K | ticked | `off` |
| `always` (K is Shift or Alt) | ticked, dimmed, tagged "On" | K (the line now waits for K) |
| another key, or `off` | unticked; a line on the other key is tagged with it ("Alt") | K |

So one click moves a line to the key being edited, and a second click turns it off. Every click saves at once
(`T.Config().lines[key]`, `IS.Invalidate()`), refreshes the preview and re-reads the preset buttons.

## Presets

`T.PRESETS` in `UI/Tooltip.lua`, each a full map of item line key to mode plus `lastTrades`. Presets leave the mob
lines as they are, and `PresetOf` ignores them:

| Line | Minimal | Trader | Full |
|---|---|---|---|
| verdict | On | On | On |
| rate, market | Shift (market), Off (rate) | On | On |
| disenchant, marketVolatility, marketVolume, trendVol, rateStop | Shift | Shift | Shift |
| runnerUp, convert, rateSpeed, marketLowest, otherAH, sellThrough, sold, failed, bought, paid, flips, postHint | Off | Shift | Shift |
| sparks | Off | Off | Shift |
| craftCost, recipeWhere, recipeWho, recipeProfit, crate | Alt | Alt | Alt |
| owned, stack, vendorPrice, bagSlot | Off | Alt | Alt |
| droppedBy | Off | Off | Alt |
| Last sold / Last bought (`lastTrades`) | off | on | on |

Minimal is exactly `T.Defaults()` for the item lines (a test pins it). An item line added to `T.LINES` later needs a
mode in each preset (a
test fails otherwise).

## The preview panel

A panel attached to the Settings window's right edge, shown while the Tooltips section is the one on screen and the
window is shown; it hides with either. Top to bottom:

1. The switch: three chips, **On** (no key), **Shift**, **Alt** (AGB-556; they were tabs No key / Shift / Alt). On is
   selected each time the editor opens.
2. The sample items: a row of item buttons with icons, the selected one highlighted, each with its name on hover.
3. The tooltip: a real `GameTooltip` of the addon's own (`GameTooltipTemplate`), so it looks like the game's.
4. A grey line: "Click a Ledger line to turn it off. Shift-click an item or drop it here to preview it."

**Sample items**, found when the panel opens:

| Sample | From | Fallback |
|---|---|---|
| BoE | the first item in your bags that binds when equipped and isn't bound | a fixed BoE green |
| Soulbound | the first bound item in your bags | your equipped chest, else main hand |
| Light Leather (ttik3r asked for "Thin Leather"; Classic has none) | item 2318 | none (always there) |
| Recipe | the first recipe in your bags | a fixed vendor recipe |

The fixed ids are chosen at build time from the Classic data the addon ships and pinned by a test. An item the client
has not loaded shows its icon with "Loading..." and fills in on `GET_ITEM_INFO_RECEIVED`.

Shift-clicking an item anywhere (the `HandleModifiedItemClick` hook the Sniper and Mass buy panes use) while the panel
is shown, or dropping one on the panel (`OnReceiveDrag`, `GetCursorInfo`), adds it as a fifth button, "Your item", and
selects it. The samples last until the panel closes; nothing is saved.

**Drawing**: the game's lines come from the client (`SetBagItem` / `SetInventoryItem` for an item found in your bags
or worn, so Soulbound reads as the game shows it; `SetHyperlink` for the rest). The Ledger block is `T.Gather` with the
live config, then `T.AddBlock` with the shown key's keys (`{ shift = true }`, `{ alt = true }` or `{}`): the chip's,
or the key held while the editor is open (AGB-556). The tooltip hooks (`TooltipDataProcessor` post call,
`OnTooltipSetItem`, the deferred block and the modifier refresh) skip the preview tooltip, so the block is drawn once.

**Click to turn off**: each Ledger row of the preview (the rows `T.AddBlock` added, the header included) gets an
invisible button over it; a click sets that row's line to `off`, as the chip would. The hint row has none.

**Placement**: the panel's left edge on the window's right edge, top aligned, 300 px wide, as tall as the tooltip
needs up to the window's height. When the screen has no room on the right, it goes on the window's left. When there is
no room on either side, it sits inside the window over the page's right part, and the page leaves that space free.

## Code

- `UI/Tooltip.lua`: `T.PRESETS`, `T.PresetOf(cfg)` (the preset that matches, or nil), `T.ApplyPreset(cfg, name)`,
  `T.ChipState(mode, view)` and `T.ChipClick(mode, view)` (the table above, pure), `T.CHIP_LABEL` (short labels), and a
  skip mark for the preview tooltip in the hooks. Pure parts are tested in `tests/tooltip_editor.lua`.
- `UI/TooltipPreview.lua` (new, in the toc after `Tooltip.lua`): the panel, its switch, sample buttons, drop and
  shift-click, the preview tooltip and its click overlays.
- `UI/SettingsPage.lua`: the Tooltips section's Lines part becomes the presets and chips; it shows and hides the panel
  with the section.
- Locales: every new string in the four locale files.

## Tests

- `tests/tooltip_editor.lua`: presets cover every line, Minimal equals the defaults, `PresetOf` after a change, the
  chip table for each view, the preview skip in the hooks.
- `tests/ui_smoke.lua`: open Settings > Tooltips, the panel shows; click Shift, the preview gains the market lines;
  tick a chip, the preview shows it; click a preview row, its chip unticks; pick Trader, then Reset; pick each sample
  item; leave the section, the panel hides.
- `tests/layout_sweep.lua`: the panel at the smallest window and largest text, and the no-room placements.
  `scripts/real_smoke.lua --layout-only` in the default locale and zhCN.
- A changelog fragment and a release journey that covers it.

## Out of scope

- A preview of the mob tooltip lines.
- Saving the shift-clicked items between sessions.
- Per-character tooltip settings.

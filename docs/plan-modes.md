# Ledger and Goblinomics rollout (AHL-83–92)

The current workspace design is in [Goblinomics trading workspace](superpowers/plans/2026-12-02-goblinomics-workspace.md). The original rollout below documents the migrations and feature slices; its wireframes are historical.

Ledger is the default accounting workspace. Goblinomics is a separate trading layout that opens on the Ledger page over the same offline data. Neither mode needs a companion client or an optional network service.

## 1. Navigation map

The title-bar switch selects the workspace.

| Mode | Nav tabs |
|---|---|
| Ledger (default) | **Ledger** · Activity · Farming · Market · Crafts · Bags · Stats |
| Goblinomics | **Ledger** · Activity · Plan · Market · Sniper · Crafts · Disenchant · Vendor · Crates · Bags · Stats |

Each page lists the modes where it is a tab (`UI.PAGES[i].modes`, FAL-290). A page that is no tab in the mode still opens through links and slash commands; the window shows it with no tab selected.

| Original rollout surface | Ledger mode | Trading features |
|---|---|---|
| Ledger | Search, four totals, profit breakdown, recent activity | Plan: the four money tiles, budget controls, ranked actions, an inspector that shows recent activity until an action is selected, and totals |
| Activity | AH feed, Other view, grouping, manual entries | The Activity tab (also `/fal activity` or a row link) |
| Market | Flat watchlist and item detail | Watch-group filters, sortable results and item detail |
| Trading tools | Access through the workspace switch | Top-level destinations; a Crafts row opens the cost/profit detail |
| Stats | Report sidebar with the selected report on the right | The Stats tab (also `/fal stats` or a row link) |
| Settings (cog) | all 8 sections; General gets the Goblinomics checkbox | nothing (Goldmaking settings stay on their pages, as today) |
| AH side panel | headline, simple post price hint, tabs Recent · Undercut, Goblinomics switch in the header | Bags tab; price-advice bands under the hint |
| Item tooltips | unchanged; every line keeps its own Always / Shift / Off | nothing (no mode gate on tooltips) |

Module to home (every UI module; Ledger/ and Recorder/ modules are untouched except where named in section 4):

| Module | New home | Change |
|---|---|---|
| UI/LedgerView.lua | window shell | nav built from `UI.PAGES` filtered by `pro` flag; reacts to mode |
| UI/Window.lua, Minimap.lua, Options.lua | unchanged hosts | Options launcher gets the checkbox |
| UI/DeskPage.lua → UI/LedgerPage.lua | Ledger | key `desk` → `ledger`; simple block + `Details` block |
| UI/ActivityPage.lua, OtherActivity.lua, ManualEntry.lua | Activity | none |
| UI/MarketView.lua, Chart.lua | Market | split: MarketView (shell, 2/3-pane layout), MarketDetail (header, chart, volume, footer), MarketResults (filters, results) |
| UI/SniperPage.lua, DEDealsList.lua | Goldmaking | key `sniper` → `goldmaking`; modes become sub-tabs; Bags sub-tab added |
| AH panel Bags rows (inside UI/AHPanel.lua) → UI/BagsList.lua | Goldmaking > Bags and AH panel Bags tab | one widget, two hosts; SellAdvisor stays the only logic |
| UI/AHPanel.lua | AH panel | tab list and advice bands read the mode |
| UI/StatsPage.lua, StatsExtra.lua, ResultsPanel, CapitalPanel, PhasesPanel, CounterpartiesPanel | Stats | section list → group tabs + report list; Results stays in Selling |
| UI/SettingsPage.lua | Settings | General: Goblinomics checkbox; "Opens on" lists only pages the mode shows |
| UI/Tooltip.lua, Common, Lists, Skin, Themes, Templates.xml | shared | Skin gets the flow toolbar (AHL-82/86) |

No duplicates left: the old Sniper tab, the Desk key and the Stats sidebar are gone after their slices; `/fal desk` and `/fal sniper` keep working as user-facing aliases of `/fal ledger` and `/fal goldmaking`.

## 2. Mode state

- Key: `AHLEDGER_DB.settings.goblinomics` (boolean, account-wide). It is part of settings, so it rides the existing export string, `AHLEDGER_BAK` backups and "Reset settings" (reset = back to Ledger mode).
- Default, fresh save: `nil`, read as off. A fresh DB is created at the new VERSION, so no migration runs.
- Default, existing save: `DB.VERSION` 1 → 2 (the bump takes the `safety` backup first, as today). The v2 step sets `goblinomics = true` when the save already uses goldmaking (non-empty `db.sniper` snipe list, any `db.craftStock` target, `defaultTab == "sniper"`, or `sniperMode` set), else `false`. See Q1.
- Same v2 step, idempotent through `DB.MigrateSettings`: `defaultTab` `desk`→`ledger`, `sniper`→`goldmaking`; `sniperMode` → `goldTab` (`snipe`→`sniper`, others keep their names); `settings.watchlist` → `settings.watchGroups = { {id="ungrouped", name="Ungrouped", items=<old list>} }`, old key removed. Record counts before and after are equal (asserted in tests).
- One reader: `Core/Mode.lua` (new, loads after Settings): `Mode.Pro()`, `Mode.Set(on)`, `Mode.Subscribe(fn)`. Nobody reads the setting directly.
- `Mode.Set` writes the setting, then calls subscribers synchronously; no `A.Data.Changed()` (no data changed, nothing recomputes).
  - LedgerView: swaps workspace navigation. Switching on opens the Ledger page; switching off returns to the previous accounting page.
  - Stats: retains its report sidebar.
  - Market: shows the 2-pane or 3-pane layout (both built lazily, toggled by Show/Hide); selection, search text and watchlists persist.
  - AH panel: rebuilds tabs; on `bags` it falls back to `recent`; hides or shows the advice bands.
  - Settings page and Options launcher: checkbox state through the page's `reg` refresh.
- Switches: window title bar, Settings > Everyday > Goblinomics, AH panel header and `/fal pro on|off`. `/fal goldmaking` while off prints how to turn it on; it does not switch the mode. The buy keybinding is inactive while the mode is off.

## 3. Scope buckets (TSM / Forever Profiteer workflows)

| Workflow (reference) | Bucket | Reason |
|---|---|---|
| Accounting ledger and totals (TSM Accounting) | first | it is Ledger mode; built already |
| Search: filters, results, detail (Profiteer Search) | first | AHL-88; Market data and chart exist |
| Groups as watch sets (TSM groups) | first | AHL-92; needed to organise Market and Sniper input |
| Snipe with Trust, buy key, re-check (Profiteer Flips) | first | built (AHL-32, 61, 62, 77); only moves |
| Craft stocks to shopping list (TSM Shopping) | first | built (AHL-25, 66); only moves |
| Craft cost and profit (TSM Crafting) | first | AHL-89 over Crafting / CraftLoop |
| My Bags sell advisor (Profiteer) | first | AHL-90 over SellAdvisor (AHL-63) |
| AH Disenchants (Profiteer) | first | built (AHL-64); only moves |
| Daily plan, level up (Profiteer Level Up) | first | built (AHL-81, 65); only moves |
| Per-group operations: max price, stock level per group (TSM Operations) | later | groups must exist and settle first |
| Convert first / craft deals, cooldowns | later | AHL-67, AHL-68 not built |
| AH vendor deals, per-suffix prices, farm gold/hour, `!pc` | later | AHL-74, 72, 71, 70 not built |
| Bulk buy at a target average price | later | rest of AHL-62 |
| Busiest hours to sell in the detail pane | later | needs a new aggregate; detail pane first |
| In-addon bug report | later | AHL-93 gets its own plan; the report includes the mode |
| Post and cancel scans (TSM Auctioning) | out | Auctionator owns posting; buys stay one hardware event each |
| Replacement AH window (Profiteer) | out | we are an Auctionator plugin; that is the edge |
| Desktop app, server prices, public DB | out | hard rule: works without a client; AHL-94 is a separate opt-in study |
| Mailing / vendoring / destroy automation | out | automation of protected or mass actions; "Not building" |
| Gathering routes, minimap guidance, controller | out | no fit for a ledger; no demand |
| Gear, upgrades, talents, character levelling (Profiteer) | out | scope is gold making and the ledger; professions stay because they make gold |
| Hardcore and Self-Found support | later | backlog (FAL-649, 656, 658, 664); 0.1.8's Hardcore work reverted in #664 |

## 4. Build slices (in order)

Every slice: `lua5.1 tests/run.lua` and `lua5.1 tests/ui_smoke.lua` pass; screenshots in `playground/screenshots/` for Stone, Classic and Terminal at the default window and at 820x470 with text Large. "Cheap" = mechanical enough for a cheaper model with this doc as the brief.

| # | Ticket | Slice | Files | Acceptance |
|---|---|---|---|---|
| 1 | AHL-85 (done) | Mode state, v2 migration, switches | Core/Mode.lua (new), Core/DB.lua, Core/Settings.lua, Core/Slash.lua, UI/LedgerView.lua, UI/SettingsPage.lua, UI/Options.lua, UI/AHPanel.lua, .toc, tests/run.lua module list | run: fresh → off; v1 save with a `db.sniper` entry → on, without → off; counts equal, `safety` taken; second Init (reload) keeps the value; watchlist → Ungrouped; defaultTab mapped. smoke: toggle in nav, Settings and AH panel each flips the other two; off while on Goldmaking → Ledger |
| 2 | AHL-84 (done) | Ledger page | UI/DeskPage.lua → UI/LedgerPage.lua, Ledger/DeskData.lua (no new math), UI/LedgerView.lua, .toc | smoke: fresh save opens on Ledger; existing `defaultTab=activity` still opens Activity; search box + Enter opens Market with the query; Details toggle persists across a rebuild; waterfall equals `Query.Totals` net (run) |
| 3 | AHL-87, AHL-90 | Goldmaking page with 6 sub-tabs; shared BagsList | UI/SniperPage.lua (key, sub-tabs), UI/BagsList.lua (new, cut from AHPanel), UI/AHPanel.lua, UI/LedgerView.lua, Core/Slash.lua, Bindings.xml | smoke: each sub-tab renders with dummy data; no Sniper tab in nav in either mode; Bags in AH panel and Goldmaking show the same rows; Sniper settings unchanged after the move. **Cheap** (rename and extraction) |
| 4 | AHL-86, AHL-82 (done) | Compact layout: flow toolbar that wraps, dense metrics on Goldmaking, Market 3-pane and AH panel tabs | UI/Skin.lua, UI/Common.lua, UI/SniperPage.lua, UI/AHPanel.lua | smoke: at 820x470 text Large no toolbar button, header or scan text overlaps (rect intersection check over the page's regions); AH panel at its minimum height; screenshots all 4 skins |
| 5 | AHL-92 (done) | Watchlist groups | Ledger/Watch.lua (new, pure), Ledger/Market.lua, Ledger/Sniper.lua, Ledger/Phases.lua, Core/Slash.lua, UI/MarketView.lua | run: create, rename, delete (items go to Ungrouped; Ungrouped cannot be deleted), move, dedupe; fresh save has Ungrouped only; Sniper watch ids = union of groups; Phases pin goes to a "Raid prep" group; round-trip through export string. **Cheap** for Watch.lua + tests |
| 6 | AHL-88 (done) | Market results and detail pane | UI/MarketView.lua split into MarketView / MarketDetail / MarketResults, Ledger/Market.lua (results rows: name, price, trend, your sold and net) | smoke: search → results sorted by each column; click → detail; Up/Down/Enter move and open; shift-click an item link opens Market on it; Ledger mode still 2-pane; switching modes keeps the selected item |
| 7 | AHL-89 | Craft cost/profit detail | Ledger/Crafting.lua (`Crafting.Breakdown`), Ledger/CraftLoop.lua (per-hour read), UI/SniperPage.lua (Crafts row → detail) | run: per-reagent cost basis vs market, output value, cut by AH, expected lost deposit, profit per craft and per hour (nil when a price is missing); smoke: opens from Goldmaking > Crafts |
| 8 | AHL-91 | Stats groups across the top, reports down the side; Trading group gated | Ledger/Stats.lua (`group` on SECTIONS, `pro` on Trading), UI/StatsPage.lua | run: every `ST.SECTIONS` key belongs to exactly one group (21 of 21); smoke: every report opens in Goblinomics; Ledger mode lists all but Trading; By item still gets the full width. **Cheap** for the SECTIONS table and test |
| 9 | AHL-83 | Verify | none (fixes go back to their slice) | fresh save; real existing save copy (counts and watchlists equal); toggle on/off keeps history, filters, watchlists; /reload and relog; no companion client installed; playground 4 skins; in-game on Forever: AH open, Ledger, Market, every Goldmaking tab, no taint or Lua errors |

Order reason: 1 is the switch everything reads; 2 is the default users see; 3 removes the old Sniper tab before layout work; 4 before 6 so the 3-pane uses the compact metrics; 5 before 6 because the left pane lists groups.

## 5. Wireframes

Ledger (default page, Ledger mode, 820x470):
```
+- Forever Auctionator Ledger ------------------------------------------[x]+
| Ledger  Activity  Market  Stats         7d 30d 90d All  Filters  [ ]Gob  * |
|--------------------------------------------------------------------------|
| [ Search any item for its price and your history...              ] [>] |
| TODAY        | THIS WEEK    | 30d NET            | ON THE AH             |
| +1.2k        | +8.4k        | +31.0k  +12% vs prev| 58k  22 open, 3 <2h  |
| Gross 40k - Cut 2k - Deposits 0.6k - Bought 6k = Net 31k                 |
| RECENT                                                  All activity >   |
| 14:02 Sold     Linen Cloth x20      4s 50c   +85s 50c   Hero              |
| 13:40 Bought   Iron Ore x10         1s 10c   -11s       Hero              |
| 13:12 Expired  Wool Cloth x20                -6s dep    Alt               |
| ...                                                                      |
| [v Details]  profit curve · change this week · goal · winners/losers     |
+--------------------------------------------------------------------------+
```

Market, Goblinomics (three panes):
```
| Ledger Activity Market Goldmaking Stats  7d 30d 90d All Filters [x]Gob * |
|--------------------------------------------------------------------------|
| WATCHLISTS      | [ search................ ]  128 results | Linen Cloth    |
| > Ungrouped  12 | Item           Price   7d%   Sold  Net | 4s 50c  +6%    |
| > Raid prep  15 | Linen Cloth    4s 50c  +6%   120  +3g  | steady, 2.1k/d |
| + New group     | Wool Cloth     9s 10c  -2%    40  +1g  | [chart.......] |
| CATEGORY        | Silk Cloth     ...                     | [chart.......] |
| [x] Trade goods | ...                                    | [volume......] |
| [ ] Armor       |                                        | Held 40 Avg buy|
| PRICE  min..max |                                        | 3s Sell 4s 60c |
| [ ] Only mine   |                                        | Sell chance 62%|
| [ ] Watched only|                                        | [Pin v][Search]|
```
Ledger-mode Market is the left and right panes only (watchlist flat, no filters).

## 6. Decisions

Decisions on the open questions:

1. Existing saves that already use goldmaking start with Goblinomics ON: a non-empty `db.sniper`, any `db.craftStock` target, `defaultTab` Sniper, or a saved Sniper mode (`sniperMode`). Every other save, and every fresh save, starts OFF.
2. Keep the name "Goblinomics".
3. Ledger and Goblinomics each have their own tabs (FAL-290; this replaces the single `pro` flag): Activity is a tab in both modes (right of Ledger in Goblinomics, FAL-322), and Ledger mode has Bags next to Activity. Switching modes keeps the page when it is a tab in both, else lands on the Ledger page; a saved opens-on page that is no tab in the mode opens Ledger. Ledger mode is accounting only: Stats leaves out the five trading sections (Flips, Capital, Crafts, Blackwater, Phases; 17 of 22 sections remain), Activity has no Flip column or chip, and the item tooltip has no Flips line. It also hides the AH panel Bags tab and price-advice bands. Goblinomics shows all of them. If your selected Stats section is hidden in Ledger mode, Stats shows Overview until you pick another section or return to Goblinomics.
4. Desk becomes the Ledger page with its extras behind `Details` (slice 2).
5. Watchlist groups live in settings, so "Reset settings" clears them.

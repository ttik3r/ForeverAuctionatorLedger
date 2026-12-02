# Goblinomics trading workspace implementation plan

> For agentic workers: use subagent-driven-development. The parent owns integration, verification and deployment.

**Goal:** Switching on Goblinomics opens a trading dashboard on Home, not a Ledger page with an extra tab.

**Architecture:** Keep one window, one saved database and one set of trading tools. Give that window two distinct layouts. Ledger keeps its current navigation; Goblinomics uses a compact header and a single row of trading destinations. Selecting a Home row inspects the recommendation before opening its existing trading tool.

**Tech stack:** WoW frames and Lua 5.1; existing `UI.Skin`, `UI.CreateList`, `Mode` and `Plan`. The browser playground runs the same addon UI.

**Spec:** AHL-100 and Jandro’s Forever Profiteer screenshot. Use its layout hierarchy: low header, horizontal workflow tabs, narrow controls rail, dominant results table, selected-row inspector and bottom totals. The reference illustrates layout, not a request for new auction tools.

## Global constraints

- Ledger mode retains its four tabs, current Stats layout, themes, range and filters. Switching modes does not mutate ledger history, watchlists, pricing inputs or saved skin.
- Goblinomics uses compact dark surfaces, thin separators and one clear selected-row accent. Retain the user's font scaling. Do not copy the screenshot bitmap or add decorative cards.
- Keep existing user-initiated buy, craft and post flows. Selection changes the inspector; it never places an order. No new runtime dependencies, network requests or trading calculations.

## Review focus

- Mode enabled at startup opens Home; turning it off restores the previous Ledger page and its selection.
- Slash commands, Settings/back, Home links and item links open their intended destinations, without a second navigation row or silent mode change.
- Sorting retains the selected action, not the row index. When a refresh removes it, show the next valid action or an empty inspector.
- Reasons for skipped actions and unknown values remain visible without inventing zeroes. An empty plan has no enabled action button.
- At 820×470 with large text, labels do not collide. Keep the table usable by folding the input rail into a controls menu and using the selected row to open the inspector if necessary.

## 1. Workspace shell

- [ ] In `ForeverAuctionatorLedger/Source/UI/LedgerView.lua` and `Window.lua`, choose navigation and window chrome through the existing `A.Mode` subscription. Enter Goblinomics on Home. Put **Home, Market, Activity, Sniper, Restock, Crafts, Disenchant, Vendor, Bags, Stats** in one top-level trading row. Keep Settings and the return-to-Ledger control top right. Show contextually relevant controls, not Ledger’s full toolbar on every tool.
- [ ] Reuse `CreateMarketView` for Market and the existing goldmaking modes for their tools. Move the trading mode selector out of the Goldmaking subpage rather than rendering it twice. Keep explicit Ledger report links reachable without showing Ledger tabs in the trading shell. Restore the last Ledger page on exit; use the existing default when no prior page exists.
- [ ] Update affected UI smoke scenarios to exercise the real navigation in each mode: saved mode on startup, switching from Stats and back, Market item selection, every trading destination, Settings return, and slash commands. Preserve assertions for underlying tool behavior.

## 2. Home dashboard

- [ ] In `Source/UI/SniperPage.lua` (paths relative to `ForeverAuctionatorLedger/`), adapt the existing plan section (shown as Home; key `plan`) around `PlanRows`, `RefreshPlan` and `PlanGo`. Left: gold reserve, available minutes, spendable gold and bag space. Center: sortable ranked action table with action, item, expected net, gold required and time. Right: selected item's action, quantity, explanation, confidence, constraint if skipped, and an explicit link to the matching tool where applicable. Footer: existing aggregate net, cost, minutes and count left out. Reuse computed fields; keep amount parsing and saved settings intact.
- [ ] Clicking a row highlights it and updates the inspector without changing tabs. The inspector action delegates to `PlanGo`. Reconcile selection against current rows after budget changes, sorting and refresh. Reuse native item links/tooltips. Exercise empty, selected, skipped and removed rows; verify selecting is read-only and opening the tool targets the correct item.

## 3. Verification and delivery

- [ ] Parent review: inspect both changes together, including non-Home destinations and Ledger restoration. Run `lua5.1 tests/run.lua` and `lua5.1 tests/ui_smoke.lua` after the last edit.
- [ ] In the browser playground, compare against the reference at default size and at 820×470 with large text: switch on; select a recommendation; open its tool; return to Home; change the reserve; switch off. Check row selection, pane bounds and the Lua error panel. Capture both modes. Update `docs/design.md` and the superseded additive rule in `docs/plan-modes.md` to match the verified behavior.
- [ ] Commit to the fork, integrate into `integration-profiteer`, and verify the shared `/playground/` URL renders the new Home workspace. Close AHL-100 with results. Browser checks do not substitute for an in-game check.

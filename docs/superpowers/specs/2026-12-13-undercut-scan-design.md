# Undercut scan (AGB-474)

The AH panel's Undercut tab tells the player which of their auctions another seller has undercut. Today it guesses. It compares each auction's unit price to Auctionator's price for the bare item id, and for random-suffix gear that price is the cheapest listing of any suffix or item level. It also counts the player's own listings and ignores how old the price is. So the tab marks auctions "Undercut" in red that Auctionator's Cancelling scan does not. The rework replaces the guess with a live check: an **Undercut scan** button searches the AH, and only a scan marks a row undercut. The **Cancel undercut** button cancels the most undercut auction it confirmed, one per press.

## Owned-auction snapshot

`Owned.Snapshot` (`Ledger/Capture.lua`) keeps per auction what the check needs, in addition to today's `{ auctionID, itemID, qty, buyout, timeLeftSeconds, status }`:

| Field | From `GetOwnedAuctions()` | Use |
|---|---|---|
| `ilvl` | `itemKey.itemLevel` | the variant |
| `suffix` | `itemKey.itemSuffix` | the variant |
| `link` | `itemLink` | the row's name and icon, the tooltip |
| `bid` | `bidder ~= nil` (true or nil) | an auction with a bid can't be cancelled |

`PH.ownedRows` passes `auctionID`, `ilvl`, `suffix`, `bid` and the snapshot's `link` (the open posting's link stays first, as today) through to its rows. A snapshot from before this change has no `ilvl`. Its rows are "Not checked" and stay out of the scan until the next `OWNED_AUCTIONS_UPDATED`, which comes when the AH opens.

## Scan engine: `Ledger/UndercutScan.lua` (`A.UndercutScan`, short `US`)

Pure logic plus the AH calls, loaded by `tests/run.lua`. It is session-only; nothing goes to the save.

- **Variant key:** `US.VariantKey(itemID, ilvl, suffix)` = `"itemID:ilvl:suffix"`. Auctions of the same variant share one search.
- **`US.Start(rows)`:** builds the queue from the rows that have an `ilvl`: one entry `{ key, itemID, ilvl, suffix }` per distinct variant, in the order the panel shows them. `state = { queue, idx = 1, awaiting, throttled, failed = 0, done }`. Results from earlier scans stay until the new scan replaces them.
- **`US.Press(rows)`:** the button's handler. It starts a scan when none is running or the last one is done, then steps once. **One press sends at most one search**, the WoW rule. It returns `ok, why` like `Sniper.Step`:
  - `false, "closed"` when the AH is not open;
  - `false, "waiting"` while a search is unanswered and younger than `US.SEARCH_TIMEOUT = 8` s; after that the variant counts as failed and the press moves on;
  - `false, "throttled"` while `IsThrottledMessageSystemReady()` is false, or until `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` clears the sticky flag;
  - `true, "searching <key>"` when a search went out;
  - `false, "done"` when the queue is finished.
- **Search:** `C_AuctionHouse.SendSearchQuery(C_AuctionHouse.MakeItemKey(itemID, ilvl, suffix), { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }, false)`. The Sniper's `callApi`, `throttled` and `sorts` helpers move into a shared `Ledger/AHSearch.lua` (`A.AHSearch`) that both modules use. That way the AH calls and the throttle rule exist once.
- **Results:** US registers its own handlers for `ITEM_SEARCH_RESULTS_UPDATED`, `COMMODITY_SEARCH_RESULTS_UPDATED` and `AUCTION_HOUSE_BROWSE_FAILURE` (`A.Events.Register` keeps every handler, so the Sniper's handlers stay as they are). A handler acts only when the event's item id matches `state.awaiting`. It reads up to `US.MAX_ROWS = 200` rows:
  - item rows: kept when `itemKey.itemLevel == ilvl` and `itemKey.itemSuffix == suffix`. A row is the player's when `containsOwnerItem` is true or `owners` lists `"player"`; those rows are dropped. Unit = `buyoutAmount / quantity`; rows without a buyout (bid only) are dropped.
  - commodity rows: others' quantity = `quantity - (numOwnerItems or 0)`, kept when above 0, unit = `unitPrice`.

  It stores `results[key] = { t = time(), listings = { { unit, qty }, ... } }` sorted by unit, clears `awaiting`, moves `idx` on and fires `"progress"`. A browse failure counts as failed and moves on.
- **Verdict:** `US.Verdict(row, now)` → `nil` when no result covers the row's variant (Not checked). Otherwise `{ status, under, ahead, t }`:
  - `ahead` = the summed `qty` of the listings with `unit < row.unit`, where equal prices don't count;
  - `ahead > 0` → `status = "undercut"`, `under = row.unit - listings[1].unit`;
  - else `status = "lowest"`.

  The verdict is computed against the row's current price, so a reposted auction is judged against the listings the last scan saw.
- **`US.Status()`:** `{ running, index, total, awaiting, throttled, done, t }` for the button label and the header.
- **`US.CancelNext(rows)`:** the button's handler. The target is the confirmed undercut row with the largest `under` that has no bid and where `C_AuctionHouse.CanCancelAuction(auctionID)` is not false. It calls `C_AuctionHouse.CancelAuction(auctionID)`, once per press. It returns `ok, row`, or `false, "none"`. The existing `CancelAuction` hook in `Recorder/Posting.lua` records it, and `OWNED_AUCTIONS_UPDATED` then removes the row. The addon never cancels without that press.

## Panel (`UI/AHPanel.lua`, `Ledger/PanelHints.lua`)

- `PH.Undercuts(db, now)` drops `lowestFn`. Each row gets `US.Verdict(row, now)`. Sort: undercut first (largest `under`), then lowest, then not checked; ties by time left, as today. Without a snapshot it falls back to the open postings, as today; all of those are not checked.
- Row texts (second line, `kind` and `amount`):

  | Status | `kind` | `amount` |
  |---|---|---|
  | undercut | red "Undercut by <CoinsShort(under)>" + grey " · <ahead> ahead" | your unit price, grey |
  | lowest | green "Lowest" + grey " ×N" | your unit price, grey |
  | not checked | grey "Not checked" + " ×N" | your unit price, grey |

  `ago` stays "<time> left". The row tooltip adds "Checked <age> ago: <n> cheaper from other sellers, cheapest <price>" for a checked row.
- **Header:** the section's `desc` shows the scan state instead of the fixed sentence: "Not checked yet", "Checked <k> of <n> · <age> ago", or "Scanning <i>/<n>". `TAB_INFO.undercut`'s text becomes "Undercut ones first", the fallback when the tab has no rows. The longest form must fit beside "Undercut" in 228 px in every locale. The playground's font widths are narrower than the client's, which is why the clipped header passed `ui_smoke`. So the layout check for this header also asserts `desc:GetStringWidth() <= desc:GetWidth()` with the real anchors, and the strings are kept short.
- **Bottom bar** on the Undercut tab, two buttons side by side:
  - left, "Undercut scan": label from `US.Status()`: "Undercut scan", "Scan <i>/<n>", "Waiting...", "Throttled", or "Rescan" when done. Shown when the AH is open and some row can be scanned.
  - right, "Cancel undercut": enabled only when `US.CancelNext` has a target. Tooltip: "Cancels <item>, undercut by <price>. The deposit is lost." Disabled tooltip: "Run an undercut scan first" or "No undercut auction to cancel".

  The Undercut tab no longer opens Auctionator's Cancelling tab (`A.History.OpenCancelling` stays for any other caller, or goes if none is left).
- A `US.OnUpdate` callback re-renders the tab and the button labels on progress, as the Sniper's does for its button.

## Strings

New `L[...]` keys with esES, ruRU, zhCN and zhTW translations: "Undercut scan", "Undercut by %s", "%d ahead", "Not checked", "Not checked yet", "Checked %d of %d · %s ago", "Scanning %d/%d", "Undercut ones first", "Cancels %s, undercut by %s. The deposit is lost.", "Run an undercut scan first", "No undercut auction to cancel", "Checked %s ago: %d cheaper from other sellers, cheapest %s". Keys that are no longer used go: "Your auctions, undercut ones first", and the old "Undercut" status text if nothing else uses it.

## Tests

- `tests/undercut_scan.lua` (a module of `tests/run.lua`), against a stubbed `C_AuctionHouse`:
  - one search per press; two auctions of the same variant share one search; the search key carries `ilvl` and `suffix`;
  - other variants' rows don't count, so the suffix gear from the report comes out right;
  - own rows are dropped (by `containsOwnerItem` and by `owners`), and commodity rows count only `quantity - numOwnerItems`;
  - `ahead` and `under`; an equal price is not undercut; bid-only rows are dropped;
  - waiting, timeout to the next variant, throttled until the ready event, browse failure, AH closed;
  - `CancelNext` picks the largest `under`, skips bid and not-cancellable auctions, makes one `CancelAuction` call per press, and none before a scan.
- `tests/panel_hints.lua`: snapshot rows carry `auctionID`, `ilvl`, `suffix`, `bid`, `link`; sort with verdicts; an old snapshot without `ilvl` is not checked.
- `tests/capture_more.lua`: `Owned.Snapshot` keeps `ilvl`, `suffix`, `link`, `bid`.
- `tests/ui_smoke.lua`: on the Undercut tab, rows start "Not checked"; pressing "Undercut scan" through the queue turns one red ("Undercut by ... · n ahead") and one green; the header shows "Checked 2 of 2"; "Cancel undercut" cancels the red one with one press and none without a press; the header does not clip. `scripts/real_smoke.lua --layout-only` in the default locale and zhCN.
- Playground: the demo owned auctions include a suffix item whose other-suffix copy is cheaper (expected: not undercut) and an item with a cheaper listing from another seller (expected: undercut). Search results mark the player's own rows (`owners = { "player" }`, `containsOwnerItem = true`).

## Out of scope

Sounds, reposting, and an automatic scan when the AH opens (WoW allows a search only on a press).

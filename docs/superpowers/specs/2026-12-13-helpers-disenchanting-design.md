# Helpers tab and Disenchanting history (FAL-490, then FAL-284)

A new **Helpers** tab sits between Crates and Bags, in both modes. It holds helpers that are views of what the player did, not AH tools. Each helper shows inside the tab and also opens as its own floating window with the same content. The first helper is **Disenchanting**: what the player disenchanted over the window's range and what it got. The second, **Services** (FAL-284), follows in its own change.

The "Disenchant next" window (`UI/DEHelper.lua`) stays as it is. It gains a **History** button that opens the Disenchanting window.

## Helpers tab

- `PAGES` (`UI/LedgerView.lua`) gets `{ key = "helpers", name = "helpers", label = L["Helpers"], make = "CreateHelpersPage", modes = { ledger = true, gob = true } }` between `market` and `bags`. In Ledger mode Crates is inserted right after Market, so the row reads Market, Crates, Helpers, Bags. `tradeDestinations` adds `page("helpers", L["Helpers"])` before `page("bags", ...)`, so the Goblinomics row reads ..., Vendor, Crates, Helpers, Bags, Stats.
- `USES_RANGE` and `USES_FILTERS` get `helpers`: the helpers follow the window's range dropdown and character filter. No range of their own, no 1 year.
- Top bar of the page: a switch with one button per helper (Disenchanting now; Services joins with FAL-284) and, on the right, **Pop out**, which opens the current helper's floating window. The page remembers the last helper in `settings.helpersTab`.
- Module: a helper shows when its module is on. Disenchanting uses the existing `disenchant` module. The tab shows when at least one helper's module is on (`Modules.ForPage("helpers")` returns a check over the helpers).
- `/fal helpers` opens the tab. `settings.defaultTab` accepts `helpers`.

## Helper contract

A helper is built by `UI.Helpers.<Name>(parent)` and returns `{ frame, Refresh(), Layout(w, h) }`. The tab and the floating window each build their own instance from the same function, so there is one layout and one data path. Both instances refresh on the view's data refresh (`UI.DATA_REFRESH`) and on a range or character change.

The floating window is a `UI.MailPanel` like the Disenchant helper: title "Disenchanting", the range name under it ("7 days, all characters"), resizable, position and size saved in `settings.helperWin[key]`, closed with Escape. Default size 620 x 420, least 480 x 320.

## Disenchanting helper

A compact version of Forever Profiteer's Disenchanting tab: dense tiles (`tile:SetStyle("dense")`), 20 px rows, no footer line (the same text sits in the header's (?) tooltip).

- **Cards** (`UI.KpiRow`, four):
  - Disenchanted: the count, sub "items".
  - Materials got: their value after the AH cut at the time.
  - Worth now: the same materials at today's price after the cut. Green when above Materials got, red when below.
  - Average: Materials got / Disenchanted, sub "per item".
- **Lists** (`UI.CreateList`, side by side in `S.SplitH`, 55 / 45):
  - Item disenchanted: icon and name, Times, Got (value at the time), Each (Got / Times). Sorted by Got, descending.
  - Material: icon and name, Got (count), Worth now. Sorted by Worth now, descending.
  - Hovering a row shows the item's tooltip (`GameTooltip:SetHyperlink("item:" .. id)`). Shift-click links it, like the other lists.
  - Empty: "No disenchants in this range." with `UI.FilterHint` naming the range or character that hides rows.

## Data: `db.destroys`

`Ledger/Destroy.lua`:

- **New fields on a record**, written by `D.Record` for every method:
  - `char`: `A.Util.Char()` at record time.
  - `v`: the results' value after the cut at record time, in copper: the sum of `Market.AfterCut(Market.FairPrice(id, t) * qty, "faction")` over `results`, rounded down. Absent when no result has a price.
- **Retention:** every record of the last 365 days is kept. Older ones are kept up to `D.KEEP` per key, as today. The yield stats (`D.Measured`) read the same list, so they gain data and lose none.
- **Older records** have no `char` and no `v`. They count under "All characters" only. Their Materials got uses today's price, and the Materials got card says so in its tooltip when the range holds any.
- `D.History(db, startT, char, now)` returns `{ n, got, now, items = { [srcItemID] = { times, got } }, mats = { [itemID] = { qty, now } } }` for `method == "de"`. Pure, cached per data stamp and range like `O.Rows`. The UI does no counting.
- `X.MergeDestroys` needs no change: its dedup key is the canonical content of every field, so the new fields travel with the record.
- `docs/design.md`, capture section: the two fields and the retention rule.

## Tests

- `tests/destroy_yields.lua`: `D.Record` writes `char` and `v`; a record without prices has no `v`; the prune keeps a year and still caps older records per key.
- New `tests/helpers.lua`: `D.History` over records in and out of the range, one character and all, a record without `v` priced now, an empty range.
- `tests/ui_smoke.lua`: click the Helpers tab in both modes, see the four cards and both lists filled from fixture records, change the range, hover a row (item tooltip), Pop out opens the window with the same numbers, the DE helper's History button opens it, Escape closes it.
- `tests/layout_sweep.lua`: the Helpers tab and the floating window at the smallest size and largest text. `scripts/real_smoke.lua --layout-only` default and zhCN at 0 findings.
- New strings in all five locales.

## Services (FAL-284, next)

Same tab and contract. Its own spec, settled before it starts:

- Trade records already carry `service` (enchant, lockpick, portal, summon). They need the enchant's spell id and the conjured items handed over.
- The enchant price list needs enchant reagents. Enchants are not in `db.recipes` (no output item); the static data in `Data/RecipeSources.lua` has to be checked for them first.
- Your tip per enchant is a new saved setting. Charge = mats now + your tip.
- **Post to Trade:** one press sends one trade-chat message with the ticked enchants, cut to 255 characters. It is a new chat output, named in `docs/design.md` and `docs/features.md`.

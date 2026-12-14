# Helpers tab and Disenchanting history (FAL-490, then FAL-284)

A new **Helpers** tab sits between Crates and Bags in Ledger mode. Goblinomics has no Helpers tab (see below); the page opens there without one. It holds helpers that are views of what the player did, not AH tools. Each helper shows inside the tab and also opens as its own floating window with the same content. The first helper is **Disenchanting**: what the player disenchanted over the window's range and what it got. The second, **Services** (FAL-284), follows in its own change.

The "Disenchant next" window (`UI/DEHelper.lua`) stays as it is. It gains a **History** button that opens the Disenchanting window.

## Helpers tab

- `PAGES` (`UI/LedgerView.lua`) gets `{ key = "helpers", name = "helpers", label = L["Helpers"], make = "CreateHelpersPage", modes = { ledger = true } }` between `market` and `bags`. In Ledger mode Crates is inserted right after Market, so the row reads Market, Crates, Helpers, Bags. The Goblinomics row (`tradeDestinations`) leaves Helpers out because the row has no room at 960 px: its eleven tabs need 951 to 960 px of the default window, so a twelfth anywhere brings up the More button, which pushes Stats into More as well (Bags too between Crates and Bags); an always-there More entry keeps the button up all the same. Tab padding stays as it is. In Goblinomics the page opens without a tab, like Farming (`UI.PageShown`): `/fal helpers` (which says it is a Ledger-mode tab), a link to the page, `settings.defaultTab`; the helper windows open from `/fal helpers <key>`, the minimap menu, the key bindings and the Disenchant helper's History button.
- The helpers follow the window's range dropdown and character filter: Ledger mode shows both on its pages, and Goblinomics on a Ledger page opened without a tab (`USES_RANGE` and `USES_FILTERS` list trading destinations only, so they need no entry). No range of their own, no 1 year.
- Top bar of the page: a switch with one button per helper (Disenchanting now; Services joins with FAL-284) and, on the right, the picked helper's action (Disenchanting: **Disenchant helper**, which opens the Disenchant helper window), its **(?)** (the helper's `helpSpec`, drawn by `Tip:Help`) and **Pop out**, which opens the current helper's floating window. The floating windows have no (?) and no action. The page remembers the last helper in `settings.helpersTab`.
- Module: the tab has its own entry in `Core/Modules.lua` `M.LIST`, `{ key = "helpers", group = "pages", label = L["Helpers"], page = "helpers", note = ..., uses = { { "disenchant", L["no Disenchanting helper"] } } }`, so Settings > Modules turns the tab off like any page and `Modules.ForPage("helpers")` needs nothing special. Each helper also has an `on()` check: Disenchanting needs the existing `disenchant` module. With the tab on and no helper on, the tab says so and hides Pop out.
- `/fal helpers` opens the tab. `settings.defaultTab` accepts `helpers`.

## Helper contract

`UI/Helpers.lua` holds `UI.Helpers.LIST`, one def per helper: `{ key = "disenchanting", label = L["Disenchanting"], make = function(parent) ... end, on = function() return A.Modules.On("disenchant") end }`. A helper in its own file adds its def with `UI.Helpers.Register(def)` (Services does, from a file loaded after `UI/Helpers.lua`). `make(parent)` returns `{ frame = <Frame>, Refresh = function(self) end, Layout = function(self) end }`. The tab and the floating window each call `make()` for their own instance, so there is one layout and one data path. The tab refreshes with the view (`UI.DATA_REFRESH`), a shown window on `A.Data.Subscribe`; a range or character change reaches both (`UI.ChangedNow`).

The floating window is a `UI.MailPanel` like the Disenchant helper, one per helper key, named `AHLedgerHelper_<key>`: title the helper's label, a dim line under it with the range name and the character ("7 days · All characters"), movable, resizable from its corner grip, position and size saved in `settings.helperWin[key]`, closed with Escape. Default size 620 x 420, least 480 x 320. API: `UI.OpenHelperWindow(key)`, `UI.CloseHelperWindow(key)`, `UI.ToggleHelperWindow(key)`, `UI.HelperWindow(key)` (the frame, for tests). `/fal helpers <key>` toggles it; each helper has a key binding (`AHLEDGER_HELPER_<KEY>` in `Bindings.xml`, calling `AHLedger_ToggleHelper(key)`) and an entry in the minimap button's right-click menu. Settings > Key bindings, the minimap menu and the slash usage loop over the helpers, so a new helper adds only its `Bindings.xml` line and its `BINDING_NAME_` in `UI/Options.lua`.

## Disenchanting helper

A compact version of Forever Profiteer's Disenchanting tab: dense tiles (`tile:SetStyle("dense")`), 20 px rows, no footer line (the same text sits in the (?) on the Helpers tab's top bar).

- **Cards** (`UI.KpiRow`, four):
  - Disenchanted: the count, sub "items".
  - Materials got: their value after the AH cut at the time.
  - Worth now: the same materials at today's price after the cut. Green when at least 1% above Materials got, red when at least 1% below, the normal colour in between (`D.WorthTone`).
  - Average: Materials got / Disenchanted, sub "per item".
- **Lists** (`UI.CreateList`, side by side in `S.SplitH`, 55 / 45):
  - Item disenchanted: icon and name, Times, Got (value at the time), Each (Got / Times). Sorted by Got, descending.
  - Material: icon and name, Got (count), Worth now. Sorted by Worth now, descending.
  - Rows are 20 px. Hovering a row shows the item's tooltip; a click peeks at the item (`UI.PeekRow`), like the other item lists.
  - Empty: "No disenchants in this range." with `UI.FilterHint` naming the range or character that hides rows.

## Data: `db.destroys`

`Ledger/Destroy.lua`:

- **New fields on a record**, written by `D.Record` for every method:
  - `char`: `A.Util.Char()` at record time.
  - `v`: the results' value after the cut at record time, in copper: the sum of `Market.AfterCut(Market.FairPrice(id, t) * qty, "faction")` over `results`, rounded down. Absent when no result has a price.
- **Retention:** every record of the last 365 days is kept. Older ones are kept up to `D.KEEP` per key, as today. The yield stats (`D.Measured`) read the same list, so they gain data and lose none.
- **Older records** have no `char` and no `v`. They count under "All characters" only. Their Materials got uses today's price, and the Materials got card says so in its tooltip when the range holds any.
- `D.History(db, startT, char, now)` returns `{ n, got, now, oldPriced, items = { [srcItemID] = { times, got } }, mats = { [itemID] = { qty, now } } }` for `method == "de"`; `oldPriced` counts the records without `v`, valued at today's prices. Pure, memoized per db on the list, its length and last record, the range start, the character and `now`, so no writer has to invalidate it. The UI does no counting.
- `X.MergeDestroys` needs no change: its dedup key is the canonical content of every field, so the new fields travel with the record.
- `docs/design.md`, capture section: the two fields and the retention rule.

## Tests

- `tests/destroy_yields.lua`: `D.Record` writes `char` and `v`; a record without prices has no `v`; the prune keeps a year and still caps older records per key.
- New `tests/helpers.lua`: `D.History` over records in and out of the range, one character and all, a record without `v` priced now, an empty range.
- `tests/ui_smoke.lua`: click the Helpers tab in Ledger mode; in Goblinomics at 960 px no Helpers tab and no More button, and `/fal helpers` opens the page; see the four cards and both lists filled from fixture records, change the range, hover a row (item tooltip), Pop out opens the window with the same numbers, the DE helper's History button opens it, Escape closes it.
- `tests/layout_sweep.lua`: the Helpers tab and the floating window at the smallest size and largest text. `scripts/real_smoke.lua --layout-only` default and zhCN at 0 findings.
- New strings in all five locales.

## Services (FAL-284, next)

Same tab and contract. Its own spec, settled before it starts:

- Trade records already carry `service` (enchant, lockpick, portal, summon). They need the enchant's spell id and the conjured items handed over.
- The enchant price list needs enchant reagents. Enchants are not in `db.recipes` (no output item); the static data in `Data/RecipeSources.lua` has to be checked for them first.
- Your tip per enchant is a new saved setting. Charge = mats now + your tip.
- **Post to Trade:** one press sends one trade-chat message with the ticked enchants, cut to 255 characters. It is a new chat output, named in `docs/design.md` and `docs/features.md`.

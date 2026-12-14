# Mass buy (FAL-489)

The player wants to buy a quantity of one item within a price range: "Buy Linen Cloth x100 between 1s and 1.1s". Today that takes an Auctionator search, then Buy and Confirm by hand per listing or per commodity tier, while keeping count. A **Mass buy** tab on the AH panel holds the order (item, quantity, min and max unit price), counts what it bought and spent, and turns each press of **Buy next** (button or key) into the next purchase step. It never buys on its own: WoW wants a hardware event per purchase step, and the addon's rule is that the Sniper's two-press Buy then Confirm is the only purchase path. So every step goes through `Sniper.Buy` and `Sniper.Confirm`, with all of the Sniper's guards and its confirmation window.

## Engine: `Ledger/MassBuy.lua` (`A.MassBuy`, short `MB`)

Pure logic plus the AH calls, loaded by `tests/run.lua`. Session only; nothing goes to the save.

- **`MB.Validate(form)`:** `form = { itemID, qty, min, max }` → the order, or `nil, why`. `qty` a whole number 1..9999 (`Shopping.MAX_QTY`); `max` a copper amount of at least 1; `min` nil or 0 (none), else at most `max`.
- **`MB.Start(form)`:** the Start button. It needs the Sniper module on and the AH open (`Sniper.Ready()`), and refuses while a purchase of the current run is sent and unanswered. It drops a not yet sent purchase of the old run (`Sniper.CancelPurchase`), sets the run `{ itemID, link, target, min, max, bought = 0, spent = 0 }` and sends its first search: **one press, one search**.
- **Search:** `MakeItemKey(itemID)` then `SendSearchQuery(key, AHSearch.Sorts(), false)`, through `A.AHSearch` like the Sniper and the Undercut scan. Not while `IsThrottledMessageSystemReady()` is false (sticky until `AUCTION_HOUSE_THROTTLED_SYSTEM_READY`), nor while a Sniper or Undercut scan search waits for its answer (all three read the same result events by item id). `MB.Busy()` tells `Sniper.Step` and `UndercutScan.Press` to hold theirs the same way. An unanswered search is given up after `MB.SEARCH_TIMEOUT = 8` s, on the next press.
- **Results:** MB registers its own handlers for `COMMODITY_SEARCH_RESULTS_UPDATED` and `ITEM_SEARCH_RESULTS_UPDATED` and acts only on the item it awaits. The event that answers decides whether the item is a commodity. It reads up to 200 rows, the player's own never counted:
  - commodity rows: others' units `quantity - numOwnerItems`, kept when `unitPrice <= max`. **Min does not apply**: the server sells a commodity cheapest first, so a minimum would only make it buy less.
  - item rows: kept when `min × quantity <= buyoutAmount <= max × quantity`, the exact price the Sniper's re-check compares (a floored unit would keep 1001 for 10 at max 100, which the re-check then refuses on every press); the unit shown is `floor(buyoutAmount / quantity)`. Bid-only rows and rows with `containsOwnerItem` or owner `"player"` are dropped.

  The listings are kept cheapest first (ties by auction id) with the search time. No listing in range ends the run: "No more listings in range".
- **`MB.Next(run)`:** the purchase the next press starts, or nil. What is left is the target less what is bought and less the units of the run's late purchases (below).
  - commodity: `qty = min(left, units in range)`; the expected unit is `ceil(cost / qty)`, the cost of the cheapest `qty` units in range, so it is at most `max`.
  - item: the cheapest listing in range whose quantity is at most what is left (Mass buy never buys past the target; a bigger listing is skipped).
- **`MB.Press()`:** Buy next (button, the **Mass buy: buy next** key `AHLEDGER_MASS_BUY`, and the wheel when the Sniper's wheel buying is on). It does exactly one of these per press and returns `ok, why[, info]`:
  1. no run, or the run ended: `false, "no run"` / the end text;
  2. a purchase sent and unanswered: `false` "purchase in progress" (after `Sniper.SENT_TIMEOUT` it says the purchase may still go through and moves on: the purchase goes late);
  3. late purchases cover what is left: `false` "Waiting for the answer to an earlier purchase." (step `"held"`; the button stays pressable, as the hold ends on time);
  4. a purchase waiting for its quote or re-check: `false` "waiting for the price";
  5. a purchase armed: `Sniper.Confirm()`; the ask setting may answer `false, "ask", info`, and the panel then opens the Sniper's confirmation window, whose Buy button is the only press that pays;
  6. a search waiting: `false` "waiting for results"; throttled: `false` "throttled";
  7. no listings yet, listings older than `MB.STALE = 60` s, or none left: one search;
  8. else `Sniper.Buy(hit, qty)` with `hit = { itemID, link, unitPrice, qty, threshold = max, commodity, auctionID, buyout, untagged = true }`. A commodity then gets its quote (`StartCommoditiesPurchase`), a single auction a fresh search that re-checks it, as with any Sniper buy.

  A press while a Sniper purchase of another listing is pending does nothing ("finish or cancel the Sniper's purchase first").
- **Price above max:** the Sniper's `assess` refuses a quote whose unit price, or total ÷ quantity (a commodity quote is an average over its tiers), is above the threshold, here the max. The Sniper offers such a quote at the new price; Mass buy does not: when its own purchase is refused on price it cancels it (`Sniper.CancelPurchase`, which pays nothing), says "Quote %s each is over your max: not bought" and drops the listings, so the next press searches again. Guard refusals (gold, reserve, cap, bags) keep the run and show the guard's text.
- **Tracking the purchase:** MB keeps the purchase it started (`inflight`: kind, item, auction, quantity) and follows it through `Sniper.OnUpdate` and `Sniper.Pending()`. `Sniper.LastSent()` (new: `{ kind, itemID, auctionID, qty, unitPrice, totalPrice }` of the last purchase `Sniper.Confirm` sent) tells it the purchase went out, whichever press sent it (Buy next, the confirmation window, the Sniper's own key). Then:
  - `COMMODITY_PURCHASE_SUCCEEDED`, or `BID_PLACED` (that auction) / `ITEM_PURCHASED` (that item) for a single auction: `bought += qty`, `spent += total`; the bought units leave the listings. Reaching the target ends the run: "Done: bought %d for %s". A sent commodity purchase is answered in send order, a late one first.
  - `COMMODITY_PURCHASE_FAILED`, or the purchase leaving `Pending()` unsent (gone, expired, cancelled): nothing counted, the reason shown (`Sniper.LastReject()` when it names the item), the run goes on.
  - **Late purchases:** a sent purchase the run stops waiting on goes late: no answer after `Sniper.SENT_TIMEOUT` (until `MB.LATE_KEEP = 120` s after it was sent), the AH closing (the same), or an `AUCTION_HOUSE_SHOW_ERROR` within `SEARCH_TIMEOUT` of a bid (for `MB.ERROR_KEEP = 10` s, since the error may be about something else and its `BID_PLACED` may still come). While it is late its success still counts and its units are held back from what is left, so a target of 1 never gets a second purchase while the first may still go through. Then it is forgotten: no longer held, and an answer after that no longer counts.
- **`untagged`:** a hit with `untagged = true` makes `Sniper.Buy` stash no snipe tag, so Flip outcomes learn only from Sniper deals.
- **`MB.Stop()`:** ends the run ("stopped") and cancels its purchase when not sent. Closing the AH keeps the run (counts and form) but drops its listings and any unsent purchase (the Sniper's reset does that).
- **`MB.Status()`:** `{ active, itemID, link, target, bought, spent, min, max, commodity, step, next, inRange, listings, ended, note }`; `step` is what the next press does: `"search"`, `"buy"`, `"confirm"`, `"waiting"`, `"sent"`, `"held"` or nil. `MB.OnUpdate(fn)` fires on every change.

## Panel (`UI/AHPanel.lua`, `UI/MassBuyPane.lua`)

- A **Mass buy** side tab (icon `INV_Misc_Bag_10_Blue`) after the Goldmaking tabs, shown in Goblinomics with the Sniper module on, where the Sniper's buying is.
- The pane fills the list area: Item (type a name or id, shift-click or drop an item; resolved the Sniper's way, `UI.ItemIDFromText`), Quantity, Max each, Min each (money as `1s 10c` or gold `0.011`; empty Min = none), a grey hint "Commodities buy cheapest first; Min is for single auctions", then the run: "Linen Cloth: bought 37 of 100 for 41s 2c" (the run's item, as the Item box may have been edited since Start), the next step or how the run ended, "214 in range from 1s 1c" and the cheapest listings in range, one per line.
- Bottom bar: **Start** (validates, then one search; **Stop** while a run is on) and **Buy next**, labelled by `step`: "Search", "Buy 63", "Confirm 63", "Waiting...", "Sent...". The Buy next tooltip names the key.
- Right-click item menu: **Mass buy** (while the tab can show) opens the tab with the item filled in and, when the item is on the Ledger's shopping list, its quantity.
- Key binding `AHLEDGER_MASS_BUY`, "Goblinomics > Mass buy: buy next (press again to confirm)", in Bindings.xml, Options.lua and Settings > Key bindings under Sniper. Silent outside Goblinomics or with the Sniper off, like the Sniper keys. With the panel hidden, chat gets the outcome.

## Strings

New `L[...]` keys with esES, ruRU, zhCN and zhTW translations, for the tab, the fields, the buttons, the status lines and the messages above.

## Tests

- `tests/mass_buy.lua` (a module of `tests/run.lua`), against a stubbed `C_AuctionHouse`, gold and bags:
  - validation: quantity range, max needed, min above max;
  - commodity: the quote quantity is capped by the remaining units and by the units at or below max; the expected unit is the average of the cheapest units; own units don't count; Min is ignored;
  - items: listings filtered to [min, max], cheapest first; a listing bigger than what is left is skipped;
  - one press, one step: Start sends one search; a press quotes, the quote arrives, the next press confirms; no event, timer or purchase answer starts or confirms anything;
  - a quote above max is cancelled, never confirmed, and the next press searches again;
  - success counts units and money, the run ends at the target; failure counts nothing;
  - stale listings (older than `STALE`) and used-up listings make the next press search; no listing in range ends the run;
  - a mass buy stashes no snipe tag; a pending Sniper purchase blocks a press.
- `tests/ui_smoke.lua`: in Goblinomics, click the Mass buy tab, type the item, quantity and max, click Start, press Buy next through the quote and the confirm of a commodity, and see "Bought ... of ..." and the run end; no purchase without a click.
- `tests/layout_sweep.lua` and `scripts/real_smoke.lua --layout-only` cover the new tab through the AH panel tab loop.

## Out of scope

Buying without a press (an auto loop), a price-per-tier plan for commodities, saving the form, and a min price for commodities.

# AH Ledger design (draft, 2026-11-28)

Auctionator plugin for WoW: Forever (Interface 16001). Tracks what you actually earn on the AH, then uses that history to find deals and suggest what to sell. Background in `research.md`.

## Rules
- Auctionator is a required dependency and the only price source. No AH scanning of our own.
- Call Auctionator only through `Auctionator.API.v1` (wrapped in `pcall`), and keep any internal use (row templates, EventBus) in `Source/Integration/`.
- Never copy Auctionator code (All Rights Reserved). Journalator, Collectionator, PointBlankSniper and LibAHTab are MIT and fine to learn from.
- UI looks like Classic WoW and Auctionator: Blizzard frame templates, Auctionator-style result lists.
- Store the AH cut and deposit from game data, never hardcoded percentages.

## Features

### 1. Ledger (records)
| Record | Source |
|---|---|
| Posting: item, qty, unit price, duration, deposit, house, character, time | `hooksecurefunc` on `C_AuctionHouse.PostItem/PostCommodity`, deposit from `Calculate*Deposit`, confirmed by `AUCTION_HOUSE_AUCTION_CREATED` |
| Sale: item, qty, gross, cut, deposit refunded | Seller invoice via `GetInboxInvoiceInfo` |
| Purchase: item, qty, price | Buyer invoice mail, cross-checked with purchase events |
| Expired / cancelled: item, qty | Mail subject, matched to the open posting to get the lost deposit |
| Cancel fee | Money delta on `CancelAuction` (pending AHL-2 probe) |

Other activity (AHL-35, an extra view, not part of AH profit): `Recorder/OtherGold.lua` records `AHLEDGER_DB.other = { {id, t, char, house, kind = "quest"|"loot"|"mail"|"trade"|"vendor"|"taxi"|"trainer", amount (+in / -out), source, itemCount?} }` for quest gold (QUEST_TURNED_IN, fallback QUEST_COMPLETE + PLAYER_MONEY), looted gold (CHAT_MSG_MONEY, fallback loot slots; "group share" when split), non-AH mail money, COD, sent gold and postage (hooks on TakeInboxMoney, TakeInboxItem, AutoLootMailItem, SendMail) trade gold (TRADE_* events confirmed by ERR_TRADE_COMPLETE), vendor sells/buys/buybacks/repairs (AHL-39: hooks on UseContainerItem, BuyMerchantItem, BuybackItem, RepairAllItems inside the MERCHANT_SHOW window, confirmed by PLAYER_MONEY; unexplained changes in the window are a generic "Vendor" line), flights (TakeTaxiNode) and trainer costs (BuyTrainerService). Pure logic and queries in `Ledger/Other.lua`; the Activity page has an "Auction House | Other" switch (`settings.activityView`, `/ahl other`) and `UI/OtherActivity.lua` draws the table, type chips (Questing, Looting, Mail, Trades, Vendors, Taxis, Trainers, Transfers), totals and CSV. Mail and trades whose counterparty is one of your own characters (`Other.IsOwn`: bare lowercase name matched against `db.gold`, `inv`, `worth` and ignored keys, realm optional) read as kind `transfer` at display time (`Other.Kind`, pure; stored records keep `mail` or `trade`; postage stays `mail`). Transfers get their own chip and row and are left out of Other totals, Stats gold flow and "All gold net" unless `settings.includeTransfers` ("Include transfers" in Settings > General) is on. Records archive and restore with the AH lists (`Archive.OtherList`). The Desk ignores them; Stats > Money shows them next to the AH (see below). Open events: research.md "Other activity: to confirm in game".

Robustness (AHL-50): every string parsed from chat, mail or loot text passes `Util.ReadableString` (`issecretvalue` guarded); a secret value is never parsed, concatenated, compared or stored, the event is skipped and counted in `A.skipped`. While `ADDON_RESTRICTION_STATE_CHANGED` reports a restriction, `OtherGold` ignores money events; when it ends it records the whole change in `GetMoney()` since the last known value as one `other` line ("Unexplained (restricted)"). `ADDON_ACTION_FORBIDDEN` for this addon goes to the debug log (`Util.DebugLog`, `A.debugLog`, shown by `/ahl log`). Format strings come from `Util.Global(name, english)`; a missing global logs once and uses the English text. Coin numbers accept comma, dot, space, no-break space and narrow no-break space as thousands separators. `tests/robustness.lua` checks deDE, frFR, ruRU and koKR globals.

Mass openers (Postal, TSM): `Recorder/Mail.lua` hooks `TakeInboxMoney`, `TakeInboxItem`, `AutoLootMailItem` and `DeleteInboxItem` (global and `C_Mail`, wherever they exist) and scans the whole inbox before the take goes through, once per burst; mail dedupe makes repeated scans harmless.

Matching: postings stay "open" until sold, expired or cancelled. Mail is matched to the oldest open posting of the same item, character and quantity; partial commodity sales split the posting. Unmatched mail is still recorded, with unknown deposit. A posting still open after its duration + 30 days (mail is kept 30 days) can no longer produce mail: `Match.MarkLost` (at login and after every mail scan) sets it to state `lost`, leaves it out of "On the AH" and `OpenListings`, and records an expiry (`lost = true`, outcome unknown) whose `depositLost` is the deposit of the remaining units, since a deposit only comes back on a sale. Postings without a known duration are left alone. Lost postings archive like finished ones. "Buyer found" chat notices (`soldNotices`) are kept 31 days so a late mailbox open still gets the exact sale time.

Capture details (AHL-48): `mkt` on postings and purchases is the home market price per unit at that moment (`H.HomePrice`; nil when unknown); a purchase takes it from its purchase event (`pendingPurchase.mkt`). The buyer invoice mail's attached link (`GetInboxItemLink(i, 1)`, read-guarded) gives the purchase `itemID`; without it the id comes from the matching purchase event, then the client cache by name. A sale or failure that matches no posting takes `itemID` from `Purchase.IDForName`. `Query.Items` groups by item id when a record has one; a name-only record joins the id group when its name belongs to exactly one id in the data, so same-name items with different ids never merge. Postings get `soldQty` (units sold so far) and `endT` (time the posting closed: last sale, expiry or cancel mail time, or the expiry time for a lost posting), set where `Match` consumes a posting. Cancel fee: a hook on `C_AuctionHouse.CancelAuction` remembers `GetMoney()`; the next `PLAYER_MONEY` within 10 s that lowers it stores the drop as the posting's `cancelFee`, which the cancelled failure record copies to `fee` (nil when unknown). On `OWNED_AUCTIONS_UPDATED`, each owned auction's `timeLeftSeconds` is compared with the posting's expected expiry (`Query.DURATION_HOURS`); a gap over 1 hour is written once per session to the debug log. Game-side behaviour of the link, cancel money change and timeLeftSeconds is unverified.

### 2. Profit and loss
- Net per sale = gross − AH cut − deposit for that sale's posting share.
- Losses = deposits on expired and cancelled postings + cancel fees.
- Cost basis per item (`Source/Ledger/Cost.lua`), first match wins: manual override (right-click a Stats > By item row or `/ahl cost <item> <gold|clear>`), weighted average of your own recorded purchases (all time, account-wide), Mastercraft's paid cost (`MastercraftDB.costs[Realm-Faction][itemID]`, read-only, layout unverified in game); "unknown" if none. Profit = gross - cut - deposits lost - cost x units sold. Profit shown only when cost basis is known.
- Flips (`Source/Ledger/Flips.lua`, AHL-57): purchases are matched oldest-first to later sales of the same item (item id; the id another record carries for the item name, else the client cache, else the name). Account-wide by default, per character with `settings.flipsSameChar` (Settings > General). A sale takes units from one or more lots, so each (sale, lot) pair is one flip: qty, buy and sell unit, the cut recorded on the sale (pro rata by units), deposits lost, hold time, net and ROI %. Only purchases at or before the sale count; a sale with no earlier purchase is not a flip (its units are "unmatched"). Deposits lost on expired or cancelled postings of the item while a lot is open are shared over the open lots by units and move to the flip that sells those units. Net = sale - cut - purchase price - deposits; ROI = net / (purchase price + deposits). `buyAH` / `sellAH` are copied from an `ah` field on the purchase / sale when records carry one, else nil. Units bought and not sold are open positions: age and unrealised P/L = market value x units x 0.95 - cost - deposits (`Market.ValueOf`; nil without a price). `Flips.Compute(db, range, char, now, opts)` returns `{ flips, open, summary }` (flips filtered by sale time, `char` = seller; summary: profit, win rate, average ROI, average hold per unit, best and worst 3 items, open totals, unmatched units). One sorted pass over all records; the matching is cached until the record counts, ignored characters or the setting change. `Flips.ItemROI(itemID, name)` (all history: flips, qty, profit, roi, avgROI, avgHold) is for the tooltip and the Sniper buy list; `Flips.SaleFlip(saleId)` marks Activity rows. Ignored characters are left out.
- Views: per item (sold, sale rate = sold ÷ posted, avg sell price, avg cost, net profit, losses), per day/week/month, per character, totals.

### 3. Sniper
- Blackwater (`Source/Ledger/Blackwater.lua`, AHL-52; Stats > Blackwater, Items group): pure functions over the `ah` field and the two candle tables. `PerAH(db, range, char, now, extra)` splits the range's records into faction / blackwater / unknown (no `ah`) rows with net (same arithmetic as `Query.Totals`, so the rows add up to its net), gross, cut, cut % of gross, deposits paid, lost and refunded, spent and sold count; `extra.ah` is ignored, the other filters apply. `Spread(itemKey, now, opts)` reads the last 14 days (`opts.days`) of `candles` and `candlesBW`: median close per side, days with a price on each side, days with both (`paired`), premium = bw / home - 1, and the per-unit profit after the cut of the AH sold on: `toHome` = home x (1 - `U.Cut("faction")`) - bw, `toBW` = bw x (1 - `U.Cut("blackwater")`) - home, each with ROI; deposits are not counted. An item needs `minSamples` (2) days on each side; confidence is high with 3+ paired days, medium with 3+ days on each side, else low. `Candidates(db, now, opts)` walks the Blackwater candle items once (one lookup per item on the home side, O(items x days), no record scans) and returns the best `limit` (8) items with a positive profit in each direction; `Premium` is the median premium over the items compared (confidence by item count: 4+ medium, 10+ high). The Stats section shows the per-AH table, the premium and both candidate lists (click or Shift-click opens the item through `UI.OpenItem`); without items on both sides it says "Visit a Blackwater auctioneer and scan to collect prices." It is shown even when the range holds no records, since it depends on prices. Section headline = the median premium.
- Replaces the old Deals page. Flips are dropped: one trade's price is no fair value in a volatile market, so every "is this cheap" question is answered against the market value (see Market value below), never your own average.
- Restock: items you sell well that are short of the stock level and listed at or below a share of their market value; one click creates an Auctionator shopping list (`CreateShoppingList`) with max prices = that share of market value.
- A scan that searches the watchlist and lists what is below market value is planned (AHL-32); the page has a placeholder panel for it.
- Buying is always a manual click (hardware event).

### 4. Money-making helpers
- What sells: ranking by net profit per day and sale rate.
- Post price hint: your historical sell price and sale rate at that price next to Auctionator's market price.
- Restock list: items below a chosen stock level and priced below market value → Auctionator shopping list.

## UI
Two entry points:
- **AH side panel** (`UI/AHPanel.lua`): a narrow panel on UIParent anchored to the right edge of `AuctionHouseFrame` (same height, 240 px wide, follows the window scale). It shows today's net, open postings (and how many expire within 2h) and the newest activity rows (click opens the window on the item, tooltip is the item's). "Open Ledger" opens the window; its X hides it until the next AH visit; setting `ahPanel` (Settings > General, default on, migrated from `showTab`) turns it off live.
- **Standalone window** from the minimap button, the addon compartment and the panel; holds the full views (Desk, Activity, Market, Sniper, Stats, Settings).

Tabs inside: Desk · Activity · Market · Sniper · Stats (Settings behind the cog). Lists use Auctionator-style sortable rows; filters for time range, character, house. CSV export from each list.

## Data
SavedVariables `AHLEDGER_DB`, account-wide:
```
AHLEDGER_DB = {
  version = 1,
  postings  = { [id] = {item, qty, unit, mkt, duration, deposit, house, ah, char, t, state, remaining, soldQty, endT, cancelFee} },
  sales     = { {item, qty, gross, cut, depositBack, postingId, house, ah, char, t} },
  purchases = { {item, qty, price, mkt, house, char, t} },
  other     = { {t, char, kind, amount, source, itemCount} },  -- quests, loot, mail, trades, vendors, taxis, trainers (not AH)
  failures  = { {item, qty, kind = "expired"|"cancelled", depositLost, fee, postingId, house, ah, char, t} },
  costOverrides = { [itemKey] = copper },
  settings  = { ... },
}
```
Saved-data safety (`Core/DB.lua`): `AHLEDGER_META = { t, counts }` is rewritten at login, logout, Reset and EraseRecords. A load whose `AHLEDGER_DB` has no records while `meta.counts.total > 0` is a blank load: `AHLEDGER_BAK.prev` is restored with a chat warning, or, with no backup, `DB.blank` is set and the meta stays until records exist again. `AHLEDGER_BAK = { prev, safety }`, each `{ t, reason, counts, data }`; `data` holds the record lists, settings, tags, sniper list and cost overrides, not candles, inventory, gold, worth or recipes. `prev` is copied from the loaded data at login, only when it holds records. `safety` is copied before Reset, EraseRecords, a schema migration (`version < VERSION`) and `DB.Restore`, and is never copied from an empty ledger. `/ahl restore [previous|safety] [confirm]` calls `DB.Restore`.

`house` = `<ruleset>-<Alliance|Horde>` (the player's faction; Blackwater is the separate `ah` field, never part of house). The ruleset is Normal, PvP, RP, RPPvP or Hardcore (Forever has no realm names; the realm string is the ruleset). `U.Ruleset()` (`Core/Util.lua`) reads `C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset | RPRuleset | HardcoreRuleset)`, each lookup guarded: PvP and RP together = RPPvP, PvP = PvP, RP = RP, Hardcore = Hardcore, none = Normal. Without a readable game rule it takes the realm string by exact match (PvP, PvE or Normal, RP, RPPvP or RP-PvP, Hardcore; never a substring match). Every good answer is cached in `db.lastRuleset`; when nothing answers (empty realm string) the cache is used, else Normal. `U.House()` does not call `GetRealmName`. Character keys keep `Name-Realm`, with the realm part canonical when it is a ruleset synonym (`U.Refresh` and the importers). `DB.MigrateRuleset` (run on every load after `RepairKeys`, idempotent) rewrites record `house` values, character keys (records, `inv`, `worth`, `gold`, ignored characters, `lastChar`, `lastRealm`) whose realm part is a synonym ("PvE-Alliance" becomes "Normal-Alliance", "RP-PvP" becomes "RPPvP"); a blank or "Unknown" realm becomes the cached ruleset only when every known ruleset in the data is that one. Other realms stay. `ah` = `"faction"` (5% cut) or `"blackwater"` (neutral AH, 15% cut), nil = unknown. `U.AH()` (`Core/Util.lua`) is detected at `AUCTION_HOUSE_SHOW` (`UnitFactionGroup("npc")`: Alliance/Horde = faction, Neutral = Blackwater; when it answers nil, `C_Map.GetBestMapForUnit("player")` in 1434/1446/1452 = Blackwater, any other map = faction), kept until `AUCTION_HOUSE_CLOSED`, and nil when no AH is open and nothing is latched. Postings take it at post time; sales and failures inherit it from the matched posting; an unmatched sale takes it from cut/gross (>= 0.14 Blackwater, <= 0.06 faction, nothing for gross under 20c). `DB.MigrateAH` (run on every load, fills only a missing `ah`) tags old sales by cut ratio, postings from a linked sale and failures from their posting, live and archived; records without evidence stay unknown. `Query.Filter` takes `extra.ah`; unknown records show under "all" only. Filters > Auction house (Faction / Blackwater) appears once a Blackwater record exists. `U.Cut(ah)` gives the cut fraction; the Sniper profit estimate uses `Sniper.Cut()` for the AH currently open. Items keyed by itemID plus link for display. Prune or archive records older than a configurable age.

## Code layout
```
AHLedger/
  AHLedger.toc            ## Interface: 16001, RequiredDeps: Auctionator
  Source/Core/            DB, migrations, config, slash commands
  Source/Recorder/        Posting hooks, mail parser, purchase events
  Source/Ledger/          Matching, P/L, aggregates
  Source/Ledger/Restock.lua  Restock candidates and stock value (priced at market value)
  Source/Ledger/Phases.lua   Phase markers, before/after compare, raid prep list
  Source/Integration/     Auctionator.lua (only place that touches Auctionator)
  Source/UI/              Tab, standalone window, minimap button, lists
  Locales/                enUS first; mail subjects via Blizzard globals
```

Public API and the month archive: see `api.md`.

Sniper page modes (`Source/UI/SniperPage.lua`, `Source/Ledger/Restock.lua`): Restock and Crafts (`settings.sniperMode`, default Restock). Restock lists items with a 50% sale rate and 3 or more units sold in the range whose current Auctionator price is at or below `settings.restockBelow` (default 90%) of their market value and that you hold fewer than `settings.restockLevel` of (bags, bank and units still listed on the AH). The shopping list "Ledger Restock" asks for the missing quantity at max price = market value x `restockBelow`. Profit per unit = market value after the AH cut (recorded cut ratio, else 5%) minus the current price. The page also shows the value of stock on hand at market value. `page.scan` is the placeholder panel the listings scan (AHL-32) fills. Not built: deal flags on Auctionator's own search results (needs Auctionator internals, see Open questions).

## Market value
`Market.ComputeValue` (`Source/Ledger/Market.lua`, pure) is what the addon means by a fair price. Value = median of the daily closes of the last 14 days, one close per day: our recorder candle's close when the day has one, else Auctionator's daily low. With fewer than 3 such days it falls back to Auctionator's current price (`source = "current"`), or to what exists when there is no current price (`"thin"`). Volatility = median absolute deviation of the closes as a percent of the value (steady under 5%, moderate under 15%, volatile above). Typical daily volume = median of the per-day listed quantity (Auctionator's `available`, our candle's `a`). `Market.ValueOf(key, now)` reads the game's data and caches a minute; `Market.FairPrice(itemID)` returns just the value. Used by Restock, the stock value, the product price of Crafts (materials are priced at the current price first), the Market header and the tooltip line "Market value, volatility, daily volume" (Shift by default, selectable like the other lines). Public: `API.v1.GetMarketValue`.

## Time filters and wallet curve
Global range: 7d, 30d, 90d, All as buttons; Session, Today and Reset (since the weekly reset) under "More" (`Market.RANGES`, `Query.RangeStart`). Session starts at login and survives `/reload` (`AHLEDGER_DB.sessionStart`). The weekly reset comes from `C_DateAndTime.GetSecondsUntilWeeklyReset()` when present, else the US schedule (Tuesday 15:00 UTC, to verify in game).

`Recorder/Gold.lua` writes the current character's money to `AHLEDGER_DB.gold[char][unixDay]` (PLAYER_MONEY, login, logout; last value of the day wins; 800 days kept). Market's "Your gold" row charts it (`Ledger/Wallet.lua`): the account total (ignored characters left out) or the character picked in Filters, with daily change bars. A character first seen later counts with its first value before that day, so a new alt is not a jump.

## Alts and net worth
`Recorder/Inventory.lua` snapshots the current character's holdings as counts by itemID into `AHLEDGER_DB.inv[char]`: bags on `BAG_UPDATE_DELAYED` (debounced), bank only while the bank window is open (`BANKFRAME_OPENED` or the interaction manager), mail only while the mailbox is open. Owned auctions come from the open postings (nothing extra stored). `Ledger/Inventory.lua` answers "who owns item X" (tooltip line "Owned", Always / Shift / Off, default Shift) and values the holdings at Auctionator's price into `AHLEDGER_DB.worth[char][day]` (at most every 10 minutes and at logout). Market's "Net worth" row charts gold plus holdings value, account-wide or for the character picked in Filters. Ignored characters are left out of the tooltip and both curves. Container, bank and mail API names on Forever are unverified; every call is guarded.

## Destroy value (tooltip line, Shift by default)
Disenchant: Auctionator's own `GetDisenchantPriceByItemLink/ItemID` through the adapter (`H.DisenchantPrice`, pcall). Mill and prospect: `Ledger/Destroy.lua`, a small static table of herbs and ores with expected output per unit, priced with Auctionator. Every entry is marked `verify = true`: the yields are estimates from memory and Forever may not offer Inscription or Jewelcrafting, so the line says "unverified". Replace with checked numbers after an in-game check.

## Roadmap
Goal: replace Journalator for auction house tracking. First reach parity on its AH features, then go past it.

### Done
0. Probes: API shape, invoice returns, deposits, cancel behaviour.
1. Recorder + DB: postings, sales, purchases, cancels, expiries, mail dedupe, posting matching.
2. Window + AH side panel.

### Parity with Journalator (AH only)
- Views: Summary (by type, character, day, month), Sales (invoices), Purchases, Posting, Failures, Sale rates per item.
- Filters: search, time range, realm, faction, characters (with ignore list), reset buttons.
- Item tooltips: last sold, last bought, sale rate, sold and bought stats (mean, min, max), success and failure counts. Each toggleable.
- CSV export of any list.
- Settings panel: tooltip toggles, default time range, column visibility, minimap button.
- Import Journalator history (`JOURNALATOR_ARCHIVE` stores), so switching loses nothing.
- Mass mail openers (Postal, TSM mail) recorded correctly: Journalator misses these.
- Data archive by month so large histories stay fast.
- Public API for other addons (sale rate, last sold or bought price, profit).
- Locales: enUS first, mail subjects from Blizzard globals.

### Past Journalator
- Profit and loss per item: cost basis from your purchases, Mastercraft paid costs (`MastercraftDB.costs`), manual override; deposits and cut folded in.
- Graphs: gold over time, daily net, sales per day, top items. Drawn with Blizzard line and texture APIs, no libraries.
- Auctionator integration: market value (14-day median) of unsold stock, post price hint from your history, restock shopping lists.
- Mastercraft integration: crafted cost basis, profit per recipe sold.
- Account-wide views across characters and houses.

## Open questions
- Does cancelling forfeit the deposit or charge a fee on Forever?
- Exact `GetInboxInvoiceInfo` returns and commodity partial-sale invoices on Forever.
- Can deal highlighting hook Auctionator's result rows through public API, or does it need its own list in our tab?

## Market view (trading terminal)
Chosen 2026-11-29: a stock-market style screen, the addon's main identity. New outer tab **Market**, first in the tab row and the default tab.

Layout:
- Left: **Watchlist** with a search box on top. Search any item: our records plus every item in Auctionator's price database (names resolved with `C_Item.GetItemNameByID`, cached; uncached names requested and filled in as `GET_ITEM_INFO_RECEIVED` arrives). Rows: item (quality colour), current price, change % over the chosen range (green up, red down). Pin/unpin items to the watchlist (saved); default watchlist = items you traded most in the last 30 days.
- Right top: **Header** for the selected item: name, current price, change and %, range buttons 7d / 30d / 90d / All.
- Right middle: **Price chart**. Two modes, toggle button: line (daily market price) and range candles (daily low to high bar). Overlays: your buys (green up-triangle) and sells (red down-triangle) at their unit price and day. Y axis with 3 to 4 money labels, X axis with dates. Hover a day: tooltip with low, high, available, your trades that day.
- Right bottom: **Volume bars**: per day, your sold qty (solid) and expired/cancelled qty (muted), with the AH's listed quantity (`a`) as a faint line.
- Footer stats for the item: held (bags count via `C_Item.GetItemCount` incl. bank), avg buy, avg sell, sale rate, net profit, last sold.
- Second chart mode in the same panel, reached by selecting "AH Gold Gains" at the top of the watchlist: **profit curve** (cumulative net AH cash over time) with daily net bars underneath.

Data:
- Market history: on Forever, Auctionator's saved price data is CBOR-serialized per realm (`AUCTIONATOR_PRICE_DATABASE["PvP Alliance"]` = chunked strings, `serialized = true`); the current realm is deserialized into memory at load and wrapped as `Auctionator.Database` (a `DatabaseMixin` over `{ [dbKey] = { m, l = {[day]=lowest low}, h = {[day]=highest low}, a = {[day]=available} } }`). Read it only through `Auctionator.Database:GetPriceHistory(dbKey)` → `{ {rawDay, minSeen, maxSeen, available}, ... }` newest first, and `Auctionator.Database.db` keys for search. `dbKey` = itemID string for most items, `gr:<itemID>:<itemLevel>`-style for gear. Day = days since `Auctionator.Constants.SCAN_DAY_0`. No open/close, so candles are low-high range bars and the line uses `minSeen`. History length = Auctionator's "price history days" (default 21); show a hint to raise it when history is short. All of this is internal to Auctionator: keep it in one adapter, `Source/Integration/AuctionatorHistory.lua`, pcall-guarded, degrade to "no market history" if it changes.
- Current price: `Auctionator.API.v1.GetAuctionPriceByItemID`.
- Own trades and volume: our records (`Query`).

Drawing: Blizzard only. Lines with `frame:CreateLine()` (`SetStartPoint/SetEndPoint/SetThickness`), bars and candles with textures, triangles with an atlas or rotated texture; pools of regions reused across redraws. No libraries.

### Indicators (AHL-20)
Toggle row above the item chart (`settings.marketInd`, `Source/Ledger/Indicators.lua`): BB 20 (Bollinger, 2 sd, shaded band), SMA 7, EMA 12 over the charted price (close with a candle, else daily low), Supply (listed quantity bars, green on up days, red on down days, replaces the volume bars; "Supply: N" label), Hist / Mkt (dashed lines with right-axis tags: all-time average sell, Auctionator current price; on by default). The scale grows to fit them.

### Phases (AHL-53)
`Ledger/Phases.lua` (pure). Markers: built-in (`raids-2026-12-09`, local midnight of 9 Dec 2026) plus `settings.phaseMarkers` (`{id = "u<n>", t, label}`; `/ahl phase add|del`; built-ins cannot be removed). `Compare(key, marker, days = 7)` takes the home candles (`db.candles[key]`) and returns the median close and median volume (candle `a`, else `n`) of the `days` days before the marker day versus the marker day and the days after it, with % change; fewer than 3 days with a close on either side gives `ok = false, reason = "not enough data"`. The Market item chart draws each marker inside the charted range as a dashed vertical line with a short label (`price.vlines` in `UI/Chart.lua`) and adds "Phase: label" to that day's hover tooltip.

Raid prep: `P.RAID_PREP` holds the 15 verified item ids with default targets; `settings.raidTargets[itemID]` overrides one (`/ahl phase target`). `RaidPrep` gives per item the target, units owned (`Inventory.Owned`: bags, bank, mail and open auctions of every non-ignored character), gap = max(0, target - owned) and cost = gap x `Market.CurrentPrice` (home market price); items without a price add nothing to the cost total and are counted as unpriced. `ShoppingSpecs` builds `{searchString = name, isExact, quantity = gap}` for the items with a gap; the Create shopping list button and `/ahl phase list` pass them to `History.CreateShoppingList` as the list "Ledger Raid prep" (needs Auctionator's `CreateShoppingList` and `ConvertToSearchString`). `/ahl phase watch` pins the items to the Market watchlist. UI: Stats > Phases (`UI/PhasesPanel.lua`), shown even when the range has no records; its before/after list covers the watched items.

## Own price recorder (real candles, longer history)
Auctionator keeps only a daily low and high per item, for 21 days by default. To get true open/high/low/close candles and longer history, record our own samples, still without scanning:
- Hook `Auctionator.API.v1.RegisterForDBUpdate(callerID, fn)` (public API): it fires after every Auctionator full scan and incremental scan.
- On each update, read `GetAuctionPriceByItemID` for the tracked items, in batches across frames: items we traded, watchlist items, and optionally every item in Auctionator's database (setting, off by default).
- Fold each sample into a per-item, per-day candle in `AHLEDGER_DB.candles[itemKey][day] = {o, h, l, c, n, a}` (home faction data; a pass that runs while a Blackwater AH is open (`U.AH() == "blackwater"`) folds into `AHLEDGER_DB.candlesBW`, same shape, so neutral prices never reach `candles`; candles recorded before this split may include Blackwater samples): o = first sample, c = last, h/l = max/min, n = samples, a = available quantity from Auctionator's history when present. Keep 365 days (setting), applied to both tables. A sample below 0.5x or above 2.5x of the 7-day median close (3 or more days needed) counts in `n` but stays out of h, l and c; one that would open a day is dropped.
- `History.Current` / `PriceByKey` return the price plus a neutral flag (true while a Blackwater AH is open, when Auctionator's current price is the neutral one). `History.HomePrice(itemID, key)` is what Market value, Sniper, Restock, Crafts, Destroy and the stock value read: the Auctionator price at a home AH, the latest home candle close at Blackwater. The Sniper compares Blackwater listings with that home value and estimates profit at the 15% cut.
- Implemented in `Source/Recorder/Prices.lua`; the Auctionator call lives in the `H.RegisterForDBUpdate` adapter. One pass per update callback, 200 items per frame; an update during a pass queues exactly one more pass. Tracked = traded items + `settings.watchlist` pins; `settings.recordAllPrices` adds every key (no per-day available quantity then). `/ahl prices` shows counts and last pass time. Pruned once per login to `settings.candleDays` (365).
- Charts use our candle when it has n ≥ 2 (`Market.Series` sets open/close/high/low/samples; the line chart plots close), else fall back to Auctionator's low/high range bar and daily low. Candle mode draws wick + body (green close >= open). Candle quality depends on how often Auctionator scans in a day: show the sample count in the hover tooltip.
- Our own sales are real trade prices: overlay them as markers, and offer a "your trades" line.

## Caching (query indexes)
Everything that rescans the records is cached per data version; benchmark numbers are in docs/research-next.md "Performance".
- Data version: `A.Data.version` rises on every `A.Data.Changed()` and on `A.Data.Invalidate()` (no listeners; `Archive.Invalidate` calls it). Recorders, imports, import undo, archive run / restore, cost overrides and settings that change what a query returns all call `Changed`; code that edits records directly must call it too. `Posting.Add`, `OnCreated` and the stale drop call it.
- `A.Data.Memo(db, key, build)` keeps one value per db and key until the version or `db.nextId` changes (every new record takes an id, so a missed `Changed` after a recorded record still invalidates). Cached values are shared and read-only. Used for the posting lists (`Query.PostingList`, one list per archive reach and imported flag), the open-posting state index (`Query.OpenPostings`: open listings, listed quantity, units on the AH per character) and `Market.OurItems`.
- Per-item record lists: `Market.ItemRecords` reads a per-list index (records by item id, by name, and id-less records by name) built once per data version and list length, so `Cost.Basis`, `ItemStats.Compute` and the item tooltips cost the item's own records, not the whole history. Matching stays `Market.RecMatches`.
- Time cuts: the sales, purchases and failures lists and the posting list are time-sorted (recorded in order; the archive view merges months oldest first; `Query.SortByTime` re-sorts after an import or restore). `Query.Filter` checks sortedness once per version and list, bisects to the range start / stop and does not visit older records; an unsorted list falls back to a full scan with the same answer.
- `Query.Activity(db, range, char, now, extra, limit)` returns only the newest `limit` events (`Query.FilterNewest` walks each list from its newest end, extending through equal times). The AH panel asks for as many rows as it shows, the Desk for 100.
- Restock: `Sniper.RestockCandidates` takes sold and lost units per item from one pass (`ItemStats.SoldLostByItem`) instead of a `Compute` per item.
- Tests: `tests/perf.lua` asserts these with field-read counters on scaled data (no wall-clock times); `scripts/bench.lua` runs the full-size synthetic year and exits 1 when RefreshAHPanel >= 100 ms, Q.Items all >= 1 s or RestockCandidates >= 2 s.

## UI v2: Trading desk (chosen 2026-11-29)
Blizzard window frame and buttons outside (native feel); our own skin inside.

Navigation: a top nav bar inside the frame: **Desk · Activity · Market · Sniper · Stats**. Each tab answers one question: Desk how am I doing, Activity what happened, Market what is it worth and is it stable, Sniper what is for sale below market value, Stats where do I win and lose. `/ahl desk|activity|market|sniper|stats` opens a page. Range buttons 7d / 30d / 90d / All top-right, global to every page. Character and realm filters in one compact "Filters" dropdown; Import and Export in a gear menu. Same pages in the standalone window and the Auctionator tab.

Pages:
- **Desk** (default): 4 KPI tiles: Net (range, with change vs the previous period), Sold (gold and units), Sale rate, On the AH (gold listed in open postings, count, how many expire within 2 hours). Profit curve with daily net bars. Top movers (watchlist by % change, sparkline each; click opens Market). Recent activity, last 8 events (click opens Activity).
- **Activity**: one feed for every event: time, type badge (Sold green, Bought blue, Posted gold, Expired grey, Cancelled orange), item icon and quality-coloured name, quantity, unit price, signed amount, character. Filter chips per type, search, "Group by" none / type / character / day / month (replaces the Summary sub-tabs). CSV export.
- **Market**: the trading terminal (watchlist, chart, volume), restyled to the skin. The header shows the market value, volatility and typical daily volume next to the price.
- **Sniper**: Restock and Crafts modes plus a placeholder for the listings scan (see Sniper above). Crafts is temporary here; it moves to the profession window later (AHL-34).
- **Stats**: master-detail (sections left, the selected one right). "By item" is the old Items table: per-item P/L with a 30-day price sparkline, sale-rate bar, net, avg buy and sell, deposits lost, profit; sortable, searchable, CSV, right-click for cost and tags, Shift-click opens Market. While By item is open the section list shrinks to an icon rail so the table gets the full detail pane (960 px window).
  Sections (list order, `ST.SECTIONS` with a `group`, `ST.ListEntries` adds the header rows): Overview (default, alone); Money group: Money, Fees, Losses; Selling: Listings, Time to sell, Timing; Items: By item, Items per day, Flips, Blackwater, Vs market, Categories; More: Characters, Tags, Records. Group headers are non-clickable `S.Label` rows with a divider (re-skin live; in the By item icon rail they shrink to a thin divider). Timing merges the old Weekday, Hour and Best times: a two-button switch picks "Sale rate by posting time" (hour and weekday posted bars, the old Best times) or "Sales by time of sale" (gold by hour and weekday of sale), each stacking hour over weekday; headline = best post hour, else peak sale hour. Old keys `weekday`, `hour`, `besttimes` map to `timing` in `ST.SectionKey`. Overview (`UI/StatsExtra.lua`) is a 4 x 5-6 grid of headline numbers (money, sales, fees and losses, patterns); each cell opens its detail section, "-" marks missing data and a coverage suffix shows where a number covers under 100% of sales. The new sections are tables (`Lists.lua`) or bar rows over `Ledger/StatsMore.lua`: Time to sell (average, median, coverage, per-item sortable), Timing (24 hour and 7 weekday sale-rate bars with posting counts, buckets under 5 postings dimmed, best in gold), Vs market (below / at / above market value: count, time to sell, sale rate), Fees (cut, deposits lost split expired / cancelled, deposits back, each as % of gross), Categories (click a class to expand its subclasses), Characters (table), Items per day (best and worst by profit per day; rows without a cost basis show net), Flips (flip profit, win rate, average ROI and hold, open positions with unrealised P/L, best and worst 3 items; headline = flip profit). Activity sold rows that are flips show "Flip +12g · 2d" in a Flip column, and a "Flips" chip keeps only those rows. All follow the page range, character, filters and tags; item rows have the item tooltip and Shift-click opens Market. Money (AHL-41) opens with "All gold, by source": one row per source from `StatsMore.GoldFlow` (Auction house with `Query.Totals` inflow / outflow, then each `Other.KINDS` kind; zeros dimmed, ranges and character respected, ignored characters left out) with In (green), Out (red), Net and a two-sided bar (out left, in right, scaled to the largest), plus a bold Total row. Below it "Auction house: where the gold goes" keeps the waterfall, breakdown and day figures, compacted to fit. The section headline stays the AH net (the Desk's profit); the Overview Money row adds "All gold net" (AH plus other). The section list row height shrinks to fit headers and sections; colours go through Skin tokens so every section re-skins live.

Skin: dark panels (near-black, ~85% opacity) with 1 px muted-gold borders; small grey uppercase labels over large white numbers; green/red accents for money in/out; item icons in rows; sparklines drawn with `CreateLine`. Nav tabs are flat text with a gold underline for the selected page.

Skins are live: `Skin.SetTheme(name)` swaps the colour tokens in place and re-runs every apply fn that primitives registered with `Skin.Track` (panels, edges, buttons, nav tabs, bound text, title plaque), then the `Skin.OnSkin` callbacks (window layout, nav anchors, page refresh). Regions are created once and recoloured, so a switch creates no frames. Each theme has a `plaque` style (gradient fill, bevel or line edge, trim, text colour) in `UI/Themes.lua`. Changing the skin in Settings needs no /reload.

Iterate in the browser playground (`playground/`) before deploying.

## Item tooltips (AHL-5)
Market data and your own trade stats on every item tooltip (bags, AH, chat links, our lists). Beats Price History & Trends, which has market data only.

Lines (each one set to **Always / Shift / Off** by the user):
- Market: trend % over the chosen period (green up / red down / grey stable, threshold 5%) with a price sparkline; AH listed now, average listed, `low supply` flag; our candle open/close when the recorder has it.
- Your sales: sold in period (units and gold), success rate (sold ÷ posted), avg sell, last sold (time ago and unit price), expired and cancelled counts, deposits lost.
- Your buys: bought in period, avg buy, last bought.
- Profit: net per unit (avg sell − cut − avg buy) when cost is known.
- Flips: "Flips n · avg ROI x% · avg hold d" from `Flips.ItemROI` (all history; Shift by default).

Defaults: two compact lines always (trend + volume, success rate + last sold); holding Shift shows the full block. Period for tooltip stats: 7d / 30d / All (setting, default 7d). Header line "Ledger" in gold so the block is easy to spot.

Implementation: `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, ...)`; sparkline bars as inline `|T Interface\Buttons\WHITE8X8:h:w|t` runs coloured per bar; cache per-item stats for a few seconds; on `MODIFIER_STATE_CHANGED` refresh only if the shown tooltip is an item (`RefreshData` in pcall). Options in the settings panel (AHL-6) with a live preview tooltip.

## Imports and undo
`/ahl import journalator | tsm | auctionator | undo`, or Settings > Integrations. Every import stamps its records with `imp` (a log id in `AHLEDGER_DB.imports`, last 20 kept) and the dedupe key in `importedKeys`; "Undo last import" removes exactly those records (live lists and month archive) and forgets the keys. Records imported before the log existed cannot be undone. The TSM importer (`Import/TSM.lua`) reads a pasted Accounting CSV: columns by header name (item/itemString, quantity, price per item in copper, otherPlayer, player, time, type, source), TSM3 column order without a header, only "Auction" source rows, a type column or the dialog's Sales/Purchases choice for the kind. Dedupe: stable key per row (identical rows in one file stay distinct) and a match against existing records of any origin (item, quantity, amount gross or net, within 2 hours). The CSV layout and whether TSM's sale price includes the AH cut are unverified against a real export; cut and deposit are left at 0.

The Auctionator importer (`Import/AuctionatorPosts.lua`, Settings > Integrations > Auctionator) reads `AUCTIONATOR_POSTING_HISTORY` (item key -> posts of `price` unit copper, `quantity`, `time`; no sales, expiries, cancels, cut or deposit; account-wide). Keys map to the leading item id (`1210`, `gr:1234:suffix`, `g:`/`i:`/`item:`); pets and unreadable keys count as unusable. Each post becomes a posting with `imported = "auctionator"`, `state = "imported"`, char `Auctionator (account)`, no deposit. Dedupe: stable key per post (identical posts stay distinct) and a skip when we or another import already hold the same item, quantity and unit price within a minute. Such posts have NO known outcome and must never read as unsold: `Query.PostingList` leaves them out unless asked (`withImported`), so sale rate, expiry and cancel stats, post counts, active listings (`OpenListings`, `ListedQty`, `ListedByChar`), time to sell, best times, the activity feed, character and house lists and the net series never see them. Only posting price history (`PostHint.posted`), the market item list and the name-to-icon lookup read them.

## Item tags (reporting only)
`AHLEDGER_DB.tags[name][itemKey]` (itemKey = itemID string, or `n:<name>` for name-only records), `Ledger/Tags.lua`. Create, rename and delete in Settings > Tags; tag an item from Stats > By item (right-click menu: cost, tag checkboxes, New tag). Filters > Tag limits every page (Desk, Market charts, Activity, Sniper, Stats) through `Query` (`extra.tagMatch`). Stats > Tags shows gross, net, profit (items with a known cost), sale rate and item count per tag. Tags are kept when records are erased and are reset only by deleting them. Tags never post or cancel anything.

## Crafting profit (Sniper > Crafts)
`Recorder/Recipes.lua` caches recipe schematics (output, reagents, profession) into `AHLEDGER_DB.recipes` when a profession window opens (`TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, or `/ahl craft scan`): `C_TradeSkillUI.GetAllRecipeIDs / GetRecipeSchematic / GetRecipeInfo`, every call guarded, learned recipes with at least one basic reagent only. `Ledger/Crafting.lua` prices them through a chain, first hit wins: Mastercraft (adapter `Integration/Mastercraft.lua`, only when loaded; OptionalDeps), Auctionator's public API (current price, then the last seen minimum), the market value, then our own cost basis and last recorded candle. The product is priced market value first. The Crafts mode of the Sniper page lists recipes by profit (materials, sale value after the AH cut, margin, how many you can make from what you hold, your own sale rate and units per day) and "Create shopping list" asks Auctionator for the missing materials of N crafts (Settings > General, default 5) of the top 15 profitable recipes. Works without Mastercraft.

Unverified until checked in game: the profession API names and shapes on Forever, Mastercraft's saved-variable layout (the adapter probes a few guesses; `/ahl craft probe` prints what it really holds), the Mastercraft addon folder name used in OptionalDeps, and whether Auctionator's search strings accept the quantity field. Auctionator already shows reagent cost in the profession window; the table here adds your own history and the shopping list.

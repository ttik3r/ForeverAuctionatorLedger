# AH Ledger design (draft, 2026-11-28)

Auctionator plugin for WoW: Forever (Interface 16001). Tracks what you actually earn on the AH, then uses that history to find deals and suggest what to sell. Background in `research.md`.

## Rules
- Auctionator is a required dependency and the only price source. No AH scanning of our own.
- Call Auctionator only through `Auctionator.API.v1` (wrapped in `pcall`), plus `Auctionator.Tabs.Register` for the tab. Isolate any internal use (tab registration, row templates, EventBus) in `Source/Integration/Auctionator.lua` so an Auctionator update breaks one file.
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

Mass openers (Postal, TSM): `Recorder/Mail.lua` hooks `TakeInboxMoney`, `TakeInboxItem`, `AutoLootMailItem` and `DeleteInboxItem` (global and `C_Mail`, wherever they exist) and scans the whole inbox before the take goes through, once per burst; mail dedupe makes repeated scans harmless.

Matching: postings stay "open" until sold, expired or cancelled. Mail is matched to the oldest open posting of the same item, character and quantity; partial commodity sales split the posting. Unmatched mail is still recorded, with unknown deposit.

### 2. Profit and loss
- Net per sale = gross − AH cut − deposit for that sale's posting share.
- Losses = deposits on expired and cancelled postings + cancel fees.
- Cost basis per item (`Source/Ledger/Cost.lua`), first match wins: manual override (right-click an Items row or `/ahl cost <item> <gold|clear>`), weighted average of your own recorded purchases (all time, account-wide), Mastercraft's paid cost (`MastercraftDB.costs[Realm-Faction][itemID]`, read-only, layout unverified in game); "unknown" if none. Profit = gross - cut - deposits lost - cost x units sold. Profit shown only when cost basis is known.
- Views: per item (sold, sale rate = sold ÷ posted, avg sell price, avg cost, net profit, losses), per day/week/month, per character, totals.

### 3. Deals
- Deal check on Auctionator searches: listings below X% of Auctionator market price, or below your own average sell price minus cut, are highlighted.
- "Flip list": items you've sold at a profit with good sale rate; one click creates an Auctionator shopping list (`CreateShoppingList`) with max prices = your target buy price.
- Buying is always a manual click (hardware event).

### 4. Money-making helpers
- What sells: ranking by net profit per day and sale rate.
- Post price hint: your historical sell price and sale rate at that price next to Auctionator's market price.
- Restock list: items below a chosen stock level and still profitable → Auctionator shopping list.

## UI
Two entry points, same views:
- **Auctionator tab** "Ledger" in the AH window (`Auctionator.Tabs.Register`).
- **Standalone window** from the minimap button and the addon compartment; works anywhere.

Tabs inside: Summary · Sales · Purchases · Failed (expired/cancelled) · Items (P/L) · Deals · Settings. Lists use Auctionator-style sortable rows; filters for time range, character, house. CSV export from each list.

## Data
SavedVariables `AHLEDGER_DB`, account-wide:
```
AHLEDGER_DB = {
  version = 1,
  postings  = { [id] = {item, qty, unit, duration, deposit, house, char, t, state, remaining} },
  sales     = { {item, qty, gross, cut, depositBack, postingId, house, char, t} },
  purchases = { {item, qty, price, house, char, t} },
  failures  = { {item, qty, kind = "expired"|"cancelled", depositLost, fee, postingId, house, char, t} },
  costOverrides = { [itemKey] = copper },
  settings  = { ... },
}
```
`house` = realm + faction/neutral. Items keyed by itemID plus link for display. Prune or archive records older than a configurable age.

## Code layout
```
AHLedger/
  AHLedger.toc            ## Interface: 16001, RequiredDeps: Auctionator
  Source/Core/            DB, migrations, config, slash commands
  Source/Recorder/        Posting hooks, mail parser, purchase events
  Source/Ledger/          Matching, P/L, aggregates
  Source/Deals/           Deal checks, flip and restock lists
  Source/Integration/     Auctionator.lua (only place that touches Auctionator)
  Source/UI/              Tab, standalone window, minimap button, lists
  Locales/                enUS first; mail subjects via Blizzard globals
```

Public API and the month archive: see `api.md`.

Deals page modes (`Source/Ledger/Deals.lua`): Flips (profitable at the current price) and Restock (the same candidates with fewer than `settings.restockLevel` units in bags and bank; the shopping list "Ledger Restock" asks for the missing quantity at the target buy price). The page also shows the value of stock on hand at current Auctionator prices. Not built: deal flags on Auctionator's own search results (needs Auctionator internals, see Open questions).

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
2. Window + Auctionator tab.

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
- Auctionator integration: market value of unsold stock, post price hint from your history, deal flags, flip and restock shopping lists.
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
- Second chart mode in the same panel, reached by selecting "Your AH gold" at the top of the watchlist: **profit curve** (cumulative net AH cash over time) with daily net bars underneath.

Data:
- Market history: on Forever, Auctionator's saved price data is CBOR-serialized per realm (`AUCTIONATOR_PRICE_DATABASE["PvP Alliance"]` = chunked strings, `serialized = true`); the current realm is deserialized into memory at load and wrapped as `Auctionator.Database` (a `DatabaseMixin` over `{ [dbKey] = { m, l = {[day]=lowest low}, h = {[day]=highest low}, a = {[day]=available} } }`). Read it only through `Auctionator.Database:GetPriceHistory(dbKey)` → `{ {rawDay, minSeen, maxSeen, available}, ... }` newest first, and `Auctionator.Database.db` keys for search. `dbKey` = itemID string for most items, `gr:<itemID>:<itemLevel>`-style for gear. Day = days since `Auctionator.Constants.SCAN_DAY_0`. No open/close, so candles are low-high range bars and the line uses `minSeen`. History length = Auctionator's "price history days" (default 21); show a hint to raise it when history is short. All of this is internal to Auctionator: keep it in one adapter, `Source/Integration/AuctionatorHistory.lua`, pcall-guarded, degrade to "no market history" if it changes.
- Current price: `Auctionator.API.v1.GetAuctionPriceByItemID`.
- Own trades and volume: our records (`Query`).

Drawing: Blizzard only. Lines with `frame:CreateLine()` (`SetStartPoint/SetEndPoint/SetThickness`), bars and candles with textures, triangles with an atlas or rotated texture; pools of regions reused across redraws. No libraries.

### Indicators (AHL-20)
Toggle row above the item chart (`settings.marketInd`, `Source/Ledger/Indicators.lua`): BB 20 (Bollinger, 2 sd, shaded band), SMA 7, EMA 12 over the charted price (close with a candle, else daily low), Supply (listed quantity bars, green on up days, red on down days, replaces the volume bars; "Supply: N" label), Hist / Mkt (dashed lines with right-axis tags: all-time average sell, Auctionator current price; on by default). The scale grows to fit them.

## Own price recorder (real candles, longer history)
Auctionator keeps only a daily low and high per item, for 21 days by default. To get true open/high/low/close candles and longer history, record our own samples, still without scanning:
- Hook `Auctionator.API.v1.RegisterForDBUpdate(callerID, fn)` (public API): it fires after every Auctionator full scan and incremental scan.
- On each update, read `GetAuctionPriceByItemID` for the tracked items, in batches across frames: items we traded, watchlist items, and optionally every item in Auctionator's database (setting, off by default).
- Fold each sample into a per-item, per-day candle in `AHLEDGER_DB.candles[itemKey][day] = {o, h, l, c, n, a}`: o = first sample, c = last, h/l = max/min, n = samples, a = available quantity from Auctionator's history when present. Keep 365 days (setting).
- Implemented in `Source/Recorder/Prices.lua`; the Auctionator call lives in the `H.RegisterForDBUpdate` adapter. One pass per update callback, 200 items per frame; an update during a pass queues exactly one more pass. Tracked = traded items + `settings.watchlist` pins; `settings.recordAllPrices` adds every key (no per-day available quantity then). `/ahl prices` shows counts and last pass time. Pruned once per login to `settings.candleDays` (365).
- Charts use our candle when it has n ≥ 2 (`Market.Series` sets open/close/high/low/samples; the line chart plots close), else fall back to Auctionator's low/high range bar and daily low. Candle mode draws wick + body (green close >= open). Candle quality depends on how often Auctionator scans in a day: show the sample count in the hover tooltip.
- Our own sales are real trade prices: overlay them as markers, and offer a "your trades" line.

## UI v2: Trading desk (chosen 2026-11-29)
Blizzard window frame and buttons outside (native feel); our own skin inside.

Navigation: a top nav bar inside the frame: **Desk · Market · Activity · Items · Deals**. Range buttons 7d / 30d / 90d / All top-right, global to every page. Character and realm filters in one compact "Filters" dropdown; Import and Export in a gear menu. Same pages in the standalone window and the Auctionator tab.

Pages:
- **Desk** (default): 4 KPI tiles: Net (range, with change vs the previous period), Sold (gold and units), Sale rate, On the AH (gold listed in open postings, count, how many expire within 2 hours). Profit curve with daily net bars. Top movers (watchlist by % change, sparkline each; click opens Market). Recent activity, last 8 events (click opens Activity).
- **Market**: the trading terminal (watchlist, chart, volume), restyled to the skin.
- **Activity**: one feed for every event: time, type badge (Sold green, Bought blue, Posted gold, Expired grey, Cancelled orange), item icon and quality-coloured name, quantity, unit price, signed amount, character. Filter chips per type, search, "Group by" none / type / character / day / month (replaces the Summary sub-tabs). CSV export.
- **Items**: per-item P/L table with a 30-day price sparkline, a sale-rate bar, net, avg buy and sell. Click opens Market.
- **Deals**: flip candidates from your own history (good sale rate, avg sell after cut above current price) with a target buy price; button to create an Auctionator shopping list (AHL-12).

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

Defaults: two compact lines always (trend + volume, success rate + last sold); holding Shift shows the full block. Period for tooltip stats: 7d / 30d / All (setting, default 7d). Header line "Ledger" in gold so the block is easy to spot.

Implementation: `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, ...)`; sparkline bars as inline `|T Interface\Buttons\WHITE8X8:h:w|t` runs coloured per bar; cache per-item stats for a few seconds; on `MODIFIER_STATE_CHANGED` refresh only if the shown tooltip is an item (`RefreshData` in pcall). Options in the settings panel (AHL-6) with a live preview tooltip.

## Imports and undo
`/ahl import journalator | tsm | undo`, or Settings > Data. Every import stamps its records with `imp` (a log id in `AHLEDGER_DB.imports`, last 20 kept) and the dedupe key in `importedKeys`; "Undo last import" removes exactly those records (live lists and month archive) and forgets the keys. Records imported before the log existed cannot be undone. The TSM importer (`Import/TSM.lua`) reads a pasted Accounting CSV: columns by header name (item/itemString, quantity, price per item in copper, otherPlayer, player, time, type, source), TSM3 column order without a header, only "Auction" source rows, a type column or the dialog's Sales/Purchases choice for the kind. Dedupe: stable key per row (identical rows in one file stay distinct) and a match against existing records of any origin (item, quantity, amount gross or net, within 2 hours). The CSV layout and whether TSM's sale price includes the AH cut are unverified against a real export; cut and deposit are left at 0.

## Item tags (reporting only)
`AHLEDGER_DB.tags[name][itemKey]` (itemKey = itemID string, or `n:<name>` for name-only records), `Ledger/Tags.lua`. Create, rename and delete in Settings > Tags; tag an item from the Items page (right-click menu: cost, tag checkboxes, New tag). Filters > Tag limits every page (Desk, Market charts, Activity, Items, Deals, Stats) through `Query` (`extra.tagMatch`). Stats > Tags shows gross, net, profit (items with a known cost), sale rate and item count per tag. Tags are kept when records are erased and are reset only by deleting them. Tags never post or cancel anything.

## Crafting profit (Deals > Crafts)
`Recorder/Recipes.lua` caches recipe schematics (output, reagents, profession) into `AHLEDGER_DB.recipes` when a profession window opens (`TRADE_SKILL_SHOW`, `TRADE_SKILL_LIST_UPDATE`, or `/ahl craft scan`): `C_TradeSkillUI.GetAllRecipeIDs / GetRecipeSchematic / GetRecipeInfo`, every call guarded, learned recipes with at least one basic reagent only. `Ledger/Crafting.lua` prices them through a chain, first hit wins: Mastercraft (adapter `Integration/Mastercraft.lua`, only when loaded; OptionalDeps), Auctionator's public API (current price, then the last seen minimum), then our own cost basis and last recorded candle. The Crafts mode of the Deals page lists recipes by profit (materials, sale value after the AH cut, margin, how many you can make from what you hold, your own sale rate and units per day) and "Create shopping list" asks Auctionator for the missing materials of N crafts (Settings > General, default 5) of the top 15 profitable recipes. Works without Mastercraft.

Unverified until checked in game: the profession API names and shapes on Forever, Mastercraft's saved-variable layout (the adapter probes a few guesses; `/ahl craft probe` prints what it really holds), the Mastercraft addon folder name used in OptionalDeps, and whether Auctionator's search strings accept the quantity field. Auctionator already shows reagent cost in the profession window; the table here adds your own history and the shopping list.

# AGB.API.v1

Public API of Auctionator Goblin for other addons. Everything lives on the global table `AGB.API.v1` (check `AGB and AGB.API` first; add `## OptionalDeps: AuctionatorGoblin` to your toc). Agents writing such an addon have the skill [skills/agb-api/SKILL.md](../skills/agb-api/SKILL.md), which installs into Claude Code, Codex and other agents ([CONTRIBUTING.md, Installing agb-api](../CONTRIBUTING.md#installing-agb-api)); a change here goes into it too.

The global was called `AHLedger` up to 0.1.6.1 (AGB-571), `FAL` from 0.1.7 to 0.1.8 (0.1.7 also kept `AHLedger` as another name for the same table; 0.1.8 removed it, AGB-574), and is `AGB` from the rename to Auctionator Goblin (AGB-709), with no alias for `FAL`: addons, WeakAuras and macros use `AGB`. Look the table up as `AGB or FAL or AHLedger` only to work with a Ledger from before the rename too. <!-- rename-agb: keep -->

Rules:
- Calls never raise on ordinary values (a secret value passed as `item` can: check `issecretvalue` first). Before the database is ready (or for an item without records) they return `nil`.
- Money is copper. Times are Unix seconds. Returned tables are read-only: copy one before changing it. `GetPostHint`'s table is shared with the Ledger's own tooltip and Auction House panel.
- `item` is an itemID (number), an item link, or an item name (string).
- `period` is `"1d"`, `"7d"`, `"30d"`, `"90d"` or `"all"` (default `"all"`; anything else means `"all"`).
- Numbers cover every character that is not ignored in the addon's settings, archived records included.
- Additions to v1 are backwards compatible; a breaking change would be `v2` next to it.

## Functions

| Call | Returns |
|---|---|
| `GetVersion()` | `1` |
| `GetItemStats(item, period)` | table or `nil` (see below) |
| `GetSaleRate(item, period)` | units sold / (sold + expired), 0..1 (a cancel is no failure), or `nil` |
| `GetLastSold(item)` | `unitPrice, time` of the last sale, or `nil` |
| `GetLastBought(item)` | `unitPrice, time` of the last purchase, or `nil` |
| `GetCostBasis(item)` | `copperPerUnit, source` where source is `"override"`, `"purchases"` or `"crafted"`, or `nil` |
| `GetProfitPerUnit(item, period)` | `copper, percentOfCost`: average sell price minus AH cut per unit minus cost basis, or `nil` when cost or sales are unknown |
| `GetPostHint(item)` | `{ price, low, high, n, hours, posted = { n, price, low, high }, atOrBelow = { rate, units }, above = { rate, units }, chance, horizon, confidence }` from the last 90 days: median unit sell price of the last 15 sales, the range, median hours from posting to sale, and the sale rate (sold / (sold + expired)) of postings at or below / above that price; `chance` is the item's sell chance within `horizon` hours (24), the one the tooltip shows (`nil` while the item has no data yet: nothing of yours posted and no scan of it); `posted` is the unit-price history of your postings, imported Auctionator posts included (they have no outcome, so they never enter the rates); `nil` without sales |
| `GetMarketValue(item)` | `copper, { source, days, volatility, volume }`: median of the daily closes of the last 14 days (own price candles, else Auctionator's daily low), or of the latest days after a price step (the latest 3 all under 60% of that median with 5+ listed each day, or all over 1.67x it); `source` is `"median"`, or `"current"` / `"thin"` when there are fewer than 3 days of data (Auctionator's current price, then what exists); `volatility` is the median absolute deviation as a percent of the value, `volume` the median listed quantity per day (each `nil` when unknown); `nil` without any price |
| `GetTotals(period)` | `{ gross, cut, depositPaid, depositLost, cancelFees, spent, net, soldQty, saleRate }` for the account |

`GetItemStats` fields (each `nil` when unknown): `soldQty`, `gross`, `cut`, `avgSell`, `minSell`, `maxSell`, `expired`, `cancelled`, `depositLost`, `saleRate`, `boughtQty`, `spent`, `avgBuy`, `lastSoldT`, `lastSoldUnit`, `lastBoughtT`, `lastBoughtUnit`, `cost`, `costSource`, `profitPerUnit`, `profitPct`, `sellChance` (0..1 within 24 h; `nil` while the item has no data yet), `confidence`, `sellThrough`, `lostDepositRate`, `stopPosting` (reason text over the last 30 days). `saleRate` and `sellThrough` are units sold / (sold + expired).

Cost basis, first match wins: the user's manual override, the weighted average of recorded purchases (all time), the average reagent cost of the player's recorded crafts of the item (`"crafted"`). `net` in `GetTotals` is the real AH cash flow: gross + deposits refunded - cut - deposits paid - purchases - cancel fees (`cancelFees`: what the game charged for cancelling auctions, on top of the deposits lost).

## Example

```lua
local ledger = AGB or FAL or AHLedger -- FAL, AHLedger: a Ledger from before the rename (AGB-709) -- rename-agb: keep
local api = ledger and ledger.API and ledger.API.v1
if api then
  local unit, when = api.GetLastSold(itemID)
  local profit = api.GetProfitPerUnit(itemID, "30d")
end
```

## Data archive

Records older than N months (Settings > Your data > Export, import and backups > Archive, or `/agb archive <months>`) move from the live lists into `AGB_DB.archive[YYYY-MM]`. The API, totals, lists and charts read both; `/agb archive restore` moves everything back. Open and pending postings are never archived. Other-activity records (`AGB_DB.other`, quests, loot, mail, trades) archive and restore the same way; they are not part of the public API or of any AH total.

## Internal: Sniper engine

`AGB.Sniper` (Source/Ledger/Sniper.lua) is not part of `AGB.API.v1`; the Sniper page calls it. The header comment of the file lists the signatures. Rules: one `Step()` per click issues at most one search, results arrive through AH events; `Buy()` and `Confirm()` also need a click; every action returns `false, reason` while the Auction House is closed; the snipe list is `AGB_DB.sniper`; market value comes from `SetValueProvider`, else `Market.MarketValue`, else Auctionator's current price.

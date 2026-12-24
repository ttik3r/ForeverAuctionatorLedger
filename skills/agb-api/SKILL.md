---
name: agb-api
description: Use when writing, changing or debugging another WoW Forever addon or WeakAura that reads Auctionator Goblin data (sale rate, last sold or bought price, cost basis, profit per unit, post price hint, market value, AH totals) through AGB.API.v1.
compatibility: WoW Forever (Interface 16001, Lua 5.1) with Auctionator Goblin installed (it needs Auctionator). No clone of Auctionator Goblin is needed.
---

# Reading Auctionator Goblin from another addon

Auctionator Goblin's public API is the global table `AGB.API.v1`, and nothing else. The rest of `AGB`,
the saved variables (`AGB_DB`, `AGB_META`, `AGB_BAK`) and the slash commands are internal
and change without notice. The API only reads: no call changes Auctionator Goblin's data. The full reference is
[docs/api.md](https://github.com/ttik3r/AuctionatorGoblin/blob/main/docs/api.md).

The global was `AHLedger` up to Ledger 0.1.6.1 (AGB-571), `FAL` in 0.1.7 and 0.1.8 (0.1.7 kept `AHLedger` as another <!-- rename-agb: keep -->
name for the same table; 0.1.8 removed it, AGB-574), and is `AGB` from the rename to Auctionator Goblin (AGB-709), with no <!-- rename-agb: keep -->
alias for `FAL`, so code written for `FAL.API.v1` alone finds nothing. Write `AGB`, and look it up as <!-- rename-agb: keep -->
`AGB or FAL or AHLedger` so a player still on a Ledger before the rename is served too. <!-- rename-agb: keep -->

## Setup

In your `.toc`, so Auctionator Goblin loads first when it is installed:

```
## OptionalDeps: ForeverAuctionatorLedger
```

Look the API up when you use it, not once at file load: Auctionator Goblin may be missing or disabled.

```lua
local function LedgerAPI()
  local ledger = AGB or FAL or AHLedger -- FAL, AHLedger: a Ledger from before the rename (AGB-709) -- rename-agb: keep
  local api = ledger and ledger.API and ledger.API.v1
  if api and api.GetVersion and api.GetVersion() >= 1 then return api end
end
```

## What every call does

- Never raises on ordinary values; a secret value passed as `item` can (see the example). Returns `nil`
  before Auctionator Goblin's database is ready (its `ADDON_LOADED`), for an item with no records, and for an
  unusable argument. Check every return before you use it.
- Money is copper. `profitPerUnit` (and `GetProfitPerUnit`'s first return) and `profitPct` can be
  fractional and negative: round before display. Times are Unix seconds, as `time()` gives.
- `item` is an itemID (number), an item link or an item name. A name matches records by name;
  `GetMarketValue` needs an itemID or a link and returns `nil` for a bare name.
- `period` is `"1d"`, `"7d"`, `"30d"`, `"90d"` or `"all"`. Anything else, a number of days included,
  silently means `"all"`.
- Numbers are account-wide: every character the player has not ignored in Auctionator Goblin's settings,
  archived records included.
- Multiple returns are plain Lua returns: `local unit, when = api.GetLastSold(itemID)`.
- Treat every returned table as read-only; copy it before you change it. `GetPostHint`'s table is shared
  with Auctionator Goblin's own tooltip and Auction House panel.
- Each call goes through the player's records for that item. Call on a player action or a tooltip, never
  from `OnUpdate`; for many items at once (a bag scan), spread the calls or keep your own results until
  your next refresh.

## Calls

| Call | Returns |
|---|---|
| `GetVersion()` | `1` |
| `GetItemStats(item, period)` | table or `nil`: `soldQty`, `gross`, `cut`, `avgSell`, `minSell`, `maxSell`, `expired`, `cancelled`, `depositLost`, `saleRate`, `boughtQty`, `spent`, `avgBuy`, `lastSoldT`, `lastSoldUnit`, `lastBoughtT`, `lastBoughtUnit`, `cost`, `costSource`, `profitPerUnit`, `profitPct`, `sellChance`, `confidence`, `sellThrough`, `lostDepositRate`, `stopPosting`; each field `nil` when unknown |
| `GetSaleRate(item, period)` | units sold / (sold + expired), 0..1 (a cancel is no failure), or `nil` |
| `GetLastSold(item)` | `unitPrice, time`, or `nil` |
| `GetLastBought(item)` | `unitPrice, time`, or `nil` |
| `GetCostBasis(item)` | `copperPerUnit, source` (`"override"`, `"purchases"`, `"crafted"`), or `nil` |
| `GetProfitPerUnit(item, period)` | `copper, percentOfCost` (average sell - AH cut - cost basis), or `nil` without a cost or sales |
| `GetPostHint(item)` | `{ price, low, high, n, hours, posted, atOrBelow, above, chance, horizon, confidence }` from the last 90 days of the player's own sales and postings, or `nil` without sales |
| `GetMarketValue(item)` | `copper, { source, days, volatility, volume }` (14-day median of daily closes at the player's faction AH), or `nil` without a price |
| `GetTotals(period)` | `{ gross, cut, depositPaid, depositLost, cancelFees, spent, net, soldQty, saleRate }` for the account |

docs/api.md has what each field means.

## Example: one tooltip line

```lua
local function LedgerAPI()
  local ledger = AGB or FAL or AHLedger -- FAL, AHLedger: a Ledger from before the rename (AGB-709) -- rename-agb: keep
  local api = ledger and ledger.API and ledger.API.v1
  if api and api.GetVersion and api.GetVersion() >= 1 then return api end
end

local function Money(copper)
  local n = math.floor(math.abs(copper) + 0.5)
  local text = GetCoinTextureString and GetCoinTextureString(n)
    or string.format("%dg %ds %dc", math.floor(n / 10000), math.floor(n / 100) % 100, n % 100)
  return copper < 0 and ("-" .. text) or text
end

-- The API reads a link before its own error guard, and a secret value (combat, restricted states) can raise
-- there, so a secret item never reaches it.
local function AddLedgerLine(tip, item)
  local api = LedgerAPI()
  if not (api and item) or (issecretvalue and issecretvalue(item)) then return end
  local s = api.GetItemStats(item, "30d")
  if not (s and s.avgSell) then return end
  local text = "Sold for " .. Money(s.avgSell) .. " (30 days)"
  if s.profitPerUnit then text = text .. ", profit " .. Money(s.profitPerUnit) end
  tip:AddLine(text, 1, 0.82, 0)
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall then
  TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
    AddLedgerLine(tip, data and data.id)
  end)
else
  GameTooltip:HookScript("OnTooltipSetItem", function(tip)
    local _, link = tip:GetItem()
    AddLedgerLine(tip, link)
  end)
end
```

Auctionator Goblin draws its own tooltip block (last sold, sale rate, post hint, verdict). Add what your addon
knows that the block does not show, not a second copy of it.

## Testing

- In game: `/dump AGB.API.v1.GetItemStats(2589, "30d")` (2589 is Linen Cloth).
- Offline: stub the global three ways: no `AGB` (and no `FAL` or `AHLedger`, AGB-709) at all, every call returning `nil`, and calls <!-- rename-agb: keep -->
  returning values. The `nil` stub: `AGB = { API = { v1 = { GetVersion = function() return 1 end, GetItemStats = function() return nil end } } }`.
- `GetVersion()` stays `1` while v1 only grows; a breaking change would arrive as `AGB.API.v2` next
  to it.

## Common mistakes

| Mistake | Instead |
|---|---|
| A global named after the folder (`AuctionatorGoblin`) | `AGB.API.v1` |
| `FAL.API.v1` or `AHLedger.API.v1` alone (AGB-709) | `AGB or FAL or AHLedger`: `FAL` and `AHLedger` are gone from the rename release on, `AGB` is missing before it <!-- rename-agb: keep --> |
| Days as a number (`30`) or a start time as the period | `"30d"`; anything else means all time |
| `avgSellPrice`, `profit`, `lastSold` as field names | the names in the table above |
| Reading `AGB_DB` or other `AGB` tables | only `AGB.API.v1`; the rest changes without notice |
| Using a return without a `nil` check | every call returns `nil` when it does not know |
| `GetMarketValue("Linen Cloth")` | pass the itemID or a link |
| Calling from `OnUpdate` or for every bag slot every frame | call on demand, keep your own results |

## Missing something?

A call or field you need that v1 does not have: open an issue on
[GitHub](https://github.com/ttik3r/AuctionatorGoblin/issues) naming it and what your addon does
with it. Never reach into the internals instead, and never drive Auctionator Goblin's Sniper, posting or mail
code from your addon.

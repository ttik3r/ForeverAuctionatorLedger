# Research (2026-11-28)

## Target
WoW: Forever (build 1.60.1, Interface `16001`, launched 2026-11-04). Runs on the Midnight client: uses the modern `C_AuctionHouse` API, not the legacy pre-8.3 AH. Evidence: Journalator's `IsForever` branch hooks `C_AuctionHouse.PostItem/PostCommodity`; Goldbook requires the modern AH.

## Auctionator plugin surface
- Prices: `Auctionator.API.v1.GetAuctionPriceByItemID/ItemLink(callerID, ...)`, `GetVendorPriceBy...`, `GetAuctionAgeBy...`. Wrap calls in `pcall`.
- Search and lists: `MultiSearch`, `MultiSearchExact`, `CreateShoppingList(callerID, name, searchStrings)`, `ConvertToSearchString(callerID, {searchString, isExact, maxPrice, ...})`.
- AH tab: `Auctionator.Tabs.Register({...})` (used by Collectionator, PointBlankSniper). Internal, not stable API.
- EventBus (internal): `Auctionator.AH.Events.ItemSearchResultsReady`, `CommoditySearchResultsReady`, `Auctionator.Selling.Events.AuctionCreated`.
- Saved variables (read-only, via one adapter): `AUCTIONATOR_PRICE_DATABASE`, `AUCTIONATOR_POSTING_HISTORY`, `AUCTIONATOR_SHOPPING_LISTS`.
- Auctionator is All Rights Reserved: depend on it, never copy its code.

## Ledger data sources
- Postings: `hooksecurefunc(C_AuctionHouse, "PostItem"/"PostCommodity")`, deposit via `C_AuctionHouse.CalculateItemDeposit/CalculateCommodityDeposit`.
- Sales and purchases: `GetInboxInvoiceInfo` (bid, buyout, deposit, consignment = AH cut). Store the real cut; faction 5%, neutral 15% reported.
- Expired and cancelled: localised mail subjects; no deposit in the mail, so match back to the stored posting.
- Data arrives only when mail is opened. Mass-open addons can bypass `CLOSE_INBOX_ITEM`.

## Confirmed in game (2026-11-28, build 1.60.1.71139)
- `WOW_PROJECT_ID` 18, toc 16001.
- Present: `C_AuctionHouse.PostItem`, `PostCommodity`, `CancelAuction`, `CalculateItemDeposit`, `CalculateCommodityDeposit`, `ReplicateItems`, `GetNumReplicateItems`; `GetInboxInvoiceInfo`.
- Absent: legacy `QueryAuctionItems`, `GetAuctionItemInfo`.
- `Auctionator.API.v1` (full list):
  - Prices: `GetAuctionPriceByItemID/ItemLink`, `GetAuctionAgeByItemID/ItemLink`, `IsAuctionDataExactByItemID/ItemLink`, `GetVendorPriceByItemID/ItemLink`, `GetDisenchantPriceByItemID/ItemLink`, `RegisterForDBUpdate`.
  - Search: `MultiSearch`, `MultiSearchExact`, `MultiSearchAdvanced`.
  - Shopping lists: `CreateShoppingList`, `GetShoppingListItems`, `AlterShoppingListItem`, `DeleteShoppingListItem`, `ConvertToSearchString`, `ConvertFromSearchString`, `ShoppingListAPITests`.

## Unverified on Forever (check in game)
- Cancel forfeits deposit?
- Which items are commodities.
- `GetInboxInvoiceInfo` return values.
- AH durations (12/24/48h?). Minimum deposit cut to 1 copper on 2026-11-17.

## Competitors on Forever
| Addon | Overlap |
|---|---|
| Journalator (MIT, has API) | Raw ledger, no P/L or cost basis |
| Goblinomics | Ledger + lost deposits + craft cost basis |
| Goldbook | Own scan, deals, per-item P/L, desktop app |
| AuctionatorAlmanac (GitHub) | Price history, movers, own sales per item |
| PointBlankSniper | Sniping inside Auctionator |
| TSM | Everything, paywalled |
| Mastercraft | Crafting/gold advice; Forever only, own scan, no API or license, site suspended |

Gap: realised per-item P/L with cut, deposit and failure losses folded in, fed back into deal finding and restock shopping lists.

## Reference source
Journalator, Collectionator, PointBlankSniper, LibAHTab (all MIT, github.com/TheMouseNest), AuctionatorAlmanac, ProfitSort.

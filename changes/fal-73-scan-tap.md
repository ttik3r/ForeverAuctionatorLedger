---
section: changed
---
- **Sell speed reads full scans' listings (FAL-73).** When Auctionator's full
  (replicate) scan or another addon's full scan loads every listing, the sell
  speed reads it too.
  - The Ledger never starts a scan itself.
  - Listings close to their end are not counted as sold when they vanish.
  - Each scan keeps the listing count and the units by time left per item.

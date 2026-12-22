---
section: changed
---
- **Sell speed reads each full scan's listings (FAL-73).** When Auctionator's
  full (replicate) scan or another addon's full scan loads every listing, the
  sell speed reads it too. Nothing changes until such a scan runs: Auctionator's
  replicate scan is off by default, and its usual scan stores no listings.
  - The Ledger never starts a scan itself.
  - Each full scan keeps the listing count and the units by time left per item.
  - Listings close to their end are not counted as sold when they vanish.

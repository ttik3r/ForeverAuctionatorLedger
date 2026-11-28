# AH Ledger

WoW: Forever addon that plugs into Auctionator to track auction house sales, AH cut, deposits, cancels and expiries, purchases, and real profit or loss per item, plus deal finding and money-making helpers. Auctionator stays the price source.

Tasks: Kaneo project `AHL` (board.ryuzec.dev).

## Design rules

- UI follows the Classic WoW look and Auctionator's UI: reuse Blizzard and Auctionator frame styles, two entry points showing the same views: a tab in Auctionator's AH window, and a standalone window opened from the minimap button (usable away from the AH).
- Auctionator is the only price source. This addon never scans the AH for prices.

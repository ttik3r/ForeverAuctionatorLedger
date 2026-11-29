# Forever Auctionator Ledger

WoW: Forever addon that plugs into Auctionator to track auction house sales, AH cut, deposits, cancels and expiries, purchases, and real profit or loss per item, plus deal finding and money-making helpers. Auctionator stays the price source.

Tasks: Kaneo project `AHL` (board.ryuzec.dev).

## Design rules

- UI follows the Classic WoW look and Auctionator's UI: reuse Blizzard and Auctionator frame styles, two entry points showing the same views: a tab in Auctionator's AH window, and a standalone window opened from the minimap button (usable away from the AH).
- Auctionator is the only price source. This addon never scans the AH for prices.

## Install / commands

Phase 1 (recorder + saved data, no windows yet).

- Copy the `ForeverAuctionatorLedger/` folder to the AddOns folder of the WoW: Forever client (`Interface/AddOns/`). Auctionator must be installed.
- Data lands in `AHLEDGER_DB` (account-wide SavedVariables). Mail is recorded when the inbox updates, so open your mailbox after posting or selling.
- `/ahl dump [n]` prints the last n records (default 10).
- `/ahl stats` prints record counts, gross sales, AH cut, deposits lost and purchases spent.
- `/ahl reset confirm` erases all records.
- Offline tests: `lua5.1 tests/run.lua` from the repo root.

## License

GPL-3.0, see [LICENSE](LICENSE). Auctionator is a separate addon by its own authors and is not included.

# Forever Auctionator Ledger

WoW: Forever addon that plugs into Auctionator to track auction house sales, AH cut, deposits, cancels and expiries, purchases, and real profit or loss per item, plus deal finding and money-making helpers. Auctionator stays the price source.

Tasks: Kaneo project `AHL` (board.ryuzec.dev).

## Design rules

- UI follows the Classic WoW look and Auctionator's UI: reuse Blizzard and Auctionator frame styles, two entry points: a narrow side panel docked to the AH window (today's net, open postings, recent activity) and the full standalone window opened from the minimap button or the panel (usable away from the AH).
- Auctionator is the only price source. This addon never scans the AH for prices.

## Install / commands

Phase 1 (recorder + saved data, no windows yet).

- Copy the `ForeverAuctionatorLedger/` folder to the AddOns folder of the WoW: Forever client (`Interface/AddOns/`). Auctionator must be installed.
- Data lands in `AHLEDGER_DB` (account-wide SavedVariables). Mail is recorded when the inbox updates, so open your mailbox after posting or selling.
- Gold you mail or trade between your own characters shows as a Transfer in Activity > Other and is left out of Stats gold totals. Settings > General has "Include transfers between my characters in gold totals".
- `/ahl dump [n]` prints the last n records (default 10).
- `/ahl stats` prints record counts, gross sales, AH cut, deposits lost and purchases spent.
- `/ahl reset confirm` erases all records.
- Offline tests: `lua5.1 tests/run.lua` from the repo root.

## Release build

`scripts/package.sh [--version X.Y.Z] [--skip-tests] [--allow-dirty]` builds `dist/ForeverAuctionatorLedger-vX.Y.Z-forever.zip` from `git HEAD` (uncommitted files never ship). The version comes from `## Version:` in the .toc, or `--version` if the .toc has none.

- Runs `tests/run.lua` and `tests/ui_smoke.lua` first (`--skip-tests` bypasses).
- Refuses a dirty working tree unless `--allow-dirty`.
- The zip holds one `ForeverAuctionatorLedger/` folder: the addon folder plus LICENSE and README. Tests, docs, playground, sandbox, scripts, AHLedgerProbe and dotfiles stay out.
- Verifies that every .toc entry is in the zip and that `luac5.1 -p` passes on every .lua.

Manual GitHub release (not run by the script):

```
gh release create vX.Y.Z dist/ForeverAuctionatorLedger-vX.Y.Z-forever.zip --title vX.Y.Z --notes "..."
```

## License

GPL-3.0, see [LICENSE](LICENSE). Auctionator is a separate addon by its own authors and is not included.

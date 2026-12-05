# Forever Auctionator Ledger

WoW: Forever addon that plugs into Auctionator to track auction house sales, AH cut, deposits, cancels and expiries, purchases, and real profit or loss per item, plus deal finding and money-making helpers. Auctionator stays the price source.

Tasks: Kaneo project `AHL` (board.ryuzec.dev).

## Design rules

- UI follows the Classic WoW look and Auctionator's UI: reuse Blizzard and Auctionator frame styles, two entry points: a narrow side panel docked to the AH window (today's net, open postings, recent activity, a post price hint for the item you are selling, and an Undercut tab listing your auctions against the lowest price with time left) and the full standalone window opened from the minimap button or the panel (usable away from the AH).
- Auctionator is the only price source. This addon never scans the AH for prices.

## Install / commands

Phase 1 (recorder + saved data, no windows yet).

- Copy the `ForeverAuctionatorLedger/` folder to the AddOns folder of the WoW: Forever client (`Interface/AddOns/`). Auctionator must be installed.
- Data lands in `AHLEDGER_DB` (account-wide SavedVariables). Mail is recorded when the inbox updates, so open your mailbox after posting or selling. Mass openers (Postal-style addons) are covered. If one takes a sale or purchase mail before its invoice loaded, the row is estimated from the mail subject and money and marked "(estimated)" in Activity; it is corrected when the invoice can be read.
- Gold you mail or trade between your own characters shows as a Transfer in Activity > Other and is left out of Stats gold totals. Settings > General has "Include transfers between my characters in gold totals".
- Loot, play sessions, crafts and your own auctions are recorded in the background (all unverified on Forever; anything the client does not provide is skipped). Activity > Other > Sessions lists the last 10 play sessions with zones, time, looted gold, item value at market, repairs and gold per hour. Talent respecs show as Respecs and riding lessons as "Riding" in Activity > Other. The addon asks for /played once per session, silently.
- Each posting and sale is tagged with the auction house it went through (your faction AH at 5% or Blackwater at 15%). Filters > Auction house splits the Ledger by it once you have used Blackwater; older records are tagged from their cut, and records with no evidence show only under All. The Sniper profit estimate uses the cut of the AH that is open.
- Sniper: the Recommended view lists deals from Auctionator's prices for every item, with no list to keep: seen today at or below your buy share of the usual price (70% by default), at least 5 listed per day, at least 1g profit per unit after the AH cut, and fewer than 20 held across your characters (Settings > Goblinomics > Recommended). Items you have flipped well rank higher. My list holds the items you add yourself. Click Scan (one search per click): it searches My list first, then the top 50 recommendations, and the results are ranked by profit after the AH cut times your chance to sell, within a budget (Settings > Goblinomics > Sniper), with a confidence badge. The buy list never takes you over the stock cap. Buying takes two presses so the listing is checked again first: Buy, then Confirm. In the key bindings (Game Menu > Options > Key Bindings > AddOns) set "Sniper: scan the next item" and "Sniper: buy next (press again to confirm)"; with the mouse over the results, wheel up buys or confirms the top listing and wheel down skips it. My list items whose Auctionator price is older than 3 days are skipped (changeable). The game allows one purchase per key press, click or wheel tick, so there is no auto-buy and no unattended scan.
- Cost basis falls back to your recorded crafts: the average reagent cost (at Auctionator's price today) of the crafts you made of the item, after a manual cost and your purchases and before Mastercraft.
- Sell chance (tooltip, sell verdict, AH panel, price advice, Sniper, Results, Stats > By item, item view) is one number everywhere: the chance a listed unit sells within 24 hours (shown as "in 24h"; the AH panel's price points use the auction length you pick), from the hours you listed it in the last 30 days, imported Journalator history included (a cancel is not a failure). The sell verdict and price points charge the deposit for that same length. "low confidence" means under 3 sales or 2 hours listed, "stale" means nothing posted or sold for over 3 days. Sell-thru (sold ÷ (sold + expired)) and Dep. lost show the share of units that sold and of deposits lost; a red "!" and "Stop posting" mean the deposits lost exceed the profit, or fewer than 25% sold over at least 5 closed units (the tooltip, Stats > By item, the Plan and Results all use the last 30 days).
- Activity: Ctrl-click rows to select them (Shift-click extends from the last one); the footer shows the selection's in, out and net, and Esc or Clear drops it.
- Add entry (Activity toolbar, or `/ahl add sale|purchase|other <item or text> <qty> <gold>`) records a sale, purchase or other gold by hand, tagged "(manual)". Right-click a row to correct its quantity or amount (the row shows "(edited)" and the tooltip the original) or to delete a manual entry.
- Settings > Integrations > Undo last import asks for confirmation and says which import and how many records it removes.
- Item tooltip verdict (Settings > Tooltips, Shift by default): AH, VENDOR or DISENCHANT on the right of the "Ledger" header line, or (Sell verdict: On its own line) "AH +12s over vendor" or "Vendor it (AH -3s after cut and deposit risk)", from the market value after the AH cut and the expected deposit loss against the vendor price.
- Flips: a sale of units you bought on the AH earlier (oldest purchase first, any of your characters) shows as "Flip +12g · 2d" in Activity (Goblinomics only: Ledger mode has no Flip column, chip or tooltip line); the Flips chip filters to them, Stats > Flips totals profit, win rate, ROI and hold time and lists unsold bought units with unrealised profit, and the item tooltip has a Flips line. Settings > General can limit matching to the same character.
- Crafts: Stats > Crafts shows, per item you crafted, units made, sold since the first craft and still held (all characters, including open auctions), the realised profit at the reagent cost, and profit per craft hour (crafts less than 10 minutes apart count as one session).
- Results: Stats > Results puts your own numbers first: items to stop posting ranked by gold lost, each with a suggestion (vendor it, post longer, price lower or stop) and why; your best earners by item, item class and gold per hour at the AH (AH time is recorded from this version on, so the rate says "since <date>" while the history is short); the drains (deposits lost, cancel fees, stock held over 14 days at cost and at market); and the top 3 changes for the week. The Desk shows the top change in its fifth tile; click it to open Results.
- Blackwater: Stats > Blackwater shows profit per auction house (home faction, Blackwater, unknown), the median Blackwater price premium and the best items to buy on Blackwater and sell at home (and the reverse) after each AH's cut, from prices recorded at both. Scan at a Blackwater auctioneer to fill it; click an item to open it.
- Phases: Stats > Phases lists the date markers (built in: the 9 Dec raid unlock; yours with `/ahl phase add YYYY-MM-DD label`, `/ahl phase del id`), compares each watched item's median close and volume in the 7 days before and after the chosen marker (needs 3 recorded days on each side), and tracks a fire-resistance raid prep list: target, owned across your characters, gap and the cost to fill it at the market price. "Create shopping list" (or `/ahl phase list`) sends the gaps to Auctionator; `/ahl phase target itemID qty` sets a target and `/ahl phase watch` pins the items to the Market watchlist. Markers also show as dashed vertical lines on the Market price chart.
- Buyers and durations: Stats > Buyers lists your top buyers (from your sales) and top sellers (from your purchases) with count, units, gold and share; your own characters and blank names are left out. Stats > Durations shows sold, expired, cancelled and lost units and the sell-through for 2, 8 and 24 hour postings, overall and for your top items.
- The Ledger page opens first: a search box (Enter opens Market on the best match), Today, This week, the selected range and On the AH, a one-line profit waterfall (gross - cut - deposits - bought = net; click it for Stats > Money) and your ten newest events. "Details" adds Change this week, the profit curve (green when the range ended up, red when it ended down), net worth, what happened since your last login, the gold goal and your top 3 winners and losers; the page then scrolls. `/ahl desk` still opens it.
- Gold goal: `/ahl goal <gold|clear>` (for example `/ahl goal 500000` or `12g 5s`) or Settings > General > "Set gold goal...". The Ledger page (Details) shows a progress bar against your account gold and an ETA from your average daily AH net of the last 14 days ("—" when that is 0 or less).
- `/ahl dump [n]` prints the last n records (default 10).
- Price check in chat (off by default; Settings > Alerts or `/ahl pc on|off`): a whisper, party, raid or guild message `!pc [Item link]` or `!pc Item name` gets the home AH minimum from Auctionator's price history, or "no price data". Whispers, party and raid are answered by default, guild is not. At most one reply per sender every 10 s and six replies a minute in all; your own messages are ignored.
- Profession cooldowns: the Ledger Details "Cooldowns" panel lists each profession cooldown per character with the time left (or "ready"), and `/ahl cd` prints them. One line at login names what is ready; Settings > Alerts turns it off.
- `/ahl stats` prints record counts, gross sales, AH cut, deposits lost and purchases spent.
- `/ahl log` prints the debug log: skipped secret values, missing Blizzard text globals, forbidden actions.
- `/ahl reset confirm` erases all saved ledger data. The safety copy can restore records and settings, but not price history, inventory, gold or recipes.
- Saved data lives in `WTF/Account/<ACCOUNT>/SavedVariables/ForeverAuctionatorLedger.lua` inside the client folder (written at logout or `/reload`). It holds `AHLEDGER_DB` (the ledger), `AHLEDGER_META` (record counts of the last save) and `AHLEDGER_BAK` (backups). Copy that file to back up everything.
- Blank-load guard: if the client loads an empty ledger while `AHLEDGER_META` says records were saved, the addon restores the previous-session backup and prints a red warning in chat. With no backup it warns and keeps the old record counts.
- Export and import: `/ahl export` shows your records and settings as one copyable text string (not the price candles). `/ahl import string` opens a box to paste one: it checks the version and checksum, keeps a safety copy first (`/ahl restore safety` undoes it), then Merge adds the records you do not have, or Replace swaps everything. Settings > Data has the same buttons and a "Measure saved data size" readout (`/ahl size`) that estimates the SavedVariables size per part.
- `AHLEDGER_BAK` holds up to two copies: the last changed state loaded at login and a safety copy made before a reset, erase, import, restore or schema upgrade. The upgrade copy is removed after the next clean login. Backups include records, settings and the import log, not price candles, inventory, gold or recipes.
- Price candles older than the day limit (Settings > Recorder, 365) roll up into weekly candles kept for the week limit (156 weeks); the Market chart shows them for long ranges.
- `/ahl restore [previous|safety]` describes that copy; add `confirm` to replace all records and settings with it. Price history, inventory and gold are kept.
- Reporting a bug: run `/ahl bug`. A dialog opens with a plain-text report (addon and game version, locale, Auctionator, Goblinomics, skin, text size, open page, record counts, the last debug and error lines). Nothing is sent. Select all, copy it, and paste it into a GitHub issue. Names, realms and gold amounts are left out, but review it before posting.
- Offline tests: `scripts/test.sh` from the repo root runs every `tests/*.lua` file under Lua 5.1 (`LUA=luajit scripts/test.sh` works too).

## Contributing

Pull requests go to `next`; `main` holds releases only. Branches, checks, changelog fragments and review: [CONTRIBUTING.md](CONTRIBUTING.md). Security reports: [SECURITY.md](SECURITY.md). Release notes: [CHANGELOG.md](CHANGELOG.md).

## Release build

`scripts/package.sh [--version X.Y.Z] [--skip-tests] [--allow-dirty]` builds `dist/ForeverAuctionatorLedger-vX.Y.Z-forever.zip` from `git HEAD` (uncommitted files never ship). The version comes from `## Version:` in the .toc, or `--version` if the .toc has none.

- Runs `tests/run.lua` and `tests/ui_smoke.lua` first (`--skip-tests` bypasses).
- Refuses a dirty working tree unless `--allow-dirty`.
- The zip holds one `ForeverAuctionatorLedger/` folder: the addon folder plus LICENSE and README. Tests, docs, playground, sandbox, scripts, AHLedgerProbe and dotfiles stay out.
- Verifies that every .toc entry is in the zip and that `luac5.1 -p` passes on every .lua.

Release steps (release branch, in-game test, changelog, tag, GitHub release): [docs/RELEASING.md](docs/RELEASING.md).

## License

GPL-3.0, see [LICENSE](LICENSE). Auctionator is a separate addon by its own authors and is not included.

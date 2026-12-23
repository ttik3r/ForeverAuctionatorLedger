# AH Ledger playground

Runs the addon's real Lua files in a browser against a WoW UI mock, so UI changes can be tried without the game.

```
python3 playground/serve.py 8000   # from the repo root; local only. python3 -m http.server drops files (a queue of 5)
open http://localhost:8000/playground/
```

- `wow/` plain-Lua WoW UI mock (frames, anchors, templates, input, draw list); runs under Lua 5.1 and 5.4. Loads the `.toc` at run time.
- `data/dummy.lua` synthetic items, 90 days of prices, a mock Auctionator and a generated `AHLEDGER_DB` (seeded).
- `data/world.lua` fills the rest of that database so every tab has something to show in both modes: five characters (Aldric is the one logged in, with real bags), play sessions, loot and other gold, mail, trades, transfers, recipes, crafts, cooldowns, disenchants, Blackwater candles, Sniper list, tags, watch groups and a gold goal. It also mocks the bags (`C_Container`, `GetItemCount`). Deliberate bargains (`D.DIPS` in `dummy.lua`) feed the Sniper and the Plan. All of it is seeded; times hang off `PG.BASE`.
- `app.js` loads wasmoon 1.16.0 from jsDelivr, runs the Lua and paints the draw list on a canvas.
- Side panel: mode switch, Real Auctionator (see below), Reload Lua (re-fetches every file), Randomize data (new seed), Fire Auctionator scan, slash input, chat, Lua errors, missing-API warnings. Clicks on the canvas carry Shift, Ctrl (Cmd on a Mac) and Alt.
- Headless check: `lua5.1 tests/ui_smoke.lua` from the repo root. It ends with the layout sweep: default and minimum window size, normal and largest text, every skin (Stone, Classic, Terminal, EllesmereUI); any finding fails it (`tests/layout_known.lua` is empty; a listed finding that is gone fails it too).
- Release test: `scripts/release-test.sh` before a release, never on a pull request (it takes a while). A simulated player (`tests/release/`) clicks every control on every screen of the mock, plays at random, walks scripted journeys for the release's changes and opens this page in every skin through `playwright-cli`; see `skills/fal-release-test/SKILL.md`.
- Art: `python3 playground/fetch_art.py` (repo root, about 0.8 MB) downloads the item and spell icons, the tiled rock, marble and dialog backgrounds, the auctioneer coin stack on the nav's Shopping list button, the AH panel's side tab frame, and converts the addon's `Media/Cog.tga` into `art/` (git-ignored: the images are Blizzard's). Item icons are cropped by `SetTexCoord`; `data/icons.lua` names the real icon of each fake item. Anything not downloaded keeps a drawn stand-in (`texStyle` in `wow/render.lua`, `drawItemIcon` and `drawSlate` in `app.js`); other textures (borders, buttons, checkmarks) are always stand-ins. `Media/Goblinomics.tga` is drawn from the committed `playground/media/goblinomics.png` (the `IMAGES` table in `app.js`).
- `?skin=blizzard` picks a skin (stone, blizzard = Classic, terminal).
- `?locale=zhCN` runs the add-on in another client language (esES, ruRU, zhCN, zhTW; default enUS).
- `?alts=24` adds characters up to that count (more than 5; surnamed and bare names), each with gold, worth, bags, professions and a share of the other alts' records, to see every character list with many alts. Headless: `FAL_ALTS=24 lua5.1 scripts/real_smoke.lua --layout-only`.
- Screenshots go in `screenshots/` (git-ignored).

## Real Auctionator (optional)

Runs your installed Auctionator next to the ledger instead of the mock Auctionator, so the AH helper can be tried against it: row clicks search in Auctionator's Shopping tab, Shift-click and the list buttons write real Auctionator shopping lists, bag clicks in its Selling tab feed the post hint, and Fire Auctionator scan runs a scan through its database.

```
scripts/link-addons.sh                                       # links playground/addons/Auctionator to your WoW install
open http://localhost:8000/playground/?addons=Auctionator    # or tick Real Auctionator; works with ?data=real too
lua5.1 scripts/addons_smoke.lua                              # headless check
```

- `scripts/link-addons.sh [name...]` (default `Auctionator`) links each add-on from `FAL_WOW_ADDONS` (default `/Applications/World of Warcraft/_forever_/Interface/AddOns`) into `playground/addons/`. The folder is git-ignored: Auctionator is third-party code, read from your install, never copied into the repo.
- `?addons=A,B` loads each add-on from its `.toc` before the ledger, as Forever does: files tagged `[AllowLoadGameType ...]`/`[ExcludeLoadGameType ...]` load for `mainline` and `camelot`, XML `Script` and `Include` files are followed, each add-on gets its own namespace and `ADDON_LOADED`. An add-on that is not linked is reported in the chat and left out.
- With it, `wow/framexml.lua`, `wow/blizzui.lua` and `wow/auctionhouse.lua` load too: the Blizzard FrameXML pieces Auctionator uses (mixins, ScrollBox, menus, money and input templates, `C_EncodingUtil` CBOR) and a Blizzard-like Auction House frame (Buy, Sell, Auctions tabs as simple look-alikes) over a `C_AuctionHouse` mock fed by the generated items. Plain mock mode does not load them.
- Data: generated prices become Auctionator's saved price database (`AUCTIONATOR_PRICE_DATABASE`); with `?data=real` Auctionator reads the save's own `AUCTIONATOR_*` variables.
- Limits: auction results are synthetic (0.3 s replies, three seeded owned auctions), durations are fixed at 24 h, animations do not move, AH tab textures are blank. With real data most bag items have no item info, so Auctionator's Selling bag view stays mostly empty.
- `scripts/addons_smoke.lua` exits 0 with a note when Auctionator is not linked. Otherwise it boots with it and fails on any Lua or ledger error, then checks Auctionator's price API, its four AH tabs, the ledger panel's tabs, row click searches, Shift-click and list buttons, Selling bag clicks, a Bags tab click putting the item up for sale on the Selling tab, and a scan. It repeats under Lua 5.4 (`$LUA54`, `lua5.4`, or `lua` when that is 5.4; skipped otherwise) and on your saves when `$FAL_SAVES` or `playground/data/real` has them.

## Real data (optional)

Your own SavedVariables as the dummy data, for real volumes and a real item mix. Off by default: the playground, `tests/ui_smoke.lua` and CI keep using the generated data.

```
scripts/fetch-saves.sh                       # copy the saves from the test PC (read-only there) into <dest>/<date>/
open http://localhost:8000/playground/?data=real
lua5.1 scripts/real_smoke.lua                # headless pass over every page, with timings
```

- `scripts/fetch-saves.sh` copies `ForeverAuctionatorLedger.lua`, `Auctionator.lua`, `Journalator*.lua` and the probe save with `scp`, parse-checks them, keeps them in `<dest>/<date>/` (mode 600, `<dest>/latest` points at the newest) and links `playground/data/real` to `latest` when that does not exist yet. It refuses while the game is running (`FAL_FETCH_ANYWAY=1` overrides). `scripts/fetch-saves.sh --link` only re-points the link. Settings, from the environment or `.fal_local/pc.env` in the main checkout (git-ignored, shared by its worktrees; `scripts/deploy-pc.sh` reads the same file): `FAL_PC_HOST` and `FAL_PC_WOW` (required: the PC's ssh host and game folder), `FAL_PC_ACCOUNT` (default: the one account folder that has this add-on's save), `FAL_SAVES_DEST` (default `.fal_local/saves`).
- The saves are personal data (character names, realm, gold, account id). They stay out of git (`.fal_local/` and `playground/data/real` are git-ignored), and nothing taken from them goes into a commit, test, doc or PR text.
- `?data=real` loads the files from `playground/data/real/` as bytes (Auctionator's file holds binary strings) and `data/real.lua` turns them into what the game would give the add-on: `AHLEDGER_DB` as saved, the logged-in character, realm and house from the ledger's `lastChar`, `lastRealm` and house, the latest recorded gold, bags from the saved inventory, Auctionator's price database decoded (CBOR chunks) behind the mock Auctionator API, its shopping lists and vendor price cache. Without the folder the page says so and shows the generated data.
- Limits: item names, qualities and vendor prices come only from what the saves record (ledger records, Auctionator's vendor cache), so most priced ids show as a number, like an uncached item; there is no item class, level or subclass (Disenchant finds nothing); Randomize data is off; Fire Auctionator scan only re-runs the price callbacks, prices do not move; time starts ten minutes after the save was written.
- `scripts/real_smoke.lua [dir]` (default: `$FAL_SAVES`, else `playground/data/real`) boots the mock on the saves and opens every page, Stats and Settings section, Goldmaking tool, Activity view, Market selection and AH panel tab in both modes, hovers the controls for tooltips, then repeats the pages, Activity Other, item peek, craft detail and the mode round trip across the three skins at the default and the smallest window size, at normal and the largest text size a player can pick. It reports a Lua error, an addon error message, `nil`/`NaN`/`inf`/`table:` in drawn text or a tooltip, a control outside the window and two labelled controls drawn over each other, and prints timings for the cold refreshes to put next to `scripts/bench.lua`. The exit code means "your data broke something": it runs itself again with `--generated` and exits 1 only for problems the generated data does not show; the shared ones are listed as "also on generated data" (bugs of the UI itself). `--generated` alone runs the checks on the generated data and fails on every problem. It also scans every state for text over text, text over a control, truncated text and text covered by another frame (`tests/layout_scan.lua`, `tests/layout_sweep.lua`) and prints the findings by page and widget path, with no drawn text. On your saves that is a report; `--strict-layout` (or `REAL_SMOKE_STRICT_LAYOUT=1`) makes it fail. `--generated --layout-only` is the deterministic run `tests/ui_smoke.lua` starts: it compares the findings with `tests/layout_known.lua`, and `--update-known` rewrites that list. Not part of `scripts/test.sh`; without saves it says so and exits 0. The problem lines can contain text from your saves (a chat message, a tooltip): never paste them into an issue or a PR.

## Live data (optional)

Your saves against the auction house as it is now, to see whether the gold-making tools pick what the market shows. A developer tool, not part of `scripts/test.sh`: it needs your saves and the network.

```
scripts/fetch-live.sh                        # a snapshot of the live AH into playground/data/live
lua5.1 scripts/live_smoke.lua                # FAL's picks next to the market's, and where they disagree
lua5.1 scripts/raid_backtest.lua             # FAL's raid checklist against the prices around the 9 Dec unlock
lua5.1 scripts/calls_backtest.lua            # FAL's past calls, scored on what the market did next
```

- `scripts/fetch-live.sh` takes the snapshot into `$FAL_LIVE` (default `playground/data/live`, git-ignored) from [ahprice.com](https://ahprice.com/developers)'s documented API: every item's True Value and latest floor, and the top crafts (2 of its 10 free requests an hour). A run fetches into a staging folder and replaces the last snapshot only when complete. Market: `FAL_LIVE_RULESET` (default `pvp`), `FAL_LIVE_FACTION` (`alliance`), `FAL_LIVE_REGION` (`us`).
- `scripts/live_smoke.lua [dir] [--top N] [--item id,id]` boots real mode on the saves (as `scripts/real_smoke.lua`) with today as now: each item's latest floor becomes today's Auctionator scan, and the Sniper's searches find one listing at it (buying raises an error). The days since the saves' last scan stay empty, as after a player's own days without a scan. It makes no network requests. It prints Sniper picks, the Sniper's buy list, crafts known and unlearned, disenchant deals and vendor deals, each next to True Value, then the market's items under True Value and ahprice.com's top crafts with what FAL says about each, and a Findings list of where the two disagree. Exit 1 on a Lua error, 0 otherwise.
- `scripts/raid_backtest.lua [dir]` backtests the raid checklist (`WorldEventData.RAID.ITEMS`, `keep = N`) on the saves' Auctionator history of those items and the snapshot's floor and True Value: per item the base before the unlock, the stockpile week, raid week 1 (median and peak), week 2 and today, whether it followed stockpile, spike and fade (against the market's own move), whether keep = N paid after the 5% cut (resold at the week-1 peak or median, held to today, or kept for your own raiding), the hotfix days, and what `Phases.Compare` (Stats > Before & after) says for the same markers. No network, no buying; exits 1 on a Lua error, 2 without a snapshot or named saves.
- `scripts/calls_backtest.lua [dir] [--days N] [--later N] [--limit N] [--top N] [--tools sniper,crafts,de,vendor,plan] [--gold G] [--no-relax] [--item id,id]` rewinds the saves' Auctionator history to each of the last N scanned days (21), asks the Sniper picks, Crafts, Disenchant deals, Vendor deals and the Plan what they would have said that day, and scores each call on the floor over the next 3 scanned days (the item's median daily low): did a unit resell for more than it cost, did the floor reach the resale price FAL planned on, did it stay at the price paid (the dip was the new price). It also checks each call against today's True Value from the snapshot, asks the Sniper again with one rule off at a time to score what each rule leaves out, and prints a hit rate per tool, day and reason, the worst misses and, for each pattern of misses, the rule to fix. The replay is deterministic and restores the history it rewound. No network. Limits: prices are as of the day replayed, but the ledger's own records (sales, postings, stock) are the save's, so your own sell chances look ahead slightly; disenchant deals need item class and level, which the saves do not hold, so they give no rows offline.
- In a worktree, point it at the main checkout's data: `FAL_SAVES=../../playground/data/real FAL_LIVE=../../playground/data/live lua5.1 scripts/live_smoke.lua`.
- Limits: True Value is ahprice.com's estimate, not a sale; the snapshot has one floor per item, not its listings or units, so sales a day are FAL's own estimate from the saves.
- [skills/fal-goldmaking/SKILL.md](../skills/fal-goldmaking/SKILL.md) is the research loop: run it, check each finding, and turn the real ones into tasks and fixes.

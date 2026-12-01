# Research: what to build and capture next (2026-11-30)

Sources: five research passes (Forever economy, client API limits, user demand, CurseForge/Wago landscape, our own data model). Earlier work: [research.md](research.md), [research-tsm.md](research-tsm.md).

## Forever facts that shape the addon

- One world per region; rulesets Normal / PvP / RP / RP-PvP, no gold or items between them.
- Per ruleset: Alliance AH, Horde AH (5% cut) and cross-faction **Blackwater** (15% cut; auctioneers in Booty Bay, Gadgetzan, Everlook). Blackwater is 1–5% of volume; items sell ~45% higher there. ([wowfah fees](https://wowfah.com/reports/wow-forever-auction-house-fees-measured), [state of the AH](https://wowfah.com/reports/state-of-the-auction-house))
- Deposits: measured 5% / 20% / 60% of vendor value × qty on faction AHs, 25% / 100% / 300% on Blackwater, likely one tier per duration. Durations most likely 2/8/24h (see rival source below). Minimum deposit 1c since 17–18 Nov.
- wowfah sample of 9,865 postings: 59% sold, 24% expired, 17% cancelled.
- No WoW Token. Early gold exploit (Blackmaw Hold) → inflation worries.
- Roadmap: **9 Dec 2026** three level-60 raids (Barrow Deeps 10, Hyjal Summit 20, Onyxia 40 with fire resistance); Hardcore in winter; spring and summer 2027 updates incl. professions. ([timesaver.gg](https://timesaver.gg/blog/wow-forever-roadmap-after-launch))

## Client API (Interface 16001)

Midnight's secret values and chat lockdown hit combat and instances, not AH, mail, loot windows or trade skills. Guard chat parsing with `issecretvalue(text)`.

| Need | API | Status |
|---|---|---|
| Looted items + source | CHAT_MSG_LOOT, LOOT_READY, GetLootSlotInfo, GetLootSourceInfo (Creature / GameObject / Item GUID) | works per docs |
| Crafts | UNIT_SPELLCAST_SUCCEEDED (player not secret), C_TradeSkillUI.GetRecipeSchematic (reagents, output) | works per docs; old GetTradeSkillInfo likely absent |
| Destroy yields | cast + LOOT_OPENED with Item-GUID source | inferred |
| Purchase item id | ITEM_PURCHASED(itemID); commodity: Confirm/StartCommoditiesPurchase(itemID, qty); buyer mail: GetInboxItemLink(i, 1) | works |
| Own auctions | OWNED_AUCTIONS_UPDATED + GetOwnedAuctionInfo (status, timeLeftSeconds, bid/buyout) | works |
| Time played | TIME_PLAYED_MSG | works |
| Guild bank money | GetGuildBankMoney (only after the bank frame opens) | works |

Probe in game via AHLedgerProbe (AHL-2): every row above plus zone APIs, ERR_AUCTION_* system lines, buyer-mail item link, duration ↔ timeLeft mapping. Sources: [12.0.7 API changes](https://warcraft.wiki.gg/wiki/Patch_12.0.7/API_changes), [Secret Values](https://warcraft.wiki.gg/wiki/Secret_Values), [GetInboxInvoiceInfo](https://warcraft.wiki.gg/wiki/API_GetInboxInvoiceInfo).

## Competitors

About 45 gold/AH addons; ~10 Forever ones updated in the last week. TSM has no confirmed Forever build in the guides.

| Addon | DL | Angle |
|---|---|---|
| ForeverForge Auction | 116K | Replacement AH window, sniper, bulk-buy cap |
| ForeverGold | 63K | Closest rival: real-gold P/L per item, cost basis, ROI, sell-through, gold by source/zone; no AH scan |
| AHledger | 46K | Crowd-sourced prices via desktop app, watchlist alerts |
| auxForever | 45K | aux port, filter builder, price-rise safeguard |
| Forever Profiteer | 19.5K (1 Dec, v0.6.6) | Replacement AH window plus gold dashboard; desktop app with hourly Blizzard-API prices for every Forever AH, 14-day history, drop rates; flips/snipe with Trust score, bag selling, DE, leveling, gathering routes |
| Forever Ledger | 12K | Valuation, buy queue under spend cap, crafts ranked by gold/hour, account sync |
| Auction Flip, ForeverFlip | 9K, 1K | Budget-ranked buy list; live re-search before buy, Est./day, sell chance |
| Journalator | 763K | Raw ledger, CSV; Forever status unclear (open issues #128, #131) |

**Our edge:** plugin inside Auctionator (the default AH there); P/L that counts expired and cancelled deposits (nobody folds these into profit); our own OHLC history drives restock and sell-through; probed on 1.60.1; Journalator/TSM imports.

### From rival source code

Read from the MIT/MPL repos (ideas only, no code copied): [Forever Ledger](https://github.com/ivellos/forever-ledger), [ForeverFlip](https://github.com/Danissemo/ForeverFlip) (`docs/saved-data.md`), [Goblinomics](https://github.com/xLN1995/goblinomics).

- **Durations are 2 / 8 / 24 h** (Forever Ledger owner test; duration index 1/2/3). Deposit = floor(5% of vendor price per 2 h; 25% at a neutral house) × 1 / 4 / 12. Matches wowfah's 5/20/60 and 25/100/300 tiers. Still confirm in game.
- **Neutral (Blackwater) detection** by `C_Map.GetBestMapForUnit` id 1434 Booty Bay, 1446 Gadgetzan, 1452 Everlook, with subzone-name fallback. 15% cut rounded down once on the whole sale.
- **Learned tables** (ForeverFlip): cut ratio per house learned from invoices (>10% means neutral) and deposit per item × duration learned from real posts, instead of formulas.
- **Midnight restrictions**: Goblinomics buffers events while `ADDON_RESTRICTION_STATE_CHANGED` says restricted (bosses, M+), stores secret values as a marker, and reconciles money and bags on leave. Forever Ledger hit "string conversion on a secret string value" in tooltips, trainers, links and chat filters. We guard only `UI/Tooltip.lua`; `Recorder/System.lua`, `Recorder/OtherGold.lua` and `Ledger/Other.lua` parse chat text unguarded.
- **Mail dedupe**: ForeverFlip compares mail as a multiset signature (sender, subject, link, kind, item, bid, count, deposit, cut) so identical letters stay distinct, and books each auctionID once.
- **Sell speed from scans**: a listing gone between two full scans with the least time left counts as sold (time-left bands rule out expiries). Feeds a market sale rate without owning the item.
- UX: row multi-select with total, sessions recorded per login and per day automatically, Booty Bay vs home-faction compare, "vendor it" when the deposit beats the profit, one-click import undo, savings goal with ETA, wealth heatmap calendar.

### What players say (Reddit, Oct–Nov 2026)

Read through the Arctic Shift archive API (reddit.com blocks bots). r/woweconomy and r/wowforever (bans AI-written posts). Links: `https://reddit.com/comments/<id>`.

- The ask is "what I paid, what I sold, gold over time, profession costs"; Auctionator is "too basic", Journalator is the usual pick for Beancounter-style tracking (`1xxmz28`, `1y4ui0h`).
- Lost deposits and sell-through are the headline pain: a flipper's 5-day report shows 31% sell-through and 132g lost on expired deposits (`1y259zc`).
- The main flip is **buy on Blackwater, sell on the home faction** (Blackwater liquidity is worse, so not the reverse) (`1y4tom2`). Neutral listings get sniped in under a second (`1xzcxah`).
- Wanted: a nudge when held stock passes break-even, P/L per craft, history filtered by item (`1xiy282`, `1xhilw6`).
- Gold per hour comes up as a question; nobody points to a tracker (`1y0cmno`).
- Distrust of the TSM desktop app (malware warning thread `1xlakyw`) and loud "vibe-coded" backlash against new addons: provenance and an honest author page matter.
- More competitors named: Blackthorne's suite, Gold Matters, Goldsmith, Goldstep, AuctionMaster, blackwater.exchange (hourly prices incl. Blackwater).

### Forever Profiteer (0.6.6, 1 Dec 2026)

Read from the [CurseForge page](https://www.curseforge.com/wow/addons/forever-profiteer) only (no addon or app source; All Rights Reserved, Forever only, 19.5K downloads, up from 14K). Not a plugin: it replaces the AH window, so it does not compete for Auctionator's slot. Its best data (hourly prices for every AH in US/EU/KR/TW, 14-day history, sales per day, per-suffix prices, community drop rates) comes from a closed desktop app that also uploads anonymous loot and gathering data. The addon alone works from the user's own scans and sends nothing.

Covered by us (parity or better): cross-character gold chart and income/spending by source with CSV export and TSM history import; per-AH Blackwater view; undercut and expiring list; cross-alt tooltip counts; destroy value in tooltip; crafting profit; sell-rate and restock.

Where we lead: its dashboard shows income and spending by source, top items and a ledger, but its page says nothing about cost basis, deposits lost to expiries and cancels, AH cut per item, or linking a purchase to a later sale. Treat as unconfirmed.

Gaps, logged on Kaneo (2026-12-01):

| Profiteer feature | Ours | Task |
|---|---|---|
| Trust score on flips/snipes (bait, falling price, flood, rare seller) | Sniper ranks by margin only | AHL-61 |
| Buy-best-flip key, listing re-check before buy | one Scan click, no re-check, no keybinds | AHL-62 |
| My Bags: post / vendor / disenchant verdict with deposits | tooltip verdict not built (#7) | AHL-63 |
| AH Disenchants list | tooltip estimate only | AHL-64 |
| Level Up: leveling plan from live prices | none | AHL-65 |
| Craft stocks, recipe reagents to shopping list | Restock for items only | AHL-66 |
| Convert first, Craft deals (craft and sell to vendor) | none | AHL-67 |
| Cooldowns (transmutes, Mooncloth, Salt Shaker) with login reminder | none | AHL-68 |
| Mail-with-items expiry warning | none | AHL-69 |
| `!pc [item]` chat price check | none | AHL-70 |
| Mobs by gold per kill, gathering gold per hour by zone/node | capture only (AHL-55) | AHL-71 |
| Per-suffix gear prices ("of the Monkey") | Auctionator may fall back to the cheapest suffix | AHL-72 |

Not matching, by decision: its own AH window, gathering routes and minimap guidance, shared community drop rates and hourly server prices (these need a server or app; see Not building), controller support, Simple view, vendor-sell and mail automation.

### Auctionator API we don't use yet

From Auctionator source (changelog 357, `Source/API/v1/`); every call takes `callerID` first. Forever detection: `Auctionator.Constants.IsForever` (build 16000–20000); `Constants.Durations` = **2, 8, 24 h** on Forever. No cut or neutral-AH logic in Auctionator: that stays ours.

| API | Use |
|---|---|
| `GetAuctionAgeByItemID/Link` (days since seen, nil past 21) | price freshness badge; skip stale prices in sniper, restock, break-even |
| `IsAuctionDataExactByItemID/Link` | flag suffix-fallback prices on gear |
| `GetVendorPriceByItemID/Link` | auction-or-vendor verdict, deposit estimate |
| `GetShoppingListItems`, `AlterShoppingListItem`, `ConvertFromSearchString` | update stockpile/restock lists in place instead of recreating; `maxPrice` + `quantity` in the search term |
| `MultiSearchAdvanced` (AH open) | one click from Blackwater candidates or watchlist to an AH search |

Journalator's `API.v1` is stubs on this build. Syndicator (cross-alt counts by bags/bank/mail/auctions, money per character) could replace our inventory snapshots; check Forever support first.

### Market identity on Forever

- Forever has no realm names: `RegionalUniqueNamesEnabled()` is the Forever flag, and the "realm" is the ruleset. Journalator swaps `GetRealmName()` for the ruleset; Auctionator keys prices `<Ruleset> <PlayerFaction>` and never handles Blackwater (a Blackwater scan overwrites the faction key, so `GetAuctionPriceByItemID` returns the neutral price after one).
- Ruleset in game: `C_GameRules.IsGameRuleActive(Enum.GameRule.PvPRuleset | RPRuleset | HardcoreRuleset)`; check PvP+RP first, never normalise by substring ("PvP" matches "RPPvP"). Hardcore is a ruleset, not a flag.
- Blackwater in game: `UnitFactionGroup("npc")` on the open auctioneer is neutral, fallback map ids 1434/1446/1452; latch per AH visit.
- Blizzard API AH ids (Alliance/Horde/Blackwater): PvP 110/113/116, Normal 111/114/117, Hardcore 112/115/118, RP 119/120/121, RP-PvP 123/124/125.
- **Recommended key**: `<ruleset>|<Alliance|Horde|Blackwater>`. Ours is `GetRealmName()-PlayerFaction`: no Blackwater, ruleset only as good as the realm string (Forever Ledger hit empty `GetRealmName()` on 21 Nov).

### Blackwater audit of our code

| Where | Assumption | Fix |
|---|---|---|
| `Ledger/Query.lua:231` | durations 12/24/48 h | **fixed 2026-11-30: 2/8/24** (panel "expire within 2h", overdue counts) |
| `Integration/AuctionatorHistory.lua:52` → candles, sniper, restock, crafting, destroy, inventory value | Auctionator price is home-faction | skip or separately key samples taken at a neutral AH |
| `Recorder/Prices.lua` | one candle per item | `candles[key][ah][day]`, old data = legacy bucket |
| `Core/Util.lua:98` | one house per character | `U.AH()` latched at AUCTION_HOUSE_SHOW, stamped on postings; sales/failures inherit |
| `Ledger/Sniper.lua:24`, `UI/SniperPage.lua:389` | 5% cut | cut by `ah` (15% Blackwater) |
| `Ledger/Market.lua:313` → Restock, Crafting | fallback 5%, blended cut ratio | cut ratio per `ah` |
| house filter (`Query.lua:82,135`, `LedgerView.lua`) | realm-faction only | add an AH chip |

Migration: sales get `ah` from cut/gross (≥ 0.14 Blackwater, ≤ 0.06 faction; skip gross < 20c); postings/failures inherit via `postingId`; candles stay as a legacy bucket.

### Other names seen (listings only)

Gold Forever, ForeverSessionGold, ForeverAH ("TSM but easier groups"), FlipQueue, FlipScout, ForeverSell, Hammerprice, DealScryer, Auctionator Companion, LifeOnAzeroth Market, Blackthorne's suite, Gold Matters, Goldsmith, Goldstep, AuctionMaster. ForeverSell keeps scan cache per session only, claiming SavedVariables are unreliable on the Forever client: watch for data loss reports. YouTube transcripts (e.g. "17 Top Goldmaking Addons for Forever") were rate-limited; retry later.

### Desk layout patterns

From TSM Dashboard, ForeverGold, Forever Ledger, Goblinomics, Warband Accountant, Accountant Classic: one gold chart coloured by the period's verdict (green up, red down); Today and Week next to the range total; each period box shows total, per-day average and top item; a "since last login" line; goal bar with ETA; the P/L waterfall (gross − cut − lost deposits − bought = net) as a one-line headline linking to Stats > Money. Nobody leads with a table.

Desk today (`UI/DeskPage.lua`) lacks: Today/Week tiles, since-last-login, inline waterfall, winners vs losers split, goal bar.

```
[ Today +1.2k ] [ Week +8.4k ] [ 30d NET +31.0k ▲12% vs prev ]     7d 30d 90d All
Net worth 412k (line green if up; daily net bars under)  | Since last login
                                                         | +2.1k, 14 sold, 3 expired (-210)
Gross 40k − Cut 2k − Lost deposits 0.6k − Bought 6k = Net 31k
On the AH 58k (22 open, 3 expire <2h)    | Goal 500k [####----] ~41 days
Top winners A +9k B +6k C +4k            | Top losers X -1.1k Y -0.4k
Recent activity (8 rows, click opens Activity)
```

### Mass mail openers (AHL-8)

Postal has no Forever build. Forever options: [Ultimate Postal](https://www.curseforge.com/wow/addons/ultimatepostal) (closed source, replaces Blizzard's Open All), [GaarMailForever](https://github.com/Tgaarden/Gaar.WowAddons/tree/main/addons/GaarMailForever) (calls `_G.TakeInboxMoney` / `AutoLootMailItem` / `TakeInboxItem` at call time: our hooks see it), [ForeverMail](https://www.curseforge.com/wow/addons/forevermail) (replacement mailbox over the native functions), Mail-fufu, Glass Mail. TSM Mailing on Forever not found.

- Our hooks install at our own `ADDON_LOADED` (`Core/Init.lua:44`), the earliest possible. Only an opener that loads before us (alphabetically) and caches `local TakeInboxMoney = TakeInboxMoney` at file scope escapes them.
- Gaps: a sold/won mail whose invoice never loaded before it left the inbox is dropped silently (`Mail.Classify` "retry"): record a provisional row from subject and money instead. Scan on `MAIL_SHOW` too. The `Mail.lua` comment "scans before the take goes through" is wrong (hooks run after; it works because the server removes the mail later).
- In-game test: open with GaarMailForever, Ultimate Postal and ForeverMail; compare recorded AH mail with mail present. Confirm 30-day mail expiry and inbox caps on Forever.

### Crafting addons

- Mastercraft (by _Shadowblade_, v2.1.1, 22 Nov, closed source, [site](https://getmastercraft.com)) documents no API or saved-variable layout. Our adapter's assumptions (`MastercraftDB.costs[house][itemID]`, `recipes[charGUID][profession].list`, folder name `Mastercraft`) are unverified, and its costs are AH-scan estimates, not paid costs. Probe the installed `.toc` and globals in game before relying on it.
- CraftProfit Forever (~272k downloads) is the dominant Forever crafting-profit addon; it reads Auctionator/TSM prices like we do, no API. Craft Flip Forever, Forgemaster: no API. CraftSim: retail only. Not worth integrating.

## Robustness (before more capture)

0. **Saved data safety.** In beta (build 69913, Sep 2026) the client wrote SavedVariables but did not load them, and the next save overwrote them with defaults ([forum 2353992](https://us.forums.blizzard.com/en/wow/t/2353992), [2356559](https://us.forums.blizzard.com/en/wow/t/2356559)); fixed in build 70009, no reports since October. Our whole ledger is one table (`AHLEDGER_DB`) with no backup, export or sanity check, so one blank load loses everything. Protections, in order: a small `AHLEDGER_META` (last save, record counts) to detect a blank load and refuse to save over it; a rotating `AHLEDGER_BAK` of the previous session; `/ahl export` / import strings; a copy before `DB.Reset`, `EraseRecords` and migrations; a size readout in Settings; README note on where the file lives.
1. `issecretvalue` guards on every chat and tooltip string we parse (System, OtherGold, Other), and buffer-then-reconcile while `ADDON_RESTRICTION_STATE_CHANGED` reports a restriction.
2. **Locales.** Forever runs in Americas/Oceania, Europe, Korea and Taiwan; clients in en, es, pt, de, fr, ru, ko, zh-TW ([wowguide.net](https://wowguide.net/en/guides/wow-forever-supported-languages)). Our parsing is built from Blizzard globals (`PatternFromGlobal`, `ERR_AUCTION_SOLD_S`, `GOLD_AMOUNT`, `YOU_LOOT_MONEY`, `ERR_TRADE_COMPLETE`); sales and purchases come from the invoice, not text. Gaps: money numbers with space or no-break-space thousands separators (fr, ru, pt) in `Ledger/Other.lua` `ParseMoney` (capture is `[%d,%.]+`); English fallbacks when a global is nil; the "(n)" suffix in `Core/Util.lua:16` unverified off English. Add a fake-globals test for deDE, frFR, ruRU, koKR.
3. Log `ADDON_ACTION_FORBIDDEN` for our addon to the debug log.

## Data fixes (do first: history can't be backfilled)

0. **Candles mix Blackwater and home-faction prices.** `Recorder/Prices.lua` keys `candles[itemKey][day]` with no house; Auctionator stores neutral and faction prices separately (realm + faction key), so a scan at a Blackwater auctioneer (~45% higher) folds into the home candle and skews highs, averages, sniper and restock. Key candles by AH (or skip samples taken at a neutral AH until keyed).
1. **Blackwater vs faction AH.** `U.House()` is realm-faction, so Blackwater postings and sales file under the faction house and mix 15% and 5% cuts. Record `ah = "faction" | "blackwater"` at post time (map id 1434/1446/1452), and on sales from the cut ratio. Unlocks per-AH P/L and the Blackwater premium view.
2. **Market price at post / buy time** (`mkt` on postings and purchases; `Recorder/Posting.lua`, `Recorder/Purchase.lua`). Unlocks vs-market, elasticity, undercut regret.
3. **Purchase item link from the buyer mail** (`GetInboxItemLink(i, 1)`) in `Recorder/Mail.lua`; more reliable than the name match added for AHL-43.
4. **Sale / failure itemID fallback** when no posting matched (`Ledger/Match.lua:88, :107`), and group `Q.Items` by itemID not name (`Query.lua:288`).
5. **Posting close time and sold qty** (`endT`, `soldQty` in `Match.lua` consume).
6. **Duration verified** against `GetOwnedAuctionInfo` timeLeft, so deposit tiers and sell-through by duration are trustworthy.
7a. **Candle quality.** `RegisterForDBUpdate` fires on every Auctionator browse batch, including a one-item search (`Source_ModernAH/API/v1/RegisterForDBUpdate.lua:14`), and Auctionator's `m` is "last seen min", so one search or one bait listing can set the day's open, low or close. `Prices.lua` `Fold` weights a full scan and a single search the same, re-samples untouched keys, overwrites `a` (Auctionator's is a day max), and has no outlier check. Fix: tag samples full vs partial (hook `FullScan`/`IncrementalScan` `ScanComplete`), build candles from full scans and fall back to partial only on days without one (mark `src=p`), sample only keys whose price changed, flag samples below 0.5× or above 2.5× the 7-day median, store `a` as a day max plus a full-scan count. Full scans: `ReplicateItems` with a 15-min cooldown, or paged browse; price is min buyout per unit.
7. **Candles kept past 365 days** (`Prices.lua:13`): roll up to weekly instead of deleting; they are our only long market history.
7b. **Own-character transfers count as income and expense.** Mail and trade between your own characters are recorded as `mail` / `trade` (`Ledger/Other.lua:112-131, 236-246`), so Stats gold flow and "All gold net" (`StatsMore.lua:499-553`, `StatsExtra.lua:125`) show fake in/out pairs; with one character ignored, half the pair becomes fake income. Net worth is unaffected (snapshots). ForeverGold, GoldLedger, Journalator and Goblinomics all exclude transfers. Fix: `Other.IsOwn(name)` from `db.gold`/`inv`/`worth` keys (bare lowercase name, realm suffix optional), `kind = "transfer"` for own counterparties (postage stays `mail`), excluded from gold flow by default with its own row and chip.
8. **Stale open postings**: mark lost after duration + 30 days (inflates "On the AH").
9. **soldNotices kept 31 days** (now 7, `System.lua:9`) so late mailbox opens keep the exact sale time.
10. **Cancel fee** (planned in design.md, `fee` never set).

## Forever-only gold flows

Mostly fan sites quoting beta; confirm in game.

- Riding: 100g at 40 (90g at Honored), 1,000g at 60, swift mounts ~200g: check the `trainer` hook catches riding trainers; add a "riding" label. ([timesaver](https://timesaver.gg/blog/wow-forever-mount-cost-gold-to-save))
- Talent and Legacy perk respecs (1g rising; Legacy 10g first): land as unexplained today; add kind `respec`. ([timesaver](https://timesaver.gg/blog/wow-forever-legacy-system-explained))
- Camping: camp vendors fire `MERCHANT_SHOW` (tag source "camp"); Engineering Repair Bot may repair without a merchant frame; blueprints from dungeon bosses go through loot/AH.
- Black Market AH in Powderfuse Port (single low-quality source): if real, kind `bmah`.
- AH sale mail arrives after 60 min; no cross-faction mail.

## New capture

- Loot by item and source (mob, node, container), sessions (start/end, zone, /played): farm gold per hour.
- Crafts (recipe, count, reagents used): real crafted cost basis (AHL-10, AHL-23).
- Destroy results: measured DE / mill / prospect yields (AHL-28).
- Own-auction snapshots on each AH visit: undercut and expiring view.
- Guild bank money (low priority).

## Features, ranked

| # | Feature | Why | Effort |
|---|---|---|---|
| 1 | Blackwater view: per-AH P/L, cut-adjusted spread both ways, "buy on Blackwater, sell at home" candidates from our candles | Forever-only; the main flip players describe | S–M after data fix 1 |
| 1b | Break-even nudge: held stock whose market now beats your cost basis + fees | asked for on r/woweconomy | S |
| 2 | Sell-through and lost-deposit rate per item, "stop posting" flag | 41% of listings lose the deposit; nobody does this from own history | S |
| 3 | Phase tracking: markers on candles, pre/post-phase compare, watchlist for raid consumables | 9 Dec raid unlock | S–M |
| 4 | Farm session tracker: gold/hour incl. looted item value, minus repairs | ForeverGold, WorthIt, MoneyLooter | M |
| 5 | Post price hint in the AH panel: your sell price and rate vs market | promised in design.md | S–M |
| 6 | Undercut and expiring list in the AH side panel (read-only) | TSM cancel loop without automation | M |
| 7 | Auction-or-vendor verdict in tooltip, net of cut and expected deposit loss | Auctionworthy-Forever | S |
| 8 | Multi-row select and sum in Activity | Journalator #43, most-discussed request | S |
| 9 | Repeat buyers/sellers, sell-through by duration, flip ROI and hold days | derivable now | S–M |
| 10 | Budget buy list in Sniper ranked by profit × sell chance | Auction Flip, ForeverFlip | M |
| 11 | Craft profit loop: made vs sold, profit per craft hour | TSM Crafting, Forever Ledger | M |
| 12 | Data upkeep: prune/compact old data, backup/restore, perf at large history | Journalator #40, #60, #102, #127 | M |
| 13 | Manual entries and corrections | Journalator #99 | S |
| 14 | Gold goal with ETA | common in trackers | S |

## Sale rate and sell chance

Ours today: sale rate = sold ÷ (sold + expired + cancelled) (`ItemStats.lua:62`, `Restock.lua:9`); per day = sold ÷ days since first sale (`Query.lua:258`); post hint = median of last 15 sales (`ItemStats.lua:179`). Problems: cancels count as failures (often just a reprice), per day ignores time actually listed, tiers mix prices, no confidence.

Rivals: ForeverFlip diffs full scans 5 min–3 h apart (lot vanished whole only counts if its time band rules out expiry; 3-day half-life) and computes a negative-binomial "Sure" sell chance; Forever Ledger diffs scans ≤12 h apart and treats a same-qty cheaper lot as a repost. Both are fooled by cancels/reposts, our own buys and sweeps.

Recommended model:
- Exposure-based rate: units sold ÷ unit-days listed. Cancels are exposure until the cancel with no failure; expiries are a full-duration failure.
- Shrink to a prior: λ = (S + k·λ₀) / (H + k), k ≈ 3–5 days, λ₀ = scan-diff rate for the item, else the class median.
- Sell chance within T hours: 1 − (β/(β+T))^α, α = S + 0.5, β = H + prior days; price tier at ≥95% of the proposed price; queue ahead ÷ λ as extra wait.
- Post hint: highest price with P(sell within target) ≥ 60%, capped at min(Q75, 3×Q50) of recent sales.
- Buy list: (after-cut price − cost) × P(sell), using the lower 80% bound for small samples.
- UI confidence badge: n sold, hours watched, data age; "inferred" when only scan data; low = < 3 sales or < 2 h of scans, stale = > 3 days.

## Sniper buying speed

Ours: one Scan click = one targeted search for one list item (no loop, no `ReplicateItems` lead list); item buy 1 click (`PlaceBid`), commodity buy 2 clicks with a wait (`Sniper.lua:476, 500`); no fresh search before an item buy; no keybinds or mouse-wheel buying (`Bindings.xml` only toggles the window). Players report Blackwater deals gone in under a second.

Within the one-purchase-per-hardware-event rule (ForeverFlip `Bindings.xml`, aux `tabs/search/results.lua:355`):
1. Keybinds for Scan and "Buy next" (start, then confirm on the next press) (S–M).
2. Mouse-wheel buy on the results list: up buys/confirms the top hit, down skips (S).
3. Commodity: start on press, arm Confirm when `COMMODITY_PRICE_UPDATED` passes the threshold (M).
4. Re-search and re-validate the auction before `PlaceBid` (M, safety).
5. Optional scan loop over the list at ≤ 1 search/s plus a 15-min `ReplicateItems` lead list, paused while a deal is armed (M–L). No auto-buy.

## Raid unlock (9 Dec) and phases

- Onyxia needs fire resistance and a Drakefire Amulet per raider (quest chain through UBRS; items soulbound). ([Blizzard raid overview](https://news.blizzard.com/en-us/article/24303009/world-of-warcraft-forever-raid-overviewlocations-raid-sizes-and-attunement))
- Watchlist seed (IDs checked against Saddlebag's Forever item data): Greater Fire Protection Potion 13457 (recipe drops, not trained), Fire Protection Potion 6049, Flask of the Titans 13510 (stacks to 20 on Forever), Distilled Wisdom 13511, Supreme Power 13512, Elixir of the Mongoose 13452, Greater Arcane Elixir 13454, Elixir of Shadow Power 9264, Mighty Rage Potion 13442, Major Healing 13446, Major Mana 13444; mats Black Lotus 13468, Elemental Fire 7068, Dreamfoil 13463, Small Flame Sac 4402, plus Gromsblood, Stonescale Oil, Crystal Vial; Enchant Cloak – Fire Resistance. Unverified: Elixir of Giants (9206 shows another name), Onyxia Scale Cloak 15138. No resistance info yet for Hyjal or Barrow Deeps. ([Timesaver stockpile](https://timesaver.gg/blog/wow-forever-raid-stockpile))
- Past phases (TBC Anniversary, SoD): stockpile before, spike in raid weeks 1–2, then a fade as supply catches up. No hard before/after series found; our candles can produce one.
- Hardcore has its own AH sets in the Blizzard API (ruleset 4, Blackwater Hardcore id 118): key data by ruleset. ([forum](https://us.forums.blizzard.com/en/blizzard/t/wow-forever-auction-api-what-do-the-5-sets-of-auction-house/60822))
- Hardcore: no date or trade/mail/AH rules published yet ([Blizzard](https://worldofwarcraft.blizzard.com/en-us/news/24302070)). Enclosed ecosystem; dead characters can transfer to another ruleset. Classic precedent: dead HC characters move one-way and are never deleted; optional Self-Found blocks trade, AH and most mail. For us: ruleset in the market key now; later mark dead characters (frozen, separate from live net worth) and re-key on transfer once rules are out; recorders must tolerate no AH or mail.
- Feature ideas: phase markers on candles (built-in dates + user markers), 7-day before/after compare per watched item, a preset raid stockpile list with owned-across-alts gap and cost, spike/crash flag vs 14-day median.

## Not building

Posting/undercut automation (needs hardware clicks, Auctionator covers it); realm price feeds or desktop sync; Discord or off-game alerts; bank/mail/vendor automation; combat-log tracking (closed in Midnight); retail-only Warband bank. Sold alerts and heatmaps: no demand found.

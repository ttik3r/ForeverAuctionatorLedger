# Research: what to build and capture next (2026-11-30)

Sources: five research passes (Forever economy, client API limits, user demand, CurseForge/Wago landscape, our own data model). Earlier work: [research.md](research.md), [research-tsm.md](research-tsm.md).

## Forever facts that shape the addon

- One world per region; rulesets Normal / PvP / RP / RP-PvP, no gold or items between them.
- Per ruleset: Alliance AH, Horde AH (5% cut) and cross-faction **Blackwater** (15% cut; auctioneers in Booty Bay, Gadgetzan, Everlook). Blackwater is 1–5% of volume; items sell ~45% higher there. ([wowfah fees](https://wowfah.com/reports/wow-forever-auction-house-fees-measured), [state of the AH](https://wowfah.com/reports/state-of-the-auction-house))
- Deposits: measured 5% / 20% / 60% of vendor value × qty on faction AHs, 25% / 100% / 300% on Blackwater, likely one tier per duration. Durations 2/8/24h: 2 and 8 h confirmed in game 2026-12-05, 24 h still to see. Minimum deposit 1c since 17–18 Nov.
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
| Own auctions | OWNED_AUCTIONS_UPDATED + GetOwnedAuctionInfo (status 0 active, 1 sold; timeLeftSeconds in seconds; buyoutAmount) | works (seen 2026-12-05) |
| Time played | TIME_PLAYED_MSG | works |
| Guild bank money | GetGuildBankMoney (only after the bank frame opens) | works |

Probe in game via FALProbe (AHL-2): every row above plus zone APIs, ERR_AUCTION_* system lines, buyer-mail item link, duration ↔ timeLeft mapping. Sources: [12.0.7 API changes](https://warcraft.wiki.gg/wiki/Patch_12.0.7/API_changes), [Secret Values](https://warcraft.wiki.gg/wiki/Secret_Values), [GetInboxInvoiceInfo](https://warcraft.wiki.gg/wiki/API_GetInboxInvoiceInfo).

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

**Our edge:** plugin inside Auctionator (the default AH there); P/L that counts expired and cancelled deposits (nobody folds these into profit); our own OHLC history drives sniper picks and sell-through; probed on 1.60.1; Journalator/TSM imports.

### From rival source code

Read from the MIT/MPL repos (ideas only, no code copied): [Forever Ledger](https://github.com/ivellos/forever-ledger), [ForeverFlip](https://github.com/Danissemo/ForeverFlip) (`docs/saved-data.md`), [Goblinomics](https://github.com/xLN1995/goblinomics).

- **Durations are 2 / 8 / 24 h** (Forever Ledger owner test; duration index 1/2/3). Deposit = floor(vendor price × units × 5% (25% at a neutral house) × 1 / 4 / 12), at least 1c, once per auction. Checked against our recorded postings (AHL-210): rounding per 2 h block before the × 1 / 4 / 12, or per unit, misses some of them.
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

Covered by us (parity or better): cross-character gold chart and income/spending by source with CSV export and TSM history import; per-AH Blackwater view; undercut and expiring list; cross-alt tooltip counts; destroy value in tooltip; crafting profit; sell-rate and craft stocks.

Where we lead: its dashboard shows income and spending by source, top items and a ledger, but its page says nothing about cost basis, deposits lost to expiries and cancels, AH cut per item, or linking a purchase to a later sale. Treat as unconfirmed.

Gaps, logged on Kaneo (2026-12-01):

| Profiteer feature | Ours | Task |
|---|---|---|
| Trust score on flips/snipes (bait, falling price, flood, rare seller) | Sniper ranks by margin only | AHL-61 |
| Buy-best-flip key, listing re-check before buy | one Scan click, no re-check, no keybinds | AHL-62 |
| My Bags: post / vendor / disenchant verdict with deposits | tooltip verdict not built (#7) | AHL-63 |
| AH Disenchants list | tooltip estimate only | AHL-64 |
| Level Up: leveling plan from live prices | none | AHL-65 |
| Craft stocks, recipe reagents to shopping list | Craft stocks for crafted items only | AHL-66 |
| Convert first, Craft deals (craft and sell to vendor) | none | AHL-67 |
| Cooldowns (transmutes, Mooncloth, Salt Shaker) with login reminder | none | AHL-68 |
| Mail-with-items expiry warning | none | AHL-69 |
| `!pc [item]` chat price check | none | AHL-70 |
| Mobs by gold per kill, gathering gold per hour by zone/node | capture only (AHL-55) | AHL-71 |
| Per-suffix gear prices ("of the Monkey") | Auctionator may fall back to the cheapest suffix | AHL-72 |
| AH Vendors (listings under vendor price); commenters want gear near vendor price | none | AHL-74 |

Not matching, by decision: its own AH window, gathering routes and minimap guidance, shared community drop rates and hourly server prices (these need a server or app; see Not building), controller support, Simple view, vendor-sell and mail automation, and its gear and character progression features. Our scope is gold making and the ledger; profession tools stay because they make gold.

User comments (26 threads, 23 Nov to 1 Dec, read via `curseforge.com/api/v1/mods/1819930/comments?page=N`):

- **Price lookup away from the AH**: "why can't I search for item prices from cache when I'm not standing at the AH", and a price chart per item. Profiteer's Search needs the AH open. Our Market view searches and charts any item from the minimap window: say so on our page.
- **Coexisting with Auctionator**: Profiteer hides Blizzard's AH frame, which hid Auctionator until a setting was added. Users also asked how to keep Auctionator scans running. Being a plugin is our edge.
- **Desktop app trust**: asks to open-source the app, SmartScreen blocks, auto-updates without hashes or VirusTotal links, Linux and Mac asks, a server-side install block. Also an edge for us (open source, no binary). Keep it.
- **Bad data from partial checks**: My Auctions' automatic price checks set "ridiculous" lowest prices until a full manual scan. Same failure as our candle-quality item 7a; full vs partial tagging (AHL-73) and Trust (AHL-61) cover it.
- **Secret values**: a Lua error at `LOOT_OPENED` in dungeons with a roll open ("attempt to compare a secret string value"). Our `Recorder/OtherGold.lua` handles `LOOT_OPENED`; the AHL-50 guards must cover loot slot and source data.
- **Tooltip control**: users wanted to hide disenchant info entirely and the Blackwater lines. Every tooltip line we add stays its own toggle.
- **Bag selling**: never suggest vendoring lockboxes. One crash on opening My Bags. Both are in the AHL-63 brief (skip openables, build the list in batches).
- **Leveling plan**: the alchemy plan listed 75× Transmute Iron to Gold (a cooldown recipe). AHL-65 must skip cooldown recipes.
- **Buying**: asked to confirm only when the price changed since listed (AHL-62). Asked for gear listed near its vendor price, to use while levelling at almost no loss (AHL-74).
- Smaller asks: show DE mats and value even when not profitable (AHL-64); Farm filtered by profession (AHL-71); last purchase price in tooltip (we have the Paid line); 2 h posting duration (not ours: no posting UI).

Site and release notes ([foreverprofiteer.com](https://foreverprofiteer.com/), [releases](https://github.com/glides/forever-profiteer-releases/releases), read 1 Dec):

- **Pace**: 55 releases from v0.2.0 (20 Nov) to v0.6.6 (1 Dec), several a day, most crediting users by name. The price server (`/v1/status`) lists 60 AHs and about 3.1M listings, hourly from the Blizzard Game Data API. The Windows installer of the latest release has about 1.9K downloads against 19.5K addon downloads, so most users run the addon alone.
- **Trust score rules** (sent to AHL-61): 0 to 100 with reasons for and against. A resell is valued at the lower of the 7-day and 30-day usual price, capped at 1.5×. Bait: a normal pushed up after the cheap listings were bought out (2.2× the 30-day normal in their example), but a one-off low under half the usual price doesn't count, and items selling ≥100 a day with ≥250g a day turnover are too costly to push. Freshness: −10 / −20 / −30 at 6 / 12 / 18 h old. Market floor: more than 10 listed within 10% of the buy price is no resell unless it clears in about 6 h.
- **Sale alarm**: a coin sound and a card when an auction sells, anywhere. It's a headline feature, which contradicts our "no demand found" under Not building; revisit if users ask.
- **Item analysis box** (My Bags, My Auctions): sales by hour, 14-day lowest price, market (7/30-day normal, the day's low, other AHs, busiest hours, last paid) and your own results over 60 days (sold, expired, cancelled, earned, deposits, spent, last sold). Our Market view and item stats hold most of this; "busiest hours to sell" from our own sale times is missing.
- **Bulk buying**: type a quantity, re-quote with R or Space until the average looks right, Enter buys, then a receipt checked against bags and gold. Buy at a target average price. Buy limits: what your gold or bags cover, gold kept back, a cap per purchase. Feeds AHL-62.
- **Small ideas**: "Ignore the Blackwater AH" for players who can't reach it yet; stack value in the tooltip ("this stack of 20"); settings export and import; a test mode that goes through a purchase without buying; legacy perks counted in prices (Bartering: vendors charge up to 10% less; Master Chef: 1.5 items per cooking craft).
- **Their ledger bugs** (checked in ours, AHL-75, `tests/ledger_edge_cases.lua`): stackables bought at the quoted price, not the price paid (ours: invoice amount, handled); auctions won by bid recorded at buyout (ours: the bid, handled); two quick posts swapping deposits (ours: deposit per post hook, handled); postage or C.O.D. filed as a transfer to an own character (ours: postage, even to own characters, and C.O.D. paid to strangers stay mail; C.O.D. paid to an own character is a transfer, as is the alt's incoming payment, so both legs cancel; handled); identical mails (five expiries together) counted once (ours: occurrence numbers, handled); several vendor sales merged into one row (ours: **fixed**, one money change covering several sales is split per sale); loot just after a disenchant counted as its result (ours: **fixed**, the first loot window after the cast uses it up); vendor-unsellable items (Blinding Powder) shown as vendor deals (ours: **fixed**, the vendor price took Auctionator's value first; now the client's sell price decides when known, and a `hasNoValue` bag slot has no vendor option).

### Auctionator API we don't use yet

From Auctionator source (changelog 357, `Source/API/v1/`); every call takes `callerID` first. Forever detection: `Auctionator.Constants.IsForever` (build 16000–20000); `Constants.Durations` = **2, 8, 24 h** on Forever. No cut or neutral-AH logic in Auctionator: that stays ours.

| API | Use |
|---|---|
| `GetAuctionAgeByItemID/Link` (days since seen, nil past 21) | price freshness badge; skip stale prices in sniper, craft stocks, break-even |
| `IsAuctionDataExactByItemID/Link` | flag suffix-fallback prices on gear |
| `GetVendorPriceByItemID/Link` | auction-or-vendor verdict, deposit estimate |
| `GetShoppingListItems`, `AlterShoppingListItem`, `ConvertFromSearchString` | update stockpile lists in place instead of recreating; `maxPrice` + `quantity` in the search term |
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
| `Integration/AuctionatorHistory.lua:52` → candles, sniper, crafting, destroy, inventory value | Auctionator price is home-faction | skip or separately key samples taken at a neutral AH |
| `Recorder/Prices.lua` | one candle per item | `candles[key][ah][day]`, old data = legacy bucket |
| `Core/Util.lua:98` | one house per character | `U.AH()` latched at AUCTION_HOUSE_SHOW, stamped on postings; sales/failures inherit |
| `Ledger/Sniper.lua:24`, `UI/SniperPage.lua:389` | 5% cut | cut by `ah` (15% Blackwater) |
| `Ledger/Market.lua:313` → Crafting | fallback 5%, blended cut ratio | cut ratio per `ah` |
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

## AuctionMaster (FAL-302)

Read from the CurseForge release zip `AuctionMaster-v12.1.9.zip` (file 10518952, 22 Dec 2026; FAL-647), compared file by file with `AuctionMaster-v11.9.3.zip` (file 10142192, 8 Dec; FAL-302); both read in `/tmp`, nothing copied here. Also its [project page data](https://api.cfwidget.com/wow/addons/auctionmaster) and in-game changelog (`src/core/ChangelogData.lua`). Licence is "All Rights Reserved" (`LICENSE`), so this is reading, not reuse. Paths below are inside the zip, folder `AuctionMaster/`.

### Which addon

- CurseForge project 5762 ([page](https://www.curseforge.com/wow/addons/auctionmaster)), by Udorn, created 2008, 3.3M downloads. Releases several times a week, often several a day (11.8.13 on 30 Nov to 12.1.9 on 22 Dec). One addon for Forever, Retail and Mists; Forever is "the main focus".
- `AuctionMaster.toc`: `## Interface: 16001, 120107, 50504`, folder `AuctionMaster`, `## SavedVariables: AuctionMasterDB`, no `Dependencies`, no `OptionalDeps` (12.1.9 too). It ships no libraries: no Ace3, no LibStub. Forever-only code sits in `srcForever/` (disenchant rules), Mists-only in `srcClassic/`. 12.x adds `src/scan/MarketData.lua`, `src/sell/BagIcons.lua`, `src/sell/WornItems.lua` and a French locale.
- Not this addon: `WidgetA/AuctionMaster_Titan` (commit `6e406db`, Interface 38000, WotLK Titan Reforged, Ace3, global `vendor`, SavedVariables `VendorDb`) and `advocaite/AuctionMasterSuite` (`427cdf1`, 3.3.5a). Neither is for Forever. `m9/AuctionMasterExtensions` (`c355aaf`, Interface 16001, `## Dependencies: AuctionMaster`) and `fallenguards/EasyFind_AuctionMaster` (`b6078a5`, 1.0.0, 2 Dec) are the add-ons built on the real one.

### 12.x (FAL-647)

- 12.0.0: companion addon [AuctionMaster: Data](https://www.curseforge.com/wow/addons/auctionmasterdata) (Forever only), "optional but highly recommended" in AuctionMaster's own changelog, not required. It is one load-on-demand addon per region, `AuctionMasterData_<US|EU|KR|TW>`, that sets a global `AuctionMasterData`; `MarketData.lua` loads it, takes the global over and sets it to nil, keeps it in memory only and never saves it. Data: per item the price and quantity listed at the last hourly snapshot of the auction house, a 30-day median of the lowest price, units sold per day and sell-through, per house (rule set and faction). Current figures count up to 2 days old, the rest up to 14. Its CurseForge page says "updated twice a day" (new files); `API.md` says the data "sees every auction of the auction house each hour" (snapshots).
- 12.0.0: "usual price" (that 30-day median) replaces the market price in its UI. 12.1.0 (14 Dec): bag icons (below). 12.1.1: smaller icons by default and a tooltip-only mode. 12.1.3: the AH is only recommended where it brings at least 1 silver more than a vendor. 12.1.6: faster while sorting bags. 12.1.9: "Fixed an error with some versions of Baganator": the only code change from 12.1.8 is that `Baganator.Constants.RefreshReason.ItemWidgets` is checked before use (our `refreshBaganator` already does).
- Ledger: 12.1.4 sales of several posted stacks of one item, 12.1.5 vendor sales counted as used, 12.1.8 vendor sales counted several times. Event types 1 to 13 are unchanged; open auctions gain a name slot (`OPEN_NAME = 9`). The hooks it sets (`hooksecurefunc` calls) are the same 18 as in 11.9.3.

### Globals, saved data, API

- Globals: `AuctionMaster` (holds only `.API`) and `AuctionMasterDB`; slash commands. Everything else is local to the addon's namespace (`src/api/API.lua`).
- `AuctionMasterDB = { version, global = { name = {version, data} }, factions = { ["Horde-16"] = { name = {version, data} } } }` (`src/core/Database.lua`). Prices and characters are per auction house: key is faction, on Forever plus `C_GameRules.GetCurrentGameModeRecordID()` (the rule set). Account-wide only for settings, window state and the scan throttle. One file per account, not per character.
- `items` (faction): `[itemDbKey] = { lowPrice, count }`, lowest buyout per unit and units listed, from the last scan or search; overwritten, no history (`src/scan/ItemStore.lua`). `marketPrices`: `[key] = { price, priceAt, avgCount, avgCountAt }`, a time-weighted price (outliers filtered, 14-day rotation) and average quantity per scan. Keys are strings: `"2589"`, gear `"4576:l74"` (item level), pets `"82800:p1234"` (`src/scan/ItemDbKey.lua`). No per-day price history and no stored scan snapshots.
- `ledger` (faction), `src/ledger/Ledger.lua`: `chars` (GUID list), `events` (positional arrays `{ time, type, charIndex, itemDbKey, count, price, deposit, fee, ... }`, amounts in copper for the whole stack), `open` (running auctions by auction id), `days` and `months` (older events combined per day or month, char and item), `stock` (cost basis). Types: 1 created, 2 sold, 3 canceled, 4 expired, 5 unknown, 6 bought at the AH, 7 vendor sold, 8 vendor bought, 9 junk, 10 crafted, 11 looted, 12 used up, 13 disenchanted. Events older than 30, 60 or 90 days (setting) are folded into rows, so the raw record is short. Slot meaning for the types other than CREATED beyond slot 8 is unverified.
- Other faction objects: `inventory[guid]`, `mail[guid]`, `recipes`, `shoppingList`, `bargains`, `characters`, `vendorPrices`. Sniper lists: none; the "sniper" of the Titan fork is not in this addon, its nearest thing is Bargains (rules per item, category, quality).
- Public API (`API.md`, `src/api/API.lua`), read-only, all take an item ID, link or `item:` string: `GetLowestPrice`, `GetUsualPrice` (added 11.10.0), `GetMarketPrice` (now the same function as `GetUsualPrice`, kept for old callers), `GetDataAge` (seconds), `GetAvailableQuantity`, `AddDataChangeListener(fn)` (called once per finished scan or search, next frame, max 50 listeners). "Functions are only added, never changed or removed." Since 12.0.0 the meaning moved: `GetUsualPrice`/`GetMarketPrice` is the AuctionMaster: Data 30-day median of the lowest price where it has one, else the time-weighted market price of the player's own scans (11.9.3's only answer); `GetLowestPrice`, `GetAvailableQuantity` and `GetDataAge` read whichever is newer, the player's last scan or search or the last hourly snapshot. `API.md` suggests `(API.GetUsualPrice or API.GetMarketPrice)(item)` to cover versions before 11.10.0. Nothing for sales, purchases, history, posting or the bag icons. `EasyFind_AuctionMaster` uses exactly the 11.9.3 five, bound at `PLAYER_LOGIN` with a type check. `AuctionMasterExtensions` uses the same API and also writes into `AuctionMasterDB.factions[key].shoppingList.data.crafters[guid].recipes` itself ("no function for other addons to do that"), a layout AuctionMaster may change.

### What it adds and what we could read

- Inside the Blizzard AH window, not a replacement: extra tabs next to Buy, Sell, Auctions ("buttons of ours", `src/ui/MainWindow.lua`), a Sell Advisor beside the sell frame, undercut marks in the Auctions list, Bargains and Shopping list panels beside Buy, a Trading Ledger tab, a recipe profit tab, profession-window costs, tooltip prices, objective-tracker lists.
- Scanning (`src/scan/Scan.lua`): full scan with `C_AuctionHouse.ReplicateItems` (the Forever/Retail get-all, one successful call per 15 min per account), falls back to a browse scan if no answer. Auto-scan on AH open only if the player turns it on. Also stores prices from every search the player runs.
- Ledger value to us: price source (`GetMarketPrice`, `GetLowestPrice`, `GetDataAge`, quantity) next to Auctionator's, with an age so a stale price can be skipped. Same shape as Auctionator's `GetAuctionAgeByItemID`. Second: its `ledger.events` as an importer (like Journalator) for sales, buys and deposits from before the ledger was installed. Its events are per auction house and per character GUID, positional and folded after 30 to 90 days, so an import would be partial and tied to private layout. Scan data: only the latest low price and count per item, nothing the ledger lacks.

### Bag icons next to our badges (12.1.0+)

- What: a round icon on bag and bank item buttons saying what to do with the item: auction (coins), vendor (sack) or disenchant, plus a warning sign beside it on bound gear the character may have worn (`src/sell/BagIcons.lua`). Shown only when AuctionMaster: Data has sales for the player's house (`BagIcons.IsAvailable` is `MarketData.HasSales`), so never on a client without the companion. Global setting `bagIcons`: `"icons"` (default), `"iconsonly"`, `"tooltip"` (no icons) or `"off"`; `bagIconSize` 16 (default), 20, 24 or 28 pixels, in Options > Tooltips & Bags.
- Game's bags (`ContainerFrameCombinedBags`, `ContainerFrame1..13`), the game's bank (`BankPanel` buttons, Classic's `BankFrameItem<n>`) and Bagnon (`BagnonInventory1`, `BagnonBank1`): a frame of its own on the item button, `SetPoint("TOPRIGHT", button, "TOPRIGHT", 1, 1)`, frame level button + 5, so it draws over the button's own font strings. The warning sign sits to its left (`RIGHT` to the icon's `LEFT`, +2), 0.6 of the icon size.
- Baganator: a corner widget through `Baganator.API.RegisterCornerWidget`, id `auctionmaster_advice`, label "AuctionMaster: Recommendation", default `{ corner = "top_right", priority = 1 }`. Baganator (877-3, `ItemViewCommon/ItemButton.lua` `UpdateSettings`) shows only the first widget of a corner that returns true, so two widgets in one corner never overlap: the one higher in that corner's list wins, and the player orders them in Baganator's corner settings.
- BetterBags, ArkInventory, AdiBags: no code for them, no icons there.
- Ours: top left by default (`BagBadges.DEFAULT_CORNER`), the player can pick any corner; with Baganator our widget is first put in top left. So by default the two sit in opposite top corners on every bag addon both support: no collision. Decision (FAL-647): no code change. Making our badge move away when AuctionMaster's icons are on would need their `bagIcons` setting, which is in `AuctionMasterDB`'s private layout (the API says nothing about icons), and would override a corner the player picked. Left as is, unverified in game: a player who picks top right sees AuctionMaster's icon drawn over our badge on the game's bags (Baganator shows one of the two); at AuctionMaster's two largest sizes (24 and 28 on a 37-pixel button, reaching from x 14 or 10 to 38) its icon, or the warning sign at size 16, may touch the end of a two-letter badge (AH, BW, DE) in top left. Both belong in the FAL-325 in-game probe.

### Conflicts with our hooks

- AuctionMaster hooks with `hooksecurefunc` only: `PostItem`, `ConfirmPostItem`, `PostCommodity`, `ConfirmPostCommodity` (its own ledger), `ConfirmCommoditiesPurchase`, `CancelAuction`, `ReplicateItems`, the query functions, `SetDisplayMode` and `SetPostItem` on `AuctionHouseFrame`. It never replaces a Blizzard function. We hook `PostItem`, `PostCommodity`, `CancelAuction` (`Recorder/Posting.lua`), `StartCommoditiesPurchase`, `ConfirmCommoditiesPurchase`, `PlaceBid` (`Recorder/Purchase.lua`), `SetPostItem` (`UI/AHPanel.lua`) the same way. Two post-hooks on one function do not collide.
- Its own Sell form calls `C_AuctionHouse.PostItem` or `PostCommodity` (`src/sell/SellForm.lua`), so a post made there fires our recorder like a Blizzard post: wanted. It never buys by itself; purchases go through Blizzard's buy frame, so our purchase recorder sees the real call.
- Its scans send `SendSearchQuery`, `SendSellSearchQuery`, `SendBrowseQuery`, `ReplicateItems`. Our recorders do not read search results; the Sniper only reacts to `COMMODITY_SEARCH_RESULTS_UPDATED` and `ITEM_SEARCH_RESULTS_UPDATED` while its own scan awaits an answer (`Ledger/Sniper.lua:1088,1124`). We never call `ReplicateItems`. Risk is shared throttling, not wrong records: a Sniper scan running while AuctionMaster searches may get an answer for the other's query or be throttled. Unverified in game.
- Tabs and window: our "Ledger" reopen tab anchors to `ah.Tabs[1]` (`UI/AHPanel.lua:877`); AuctionMaster puts its tabs at `TOPLEFT` of the AH bottom edge or after the last game tab (`MainWindow.lua:426,429`); Auctionator adds tabs too. Overlap of the three tab rows is unverified. Our side panel docks outside the AH frame; AuctionMaster's panels slide out beside it, so the two could overlap on the right. Unverified.
- Taint: it clears the AH display mode its own view switches stored, because that once tainted bags and the bank (`src/core/AuctionHouse.lua`, `TaintProbe.lua`). We write nothing into the AH frame, only hook `SetPostItem`; whether our panel taints anything beside AuctionMaster is unverified.
- It watches `ReplicateItems` calls from other addons and marks the 15-minute throttle as used by them (`Scan.lua` `OnOtherAddonCall`). Whether Auctionator's full scan calls `ReplicateItems` is unverified. No effect on ledger records.

### Installed, missing, alone

The ledger's `.toc` has `## Dependencies: Auctionator` and `## OptionalDeps: Journalator`. With AuctionMaster alone the ledger does not load (Auctionator is missing), so nothing runs and AuctionMaster is untouched. With both loaded and no AuctionMaster, nothing changes: we read no AuctionMaster global today. If we add a read, it needs `## OptionalDeps: AuctionMaster` (so it loads first), a `type(AuctionMaster.API.GetMarketPrice) == "function"` check, and every call in `pcall`; same as `AuctionatorHistory.lua` does for Auctionator. Needs an in-game check: load order with the new OptionalDeps, and the `API` table when AuctionMaster loads late.

### Decision

Safe default: read nothing and hook nothing new; the two addons coexist today on post-hooks alone, and our bag badges and its bag icons sit in opposite top corners by default. If anything, ranked by value for a player: (1) a price source from `(API.GetUsualPrice or API.GetMarketPrice)` with `GetDataAge` as a fallback or cross-check beside Auctionator, shown in tooltips and the craft and break-even maths, only when Auctionator has no or a stale price, behind a setting, off by default; with AuctionMaster: Data installed this is a region-fed 30-day median, which no scan of ours gives, without it the old scan-based price; (2) a one-off import of `ledger.events` types 2, 4, 6 for history from before install, only after slot order and a real save are checked; (3) nothing from scan data or sniper lists, there is none worth reading. Do not write into `AuctionMasterDB`, as `AuctionMasterExtensions` does, and do not read the `AuctionMasterData` global (AuctionMaster takes it over and nils it on load).

Unverified, needs the game with both addons: tab and panel overlap; Sniper scan against AuctionMaster searches on the same throttle; `AuctionMaster.API` present at our `PLAYER_LOGIN`; real `ledger.events` rows for types 2, 4, 6 (slots and units); that a post made from AuctionMaster's Sell form is recorded once by us; our bag badge in each corner beside its bag icons at sizes 16 to 28. FALProbe's `/ahlprobe am` checks all but the `ledger.events` rows ([FALProbe/README.md](../FALProbe/README.md)). Follow-ups: FAL-325 (in-game probe), FAL-326 (price source: built as the AuctionMaster tooltip line, off by default; design.md), FAL-327 (ledger import, only if FAL-325 shows it is worth it).

## Robustness (before more capture)

0. **Saved data safety.** In beta (build 69913, Sep 2026) the client wrote SavedVariables but did not load them, and the next save overwrote them with defaults ([forum 2353992](https://us.forums.blizzard.com/en/wow/t/2353992), [2356559](https://us.forums.blizzard.com/en/wow/t/2356559)); fixed in build 70009, no reports since October. Our whole ledger is one table (`AHLEDGER_DB`) with no backup, export or sanity check, so one blank load loses everything. Protections, in order: a small `AHLEDGER_META` (last save, record counts) to detect a blank load and refuse to save over it; a rotating `AHLEDGER_BAK` of the previous session; `/fal export` / import strings; a copy before `DB.Reset`, `EraseRecords` and migrations; a size readout in Settings; README note on where the file lives.
1. `issecretvalue` guards on every chat and tooltip string we parse (System, OtherGold, Other), and buffer-then-reconcile while `ADDON_RESTRICTION_STATE_CHANGED` reports a restriction.
2. **Locales.** Forever runs in Americas/Oceania, Europe, Korea and Taiwan; clients in en, es, pt, de, fr, ru, ko, zh-TW ([wowguide.net](https://wowguide.net/en/guides/wow-forever-supported-languages)). Our parsing is built from Blizzard globals (`PatternFromGlobal`, `ERR_AUCTION_SOLD_S`, `GOLD_AMOUNT`, `YOU_LOOT_MONEY`, `ERR_TRADE_COMPLETE`); sales and purchases come from the invoice, not text. Gaps: money numbers with space or no-break-space thousands separators (fr, ru, pt) in `Ledger/Other.lua` `ParseMoney` (capture is `[%d,%.]+`); English fallbacks when a global is nil; the "(n)" suffix in `Core/Util.lua:16` unverified off English. Add a fake-globals test for deDE, frFR, ruRU, koKR.
3. Log `ADDON_ACTION_FORBIDDEN` for our addon to the debug log.

## Data fixes (do first: history can't be backfilled)

0. **Candles mix Blackwater and home-faction prices.** `Recorder/Prices.lua` keys `candles[itemKey][day]` with no house; Auctionator stores neutral and faction prices separately (realm + faction key), so a scan at a Blackwater auctioneer (~45% higher) folds into the home candle and skews highs, averages, sniper. Key candles by AH (or skip samples taken at a neutral AH until keyed).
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

Ours today: sale rate = sold ÷ (sold + expired + cancelled) (`ItemStats.lua:62`); per day = sold ÷ days since first sale (`Query.lua:258`); post hint = median of last 15 sales (`ItemStats.lua:179`). Problems: cancels count as failures (often just a reprice), per day ignores time actually listed, tiers mix prices, no confidence.

Rivals: ForeverFlip diffs full scans 5 min–3 h apart (lot vanished whole only counts if its time band rules out expiry; 3-day half-life) and computes a negative-binomial "Sure" sell chance; Forever Ledger diffs scans ≤12 h apart and treats a same-qty cheaper lot as a repost. Both are fooled by cancels/reposts, our own buys and sweeps.

Recommended model:
- Exposure-based rate: units sold ÷ unit-days listed. Cancels are exposure until the cancel with no failure; expiries are a full-duration failure.
- Shrink to a prior: λ = (S + k·λ₀) / (H + k), k ≈ 3–5 days, λ₀ = scan-diff rate for the item, else the class median.
- Sell chance within T hours: 1 − (β/(β+T))^α, α = S + 0.5, β = H + prior days; price tier at ≥95% of the proposed price; queue ahead ÷ λ as extra wait.
- Post hint: highest price with P(sell within target) ≥ 60%, capped at min(Q75, 3×Q50) of recent sales.
- Buy list: (after-cut price − cost) × P(sell), using the lower 80% bound for small samples.
- UI confidence badge: n sold, hours watched, data age; "inferred" when only scan data; low = < 3 sales or < 2 h of scans, stale = > 3 days.

## Scan tap probe (FAL-73)

FALProbe `scan` (listen only) on 1.60.1, 26 AH visits on 11-16 Dec 2026 at a faction AH, Auctionator with autoscan on (every 60 min) and its replicate scan off:
- The replicate API exists: `ReplicateItems`, `GetNumReplicateItems`, `GetReplicateItemInfo`, `GetReplicateItemTimeLeft`, `GetReplicateItemLink` (also `GetBrowseResults`, `HasFullBrowseResults`).
- `REPLICATE_ITEM_LIST_UPDATE` fired 0 times: nobody asked for a replicate scan (Auctionator's is off, no other scanning addon). Whether the list reads back to another addon, the client's time-left values and the read cost per row are still open; they need one replicate scan in game.
- Auctionator's full scan is the browse-based incremental scan: 8 whole runs of 26.8k-30.9k rows, 7.3k items, 39-47 s each; summed 500 rows a frame, 54-62 frames, at most 0.7 ms a frame. Row fields: `itemKey` (`itemID`, `itemLevel`, `itemSuffix`, `battlePetSpeciesID`), `minPrice`, `totalQuantity`, `containsOwnerItem`. No listings, no time left. One run failed (`ScanFailed`), three had only 1-3 rows.
- So the tap is built for both replicate sources (Auctionator's `FullScan` rows, the client's list on the event) and idle until a replicate scan runs; candles are tagged full or partial from Auctionator's scan-complete events (item 7a), and the sell speed reads the incremental rows without bands (`Recorder/ScanDiff.lua`, docs/design.md "Passive scan tap").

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

## Performance

Benchmark: `lua5.1 scripts/bench.lua` builds a synthetic heavy year (40k postings, 25k sales, 5k purchases, 10k failures, 20k other records, candles for 2,000 items x 365 days) and times the hot paths in plain Lua 5.1 (the game's Lua is slower by a constant factor; the ratios hold). Before = the base commit, after = indexes and caches (docs/design.md, "Caching"); the data now carries the AH tag, Blackwater candles and itemID grouping.

| Path | Before | After |
|---|---|---|
| RefreshAHPanel (after a record, cold caches) | ~720 ms | 37 ms |
| Desk refresh (7d) | ~1.4 s | 0.19 s |
| Q.Items all | ~30 s | 82 ms |
| Stats.Compute all | ~31 s | 1.09 s |
| StatsMore.Overview 7d | ~23 s | 0.18 s |

Limits enforced by the bench: RefreshAHPanel < 100 ms, Q.Items all < 1 s. `tests/perf.lua` guards the asymptotics on every test run.

SavedVariables: 69 MB serialized (candles 45 MB, postings 11 MB, sales 7 MB). One-sample candles store `{c, n, a}` instead of six fields: on this synthetic year (one sample on 1 day in 6) candles shrink from 49.1 MB to 45.4 MB (8%); real savings follow the share of one-sample days. Loading 100k statements takes ~2.6 s; the file size is still dominated by candles, so `settings.candleDays` is the lever for more.

## Level up planner (AHL-65): what `/ahlprobe tradeskill` must confirm

Open each profession window, run `/ahlprobe tradeskill`, and check on 1.60.1:

- Skill: `GetBaseProfessionInfo()` (or `GetChildProfessionInfo()`) returns `skillLevel` and `maxSkillLevel` above 0, with the same `professionName` the recipe cache uses. Without them the classic `GetTradeSkillLine()` (name, rank, max) is the fallback.
- Colour: `GetRecipeInfo(id).relativeDifficulty` is set on known recipes and maps through `Enum.TradeskillRelativeDifficulty` (Optimal, Medium, Easy, Trivial = orange, yellow, green, grey); the tally should change as the skill rises. If `GetTradeSkillInfo` exists instead, its `skillType` gives the colour ("optimal", "medium", "easy", "trivial").
- Thresholds: whether any key of the recipe info holds numeric skill levels (the SkillLineAbility columns `minSkillLineRank`, `trivialSkillLineRankLow` = yellow, `trivialSkillLineRankHigh` = grey). None expected; if some exist under other names, add them to `LevelUp.THRESHOLD_FIELDS` and the planner switches to the exact formula (grey - skill) / (grey - yellow).
- `numSkillUps`: above 1 on some orange recipes, or always 1.
- Cooldowns: the transmute sample shows `GetRecipeCooldown` (cooldown, isDayCooldown, charges, maxCharges) or `GetSpellBaseCooldown` above 0 even when the cooldown is ready. If neither does, only the name rule ("Transmute ...") keeps cooldown recipes out of the plan.

Until then the plan steps on observed colours: each window open records the colour at the current skill, a recipe keeps its last colour until the next observation, and those steps are marked as estimates.

## Not building

Posting/undercut automation (needs hardware clicks, Auctionator covers it); realm price feeds or desktop sync; Discord or off-game alerts; bank/mail/vendor automation; combat-log tracking (closed in Midnight); retail-only Warband bank. Sold alerts and heatmaps: no demand found.

# TSM research: what to add next (2026-11-29)

Scope: what TradeSkillMaster (TSM) does that players value, where TSM / Journalator / Auctionator fall short, what is known about WoW: Forever, API feasibility, and a ranked feature list. Ideas only; no addon code is copied.

Source quality: tradeskillmaster.com blocks automated fetches, and Reddit search returned little direct opinion. Player sentiment below comes mostly from Blizzard forum threads, the Journalator issue tracker, CurseForge listings and TSM's own support/blog pages. Claims marked (verify) are not confirmed by a fetched page and need an in-game check.

## 1. What players value in TSM

| Area | What it does | Evidence |
|---|---|---|
| Groups + operations | Items sorted into groups; one rule set (post, cancel, craft, mail, vendor) applied to the whole group. The main reason people stay. | Forum poster would drop TSM for Journalator + Auctionator "if there was a group/operation mechanism": [Goblins who aren't using TSM](https://us.forums.blizzard.com/en/wow/t/goblins-who-arent-using-tsm-what-are-you-using/1663483) |
| Accounting / Ledger | Sales and purchases from collected mail, per-item avg buy/sell price, tooltip lines, filterable lists, dashboard. | [price sources](https://support.tradeskillmaster.com/custom-strings/which-price-sources-can-i-use-and-what-do-they-mean); guide part 7 in [written guides](https://support.tradeskillmaster.com/en_US/tsm-guides/written-guides) |
| Personal sale rate | `SaleRate` price source computed from your own Accounting data (added in TSM 4.10), usable in pricing strings. | [price sources](https://support.tradeskillmaster.com/custom-strings/which-price-sources-can-i-use-and-what-do-they-mean) |
| Crafting | Craft queue, material list, crafting cost = sum of material cost (material cost is configurable, e.g. use what you paid). Profit = sell value minus cost minus fees. | [Weekly TSM thread, r/woweconomy](https://libredd.it/r/woweconomy/comments/klkl4n/weekly_tradeskillmaster_thread/?sort=top); guide series by Sygon_Paul on crafting profit, accounting data and material costing |
| Auctioning | Post/cancel/repost by rule. Posting many auctions at once is the capability people miss most in replacements. | [Any TSM4 replacement?](https://us.forums.blizzard.com/en/wow/t/any-tsm4-replacement-addon/1592002) |
| Shopping + Sniper | Search UI, shopping lists, "snatch" (deal-finding) lists, crafting-mats search, buyout sniper scanning the whole AH after patch 8.3. | [TSM guides](https://support.tradeskillmaster.com/en_US/tsm-guides/written-guides); [Gumroad flipping guide (sales page)](https://boophie.gumroad.com/l/flippingguide) uses a sniper addon for mats |
| Mailing | Bulk collect/send, auto-mail disenchantables, mail rules per group. Replacement named: Mail Commander ("not as aggressive"). | [replacement thread](https://us.forums.blizzard.com/en/wow/t/any-tsm4-replacement-addon/1592002) |
| Destroying | Mill / prospect / disenchant queue; `Destroy` value = average value of the outputs (DBMarket by default). | [price sources](https://support.tradeskillmaster.com/custom-strings/which-price-sources-can-i-use-and-what-do-they-mean) |
| Vendoring | Buy/sell at vendor by rule; auto-vendor items by group. | guide part 14; CurseForge `TradeSkillMaster_TDAutoVendoring` |
| Warehousing / inventory | Move items between bags, bank and guild bank by rule; inventory counts across alts in tooltips. | guide part 11 |
| Price sources + custom strings | `DBMarket` (14-day weighted average, recent 3 days weighted), `DBRegionMarketAvg`, `DBRegionSaleAvg`, `avgSell`, `crafting`, `destroy`, `vendorSell`, with `first(...)`, `min(...)` logic. Power users build everything on these. | guide parts 4, 12, 13; [price sources](https://support.tradeskillmaster.com/custom-strings/which-price-sources-can-i-use-and-what-do-they-mean) |
| Desktop app + region data | Pushes realm/region price data into the addon so no AH visit is needed; region sale data; accounting export, backups, web item pages, email alerts. | [warcrafttavern TSM page](https://www.warcrafttavern.com/addons/tradeskillmaster/); free tier keeps app + TSM Price data, Gold/Platinum add realms, alerts, graphs ([TSM support](https://support.tradeskillmaster.com/en_US/tsm-website/what-happens-to-my-subscription-after-the-new-tsm-premium-plans-are-announced)) |
| Gold graph / dashboard | Gold over time, sales per day, top item; one forum poster lists "charts" as a minor loss when leaving. | [Goblins who aren't using TSM](https://us.forums.blizzard.com/en/wow/t/goblins-who-arent-using-tsm-what-are-you-using/1663483) |

Takeaway: the sticky features are rule-driven automation (groups/operations), crafting profit with real material cost, and a trustworthy ledger with per-item sale rate. Region data needs the desktop app and is out of scope for an addon-only plugin.

## 2. Complaints and gaps

TSM:
- Complexity and setup time: "overly complex and painful for daily AH usage" vs Auctionator as the "lightest possible set-up" ([Any TSM4 replacement?](https://us.forums.blizzard.com/en/wow/t/any-tsm4-replacement-addon/1592002), [Don't use TradeSkillMaster](https://us.forums.blizzard.com/en/wow/t/dont-use-tradeskillmaster/1680769)).
- Desktop app dependency: lost app connection, stale or wrong max prices, latency complaints.
- Reliability: frequent errors, a pop-up that cannot be hidden, crafting module buggy after Dragonflight, reposting items 100-200 times.
- Paywall: region data breadth, alerts and item-page graphs sit behind Gold/Platinum.
- Data capture depends on mail: purchases/sales are recorded only when the mail is collected ([price sources/support](https://support.tradeskillmaster.com/tsm-addon-ledger)).
- TSM had no confirmed Forever build before launch ([kami-labs](https://kami-labs.fr/en/addons-wow-forever/)); no later confirmation found.

Journalator ([issues](https://github.com/Auctionator/Journalator/issues)), open requests as of 2026-11-28:
- Account-wide tracking (#103), per-character toggle (#77), guild bank category (#108), manual entries (#99), cleanup of old data (#102).
- Time filters: "since last reset / current lockout" (#130), count items in a time range (#90), time played next to total sold (#132).
- Accuracy bugs: wrong buyout prices (#89), wrong AH purchase recorded (#134), quest expenses and Warband bank tab purchases not tracked (#95, #96), mass-open mail with TSM not recognised (#75).
- Forever support requested (#128, #131).
- No profit/cost-basis view; it is a raw ledger.

Auctionator: lightweight and the Forever default, but no mass posting by rule, no per-item profit, no cross-alt inventory or net worth. Handled by design: we stay a ledger plugin.

Gaps we can fill: realised per-item profit with cut, deposit and expiry losses; cost basis; account-wide wealth; time filters by reset; "what should I restock/relist" derived from our own sale history.

## 3. WoW: Forever

- Launched 2026-11-04, build 1.60.1, Interface 16001. It is Classic-era content on the modern Midnight client: Classic Era addons do not load, retail-style addons do ([kami-labs](https://kami-labs.fr/en/addons-wow-forever/), [warcrafttavern](https://www.warcrafttavern.com/forever/news/wow-forever-loads-your-retail-addons-keybinds/)). Warcraft Wiki's TOC page lists 16001 per kami-labs/search summary.
- Midnight restrictions apply: combat log closed to addons, "secret values" in combat (health, auras, spells). Economy APIs are not reported as restricted.
- Compatibility reported by guides: Auctionator compatible and recommended; TSM unverified at launch; Auctioneer broken.
- Addon scene on CurseForge (Forever builds): Goblinomics (ledger, vault, workshop, cost basis, imports TSM/Journalator; v1.3.1), Goldbook, GoldLedger (one download for Midnight 12.1.5 and Forever), Forever Ledger (per-character bag/bank value, gold per hour), Gold Forever, Torvin's Logbook, Mastercraft Forever, Forever Profession Master, Details!, DBM, Questie, XE QoL Forever. See [Goblinomics](https://www.curseforge.com/wow/addons/goblinomics-gold-economy-suite-and-tracker), [search results list](https://www.curseforge.com/wow/addons/forever-ledger).
- Goblinomics is the closest competitor and already covers cost basis, alts, workshop and net worth. Our differentiator must be Auctionator integration, own OHLC market data and tight per-item P/L, not breadth.
- Confirmed in game (per docs/research.md, 2026-11-28): modern `C_AuctionHouse`, `GetInboxInvoiceInfo`, Auctionator API v1 including `GetDisenchantPriceByItemID/ItemLink`.
- Discord/wiki: no public Forever wiki or Discord page was reachable.

## 4. API feasibility (modern client)

Warcraft Wiki API pages are thin and under maintenance; items marked (verify) rest on common addon behaviour and need an in-game probe with AHLedgerProbe.

| Need | API | Window needed | Cache strategy |
|---|---|---|---|
| Bag contents | `C_Container.GetContainerNumSlots/GetContainerItemInfo` (`itemID`, `stackCount`, `hyperlink`, `isBound`, `quality`) | No (bags) | Snapshot on `BAG_UPDATE_DELAYED`, store `{itemID: count}` per character |
| Bank / reagent bank / Warband bank contents | Same container calls with bank bag IDs; bank tabs via `C_Bank.FetchPurchasedBankTabData` (returns nil when bank not interactable) | Yes, bank open | Snapshot on `BANKFRAME_OPENED`/bank slot events; keep last snapshot with timestamp per character |
| Item count incl. bank | `C_Item.GetItemCount(item, includeBank, includeUses, includeReagentBank, includeAccountBank)` (account flag since 11.0.0) | Wiki silent on closed-bank behaviour (verify) | Use for current character live; still persist own snapshots for alts |
| Gold per character | `GetMoney()`, `PLAYER_MONEY` | No | Write on event and `PLAYER_LOGOUT` |
| Warband gold | `C_Bank.FetchDepositedMoney(Enum.BankType.Account)` (copper) | Reported to work in a forum thread without the bank; verify | Store with timestamp |
| Mail items and gold | `GetInboxNumItems`, `GetInboxItem`, `GetInboxItemLink`, `GetInboxInvoiceInfo` | Yes, mailbox open | Already used by the ledger; snapshot pending mail contents on `MAIL_INBOX_UPDATE` to count "in mail" holdings |
| Owned auctions | `C_AuctionHouse.QueryOwnedAuctions` (AllowedWhenUntainted), `GetNumOwnedAuctions`, `GetOwnedAuctionInfo`, event `OWNED_AUCTIONS_UPDATED` | Yes, AH open | Snapshot on event; store listed items (itemID, qty, buyout, time left) per character for net worth and "on AH" stock |
| Guild bank | `QueryGuildBankTab`, `GetGuildBankItemInfo`, money via `GetGuildBankMoney` | Yes, guild bank open (verify) | Snapshot per tab on `GUILDBANKBAGSLOTS_CHANGED`; low priority |
| Recipe list | `C_TradeSkillUI.GetAllRecipeIDs()` returns an empty table until the trade skill panel has been opened | Open once per profession per session | Persist recipeID list per character and profession on `TRADE_SKILL_SHOW` / `TRADE_SKILL_LIST_UPDATE` |
| Reagents per recipe | `C_TradeSkillUI.GetRecipeSchematic(recipeID, isRecraft)` returns `outputItemID`, `quantityMin/Max`, `reagentSlotSchematics[].reagents`, `quantityRequired`; 12.0.0 added reagent-quality helpers | Wiki does not say; usually works after data loads (verify without window) | Cache `{recipeID: {output, qty, reagents}}` in SavedVariables; recipes rarely change |
| Disenchant value | Auctionator `GetDisenchantPriceByItemID/ItemLink` (confirmed present) | No | Use it; no own loot tables needed |
| Mill / prospect value | No API; static item-to-output tables needed (Forever is Classic-era content, tables are small) | No | Ship a small static table, price outputs via Auctionator |
| Vendor price | `C_Item.GetItemInfo` sell price, Auctionator `GetVendorPriceBy...` | No | None needed |

Rules: wrap Auctionator calls in `pcall`; never touch protected AH functions from slash commands; do not scan the bank or guild bank automatically (open-window events only).

## 5. Ranked recommendations

Effort: S under 1 day, M 2-4 days, L about a week or more. Risk: feasibility.

| # | Feature | Why players want it | Fit (no overlap with Auctionator) | Effort | Risk | Kaneo |
|---|---|---|---|---|---|---|
| 1 | Cost basis and realised per-item profit: FIFO/avg cost from purchases and crafts; profit per sale after cut and deposit; lost deposits on expiry/cancel folded in | The Accounting feature people name; Journalator has none; core of TSM crafting guides | Perfect: pure ledger data we already hold | M | Low | AHL-10 |
| 2 | Per-item sale rate and "restock/relist" signal: your own sold/(sold+expired) over 7/30 days, time-to-sell, fed into Deals and a Auctionator shopping list via `CreateShoppingList` | TSM's `SaleRate` and snatch lists; Journalator users ask for item counts per time range (#90) | Strong: reads our history, writes Auctionator lists; no posting logic | S | Low | new (extends Deals/Items) |
| 3 | Alts inventory and net worth: per-character bags, bank, mail, owned auctions, gold, Warband gold; item tooltip line "alts own N"; time-stamped snapshots | TSM inventory tooltips and Journalator #103 account-wide tracking; competitor Forever Ledger/Goblinomics already ship it | Good: snapshots only, window-open events | M | Medium (bank/guild bank need open window, stale data) | AHL-22 |
| 4 | Crafting profit board: recipe reagents from cached schematics, cost from basis or Auctionator price, sell value from Auctionator/own OHLC, minus 5% cut; sort by profit and by sale rate | TSM crafting module, the most-used profit view; Goblinomics Workshop shows demand | OK: reads Auctionator prices, no queue/post logic; skip crafting queue to avoid TSM bloat | L | Medium (needs profession windows opened once; schematic access) | AHL-23 |
| 5 | Time filters and gold-per-period views: "since reset/lockout", this session, per day, plus gold graph over time per character and account | Journalator #130, #132; TSM dashboard/gold graph | Strong: extends Desk/Stats, our own recorder | S | Low | new |
| 6 | Journalator + TSM Accounting importer with dedupe and undo | Switchers want history kept; Goblinomics imports both | Good: lowers adoption friction | M | Low (format documented in docs/journalator-format.md; TSM export is CSV) | existing Journalator import task; extend to TSM CSV |
| 7 | Destroy-value hints: disenchant value via Auctionator API, mill/prospect via small static table; show in tooltip and Deals ("worth more disenchanted") | TSM Destroying and `Destroy` price source, a frequent flipping angle | Fits as tooltip/deal metric; no destroy queue | S-M | Low for DE, Medium for static tables | new |
| 8 | Group-lite tags: user tags items (e.g. "ore", "flip") and sees ledger/profit stats per tag; export tag as an Auctionator shopping list | The groups concept without operations; the most-missed TSM idea | Good if it stays reporting-only; automation would duplicate Auctionator/TSM | M | Low | new |

Not recommended: posting/undercut automation, mass posting, sniper, region price data (needs a desktop app), mailing/vendoring automation, guild bank sync beyond a later optional snapshot. These either overlap Auctionator or break the lightweight positioning that drives people away from TSM.

Suggested order: 1, 2, 5 (all data we already hold), then 3, then 6, 7, then 4 and 8.

## Sources

- TSM support and price sources: https://support.tradeskillmaster.com/custom-strings/which-price-sources-can-i-use-and-what-do-they-mean, https://support.tradeskillmaster.com/en_US/tsm-guides/written-guides, https://support.tradeskillmaster.com/tsm-addon-ledger
- Blizzard forums: https://us.forums.blizzard.com/en/wow/t/goblins-who-arent-using-tsm-what-are-you-using/1663483, https://us.forums.blizzard.com/en/wow/t/any-tsm4-replacement-addon/1592002, https://us.forums.blizzard.com/en/wow/t/dont-use-tradeskillmaster/1680769
- r/woweconomy weekly thread: https://libredd.it/r/woweconomy/comments/klkl4n/weekly_tradeskillmaster_thread/?sort=top
- Journalator issues: https://github.com/Auctionator/Journalator/issues
- Forever: https://kami-labs.fr/en/addons-wow-forever/, https://www.warcrafttavern.com/forever/news/wow-forever-loads-your-retail-addons-keybinds/
- Competitors: https://www.curseforge.com/wow/addons/goblinomics-gold-economy-suite-and-tracker, https://www.curseforge.com/wow/addons/forever-ledger, https://www.curseforge.com/wow/addons/goldbook
- API: https://warcraft.wiki.gg/wiki/API_C_Item.GetItemCount, https://warcraft.wiki.gg/wiki/API_C_TradeSkillUI.GetAllRecipeIDs, https://warcraft.wiki.gg/wiki/API_C_TradeSkillUI.GetRecipeSchematic, https://warcraft.wiki.gg/wiki/API_C_AuctionHouse.QueryOwnedAuctions, https://warcraft.wiki.gg/wiki/API_C_Container.GetContainerItemInfo, https://warcraft.wiki.gg/wiki/Category:API_systems/Bank, https://us.forums.blizzard.com/en/wow/t/how-do-i-get-the-gold-in-a-warband-bank/1879985

# AGBProbe

One-off in-game probes for WoW: Forever (Interface 16001). Settles open questions before the real AH Ledger addon is built. Every result goes to the SavedVariables file; chat echo is off by default (`/agbprobe chat on`).

## Install

Copy the `AGBProbe` folder into the Forever client's Interface/AddOns folder, then start the game and enable it on the character select addon list.

## Test script

1. Log in and run `/agbprobe api`.
2. Open the auction house. Post one non-stackable item (gear) and one stackable item or commodity (cloth, herb). Note the deposit shown in the UI.
3. Cancel one of your auctions.
4. Buy one cheap item and one cheap commodity.
5. Open your mailbox. Run `/agbprobe mail` after each type of mail has arrived: sale, expired, cancelled and purchase. Wait for them if needed. Run it again after opening the mail items.
6. Run `/agbprobe dump` to check entries were logged, then `/reload`.
7. Send the file `WTF/Account/<ACCOUNT>/SavedVariables/AGBProbe.lua`.

## Commands

`/agbprobe <topic>`. `all` runs api, rules, zone, guildbank, owned, mail and calendar in one go.

| Topic | What it logs |
|---|---|
| `api` | presence and `type()` of every API the ledger may use, the `ERR_AUCTION_*` strings, Auctionator API, build info, an `issecretvalue` self-test |
| `rules` | `Enum.GameRule` keys and which are active, `C_GameRules` functions, `GetRealmName`, `RegionalUniqueNamesEnabled` |
| `zone` | `GetZoneText`, `GetRealZoneText`, `GetSubZoneText`, `C_Map.GetBestMapForUnit` and the map name |
| `guildbank` | `GetGuildBankMoney` (open the bank first) |
| `owned` | every own auction from `GetOwnedAuctionInfo`, with the duration of your latest post |
| `mail` | per letter: header, subject, text, `GetInboxItemLink(i, 1)`, all 12 `GetInboxInvoiceInfo` returns |
| `loot` | every slot of the open loot window |
| `played` | calls `RequestTimePlayed` (the answer arrives as `TIME_PLAYED_MSG`) |
| `tradeskill` | with a profession window open: `C_TradeSkillUI` function names, base/child profession info (skill, max), `Enum.TradeskillRelativeDifficulty`, every key of `GetRecipeInfo` across known recipes (numeric thresholds?) with the `relativeDifficulty` tally, 5 sample recipes plus one transmute with `GetRecipeCooldown` and `GetSpellBaseCooldown`, and the classic `GetTradeSkillLine` / `GetTradeSkillInfo` / `GetTradeSkillRecipeLink` / `GetTradeSkillCooldown` returns |
| `ui` | the Activity page's state: view, group, which list it calls for, and per list its frame (shown, visible, rect, anchors with their targets' rects), header, rows and drawn rows; window, scale, skin, mode, combat; the last 60 breadcrumbs |
| `scan` | the newest scan-tap runs in `AGB_PROBE.scan` (last 30). Always on, listen only (never `ReplicateItems` or `SendBrowseQuery`): per AH visit the browse update and added counts, Auctionator's scan settings and which APIs exist; per Auctionator scan (EventBus start, complete, failed) the elapsed time, rows, field names, items, quantity and time-left bands; per `REPLICATE_ITEM_LIST_UPDATE` the replicate list's listings, items, bands and read cost. Rows are read 500 per frame. `scan read` reads the replicate list now; `scan config` prints Auctionator's scan settings |
| `calendar` | the clock (local, UTC, server, calendar time), seconds to the weekly and daily reset, raid lockouts (`GetSavedInstanceInfo`), Darkmoon tickets (currency 515), which `C_Calendar` / `C_DateAndTime` / `C_RaidLocks` functions exist; then, once the calendar data arrives (`CALENDAR_UPDATE_EVENT_LIST`, or after 5 s), one `calendar_event` per holiday, raid or system event that starts, ends or lasts one day in this month and the next three (holidays with `GetHolidayInfo`; at most 80; player and guild events only counted by type, so no names are saved), a `calendar_month` per month and a `calendar_read` summary. The calendar's viewed month is put back afterwards; a second run while one is pending is ignored |
| `glyphs` | glyph widths for the headless layout check (AGB-192): `GetStringWidth` of every printable ASCII glyph, the Latin-1 letters and signs (¡ to ÿ: the Spanish text) and the symbols the addon draws (– — … ▲ ▼ ● › ‹ ‘ ’ “ ” ≥ ≤ → ← ≈ №), in the game's font file, at the sizes of the game fonts the addon builds on and the base size ±2 (the Settings > Look text sizes). A glyph that measures 0 (not in the font) is left out. Saved to `AGB_PROBE.glyphs`, see below |
| `am`, `am tabs`, `am panels`, `am bags`, `am posts`, `am watch on\|off` | AuctionMaster next to the ledger (AGB-325), saved to `AGB_PROBE.am`, see below |
| `suffix <itemID or link>` | whether the Sniper's bare-key search lists every random-suffix version of an item (AGB-522), saved to `AGB_PROBE.suffix`, see below |
| `events` | which events registered on this client |
| `denext`, `denext epic`, `denext off` | the Disenchant button (AGB-291). Out of combat only: shows a button at the middle-lower screen that casts Disenchant (a spell action with the item as its target, not a macro, so a failed cast can never equip the item) on the lowest-quality uncommon or rare armor or weapon in the bags. The label names the pick with its quality and whether it is bound (hover for the tooltip). Items the Ledger marks Kept are skipped; epics are skipped unless you start it with `denext epic`. **You click it; the probe never does.** In combat the button is blanked and hidden, and it comes back with a fresh pick when combat ends. If the bags changed since the label was drawn, that click does nothing: the label moves to the new pick and only your next press casts on it. It logs `de_preclick` / `de_postclick` (with `blanked`), `de_target` (what was picked and skipped), the `UNIT_SPELLCAST_*` of the Disenchant cast, `de_loot_opened`, `de_result` (was the item consumed, bag diff), `de_error` (UI error text within 5 s of a click), `de_combat_blank` and `de_ADDON_ACTION_BLOCKED / FORBIDDEN`. After each cast it points at the next item (one press per cast, label first). `denext off` hides it |
| `day` | last 20 entries of the day-to-day stream `AGB_PROBE.day` (see below), with `GetTime()` |
| `dump`, `clear` | each topic dump (last 20 lines, with its run time and line count), then the last 20 log lines; `clear` wipes the log, the topic dumps and the day stream |
| `casts on`, `casts off` | log profession casts and their schematic and bag changes to the log (default off, AGB-282); plain `casts` shows the state |
| `chat on/off` | echo each logged entry to chat. Off by default; when on, login prints one line with the number of registered events |

Always on, no command: full-argument logging of `CHAT_MSG_MONEY / CURRENCY`, `LOOT_OPENED`, `TRADE_SKILL_*`, `ITEM_PURCHASED`, `COMMODITY_PURCHASE_SUCCEEDED / FAILED`, `AUCTION_HOUSE_AUCTION_CREATED`, `OWNED_AUCTIONS_UPDATED`, `TIME_PLAYED_MSG`, `GUILDBANK_UPDATE_MONEY`, `ADDON_RESTRICTION_STATE_CHANGED`, `ADDON_ACTION_FORBIDDEN`, `ADDON_ACTION_BLOCKED`, `CONFIRM_TALENT_WIPE`, and `CHAT_MSG_SYSTEM` lines that match an `ERR_AUCTION_*` string (the key is logged). Secret values are saved as `<secret>` and the secret argument positions are listed in `secret`. Extra dumps fire automatically: loot slots on `LOOT_OPENED`, npc faction and map id on `AUCTION_HOUSE_SHOW`, own auctions after a post, args of `StartCommoditiesPurchase` / `ConfirmCommoditiesPurchase` / `PlaceBid`. The saved log keeps the newest 2000 entries. Topic dumps (`/agbprobe api`, `mail`, `rules`, `zone`, `owned`, `loot`, `guildbank`, `tradeskill`, `calendar`, `glyphs`, `ui`) are saved apart from it in `AGB_PROBE.dumps[<topic>]` (`t` and `lines`, the latest run of each topic, at most 400 lines), so later events never push them out. Profession casts (AGB-282) are off by default because they filled the log within an hour: `/agbprobe casts on` logs player `UNIT_SPELLCAST_SENT / START / SUCCEEDED` for profession casts only (a known recipe, disenchant, mill, prospect, or any cast with reagents; combat and other spells are never logged), plus the schematic and the bag items that changed after each one (`cast_schematic`, `cast_bag_delta`). The day-to-day probes and the Disenchant button don't need it.

Day-to-day stream (AGB-2, always on, listen only): see "Day-to-day probes" below. It goes to `AGB_PROBE.day` (newest 1500, each entry with `GetTime()` as `gt` and `time()` as `t`), apart from the main log, with a per-session cap per category (`loot`, `trade`, `money`, `sale`, `sys`, `de`, `rules`; one `day_capped` entry when a cap is hit).

Activity list watchdog (`UIWatch.lua`, AHL-124): every second while the Activity page is open it checks that the list the page calls for is drawn when it has rows. If it is not drawn on two checks in a row, it logs one `ui_blank` entry (the `ui` snapshot with the reason) and prints one chat line. Run `/reload` before touching anything else so the file is saved. The breadcrumbs are kept in memory and saved only with a snapshot. They are page, trade, mode, view, group, Sessions, skin and text size changes, list shows, hides, sizes and row counts, window shows and sizes, refreshes and data changes, AH, mail, combat, scale, loading screens, item info loads, Lua errors and the ledger's chat messages.

## What to run and paste back

1. Log in. Run `/agbprobe all`, then `/agbprobe events`.
2. Open the auction house at a faction city, then again at Blackwater (Booty Bay, Gadgetzan or Everlook). Each open logs `ah_show` (npc faction, map id).
3. Post one item at each duration (2, 8, 24 h); after each post the own auctions are logged with the duration. Run `/agbprobe owned` once more.
4. Loot a mob, a gathering node and a container. Check `loot_slot` entries have a source.
5. Run `/agbprobe casts on`, then disenchant, mill and prospect one item each.
6. Craft one item (open the profession window first), then `/agbprobe casts off`.
7. Buy one item and one commodity. Cancel one auction.
8. Open the mailbox with sale, expired, cancelled and purchase invoices waiting. Run `/agbprobe mail` again after opening the items.
9. Open the guild bank, then run `/agbprobe guildbank`.
10. Run `/agbprobe played`.
11. Respec if a trainer offers it (logs `CONFIRM_TALENT_WIPE`).
12. Run `/agbprobe calendar` (best while the Darkmoon Faire is on, and once after the raids open on 9 Dec with a raid lockout).
13. Run `/agbprobe dump`, then `/reload`.
14. Send `WTF/Account/<ACCOUNT>/SavedVariables/AGBProbe.lua`.

## Day-to-day probes (AGB-2, 2026-12-09)

Settles what the day-to-day Ledger mode needs: the Disenchant macro (AGB-291), trade windows (AGB-284), what produced a loot window (AGB-289), money under a restriction and at purchases (AGB-288), and the first signal of a sale or expiry (AGB-297). Everything is listen only; the one thing that casts is the Disenchant button, and only when you click it. No names are saved: a trade partner is logged as `present` / `absent`, other players' GUIDs only as their type (creature and object GUIDs whole, with the npc id), chat lines only as the `ERR_` key (`secret` when the client hides the text).

What each part logs, all in `AGB_PROBE.day` (`kind` in brackets):

- Login (`day_loaded`): which of the APIs used exist, which `AUCTION_*` events the client lists (and through which `C_EventUtils` function), whether `GetMoney()` is a secret value at login. `/agbprobe events` shows which of the candidate events registered (the unregistered ones are the ones this client lacks).
- Trade (`trade_precast`, `TRADE_*`, `trade_cast`, `trade_message`, `trade_postcast`): between `TRADE_SHOW` and `TRADE_CLOSED` every `TRADE_*` event with `GetTradeTargetItemInfo(7)` and `GetTradePlayerItemInfo(7)` (every return, the enchant field included), `GetTradeTargetItemLink(7)`, both trade gold amounts and the item counts of slots 1-6; your `UNIT_SPELLCAST_SENT / SUCCEEDED` with spell id, name and what the target argument looks like (`secret`, `partner`, `target-slot7-item`, `player-slot7-item`, `other`, `none`); `ERR_TRADE_*` result lines (key). `trade_precast` lists your casts in the 60 s before the window opened and `trade_postcast` the successful casts in the 60 s after it closed (spell id, name, seconds, `portal` for Portal / Teleport / Ritual / Summon spells).
- Loot (`loot_ctx`, `gather_cast`): on `LOOT_READY` and `LOOT_OPENED` the last `UNIT_SPELLCAST_SUCCEEDED` within 5 s (`lastCast`, `recent`), the newest gathering cast within 120 s (Herb Gathering, Mining, Skinning, Fishing, Opening, also logged as `gather_cast` on each cast event), `IsFishingLoot()`, `GetLootSourceInfo` per slot (GUID type, quantity, npc id; `distinctGuids` and `sharedGuids` say whether two slots name the same source), the target's GUID type and whether it is dead, zone, subzone and map id.
- Money (`PLAYER_ENTERING_WORLD`, `LOADING_SCREEN_*`, `ADDON_RESTRICTION_STATE_CHANGED`, `GOSSIP_CONFIRM`, `CONFIRM_TALENT_WIPE`, ...): `GetMoney()` and `moneySecret` at each of those. `GOSSIP_CONFIRM` (all args) and `CONFIRM_TALENT_WIPE` open a two-minute watch: each `PLAYER_MONEY` in it logs `money_watch_change` (before, after, delta), the watch ends with `money_watch_end`, `popup` names the `StaticPopup_Show` dialogs shown in it. Other possible respec or dual-spec events (`ACTIVE_TALENT_GROUP_CHANGED`, `PLAYER_TALENT_UPDATE`, `CHARACTER_POINTS_CHANGED`, `LEARNED_SPELL_IN_TAB`, ...) are logged with the money before and now.
- Sales (`OWNED_AUCTIONS_UPDATED`, `AUCTION_*`, `system_msg`, `MAIL_*`, `UPDATE_PENDING_MAIL`, `hasnewmail_change`): each `OWNED_AUCTIONS_UPDATED` with the diff of your own auctions against the last snapshot (`vanished`, `added`, `statusChanged`, with the seconds since the last snapshot, so a diff after reopening the AH shows what changed while away); every `AUCTION_*` event the client has except scan noise; `CHAT_MSG_SYSTEM` lines matching an `ERR_AUCTION_*` string as a key only, other secret system lines in category `sys` as `secret=true`; mail events, and a 2 s poll of `HasNewMail()` logging changes. Each `sale` entry carries `newMail`. There is no known event for an undercut; the log shows whether anything arrives for one.
- Login rules (AGB-595, `rules_read`, `rules_end`): from the probe's load until 20 s after each `PLAYER_ENTERING_WORLD`, the PvP, RP and Hardcore game rules (`true`, `false`, or `none` / `error` / `secret`), the ruleset the ledger takes from them, `GetRealmName()` (the ruleset name, or `other`, `empty`, `secret`) and the player name's shape (`full`, `first`, `empty`), read every 0.1 s: one entry at `ADDON_LOADED`, `PLAYER_LOGIN` and each `PLAYER_ENTERING_WORLD`, and one per change. Reads before `PLAYER_LOGIN` are logged at it, each with its own `readGt`. `rules_end` gives the realm of the ledger's saved key and `splitNames`, how many names its gold store has on two rulesets. No names are saved.

Script, in this order. Write down the wall-clock time of each step you do, next to the step.

1. Log in, run `/agbprobe chat on` (so you can see entries as they happen), then `/agbprobe events` and note the two lines it prints. Check `/agbprobe day` shows `day_loaded`.
2. Disenchant (AGB-291): put two or three spare uncommon or rare armor or weapon pieces in the bags (Enchanting known; none of them marked Kept). Out of combat run `/agbprobe denext`; the button names its pick with quality and bound state. Click it yourself and let the cast and loot finish. Check it moved to the next item, then click it again, and once more. Once, move an item in the bags before a click: that click should do nothing and the label should change. Start a fight (or let something aggro you) and check the button disappears, then returns when it ends. Run `/agbprobe denext off`. Note: did the item go in the cast, did the loot window open, did a failed cast (try one while moving) leave the item unequipped, did you see any "action blocked" message?
3. Trade (AGB-284), with a friend or your own alt. (a) Trade an item for nothing, then cancel; (b) a gold-only trade, accepted; (c) an enchanter casts an enchant on an item you put in the "will not be traded" slot (slot 7), you accept: do it once as the customer and once as the enchanter if you can; (d) a warlock's Ritual of Summoning or a mage's portal within a minute before and after a trade window.
4. Loot (AGB-289), two of each, `/agbprobe chat on` still on: kill and loot a mob; skin a mob; mine a node; pick an herb; open a chest or lockbox; fish for three catches; open a lootable bag or box from your bags; loot a mob you did not target (a corpse next to the one you target); loot once with Auto Loot on and once off.
5. Money (AGB-288): enter a dungeon or raid, and take a portal or flight (loading screens); fight something in a dungeon and out of it, so `ADDON_RESTRICTION_STATE_CHANGED` fires. At a class trainer open the dual-spec offer and respec option: click the gossip option and answer the popup (accept only if you want to buy; cancelling is also useful). Run `/agbprobe day` right after to see `GOSSIP_CONFIRM` and the money before and after.
6. Sales (AGB-297): post three or four auctions (2 h, one of them cheap enough to sell) and then stay logged in away from the AH and the mailbox until one sells and one expires or, faster, have an alt buy one. Do not open the mailbox when the sale line shows; write down the time you see the sale line (or the mail icon), the time you open the mailbox, and the time you collect the money. Once more with the AH window open while the item sells, and once with an alt undercutting one of your listings (reopen the AH afterwards and note what changed).
7. `/agbprobe day`, `/reload`, then send `WTF/Account/<ACCOUNT>/SavedVariables/AGBProbe.lua`, with your notes and the times.

## Glyph widths for the layout check

The headless layout check (`playground/wow/render.lua`, `tests/layout_*.lua`) measures text with a Palatino table scaled by 1.08, because Friz Quadrata (`FRIZQT__.TTF`) is in the client's CASC archive, not a loose file. `glyphs` measures the real thing.

1. In game, with the addon's Settings > General > Look > Font on "Game default" (the probe measures the game's own font file), run `/agbprobe glyphs`, then `/reload` so the file is saved.
2. From the repo root: `lua5.1 scripts/glyphs_from_probe.lua "<WTF>/Account/<ACCOUNT>/SavedVariables/AGBProbe.lua"`. It writes `playground/wow/glyphs_client.lua` (font file, build, and the width of each glyph in thousandths of an em at each measured size).
3. Commit that file. While it exists the layout checks use it (the nearest measured size, Palatino x 1.08 for any glyph it lacks); delete it to go back to the estimate. The browser playground measures with the page's own font and ignores it.
4. Run `scripts/test.sh tests/layout_known.lua tests/layout_scan.lua tests/layout_sweep.lua` and fix or list what the real widths now show.

## AuctionMaster next to the ledger (AGB-325)

`AuctionMaster.lua` reads and listens only; it sends no AH query. Results in `AGB_PROBE.am`:

- `login` (always): `AuctionMaster`, its `API` functions (`GetUsualPrice` included?) and `AuctionMasterData` when this file loads (after the ledger's file) and at `PLAYER_LOGIN`, then 10 s later; its version; which of AuctionMaster, its Data addons, Auctionator, the ledger, Baganator, BetterBags and Bagnon are loaded.
- `posts` (always): per `PostItem` / `PostCommodity` call, the addon whose code made it (the first addon folder on the call stack: `AuctionMaster`, `Auctionator`, `Blizzard_AuctionHouseUI`), and 5 s later how many ledger postings of that item appeared for how many post calls (`once` = one each).
- `/agbprobe am`: the API now, and what `GetUsualPrice`, `GetMarketPrice`, `GetLowestPrice`, `GetDataAge`, `GetAvailableQuantity` answer for Linen Cloth, Copper Ore and Silk Cloth (`prices`).
- `/agbprobe am tabs` (AH open): every tab button along the AH window's bottom edge with its text, rect, level and strata (the Ledger reopen tab marked `ours`), and each overlapping pair with which one is drawn on top.
- `/agbprobe am panels` (AH open, ledger side panel shown): every frame lying on the side panel (the outermost of each branch), its size of overlap and whether it is drawn over the panel.
- `/agbprobe am bags` (bags open): per item button with a ledger bag badge, every frame on it that covers the badge (level above the button, rect), per bag frame, with the badge corner and AuctionMaster's `bagIcons` and `bagIconSize` settings.
- `/agbprobe am watch on|off`: every AH query (`SendSearchQuery`, `SendSellSearchQuery`, `SendBrowseQuery`, `ReplicateItems`, ...) with the addon that sent it, and the throttle (`AUCTION_HOUSE_THROTTLED_MESSAGE_*`), results and AH error events (`watch.log`, newest 1500). `/agbprobe am watch` prints calls per addon, overlaps (a query sent while another addon's waits for its answer), queued and dropped messages. Stays on across `/reload` until turned off.
- `/agbprobe am posts`: the last five posts.

## Random-suffix search (AGB-522)

The Sniper and Mass buy search gear with `C_AuctionHouse.MakeItemKey(itemID)` alone. `/agbprobe suffix <itemID or shift-clicked link>`, AH open, sends two queries: a browse by the item's base name (the versions the AH lists, by `itemKey.itemSuffix`) and the bare-key search exactly as the Sniper sends it, read by the key each results event names. It prints and saves (`AGB_PROBE.suffix`, newest 20) the verdict: `all` (every listed version came back), `some`, `none`, `none-listed`, `browse-empty`, `closed`, with the missing suffixes, every results event (key, seconds after the query) and up to 60 rows (suffix, item level, the link's suffix field, quantity, buyout). A row's version is its `itemKey.itemSuffix`, or its link's suffix field when the key has none.

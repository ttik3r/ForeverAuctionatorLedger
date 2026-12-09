# AHLedgerProbe

One-off in-game probes for WoW: Forever (Interface 16001). Settles open questions before the real AH Ledger addon is built. Every result goes to the SavedVariables file; chat echo is off by default (`/ahlprobe chat on`).

## Install

Copy the `AHLedgerProbe` folder into the Forever client's Interface/AddOns folder, then start the game and enable it on the character select addon list.

## Test script

1. Log in and run `/ahlprobe api`.
2. Open the auction house. Post one non-stackable item (gear) and one stackable item or commodity (cloth, herb). Note the deposit shown in the UI.
3. Cancel one of your auctions.
4. Buy one cheap item and one cheap commodity.
5. Open your mailbox. Run `/ahlprobe mail` after each type of mail has arrived: sale, expired, cancelled and purchase. Wait for them if needed. Run it again after opening the mail items.
6. Run `/ahlprobe dump` to check entries were logged, then `/reload`.
7. Send the file `WTF/Account/<ACCOUNT>/SavedVariables/AHLedgerProbe.lua`.

## Commands

`/ahlprobe <topic>`. `all` runs api, rules, zone, mastercraft, guildbank, owned, mail and calendar in one go.

| Topic | What it logs |
|---|---|
| `api` | presence and `type()` of every API the ledger may use, the `ERR_AUCTION_*` strings, Auctionator API, build info, an `issecretvalue` self-test |
| `rules` | `Enum.GameRule` keys and which are active, `C_GameRules` functions, `GetRealmName`, `RegionalUniqueNamesEnabled` |
| `zone` | `GetZoneText`, `GetRealZoneText`, `GetSubZoneText`, `C_Map.GetBestMapForUnit` and the map name |
| `mastercraft` | Mastercraft folder name, loaded flag, version, SavedVariables names, every `Mastercraft*` global, top-level keys of `MastercraftDB` |
| `guildbank` | `GetGuildBankMoney` (open the bank first) |
| `owned` | every own auction from `GetOwnedAuctionInfo`, with the duration of your latest post |
| `mail` | per letter: header, subject, text, `GetInboxItemLink(i, 1)`, all 12 `GetInboxInvoiceInfo` returns |
| `loot` | every slot of the open loot window |
| `played` | calls `RequestTimePlayed` (the answer arrives as `TIME_PLAYED_MSG`) |
| `tradeskill` | with a profession window open: `C_TradeSkillUI` function names, base/child profession info (skill, max), `Enum.TradeskillRelativeDifficulty`, every key of `GetRecipeInfo` across known recipes (numeric thresholds?) with the `relativeDifficulty` tally, 5 sample recipes plus one transmute with `GetRecipeCooldown` and `GetSpellBaseCooldown`, and the classic `GetTradeSkillLine` / `GetTradeSkillInfo` / `GetTradeSkillRecipeLink` / `GetTradeSkillCooldown` returns |
| `ui` | the Activity page's state: view, group, which list it calls for, and per list its frame (shown, visible, rect, anchors with their targets' rects), header, rows and drawn rows; window, scale, skin, mode, combat; the last 60 breadcrumbs |
| `scan` | the newest scan-tap runs in `AHLEDGER_PROBE.scan` (last 30). Always on, listen only (never `ReplicateItems` or `SendBrowseQuery`): per AH visit the browse update and added counts, Auctionator's scan settings and which APIs exist; per Auctionator scan (EventBus start, complete, failed) the elapsed time, rows, field names, items, quantity and time-left bands; per `REPLICATE_ITEM_LIST_UPDATE` the replicate list's listings, items, bands and read cost. Rows are read 500 per frame. `scan read` reads the replicate list now; `scan config` prints Auctionator's scan settings |
| `calendar` | the clock (local, UTC, server, calendar time), seconds to the weekly and daily reset, raid lockouts (`GetSavedInstanceInfo`), Darkmoon tickets (currency 515), which `C_Calendar` / `C_DateAndTime` / `C_RaidLocks` functions exist; then, once the calendar data arrives (`CALENDAR_UPDATE_EVENT_LIST`, or after 5 s), one `calendar_event` per holiday, raid or system event that starts, ends or lasts one day in this month and the next three (holidays with `GetHolidayInfo`; at most 80; player and guild events only counted by type, so no names are saved), a `calendar_month` per month and a `calendar_read` summary. The calendar's viewed month is put back afterwards; a second run while one is pending is ignored |
| `glyphs` | glyph widths for the headless layout check (FAL-192): `GetStringWidth` of every printable ASCII glyph and the symbols the addon draws (· – — … × ▲ ▼ ● › ’ ≥ ≤ → ≈), in the game's font file, at the sizes of the game fonts the addon builds on and the base size ±2 (the Settings > Look text sizes). Saved to `AHLEDGER_PROBE.glyphs`, see below |
| `events` | which events registered on this client |
| `dump`, `clear` | last 20 log lines; wipe the log |
| `chat on/off` | echo each logged entry to chat. Off by default; when on, login prints one line with the number of registered events |

Always on, no command: full-argument logging of `CHAT_MSG_MONEY / CURRENCY`, `LOOT_OPENED`, player `UNIT_SPELLCAST_SENT / START / SUCCEEDED` for profession casts only (a known recipe, disenchant, mill, prospect, or any cast with reagents; combat and other spells are never logged), `TRADE_SKILL_*`, `ITEM_PURCHASED`, `COMMODITY_PURCHASE_SUCCEEDED / FAILED`, `AUCTION_HOUSE_AUCTION_CREATED`, `OWNED_AUCTIONS_UPDATED`, `TIME_PLAYED_MSG`, `GUILDBANK_UPDATE_MONEY`, `ADDON_RESTRICTION_STATE_CHANGED`, `ADDON_ACTION_FORBIDDEN`, `ADDON_ACTION_BLOCKED`, `CONFIRM_TALENT_WIPE`, and `CHAT_MSG_SYSTEM` lines that match an `ERR_AUCTION_*` string (the key is logged). Secret values are saved as `<secret>` and the secret argument positions are listed in `secret`. Extra dumps fire automatically: loot slots on `LOOT_OPENED`, schematic and the bag items that changed (not the whole bag) after a profession cast, npc faction and map id on `AUCTION_HOUSE_SHOW`, own auctions after a post, args of `StartCommoditiesPurchase` / `ConfirmCommoditiesPurchase` / `PlaceBid`. The saved log keeps the newest 2000 entries.

Activity list watchdog (`UIWatch.lua`, AHL-124): every second while the Activity page is open it checks that the list the page calls for is drawn when it has rows. If it is not drawn on two checks in a row, it logs one `ui_blank` entry (the `ui` snapshot with the reason) and prints one chat line. Run `/reload` before touching anything else so the file is saved. The breadcrumbs are kept in memory and saved only with a snapshot. They are page, trade, mode, view, group, Sessions, skin and text size changes, list shows, hides, sizes and row counts, window shows and sizes, refreshes and data changes, AH, mail, combat, scale, loading screens, item info loads, Lua errors and the ledger's chat messages.

## What to run and paste back

1. Log in. Run `/ahlprobe all`, then `/ahlprobe events`.
2. Open the auction house at a faction city, then again at Blackwater (Booty Bay, Gadgetzan or Everlook). Each open logs `ah_show` (npc faction, map id).
3. Post one item at each duration (2, 8, 24 h); after each post the own auctions are logged with the duration. Run `/ahlprobe owned` once more.
4. Loot a mob, a gathering node and a container. Check `loot_slot` entries have a source.
5. Disenchant, mill and prospect one item each.
6. Craft one item (open the profession window first).
7. Buy one item and one commodity. Cancel one auction.
8. Open the mailbox with sale, expired, cancelled and purchase invoices waiting. Run `/ahlprobe mail` again after opening the items.
9. Open the guild bank, then run `/ahlprobe guildbank`.
10. Run `/ahlprobe played`.
11. Respec if a trainer offers it (logs `CONFIRM_TALENT_WIPE`).
12. Run `/ahlprobe calendar` (best while the Darkmoon Faire is on, and once after the raids open on 9 Dec with a raid lockout).
13. Run `/ahlprobe dump`, then `/reload`.
14. Send `WTF/Account/<ACCOUNT>/SavedVariables/AHLedgerProbe.lua`.

## Glyph widths for the layout check

The headless layout check (`playground/wow/render.lua`, `tests/layout_*.lua`) measures text with a Palatino table scaled by 1.08, because Friz Quadrata (`FRIZQT__.TTF`) is in the client's CASC archive, not a loose file. `glyphs` measures the real thing.

1. In game, with the addon's Settings > Look > Font on "Game default" (the probe measures the game's own font file), run `/ahlprobe glyphs`, then `/reload` so the file is saved.
2. From the repo root: `lua5.1 scripts/glyphs_from_probe.lua "<WTF>/Account/<ACCOUNT>/SavedVariables/AHLedgerProbe.lua"`. It writes `playground/wow/glyphs_client.lua` (font file, build, and the width of each glyph in thousandths of an em at each measured size).
3. Commit that file. While it exists the layout checks use it (the nearest measured size, Palatino x 1.08 for any glyph it lacks); delete it to go back to the estimate. The browser playground measures with the page's own font and ignores it.
4. Run `scripts/test.sh tests/layout_known.lua tests/layout_scan.lua tests/layout_sweep.lua` and fix or list what the real widths now show.

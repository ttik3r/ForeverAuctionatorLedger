# Services pages Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** One Services page per offer (Enchanting, Water and food, Portals, Summons, Lockboxes) under Helpers > Services, each with its tips and a price list the player posts to Trade (FAL-523).

**Architecture:** Trades record what each service was (portal spell, lockbox item, conjured items). A new recorder keeps which service spells each character knows and its Lockpicking skill. `Ledger/Services.lua` grows a `page` argument; `UI/HelpersServices.lua` gets a sub-tab row and builds every page from one layout.

**Tech Stack:** Lua 5.1, WoW: Forever client API (Interface 16001, a Classic-era realm); offline tests `scripts/test.sh` (`tests/run.lua`, `tests/ui_smoke.lua`, the playground mock client).

**Spec:** `docs/superpowers/specs/2026-12-14-services-pages-design.md`

## Global Constraints

- Three pull requests into `next`, in order: capture (Tasks 1-3), model (Task 4), pages (Tasks 5-7). Each branches from `origin/next` after the previous one merged.
- Nothing posts to chat without the player's press: `Sv.PostToTrade` stays the only sender, called only from Post to Trade.
- Enchant rows keep numeric keys (`settings.serviceTips[spellID]`, `settings.servicePost[spellID]`); new rows use string keys. No settings migration.
- Every new `L[...]` key gets esES, ruRU, zhCN and zhTW text (`tests/locales.lua`).
- Before PR 3: merge `origin/release/0.1.6` (FAL-529 removes the No service card and `Summary.noService`) unless next has it.
- Checks per PR: the covering `scripts/test.sh tests/<file>.lua`, `scripts/changelog.sh check`, `luac -p` on touched Lua; PR 3 adds `tests/ui_smoke.lua`, `lua5.1 scripts/real_smoke.lua --layout-only` (default and `FAL_LOCALE=zhCN`) and the playground.

## Review Focus

- A trade with water and food both handed over: one record, `conjured` holds both, the key is the larger stack's item (Task 1, Task 4).
- A portal cast after the trade completed tags the written record with the spell; a closed trade that completes later takes the tag back, spell included (Task 1).
- A lockbox in slot 7 with no Pick Lock cast (the partner just showed it): no `item` on the record (Task 1).
- A character with no class read and no known spells but old portal tips: the Portals page still shows (Task 4).
- Post to Trade on the Portals page with enchants ticked: only portal rows go out (Task 4, Task 6).

---

## PR 1: Capture

### Task 1: The trade tracker keeps the service's details

**Files:**
- Modify: `ForeverAuctionatorLedger/Source/Ledger/Other.lua` (`O.NewTradeTracker`, statics at lines 381-421)
- Modify: `ForeverAuctionatorLedger/Source/Recorder/OtherGold.lua` (`offersConjured`, `readTrade`, `onServiceCast`)
- Test: `tests/services.lua` (Capture section), `tests/capture_more.lua` (recorder through events, line 754+)

**Interfaces:**
- Produces: `t:Items(playerItems, targetItems, conjured)` with `conjured = { [itemID] = count }` or nil; `t:Lock(itemID)`; `t:Cast(kind, now, spellID)`. Records gain `spell` (portal), `item` (lockpick), `conjured` (conjure).
- Produces: public `O.PORTAL_IDS`, `O.SUMMON_ID = 698`, `O.LOCKPICK_ID = 1804`, `O.CONJURE_SPELLS`, `O.LOCKBOXES`; `O.CONJURED[22895] = true`.

- [ ] **Step 1: Failing tests in `tests/services.lua`**
  - Portal: `Show; Money(0,500); Cast("portal", t, 11416)` → `service == "portal"`, `spell == 11416`. Cast after `Complete` within the window → the written record gets `spell`. Pending snap (closed, not completed) then completes → the earlier record's `service` and `spell` are both nil.
  - Lockbox: `Lock(4636)` + `Cast("lockpick", t, 1804)` → `item == 4636`; `Lock(4636)` with no cast → `service == nil`, `item == nil`. Cast after completion → `item` from that trade.
  - Conjure: `Items(1, 0, { [8079] = 20, [8076] = 10 })` → `service == "conjure"`, `conjured[8079] == 20`, `conjured[8076] == 10`; a later `Items(0, 0, nil)` reading keeps it; a portal cast wins and leaves no `conjured`.
  - Statics: every `O.CONJURE_SPELLS` value is in `O.CONJURED`; `O.CONJURED[22895] == true`; `O.LOCKBOXES` skills never fall; `O.CONJURE_SPELLS[28612] == 22895`.
  - Update the existing `Items(1, 0, true)` calls to tables.
- [ ] **Step 2: Failing test in `tests/capture_more.lua`**: mock `GetTradePlayerItemLink(i)`/`GetTradePlayerItemInfo(i)` (3rd return the count) with Conjured Crystal Water ×20 in slot 1 → the record's `conjured[8079] == 20`; `GetTradeTargetItemLink(7)` = a Strong Iron Lockbox link plus `ucast(1804)` → `item == 4636`; `ucast(11416)` after a trade → `spell == 11416`.
- [ ] **Step 3: Run** `scripts/test.sh tests/services.lua tests/capture_more.lua` → FAIL on the new asserts.
- [ ] **Step 4: Implement.** Tracker keeps `a.castSpell`, `a.lock`, `a.conjured`; `finalize` writes `spell` (enchant spell or portal spell), `item` (lockpick), `conjured` (a copy, conjure only); `Cast` on `last.recs` writes the spell or lock item with the service, and the tentative reset clears them. `offersConjured()` returns the `{ [id] = count }` table or nil; `readTrade` calls `trade:Lock(id)` from `GetTradeTargetItemLink(7)`; `onServiceCast` passes `spellID`. Static tables per the spec: conjure ranks 5504-6127/10138-10140/37420/27090 (water), 587-6129/10144/10145/28612/33717 (food), 42955/42956 (refreshment); lockboxes 4632 (1), 4633 (25), 4634 (70), 4636 (125), 4637 (175), 4638/5758/5759/5760 (225).
- [ ] **Step 5: Run** the two files → PASS. Commit.

### Task 2: What each character can offer

**Files:**
- Create: `ForeverAuctionatorLedger/Source/Recorder/Services.lua` (after `Recorder/OtherGold.lua` in the `.toc`)
- Modify: `ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc`, the 4 locales (`L["Lockpicking"]`)
- Test: `tests/services.lua`

**Interfaces:**
- Produces: `A.ServiceRecorder.Record()`; `db.serviceSpells[char] = { [spellID] = true }`; `db.lockpicking[char] = number`.

- [ ] **Step 1: Failing test**: stub `IsPlayerSpell` to know 10140, 11416, 1804; `GetNumSkillLines`/`GetSkillLineInfo` listing "Lockpicking" rank 140 → `serviceSpells[CHAR]` is exactly `{10140, 11416, 1804}`; `lockpicking[CHAR] == 140`. Unlearn 11416 and record again → gone. No Pick Lock → no `lockpicking` write. No matching line → `lockpicking` unchanged.
- [ ] **Step 2: Implement** `Record()` (IsPlayerSpell, else IsSpellKnown, pcall'd; skip unreadable results) and register `PLAYER_ENTERING_WORLD`, `SPELLS_CHANGED`, `LEARNED_SPELL_IN_TAB`, `SKILL_LINES_CHANGED`.
- [ ] **Step 3: Run** `scripts/test.sh tests/services.lua tests/locales.lua` → PASS. Commit.

### Task 3: The new tables follow the character keys

**Files:**
- Modify: `ForeverAuctionatorLedger/Source/Core/DB.lua` (defaults line 49, `merge` line 447, `rename` line 533, migration line 877, `ApplyData` line 1036, `EraseRecords` line 1194)
- Test: the DB key-repair and realm-rename tests (`tests/db_keys.lua` or the file that asserts `knownRecipes` moves: `rg -l "knownRecipes" tests`)

- [ ] **Step 1: Failing test**: a bad key and a renamed realm move `serviceSpells` (union) and `lockpicking` (the higher); `EraseRecords` and `ApplyData` keep both.
- [ ] **Step 2: Implement** with the existing combiners (`unionTrue`, `laterTime`).
- [ ] **Step 3: Run** that test file and `tests/services.lua` → PASS. Changelog fragment (`fixed`: conjured Cinnamon Rolls count as a service; the capture itself is invisible). Commit, PR 1.

## PR 2: Model

### Task 4: `Ledger/Services.lua` per page

**Files:**
- Modify: `ForeverAuctionatorLedger/Source/Ledger/Services.lua`, the 4 locales
- Test: `tests/services.lua`

**Interfaces:**
- Consumes: Task 1's record fields and statics; Task 2's `db.serviceSpells`, `db.lockpicking`; `db.classes`.
- Produces: `Sv.PAGES` (ordered keys `overview, enchant, conjure, portal, summon, lockpick`); `Sv.PageLabel(page)`; `Sv.Summary(db, range, char, now, page)`; `Sv.Pages(db, char, now)`; `Sv.PriceList(db, char, priceOf, now, page)` rows `{ key, name, mats, tip, charge }` (enchant rows also keep `spellID`); `Sv.SetTip(key, copper)`, `Sv.SetTicked(key, on)`; `Sv.PostText(rows, ticked, maxLen, page)`.

- [ ] **Step 1: Failing tests**: row keys (`portal:11416`, `conjure:8079` for the larger stack, ties the lower ID, `lockpick:4636`, `summon`); old records under the bare key and out of row averages; Overview `byService` one entry per page; `Pages` by class, known spells and tips on record; `PriceList` per page (Rune of Portals 17032 at `priceOf`, mats 0 for conjure/summon/lockpick, lockboxes up to `db.lockpicking`, all while unknown); `PostText` per page prefix and the portal place ("Portals: Stormwind 5s"); enchant `SetTip(7418, ...)` still read.
- [ ] **Step 2: Run** `scripts/test.sh tests/services.lua` → FAIL.
- [ ] **Step 3: Implement.** `page == nil` keeps today's enchant-only `PriceList` callers working until Task 5 moves them.
- [ ] **Step 4: Run** → PASS. Commit, PR 2 (no player change: no fragment).

## PR 3: Pages

### Task 5: The sub-tab row and the page layout

**Files:**
- Modify: `ForeverAuctionatorLedger/Source/UI/HelpersServices.lua`, `ForeverAuctionatorLedger/Source/Core/Settings*.lua` (`servicesPage` in `SE.NO_CONTROL`), the 4 locales
- Test: `tests/ui_smoke.lua` (Services section), `tests/layout_sweep.lua`

**Interfaces:**
- Consumes: Task 4's API.
- Produces: `obj.pageTabs[key]` (switch-style buttons), `obj.page` (current key), `obj:SetPage(key)`.

- [ ] **Step 1: Failing ui_smoke checks** through clicks: a mage with no enchants sees Overview, Water and food, Portals; clicking Portals shows its rows; Overview's Service row click opens that page; a warrior picked in Filters sees Overview only; the page survives a reload of the tab (`settings.servicesPage`).
- [ ] **Step 2: Implement**: the sub-tab row under the switch row; one layout per page (cards, rows list + feed, price list + Post to Trade); Overview without a price list, its feed full width; the first column's title and Mats now per page.
- [ ] **Step 3: Run** `scripts/test.sh tests/ui_smoke.lua` → PASS; add every page to `tests/layout_sweep.lua`.

### Task 6: Prices and Post to Trade per page

- [ ] **Step 1: Failing ui_smoke checks**: a tip typed on Portals changes that row's charge only; Post to Trade on Portals sends "Portals: ..." with only the portal rows (enchants ticked too).
- [ ] **Step 2: Implement** the per-page edit and tick keys and the page-aware post.
- [ ] **Step 3: Run** → PASS. Commit.

### Task 7: Help, docs, journey, changelog

- [ ] One help spec per page and Overview's (`obj.helpSpec` follows the page; the host reads it on hover).
- [ ] `docs/features.md` Services paragraph; `docs/superpowers/specs/2026-12-13-services-design.md` points to the new spec.
- [ ] Journey `tests/release/journeys/fal-523-services-pages.lua`: a mage's portal and water tips, a rogue's lockbox tip, each on its page and row; prices set; posts per page.
- [ ] Changelog fragment `added`, `fal-523-services-pages`.
- [ ] Run the PR 3 checks from Global Constraints → all green. PR 3.

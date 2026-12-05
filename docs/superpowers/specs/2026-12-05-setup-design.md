# Setup page (AHL-189)

A first-time setup page in the main window. It shows on a fresh install, when the player switches to a new blank profile, and after Reset everything I made. Mockup: `sandbox/setup/a.html` (variant A, chosen 2026-12-05).

## When it opens

| Trigger | How |
|---|---|
| First login with the addon (`settings.setupDone` is nil) | login hook calls `A.Profiles.CheckSetup()` a few seconds after `PLAYER_LOGIN`, once the window can be built; in combat it waits for `PLAYER_REGEN_ENABLED` |
| Switch to a blank profile | `P.Switch` → `P.CheckSetup()` (exists) |
| Reset everything I made... | Settings > Data & backups > Danger → `SE.ResetNow(true)` clears `setupDone`, then `P.CheckSetup()` (Reset settings keeps it) |
| `/ahl setup` | `UI.OpenSetup()` |
| Settings > General > Profiles, *Run setup again* | `UI.OpenSetup()`; a third button after *New blank profile...* and *New copy of this profile...* |

Saves from before v4 are marked set up by the v4 migration (exists), so updating players do not see it. Setup shows once per profile: after Finish or Skip `setupDone` is set and `CheckSetup` does not open it again.

## Steps

The window shows the setup page with the nav tabs, cog, gold readout, Filters and range hidden. Title: "Forever Auctionator Ledger - Setup". The stops row sits where the nav was: **Mode · Alts · Add-ons · Data · Start**, each dot empty, current (ring) or done (filled). A step that is skipped is left out of the row.

Each answer applies at once (the window behind already reflects it). Imports run only at Start.

1. **Mode.** Two cards, a click is the answer (keys 1 and 2 too). Number keys count only while the mouse is on the window and no edit box has the keyboard, so action-bar keys stay with the game.
   - *Ledger* (badge "Most players"): "A record of your auction house gold." Bullets: What you sold, bought, posted and lost · Gold from mail · Profit per item. A mini nav strip: Ledger, Activity, Market, Stats.
   - *Goblinomics*: "The Ledger plus gold-making tools." Bullets: Price advice for what you post · What to buy, craft and disenchant · Sniper, restock and vendor lists. Mini nav strip: the real Goblinomics tabs, Ledger, Plan, Market, Activity, Sniper, Crafts… (there is no Home page; Plan replaced it, and Restock is not a tab).
   - Note: "Switch any time with the goblin logo on the window."
   - On a profile that is not the only one (any other profile exists): a line under the cards, "Or copy the settings of:" with one button per other profile. A click copies that profile's settings into this one (as *New copy* does), marks it set up and closes setup. This is the "ask or copy" answer for new profiles.
   - Applies `A.Mode.Set(pro)`.
2. **Alts.** Skipped when the ledger knows no other character on this realm (`A.MailHelper.Alts(db)` is empty).
   - Two rows: "Who sells on the auction house?" and "Who disenchants?". Each row: one chip per alt (name; up to 7, then a dropdown with the rest) and *Not yet*. A click answers the row; keys 1-8 answer the first unanswered row. Continue once both rows are answered.
   - Applies `MH.SetAlt(1, name)` (Auction route) and `MH.SetAlt(2, name)` (Disenchant route); *Not yet* clears it.
   - Line: how the pick is used. With a bag add-on (`MH.Source()`): "At the mailbox, items in your <BetterBags> Auction category are offered for mail to the AH alt, Disenchant ones to the disenchanter." Without: "At the mailbox, items to sell are offered for mail to the AH alt, items to disenchant to the disenchanter." Both end "Settings > Mail helper changes it."
3. **Add-ons.** Add-ons the Ledger keeps reading from. Tiles:
   - *Auctionator*: "Required. Prices, price history and shopping lists." State Found / Not installed (no switch).
   - *Mastercraft*: "Known recipes and material costs for Crafts." Switch (lit = on) when installed, writes `settings.useMastercraft` (`nil` on, `false` off) and `A.Data.Changed()`; "Not installed" (dim) otherwise.
   - *Bag add-on* (the one `MH.Source()` names, label from `MH.SOURCE_LABEL`): "Its Auction and Disenchant categories feed the mail helper." Found / Not installed, no switch.
   - Line: "Add-ons installed later are picked up by themselves (Settings > Integrations)." Continue.
4. **Data** (AHL-181, the one-time import prompt, folds in here). Shown only when an import source exists: `A.JImport.Available()`, or Auctionator posting history with posts to import (`Setup.PostingCount() > 0`), or TSM installed (`A.Settings.AddonStatus("TradeSkillMaster") ~= "missing"`). With none, `Setup.Steps` leaves Data out (like Alts), Start has no Imports row and no import runs. Title "Past records": "One-time imports into the Ledger. They run when you finish setup." Tiles; the switches are on, when the step is shown, for each import with something to add:
   - *Journalator* when `J.Available()`: "Its auction history: sales, buys and failed auctions." A count line once known: "N new records", "Already imported" or "Nothing to import" (off at 0), from a dry run (see below); "Count not available" when the dry run stops; "Not installed" when not available.
   - *Posting history* (Auctionator): "The posts Auctionator remembers, as past postings." Count from `AP.Map(A.History.PostingHistory()).stats.postings`; off and "Nothing to import" at 0.
   - *TSM Accounting*: "Paste a TSM Accounting CSV export. TSM itself is not needed." A *Paste CSV...* button opens `UI.ShowTSMImport()` (imports right away, as today). No switch.
   - Line: "Settings > Data & backups can undo the last import." Continue.
   - The imports are the same calls Settings makes: `A.JImport.Run(done)`, `A.AuctionatorPosts.Run(done)` and `UI.ShowTSMImport()`, so the import log, undo and the safety copy before an import apply. There is no separate import path.
5. **Start.** "You're set". Rows: Mode, AH alt, Disenchanter (only when the Alts step was shown), Add-ons, Imports (only when the Data step was shown), each with *Change* going back to that step. One big button: "Open the Ledger" (Ledger mode) or "Open Plan" (Goblinomics; lands on Goblinomics > Plan). The click sets `setupDone`, starts the switched-on imports one after another, and shows a progress line per import on this page ("Journalator: importing..." then the summary counts, or "stopped, see chat"); the button becomes "Close" while they run and the page goes to the opened page when they are done (or at once when there are none). A line: "Every option is in Settings · /ahl setup opens this again".

Footer on every step: *Back* (not on Mode), the step hint ("Click a card, or press its number" etc.; none on Data when no tile has a switch), *Use the usual for the rest* (answers the remaining steps with the defaults: Ledger mode if unanswered, no alts, the imports that have something to add, and goes to Start; Mastercraft is left as it is), and *Skip setup* (tooltip: what you picked stays, the rest keeps the usual settings).

**Skip** (*Skip setup*, closing the window while setup shows, or leaving the setup page any other way, such as a slash command opening another page): sets `setupDone`, keeps what was already answered and the defaults for the rest, runs no imports, prints "setup skipped: /ahl setup opens it again." It does not reopen at the next login.

Header text: on the only profile (fresh install or after Reset of the only profile) "Welcome to Forever Auctionator Ledger" over Mode; with other profiles, "Setting up profile <name>" and the sub line "Records and prices are shared by every profile. Only the settings here are new."

## Modules

| Piece | Where |
|---|---|
| `Core/Setup.lua` (`A.Setup`), pure logic, loaded by `tests/run.lua` | `Steps(db)` (the step keys, Alts left out when no alts, Data when `HasImportSource()` is false), `First()` (only profile), `SetMode(pro)`, `SetAlt(route, name)`, `SetMastercraft(on)`, `PostingCount()`, `ImportDefaults(state)`, `ImportList(state)`, `RunImports(list, onLine, onDone)` (sequential, each calls back a progress line), `Usual(state)`, `Finish(list, onLine, onDone)`, `Skip()`, `CopyFrom(name)` |
| `A.Profiles.CopyFrom(name)` | Copies a stored profile's settings into the active table in place (not the account-wide keys), keeps the active profile's name, then the same re-apply as a switch. Returns `true` or `nil, why`. |
| `A.JImport.Preview(done)` | Dry run of `J.Run`: same staged decode, then `J.Map` only. It never calls `J.Apply`, so it takes no safety copy and does not touch the save; `done(stats)` or `done(nil, why)`. Refuses while `J.running`. `J.Run(done)` now also calls `done(nil)` when it refuses or stops, so the import run moves on. |
| `UI/SetupPage.lua` | `UI.CreateSetupPage(parent, ctx)`, a card and a tile widget (local), `UI.OpenSetup()` (shows the window on the setup page) |
| `UI/LedgerView.lua` | a `SETUP` page entry like `SETTINGS` (not a tab); `UI.PageShown("setup")` true; while `view.page == "setup"` the nav, cog, gold, Filters and range are hidden and Mode/Modules notifications do not move the page |
| `Core/Slash.lua` | `/ahl setup`; add to usage |
| `UI/SettingsPage.lua` | *Run setup again* button in Settings > General > Profiles |

## Tests

- `tests/setup.lua` (run.lua): Steps without alts leaves out Alts; SetAlt writes `mailRoutes`; Skip and Finish set `setupDone`; Finish with imports runs them in order and reports lines (stub the importers); Use the usual leaves Mastercraft as it is; CopyFrom copies values, keeps account-wide keys and the name, refuses an unknown or the active profile; Journalator Preview adds no records and takes no safety copy; `AuctionatorPosts.Run` and `J.Run` call back with nil when they refuse, so setup finishes when an import is already running. AHL-181 block: (a) a fresh save with a source (Journalator, posts to import, TSM installed) has the Data step; (b) after Finish or Skip, `CheckSetup` does not open setup; (c) with no source there is no Data step and Finish (also after *Use the usual*) runs no import; (d) reaching the Data step and *Use the usual* run no import; Finish with imports on calls `A.JImport.Run` then `A.AuctionatorPosts.Run` (stubbed).
- `tests/ui_smoke.lua`: a fresh profile opens setup at login, and in combat only once combat ends; nav hidden on the setup page; a number key with the mouse off the window does nothing, on it picks the card; clicking the Goblinomics card turns Mode on; Alts skipped with no alts; the Add-ons and Data pages render tiles (TSM stubbed as installed); *Use the usual for the rest* reaches Start; Start's button sets `setupDone` and lands on the mode's page with the nav back; with no import source the Data stop and the Imports row are left out; `/ahl setup` reopens it; Skip and closing the window set `setupDone`; Run setup again exists in Settings > General > Profiles; no Lua errors.

## Out of scope

Class and level on the alt chips (not recorded). Speed or guide presets. Changes to the import code beyond the Journalator dry run.

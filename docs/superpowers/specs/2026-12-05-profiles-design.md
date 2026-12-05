# Profiles (AHL-188)

A profile is a named set of settings. One profile is active for the whole account. Records, prices, inventory, gold, recipes and the snipe list stay shared across profiles. A new blank profile opens the first-time setup page (AHL-189), so profiles are also how setup gets tested.

## Storage

| Key | Meaning |
|---|---|
| `db.settings` | the active profile's settings, as today; every existing reader is unchanged |
| `db.profile` | name of the active profile; `nil` reads as `"Default"` |
| `db.profiles` | `[name] = settings table` for the inactive profiles only |

The active profile is never also in `db.profiles`, so there is one copy of each profile. The name list is `db.profile` plus the keys of `db.profiles`, sorted with the active one first.

Every setting is per profile, display included (skin, scale, text size, window size), except two kinds that stay put across a switch:

- the Settings page's own memory (`settingsSection`, `settingsGoblinTab`, the existing `KEEP` set in `Core/Settings.lua`), which also survives Reset;
- the settings that trim shared data (`SHARED` in `Core/Settings.lua`: `candleDays`, `candleWeeks`, `archiveMonths`). Login prunes the shared candles and archives records with the active values, so a smaller value in one profile would delete history for all. Reset still clears them.

Character key repairs (`DB.RepairKeys`, `DB.MigrateRuleset`) rename `ignoredChars` keys in every stored profile too, not only the active one.

## Module: `Core/Profiles.lua`

New file, loads after `Core/Mode.lua` and `Core/Modules.lua`. It is the only writer of `db.profile` and `db.profiles`. Every function returns `ok, why`. `why` is player-facing text.

| Function | Behaviour |
|---|---|
| `P.Active()` | active name |
| `P.List()` | names, active first, then alphabetical |
| `P.Create(name, from)` | `from = "blank"` saves an empty settings table that `MigrateSettings` fills, with `setupDone` nil. `from = "copy"` saves a deep copy of the active settings. Does not switch. |
| `P.Switch(name)` | moves the active settings into `db.profiles[active]`, then wipes `db.settings` in place, keeping the `KEEP` keys, fills it from `db.profiles[name]`, removes that entry and sets `db.profile = name`. Then `MigrateSettings`, then `UI.ApplyAll()` (mode, modules, skin, scale, text size, views) and `Data.Changed()`. Opens setup when the new profile has no `setupDone`. |
| `P.Rename(old, new)` | renames the active or an inactive profile |
| `P.Delete(name)` | inactive profiles only; the active one cannot be deleted |

Names are trimmed and 1 to 24 characters long. Two names may not differ only in case. A name that is empty, too long, or already taken returns `nil, why`.

Switching in place, rather than repointing `db.settings`, matters because code holds the settings table between calls. The same reason makes `SE.Reset` work in place.

## Setup flag

- `settings.setupDone = true` once setup is finished or skipped. It is per profile.
- DB v3 → v4: every existing save gets `setupDone = true` in `db.settings`. Saves before v4 have no `db.profiles`, so there is nothing else to mark. Existing players never see setup.
- A fresh install is created at v4 with `setupDone` nil, so setup shows. A Blank profile shows it on the switch.
- Reset settings clears `setupDone`, which opens setup again. That is intended: Reset means starting over.
- Until AHL-189 ships, "opens setup" is a hook (`A.UI.OpenSetup`, nil-guarded) that does nothing.

## Interactions with existing data paths

| Path | Behaviour |
|---|---|
| Export string | carries the active settings only, as today; no profiles |
| Import, merge | merges into the active settings, as today |
| Import, replace / `DB.ApplyData` | keeps `db.profile` and `db.profiles` from the old db. Only the active settings are replaced. |
| `DB.EraseRecords` | keeps `db.profile` and `db.profiles`, like the settings |
| `DB.Reset` (erase everything) | drops every profile; back to a fresh Default |
| Backups (`AHLEDGER_BAK`) | `profile` and `profiles` join `BACKUP_KEYS`, so a restore brings every profile back |
| Reset settings | resets the active profile only; the popup text names the profile |
| `DB.MigrateSettings` | runs on `db.settings` at login, as today, and on each stored profile at login and on a switch, so an old inactive profile catches up |

## UI

**Settings > Profiles** is a new section, placed after General. Icon `Interface\Icons\INV_Misc_GroupLooking`. Description: "Named sets of settings. Records and prices are shared."

- The active profile, with a dropdown that lists every profile. Picking one switches to it.
- **New**: a popup asks for the name and has two buttons, *Blank* (opens setup) and *Copy of current*. The new profile becomes active.
- **Rename** renames the active profile.
- **Delete** is a dropdown of the inactive profiles, with a confirm popup.
- **Run setup again** opens setup for the active profile. It is disabled until AHL-189 ships.

**Slash:** `/ahl profile` lists the profiles and marks the active one. `/ahl profile <name>` switches to an existing profile, or prints the list when the name is unknown. `/ahl profile new <name>` creates a blank profile and switches to it. `/ahl setup` opens setup.

## Tests

`tests/run.lua`:
- create blank and copy
- switch round trip: values come back exactly, and the `KEEP` keys stay
- rename, delete, name rules, and that the active profile cannot be deleted
- the v4 migration sets `setupDone` on an existing save and leaves a fresh one nil
- replace import, EraseRecords and a restore keep the profiles
- record counts are equal before and after a switch

`tests/ui_smoke.lua`:
- the Profiles section renders
- a switch to a profile with Goblinomics on flips the nav and the AH panel live
- a switch to a profile with another skin and text size applies both
- Delete is not offered for the active profile

## Out of scope

- Per-character profile assignment
- Profiles in the export string
- The setup page itself (AHL-189)

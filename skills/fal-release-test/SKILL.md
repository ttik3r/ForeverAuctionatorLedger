---
name: fal-release-test
description: Use before cutting a Forever Auctionator Ledger release, when running the local pre-release checks, or when adding a player journey for a changelog fragment.
---

# Testing a release candidate

1. Fetch `origin`. The branch under test is `next` before the cut, or `release/<version>` after it (a release fix gets a rerun). Read `scripts/changelog.sh show` and the individual `changes/*.md` entries. For each player-facing promise, identify the action the player takes and the result they should see.
2. Run `lua5.1 tests/release/run.lua --coverage`. It maps current fragments and `docs/features.md` headings to journeys. A name in `covers` is an index, not proof: read the assertions for changed promises. Contributors-only fragments need no journey.
3. For a gap, branch from the branch under test in a worktree and add the journey to `tests/release/journeys/`. Exercise the real control; use mock game events for the server reply. Assert a visible or recorded outcome. Put the change through review into that branch before qualifying the release.
4. On a clean local branch `next` or `release/<version>` equal to its `origin` copy, run **`scripts/release-test.sh`**. It stops before the long run if coverage is missing. `--quick` is for engine development, not release sign-off. Both run locally, outside CI.
5. Read `.release-test/<run>/summary.md`, `steps.log` and `engine-lua5.1/report.md`. Follow the first failing unit's repro. Fix a journey or instrument if it is wrong; file a reproducible add-on defect if the player outcome is wrong. For a deferred defect, add a narrow `kind`, `where`, message pattern and ticket to `tests/release/known.lua`. The full matrix flags known entries that no longer match. Keep reports local: a real-save run can contain personal data.
6. Check skipped integrations explicitly. A candidate still needs the [in-game release check](../../docs/RELEASING.md). Cut the release branch from the tested commit.

## What the run exercises

The long run (journeys, sweep, tours, random play and soak) runs on Lua 5.1, the game's engine.

- **Journeys:** named player workflows, including phased save/logout/reload. A phase runs in a fresh process with the previous phase's saved database.
- **Control sweep:** Ledger and Goblinomics screens, four skins, and a minimum-size/largest-text pass. It tries controls, menus, right-clicks and awkward edit-box input. Repeated list rows are sampled.
- **Tours:** layout and tooltip checks across screens, seeds, a fresh install, locales and local saves when available.
- **Random play and soak:** reproducible action streams, replay and shrinking of failing streams, and repeated visits that check frame, timer, handler and memory growth.
- **Other checks:** Auctionator and local-saves smoke checks, and the layout sweep with 24 alts. The Lua 5.1 and LuaJIT offline suites, UI smoke and the layout sweep in every locale run too, unless CI's Tests job passed on a commit with the same files (a pull request head merged into next unchanged). The browser playground pass runs with `FAL_BROWSER=1`. The mock cannot establish that a protected action succeeds on a live server.

## Writing and debugging a journey

`tests/release/journeys/first-look.lua` is a runnable example. A journey has `name`, `features` (exact `##` headings), `covers` (fragment filenames without `.md`), optional `boot`, and `run(P)` or a list of `phases`. Use `P.click`, `P.type`, `P.choose` and `P.slash` for input; `P.see`, `P.eq` and `P.look` for assertions and layout checks. Call `P.allow(kind, pattern)` for a specific deliberately injected error; its absence fails the journey. See `engine/driver.lua` and `engine/world.lua` under `tests/release/` for player input, mail, merchant and auction helpers.

```sh
lua5.1 tests/release/engine/child.lua journey first-look
lua5.1 tests/release/run.lua --only journey:settings%-persist
lua5.1 tests/release/run.lua --suite monkey --seed 7 --monkeys 1 --steps 40
lua5.1 tests/release/run.lua --list
lua5.1 tests/release/run.lua --help
```

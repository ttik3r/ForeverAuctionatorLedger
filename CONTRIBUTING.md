# Contributing

Forever Auctionator Ledger is a WoW: Forever addon (Lua 5.1) that plugs into Auctionator. Bug reports,
ideas and code are welcome. The maintainer is [@ttik3r](https://github.com/ttik3r).

## Reporting a bug or an idea

- Bug: run `/fal bug` in game, pick where the bug is and what happens, and copy the GitHub link into your
  browser: it opens a filled-in [bug report](../../issues/new?template=bug-report.yml). Read it before posting:
  names, realms and gold amounts are left out, but it is your text.
- Idea: open a [feature request](../../issues/new?template=feature-request.yml) with what it helps you do.
- A security problem goes privately, never in an issue: see [SECURITY.md](SECURITY.md).

An issue labelled `needs-info` waits on its reporter: with no reply for 14 days it is marked stale, and 7
days later closed (a reply reopens it). `confirmed` and `on-hold` issues are never closed that way.

## Branches

| Branch | What it is | Pull requests |
| --- | --- | --- |
| `main` | The live release, the code on CurseForge. Moves only when the maintainer releases | Only the maintainer's release or hotfix branch |
| `next` | Default branch: the next release in progress. Clone and branch from here | Every pull request goes here |
| `release/<version>` | A release being tested, cut from next | Only when the maintainer asks |
| `hotfix/<version>` | An urgent fix, cut from the live release's tag | Only when the maintainer asks |
| `feature/<name>` | A large feature not ready for next yet | Only when the maintainer asks |

Branch from `origin/next` (a fresh clone: `git clone https://github.com/ttik3r/ForeverAuctionatorLedger`).
Name the branch after its task: `<issue>-<slug>` for a GitHub issue, or `fal-<n>-<slug>` for the maintainer's
task FAL-n. Pull requests open against next, the default branch. A pull request whose base is main or any other
branch is not merged.
Releases are cut by the maintainer: [docs/RELEASING.md](docs/RELEASING.md).

## Setup and checks

Install Lua 5.1 (`brew install lua@5.1`, `apt install lua5.1`); LuaJIT runs the tests too
(`LUA=luajit scripts/test.sh`, or both side by side: `LUA="lua5.1 luajit"`). Test files run in parallel, one per
core (`-j N` sets the count); only a failing file prints its output. Everything runs from the repo root, offline,
without the game.

| Check | Command | When |
| --- | --- | --- |
| Tests | `scripts/test.sh` (one file: `scripts/test.sh tests/<file>.lua`) | Every change to `ForeverAuctionatorLedger/` |
| Syntax | `luac5.1 -p <file>.lua` | Every Lua file you touch |
| Changelog | `scripts/changelog.sh check` | Every fragment you add; after a hand edit of CHANGELOG.md, regenerate the in-game What's new with `scripts/changelog.sh whatsnew > ForeverAuctionatorLedger/Source/Core/WhatsNew.lua` |
| Package | `scripts/package.sh --allow-dirty` | A change to the .toc or the file list |
| Website | `cd site && npm ci && npm run build` (`npm run dev` to look at it) | A change to `site/`, or to what it reads: `docs/features.md`, `docs/media/`, `CHANGELOG.md`, `Core/Help.lua` |

CI on GitHub (**Tests**) runs the syntax check, every test file under Lua 5.1 and LuaJIT, the changelog check and
the package build on each pull request once it is ready for review: open it as a draft while you still push, and
mark it ready when it is done (each push after that runs CI again). **Tests** and **Base branch** (the PR base
check) must pass before a pull request merges into next. A test failing on next before your change is not yours
to fix: say so in the pull request.

Test in the game too when you can: copy `ForeverAuctionatorLedger/` into `Interface/AddOns/`, `/reload`,
and say in the pull request what you did and saw.

## Translations

Player-facing text goes through `L` (`Source/Core/Locale.lua`): write `L["English text"]`, one double-quoted
literal, and `L["Sold %s for %s"]:format(name, price)` for a sentence with values in it. The English is the key and
the fallback. Each language is one file in `Source/Locales/` (esES serves esMX too). `scripts/test.sh
tests/locales.lua` lists every key a language is missing or no longer needs, and fails when a translation drops or
reorders a `%s` or a color code. A new key needs a line in every locale file; English in a locale file until
someone translates it is fine. Debug output, the bug report, exports and slash command words stay English.

## Commits and pull requests

- One change per pull request; one logical step per commit. Write the subject as what the change does for
  the player ("Tooltip: hide the vendor sell price line"), not how.
- Add a test with each fix or feature: a failing case first, then the code that makes it pass.
- Add a changelog fragment (`scripts/changelog.sh add <added|changed|fixed|removed|contributors> --subject
  "..." --text "..."`, see [changes/README.md](changes/README.md)) for anything a player notices. Credit the
  reporter by GitHub name.
- Keep the diff to what the change needs: no reformatting, renames or drive-by fixes. Match the code
  around you; the style and the module layout are in [docs/design.md](docs/design.md).
- Commits, titles, descriptions and branch names are public for good. No private email (use your GitHub
  noreply address), account names, realm names, gold totals or paths from your own machine.
- Fill in the pull request template. "Closes #N" links the issue.
- To bring a branch up to date, merge `next` into it; the maintainer may rebase before merging.
  Pull requests are merged with a merge commit.

## Using an AI agent

You may use an AI agent. You are the author: read and understand every line before opening the pull
request, and be ready to answer review on it. Name the AI model in the pull request template; the harness you
ran it in (Claude Code, Codex, Cursor and the like) is optional.
Agents read [AGENTS.md](AGENTS.md) and [skills/fal-contributing/SKILL.md](skills/fal-contributing/SKILL.md),
which hold these rules for them, and [skills/fal-triage/SKILL.md](skills/fal-triage/SKILL.md) for a bug report.
[skills/fal-api/SKILL.md](skills/fal-api/SKILL.md) is for authors of other addons that read the Ledger through
[FAL.API.v1](docs/api.md). Never claim a check you did not run.

### Installing fal-api

In a clone, agents read the skills from `skills/`. To have `fal-api` in your own addon's repository, install
it into your agent. The commands fetch `main`, the released version (from 0.1.0 on), and only the skill:

| Agent | Install | Update |
|---|---|---|
| Claude Code | `claude plugin marketplace add ttik3r/ForeverAuctionatorLedger#main --sparse .claude-plugin skills`, then `claude plugin install fal-api@fal` | `claude plugin marketplace update fal`, then `claude plugin update fal-api@fal` |
| Codex | `codex plugin marketplace add ttik3r/ForeverAuctionatorLedger --ref main --sparse .agents/plugins --sparse skills`, then `codex plugin add fal-api@fal` | `codex plugin marketplace upgrade fal` |
| Any other (Cursor, OpenCode, Gemini CLI and more) | `npx skills add https://github.com/ttik3r/ForeverAuctionatorLedger/tree/main --skill fal-api -g` | `npx skills update` |

For the API on `next`, not released yet, put `next` in place of `main`: `ttik3r/ForeverAuctionatorLedger#next`
(Claude Code), `--ref next` (Codex), `https://github.com/ttik3r/ForeverAuctionatorLedger/tree/next` (`npx skills`).
Run `npx skills` with `-g`: without it, it writes the skill into the folder you are in. Start a new session
after installing; to be sure the agent uses the skill, name it ("use fal-api"). The plugin carries `fal-api`
only: `fal-contributing` and `fal-triage` need a clone, where [AGENTS.md](AGENTS.md) sends agents to them.

## How a pull request is reviewed

The maintainer reads the whole diff before running any of it, the tests included. That read looks for:

- Code that moves the player's gold or items: auction buying (`PlaceBid`, `ConfirmCommoditiesPurchase`),
  posting, cancelling, mail (`SendMail`, `SetSendMailMoney`, COD), trade, or vendor sales. The Sniper's
  two-press Buy and Confirm is the only purchase path; a new one is refused.
- Code that runs text as code (`loadstring`, `RunScript`, `pcall(loadstring(...))`), or reads chat,
  mail or saved strings into it.
- Chat or addon messages sent without the player's action (`SendChatMessage`, `C_ChatInfo`), beyond the
  opt-in price check replies.
- Changes to SavedVariables layout without a migration and its test, or anything that can erase records.
- Changes to `.github/`, `scripts/`, `AGENTS.md` and `skills/`, which run on CI or steer agents.

Then the tests, an in-game check and whether the change fits the coming release. A pull request that
fails the safety read is closed with the reason.

## Licence

The addon is MIT-licensed ([LICENSE](LICENSE)). By contributing you agree your contribution is under it.

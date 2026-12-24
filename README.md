<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/assets/banner-light.svg">
    <img src="docs/assets/banner-light.svg" alt="Auctionator Goblin: records your auction house activity, and turns it into possible next steps!" width="880">
  </picture>
</p>

<p align="center">
  <b>Auctionator</b> plugin that records your auction house activity, and turns it into possible next steps! Free and
  open source, for <b>World of Warcraft: Forever</b>. Every number is after the AH cut, deposits, cancels and
  expiries. Keep it simple, or be a goblin.
</p>

<p align="center">
  <sub>Formerly Forever Auctionator Ledger. Your records and settings carry over. <!-- rename-agb: keep --></sub>
</p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/auctionator-goblin"><img alt="Get it on CurseForge" src="docs/assets/curseforge.svg" height="56"></a>
</p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/auctionator-goblin"><img alt="CurseForge downloads" src="https://img.shields.io/curseforge/dt/1862614?style=flat-square&logo=curseforge&logoColor=white&label=CurseForge&labelColor=2a2118&color=d8a13a"></a>
  <a href="https://github.com/ttik3r/AuctionatorGoblin/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/ttik3r/AuctionatorGoblin?filter=v*&style=flat-square&logo=github&logoColor=white&label=release&labelColor=2a2118&color=d8a13a"></a>
  <a href="LICENSE"><img alt="License: MIT" src="https://img.shields.io/badge/license-MIT-d8a13a?style=flat-square&logo=opensourceinitiative&logoColor=white&labelColor=2a2118"></a>
  <a href="https://discord.gg/ah7rYrht85"><img alt="Join the Discord" src="https://img.shields.io/badge/Discord-join-d8a13a?style=flat-square&logo=discord&logoColor=white&labelColor=2a2118"></a>
</p>

<p align="center">
  <img src="docs/media/hero.gif" width="836" alt="The Ledger page; a click on the goblin logo switches to Goblinomics, then Plan picks a deal and Stats lists what to stop posting, and the logo switches back">
</p>

<table>
  <tr>
    <td width="50%" align="center">
      <img src="docs/media/ledger.png" width="418" alt="The Ledger page: today and this week, the profit curve and where gold came from">
      <br><sub><b>What you really earned.</b> Today, this week and any range, after every fee.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/media/goblinomics.png" width="418" alt="Goblinomics, Plan: buys, crafts, disenchants and vendor deals ranked by return on the gold you invest">
      <br><sub><b>Be a goblin.</b> Plan ranks buys, crafts and disenchants by return on your gold.</sub>
    </td>
  </tr>
  <tr>
    <td width="50%" align="center">
      <img src="docs/media/ah-panel.png" width="418" alt="Auctionator's Selling tab with the side panel beside it: a post price hint, the chance to sell in 24 hours and recent sales">
      <br><sub><b>At the auction house.</b> A side panel with today's net, a post price hint and your latest sales.</sub>
    </td>
    <td width="50%" align="center">
      <img src="docs/media/stats.png" width="418" alt="Stats: what to stop posting, your best earners and your drains">
      <br><sub><b>Your own numbers.</b> What to stop posting, what earns most, where gold leaks.</sub>
    </td>
  </tr>
</table>

<p align="center">
  <a href="https://ttik3r.github.io/AuctionatorGoblin/">Website</a> ·
  <a href="#quick-start">Quick start</a> ·
  <a href="#two-modes">Two modes</a> ·
  <a href="#what-it-does">What it does</a> ·
  <a href="#your-data">Your data</a> ·
  <a href="#help-and-feedback">Help</a> ·
  <a href="#building-from-source">Building from source</a> ·
  <a href="#contributing">Contributing</a> ·
  <a href="#credits">Credits</a> ·
  <a href="#license">License</a>
</p>

## Quick start

**With the CurseForge app** (updates come by themselves):

1. **Find [Auctionator Goblin](https://www.curseforge.com/wow/addons/auctionator-goblin)** in the
   app, on your WoW: Forever install, and click *Install*. It needs
   [Auctionator](https://github.com/Auctionator/Auctionator), a required dependency, so the app installs that too.
2. **Restart the game completely** (a `/reload` does not load new addons) and log in. A short setup asks which mode
   you want, which of your characters sell, and whether to import history from Journalator, Forever Profiteer,
   Auctionator or TSM.

**By hand:**

1. **Install [Auctionator](https://github.com/Auctionator/Auctionator)** if you don't have it. Auctionator Goblin plugs into
   it and uses its prices.
2. **Download** `AuctionatorGoblin-<version>-forever.zip` from
   [CurseForge](https://www.curseforge.com/wow/addons/auctionator-goblin/files) or the
   [newest GitHub release](https://github.com/ttik3r/AuctionatorGoblin/releases/latest), under *Assets*
   (not "Source code").
3. **Unzip it into the game's AddOns folder**, so its two folders, `AuctionatorGoblin` and the small
   `ForeverAuctionatorLedger`, sit directly inside `World of Warcraft/_forever_/Interface/AddOns/`. <!-- rename-agb: keep -->
4. **Restart the game completely** and log in, as above.

Good to know:

- Open your mailbox after you post or sell: sales, purchases, expiries and cancels are recorded from the mail.
- `/agb` opens the window, as does the minimap button. At the auction house the side panel docks to the AH window.
- `/agb help` (or the `?` beside the cog) answers the common questions and links to the setting it talks about.
- **Updating:** the CurseForge app updates Auctionator Goblin with your other addons. By hand: delete the old
  `AuctionatorGoblin` folder while the game is closed, then unzip the new release the same way. Either way
  your data is kept: it lives in the SavedVariables, not in the addon folder.
- **Coming from Forever Auctionator Ledger:** your records, settings and key bindings move over at the first login. By hand: delete the old `ForeverAuctionatorLedger` folder before you unzip, and keep the small one from the zip: it only hands your saves over, and a later release removes it. <!-- rename-agb: keep -->

## Two modes

The goblin logo in the title bar (or `/agb pro`) switches between them. Both read the same history, prices and
watchlists, so you can switch any time.

- **Keep it simple: Ledger mode** (the default). The accounting workspace: the Ledger page with today, this week and
  any range; Activity, every sale, purchase, expiry, cancel and other gold; Market, the price history of what you
  trade; Bags, what your bags are worth and where to sell each item; and Stats.
- **Be a goblin: Goblinomics.** Adds the trading tools: Plan, what to do with an amount of gold; Sniper, deals from
  Auctionator's prices ranked by profit after the AH cut and your chance to sell; Crafts, Disenchant, Vendor and
  Crates.

## What it does

- **Real profit.** The AH cut and deposits come from the game, not fixed percentages. Each sale's profit uses what
  you paid for the item: your purchases, a manual cost, or your crafts' reagents.
- **Sell advice.** One sell chance everywhere, from your own posting history. Item tooltips say AH, VENDOR or
  DISENCHANT, and Post is blocked while a post pays less than a vendor would.
- **Flips, crafts and results.** Flips match sales to the units you bought on the AH; Stats shows each craft's
  profit per craft hour, and Results lists what to stop posting, your best earners and where gold leaks.
- **Blackwater.** Postings and sales are tagged with their auction house, your faction's (5%) or Blackwater (15%),
  with the price gap between them.
- **Imports, backups and profiles.** Journalator, Forever Profiteer, Auctionator posting history and TSM
  Accounting imports, each with undo; automatic backups; export strings; named settings profiles.
- **You stay in control.** The addon never scans the AH and never automates a protected action: one purchase per
  key press, no auto-posting, cancelling, mailing or vendoring.

Everything, by area: the [docs](https://ttik3r.github.io/AuctionatorGoblin/docs/) on the website, or
[docs/features.md](docs/features.md). What changed in each version:
[CHANGELOG.md](CHANGELOG.md), or `/agb new` in the game.

## Your data

Everything stays in the game client: no server, no companion app, nothing sent anywhere. Your records are saved in
`WTF/Account/<ACCOUNT>/SavedVariables/AuctionatorGoblin.lua` inside the game folder, written at logout or
`/reload`. Copy that file to back up everything.

- `AGB_DB` holds your records, `AGB_META` the record counts of the last save, and `AGB_BAK` up to two
  backups.
- If the game loads empty records while the last save had records, the addon restores the previous-session
  backup and warns in chat.
- `/agb export` and `/agb import string` move your records and settings between accounts as one text string.

## Help and feedback

- **Questions:** `/agb help` in the game, or the [docs](https://ttik3r.github.io/AuctionatorGoblin/docs/) on
  the website, with the in-game help's answers.
- **Chat:** join the [Discord](https://discord.gg/ah7rYrht85) for questions, bug reports and ideas.
- **Bugs:** run `/agb bug`. Pick where the bug is and what happens, add a few words, then copy one box: a line
  to paste in the Discord's #bugs, or a link that opens a filled-in
  [bug report](https://github.com/ttik3r/AuctionatorGoblin/issues/new?template=bug-report.yml) on GitHub.
  Names, realms and gold amounts are left out, and nothing is sent by the addon.
- **Ideas:** open a [feature request](https://github.com/ttik3r/AuctionatorGoblin/issues/new?template=feature-request.yml).
- **Security problems** go privately: see [SECURITY.md](SECURITY.md).

## Building from source

The addon is plain Lua 5.1 in `AuctionatorGoblin/`; there is no build step to play it. Copy or link that
folder into `Interface/AddOns/`.

- **Tests:** `scripts/test.sh` runs every `tests/*.lua` file under Lua 5.1 (`LUA=luajit scripts/test.sh` works
  too). They run in CI on every pull request once it is ready for review.
- **Playground:** `playground/` runs the addon's real Lua in a browser against a WoW UI mock with generated demo
  data, so UI changes can be tried without the game. See [playground/README.md](playground/README.md).
- **Release zip:** `scripts/package.sh [--version X.Y.Z]` runs the tests and builds
  `dist/AuctionatorGoblin-vX.Y.Z-forever.zip` from `git HEAD`: the addon folder plus LICENSE,
  THIRD_PARTY_NOTICES and README. Release steps: [docs/RELEASING.md](docs/RELEASING.md).

## Contributing

Bug reports, ideas and code are welcome. Clone and branch from `next`, the default branch, and send pull requests
there; `main` holds the release that is on CurseForge. Branches, checks, changelog fragments and review:
[CONTRIBUTING.md](CONTRIBUTING.md).

Writing an addon that reads Auctionator Goblin's data: the public API is [AGB.API.v1](docs/api.md). For your coding
agent, install the `agb-api` skill. In Claude Code:
`claude plugin marketplace add ttik3r/AuctionatorGoblin#main --sparse .claude-plugin skills`, then
`claude plugin install agb-api@agb`. Other agents: [CONTRIBUTING.md](CONTRIBUTING.md#installing-agb-api).

## Credits

- [Auctionator](https://github.com/Auctionator/Auctionator) by plusmouse and its contributors: the prices,
  shopping lists and auction house tabs this addon plugs into. It is a separate addon and is not included.
- [Journalator](https://github.com/Auctionator/Journalator): its history can be imported.
- [TradeSkillMaster](https://tradeskillmaster.com): its Accounting export can be imported.
- Recipe sources are built from [wow-classic-items](https://github.com/nexus-devs/wow-classic-items) (MIT, Nakroma),
  [pfQuest](https://github.com/shagu/pfQuest) (MIT, Shagu), the game's own tables as exported by Wago, and what
  players recorded in WoW: Forever: data from [Efficient Games](https://efficient.games)
  ([EG Link output](https://github.com/JIVESCORP/eg-link-output-wowf)) and
  [Polestar's recordings](https://github.com/Polestar-Guides/polestar) (the Polestar authors), both licensed under
  [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/); reduced to recipe vendors, drops and trainer fees.
  Notices and licence texts: [THIRD_PARTY_NOTICES](THIRD_PARTY_NOTICES).

## License

MIT, see [LICENSE](LICENSE).

World of Warcraft and Blizzard Entertainment are trademarks or registered trademarks of Blizzard Entertainment, Inc.
Auctionator Goblin is a fan-made addon, not affiliated with or endorsed by Blizzard Entertainment or the
authors of the addons named above. Game data and item icons are Blizzard's.

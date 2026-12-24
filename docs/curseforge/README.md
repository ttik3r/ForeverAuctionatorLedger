# The CurseForge listing

Everything the CurseForge project needs, in one folder. The project is
[auctionator-goblin](https://www.curseforge.com/wow/addons/auctionator-goblin) (ID 1862614).

| File | What it is |
|---|---|
| [description.html](description.html) | The project description: paste it whole into the editor's Source code view. It describes the addon, never a version: what changed lives in CHANGELOG.md and each file's changelog |
| `logo-400.png` | The project avatar: the goblin in a gold ring, transparent outside it, 400x400, from `bun tools/readme/brand.ts` |
| `gallery/*.jpg` | The Media gallery, 1920x1080, in upload order: `tools/readme/gallery.sh` from the playground's demo data, except `05-ah-panel.jpg`, an in-game screenshot (`tools/readme/gallery/ah-panel-ingame.png`). Titles and descriptions are in `tools/readme/gallery/shots.json` |

The description's pictures are the gallery JPGs, loaded from `next` on GitHub
(`https://raw.githubusercontent.com/ttik3r/AuctionatorGoblin/next/docs/curseforge/gallery/...`), each `img`
with its width and height. Links point at GitHub,
never at a download: CurseForge does not allow downloads hosted elsewhere. The editor keeps headings, paragraphs,
lists, tables, links, `code`, `blockquote`, `hr` and `img`. Moderation rules:
[Moderation Policies](https://support.curseforge.com/support/solutions/articles/9000197279-moderation-policies).

## Gallery

Upload the JPGs on the Media tab in file-name order, each with its `title` and `line` from
`tools/readme/gallery/shots.json`; mark `01-modes.jpg` as the featured image. Four are slides with a headline (the two
modes, the four skins, Plan and Crafts, the languages); the rest show one page each. The game art in them is Blizzard's,
credited on each picture. Rebuild them with `tools/readme/gallery.sh` after a visible UI change: it captures in headless
Chromium with sRGB forced, so the colours are the same on every monitor. Before the first run, `bun tools/readme/brand.ts`
caches the brand fonts (without them the script stops) and `scripts/link-addons.sh` links Auctionator for the shopping
list picture (without it, it is skipped). The AH panel picture is the panel cut out of an in-game screenshot, because the
playground draws its borders, buttons and fonts as stand-ins: to change it, replace `ah-panel-ingame.png` with a new cutout.

## Summary

Plain text, one sentence:

```text
Gold-making plugin for Auctionator: it records what you sell, buy and post, and shows what to post, buy, craft and disenchant next.
```

## Project settings

- **Name:** Auctionator Goblin | Flip Track Profit (the addon itself is Auctionator Goblin, AGB for short)
- **Logo:** `logo-400.png`
- **Summary:** the text above
- **Main category:** Auction & Economy; **additional:** Tooltip
- **Allow comments:** on; **Unlisted:** off
- **Social links:** GitHub, https://github.com/ttik3r/AuctionatorGoblin
- **Description:** [description.html](description.html)
- **Licence:** MIT License
- **Distribution:** allow distribution to third parties
- **Source:** GitHub, `ttik3r/AuctionatorGoblin`; "No automatic packaging", so CurseForge's own packager stays off and releases are uploaded by hand
- **Default relations:** Auctionator, required dependency. Journalator is only an import source, so it is not listed.

## Uploading a release

- **File:** `dist/AuctionatorGoblin-v<version>-forever.zip` from `scripts/package.sh`
  ([docs/RELEASING.md](../RELEASING.md)). Its two folders, `AuctionatorGoblin/` and the stub
  `ForeverAuctionatorLedger/` that hands the old saves over, sit at the top level, as CurseForge and its app expect. <!-- rename-agb: keep -->
- **Display name:** `Auctionator Goblin <version>`
- **Release type:** Release. The CurseForge app lists a project only once it has a Release file and offers Beta
  files only to players who opt in; the 0.x version says it is early.
- **Game version:** WoW: Forever 1.60.1 (Interface 16001; match the `.toc`)
- **Changelog:** the release notes without For contributors, install, thanks and the full changelog link, in
  Markdown ([docs/release-notes.md](../release-notes.md), "CurseForge"). CurseForge requires one on every file.

Moderation reviews the project with its first file, so the description's pictures must already be on `next`.

## When the description changes

The description says what the addon does, so most releases need no change. When a release adds or removes a
feature it names, edit description.html, merge it to `next`, then paste it into CurseForge's Source code view and
check that each picture shows and the GIF moves.
The "Formerly Forever Auctionator Ledger" line stays: players still search for the old name. <!-- rename-agb: keep -->

# The CurseForge listing

Everything the CurseForge project needs, in one folder. The project is
[forever-auctionator-ledger](https://www.curseforge.com/wow/addons/forever-auctionator-ledger) (ID 1862614).

| File | What it is |
|---|---|
| [description.html](description.html) | The project description: paste it whole into the editor's Source code view. It describes the addon, never a version: what changed lives in CHANGELOG.md and each file's changelog |
| `logo-400.png` | The project avatar: the goblin in a gold ring, transparent outside it, 400x400, from `bun tools/readme/brand.ts` |
| `icons/*.png` | The small icons of the description's feature table: game icons (© Blizzard Entertainment) and the goblin |

The description's pictures load from `next` on GitHub
(`https://raw.githubusercontent.com/ttik3r/ForeverAuctionatorLedger/next/...`): the README's media in `docs/media/`
(from `tools/readme/capture.sh`) and the icons here, each `img` with its width and height. Links point at GitHub,
never at a download: CurseForge does not allow downloads hosted elsewhere. The editor keeps headings, paragraphs,
lists, tables, links, `code`, `blockquote`, `hr` and `img`. Moderation rules:
[Moderation Policies](https://support.curseforge.com/support/solutions/articles/9000197279-moderation-policies).

## Summary

Plain text, one sentence:

```text
Auctionator plugin that records your auction house activity, and turns it into possible next steps!
```

## Project settings

- **Name:** Forever Auctionator Ledger
- **Logo:** `logo-400.png`
- **Summary:** the text above
- **Main category:** Auction & Economy; **additional:** Tooltip
- **Allow comments:** on; **Unlisted:** off
- **Social links:** GitHub, https://github.com/ttik3r/ForeverAuctionatorLedger
- **Description:** [description.html](description.html)
- **Licence:** MIT License
- **Distribution:** allow distribution to third parties
- **Source:** GitHub, `ttik3r/ForeverAuctionatorLedger`; "No automatic packaging", so CurseForge's own packager stays off and releases are uploaded by hand
- **Default relations:** Auctionator, required dependency. Journalator is only an import source, so it is not listed.

## Uploading a release

- **File:** `dist/ForeverAuctionatorLedger-v<version>-forever.zip` from `scripts/package.sh`
  ([docs/RELEASING.md](../RELEASING.md)). Its one `ForeverAuctionatorLedger/` folder sits at the top level, as
  CurseForge and its app expect.
- **Display name:** `Forever Auctionator Ledger <version>`
- **Release type:** Release. The CurseForge app lists a project only once it has a Release file and offers Beta
  files only to players who opt in; the 0.x version says it is early.
- **Game version:** WoW: Forever 1.60.1 (Interface 16001; match the `.toc`)
- **Changelog:** the version's "For players" section of CHANGELOG.md, in Markdown. CurseForge requires one on
  every file.

Moderation reviews the project with its first file, so the description's pictures must already be on `next`.

## When the description changes

The description says what the addon does, so most releases need no change. When a release adds or removes a
feature it names, edit description.html, merge it to `next`, then paste it into CurseForge's Source code view and
check that each picture shows and the GIF moves.

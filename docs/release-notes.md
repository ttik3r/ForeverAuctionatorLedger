# Release notes

A release is written up twice from its CHANGELOG.md section: the GitHub release and the changelog of the
CurseForge file. Steps 6 and 8 of [RELEASING.md](RELEASING.md) say when.

## Format

- The release is titled with its version alone: `0.1.6`.
- One bold line on top: the change most players will notice. A hotfix's line is "**Fixes <what the player saw,
  in their words>.**"
- ✨ Highlights: at most 8 one-line bullets, each a bold name and what the player gets ("**Mass buy**: buy many
  auctions of one item up to a price you set."). Merge entries that touch the same thing; a release with a few
  entries leaves the highlights out.
- Then every entry, collapsed: `scripts/changelog.sh notes $V` prints an "All N changes" block with the groups in
  this order, each left out when empty: 🌱 Added, ⚙️ Changed, 🐛 Fixed, 🔥 Removed, and last 🔧 For contributors.
  Each entry is its bold subject only; the sentences after it stay in CHANGELOG.md and `/fal new`.
- ⚠️ Known issues say what the player sees and what to do about it, and appear only when there is one.
- 🙏 Thanks credit reporters and contributors by their GitHub names: "**@name** for asking for it (#42)." Never a
  character, realm or real name they did not give.
- Plain words, no dashes as punctuation, no marketing. Name no date or version for work that has not shipped.

CHANGELOG.md has the groups under plain `###` headings, without the top line and the emoji. Each entry starts with
its subject in bold, then one plain sentence, what the player sees and where ("Settings > Tooltips > Sell verdict"),
never the code behind it, then its details as nested items in the tooltip style
([tooltip-style.md](tooltip-style.md)). The in-game What's new (`/fal new`) is generated from it and shows each entry
as a help tooltip; the game's font has no emoji.

## GitHub release

The Release workflow publishes the release with `scripts/changelog.sh notes $V` as its notes (step 6 of
[RELEASING.md](RELEASING.md)). Once it has, add the top line, highlights, known issues, install and thanks:

```sh
gh release view v$V --json body -q .body > dist/notes-$V.md   # add the parts the template has around the list
gh release edit v$V --notes-file dist/notes-$V.md
```

```markdown
**<The change most players will notice, in one line.>**

## ✨ Highlights

- **<Name>**: <what the player gets, in one line>.

<the collapsed list, from scripts/changelog.sh notes $V>

## ⚠️ Known issues

- **<What the player sees.>** <What to do about it.>

## 📦 Install or update

Update in the CurseForge app, or download `ForeverAuctionatorLedger-v<V>-forever.zip` below and unzip it into
`Interface/AddOns/`. Restart the game afterwards. In game, `/fal new` lists what changed.

## 🙏 Thanks

- **@<name>** for <reporting, asking for or writing> <what> (#<n>).

Full changelog: https://github.com/ttik3r/ForeverAuctionatorLedger/compare/v<previous>...v<V>
```

A pre-release (`v$V-rc.N`) is published with the entries waiting in `changes/`. Its top line is "**Test build of
<V> from release/<V> (<commit>), not on CurseForge.** Report what you find with `/fal bug`."

## CurseForge

The CurseForge file's changelog is brief, one line per entry: the plain headings Added, Changed, Fixed and Removed,
each followed by its entries' bold subjects as plain `- ` lines, without the ticket number and the closing
period. A subject longer than one line is cut to its point. Known issues follow under a plain Known issues
heading when there are any. No top line, emoji, bold, For contributors, install, thanks or links.

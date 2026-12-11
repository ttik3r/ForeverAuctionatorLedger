# Release notes

A release is written up twice from its CHANGELOG.md section: the GitHub release and the changelog of the
CurseForge file. Steps 6 and 8 of [RELEASING.md](RELEASING.md) say when.

## Format

- One bold line on top: the change most players will notice. A hotfix's line is "**Fixes <what the player saw,
  in their words>.**"
- Then the groups, in this order, each left out when empty: 🌱 Added, ⚙️ Changed, 🐛 Fixed, 🔥 Removed, and last
  🔧 For contributors. `scripts/changelog.sh notes $V` prints them from CHANGELOG.md.
- Each bullet starts with its subject in bold, then one or two plain sentences: what the player sees and where
  ("Settings > Tooltips > Sell verdict"), never the code behind it. Merge bullets that touch the same thing.
- ⚠️ Known issues say what the player sees and what to do about it, and appear only when there is one.
- 🙏 Thanks credit reporters and contributors by their GitHub names: "**@name** for asking for it (#42)." Never a
  character, realm or real name they did not give.
- Plain words, no dashes as punctuation, no marketing. Name no date or version for work that has not shipped.

CHANGELOG.md has the same groups and bold subjects under plain `###` headings, without the top line and the
emoji: the in-game What's new (`/fal new`) is generated from it, and the game's font has no emoji.

## GitHub release

The Release workflow publishes the release with `scripts/changelog.sh notes $V` as its notes (step 6 of
[RELEASING.md](RELEASING.md)). Once it has, add the top line, known issues, install and thanks:

```sh
gh release view v$V --json body -q .body > dist/notes-$V.md   # add the parts the template has around the groups
gh release edit v$V --notes-file dist/notes-$V.md
```

```markdown
**<The change most players will notice, in one line.>**

<the groups, from scripts/changelog.sh notes $V>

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

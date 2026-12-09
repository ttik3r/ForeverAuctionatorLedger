# Release notes and the announcement

A release is written up three times from its CHANGELOG.md section: the GitHub release, the changelog of the
CurseForge file, and the Discord post. Steps 6 and 8 of [RELEASING.md](RELEASING.md) say when.

## How to write them

- Write for the player: what they see and where they find it ("Settings > Tooltips > Sell verdict"), never
  the code behind it.
- Open with the two or three changes most players will notice, in a sentence or two.
- Group the rest by where it happens in the addon (Auction House panel, Ledger, Goblinomics, Sniper,
  Tooltips, Settings), the biggest group first and "Smaller things" last. A fix goes in the group where the
  player saw the bug.
- One line per change, starting with what changed. Merge entries that touch the same thing.
- Known issues say what the player sees and what to do about it, and appear only when there is one.
- Credit reporters and contributors by the name they use there: GitHub names on GitHub, mentions on
  Discord. Never a character, realm or real name they did not give.
- Name no date or version for work that has not shipped.

## GitHub release and CurseForge

The Release workflow publishes the release with the CHANGELOG.md section as its notes (step 6 of
[RELEASING.md](RELEASING.md)). Once it has, fill in the rest around that section and replace the notes:

```sh
gh release view v$V --json body -q .body > dist/notes-$V.md   # add the summary above, the parts below
gh release edit v$V --notes-file dist/notes-$V.md
```

The CurseForge file's changelog (Markdown) gets the same text.

```markdown
<One or two sentences: the changes most players will notice.>

### For players

<from CHANGELOG.md>

### For contributors

<from CHANGELOG.md>

### Known issues

- <What the player sees, and what to do about it. Leave the section out when there is none.>

### Install or update

Update in the CurseForge app, or download `ForeverAuctionatorLedger-v<V>-forever.zip` below and unzip it into
`Interface/AddOns/`. Restart the game afterwards. In game, `/fal new` lists what changed.

Thanks to <GitHub names of reporters and contributors>.

Full changelog: https://github.com/ttik3r/ForeverAuctionatorLedger/compare/v<previous>...v<V>
```

A pre-release (`v$V-rc.N`) is published with the entries waiting in `changes/`. Put one line on top in place
of the summary: "Test build of <V> from release/<V> (<commit>), not on CurseForge. Report what you find with
`/fal bug`."

## Discord

Post it once the release is on GitHub and CurseForge, in the announcements channel. `@everyone` goes on
releases and hotfixes only; a pre-release is posted in the testers' channel without it. Links in angle
brackets (`<https://...>`) post without a preview card. A message holds 2000 characters (4000 with Nitro):
split a longer post at a group heading, with `@everyone` on the first part only.

A release:

```text
@everyone

**Forever Auctionator Ledger <V> is out**

<Two or three sentences: the changes most players will notice, in their words.>

**<Group>**
- <change>
- <change>

**<Group>**
- <change>

**Smaller things**
- <change>

Known: <what the player sees, and what to do about it. Leave the line out when there is none.>

Update with the CurseForge app or the zip from GitHub, then restart the game. In game, /fal new lists what changed.
Notes: <https://github.com/ttik3r/ForeverAuctionatorLedger/releases/tag/v<V>>

Thanks to everyone who reported and tested this one, and to <names, or Discord mentions>.
```

A hotfix:

```text
@everyone

**Forever Auctionator Ledger <V> is out**

Fixes <what the player saw, in their words>.

Known: <only when there is one.>

Update with the CurseForge app or the zip from GitHub, then restart the game.
Notes: <https://github.com/ttik3r/ForeverAuctionatorLedger/releases/tag/v<V>>

Thanks to <Discord mentions> who reported it.
```

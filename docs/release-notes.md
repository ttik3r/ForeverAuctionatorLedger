# Release notes

A release is written up twice from its CHANGELOG.md section: the GitHub release and the changelog of the
CurseForge file. Steps 6 and 8 of [RELEASING.md](RELEASING.md) say when.

## How to write them

- Write for the player: what they see and where they find it ("Settings > Tooltips > Sell verdict"), never
  the code behind it.
- Open with the two or three changes most players will notice, in a sentence or two.
- Group the rest by where it happens in the addon (Auction House panel, Ledger, Goblinomics, Sniper,
  Tooltips, Settings), the biggest group first and "Smaller things" last. A fix goes in the group where the
  player saw the bug.
- One line per change, starting with what changed. Merge entries that touch the same thing.
- Known issues say what the player sees and what to do about it, and appear only when there is one.
- Credit reporters and contributors by their GitHub names. Never a character, realm or real name they did
  not give.
- Name no date or version for work that has not shipped.

## GitHub release

The Release workflow publishes the release with the CHANGELOG.md section as its notes (step 6 of
[RELEASING.md](RELEASING.md)). Once it has, fill in the rest around that section and replace the notes:

```sh
gh release view v$V --json body -q .body > dist/notes-$V.md   # add the summary above, the parts below
gh release edit v$V --notes-file dist/notes-$V.md
```

The GitHub release notes:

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

A hotfix's summary is one sentence: "Fixes <what the player saw, in their words>."

A pre-release (`v$V-rc.N`) is published with the entries waiting in `changes/`. Put one line on top in place
of the summary: "Test build of <V> from release/<V> (<commit>), not on CurseForge. Report what you find with
`/fal bug`."

## CurseForge

The CurseForge file's changelog (Markdown) is the summary, "For players" and "Known issues" from the GitHub
release notes: no "For contributors", no install part, no thanks or full changelog link.

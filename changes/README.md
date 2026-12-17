# Changelog fragments

Each change's changelog entry is its own file here, so pull requests never
edit the same lines of CHANGELOG.md. A release gathers them into
CHANGELOG.md under its version, grouped, and deletes them.

A fragment, `changes/<slug>.md`, names its group in front matter, then gives
the entry as CHANGELOG.md writes it: one list item that starts with its
subject in bold, wrapped at 78 columns.

| `section:` | Group in CHANGELOG.md | For |
| --- | --- | --- |
| `added` | Added | something new the player can use |
| `changed` | Changed | something that works or looks different, or is faster |
| `fixed` | Fixed | a bug the player saw |
| `removed` | Removed | something that is gone |
| `contributors` | For contributors | tests, scripts, docs, CI |

The game's What's new window lists each subject and shows the entry as a help
tooltip on hover, so a player entry is written in the tooltip style
([docs/tooltip-style.md](../docs/tooltip-style.md)): the subject in the
player's words, one short sentence after it saying what it is and where, then
nested items, one fact each, grouped under bold headings when there are
several. A fix needs only its subject and, when it helps, that one sentence.
The subject ends with punctuation unless its sentence goes on in lower case,
since the game drops the bold. Put the issue number in the subject and credit
the person who asked for it or wrote it last, in italics, by GitHub name.

```markdown
---
section: added
---
- **Hide the vendor sell price line (#42).** A Tooltip Editor line that
  removes the game's Sell Price line.
  - For when another addon already shows vendor value.
  - **Click:** the line in the editor's preview turns it on or off.
  - *(thanks @tom)*
```

```sh
scripts/changelog.sh add added --name 42-sell-price --subject "Hide the vendor sell price line (#42)." --text "..."
scripts/changelog.sh check          # validate them (CI runs it)
scripts/changelog.sh show           # the next release's entries
scripts/changelog.sh notes          # the GitHub release's collapsed list of subjects
scripts/changelog.sh build 0.2.0    # at release only
```

Name the file after the Kaneo task or issue and a slug (`ahl-133-sell-price.md`,
`42-mail-crash.md`) so two pull requests never pick the same name. A typo-level
fix needs no fragment.

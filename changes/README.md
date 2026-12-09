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

The subject says the change in the player's words; one or two plain
sentences after it say where to find it and why it matters. The subject ends
with punctuation unless its sentence goes on in lower case, since the game's
What's new drops the bold. Put the issue number in the subject and credit the
person who asked for it or wrote it at the end, by GitHub name:
"(thanks @tom)".

```markdown
---
section: added
---
- **Hide the vendor sell price line (#42).** Settings > Tooltips removes the
  game's Sell Price line, for when another addon already shows vendor value.
  (thanks @tom)
```

```sh
scripts/changelog.sh add added --name 42-sell-price --subject "Hide the vendor sell price line (#42)." --text "..."
scripts/changelog.sh check          # validate them (CI runs it)
scripts/changelog.sh show           # the next release's entries
scripts/changelog.sh notes          # the same with the release notes' emoji headings
scripts/changelog.sh build 0.2.0    # at release only
```

Name the file after the Kaneo task or issue and a slug (`ahl-133-sell-price.md`,
`42-mail-crash.md`) so two pull requests never pick the same name. A typo-level
fix needs no fragment.

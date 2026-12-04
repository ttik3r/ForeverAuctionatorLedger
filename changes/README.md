# Changelog fragments

Each change's changelog entry is its own file here, so pull requests never
edit the same lines of CHANGELOG.md. A release gathers them into
CHANGELOG.md under its version and deletes them.

A fragment, `changes/<slug>.md`, names its section in front matter
(`players` or `contributors`, for "For players" and "For contributors"),
then gives the entry as CHANGELOG.md writes it: one list item, wrapped at
78 columns. Write it for the player it affects, and credit the person who
reported the bug or wrote the change at the end: "(thanks Tom)".

```markdown
---
section: players
---
- Settings > Tooltips can hide the vendor sell price line on item tooltips.
```

```sh
scripts/changelog.sh add players --name tooltip-sell-price --text "..."  # write one
scripts/changelog.sh check                                               # validate them (CI runs it)
scripts/changelog.sh show                                                # the next release's entries
scripts/changelog.sh build 0.2.0                                         # at release only
```

Name the file after the Kaneo task or issue and a slug (`ahl-133-sell-price.md`,
`42-mail-crash.md`) so two pull requests never pick the same name. A typo-level
fix needs no fragment.

# Tooltip writing style

How the addon writes the text a player reads in a tooltip: help tooltips (`Tip:Help`), hover text and the
What's new entries (changelog fragments), which the What's new window shows as help tooltips. Colours and line
kinds: [DESIGN.md](../DESIGN.md), Tooltips.

## Shape

Top to bottom, each part optional except the title:

| Part | Colour | What it holds |
| --- | --- | --- |
| Title | gold | the thing, in a few words |
| Status | orange | what is going on now, only while there is any |
| Intro | white | one sentence: what it is and where it is |
| Heading | blue | a section's name, sentence case, no colon or period |
| Row | grey | one fact, one sentence |
| Term row | gold term, grey text | `Term: text`, the text in lower case |
| Formula | light green | `Per Favor = (fill + crate price) / Favor`, on its own line |
| Key row | gold key, grey text | `Shift-click: put its items on the Auctionator List`, no period |
| Foot | dim | a side note last, like a credit or what a button opens |

A blank line goes before each section, so the parts read as blocks. Every line wraps at 300 px (`S.HELP_WIDTH`).

## Words

- Short: an intro under 20 words, a row one sentence that fits in two lines, a tooltip under about 10 rows. More
  detail goes in Help or the docs.
- One fact per row. Split "A, B, and C when D" into rows; a list of parts is a section with a heading.
- Plain words in the player's terms: what they see and where (`Settings > Selling > Sell verdict`,
  `Crafts > Can learn`), never the code behind it. Button and tab names as shown, capitalised, no quotes.
- Digits for numbers, with units: "14-day median", "within 24 hours", "x2".
- Keys are the `Skin.KEY` labels: Click, Shift-click, Ctrl-click, Alt-click, Right-click, Drag, Press.
- No marketing words, exclamation marks, emoji, dashes as punctuation, or "please". An en dash only marks a missing
  value.

## What's new entries

A changelog fragment ([changes/README.md](../changes/README.md)) is written in this shape. The What's new window
lists its subject; hovering it shows the entry as a help tooltip:

```markdown
- **Crafts > Can learn shows the item a recipe makes (#42).** A row under each
  recipe that makes an item, in Can learn and All recipes.
  - **The row**
    - The item's icon and name in quality colour.
    - x2 when one craft makes more than one.
    - **Profit:** its market value per unit.
  - **Clicks**
    - **Hover:** the item's tooltip.
    - **Shift-click:** link it.
  - Sorting and filtering keep it with its recipe.
  - *(thanks @tom)*
```

| Markdown | Tooltip |
| --- | --- |
| `**Subject.**` | title |
| the sentence after it | intro |
| `- **Heading**` (a bold item alone, 2 spaces in) | heading; its rows are the items under it (4 spaces in) |
| `- Text.` (2 spaces in, after the headed sections or without any) | a row in a section with no heading |
| `- **Term:** text` | term row |
| `` - `a = b / c` `` | formula |
| `- *Note.*` (last) | foot |

A fix needs only its subject and, when it helps, one short intro sentence: the window counts fixes and lists their
subjects.

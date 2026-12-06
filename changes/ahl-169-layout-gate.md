---
section: contributors
---
- The layout allowlist `tests/layout_known.lua` is empty: any layout finding
  (text over text, truncated text, text under a control) fails the UI smoke
  test, and so does `scripts/real_smoke.lua` on real saves. `--report-layout`
  (or `REAL_SMOKE_REPORT_LAYOUT=1`) reports them without failing, and replaces
  `--strict-layout`. The real-saves report lists the sizes and the skin, text
  size and window size cells, never drawn text. Item names that carry a
  Market gear suffix and characters shown without a realm count as names with
  a tooltip.

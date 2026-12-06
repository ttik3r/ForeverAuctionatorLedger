---
section: contributors
---
- The UI smoke test and `scripts/real_smoke.lua` flag text over text, text over
  a control, truncated text and text covered by another frame, at the default
  and minimum window size, normal and largest text size, and all three skins,
  on both modes' pages, Activity Other, the AH panel, item peek, craft detail
  and a mode round trip. The layout allowlist `tests/layout_known.lua` is empty:
  any finding fails the UI smoke test, and so does `scripts/real_smoke.lua` on
  real saves. `--report-layout` (or `REAL_SMOKE_REPORT_LAYOUT=1`) reports them
  without failing. The real-saves report lists the sizes and the skin, text
  size and window size cells, never drawn text. Item names that carry a Market
  gear suffix and characters shown without a realm count as names with a
  tooltip. The headless text width comes from a glyph table measured in the
  browser playground's font (`playground/wow/render.lua`), so a cut label found
  headless is cut in the browser too, with no slack. The taint test now fails
  without a luac (5.1, 5.4 or 5.5) instead of passing on nothing.

---
section: contributors
---
- The UI smoke test and `scripts/real_smoke.lua` now flag text over text, text
  over a control, truncated text and text covered by another frame, at the
  default and minimum window size, normal and largest text size, and all three
  skins, on both modes' pages, Activity Other, the AH panel, item peek, craft
  detail and a mode round trip. `tests/layout_known.lua` lists the findings
  that are still open (AHL-169); a new finding or a listed one that is gone
  fails the test. On real saves the findings are only reported, unless
  `--strict-layout` or `REAL_SMOKE_STRICT_LAYOUT=1` is given. The taint test
  now fails without a luac (5.1, 5.4 or 5.5) instead of passing on nothing.

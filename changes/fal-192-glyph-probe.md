---
section: contributors
---
- **Probe the client's real glyph widths for the layout check (FAL-192).**
  AHLedgerProbe's /ahlprobe glyphs measures the game font, and
  scripts/glyphs_from_probe.lua turns the result into the table the headless
  layout checks use in place of the Palatino estimate.

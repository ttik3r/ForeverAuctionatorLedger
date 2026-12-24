---
section: contributors
---
- **ui_smoke hovers clear the tooltip first, as the game does (AGB-594).**
  Each hover fires OnTooltipCleared before it fills the tooltip, so the
  checks that a tooltip line stays off see the Ledger block they test.

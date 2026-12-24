---
section: removed
---
- **The old AHLedger names are gone (AGB-574).** Macros, WeakAuras and addons
  that used AHLedger must use AGB now.
  - **What you may need to change**
    - /run macros calling AHLedger_ToggleWindow or another AHLedger_ key
      function need its AGB_ name, like AGB_ToggleWindow.
    - Addons and WeakAuras reading AHLedger.API need AGB.API.
    - If you skipped 0.1.7, keys you bound before it need binding again in
      Settings > Key bindings.
  - **What stays**
    - Your recorded data loads as before.

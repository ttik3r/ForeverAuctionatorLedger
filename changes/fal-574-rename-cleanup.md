---
section: removed
---
- **The old AHLedger names are gone (FAL-574).** Macros, WeakAuras and addons
  that used AHLedger must use FAL now.
  - **What you may need to change**
    - /run macros calling AHLedger_ToggleWindow or another AHLedger_ key
      function need its FAL_ name, like FAL_ToggleWindow.
    - Addons and WeakAuras reading AHLedger.API need FAL.API.
    - If you skipped 0.1.7, keys you bound before it need binding again in
      Settings > Key bindings.
  - **What stays**
    - Your recorded data loads as before.

---
section: changed
---
- **The add-on's short name is now FAL (FAL-571).**
  Chat lines start with "FAL:" instead of "AHLedger:".
  - **What moves by itself**
    - Key bindings and windows use FAL inside.
    - Your key bindings move at the first login.
    - Your saved data stays, so going back to 0.1.6.1 still finds it.
  - **What you may need to change**
    - Macros with /click AHLedgerDEButton need /click FALDEButton.
    - Windows the game places by name may open at their default place once.
  - **What keeps working**
    - /run macros calling AHLedger_ToggleWindow and other AHLedger_ key
      functions work until 0.1.7.
    - Addons and WeakAuras reading AHLedger.API keep working.
    - FAL.API is its new name.

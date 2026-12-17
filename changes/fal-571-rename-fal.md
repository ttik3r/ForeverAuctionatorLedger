---
section: changed
---
- **The add-on's short name is now FAL (FAL-571).** Chat lines start with
  "FAL:" instead of "AHLedger:", and key bindings and windows use FAL inside.
  Your saved data stays as it is, so going back to 0.1.6.1 still finds all
  of it, and your key bindings move by themselves at the first login. Macros
  with /click AHLedgerDEButton need /click FALDEButton; /run macros calling
  AHLedger_ToggleWindow and the other AHLedger_ key functions keep working
  until 0.1.8. Windows the game places by name may open at their default
  place once. Addons and WeakAuras that read AHLedger.API keep working;
  FAL.API is its new name.

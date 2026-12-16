---
section: changed
---
- **The add-on's short name is now FAL (FAL-571).** Chat lines start with
  "FAL:" instead of "AHLedger:", and the saved data, key bindings and windows
  use FAL inside. Your saved data and key bindings move by themselves at the
  first login. The old copy of your data stays in the file, unchanged, until
  0.1.8, so going back to 0.1.6.1 finds your data from before the update
  (not what you recorded since: copy the file first); until then the file is
  about twice its size. Macros with /click AHLedgerDEButton need
  /click FALDEButton; /run macros calling AHLedger_ToggleWindow and the other
  AHLedger_ key functions keep working until 0.1.8. Windows the game places
  by name may open at their default place once. Addons and WeakAuras that
  read AHLedger.API keep working; FAL.API is its new name.

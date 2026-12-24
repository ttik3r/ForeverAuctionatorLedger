---
section: changed
---
- **Forever Auctionator Ledger is now Auctionator Goblin (AGB-709).** The same
  add-on under a new name: AGB for short, /agb in chat.
  - **What moves by itself**
    - Your records, settings and safety copy, at the first login.
    - Your key bindings, at the first login.
  - **What you may need to change**
    - Type /agb where you typed /fal.
    - Macros with /click FALDEButton need /click AGBDEButton.
    - /run macros calling FAL_ToggleWindow or another FAL_ key function need
      its AGB_ name, like AGB_ToggleWindow.
    - Addons and WeakAuras reading FAL.API need AGB.API.
  - **Ledger mode or Goblinomics:** the default mode is now called Ledger
    mode.
  - The download also holds a small ForeverAuctionatorLedger folder that only
    hands your saves over; a later release removes it.
  - Going back to an older version after this one finds no records.

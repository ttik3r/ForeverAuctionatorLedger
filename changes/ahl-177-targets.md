---
section: players
---
- Targets: craft stocks, raid prep and the Sniper stock cap are now one list of
  "keep N" targets. Crafts and Sniper show a "Targets (n)" button that opens a
  table with Item, Keep, Have, Short and Source, and a set picker. Raid prep is
  an editable, dated set that ends itself after its day. What is short goes on
  one Auctionator shopping list, "Ledger Targets" (a list you already have
  with that name is updated in place), and the old "AHLedger Crafts" list is
  deleted; a "Ledger Raid prep" list you made stays as it is.
  A craft's detail page has a Keep control, Plan crafts only what a target is
  short, the Sniper reads the targets, and `/ahl keep` edits the same list.
  Existing craft stocks and the stock cap carry over, and so does raid prep if
  you used it (raid counts from every profile, the larger count winning).
  Backups and Export include the targets. The stock cap is now one setting for
  the whole account instead of one per profile, and neither reset in Data &
  backups changes the targets or the cap. `/ahl phase watch` and `/ahl phase
  target` are gone: the set picker's "Watch its items" pins a set's items to
  the watchlist, and the Keep controls or `/ahl keep <item> <n>` set a target.
  Stats > Phases no longer has a raid prep list or its Create shopping list
  button.

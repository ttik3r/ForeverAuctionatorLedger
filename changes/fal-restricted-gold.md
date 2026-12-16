---
section: fixed
---
- **Coin looted in combat is booked as Loot, and old double counts in the
  gold books are repaired.** Looting while the add-on is restricted (in
  combat) no longer lands in Unexplained (restricted): the coin chat line is
  a Loot line, and a coin whose chat line comes just after the reconcile is
  taken out of that line instead of being counted twice. At your next login
  the ledger repairs what the older version saved: a restricted line beside
  the loot that holds the same coins is removed, loot that follows a larger
  restricted line takes its amount out of it, and a line that booked a whole
  balance out at logout is shrunk to what the wallet shows,
  or removed when the gold was still there. Nothing is
  changed when the wallet snapshots do not support it.

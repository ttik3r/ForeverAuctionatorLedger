---
section: fixed
---
- **Auctionator showed "(FAL) Vendor" twice.** Auctionator's API replaces and reads only the first list of a name, so a
  second list of the same name stayed for good. The Ledger now merges such lists into one, with the entries of both and
  none twice, at login, when the Auction House closes and with every write to one of its own lists (the Vendor row
  click, the tool tabs' list button, Crates and the others), out of combat and with the Auction House closed. The
  merged list is made and read back before the old ones are deleted, so a failure never loses a list, and you are
  told once if it could not be merged. Lists you named yourself are never merged. Requested by ttik3r.

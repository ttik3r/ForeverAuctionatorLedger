---
section: fixed
---
- **Sales and expiries find their auction again (FAL-304).** A sale, expiry
  or cancel that the ledger logged without its posting (no deposit, no item)
  is tied to it at the next login: the posting closes as sold, expired or
  cancelled, an expiry counts the deposit it lost, and a Journalator copy of
  a mail the addon logged itself is dropped. New sales and expiries go to the
  posting with the same price and quantity instead of the oldest one, can
  close a posting Journalator imported, and an expiry takes its item from the
  returned item in the mail. A posting a sale closed is no longer booked as
  lost.

---
section: fixed
---
- **A purchase is no longer booked as a cancel fee.** The gold of an Auction
  House purchase made seconds after a cancel was counted twice, as the
  purchase and as the cancel's fee. Money that leaves right after a purchase or
  a buy confirm is the purchase's. Fees recorded that way are cleared once, on
  login, when a purchase in the same minute has the same price (or the same
  total, for a commodity bought in several price tiers). A fee whose cancel
  mail or buyer invoice has not been read yet is not cleaned. A merge or
  import brings its records back through the same step at the next login.

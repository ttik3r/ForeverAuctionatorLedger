---
section: fixed
---
- **The AH panel's Undercut tab checks the auction house before it calls an
  auction undercut (FAL-474, reported by ttik3r).** It used to compare each
  auction with Auctionator's price for the bare item, which for random-suffix
  gear is the cheapest copy of any suffix, and counted your own listings, so
  it marked auctions undercut that were not. Now the Undercut scan button
  searches the AH, one search per press for each item, item level and suffix
  you have up, skips your own listings and marks each row "Undercut by X · n
  ahead", "Lowest" or "Not checked"; the header says how many it checked and
  how long ago. Cancel undercut cancels the auction undercut by the most, one
  per press, instead of opening Auctionator's Cancelling tab; it never
  cancels an auction with a bid.

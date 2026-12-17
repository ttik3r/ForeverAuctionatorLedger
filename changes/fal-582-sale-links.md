---
section: fixed
---
- **A sale linked to the wrong posting is moved to the right one (FAL-582).**
  Before the ledger matched a sale by price, it could link the sale to an old
  posting of the same item at another price that merely held the units. The
  posting the sale came from then stayed open (or closed with no sale), and a
  posting could show more sold than it held, which skewed On the AH, sell
  chance and the price hints. At your next login the ledger moves each such
  sale, on every character and in archived months, to the posting at its price
  that it came from, and gives the old posting its units back. A sale that
  fits no other posting stays where it is, or is left without a posting when
  its posting shows more sold than it held; a sale spread over postings at
  several prices stays on its first posting. The gold of every sale is
  unchanged. A posting that gets its units back and is long past its end is
  closed as lost without a lost deposit, since its expiry may already be
  counted on another posting. A sale at a price that two or more of your
  postings cover together now links to those, not to an older posting at
  another price.

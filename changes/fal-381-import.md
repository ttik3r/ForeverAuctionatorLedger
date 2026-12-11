---
section: fixed
---
- **Importing a data string keeps what it should.** A Replace import keeps
  this machine's own auctions, cooldowns, Auctionator list state and measured
  destroy results, and the one-time cleanups don't run again over the
  imported ledger (nor after Erase records or a reset). A Merge import no
  longer adds a second copy of a posting that sold or expired since the
  export, brings in destroy results, and leaves out records with broken
  fields instead of breaking the totals. Archived repair lines and loot get
  the same repairs as live ones, and a TSM row whose item name isn't loaded
  yet still matches the sale the Ledger already recorded.

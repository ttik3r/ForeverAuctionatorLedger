---
section: contributors
---
- **Backtest of the gold-making calls (FAL-675).** scripts/calls_backtest.lua
  rewinds the saves' Auctionator history to past days, asks the Sniper picks,
  Crafts, Disenchant deals, Vendor deals and the Plan what they would have
  said, and scores each call on what the market did over the next days and
  against today's True Value. It prints a hit rate per tool and reason, the
  worst misses and the rule to fix for each pattern of misses.

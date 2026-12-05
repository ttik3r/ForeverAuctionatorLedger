---
section: contributors
---
- Auctionator's globals, internals and saved variables are touched only in
  Source/Integration, each behind a guarded wrapper with a fallback.
  tests/integration_rule.lua scans Source/ for the rule; PRODUCT.md states it.

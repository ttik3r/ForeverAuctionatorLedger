---
section: contributors
---
- **The playground and the layout sweep can run with many alts (FAL-639).**
  `?alts=24` in the playground, `FAL_ALTS=24` headless and `alts = 24` in a
  release journey's boot add characters up to that count.
  `scripts/release-test.sh` sweeps the layout with 12 and 24.

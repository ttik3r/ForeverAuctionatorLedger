# ForeverAuctionatorLedger agent rules

## Integration owner: `ledger-builder`

The omp session named `ledger-builder` owns integration for this repo.

- Every PR goes through `ledger-builder`: open your PR, then message it (`hc send <address> "<PR # and summary>"`; find the address with `hc ls`). It reviews and merges. Don't merge PRs yourself.
- PC deployments (`scripts/deploy-pc.sh` to the Windows test rig) run only from `ledger-builder`. To get a build on the PC, ask it.

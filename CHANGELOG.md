# Changelog

What changed in each release of Forever Auctionator Ledger, newest first. Entries
for the coming release wait in `changes/` until it is made (changes/README.md).

## 0.1.0 (2026-12-09)

The first public release: an Auctionator plugin that records your auction
house activity and turns it into possible next steps. Every number is after
the AH cut, deposits, cancels and expiries.

### Added

- **A ledger of your auction house gold.** Sales, purchases, expiries, cancels
  and other gold are recorded as they happen, with today, this week and any
  range on the Ledger page.
- **Real profit.** The AH cut and deposits come from the game, and each
  sale's profit uses what you paid: your purchases, a manual cost, your
  crafts' reagents or Mastercraft.
- **Two modes, one click apart.** Ledger keeps it simple with Activity,
  Market, Bags and Stats. Goblinomics adds Plan, Sniper, Crafts, Disenchant,
  Vendor and Crates. The goblin logo or /fal pro switches between them.
- **An Auction House side panel** with today's net, a post price hint, the
  chance to sell and your latest sales.
- **Sell advice in item tooltips:** AH, VENDOR or DISENCHANT, from one sell
  chance worked out from your own posting history.
- **Blackwater.** Postings and sales are tagged with their auction house,
  your faction's (5%) or Blackwater (15%), with the price gap between them.
- **Imports, backups and profiles.** Journalator, Auctionator and TSM
  Accounting imports with undo, automatic backups, export strings and named
  settings profiles.
- **You stay in control.** The addon never scans the AH and never automates a
  protected action: one purchase per key press, no auto-posting, cancelling,
  mailing or vendoring.

Everything, by area:
[docs/features.md](https://github.com/ttik3r/ForeverAuctionatorLedger/blob/main/docs/features.md).

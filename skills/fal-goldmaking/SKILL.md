---
name: fal-goldmaking
description: Research loop for Forever Auctionator Ledger's gold-making tools on live auction house data - find what the market offers (deals, crafts, flips), check every call the add-on makes against it (Sniper picks, Sniper, Crafts, Disenchant and Vendor deals, Flips, Crates and Writs, Plan, Bags, Level up, Services, Mass buy, Undercut), and turn each wrong call into a rule to fix, with a test. Use when asked to find gold-making opportunities, test the deal or craft tools against the live AH, or improve how the add-on finds deals.
---

# Gold making on live data

The add-on's tools guess what a player should buy, craft and sell from Auctionator's scans. This is a loop that checks
those calls against what the market did and learns from it: every gap is either a missed opportunity or a false one, and
each wrong call becomes a rule in the add-on to fix, with a test. Tools and their data:
[playground/README.md](../../playground/README.md), "Live data".

## Run

```sh
scripts/fetch-live.sh                    # snapshot from ahprice.com (10 requests an hour free: one run uses 2)
lua5.1 scripts/live_smoke.lua            # FAL's picks on it, next to the market's
lua5.1 scripts/live_smoke.lua --item 13444,8831   # one item in detail
lua5.1 scripts/live_smoke.lua --top 60           # more rows of every section
lua5.1 scripts/raid_backtest.lua         # the raid checklist (RAID.ITEMS, keep = N) against the prices since the unlock
lua5.1 scripts/calls_backtest.lua        # score FAL's past calls on what the market did next, with the rule behind each miss pattern
lua5.1 scripts/calls_backtest.lua --sweep --no-relax --tools sniper   # each deal-math constant nudged, scored on both halves
lua5.1 scripts/calls_backtest.lua --sweep --no-relax --tools plan     # the Plan of 5s to 50g under each bankroll curve
```

Saves come from `scripts/fetch-saves.sh`. The snapshot has each item's floor and True Value, not its listings or sales:
sales a day are FAL's own estimate from the saves. A snapshot older than a few hours is stale: fetch again before
judging a deal.

## Doable now

The section before Findings lists what a player could do today on market data alone (floor against True Value with 20+
samples and 1+ sold a day, or a craft that pays at True Values), best net first, each with its risk. Its listings are
synthetic (one unit at the floor): read the risk before calling one real, then compare the list with what FAL's picks and
Plan offer.

## Past calls

Every run keeps its calls (`calls.tsv` beside the snapshot) and scores the earlier ones on the new snapshot: fetch and
run at least once a day, and read "Past calls" first. A group that loses (FAL's picks, a risk flag, or the skips that
would have paid) is a rule to check, as below.

## Check each finding

The Findings list is where FAL and the market disagree. True Value is an estimate, not the truth; settle each one:

1. `--item <id>` shows the item's days, floor, True Value, FAL's sales a day, DealMath's verdict and FAL's value.
2. Real gap in FAL: the market's numbers hold up (enough sales a day to resell, True Value from enough samples, a
   floor that held for days). Name the rule that made FAL wrong (file and function).
3. FAL right, the market's arithmetic wrong: thin sales, a flooded item, one cheap listing, a price that just moved.
   Note it, and if the tool itself misleads, fix `scripts/live_smoke.lua`.

## Turn it into work

- One Kaneo task (or GitHub issue) per rule, with the numbers: item, price, FAL's value, True Value, sales a day, and the
  `live_smoke` command that shows it. Check for an existing task first.
- A fix follows [skills/fal-contributing/SKILL.md](../fal-contributing/SKILL.md): a failing test in `tests/` that
  rebuilds the case from made-up history (never values from the saves), then the change. Run `live_smoke` again before
  and after and say what moved in the PR.
- The saves are personal: findings name items and market prices only, never characters, gold or the saves' own records.

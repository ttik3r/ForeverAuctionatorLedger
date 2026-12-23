---
name: fal-goldmaking
description: Research loop for Forever Auctionator Ledger's gold-making tools on live auction house data - find what the market offers (deals, crafts, flips), compare it with what Sniper picks, the Sniper, Crafts, Disenchant and Vendor deals recommend, and turn each real gap into a task and a fix. Use when asked to find gold-making opportunities, test the deal or craft tools against the live AH, or improve how the add-on finds deals.
---

# Gold making on live data

The add-on's tools guess what a player should buy, craft and sell from Auctionator's scans. Live data says what the
market offers now, so the two can be compared: every gap is either a missed opportunity or a false one, and each is a
rule in the add-on to fix. Tools and their data: [playground/README.md](../../playground/README.md), "Live data".

## Run

```sh
scripts/fetch-live.sh                    # snapshot from ahprice.com (10 requests an hour free: one run uses 2)
lua5.1 scripts/live_smoke.lua            # FAL's picks on it, next to the market's
lua5.1 scripts/live_smoke.lua --item 13444,8831   # one item in detail
lua5.1 scripts/raid_backtest.lua         # the raid checklist (RAID.ITEMS, keep = N) against the prices since the unlock
lua5.1 scripts/calls_backtest.lua        # score FAL's past calls on what the market did next, with the rule behind each miss pattern
lua5.1 scripts/calls_backtest.lua --sweep --no-relax --tools sniper   # each deal-math constant nudged, scored on both halves
```

Saves come from `scripts/fetch-saves.sh`. The snapshot has each item's floor and True Value, not its listings or sales:
sales a day are FAL's own estimate from the saves. A snapshot older than a few hours is stale: fetch again before
judging a deal.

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

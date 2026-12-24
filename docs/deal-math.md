# Deal math

How the addon decides that something is a deal: how far Auctionator's price data can be trusted, what an item
really sells for, how fast the market takes it, and what a deal is expected to make. `Source/Ledger/DealMath.lua`
holds the shared rules; Sniper Recommended (`SniperPicks.lua`), the Disenchant, Vendor and Crafts screeners and Plan
(`Plan.lua`) read them. Every constant below was set from a backtest on a real save (counts and ratios only; see
[Backtests](#backtests)).

Copper throughout. `d` = days, `σ` = sigma, `ln` = natural log.

## Data quality

Auctionator keeps, per item and day, the lowest price seen and the units listed. Of the last `WINDOW = 14` days:

| Rule | Reason when it fails |
| --- | --- |
| at least one price | `noPrice` |
| today's price at most `MAX_AGE = 3` days old | `stale` |
| at least `MIN_DAYS = 3` days with a price | `thin` |
| `σ < MAX_SIGMA = 0.5` | `volatile` |

`σ` is a robust volatility of the daily lows: `σ = 1.4826 × median(|ln low − median(ln low)|)`, the
[median absolute deviation](https://en.wikipedia.org/wiki/Median_absolute_deviation) scaled to a standard deviation, in
log terms like [price volatility](https://en.wikipedia.org/wiki/Volatility_(finance)). One wild day does not move it;
a price that swings day to day does.

Data that fails a rule is never a deal. It is counted and shown instead ("with prices too thin or unsteady left
out"), so an empty list says why it is empty.

## Price

- **Usual price** `price`: the [weighted median](https://en.wikipedia.org/wiki/Weighted_median) of the daily lows, each
  day weighted `0.5^(age / HALF_LIFE)` with `HALF_LIFE = 3` days, the decay of
  [exponential smoothing](https://en.wikipedia.org/wiki/Exponential_smoothing). A drop that holds for a few days becomes
  the price; a plain 14-day median keeps the old price for a week and calls the new one a dip.
- **Market value** (`Market.ComputeValue`: the tooltip, Market, the Sniper's value, Crafts, held stock) is the plain
  14-day median of the daily closes, except after a step: when the latest 3 priced days are all under
  `VALUE_STEP = 0.6` × that median, or all over it / 0.6 (and 3+ days come before them), the value is the median of the
  latest closes on that side ([design.md](design.md#market-value)). One or two odd days leave the median; volatility is
  then read over those closes only. A day's close is often Auctionator's daily low, which one listing can set, so a
  step down also needs `VALUE_STEP_LISTED = 5` units listed on each of those 3 days (`MIN_VOLUME`); an unknown count
  is not enough. A step up needs no count: the low rose past every cheaper listing.
- **Safe price** `safe = price × e^(−RISK_Z × σ)`, `RISK_Z = 0.7`: the price a resale is planned at. The next days' low
  beat it in 70% of past dips.
- **Fresh dip**: a low counts as a dip only when it is new. The previous priced day's low `prev` at least
  `FRESH = 0.85` of the usual price means yesterday was normal and today fell; under it, the low has held for two scans
  (`held`), and a price that moved down and stayed is the new price, even while the usual price, which lags a falling
  market, still reads high. Auctionator keeps one low per day, not how many units sit at it, so a held low is the only
  sign of a level that is not a lone listing. That holds from `HELD_VOLUME = 25` units listed a day: on a thinner item
  the low that stayed is most likely the same listing, unbought, and stays a dip. A dip is new only when the day before
  it was scanned: with days without a price between `prev` and the newest low (`gap > 0`), the price may have fallen on
  one of them and held since, so the dip is not known to be new (AGB-670). Daily scans lose nothing; the first scan
  after days away picks no dip.
- **Sell price** of what you hold or craft: `min(safe, today's lowest − UNDERCUT)`, `UNDERCUT = 1`. A unit bought at
  today's dip resells at `safe` (the dip is the one you bought); a unit bought at a held low, or at a low after a gap,
  resells like one you hold, under today's lowest: resale must undercut that low, not reach the safe price.
- **After the cut**: `sell − floor(sell × cut)`, the AH's own rounding (5% at a faction AH).

## Selling

- **Volume** = median units listed a day. Under `MIN_VOLUME = 5` the price error doubles, so a thin item needs sales of
  your own to be planned on.
- **Demand** `D` (units a day the market clears) = `MARKET_SHARE = 0.4` × the mean drop of the units listed between
  consecutive days, read from `MIN_PAIRS = 2` pairs on; the larger of that and your own pace (sold in SellChance's
  window / its days; counted sales, so not discounted). A drop in the listings is a sale, but also an expired or
  cancelled auction (the day's low is all Auctionator keeps), so reading every drop as a sale makes the market look
  faster than it is: a market dropping 10 units a day takes 4 for the maths. Your own postings take over through
  `OwnScale` (below): with many closed postings the chance is yours, whatever the share. An event can scale the result
  (`demandMult`, off by default). No demand known means no deal.
- **Days of supply** = `listed / D`, the sell-through measure of
  [days in inventory](https://en.wikipedia.org/wiki/Days_in_inventory), common AH-tool practice.
- **Days of sales of a purchase** = `qty / D` (`BuyDays`): the Sniper's and Mass buy's confirm steps warn ("That's
  about N days of sales.", `BUY_DAYS_WARN = 3`) when the rounded figure is above 3: units you buy beyond what the
  market takes in a few days sit in your bags or on your postings. It is a warning only: the quantity is never changed
  and the buy is never blocked. No known `D` means no warning.
- **Flood**: today's listed units over `FLOOD = 1.5 ×` the usual and `FLOOD_MIN = 5` or more over it. A dip in a wave
  of new listings is the new price, not a dip, so it is no buy; on a thin item a few more listings are no wave.
- **Units sold** of `n` you list within `t` days, listed `L` competing:

  `Sold(n) = n × (1 − e^(−D t / (n + QUEUE_SHARE × L)))`, `QUEUE_SHARE = 0.05`

  You undercut, so buyers reach your units first, but each competing unit takes a share of a queue place: the
  [order book](https://en.wikipedia.org/wiki/Order_book) is not empty. Sales arrive as a
  [Poisson process](https://en.wikipedia.org/wiki/Poisson_point_process). Each further unit sells less often
  (`Marginal(k) = Sold(k) − Sold(k − 1)`): your own listings are the
  [market impact](https://en.wikipedia.org/wiki/Market_impact).
- Your own sell chance `c` (SellChance, at the same horizon) is blended in when it rests on postings of yours
  (`OwnScale`): a market chance `p` becomes `min(1, p × (1 + w × (c / p₁ − 1)))`, `p₁` the market's chance for one
  unit and `w = n / (n + OWN_K)`, `OWN_K = 5`, from your `n` closed postings, sold or not: a
  [credibility](https://en.wikipedia.org/wiki/Credibility_theory) weight, so a few postings of yours barely move the
  market's chance, and many make it yours, a record of never selling included. Its prior for items you never posted is
  not used: a guess is not demand.

## Expected value

`EV = sold × sellNet − (units − sold) × deposit × reposts − cost`

An unsold unit is worth nothing at the horizon (the conservative reading) and costs its deposit once per 24 h post.

## Sniper Recommended

A screener: one item at a time, no portfolio. An item is picked when, in this order, it has a price, a fresh one
(scanned today), enough days, a steady price (`σ < 0.5`), enough volume, today's price at or under the chosen share of
`price`, no flood, a fresh dip (not `held`: the low did not already sit there yesterday, counted as `settled`; and the
day before it scanned, `gap = 0`, counted as `unscanned`), and a profit `afterCut(safe) − today's price` of at least the
minimum. The page counts each reason an item was left out.

A pick is a lead for a live Sniper scan, not a confirmed buy: Auctionator's one low per day does not say how many units
sit at it, nor whether it is still listed.

## Disenchant, Vendor and Crafts

Screeners of things bought for a use other than resale (`DEDeals.lua`, `VendorDeals.lua`, `Crafting.lua`). A row fits
the settings and makes money on data good enough to trust; a would-be deal on data that is not is counted ("not
enough data"), never shown.

- **Listing**: an auction runs 24 h at most, so a listing Auctionator last saw over `LISTING_DAYS = 1` day ago is gone
  (`stale`).
- **Disenchant value**: per material, `u = chance × qty` units a disenchant yields, sold within `SELL_DAYS = 1` with
  `p = Sold(u) / u` (your own sell chance blended in): `worth = u × (p × net − (1 − p) × deposit)`, `net` the sell price
  after the cut. An essence is sold as the better of its two sizes (3 lesser = 1 greater, either way): per unit lesser =
  max(lesser, greater / 3), greater = max(greater, 3 × lesser), with the units, sell chance and deposit of the size it
  sells as. A material without trusted data counts as nothing; a deal only at its price today is counted (`thin`).
  `profit = DE value − price ≥ max(1c, minimum deal profit)`.
- **Skill** to disenchant, Classic's table: 1 up to item level 20 (25 for rare gear), 25 more per 5 levels, 225 above 60.
- **Vendor**: `vendor price − AH price ≥ max(1c, minimum deal profit)`: no cut, no deposit, no resale risk. Using an
  item and then selling it to a vendor loses `AH price − vendor price` a unit: off by default (Settings).
- **Crafts**: a material priced from the AH's data needs trusted data; the product sells at the sell price with
  `p = Sold(q) / q` of its `q` units (your own blended in), `expected = p × net − (1 − p) × deposit`, and
  `profit = expected − cost ≥ 1c`: a loss is never listed. A recipe counts as not enough data only when it would pay at
  today's prices, at least the minimum profit per craft.
- **Plan** sees more than these lists, and weighs it at its own horizon: every recipe with its materials priced, and
  the gear with a fresh listing that would pay to disenchant once every material unit sold (a plan row, never shown in
  the Disenchant list). It takes a disenchant's profit when every unit sells and applies its own chance, shared between
  the deals, so no sell chance is taken twice.

## Plan

The deep advisor: what to do with an amount of gold.

- **Quantity**: units of a buy and crafts of a recipe are added while the next one's expected value is positive, the
  marginal rule of the [newsvendor model](https://en.wikipedia.org/wiki/Newsvendor_model). Units you hold and list, and
  the crafts the plan keeps, come first in the queue.
- **Shared demand**: disenchants into the same material queue behind each other; each deal's material sells after the
  units the plan already lists of it (its kept buys) and the kept deals before it yield. A craft, buy or disenchant
  the plan leaves out takes no place in the queue.
- **Action value**: `net = chance × (profit + cost) − cost − (1 − chance) × deposit × reposts − trade`; `ret = net / cost`.
  `trade = TRADE_COST = 50s` for a purchase to resell, disenchant or vendor (buys and flips included): the time and
  effort of one search, buy and post, the price of the trade itself. Crafts and crates buy nothing to resell and carry
  none. A pile of pennies is a pile of clicks: 20 buys of 10s each are 20 trades. The price tiers of one commodity are one
  search and one buy: the first tier the plan takes pays the trade, and `MIN_COST` is judged on the tiers together.
- **Candidates**: the last Sniper scan's buys, then the Sniper Recommended deals of items the current scan did not search
  (one unit at the price Auctionator saw, when the marginal rule says it pays; left out when ScanDiff saw it sold out
  since; not checked live: leads for a live Sniper scan, always low confidence, so a confidence floor hides them), crafts,
  disenchants and vendor deals.
- **Merchant resale** (AGB-689): an item a merchant sells for gold (recorded when its window opens) whose sell price
  after the cut beats its unit price `c / stack` (the purchase's price over the units it gives). Bought in whole
  purchases while the next one's expected value is positive (the marginal rule, its units behind every other buy of the
  item), at most the merchant's stock and `MERCHANT_MAX = 100` units. It pays the trade and `MIN_COST` like a buy.
  Its confidence is the market's: the price paid is set. Items sold for another currency, and those under a standing
  the character was not seen to have, are left out.
- **Worth a click**: a purchase costs at least `MIN_COST = 50s` (a price that low is noise: a copper-dust listing shows a
  return of thousands of percent and earns nothing; counted in the banner as "costing under 50s"), then
  `ret ≥ MIN_RETURN = 10%` and `net ≥ Min profit` (the setting, default 1g, 0 = no floor), both after the trade. Below
  that is price noise or pennies.
- **Small amounts** (AGB-687): under `BANKROLL = 100g` the trade cost, the minimum cost and the default Min profit
  scale with the amount (Invest, else the gold on hand): each is multiplied by `amount / BANKROLL`, rounded, at least
  1c (`Plan.Limits`). A trade costs a starting player's time in proportion to what he has, so 5s plans with a 3c trade,
  a 3c minimum and a 5c Min profit, 50s with 25c, 25c and 50c, 5g with 2.5s, 2.5s and 5s. A Min profit the player
  typed stays as typed. At or over 100g, and with no amount known, the limits are the constants and the plan is the
  same as without scaling. The summary note and the (?) name the scaled limits.
- **Rank**: actions that need no gold first, then by `net`, the expected gain of one trade after its cost, ties by
  `ret`. Not `net / gold / day`: that puts a near-zero price first whatever it earns, because a return per gold
  is a ratio, and a trade costs a click however small it is. The return stays a floor (`MIN_RETURN`).
- **Selling window**: an item sells within the days its market needs to take `WINDOW_UNITS = 7` units at its pace
  `D` (units a day), `days = ceil(7 / D)`, from `WINDOW_MIN_DAYS = 2` (bulk: 3.5 a day or more) to
  `WINDOW_MAX_DAYS = 7` (about a unit a day: gear, recipes). Every action reads its own item's window: the sell
  chance of each unit (your own chance too), the deposits of its 24 h reposts and the days it holds the gold. One window
  for all gave a slow item almost nothing in 2 days (a unit a day sells a unit with chance `1 − e^(−2)` at best, the next
  with far less) and a bulk item a week it never needed. The Time setting keeps its meaning at the ends: Quick gives
  each item its own window, Week gives every item 7 days. The summary names the windows of the steps ("2-7 days").
- **Concentration**: at most `MAX_SHARE = 25%` of the amount on one item, a fixed cap in place of
  [Kelly sizing](https://en.wikipedia.org/wiki/Kelly_criterion), whose full stake overbets on estimated odds; see
  [diversification](https://en.wikipedia.org/wiki/Diversification_(finance)). One action per plan may go over it,
  up to `BIG_SHARE = 50%` of the amount on its item: the first, in rank order, that is a buy or a flip from a listing with
  `ret ≥ BIG_RETURN = 30%`, a resale (before the cut) of `BIG_GAP = 1.4` times the price paid and a sell chance of
  `BIG_CHANCE = 90%` or more. The gap stands for the next listing: once the cheap listing is gone the market's price is
  where the others sit, so a price far under the market's safe price is a wide gap to the next listing. The detail panel
  says why it is over the cap. Two or more would be a bet on estimates, so the rest stay under the cap.
- **Free up gold** (held stock): the Bags page's verdict decides, so the Plan never contradicts it. Sell to a vendor
  when the verdict is vendor, or AH with the item on Results' stop list: the AH keeps losing deposits on it. Relist when
  the verdict is AH and nothing of it came in within its selling window: the units `k` after yours on the AH are posted
  while `chance_k × sellNet − (1 − chance_k) × deposit × reposts > vendor`, the rest are worth more vendored. A vendor
  sale needs no gold and frees `vendor × units` now: the plan's amount grows by it before funding, so the gold funds the
  later actions.

## Backtests

On a real save, by [backtesting](https://en.wikipedia.org/wiki/Backtesting): each day's deals priced with that day's
data, then checked against the next days' lows.

**The data** (7,681 items): the daily lows of 16% vary by 100% or more of their mean (coefficient of variation); for
20% the highest daily low is 10× the lowest or more; 11% list under 5 units a day.

**Resale price** (10,090 dips at or under 70% of the 14-day median, realised = median low of the next 3 days):

| | Old: 14-day median | New: recency-weighted median |
| --- | --- | --- |
| bias (log) | −0.275 (overstates by ~24%) | −0.002 |
| median error (log) | 0.480 | 0.390 |
| overstates by over 10% | 64% | 47% |

The realised price beats `safe` in 70% of dips. Error by data: `σ ≥ 0.5` 0.511 against 0.044 under `σ < 0.1`;
volume under 5 a day 0.248 against 0.089–0.132.

**Sell chance** on 342 closed postings, as a [Brier score](https://en.wikipedia.org/wiki/Brier_score) (lower is
better): old 0.274 (postings it gave 3% sold 73% of the time), new 0.157.

**Market demand** (`MARKET_SHARE`), on 191 closed postings of your own with price data the day before, one unit sold
within the posting's 24 h against `Sold` for one unit at the full drop rate: of the 72 single-unit postings 78% sold
and the full rate said 78% on average, but it said 98% for the 40 it rated at 90% or more, of which 85% sold, and for
the 37 priced at 1.15× the day's low or more (a pick resells at its safe price, well over the dip) it said 74% where 62%
sold. The share that fits best by log-likelihood, with a 95% bootstrap interval: 0.46 (0.20–0.78) over the single-unit
postings, 0.30 (0.18–0.56) over those priced at 1.15× the low or more; Brier score at the full rate 0.294 and 0.402,
at 0.5 0.286 and 0.347, at 0.4 0.291 and 0.335. 0.4 sits inside both intervals and a hair off the best Brier score of
the first; the second is the case a pick is. Postings of stacks (118 of 190) sold 93% of their units against 74% said:
your postings are items you know sell, so they say nothing against a discount, and a stack's units sell to one buyer,
which the one-unit-at-a-time rule does not model; they are left out of the fit. On the Dec 14 scan (offline, Plan's
buys from picks), the share of actions with a 2-day chance of 95% or more falls from 83% (19 of 23) to 36% (4 of 11) and
the median chance from 0.99 to 0.94; 12 actions fewer are funded as the market takes fewer units.

**Floods**: dips lost money after the cut in 17–22% of cases at under 1.5× the usual listings, 25–29% at 1.5–3×, 37%
over 3×.

**Fresh dips** (AGB-546): 40 days of lows, each day's dips at or under 80% of the usual price (3,452 dips; the next
day's low and the next 3 days' median are the outcome). 396 (11%) had a previous low under `FRESH` of the usual price:
their low was still there the next day (within 10%) in 48%, against 36.5% of the others, and the resale at
`min(safe, median of the next 3 days)` lost money after the cut in 29%, against 23.5%. Leaving them out takes the share of
dips whose low persisted from 37.6% to 36.5% and the losers from 24.2% to 23.5%. At the Sniper's defaults (70%, 5 listed
a day, 1g profit) only 183 dips remain, 31 of them held, 20 of those with a next day: too few to tell (persisted 38.3%
before, 38.8% after). The effect is small because a held low usually becomes the usual price within 3 days, which the
recency-weighted median already follows; the rule catches the days in between, when a falling price looks like a dip.
On the Dec 14 scan (offline, Sniper Recommended): 31 picks before, 15 after (28 items counted as held); Plan's buys from
picks 23 before, 12 after. Half of the old picks had already sat at their low on the previous scan.

**Held on thin items** (AGB-684, `HELD_VOLUME` = 25): `scripts/calls_backtest.lua --no-relax` on 16 replayed days, each
Sniper pick resold at the floor of the next 3 scanned days (AGB's resale price at most) after the cut. Held lows let
back in on items listed under 25 a day made money in about 90%. Sniper: 476 picks made 296g, 78% made money, before;
519 made 384g, 79%, after. 1 and 5 scanned days ahead: 232g to 289g, 272g to 299g. The older half barely changed (109g
to 115g; few held lows in its days), the newer half 187g to 269g (made money 82% to 84%); in a replay with AGB-670 and
AGB-683 in, more on each of the 8 days it fired. The Plan made 84g to 88g. Dropping the rule for every item instead
also lets back in held lows of items listed 25+ a day, and those made money in only 57-60%.

**Market value step** (AGB-645, `Market.ComputeValue`'s `VALUE_STEP`): 38 days of lows to 14 Dec, each day an item had
6+ priced days in its 14 and 2+ in the next 3, the realised price the next 3 days' median low. The rule as shipped
moved the value by more than 10% on 251 item-days (187 keys, 140 down, 111 up); its median log error fell from 0.803
to 0.583 and it was closer on 59%. On liquid keys (10+ priced days, 5+ listed a day): 19 item-days, 1.221 to 0.436,
closer on 74%. By side, without the listed floor: steps down were closer on 64% (171, 0.958 to 0.633), steps up on 48%
(111, 0.509 to 0.504, no better and no worse than the median). The floor of 5 listed on each of the 3 days kept 140 of
the 171 steps down, closer on 67%; the 31 it dropped were a coin toss (about 50%). 10 listed kept 123 at 73%. Only 1 step
down had 1 unit listed on its latest day. The realised price is the next days' low too, so a cheap listing left unsold
for days scores as right here; the floor is what guards a thin market against it. Without the floor: a threshold of
0.5 or 0.7 scored alike (closer on 57%, 169 and 536 item-days); 2 days instead of 3 fired on 1,522 and was worse than
the median (0.549 to 0.705, closer on 44%): two odd days are noise. Measuring the latest days against the median of the
days before them, not the whole window, fired 6× as often and was worse (0.462 to 0.481, closer on 47%).

**Sniper Recommended**, 8 days: 767 picks with 43% losers and a realised profit of 0.20× the promised, before; 51 picks
with 29% losers and 0.50×, after.

**Min listed a day** (AGB-678, `SniperPicks.DEFAULT_MIN_VOLUME` 5 to 3): `scripts/calls_backtest.lua --sweep` on 16
replayed days, each pick resold at the floor of the next 3 scanned days (AGB's resale price at most) after the cut. At 3:
older half 250 picks, 78% made money, 148g (109g at 5, 74%), return on gold paid 9% (7%); newer half 277, 81%, 258g
(187g, 82%), 19% (17%). At 10 both halves made less. The 52 picks it adds (with AGB-670's unscanned rule) made money in
84%, 105g at a 29% return, mostly thin recipes, patterns and gear; one recipe made 61g of it, and without the three best
the rest still made 23g. The 11 it pushes past the 50 a day made 0.14g. At 1 and 5 scanned days ahead the same: 247g
against 176g and 283g against 230g, made money 71% and 82% against 70% and 80%. 4 was no better than 5 at 1 day ahead.
With AGB-670 it made more on 12 of 13 replayed days (the 13th: 3g less), 369g against 264g, and the same at 200 picks
a day (370g against 264g).

**Flood minimum** (AGB-683, `DealMath.FLOOD_MIN` = 5): with `FLOOD` alone an item usually listed 4 a day was flooded at
7. `scripts/calls_backtest.lua --no-relax` on 16 replayed days, each Sniper pick resold at the floor of the next 3
scanned days (AGB's resale price at most) after the cut: 476 picks made 296g, 78% made money, before; 491 made 327g,
79%, after; more on both halves (109g to 122g, 187g to 205g, return 7% to 8% and 17% to 18%). At 1 and 5 scanned days
ahead the same. With the Sniper's min listed a day at 3 (AGB-678) the thin items it lets in gain most: older half 148g
to 210g, newer 258g to 356g. The picks it adds are thin gear and recipes; on items listed 10 to 24 a day they made
nothing. 3 was no better than without it; 10 made more with a resale promised further over what it made. The Plan
was unchanged.

**Plan**, standing 1, 3, 5 and 7 days back: 6, 11, 17 and 15 actions before, every day with pennies (under 1g), and up
to 11 with guessed sell chances, resale over the safe price or more units than the market takes; 0, 0, 2 and 1
after, none of those patterns. Over 8 days of next-days' lows the old plan realised far under its promise on several
days, a loss on some; the new one funded 3 buys.

**Plan bankroll** (AGB-687), `calls_backtest.lua --sweep --tools plan` over 16 replayed days, each plan judged on the next
3 scanned days, the saves' Invest and Min profit set aside: with the full limits a 5s or 50s amount funded nothing on any
day and 5g funded 5 actions in all. Linear scaling to 25g, 50g, 100g, 200g and 500g, and a square-root curve to 100g and
500g, were compared at 5s, 50s, 5g and 50g. The square root keeps the minimum cost over a silver at 5s and funds nothing
there; 25g and 50g leave 50g amounts unchanged. 100g linear has the best or near-best share of actions that made money
at each amount, about 3 to 6 actions a day, and keeps every plan from 100g up identical. Before and after, at 5s: 0 and
46 actions (91% made money, 78.6s made); 50s: 0 and 67 (91%, 5.31g); 5g: 5 (60%, 2.90g) and 97 (79%, 29.5g); 50g: 38
(74%, 55.7g) and 72 (76%, 86.4g); 100g and 500g: the same output.

**Plan ranking** (AGB-547), on a 25g amount from a real scan, offline: ranked by return per gold per day, the plan funded 21
buys for 8.8g expected, 7 of them costing 10s or less (the first at 5 copper, a 24,975% return), each a search, a buy
and a post. With a trade costing 50s and no purchase under 50s, it funds 2 buys for 3.9g expected, costing 3g and 6g;
13 purchases are left out under the minimum cost and 15 fall under the return floor once the trade is paid.

**Plan selling window and cap** (AGB-548), on a 200g amount (a quarter is 50g) from the same save, offline: with one
window of 2 days the plan funded 3 buys for 5.9g expected, none of them slow sellers: the slow ones with a wide gap
fell under the return floor. With the window of each item (7 days for the items that sell about a unit a day, 5 to 6
for 1.2 to 1.7 a day, 2 for the 5 to 12 a day) it funds 5 buys for 36.6g expected, 110g in; the best one costs just
over a quarter of the amount and goes over the cap on its own conviction (a 35% return, a resale 1.4 times the price).
On the 25g amount the same 2 buys are funded (3g and 6g) for 4.7g, 3.9g before, and the 3 slow ones wait: over budget or
over a quarter of it.

**Disenchant, Vendor and Crafts**, on the same save: Disenchant 4,153 rows before, every one on a listing over a day old
or untrusted materials; 3 after, none. Vendor under-price 2,862 rows, 90% on listings over a day old; 281 after, 2,581
counted stale. Use then vendor 6,940 rows, each a loss; off by default after (1,095 when on). Crafts 60 rows, 80%
losses and 92% with a loss or untrusted data; 5 after, none.

Against your own outcomes, the day before each event: on 424 sales, today's low as the price (the screeners' before)
came in 14% under the realised price (median error 0.188 log) and over it by more than 10% in 6%; the sell price 30%
under (0.357), over by more than 10% in 1%, 13 sales not enough data. On 332 closed postings, "every unit sells" (the
screeners' before) scores a Brier of 0.157 and the chance capped by your own sell chance 0.177 on the 321 with data:
calibrated from 0.8 up (0.94 said, 0.87 sold, 210 postings), too low under 0.2 (0.08 said, 0.62 sold, 24 postings, 23
capped by your own sell chance). The market's chance alone scores 0.164; your own blended in (`OwnScale`, AGB-359)
0.151, better in both halves of the postings (0.172 and 0.130 against the cap's 0.196 and 0.159), with 3 postings said
under 0.2 (all sold) where the cap had 24. Weighting by your units sold alone scored 0.149, but gave an item you
posted 20 times and never sold the market's whole chance.
The save holds no sales of disenchanting materials, so the DE value itself has no outcomes to check.

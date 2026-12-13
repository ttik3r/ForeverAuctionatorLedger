# Goblinomics: Ledger and Plan replace Home (AHL-105)

Mockups (decided): `sandbox/ledger-tools/a-one-card.html`, `sandbox/plan-invest/plan.html`, `sandbox/plan-invest/chores-a-ledger.html`.

## Goal

Home tried to be a dashboard and a to-do list at once, and mostly listed small vendor chores. Goblinomics gets two pages with one job each:

- **Ledger**: how am I doing, and what needs me. The same page as in Ledger mode, plus one "From your tools" card fed by the modules that are on.
- **Plan**: "I have 20g, what do I do with it?" Buys, restocks and crafts ranked by return on the gold, filled within the amount.

Everything comes from the player's own records, Auctionator prices and the Sniper's last scan. Nothing needs curated news or addon updates to stay useful.

## Navigation

- Goblinomics row: **Ledger · Plan** · Market · Activity · Sniper · Restock · Crafts · Disenchant · Vendor · Bags · Stats. Home is gone.
- Entering Goblinomics lands on Ledger. `/fal plan` opens Plan.
- Ledger is the existing `ledger` page (`UI/LedgerPage.lua`), with the range dropdown and Filters as in Ledger mode.
- Plan keeps the tool key `plan` (`UI.GOLD_MODES`, `settings.goldTab = "plan"` stays valid); only the label changes from Home to Plan.
- A tool whose module is off falls back to Ledger, where it fell back to Home before.
- Plan is not a module. With Sniper, Restock and Crafts all off it shows: "Plan uses Sniper, Restock and Crafts. Turn one on in Settings > Modules."

## Ledger: "From your tools" card

Goblinomics only. One full-width card under the summary line, above the Net worth / Profit curve / Since last login row. Lines flow in two columns. Each line is a label, a short text and a number on the right, with a `>` that opens its destination. A line appears only while its module is on and it has something to say. The card hides when it has no lines.

| Line | Module | Text (example) | Number | Opens |
|---|---|---|---|---|
| To do | always (parts gated) | collect 2 mails (1 expires in 1d) · relist 3 · post 22 | mail gold | Bags |
| Sniper | sniper | 3 buys from the last scan | best +4.2g | Sniper |
| Restock | restock | 5 items below stock | to refill 38g | Restock |
| Crafts | crafts | Greater Fire Protection Potion | +1.1g each | Crafts |
| Disenchant | disenchant | 4 bag items worth more as dust | +1.6g | Disenchant |
| Vendor | vendor | 13 bag items worth more to a vendor | +2.4g | Vendor |
| Bags | bags | In bags at the best way each | 41g | Bags |
| Market | market | 2 watched items moved over 10% | Black Lotus -12% | Market (that item) |

- **To do** comes first and shows only when one of its parts has a count: mails with gold or items expiring within `mailExpiryDays` (Expiring mail alerts on), expired auctions still in this character's mail that the AH is still the best way for (`Plan.Relists`), and bag items whose best way is the AH (Bags on). Parts with a zero count are left out.
- **Sniper** with no scan yet reads "No scan yet" with no number.
- **Market** counts watched items whose price moved more than 10% over the current range; the number names the biggest mover.
- Sources are the existing cached computations: `Sniper` last list via `SellChance.BuyList` after `Trust.Filter`, `Restock` short rows, `Crafting` rows with `CraftLoop`, `SellAdvisor.Scan` (Disenchant, Vendor, Bags, post count), `Watch` groups with `Market` prices, `MailExpiry` snapshot. A module that is off computes nothing.
- New pure module `Ledger/ToolsCard.lua`: `TC.Lines(db, now, ctx) -> { { key, label, text, value, target } }`, in table order. The UI only draws it.

## Plan page

Built from the existing plan engine (`Ledger/Plan.lua`); the page UI moves out of `UI/SniperPage.lua` into `UI/PlanView.lua`, which the Goldmaking page mounts as the `plan` mode.

### Controls

- **Invest [amount]**: a gold input. Empty or never set, it starts at gold on hand minus the reserve (`Plan.Budget`). A typed amount is saved as `settings.planInvest` (copper) and kept until cleared. The hint beside it reads "Starts at your gold minus your reserve (1,970g on hand)".
- **Quick (2 days) | Week (7 days)**: `settings.planHorizon` = `"quick"` (default, nil) or `"week"`.
- The reserve moves to Settings > Goblinomics ("Gold to keep back"). The minutes setting and the Home reserve/minutes boxes are removed; `settings.planMinutes` is dropped by migration.

### Candidates

Only actions that spend gold and bring more back: **Buy to resell** (Sniper's buy list), **Restock**, **Craft and sell** (recipes the character knows), **Buy to disenchant** (Disenchant deals the character's Enchanting skill can disenchant). Post, Relist, Mail, Vendor and disenchanting what you hold are not Plan kinds; they live on the Ledger card (To do, Disenchant, Vendor, Bags).

- The horizon sets the sell-chance window: 48 h for Quick, 168 h for Week (`SellChance.Chance` `hours`, `SellChance.BuyList` `hours`). Prices are the same in both.
- Stop-posting items stay excluded, as today.

### Rank and fill

- Each action has `gold` (copper needed now), `profit` (per action if everything sells), `chance` (within the window) and `net = profit x chance` (expected).
- Rank: actions with `gold = 0` (crafts from materials on hand) first, by `net`; then by `net / gold`, ties by `net`.
- Fill: in rank order, an action whose gold does not fit the amount left (or whose bag slots do not fit) is skipped and a cheaper one after it may still fill. Funded rows are numbered 1..N; the rest are "Over budget".

### Layout

- Summary bar: "<gold used> in → <gold used + Σ net> back within <2 days | 7 days> · +<Σ net> (<pct>%) · <N> actions", with a muted note "Expected: each profit weighted by its chance to sell".
- Table: #, Action, Item, Qty, Cost, Profit, Return (profit / cost), Sells (chance), Confidence. Funded rows, then a divider "Over budget · <n> more, needs <cheapest>g or more" and the unfunded rows dimmed.
- Detail panel on the right: nothing selected, "Select an action to see why it is here."; selected, the action's `why`, its cost breakdown and a button to Sniper, Restock or Crafts. Clicking the selected row again clears it.
- Empty states:
  - No Sniper scan yet (Sniper on): a line above the table, "Scan the AH in Sniper to find buys", with an Open Sniper button; restocks and crafts still list.
  - Amount 0: "Type how much gold to invest."
  - Nothing fits: "Nothing fits <amount>. The cheapest action costs <cost>."
- The Home tiles (Today, This week, Net, On the AH) and the recent-activity inspector are removed from Plan; Ledger has them.

## Data and settings migration

- `settings.planMinutes` removed. `settings.planReserve` stays (now edited in Settings > Goblinomics).
- New: `settings.planInvest`, `settings.planHorizon`. Later: `settings.planMinProfit`, and the filters `settings.planKindsOff`, `settings.planRisk` (FAL-443).
- `settings.goldTab = "plan"` keeps opening Plan.

## Docs

- `docs/design.md`: the Goblinomics nav line, the Home paragraph (replaced by Ledger card and Plan), Plan engine kinds and rank, Settings > Goblinomics.
- `PRODUCT.md` if it names Home.

## Testing

- `tests/run.lua`:
  - `Plan`: rank (gold-0 first, then net per gold), skip-fill with a cheaper later row funded, bag-slot skip, Week window raising chances, only buy/restock/craft kinds.
  - `ToolsCard.Lines`: a line per module on, none for a module off, To do parts gated and hidden at zero, Sniper "No scan yet", card empty → no lines.
- `tests/ui_smoke.lua`: Goblinomics lands on Ledger with the card; switching a module off removes its line live; Plan tab opens Plan; typing an amount and switching Week recompute the summary; the three empty states; a row click fills the detail and its button opens the tool; skin audit covers the card and the Plan controls.
- Playground: Stone, Classic and Terminal screenshots of Ledger (Goblinomics) and Plan.

## Out of scope

- Event or raid calendars and any pushed news.
- Buy-and-hold beyond 7 days, weekday timing advice.
- Plan in Ledger mode.

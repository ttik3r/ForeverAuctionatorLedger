# Forever Profiteer saved-data format (schema only)

Read by `Source/Import/Profiteer.lua` (FAL-626). Taken from Forever Profiteer 0.7.1's saved data shape (`Scanning/Ledger.lua`); only the fields the import reads.

## Container
```
ForeverProfiteerDB = {
  ledger = {
    tx = { entry, ... },                                  -- account-wide, oldest first; pruned to ~400 days / 50,000 entries
    chars = { ["First Surname-<realm>"] = { class, level, faction } },
    ...                                                    -- seen, gold, goldLog, auctionDeposit: not read
  },
}
```
- `<realm>` is the game realm name with spaces and hyphens removed (`CAMWOWUS2Realm8PvP`); it ends with the ruleset (`PvP`, `RPPvP`, `PvE`, `Normal`, `RP`, `Hardcore`). `?` when the realm was not known.
- SavedVariables of a disabled add-on are not loaded, so Profiteer must be enabled.

## Entry
`{ type, t, char, amount, itemID?, name?, qty?, other?, note?, ah?, refund?, tiers?, hours?, n?, await?, xe? }`

| Field | Meaning |
|---|---|
| `type` | see below |
| `t` | Unix time Profiteer logged it |
| `char` | character key, as in `chars` |
| `amount` | copper, never negative; the type gives the direction |
| `itemID`, `name`, `qty` | the item, when there is one |
| `other` | buyer, seller, mail sender or recipient, trade partner, loot source |
| `note` | free text; a sale's is `AH cut 1g 2s 3c` |
| `ah` | `f` faction AH, `bw` Blackwater |
| `refund` | a sale's deposit back (in `amount`) |
| `tiers` | a commodity purchase's `{ {each, n}, ... }` |
| `hours` | a deposit's auction length (2, 8, 24) |
| `n` | how many loots a folded loot entry holds (loots within 15 minutes fold) |
| `await` | a purchase whose price is still to be settled from its mail |
| `xe` | imported by Profiteer from another add-on |

## Types
| `type` | Import |
|---|---|
| `sale` | sale: gross = amount - refund + cut, cut from the note (0 without one) |
| `buy` | purchase, one per tier when the tiers add up; skipped when the price is unknown (note `price not in the mail`, or a stack whose amount equals its count with no `await`) |
| `deposit` | imported posting with its deposit; skipped without `qty` or `itemID` (saved before Profiteer 0.5.5) |
| `expired`, `cancelled` | failure |
| `vsale`, `vbuy` | other gold, vendor |
| `repair` | other gold, repair |
| `mailin`, `mailout` | other gold, mail (an outgoing whole number of 30c postages is postage) |
| `quest`, `loot`, `tradein`, `tradeout`, `flight`, `train` | other gold: quest, loot, trade, taxi, trainer |
| `otherin`, `otherout` | other gold, unattributed |

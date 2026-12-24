# Forever Profiteer saved-data format (schema only)

Read by `Source/Import/Profiteer.lua` (AGB-626, AGB-644). Taken from Forever Profiteer 0.9.0's saved data shape (`Scanning/Ledger.lua`, `Scanning/Sync.lua`); only the fields the import reads.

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
`{ type, t, char, amount, itemID?, name?, qty?, other?, note?, ah?, bw?, refund?, tiers?, hours?, n?, await?, xe?, synced?, own? }`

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
| `bw` | `true` on a purchase made at Blackwater (beside `ah = "bw"`); not read |
| `refund` | a sale's deposit back (in `amount`) |
| `tiers` | a commodity purchase's `{ {each, n}, ... }` |
| `hours` | a deposit's auction length (2, 8, 24) |
| `n` | how many loots a folded loot entry holds (loots within 15 minutes fold) |
| `await` | a purchase whose price is still to be settled from its mail |
| `xe` | `true`: brought in by Profiteer's `/fp importxe` from the XE add-on. Its older days come as one entry per source and item for a day, at noon, `qty` and `n` summed, the note ending `day total` |
| `synced` | `true`: brought from another computer by Profiteer's sync (0.9.0, `LG:TakeSynced`); such an entry keeps only `t, type, char, itemID, qty, amount, refund, name` and `own` or the `price not in the mail` note: no `ah`, `other`, `hours`, `tiers`, `await` or `AH cut` note |
| `own` | `true` on a synced `mailin` / `mailout`: gold between your own characters, said without the name |

### Entries Profiteer rewrites after logging them
- A purchase it recorded live is settled at the gold that left (`amount` changes, `tiers` dropped), a stack part bought a moment later is joined to it (`qty` and `amount` grow), and a group of non-stacking auctions from before 0.5.4 is cut to one (`qty` 1, `amount` one item's).
- Looted gold is folded into the ledger's last entry while it is a loot entry of the same character within 15 minutes and not synced: `amount`, `n` and `t` grow.
- Character keys are respelled (realm spellings, a first name to the full name).

The import's key therefore holds only type, time, character (ours), item and a purchase's tier, and a loot entry that is still the ledger's last and under 15 minutes old waits for a later import. Keys saved by 0.1.7 (with the amount and count) still count as imported, and such a match saves the entry's new key too (`plan.keys`, written by `J.Apply`), so a later rewrite is still known.

## Types
| `type` | Import |
|---|---|
| `sale` | sale: gross = amount - refund + cut, cut from the note (0 without one, and no AH); a synced sale's cut is the learned cut of the faction AH (`Util.Cut`) on what reached the mail, and it keeps no AH |
| `buy` | purchase, one per tier when the tiers add up; skipped when the price is unknown (note `price not in the mail`, or a stack whose amount equals its count with no `await`). A stackable bought quickly after another before Profiteer 0.9.0 can hold the other's count and price; nothing in the entry tells it, so it imports as it is |
| `deposit` | imported posting with its deposit; skipped without `qty` or `itemID` (saved before Profiteer 0.5.5); no duration without `hours` (synced) |
| `expired`, `cancelled` | failure |
| `vsale`, `vbuy` | other gold, vendor |
| `repair` | other gold, repair |
| `mailin`, `mailout` | other gold, mail (an outgoing whole number of 30c postages is postage); with `own`, a transfer (postage stays mail) |
| `quest`, `loot`, `tradein`, `tradeout`, `flight`, `train` | other gold: quest, loot, trade, taxi, trainer |
| `otherin`, `otherout` | other gold, unattributed |
| any `xe` entry whose note ends `day total` | skipped and counted apart in the import summary: a day's sum, not single events |

# Journalator saved-data format (schema only)

Read by `Source/Import/Journalator.lua`. Source: Journalator's MIT code (`Embeds/Archivist`, `Source/Archiving`, `Source/Monitor/AuctionMail.lua`, `AuctionPosting.lua`). Checked against a real 3-archive history decoded offline.

## Container
```
JOURNALATOR_ARCHIVE = {
  internalVersion = 1,
  stores = {
    SometimesLocked = { ["Logs-<startTime>"] = { timestamp, version = 1, data = "<encoded>" }, ... },
    RawData = {}, ReadOnly = {},
  },
}
JOURNALATOR_ARCHIVE_TIMES = { <startTime>, ... }   -- ascending; last one is the current store
JOURNALATOR_LOGS = nil                              -- pre-2021 plain tables, same keys as a decoded store
```
- One store per period; `Logs-<t>` where `t` is in `JOURNALATOR_ARCHIVE_TIMES`. Other ids (uuid keys holding `"JrUa8d"`, an empty table) are not logs.
- `data = LibDeflate:EncodeForPrint(LibDeflate:CompressDeflate(LibSerialize:SerializeEx({ errorOnUnserializableType = false }, tbl)))`.
- Decode: `DecodeForPrint` -> `DecompressDeflate` -> `LibSerialize:Deserialize` (returns `true, tbl`). Both libraries are embedded in Journalator and reachable through `LibStub` once it is loaded.
- The current store's entries from this session exist only in memory (`Journalator.State.Logs`); the saved string is from the last logout. The importer reads `Journalator.State.Logs` for the current store when present.
- SavedVariables of a disabled addon are not loaded, so Journalator must be enabled.

## Decoded store
`{ Version = 15, Invoices = {}, Posting = {}, Failures = {}, Vendoring, LootContainers, Questing, Taxis, Trades, TrainingCosts, BasicMailSent, BasicMailReceived, ... }`
Each AH list is an array, time ascending. Only `Invoices`, `Posting`, `Failures` are imported.

`source = { character = "Name", realm = "Realm", faction = "Alliance" }` on every entry (the player who logged it). On Forever, Journalator since 20 Nov 2026 ([61d7095](https://github.com/TheMouseNest/Journalator/commit/61d709515278257a1e8db974a23ecc145bddbd4b)) logs the ruleset as the realm (`GetRegionalRulesetName`): `"RPPvP"`, `"PvP"`, `"RP"`, `"HC"` or `"PvE"`. Before that it logged `GetRealmName()`, which can be blank or the realm's full name ending with its ruleset (`"CAMWOWUS2Realm8PvP"`; 61d7095 reads those by the ruleset inside them).

### Invoices (`GetInboxInvoiceInfo` on mail close)
| Field | Meaning |
|---|---|
| invoiceType | `"seller"` or `"buyer"` |
| itemName | plain name, no link |
| playerName | buyer (seller invoice) or seller (buyer invoice); nil when "multiple buyers/sellers" |
| value | `bid`: total price for the whole stack |
| count | quantity |
| deposit | deposit (refunded on a sale) |
| consignment | AH cut |
| time | time the mail was closed (not sent) |
| itemLink | only when an item was attached to the mail (buyer invoices); absent on money mails (sales) |
| source | see above |

Money to the seller = `value + deposit - consignment`. Journalator's AH "incoming" is the sum of that over sales, "outgoing" is purchases `value` plus posting `deposit`.

### Posting (hooks on `C_AuctionHouse.PostItem/PostCommodity`)
| Field | Meaning |
|---|---|
| itemName, itemLink | from the item location |
| count | quantity |
| buyout | unit price (PostItem's buyout is per unit, as PostCommodity's unit price) |
| bid | item posts only (per unit); nil for commodities |
| deposit | `Calculate*Deposit` result, whole post |
| time | post time |

No duration is stored. No link to the later outcome.

### Failures (expired / cancelled mail with an item attached)
`failedType` (`"expired"` or `"cancelled"`), `itemName`, `count` (from the subject's `(n)`, 1 if absent), `time` (mail close time), `itemLink`, `source`. No deposit: it has to be derived from the matching posting.

## Mapping to AHLEDGER_DB
| Journalator | Ours | Notes |
|---|---|---|
| seller invoice | `sales` | `gross=value cut=consignment depositBack=deposit buyer=playerName qty=count` |
| buyer invoice | `purchases` | `price=value unit=floor(value/count) seller=playerName` |
| Posting | `postings` | `unit` = buyout (commodity) or floor(total/count) (item); never `open`: state `sold`/`expired`/`cancelled` of its last paired imported sale or failure, else `imported`; `remaining=0`, `soldQty`, `endT`, `ah` (from the cut of a sale of its own; nil without one) |
| Failures | `failures` | `depositLost` = deposit share of the paired imported posting, else nil; `ah` from that posting |

Pairing (`J.Pair`): a sale, expiry or cancel is paired with an imported posting of the same character and item, ranked by deposit (the sale's refunded deposit against the units it took, 5 % or 1 copper), a posting that still holds enough units, exactly that many units, the unit price against gross, then time (the posting before the outcome, at most 24 h plus 31 days earlier). `postingId` is the first posting; a sale on several posts sets the state of all. `DB` step `journalatorPairs` (`J.Relink`) pairs the records of earlier imports again.

`char = character .. "-" .. realm`, `house = realm .. "-" .. faction`, the realm as its canonical ruleset (`Util.RealmRuleset`: `HC` is `Hardcore`, `PvE` is `Normal`, a full realm name is the ruleset it ends with, spaces and hyphens dropped; a realm that ends with none stays); a blank or missing realm is `Unknown`, the key the DB's key repairs treat as they treat `""`. Every imported record has `src="journalator"` and `key` (hash of kind, time, item, count, amounts, character, plus an occurrence number per store); keys are kept in `AHLEDGER_DB.importedKeys`. A record is also skipped when one of our own native records matches (sale/purchase: item, qty, amount; failure: item, qty, kind; posting: item, qty, deposit within 5 min), each native record absorbing one import, the closest in time first. For mail records Journalator's time is when the mail was closed and ours is its send time (or the sold notice), so the native record may be up to 31 days before Journalator's time (the mail lifetime) and up to 2 h after it.

## Other activity (non-AH gold)
Same decoded store, same `source` table on every entry. Imported into `AHLEDGER_DB.other` (`src="journalator"`, `key`, `imp`); key = hash of kind, time, amount, source text, character + occurrence. A record is skipped when one of our own `other` records has the same char, kind and amount within 60 s (each absorbing one).
| Journalator list | Fields used | Ours |
|---|---|---|
| `Questing` | `questName`, `rewardMoney`, `time` | `quest`, +rewardMoney, source = questName (0 gold ignored) |
| `LootContainers` | `name`, `money`, `time` | `loot`, +money, source = name (0 gold ignored) |
| `BasicMailReceived` | `sender`, `subject`, `money`, `cod`, `time` | `mail` via `Other.MailTake(.., "all")`: +money, -cod |
| `BasicMailSent` | `recipient`, `subject`, `money`, `cod`, `sendCost`, `time` | `mail` via `Other.MailSend`: -money (no COD), -postage (`Other.SendPostage`: with money sent, a `sendCost` above any mail's postage has the money taken out; the import key keeps the raw `sendCost`) |
| `Trades` | `player`, `moneyIn`, `moneyOut`, `itemsIn`, `itemsOut`, `time` | `trade`, +moneyIn / -moneyOut, source = player, itemCount = item list length |
| `Vendoring` | `vendorType` (`sell` / `purchase` / `buyback`), `itemName`, `itemLink`, `count`, `unitPrice`, `time` (`items`, `currencies` exist but are empty in real data) | `vendor`, amount = count x unitPrice: sell +, purchase -, buyback - (source "Buyback: name"); source = `Name × count` (plain name for 1); `itemID` from `itemLink` and `itemCount` = count when the link names an item; 0 gold ignored |
| `TrainingCosts` | `item` (skill name), `group`, `money`, `requirements`, `trainer`, `time` | `trainer`, -money, source = item (else group) |
| `Taxis` | `money`, `origin`, `target`, `map`, `zone`, `time` | `taxi`, -money, source = target |
| `VendorRepairs` | `money` (assumed: absent from the real data checked, only a table column "Out" is configured) | `vendor`, -money, source "Repair" |

Other lists (`WoWTokens`, `CraftingOrders*`, `Fulfilling`, `MissionTables`, `TradingPostVendoring`, any unknown) are counted as "not tracked" entries in the summary.

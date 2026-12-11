# Research: data review of the saves (2026-12-09)

A cross-check of every record list in the maintainer's saves (three characters, Journalator imports from late
November, native records from 30 November) against the wallet history, Auctionator scans and the probe log. The saves
are not in the repo; this report gives shares and counts only.

## Method

- Wallet: each character's daily balance (`gold[char][day]`) against the sum of that day's records.
- Auction house: postings, sales, failures and purchases linked to each other, against cut rates, deposits and
  scan prices.
- Other gold: loot, vendor, quest, mail, trade and restricted lines against the probe log (2000 events).
- Throwaway scripts ran on a local copy and are deleted.

## Discrepancies

| # | Area | What is wrong | Size | Task |
|---|------|---------------|------|------|
| 1 | Other | Restricted reconciles: a 0 balance read at a loading screen booked the whole balance out and back; coins taken during a restriction counted twice | about 99% of the Other row | FAL-288 |
| 2 | AH | Sales and failures without a posting (`postingId` and `itemID` nil) leave phantom open postings; later sales take the wrong posting; `MarkLost` will book their deposits as lost | about a fifth of native sales, a quarter of native failures; 13% of linked sales priced off their posting | FAL-304 |
| 3 | AH | A cancel fee equal to a purchase made seconds later; the gold counts twice | rare | FAL-305 |
| 4 | AH | Sale time is the mailbox scan time; most sales are dated after their auction ended | about four in five native sales | FAL-306 |
| 5 | AH | An expired failure counted twice (native and its Journalator twin from the first import) | rare | FAL-304 |
| 6 | Import | Journalator pairing: some postings with a deposit refund or qty off their outcome, sold postings without a sale, postings left `imported`, failures without a posting; about a fifth of imported postings have no AH | imported records only; net unchanged | FAL-307 |
| 7 | Import | `db.other` left unsorted after an import, so time filters scan the whole list | performance | FAL-307 |
| 8 | Wallet | Money no tracker knows (not taxi, trainer, respec or vendor) is dropped | rare; the rest reconciles | FAL-308 |
| 9 | Sessions | Any `/played` reply overwrites the session's played time | most sessions | FAL-309 |
| 10 | Other | Vendor sells in fast batches carry another item's amount; small repairs filed as Vendor; a few quests titled "Quest" | labels only; totals right | FAL-310 |
| 11 | AH | Old postings without `soldQty` or `endT`, a posting with a wrong unit, some missing market prices | from before fixes on `next` | none |
| 12 | Other | Loot sources often generic; a source is reused for 30 s | labels only | FAL-310 |

Checked and correct: AH cut (5%, 15% at Blackwater), deposits, the import boundary (no overlap between Journalator and
native records), pending purchases (all matched), mail and trade transfers, crafts. A small wallet shift on a few days
is a sale counted on the day its mail was taken.

## Candidate kinds

- **Unattributed**: money no recorder explains, above a small threshold, with what was open (FAL-308; the recorder
  books it as kind `other`, source "Unattributed", 1 gold or more).
- **Dual spec** (FAL-416): kind `other`, source "Dual spec", from `GOSSIP_CONFIRM`'s cost and the talent groups
  growing (unconfirmed on Forever). **Bank or bag slots**, **barber**, **stable** and other NPC services: none seen
  yet; they show as Unattributed with the NPC or facility that was open until the probe (FAL-2) names an event for each.

# Services pages (AGB-523)

Helpers > Services (AGB-284, [2026-12-13-services-design.md](2026-12-13-services-design.md)) covers enchants only: one
price list, one Post to Trade. AGB-523 gives every service a page of its own, with prices the player sets and posts
the same way, for Mage water and food and portals, Warlock summons and Rogue lockboxes. It keeps the helper's place
(Helpers > Services, with Pop out) and its range and character filters.

Scope, from ttik3r on AGB-523: a row of sub-tabs, **Overview** plus one page per offer, all with the same layout;
a page shows only for characters who can offer it; all five pages ship together; the addon suggests a price
(materials now + your average tip) and the player sets the final one.

## Pages

| Page | Key | Offered by | Rows of the price list | Materials |
|---|---|---|---|---|
| Overview | `overview` | always | none | none |
| Enchanting | `enchant` | a character that knows an enchant | each enchant it knows (today's list) | the enchant's reagents |
| Water and food | `conjure` | Mage | each conjured food or water it can make | none |
| Portals | `portal` | Mage | each portal it knows | Rune of Portals (17032) |
| Summons | `summon` | Warlock | one row, Ritual of Summoning | none (a Soul Shard has no price) |
| Lockboxes | `lockpick` | Rogue | each lockbox its Lockpicking opens | none |

A page shows when the character picked in Filters can offer it (All characters: any of yours can), or when that
character has a tip of that kind on record, so history never hides. "Can offer" reads what the addon already keeps:
`db.classes[char]` (Recorder/Gold `G.RecordClass`), the enchants it knows (`Services.PriceList`), and the new
`db.serviceSpells` below. A character whose class is not read yet falls back to its known spells and tips.

## Capture (first, it can't be backfilled)

The trade tracker (`Ledger/Other.lua` `O.NewTradeTracker`, fed by `Recorder/OtherGold.lua`) learns three things. The
record's `service` stays as it is; the new fields sit beside it and are written only for that service.

| Field | Service | From |
|---|---|---|
| `spell` | `portal` | the portal spell cast (`onServiceCast`'s `spellID`), passed through `t:Cast(kind, now, spellID)`; the first service cast wins, as today. Today `spell` holds only an enchant's spell; it now means "the spell of the service". |
| `item` | `lockpick` | the item in the partner's "will not be traded" slot, `GetTradeTargetItemLink(7)`, read in `readTrade` (`t:Lock(itemID)`). Kept only when the trade's service is `lockpick`. |
| `conjured` | `conjure` | `{ [itemID] = count }` of the `O.CONJURED` items on the player's side (`GetTradePlayerItemLink(i)` and `GetTradePlayerItemInfo(i)`'s count, slots 1-6). `offersConjured()` returns this table instead of `true`; `t:Items` keeps the last reading. |

A record holds a few more bytes for these three services only. Records written before this change keep working
(see Old records).

## Static data (`Ledger/Other.lua`, beside `O.CONJURED`)

- `O.CONJURE_SPELLS = { [spellID] = itemID }`: every Conjure Water, Conjure Food and Conjure Refreshment rank
  (Classic to Wrath, as `O.CONJURED` covers), and the item it makes. Every item is in `O.CONJURED`, which gains the
  Conjured Cinnamon Roll (22895, Conjure Food rank 7, Forever's top rank) it misses today.
- `O.PORTAL_IDS`, today local: made public, and the portal rows' source.
- `O.LOCKBOXES = { { itemID, skill } }`: the lockboxes on Forever (a Classic-era realm), Ornate Bronze Lockbox (1)
  up to Eternium Lockbox (225), with the Lockpicking skill each one needs. Junkboxes are left out (pickpocketed,
  not traded).
- `O.SUMMON_ID` (698) and `O.LOCKPICK_ID` (1804), today local: made public.

The IDs, names and skills were checked on Wowhead's Forever database (the spells and items TBC and Wrath added
are only in its Wrath one). `tests/services.lua` checks the tables' shapes: every conjured item in `O.CONJURED`,
skills rising.

## What a character can offer (`Recorder/Services.lua`, new)

- `db.serviceSpells[char] = { [spellID] = true }`: the spells of `O.CONJURE_SPELLS`, `O.PORTAL_IDS`,
  `O.SUMMON_ID` and `O.LOCKPICK_ID` the character knows (`IsPlayerSpell`, else `IsSpellKnown`), read on
  `PLAYER_ENTERING_WORLD`, `SPELLS_CHANGED` and `LEARNED_SPELL_IN_TAB`. The set is rewritten whole each time, so a
  respec or an unlearned spell drops out.
- `db.lockpicking[char] = skill`: the rank of the Lockpicking skill line (`GetNumSkillLines` / `GetSkillLineInfo`,
  the line named `L["Lockpicking"]`), for a character that knows Pick Lock. Unknown while no line matches.
- Both follow `classes` everywhere a character key moves: the defaults and the login migration create them,
  `DB.EraseRecords` and `DB.ApplyData` keep them, and the key repair and the realm rename move them
  (`serviceSpells` joins both sets, `lockpicking` keeps the higher skill).

## `Ledger/Services.lua`

`Sv.Summary` and `Sv.PriceList` become per page. Enchanting keeps today's behaviour and today's saved settings.

- **Keys.** A record counts under its page (its `service`) and a row key:
  - `enchant:<spellID>` or `enchant:<text>`, as today.
  - `portal:<spellID>`.
  - `conjure:<itemID>`: the item with the most units in the trade (ties: the lower ID). The feed names every
    conjured item of the trade.
  - `summon`.
  - `lockpick:<itemID>`.
- **Old records.** A record with no `spell`, `item` or `conjured` counts under its page's bare key: `portal`,
  `conjure` or `lockpick`, labelled "Portal", "Water and food", "Pick Lock" as today. It counts in the page's
  totals and its tip list, never in a row's average tip.
- **`Sv.Summary(db, range, char, now, page)`** → today's shape, for one page (`nil` or `"overview"`: every
  service). `byService` holds the row keys on a page, and on Overview one entry per page, labelled with the page's
  name.
- **`Sv.Pages(db, char, now)`** → the page keys to show for `char` (nil: any character), in the table's order,
  Overview first.
- **`Sv.PriceList(db, char, priceOf, now, page)`** → the page's rows `{ key, name, mats, tip, charge }`, by name
  (lockboxes by skill). `mats`: the reagents at `priceOf` (`Crafting.Chains`, whose vendor price covers the Rune of
  Portals); 0 for a page with none; nil when a reagent has no price. `tip`: your saved tip, else your all-time
  average tip for that row, else nil. `charge = mats + (tip or 0)`, nil without `mats`. Rows by page:
  - `enchant`: as today, `key` = the spell ID (a number, so today's saved tips and ticks still apply).
  - `conjure`: the `O.CONJURE_SPELLS` items the character knows the spell of, `key = "conjure:<itemID>"`, name the
    item's name. On an All characters view, any of your characters.
  - `portal`: the `O.PORTAL_IDS` the character knows, `key = "portal:<spellID>"`, name the spell's name.
  - `summon`: one row when a character knows Ritual of Summoning, `key = "summon"`.
  - `lockpick`: the `O.LOCKBOXES` whose skill is at most the character's `db.lockpicking` (every row while it is
    unknown), `key = "lockpick:<itemID>"`.
- **`Sv.SetTip(key, copper)`, `Sv.Ticked()`, `Sv.SetTicked(key, on)`**: keyed by the row key. Enchants keep their
  numeric keys, so nothing needs migrating.
- **`Sv.PostText(rows, ticked, maxLen, page)`**: the page's prefix, then today's rules (ticked rows with a charge, in
  list order, cut on a whole entry at 255 bytes): "Enchants: ", "Water and food: ", "Portals: ", "Summons: ",
  "Lockboxes: ". It posts only the rows of that page, so one press sends one page's offers. `Sv.PostToTrade` is
  unchanged: one message per press, only from the button.

Portal rows read "Portal: Stormwind"; the post shortens them to the place ("Portals: Stormwind 5s, Ironforge 5s"):
the text after the portal prefix that `O.ServiceCast` already finds.

## The helper (`UI/HelpersServices.lua`)

- A sub-tab row under the Helpers switch row, in the same switch style: the pages `Sv.Pages` returns. The last page
  picked is kept in `settings.servicesPage`. When it is hidden (another character picked), Overview shows.
- Every page but Overview has the layout the helper has today:
  - Cards: Tips earned, Average tip, Best customer, for that page.
  - Left: the page's rows (Times, Tips earned), then its tips feed.
  - Right: the price list (tick, name, Mats now, Your tip, Charge) and Post to Trade.
  - The page sets the list's first column's title: Enchant, Item, Portal, Service, Lockbox.
  - Mats now drops out on Water and food, Summons and Lockboxes, which have no materials.
- Overview has the cards, a Service list with one row per page (Times, Tips earned), and the feed of every
  service across the full width. A click on a Service row opens that page.
- The (?) beside Pop out (AGB-530) describes the picked page: one help spec per page, plus Overview's.
- Pop out shows the same sub-tabs; the window and the tab keep their own picked page.
- Empty states, one per page: "No tips in this range." as today, and when the price list has no rows, what
  fills it: open your Enchanting window once (enchants), or learn a conjure or portal spell.

## Tests

- `tests/other.lua`: the tracker keeps a portal's spell, a lockbox's item from slot 7 and the conjured items and
  counts; each field only for its own service; a mixed trade (water and food); a cast after the trade completed
  still sets the portal's spell.
- `tests/services.lua`: the keys and the old-record keys; `Summary` per page and on Overview; `Pages` by class,
  known spells and tips on record; `PriceList` per page (Rune of Portals priced by the vendor price, lockboxes by
  skill, conjured items by known spells); `PostText` per page, prefixes and the 255-byte cut; tips and ticks keyed
  by row, enchants' old numeric keys still read.
- `tests/ui_smoke.lua`: the sub-tabs through real clicks, a page hidden for a character that can't offer it, a tip
  typed on the Portals page changing its charge, Post to Trade on a page sending only that page's rows, the
  Overview row click.
- `tests/layout_sweep.lua`: every page, at the smallest window and largest text.
- A release journey: a mage takes a portal tip and a water tip, a rogue opens a lockbox for a tip; each lands on its
  page and row, the prices are set and posted.
- Recorder: `Recorder/Services.lua` against the mock's spell and skill APIs (`tests/services.lua`).

## Delivery

Three pull requests into `next`, in order. Capture comes first, so records carry the new fields as early as possible:

1. **Capture**: the three fields, the static tables, `db.serviceSpells` and `db.lockpicking`, their key moves.
   Nothing changes on screen.
2. **Model**: `Ledger/Services.lua` per page.
3. **Pages**: the sub-tabs and the four new pages, the help specs, locales, docs, changelog, journey.

## In game, before release

- `GetTradeTargetItemLink(7)` gives the lockbox while the rogue picks it in the trade window.
- The Lockpicking skill line reads on Forever's client under its localized name.
- `IsPlayerSpell` answers for portal and conjure spells.
- Forever's tuned ranks (Sweet Rolls come 22 to a cast) still make the items `O.CONJURE_SPELLS` names.

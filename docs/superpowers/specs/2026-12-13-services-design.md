# Services helper (FAL-284)

The pages (Overview and one per service) and the per-row keys came later: [2026-12-14-services-pages-design.md](2026-12-14-services-pages-design.md) (FAL-523).

The Helpers tab (FAL-490) gets a second helper, **Services**: the tips other players gave for a service tied to a trade (an enchant, a portal, a summon, Pick Lock, conjured food and water), and a price list of the enchants you know that you can post to the Trade channel with one press. It follows the main window's range and character, like every helper.

## Capture

Trades already carry `service` (FAL-289, `Ledger/Other.lua`, `Recorder/OtherGold.lua`). Additions:

| Field | From | Use |
|---|---|---|
| `service = "conjure"` | a player-side trade item (`GetTradePlayerItemLink`, slots 1-6) whose item id is in `Other.CONJURED`, the static list of Mage-conjured food and water (Classic to Wrath ranks) | the conjure service; an enchant or a cast service wins over it (`Other.TradeService(enchant, cast, conjured)`) |
| `spell` | an Enchanting spell (`Services.IsEnchant`) the player cast (`UNIT_SPELLCAST_SUCCEEDED`) while the trade window was open (`tracker:Spell(id)`, the last wins) | one row per enchant; kept only when the trade is an enchant service |
| `enchant` | slot 7's enchantment text (`GetTrade*ItemInfo(7)`, 6th return), when readable (`tracker:Enchant(text)`) | the enchant's name when the spell is unknown |

Pick Lock, portals and summons are tagged as today. A trade with no gold records nothing, so a free service is never seen.

### Which enchants exist

`Services.IsEnchant(spellID)` is true for an Enchanting row with no product in the static data (`Data/RecipeSources.lua`, the enchants a recipe item teaches), or one in `AHLEDGER_DB.enchants`. The static data has no trainer enchants, so the recipe scan (`Recorder/Recipes.lua`, `R.Scan`) of the Enchanting window (`GetBaseProfessionInfo().professionID` 333) keeps every learned recipe with no product and some basic materials (optional and finishing reagents left out, as `Crafting.FromSchematic` does): `db.enchants[spellID] = { n = name, r = { {itemID, count} }, kb = { [char] = true } }` (`Services.Remember`). A data import keeps it (`DB.ApplyData`), erasing records keeps it (`DB.EraseRecords`), and the key repair and the realm rename move its `kb` keys (`renameKb`), like the recipe cache.

## `Ledger/Services.lua` (`A.Services`, short `Sv`)

Pure except `PostToTrade`.

- **`Sv.Summary(db, range, char, now)`** (range: anything `Query.Filter` takes) → `{ tips, services, avg, best = { name, tips }, byService = { [key] = { label, times, tips } }, feed = { { t, from, for, tip } } }`. A tip is the positive gold of a trade record with a service. Outgoing gold and trades with your own characters (`Other.Kind` = transfer) never count. Keys: `enchant:<spellID>` (label the spell's name), `enchant:<text>` when only the slot's text is known, else the service kind. The feed is newest first.
- **`Sv.PriceList(db, char, priceOf, now)`** → the enchants `char` knows (nil: any character; `knownRecipes` or the cache's `kb`), by name: `{ spellID, name, mats, tip, charge }`. `mats` = the materials at `priceOf` (`Crafting.Chains`), nil when one has no price. `tip` = `settings.serviceTips[spellID]`, else your average tip for that enchant of all time, else nil. `charge` = `mats + (tip or 0)`, nil without mats.
- **`Sv.SetTip(spellID, copper)`**: saves your tip; nil clears it (back to the average).
- **`Sv.Ticked()` / `Sv.SetTicked(spellID, on)`**: the enchants ticked for posting, `settings.servicePost[spellID] = true`.
- **`Sv.PostText(rows, ticked, maxLen = 255)`** → one message, `"Enchants: <name> <charge>, ..."` with the ticked rows that have a charge, in list order. Money has no zero parts (`1g 20s`). `maxLen` counts bytes (the chat limit), and the text stops before the entry that would pass it: never a cut entry, never a split multibyte character. nil and why when there is nothing to post: nothing ticked has a charge, or the first ticked entry alone is too long.
- **`Sv.PostToTrade(text, why)`**: sends `text` to the Trade channel (`GetChannelList`, the enabled channel whose name starts with the Trade channel's name in the client's language, the second of `EnumerateServerChannels()` (`"Trade"` without it), and `GetChannelName(name)` > 0). The Services helper's **Post to Trade** button calls it, nothing else does: one press = one message (CONTRIBUTING: no chat without the player's action). With no text (it prints `why`, PostText's reason), or outside a city (no Trade channel), it prints why and sends nothing.

Both settings keys are in `SE.NO_CONTROL`: they are edited in the helper.

## The helper (phase 2, `UI/HelpersServices.lua`)

Registers `{ key = "services", label = L["Services"], make, on }` with `UI.Helpers.Register` (contract: FAL-490 spec). Gating: the `helpers` module (Core/Modules.lua) shows the tab; the Services helper needs no module of its own.

- Cards: **Tips**, **Average tip**, and **Best customer**.
- Left: **Service** list (Times, Tips, Average), then the feed (When, From, For, Tip).
- Right: **Enchant** list (Mats now, Your tip (editable; empty = your average), Charge) with a tick per row, and **Post to Trade**.
- (?) on the Helpers tab's top bar (`helpSpec`): what counts as a tip, how the charge is worked out, and that posting sends one message per press.

## Tests

`tests/services.lua` (loaded by `tests/run.lua`): an enchant cast and the slot's text during the trade, a trade with no cast, a cast after the trade completed, two trades in a row, a spell with no enchantment, conjured water and the cast that wins over it; Summary numbers with an alt's trade and outgoing gold left out; PriceList mats from the static data and from the window's cache, the average and the saved tip, charge = mats + tip; PostText cut at 255 on a whole entry.

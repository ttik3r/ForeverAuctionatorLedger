# Research (2026-11-28)

## Target
WoW: Forever (build 1.60.1, Interface `16001`, launched 2026-11-04). Runs on the Midnight client: uses the modern `C_AuctionHouse` API, not the legacy pre-8.3 AH. Evidence: Journalator's `IsForever` branch hooks `C_AuctionHouse.PostItem/PostCommodity`; Goldbook requires the modern AH.

## Auctionator plugin surface
- Prices: `Auctionator.API.v1.GetAuctionPriceByItemID/ItemLink(callerID, ...)`, `GetVendorPriceBy...`, `GetAuctionAgeBy...`. Wrap calls in `pcall`.
- Search and lists: `MultiSearch`, `MultiSearchExact`, `CreateShoppingList(callerID, name, searchStrings)`, `ConvertToSearchString(callerID, {searchString, isExact, maxPrice, ...})`.
- AH tab: `Auctionator.Tabs.Register({...})` (used by Collectionator, PointBlankSniper). Internal, not stable API.
- EventBus (internal): `Auctionator.AH.Events.ItemSearchResultsReady`, `CommoditySearchResultsReady`, `Auctionator.Selling.Events.AuctionCreated`.
- Saved variables (read-only, via one adapter): `AUCTIONATOR_PRICE_DATABASE`, `AUCTIONATOR_POSTING_HISTORY`, `AUCTIONATOR_SHOPPING_LISTS`.
- Auctionator is All Rights Reserved: depend on it, never copy its code.

## Ledger data sources
- Postings: `hooksecurefunc(C_AuctionHouse, "PostItem"/"PostCommodity")`, deposit via `C_AuctionHouse.CalculateItemDeposit/CalculateCommodityDeposit`.
- Sales and purchases: `GetInboxInvoiceInfo` (bid, buyout, deposit, consignment = AH cut). Store the real cut; faction 5%, neutral 15% reported.
- Expired and cancelled: localised mail subjects; no deposit in the mail, so match back to the stored posting.
- Data arrives only when mail is opened. Mass-open addons can bypass `CLOSE_INBOX_ITEM`.

## Confirmed in game (2026-11-28, build 1.60.1.71139)
- `WOW_PROJECT_ID` 18, toc 16001.
- Present: `C_AuctionHouse.PostItem`, `PostCommodity`, `CancelAuction`, `CalculateItemDeposit`, `CalculateCommodityDeposit`, `ReplicateItems`, `GetNumReplicateItems`; `GetInboxInvoiceInfo`.
- Absent: legacy `QueryAuctionItems`, `GetAuctionItemInfo`.
- `Auctionator.API.v1` (full list):
  - Prices: `GetAuctionPriceByItemID/ItemLink`, `GetAuctionAgeByItemID/ItemLink`, `IsAuctionDataExactByItemID/ItemLink`, `GetVendorPriceByItemID/ItemLink`, `GetDisenchantPriceByItemID/ItemLink`, `RegisterForDBUpdate`.
  - Search: `MultiSearch`, `MultiSearchExact`, `MultiSearchAdvanced`.
  - Shopping lists: `CreateShoppingList`, `GetShoppingListItems`, `AlterShoppingListItem`, `DeleteShoppingListItem`, `ConvertToSearchString`, `ConvertFromSearchString`, `ShoppingListAPITests`.

### Probe results (AGBProbe log)
- `PostCommodity(itemLocation, duration, quantity, unitPrice)`; duration codes 1, 2 seen.
- `CalculateCommodityDeposit(itemID, duration, quantity)` matched the gold actually charged on all 7 posts (4c to 82c). Deposit is charged at post time and does not scale with listing price (Tin and Copper Ore at the same price: 12c vs 8c).
- `AUCTION_HOUSE_AUCTION_CREATED(auctionID)` fires right after each post.
- Sale: chat system message "A buyer has been found for your auction of X." arrives instantly, before the mail.
- `AUCTION_CANCELED` also fires when an auction **sells**: not a cancel signal.
- Cancel: no gold change at cancel time, deposit not refunded, items come back by mail "Auction canceled: X (n)" with no invoice.
- Expired: mail "Auction expired: X (n)", items attached, no invoice, deposit lost.
- `GetInboxInvoiceInfo` on Forever returns `type, itemName, buyerName (sometimes nil), bid, ?, deposit, consignment, moneyDelay, etaHour, etaMin, count, commerceAuction`. The 5th value (wiki: buyout) equals the item count on every sale; use `bid` as the sale price.
- Mail money = bid − consignment + deposit (checked on 20+ sales). Deposit is refunded on a sale. Consignment = 5% at the Alliance AH.
- Seen once: an expired "Refreshing Spring Water" mail whose first attachment link read Small Venom Sac. Parse item from the subject, cross-check the attachment.
- Auctionator's scan on Forever (AGB-scanprobe): `ReplicateItems` is off, so its full scan is the incremental browse scan, hourly while the AH is open. Its `ScanComplete` data is an array of browse rows `{ itemKey = { itemID, itemLevel, itemSuffix, battlePetSpeciesID }, minPrice, totalQuantity, containsOwnerItem }`, several rows per item id for gear.

### Probe results (2026-12-05, AGBProbe log and the Ledger's own records)
- Duration codes: 1 gives `timeLeftSeconds` 7198 at the post (2 h), 2 gives 28798 (8 h). Code 3 not seen yet.
- `GetOwnedAuctionInfo` rows: `auctionID, buyoutAmount, itemKey, itemLink, quantity, status, timeLeftSeconds`. `status` 0 is active, 1 sold (the row stays, counting down about 1 h). `timeLeftSeconds` is seconds. `OWNED_AUCTIONS_UPDATED` has no payload.
- `UNIT_SPELLCAST_SENT` for the player: the target (2nd arg) is a secret value, so the source item of a cast comes from the bag diff. `C_TradeSkillUI.GetRecipeSchematic` gives the reagents and output quantities of known recipes; enchants have no reagents in it.
- `CHAT_MSG_SYSTEM` text reached the probe as a secret value on all 4 lines logged (not known whether that is only while a restriction is open), so `ERR_AUCTION_*` matching needs the secret guards, and the sale notice above ("A buyer has been found ...", read by `Recorder/System.lua` `S.OnMessage`) is parsed only when its text is readable.
- `ADDON_RESTRICTION_STATE_CHANGED(type, state)`: two plain numbers; types 0, 1, 4, 5 seen, state 0 or 1.
- Loot: a mob corpse slot has a `Creature-` source GUID; a money slot has empty `GetLootSlotInfo` and an unnamed item link.
- `COMMODITY_PURCHASE_SUCCEEDED` fires with the item id.
- Neutral (Blackwater) AH cut: 14.8 to 15% of the gross on 11 sales, so 15% with rounding per sale.

## Unverified on Forever (check in game)
- Pending seller invoice delay (AHL-216): `GetInboxInvoiceInfo` fields 8-10 `moneyDelay`, `etaHour`, `etaMin` on a sale whose gold has not arrived. Turn debug on, open the mailbox right after a sale, read the "pending sale invoice" line in `/agb log`: is moneyDelay seconds, and do etaHour/etaMin match the real arrival? The mail toast says "gold arrives in about N min" from moneyDelay only.
- Own-auction snapshot (AHL-216): `timeLeftSeconds` is seconds; does the "ended while you were away" count match what the mailbox then holds.
- Which items are commodities.
- Buyer invoice (purchase mail) and purchase events.
- `Auctionator.API.v1.IsAuctionDataExactByItemID` / `...ByItemLink` (AHL-72): listed in Auctionator's API source but not probed on Forever. Check both exist, return a boolean, and that a suffix item with no data of its own answers false for the link. Missing or non-boolean answers are treated as unknown (no flag).
- Undercut scan (AGB-474): `C_AuctionHouse.SendSearchQuery` with an owned auction's item key (item level and suffix) answers with `ITEM_SEARCH_RESULTS_UPDATED` carrying that key, and own listings show `containsOwnerItem` or `owners[1] == "player"`; `C_AuctionHouse.CancelAuction` from the Cancel undercut button cancels the auction. Confirm both on Forever.
- AH durations: 2 and 8 h confirmed, 24 h (code 3) still to see. Deposit tiers 1/4/12 × (5% faction, 25% neutral of vendor price); see [research-next.md](research-next.md). Minimum deposit cut to 1 copper on 2026-11-17.
- Deal chime (Ledger/Chime.lua, AHL-218): `SOUNDKIT.LOOT_WINDOW_COIN_SOUND` (891) exists and `PlaySound(891, "Master")` is audible on Forever; fallback numeric id 891 when the name is missing. Alternatives if the coin sound is too long: `SOUNDKIT.IG_BACKPACK_COIN_SELECT` (120), `SOUNDKIT.AUCTION_WINDOW_OPEN` (5274). `Auctionator.EventBus` ScanComplete fires after a full and an incremental scan (already used by Recorder/Prices).
- Sniper (Ledger/Sniper.lua):
  - Search throttle: does `C_AuctionHouse.IsThrottledMessageSystemReady` exist, how long is the gap between searches, does `AUCTION_HOUSE_THROTTLED_SYSTEM_READY` fire.
  - Does `SendSearchQuery` need a hardware event (a click) on Forever, or only purchases.
  - Commodity vs item split for the items on the snipe list: does `SendSearchQuery(MakeItemKey(id))` answer a commodity with `COMMODITY_SEARCH_RESULTS_UPDATED(itemID)` and an item with `ITEM_SEARCH_RESULTS_UPDATED(itemKey)`; do the result rows carry `unitPrice`, `quantity`, `auctionID`, `buyoutAmount`, `containsOwnerItem`.
  - Does an empty search still fire a results event (otherwise the click after the 8 s timeout moves on).
  - Purchase flow: `StartCommoditiesPurchase` -> `COMMODITY_PRICE_UPDATED(unitPrice, totalPrice)` -> `ConfirmCommoditiesPurchase` -> `COMMODITY_PURCHASE_SUCCEEDED` / `COMMODITY_PURCHASE_FAILED` / `COMMODITY_PRICE_UNAVAILABLE`; item buyout via `PlaceBid(auctionID, buyout)` and the event that follows (`BID_PLACED`?).
- Recipe sources (AHL-220, `Recorder/Recipes.lua`, every call guarded):
  - Merchant: `GetMerchantNumItems`, `GetMerchantItemID(i)`, `GetMerchantItemLink(i)`, `C_MerchantFrame.GetItemInfo(i)` (`price`, `hasExtendedCost`) or `GetMerchantItemInfo(i)`, and for currency items `GetMerchantItemCostInfo(i)` / `GetMerchantItemCostItem(i, 1)` (amount, currency name). Check a gold recipe vendor and a currency one.
  - `UnitGUID("npc")` at `MERCHANT_SHOW` is `Creature-0-<server>-<instance>-<zone>-<npcID>-<spawn>` (the NPC id is the 6th field), and `GetRealZoneText()` names the vendor's zone.
  - `C_Item.GetItemInfoInstant` / `GetItemInfoInstant` class 9 (Recipe) for recipe items new in Forever.
  - `C_TradeSkillUI.GetRecipeInfo(id).learned` is true for known recipes, and the recipe ids from `GetAllRecipeIDs` are the spells the recipe items teach (the generated data's `spell`), so known recipes match.
  - Whether Forever changed Classic recipe sources (vendors, prices, drops); the merchant capture replaces them once seen.
- `C_AddOns.GetAddOnMetadata` / `GetAddOnMetadata(name, "Version")` (AHL-221, `A.Version`): which one exists on Forever and that it returns the .toc Version. Both are tried under pcall; with neither, What's new stays silent and the bug report says the version is unknown.
- Scan rows for sell speed (AHL-222, `Integration/AuctionatorHistory.lua`): that `ScanComplete` reaches an `EventBus` listener as `ReceiveEvent(self, name, rows)`, that the rows table stays intact over the frames the recorder reads it in (a changed row count drops the pass), and that `U.AH()` is latched when the scan completes. The `FullScan` row shape `{ replicateInfo = { GetReplicateItemInfo returns } }` (quantity 3, buyout 10, itemID 17) was never seen on Forever; rows of another shape are skipped.
- Sell protection (AHL-214, UI/SellGuard.lua, Integration `History.SaleForm`):
  - Is the Blizzard sell frames' `PostButton` protected (a cover frame of ours over it must still be allowed)?
  - `PriceInput:GetAmount()` on `ItemSellFrame` and `CommoditiesSellFrame`: copper. On `ItemSellFrame` it is per unit when the quantity is above 1 (Blizzard's `GetTotalPrice` is quantity x buyout, and `PostItem(item, duration, quantity, bid, buyout)` gets it unchanged), as the guard and the PostItem hook read it.
  - `sf:GetItem()`, `sf:GetDuration()` (1/2/3?), `sf:GetQuantity()` or `QuantityInput:GetQuantity()` / `QuantityInput.InputBox`, and `sf.UpdatePostButtonState`.
  - Auctionator's `AuctionatorSellingFrame.SaleItemFrame`: `itemInfo`, `PostButton`, `Price:GetAmount()`, `Quantity:GetNumber()`, `GetDuration()`.
  - Auctionator's own low-price confirmation (`SELLING_CONFIRM_LOW_PRICE`) after an Alt-click: does it still show, and is it in the way?

## Bag slots (AHL-217): to confirm in game
`Ledger/BagSlots.lua` reads a bag's size; every call is guarded and a miss only means no slot count:
- `CONTAINER_SLOTS` exists and the item tooltip has a line like "16 Slot Bag" (the fallback matches "<n> Slot"). Check a general bag and a herb or mining bag.
- `C_TooltipInfo.GetItemByID(itemID)` exists, answers a table with `lines[i].leftText` for an item never hovered (bag in the AH list, not in bags), and that text is readable (not secret).
- `C_Container.GetContainerNumSlots(bag)` and `C_Container.ContainerIDToInventoryID(bag)` for bags 1 to 4 (5 when `NUM_TOTAL_EQUIPPED_BAG_SLOTS` says so), and `GetInventoryItemID("player", inventorySlot)` for the item id of a worn bag.
- `C_Item.GetItemInfoInstant` answers classID 1 for bags, with subclass 0 general, 1 soul, 2 herb, 3 enchanting, 4 engineering ... as on retail.

## Competitors on Forever
| Addon | Overlap |
|---|---|
| Journalator (MIT, has API) | Raw ledger, no P/L or cost basis |
| Goblinomics | Ledger + lost deposits + craft cost basis |
| Goldbook | Own scan, deals, per-item P/L, desktop app |
| AuctionatorAlmanac (GitHub) | Price history, movers, own sales per item |
| Auctionator: Price History & Trends (Apache-2.0, v1.4.0, installed) | Tooltip trend % + sparkline + `Vol` (AH listed qty, avg, low-supply flag) from Auctionator's history; modifier key; options panel. Market data only, nothing about your own trades |
| PointBlankSniper | Sniping inside Auctionator |
| TSM | Everything, paywalled |
| Mastercraft | Crafting/gold advice; Forever only, own scan, no API or license, site suspended |

Gap: realised per-item P/L with cut, deposit and failure losses folded in, fed back into deal finding and restock shopping lists.

## Reference source
Journalator, Collectionator, PointBlankSniper, LibAHTab (all MIT, github.com/TheMouseNest), AuctionatorAlmanac, ProfitSort.

## Mastercraft (installed copy, v2.1.3)
- Forever only (Interface 16001), SavedVariables `MastercraftDB`, author Shadowblade. No license file seen.
- Tracks what you paid per item: `Cost.lua` keeps `MastercraftDB.costs[server-faction][itemID]` and exposes `ns.YourCost(itemID)`, `ns.BreakEven(each)`, `ns.PaidCraftCost(recipe)` on its private addon namespace (not global).
- Integration path for phase 3 cost basis: read `MastercraftDB.costs` read-only (layout may change between versions), or ask the author to expose a global API.

## Auctionator: Price History & Trends (installed copy, v1.4.0)
- Apache-2.0 (Anahkas, gitlab.com/Anahkas/Auctionator_PriceHistoryTrends): fine to learn from; attribute if code is reused.
- Tooltip hook: `TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, fn)`, with `OnTooltipSetItem`/`SetHyperlink` fallbacks; per-tooltip state reset on `OnTooltipCleared`/`OnHide`.
- Sparklines inside tooltip text: inline `|T...|t` textures cut from bundled TGA atlases with texcoords, so they render in any font. Same trick works with Blizzard's `Interface\Buttons\WHITE8X8` and per-bar height plus colour, no bundled art.
- Modifier key (`none/shift/ctrl/alt`); on `MODIFIER_STATE_CHANGED` it calls `tooltip:RebuildFromTooltipInfo()`, which threw a Blizzard `TooltipDataHandler.lua:280` error on Forever (seen 2026-11-29). Ours: refresh with `GameTooltip:RefreshData()` in pcall, or redraw only our lines.
- Shows `Not enough scans (n/2)` when history is short; warns in chat when Auctionator's price DB shrinks by more than half between logins (Auctionator can wipe its history).

## Mass mail openers (AHL-8): to confirm in game
Offline tests simulate a burst of `TakeInboxMoney` / `AutoLootMailItem` calls through `_G` in one frame. Unverified on Forever:
- Open the same mailbox with GaarMailForever, Ultimate Postal and ForeverMail; the AH mail recorded (Activity) must equal the AH mail that was present. `AGB.Mail.hooked` lists the hooked functions.
- `GetInboxInvoiceInfo` for mail never opened by hand: does it return data at take time? When it does not, the row is provisional (" (estimated)": gross = money in the header, purchases price 0) and `MAIL_SHOW` scanning should avoid it. Count how often provisional rows appear per opener.
- An opener that caches `local TakeInboxMoney = TakeInboxMoney` at file scope and loads before us escapes the hooks; only the `MAIL_SHOW` and `MAIL_INBOX_UPDATE` scans catch its mail.
- Mail expiry is 30 days on Forever (dedupe and `MarkLost` assume it) and the inbox caps (mails shown, 50?) and overflow behaviour.
- `GetInboxHeaderInfo` money at hook time still holds the amount after `TakeInboxMoney` (the server removes it later).

## Other activity (AHL-35): to confirm in game
`Recorder/OtherGold.lua` records quest, loot, mail and trade gold. Unverified on Forever, every call is guarded:
- `QUEST_TURNED_IN(questID, xp, money)` present and its `money` is the copper reward. Fallback: `QUEST_COMPLETE` + `GetRewardMoney()` + `GetTitle()`, then a PLAYER_MONEY gain of exactly that amount within 10 s. Check the title (`C_QuestLog.GetTitleForQuestID`) and that only one record appears per turn-in.
- `CHAT_MSG_MONEY` text matches `YOU_LOOT_MONEY` / `LOOT_MONEY_SPLIT` with `GOLD_AMOUNT` / `SILVER_AMOUNT` / `COPPER_AMOUNT` words (enUS: "You loot 2 Silver, 15 Copper", "Your share of the loot is ..."). Fallback: money slots of `LOOT_OPENED` (`GetLootSlotType` Money, `GetLootSlotInfo` name text) recorded on `LOOT_SLOT_CLEARED` only when no chat line of the same amount follows within 1.5 s. The source is named from the money slot's source GUID (a creature by the unit with that GUID, a node or container by the world tooltip title, an item by its GUID in the bags), only while the loot window is open and 1.5 s after; otherwise it is "Loot".
- Mail: `TakeInboxMoney`, `TakeInboxItem` (COD) and `AutoLootMailItem` are hooked after the call (the mail is still listed until MAIL_INBOX_UPDATE); `GetInboxHeaderInfo` returns sender, subject, money, CODAmount. AH mail is skipped by `Mail.ParseSubject` or an invoice. Check a COD pay-up is recorded once and that failing to pay (not enough gold) does not leave a record (it can: the take is not confirmed).
- `SendMail` is hooked after the call: `GetSendMailMoney()`, `GetSendMailCOD()`, `GetSendMailPrice()` must still hold the values then. `GetSendMailPrice()` came back as the gold attached on a gold mail to an alt (seen in game), so the postage goes through `Other.SendPostage` with the attachment count (`HasSendMailItem`); check in game what it returns with and without gold, and with attachments. A COD mail records only postage. `MAIL_FAILED` retracts the records of the send; confirm the event fires on Forever.
- Gold or items to a stranger (not a guild member, character friend or alt): after `SendMail` the client fires `SECURE_TRANSFER_CONFIRM_SEND_MAIL` and shows `SecureTransferDialog` (Blizzard_SecureTransferUI, Forever 1.60.2 source). Accept calls `C_SecureTransfer.SendMail()`; Cancel only hides the dialog, with no `MAIL_FAILED`. So the send's records are taken back at that event and booked again at `MAIL_SEND_SUCCESS` (AGB-577). Check in game: a cancelled send to a stranger leaves no record; an accepted one books once, with nothing Unattributed.
- Trades: `TRADE_SHOW` partner from `TradeFrameRecipientNameText`; offers cached from `TRADE_MONEY_CHANGED`, `TRADE_ACCEPT_UPDATE`, `TRADE_UPDATE` (`GetPlayerTradeMoney`, `GetTargetTradeMoney`; the target's gold may only show on `TRADE_ACCEPT_UPDATE`/`TRADE_UPDATE`). `UI_INFO_MESSAGE` with `ERR_TRADE_COMPLETE` confirms; its order relative to `TRADE_CLOSED` is unknown, both orders are handled. A cancelled trade records nothing.

## Vendors, taxis, trainers (AHL-39): to confirm in game
Same recorder (`Recorder/OtherGold.lua`), all hooks via `hooksecurefunc`, every call guarded. A hook declares what happened; the next PLAYER_MONEY change confirms it and its real delta is the recorded amount.
- `MERCHANT_SHOW` / `MERCHANT_CLOSED` bracket the vendor window (money changes up to 1.5 s after close still count). Unattributed changes inside it are recorded as "Vendor".
- Sells: hook on `UseContainerItem` (global and `C_Container`; both may fire, deduped) while the merchant is open. Confirm the bag slot still holds the item when the hook runs (item name x count in the source; otherwise "Vendor") and that `GetItemInfo` sell price (11th return) matches the gold received.
- Buys: `BuyMerchantItem(index, quantity)` with `GetMerchantItemInfo(index)` (name, texture, price, stack size) or `C_MerchantFrame.GetItemInfo`. Confirm price is per stack and the expected total (price x quantity / stack) matches the drop; currency-only items must record nothing.
- Buybacks: `BuybackItem(index)` with `GetBuybackItemInfo` (name, texture, price, quantity).
- Repairs: `RepairAllItems(guildBank)` with `GetRepairAllCost()` (cached at `MERCHANT_SHOW`/`MERCHANT_UPDATE` in case the hook runs after the cost clears; guild-bank repairs record nothing). Per-item repair: `InRepairMode()` plus a click via `UseContainerItem` or `PickupInventoryItem` declares a repair without a known cost; check both.
- Taxis: `TakeTaxiNode(index)` with `TaxiNodeCost(index)` / `TaxiNodeName(index)` read at call time; only a drop of exactly that cost records (name may be "Town, Zone"). Check a flight with no gold (nothing recorded) and a reputation discount (cost read is the discounted one).
- Trainers: `BuyTrainerService(index)` with `GetTrainerServiceCost(index)` (1st return) and `GetTrainerServiceInfo(index)` (1st return, name); `C_Trainer` variants are tried if present. Check a profession trainer and a class trainer.

## Unattributed gold (AGB-308): to confirm in game
`Recorder/OtherGold.lua` books a `PLAYER_MONEY` change of 1 gold or more that no record explains as "Unattributed". Unverified on Forever, every event is optional:
- Buy a bank or bag slot, a barber change, a stable slot, and take or put gold in a guild bank. Each should give one line "Unattributed: <NPC, Bank, Guild bank, Barber or Stable master>" in Activity > Other, 2 to 3 s after the purchase, with the right amount. Which of `GOSSIP_SHOW`, `BANKFRAME_OPENED`, `GUILDBANKFRAME_OPENED`, `BARBER_SHOP_OPEN` and `PET_STABLE_SHOW` the client has, and that `UnitName("npc")` names the NPC while the gossip window is open.
- Dual spec (AGB-416): Blizzard's Classic gossip code sends `GOSSIP_CONFIRM(gossipID, text, cost)` for a paid option, and `GetNumTalentGroups()` goes from 1 to 2 once it is learned. To confirm on Forever: a dual spec gives one "Dual spec" line of 50g, also when bought while flagged in combat. Without either signal it stays Unattributed with the trainer's name.
- Mount (AGB-416): a mount bought from a vendor gives "Mount: <item>". To confirm that `GetMerchantItemID` and `GetItemInfoInstant` give class 15, subclass 5 for it.
- No double count: loot a corpse, take mail gold, finish a quest, trade gold and post, buy and sell at the AH. None of them should leave an Unattributed line next to its own.

## Measured destroy yields (AHL-28): to confirm in game
`Recorder/Destroy.lua` records `db.destroys` from a cast plus the loot window that follows. Unverified on Forever, every call is guarded:
- Spell ids Disenchant 13262, Milling 51005, Prospecting 31252 match the casts on Forever (rank variants, other ids). The name fallback uses `C_Spell.GetSpellInfo` or `GetSpellInfo`; check both resolve.
- `UNIT_SPELLCAST_SENT` fires with `(unit, target, castGUID, spellID)` and `target` is the item name (so `GetItemInfoInstant(name)` gives the source id); else the source comes from the bag diff, which needs `C_Container.GetContainerItemInfo` on Forever.
- The loot window opens within 5 s of `UNIT_SPELLCAST_SUCCEEDED` and `GetLootSourceInfo` returns an `Item-...` GUID for its slots (a slot with no GUID is accepted). Check a mill of 5 herbs records one cast with `srcQty` 5, a disenchant one with `srcQty` 1, and that unrelated loot (a mob kill right after) is not recorded.
- Quality and item level for disenchant bands come from `GetItemInfo` (base item level; confirm it matches what drives the disenchant tables on Forever, or whether scaled item level is needed).
- Whether Forever has Inscription and Jewelcrafting at all (no milling or prospecting then).
- After 5 casts of one source the tooltip shows "(measured, n=5)"; before that "(estimate)".

## Crates and writs (AHL-219): to confirm in game
`Recorder/Favor.lua`, `Ledger/Favor.lua` and the tooltip hook; every call is guarded (`type(fn) == "function"`, `pcall`, secret values skipped). Unverified on Forever:
- Merchant's Favor is currency 3402: `C_CurrencyInfo.GetCurrencyInfo(3402)` returns a table with `quantity` and `maxQuantity` (0 when there is no cap), and `CURRENCY_DISPLAY_UPDATE` fires when a sealed crate is turned in.
- Turn-in: a sealed crate turn-in is a quest turn-in that fires `QUEST_TURNED_IN` (without it nothing is ever learned and the estimates stay), the crate leaves the bags (`BAG_UPDATE_DELAYED`, `C_Item.GetItemCount(id, true)` or `GetItemCount(id, true)`: the second argument counts the bank) and the Favor gain lands, all within 5 s. Check two Apprentice turn-ins a few seconds apart record `db.trade.favor[sealedID]`, two crates turned in at once record nothing, and moving a crate to the bank or the mail records no sample.
- Favor per sealed crate (`Favor.FAVOR_EST`: white 5/10/15 and green 10/20/30 for Apprentice/Journeyman/Expert; Artisan, Elite and blue unknown) and how the Performance bonus changes it.
- Crate and sealed crate item ids in `Data/Crates.lua` (from the client's ItemSparse, build 1.60.1.71542) and the bundle lists (from guides).
- The crate tooltip line "Fill the crate with any bundle of the following:" and its bundle lines ("10 Earthroot", or "Earthroot x10"), read from `TooltipDataProcessor` data `lines[i].leftText`; English only. `GetItemInfoInstant(name)` must give an id for a bundle item the client has seen.
- Writs: quest ids and the item each asks for come from Wago (pinned build); `QUEST_ACCEPTED(questID)` (or `(index, questID)`), then `QUEST_LOG_UPDATE`, and `C_QuestLog.GetQuestObjectives(questID)[1].numRequired` is the quantity asked. At login a writ already in the log is found with `C_QuestLog.IsOnQuest(questID)`, else `GetQuestLogIndexByID(questID)`.
- Reputation per writ (`Favor.WRIT_REP`: 175, 225, 300 by band, Blizzard's 2026-12-08 hotfix; 75, 125, 200 before).

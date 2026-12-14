
-- The bag tooltip: the lightweight playground leaves out the bag-tooltip methods and the post call that adds the
-- add-on's lines, so install them as the game's tooltip code does.
local post
local function hoverItem(P, target, id, link, data)
  if not post then
    local processor, enums = TooltipDataProcessor, Enum
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
    Enum = { TooltipDataType = { Item = 0 } }
    P.A.Tooltip.Install()
    TooltipDataProcessor, Enum = processor, enums
  end
  local tip = GameTooltip
  P.PG.fire(tip, "OnTooltipCleared")
  P.unhover()
  P.hover(target)
  data = data or {}
  data.id, data.hyperlink = id, link
  P.game("game populates the item tooltip", function()
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    tip.GetItem = function() return C_Item.GetItemNameByID(id), link end
    P.A.Tooltip.Process(tip, data)
  end)
end

local function bagRow(P, id)
  for _, col in ipairs(P.view().pages.bags.columns.cols) do
    for _, r in ipairs(col.rows) do
      if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
    end
  end
end

local function bagItem(P, id)
  for _, it in ipairs(P.A.SellAdvisor.state.result.items) do if it.itemID == id then return it end end
end

-- Settings > Tooltips > "Hide the vendor sell price line", ticked or unticked as a player does; checks it took.
local function hideSellPrice(P, on)
  P.open("settings")
  local page = P.view().pages.settings
  P.click(page.rows.tooltips)
  P.click({ text = P.A.L["Hide the vendor sell price line"], within = page.scroll })
  P.eq(P.A.Tooltip.Config().hideSellPrice, on, on and "the game's sell price line is hidden" or "the game's sell price line shows again")
end

local function other(P)
  P.open("activity")
  P.click(P.view().pages.activity.viewButtons.other)
  P.look("Other activity")
end

-- The Other list's row that shows `text` as its source (a folded row such as "Sold × 3"), for hovering.
local function otherRow(P, text)
  for _, c in ipairs(P.all({ within = P.view().pages.activity.other.list.frame })) do
    local d = c.f.data
    if d and P.A.Other.SourceText(d.source, d.kind) == text then return c.f end
  end
end

local function rows(P, expected)
  local got, sum, want = {}, 0, 0
  for _, r in ipairs(P.db().other) do
    local key = r.kind .. ":" .. r.source
    got[key] = (got[key] or 0) + r.amount
    sum = sum + r.amount
  end
  for key, amount in pairs(expected) do
    P.eq(got[key], amount, key .. " is recorded with the right amount")
    want = want + amount
  end
  P.eq(sum, want, "the amounts add up without dropping or double-counting gold")
end

return {
  {
    name = "vendor-and-repairs",
    title = "Fast vendor sales retain their amounts and fold into one Sold row; two repairs stay two rows",
    covers = { "fal-310-repairs", "fal-310-vendor-batches", "fal-425-activity-fold" },
    features = { "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local money = GetMoney()
      P.step("Rapidly sell two stacks before the server sends the balance")
      P.escape()
      P.vendor.open { repair = 2450, batch = true, stock = { { id = 2589, price = 250, count = 5 } } }
      P.vendor.sell(0, 1) -- Runecloth × 38 at 250c
      P.vendor.sell(0, 3) -- Linen Cloth × 60 at 13c
      P.vendor.flush(17) -- another unnamed copper gain arrives with this balance update
      P.eq(GetMoney() - money, 9500 + 780 + 17, "the vendor pays for both stacks and the balance includes the extra gain")
      P.eq(C_Container.GetContainerItemInfo(0, 1), nil, "the sold runecloth left its slot")
      P.eq(C_Item.GetItemCount(2589), 20, "the other linen stack is still carried")
      P.step("Repair a damaged item and then the remaining gear")
      P.vendor.repair(675) -- the equipment repair does not use the RepairAllItems API
      P.vendor.repair()
      P.eq(money + 9500 + 780 + 17 - GetMoney(), 2450, "both repairs are paid once")
      P.step("Buy a pack of cloth at the repair merchant")
      local beforeBuy = GetMoney()
      P.vendor.buy(1)
      P.eq(GetMoney(), beforeBuy - 250, "the pack price is charged once")
      P.eq(C_Item.GetItemCount(2589), 25, "the purchased cloth goes into the bags")
      P.vendor.close()
      other(P)
      P.see("Sold × 3", "the three sales at one merchant show as one row")
      local tip = P.hover(otherRow(P, "Sold × 3")) or ""
      P.expect(tip:find("Runecloth × 38", 1, true) and tip:find("Linen Cloth × 60", 1, true), "the Sold row's tooltip lists each sale", tip)
      P.unhover()
      P.see("Linen Cloth × 5")
      P.see("Repair")
      P.notSee("Repair × 2", "two repairs stay two rows: only three or more fold")
      rows(P, { ["vendor:Runecloth × 38"] = 9500, ["vendor:Linen Cloth × 60"] = 780, ["vendor:Vendor"] = 17,
        ["vendor:Linen Cloth × 5"] = -250, ["repair:Repair"] = -2450 })
      P.eq(#P.db().other, 6, "four vendor lines and two repair records")
      P.open("ledger")
      P.see("Where gold came from")
      P.look("Ledger after visiting a vendor")
    end,
  },
  {
    name = "loot-and-quest-gold",
    title = "Activity names looted sources and quests already removed from the log",
    covers = { "fal-310-loot-sources", "fal-310-quest-titles", "fal-425-activity-fold" },
    features = { "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      P.step("Loot a corpse and a chest, then receive loot without a source")
      P.loot.open(235, "Ashen Crawler", "Creature")
      P.loot.take()
      P.loot.close()
      P.loot.open(420, "Battered Lockbox", "GameObject")
      P.loot.take()
      P.loot.close()
      P.wait(2)
      P.loot.receive(531)
      P.step("Turn in quests after their log entries disappeared")
      P.quest.accept(101, "The Last Beacon")
      P.quest.turnIn(101, 829)
      P.quest.reward(102, "The Lantern Watch", 0)
      P.quest.turnIn(102, 2114)
      other(P)
      for _, name in ipairs({ "The Last Beacon", "The Lantern Watch" }) do P.see(name) end
      P.see("Looted × 3", "three coins looted within minutes show as one row")
      local tip = P.hover(otherRow(P, "Looted × 3")) or ""
      P.expect(tip:find("Ashen Crawler", 1, true) and tip:find("Battered Lockbox", 1, true), "the Looted row's tooltip names each source", tip)
      P.unhover()
      rows(P, { ["loot:Ashen Crawler"] = 235, ["loot:Battered Lockbox"] = 420, ["loot:Loot"] = 531,
        ["quest:The Last Beacon"] = 829, ["quest:The Lantern Watch"] = 2114 })
      P.eq(#P.db().other, 5, "one row for each loot and quest action")
    end,
  },
  {
    name = "other-unattributed",
    title = "Gold nothing else explains is recorded as Unattributed with what was open, counted in the net, and shown in Activity",
    covers = { "fal-308-unattributed" },
    features = { "What gets counted", "Activity" },
    boot = { data = "empty", pro = false },
    run = function(P)
      local A = P.A
      local start = GetMoney()
      local HOLD = 2.5 -- the recorder waits 2 s for a record that explains the change, then books it
      P.step("Finish first login with the usual settings")
      P.wait(3.5)
      P.click("Skip setup")
      P.escape()

      P.step("Buy a dual specialisation from a trainer: the NPC's window is open when the gold leaves")
      P.game("the trainer speaks to the player", function()
        local name = UnitName
        UnitName = function(unit) if unit == "npc" then return "Zorvash Hellmane" end return name(unit) end
      end)
      P.event("GOSSIP_SHOW")
      P.money(-1000000) -- 100g
      P.wait(HOLD)
      P.event("GOSSIP_CLOSED")
      P.eq(#P.db().other, 1, "the unexplained 100g is one record")
      local rec = P.db().other[1]
      P.expect(rec and rec.source == "Unattributed" and rec.detail == "Zorvash Hellmane" and rec.amount == -1000000,
        "it is Unattributed, with the NPC whose window was open", rec and (rec.source .. "/" .. tostring(rec.detail) .. "/" .. rec.amount))

      P.step("Buy a bank slot at the bank")
      P.event("BANKFRAME_OPENED")
      P.money(-250000) -- 25g
      P.wait(HOLD)
      P.event("BANKFRAME_CLOSED")

      P.step("Gold arrives with nothing open and nothing to explain it")
      P.wait(3) -- the closed bank is no longer the open window
      P.money(350000) -- 35g
      P.wait(HOLD)

      P.step("A change under 1 gold, and gold the loot window explains, are not Unattributed")
      P.money(-5000) -- 50s: rounding noise
      P.wait(HOLD)
      P.loot.open(23456, "Ashen Crawler", "Creature")
      P.loot.take()
      P.loot.close()
      P.wait(HOLD)
      P.eq(#P.db().other, 4, "three Unattributed lines and one loot line: nothing under 1g, nothing booked twice")

      P.step("Read the lines in Activity > Other")
      other(P)
      P.see("Unattributed: Zorvash Hellmane")
      P.see("Unattributed: Bank")
      P.see("Ashen Crawler")
      P.see("4 events")
      P.look("Other activity with Unattributed lines")
      local bare
      for _, hit in ipairs(P.all({ within = P.view().pages.activity.frame })) do
        local data = rawget(hit.f, "data")
        if data and data.source == "Unattributed: Bank" then bare = hit.f end
      end
      if P.expect(bare, "the Bank line is a visible row") then
        local tip = P.hover(bare) or ""
        P.expect(tip:find("Unattributed: Bank", 1, true) and tip:find("Paid", 1, true), "its tooltip names the source and the payment", tip)
        P.unhover()
      end
      local detail = {}
      for _, r in ipairs(P.db().other) do
        if r.source == "Unattributed" then detail[r.detail or "-"] = r.amount end
      end
      P.eq(detail["Zorvash Hellmane"], -1000000, "the NPC line is the 100g spent")
      P.eq(detail["Bank"], -250000, "the Bank line is the 25g spent")
      P.eq(detail["-"], 350000, "the gold with nothing open is a bare Unattributed gain")
      rows(P, { ["other:Unattributed"] = -900000, ["loot:Ashen Crawler"] = 23456 })

      P.step("The net adds up with the gold on hand")
      P.eq(GetMoney() - start + 5000, -900000 + 23456, "every copper but the 50s of noise is on a line")
      local net = 0
      for _, r in ipairs(A.Other.Rows(P.db(), nil, nil, time())) do net = net + r.amount end
      P.eq(net, -900000 + 23456, "Activity counts the Unattributed lines in the Other net")
      P.open("ledger")
      P.see("Where gold came from")
      P.see("Unattributed: Zorvash Hellmane")
      P.look("Ledger with Unattributed gold")
    end,
  },
  {
    name = "vendor-price-sell-price-only",
    title = "Vendor prices are the game's sell price only: an item the game has not loaded shows none, never what a merchant charges",
    covers = { "fal-345-vendor-price" },
    features = { "Selling" },
    boot = { pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      local BREASTPLATE, LINEN = 6731, 2589 -- vendors pay 62s and 13c
      local SELL = { [BREASTPLATE] = 6200, [LINEN] = 13 }
      local links, unloaded = {}, false
      local function idOf(x) return type(x) == "number" and x or tonumber(tostring(x):match("item:(%d+)")) end
      P.step("Auctionator remembers merchant prices, four times what a vendor pays, and the game has not loaded two bag items")
      P.game("setup", function()
        local info, getInfo = C_Item.GetItemInfo, GetItemInfo
        for id in pairs(SELL) do links[id] = select(2, info(id)) end
        C_Item.GetItemInfo = function(x, ...)
          if unloaded and SELL[idOf(x)] then return nil end
          return info(x, ...)
        end
        GetItemInfo = function(x, ...)
          if unloaded and SELL[idOf(x)] then return nil end
          return (getInfo or info)(x, ...)
        end
        local api = Auctionator.API.v1
        local merchant = api.GetVendorPriceByItemID
        api.GetVendorPriceByItemID = function(caller, id)
          local sell = SELL[id]
          return sell and sell * 4 or merchant(caller, id)
        end
        unloaded = true
        GameTooltip.SetBagItem = function(tip, bag, slot)
          local item = C_Container.GetContainerItemInfo(bag, slot)
          if item then tip:SetHyperlink(item.hyperlink) end
        end
        GameTooltip.IsForbidden = function() return false end
      end)
      local function coins(copper) return P.Ids.plain(A.Util.Money(copper)) end

      -- Item tooltips leave the vendor value to the game's own Sell Price line; hiding that line makes the add-on show it.
      P.step("Hide the game's sell price line, so the add-on's own Vendor rows show")
      hideSellPrice(P, true)

      P.step("Open Bags")
      P.open("bags")
      P.wait(1)
      P.see("at the best way each")
      P.expect(bagRow(P, BREASTPLATE) == nil, "the breastplate has no sell way yet, so no merchant price puts it under Sell to a vendor")
      P.expect(bagItem(P, BREASTPLATE) == nil, "the bag advice has no vendor value for it")
      P.notSee(coins(SELL[BREASTPLATE] * 4), "the merchant price of the breastplate is nowhere on the Bags tab")
      local linen = bagRow(P, LINEN)
      if P.expect(linen, "Linen Cloth is listed for the AH, whatever the vendor pays") then
        P.expect(linen.e.it.verdict.options.vendor == nil, "Linen Cloth is offered no vendor way while the game has not loaded it")
        P.eq(linen.e.it.verdict.best, "ah", "its best way is the auction house")
      end

      P.step("Hold Shift over Linen Cloth")
      local it = linen.e.it
      local stack = C_Container.GetContainerItemInfo(it.bag, it.slot).stackCount
      local loc, guid = {}, "Item-VendorPrice-Linen"
      C_Item.GetItemLocation = function(key) if key == guid then return loc end end
      C_Item.GetStackCount = function(location) if location == loc then return stack end end
      P.press("hold Shift", PG.setMods, true, false, false)
      hoverItem(P, linen, LINEN, links[LINEN], { guid = guid })
      local tip = P.tooltip() or ""
      P.expect(tip:find("Stack of " .. stack, 1, true), "the stack line shows", tip)
      P.expect(not tip:find("Vendor " .. coins(SELL[LINEN] * 4 * stack), 1, true), "the stack line shows no vendor value at the merchant price", tip)
      P.expect(not tip:find("Vendor " .. coins(SELL[LINEN] * stack), 1, true), "and none yet at the game's price, which it does not know", tip)
      P.expect(not tip:find("over vendor", 1, true) and not tip:find("AH beats vendor", 1, true), "the verdict does not compare the AH with a vendor price", tip)
      P.look("Linen Cloth tooltip before the item loads")

      P.step("Try to post the breastplate at 1 copper")
      P.ah(true)
      local ah = AuctionHouseFrame
      P.click(ah.Tabs[2])
      unloaded = false -- the sell form opens on an item the client has data for...
      P.press("pick the Ironforge Breastplate from the bags", ah.SetPostItem, ah, { itemID = BREASTPLATE })
      local sell = ah.ItemSellFrame
      unloaded = true -- ...while the price the client keeps for it is not there yet
      P.type({ kind = "EditBox", within = sell, n = 1 }, "1")
      P.wait(0.5)
      P.notSee("Below what a vendor pays", "no vendor price is known, so the post check blocks nothing")
      local overlay = A.UI.SellGuardOverlay("item")
      P.expect(not (overlay and overlay:IsShown()), "Post is not covered at 1 copper")

      P.step("The game finishes loading both items")
      unloaded = false
      P.event("GET_ITEM_INFO_RECEIVED", BREASTPLATE, true)
      P.event("GET_ITEM_INFO_RECEIVED", LINEN, true)
      P.wait(1)
      P.see("Below what a vendor pays", "with the vendor price known, a 1 copper post is blocked")
      overlay = A.UI.SellGuardOverlay("item")
      if P.expect(overlay and overlay:IsShown() and overlay.res, "the post check covers Post") then
        P.eq(overlay.res.vendorTotal, SELL[BREASTPLATE], "it compares with what a vendor pays, not what a merchant charges")
      end
      P.look("Post blocked below the vendor price", { A.UI.AHPanelFrame() })
      P.ah(false)

      P.step("Bags now rates the breastplate with the game's sell price")
      P.open("bags")
      P.wait(1)
      local row = bagRow(P, BREASTPLATE)
      if P.expect(row, "the breastplate is listed once it has loaded") then
        local verdict = row.e.it.verdict
        P.eq(verdict.best, "vendor", "its best way is a vendor")
        P.eq(verdict.options.vendor.net, SELL[BREASTPLATE], "the vendor way is worth what a vendor pays")
        P.eq(verdict.net, SELL[BREASTPLATE], "and the sell total counts that")
        P.notSee(coins(SELL[BREASTPLATE] * 4), "the merchant price is not shown")
        hoverItem(P, row, BREASTPLATE, links[BREASTPLATE])
        tip = P.tooltip() or ""
        P.expect(tip:find("VENDOR", 1, true), "its tooltip verdict is Vendor", tip)
        P.expect(tip:find(coins(SELL[BREASTPLATE]), 1, true), "at what a vendor pays", tip)
        P.expect(not tip:find(coins(SELL[BREASTPLATE] * 4), 1, true), "never at the merchant price", tip)
      end
      linen = bagRow(P, LINEN)
      P.press("hold Shift", PG.setMods, true, false, false)
      if P.expect(linen, "Linen Cloth is still listed") then
        hoverItem(P, linen, LINEN, links[LINEN], { guid = guid })
        tip = P.tooltip() or ""
        P.expect(tip:find("Vendor " .. coins(SELL[LINEN] * stack), 1, true), "the stack line now shows the vendor value at the game's price", tip)
        P.expect(not tip:find(coins(SELL[LINEN] * 4 * stack), 1, true), "and not at the merchant price", tip)
        P.expect(tip:find("AH beats vendor", 1, true), "the verdict compares the AH with what a vendor pays", tip)
        P.look("Linen Cloth tooltip once the item has loaded")
      end
      P.step("Show the game's own sell price line again")
      hideSellPrice(P, false)
      P.open("bags")
      P.wait(1)
      linen = bagRow(P, LINEN)
      P.press("hold Shift", PG.setMods, true, false, false)
      if P.expect(linen, "Linen Cloth is still listed") then
        hoverItem(P, linen, LINEN, links[LINEN], { guid = guid })
        tip = P.tooltip() or ""
        P.expect(tip:find("Stack of " .. stack, 1, true), "the stack line shows", tip)
        P.expect(not tip:find("Vendor ", 1, true), "the add-on leaves the vendor value to the game's own Sell Price line", tip)
      end
      C_Item.GetItemLocation, C_Item.GetStackCount = nil, nil
      P.press("release Shift", PG.setMods, false, false, false)
      P.unhover()
    end,
  },
}

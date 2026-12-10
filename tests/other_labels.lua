-- Tests for FAL-310: the labels of other gold (vendor batches, repairs, loot sources, quest titles); the totals
-- never change. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local O = A.Other

  -- The records of a result list as "source=amount" joined by ";", and their sum.
  local function shape(recs)
    local parts, sum = {}, 0
    for i, r in ipairs(recs or {}) do parts[i] = r.kind .. ":" .. r.source .. "=" .. r.amount; sum = sum + r.amount end
    return table.concat(parts, ";"), sum
  end

  -- ## Vendor batches: a change no single item explains is split by price x quantity, never handed to the oldest
  do
    local function batch(...)
      local v = O.NewVendorTracker()
      v:Open(10)
      for i, e in ipairs({ ... }) do v:Declare("sell", e[1], e[2], 10 + i * 0.01) end
      return v
    end
    local v = batch({ "A", 10 }, { "B", 20 }, { "C", 30 })
    local s, sum = shape(v:Money(50, 11))
    eq(s, "vendor:B=20;vendor:C=30", "batch: the last two items explain the change"); eq(sum, 50, "batch: total kept")
    eq(#v.pending, 1, "batch: the first item stays pending"); eq(v.pending[1].source, "A", "batch: A is the one left")
    s = shape(v:Money(10, 11.1)); eq(s, "vendor:A=10", "batch: it takes its own change later")

    v = batch({ "A", 10 }, { "B", 20 }, { "C", 30 })
    s = shape(v:Money(30, 11))
    eq(s, "vendor:A=10;vendor:B=20", "batch: the oldest items come first when they add up (before a later C of the same size)")
    eq(v.pending[1].source, "C", "batch: C still waits")

    v = batch({ "A", 10 }, { "B", 20 })
    s, sum = shape(v:Money(35, 11))
    eq(s, "vendor:A=10;vendor:B=20;vendor:Vendor=5", "batch: each item at price x qty, the rest is Vendor"); eq(sum, 35, "batch: split total kept")
    eq(#v.pending, 0, "batch: both used")

    v = batch({ "A", 10 }, { "B", 20 })
    s, sum = shape(v:Money(15, 11))
    eq(s, "vendor:A=10;vendor:Vendor=5", "batch: the items that fit, then Vendor"); eq(sum, 15, "batch: partial total kept")
    eq(#v.pending, 1, "batch: B waits")

    v = batch({ "A", 10 }, { "B", 20 })
    s, sum = shape(v:Money(5, 11))
    eq(s, "vendor:Vendor=5", "batch: a change under the first price is Vendor, not A"); eq(sum, 5, "batch: small total kept")
    eq(#v.pending, 2, "batch: nothing consumed")

    v = batch({ "A", 10 }, { "U", nil })
    s, sum = shape(v:Money(35, 11))
    eq(s, "vendor:A=10;vendor:U=25", "batch: an item with no known price takes what the priced ones leave"); eq(sum, 35, "batch: mixed total kept")

    v = O.NewVendorTracker(); v:Open(10)
    v:Declare("buy", "Thread", 10, 10.01); v:Declare("buy", "Bolt", 20, 10.02)
    s, sum = shape(v:Money(-50, 11))
    eq(s, "vendor:Thread=-10;vendor:Bolt=-20;vendor:Vendor=-20", "batch: buys split the same way"); eq(sum, -50, "batch: buy total kept")

    v = batch({ "Thread", 10 })
    s = shape(v:Money(12, 11))
    eq(s, "vendor:Thread=12", "batch: a lone item takes its real change")
  end
  -- ## Repairs: while a repair merchant is open, a drop up to the repair-all cost nothing else explains is a repair
  do
    local v = O.NewVendorTracker()
    v:Open(10); v:RepairCost(700)
    local s, sum = shape(v:Money(-120, 11))
    eq(s, "repair:Repair=-120", "repair: a small unexplained drop at a repair merchant"); eq(sum, -120, "repair: total kept")
    s = shape(v:Money(-580, 12)); eq(s, "repair:Repair=-580", "repair: the rest of the cost still counts")
    s = shape(v:Money(-1, 13)); eq(s, "vendor:Vendor=-1", "repair: nothing left to repair, so a drop is Vendor")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    eq(shape(v:Money(-701, 11)), "vendor:Vendor=-701", "repair: a drop over the repair-all cost is Vendor")
    eq(shape(v:Money(120, 11)), "vendor:Vendor=120", "repair: money in is never a repair")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(0)
    eq(shape(v:Money(-120, 11)), "vendor:Vendor=-120", "repair: a merchant with nothing to repair stays Vendor")
    v = O.NewVendorTracker(); v:Open(10)
    eq(shape(v:Money(-120, 11)), "vendor:Vendor=-120", "repair: no cost known stays Vendor")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    v:Declare("buy", "Thread", 120, 10.5)
    eq(shape(v:Money(-120, 11)), "vendor:Thread=-120", "repair: a declared purchase of that size is still the purchase")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    v:Declare("repair", "Repair", 700, 10.5)
    eq(shape(v:Money(-700, 11)), "repair:Repair=-700", "repair: the declared repair-all is booked")
    v:RepairCost(700) -- a stale reading after the repair
    eq(shape(v:Money(-50, 12)), "vendor:Vendor=-50", "repair: after the repair, a later drop is Vendor")

    -- a repair paid from guild funds books nothing here, and the merchant's cost falls to 0: nothing is left to repair
    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    v:RepairCost(0)
    eq(shape(v:Money(-50, 11)), "vendor:Vendor=-50", "repair: a cost read as 0 leaves nothing to repair")
    v:RepairCost(-5)
    eq(shape(v:Money(-50, 12)), "vendor:Vendor=-50", "repair: a non-positive reading leaves nothing to repair")

    v = O.NewVendorTracker(); v:RepairCost(700)
    eq(shape(v:Money(-50, 11)), "", "repair: no merchant window, nothing is recorded")

    -- the recorder: the cost read at MERCHANT_SHOW and a PLAYER_MONEY drop with no hook behind it
    fresh()
    local OG = A.OtherGold
    local money, clock = 100000, 500
    local saved = { GetTime = GetTime, GetMoney = GetMoney, GetRepairAllCost = GetRepairAllCost }
    GetTime = function() return clock end
    GetMoney = function() return money end
    GetRepairAllCost = function() return 500, true end
    A.Events.Dispatch("PLAYER_LOGIN")
    A.Events.Dispatch("MERCHANT_SHOW")
    clock = 501; money = money - 90; A.Events.Dispatch("PLAYER_MONEY")
    local last = AHLEDGER_DB.other[#AHLEDGER_DB.other]
    eq(last and last.kind, "repair", "repair: the recorder files the unhooked small repair as a repair")
    eq(last and last.amount, -90, "repair: the recorder keeps the amount")
    clock = 502; money = money - 900; A.Events.Dispatch("PLAYER_MONEY")
    last = AHLEDGER_DB.other[#AHLEDGER_DB.other]
    eq(last.kind, "vendor", "repair: a drop over what is left is Vendor"); eq(last.amount, -900, "repair: its amount is kept")
    eq(#AHLEDGER_DB.other, 2, "repair: one record per drop")
    A.Events.Dispatch("MERCHANT_CLOSED")
    GetTime, GetMoney, GetRepairAllCost = saved.GetTime, saved.GetMoney, saved.GetRepairAllCost
  end
  -- ## Loot sources: the corpse, container or node the client names; the name ends with the loot window
  do
    local ls = O.NewLootSource()
    eq(ls:Get(100), nil, "loot source: none before a window")
    ls:Open("Boar")
    eq(ls:Get(500), "Boar", "loot source: kept while the window is open")
    ls:Close(600)
    eq(ls:Get(600 + O.LOOT_WINDOW), "Boar", "loot source: a chat line right after the close still has it")
    eq(ls:Get(600 + O.LOOT_WINDOW + 0.1), nil, "loot source: gone once the grace is over (not reused for 30 s)")
    eq(ls:Get(610), nil, "loot source: gone 10 s after the close")
    ls:Open("Wolf"); ls:Close(700); ls:Open(nil)
    eq(ls:Get(700.1), nil, "loot source: a window without a name does not keep the earlier one")

    fresh()
    GOLD_AMOUNT, SILVER_AMOUNT, COPPER_AMOUNT = "%d Gold", "%d Silver", "%d Copper"
    YOU_LOOT_MONEY, LOOT_MONEY_SPLIT = "You loot %s", "Your share of the loot is %s."
    O.ResetPatterns()
    local names = { "GetTime", "GetNumLootItems", "GetLootSlotType", "GetLootSlotInfo", "GetLootSourceInfo", "UnitExists",
      "UnitIsDead", "UnitGUID", "UnitName", "GameTooltip", "GameTooltipTextLeft1", "issecretvalue", "UIParent",
      "WorldFrame", "NUM_BAG_SLOTS", "C_Container", "ItemLocation", "C_Item" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    local clock, guids, units, tip, secret = 1000, { "Creature-0-1-2-3-4-5" }, {}, nil, nil
    local owner, tipGuid, bagGuids = UIParent, nil, {}
    GetTime = function() return clock end
    GetNumLootItems = function() return 2 end
    GetLootSlotType = function(i) return i == 1 and 2 or 1 end
    GetLootSlotInfo = function(i) if i == 1 then return nil, "5 Silver" end end
    GetLootSourceInfo = function() return unpack(guids) end
    UnitExists = function(u) return units[u] ~= nil end
    UnitIsDead = function(u) return units[u] ~= nil and units[u].dead == true end
    UnitGUID = function(u) return units[u] and units[u].guid end
    UnitName = function(u) return units[u] and units[u].name end
    GameTooltip = { IsShown = function() return tip ~= nil end, GetOwner = function() return owner end,
      GetTooltipData = function() return tipGuid and { guid = tipGuid } or {} end }
    GameTooltipTextLeft1 = { GetText = function() return tip end }
    UIParent, WorldFrame = { name = "UIParent" }, { name = "WorldFrame" }
    NUM_BAG_SLOTS = 1
    C_Container = { GetContainerNumSlots = function() return 3 end,
      GetContainerItemInfo = function(bag, slot)
        if bagGuids[bag] and bagGuids[bag][slot] then return { hyperlink = "|cffffffff|Hitem:1::::::::|h[Small Pouch]|h|r" } end
      end }
    ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
    C_Item = { GetItemGUID = function(loc) return bagGuids[loc.bag] and bagGuids[loc.bag][loc.slot] end }
    issecretvalue = function(v) return secret ~= nil and rawequal(v, secret) end
    local function lootLine(amount, what)
      local n = #AHLEDGER_DB.other
      A.Events.Dispatch("LOOT_OPENED")
      A.Events.Dispatch("CHAT_MSG_MONEY", "You loot " .. what)
      A.Events.Dispatch("LOOT_CLOSED")
      local rec = AHLEDGER_DB.other[n + 1]
      eq(#AHLEDGER_DB.other, n + 1, "loot source: one record for " .. what)
      eq(rec and rec.amount, amount, "loot source: total kept for " .. what)
      return rec and rec.source
    end

    -- the corpse under the mouse, another dead mob targeted
    units = { target = { guid = "Creature-0-1-2-3-4-9", name = "Old Corpse", dead = true },
      mouseover = { guid = "Creature-0-1-2-3-4-5", name = "Young Boar", dead = true } }
    eq(lootLine(500, "5 Silver"), "Young Boar", "loot source: the looted corpse by its GUID, not just any dead target")
    clock = 1010
    units = { target = { guid = "Creature-0-1-2-3-4-5", name = "Young Boar", dead = true } }
    eq(lootLine(500, "5 Silver"), "Young Boar", "loot source: the targeted corpse")

    -- a different dead target: not the corpse looted, so the line stays generic
    clock = 1020
    units = { target = { guid = "Creature-0-1-2-3-4-9", name = "Old Corpse", dead = true } }
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: a dead target that is not the source is not named")

    -- a node or a container: the tooltip, when it hangs on the world (and is the source's, where it says)
    clock = 1030; units = {}
    guids = { "GameObject-0-1-2-3-4-5" }; tip = "Copper Vein"; owner = UIParent
    eq(lootLine(500, "5 Silver"), "Copper Vein", "loot source: a node by its tooltip")
    clock = 1032; owner = WorldFrame
    eq(lootLine(500, "5 Silver"), "Copper Vein", "loot source: a world tooltip on the WorldFrame")
    clock = 1034; owner = { button = true }
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: a tooltip on a button is not the node")
    clock = 1036; owner = nil
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: a tooltip with no owner is not the node")
    clock = 1038; owner = UIParent; tipGuid = "GameObject-0-1-2-3-4-9"
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: a tooltip of another object is not the node")
    clock = 1039; tipGuid = "GameObject-0-1-2-3-4-5"
    eq(lootLine(500, "5 Silver"), "Copper Vein", "loot source: the tooltip's own GUID matches"); tipGuid = nil

    -- an opened item is found in the bags by its GUID, whatever the tooltip shows
    clock = 1040; guids = { "Item-0-1-2-3-4-5" }; tip = "Something Else"; owner = { button = true }
    bagGuids = { [1] = { [2] = "Item-0-1-2-3-4-5" } }
    eq(lootLine(500, "5 Silver"), "Small Pouch", "loot source: an opened item by its GUID in the bags")
    bagGuids = { [1] = { [2] = "Item-0-1-2-3-4-8" } }; clock = 1042
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: an item not in the bags is not named by the tooltip")
    bagGuids = {}
    clock = 1050; tip = nil; guids = { "GameObject-0-1-2-3-4-5" }; owner = UIParent
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: no tooltip, no name")
    clock = 1060; tip = "Secret Title"; secret = tip
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: a secret tooltip is not read"); secret = nil

    -- area looting (two sources) stays generic; no source info falls back to the dead target
    clock = 1070; tip = nil
    guids = { "Creature-0-1-2-3-4-5", 1, "Creature-0-1-2-3-4-6", 1 }
    units = { target = { guid = "Creature-0-1-2-3-4-5", name = "Young Boar", dead = true } }
    eq(lootLine(500, "5 Silver"), "Loot", "loot source: several sources are not named after one")
    clock = 1080; guids = {}
    eq(lootLine(500, "5 Silver"), "Young Boar", "loot source: without source info, the dead target")

    -- the name ends with the window: a later gold line is generic
    clock = 1090; guids = { "Creature-0-1-2-3-4-5" }
    A.Events.Dispatch("LOOT_OPENED"); A.Events.Dispatch("LOOT_CLOSED")
    clock = 1095
    local n = #AHLEDGER_DB.other
    A.Events.Dispatch("CHAT_MSG_MONEY", "You loot 7 Silver")
    eq(AHLEDGER_DB.other[n + 1].source, "Loot", "loot source: a gold line after the window closed is not the old corpse")
    eq(AHLEDGER_DB.other[n + 1].amount, 700, "loot source: its amount is kept")

    for _, k in ipairs(names) do _G[k] = saved[k] end
  end
  -- ## Quest titles: the log title, else the one cached while the quest was open, else "Quest"
  do
    fresh()
    local names = { "GetTime", "GetQuestID", "GetTitle", "GetRewardMoney", "GetQuestLogTitle", "C_QuestLog", "issecretvalue" }
    local saved = {}
    for _, n in ipairs(names) do saved[n] = _G[n] end
    local clock, openID, openTitle, reward, logTitles, secret = 2000, nil, nil, 0, {}, nil
    GetTime = function() return clock end
    GetQuestID = function() return openID end
    GetTitle = function() return openTitle end
    GetRewardMoney = function() return reward end
    GetQuestLogTitle = function(i) return ({ [3] = "Boars Again" })[i] end
    C_QuestLog = { GetTitleForQuestID = function(id) return logTitles[id] end }
    issecretvalue = function(v) return secret ~= nil and rawequal(v, secret) end
    local function turnIn(id, money)
      clock = clock + 100
      local n = #AHLEDGER_DB.other
      A.Events.Dispatch("QUEST_TURNED_IN", id, 100, money)
      local rec = AHLEDGER_DB.other[n + 1]
      eq(#AHLEDGER_DB.other, n + 1, "quest title: one record for quest " .. id)
      eq(rec and rec.amount, money, "quest title: total kept for quest " .. id)
      eq(rec and rec.kind, "quest", "quest title: kind of quest " .. id)
      return rec and rec.source
    end

    -- a quest abandoned before the turn-in leaves no title behind
    A.Events.Dispatch("QUEST_ACCEPTED", 3, 7010)
    A.Events.Dispatch("QUEST_REMOVED", 7010)
    eq(turnIn(7010, 100), "Quest", "quest title: an abandoned quest's cached title is dropped")

    -- QUEST_REMOVED right after the reward dialog (before QUEST_TURNED_IN) keeps the title
    openID, openTitle, reward = 7011, "Last Orders", 0
    A.Events.Dispatch("QUEST_COMPLETE")
    A.Events.Dispatch("QUEST_REMOVED", 7011)
    eq(turnIn(7011, 1500), "Last Orders", "quest title: a removal during the turn-in keeps the title")

    -- the reward dialog was left long ago and the quest is abandoned now: dropped
    openID, openTitle = 7012, "Never Finished"
    A.Events.Dispatch("QUEST_COMPLETE")
    clock = clock + O.WINDOW + 5
    A.Events.Dispatch("QUEST_REMOVED", 7012)
    eq(turnIn(7012, 700), "Quest", "quest title: a dialog seen long ago does not keep an abandoned quest")

    -- the log has already lost the quest at turn-in; the reward dialog named it (its reward money read as 0)
    openID, openTitle, reward = 7001, "The Lost Ledger", 0
    A.Events.Dispatch("QUEST_COMPLETE")
    eq(turnIn(7001, 4500), "The Lost Ledger", "quest title: the title read at the reward dialog")

    -- accepted on a classic client (index, questID): the log title is cached
    A.Events.Dispatch("QUEST_ACCEPTED", 3, 7002)
    eq(turnIn(7002, 1200), "Boars Again", "quest title: the title cached when the quest was accepted")

    -- accepted on a newer client (questID): the API answers then, not at turn-in
    logTitles[7003] = "Wolves Again"
    A.Events.Dispatch("QUEST_ACCEPTED", 7003)
    logTitles[7003] = nil
    eq(turnIn(7003, 800), "Wolves Again", "quest title: cached from GetTitleForQuestID at accept")

    -- the log still answers at turn-in: its title wins
    logTitles[7004] = "Fresh Title"
    A.Events.Dispatch("QUEST_ACCEPTED", 7004)
    logTitles[7004] = "Newer Title"
    eq(turnIn(7004, 300), "Newer Title", "quest title: GetTitleForQuestID first")

    -- the dialog title is a secret value and nothing else knows the quest: generic, never the secret
    openID, openTitle = 7005, "Hidden Title"; secret = openTitle
    A.Events.Dispatch("QUEST_COMPLETE")
    eq(turnIn(7005, 250), "Quest", "quest title: a secret title is not stored"); secret = nil

    -- a quest turned in twice does not reuse a cached title for another quest
    eq(turnIn(7001, 90), "Quest", "quest title: the cache is used once per quest")

    for _, k in ipairs(names) do _G[k] = saved[k] end
  end
end

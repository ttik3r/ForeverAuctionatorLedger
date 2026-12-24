-- AGB-427 on the WoW: Forever client, which has no global GetItemInfo: the item tooltip lists the disenchant materials and
-- chances, disenchants are saved with the item's quality and level (so casts add up to measured chances), and gear the
-- client flags as not disenchantable (enchanter wands) shows no disenchant value on the tooltip, in the sell advice or
-- on the Disenchant tab.
local SWORD, WAND = 15210, 11288
local DUST, ESSENCE = 10940, 10998
local CAST_DE = 13262
local MATS_UP = 2 -- the materials' price factor of the setup

local post
local function hoverItem(P, id)
  P.press("hold Shift", P.PG.setMods, true, false, false)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
  end)
end

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end

local function hasRow(P, label)
  for _, r in ipairs(rows(P)) do if r:find(label, 1, true) then return r end end
end

-- The Disenchant deals list's row of an item.
local function dealRow(P, id)
  for _, r in ipairs(P.view().pages.goldmaking.de.rows) do
    if r.itemID == id then return r end
  end
end

return {
  name = "agb-427-disenchant-tooltip",
  title = "On a client without GetItemInfo a player sees what gear disenchants into, her casts become measured chances, and a wand the game won't disenchant shows no value",
  covers = { "agb-427-disenchant-tooltip" },
  features = { "Selling", "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local IS, DD = A.ItemStats, A.DEDeals
    local swordName, wandName = C_Item.GetItemNameByID(SWORD), "Greater Magic Wand"
    local win = { items = {} }

    P.step("the client has no global GetItemInfo, and the wand is an item it flags as not disenchantable")
    P.game("the Forever client: item facts only through C_Item; Greater Magic Wand is a known green wand", function()
      GetItemInfo, GetItemInfoInstant = nil, nil
      local info, instant = C_Item.GetItemInfo, C_Item.GetItemInfoInstant
      local wand = { wandName, "|cff1eff00|Hitem:" .. WAND .. "::::::::|h[" .. wandName .. "]|h|r", 2, 23, 19, nil, nil, nil,
        "INVTYPE_RANGEDRIGHT", nil, 0, 2, 19 }
      local function isWand(x) return x == WAND or (type(x) == "string" and (x:find("item:" .. WAND .. "[:|]") ~= nil or x == wandName)) end
      function C_Item.GetItemInfo(x) if isWand(x) then return unpack(wand, 1, 13) end return info(x) end
      function C_Item.GetItemInfoInstant(x) if isWand(x) then return WAND, nil, nil, "INVTYPE_RANGEDRIGHT", nil, 2, 19 end return instant(x) end
      local nameOf = C_Item.GetItemNameByID
      function C_Item.GetItemNameByID(id) if id == WAND then return wandName end return nameOf(id) end
      GetNumLootItems = function() return #win.items end
      GetLootSlotType = function() return 1 end
      GetLootSourceInfo = function() return "Item-1-2-3" end
      GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
      GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
      -- the wand is Auctionator-priced at half the sword's price, so it would top the deals: only the client's flag can keep it off
      local data, from, to = P.PG.data, tostring(SWORD), tostring(WAND)
      -- the sword's price is a little under what its materials bring, so it stays a deal when DealMath reads 40% of
      -- the materials' listing drops as sales (AGB-549)
      data.cur[from] = math.floor(data.cur[from] * 0.85)
      data.cur[to], data.hist[to] = math.floor(data.cur[from] / 2), data.hist[from]
      Auctionator.Database.db[to] = { m = data.cur[to] }
      -- the sell verdict names Disenchant only when it nets 25% more than the vendor (AGB-603, #566): the materials' prices,
      -- history and all so the market stays steady, go up until the sword's disenchant clearly beats its vendor price
      for _, id in ipairs({ DUST, ESSENCE }) do
        local k = tostring(id)
        for _, e in ipairs(data.hist[k]) do
          e.minSeen, e.maxSeen = math.floor(e.minSeen * MATS_UP), math.floor(e.maxSeen * MATS_UP)
        end
        data.cur[k] = math.floor(data.cur[k] * MATS_UP)
        Auctionator.Database.db[k] = { m = data.cur[k] }
      end
      IS.Invalidate(); A.History.Bump()
    end)
    P.expect(GetItemInfo == nil, "the global GetItemInfo is gone, as on the Forever client")

    P.step("hover the green sword: the tooltip lists the materials and chances")
    hoverItem(P, SWORD)
    local header = hasRow(P, "Disenchant (estimate)")
    P.expect(header, "the Disenchant row shows with its materials, read through C_Item", P.tooltip())
    P.expect(hasRow(P, "Strange Dust") and hasRow(P, "Lesser Astral Essence") and hasRow(P, "%"), "the materials come with their chances", P.tooltip())

    P.step("five disenchants of that sword are cast and looted")
    for i = 1, 5 do
      P.game("cast " .. i .. ": Disenchant on the sword, the loot window shows " .. (i == 5 and "2 essences" or "4 dust"), function()
        win.items = i == 5 and { { ESSENCE, 2 } } or { { DUST, 4 } }
      end)
      P.event("UNIT_SPELLCAST_SENT", "player", swordName, "guid", CAST_DE)
      P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "guid", CAST_DE)
      P.event("LOOT_OPENED")
    end
    local mine = {}
    for _, r in ipairs(P.db().destroys or {}) do if r.srcItemID == SWORD then mine[#mine + 1] = r end end
    P.eq(#mine, 5, "five disenchants of the sword are saved")
    P.eq(mine[1] and mine[1].q, 2, "saved with the item's quality")
    P.eq(mine[1] and mine[1].il, 21, "saved with the item's level")
    P.step("the casts add up to measured chances on the tooltip")
    P.game("the lists read the new records", function() IS.Invalidate(); A.Data.Changed() end)
    hoverItem(P, SWORD)
    P.expect(hasRow(P, "Disenchant (your 5 casts)"), "the Disenchant row now says it is measured from the 5 casts", P.tooltip())
    local dust = hasRow(P, "Strange Dust")
    P.expect(dust and dust:find("80%%"), "Strange Dust dropped 4 times in 5 casts: 80%", dust)
    local ess = hasRow(P, "Lesser Astral Essence")
    P.expect(ess and ess:find("20%%"), "Lesser Astral Essence dropped once in 5: 20%", ess)

    P.step("hover the Greater Magic Wand: no disenchant value on the tooltip")
    hoverItem(P, WAND)
    P.expect(not hasRow(P, "Disenchant"), "the wand's tooltip has no Disenchant row", P.tooltip())
    P.expect(not hasRow(P, "DISENCHANT"), "and the verdict does not name Disenchant as a way", P.tooltip())
    P.eq(IS.Destroy({ itemID = WAND, link = select(2, C_Item.GetItemInfo(WAND)) }, time()), nil, "no disenchant value at all, Auctionator's included")

    P.step("the sell advice for the sword says Disenchant, the wand's never does")
    local function advice(id)
      local v = A.SellAdvisor.ForItem({ itemID = id, link = select(2, C_Item.GetItemInfo(id)), name = C_Item.GetItemNameByID(id), held = "bags" }, time())
      return v and v.best, v and v.runner
    end
    local swordBest, swordRunner = advice(SWORD)
    P.eq(swordBest, "de", "the sword's advice is Disenchant")
    P.expect(swordRunner ~= nil, "with a runner-up")
    local wandBest, wandRunner = advice(WAND)
    P.expect(wandBest ~= "de" and wandRunner ~= "de", "the wand's advice does not offer Disenchant", tostring(wandBest) .. "/" .. tostring(wandRunner))

    P.step("the Disenchant tab lists the sword and not the wand")
    P.open("crafts")
    P.open("de")
    P.wait(3)
    P.expect(dealRow(P, SWORD), "the Raider Shortsword is a Disenchant deal")
    P.expect(not dealRow(P, WAND), "the Greater Magic Wand is not")
    P.step("the same wand without the client's flag would be a deal: the flag is what keeps it off")
    local flagged = A.NoDisenchant[WAND]
    P.eq(flagged, true, "the wand is on the client's no-disenchant list")
    P.game("the wand is not flagged", function()
      A.NoDisenchant[WAND] = nil
      P.db().settings.dealMinProfit = 1 -- a new Min profit: the list's walk starts over
      DD.ResetCache(); IS.Invalidate(); A.History.Bump(); A.Data.Changed()
    end)
    P.open("crafts")
    P.open("de")
    P.wait(5)
    P.expect(dealRow(P, WAND), "unflagged, the same wand is listed")
    P.game("the flag is back", function() A.NoDisenchant[WAND] = true end)
  end,
}

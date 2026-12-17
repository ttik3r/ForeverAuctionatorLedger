-- Skinning and Nodes tooltip lines (FAL-545, FAL-590): hovering a mob you skinned shows what skinning a corpse gave, hovering
-- a herb node or an ore vein you gathered shows what a gather gave and its best items, each line has its own On / Shift /
-- Alt / Off under Settings > Prices and deals > Item tooltip lines > Mob and node tooltips, and a node you never gathered gets no lines. The node's name
-- is the target of the gather cast, so these gathers name their node. The lines price an item at Auctionator's price from
-- the last scan, before the AH cut, as the item's own tooltip does.
local SPELL_HERB, SPELL_ORE, SPELL_SKIN = 2366, 2575, 8613
local DREAMFOIL, SANSAM = 13463, 13464
local COPPER, TIN = 2770, 2771
local DUST, LEATHER = 10940, 2318
local BOAR, HERB_NODE, ORE_NODE = "Mottled Boar", "Dreamfoil", "Copper Vein"

-- What the client says while the player loots a corpse or a node: the zone, the loot window, the target, and for a gather the
-- cast with its target (the node's name).
local function lootClient(P)
  local win = { items = {} }
  P.game("the client reports the zone, the loot window and the target the player has", function()
    local real = { UnitExists = UnitExists, UnitIsDead = UnitIsDead, UnitName = UnitName, UnitGUID = UnitGUID }
    GetRealZoneText = function() return win.zone end
    GetSubZoneText = function() return "" end
    IsInInstance = function() return false end
    UnitLevel = function(unit) if unit == "target" and win.mob then return 40 end end
    UnitExists = function(unit) return (unit == "target" and win.mob ~= nil) or real.UnitExists(unit) end
    UnitIsDead = function(unit) if unit == "target" then return win.mob ~= nil end return real.UnitIsDead(unit) end
    UnitName = function(unit) if unit == "target" and win.mob then return win.mob end return real.UnitName(unit) end
    UnitGUID = function(unit) if unit == "target" and win.mob then return win.guid end return real.UnitGUID(unit) end
    GetNumLootItems = function() return #win.items end
    GetLootSlotType = function() return 1 end
    GetLootSourceInfo = function() return win.guid, 1 end
    GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
    GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
  end)
  -- w = { zone, items, after, id, n, mob = a corpse's name | node = a node's name, cast = a spell }
  return function(w)
    win.zone, win.mob, win.items = w.zone, w.mob, w.items
    win.guid = (w.node and "GameObject-0-0-0-0-" or "Creature-0-0-0-0-") .. w.id .. "-" .. w.n
    if w.cast then
      if w.node then P.event("UNIT_SPELLCAST_SENT", "player", w.node, "cast-guid", w.cast) end
      P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", w.cast)
    end
    P.event("LOOT_READY")
    for i = 1, #w.items do P.event("LOOT_SLOT_CLEARED", i) end
    P.event("LOOT_CLOSED")
    P.wait(w.after or 1)
  end
end

-- What the mouse points at, and the game filling the tooltip. A unit's tooltip runs the unit post call; a world object's runs
-- the object post call once its title is set, and RefreshData sets it again, as the client does when a key is pressed or a
-- build finishes (the toolkit mock dispatches no post calls and has no RefreshData).
local over = { unit = nil, node = nil, player = false }
local posts = {}
local ENUM = { Item = 0, Unit = 2, Object = 3 }
local function setNode(P, self)
  P.PG.fire(self, "OnTooltipCleared")
  self:SetOwner(UIParent, "ANCHOR_CURSOR")
  self:SetText(over.node)
  self:Show()
  if posts[ENUM.Object] then posts[ENUM.Object](self, {}) end
end
local function pointAt(P, kind, name, opts)
  opts = opts or {}
  P.press(opts.shift and "hold Shift" or "release Shift", P.PG.setMods, opts.shift and true or false, false, false)
  P.game("the game shows the tooltip of what is under the mouse", function()
    local tip = GameTooltip
    if not posts[ENUM.Unit] then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(k, fn) posts[k] = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = ENUM }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
      tip.IsForbidden = function() return false end
      tip.GetItem = function() end
      local realName, setUnit = UnitName, tip.SetUnit
      UnitName = function(unit) if unit == "mouseover" then return over.unit end return realName(unit) end
      UnitIsPlayer = function(unit) return unit == "player" or (unit == "mouseover" and over.player) end
      tip.SetUnit = function(self, unit)
        P.PG.fire(self, "OnTooltipCleared")
        setUnit(self, unit)
        if posts[ENUM.Unit] then posts[ENUM.Unit](self, {}) end
        self:Show()
      end
      tip.RefreshData = function(self) if over.node then setNode(P, self) end end
    end
    over.unit, over.node, over.player = nil, nil, opts.player or false
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    if kind == "unit" then
      over.unit = name
      tip:SetUnit("mouseover")
    else
      over.node = name
      setNode(P, tip)
    end
  end)
end

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end
local function rowWith(P, text)
  for _, r in ipairs(rows(P)) do if r:find(text, 1, true) then return r end end
end

-- The row of an item's drop (its name and how often it came): a node's title can be the item's name too.
local function itemRow(P, id)
  local name = C_Item.GetItemNameByID(id)
  for _, r in ipairs(rows(P)) do if r:find(name, 1, true) and r:find("%", 1, true) then return r end end
end

return {
  name = "fal-545-gather-tooltips",
  title = "A player hovers a mob they skinned, a herb node and an ore vein they gathered and reads what each gave, sets lines to wait for Shift, and turns one off",
  covers = { "fal-545-skinning-herbs-mining-tooltips", "fal-0.1.6-settings-odd-row", "fal-node-plain-value" },
  features = { "What gets counted" },
  boot = { pro = false, data = "empty" },
  run = function(P)
    local A = P.A
    local U = A.Util
    P.step("first login: the player skips the setup")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    local loot = lootClient(P)
    local function money(c) return P.Ids.plain(U.CoinsShort(U.Round(c))) end

    P.step("the player kills three boars, skins two, gathers three herb nodes and mines two ore veins")
    for n = 1, 3 do loot { zone = "Elwynn Forest", mob = BOAR, id = 3098, n = n, items = { { DUST, 1 } }, after = 3 } end
    for n = 1, 2 do loot { zone = "Elwynn Forest", mob = BOAR, id = 3098, n = n, cast = SPELL_SKIN, items = { { LEATHER, n } }, after = 40 } end
    local herbs = { { { DREAMFOIL, 2 } }, { { DREAMFOIL, 1 } }, { { DREAMFOIL, 1 }, { SANSAM, 1 } } }
    for n, items in ipairs(herbs) do loot { zone = "Felwood", node = HERB_NODE, id = 2040, n = n, cast = SPELL_HERB, items = items, after = 40 } end
    local ores = { { { COPPER, 2 }, { TIN, 1 } }, { { COPPER, 1 } } }
    for n, items in ipairs(ores) do loot { zone = "Elwynn Forest", node = ORE_NODE, id = 1731, n = n, cast = SPELL_ORE, items = items, after = 40 } end

    P.step("Auctionator's last scan prices the copper ore at 2s 45c and the tin ore at 1s")
    P.game("the scan prices are in Auctionator", function()
      local api = Auctionator.API.v1
      local scan, price = { [COPPER] = 245, [TIN] = 100 }, api.GetAuctionPriceByItemID
      api.GetAuctionPriceByItemID = function(caller, id) return scan[id] or price(caller, id) end
      A.History.Bump()
      A.Data.Changed()
    end)

    P.step("the herb node's records carry its name, from the gather cast's target")
    local named = 0
    for _, r in ipairs(A.DB.Get().loot) do
      if r.source == "node" and r.gather == "herb" and r.sourceName == HERB_NODE then named = named + 1 end
    end
    if not P.expect(named == 4, "four herb records name the node", named) then return end

    P.step("hovering the boar shows Per kill and the Skinning line a frame later, with no key held")
    pointAt(P, "unit", BOAR)
    P.wait(0.2)
    local mob = A.Farming.OwnMob(A.DB.Get(), BOAR, time())
    if not P.expect(mob and mob.kills == 3 and mob.skinned == 2, "the boar has three kills, two skinned", mob and (mob.kills .. " kills")) then return end
    P.expect(rowWith(P, "Per kill"), "a Per kill row", P.tooltip())
    local skin = rowWith(P, "Skinning")
    P.expect(skin and skin:find("(2 skinned)", 1, true) and skin:find(money(mob.skins[LEATHER].value / 2), 1, true),
      "a Skinning row with the value of a skinned corpse and the corpses skinned", skin or P.tooltip())
    local leather = itemRow(P, LEATHER)
    P.expect(leather and leather:find("100%", 1, true), "the leather came from both skinned corpses", leather or P.tooltip())

    P.step("hovering the herb node shows Per gather and its best items, and none of the mob lines")
    pointAt(P, "node", HERB_NODE)
    P.wait(0.2)
    local node = A.Farming.OwnNode(A.DB.Get(), HERB_NODE, time())
    if not P.expect(node and node.gathers == 3 and node.kind == "herb", "the herb node has three gathers", node and (node.gathers .. " gathers")) then return end
    local per = rowWith(P, "Per gather")
    P.expect(per and per:find(money(node.perGather), 1, true) and per:find("(3 gathers)", 1, true),
      "a Per gather row with the average and the gathers", per or P.tooltip())
    local dreamfoil = itemRow(P, DREAMFOIL)
    P.expect(dreamfoil and dreamfoil:find("100%", 1, true) and dreamfoil:find(money(node.items[DREAMFOIL].value / 3), 1, true),
      "the dreamfoil came on every gather, its share of a gather right", dreamfoil or P.tooltip())
    local sansam = itemRow(P, SANSAM)
    P.expect(sansam and sansam:find("33%", 1, true), "the sansam came on 1 gather of 3", sansam or P.tooltip())
    P.expect(not rowWith(P, "Per kill") and not rowWith(P, "Skinning"), "no mob line on a node", P.tooltip())

    P.step("hovering the ore vein shows its own gathers, not the herb node's")
    pointAt(P, "node", ORE_NODE)
    P.wait(0.2)
    local vein = A.Farming.OwnNode(A.DB.Get(), ORE_NODE, time())
    if not P.expect(vein and vein.gathers == 2 and vein.kind == "ore", "the vein has two gathers", vein and (vein.gathers .. " gathers")) then return end
    per = rowWith(P, "Per gather")
    P.expect(per and per:find(money(vein.perGather), 1, true) and per:find("(2 gathers)", 1, true), "a Per gather row for the vein", per or P.tooltip())
    P.expect(per and per:find(money((3 * 245 + 100) / 2), 1, true), "the gather is worth the scan prices, not after the cut", per or P.tooltip())
    local copper = itemRow(P, COPPER)
    P.expect(copper and copper:find(money(3 * 245 / 2), 1, true), "the copper ore is its best item, at the scan price", copper or P.tooltip())
    P.expect(not itemRow(P, DREAMFOIL), "the herb is not on the vein", P.tooltip())

    P.step("a node never gathered has no Ledger lines")
    pointAt(P, "node", "Briarthorn")
    P.wait(0.2)
    P.expect(not rowWith(P, "Ledger"), "no Ledger block on a node never gathered", P.tooltip())

    P.step("the Tooltip Editor has a row for each of the two lines, all On")
    P.game("the mouse leaves the node", function() GameTooltip:Hide() end)
    local TE = P.tipEditor()
    if not TE then return end
    P.tipSample("node")
    for _, key in ipairs({ "mobSkin", "node" }) do
      P.expect(TE.Rows()[key] and TE.Rows()[key].modes, "a row with its buttons for " .. key)
      P.eq(A.Tooltip.Config().lines[key], "always", key .. " is On to begin with")
    end

    P.step("Nodes set to Shift: the herb node and the ore vein both wait for the key")
    P.tipLine("node", "shift")
    P.eq(A.Tooltip.Config().lines.node, "shift", "its Shift button moves Nodes to Shift")
    P.press("close the Tooltip Editor", TE.Close)
    pointAt(P, "node", HERB_NODE)
    P.expect(not rowWith(P, "Per gather"), "the herb node waits for Shift", P.tooltip())
    P.expect(rowWith(P, "Hold Shift for more"), "the hint names Shift", P.tooltip())
    pointAt(P, "node", HERB_NODE, { shift = true })
    P.expect(rowWith(P, "Per gather"), "Shift shows the herb node's line", P.tooltip())
    pointAt(P, "node", ORE_NODE)
    P.expect(not rowWith(P, "Per gather"), "the ore vein waits for Shift too", P.tooltip())
    pointAt(P, "node", ORE_NODE, { shift = true })
    P.expect(rowWith(P, "Per gather"), "Shift shows the ore vein's line", P.tooltip())

    P.step("Nodes Off takes both nodes' lines away, Skinning stays")
    P.game("the mouse leaves the node", function() GameTooltip:Hide() end)
    P.tipLine("node", "off")
    P.press("close the Tooltip Editor", A.UI.TooltipEditor.Close)
    P.eq(A.Tooltip.Config().lines.node, "off", "Nodes goes Off")
    pointAt(P, "node", ORE_NODE, { shift = true })
    P.expect(not rowWith(P, "Ledger"), "the ore vein has no Ledger block", P.tooltip())
    pointAt(P, "node", HERB_NODE, { shift = true })
    P.expect(not rowWith(P, "Ledger"), "the herb node has no Ledger block", P.tooltip())
    pointAt(P, "unit", BOAR, { shift = true })
    P.expect(rowWith(P, "Skinning"), "the boar still shows Skinning", P.tooltip())
  end,
}

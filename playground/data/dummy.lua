-- Synthetic data only: ~45 classic-style items, 90 days of random-walk price history,
-- a mock Auctionator and a generated AHLEDGER_DB. Deterministic per seed.
local PG = PG
local D = {}
PG.data = D

-- id, name, quality, base price (copper), sold-by-us flag
local ITEMS = {
  { 2589, "Linen Cloth", 1, 55, 1 }, { 2592, "Wool Cloth", 1, 140, 1 }, { 4306, "Silk Cloth", 1, 520, 1 },
  { 4338, "Mageweave Cloth", 1, 980, 1 }, { 14047, "Runecloth", 1, 1650, 1 },
  { 2447, "Peacebloom", 1, 90, 1 }, { 765, "Silverleaf", 1, 110, 1 }, { 2449, "Earthroot", 1, 160, 1 },
  { 785, "Mageroyal", 1, 240, 1 }, { 2450, "Briarthorn", 1, 330, 1 }, { 2453, "Bruiseweed", 1, 410, 1 },
  { 3355, "Wild Steelbloom", 1, 700, 0 }, { 3356, "Kingsblood", 1, 880, 1 }, { 3357, "Liferoot", 1, 1100, 0 },
  { 3818, "Fadeleaf", 1, 1500, 0 }, { 3821, "Goldthorn", 1, 1300, 1 }, { 3358, "Khadgar's Whisker", 1, 1450, 0 },
  { 2452, "Swiftthistle", 1, 380, 1 }, { 3820, "Stranglekelp", 1, 450, 0 }, { 8838, "Sungrass", 1, 2200, 1 },
  { 8846, "Gromsblood", 1, 2900, 0 }, { 13463, "Dreamfoil", 1, 6400, 1 }, { 13465, "Mountain Silversage", 1, 7100, 0 },
  { 2770, "Copper Ore", 1, 70, 0 }, { 2771, "Tin Ore", 1, 180, 0 }, { 2772, "Iron Ore", 1, 650, 1 },
  { 3858, "Mithril Ore", 1, 1900, 1 }, { 10620, "Thorium Ore", 1, 3300, 1 }, { 2840, "Copper Bar", 1, 150, 0 },
  { 2841, "Bronze Bar", 1, 420, 1 }, { 3575, "Iron Bar", 1, 1100, 1 }, { 3859, "Steel Bar", 1, 2100, 0 },
  { 3860, "Mithril Bar", 1, 2700, 1 }, { 12359, "Thorium Bar", 1, 4600, 1 },
  { 2318, "Light Leather", 1, 90, 0 }, { 2319, "Medium Leather", 1, 320, 1 }, { 4304, "Thick Leather", 1, 880, 1 },
  { 8170, "Rugged Leather", 1, 1700, 1 }, { 2934, "Ruined Leather Scraps", 0, 25, 0 },
  { 858, "Lesser Healing Potion", 1, 700, 0 }, { 929, "Healing Potion", 1, 1900, 1 }, { 1710, "Greater Healing Potion", 1, 3800, 1 },
  { 3928, "Superior Healing Potion", 1, 7500, 1 }, { 13446, "Major Healing Potion", 1, 22000, 1 },
  { 13452, "Elixir of the Mongoose", 2, 85000, 1 },
}
local GEAR = {   -- Auctionator db keys without an item id price API
  { "gr:6731:11", 6731, "Ironforge Breastplate", 3, 180000 },
  { "gr:12640:5", 12640, "Lionheart Helm", 4, 4200000 },
  { "g:14551:61", 14551, "Edgemaster's Handguards", 3, 520000 },
  { "gr:12784:7", 12784, "Arcanite Reaper", 4, 9800000 },
}
-- Disenchanting (AHL-64): item level and class of the gear above (GetItemInfo returns them), plus
-- disenchant materials and a cheap green weapon, priced after the rest so the other walks are unchanged.
local GEAR_INFO = { [6731] = { 20, 4 }, [12640] = { 63, 4 }, [14551] = { 61, 4 }, [12784] = { 63, 2 } }
local DE_EXTRA = { -- key, id, name, quality, base, gear item level, class
  { "10940", 10940, "Strange Dust", 1, 120 }, { "10998", 10998, "Lesser Astral Essence", 2, 2400 },
  { "10978", 10978, "Small Glimmering Shard", 2, 700 }, { "14344", 14344, "Large Brilliant Shard", 3, 60000 },
  { "20725", 20725, "Nexus Crystal", 4, 900000 }, { "15210", 15210, "Raider Shortsword", 2, 900, 21, 2 },
}
-- ## More catalog (every tab needs real content): materials, crafted goods, consumables, enchanting materials, DE gear.
-- Walked after DE_EXTRA so the history of the items above does not change. id, name, quality, base price (copper),
-- sold-by-us flag (the extra generator in world.lua posts these), vendor sell price (nil = no vendor buys it), class.
local X_ITEMS = {
  { 2996, "Bolt of Linen Cloth", 1, 95, 0, 30 }, { 2997, "Bolt of Woolen Cloth", 1, 420, 1, 100 }, { 4305, "Bolt of Silk Cloth", 1, 1450, 1, 300 },
  { 4339, "Bolt of Mageweave", 1, 2400, 1, 500 }, { 14048, "Bolt of Runecloth", 1, 3900, 1, 600 }, { 14341, "Rune Thread", 1, 2000, 0, 500 },
  { 4291, "Silken Thread", 1, 160, 0, 40 }, { 14256, "Felcloth", 1, 27000, 1, nil }, { 14342, "Mooncloth", 2, 165000, 1, nil },
  { 14046, "Runecloth Bag", 2, 46000, 1, 6000 }, { 4041, "Mageweave Bag", 2, 9500, 1, 2000 },
  { 13466, "Plaguebloom", 1, 9000, 1, nil }, { 13464, "Golden Sansam", 1, 6500, 1, nil }, { 8845, "Ghost Mushroom", 1, 4500, 0, nil },
  { 8836, "Arthas' Tears", 1, 2800, 1, nil }, { 8839, "Blindweed", 1, 2400, 0, nil }, { 8831, "Purple Lotus", 1, 3600, 1, nil },
  { 4625, "Firebloom", 1, 3200, 0, nil }, { 13467, "Icecap", 1, 11000, 1, nil }, { 13468, "Black Lotus", 1, 1500000, 1, nil },
  { 3369, "Grave Moss", 1, 2500, 0, nil }, { 8153, "Wildvine", 1, 4000, 0, nil },
  { 3857, "Coal", 1, 600, 0, 250 }, { 7911, "Truesilver Ore", 1, 8000, 1, 700 }, { 6037, "Truesilver Bar", 1, 11500, 1, 1500 },
  { 12363, "Arcane Crystal", 2, 150000, 1, nil }, { 12360, "Arcanite Bar", 2, 390000, 1, nil }, { 11370, "Dark Iron Ore", 1, 38000, 0, nil },
  { 3577, "Gold Bar", 1, 2500, 1, 200 }, { 2838, "Heavy Stone", 1, 26, 0, 45 }, { 2836, "Coarse Stone", 1, 10, 0, 20 },
  { 7912, "Solid Stone", 1, 120, 0, 160 }, { 12365, "Dense Stone", 1, 2000, 0, 1000 },
  { 1206, "Moss Agate", 2, 1100, 0, 450 }, { 818, "Tigerseye", 2, 800, 0, 500 }, { 1529, "Jade", 2, 9000, 1, 1200 },
  { 3864, "Citrine", 2, 38000, 1, 1500 }, { 7909, "Aquamarine", 2, 33000, 1, 1800 }, { 7910, "Star Ruby", 2, 46000, 1, 1500 },
  { 7971, "Black Pearl", 2, 6500, 1, 4000 },
  { 4234, "Heavy Leather", 1, 480, 1, 120 }, { 8154, "Scorpid Scale", 1, 2200, 0, 400 }, { 15417, "Devilsaur Leather", 1, 120000, 1, nil },
  { 17012, "Core Leather", 1, 98000, 1, nil }, { 15416, "Black Dragonscale", 1, 52000, 1, nil }, { 15564, "Rugged Armor Kit", 1, 12500, 1, 800 },
  { 12208, "Tender Wolf Meat", 1, 600, 0, 80 }, { 18045, "Tender Wolf Steak", 1, 2500, 1, nil }, { 13928, "Grilled Squid", 1, 4500, 1, nil },
  { 21151, "Rumsey Rum Black Label", 1, 5500, 1, nil },
  { 13444, "Major Mana Potion", 1, 18000, 1, nil }, { 13443, "Superior Mana Potion", 1, 6500, 1, nil }, { 6149, "Greater Mana Potion", 1, 3200, 1, nil },
  { 13442, "Mighty Rage Potion", 1, 24000, 1, nil }, { 5634, "Free Action Potion", 1, 11000, 1, nil },
  { 13457, "Greater Fire Protection Potion", 1, 52000, 1, nil }, { 13458, "Greater Nature Protection Potion", 1, 38000, 1, nil },
  { 13459, "Greater Shadow Protection Potion", 1, 41000, 1, nil },
  { 9206, "Elixir of Giants", 1, 9000, 1, nil }, { 13454, "Greater Arcane Elixir", 1, 35000, 1, nil }, { 13453, "Elixir of Brute Force", 1, 22000, 1, nil },
  { 13445, "Elixir of Superior Defense", 1, 14000, 1, nil }, { 3825, "Elixir of Fortitude", 1, 2800, 1, nil }, { 9187, "Elixir of Greater Agility", 1, 4200, 1, nil },
  { 13510, "Flask of the Titans", 1, 600000, 1, nil }, { 13511, "Flask of Distilled Wisdom", 1, 480000, 1, nil }, { 13512, "Flask of Supreme Power", 1, 520000, 1, nil },
  { 20079, "Spirit of Zanza", 1, 30000, 1, nil }, { 12451, "Juju Power", 1, 24000, 1, nil },
  { 3371, "Leaded Vial", 1, 60, 0, 4 }, { 3372, "Crystal Vial", 1, 150, 0, 20 }, { 18256, "Imbued Vial", 1, 2000, 0, 500 },
  { 7068, "Elemental Fire", 1, 9000, 0, nil }, { 7077, "Heart of Fire", 1, 28000, 0, nil }, { 7081, "Breath of Wind", 1, 22000, 0, nil },
  { 7075, "Core of Earth", 1, 25000, 0, nil }, { 8150, "Deeprock Salt", 1, 3200, 0, 100 },
  -- enchanting materials (the DE yield tables in Ledger/DEDeals.lua read these ids)
  { 10938, "Lesser Magic Essence", 1, 650, 0, nil }, { 10939, "Greater Magic Essence", 1, 1900, 0, nil }, { 11082, "Greater Astral Essence", 2, 4200, 0, nil },
  { 11083, "Soul Dust", 1, 1500, 0, nil }, { 11084, "Large Glimmering Shard", 2, 2200, 0, nil }, { 11134, "Lesser Mystic Essence", 2, 2800, 0, nil },
  { 11135, "Greater Mystic Essence", 2, 7500, 0, nil }, { 11137, "Vision Dust", 1, 3800, 0, nil }, { 11138, "Small Glowing Shard", 2, 900, 0, nil },
  { 11139, "Large Glowing Shard", 2, 3200, 0, nil }, { 11174, "Lesser Nether Essence", 2, 5200, 0, nil }, { 11175, "Greater Nether Essence", 2, 11000, 0, nil },
  { 11176, "Dream Dust", 1, 2600, 0, nil }, { 11177, "Small Radiant Shard", 2, 5500, 0, nil }, { 11178, "Large Radiant Shard", 3, 38000, 0, nil },
  { 14343, "Small Brilliant Shard", 3, 22000, 0, nil }, { 16202, "Lesser Eternal Essence", 2, 22000, 0, nil }, { 16203, "Greater Eternal Essence", 2, 38000, 0, nil },
  { 16204, "Illusion Dust", 1, 14000, 0, nil },
  { 4365, "Coarse Dynamite", 1, 160, 1, 120 }, { 4390, "Iron Grenade", 1, 520, 1, 380 }, { 10507, "Solid Dynamite", 1, 1100, 1, 700 },
  { 4359, "Handful of Copper Bolts", 1, 40, 0, nil }, -- the cheapest fill of a Parts crate: a long name with its count
}
-- Gear for the Disenchant and Vendor tabs: key, id, name, quality, base, item level, class (4 armor, 2 weapon), vendor price.
-- Some sit under the disenchant value (profit), some far above it, a few within a margin of the vendor price.
local X_GEAR = {
  { "gr:15215:21", 15215, "Veteran Boots of the Monkey", 2, 1300, 24, 4, 700 }, { "gr:15234:8", 15234, "Brigand Gloves of the Owl", 2, 2600, 26, 4, 1000 },
  { "gr:15401:9", 15401, "Barbaric Belt of the Bear", 2, 1900, 28, 4, 900 }, { "gr:15422:12", 15422, "Sentinel Cloak of the Eagle", 2, 2600, 30, 4, 1400 },
  { "gr:15503:3", 15503, "Pathfinder Hat of Intellect", 2, 6900, 34, 4, 3500 }, { "gr:15547:15", 15547, "Rageclaw Gauntlets of the Boar", 2, 4700, 36, 4, 2600 },
  { "gr:15610:4", 15610, "Insignia Bracers of the Tiger", 2, 5800, 38, 4, 3000 }, { "gr:15690:6", 15690, "Defender Chestguard of the Bear", 2, 14000, 41, 4, 6500 },
  { "gr:15722:2", 15722, "Mercurial Pants of Stamina", 2, 22000, 45, 4, 9000 }, { "gr:15811:10", 15811, "Imperial Plate Boots of Power", 2, 52000, 52, 4, 23000 },
  { "gr:15877:5", 15877, "Warbringer Shoulders of the Whale", 2, 19000, 56, 4, 8000 }, { "gr:15945:7", 15945, "Stormcaller Robe of Wisdom", 2, 31000, 58, 4, 11000 },
  { "gr:16012:3", 16012, "Devout Cowl of the Falcon", 2, 24000, 60, 4, 10500 },
  { "gr:15291:16", 15291, "Skullsplitter Axe of the Wolf", 2, 3000, 33, 2, 1400 }, { "gr:15380:11", 15380, "Deadly Dirk of the Tiger", 2, 8200, 40, 2, 3300 },
  { "gr:15466:9", 15466, "Foreman's Mace of the Monkey", 2, 1500, 27, 2, 1300 }, { "gr:15650:5", 15650, "Legionnaire's Sword of Agility", 2, 20000, 47, 2, 8500 },
  { "gr:15760:6", 15760, "Warlord's Halberd", 3, 98000, 54, 2, 34000 }, { "gr:15825:4", 15825, "Blackforge Cleaver", 3, 180000, 58, 2, 56000 },
  { "gr:15905:1", 15905, "Runed Staff of the Owl", 3, 70000, 55, 2, 22000 },
  { "gr:15118:19", 15118, "Gnarled Branch", 2, 320, 12, 2, 330 }, { "gr:15127:20", 15127, "Rawhide Tunic", 2, 480, 14, 4, 450 },
  { "gr:15150:2", 15150, "Padded Gloves of Fortitude", 2, 640, 17, 4, 600 },
}

local byId = {}
for _, it in ipairs(ITEMS) do byId[it[1]] = { id = it[1], name = it[2], quality = it[3], base = it[4], sold = it[5] == 1 } end
for _, g in ipairs(GEAR) do byId[g[2]] = byId[g[2]] or { id = g[2], name = g[3], quality = g[4], base = g[5], gear = true } end
for id, gi in pairs(GEAR_INFO) do byId[id].ilvl, byId[id].classID = gi[1], gi[2] end
for _, e in ipairs(DE_EXTRA) do byId[e[2]] = { id = e[2], name = e[3], quality = e[4], base = e[5], gear = e[6] ~= nil, ilvl = e[6], classID = e[7] } end
local function classOf(name) -- consumables 0, trade goods 7, gems 3 (gear has its own)
  if name:find("Potion") or name:find("Elixir") or name:find("Flask") or name:find("Spirit of") or name:find("Juju") then return 0 end
  if name:find("Steak") or name:find("Squid") or name:find("Rum") then return 0 end
  if name:find("Bag$") then return 1 end
  if name:find("Moss Agate") or name:find("Tigerseye") or name:find("^Jade") or name:find("Citrine") or name:find("Aquamarine")
    or name:find("Star Ruby") or name:find("Black Pearl") then return 3 end
  if name:find("Armor Kit") or name:find("Dynamite") or name:find("Grenade") then return 7 end
  return 7
end
for _, it in ipairs(ITEMS) do byId[it[1]].classID = classOf(it[2]) end
-- Vendor sell prices of the first catalog (copper); the extras carry their own. nil: no vendor buys it.
local VENDOR_OLD = { [2589] = 13, [2592] = 41, [4306] = 100, [4338] = 150, [14047] = 250, [2447] = 35, [765] = 40, [2449] = 55,
  [785] = 80, [2450] = 105, [2453] = 130, [2770] = 25, [2771] = 90, [2772] = 200, [3858] = 700, [10620] = 1500, [2840] = 50,
  [2841] = 200, [3575] = 450, [3859] = 800, [3860] = 1700, [12359] = 2800, [2318] = 26, [2319] = 78, [4304] = 210, [8170] = 500,
  [2934] = 12, [858] = 100, [929] = 300, [1710] = 700, [3928] = 1500, [13446] = 2500,
  [6731] = 6200, [12640] = 52000, [14551] = 21000, [12784] = 180000, [15210] = 1150 }
for id, v in pairs(VENDOR_OLD) do byId[id].vendor = v end
for _, it in ipairs(X_ITEMS) do
  assert(not byId[it[1]], "duplicate item id " .. it[1])
  byId[it[1]] = { id = it[1], name = it[2], quality = it[3], base = it[4], sold = it[5] == 1, vendor = it[6], classID = classOf(it[2]) }
end
for _, g in ipairs(X_GEAR) do
  assert(not byId[g[2]], "duplicate gear id " .. g[2])
  byId[g[2]] = { id = g[2], name = g[3], quality = g[4], base = g[5], gear = true, ilvl = g[6], classID = g[7], vendor = g[8], key = g[1] }
end
for _, g in ipairs(GEAR) do byId[g[2]].key = g[1] end
-- One gear item listed at several item levels and random suffixes: two suffixes at item level 14, and one at 18.
byId[15127].variants = { { ilvl = 14, suffix = 7 }, { ilvl = 14, suffix = 3 }, { ilvl = 18, suffix = 7 } }
-- Item subclass (GetItemInfo's 13th value, GetItemInfoInstant's 7th): trade goods by kind (5 cloth, 6 leather, 7 metal and
-- stone, 8 cooking, 9 herb, 10 elemental, 12 enchanting, 1 parts, 2 explosives), consumables by kind (1 potion, 2 elixir,
-- 3 flask, 5 food and drink), armor by what it is made of (1 cloth, 2 leather, 3 mail, 4 plate); everything else 0.
local function subClassOf(name, classID)
  if classID == 0 then
    if name:find("Potion") then return 1 end
    if name:find("Flask") then return 3 end
    if name:find("Elixir") then return 2 end
    if name:find("Steak") or name:find("Squid") or name:find("Rum") then return 5 end
  elseif classID == 4 then
    if name:find("[Pp]late") then return 4 end
    if name:find("Chestguard") or name:find("Gauntlets") or name:find("Shoulders") then return 3 end
    if name:find("Tunic") or name:find("Boots") or name:find("Bracers") or name:find("Belt") then return 2 end
    if name:find("Robe") or name:find("Cowl") or name:find("Hat") or name:find("Pants") or name:find("Gloves") then return 1 end
  elseif classID == 7 then
    if name:find("Dynamite") or name:find("Grenade") then return 2 end
    if name:find("Vial") or name:find("Salt") then return 1 end
    if name:find("Elemental") or name:find("Heart of Fire") or name:find("Breath of Wind") or name:find("Core of Earth") then return 10 end
    if name:find("Dust") or name:find("Essence") or name:find("Shard") or name:find("Nexus Crystal") then return 12 end
    if name:find("Leather") or name:find("Scale") or name:find("Dragonscale") or name:find("Armor Kit") then return 6 end
    if name:find("Meat") then return 8 end
    if name:find("[Cc]loth") or name:find("Thread") then return 5 end
    if name:find("Ore$") or name:find("Bar$") or name:find("Stone$") or name:find("Coal") or name:find("Arcane Crystal") then return 7 end
    return 9 -- what is left of the trade goods are the herbs
  end
  return 0
end
-- Gear needs a level to use it: 4 under its item level (at least 1).
for _, it in pairs(byId) do
  it.subClassID = subClassOf(it.name, it.classID)
  if it.ilvl then it.minLevel = math.max(1, it.ilvl - 4) end
end
D.DIPS = { -- item id -> today's price / its usual price
  [4306] = 0.78, [4338] = 0.8, [2447] = 0.72, [785] = 0.8, [3356] = 0.76, [929] = 0.78, [2997] = 0.76,
  [14048] = 0.8, [4305] = 0.77, [8836] = 0.74, [13466] = 0.82, [13464] = 0.8, [13446] = 0.84, [3928] = 0.8, [12359] = 0.82,
}
-- Items the Tooltip Editor's fixed samples name by id (UI/TooltipEditor.lua TE.FIXED): a soulbound boss drop, a BoE green
-- and a vendor recipe.
byId[5191] = { id = 5191, name = "Cruel Barb", quality = 3, ilvl = 24, minLevel = 19, classID = 2, subClassID = 7, vendor = 2800 }
byId[3202] = { id = 3202, name = "Forest Leather Bracers", quality = 2, ilvl = 14, minLevel = 10, classID = 4, subClassID = 2, vendor = 120 }
byId[2697] = { id = 2697, name = "Recipe: Goretusk Liver Pie", quality = 1, ilvl = 1, classID = 9, subClassID = 0, vendor = 25 }
function PG.itemInfo(id) return byId[id] end
local function linkOf(it, suffix) -- suffix: the random suffix id (the sixth field after the item id)
  local c = ITEM_QUALITY_COLORS[it.quality].hex
  local fields = (suffix and suffix ~= 0) and "::::::" .. suffix .. ":::" or "::::::::"
  return c .. "|Hitem:" .. it.id .. fields .. "|h[" .. it.name .. "]|h|r"
end

-- ## deterministic RNG (Park-Miller; exact in doubles and integers)
local function newRng(seed)
  local s = math.floor(seed) % 2147483646 + 1
  return function() s = (s * 16807) % 2147483647; return s / 2147483647 end
end
D.newRng = newRng

-- ## mock client item API
C_Item = {
  GetItemNameByID = function(id) local i = byId[id]; return i and i.name end,
  GetItemQualityByID = function(id) local i = byId[id]; return i and i.quality end,
  GetItemInfo = function(id)
    if type(id) == "string" then id = tonumber(id:match("item:(%d+)")) end
    local i = byId[id]; if not i then return nil end
    return i.name, linkOf(i), i.quality, i.ilvl, i.minLevel, nil, nil, nil, nil, nil, i.vendor, i.classID, i.subClassID
  end,
  -- Real client: itemID, type, subtype, equip slot, icon, classID, subClassID of an id, link or name (works before the item is cached).
  GetItemInfoInstant = function(x)
    local id = C_Item.GetItemIDForItemInfo(x)
    local i = id and byId[id]
    if not i then return nil end
    return i.id, nil, nil, nil, 130000 + (i.id * 37) % 9000, i.classID, i.subClassID
  end,
  GetItemClassInfo = function(c)
    return ({ [0] = "Consumable", "Container", "Weapon", "Gem", "Armor", "Reagent", "Projectile", "Trade Goods", "Item Enhancement",
      "Recipe", "Money", "Quiver", "Quest", "Key", "Permanent", "Miscellaneous", "Glyph" })[c]
  end,
  GetItemSubClassInfo = function(c, s)
    local t = ({ [0] = { [1] = "Potion", [2] = "Elixir", [3] = "Flask", [4] = "Scroll", [5] = "Food & Drink" },
      [7] = { [1] = "Parts", [2] = "Explosives", [5] = "Cloth", [6] = "Leather", [7] = "Metal & Stone", [8] = "Cooking", [9] = "Herb",
        [10] = "Elemental", [12] = "Enchanting" } })[c]
    return t and t[s]
  end,
  -- Real client: file data id of the item's icon (accepts id, link or name); nil for unknown items.
  GetItemIconByID = function(x)
    if type(x) == "string" then
      local id = tonumber(x:match("item:(%d+)"))
      if not id then for _, it in pairs(byId) do if it.name == x then id = it.id end end end
      x = id
    end
    local i = type(x) == "number" and byId[x]
    if not i then return nil end
    local fid = 130000 + (i.id * 37) % 9000
    PG.iconFile[fid] = PG.iconNames[i.id]
    return fid
  end,
  GetItemCount = function(id) return (id * 7) % 41 end,
  GetItemIDForItemInfo = function(x)
    if type(x) == "number" then return x end
    if type(x) == "string" then
      local id = tonumber(x:match("item:(%d+)")); if id then return id end
      for _, it in pairs(byId) do if it.name == x then return it.id end end
    end
  end,
  RequestLoadItemDataByID = function() end,
  -- item locations without the Auction House client (the stub AH's sell frames): { itemID } tables; one that names a
  -- bag slot (GetBagAndSlot) has that slot's own link, as a random-suffix copy does in game
  GetItemID = function(loc) return type(loc) == "table" and loc.itemID or nil end,
  GetItemLink = function(loc)
    if type(loc) == "table" and loc.GetBagAndSlot and C_Container then
      local info = C_Container.GetContainerItemInfo(loc:GetBagAndSlot())
      if info and info.hyperlink then return info.hyperlink end
    end
    local i = type(loc) == "table" and byId[loc.itemID]
    return i and linkOf(i) or nil
  end,
}

-- ## mock Auction House search/buy API (Sniper): listings per item, some far below the item's base price.
-- itemOf(id) -> { base = copper, gear = bool, link = optional item link } or nil.
function D.installAH(itemOf)
  local AH = C_AuctionHouse
  local FRACS = { 0.42, 0.58, 0.66, 0.95, 1.05, 1.2 }
  -- The listings of an item: gear is listed per variant (item level and random suffix), `it.variants` = { { ilvl, suffix }, ... }
  -- (one variant at the item's own level and no suffix when absent). A key picks its own variant's listings only; a key
  -- without an item level (a bare item id) takes them all. Each listing carries the ilvl and suffix it was listed at.
  local function variantsOf(it) return it.variants or { { ilvl = it.ilvl or 0, suffix = 0 } } end
  local function listings(id, key)
    local it = itemOf(id)
    local out = {}
    if not it then return out end
    local vs = it.gear and variantsOf(it) or { { ilvl = 0, suffix = 0 } }
    for v, var in ipairs(vs) do
      local all = not (key and (key.itemLevel or 0) ~= 0)
      if all or ((key.itemLevel or 0) == var.ilvl and (key.itemSuffix or 0) == var.suffix) then
        for i, fr in ipairs(FRACS) do
          local j = (v - 1) * #FRACS + i
          local unit = math.max(1, math.floor(it.base * fr * (1 + ((id * j) % 7 - 3) / 100) * (1 + 0.1 * (v - 1)))) -- later variants cost more
          local qty = it.gear and 1 or (3 + (id * j) % 18)
          out[#out + 1] = { auctionID = id * 100 + j, quantity = qty, unitPrice = unit, buyoutAmount = unit * qty,
            itemLink = it.link or linkOf(it, var.suffix), ilvl = var.ilvl, suffix = var.suffix,
            itemKey = it.gear and AH.MakeItemKey(id, var.ilvl, var.suffix) or nil }
        end
      end
    end
    return out
  end
  local function later(sec, event, ...) local a = { ... }; C_Timer.After(sec, function() PG.fireEvent(event, unpack(a)) end) end
  AH.MakeItemKey = function(id, ilvl, suffix, species)
    return { itemID = id, itemLevel = ilvl or 0, itemSuffix = suffix or 0, battlePetSpeciesID = species or 0 }
  end
  AH.IsThrottledMessageSystemReady = function() return true end
  AH.SendSearchQuery = function(key)
    local it = itemOf(key.itemID)
    if it and it.gear then later(0.5, "ITEM_SEARCH_RESULTS_UPDATED", key) else later(0.5, "COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end
  end
  AH.GetNumCommoditySearchResults = function(id) return #listings(id) end
  AH.GetCommoditySearchResultInfo = function(id, i) return listings(id)[i] end
  AH.GetNumItemSearchResults = function(key) return #listings(key.itemID, key) end
  AH.GetItemSearchResultInfo = function(key, i) return listings(key.itemID, key)[i] end
  AH.StartCommoditiesPurchase = function(id, qty)
    local l, left, total = listings(id), qty, 0
    for _, r in ipairs(l) do
      local n = math.min(left, r.quantity); total = total + n * r.unitPrice; left = left - n
      if left <= 0 then break end
    end
    later(0.4, "COMMODITY_PRICE_UPDATED", math.floor(total / qty), total)
  end
  AH.ConfirmCommoditiesPurchase = function() later(0.4, "COMMODITY_PURCHASE_SUCCEEDED") end
  AH.CancelCommoditiesPurchase = function() end
  AH.PlaceBid = function(auctionID) later(0.3, "BID_PLACED", auctionID) end
end
D.installAH(function(id) return byId[id] end)

-- ## mock Auctionator
local DAY = 86400
function D.day0() return PG.BASE - PG.BASE % DAY - 200 * DAY end
function D.today() return math.floor((PG.BASE - D.day0()) / DAY) end

D.shoppingLists = {}
D.recentSearches = { "\"Linen Cloth\"" } -- Auctionator's recent Shopping searches, newest first
D.advancedSearches = {} -- the terms of every MultiSearchAdvanced call, oldest first

function D.buildAuctionator(seed)
  local rnd = newRng(seed * 31 + 7)
  local hist, cur, keys = {}, {}, {}
  local DAYS = 90
  local today = D.today()
  local function walk(key, base)
    local p = base * (0.8 + 0.4 * rnd())
    local h = {}
    local scale = math.max(1, math.floor(3000 / math.max(base, 100)^0.5))
    for d = today - DAYS + 1, today do
      p = p * (1 + (rnd() - 0.5) * 0.09 + 0.06 * (base / p - 1))
      p = math.max(1, p)
      h[#h + 1] = { rawDay = d, minSeen = math.max(1, math.floor(p * (1 - 0.07 * rnd()))),
        maxSeen = math.floor(p * (1 + 0.12 * rnd())), available = math.floor(10 + rnd() * 25 * scale) }
    end
    hist[key], cur[key] = h, math.floor(p)
    keys[#keys + 1] = key
  end
  for _, it in ipairs(ITEMS) do walk(tostring(it[1]), it[4]) end
  for _, g in ipairs(GEAR) do walk(g[1], g[5]) end
  for _, e in ipairs(DE_EXTRA) do walk(e[1], e[5]) end
  for _, it in ipairs(X_ITEMS) do walk(tostring(it[1]), it[4]) end
  for _, g in ipairs(X_GEAR) do walk(g[1], g[5]) end
  -- Prices that sit well under their 14-day value today: Sniper and the Plan have something to buy.
  for id, f in pairs(D.DIPS) do
    local k = tostring(id)
    if cur[k] then
      local h = hist[k]
      cur[k] = math.max(1, math.floor(cur[k] * f))
      h[#h].minSeen = math.min(h[#h].minSeen, cur[k])
    end
  end
  D.hist, D.cur, D.keys, D.scanCount = hist, cur, keys, 0

  local db = {}
  for _, k in ipairs(keys) do db[k] = { m = cur[k] } end
  D.installAuctionator({
    db = db, day0 = D.day0(),
    price = function(key) return cur[key] end,
    vendor = function(id) local i = byId[id]; return i and i.vendor end,
    history = function(key)
      local h = hist[key]; if not h then return {} end
      local out = {}
      for i = #h, 1, -1 do local e = h[i]; out[#out + 1] = { rawDay = e.rawDay, minSeen = e.minSeen, maxSeen = e.maxSeen, available = e.available } end
      return out
    end,
    -- The same prices as Auctionator's saved price database (realm "<realm> <faction>", days since its SCAN_DAY_0, as
    -- string keys: Auctionator's own scans write tostring(day) and sort the keys together).
    saves = function()
      local shift = math.floor((D.day0() - time({ year = 2020, month = 1, day = 1, hour = 0 })) / DAY)
      local realm = { version = 2, suffixes = true }
      for _, k in ipairs(keys) do
        local e = { m = cur[k], h = {}, l = {}, a = {} }
        for _, x in ipairs(hist[k]) do
          local d = tostring(x.rawDay + shift)
          e.h[d], e.l[d], e.a[d] = x.maxSeen, x.minSeen, x.available
        end
        realm[k] = e
      end
      AUCTIONATOR_PRICE_DATABASE = { __dbversion = 8, [GetRealmName() .. " " .. UnitFactionGroup("player")] = realm }
    end,
  })
end

-- Installs the mock Auctionator over a price source. o: db (the table Auctionator.Database.db exposes), day0 (unix time of
-- its day 0), price(dbKey) -> current copper, history(dbKey) -> { rawDay, minSeen, maxSeen, available } newest first,
-- vendor(itemID) -> vendor sell price, optional age(itemID) -> days since the last scan and historyDays (default 90).
-- The playground's real-data mode (data/real.lua) calls this with the price database of a save.
-- With the real Auctionator running (PG.withAddon.Auctionator) there is no mock: the generated prices become its saved
-- price database (o.saves; real data has the save's own).
function D.installAuctionator(o)
  D.dbCallbacks = {}
  if PG.withAddon and PG.withAddon.Auctionator then
    if o.saves then o.saves() end
    return
  end
  local Database = { db = o.db }
  function Database:GetPriceHistory(key) return o.history(key) end
  function Database:GetPrice(key) return o.price(key) end
  Auctionator = {
    API = { v1 = {
      GetAuctionPriceByItemID = function(caller, id) return o.price(tostring(id)) end,
      RegisterForDBUpdate = function(caller, fn) D.dbCallbacks[#D.dbCallbacks + 1] = fn end,
      GetAuctionAgeByItemID = function(caller, id) return o.age and o.age(id) or 0 end,
      GetVendorPriceByItemID = function(caller, id) return o.vendor(id) end,
      ShowAuctionatorSellingTab = PG.noop,
      -- Search string for one item (the real format differs; the mock keeps the fields readable).
      ConvertToSearchString = function(caller, term)
        assert(type(term) == "table" and term.searchString, "ConvertToSearchString: searchString required")
        return string.format('"%s";;0;0;0;0;0;0;0;%d;%d', term.searchString, term.maxPrice or 0, term.quantity or 0)
      end,
      -- Creates or replaces a shopping list.
      CreateShoppingList = function(caller, name, strings)
        assert(type(name) == "string" and type(strings) == "table", "CreateShoppingList: bad arguments")
        D.shoppingLists[name] = strings
        PG.addChat("|cff999999[playground] Auctionator shopping list '" .. name .. "' now has " .. #strings .. " items|r")
      end,
      GetShoppingListItems = function(caller, name)
        assert(D.shoppingLists[name], "GetShoppingListItems: no list " .. tostring(name))
        local out = {}
        for i, v in ipairs(D.shoppingLists[name]) do out[i] = v end
        return out
      end,
      AlterShoppingListItem = function(caller, name, old, new)
        local list = D.shoppingLists[name]
        assert(list, "AlterShoppingListItem: no list " .. tostring(name))
        for i, v in ipairs(list) do if v == old then list[i] = new; return end end
        error("AlterShoppingListItem: no such entry")
      end,
      -- Auctionator's temporary search (its terms are tables with a searchString); like the real one it needs the AH open.
      MultiSearchAdvanced = function(caller, terms)
        assert(type(terms) == "table", "MultiSearchAdvanced: bad arguments")
        for i, t in ipairs(terms) do
          assert(type(t) == "table" and type(t.searchString) == "string", "MultiSearchAdvanced: term " .. i .. " must have searchString key")
        end
        assert(type(AuctionHouseFrame) == "table" and AuctionHouseFrame:IsShown(), "Auction house is not open")
        D.advancedSearches[#D.advancedSearches + 1] = terms
        PG.addChat("|cff999999[playground] Auctionator temporary search with " .. #terms .. " terms|r")
      end,
      DeleteShoppingListItem = function(caller, name, item)
        local list = D.shoppingLists[name]
        assert(list, "DeleteShoppingListItem: no list " .. tostring(name))
        for i, v in ipairs(list) do if v == item then table.remove(list, i); return end end
        error("DeleteShoppingListItem: no such entry")
      end,
    } },
    Database = Database,
    Constants = { SCAN_DAY_0 = o.day0 },
    Config = { Options = { PRICE_HISTORY_DAYS = "price_history_days" }, Get = function() return o.historyDays or 90 end },
    Utilities = { BasicDBKeyFromLink = function(link) return link and link:match("item:(%d+)") end },
    Tabs = { registered = {}, Register = function(spec) table.insert(Auctionator.Tabs.registered, spec) end },
    -- the Selling tab's events: History.SellItem fires BagItemClicked to select a bag item there
    Selling = { Events = { BagItemClicked = "BagItemClicked" } },
    -- the list manager: how the addon deletes a list (the v1 API has no delete call)
    -- Recents: the searches of the Shopping tab, newest first (Auctionator saves up to 30 of them)
    Shopping = { ListManager = { Delete = function(self, name) D.shoppingLists[name] = nil end },
      Recents = { GetAll = function() return D.recentSearches end } },
    EventBus = { listeners = {}, Register = function(self, l, events) self.listeners[#self.listeners + 1] = l; return self end,
      RegisterSource = function(self) return self end,
      Fire = function(self, _, ev, ...) for _, l in ipairs(self.listeners) do l:ReceiveEvent(ev, ...) end end },
    -- the scan events History.RegisterForScanComplete listens on (the UI's scan age reads again when one fires)
    FullScan = { Events = { ScanComplete = "FullScanComplete" } },
    -- its saved state: when it last started a scan (the window's "Last scan", History.LastScanTime)
    SavedState = { TimeOfLastBrowseScan = time() - 25 * 60 },
  }
end

-- With the real Auctionator: hand prices (dbKey -> copper) to its database as a scan does, then announce a finished full
-- scan, which is what its RegisterForDBUpdate callbacks listen for.
function D.realScan(prices, note)
  local indexes = {}
  for k, p in pairs(prices) do indexes[k] = { { price = p, available = 50 } } end
  local bus = Auctionator.EventBus
  Auctionator.Database:ProcessScan(indexes, function(n)
    if not bus:IsSourceRegistered(D) then bus:RegisterSource(D, "playground scan") end
    bus:Fire(D, Auctionator.FullScan.Events.ScanComplete, {})
    PG.addChat("|cff999999[playground] Auctionator processed a scan of " .. n .. " prices" .. (note or "") .. "|r")
    PG.touch()
  end)
end

-- Nudge current prices, update today's history entry, then call the registered callbacks (the real Auctionator: scan).
function D.fireScan()
  D.scanCount = D.scanCount + 1
  local rnd = newRng((D.seed or 1) * 977 + D.scanCount)
  local today = D.today()
  local real = PG.withAddon and PG.withAddon.Auctionator
  if Auctionator.SavedState then Auctionator.SavedState.TimeOfLastBrowseScan = time() end -- as Auctionator's scan start does
  for _, k in ipairs(D.keys) do
    local p = math.max(1, math.floor(D.cur[k] * (1 + (rnd() - 0.5) * 0.06)))
    D.cur[k] = p
    if not real then Auctionator.Database.db[k].m = p end
    local h = D.hist[k]
    local e = h[#h]
    if e.rawDay ~= today then e = { rawDay = today, minSeen = p, maxSeen = p, available = 50 }; h[#h + 1] = e end
    e.minSeen = math.min(e.minSeen, p); e.maxSeen = math.max(e.maxSeen, p)
    e.available = math.max(1, e.available + math.floor((rnd() - 0.5) * 20))
  end
  if real then return D.realScan(D.cur) end
  for _, cb in ipairs(D.dbCallbacks) do PG.safecall(cb) end
  PG.addChat("|cff999999[playground] fired Auctionator scan callbacks (" .. #D.dbCallbacks .. ")|r")
  PG.touch()
end

-- Switch (off by default; the release journeys call it): Auctionator holds no prices at all, as before its first scan.
-- Disenchant, Vendor, Sniper and the Plan then have no deals to list. The generated tables are emptied in place, because
-- the mock Auctionator and D.fireScan read them; its scan listeners run, as after a scan that found nothing.
function D.emptyMarket()
  assert(not (PG.withAddon and PG.withAddon.Auctionator), "emptyMarket: only the mock Auctionator has no prices")
  for _, t in ipairs({ D.hist, D.cur, D.keys, Auctionator.Database.db }) do
    for k in pairs(t) do t[k] = nil end
  end
  for _, cb in ipairs(D.dbCallbacks) do PG.safecall(cb) end
  PG.touch()
end

-- ## generated AHLEDGER_DB
local CHARS = { "Aldric-Normal", "Brynna-Normal" }
local BUYERS = { "Tharok", "Mirelle", "Gorund", "Ysolda", "Pippin", "Kaelen", "Doran", "Sylvie", "Halric", "Nym" }
D.byId, D.linkOf, D.BUYERS, D.CHARS, D.X_ITEMS, D.X_GEAR = byId, linkOf, BUYERS, CHARS, X_ITEMS, X_GEAR

function D.buildLedger(seed)
  local rnd = newRng(seed)
  local function pick(t) return t[math.floor(rnd() * #t) + 1] end
  local sold, bought = {}, {}
  for _, it in ipairs(ITEMS) do
    local i = byId[it[1]]
    if i.sold then sold[#sold + 1] = i end
    if i.base < 3000 and it[2] ~= "Ruined Leather Scraps" then bought[#bought + 1] = i end
  end
  local db = { version = 1, nextId = 1, postings = {}, sales = {}, purchases = {}, failures = {}, costOverrides = {},
    settings = {}, soldNotices = {}, seenMail = {}, pendingPurchase = {}, candles = {}, importedKeys = {}, gold = {}, inv = {}, worth = {}, recipes = {}, tags = {}, other = {} }
  local id = 0
  local NOW = PG.BASE
  local day0, today = D.day0(), D.today()
  local function histPrice(i, daysAgo)
    local h = D.hist[tostring(i.id)]
    local e = h[math.max(1, #h - daysAgo)]
    return (e.minSeen + e.maxSeen) / 2
  end
  local function stamp(r, t, house)
    id = id + 1
    r.id, r.t, r.house = id, math.floor(t), house
    return r
  end
  for ago = 89, 0, -1 do
    local base = NOW - ago * DAY
    -- postings
    local n = math.floor(rnd() * 3.2)
    if ago == 0 then n = math.max(n, 6) end
    for _ = 1, n do
      local it = sold[math.floor(rnd() ^ 1.6 * #sold) + 1]
      local stack = it.base > 5000 and pick({ 1, 2, 3 }) or pick({ 5, 10, 20, 20 })
      local unit = math.max(1, math.floor(histPrice(it, ago) * (0.94 + rnd() * 0.18)))
      local t = ago == 0 and NOW - rnd() * 20 * 3600 or base - rnd() * 14 * 3600
      local char = rnd() < 0.78 and CHARS[1] or CHARS[2]
      local house, bw = "Normal-Alliance", rnd() >= 0.9
      local deposit = math.max(1, math.floor(unit * stack * 0.04))
      local ah = bw and "blackwater" or "faction" -- about one record in ten went through Blackwater
      local p = stamp({ itemID = it.id, link = linkOf(it), itemName = it.name, qty = stack, unit = unit, duration = 2,
        deposit = deposit, state = "open", remaining = stack, char = char, auctionID = 100000 + id,
        mkt = math.floor(histPrice(it, ago)), ah = ah }, t, house)
      db.postings[p.id] = p
      local roll = rnd()
      local resolveT = t + (1 + rnd() * 19) * 3600
      if ago == 0 and t > NOW - 6 * 3600 then resolveT = math.max(resolveT, NOW + 1800) end -- postings under 6 h old are still on the AH
      if resolveT > NOW then
        p.state = "open"
      elseif roll < 0.64 then
        p.state, p.remaining = "sold", 0
        local gross = unit * stack
        db.sales[#db.sales + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack, gross = gross,
          cut = math.floor(gross * (ah == "blackwater" and 0.15 or 0.05) + 0.5), depositBack = deposit, buyer = pick(BUYERS), postingId = p.id,
          char = char, ah = ah }, resolveT, house)
      elseif roll < 0.84 then
        local t2 = math.min(NOW, t + 24 * 3600)
        p.state, p.remaining = "expired", 0
        db.failures[#db.failures + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack,
          kind = "expired", depositLost = deposit, postingId = p.id, char = char, ah = ah }, t2, house)
      elseif roll < 0.95 then
        p.state, p.remaining = "cancelled", 0
        db.failures[#db.failures + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack,
          kind = "cancelled", depositLost = deposit, postingId = p.id, char = char, ah = ah }, math.min(NOW, t + rnd() * 6 * 3600), house)
      else
        p.state = "open"
      end
      p.char = char
    end
    -- purchases
    if ago == 0 or rnd() < 0.55 then
      local it = pick(bought)
      local qty = pick({ 5, 10, 20, 40 })
      local unit = math.max(1, math.floor(histPrice(it, ago) * (0.88 + rnd() * 0.16)))
      db.purchases[#db.purchases + 1] = stamp({ itemName = it.name, qty = qty, price = unit * qty, unit = unit,
        seller = pick(BUYERS), char = rnd() < 0.8 and CHARS[1] or CHARS[2], ah = (id + 1) % 11 == 0 and "blackwater" or "faction" },
        ago == 0 and NOW - rnd() * 20 * 3600 or base - rnd() * 14 * 3600, "Normal-Alliance")
    end
  end
  db.nextId = id + 1
  -- other activity (quests, loot, mail, trades, vendors, taxis, trainers); its own rng so the AH data stays the same per seed
  do
    local orng = newRng(seed + 777)
    local QUESTS = { "Elixir of Pain", "The Hunt Begins", "Gnome Machining", "Wanted: Hogger", "A Fine Mess", "Consecrated Rune" }
    local MOBS = { "Defias Bandit", "Murloc Tidehunter", "Rotting Ghoul", "Dire Wolf" }
    local MAILERS = { "Tharok", "Mirelle", "Gorund" }
    local function opick(t) return t[math.floor(orng() * #t) + 1] end
    for n = 1, 70 do
      local ago = orng() * 30 * 86400
      local char = orng() < 0.7 and CHARS[1] or CHARS[2]
      local roll = orng()
      local r = { char = char }
      if roll < 0.25 then r.kind, r.amount, r.source = "quest", (20 + math.floor(orng() * 280)) * 100 + math.floor(orng() * 99), opick(QUESTS)
      elseif roll < 0.6 then
        r.kind, r.amount = "loot", 8 + math.floor(orng() * 900)
        r.source = orng() < 0.3 and "group share" or opick(MOBS)
      elseif roll < 0.82 then
        if orng() < 0.6 then r.kind, r.amount, r.source = "mail", (5 + math.floor(orng() * 60)) * 10000, opick(MAILERS) .. ": Gold for the herbs"
        else r.kind, r.amount, r.source = "mail", -(30 + math.floor(orng() * 20)), "Postage to " .. opick(MAILERS) end
      else
        r.kind, r.source, r.itemCount = "trade", opick(MAILERS), 1 + math.floor(orng() * 3)
        r.amount = (orng() < 0.5 and 1 or -1) * (2 + math.floor(orng() * 40)) * 10000
      end
      id = id + 1
      r.id, r.t, r.house = id, math.floor(NOW - ago), "Normal-Alliance"
      db.other[#db.other + 1] = r
    end
    -- vendors, taxis, trainers (own rng again, so the records above stay the same)
    local vrng = newRng(seed + 888)
    local function vpick(t) return t[math.floor(vrng() * #t) + 1] end
    local GOODS = { "Linen Cloth", "Light Leather", "Rune Thread", "Healing Potion", "Grey Fang" }
    local FLIGHTS = { "Ironforge, Dun Morogh", "Menethil Harbor, Wetlands", "Southshore, Hillsbrad" }
    local TRAINING = { "Apprentice Cooking", "Journeyman Mining", "Heavy Leather", "Cleave" }
    for n = 1, 24 do
      local roll = vrng()
      local r = { char = vrng() < 0.7 and CHARS[1] or CHARS[2] }
      if roll < 0.45 then r.kind, r.amount, r.source = "vendor", (10 + math.floor(vrng() * 400)), vpick(GOODS) .. " \195\151 " .. (1 + math.floor(vrng() * 19))
      elseif roll < 0.7 then r.amount = -(50 + math.floor(vrng() * 900)); if vrng() < 0.5 then r.kind, r.source = "repair", "Repair" else r.kind, r.source = "vendor", vpick(GOODS) end
      elseif roll < 0.88 then r.kind, r.amount, r.source = "taxi", -(150 + math.floor(vrng() * 2000)), vpick(FLIGHTS)
      else r.kind, r.amount, r.source = "trainer", -(100 + math.floor(vrng() * 9000)), vpick(TRAINING) end
      id = id + 1
      r.id, r.t, r.house = id, math.floor(NOW - vrng() * 30 * 86400), "Normal-Alliance"
      db.other[#db.other + 1] = r
    end
    db.nextId = id + 1
  end
  -- our own candles for the first few items over the last 30 days
  for k = 1, 6 do
    local it = sold[k]
    local key = tostring(it.id)
    local byDay = {}
    for ago = 30, 1, -1 do
      local h = D.hist[key]
      local e = h[#h - ago]
      local o = e.minSeen + (e.maxSeen - e.minSeen) * rnd()
      local c = e.minSeen + (e.maxSeen - e.minSeen) * rnd()
      byDay[today - ago] = { o = math.floor(o), h = e.maxSeen, l = e.minSeen, c = math.floor(c), n = 3 + math.floor(rnd() * 4), a = e.available }
    end
    db.candles[key] = byDay
  end
  -- (recipes, craft stock and the rest of the cached data: D.extend)
  -- gold held per character, one snapshot per day for 90 days (random walk with a drift)
  local unixToday = math.floor(NOW / DAY)
  for ci, c in ipairs(CHARS) do
    local g, days = (ci == 1 and 52000 or 18000) * 100, {}
    for ago = 89, 0, -1 do
      g = math.max(10000, g + math.floor((rnd() - 0.42) * 3000 * 100))
      days[unixToday - ago] = g
    end
    db.gold[c] = days
    -- holdings: a few of the traded items per character, and their value over the same days
    local inv = { bags = {}, bank = {}, mail = {}, t = {} }
    for k = 1, math.min(#sold, 8) do
      inv.bags[sold[k].id] = 1 + math.floor(rnd() * 30)
      if rnd() < 0.5 then inv.bank[sold[k].id] = 5 + math.floor(rnd() * 60) end
      if rnd() < 0.2 then inv.mail[sold[k].id] = 1 + math.floor(rnd() * 8) end
    end
    inv.t.bags, inv.t.bank, inv.t.mail = NOW, NOW - DAY, NOW - 2 * DAY
    db.inv[c] = inv
    local w, wdays = (ci == 1 and 140 or 60) * 10000, {}
    for ago = 89, 0, -1 do
      w = math.max(10000, w + math.floor((rnd() - 0.45) * 40 * 10000))
      wdays[unixToday - ago] = w
    end
    db.worth[c] = wdays
  end
  -- the rest of the fake world: more characters, items, sessions, loot, crafts, bags... (data/world.lua)
  D.extend(db, { seed = seed, NOW = NOW, histPrice = histPrice, nextId = function() id = id + 1; return id end, sold = sold })
  db.nextId = id + 1
  return db
end

-- (Re)generate everything for a seed: mock Auctionator, saved variables.
function D.generate(seed)
  D.seed = seed
  D.buildAuctionator(seed)
  AHLEDGER_DB = D.buildLedger(seed)
end

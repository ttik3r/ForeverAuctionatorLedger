-- The rest of the fake world, so every page of the addon has something to show in both modes: five
-- characters, ~90 days of sessions, loot, crafts, AH visits, other gold, Blackwater candles, cooldowns,
-- cached recipes, a Sniper list, watch groups, tags and a bag the current character carries.
-- Deterministic per seed (its own RNG streams); the first catalog and its AH records are untouched,
-- this adds to them. D.extend is called at the end of D.buildLedger (dummy.lua).
local PG = PG
local D = PG.data
local DAY, HOUR = 86400, 3600

local MAIN = D.CHARS
local ALTS = { "Cassiel-Normal", "Dunmar-Normal", "Elowen-Normal" }
D.ALTS = ALTS
-- How many characters the account holds (FAL-639): PG.alts, else ?alts= in the browser (__alts), else FAL_ALTS from the
-- environment (headless runs). Above five, D.extend adds characters up to that count (addAlts below).
PG.alts = PG.alts or __alts or (type(os) == "table" and os.getenv and os.getenv("FAL_ALTS")) or nil

-- ## client mocks the extra pages read -----------------------------------------------------------
-- Disenchant is known (the Plan and the Disenchant tab only suggest it when some character can).
IsPlayerSpell = function(id) return id == 13262 end

-- The current character's bags: id, count, flags (bound, openable). The Bags tab, the Plan and the
-- AH panel read these (the smoke test swaps C_Container for its own and restores this one).
local BAG_ITEMS = {
  { 14047, 38 }, { 2589, 60 }, { 2589, 20 }, { 4306, 14 }, { 4338, 11 }, { 13463, 8 }, { 13465, 6 }, { 8838, 12 },
  { 13466, 4 }, { 13467, 3 }, { 12359, 15 }, { 3858, 18 }, { 6037, 6 }, { 13452, 4 }, { 13446, 7 }, { 14342, 1 },
  { 12363, 2 }, { 13468, 1 }, { 2836, 20 }, { 2838, 30 }, { 7912, 12 }, { 2934, 25 }, { 15118, 1 }, { 15210, 1 },
  { 15127, 1 }, { 15503, 1 }, { 15610, 1 }, { 15690, 1 }, { 15877, 1 }, { 15380, 1 }, { 15760, 1 },
  { 12365, 4 }, -- FAL-583: the Dense Stone the Owned block shows
  { 6731, 1, bound = true }, { 12640, 1, bound = true },
}
local BAG_SIZES = { [0] = 16, [1] = 14, [2] = 14, [3] = 12 }
local bagSlots = {}
do
  local flat = {}
  for _, e in ipairs(BAG_ITEMS) do flat[#flat + 1] = e end
  local at = 1
  for bag = 0, 3 do
    bagSlots[bag] = {}
    -- every other slot of the bags holds something until the list is placed
    for s = 1, BAG_SIZES[bag], 2 do
      local e = flat[at]
      if e then bagSlots[bag][s] = e; at = at + 1 end
    end
  end
  for bag = 0, 3 do
    for s = 2, BAG_SIZES[bag], 2 do
      local e = flat[at]
      if e then bagSlots[bag][s] = e; at = at + 1 end
    end
  end
end
C_Container = {
  GetContainerNumSlots = function(bag) return BAG_SIZES[bag] or 0 end,
  GetContainerItemInfo = function(bag, slot)
    local e = bagSlots[bag] and bagSlots[bag][slot]
    if not e then return nil end
    local it = D.byId[e[1]]
    return { itemID = e[1], stackCount = e[2], hyperlink = D.linkOf(it), isBound = e.bound == true, hasLoot = e.openable == true,
      quality = it.quality }
  end,
  GetContainerNumFreeSlots = function(bag)
    local used = 0
    for _ in pairs(bagSlots[bag] or {}) do used = used + 1 end
    return (BAG_SIZES[bag] or 0) - used, 0
  end,
}
-- what the bags hold: { [itemID] = count }
local function bagCounts()
  local out = {}
  for _, e in ipairs(BAG_ITEMS) do out[e[1]] = (out[e[1]] or 0) + e[2] end
  return out
end

-- Units the current character holds: the bags above, and with includeBank the bank snapshot of the ledger data.
local carried = bagCounts()
C_Item.GetItemCount = function(id, includeBank)
  local n = carried[id] or 0
  local inv = includeBank and AHLEDGER_DB and AHLEDGER_DB.inv and AHLEDGER_DB.inv[MAIN[1]]
  return n + (inv and inv.bank[id] or 0)
end

-- ## helpers ---------------------------------------------------------------------------------------
-- unix time of 00:00 UTC on a civil date (days-from-civil)
local function utcMidnight(y, m, d)
  y = m <= 2 and y - 1 or y
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m + (m > 2 and -3 or 9)) + 2) / 5) + d - 1
  local doe = yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy
  return (era * 146097 + doe - 719468) * DAY
end

-- Cached recipes (profession, crafting character, how many craft records to generate):
-- id, name, product, units per craft, profession, character, reagents, cooldown, skill thresholds, crafts
local RECIPES = {
  { 3000, "Elixir of the Mongoose", 13452, 1, "Alchemy", ALTS[1], { { 13465, 2 }, { 13466, 2 }, { 18256, 1 } }, false, { 290, 305, 320, 335 }, 16 },
  { 3001, "Major Healing Potion", 13446, 1, "Alchemy", ALTS[1], { { 13464, 2 }, { 13465, 1 }, { 3372, 1 } }, false, { 275, 290, 305, 320 }, 14 },
  { 3002, "Greater Arcane Elixir", 13454, 1, "Alchemy", ALTS[1], { { 13463, 3 }, { 18256, 1 } }, false, { 285, 300, 315, 330 }, 8 },
  { 3003, "Major Mana Potion", 13444, 1, "Alchemy", ALTS[1], { { 13463, 3 }, { 13467, 2 }, { 18256, 1 } }, false, { 295, 310, 325, 340 }, 3 },
  { 3004, "Superior Healing Potion", 3928, 1, "Alchemy", ALTS[1], { { 8838, 2 }, { 3372, 1 } }, false, { 215, 235, 250, 265 }, 10 },
  { 3005, "Elixir of Giants", 9206, 1, "Alchemy", ALTS[1], { { 8846, 1 }, { 8845, 1 }, { 3372, 1 } }, false, { 245, 260, 275, 290 }, 6 },
  { 3006, "Elixir of Greater Agility", 9187, 1, "Alchemy", ALTS[1], { { 8838, 1 }, { 3821, 1 }, { 3371, 1 } }, false, { 235, 250, 265, 280 }, 5 },
  { 17187, "Transmute: Arcanite", 12360, 1, "Alchemy", ALTS[1], { { 12359, 1 }, { 12363, 1 } }, true, { 275, 285, 295, 305 }, 9 },
  { 11479, "Transmute: Iron to Gold", 3577, 1, "Alchemy", ALTS[1], { { 3575, 1 } }, true, { 225, 235, 245, 255 }, 5 },
  { 3020, "Smelt Thorium", 12359, 1, "Mining", ALTS[2], { { 10620, 1 } }, false, { 230, 250, 270, 290 }, 18 },
  { 3021, "Smelt Mithril", 3860, 1, "Mining", ALTS[2], { { 3858, 1 } }, false, { 175, 195, 215, 235 }, 12 },
  { 3022, "Smelt Steel", 3859, 1, "Mining", ALTS[2], { { 3575, 1 }, { 3857, 1 } }, false, { 165, 165, 190, 215 }, 6 },
  { 3023, "Smelt Truesilver", 6037, 1, "Mining", ALTS[2], { { 7911, 1 } }, false, { 230, 250, 270, 290 }, 9 },
  { 3024, "Smelt Iron", 3575, 1, "Mining", ALTS[2], { { 2772, 1 } }, false, { 125, 130, 145, 160 }, 4 },
  { 3030, "Bolt of Runecloth", 14048, 1, "Tailoring", ALTS[3], { { 14047, 2 } }, false, { 250, 255, 270, 285 }, 20 },
  { 3031, "Bolt of Mageweave", 4339, 1, "Tailoring", ALTS[3], { { 4338, 2 } }, false, { 175, 190, 205, 220 }, 9 },
  { 3032, "Bolt of Woolen Cloth", 2997, 1, "Tailoring", ALTS[3], { { 2592, 3 } }, false, { 75, 95, 110, 125 }, 5 },
  { 3033, "Runecloth Bag", 14046, 1, "Tailoring", ALTS[3], { { 14048, 5 }, { 14341, 2 } }, false, { 260, 275, 290, 305 }, 7 },
  { 3034, "Mageweave Bag", 4041, 1, "Tailoring", ALTS[3], { { 4339, 3 }, { 4291, 2 } }, false, { 175, 200, 215, 230 }, 4 },
  { 18560, "Mooncloth", 14342, 1, "Tailoring", ALTS[3], { { 14256, 1 } }, true, { 250, 255, 270, 285 }, 6 },
  { 3040, "Rugged Armor Kit", 15564, 1, "Leatherworking", MAIN[2], { { 8170, 4 } }, false, { 250, 260, 270, 280 }, 10 },
  { 3050, "Tender Wolf Steak", 18045, 1, "Cooking", MAIN[1], { { 12208, 1 } }, false, { 100, 110, 130, 150 }, 7 },
  { 3060, "Coarse Dynamite", 4365, 1, "Engineering", MAIN[1], { { 2836, 1 }, { 2589, 1 } }, false, { 65, 85, 105, 125 }, 4 },
  { 3061, "Solid Dynamite", 10507, 1, "Engineering", MAIN[1], { { 7912, 1 }, { 2589, 1 } }, false, { 175, 190, 205, 220 }, 4 },
  { 3062, "Iron Grenade", 4390, 1, "Engineering", MAIN[1], { { 3575, 1 }, { 3857, 1 } }, false, { 120, 120, 145, 170 }, 3 },
}

-- Loot: item id -> { qty low, qty high, source (mob|node|container|item), source name }
local LOOT = {
  [14047] = { 1, 3, "mob", "Scarlet Crusader" }, [4306] = { 1, 3, "mob", "Venture Co. Mercenary" }, [4338] = { 1, 3, "mob", "Defias Pillager" },
  [2592] = { 1, 3, "mob", "Rotting Ghoul" }, [2589] = { 1, 4, "mob", "Defias Bandit" }, [8170] = { 1, 3, "mob", "Un'Goro Stomper" },
  [15417] = { 1, 1, "mob", "Devilsaur" }, [8154] = { 1, 2, "mob", "Scorpid Worker" }, [4234] = { 1, 3, "mob", "Thunderhawk Cloudscraper" },
  [2934] = { 1, 3, "mob", "Prowler" }, [12208] = { 1, 2, "mob", "Winter Wolf" }, [3857] = { 1, 2, "mob", "Dark Iron Dwarf" },
  [13463] = { 1, 2, "node", "Dreamfoil" }, [13465] = { 1, 2, "node", "Mountain Silversage" }, [13466] = { 1, 2, "node", "Plaguebloom" },
  [8838] = { 1, 3, "node", "Sungrass" }, [13464] = { 1, 3, "node", "Golden Sansam" }, [13467] = { 1, 2, "node", "Icecap" },
  [8836] = { 1, 3, "node", "Arthas' Tears" }, [8831] = { 1, 3, "node", "Purple Lotus" },
  [10620] = { 1, 3, "node", "Thorium Vein" }, [7911] = { 1, 3, "node", "Truesilver Deposit" }, [3858] = { 1, 3, "node", "Mithril Deposit" },
  [2772] = { 1, 3, "node", "Iron Deposit" }, [12363] = { 1, 1, "node", "Rich Thorium Vein" },
  [1529] = { 1, 1, "container", "Large Solid Chest" }, [7971] = { 1, 1, "container", "Sturdy Locked Chest" },
  [11083] = { 1, 3, "item", "Hunting Pouch" },
}
-- what each character farms (ids from LOOT), and the zones they play in
local FARM = {
  [MAIN[1]] = { ids = { 13463, 13465, 13466, 8838, 13464, 13467, 8836, 14047, 4306, 1529 },
    zones = { "Stormwind City", "Winterspring", "Felwood", "Eastern Plaguelands", "Silithus" } },
  [MAIN[2]] = { ids = { 8170, 15417, 8154, 4234, 2934, 12208, 7971 }, zones = { "Un'Goro Crater", "Tanaris", "Stormwind City", "Winterspring" } },
  [ALTS[1]] = { ids = { 8836, 13466, 13467, 13464, 13463, 8831, 11083 }, zones = { "Ironforge", "Stormwind City", "Western Plaguelands" } },
  [ALTS[2]] = { ids = { 10620, 7911, 3858, 2772, 3857, 12363 }, zones = { "Burning Steppes", "Searing Gorge", "Blasted Lands", "Ironforge" } },
  [ALTS[3]] = { ids = { 14047, 4338, 4306, 2592, 2589, 14047 }, zones = { "Stormwind City", "Ironforge", "Hillsbrad Foothills", "Eastern Plaguelands" } },
}
local QUESTS = { "Elixir of Pain", "The Hunt Begins", "Gnome Machining", "Wanted: Hogger", "A Fine Mess", "Consecrated Rune",
  "Dream Dust in the Swamp", "Thorium Brotherhood", "The Wrath of Neptulon", "Cleansing Felwood", "Scarlet Subterfuge",
  "Wanted: Overseer Maltorius", "The Gordunni Orb", "A Plague Upon Thee", "Mission Accomplished" }
local MOBS = { "Defias Bandit", "Murloc Tidehunter", "Rotting Ghoul", "Dire Wolf", "Scarlet Crusader", "Venture Co. Mercenary",
  "Scourge Invader", "Winterfall Shaman", "Un'Goro Stomper", "Dark Iron Dwarf" }

-- ## more characters (FAL-639) --------------------------------------------------------------------
-- The account at PG.alts characters, so every per-character list is checked at length: bare names and long
-- "First Surname" ones, gold from a few silver to five digits. Each extra character takes a share of the other
-- characters' records (a posting with its sale or failure, purchases, other gold, sessions with their loot), so it is
-- listed wherever characters are, and gets gold and net worth over the 90 days, holdings, auctions, a class,
-- professions with their known recipes, and for some a cooldown and mail. Its own random stream, run last: without
-- PG.alts the data stays as it was. The logged-in character keeps its own records.
local ALT_NAMES = { "Thalindra Moonwhisper", "Bartholomew", "Kor", "Seraphine Ashenvale", "Grimbold Ironbeard", "Ysmera",
  "Valdrin Stormcaller", "Nok", "Isolde Brightwater", "Mordecai Thistlewood", "Elspeth", "Torvald Frostmantle", "Quill",
  "Rhiannon Silverleaf", "Zandalor Bloodfang", "Fenwick", "Amaranth Dawnstrider", "Brom", "Celestine Nightbloom",
  "Dagmar Hammerfall", "Evander", "Gwendolyn Starweaver" }
local CLASS_FILES = { "WARRIOR", "PALADIN", "HUNTER", "ROGUE", "PRIEST", "SHAMAN", "MAGE", "WARLOCK", "DRUID" }
local PROFS = { "Alchemy", "Mining", "Tailoring", "Leatherworking", "Herbalism", "Skinning", "Enchanting", "Blacksmithing",
  "Engineering", "Cooking", "First Aid", "Fishing" }
local GOLD_SIZES = { 0.4, 6, 45, 320, 2400, 16000 }

local function addAlts(db, c, total)
  local NOW = c.NOW
  local ar = D.newRng(c.seed + 6390)
  local function apick(t) return t[math.floor(ar() * #t) + 1] end
  local function abetween(lo, hi) return lo + math.floor(ar() * (hi - lo + 1)) end
  local unixToday = math.floor(NOW / DAY)
  local new = {}
  for k = 1, total - 5 do
    local name = ALT_NAMES[(k - 1) % #ALT_NAMES + 1]
    if k > #ALT_NAMES then name = name .. " " .. string.rep("I", math.floor((k - 1) / #ALT_NAMES) + 1) end
    new[k] = name .. "-Normal"
  end
  -- a share of every other character's records, round robin so each new character gets some
  local share, turn = (total - 5) / total, 0
  local function nextAlt() turn = turn % #new + 1; return new[turn] end
  local function take(r) if r.char ~= MAIN[1] and ar() < share then r.char = nextAlt() end end
  local plist = {}
  for _, p in pairs(db.postings) do plist[#plist + 1] = p end
  table.sort(plist, function(a, b) return a.id < b.id end)
  local moved = {}
  for _, p in ipairs(plist) do take(p); moved[p.id] = p.char end
  for _, list in ipairs({ db.sales, db.failures }) do
    for _, r in ipairs(list) do r.char = r.postingId and moved[r.postingId] or r.char end
  end
  for _, r in ipairs(db.purchases) do take(r) end
  for _, r in ipairs(db.other) do take(r) end
  for _, s in ipairs(db.sessions) do
    local was = s.char
    take(s)
    if s.char ~= was then
      for _, l in ipairs(db.loot) do if l.char == was and l.t >= s.start and l.t <= s.stop then l.char = s.char end end
    end
  end
  for _, v in ipairs(db.ahVisits) do take(v) end
  -- auctions up now, rebuilt from the open postings for every character
  local open = {}
  for _, p in ipairs(plist) do if p.state == "open" then open[#open + 1] = p end end
  table.sort(open, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  db.owned = {}
  for _, p in ipairs(open) do
    local o = db.owned[p.char] or { t = NOW - 30 * 60, list = {} }
    db.owned[p.char] = o
    if #o.list < 14 then
      o.list[#o.list + 1] = { auctionID = p.auctionID, itemID = p.itemID, qty = p.qty, buyout = p.unit * p.qty,
        timeLeftSeconds = p.t + 24 * HOUR > NOW and 20 * HOUR or 6 * HOUR, status = 0 }
    end
  end
  local pool = {}
  for _, i in ipairs(c.sold) do pool[#pool + 1] = i.id end
  db.knownRecipes = db.knownRecipes or {}
  for k, ch in ipairs(new) do
    db.classes[ch] = CLASS_FILES[(k - 1) % #CLASS_FILES + 1]
    local size = GOLD_SIZES[(k - 1) % #GOLD_SIZES + 1]
    local g, gd, w, wd = size * 10000, {}, size * 6000, {}
    for ago = 89, 0, -1 do
      g = math.max(1, math.floor(g * (0.97 + ar() * 0.07)))
      w = math.max(1, math.floor(w * (0.96 + ar() * 0.08)))
      gd[unixToday - ago], wd[unixToday - ago] = g, w
    end
    db.gold[ch], db.worth[ch] = gd, wd
    local inv = { bags = {}, bank = {}, mail = {}, t = {} }
    for _ = 1, abetween(2, 9) do
      local id = apick(pool)
      inv.bags[id] = (inv.bags[id] or 0) + abetween(1, 40)
      if ar() < 0.5 then inv.bank[id] = (inv.bank[id] or 0) + abetween(5, 200) end
      if ar() < 0.15 then inv.mail[id] = (inv.mail[id] or 0) + abetween(1, 10) end
    end
    inv.free = abetween(0, 30)
    inv.t.bags, inv.t.bank, inv.t.mail, inv.t.free = NOW - abetween(1, 300) * HOUR, NOW - abetween(1, 20) * DAY, NOW - abetween(1, 9) * DAY, NOW - 5 * HOUR
    if k % 3 == 0 then
      local parts = { t = NOW, gear = abetween(0, 90000), other = abetween(0, 40000), cons = abetween(0, 20000) }
      parts.mat = math.max(0, wd[unixToday] - parts.gear - parts.other - parts.cons)
      inv.worth = parts
    end
    db.inv[ch] = inv
    local skills, known = {}, {}
    for j = 1, k % 4 == 0 and 1 or 2 do
      local prof = PROFS[(k * 2 + j - 2) % #PROFS + 1]
      local max = apick({ 75, 150, 225, 300 })
      skills[prof] = { cur = math.max(1, max - abetween(0, 70)), max = max, t = NOW - abetween(1, 30) * DAY }
      for _, r in ipairs(RECIPES) do if r[5] == prof and ar() < 0.7 then known[r[1]] = true end end
    end
    db.profSkill[ch] = skills
    if next(known) then db.knownRecipes[ch] = known end
    db.canDE[ch] = skills.Enchanting ~= nil
    if skills.Alchemy and k % 2 == 0 then
      db.cooldowns[ch] = { [17187] = { name = "Transmute: Arcanite", readyAt = NOW + abetween(-48, 40) * HOUR } }
    end
    if k % 4 == 1 then
      db.mailExpiry[ch] = { t = NOW - abetween(1, 72) * HOUR, mails = {
        { s = "Auction expired: " .. D.byId[apick(pool)].name, f = "Stormwind Auction House", n = 1, m = 0, x = NOW + abetween(2, 600) * HOUR, k = "expired" },
        { s = "Mats money", f = (MAIN[1]:gsub("%-.*$", "")), n = 0, m = abetween(1, 900) * 10000, x = NOW + abetween(2, 700) * HOUR } } }
    end
  end
end

-- ## the generator ---------------------------------------------------------------------------------
function D.extend(db, c)
  local NOW, byId, linkOf = c.NOW, D.byId, D.linkOf
  local xr = D.newRng(c.seed * 97 + 13)
  local function pick(t) return t[math.floor(xr() * #t) + 1] end
  local function between(lo, hi) return lo + math.floor(xr() * (hi - lo + 1)) end
  local function stamp(r, t, house) r.id = c.nextId(); r.t = math.floor(t); r.house = house; return r end
  local unixToday = math.floor(NOW / DAY)
  local today = D.today()
  local function hp(i, ago) -- mid price of the item on that many days ago
    local h = D.hist[i.key or tostring(i.id)]
    local e = h[math.max(1, #h - ago)]
    return (e.minSeen + e.maxSeen) / 2
  end
  local function altPick() local r = xr(); return r < 0.4 and ALTS[1] or r < 0.75 and ALTS[2] or ALTS[3] end
  local function charPick() local r = xr(); return r < 0.36 and MAIN[1] or r < 0.5 and MAIN[2] or altPick() end

  -- ### the first records, spread over five characters and tagged with their AH
  local plist, nameToId = {}, {}
  for _, p in pairs(db.postings) do plist[#plist + 1] = p end
  table.sort(plist, function(a, b) return a.id < b.id end)
  local postChar = {}
  for _, p in ipairs(plist) do
    if xr() < 0.32 then p.char = altPick() end
    postChar[p.id] = p.char
    p.ah = p.ah or "faction"
    nameToId[p.itemName] = p.itemID
  end
  local postAh = {}
  for _, p in ipairs(plist) do postAh[p.id] = p.ah end
  for _, s in ipairs(db.sales) do
    s.char = postChar[s.postingId] or s.char
    s.ah = postAh[s.postingId] or "faction"
    if s.ah == "blackwater" then s.cut = math.floor(s.gross * 0.15 + 0.5) end
  end
  for _, f in ipairs(db.failures) do
    f.char = postChar[f.postingId] or f.char
    f.ah = postAh[f.postingId] or "faction"
  end
  for _, p in ipairs(db.purchases) do
    if xr() < 0.28 then p.char = altPick() end
    p.itemID = p.itemID or nameToId[p.itemName]
    local i = p.itemID and byId[p.itemID]
    if i then p.link = p.link or linkOf(i) end
  end
  for _, r in ipairs(db.other) do if xr() < 0.28 then r.char = altPick() end end

  -- ### more AH records: the extra catalog, three or four postings a day
  local sellable, buyPool = {}, {}
  for _, it in ipairs(D.X_ITEMS) do
    local i = byId[it[1]]
    if it[5] == 1 then sellable[#sellable + 1] = i; buyPool[#buyPool + 1] = i
    elseif i.base >= 600 and i.base <= 30000 and i.vendor == nil and i.quality <= 1 then buyPool[#buyPool + 1] = i end
  end
  do -- best sellers first: the posting loop favours the front of the list
    local PRIORITY = { 14048, 13466, 13464, 8836, 4305, 2997, 4339, 13467, 6037, 7911, 8831, 13454, 13444, 9206, 18045, 14046 }
    local first, rest, taken = {}, {}, {}
    for _, id in ipairs(PRIORITY) do first[#first + 1] = byId[id]; taken[id] = true end
    for _, i in ipairs(sellable) do if not taken[i.id] then rest[#rest + 1] = i end end
    sellable = first
    for _, i in ipairs(rest) do sellable[#sellable + 1] = i end
  end
  local function addPosting(it, ago, t, o)
    o = o or {}
    local base = hp(it, ago)
    local bw = xr() >= 0.86
    local house = "Normal-Alliance"
    local unit = math.max(1, math.floor(base * (bw and 1.04 + xr() * 0.14 or 1) * (0.94 + xr() * 0.18)))
    local stack = it.base > 60000 and 1 or it.base > 5000 and pick({ 1, 2, 3 }) or pick({ 5, 10, 20 })
    stack = o.stack or stack
    local char = charPick()
    local deposit = math.max(1, math.floor(unit * stack * 0.04))
    local p = stamp({ itemID = it.id, link = linkOf(it), itemName = it.name, qty = stack, unit = unit, duration = 2,
      deposit = deposit, state = "open", remaining = stack, char = char, mkt = math.floor(base),
      ah = bw and "blackwater" or "faction" }, t, house)
    p.auctionID = 300000 + p.id
    db.postings[p.id] = p
    local roll = xr()
    local resolveT = t + (1 + xr() * 19) * HOUR
    if o.force then roll, resolveT = 0, math.min(t + (0.3 + xr() * 1.2) * HOUR, NOW - 300)
    elseif o.early then resolveT = t + (0.4 + xr() * 2) * HOUR
    elseif ago == 0 then resolveT = math.max(resolveT, NOW + 1800) end -- the latest postings are still on the AH
    local sellRoll = it.base > 100000 and 0.34 or 0.62
    if resolveT > NOW then
      p.state = "open"
    elseif roll < sellRoll then
      p.state, p.remaining = "sold", 0
      local gross = unit * stack
      db.sales[#db.sales + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack, gross = gross,
        cut = math.floor(gross * (bw and 0.15 or 0.05) + 0.5), depositBack = deposit, buyer = pick(D.BUYERS),
        postingId = p.id, char = char, ah = p.ah }, resolveT, house)
    elseif roll < sellRoll + 0.2 then
      p.state, p.remaining = "expired", 0
      db.failures[#db.failures + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack, kind = "expired",
        depositLost = deposit, postingId = p.id, char = char, ah = p.ah }, math.min(NOW, t + 24 * HOUR), house)
    elseif roll < sellRoll + 0.3 then
      p.state, p.remaining = "cancelled", 0
      db.failures[#db.failures + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack, kind = "cancelled",
        depositLost = deposit, postingId = p.id, char = char, ah = p.ah }, math.min(NOW, t + xr() * 6 * HOUR), house)
    end
  end
  local LEVELS = { { "high", 85 }, { "high", 78 }, { "medium", 58 }, { "medium", 52 }, { "low", 33 }, { "unknown", 0 } }
  for ago = 89, 0, -1 do
    local n = math.floor(xr() * 6.4)
    if ago == 0 then n = 6 end
    for k = 1, n do
      local it = sellable[math.floor(xr() ^ 2 * #sellable) + 1]
      local t
      if ago == 0 then t = k <= 2 and NOW - xr() * 3 * HOUR or NOW - 3.6 * HOUR - xr() * 4 * HOUR
      else t = NOW - ago * DAY - xr() * 14 * HOUR end
      addPosting(it, ago, t, { early = ago == 0 and k > 2 })
    end
    -- purchases: materials and stock bought under the market, a third of them from Sniper hits
    local np = xr() < 0.35 and 2 or xr() < 0.75 and 1 or 0
    if ago == 0 then np = 2 end
    for k = 1, np do
      local it = buyPool[math.floor(xr() * #buyPool) + 1]
      if it.base > 40000 and xr() < 0.75 then it = buyPool[math.floor(xr() * #buyPool) + 1] end -- the big-ticket buys are rare
      local qty = it.base > 40000 and 1 or it.base > 5000 and pick({ 1, 2, 5 }) or pick({ 5, 10, 20, 20 })
      local mkt = hp(it, ago)
      local unit = math.max(1, math.floor(mkt * (0.78 + xr() * 0.17)))
      local rec = { itemName = it.name, itemID = it.id, link = linkOf(it), qty = qty, price = unit * qty, unit = unit,
        seller = pick(D.BUYERS), char = charPick() }
      if xr() < 0.34 then
        local lv = pick(LEVELS)
        rec.snipe = { score = lv[2], level = lv[1], why = { price = 40, history = 20 }, resell = math.floor(mkt),
          profit = math.floor(mkt * 0.95 - unit), cut = 0.05, ah = "faction", unit = unit }
      end
      local t = ago == 0 and NOW - xr() * 3600 * (k == 1 and 3 or 7) or NOW - ago * DAY - xr() * 14 * HOUR
      db.purchases[#db.purchases + 1] = stamp(rec, t, "Normal-Alliance")
    end
  end
  -- a few quick sales (and the stock bought for them earlier) in the last hours: Today and the session show sales
  for k = 1, 5 do
    local it = sellable[k]
    local t = NOW - (k <= 3 and 0.6 + k * 0.8 or 4.2 + k * 0.5) * HOUR
    local mkt = hp(it, 4)
    local unit = math.floor(mkt * (0.8 + xr() * 0.1))
    db.purchases[#db.purchases + 1] = stamp({ itemName = it.name, itemID = it.id, link = linkOf(it), qty = 10, price = unit * 10,
      unit = unit, seller = pick(D.BUYERS), char = MAIN[1] }, NOW - (3 + k) * DAY - xr() * 6 * HOUR, "Normal-Alliance")
    addPosting(it, 0, t, { force = true, stack = 5 })
  end
  table.sort(db.sales, function(a, b) return a.t < b.t end)
  table.sort(db.failures, function(a, b) return a.t < b.t end)
  table.sort(db.purchases, function(a, b) return a.t < b.t end)

  -- ### sessions, with the loot and the gold that belong to them
  local sr = D.newRng(c.seed + 5151)
  local function spick(t) return t[math.floor(sr() * #t) + 1] end
  db.sessions, db.loot = {}, {}
  local function addSession(char, startT, minutes)
    local stopT = math.min(startT + minutes * 60, NOW - 20)
    local farm = FARM[char]
    local s = { start = math.floor(startT), stop = math.floor(stopT), seen = math.floor(stopT), char = char, zones = {} }
    for _ = 1, between(1, 3) do
      local z = spick(farm.zones)
      local seen = false
      for _, e in ipairs(s.zones) do if e == z then seen = true end end
      if not seen then s.zones[#s.zones + 1] = z end
    end
    if sr() < 0.45 then s.played, s.playedLevel = between(40, 260) * HOUR, between(1, 40) * HOUR end
    db.sessions[#db.sessions + 1] = s
    local span = math.max(60, stopT - startT)
    for _ = 1, between(5, 13) do
      local id = spick(farm.ids)
      local l = LOOT[id]
      db.loot[#db.loot + 1] = { t = math.floor(startT + sr() * span), char = char, itemID = id, qty = between(l[1], l[2]),
        source = l[3], sourceName = l[4] }
    end
    for _ = 1, between(3, 8) do
      db.other[#db.other + 1] = stamp({ char = char, kind = "loot", amount = between(12, 950), source = spick(MOBS) },
        startT + sr() * span, "Normal-Alliance")
    end
    for _ = 1, between(0, 3) do
      db.other[#db.other + 1] = stamp({ char = char, kind = "quest", amount = between(40, 950) * 10 + between(0, 99), source = spick(QUESTS) },
        startT + sr() * span, "Normal-Alliance")
    end
    if sr() < 0.7 then
      db.other[#db.other + 1] = stamp({ char = char, kind = "vendor", amount = between(60, 2800), source = "Ruined Leather Scraps \195\151 " .. between(5, 40) },
        startT + sr() * span, "Normal-Alliance")
    end
    if sr() < 0.55 then
      db.other[#db.other + 1] = stamp({ char = char, kind = "repair", amount = -between(250, 2800), source = "Repair" },
        stopT - sr() * 120, "Normal-Alliance")
    end
    return s
  end
  local ORDER = { MAIN[1], MAIN[1], MAIN[1], MAIN[2], ALTS[1], ALTS[2], ALTS[3], MAIN[2] }
  for ago = 89, 1, -1 do
    local base = NOW - ago * DAY
    local roll = sr()
    local n = roll < 0.25 and 0 or roll < 0.78 and 1 or 2
    if n >= 1 then addSession(spick(ORDER), base - (12 + sr() * 3) * HOUR, between(30, 170)) end
    if n == 2 then addSession(spick(ORDER), base - (5 + sr() * 2) * HOUR, between(30, 150)) end
  end
  addSession(MAIN[2], NOW - 7.7 * HOUR, 130)        -- earlier today
  local live = addSession(MAIN[1], NOW - 3.5 * HOUR, 300) -- the session that is running (login continues it)
  live.zones = { "Stormwind City", "Winterspring" }
  live.played, live.playedLevel = 214 * HOUR, 2 * HOUR
  table.sort(db.other, function(a, b) return a.t < b.t end)

  -- ### the loot's capture fields (FAL-289, FAL-71), for the Farming tab: zone, subzone, source GUID, gather kind, the
  -- mob's level and the instance flag. Its own random stream: the records, their times and values stay as they were.
  table.sort(db.loot, function(a, b) return a.t < b.t end)
  local lr = D.newRng(c.seed + 7373)
  local function lpick(t) return t[math.floor(lr() * #t) + 1] end
  local HERB_IDS = { [13463] = true, [13465] = true, [13466] = true, [8838] = true, [13464] = true, [13467] = true, [8836] = true, [8831] = true }
  local ORE_IDS = { [10620] = true, [7911] = true, [3858] = true, [2772] = true, [12363] = true }
  local CLOTH_IDS = { [14047] = true, [4306] = true, [4338] = true, [2592] = true, [2589] = true }
  local SKIN_IDS = { [8170] = true, [15417] = true, [8154] = true, [4234] = true }
  local PLACES = {
    herb = { { "Felwood", { "Jadefire Glen", "Shatter Scar Vale", "Irontree Woods" } }, { "Winterspring", { "Frostfire Hot Springs", "Everlook", "Owl Wing Thicket" } },
      { "Un'Goro Crater", { "Fire Plume Ridge", "Golakka Hot Springs" } }, { "Eastern Plaguelands", { "Plaguewood", "Corin's Crossing" } } },
    ore = { { "Burning Steppes", { "Dreadmaul Rock", "Ruins of Thaurissan" } }, { "Searing Gorge", { "The Cauldron" } },
      { "Blasted Lands", { "Dreadmaul Hold", "Serpent's Coil" } } },
    chest = { { "Tanaris", { "Lost Rigger Cove" } }, { "Stranglethorn Vale", { "Booty Bay" } } },
  }
  local MOB_AT = { -- name -> { zone, level, instance }
    ["Scarlet Crusader"] = { "Tirisfal Glades", 38, true }, ["Venture Co. Mercenary"] = { "Stranglethorn Vale", 40 },
    ["Defias Pillager"] = { "Westfall", 16 }, ["Rotting Ghoul"] = { "Eastern Plaguelands", 54 }, ["Defias Bandit"] = { "Westfall", 11 },
    ["Un'Goro Stomper"] = { "Un'Goro Crater", 52 }, Devilsaur = { "Un'Goro Crater", 54 }, ["Scorpid Worker"] = { "Tanaris", 44 },
    ["Thunderhawk Cloudscraper"] = { "The Barrens", 19 }, Prowler = { "Alterac Mountains", 33 }, ["Winter Wolf"] = { "Winterspring", 55 },
    ["Dark Iron Dwarf"] = { "Blackrock Depths", 52, true },
  }
  local spot, corpse, nodeN = {}, {}, 0
  for _, r in ipairs(db.loot) do
    local kind = HERB_IDS[r.itemID] and "herb" or ORE_IDS[r.itemID] and "ore" or r.source == "container" and "chest" or nil
    if kind then
      local s = spot[r.char .. kind]
      if not s or r.t - s.t > 2 * HOUR or lr() < 0.2 then -- a new farming spot every while
        local p = lpick(PLACES[kind])
        s = { zone = p[1], subs = p[2] }
      end
      s.t = r.t
      spot[r.char .. kind] = s
      nodeN = nodeN + 1
      r.zone, r.subzone, r.gather = s.zone, lpick(s.subs), kind
      r.guid = "GameObject-0-1-0-1-" .. (180000 + nodeN % 97) .. "-" .. nodeN
    elseif r.source == "mob" and r.sourceName then
      local m = MOB_AT[r.sourceName]
      local cp = corpse[r.char .. r.sourceName]
      if not cp or r.t - cp.t > 90 or lr() < 0.55 then -- a new corpse, else another item of the last one
        nodeN = nodeN + 1
        cp = { guid = "Creature-0-1-0-1-" .. (3000 + nodeN % 89) .. "-" .. nodeN }
      end
      cp.t = r.t
      corpse[r.char .. r.sourceName] = cp
      r.guid, r.zone = cp.guid, m and m[1] or nil
      r.level, r.inst = m and m[2] or nil, m and m[3] or nil
      r.gather = CLOTH_IDS[r.itemID] and "cloth" or SKIN_IDS[r.itemID] and "skin" or nil
    end
  end

  -- ### other gold: mail, trades, transfers between the characters, vendors, taxis, trainers, respecs
  local orx = D.newRng(c.seed + 6262)
  local function opick(t) return t[math.floor(orx() * #t) + 1] end
  local function obetween(lo, hi) return lo + math.floor(orx() * (hi - lo + 1)) end
  local FLIGHTS = { "Ironforge, Dun Morogh", "Menethil Harbor, Wetlands", "Southshore, Hillsbrad", "Gadgetzan, Tanaris", "Everlook, Winterspring" }
  local TRAINING = { "Artisan Alchemy", "Journeyman Mining", "Heavy Leather", "Expert Tailoring", "Mountain Silversage lore", "Apprentice Cooking" }
  local PLAYERS = { "Tharok", "Mirelle", "Gorund", "Ysolda", "Pippin", "Kaelen" }
  local function addOther(r, t) db.other[#db.other + 1] = stamp(r, t, "Normal-Alliance") end
  local ALLCH = { MAIN[1], MAIN[2], ALTS[1], ALTS[2], ALTS[3] }
  local function bare(ch) return (ch:gsub("%-.*$", "")) end
  for _ = 1, 150 do
    local t = NOW - orx() * 89 * DAY
    local char = charPick()
    local roll = orx()
    if roll < 0.2 then
      addOther({ char = char, kind = "mail", amount = obetween(5, 90) * 10000, source = opick(PLAYERS) .. ": " .. opick({ "Gold for the herbs", "Payment for the flasks", "Thanks for the bars" }) }, t)
    elseif roll < 0.32 then
      addOther({ char = char, kind = "mail", amount = -obetween(30, 60), source = "Postage to " .. opick(PLAYERS) }, t)
    elseif roll < 0.5 then
      addOther({ char = char, kind = "trade", source = opick(PLAYERS), itemCount = obetween(1, 3), amount = (orx() < 0.5 and 1 or -1) * obetween(2, 70) * 10000 }, t)
    elseif roll < 0.72 then -- gold and goods moved between our own characters
      local other = opick(ALLCH)
      if other == char then other = char == MAIN[1] and MAIN[2] or MAIN[1] end
      if orx() < 0.65 then
        addOther({ char = char, kind = "mail", amount = obetween(10, 200) * 10000, source = bare(other) .. ": " .. opick({ "Gold for bags", "Profits to bank", "Mats money" }) }, t)
      else
        addOther({ char = char, kind = "trade", source = bare(other), itemCount = obetween(1, 3), amount = (orx() < 0.5 and 1 or -1) * obetween(5, 120) * 10000 }, t)
      end
    elseif roll < 0.84 then
      addOther({ char = char, kind = "taxi", amount = -obetween(150, 2400), source = opick(FLIGHTS) }, t)
    elseif roll < 0.94 then
      addOther({ char = char, kind = "trainer", amount = -obetween(100, 24000), source = opick(TRAINING) }, t)
    else
      addOther({ char = char, kind = "vendor", amount = obetween(200, 6000), source = opick({ "Grey Fang", "Ruined Leather Scraps", "Coarse Stone", "Linen Cloth" }) .. " \195\151 " .. obetween(2, 60) }, t)
    end
  end
  addOther({ char = MAIN[1], kind = "respec", amount = -500000, source = "Talent respec" }, NOW - 41 * DAY)
  addOther({ char = ALTS[1], kind = "respec", amount = -500000, source = "Talent respec" }, NOW - 13 * DAY)
  addOther({ char = MAIN[2], kind = "other", amount = 148000, source = "Unexplained (restricted)" }, NOW - 19 * DAY)
  addOther({ char = ALTS[2], kind = "other", amount = -63000, source = "Unexplained (restricted)" }, NOW - 6 * DAY)
  addOther({ char = MAIN[1], kind = "other", amount = -400000, source = "Unattributed", detail = "Zorvash Hellmane" }, NOW - 27 * DAY)
  addOther({ char = ALTS[1], kind = "other", amount = -250000, source = "Unattributed", detail = "Bank" }, NOW - 9 * DAY)
  addOther({ char = MAIN[2], kind = "other", amount = 35000, source = "Unattributed" }, NOW - 3 * DAY)
  -- a few more in the last hours, so today and the current session have other gold too
  addOther({ char = MAIN[1], kind = "mail", amount = 350000, source = "Mirelle: Gold for the herbs" }, NOW - 52 * 60)
  addOther({ char = MAIN[1], kind = "trade", source = "Gorund", itemCount = 2, amount = 120000 }, NOW - 33 * 60)
  addOther({ char = MAIN[1], kind = "mail", amount = 600000, source = "Cassiel: Gold for bags" }, NOW - 95 * 60)
  addOther({ char = MAIN[1], kind = "taxi", amount = -1450, source = "Everlook, Winterspring" }, NOW - 160 * 60)
  addOther({ char = MAIN[2], kind = "trainer", amount = -9200, source = "Heavy Leather" }, NOW - 6 * HOUR)
  addOther({ char = ALTS[3], kind = "mail", amount = 210000, source = "Ysolda: Payment for the flasks" }, NOW - 5.2 * HOUR)
  table.sort(db.other, function(a, b) return a.t < b.t end)

  -- ### AH visits: one per run of postings by one character
  local all = {}
  for _, p in pairs(db.postings) do all[#all + 1] = p end
  table.sort(all, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  db.ahVisits = {}
  local byChar = {}
  for _, p in ipairs(all) do
    local v = byChar[p.char]
    if v and p.t - v.stop < 25 * 60 and v.ah == p.ah then
      v.stop = math.min(NOW - 60, p.t + 3 * 60)
    else
      v = { t = p.t - 4 * 60, stop = math.min(NOW - 60, p.t + 8 * 60), char = p.char, house = p.house, ah = p.ah }
      db.ahVisits[#db.ahVisits + 1] = v
      byChar[p.char] = v
    end
  end
  table.sort(db.ahVisits, function(a, b) return a.t < b.t end)

  -- ### cached recipes, crafts, craft stock, skill, cooldowns
  db.recipes, db.crafts, db.profSkill, db.cooldowns = {}, {}, {}, {}
  local cx = D.newRng(c.seed + 7373)
  for _, r in ipairs(RECIPES) do
    local rec = { n = r[2], o = r[3], q = r[4], p = r[5], r = r[7], th = r[9], su = r[5] == "Alchemy" and 1 or nil }
    if r[8] then rec.cd = true end
    db.recipes[r[1]] = rec
    for _ = 1, r[10] do
      local ago = math.floor(cx() ^ 1.4 * 60)
      local count = 1 + math.floor(cx() * 4)
      local reagents = {}
      for _, e in ipairs(r[7]) do reagents[#reagents + 1] = { e[1], e[2] * count } end
      local t = ago == 0 and NOW - cx() * 3 * HOUR or NOW - ago * DAY - cx() * 10 * HOUR
      db.crafts[#db.crafts + 1] = { t = math.floor(t), char = r[6], recipeID = r[1], itemID = r[3], qty = count * r[4], reagents = reagents }
    end
  end
  table.sort(db.crafts, function(a, b) return a.t < b.t end)
  db.profSkill = {
    [MAIN[1]] = { Herbalism = { cur = 300, max = 300, t = NOW - DAY }, Cooking = { cur = 168, max = 225, t = NOW - 3 * DAY },
      Engineering = { cur = 142, max = 225, t = NOW - 9 * DAY }, Enchanting = { cur = 296, max = 300, t = NOW - 2 * DAY } },
    [MAIN[2]] = { Leatherworking = { cur = 262, max = 300, t = NOW - 2 * DAY }, Skinning = { cur = 300, max = 300, t = NOW - 5 * DAY } },
    [ALTS[1]] = { Alchemy = { cur = 300, max = 300, t = NOW - DAY }, Herbalism = { cur = 300, max = 300, t = NOW - 4 * DAY } },
    [ALTS[2]] = { Mining = { cur = 274, max = 300, t = NOW - DAY }, Blacksmithing = { cur = 215, max = 225, t = NOW - 6 * DAY } },
    [ALTS[3]] = { Tailoring = { cur = 268, max = 300, t = NOW - 3 * DAY }, Enchanting = { cur = 180, max = 225, t = NOW - 11 * DAY } },
  }
  db.cooldowns = {
    [ALTS[1]] = { [17187] = { name = "Transmute: Arcanite", readyAt = NOW + 17 * HOUR }, -- the transmutes share one cooldown
      [11479] = { name = "Transmute: Iron to Gold", readyAt = NOW + 17 * HOUR }, [11480] = { name = "Transmute: Mithril to Truesilver", readyAt = NOW + 17 * HOUR } },
    [ALTS[3]] = { [18560] = { name = "Mooncloth", readyAt = NOW + 3 * DAY + 4 * HOUR } },
    [MAIN[2]] = { [19566] = { name = "Salt Shaker", readyAt = NOW - 2 * DAY } },
  }
  db.canDE = { [MAIN[1]] = true, [ALTS[3]] = true, [MAIN[2]] = false, [ALTS[1]] = false, [ALTS[2]] = false }

  -- ### disenchants measured by the Aldric (casts per item level band)
  db.destroys = {}
  local dx = D.newRng(c.seed + 8484)
  local function dpick(t) return t[math.floor(dx() * #t) + 1] end
  local function yield(il)
    local out
    if il <= 25 then out = { { 10940, 1 + math.floor(dx() * 2) } }; if dx() < 0.35 then out[2] = { dx() < 0.5 and 10938 or 10998, 1 } end
    elseif il <= 35 then out = { { 11083, 1 + math.floor(dx() * 3) } }; if dx() < 0.45 then out[2] = { 10939, 1 } end
    elseif il <= 45 then out = { { 11137, 1 + math.floor(dx() * 3) } }; if dx() < 0.4 then out[2] = { 11134, 1 } end; if dx() < 0.08 then out[#out + 1] = { 11138, 1 } end
    elseif il <= 55 then out = { { 11176, 2 + math.floor(dx() * 3) } }; if dx() < 0.4 then out[2] = { dx() < 0.5 and 11135 or 11174, 1 } end; if dx() < 0.1 then out[#out + 1] = { 11139, 1 } end
    else out = { { 16204, 2 + math.floor(dx() * 3) } }; if dx() < 0.45 then out[2] = { dx() < 0.5 and 11175 or 16202, 1 } end; if dx() < 0.12 then out[#out + 1] = { 14343, 1 } end end
    return out
  end
  local DE_SRC = {}
  -- no casts in the band of the Raider Shortsword (item level 21): its row stays a table estimate
  for _, g in ipairs(D.X_GEAR) do if g[4] == 2 and byId[g[2]].ilvl and math.floor(byId[g[2]].ilvl / 5) ~= 4 then DE_SRC[#DE_SRC + 1] = byId[g[2]] end end
  for i = 1, 90 do
    local it = DE_SRC[(i - 1) % #DE_SRC + 1]
    local ago = math.floor(dx() * 70)
    db.destroys[#db.destroys + 1] = { t = math.floor(NOW - ago * DAY - dx() * 10 * HOUR), method = "de", srcItemID = it.id, srcQty = 1,
      results = yield(it.ilvl), q = it.quality, il = it.ilvl }
  end
  table.sort(db.destroys, function(a, b) return a.t < b.t end)

  -- ### candles: our own prices for every item we sell, and Blackwater for some
  local cdx = D.newRng(c.seed + 9595)
  local function candleOf(i, ago, prem)
    local h = D.hist[i.key or tostring(i.id)]
    local e = h[#h - ago]
    local o = e.minSeen + (e.maxSeen - e.minSeen) * cdx()
    local cl = e.minSeen + (e.maxSeen - e.minSeen) * cdx()
    return { o = math.floor(o * prem), h = math.floor(e.maxSeen * prem), l = math.floor(e.minSeen * prem), c = math.floor(cl * prem),
      n = 3 + math.floor(cdx() * 4), a = e.available }
  end
  local homeItems = {}
  for _, i in ipairs(c.sold) do homeItems[#homeItems + 1] = i end
  for _, i in ipairs(sellable) do homeItems[#homeItems + 1] = i end
  for _, i in ipairs(homeItems) do
    local key = tostring(i.id)
    if not db.candles[key] then
      local byDay = {}
      for ago = 30, 0, -1 do byDay[today - ago] = candleOf(i, ago, 1) end
      db.candles[key] = byDay
    else
      db.candles[key][today] = db.candles[key][today] or candleOf(i, 0, 1)
    end
  end
  db.candlesBW = {}
  for k = 1, math.min(16, #homeItems) do
    local i = homeItems[(k * 3) % #homeItems + 1]
    local key = tostring(i.id)
    if not db.candlesBW[key] then
      local prem = k % 5 == 0 and 0.9 or 1.06 + (k % 4) * 0.05
      local byDay = {}
      for ago = 14, 0, -1 do
        if cdx() < 0.7 then byDay[today - ago] = candleOf(i, ago, prem) end
      end
      byDay[today - 1], byDay[today - 3] = candleOf(i, 1, prem), candleOf(i, 3, prem)
      db.candlesBW[key] = byDay
    end
  end

  -- ### snapshots of the other characters: gold, worth, holdings
  local gx = D.newRng(c.seed + 4141)
  local startGold = { [ALTS[1]] = 310, [ALTS[2]] = 95, [ALTS[3]] = 140 }
  local startWorth = { [ALTS[1]] = 90, [ALTS[2]] = 45, [ALTS[3]] = 70 }
  for _, ch in ipairs(ALTS) do
    local g, days = startGold[ch] * 10000, {}
    for ago = 89, 0, -1 do
      g = math.max(10000, g + math.floor((gx() - 0.42) * 2500 * 100))
      days[unixToday - ago] = g
    end
    db.gold[ch] = days
    local w, wd = startWorth[ch] * 10000, {}
    for ago = 89, 0, -1 do
      w = math.max(10000, w + math.floor((gx() - 0.45) * 25 * 10000))
      wd[unixToday - ago] = w
    end
    db.worth[ch] = wd
  end
  local holdIds = {
    [ALTS[1]] = { 13463, 13465, 13466, 13467, 13452, 13446, 13454, 12360, 12363, 18256 },
    [ALTS[2]] = { 10620, 7911, 3858, 12359, 6037, 3860, 3857, 2772 },
    [ALTS[3]] = { 14047, 14048, 14341, 4338, 14342, 14046, 14256, 4306 },
    [MAIN[2]] = { 8170, 15417, 8154, 4234, 15564, 2934 },
  }
  -- A fixed order: the draws below come from one stream, so pairs() (LuaJIT's order changes between runs) would give
  -- each character different holdings from run to run.
  for _, ch in ipairs({ MAIN[2], ALTS[3], ALTS[2], ALTS[1] }) do
    local ids = holdIds[ch]
    local inv = db.inv[ch] or { bags = {}, bank = {}, mail = {}, t = {} }
    for _, id in ipairs(ids) do
      inv.bags[id] = (inv.bags[id] or 0) + between(2, 30)
      if gx() < 0.6 then inv.bank[id] = (inv.bank[id] or 0) + between(8, 90) end
      if gx() < 0.15 then inv.mail[id] = (inv.mail[id] or 0) + between(1, 8) end
    end
    inv.free = between(6, 30)
    inv.t.bags, inv.t.bank, inv.t.mail, inv.t.free = NOW - between(1, 40) * HOUR, NOW - between(1, 5) * DAY, NOW - between(1, 3) * DAY, NOW - 3 * HOUR
    db.inv[ch] = inv
  end
  -- Only one alt has today's category breakdown (Inventory.RecordWorth); the richer characters above it in Stats >
  -- Characters show "?" there, and its amounts under a gold read as two units ("95s 74c").
  local alt = ALTS[3]
  local parts = { t = NOW, gear = 9574, other = 7459, cons = 0 }
  parts.mat = db.worth[alt][unixToday] - parts.gear - parts.other
  db.inv[alt].worth = parts

  -- A long-named batch bought last month is still in the bank and tops the aging-stock suggestions. It puts the main
  -- character's stock over a thousand gold: 4-digit gold in Stats > Capital.
  local stock, qty = byId[13458], 200
  db.inv[MAIN[1]].bank[stock.id] = qty
  db.purchases[#db.purchases + 1] = stamp({ itemID = stock.id, itemName = stock.name, link = linkOf(stock),
    char = MAIN[1], qty = qty, unit = stock.base, price = stock.base * qty, ah = "faction" }, NOW - 45 * DAY, "Normal-Alliance")
  -- the same potions on an alt with little else, bought with them: over 100 days to turn at their sell rate (3-digit days)
  local slowQty = 320
  db.inv[ALTS[2]].bank[stock.id] = slowQty
  db.purchases[#db.purchases + 1] = stamp({ itemID = stock.id, itemName = stock.name, link = linkOf(stock),
    char = ALTS[2], qty = slowQty, unit = stock.base, price = stock.base * slowQty, ah = "faction" }, NOW - 45 * DAY, "Normal-Alliance")

  do -- the current character carries the bags the mock client has
    local inv = db.inv[MAIN[1]]
    inv.bags = bagCounts()
    inv.free = 0
    for bag = 0, 3 do inv.free = inv.free + (C_Container.GetContainerNumFreeSlots(bag)) end
    inv.t.bags, inv.t.free = NOW - 20 * 60, NOW - 20 * 60
    -- expired auctions of the last days sit in the mailbox (the Plan offers to relist them)
    inv.mail = {}
    local mails = {}
    for i = #db.failures, 1, -1 do
      local f = db.failures[i]
      if f.kind == "expired" and f.char == MAIN[1] and f.t > NOW - 10 * DAY and not inv.mail[f.itemID] and #mails < 5 then
        inv.mail[f.itemID] = f.qty
        mails[#mails + 1] = { s = "Auction expired: " .. f.itemName, f = "Stormwind Auction House", n = 1, m = 0,
          x = f.t + 30 * DAY, k = "expired", i = f.itemName }
      end
    end
    mails[#mails + 1] = { s = "Auction successful: Mooncloth", f = "Stormwind Auction House", n = 0, m = 1540000,
      x = NOW + 2 * DAY + 3 * HOUR, k = "sold", i = "Mooncloth" }
    mails[#mails + 1] = { s = "Gold for the herbs", f = "Mirelle", n = 0, m = 350000, x = NOW + 26 * HOUR }
    db.mailExpiry = { [MAIN[1]] = { t = NOW - 2 * HOUR, mails = mails } }
  end
  db.owned = {}
  for _, ch in ipairs({ MAIN[1], MAIN[2], ALTS[1], ALTS[2], ALTS[3] }) do
    local list = {}
    for _, p in ipairs(all) do
      if p.char == ch and p.state == "open" and #list < 14 then
        list[#list + 1] = { auctionID = p.auctionID, itemID = p.itemID, qty = p.qty, buyout = p.unit * p.qty,
          timeLeftSeconds = p.duration == 2 and (p.t + 24 * HOUR > NOW and 20 * HOUR or 6 * HOUR) or 12 * HOUR, status = 0 }
      end
    end
    db.owned[ch] = { t = NOW - 30 * 60, list = list }
  end

  -- FAL-583: Dense Stone held by three characters across the bags, the bank, the mail and the AH, and their
  -- classes (names in class colours, class icons).
  db.classes = { [MAIN[1]] = "DRUID", [MAIN[2]] = "MAGE", [ALTS[1]] = "PRIEST", [ALTS[2]] = "WARRIOR", [ALTS[3]] = "ROGUE" }
  do
    local it = byId[12365]
    local function hold(ch, bags, bank, mail)
      local inv = db.inv[ch]
      inv.bags[it.id], inv.bank[it.id], inv.mail[it.id] = bags > 0 and bags or nil, bank > 0 and bank or nil, mail > 0 and mail or nil
    end
    local function post(ch, qty)
      local p = stamp({ itemID = it.id, link = linkOf(it), itemName = it.name, qty = qty, unit = it.base, duration = 2,
        deposit = 1, state = "open", remaining = qty, char = ch, auctionID = 900000 + qty, mkt = it.base, ah = "faction" },
        NOW - 2 * HOUR, "Normal-Alliance")
      db.postings[p.id] = p
    end
    hold(MAIN[1], 4, 2, 1); post(MAIN[1], 3)
    hold(MAIN[2], 2, 11, 3)
    hold(ALTS[1], 0, 5, 0); post(ALTS[1], 6)
  end

  -- ### settings the pages read
  local s = db.settings
  s.goldGoal = 2500 * 10000
  s.phaseMarkers = { { id = "u1", t = utcMidnight(2026, 11, 10), label = "Phase 2: Dire Maul and Zul'Gurub patch" },
    { id = "u2", t = utcMidnight(2027, 1, 2), label = "Server restart week, flask prices spiked" },
    -- enough markers that the Phases list has to move down under them (the layout sweep, AHL-169)
    { id = "u3", t = utcMidnight(2026, 11, 24), label = "Holiday event start" },
    { id = "u4", t = utcMidnight(2026, 12, 8), label = "Guild started farming Blackrock" },
    { id = "u5", t = utcMidnight(2026, 12, 15), label = "New raid tier gear prices" },
    { id = "u6", t = utcMidnight(2026, 12, 22), label = "Arcanite transmute cooldown change" } }
  s.watchGroups = {
    { id = "ungrouped", name = "Ungrouped", items = { "2589", "14047", "13446", "12359" } },
    { id = "g1", name = "Flask herbs", items = { "13463", "13465", "13466", "13467", "8838", "13464", "13468" } },
    { id = "g2", name = "Bars and ore", items = { "12359", "10620", "3860", "3858", "6037", "7911", "12360", "12363" } },
    { id = "g3", name = "Raid prep", items = { "13446", "13452", "13444", "9206", "13454", "13510", "13511" } },
    { id = "g4", name = "Cloth and bags", items = { "14047", "14048", "4338", "4306", "14046", "14342" } },
  }
  db.sniper = {
    { itemID = 13463, mode = "pct", pct = 0.7 }, { itemID = 13465, mode = "pct", pct = 0.65 }, { itemID = 13466, mode = "pct", pct = 0.7 },
    { itemID = 14047, mode = "pct", pct = 0.75 }, { itemID = 13468, mode = "max", max = 1100000 }, { itemID = 12360, mode = "pct", pct = 0.8 },
    { itemID = 13446, mode = "max", max = 16000 }, { itemID = 14342, mode = "pct", pct = 0.78 }, { itemID = 12359, mode = "pct", pct = 0.8 },
  }
  db.tags = {
    ["Flask supplies"] = { ["13463"] = true, ["13465"] = true, ["13466"] = true, ["13467"] = true, ["8838"] = true, ["13464"] = true },
    ["Alchemy"] = { ["13452"] = true, ["13446"] = true, ["13454"] = true, ["3928"] = true, ["13444"] = true, ["9206"] = true },
    ["Bars"] = { ["12359"] = true, ["3860"] = true, ["6037"] = true, ["3575"] = true, ["12360"] = true },
    ["Tailoring"] = { ["14047"] = true, ["14048"] = true, ["4338"] = true, ["14046"] = true, ["14342"] = true, ["4306"] = true },
  }
  db.costOverrides = { ["13468"] = 1150000, ["13467"] = 6500, ["14256"] = 21000 }

  -- the session start before this login ("since last login"): two days ago
  db.sessionStart = NOW - 52 * HOUR
  local alts = tonumber(PG.alts)
  if alts and alts > 5 then addAlts(db, c, math.floor(alts)) end
end

-- After the login events the session started "now"; the fake player has actually been on for 3.5 hours,
-- so Session, Today and "since last login" have records to show.
function D.afterLogin()
  local db = AHLEDGER_DB
  if not db then return end
  db.sessionStart = PG.BASE - 3.5 * HOUR
  FAL.Data.Changed()
end

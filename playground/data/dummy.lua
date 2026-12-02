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
  { 3860, "Mithril Bar", 1, 4400, 1 }, { 12359, "Thorium Bar", 1, 9800, 1 },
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

local byId = {}
for _, it in ipairs(ITEMS) do byId[it[1]] = { id = it[1], name = it[2], quality = it[3], base = it[4], sold = it[5] == 1 } end
for _, g in ipairs(GEAR) do byId[g[2]] = byId[g[2]] or { id = g[2], name = g[3], quality = g[4], base = g[5], gear = true } end
for id, gi in pairs(GEAR_INFO) do byId[id].ilvl, byId[id].classID = gi[1], gi[2] end
for _, e in ipairs(DE_EXTRA) do byId[e[2]] = { id = e[2], name = e[3], quality = e[4], base = e[5], gear = e[6] ~= nil, ilvl = e[6], classID = e[7] } end
for _, it in ipairs(ITEMS) do -- item class: consumables 0, the rest trade goods 7 (gear below has its own)
  byId[it[1]].classID = (it[2]:find("Potion") or it[2]:find("Elixir")) and 0 or 7
end
function PG.itemInfo(id) return byId[id] end
local function linkOf(it)
  local c = ITEM_QUALITY_COLORS[it.quality].hex
  return c .. "|Hitem:" .. it.id .. "::::::::|h[" .. it.name .. "]|h|r"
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
    return i.name, linkOf(i), i.quality, i.ilvl, nil, nil, nil, nil, nil, nil, nil, i.classID
  end,
  -- Real client: file data id of the item's icon (accepts id, link or name); nil for unknown items.
  GetItemIconByID = function(x)
    if type(x) == "string" then
      local id = tonumber(x:match("item:(%d+)"))
      if not id then for _, it in pairs(byId) do if it.name == x then id = it.id end end end
      x = id
    end
    local i = type(x) == "number" and byId[x]
    return i and (130000 + (i.id * 37) % 9000) or nil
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
  GetItemLink = function() end, GetItemID = function() end,
}

-- ## mock Auction House search/buy API (Sniper): listings per item, some far below the item's base price
do
  local AH = C_AuctionHouse
  local FRACS = { 0.42, 0.58, 0.66, 0.95, 1.05, 1.2 }
  local function listings(id)
    local it = byId[id]
    local out = {}
    if not it then return out end
    for i, fr in ipairs(FRACS) do
      local unit = math.max(1, math.floor(it.base * fr * (1 + ((id * i) % 7 - 3) / 100)))
      local qty = it.gear and 1 or (3 + (id * i) % 18)
      out[i] = { auctionID = id * 100 + i, quantity = qty, unitPrice = unit, buyoutAmount = unit * qty, itemLink = linkOf(it) }
    end
    return out
  end
  local function later(sec, event, ...) local a = { ... }; C_Timer.After(sec, function() PG.fireEvent(event, unpack(a)) end) end
  AH.MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end
  AH.IsThrottledMessageSystemReady = function() return true end
  AH.SendSearchQuery = function(key)
    local it = byId[key.itemID]
    if it and it.gear then later(0.5, "ITEM_SEARCH_RESULTS_UPDATED", key) else later(0.5, "COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end
  end
  AH.GetNumCommoditySearchResults = function(id) return #listings(id) end
  AH.GetCommoditySearchResultInfo = function(id, i) return listings(id)[i] end
  AH.GetNumItemSearchResults = function(key) return #listings(key.itemID) end
  AH.GetItemSearchResultInfo = function(key, i) return listings(key.itemID)[i] end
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

-- ## mock Auctionator
local DAY = 86400
function D.day0() return PG.BASE - PG.BASE % DAY - 200 * DAY end
function D.today() return math.floor((PG.BASE - D.day0()) / DAY) end

D.shoppingLists = {}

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
  D.hist, D.cur, D.keys, D.dbCallbacks, D.scanCount = hist, cur, keys, {}, 0

  local db = {}
  for _, k in ipairs(keys) do db[k] = { m = cur[k] } end
  local Database = { db = db }
  function Database:GetPriceHistory(key)
    local h = hist[key]; if not h then return {} end
    local out = {}
    for i = #h, 1, -1 do local e = h[i]; out[#out + 1] = { rawDay = e.rawDay, minSeen = e.minSeen, maxSeen = e.maxSeen, available = e.available } end
    return out
  end
  function Database:GetPrice(key) return cur[key] end
  Auctionator = {
    API = { v1 = {
      GetAuctionPriceByItemID = function(caller, id) return cur[tostring(id)] end,
      RegisterForDBUpdate = function(caller, fn) D.dbCallbacks[#D.dbCallbacks + 1] = fn end,
      GetAuctionAgeByItemID = function() return 0 end,
      GetVendorPriceByItemID = function() return nil end,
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
      DeleteShoppingListItem = function(caller, name, item)
        local list = D.shoppingLists[name]
        assert(list, "DeleteShoppingListItem: no list " .. tostring(name))
        for i, v in ipairs(list) do if v == item then table.remove(list, i); return end end
        error("DeleteShoppingListItem: no such entry")
      end,
    } },
    Database = Database,
    Constants = { SCAN_DAY_0 = D.day0() },
    Config = { Options = { PRICE_HISTORY_DAYS = "price_history_days" }, Get = function() return 90 end },
    Utilities = { BasicDBKeyFromLink = function(link) return link and link:match("item:(%d+)") end },
    Tabs = { registered = {}, Register = function(spec) table.insert(Auctionator.Tabs.registered, spec) end },
    -- Selling tab selection: the event bus the AH panel's post hint listens on
    Selling = { Events = { BagItemClicked = "BagItemClicked" } },
    EventBus = { listeners = {}, Register = function(self, l, events) self.listeners[#self.listeners + 1] = l; return self end,
      Fire = function(self, _, ev, ...) for _, l in ipairs(self.listeners) do l:ReceiveEvent(ev, ...) end end },
  }
end

-- Nudge current prices, update today's history entry, then call the registered callbacks.
function D.fireScan()
  D.scanCount = D.scanCount + 1
  local rnd = newRng((D.seed or 1) * 977 + D.scanCount)
  local today = D.today()
  for _, k in ipairs(D.keys) do
    local p = math.max(1, math.floor(D.cur[k] * (1 + (rnd() - 0.5) * 0.06)))
    D.cur[k] = p
    Auctionator.Database.db[k].m = p
    local h = D.hist[k]
    local e = h[#h]
    if e.rawDay ~= today then e = { rawDay = today, minSeen = p, maxSeen = p, available = 50 }; h[#h + 1] = e end
    e.minSeen = math.min(e.minSeen, p); e.maxSeen = math.max(e.maxSeen, p)
    e.available = math.max(1, e.available + math.floor((rnd() - 0.5) * 20))
  end
  for _, cb in ipairs(D.dbCallbacks) do PG.safecall(cb) end
  PG.addChat("|cff999999[playground] fired Auctionator scan callbacks (" .. #D.dbCallbacks .. ")|r")
  PG.touch()
end

-- ## generated AHLEDGER_DB
local CHARS = { "Aldric-Stormrage", "Brynna-Stormrage" }
local BUYERS = { "Tharok", "Mirelle", "Gorund", "Ysolda", "Pippin", "Kaelen", "Doran", "Sylvie", "Halric", "Nym" }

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
    if ago == 0 then n = math.max(n, 3) end
    for _ = 1, n do
      local it = sold[math.floor(rnd() ^ 1.6 * #sold) + 1]
      local stack = it.base > 5000 and pick({ 1, 2, 3 }) or pick({ 5, 10, 20, 20 })
      local unit = math.max(1, math.floor(histPrice(it, ago) * (0.94 + rnd() * 0.18)))
      local t = ago == 0 and NOW - rnd() * 3 * 3600 or base - rnd() * 14 * 3600
      local char = rnd() < 0.78 and CHARS[1] or CHARS[2]
      local house = rnd() < 0.9 and "Stormrage-Alliance" or "Stormrage-Neutral"
      local deposit = math.max(1, math.floor(unit * stack * 0.04))
      local p = stamp({ itemID = it.id, link = linkOf(it), itemName = it.name, qty = stack, unit = unit, duration = 2,
        deposit = deposit, state = "open", remaining = stack, char = char, auctionID = 100000 + id,
        mkt = math.floor(histPrice(it, ago)) }, t, house)
      db.postings[p.id] = p
      local roll = rnd()
      local resolveT = t + (1 + rnd() * 19) * 3600
      if ago == 0 then resolveT = math.max(resolveT, NOW + 1800) end -- today's postings are still on the AH
      if resolveT > NOW then
        p.state = "open"
      elseif roll < 0.64 then
        p.state, p.remaining = "sold", 0
        local gross = unit * stack
        db.sales[#db.sales + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack, gross = gross,
          cut = math.floor(gross * 0.05 + 0.5), depositBack = deposit, buyer = pick(BUYERS), postingId = p.id,
          char = char }, resolveT, house)
      elseif roll < 0.84 then
        local t2 = math.min(NOW, t + 24 * 3600)
        p.state, p.remaining = "expired", 0
        db.failures[#db.failures + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack,
          kind = "expired", depositLost = deposit, postingId = p.id, char = char }, t2, house)
      elseif roll < 0.95 then
        p.state, p.remaining = "cancelled", 0
        db.failures[#db.failures + 1] = stamp({ itemName = it.name, itemID = it.id, link = p.link, qty = stack,
          kind = "cancelled", depositLost = deposit, postingId = p.id, char = char }, math.min(NOW, t + rnd() * 6 * 3600), house)
      else
        p.state = "open"
      end
      p.char = char
    end
    -- purchases
    if rnd() < 0.55 then
      local it = pick(bought)
      local qty = pick({ 5, 10, 20, 40 })
      local unit = math.max(1, math.floor(histPrice(it, ago) * (0.88 + rnd() * 0.16)))
      db.purchases[#db.purchases + 1] = stamp({ itemName = it.name, qty = qty, price = unit * qty, unit = unit,
        seller = pick(BUYERS), char = rnd() < 0.8 and CHARS[1] or CHARS[2] },
        ago == 0 and NOW - rnd() * 3600 or base - rnd() * 14 * 3600, "Stormrage-Alliance")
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
      r.id, r.t, r.house = id, math.floor(NOW - ago), "Stormrage-Alliance"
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
      r.id, r.t, r.house = id, math.floor(NOW - vrng() * 30 * 86400), "Stormrage-Alliance"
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
  -- a few cached recipes: one traded item made of two cheap ones
  for k = 1, math.min(8, #sold) do
    local a, b = bought[(k - 1) % #bought + 1], bought[k % #bought + 1]
    db.recipes[1000 + k] = { n = sold[k].name, o = sold[k].id, q = 1, p = "Alchemy",
      r = { { a.id, 2 + k % 3 }, { b.id, 1 + k % 2 } } }
  end
  -- craft stock targets (AHL-66): two kept items, one with extra crafts asked for
  db.craftStock = { [sold[1].id] = { keep = 40, recipe = 1001 }, [sold[2].id] = { keep = 5, recipe = 1002, extra = 300, extraT = NOW } }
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
  return db
end

-- (Re)generate everything for a seed: mock Auctionator, saved variables.
function D.generate(seed)
  D.seed = seed
  D.buildAuctionator(seed)
  AHLEDGER_DB = D.buildLedger(seed)
end

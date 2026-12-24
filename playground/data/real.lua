-- Real-data mode: the player's own SavedVariables (a snapshot made by scripts/fetch-saves.sh) instead of the generated
-- data. Opt-in: the playground with ?data=real, scripts/real_smoke.lua for the headless run. The save files are never
-- part of the repository (playground/data/real/ is git-ignored); nothing here names anything taken from them.
--
-- The files are read with io.open (raw bytes: Auctionator.lua holds binary strings), from PG.realDir, which the host sets:
-- "/real/" in the browser (app.js mounts the downloaded files there), the snapshot folder headless.
-- What the game client would supply is still mocked, but from the save: the logged-in character (the last one in the
-- ledger), its gold and bags, item names and vendor prices, the AH search API, and an Auctionator API that answers from
-- the real price database and shopping lists. What a save cannot tell stays unknown, as it is for an item the client
-- has not cached: no name, class or item level for an item no record names.
local PG = PG
local D = PG.data
local R = {}
PG.real = R

-- Files holding what the addon reads (the probe's own save is not read by anything).
R.FILES = { "AuctionatorGoblin.lua", "Auctionator.lua", "Journalator.lua", "Journalator_Statistics.lua" }
R.REQUIRED = { ["AuctionatorGoblin.lua"] = true, ["Auctionator.lua"] = true }
-- Auctionator counts price history days from 2020-01-01 00:00 UTC.
R.DAY0 = 1577836800
R.timings = {}
R.info = {}

local function readFile(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close()
  return s
end

local function dirOf(dir)
  dir = dir or PG.realDir or ""
  if dir ~= "" and dir:sub(-1) ~= "/" then dir = dir .. "/" end
  return dir
end

-- The save before the rename to AGB (AGB-709): a snapshot fetched from a PC still on the old add-on.
local OLD_FILE = "ForeverAuctionatorLedger.lua" -- rename-agb: keep

-- Whether the folder holds a ledger save.
function R.available(dir)
  for _, name in ipairs({ "AuctionatorGoblin.lua", OLD_FILE }) do
    local f = io.open(dirOf(dir) .. name, "rb")
    if f then f:close() return true end
  end
  return false
end

-- ## CBOR (Auctionator keeps its price database as 10000-entry CBOR chunks): unsigned and negative integers, byte and text
-- strings, arrays, maps, tags (skipped), booleans, null, floats.
local sbyte, ssub = string.byte, string.sub
local function cborDecode(s)
  local pos = 1
  local read
  local function len(ai)
    if ai < 24 then return ai end
    if ai == 24 then local v = sbyte(s, pos); pos = pos + 1; return v end
    if ai == 25 then local a, b = sbyte(s, pos, pos + 1); pos = pos + 2; return a * 256 + b end
    if ai == 26 then local a, b, c, d = sbyte(s, pos, pos + 3); pos = pos + 4; return ((a * 256 + b) * 256 + c) * 256 + d end
    if ai == 27 then
      local a, b, c, d, e, f, g, h = sbyte(s, pos, pos + 7); pos = pos + 8
      return ((((((a * 256 + b) * 256 + c) * 256 + d) * 256 + e) * 256 + f) * 256 + g) * 256 + h
    end
    error("cbor: bad length " .. ai)
  end
  local function float(a, e, m, ebits, mbits, bias)
    local v
    if e == 0 then v = m * 2 ^ (1 - bias - mbits)
    elseif e == 2 ^ ebits - 1 then v = m == 0 and math.huge or 0 / 0
    else v = (m + 2 ^ mbits) * 2 ^ (e - bias - mbits) end
    return a >= 128 and -v or v
  end
  function read()
    local b = sbyte(s, pos); pos = pos + 1
    local mt, ai = math.floor(b / 32), b % 32
    if mt == 0 then return len(ai)
    elseif mt == 1 then return -1 - len(ai)
    elseif mt == 2 or mt == 3 then local n = len(ai); local v = ssub(s, pos, pos + n - 1); pos = pos + n; return v
    elseif mt == 4 then local n = len(ai); local t = {}; for i = 1, n do t[i] = read() end; return t
    elseif mt == 5 then local n = len(ai); local t = {}; for _ = 1, n do local k = read(); t[k] = read() end; return t
    elseif mt == 6 then len(ai); return read()
    elseif ai == 20 then return false
    elseif ai == 21 then return true
    elseif ai == 22 or ai == 23 then return nil
    elseif ai == 25 then
      local a, c = sbyte(s, pos, pos + 1); pos = pos + 2
      return float(a, math.floor(a / 4) % 32, (a % 4) * 256 + c, 5, 10, 15)
    elseif ai == 26 then
      local a, c, d, f = sbyte(s, pos, pos + 3); pos = pos + 4
      return float(a, (a % 128) * 2 + math.floor(c / 128), ((c % 128) * 256 + d) * 256 + f, 8, 23, 127)
    elseif ai == 27 then
      local a, c, d, f, g, h, i, j = sbyte(s, pos, pos + 7); pos = pos + 8
      return float(a, (a % 128) * 16 + math.floor(c / 16), ((((((c % 16) * 256 + d) * 256 + f) * 256 + g) * 256 + h) * 256 + i) * 256 + j, 11, 52, 1023)
    end
    error("cbor: unsupported byte " .. b)
  end
  return read()
end

-- ## loading the saves --------------------------------------------------------------------------------------------
local function timed(name, fn, ...)
  local t0 = os.clock()
  local a, b = fn(...)
  R.timings[name] = (R.timings[name] or 0) + (os.clock() - t0)
  return a, b
end

-- The ledger save and its meta: AGB_DB and AGB_META (the names the .toc lists).
local function ledgerDB() return type(AGB_DB) == "table" and AGB_DB or nil end
local function ledgerMeta() return type(AGB_META) == "table" and AGB_META or nil end

-- Runs the save files in the global environment, as the client does before the addons start. Returns true, or false and
-- a message (a missing folder or ledger save, a file that does not parse).
function R.load(dir)
  dir = dirOf(dir)
  if not R.available(dir) then return false, "no AuctionatorGoblin.lua in " .. (dir ~= "" and dir or "the current folder") end
  for _, name in ipairs(R.FILES) do
    local src = readFile(dir .. name) or (name == "AuctionatorGoblin.lua" and readFile(dir .. OLD_FILE)) or nil
    if not src then
      if R.REQUIRED[name] then return false, "missing " .. name end
    else
      local fn, err = timed("parse " .. name, PG.loadstring, src, "@" .. name)
      if not fn then return false, name .. " does not parse: " .. tostring(err) end
      local ok, e = pcall(timed, "run " .. name, fn)
      if not ok then return false, name .. " failed to run: " .. tostring(e) end
    end
  end
  -- A save under the old names moves to the new ones, as Core/Rename.lua does at the first login.
  if AGB_DB == nil and AHLEDGER_DB ~= nil then -- rename-agb: keep
    AGB_DB, AGB_META, AGB_BAK = AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK -- rename-agb: keep
    AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK = nil, nil, nil -- rename-agb: keep
  end
  if not ledgerDB() then return false, "AuctionatorGoblin.lua holds no ledger save" end
  return true
end

-- ## the logged-in character --------------------------------------------------------------------------------------
-- The last character the ledger saw ("Name-Realm"), its realm and faction (the house of its records is "Realm-Faction").
-- Forever's realm string is the ruleset: a save from before AGB-593 can name the last character "First-Surname" (the
-- surname answered as the realm), which the client answers as "First Surname" on the saved ruleset (db.lastRuleset).
local RULESETS = { Normal = true, PvP = true, RP = true, RPPvP = true, Hardcore = true }
local function identity(db)
  local char, realm = db.lastChar, db.lastRealm
  if type(char) ~= "string" or type(realm) ~= "string" then
    for k in pairs(db.gold or {}) do
      if type(k) == "string" then char, realm = k, k:match("%-([^-]+)$"); break end
    end
  end
  assert(type(char) == "string", "the ledger save names no character")
  local name = char:match("^(.*)%-" .. (realm or ""):gsub("%p", "%%%0") .. "$") or char
  if realm and not RULESETS[realm] and RULESETS[db.lastRuleset] and not name:find(" ", 1, true) then
    name, realm = name .. " " .. realm, db.lastRuleset
  end
  local faction, seen = "Alliance", {}
  for _, list in ipairs({ db.sales, db.purchases }) do
    for _, r in ipairs(list or {}) do
      local f = type(r.house) == "string" and r.house:match("%-(%a+)$")
      if f then seen[f] = (seen[f] or 0) + 1 end
    end
  end
  local best = 0
  for f, n in pairs(seen) do if n > best then faction, best = f, n end end
  return char, name, realm or "Normal", faction
end

local function latestGold(db, char)
  local days, bestDay, gold = db.gold and db.gold[char], -1, 0
  for d, g in pairs(days or {}) do if type(d) == "number" and d > bestDay then bestDay, gold = d, g end end
  return gold
end

-- The save's most recent write (the ledger's meta record), else its newest record.
local function savedAt(db)
  local meta = ledgerMeta() and ledgerMeta().t
  if type(meta) == "number" then return meta end
  local t = 0
  for _, list in ipairs({ db.sales, db.purchases, db.failures, db.other }) do
    for _, r in ipairs(list or {}) do if type(r.t) == "number" and r.t > t then t = r.t end end
  end
  return t > 0 and t or PG.BASE
end

-- ## item names, from what the saves carry ------------------------------------------------------------------------
local QUALITY_OF_COLOR = { ["9d9d9d"] = 0, ffffff = 1, ["1eff00"] = 2, ["0070dd"] = 3, a335ee = 4, ff8000 = 5, e6cc80 = 6 }
local function keyId(key)
  return type(key) == "string" and tonumber(key:match("^(%d+)$") or key:match("^%a+:(%d+)")) or nil
end

-- items[id] = { id, name, quality } from item links anywhere in the tables, and from records carrying an item name next
-- to an item id or a db key. Returns items and a name -> id index.
local function harvestNames(roots)
  local items, byName, seen = {}, {}, {}
  local function note(id, name, quality)
    if not (id and name) or name == "" then return end
    local it = items[id]
    if not it then it = { id = id, name = name, quality = quality or 1 }; items[id] = it; byName[name] = byName[name] or id
    elseif quality then it.quality = quality end
  end
  local function links(s)
    for color, id, name in s:gmatch("|c%x%x(%x%x%x%x%x%x)|Hitem:(%d+)[^|]*|h%[([^%]]+)%]|h") do
      note(tonumber(id), name, QUALITY_OF_COLOR[color:lower()])
    end
    for id, name in s:gmatch("|Hitem:(%d+)[^|]*|h%[([^%]]+)%]|h") do note(tonumber(id), name) end
  end
  local function walk(t)
    if seen[t] then return end
    seen[t] = true
    local nm = rawget(t, "itemName")
    if type(nm) == "string" then note(tonumber(rawget(t, "itemID")) or keyId(rawget(t, "key")), nm) end
    for k, v in pairs(t) do
      if type(k) == "string" and k:find("|Hitem:", 1, true) then links(k) end
      local tv = type(v)
      if tv == "string" then
        if v:find("|Hitem:", 1, true) then links(v) end
      elseif tv == "table" then walk(v) end
    end
  end
  for _, root in ipairs(roots) do if type(root) == "table" then walk(root) end end
  return items, byName
end

-- ## Auctionator's price database ---------------------------------------------------------------------------------
-- The realm table of AUCTIONATOR_PRICE_DATABASE for this character: "<realm> <faction>" when it exists, else the only realm.
local function realmTable(realm, faction)
  local all = type(AUCTIONATOR_PRICE_DATABASE) == "table" and AUCTIONATOR_PRICE_DATABASE or {}
  local want = realm .. " " .. faction
  if type(all[want]) == "table" then return all[want], want end
  local only, n = nil, 0
  for k, v in pairs(all) do if type(v) == "table" then only, n = k, n + 1 end end
  if n == 1 then return all[only], only end
  return nil, want
end

-- { [dbKey] = { m = current, l = { [day] = low }, h = { [day] = high }, a = { [day] = available } } }
local function decodePrices(realmT)
  if not realmT then return {} end
  if not realmT.serialized then return realmT end
  local db = {}
  for i = 1, #realmT do
    local chunk = cborDecode(realmT[i])
    for k, v in pairs(chunk) do if type(v) == "table" then db[k] = v end end
  end
  return db
end

local function priceHistory(e)
  local out = {}
  local lows, highs, avail = e.l or {}, e.h or {}, e.a or {}
  for day, high in pairs(highs) do
    local d = tonumber(day)
    if d then out[#out + 1] = { rawDay = d, minSeen = lows[day] or high, maxSeen = high, available = avail[day] } end
  end
  table.sort(out, function(a, b) return a.rawDay > b.rawDay end)
  return out
end

-- ## client mocks over the save -----------------------------------------------------------------------------------
local function itemLink(it, id)
  local q = it and it.quality or 1
  local hex = ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex or "|cffffffff"
  return hex .. "|Hitem:" .. id .. "::::::::|h[" .. (it and it.name or ("Item " .. id)) .. "]|h|r"
end

local function itemsMock(items, byName, vendorOf)
  local function idOf(x)
    if type(x) == "number" then return x end
    if type(x) == "string" then return tonumber(x:match("item:(%d+)")) or byName[x] or tonumber(x) end
  end
  return setmetatable({
    GetItemNameByID = function(id) local it = items[idOf(id)]; return it and it.name end,
    GetItemQualityByID = function(id) local it = items[idOf(id)]; return it and it.quality end,
    GetItemInfo = function(x)
      local id = idOf(x)
      local it = id and items[id]
      if not it then return nil end
      return it.name, itemLink(it, id), it.quality, nil, nil, nil, nil, nil, nil, nil, vendorOf(id), nil, nil
    end,
    GetItemInfoInstant = function(x)
      local id = idOf(x)
      if not (id and items[id]) then return nil end
      return id, nil, nil, nil, 130000 + (id * 37) % 9000, nil, nil
    end,
    GetItemIconByID = function(x)
      local id = idOf(x)
      if not (id and items[id]) then return nil end
      local fid = 130000 + (id * 37) % 9000
      PG.iconFile[fid] = PG.iconNames[id]
      return fid
    end,
    GetItemIDForItemInfo = idOf,
  }, { __index = C_Item })
end

-- The current character's bags and bank come from the ledger's last inventory snapshot of it. Returns the C_Container
-- mock and C_Item.GetItemCount.
local function bagsMock(inv, items)
  inv = inv or {}
  local ids = {}
  for id, n in pairs(inv.bags or {}) do if type(id) == "number" and n > 0 then ids[#ids + 1] = id end end
  table.sort(ids)
  local stacks = {}
  for _, id in ipairs(ids) do
    local left = inv.bags[id]
    while left > 0 do
      local n = math.min(left, 200)
      stacks[#stacks + 1] = { id, n }
      left = left - n
    end
  end
  local total = math.max(16 + 4 * 6, #stacks + (tonumber(inv.free) or 0))
  local sizes = { [0] = 16 }
  local rest = total - 16
  for b = 1, 4 do sizes[b] = math.max(6, math.ceil(rest / 4)) end
  local slots, at = {}, 1
  for b = 0, 4 do
    slots[b] = {}
    for s = 1, sizes[b] do
      local st = stacks[at]
      if st then slots[b][s] = st; at = at + 1 end
    end
  end
  local container = {
    GetContainerNumSlots = function(bag) return sizes[bag] or 0 end,
    GetContainerItemInfo = function(bag, slot)
      local st = slots[bag] and slots[bag][slot]
      if not st then return nil end
      local it = items[st[1]]
      return { itemID = st[1], stackCount = st[2], hyperlink = itemLink(it, st[1]), isBound = false, hasLoot = false,
        quality = it and it.quality or 1 }
    end,
    GetContainerNumFreeSlots = function(bag)
      local used = 0
      for _ in pairs(slots[bag] or {}) do used = used + 1 end
      return (sizes[bag] or 0) - used, 0
    end,
  }
  local function count(id, includeBank)
    local n = inv.bags and inv.bags[id] or 0
    if includeBank and inv.bank then n = n + (inv.bank[id] or 0) end
    return n
  end
  return container, count
end

-- ## setup --------------------------------------------------------------------------------------------------------
-- Everything the mocks hold is read and decoded first (build); only when all of that worked are the client globals and the
-- playground's data hooks replaced (install). A failure in either leaves the globals as they were, and the globals the
-- save files defined are removed again, so the caller can fall back to the generated data.
local REPLACED = { "UnitName", "GetRealmName", "UnitFactionGroup", "GetMoney", "C_Item", "C_Container", "Auctionator" }
local HOOKS = { "shoppingLists", "fireScan", "afterLogin", "scanCount", "dbCallbacks" }

local function build(dir)
  local ok, err = R.load(dir)
  if not ok then error(err, 0) end
  local db = ledgerDB()
  local char, name, realm, faction = identity(db)
  local m = { name = name, realm = realm, faction = faction, base = savedAt(db) + 600, gold = latestGold(db, char) }

  local items, byName = timed("item names", harvestNames, { db })
  local vendorCache = type(AUCTIONATOR_VENDOR_PRICE_CACHE) == "table" and AUCTIONATOR_VENDOR_PRICE_CACHE or {}
  local function vendorOf(id)
    local v = vendorCache[id] or vendorCache[tostring(id)]
    return type(v) == "number" and v or nil
  end
  m.items = itemsMock(items, byName, vendorOf)
  m.container, m.count = bagsMock(db.inv and db.inv[char], items)

  local prices = timed("decode price database", decodePrices, (realmTable(realm, faction)))
  local nPrices = 0
  for _ in pairs(prices) do nPrices = nPrices + 1 end
  m.prices, m.vendorOf = prices, vendorOf
  m.cfg = type(AUCTIONATOR_CONFIG) == "table" and AUCTIONATOR_CONFIG or {}
  m.shoppingLists = {}
  for _, list in ipairs(type(AUCTIONATOR_SHOPPING_LISTS) == "table" and AUCTIONATOR_SHOPPING_LISTS or {}) do
    if type(list) == "table" and type(list.name) == "string" and type(list.items) == "table" then
      local copy = {}
      for i, v in ipairs(list.items) do copy[i] = v end
      m.shoppingLists[list.name] = copy
    end
  end
  m.itemOf = function(id)
    local p = prices[tostring(id)] and prices[tostring(id)].m
    if not p then return nil end
    return { base = p, gear = false, link = itemLink(items[id], id) }
  end
  m.itemInfo = function(id) return items[id] end -- { id, name, quality }: the items the saves name
  m.itemNames = items
  local nItems, nShops = 0, 0
  for _ in pairs(items) do nItems = nItems + 1 end
  for _ in pairs(m.shoppingLists) do nShops = nShops + 1 end
  m.info = { prices = nPrices, namedItems = nItems, shoppingLists = nShops }
  return m
end

local function install(m)
  PG.BASE = m.base
  local name, realm, faction, gold = m.name, m.realm, m.faction, m.gold
  UnitName = function() return name end
  GetRealmName = function() return realm end
  UnitFactionGroup = function() return faction end
  GetMoney = function() return gold end
  C_Item = m.items
  C_Item.GetItemCount = m.count
  C_Container = m.container

  local prices, vendorOf = m.prices, m.vendorOf
  local function priceOf(key) local e = prices[key]; return e and e.m end
  local function ageOf(id)
    local e = prices[tostring(id)]
    if not e or not e.h then return nil end
    local last = -1
    for k in pairs(e.h) do local d = tonumber(k); if d and d > last then last = d end end
    if last < 0 then return nil end
    return math.max(0, math.floor((PG.BASE - R.DAY0) / 86400) - last)
  end
  local cfg = m.cfg
  D.shoppingLists = m.shoppingLists
  D.installAH(m.itemOf)
  PG.itemNames = m.itemNames -- by id: tests/layout_scan.lua lists them as names a row may abbreviate
  PG.itemInfo = m.itemInfo -- the AH mock and item tooltips (wow/) read item info through it
  D.scanCount = 0
  D.afterLogin = nil -- the generated data's "played 3.5 hours" fix-up; a real save has its own sessions
  -- The real Auctionator reads the save's AUCTIONATOR_* globals itself; Fire Auctionator scan hands it the save's
  -- current prices again (the AH mock has nothing newer), so its update callbacks run.
  if PG.withAddon and PG.withAddon.Auctionator then
    D.fireScan = function()
      D.scanCount = D.scanCount + 1
      local now = {}
      for key, e in pairs(prices) do if type(e.m) == "number" then now[key] = e.m end end
      D.realScan(now, "; prices are the save's")
    end
    return
  end
  D.installAuctionator({
    db = prices, day0 = R.DAY0, price = priceOf, vendor = vendorOf, age = ageOf,
    historyDays = type(cfg.price_history_days) == "number" and cfg.price_history_days or nil,
    history = function(key) local e = prices[key]; return e and priceHistory(e) or {} end,
  })
  local v1 = Auctionator.API.v1
  v1.GetAllShoppingListNames = function()
    local out = {}
    for n in pairs(D.shoppingLists) do out[#out + 1] = n end
    table.sort(out)
    return out
  end
  v1.DeleteShoppingList = function(_, n) assert(D.shoppingLists[n], "DeleteShoppingList: no list " .. tostring(n)); D.shoppingLists[n] = nil end
  -- The mock has no AH to scan: the button only tells the addon the database changed.
  D.fireScan = function()
    D.scanCount = D.scanCount + 1
    for _, cb in ipairs(D.dbCallbacks) do PG.safecall(cb) end
    PG.addChat("|cff999999[playground] fired Auctionator scan callbacks (" .. #D.dbCallbacks .. "); prices are the save's|r")
    PG.touch()
  end
end

-- Loads the saves and installs the mocks (before the addon loads, where D.generate would have run). Returns true, or
-- false and a message. R.info (counts, no names) and R.timings describe what was loaded.
function R.setup(dir)
  local before = {}
  for k in pairs(_G) do before[k] = true end
  local savedG, savedD, savedBase = {}, {}, PG.BASE
  for _, k in ipairs(REPLACED) do savedG[k] = _G[k] end
  for _, k in ipairs(HOOKS) do savedD[k] = D[k] end
  local ok, m = pcall(build, dir)
  if ok then ok, m = pcall(function() install(m); return m end) end
  if not ok then
    for _, k in ipairs(REPLACED) do _G[k] = savedG[k] end
    for _, k in ipairs(HOOKS) do D[k] = savedD[k] end
    PG.BASE = savedBase
    local added = {}
    for k in pairs(_G) do if not before[k] then added[#added + 1] = k end end
    for _, k in ipairs(added) do _G[k] = nil end
    return false, tostring(m)
  end
  R.info = m.info
  PG.addChat(string.format("|cff999999[playground] real data: %d price entries, %d named items, %d shopping lists|r",
    m.info.prices, m.info.namedItems, m.info.shoppingLists))
  return true
end

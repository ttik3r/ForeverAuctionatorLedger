-- Adapter for Mastercraft (Forever profession companion), an optional dependency. Mastercraft is
-- closed source and documents no API, so its folder name, saved-variables global and table layout are
-- all UNVERIFIED guesses. Every reader is tolerant: several folder and global names, every house
-- sub-table, several value shapes, each access under pcall with type checks, and nil when nothing
-- matches (silent degrade). `/fal craft probe` prints the detected folder, global and key shapes so the
-- real layout can be confirmed in one command. Nothing is copied from Mastercraft.
local A = AHLedger
local MC = {}
A.Mastercraft = MC

MC.NAME = "Mastercraft"
MC.FOLDERS = { "Mastercraft", "MastercraftForever", "Mastercraft-Forever" }
MC.GLOBALS = { "MastercraftDB", "MastercraftData", "Mastercraft_DB" }
-- Tables under the saved variables that might hold per-item prices (guesses, to verify).
MC.PRICE_TABLES = { "prices", "price", "market", "marketPrices", "values", "auction" }
local PRICE_FIELDS = { "price", "value", "minBuyout", "marketValue", "buyout", 1 }
local COST_FIELDS = { "cost", "price", "c", "paid", "each" }
local COST_TABLES = { "costs", "cost", "Costs", "paid" }
local RECIPE_TABLES = { "recipes", "Recipes" }
local MAX_NODES = 20000

-- Settings switch "Use Mastercraft data" (default on).
function MC.Enabled()
  local db = A.DB and A.DB.Get and A.DB.Get()
  return not (type(db) == "table" and type(db.settings) == "table" and db.settings.useMastercraft == false)
end

local function addonLoaded(name)
  for _, fn in ipairs({ C_AddOns and C_AddOns.IsAddOnLoaded or false, IsAddOnLoaded or false }) do
    if fn then
      local ok, v = pcall(fn, name)
      if ok and v then return true end
    end
  end
  return false
end

-- The first addon folder name that is loaded, or nil.
function MC.Folder()
  for _, n in ipairs(MC.FOLDERS) do
    if addonLoaded(n) then return n end
  end
end

local function isPlain(t) -- a data table, not a frame (frames carry [0])
  return type(t) == "table" and rawget(t, 0) == nil
end

-- Name and table of the saved-variables global: the likely names first, then any global table whose
-- name starts with "Mastercraft" (sorted, so the pick is stable). nil when none.
-- The scan over _G costs milliseconds, so its outcome is kept: the name it found (the table itself is
-- read fresh), or "none". Only an ADDON_LOADED (the saved variables of a late addon arrive then) or
-- MC.Recheck() runs it again, so a missing Mastercraft costs a few table reads per lookup, not a scan.
local scanned, scanName = false, nil
local recipeCache -- { db, t, out }: MC.Recipes below

function MC.Recheck() scanned, scanName, recipeCache = false, nil, nil end

local function scanGlobals(tried)
  local names = {}
  pcall(function()
    for k, v in pairs(_G) do
      if type(k) == "string" and k:sub(1, 11) == "Mastercraft" and not tried[k] and isPlain(v) then names[#names + 1] = k end
    end
  end)
  table.sort(names)
  return names[1]
end

function MC.Global()
  local tried = {}
  for _, n in ipairs(MC.GLOBALS) do
    tried[n] = true
    local ok, v = pcall(function() return _G[n] end)
    if ok and isPlain(v) then return n, v end
  end
  if not scanned then scanned, scanName = true, scanGlobals(tried) end
  if scanName then
    local ok, v = pcall(function() return _G[scanName] end)
    if ok and isPlain(v) then return scanName, v end
  end
end

A.Events.Register("ADDON_LOADED", function() MC.Recheck() end)

-- Whether the addon is present, whatever the switch says (Settings status, /fal craft probe).
function MC.Installed()
  if MC.Folder() then return true end
  return MC.Global() ~= nil
end

-- Whether its data is used: present and switched on. Every reader goes through this.
function MC.Loaded() return MC.Enabled() and MC.Installed() end

local function copperOf(v)
  if type(v) == "number" then return v > 0 and v or nil end
  if type(v) == "table" then
    for _, k in ipairs(PRICE_FIELDS) do
      if type(v[k]) == "number" and v[k] > 0 then return v[k] end
    end
  end
end

local function byItem(t, itemID)
  if type(t) ~= "table" then return nil end
  return copperOf(t[itemID]) or copperOf(t[tostring(itemID)])
end

local function sortedKeys(t)
  local keys = {}
  for k in pairs(t) do keys[#keys + 1] = k end
  table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
  return keys
end

-- Mastercraft's own price for an item (copper), or nil. Looks directly under each candidate table
-- and one level down (per realm-faction key).
function MC.Price(itemID)
  if type(itemID) ~= "number" or not MC.Loaded() then return nil end
  local ok, v = pcall(function()
    local _, db = MC.Global()
    if not db then return nil end
    for _, name in ipairs(MC.PRICE_TABLES) do
      local t = db[name]
      if type(t) == "table" then
        local c = byItem(t, itemID)
        if c then return c end
        for _, sub in pairs(t) do
          if type(sub) == "table" then
            c = byItem(sub, itemID)
            if c then return c end
          end
        end
      end
    end
  end)
  if ok and type(v) == "number" then return math.floor(v) end
  return nil
end

-- Copper per unit from a cost entry: a plain number, a table with cost/price/c (or a first number),
-- one lot { q = units, c = total copper }, or a list of such lots (weighted average). nil otherwise.
local function costOf(v)
  if type(v) == "number" then return v >= 0 and v or nil end
  if type(v) ~= "table" then return nil end
  if type(v.q) == "number" and type(v.c) == "number" then
    return (v.q > 0 and v.c >= 0) and v.c / v.q or nil
  end
  for _, k in ipairs(COST_FIELDS) do
    if type(v[k]) == "number" and v[k] >= 0 then return v[k] end
  end
  if type(v[1]) == "number" then return v[1] >= 0 and v[1] or nil end
  local spent, qty = 0, 0
  for _, lot in ipairs(v) do
    if type(lot) == "table" and type(lot.q) == "number" and type(lot.c) == "number" and lot.q > 0 and lot.c >= 0 then
      spent, qty = spent + lot.c, qty + lot.q
    end
  end
  if qty > 0 then return spent / qty end
end

local function costIn(byItemTable, itemID)
  if type(byItemTable) ~= "table" then return nil end
  return costOf(byItemTable[itemID]) or costOf(byItemTable[tostring(itemID)])
end

-- Mastercraft's recorded cost per unit (copper) of an item, or nil. The costs table is found under
-- costs/cost/Costs/paid. `houseKeys` (our own realm-faction guesses) are tried first, then every other
-- house sub-table except those whose key ends in the other faction ("-Horde" / "-Alliance"), because a
-- house key format we cannot read may still be the right one. A table keyed directly by item ID is
-- accepted as one house.
function MC.Cost(itemID, houseKeys, faction)
  if type(itemID) ~= "number" or not MC.Enabled() then return nil end
  local ok, v = pcall(function()
    local _, db = MC.Global()
    if not db then return nil end
    local other = (faction == "Alliance" and "Horde") or (faction == "Horde" and "Alliance") or nil
    for _, tname in ipairs(COST_TABLES) do
      local costs = db[tname]
      if type(costs) == "table" then
        local c = costIn(costs, itemID) -- flat table keyed by item
        if c then return c end
        for _, key in ipairs(houseKeys or {}) do
          c = costIn(costs[key], itemID)
          if c then return c end
        end
        for _, key in ipairs(sortedKeys(costs)) do
          local skip = other and type(key) == "string" and key:sub(-#other - 1) == "-" .. other
          if not skip then
            c = costIn(costs[key], itemID)
            if c then return c end
          end
        end
      end
    end
  end)
  if ok and type(v) == "number" then return math.floor(v) end
  return nil
end

-- Learned recipes Mastercraft has seen, in our recipe format (Ledger/Crafting.lua):
-- { [recipeID] = { n, o, q, r = { { itemID, count } }, p } }. The layout is unverified, so this walks
-- the recipes table (recipes/Recipes, a few levels deep) and takes any entry that carries a recipe id,
-- an output item and a reagent list, under several field names. Entries marked learned = false are
-- skipped. Empty table on any other layout.
local function pick(e, names, kind)
  for _, k in ipairs(names) do
    if type(e[k]) == kind then return e[k] end
  end
end

local function readRecipe(e, prof)
  local id = pick(e, { "id", "recipeID", "spellID" }, "number")
  local out = pick(e, { "output", "outputItemID", "itemID", "result" }, "number")
  local mats = pick(e, { "reagents", "mats", "materials" }, "table")
  if not (id and out and mats) or e.learned == false then return nil end
  local r = {}
  for _, g in ipairs(mats) do
    if type(g) == "table" then
      local item = pick(g, { "itemID", "id", "item" }, "number") or (type(g[1]) == "number" and g[1])
      local n = pick(g, { "qty", "quantity", "count" }, "number") or (type(g[2]) == "number" and g[2])
      if item and n and n > 0 then r[#r + 1] = { item, n } end
    end
  end
  if #r == 0 then return nil end
  local q = pick(e, { "outputQty", "qty", "quantity" }, "number")
  if not q or q <= 0 then q = 1 end
  return id, { n = type(e.name) == "string" and e.name or nil, o = out, q = q, r = r, p = prof }
end

local function readRecipes(db)
  local out = {}
  pcall(function()
    local nodes = 0
    local function walk(t, depth, prof)
      if nodes > MAX_NODES or depth > 5 then return end
      for k, e in pairs(t) do
        nodes = nodes + 1
        if type(e) == "table" then
          local id, rec = readRecipe(e, prof)
          if id then
            if not out[id] then out[id] = rec end
          else
            local p = prof
            if type(k) == "string" and k ~= "list" and k ~= "recipes" then p = k end
            walk(e, depth + 1, p)
          end
        end
      end
    end
    for _, name in ipairs(RECIPE_TABLES) do
      if type(db[name]) == "table" then walk(db[name], 1, "") end
    end
  end)
  for _, rec in pairs(out) do if rec.p == "" then rec.p = nil end end
  return out
end

-- The walk costs milliseconds and ~1 MB, and the lists ask often (the Sniper page, the deal memos), so its result is
-- kept for the saved-variables table it read, 10 seconds at most (Mastercraft edits that table in place). A re-walk
-- that finds the same recipes hands back the previous table, so what keys on the result's identity (Convert's index)
-- sees a change only when the recipes changed. Without Mastercraft the result is one shared empty table. The result
-- is shared: callers treat it as read-only.
local RECIPES_TTL = 10
local NONE = {}

local function sameRecipe(a, b)
  if a.o ~= b.o or a.q ~= b.q or a.n ~= b.n or a.p ~= b.p or #a.r ~= #b.r then return false end
  for i, e in ipairs(a.r) do
    local f = b.r[i]
    if e[1] ~= f[1] or e[2] ~= f[2] then return false end
  end
  return true
end

local function sameRecipes(a, b)
  local n = 0
  for id, rec in pairs(a) do
    local o = b[id]
    if not (o and sameRecipe(rec, o)) then return false end
    n = n + 1
  end
  for _ in pairs(b) do n = n - 1 end
  return n == 0
end

function MC.Recipes()
  if not MC.Loaded() then return NONE end
  local _, db = MC.Global()
  if not db then return NONE end
  local now = time()
  local c = recipeCache
  if c and c.db == db and now - c.t < RECIPES_TTL and now >= c.t then return c.out end
  local out = readRecipes(db)
  if c and c.db == db and sameRecipes(out, c.out) then out = c.out end
  recipeCache = { db = db, t = now, out = out }
  return out
end

-- One character's professions and learned recipes, as Mastercraft keeps them per character GUID (layout seen
-- in its saved variables, unverified beyond that): chars[guid] = { name, surname, professions = { { name,
-- skill } } }, recipes[guid][profession] = { list = { { id, learned } } }. char: our key "First Surname-Realm";
-- the logged-in character is found by UnitGUID, any other by its name (one match only). Returns { skills =
-- { [profession] = skill }, known = { [profession] = { [recipeID] = true } } (only professions with a list) },
-- or nil when Mastercraft has no such character.
function MC.CharData(char)
  if type(char) ~= "string" or not MC.Loaded() then return nil end
  local ok, v = pcall(function()
    local _, db = MC.Global()
    if not (db and type(db.chars) == "table") then return nil end
    local guid
    if UnitGUID and char == A.Util.Char() then
      local okG, g = pcall(UnitGUID, "player")
      if okG and type(db.chars[g]) == "table" then guid = g end
    end
    if not guid then
      local name = char:match("^(.*)%-[^%-]*$") or char
      for g, c in pairs(db.chars) do
        if type(c) == "table" and type(c.name) == "string" then
          local full = c.name .. ((type(c.surname) == "string" and c.surname ~= "") and (" " .. c.surname) or "")
          if full == name then
            if guid then return nil end -- two characters of that name: not ours to pick
            guid = g
          end
        end
      end
    end
    if not guid then return nil end
    local out = { skills = {}, known = {} }
    for _, p in ipairs(type(db.chars[guid].professions) == "table" and db.chars[guid].professions or {}) do
      if type(p) == "table" and type(p.name) == "string" and type(p.skill) == "number" then out.skills[p.name] = p.skill end
    end
    local rec = type(db.recipes) == "table" and db.recipes[guid]
    for prof, t in pairs(type(rec) == "table" and rec or {}) do
      if type(prof) == "string" and type(t) == "table" and type(t.list) == "table" then
        local set = {}
        for _, e in ipairs(t.list) do
          if type(e) == "table" and type(e.id) == "number" and e.learned ~= false then set[e.id] = true end
        end
        out.known[prof] = set
      end
    end
    return out
  end)
  if ok then return v end
  return nil
end

-- Short text for a value in the probe: type, and a clipped value for scalars.
local function shape(v)
  local t = type(v)
  if t == "table" then
    local n = 0
    for _ in pairs(v) do n = n + 1 end
    return string.format("table(%d)", n)
  elseif t == "string" then
    return string.format("string %q", v:sub(1, 24))
  elseif t == "number" or t == "boolean" then
    return t .. " " .. tostring(v)
  end
  return t
end

local function firstEntry(t) -- first key in sorted order and its value, for shape sampling
  local keys = sortedKeys(t)
  if keys[1] ~= nil then return keys[1], t[keys[1]] end
end

-- Lines for /fal craft probe: detected folder, global name, and the shape of each top-level key (type,
-- size, first key, first value). Never prints whole tables.
function MC.Probe()
  local lines = {}
  local ok, err = pcall(function()
    local name, db = MC.Global()
    lines[#lines + 1] = string.format("folder: %s (tried %s)", MC.Folder() or "none loaded", table.concat(MC.FOLDERS, ", "))
    lines[#lines + 1] = string.format("global: %s", name or ("none (tried " .. table.concat(MC.GLOBALS, ", ") .. " and Mastercraft*)"))
    if not db then return end
    local keys = sortedKeys(db)
    for i, k in ipairs(keys) do
      if i > 30 then lines[#lines + 1] = string.format("... %d more keys", #keys - 30); break end
      local v = db[k]
      local line = string.format("%s = %s", tostring(k), shape(v))
      if type(v) == "table" then
        local fk, fv = firstEntry(v)
        if fk ~= nil then line = line .. string.format("; first key %s (%s) = %s", tostring(fk):sub(1, 40), type(fk), shape(fv)) end
        if type(fv) == "table" then
          local sk, sv = firstEntry(fv)
          if sk ~= nil then line = line .. string.format("; then %s (%s) = %s", tostring(sk):sub(1, 40), type(sk), shape(sv)) end
        end
      end
      lines[#lines + 1] = line
    end
    local nrec = 0
    for _ in pairs(MC.Recipes()) do nrec = nrec + 1 end
    lines[#lines + 1] = string.format("parsed: %d recipes%s", nrec, MC.Enabled() and "" or " (0: the Mastercraft switch is off)")
  end)
  if not ok then lines[#lines + 1] = "probe failed: " .. tostring(err) end
  return lines
end

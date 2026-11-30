-- Adapter for Mastercraft (Forever profession companion), an optional dependency. Everything is
-- read from its saved variables, read-only, behind pcall. Its data layout is UNVERIFIED (the known
-- part, MastercraftDB.costs, is read by Ledger/Cost.lua); every lookup below probes a few likely
-- shapes and returns nil when it finds none. `/ahl craft probe` prints what the addon really holds
-- so this file can be corrected after one in-game check. Nothing is copied from Mastercraft.
local A = AHLedger
local MC = {}
A.Mastercraft = MC

MC.NAME = "Mastercraft"
-- Tables under MastercraftDB that might hold prices per item (guesses, to verify).
MC.PRICE_TABLES = { "prices", "price", "market", "marketPrices", "values", "auction" }
local PRICE_FIELDS = { "price", "value", "minBuyout", "marketValue", "buyout", 1 }

-- Settings switch "Use Mastercraft data" (default on).
function MC.Enabled()
  local db = A.DB and A.DB.Get and A.DB.Get()
  return not (type(db) == "table" and type(db.settings) == "table" and db.settings.useMastercraft == false)
end

-- Whether the addon is present, whatever the switch says (Settings status, /ahl craft probe).
function MC.Installed()
  if C_AddOns and C_AddOns.IsAddOnLoaded then
    local ok, v = pcall(C_AddOns.IsAddOnLoaded, MC.NAME)
    if ok and v then return true end
  end
  if IsAddOnLoaded then
    local ok, v = pcall(IsAddOnLoaded, MC.NAME)
    if ok and v then return true end
  end
  return type(MastercraftDB) == "table"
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

-- Mastercraft's own price for an item (copper), or nil. Looks directly under each candidate table
-- and one level down (per realm-faction key).
function MC.Price(itemID)
  if type(itemID) ~= "number" or not MC.Loaded() then return nil end
  local ok, v = pcall(function()
    local db = MastercraftDB
    if type(db) ~= "table" then return nil end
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

-- Learned recipes Mastercraft has seen on any character, in our recipe format (Ledger/Crafting.lua):
-- { [recipeID] = { n, o, q, r = { { itemID, count } }, p } }. Mastercraft 2.x keeps
-- MastercraftDB.recipes[charGUID][profession].list = { { id, output, outputQty, name, learned,
-- reagents = { { itemID, qty } } } }. Recipes marked learned = false are skipped. Empty table on any
-- other layout.
function MC.Recipes()
  local out = {}
  if not MC.Loaded() then return out end
  pcall(function()
    local all = MastercraftDB and MastercraftDB.recipes
    if type(all) ~= "table" then return end
    for _, profs in pairs(all) do
      if type(profs) == "table" then
        for prof, book in pairs(profs) do
          if type(book) == "table" and type(book.list) == "table" then
            for _, e in ipairs(book.list) do
              if type(e) == "table" and type(e.id) == "number" and type(e.output) == "number"
                and e.learned ~= false and type(e.reagents) == "table" and not out[e.id] then
                local r = {}
                for _, g in ipairs(e.reagents) do
                  if type(g) == "table" and type(g.itemID) == "number" and type(g.qty) == "number" and g.qty > 0 then
                    r[#r + 1] = { g.itemID, g.qty }
                  end
                end
                if #r > 0 then
                  local q = (type(e.outputQty) == "number" and e.outputQty > 0) and e.outputQty or 1
                  out[e.id] = { n = e.name, o = e.output, q = q, r = r, p = tostring(prof) }
                end
              end
            end
          end
        end
      end
    end
  end)
  return out
end

-- Lines describing MastercraftDB for /ahl craft probe: each top-level key with its type and size.
function MC.Probe()
  local lines = {}
  if not MC.Installed() then return { "Mastercraft is not loaded" } end
  local ok, err = pcall(function()
    if type(MastercraftDB) ~= "table" then lines[1] = "MastercraftDB is " .. type(MastercraftDB); return end
    local keys = {}
    for k in pairs(MastercraftDB) do keys[#keys + 1] = tostring(k) end
    table.sort(keys)
    for _, k in ipairs(keys) do
      local v = MastercraftDB[k]
      if type(v) == "table" then
        local n, sample = 0, nil
        for sk in pairs(v) do n = n + 1; sample = sample or tostring(sk) end
        lines[#lines + 1] = string.format("%s: table, %d entries, first key %s", k, n, tostring(sample))
      else
        lines[#lines + 1] = string.format("%s: %s", k, type(v))
      end
    end
  end)
  if not ok then lines[#lines + 1] = "probe failed: " .. tostring(err) end
  return lines
end

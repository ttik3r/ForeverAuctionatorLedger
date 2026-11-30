-- Adapter for Auctionator's price history. Reads Auctionator internals
-- (Auctionator.Database, Auctionator.Constants, Auctionator.Config), so every
-- call is pcall-guarded and degrades to "no history" if Auctionator changes.
-- Nothing outside this file touches those internals.
local A = AHLedger
local H = {}
A.History = H

local CALLER = "ForeverAuctionatorLedger"

local function database()
  local ok, d = pcall(function() return Auctionator and Auctionator.Database end)
  if ok and type(d) == "table" and type(d.db) == "table" then return d end
  return nil
end

function H.Available()
  local d = database()
  return d ~= nil and type(d.GetPriceHistory) == "function"
end

-- Unix time of Auctionator's day 0 (history days count from here).
function H.Day0()
  local ok, v = pcall(function() return Auctionator.Constants.SCAN_DAY_0 end)
  if ok and type(v) == "number" then return v end
  return nil
end

-- Oldest-first array of { day, t, low, high, available } for a db key.
function H.History(dbKey)
  local d = database()
  if not d or not dbKey then return {} end
  local ok, raw = pcall(d.GetPriceHistory, d, tostring(dbKey))
  if not ok or type(raw) ~= "table" then return {} end
  local day0 = H.Day0() or 0
  local out = {}
  for _, e in ipairs(raw) do
    local day = tonumber(e.rawDay)
    local low, high = tonumber(e.minSeen), tonumber(e.maxSeen)
    if day and (low or high) then
      out[#out + 1] = { day = day, t = day * 86400 + day0, low = low or high, high = high or low,
        available = tonumber(e.available) }
    end
  end
  table.sort(out, function(a, b) return a.day < b.day end)
  return out
end

-- True while a Blackwater (neutral) AH is open: Auctionator's current prices are then the neutral
-- prices (~45% above the home faction's), written by the last scan or search there.
function H.Neutral()
  return A.Util.AH() == "blackwater"
end

-- Current Auctionator price (copper) for an item id, or nil. Second result: true when the price is a
-- neutral AH price (a Blackwater AH is open), so not the home market price.
function H.Current(itemID)
  if type(itemID) ~= "number" then return nil end
  local ok, v = pcall(function() return Auctionator.API.v1.GetAuctionPriceByItemID(CALLER, itemID) end)
  if ok and type(v) == "number" then return v, H.Neutral() end
  return nil
end

-- Close of the latest home candle (db.candles is home data) for a price key, or nil.
function H.HomeClose(key)
  local ok, byDay = pcall(function() return A.DB.Get().candles[tostring(key)] end)
  if not ok or type(byDay) ~= "table" then return nil end
  local bestDay, price
  for day, c in pairs(byDay) do
    if c.c and (not bestDay or day > bestDay) then bestDay, price = day, c.c end
  end
  return price
end

-- The price to treat as the home market price: Auctionator's current price for an item id (else the
-- last seen minimum for the db key), or, while a Blackwater AH is open, the latest home candle close.
function H.HomePrice(itemID, key)
  key = key or (itemID and tostring(itemID))
  local p, neutral
  if type(itemID) == "number" then p, neutral = H.Current(itemID) end
  if not p and key then p, neutral = H.PriceByKey(key) end
  if neutral then return H.HomeClose(key) end
  return p
end

-- Auctionator's disenchant value (copper) for an item link or id, or nil (not disenchantable,
-- no price, or the API is missing).
function H.DisenchantPrice(link, itemID)
  local v
  if type(link) == "string" then
    local ok, r = pcall(function() return Auctionator.API.v1.GetDisenchantPriceByItemLink(CALLER, link) end)
    if ok then v = r end
  end
  if v == nil and type(itemID) == "number" then
    local ok, r = pcall(function() return Auctionator.API.v1.GetDisenchantPriceByItemID(CALLER, itemID) end)
    if ok then v = r end
  end
  if type(v) == "number" and v > 0 then return v end
  return nil
end

-- Last seen minimum price for any db key (gear keys have no item id API). Second result as H.Current.
function H.PriceByKey(dbKey)
  local d = database()
  if not d or not dbKey then return nil end
  local ok, v = pcall(d.GetPrice, d, tostring(dbKey))
  if ok and type(v) == "number" and v > 0 then return v, H.Neutral() end
  return nil
end

-- Iterator over every db key of the current realm's price database.
function H.Keys()
  local d = database()
  if not d then return function() return nil end end
  local k
  return function()
    while true do
      local v
      k, v = next(d.db, k)
      if k == nil then return nil end
      if type(k) == "string" and type(v) == "table" then return k end
    end
  end
end

-- db key for an item id or item link (basic key; gear variants are not resolved here).
function H.DBKeyForItem(itemOrLink)
  if type(itemOrLink) == "number" then return tostring(itemOrLink) end
  if type(itemOrLink) ~= "string" then return nil end
  local ok, key = pcall(function() return Auctionator.Utilities.BasicDBKeyFromLink(itemOrLink) end)
  if ok and key then return key end
  local id = itemOrLink:match("item:(%d+)")
  return id
end

-- Ask Auctionator to call fn after its full and incremental scans (public API).
-- Returns true when registered.
function H.RegisterForDBUpdate(fn)
  local ok = pcall(function() Auctionator.API.v1.RegisterForDBUpdate(CALLER, fn) end)
  return ok
end

-- Auctionator's "price history days" setting, or nil.
function H.HistoryDays()
  local ok, v = pcall(function()
    return Auctionator.Config.Get(Auctionator.Config.Options.PRICE_HISTORY_DAYS)
  end)
  if ok and type(v) == "number" then return v end
  return nil
end

-- Shopping list through the public API. specs: array of { searchString, isExact, maxPrice }.
-- Returns count of items in the list, or nil and a reason.
function H.CreateShoppingList(listName, specs)
  local strings = {}
  for _, spec in ipairs(specs) do
    local ok, str = pcall(function() return Auctionator.API.v1.ConvertToSearchString(CALLER, spec) end)
    if ok and type(str) == "string" then strings[#strings + 1] = str end
  end
  if #strings == 0 then return nil, "Auctionator could not build any search strings" end
  local ok, err = pcall(function() Auctionator.API.v1.CreateShoppingList(CALLER, listName, strings) end)
  if not ok then return nil, tostring(err) end
  return #strings
end

function H.CanCreateShoppingList()
  local ok, v = pcall(function()
    return type(Auctionator.API.v1.CreateShoppingList) == "function"
      and type(Auctionator.API.v1.ConvertToSearchString) == "function"
  end)
  return ok and v == true
end

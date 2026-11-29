-- Item tags: names the user gives to sets of items (a light take on groups, reporting only).
-- Tags filter and total the ledger; they never post or cancel anything. Pure Lua.
--   AHLEDGER_DB.tags = { [tagName] = { [itemKey] = true } }
-- itemKey is the itemID as a string, or "n:<item name>" for records that only know the name.
local A = AHLedger
local T = {}
A.Tags = T

T.MAX_NAME = 24

local function store(db)
  db.tags = db.tags or {}
  return db.tags
end

-- Sorted tag names.
function T.List(db)
  local out = {}
  for name in pairs(store(db)) do out[#out + 1] = name end
  table.sort(out, function(a, b) return a:lower() < b:lower() end)
  return out
end

-- Trimmed name of at most MAX_NAME characters without control characters, or nil when empty.
function T.Clean(name)
  if type(name) ~= "string" then return nil end
  name = name:gsub("[%c|]", ""):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
  if name == "" then return nil end
  return name:sub(1, T.MAX_NAME)
end

-- The stored spelling of a tag (case-insensitive lookup), or nil.
function T.Find(db, name)
  name = T.Clean(name)
  if not name then return nil end
  for existing in pairs(store(db)) do
    if existing:lower() == name:lower() then return existing end
  end
  return nil
end

-- Create a tag. Returns the name, or nil and a reason.
function T.Create(db, name)
  name = T.Clean(name)
  if not name then return nil, "A tag needs a name." end
  if T.Find(db, name) then return nil, "There is already a tag called " .. name .. "." end
  store(db)[name] = {}
  return name
end

-- Rename a tag. Returns the new name, or nil and a reason.
function T.Rename(db, old, new)
  old = T.Find(db, old)
  new = T.Clean(new)
  if not old then return nil, "No such tag." end
  if not new then return nil, "A tag needs a name." end
  local clash = T.Find(db, new)
  if clash and clash ~= old then return nil, "There is already a tag called " .. clash .. "." end
  local items = store(db)[old]
  store(db)[old] = nil
  store(db)[new] = items
  return new
end

function T.Delete(db, name)
  name = T.Find(db, name)
  if not name then return false end
  store(db)[name] = nil
  return true
end

-- item = { itemID?, itemName | name?, link? }
local function keysOf(item)
  local id = item.itemID or A.Util.ItemIDFromLink(item.link)
  local name = item.itemName or item.name or (item.link and A.Util.NameFromLink(item.link))
  return id and tostring(id) or nil, name and ("n:" .. name) or nil
end

function T.Has(db, tag, item)
  local set = store(db)[tag]
  if not set then return false end
  local idKey, nameKey = keysOf(item)
  return (idKey ~= nil and set[idKey] == true) or (nameKey ~= nil and set[nameKey] == true)
end

-- Tag or untag an item. The itemID key is used when the id is known (a name key it replaces is dropped).
function T.Set(db, tag, item, on)
  tag = T.Find(db, tag)
  if not tag then return false end
  local set = store(db)[tag]
  local idKey, nameKey = keysOf(item)
  if on then
    if idKey then set[idKey] = true; if nameKey then set[nameKey] = nil end
    elseif nameKey then set[nameKey] = true else return false end
  else
    if idKey then set[idKey] = nil end
    if nameKey then set[nameKey] = nil end
  end
  return true
end

-- Tags an item carries, sorted.
function T.TagsOf(db, item)
  local out = {}
  for _, tag in ipairs(T.List(db)) do
    if T.Has(db, tag, item) then out[#out + 1] = tag end
  end
  return out
end

function T.Count(db, tag)
  local n = 0
  for _ in pairs(store(db)[tag] or {}) do n = n + 1 end
  return n
end

-- Predicate for Query filters: does a record (itemID, link, itemName) carry the tag? nil for no tag.
function T.Matcher(db, tag)
  local set = tag and store(db)[tag]
  if not set then return nil end
  return function(r)
    local idKey, nameKey = keysOf(r)
    return (idKey ~= nil and set[idKey] == true) or (nameKey ~= nil and set[nameKey] == true)
  end
end

-- Per-tag totals for the Stats page: array of { name, items, gross, net, profit, profitItems,
-- soldQty, saleRate }, most gross first. profit adds the profit of the tag's items whose cost is
-- known (profitItems of them). Respects range, char and the extra filters of the caller.
function T.Totals(db, range, char, now, extra)
  local Q = A.Query
  local out = {}
  for _, tag in ipairs(T.List(db)) do
    local ex = {}
    for k, v in pairs(extra or {}) do ex[k] = v end
    ex.tagMatch = T.Matcher(db, tag)
    local totals = Q.Totals(db, range, char, now, ex)
    local rows = Q.Items(db, range, char, now, ex)
    local profit, known, items = 0, 0, 0
    for _, it in ipairs(rows) do
      items = items + 1
      if it.profit then profit = profit + it.profit; known = known + 1 end
    end
    out[#out + 1] = { name = tag, items = items, gross = totals.gross, net = totals.net, profit = profit,
      profitItems = known, soldQty = totals.soldQty, saleRate = totals.saleRate }
  end
  table.sort(out, function(a, b)
    if a.gross ~= b.gross then return a.gross > b.gross end
    return a.name:lower() < b.name:lower()
  end)
  return out
end

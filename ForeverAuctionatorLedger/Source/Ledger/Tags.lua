-- Item tags: names the user gives to sets of items (a light take on groups, reporting only).
-- Tags filter and total the ledger; they never post or cancel anything. Pure Lua.
--   AHLEDGER_DB.tags = { [tagName] = { [itemKey] = true } }
-- itemKey is the itemID as a string, or "n:<item name>" for records that only know the name.
local A = AHLedger
local L = A.L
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
  if not name then return nil, L["A tag needs a name."] end
  if T.Find(db, name) then return nil, L["There is already a tag called %s."]:format(name) end
  store(db)[name] = {}
  return name
end

-- Rename a tag. Returns the new name, or nil and a reason.
function T.Rename(db, old, new)
  old = T.Find(db, old)
  new = T.Clean(new)
  if not old then return nil, L["No such tag."] end
  if not new then return nil, L["A tag needs a name."] end
  local clash = T.Find(db, new)
  if clash and clash ~= old then return nil, L["There is already a tag called %s."]:format(clash) end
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
-- known (profitItems of them). Respects range, char and the extra filters of the caller (a tagMatch of its own is
-- ignored). The records are filtered and split by tag in one pass, not once per tag.
function T.Totals(db, range, char, now, extra)
  local Q = A.Query
  local tags = T.List(db)
  local out = {}
  if #tags == 0 then return out end
  local sets = store(db)
  if extra and extra.tagMatch then
    local own = {}
    for k, v in pairs(extra) do own[k] = v end
    own.tagMatch = nil
    extra = own
  end
  local start = Q.StartOf(range, now)
  local view = A.Archive.View(db, start)
  local hit = {}
  local function tagsOfRecord(r) -- the tags the record's item carries (Matcher's rule), in a reused array
    local idKey, nameKey = keysOf(r)
    local n = 0
    for i = 1, #tags do
      local set = sets[tags[i]]
      if (idKey ~= nil and set[idKey] == true) or (nameKey ~= nil and set[nameKey] == true) then n = n + 1; hit[n] = tags[i] end
    end
    for i = #hit, n + 1, -1 do hit[i] = nil end
    return hit
  end
  local sales = Q.Partition(tags, tagsOfRecord, Q.Filter(view.sales, range, char, now, extra))
  local posts = Q.Partition(tags, tagsOfRecord, Q.Filter(Q.PostingList(view, start), range, char, now, extra))
  local fails = Q.Partition(tags, tagsOfRecord, Q.Filter(view.failures, range, char, now, extra))
  local buys = Q.Partition(tags, tagsOfRecord, Q.Filter(view.purchases, range, char, now, extra))
  local shared = Q.ItemsShared(db, range, now, extra)
  for _, tag in ipairs(tags) do
    local totals = Q.TotalsOf(sales[tag], posts[tag], fails[tag], buys[tag])
    local profit, known, items = 0, 0, 0
    for _, it in ipairs(Q.ItemsOf(db, range, now, extra, sales[tag], fails[tag], buys[tag], nil, nil, shared)) do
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

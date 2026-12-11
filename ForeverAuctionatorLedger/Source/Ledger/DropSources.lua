-- Drop sources (FAL-390): which Classic mobs drop an item, for the Farming tab's "who drops this?" on an item you
-- never looted. Pure Lua (offline tests), no Blizzard calls.
--
-- The static data (Data/DropSources.lua, generated) lists the items worth selling at the auction house that a mob
-- drops in original Classic, with their English names. Those drops are not checked in Forever.
local A = AHLedger
local DS = {}
A.DropSources = DS

local find, lower, sort, tonumber = string.find, string.lower, table.sort, tonumber

-- The static data table (Data/DropSources.lua), built on first use so that a session that never looks a drop up
-- never holds it: the data file only defines A.DropDataBuild, which is called once and dropped. Besides the
-- generated arrays it holds index[itemID] = position, blob (every lowercase name, "\n" before each) and starts[i]
-- (the blob offset of name i), which Search scans without allocating per item.
function DS.Data()
  local D = A.DropData
  if not D and A.DropDataBuild then
    D = A.DropDataBuild()
    A.DropDataBuild = nil
    local index, starts, lows, pos = {}, {}, {}, 1
    for i = 1, #D.ids do
      index[D.ids[i]] = i
      local low = lower(D.names[i])
      lows[i] = low
      starts[i] = pos + 1 -- past the "\n" that opens the name
      pos = pos + 1 + #low
    end
    D.index, D.starts = index, starts
    D.blob = "\n" .. table.concat(lows, "\n") .. "\n"
    A.DropData = D
  end
  return D
end

-- English name of an item the data knows, or nil.
function DS.Name(itemID)
  local D = DS.Data()
  local i = D and D.index[itemID]
  return i and D.names[i] or nil
end

-- What mobs drop an item: { mobs = { { name, pct (percent), minLevel, maxLevel, zone } at most 8, pct descending;
-- levels and zone are nil when unknown }, world = nil | { mobs = count, minLevel, maxLevel } (reference loot: the item
-- drops from that many mobs, e.g. a world drop) }, or nil when the item is not in the data. mobs is empty for an
-- item with only a world entry.
function DS.ForItem(itemID)
  local D = DS.Data()
  local i = D and D.index[itemID]
  if not i then return nil end
  local seen = D.seen
  if not seen then seen = {}; D.seen = seen end
  local hit = seen[itemID]
  if hit then return hit end
  local row = D.rows[i]
  local direct, world = row:match("^([^;]*);?(.*)$")
  local mobs = {}
  for m, pct in direct:gmatch("(%d+):([%d%.]+)") do
    local name, lo, hi, zone = D.mobs[tonumber(m)]:match("^(.-)|(%d+)|(%d+)|(%d+)$")
    lo, hi, zone = tonumber(lo), tonumber(hi), tonumber(zone)
    mobs[#mobs + 1] = { name = name, pct = tonumber(pct), minLevel = lo > 0 and lo or nil, maxLevel = hi > 0 and hi or nil,
      zone = zone > 0 and D.zones[zone] or nil }
  end
  hit = { mobs = mobs }
  local n, lo, hi = world:match("^(%d+),(%d+),(%d+)$")
  if n then
    lo, hi = tonumber(lo), tonumber(hi)
    hit.world = { mobs = tonumber(n), minLevel = lo > 0 and lo or nil, maxLevel = hi > 0 and hi or nil }
  end
  seen[itemID] = hit
  return hit
end

-- Item ids whose English name contains the query (case-insensitive, plain, trimmed), sorted by name then id, at most
-- limit. A blank query or a query with a line break matches nothing.
function DS.Search(query, limit)
  local res = {}
  query = type(query) == "string" and lower(query):match("^%s*(.-)%s*$") or ""
  if query == "" or find(query, "\n", 1, true) then return res end
  local D = DS.Data()
  if not D then return res end
  limit = tonumber(limit) or #D.ids
  local blob, starts, ids, n = D.blob, D.starts, D.ids, #D.ids
  local pos = 1
  while #res < limit do
    local s = find(blob, query, pos, true)
    if not s then break end
    -- the name it fell in: the last one starting at or before s (binary search over the name offsets)
    local lo, hi = 1, n
    while lo < hi do
      local mid = math.floor((lo + hi + 1) / 2)
      if starts[mid] <= s then lo = mid else hi = mid - 1 end
    end
    res[#res + 1] = ids[lo]
    pos = lo < n and starts[lo + 1] or #blob + 1 -- one hit per name: go on at the next one
  end
  return res
end

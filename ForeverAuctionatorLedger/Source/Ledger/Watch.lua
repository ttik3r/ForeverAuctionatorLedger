-- Watchlist groups (AHL-92): settings.watchGroups = { {id, name, items}, ... }, see docs/plan-modes.md.
-- A group the addon made for a material kind (Farming's Watch these) also stores kind = "herb" etc.; the Market
-- page lists those under Default groups, the player's own under My groups, and renaming keeps the kind.
-- Pure: every function takes the settings table first and touches nothing else. This is the only runtime
-- writer of watchGroups (DB.MigrateSettings fills it once, at the v2 migration). Items are item keys
-- ("123", "gr:123:7", "p:55", "n:Name"), stored as strings; an item lives in exactly one group.
-- Ids are stable strings: "ungrouped" (always present, cannot be renamed or deleted) and "g<n>".
local A = AHLedger
local L = A.L
local W = {}
A.Watch = W

W.UNGROUPED = A.DB.UNGROUPED
local UNGROUPED, UNGROUPED_NAME = W.UNGROUPED, "Ungrouped"

-- Makes sure the Ungrouped group exists (first in order) and returns the ordered group list.
local function ensure(s)
  if type(s.watchGroups) ~= "table" then s.watchGroups = {} end
  local groups = s.watchGroups
  for _, g in ipairs(groups) do if g.id == UNGROUPED then return groups end end
  table.insert(groups, 1, { id = UNGROUPED, name = UNGROUPED_NAME, items = {} })
  return groups
end

-- The material kinds Watch these makes a group for, and the English name each group is made with.
W.KIND_NAME = { herb = "Herbs", ore = "Mining", skin = "Skinning", cloth = "Cloth", fish = "Fish & meat", elemental = "Elementals" }
-- the same in the client's language (the English again without a translation)
W.KIND_LOCAL = { herb = L["Herbs"], ore = L["Mining"], skin = L["Skinning"], cloth = L["Cloth"], fish = L["Fish & meat"],
  elemental = L["Elementals"] }

local function find(groups, id)
  for i, g in ipairs(groups) do if g.id == id then return i, g end end
end

-- Index of the group and of the item inside it; nil when the item is not watched.
local function locate(groups, key)
  for gi, g in ipairs(groups) do
    for ii, k in ipairs(g.items) do if tostring(k) == key then return gi, ii end end
  end
end

local function itemKey(item)
  if item == nil or item == "" then return nil end
  return tostring(item)
end

-- Trimmed name, or nil and a reason.
local function cleanName(name)
  if type(name) ~= "string" then return nil, L["no group name"] end
  local n = name:match("^%s*(.-)%s*$")
  if n == "" then return nil, L["the group name is empty"] end
  return n
end

-- Whether a group answers to this lower-cased name: its stored name, or the default group's shown name.
local function named(g, lo)
  return g.name:lower() == lo or (g.id == UNGROUPED and L["Ungrouped"]:lower() == lo)
end

-- Another group (not exceptId) already has this name, compared case-insensitively.
local function nameTaken(groups, name, exceptId)
  local lo = name:lower()
  for _, g in ipairs(groups) do
    if g.id ~= exceptId and named(g, lo) then return true end
  end
  return false
end

-- "g<n>" with n one more than the highest in use.
local function nextId(groups)
  local top = 0
  for _, g in ipairs(groups) do
    local n = tonumber(g.id:match("^g(%d+)$"))
    if n and n > top then top = n end
  end
  return "g" .. (top + 1)
end

-- The ordered group list (live: read it, do not edit it).
function W.Groups(s)
  return ensure(s)
end

-- The name to show for a group: the default group's stored English name in the player's language.
function W.GroupName(g) return g.id == UNGROUPED and L["Ungrouped"] or g.name end

-- Id of the group with this name (case-insensitive), or nil.
function W.Find(s, name)
  local lo = tostring(name):lower()
  for _, g in ipairs(ensure(s)) do
    if named(g, lo) then return g.id end
  end
end

-- Whether the addon made the group for a material kind (a Default group on the Market page).
function W.IsDefault(g) return type(g.kind) == "string" end

-- Id of the group made for this material kind, or nil.
function W.FindKind(s, kind)
  for _, g in ipairs(ensure(s)) do
    if g.kind == kind then return g.id end
  end
end

-- New group at the end; returns its id, or nil and a reason. kind (optional) marks it as the addon's group for that
-- material kind.
function W.Create(s, name, kind)
  local groups = ensure(s)
  local n, err = cleanName(name)
  if not n then return nil, err end
  if nameTaken(groups, n) then return nil, L["a group named %s already exists"]:format(n) end
  local id = nextId(groups)
  groups[#groups + 1] = { id = id, name = n, items = {}, kind = kind }
  return id
end

-- The material kind whose English or local name is this group name (case-insensitive) and that is not in held, or nil.
local function kindNamed(name, held)
  local lo = name:lower()
  for kind, en in pairs(W.KIND_NAME) do
    if not held[kind] and (en:lower() == lo or W.KIND_LOCAL[kind]:lower() == lo) then return kind end
  end
end

-- The kinds of the groups that carry one.
local function heldKinds(groups)
  local held = {}
  for _, g in ipairs(groups) do if type(g.kind) == "string" then held[g.kind] = true end end
  return held
end

-- The one-time migration (DB.MigrateSettings): a group named like a material kind, in English or the client's language,
-- was made by Watch these before groups carried a kind, so it gets the kind. A kind already held stays with its group.
function W.MarkKinds(s)
  local groups = ensure(s)
  local held = heldKinds(groups)
  for _, g in ipairs(groups) do
    if g.id ~= UNGROUPED and type(g.kind) ~= "string" and type(g.name) == "string" then
      local kind = kindNamed(g.name, held)
      if kind then g.kind, held[kind] = kind, true end
    end
  end
end

-- Renames a group. Ungrouped keeps its name.
function W.Rename(s, id, name)
  local groups = ensure(s)
  local _, g = find(groups, id)
  if not g then return nil, L["no such group"] end
  if id == UNGROUPED then return nil, L["Ungrouped keeps its name"] end
  local n, err = cleanName(name)
  if not n then return nil, err end
  if nameTaken(groups, n, id) then return nil, L["a group named %s already exists"]:format(n) end
  g.name = n
  return true
end

-- Deletes a group; its items move to the end of Ungrouped. Ungrouped cannot be deleted.
function W.Delete(s, id)
  local groups = ensure(s)
  if id == UNGROUPED then return nil, L["Ungrouped cannot be deleted"] end
  local i, g = find(groups, id)
  if not g then return nil, L["no such group"] end
  local _, ungrouped = find(groups, UNGROUPED)
  for _, k in ipairs(g.items) do ungrouped.items[#ungrouped.items + 1] = k end
  table.remove(groups, i)
  return true
end

-- Puts the item into the group (default Ungrouped), taking it out of the group it is in. Adding an item
-- that is already there changes nothing.
function W.Add(s, item, id)
  local key = itemKey(item)
  if not key then return nil, L["no item"] end
  local groups = ensure(s)
  id = id or UNGROUPED
  local _, target = find(groups, id)
  if not target then return nil, L["no such group"] end
  local gi, ii = locate(groups, key)
  if gi and groups[gi].id == id then return true end
  if gi then table.remove(groups[gi].items, ii) end
  target.items[#target.items + 1] = key
  return true
end

-- Moves a watched item to another group. An item that is not watched is not moved (use Add).
function W.Move(s, item, id)
  local key = itemKey(item)
  if not key then return nil, L["no item"] end
  if not W.GroupOf(s, key) then return nil, L["not on a watchlist"] end
  return W.Add(s, key, id)
end

-- Takes the item off the watchlist. false when it was not watched.
function W.Remove(s, item)
  local key = itemKey(item)
  if not key then return nil, L["no item"] end
  local gi, ii = locate(ensure(s), key)
  if not gi then return false end
  table.remove(s.watchGroups[gi].items, ii)
  return true
end

-- Id of the group the item is in, or nil.
function W.GroupOf(s, item)
  local key = itemKey(item)
  if not key then return nil end
  local gi = locate(ensure(s), key)
  return gi and s.watchGroups[gi].id or nil
end

-- Copy of the item keys of one group, or nil and a reason.
function W.Items(s, id)
  local _, g = find(ensure(s), id)
  if not g then return nil, L["no such group"] end
  local out = {}
  for i, k in ipairs(g.items) do out[i] = k end
  return out
end

-- Flat union of every group's items, in group order, without duplicates. A new table each call.
function W.All(s)
  local out, seen = {}, {}
  for _, g in ipairs(ensure(s)) do
    for _, k in ipairs(g.items) do
      local key = tostring(k)
      if not seen[key] then seen[key] = true; out[#out + 1] = k end
    end
  end
  return out
end

-- Unions another save's groups into s (export string merge). A group matches a local one by name
-- (case-insensitive; the incoming Ungrouped matches the local one); a missing group is created. An item
-- already watched here keeps its local group, so the local group wins. Returns the number of items added.
function W.Merge(s, incoming)
  local groups = ensure(s)
  local have, added = {}, 0
  for _, g in ipairs(groups) do
    for _, k in ipairs(g.items) do have[tostring(k)] = true end
  end
  for _, src in ipairs(incoming) do
    if type(src) == "table" then
      local dest
      if src.id == UNGROUPED then
        dest = select(2, find(groups, UNGROUPED))
      else
        local n = cleanName(src.name)
        if n then
          local id = W.Find(s, n)
          if id then dest = select(2, find(groups, id)) end
          if not dest then
            -- a group from an export made before kinds (no kind stored) is taken by its name, as the migration does
            local kind = W.KIND_NAME[src.kind] and src.kind or kindNamed(n, heldKinds(groups))
            groups[#groups + 1] = { id = nextId(groups), name = n, items = {}, kind = kind }
            dest = groups[#groups]
          end
        end
      end
      local items = dest and type(src.items) == "table" and src.items or {}
      for _, k in ipairs(items) do
        local key = itemKey(k)
        if key and not have[key] then
          have[key] = true
          dest.items[#dest.items + 1] = key
          added = added + 1
        end
      end
    end
  end
  return added
end

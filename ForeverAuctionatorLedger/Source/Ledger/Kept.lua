-- Kept items (AHL-211): items you hold on purpose. The sell advice never tells you to sell them: the bag lists
-- (Ledger/SellAdvisor.lua) show them in a Keep group of their own, outside the totals, and the item tooltip's verdict
-- says KEEP. Mark one with a right-click in a Bags list or /fal kept <item>. Account-wide, by item ID, outside
-- settings like tags (shared by every profile; neither reset touches it). Pure apart from Slash.
--   AHLEDGER_DB.kept = { [itemID] = t }  -- t = when it was marked
local A = AHLedger
local L = A.L
local K = {}
A.Kept = K

local function store(db)
  db.kept = db.kept or {}
  return db.kept
end

function K.Is(db, itemID)
  return itemID ~= nil and db ~= nil and db.kept ~= nil and db.kept[itemID] ~= nil
end

-- Mark (on = true) or unmark an item. Returns whether anything changed; a change regroups the last bag pass at once
-- and tells the views (Data.Changed: the tooltip cache, the Bags lists).
function K.Set(db, itemID, on, t)
  if type(itemID) ~= "number" then return false end
  on = on == true
  if K.Is(db, itemID) == on then return false end
  store(db)[itemID] = on and (t or time()) or nil
  -- Unignoring also regroups, requests a fresh bag pass and notifies the views.
  if on and A.IgnoredItems.Set(db, itemID, false) then return true end
  if A.SellAdvisor and A.SellAdvisor.Regroup then A.SellAdvisor.Regroup(db) end
  A.Data.Changed()
  return true
end

-- Flip an item's mark; returns whether it is kept now.
function K.Toggle(db, itemID, t)
  K.Set(db, itemID, not K.Is(db, itemID), t)
  return K.Is(db, itemID)
end

-- The IDs of a { [itemID] = t } mark table by name (case-insensitive; items whose name the client has not loaded last,
-- by ID). Ledger/IgnoredItems.lua sorts its marks the same way.
function K.SortedIDs(marks)
  local out, names = {}, {}
  for id in pairs(marks) do
    out[#out + 1] = id
    local n = A.Market.NameOf(id)
    names[id] = type(n) == "string" and n:lower() or false
  end
  table.sort(out, function(a, b)
    local x, y = names[a], names[b]
    if x and y and x ~= y then return x < y end
    if (x and true) ~= (y and true) then return x and true or false end
    return a < b
  end)
  return out
end

-- Kept item IDs by name.
function K.List(db)
  return K.SortedIDs(store(db))
end

-- Drop every mark; returns how many there were.
function K.Clear(db)
  local n = 0
  for _ in pairs(store(db)) do n = n + 1 end
  if n == 0 then return 0 end
  db.kept = {}
  if A.SellAdvisor and A.SellAdvisor.Regroup then A.SellAdvisor.Regroup(db) end
  A.Data.Changed()
  return n
end

-- /fal kept: list the kept items; /fal kept <item link, id or name>: mark or unmark it; /fal kept clear: drop all.
function K.Slash(arg)
  local db = A.DB.Get()
  arg = (A.Util.ReadableString(arg, "slash") or ""):match("^%s*(.-)%s*$")
  local function name(id) return A.Market.NameOf(id) or L["item %s"]:format(id) end
  if arg == "" then
    local ids = K.List(db)
    if #ids == 0 then return A.Print(L["nothing kept. /fal kept <item>, or right-click an item in a Bags list"]) end
    local names = {}
    for i, id in ipairs(ids) do names[i] = name(id) end
    return A.Print(L["kept (%d): %s"]:format(#ids, table.concat(names, ", ")))
  end
  if arg:lower() == "clear" then return A.Print(L["%d kept items released"]:format(K.Clear(db))) end
  local id = A.CraftStock.ResolveItem(db, arg)
  if not id then return A.Print(L["/fal kept [<item link, id or name> | clear]"]) end
  if K.Toggle(db, id) then
    A.Print(L["keeping %s: the sell advice won't suggest selling it"]:format(name(id)))
  else
    A.Print(L["no longer keeping %s"]:format(name(id)))
  end
end

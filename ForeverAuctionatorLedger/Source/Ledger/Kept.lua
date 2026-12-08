-- Kept items (AHL-211): items you hold on purpose. The sell advice never tells you to sell them: the bag lists
-- (Ledger/SellAdvisor.lua) show them in a Keep group of their own, outside the totals, and the item tooltip's verdict
-- says KEEP. Mark one with a right-click in a Bags list or /ahl kept <item>. Account-wide, by item ID, outside
-- settings like tags (shared by every profile; neither reset touches it). Pure apart from Slash.
--   AHLEDGER_DB.kept = { [itemID] = t }  -- t = when it was marked
local A = AHLedger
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
  if A.SellAdvisor and A.SellAdvisor.Regroup then A.SellAdvisor.Regroup(db) end
  A.Data.Changed()
  return true
end

-- Flip an item's mark; returns whether it is kept now.
function K.Toggle(db, itemID, t)
  K.Set(db, itemID, not K.Is(db, itemID), t)
  return K.Is(db, itemID)
end

-- Kept item IDs by name (case-insensitive; items whose name the client has not loaded last, by ID).
function K.List(db)
  local out, names = {}, {}
  for id in pairs(store(db)) do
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

-- /ahl kept: list the kept items; /ahl kept <item link, id or name>: mark or unmark it; /ahl kept clear: drop all.
function K.Slash(arg)
  local db = A.DB.Get()
  arg = (A.Util.ReadableString(arg, "slash") or ""):match("^%s*(.-)%s*$")
  local function name(id) return A.Market.NameOf(id) or ("item " .. id) end
  if arg == "" then
    local ids = K.List(db)
    if #ids == 0 then return A.Print("nothing kept. /ahl kept <item>, or right-click an item in a Bags list") end
    local names = {}
    for i, id in ipairs(ids) do names[i] = name(id) end
    return A.Print(string.format("kept (%d): %s", #ids, table.concat(names, ", ")))
  end
  if arg:lower() == "clear" then return A.Print(string.format("%d kept items released", K.Clear(db))) end
  local id = A.CraftStock.ResolveItem(db, arg)
  if not id then return A.Print("/ahl kept [<item link, id or name> | clear]") end
  if K.Toggle(db, id) then
    A.Print("keeping " .. name(id) .. ": the sell advice won't suggest selling it")
  else
    A.Print("no longer keeping " .. name(id))
  end
end

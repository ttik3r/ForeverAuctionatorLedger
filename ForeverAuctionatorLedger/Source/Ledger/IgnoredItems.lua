-- Ignored items (FAL-294) are left out of deal and advice lists. Records and manually set targets stay intact.
-- Stored like Kept: account-wide, outside settings, in backups and exports, kept by Erase records.
--   AHLEDGER_DB.ignoredItems = { [itemID] = t }  -- t = when it was marked
-- (Query.IsIgnored, a character's mark in settings.ignoredChars, is a different list.)
local A = AHLedger
local L = A.L
local I = {}
A.IgnoredItems = I

-- The deal walks key on this and the count (which changes when a merge import adds marks).
local version = 0

local function store(db)
  db.ignoredItems = db.ignoredItems or {}
  return db.ignoredItems
end

function I.Is(db, itemID)
  return itemID ~= nil and db ~= nil and db.ignoredItems ~= nil and db.ignoredItems[itemID] ~= nil
end

-- I.Is on the loaded save: false before the saved variables are ready (the walks and the Sniper may run first).
function I.IsID(itemID)
  return itemID ~= nil and A.DB ~= nil and A.DB.ready == true and I.Is(A.DB.Get(), itemID)
end

function I.Count(db)
  local marks = db and db.ignoredItems
  if not marks then return 0 end
  local n = 0
  for _ in pairs(marks) do n = n + 1 end
  return n
end

-- A string that changes when the ignored set does: part of the key of a memoised deal walk.
function I.Sig(db)
  return version .. "/" .. I.Count(db)
end

-- Preserve order and return the input unchanged if no rows need to be removed.
function I.Filter(db, list)
  local marks = db and db.ignoredItems
  if not marks or not next(marks) then return list end
  local out
  for i, row in ipairs(list) do
    if marks[row.itemID] ~= nil then
      if not out then
        out = {}
        for j = 1, i - 1 do out[j] = list[j] end
      end
    elseif out then
      out[#out + 1] = row
    end
  end
  return out or list
end

-- more: items came back (the last bag pass no longer holds them), so the bags are read again.
local function changed(db, more)
  version = version + 1
  local SA = A.SellAdvisor
  if SA then
    if SA.Regroup then SA.Regroup(db) end
    if more and SA.Request then SA.Request() end
  end
  A.Data.Changed()
end

-- Ignore (on = true) or stop ignoring an item. Returns whether anything changed; a change takes the item out of the last
-- bag pass at once (SellAdvisor.Regroup) and tells the views (Data.Changed: the lists, the tooltip cache).
function I.Set(db, itemID, on, t)
  if type(itemID) ~= "number" then return false end
  on = on == true
  if I.Is(db, itemID) == on then return false end
  store(db)[itemID] = on and (t or time()) or nil
  if on and db.kept then db.kept[itemID] = nil end
  changed(db, not on)
  return true
end

-- Ignored item IDs by name (case-insensitive; items whose name the client has not loaded last, by ID).
function I.List(db)
  return A.Kept.SortedIDs(store(db))
end

-- Drop every mark; returns how many there were.
function I.Clear(db)
  local n = I.Count(db)
  if n == 0 then return 0 end
  db.ignoredItems = {}
  changed(db, true)
  return n
end

-- ## /fal ignore, /fal unignore ------------------------------------------------------------------------

-- The words after /fal ignore or /fal unignore: "list" (nothing), "clear", or "item" with its ID (a link, an ID or a
-- name the Ledger knows); nil when the text names no item.
function I.Parse(db, arg)
  arg = (A.Util.ReadableString(arg, "slash") or ""):match("^%s*(.-)%s*$")
  if arg == "" then return "list" end
  if arg:lower() == "clear" then return "clear" end
  local id = A.CraftStock.ResolveItem(db, arg)
  if id then return "item", id end
  return nil
end

local function name(id) return A.Market.NameOf(id) or L["item %s"]:format(id) end

-- Ignore (on = true) or stop ignoring an item and say so in chat, for the commands and the right-click menus.
function I.Mark(db, id, on)
  if I.Set(db, id, on, time()) then
    A.Print(on and L["ignoring %s: /fal unignore brings it back"]:format(name(id)) or L["no longer ignoring %s"]:format(name(id)))
  else
    A.Print(on and L["%s is already ignored"]:format(name(id)) or L["%s is not ignored"]:format(name(id)))
  end
end

-- /fal ignore [<item link, id or name> | clear], /fal unignore <item>. `un` is true for unignore.
function I.Slash(arg, un)
  local db = A.DB.Get()
  local what, id = I.Parse(db, arg)
  if what == "list" and not un then
    local ids = I.List(db)
    if #ids == 0 then return A.Print(L["nothing ignored. /fal ignore <item>, or right-click an item in a list"]) end
    local names = {}
    for i, v in ipairs(ids) do names[i] = name(v) end
    return A.Print(L["ignored (%d): %s"]:format(#ids, table.concat(names, ", ")))
  elseif what == "clear" and not un then
    return A.Print(L["%d ignored items listed again"]:format(I.Clear(db)))
  elseif what ~= "item" then
    return A.Print(un and L["/fal unignore <item link, id or name>"] or L["/fal ignore [<item link, id or name> | clear]"])
  end
  I.Mark(db, id, not un)
end

-- Measures disenchant, milling and prospecting results (unverified on Forever, every call is guarded).
-- The cast (UNIT_SPELLCAST_SENT / SUCCEEDED for the player, spell ids or names from Ledger/Destroy.lua)
-- is linked to the LOOT_OPENED that follows within Destroy.LINK_WINDOW seconds, whose slots come from an
-- Item GUID. The source item comes from the cast target's name, else from the bag diff.
-- Pure logic and aggregation live in Ledger/Destroy.lua. Nothing here may raise.
local A = AHLedger
local U = A.Util
local D = A.Destroy
local R = {}
A.DestroyRec = R

local function now() return GetTime and GetTime() or time() end

-- Drops pcall's status. Results pass straight through: a table of them would lose trailing values after a leading nil.
local function pass(ok, ...)
  if ok then return ... end
end

local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return pass(pcall(fn, ...))
end

local function db() return A.DB.ready and A.DB.Get() or nil end

-- Localized spell name: C_Spell.GetSpellInfo (table) or the older GetSpellInfo.
local function spellName(id)
  local C = C_Spell
  if C and C.GetSpellInfo then
    local info = safe(C.GetSpellInfo, id)
    if type(info) == "table" then return info.name end
  end
  return safe(GetSpellInfo, id)
end

-- { [itemID] = count } over the bags.
local function bagCounts()
  local out = {}
  local C = C_Container
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local n = safe(C and C.GetContainerNumSlots or GetContainerNumSlots, bag) or 0
    for slot = 1, n do
      local info = safe(C and C.GetContainerItemInfo, bag, slot)
      if type(info) == "table" and type(info.itemID) == "number" and type(info.stackCount) == "number" then
        out[info.itemID] = (out[info.itemID] or 0) + info.stackCount
      end
    end
  end
  return out
end

-- The localized names of the destroy spells never change in a session: read each once, and remember the
-- spell ids already known not to be a destroy spell, so a player cast costs table lookups.
local nameCache, notDestroy = {}, {}
local function destroyName(id)
  local n = nameCache[id]
  if n == nil then n = spellName(id) or false; nameCache[id] = n end -- false: asked, no readable name
  return n or nil
end

local pend -- { method, spellID, before, srcItemID, ok = time of the successful cast }

local function onSent(_, unit, target, _, spellID)
  if unit ~= "player" or not U.Readable(spellID) then return end
  if notDestroy[spellID] then return end
  local name = type(spellID) == "number" and destroyName(spellID) or nil
  local method = D.MethodOf(spellID, name, destroyName)
  if not method then
    if name then -- final once every destroy spell's name was asked for (an unreadable one stays false)
      local all = true
      for id in pairs(D.SPELLS) do if nameCache[id] == nil then all = false end end
      if all then notDestroy[spellID] = true end
    end
    return
  end
  local src
  target = U.ReadableString(target, "destroy target")
  if target then
    local id = safe((C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant, target)
    if type(id) == "number" then src = id end
  end
  pend = { method = method, spellID = spellID, before = bagCounts(), srcItemID = src, t = now() }
end

local function onSucceeded(_, unit, _, spellID)
  if unit ~= "player" or not pend or not U.Readable(spellID) then return end
  if spellID == pend.spellID then pend.ok = now() end
end

local function onFailed(_, unit, _, spellID)
  if unit == "player" and pend and spellID == pend.spellID then pend = nil end
end

-- Item slots of the loot window that come from an item: { {itemID, qty} }.
local function itemSlots()
  local n = safe(GetNumLootItems)
  if type(n) ~= "number" then return {} end
  local out = {}
  local itemType = (Enum and Enum.LootSlotType and Enum.LootSlotType.Item) or 1
  for i = 1, n do
    local slotType = safe(GetLootSlotType, i)
    if slotType == nil or slotType == itemType then
      local link = U.ReadableString(safe(GetLootSlotLink, i), "destroy loot link")
      local _, _, qty = safe(GetLootSlotInfo, i)
      local id = link and U.ItemIDFromLink(link)
      if id and U.Readable(qty) and type(qty) == "number" then
        local guid = safe(GetLootSourceInfo, i)
        guid = U.ReadableString(guid, "destroy loot source")
        if guid == nil or guid:match("^Item%-") then out[#out + 1] = { id, qty } end
      end
    end
  end
  return out
end

local function qualityLevel(itemID)
  local _, _, quality, ilvl = safe((C_Item and C_Item.GetItemInfo) or GetItemInfo, itemID)
  if type(quality) == "number" and type(ilvl) == "number" then return quality, ilvl end
end

local function onLoot()
  local p = pend
  if not p or not p.ok then return end
  -- The first loot window after the cast is the only one that can hold its results: whatever it shows,
  -- the cast is used up, so loot picked up next (a corpse, a chest) is never counted as its yield.
  pend = nil
  if now() - p.ok > D.LINK_WINDOW then return end
  local d = db()
  if not d then return end
  local results = itemSlots()
  if #results == 0 then return end
  local skip = {}
  for _, e in ipairs(results) do skip[e[1]] = true end
  local src, qty = p.srcItemID, nil
  local _, spent = A.Crafts.DiffBags(p.before, bagCounts())
  for _, e in ipairs(spent) do
    if not skip[e[1]] and (src == nil or src == e[1]) then src, qty = e[1], e[2]; break end
  end
  if not src then return end
  if p.method == "de" then qty = 1 end
  local q, il
  if p.method == "de" then q, il = qualityLevel(src) end
  if D.Record(d, time(), p.method, src, qty or D.BATCH[p.method], results, q, il) then A.Data.Changed() end
end

A.Events.RegisterUnit("UNIT_SPELLCAST_SENT", "player", onSent)
A.Events.RegisterUnit("UNIT_SPELLCAST_SUCCEEDED", "player", onSucceeded)
A.Events.RegisterUnit("UNIT_SPELLCAST_INTERRUPTED", "player", onFailed)
A.Events.RegisterUnit("UNIT_SPELLCAST_FAILED", "player", onFailed)
A.Events.Register("LOOT_OPENED", onLoot)

-- test hook
function R.Reset() pend, nameCache, notDestroy = nil, {}, {} end

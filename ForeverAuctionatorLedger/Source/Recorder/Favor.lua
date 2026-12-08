-- Learns the crate and writ facts guides only estimate (AHL-219; unverified on Forever, every call is guarded):
--   * Favor per sealed crate: a sealed crate leaving the bags (BAG_UPDATE_DELAYED, item counts) and a Merchant's Favor
--     gain (CURRENCY_DISPLAY_UPDATE, C_CurrencyInfo.GetCurrencyInfo(3402).quantity) within Favor.MATCH_WINDOW seconds
--     store that gain for the crate (Favor.Watch, Favor.LearnFavor).
--   * How many items a writ asks for: C_QuestLog.GetQuestObjectives(questID) once its quest is in the log
--     (QUEST_ACCEPTED, then QUEST_LOG_UPDATE until the objectives load; every writ quest once at login).
-- Crate bundles from tooltips are read in UI/Tooltip.lua. Pure logic in Ledger/Favor.lua. Nothing here may raise.
local A = AHLedger
local F = A.Favor
local R = {}
A.FavorRec = R

local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  local r = { pcall(fn, ...) }
  if not r[1] then return end
  return unpack(r, 2)
end

local function db() return A.DB.ready and A.Modules.On("crates") and A.DB.Get() or nil end
local function readable(v) return v ~= nil and A.Util.Readable(v) end

local function itemCount(id)
  local n = safe(C_Item and C_Item.GetItemCount, id)
  if n == nil then n = safe(GetItemCount, id) end
  return readable(n) and type(n) == "number" and n or nil
end

-- Merchant's Favor held, or nil.
function R.FavorHeld()
  local info = safe(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, F.CURRENCY)
  local q = type(info) == "table" and info.quantity
  return readable(q) and type(q) == "number" and q or nil
end

-- Units the quest asks for (its first objective with a count), or nil.
function R.QuestQty(questID)
  local list = safe(C_QuestLog and C_QuestLog.GetQuestObjectives, questID)
  if type(list) ~= "table" then return nil end
  for _, o in ipairs(list) do
    local n = type(o) == "table" and o.numRequired
    if readable(n) and type(n) == "number" and n > 0 then return n end
  end
end

local watch = F.NewWatch()
local counts, favor -- last sealed-crate counts and Favor held
local function now() return GetTime and GetTime() or time() end

local function sealedCounts()
  local c = {}
  for id in pairs(A.CrateData and A.CrateData.SEALED or {}) do c[id] = itemCount(id) end
  return c
end

local function learned(d, id, n)
  if id and F.LearnFavor(d, id, n) then
    A.Debug(string.format("crate %d: %d Merchant's Favor", id, n))
    A.Data.Changed()
  end
end

function R.OnBags()
  local d = db()
  if not d then return end
  local c = sealedCounts()
  if counts then
    local gone, any = {}, false
    for id, n in pairs(c) do
      if counts[id] and n < counts[id] then gone[id] = counts[id] - n; any = true end
    end
    if any then learned(d, F.Watch(watch, "drop", gone, now())) end
  end
  counts = c
end

function R.OnCurrency()
  local d = db()
  if not d then return end
  local q = R.FavorHeld()
  if not q then return end
  if favor and q > favor then learned(d, F.Watch(watch, "gain", q - favor, now())) end
  favor = q
end

local pending = {} -- [questID] = true: writ quests accepted whose objectives did not load yet
local function readQuest(d, q)
  local n = R.QuestQty(q)
  if not n then return false end
  if F.LearnWritQty(d, q, n) then A.Data.Changed() end
  return true
end

function R.OnAccepted(_, a, b)
  local d = db()
  if not d then return end
  for _, q in ipairs({ a, b }) do
    if type(q) == "number" and F.WritByQuest(q) and not readQuest(d, q) then pending[q] = true end
  end
end

function R.OnQuestLog()
  local d = db()
  if not (d and next(pending)) then return end
  for q in pairs(pending) do if readQuest(d, q) then pending[q] = nil end end
end

local scanned
function R.OnEnterWorld()
  local d = db()
  if not d then return end
  counts, favor = sealedCounts(), R.FavorHeld()
  if scanned then return end
  scanned = true
  for _, w in pairs(A.WritData and A.WritData.LIST or {}) do readQuest(d, w.quest) end
end

A.Events.Register("PLAYER_ENTERING_WORLD", function() R.OnEnterWorld() end)
A.Events.Register("BAG_UPDATE_DELAYED", function() R.OnBags() end)
A.Events.Register("CURRENCY_DISPLAY_UPDATE", function() R.OnCurrency() end)
A.Events.Register("QUEST_ACCEPTED", function(...) R.OnAccepted(...) end)
A.Events.Register("QUEST_LOG_UPDATE", function() R.OnQuestLog() end)

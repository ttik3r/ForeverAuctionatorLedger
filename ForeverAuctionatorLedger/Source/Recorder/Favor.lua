-- Learns the crate and writ facts guides only estimate (AHL-219; unverified on Forever, every call is guarded):
--   * Favor per sealed crate: a sealed crate leaving the bags (BAG_UPDATE_DELAYED, item counts with the bank), a
--     Merchant's Favor gain (CURRENCY_DISPLAY_UPDATE, C_CurrencyInfo.GetCurrencyInfo(3402)) and a quest turn-in
--     (QUEST_TURNED_IN) within Favor.MATCH_WINDOW seconds are one sample (Favor.Watch); Favor.LearnFavor keeps a
--     value seen twice. A gain that reaches the currency's cap is no sample: it may have been cut.
--   * How many items a writ asks for: C_QuestLog.GetQuestObjectives(questID) once its quest is in the log
--     (QUEST_ACCEPTED, then QUEST_LOG_UPDATE until the objectives load; every writ quest at login or when the module
--     is switched on).
-- Crate bundles from tooltips are read in UI/Tooltip.lua. Pure logic in Ledger/Favor.lua. Nothing here may raise.
local A = AHLedger
local F = A.Favor
local R = {}
A.FavorRec = R

-- Drops pcall's status. Results pass straight through: a table of them would lose trailing values after a leading nil.
local function pass(ok, ...)
  if ok then return ... end
end

local function safe(fn, ...)
  if type(fn) ~= "function" then return end
  return pass(pcall(fn, ...))
end

local function db() return A.DB.ready and A.Modules.On("crates") and A.DB.Get() or nil end
local function readable(v) return v ~= nil and A.Util.Readable(v) end
local function num(v) return readable(v) and type(v) == "number" and v or nil end

-- Merchant's Favor held and the cap (0 or nil: none), or nil.
function R.FavorHeld()
  local info = safe(C_CurrencyInfo and C_CurrencyInfo.GetCurrencyInfo, F.CURRENCY)
  if type(info) ~= "table" then return nil end
  local q = num(info.quantity)
  if not q then return nil end
  return q, num(info.maxQuantity)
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

-- True when the quest is in the log (C_QuestLog.IsOnQuest, else GetQuestLogIndexByID); nil when neither answers.
local function onQuest(questID)
  local on = safe(C_QuestLog and C_QuestLog.IsOnQuest, questID)
  if on ~= nil then return readable(on) and on == true end
  local i = num(safe(GetQuestLogIndexByID, questID))
  if i then return i > 0 end
end

local watch = F.NewWatch()
local counts, favor -- last sealed-crate counts and Favor held; nil until seeded, and again while the module is off
local function now() return GetTime and GetTime() or time() end

-- Sealed crates held, bank included (a crate put in the bank is not gone), one pcall for the lot.
local function sealedCounts()
  local get = C_Item and C_Item.GetItemCount
  if type(get) ~= "function" then get = GetItemCount end
  local c = {}
  if type(get) ~= "function" then return c end
  pcall(function()
    for id in pairs(A.CrateData.SEALED) do
      local n = get(id, true)
      if readable(n) and type(n) == "number" then c[id] = n end
    end
  end)
  return c
end

local function learned(d, id, n)
  if id and F.LearnFavor(d, id, n) then
    A.Debug(string.format("crate %d: %d Merchant's Favor", id, n))
    A.Data.Changed()
  end
end

local function reset()
  counts, favor = nil, nil
  for _, k in ipairs(F.WATCH_KINDS) do watch[k] = nil end
end

function R.OnBags()
  local d = db()
  if not d then counts = nil; return end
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
  if not d then favor = nil; return end
  local q, max = R.FavorHeld()
  if not q then return end
  if favor and q > favor then
    learned(d, F.Watch(watch, "gain", q - favor, now(), max and max > 0 and q >= max))
  end
  favor = q
end

function R.OnTurnedIn(_, questID)
  local d = db()
  if not d then return end
  learned(d, F.Watch(watch, "turnin", questID, now()))
end

local pending = {} -- [questID] = true: writ quests in the log whose objectives did not load yet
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

-- Seeds the counts and reads every writ quest in the log (one not loaded yet waits for QUEST_LOG_UPDATE).
function R.Start()
  local d = db()
  if not d then reset(); return end
  counts, favor = sealedCounts(), R.FavorHeld()
  for _, w in pairs(A.WritData and A.WritData.LIST or {}) do
    if not readQuest(d, w.quest) and onQuest(w.quest) then pending[w.quest] = true end
  end
end

local started
function R.OnEnterWorld()
  if not db() then return end
  if started then counts, favor = sealedCounts(), R.FavorHeld(); return end
  started = true
  R.Start()
end

A.Modules.Subscribe(function(key)
  if key ~= nil and key ~= "crates" then return end
  if A.Modules.On("crates") then
    if A.DB.ready then started = true; R.Start() end
  else
    reset()
  end
end)

A.Events.Register("PLAYER_ENTERING_WORLD", function() R.OnEnterWorld() end)
A.Events.Register("BAG_UPDATE_DELAYED", function() R.OnBags() end)
A.Events.Register("CURRENCY_DISPLAY_UPDATE", function() R.OnCurrency() end)
A.Events.Register("QUEST_TURNED_IN", function(...) R.OnTurnedIn(...) end)
A.Events.Register("QUEST_ACCEPTED", function(...) R.OnAccepted(...) end)
A.Events.Register("QUEST_LOG_UPDATE", function() R.OnQuestLog() end)

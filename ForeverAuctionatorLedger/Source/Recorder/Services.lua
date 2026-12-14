-- What each character can offer as a service (FAL-523): the conjure, portal, summon and Pick Lock spells it knows,
-- in AHLEDGER_DB.serviceSpells[char] = { [spellID] = true }, and a rogue's Lockpicking skill in
-- AHLEDGER_DB.lockpicking[char]. Read when the data is ready and, coalesced, after the spells or skills change (a
-- skill-up fires SKILL_LINES_CHANGED); the Services pages show only what a character can offer.
local A = AHLedger
local L = A.L
local SR = {}
A.ServiceRecorder = SR

SR.DEBOUNCE = 1.0 -- seconds a burst of spell and skill events waits before one read

-- Every spell a service page lists (Ledger/Other.lua), built once.
local SPELLS = {}
do
  local O = A.Other
  for id in pairs(O.CONJURE_SPELLS) do SPELLS[#SPELLS + 1] = id end
  for id in pairs(O.PORTAL_IDS) do SPELLS[#SPELLS + 1] = id end
  SPELLS[#SPELLS + 1] = O.SUMMON_ID
  SPELLS[#SPELLS + 1] = O.LOCKPICK_ID
end

-- true / false, nil when no spell API answers.
local function knows(id)
  for _, fn in ipairs({ IsPlayerSpell, IsSpellKnown }) do
    if type(fn) == "function" then
      local ok, v = pcall(fn, id)
      if ok and A.Util.Readable(v) and type(v) == "boolean" then return v end
    end
  end
  return nil
end

-- The rank of the Lockpicking skill line, nil when no line is named so. GetSkillLineInfo skips the lines under a
-- collapsed header, and the player's headers are theirs to open: a collapsed one reads nil, and the caller keeps the
-- last skill read.
local function lockpickingSkill()
  if type(GetNumSkillLines) ~= "function" or type(GetSkillLineInfo) ~= "function" then return nil end
  local ok, n = pcall(GetNumSkillLines)
  if not (ok and A.Util.Readable(n) and type(n) == "number") then return nil end
  local want = L["Lockpicking"]
  for i = 1, n do
    local okI, name, header, _, rank = pcall(GetSkillLineInfo, i)
    if okI and not header and A.Util.Readable(name) and (name == want or name == "Lockpicking")
      and A.Util.Readable(rank) and type(rank) == "number" then
      return rank
    end
  end
  return nil
end

local function same(a, b)
  if type(a) ~= "table" then return false end
  for id in pairs(a) do if not b[id] then return false end end
  for id in pairs(b) do if not a[id] then return false end end
  return true
end

-- Rewrites the current character's known service spells (a spell unlearned drops out; an unchanged set is not
-- written) and, while it knows Pick Lock, its Lockpicking skill (dropped once Pick Lock is not known). A character
-- whose spells no API answers for keeps what was read before.
function SR.Record()
  if not A.DB.ready then return end
  local char = A.Util.Char()
  if char:find("^Unknown%-") then return end
  local db = A.DB.Get()
  local set, answered = {}, false
  for _, id in ipairs(SPELLS) do
    local v = knows(id)
    if v ~= nil then answered = true end
    if v then set[id] = true end
  end
  if not answered then return end
  if type(db.serviceSpells) ~= "table" then db.serviceSpells = {} end
  if not same(db.serviceSpells[char], set) then db.serviceSpells[char] = next(set) and set or nil end
  if type(db.lockpicking) ~= "table" then db.lockpicking = {} end
  if set[A.Other.LOCKPICK_ID] then
    db.lockpicking[char] = lockpickingSkill() or db.lockpicking[char]
  else
    db.lockpicking[char] = nil
  end
end

-- One read SR.DEBOUNCE seconds after the first of a burst of events.
local scheduled = false
function SR.Schedule()
  if scheduled then return end
  scheduled = true
  local function run() scheduled = false; SR.Record() end
  if C_Timer and C_Timer.After then C_Timer.After(SR.DEBOUNCE, run) else run() end
end

for _, e in ipairs({ "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "SKILL_LINES_CHANGED" }) do
  A.Events.Register(e, SR.Schedule)
end
A.OnReady(function() SR.Record() end)

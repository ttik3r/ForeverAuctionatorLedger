-- What each character can offer as a service (FAL-523): the conjure, portal, summon and Pick Lock spells it knows,
-- in AHLEDGER_DB.serviceSpells[char] = { [spellID] = true }, and a rogue's Lockpicking skill in
-- AHLEDGER_DB.lockpicking[char]. Read at login and whenever the spells or skills change; the Services pages show only
-- what a character can offer.
local A = AHLedger
local L = A.L
local SR = {}
A.ServiceRecorder = SR

-- Every spell a service page lists (Ledger/Other.lua).
local function serviceSpells()
  local O, out = A.Other, {}
  for id in pairs(O.CONJURE_SPELLS) do out[#out + 1] = id end
  for id in pairs(O.PORTAL_IDS) do out[#out + 1] = id end
  out[#out + 1] = O.SUMMON_ID
  out[#out + 1] = O.LOCKPICK_ID
  return out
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

-- The rank of the Lockpicking skill line, nil when no line is named so.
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

-- Rewrites the current character's known service spells (a spell unlearned drops out) and, when it knows Pick Lock,
-- its Lockpicking skill. A character whose spells no API answers for keeps what was read before.
function SR.Record()
  if not A.DB.ready then return end
  local char = A.Util.Char()
  if char:find("^Unknown%-") then return end
  local db = A.DB.Get()
  local set, answered = {}, false
  for _, id in ipairs(serviceSpells()) do
    local v = knows(id)
    if v ~= nil then answered = true end
    if v then set[id] = true end
  end
  if not answered then return end
  if type(db.serviceSpells) ~= "table" then db.serviceSpells = {} end
  db.serviceSpells[char] = next(set) and set or nil
  if set[A.Other.LOCKPICK_ID] then
    local skill = lockpickingSkill()
    if skill then
      if type(db.lockpicking) ~= "table" then db.lockpicking = {} end
      db.lockpicking[char] = skill
    end
  end
end

for _, e in ipairs({ "PLAYER_ENTERING_WORLD", "SPELLS_CHANGED", "LEARNED_SPELL_IN_TAB", "SKILL_LINES_CHANGED" }) do
  A.Events.Register(e, function() SR.Record() end)
end
A.OnReady(function() SR.Record() end)

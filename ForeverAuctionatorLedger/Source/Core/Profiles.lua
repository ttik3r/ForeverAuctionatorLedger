-- Profiles: named sets of settings, one active for the whole account. Records, prices and the snipe list are
-- shared. The active profile is AHLEDGER_DB.settings itself, so every settings reader is unchanged; the others
-- wait in db.profiles[name], and db.profile names the active one (nil reads as Default). This file is the only
-- writer of db.profile and db.profiles. A switch refills the settings table in place (code holds it between
-- calls), keeping the Settings page's own memory (A.Settings.KEEP) and the settings that trim shared data
-- (A.Settings.SHARED), then re-applies the UI as Reset does.
local A = AHLedger
local L = A.L
local P = {}
A.Profiles = P

P.DEFAULT = "Default"
P.MAX_NAME = 24

local function db() return A.DB.Get() end

local function deepCopy(v)
  if type(v) ~= "table" then return v end
  local t = {}
  for k, x in pairs(v) do t[k] = deepCopy(x) end
  return t
end

-- Copy of a settings table without the keys a profile does not own (page memory, shared data settings).
local function stripped(s)
  local t = {}
  for k, v in pairs(s) do if not A.Settings.AccountWide(k) then t[k] = deepCopy(v) end end
  return t
end

-- The stored (inactive) profiles. Reads never create db.profiles: a save or backup with only Default has no table,
-- which DB.ApplyData reads as "no profiles" (a restore keeps the ones made since). write = true creates it.
local NONE = {}
local function stored(write)
  local d = db()
  if type(d.profiles) == "table" then return d.profiles end
  if not write then return NONE end
  d.profiles = {}
  return d.profiles
end

function P.Active()
  local name = db().profile
  return type(name) == "string" and name ~= "" and name or P.DEFAULT
end

-- Names: the active one first, then the others in alphabetical order (case ignored).
function P.List()
  local rest = {}
  for name in pairs(stored()) do rest[#rest + 1] = name end
  table.sort(rest, function(a, b) return a:lower() < b:lower() end)
  table.insert(rest, 1, P.Active())
  return rest
end

-- The stored name that matches name, case ignored (nil when none does).
local function find(name)
  local lower = name:lower()
  for _, n in ipairs(P.List()) do if n:lower() == lower then return n end end
end

-- A trimmed, valid name that no other profile has (self: the profile being renamed may keep its own name).
local function checkName(name, self)
  name = type(name) == "string" and name:gsub("[%c|]", ""):match("^%s*(.-)%s*$") or ""
  if name == "" then return nil, L["Name a profile."] end
  if #name > P.MAX_NAME then return nil, L["Profile names are %s characters at most."]:format(P.MAX_NAME) end
  local taken = find(name)
  if taken and taken ~= self then return nil, L["A profile named %s exists."]:format(taken) end
  return name
end

-- from: "blank" (a new player's settings; setup opens on the switch) or "copy" (of the active settings).
-- Does not switch. Returns true and the name as stored (trimmed, escape codes removed).
function P.Create(name, from)
  if from ~= "blank" and from ~= "copy" then return nil, L["A new profile is blank or a copy."] end
  local why
  name, why = checkName(name)
  if not name then return nil, why end
  stored(true)[name] = from == "copy" and stripped(db().settings) or {}
  return true, name
end

-- Open setup when the active profile has not been through it (and the setup page exists).
function P.NeedsSetup() return not db().settings.setupDone end

function P.CheckSetup()
  if P.NeedsSetup() and A.UI and A.UI.OpenSetup then A.UI.OpenSetup() end
end

-- Refill the active settings table in place from src (code holds the table), keeping the account-wide keys.
local function fill(s, src)
  local drop = {}
  for k in pairs(s) do if not A.Settings.AccountWide(k) then drop[#drop + 1] = k end end
  for _, k in ipairs(drop) do s[k] = nil end
  for k, v in pairs(src) do if not A.Settings.AccountWide(k) then s[k] = v end end
  A.DB.MigrateSettings(s)
end

-- The UI follows the refilled settings, as after a reset (Settings.ResetNow).
local function reapply()
  if A.UI and A.UI.ApplyAll then A.UI.ApplyAll()
  else A.Mode.Notify(); A.Modules.Notify() end
  A.Data.Changed()
end

-- Put src (a settings table, copied) into the active settings, as a switch does, without touching the profile
-- list (Settings.UndoReset).
function P.Refill(src)
  fill(db().settings, stripped(src))
  reapply()
end

function P.Switch(name)
  local target = type(name) == "string" and find(name:match("^%s*(.-)%s*$"))
  if not target then return nil, L["No profile named %s."]:format(tostring(name)) end
  local active = P.Active()
  if target == active then return true end
  local d, list = db(), stored(true)
  local s = d.settings
  list[active] = stripped(s)
  fill(s, list[target])
  list[target] = nil
  d.profile = target ~= P.DEFAULT and target or nil
  reapply()
  P.CheckSetup()
  return true
end

-- Copy a stored profile's settings into the active one (setup's "copy the settings of"); the active profile keeps
-- its name and the source is unchanged.
function P.CopyFrom(name)
  local from = type(name) == "string" and find(name:match("^%s*(.-)%s*$"))
  if not from then return nil, L["No profile named %s."]:format(tostring(name)) end
  if from == P.Active() then return nil, L["That is the active profile."] end
  fill(db().settings, stripped(stored()[from]))
  reapply()
  return true
end

function P.Rename(old, new)
  local from = type(old) == "string" and find(old)
  if not from then return nil, L["No profile named %s."]:format(tostring(old)) end
  local name, why = checkName(new, from)
  if not name then return nil, why end
  if from == P.Active() then
    db().profile = name ~= P.DEFAULT and name or nil
  elseif name ~= from then
    local list = stored()
    list[name], list[from] = list[from], nil
  end
  return true
end

function P.Delete(name)
  local target = type(name) == "string" and find(name)
  if not target then return nil, L["No profile named %s."]:format(tostring(name)) end
  if target == P.Active() then return nil, L["The active profile cannot be deleted."] end
  local list = stored()
  list[target] = nil
  if next(list) == nil then db().profiles = nil end
  return true
end

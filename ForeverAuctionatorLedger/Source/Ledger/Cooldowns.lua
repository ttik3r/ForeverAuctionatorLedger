-- Profession cooldown tracker (AHL-68). The recipe scan (Recorder/Recipes.lua) records the seconds left
-- on a recipe's cooldown per character as an absolute time: AHLEDGER_DB.cooldowns[char][id] = { name, readyAt }.
-- id is the recipe id (or the recipe name when the client gives no id). Pure functions, no frames.
-- Shows in `/fal cd` and as one ready line at login (the Profession cooldown alerts module).
local A = AHLedger
local L = A.L
local CD = {}
A.Cooldowns = CD

-- Seconds left as text: "ready", "45s", "12m", "3h 12m", "2d 5h".
function CD.Left(sec)
  sec = math.floor(tonumber(sec) or 0)
  if sec <= 0 then return L["ready"] end
  if sec >= 86400 then return L["%sd %sh"]:format(math.floor(sec / 86400), math.floor(sec % 86400 / 3600)) end
  if sec >= 3600 then return L["%sh %sm"]:format(math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
  if sec >= 60 then return L["%sm"]:format(math.floor(sec / 60)) end
  return L["%ss"]:format(sec)
end

-- Record the seconds left on one cooldown. remaining <= 0 means ready: the entry is dropped.
function CD.Record(db, char, id, name, remaining, now)
  if not (db and char and id) then return end
  local left = tonumber(remaining) or 0
  local byChar = db.cooldowns
  if left <= 0 then
    local list = byChar and byChar[char]
    if list then
      list[id] = nil
      if next(list) == nil then byChar[char] = nil end
    end
    return
  end
  db.cooldowns = db.cooldowns or {}
  local list = db.cooldowns[char] or {}
  db.cooldowns[char] = list
  list[id] = { name = name or tostring(id), readyAt = now + left }
end

-- Forget one cooldown (the entry is removed; nothing else changes).
function CD.Forget(db, char, id)
  local list = db and db.cooldowns and db.cooldowns[char]
  if not list then return end
  list[id] = nil
  if next(list) == nil then db.cooldowns[char] = nil end
end

-- Rows { char, id, name, readyAt, ready }, ready ones first, then the soonest to be ready.
function CD.List(db, now)
  local rows = {}
  for char, list in pairs((db and db.cooldowns) or {}) do
    for id, e in pairs(list) do
      rows[#rows + 1] = { char = char, id = id, name = e.name, readyAt = e.readyAt, ready = e.readyAt <= now }
    end
  end
  table.sort(rows, function(a, b)
    if a.ready ~= b.ready then return a.ready end
    if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
    if a.char ~= b.char then return a.char < b.char end
    return tostring(a.name) < tostring(b.name)
  end)
  return rows
end

-- Lines for `/fal cd`: "Name - Char - ready" or "Name - Char - 3h 12m".
function CD.Lines(db, now)
  local out = {}
  for _, r in ipairs(CD.List(db, now)) do
    out[#out + 1] = string.format("%s - %s - %s", tostring(r.name), r.char, CD.Left(r.readyAt - now))
  end
  return out
end

-- The one ready line for login: nil when nothing is ready.
function CD.ReadyLine(db, now)
  local names = {}
  for _, r in ipairs(CD.List(db, now)) do
    if not r.ready then break end -- ready rows come first
    names[#names + 1] = tostring(r.name) .. " (" .. r.char .. ")"
  end
  if #names == 0 then return nil end
  return L["Profession cooldown ready: %s."]:format(table.concat(names, ", "))
end

-- The Profession cooldown alerts module (A.Modules, "cooldowns"): off, nothing records a cooldown, the login line is
-- not printed and the Ledger page shows no list. Cooldowns recorded before stay in the saved data.
function CD.Enabled() return A.Modules.On("cooldowns") end

-- Once per login: the ready line when the module is on and something is ready, else nil.
CD.shown = false
function CD.Login(db, now)
  if CD.shown then return nil end
  CD.shown = true
  if not CD.Enabled() then return nil end
  return CD.ReadyLine(db, now)
end

A.Events.Register("PLAYER_LOGIN", function()
  if not (A.DB and A.DB.ready) then return end
  local line = CD.Login(A.DB.Get(), time())
  if line then A.Print(line) end
end)

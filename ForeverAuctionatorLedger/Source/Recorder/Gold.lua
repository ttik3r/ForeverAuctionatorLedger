-- Wallet snapshots (gold over time) and the session start. PLAYER_MONEY, entering the world and
-- logout write the current character's money into AHLEDGER_DB.gold[char][day]; see Ledger/Wallet.lua.
-- GetMoney() can read 0 while the client loads or logs out, so outside PLAYER_MONEY a 0 is not
-- written (it would replace the day's real balance and drop the character's net worth).
-- Login and entering the world also keep the character's class in AHLEDGER_DB.classes[char] (FAL-362: the Mail
-- helper shows alts in their class colours).
local A = FAL
local G = {}
A.Gold = G

-- The first gold reading and the first class under a key are what DB.MergeCharKeys needs to see a first-name key and the
-- full name it just got as one character (the key itself is known before either is written): merge once both exist.
function G.MergeKeys(db, char)
  if type(db.gold) == "table" and db.gold[char] and type(db.classes) == "table" and db.classes[char] then
    A.DB.MergeCharKeys(db, true)
  end
end

-- allowZero: the reading comes from PLAYER_MONEY, so a 0 balance is real.
function G.Snapshot(allowZero)
  if not (A.DB.ready and GetMoney) then return end
  local ok, copper = pcall(GetMoney)
  if not ok or type(copper) ~= "number" then return end
  if copper <= 0 and allowZero ~= true then return end
  local db, char = A.DB.Get(), A.Util.Char()
  local first = type(db.gold) ~= "table" or db.gold[char] == nil
  A.Wallet.Record(db, char, copper, time())
  if first then G.MergeKeys(db, char) end
end

-- The class file of the character playing ("MAGE"), once it reads.
function G.RecordClass()
  if not (A.DB.ready and UnitClass) then return end
  local ok, _, file = pcall(UnitClass, "player")
  if not (ok and A.Util.Readable(file) and type(file) == "string" and file ~= "") then return end
  local char = A.Util.Char()
  if char:find("^Unknown%-") then return end
  local db = A.DB.Get()
  if type(db.classes) ~= "table" then db.classes = {} end
  local first = db.classes[char] == nil
  db.classes[char] = file
  if first then G.MergeKeys(db, char) end
end

-- A Hardcore character seen dead (PLAYER_DEAD, or entering the world dead or a ghost): db.hcDead[char] keeps the first
-- time, the evidence DB.MergeCharKeys needs to follow it to another ruleset after a Hardcore Character Transfer (FAL-649).
-- A Hardcore character cannot come back to life, so one seen alive under that key is a new character of the same name
-- (the dead one deleted): its mark goes, and the key is no longer followed anywhere. Never on another ruleset.
function G.RecordDeath()
  if not (A.DB.ready and A.Util.IsHardcore()) then return end
  if type(UnitIsDeadOrGhost) ~= "function" then return end
  local ok, dead = pcall(UnitIsDeadOrGhost, "player")
  if not (ok and A.Util.Readable(dead)) then return end
  local char = A.Util.Char()
  if char:find("^Unknown%-") then return end
  local db = A.DB.Get()
  if not dead then
    if type(db.hcDead) == "table" then db.hcDead[char] = nil end
    return
  end
  if type(db.hcDead) ~= "table" then db.hcDead = {} end
  db.hcDead[char] = db.hcDead[char] or time()
end

-- PLAYER_ENTERING_WORLD (isInitialLogin, isReloadingUi; PLAYER_LOGIN carries no payload): a fresh login starts a new
-- session, /reload keeps it, a loading screen within the session changes nothing.
function G.OnEnterWorld(_, isInitialLogin, isReloadingUi)
  if not A.DB.ready then return end
  if isInitialLogin or isReloadingUi then A.DeskData.StartSession(A.DB.Get(), time(), isReloadingUi) end
  G.Snapshot()
  G.RecordClass()
  G.RecordDeath()
end

A.Events.Register("PLAYER_DEAD", G.RecordDeath)

A.Events.Register("PLAYER_ENTERING_WORLD", G.OnEnterWorld)
A.Events.Register("PLAYER_MONEY", function() G.Snapshot(true) end)
A.Events.Register("PLAYER_LOGOUT", function() G.Snapshot() end)
A.OnReady(function()
  local db = A.DB.Get()
  db.sessionStart = db.sessionStart or time()
  A.Wallet.Prune(db, time())
  G.Snapshot()
  G.RecordClass()
end)

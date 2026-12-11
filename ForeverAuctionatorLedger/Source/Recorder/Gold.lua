-- Wallet snapshots (gold over time) and the session start. PLAYER_MONEY, login, entering the world and
-- logout write the current character's money into AHLEDGER_DB.gold[char][day]; see Ledger/Wallet.lua.
-- GetMoney() can read 0 while the client loads or logs out, so outside PLAYER_MONEY a 0 is not
-- written (it would replace the day's real balance and drop the character's net worth).
-- Login and entering the world also keep the character's class in AHLEDGER_DB.classes[char] (FAL-362: the Mail
-- helper shows alts in their class colours).
local A = AHLedger
local G = {}
A.Gold = G

-- allowZero: the reading comes from PLAYER_MONEY, so a 0 balance is real.
function G.Snapshot(allowZero)
  if not (A.DB.ready and GetMoney) then return end
  local ok, copper = pcall(GetMoney)
  if not ok or type(copper) ~= "number" then return end
  if copper <= 0 and allowZero ~= true then return end
  A.Wallet.Record(A.DB.Get(), A.Util.Char(), copper, time())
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
  db.classes[char] = file
end

-- A fresh login starts a new session; /reload keeps it.
function G.OnLogin(_, _, isReloadingUi)
  if not A.DB.ready then return end
  local db = A.DB.Get()
  A.DeskData.StartSession(db, time(), isReloadingUi)
  G.Snapshot()
  G.RecordClass()
end

A.Events.Register("PLAYER_LOGIN", G.OnLogin)
A.Events.Register("PLAYER_ENTERING_WORLD", function() G.Snapshot(); G.RecordClass() end)
A.Events.Register("PLAYER_MONEY", function() G.Snapshot(true) end)
A.Events.Register("PLAYER_LOGOUT", function() G.Snapshot() end)
A.OnReady(function()
  local db = A.DB.Get()
  db.sessionStart = db.sessionStart or time()
  A.Wallet.Prune(db, time())
  G.Snapshot()
  G.RecordClass()
end)

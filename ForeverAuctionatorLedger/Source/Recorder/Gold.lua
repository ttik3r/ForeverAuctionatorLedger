-- Wallet snapshots (gold over time) and the session start. PLAYER_MONEY, login and logout write the
-- current character's money into AHLEDGER_DB.gold[char][day]; see Ledger/Wallet.lua.
local A = AHLedger
local G = {}
A.Gold = G

function G.Snapshot()
  if not (A.DB.ready and GetMoney) then return end
  local ok, copper = pcall(GetMoney)
  if ok then A.Wallet.Record(A.DB.Get(), A.Util.Char(), copper, time()) end
end

-- A fresh login starts a new session; /reload keeps it.
function G.OnLogin(_, _, isReloadingUi)
  if not A.DB.ready then return end
  local db = A.DB.Get()
  A.DeskData.StartSession(db, time(), isReloadingUi) -- keeps the previous session start for "since last login"
  G.Snapshot()
end

A.Events.Register("PLAYER_LOGIN", G.OnLogin)
A.Events.Register("PLAYER_MONEY", G.Snapshot)
A.Events.Register("PLAYER_LOGOUT", G.Snapshot)
A.OnReady(function()
  local db = A.DB.Get()
  db.sessionStart = db.sessionStart or time()
  A.Wallet.Prune(db, time())
  G.Snapshot()
end)

-- "A buyer has been found for your auction of X." arrives before the mail;
-- keep its time so sales get the real sale time.
local A = AHLedger
local S = {}
A.System = S

local PRUNE = 7 * 86400

function S.Parse(msg)
  local fmt = ERR_AUCTION_SOLD_S
  if not fmt or type(msg) ~= "string" then return nil end
  local captured = msg:match(A.Util.PatternFromGlobal(fmt))
  if not captured then return nil end
  return A.Util.NameFromLink(captured) or captured
end

function S.OnMessage(_, msg)
  if not A.DB.ready then return end
  local name = S.Parse(msg)
  if not name then return end
  local list, now = A.DB.Get().soldNotices, time()
  table.insert(list, { itemName = name, t = now, char = A.Util.Char() })
  for i = #list, 1, -1 do
    if now - list[i].t > PRUNE then table.remove(list, i) end
  end
end

A.Events.Register("CHAT_MSG_SYSTEM", S.OnMessage)

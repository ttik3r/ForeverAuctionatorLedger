-- "A buyer has been found for your auction of X." arrives before the mail;
-- keep its time so sales get the real sale time.
local A = AHLedger
local S = {}
A.System = S

local PRUNE = 31 * 86400 -- a sale mail stays 30 days, so its notice must outlive it

local patFmt, pattern -- the pattern of the format string it was built from (the global never changes in a session)

function S.Parse(msg)
  msg = A.Util.ReadableString(msg, "CHAT_MSG_SYSTEM")
  if not msg then return nil end
  local fmt = A.Util.Global("ERR_AUCTION_SOLD_S", "A buyer has been found for your auction of %s.")
  if fmt ~= patFmt then patFmt, pattern = fmt, A.Util.PatternFromGlobal(fmt) end
  local captured = msg:match(pattern)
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

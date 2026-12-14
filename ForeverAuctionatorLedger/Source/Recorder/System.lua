-- "A buyer has been found for your auction of X." arrives before the mail;
-- keep its time so sales get the real sale time. On Forever the chat line is a secret value, so the AH's own sold
-- notification (Recorder/Alerts.lua) stores the notice through S.Note too.
local A = AHLedger
local S = {}
A.System = S

local PRUNE = 31 * 86400 -- a sale mail stays 30 days, so its notice must outlive it
local SAME = 5            -- seconds: a chat line and a notification this close, of one item, are one sale
local recent = {}         -- notices of the last SAME seconds: { n (the saved notice), src, paired }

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

-- Keep a sale notice of item `name` for this character now. src: "chat" | "ah". When both read, one sale brings a
-- chat line and a notification: a notice of the other source within SAME seconds, not paired yet, is that sale's.
-- Notices older than PRUNE are dropped.
function S.Note(name, src)
  if not (A.DB.ready and type(name) == "string" and name ~= "") then return end
  local list, now, char = A.DB.Get().soldNotices, time(), A.Util.Char()
  for i = #recent, 1, -1 do
    local r = recent[i]
    if now - r.n.t > SAME then table.remove(recent, i)
    elseif not r.paired and r.src ~= src and r.n.itemName == name and r.n.char == char then r.paired = true; return end
  end
  local n = { itemName = name, t = now, char = char }
  table.insert(list, n)
  recent[#recent + 1] = { n = n, src = src }
  for i = #list, 1, -1 do
    if now - list[i].t > PRUNE then table.remove(list, i) end
  end
end

function S.OnMessage(_, msg)
  if not A.DB.ready then return end
  S.Note(S.Parse(msg), "chat")
end

A.Events.Register("CHAT_MSG_SYSTEM", S.OnMessage)

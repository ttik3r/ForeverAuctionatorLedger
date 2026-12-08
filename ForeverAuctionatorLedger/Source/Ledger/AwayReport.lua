-- "While you were away" login line (AHL-216). At a fresh login (not /reload) one chat line, only when there is
-- something true to say, for the logged-in character only:
--   - sale mail already known and still in the mailbox (db.mailExpiry[char].mails with k == "sold", gold in m):
--     "3 sales waiting in your mailbox: 1g 20s"
--   - auctions whose expected end passed since the last logout (own-auction snapshot db.owned[char], else the
--     open postings): "5 auctions ended while you were away (sold or expired). Open your mailbox to see."
--     Without a mail it never says sold. Both give one line.
-- The logout time is db.away[char]. The Away report module (A.Modules, "awayreport") gates all of it. Read only.
local A = AHLedger
local AR = {}
A.AwayReport = AR

local SOLD_STATUS = 1 -- Enum.AuctionStatus.Sold

function AR.Enabled() return A.Modules.On("awayreport") end

-- Sale mails still unclaimed in the character's mailbox snapshot: count, copper.
function AR.Waiting(db, char, now)
  local snap = db.mailExpiry and db.mailExpiry[char]
  local n, money = 0, 0
  for _, m in ipairs(type(snap) == "table" and snap.mails or {}) do
    if m.k == "sold" and (tonumber(m.x) or 0) > now then
      n = n + 1
      money = money + (tonumber(m.m) or 0)
    end
  end
  return n, money
end

-- Auctions of the character whose expected end fell after `since` and up to now.
function AR.Ended(db, char, now, since)
  if not since then return 0 end -- first login with no stamp: nothing is known about "away"
  local snap = db.owned and db.owned[char]
  local n = 0
  if type(snap) == "table" and type(snap.list) == "table" then
    local t = tonumber(snap.t) or now
    for _, o in ipairs(snap.list) do
      local left = tonumber(o.timeLeftSeconds)
      if o.status ~= SOLD_STATUS and left then
        local e = t + left
        if e > since and e <= now then n = n + 1 end
      end
    end
    return n
  end
  for _, p in ipairs(A.Query.OpenPostings(db)) do
    local hours = A.Query.DURATION_HOURS[p.duration]
    if p.char == char and p.t and hours then
      local e = p.t + hours * 3600
      if e > since and e <= now then n = n + 1 end
    end
  end
  return n
end

function AR.Line(db, char, now)
  local U = A.Util
  local sales, money = AR.Waiting(db, char, now)
  local ended = AR.Ended(db, char, now, db.away and tonumber(db.away[char]) or nil)
  local parts = {}
  if sales > 0 then
    local s = sales .. (sales == 1 and " sale" or " sales") .. " waiting in your mailbox"
    if money > 0 then s = s .. ": " .. U.Coins(money) end
    parts[#parts + 1] = s .. "."
  end
  if ended > 0 then
    parts[#parts + 1] = ended .. (ended == 1 and " auction" or " auctions")
      .. " ended while you were away (sold or expired)." .. (sales > 0 and "" or " Open your mailbox to see.")
  end
  if #parts == 0 then return nil end
  return table.concat(parts, " ")
end

function AR.OnLogin(_, _, isReloadingUi)
  if isReloadingUi or not (A.DB and A.DB.ready) then return end
  local db = A.DB.Get()
  local char, now = A.Util.Char(), time()
  if AR.Enabled() then
    local line = AR.Line(db, char, now)
    if line then A.Print(line) end
  end
  if type(db.away) ~= "table" then db.away = {} end
  db.away[char] = now
end

function AR.OnLogout()
  if not (A.DB and A.DB.ready) then return end
  local db = A.DB.Get()
  if type(db.away) ~= "table" then db.away = {} end
  db.away[A.Util.Char()] = time()
end

A.Events.Register("PLAYER_LOGIN", AR.OnLogin)
A.Events.Register("PLAYER_LOGOUT", AR.OnLogout)

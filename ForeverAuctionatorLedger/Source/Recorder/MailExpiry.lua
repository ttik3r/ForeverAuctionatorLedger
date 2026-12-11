-- Mail expiry warning (AHL-69). Every inbox read stores, for the current character, the mails that
-- hold items or gold with their absolute expiry time:
--   AHLEDGER_DB.mailExpiry[char] = { t, mails = { { s = subject, f = sender, n = attachments, m = copper, x = expiry,
--                                                   k = AH mail kind, i = item name } } }
--   s and f are cut to 40 bytes for display; k and i (Mail.ParseSubject of the full subject, AH mail only)
--   keep the whole item name so the Ledger tools card's To do line can match an expired auction to its relist.
-- A full read replaces the character's snapshot (no mail left = no snapshot). At login one chat line
-- per character with such mail expiring within settings.mailExpiryDays (default 3) days; already
-- expired mail is skipped. The Expiring mail alerts module (A.Modules, "mailexpiry") gates everything here: off, no
-- snapshot is read, no login line prints, and the stored snapshots are dropped (they would be stale when it comes back).
-- Read only: nothing here opens, takes or returns mail.
local A = AHLedger
local L = A.L
local ME = {}
A.MailExpiry = ME

ME.DEFAULT_DAYS = 3
ME.DAYS_CHOICES = { 1, 2, 3, 5, 7, 14 }
local SHORT = 40 -- bytes kept of subject and sender
local DAY = 86400

function ME.Enabled() return A.Modules.On("mailexpiry") end

function ME.Days(s)
  local v = tonumber(s and s.mailExpiryDays)
  return (v and v > 0) and v or ME.DEFAULT_DAYS
end

local function isSecret(v) return issecretvalue and issecretvalue(v) or false end

local function short(v)
  if type(v) ~= "string" or isSecret(v) or v == "" then return nil end
  if #v > SHORT then v = v:sub(1, SHORT):gsub("[\192-\255][\128-\191]*$", "") .. "..." end
  return v
end

-- One inbox row (GetInboxHeaderInfo fields) as { s, f, n, m, x, k, i }; false for mail without items or
-- gold; nil while the client is still loading the row (subject or daysLeft missing). canReply: a player's mail
-- (Mail.AHSubject) is never AH mail, whatever its subject.
function ME.Entry(sender, subject, money, daysLeft, itemCount, now, canReply)
  if subject == nil or type(daysLeft) ~= "number" or isSecret(daysLeft) then return nil end
  if not isSecret(subject) and subject == RETRIEVING_DATA then return nil end
  local n = (not isSecret(itemCount) and tonumber(itemCount)) or (itemCount and 1 or 0)
  local m = (not isSecret(money) and tonumber(money)) or 0
  if n <= 0 and m <= 0 then return false end
  local kind, name
  if type(subject) == "string" and not isSecret(subject) and A.Mail and A.Mail.AHSubject then
    kind, name = A.Mail.AHSubject(subject, canReply)
  end
  return { s = short(subject), f = short(sender), n = n > 0 and n or nil, m = m > 0 and m or nil,
           x = math.floor(now + daysLeft * DAY), k = name and kind or nil, i = kind and name or nil }
end

local function readRow(i, now)
  local _, _, sender, subject, money, _, daysLeft, itemCount, _, _, _, canReply = GetInboxHeaderInfo(i)
  return ME.Entry(sender, subject, money, daysLeft, itemCount, now, canReply)
end

-- Mails with items or gold in the inbox, and the inbox size; nil when any row is still loading
-- (the next MAIL_INBOX_UPDATE reads it again).
function ME.ReadInbox(now)
  local ok, n = pcall(GetInboxNumItems)
  if not ok or type(n) ~= "number" then return nil end
  local mails = {}
  for i = 1, n do
    local okRow, e = pcall(readRow, i, now)
    if not okRow or e == nil then return nil end
    if e then mails[#mails + 1] = e end
  end
  return mails, n
end

function ME.Store(db, char, mails, now)
  db.mailExpiry = db.mailExpiry or {}
  db.mailExpiry[char] = #mails > 0 and { t = now, mails = mails } or nil
end

function ME.Snapshot(event)
  if not (A.DB.ready and ME.Enabled() and GetInboxNumItems and GetInboxHeaderInfo) then return end
  local now = time()
  local mails, n = ME.ReadInbox(now)
  if not mails then return end
  -- at MAIL_SHOW the inbox may not be loaded yet; an empty one is confirmed by MAIL_INBOX_UPDATE
  if event == "MAIL_SHOW" and n == 0 then return end
  ME.Store(A.DB.Get(), A.Util.Char(), mails, now)
end

-- Characters (ignored ones left out) with item or gold mail expiring after now and within days,
-- soonest first: { char, count, items = mails with items, gold = gold-only mails, money, first = seconds left }.
function ME.Due(db, now, days)
  local out, limit = {}, now + days * DAY
  for char, snap in pairs(db.mailExpiry or {}) do
    if not A.Query.IsIgnored(char) then
      local d
      for _, m in ipairs(snap.mails or {}) do
        local x = tonumber(m.x)
        if x and x > now and x <= limit then
          d = d or { char = char, count = 0, items = 0, gold = 0, money = 0 }
          d.count = d.count + 1
          if (m.n or 0) > 0 then d.items = d.items + 1 else d.gold = d.gold + 1 end
          d.money = d.money + (m.m or 0)
          if not d.first or x - now < d.first then d.first = x - now end
        end
      end
      if d then out[#out + 1] = d end
    end
  end
  table.sort(out, function(a, b)
    if a.first ~= b.first then return a.first < b.first end
    return a.char < b.char
  end)
  return out
end

-- "1d 4h", "3h 20m", "45m"; short: the largest unit only ("1d", "3h", "45m").
function ME.Left(sec, short)
  sec = math.max(0, math.floor(sec or 0))
  local d, h, m = math.floor(sec / DAY), math.floor(sec / 3600) % 24, math.floor(sec / 60) % 60
  if d > 0 then return short and L["%sd"]:format(d) or L["%sd %sh"]:format(d, h) end
  if h > 0 then return short and L["%sh"]:format(h) or L["%sh %sm"]:format(h, m) end
  return L["%sm"]:format(math.max(1, m))
end

-- Bare name for a character on the current realm, the full key otherwise.
function ME.Name(char)
  local n, r = char:match("^(.-)%-(.*)$")
  if n and n ~= "" and r == A.Util.Realm() then return n end
  return char
end

-- "2 mails with items", "1 mail with gold", "3 mails with items or gold".
function ME.What(d)
  local kind = d.gold == 0 and L["items"] or d.items == 0 and L["gold"] or L["items or gold"]
  return (d.count == 1 and L["%s mail with %s"] or L["%s mails with %s"]):format(d.count, kind)
end

function ME.Line(d)
  local left = ME.Left(d.first)
  if d.count == 1 then return L["%s has %s expiring in %s."]:format(ME.Name(d.char), ME.What(d), left) end
  return L["%s has %s expiring, the first in %s."]:format(ME.Name(d.char), ME.What(d), left)
end

-- Prints the warning lines; returns how many.
function ME.Warn(now)
  if not A.DB.ready then return 0 end
  local db = A.DB.Get()
  if not ME.Enabled() then return 0 end
  local due = ME.Due(db, now or time(), ME.Days(db.settings))
  if #due > 0 then
    local lines = {}
    for i, d in ipairs(due) do lines[i] = ME.Line(d) end
    A.Print(table.concat(lines, " "))
  end
  return #due
end

A.Events.Register("MAIL_SHOW", ME.Snapshot)
A.Events.Register("MAIL_INBOX_UPDATE", ME.Snapshot)

local warned -- once per UI session
A.Events.Register("PLAYER_ENTERING_WORLD", function()
  if warned then return end
  warned = true
  ME.Warn()
end)

A.Modules.Subscribe(function(key)
  if (key == nil or key == "mailexpiry") and not ME.Enabled() and A.DB.ready then A.DB.Get().mailExpiry = nil end
end)

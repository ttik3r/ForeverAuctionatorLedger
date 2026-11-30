-- Reads AH mail from the inbox and records sales, purchases, expiries, cancels.
--
-- DEDUPE: mail stays in the inbox across opens, so each scan sees old mail.
-- Key per mail = subject|bid|deposit|consignment|count|sendHour:occurrence,
-- where sendTime ~ time() - (30 - daysLeft) * 86400 (AH mail lives 30 days) and
-- sendHour is that rounded to the hour. Rounding can flip across a boundary
-- between scans, so the adjacent hours are checked as "seen" too.
-- Edge case: two identical mails in the same hour. Within one scan, identical
-- base keys get occurrence numbers 1, 2, ..., so both are recorded. Residual
-- risk: if the first of two identical mails is deleted and an identical third
-- arrives within the same hour, it reuses occurrence 2 and is missed.
-- Seen keys are pruned after 31 days.
--
-- PROVISIONAL ROWS: a sold or won mail whose invoice never loaded (Classify "retry") is tracked in
-- memory while it is in the inbox. If it leaves the inbox still unread (a mass opener took it), a
-- row is recorded from the subject (item, count) and the money in the header (the amount taken),
-- with provisional = true. If the same mail later shows a readable invoice, Handle updates that
-- row in place instead of adding a second one.
local A = AHLedger
local M = {}
A.Mail = M

local MAIL_LIFETIME_DAYS = 30
local PRUNE = 31 * 86400

local patterns
local function getPatterns()
  if not patterns then
    local P, G = A.Util.PatternFromGlobal, A.Util.Global
    patterns = {
      expired = P(G("AUCTION_EXPIRED_MAIL_SUBJECT", "Auction expired: %s")),
      cancelled = P(G("AUCTION_REMOVED_MAIL_SUBJECT", "Auction canceled: %s")),
      sold = P(G("AUCTION_SOLD_MAIL_SUBJECT", "Auction successful: %s")),
      won = P(G("AUCTION_WON_MAIL_SUBJECT", "Auction won: %s")),
    }
  end
  return patterns
end

function M.ResetPatterns() patterns = nil end

-- Returns kind ("expired"|"cancelled"|"sold"|"won"), itemName, count|nil.
function M.ParseSubject(subject)
  subject = A.Util.ReadableString(subject, "mail subject")
  if not subject then return nil end
  for kind, pat in pairs(getPatterns()) do
    local rest = subject:match(pat)
    if rest then
      local name, count = A.Util.SplitNameCount(rest)
      return kind, name, count
    end
  end
end

-- m: {subject, money, daysLeft, wasRead, invoice = {GetInboxInvoiceInfo returns}}
-- Returns a normalised event or nil. Returns "retry" when data is not loaded yet.
function M.Classify(m)
  local subjKind, subjName, subjCount = M.ParseSubject(m.subject)
  local inv = m.invoice or {}
  local itype = inv[1]
  if itype == "seller" or itype == "buyer" then
    return {
      kind = itype == "seller" and "sale" or "purchase",
      itemName = inv[2] or subjName, who = inv[3],
      bid = inv[4] or 0, deposit = inv[6] or 0, cut = inv[7] or 0,
      qty = inv[11] or subjCount or 1,
      itemID = itype == "buyer" and A.Util.ItemIDFromLink(A.Util.ReadableString(m.link, "mail item link")) or nil,
    }
  end
  if subjKind == "expired" or subjKind == "cancelled" then
    return { kind = subjKind, itemName = subjName, qty = subjCount or 1 }
  end
  if subjKind == "sold" or subjKind == "won" then
    return "retry" -- invoice not available (yet); do not mark as seen
  end
end

local function baseKey(m, ev)
  return table.concat({ m.subject, ev.bid or "", ev.deposit or "", ev.cut or "", ev.qty }, "|")
end

-- Handles one mail. counts: per-scan occurrence counter. Returns true if recorded.
function M.Handle(m, counts)
  local ev = M.Classify(m)
  if not ev or ev == "retry" then return false end
  local now = time()
  local sendTime = now - (MAIL_LIFETIME_DAYS - (m.daysLeft or MAIL_LIFETIME_DAYS)) * 86400
  local hour = math.floor(sendTime / 3600 + 0.5)
  local base = baseKey(m, ev)
  counts[base] = (counts[base] or 0) + 1
  local occ = counts[base]
  local seen = A.DB.Get().seenMail
  local function key(h) return base .. "|" .. h .. ":" .. occ end
  if seen[key(hour)] or seen[key(hour - 1)] or seen[key(hour + 1)] then return false end
  seen[key(hour)] = now

  local t = math.floor(sendTime)
  if M.Upgrade(ev, t) then return true end
  if ev.kind == "sale" then
    local mismatch
    if m.wasRead == false and (m.money or 0) > 0
       and m.money ~= ev.bid - ev.cut + ev.deposit then
      mismatch = m.money
    end
    A.Match.RecordSale({ itemName = ev.itemName, qty = ev.qty, gross = ev.bid,
      cut = ev.cut, depositBack = ev.deposit, buyer = ev.who, t = t,
      moneyMismatch = mismatch })
  elseif ev.kind == "purchase" then
    A.Purchase.Record({ itemName = ev.itemName, qty = ev.qty, price = ev.bid,
      seller = ev.who, t = t, itemID = ev.itemID })
  else
    A.Match.RecordFailure(ev.kind, { itemName = ev.itemName, qty = ev.qty, t = t })
  end
  return true
end

-- Replaces a provisional row for the same mail with the real invoice numbers, in place (the
-- posting it consumed stays consumed). Returns true when one was upgraded.
function M.Upgrade(ev, t)
  local db, char = A.DB.Get(), A.Util.Char()
  local list = ev.kind == "sale" and db.sales or ev.kind == "purchase" and db.purchases
  if not list then return false end
  for i = #list, 1, -1 do
    local r = list[i]
    if r.provisional and r.char == char and r.itemName == ev.itemName and r.qty == ev.qty
       and math.abs((r.t or 0) - t) <= 7200
       and (ev.kind ~= "sale" or r.gross == ev.bid - ev.cut + ev.deposit) then
      r.provisional = nil
      if ev.kind == "sale" then
        r.gross, r.cut, r.depositBack, r.buyer = ev.bid, ev.cut, ev.deposit, ev.who
        r.ah = r.ah or A.Util.AHFromCut(ev.bid, ev.cut)
      else
        r.price, r.seller = ev.bid, ev.who
        r.unit = r.qty > 0 and math.floor(ev.bid / r.qty) or ev.bid
        r.itemID = ev.itemID or r.itemID
      end
      A.Data.Changed()
      return true
    end
  end
  return false
end

-- ## Provisional rows ------------------------------------------------------------------------

local pending = {}   -- pkey -> { subject, kind, name, count, hour, money, daysLeft, taken, now }
local indexKey = {}  -- inbox index -> pkey, from the latest scan

local function sendTimeOf(daysLeft, now)
  return now - (MAIL_LIFETIME_DAYS - (daysLeft or MAIL_LIFETIME_DAYS)) * 86400
end

local function findPending(subject, hour, occ)
  for _, h in ipairs({ hour, hour - 1, hour + 1 }) do
    local k = subject .. "|" .. h .. ":" .. occ
    if pending[k] then return k, pending[k] end
  end
end

-- The mail is gone and its invoice was never read: record it from subject and money.
function M.RecordProvisional(e)
  local seen = A.DB.Get().seenMail
  local function key(h) return "prov|" .. e.subject .. "|" .. h .. ":" .. e.occ end
  if seen[key(e.hour)] or seen[key(e.hour - 1)] or seen[key(e.hour + 1)] then return false end
  seen[key(e.hour)] = e.now
  local t = math.floor(sendTimeOf(e.daysLeft, e.now))
  local rec
  if e.kind == "sold" then
    rec = A.Match.RecordSale({ itemName = e.name, qty = e.count or 1, gross = e.money or 0,
      cut = 0, depositBack = 0, t = t })
  else
    rec = A.Purchase.Record({ itemName = e.name, qty = e.count or 1, price = 0, t = t })
  end
  rec.provisional = true
  return true
end

-- Called after a scan: pending mails not seen this scan have left the inbox.
local function settle(scanId, final)
  for k, e in pairs(pending) do
    if e.scan ~= scanId and (final or e.taken) then
      pending[k] = nil
      pcall(M.RecordProvisional, e)
    end
  end
end

-- A take call on inbox index i (hook, runs after the call; the server removes the mail later):
-- remember the money the header shows for it.
function M.NoteTake(i)
  local k = indexKey[i]
  local e = k and pending[k]
  if not e then return end
  e.taken = true
  local okH, _, _, _, subject, money = pcall(GetInboxHeaderInfo, i)
  if okH and subject == e.subject and type(money) == "number" then e.money = money end
end

local function readMail(i)
  local _, _, _, subject, money, _, daysLeft, _, wasRead = GetInboxHeaderInfo(i)
  if not subject or subject == RETRIEVING_DATA then return nil end
  local link
  if GetInboxItemLink then
    local okL, l = pcall(GetInboxItemLink, i, 1)
    if okL then link = A.Util.ReadableString(l, "mail item link") end
  end
  return { subject = subject, money = money, daysLeft = daysLeft, wasRead = wasRead,
           invoice = { GetInboxInvoiceInfo(i) }, link = link }
end

local scanSeq = 0

-- opts.open: first scan after MAIL_SHOW. The inbox list may not be loaded yet, so mails that
-- vanished are only settled when a take was seen on them.
function M.Scan(opts)
  if not A.DB.ready then return end
  local okN, n = pcall(GetInboxNumItems)
  if not okN or not n then return end
  local counts, pcounts = {}, {}
  scanSeq = scanSeq + 1
  indexKey = {}
  for i = 1, n do
    local ok, m = pcall(readMail, i)
    if ok and m then
      local subjKind, subjName, subjCount = M.ParseSubject(m.subject)
      local pk
      if subjKind == "sold" or subjKind == "won" then
        local hour = math.floor(sendTimeOf(m.daysLeft, time()) / 3600 + 0.5)
        local pb = m.subject .. "|" .. hour
        pcounts[pb] = (pcounts[pb] or 0) + 1
        local fk, fe = findPending(m.subject, hour, pcounts[pb])
        pk = fk or (pb .. ":" .. pcounts[pb])
        indexKey[i] = pk
        if M.Classify(m) == "retry" then
          local e = fe or { subject = m.subject, kind = subjKind, name = subjName, count = subjCount,
            occ = pcounts[pb], hour = hour }
          e.money, e.daysLeft, e.now, e.scan = m.money or e.money, m.daysLeft, time(), scanSeq
          pending[pk] = e
        else
          pending[pk] = nil -- invoice readable: Handle records it
        end
      end
      pcall(M.Handle, m, counts)
    end
  end
  settle(scanSeq, not (type(opts) == "table" and opts.open))
  local seen, now = A.DB.Get().seenMail, time()
  for k, t in pairs(seen) do
    if now - t > PRUNE then seen[k] = nil end
  end
  A.Match.MarkLost(now)
end

A.Events.Register("MAIL_INBOX_UPDATE", function() M.Scan() end)
-- Read headers and invoices as soon as the mailbox opens, before any opener acts.
A.Events.Register("MAIL_SHOW", function() M.Scan({ open = true }) end)

-- Mass openers (Postal, TSM and friends) take many mails in one burst, and a mail can leave
-- the inbox before our MAIL_INBOX_UPDATE scan sees it. Our hooks run after the Blizzard call
-- (hooksecurefunc), so the scan on a take call still sees the taken mail only because the server
-- removes it later, at the next inbox update. A burst is scanned once, since the first scan
-- already saw every mail in it. The dedupe keys make the extra scans harmless.
local PRESCAN_GAP = 0.25 -- seconds
local lastPrescan

function M.Prescan(index)
  if not A.DB.ready then return end
  local t = GetTime and GetTime() or 0
  if not (lastPrescan and t >= lastPrescan and t - lastPrescan < PRESCAN_GAP) then
    lastPrescan = t
    M.Scan()
  end
  if type(index) == "number" then pcall(M.NoteTake, index) end
end

-- Functions an opener calls to take or delete mail. Hooked wherever they exist, globally or on
-- C_Mail, so a rename between client builds only loses that one hook.
M.TAKE_FUNCTIONS = { "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem" }

function M.InstallHooks()
  local hooked = {}
  local function hook(owner, label, name)
    if type(owner) ~= "table" or type(owner[name]) ~= "function" then return end
    if pcall(hooksecurefunc, owner, name, function(...) pcall(M.Prescan, ...) end) then hooked[#hooked + 1] = label .. name end
  end
  for _, name in ipairs(M.TAKE_FUNCTIONS) do
    hook(_G, "", name)
    hook(C_Mail, "C_Mail.", name)
  end
  M.hooked = hooked
end

A.OnReady(M.InstallHooks)

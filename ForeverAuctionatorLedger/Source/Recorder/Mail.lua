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

function M.Scan()
  if not A.DB.ready then return end
  local okN, n = pcall(GetInboxNumItems)
  if not okN or not n then return end
  local counts = {}
  for i = 1, n do
    local ok, m = pcall(readMail, i)
    if ok and m then pcall(M.Handle, m, counts) end
  end
  local seen, now = A.DB.Get().seenMail, time()
  for k, t in pairs(seen) do
    if now - t > PRUNE then seen[k] = nil end
  end
  A.Match.MarkLost(now)
end

A.Events.Register("MAIL_INBOX_UPDATE", M.Scan)

-- Mass openers (Postal, TSM and friends) take many mails in one burst, and a mail can leave
-- the inbox before our MAIL_INBOX_UPDATE scan sees it. Every take call scans the inbox first
-- (the taken mail is still listed while the call runs); a burst is scanned once, since the
-- first scan already saw every mail in it. The dedupe keys make the extra scans harmless.
local PRESCAN_GAP = 0.25 -- seconds
local lastPrescan

function M.Prescan()
  if not A.DB.ready then return end
  local t = GetTime and GetTime() or 0
  if lastPrescan and t >= lastPrescan and t - lastPrescan < PRESCAN_GAP then return end
  lastPrescan = t
  M.Scan()
end

-- Functions an opener calls to take or delete mail. Hooked wherever they exist, globally or on
-- C_Mail, so a rename between client builds only loses that one hook.
M.TAKE_FUNCTIONS = { "TakeInboxMoney", "TakeInboxItem", "AutoLootMailItem", "DeleteInboxItem" }

function M.InstallHooks()
  local hooked = {}
  local function hook(owner, label, name)
    if type(owner) ~= "table" or type(owner[name]) ~= "function" then return end
    if pcall(hooksecurefunc, owner, name, function() pcall(M.Prescan) end) then hooked[#hooked + 1] = label .. name end
  end
  for _, name in ipairs(M.TAKE_FUNCTIONS) do
    hook(_G, "", name)
    hook(C_Mail, "C_Mail.", name)
  end
  M.hooked = hooked
end

A.OnReady(M.InstallHooks)

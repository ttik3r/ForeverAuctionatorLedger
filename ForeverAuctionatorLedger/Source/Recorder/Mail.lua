-- Reads AH mail from the inbox and records sales, purchases, expiries, cancels.
--
-- DEDUPE: mail stays in the inbox across opens, so each scan sees old mail. A mail is its character plus
-- its content (subject|bid|deposit|consignment|count) plus its send time, estimated as
-- time() - (30 - daysLeft) * 86400 (AH mail lives 30 days; daysLeft is fractional, so the estimate holds
-- to seconds). seenMail["<char>|<content>"] lists the send times of the mails recorded with that content.
-- A scan matches the mails of one content (a group) to that list as a whole, one to one: every listed time
-- is claimed by at most one mail, identical mails each claim a listed time of their own, and the closest
-- pairs are made first. A mail may claim:
-- * a time within SEND_SLACK seconds of its own send time, or
-- * a time it claimed in an earlier scan, when its send time estimate moved by no more than the clock did
--   since (a client that serves a cached inbox refreshes daysLeft only on an inbox reload).
--   A match within SEND_SLACK always goes before a claim, so a mail that matches a time that way gets it
--   ahead of a mail that only claims it. A time that no mail takes that way stays open to claims even
--   when some mail is within SEND_SLACK of it: that mail took a closer time, and holding this one back
--   would only make a mail that is already listed look new.
--   Claims are kept across mailbox visits (in memory); a complete scan keeps only the claims it made, and
--   the first scan after MAIL_SHOW, which may see an inbox not loaded yet, only adds to them.
-- A mail that claims nothing is new: it is recorded and its send time is listed.
-- A complete scan (every mail read and listed, not the first of a visit) also marks the listed times of this
-- character that no mail claimed as gone: their mail left the inbox. The marks are saved, in
-- seenMail["gone|<char>|<content>"] (one entry per gone time), so they outlive a reload. A gone time is kept, so
-- a mail that shows again with the same send time (within GONE_SLACK: two reads of one mail differ by a second)
-- is still the same mail, but it no longer claims a newer identical mail sent within SEND_SLACK (six identical
-- buyouts within a minute: the later mails read as the earlier ones, taken). A scan that shows a gone time's
-- mail again clears the mark. Not told apart: a new mail sent within GONE_SLACK of a gone mail's time that is
-- first seen after that mail was taken and found gone, and any gone mail from before the marks existed (saves of
-- an older build) until a complete scan has marked it.
-- Times are pruned 31 days after the send time. seenMailOld holds keys of the old account-wide format
-- ("<content>|<send hour>:<occurrence>"), still honoured until they age out; a mail found there is
-- listed in the new form.
--
-- PROVISIONAL ROWS: a sold or won mail whose invoice never loaded (Classify "retry") is tracked in
-- memory while it is in the inbox. If it leaves the inbox still unread (a mass opener took it), a row is
-- recorded with provisional = true: a sale from the subject (item, count) and the money in the header
-- (the amount taken); a purchase, whose mail carries no money, at the market price (Purchase.MarketUnit),
-- also flagged estimated = true, or nothing when no market price is known. It is recorded once per
-- character, subject, money and occurrence within PROV_SLACK of its send time (identical mails of one scan are
-- told apart by the occurrence; two reads of one unread mail differ by seconds). If the same mail later
-- shows a readable invoice, Handle updates that row in place instead of adding a second one.
--
-- WHEN THE MONEY ARRIVES: the sale is booked at the sale (Match.RecordSale), but its money reaches the wallet when
-- the mail is taken, which can be days later. A sale recorded from a mail that still holds its money (or whose
-- invoice says the money is still to come) gets inMail = its send time estimate. The first complete scan after that
-- no longer finding the mail with money on it stores takenT = that time and clears inMail, so the gold on hand
-- comparison (DeskData.Sources) counts the money when the wallet got it. A sale with neither field (recorded by an
-- older build, imported, or from a mail already empty) is counted at its sale time as before. A mail that ran out its
-- 30 days with the money in it is cleared without a take time. A sale recorded provisionally (the mail left unread)
-- is taken at that moment.
local A = FAL
local M = {}
A.Mail = M

local MAIL_LIFETIME_DAYS = 30
local PRUNE = 31 * 86400
local SEND_SLACK = 120   -- seconds a send time estimate may differ between two reads of one mail
local GONE_SLACK = 1     -- the same for a listed time whose mail a complete scan found gone: only a read of that very mail (the
                         -- estimate of a fresh read moves by up to a second between reads), so it cannot claim a newer mail
local PROV_SLACK = 5     -- and for a provisional row's time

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

-- The subject of AH mail: ParseSubject's kind, name and count, or nil on mail a player can answer (canReply set:
-- any readable true value). A player can type an AH subject but can't send mail that cannot be answered; a client
-- that does not say (canReply nil or secret) is trusted.
function M.AHSubject(subject, canReply)
  if A.Util.Readable(canReply) and canReply then return nil end
  return M.ParseSubject(subject)
end

-- m: {subject, money, daysLeft, wasRead, canReply, invoice = {GetInboxInvoiceInfo returns}}
-- Returns a normalised event or nil. Returns "retry" when data is not loaded yet.
function M.Classify(m)
  local subjKind, subjName, subjCount = M.AHSubject(m.subject, m.canReply)
  local inv = m.invoice or {}
  local itype = inv[1]
  if itype == "seller" or itype == "buyer" then
    local function num(v) return type(v) == "number" and A.Util.Readable(v) and v or nil end
    local link = itype == "buyer" and A.Util.ReadableString(m.link, "mail item link") or nil
    return {
      delay = itype == "seller" and num(inv[8]) or nil, etaHour = itype == "seller" and num(inv[9]) or nil,
      etaMin = itype == "seller" and num(inv[10]) or nil,
      kind = itype == "seller" and "sale" or "purchase",
      itemName = inv[2] or subjName, who = inv[3],
      bid = inv[4] or 0, deposit = inv[6] or 0, cut = inv[7] or 0,
      qty = inv[11] or subjCount or 1,
      itemID = link and A.Util.ItemIDFromLink(link) or nil, link = link,
    }
  end
  if subjKind == "expired" or subjKind == "cancelled" then
    -- the returned item is attached: its link names the item even when no posting of ours matches
    local link = A.Util.ReadableString(m.link, "mail item link")
    return { kind = subjKind, itemName = subjName, qty = subjCount or 1, link = link, itemID = A.Util.ItemIDFromLink(link) }
  end
  if subjKind == "sold" or subjKind == "won" then
    return "retry" -- invoice not available (yet); do not mark as seen
  end
end

local function baseKey(m, ev)
  return table.concat({ m.subject, ev.bid or "", ev.deposit or "", ev.cut or "", ev.qty }, "|")
end

local function sendTimeOf(daysLeft, now)
  return now - (MAIL_LIFETIME_DAYS - (daysLeft or MAIL_LIFETIME_DAYS)) * 86400
end

-- Send times claimed in earlier scans of this mailbox visit: live["<char>|<content>"][listed time] =
-- { tl = send time estimate then, at = time() then }.
local live = {}
-- The listed send times a complete scan found no mail for are saved as seenMail["gone|<char>|<content>"], a list with
-- one entry per gone time.
local GONE = "gone|"

-- How far a listed send time st is from a mail estimated at t now, as a score (lower is a closer match); nil when
-- it cannot be that mail. lv: claims of this content from earlier scans; isGone: st's mail left the inbox, so only
-- a read of that very mail matches (within GONE_SLACK). Otherwise a match within SEND_SLACK scores its distance;
-- a match through a claim (the estimate moved with the clock) scores above every such one, so a mail only takes
-- through a claim what no mail matches within SEND_SLACK.
local function distance(st, t, lv, now, isGone)
  local d = math.abs(t - st)
  if isGone then return d <= GONE_SLACK and d or nil end
  if d <= SEND_SLACK then return d end
  local e = lv and lv[st]
  if not e then return nil end
  local moved, elapsed = t - e.tl, now - e.at
  if moved < -SEND_SLACK or moved > elapsed + SEND_SLACK then return nil end
  return SEND_SLACK + 1 + math.min(math.abs(moved), math.abs(moved - elapsed))
end

-- An old-format key for this content (or provisional subject) near send time t; removed when found.
local function takeOld(db, base, t, occ)
  local old = db.seenMailOld
  if not old then return false end
  local hour = math.floor(t / 3600 + 0.5)
  for h = hour - 1, hour + 1 do
    local k = base .. "|" .. h .. ":" .. occ
    if old[k] then old[k] = nil; return true end
  end
  return false
end

-- The mails of one scan with the same character and content, matched to the listed send times together:
-- g.mails[j] = { t = send time estimate, i = its index in the list once matched, new = true when it claimed no
-- listed time }; g.used[i] = the list index is claimed.
local function register(scan, m, gk, t)
  scan.groups, scan.entry = scan.groups or {}, scan.entry or {}
  local g = scan.groups[gk]
  if not g then g = { mails = {}, used = {} }; scan.groups[gk] = g end
  local e = { t = t }
  g.mails[#g.mails + 1] = e
  scan.entry[m] = e
  return e, g
end

-- Matches the mails of g not matched yet to the list, closest pairs first, each listed time and each mail once;
-- the rest are new and get their send time listed.
local function plan(db, gk, g, now)
  local list = db.seenMail[gk]
  if not list then list = {}; db.seenMail[gk] = list end
  local goneOf = {}
  for _, st in ipairs(db.seenMail[GONE .. gk] or {}) do goneOf[st] = (goneOf[st] or 0) + 1 end
  local isGone = {} -- the first entries of a time with gone entries are the gone ones
  for i, st in ipairs(list) do
    if goneOf[st] and goneOf[st] > 0 then isGone[i], goneOf[st] = true, goneOf[st] - 1 end
  end
  local cands = {}
  for j, e in ipairs(g.mails) do
    if not e.i then
      for i, st in ipairs(list) do
        if not g.used[i] then
          local d = distance(st, e.t, live[gk], now, isGone[i])
          if d then cands[#cands + 1] = { d = d, j = j, i = i } end
        end
      end
    end
  end
  table.sort(cands, function(x, y)
    if x.d ~= y.d then return x.d < y.d end
    if x.j ~= y.j then return x.j < y.j end
    return x.i < y.i
  end)
  for _, c in ipairs(cands) do
    local e = g.mails[c.j]
    if not e.i and not g.used[c.i] then e.i = c.i; g.used[c.i] = true end
  end
  for _, e in ipairs(g.mails) do
    if not e.i then
      e.i, e.new = #list + 1, true
      list[e.i] = e.t
      g.used[e.i] = true
    end
  end
end

-- True when this mail was recorded before. Either way it claims its listed send time for this scan.
local function seenBefore(db, base, m, t, now, scan)
  local gk = A.Util.Char() .. "|" .. base
  scan.live, scan.occ = scan.live or {}, scan.occ or {}
  local e, g = scan.entry and scan.entry[m], scan.groups and scan.groups[gk]
  if not e then e, g = register(scan, m, gk, t) end
  if not e.i then plan(db, gk, g, now) end
  local occ = (scan.occ[base] or 0) + 1 -- the old format numbered identical mails per scan
  scan.occ[base] = occ
  scan.live[gk] = scan.live[gk] or {}
  scan.live[gk][db.seenMail[gk][e.i]] = { tl = t, at = now }
  return not e.new or takeOld(db, base, t, occ)
end

-- After a complete scan: the listed send times of this character that no mail claimed belong to mail that left the
-- inbox. A group with a mail Handle did not get to is left as it was.
local function markGone(db, scan)
  local prefix = A.Util.Char() .. "|"
  local marked = {}
  for gk, list in pairs(db.seenMail) do
    local g = scan.groups and scan.groups[gk]
    local settled = gk:sub(1, #prefix) == prefix
    if g and settled then
      for _, e in ipairs(g.mails) do if not e.i then settled = false end end
    end
    if settled then
      local marks = nil
      for i, st in ipairs(list) do
        if not (g and g.used[i]) then
          marks = marks or {}
          marks[#marks + 1] = st
        end
      end
      marked[GONE .. gk] = marks or false
    end
  end
  for k, marks in pairs(marked) do db.seenMail[k] = marks or nil end
end

-- Handles one mail. scan: state shared by the mails of one scan. ev: the mail's Classify result when the
-- caller already has it (Scan reads each mail once). Returns true if recorded.
function M.Handle(m, scan, ev)
  if ev == nil then ev = M.Classify(m) end
  if ev == "retry" then scan.incomplete = true end
  if not ev or ev == "retry" then return false end
  local now = time()
  local e = scan.entry and scan.entry[m]
  local t = e and e.t or math.floor(sendTimeOf(m.daysLeft, now))
  if seenBefore(A.DB.Get(), baseKey(m, ev), m, t, now, scan) then return false end

  if M.Upgrade(ev, t) then return true end
  if ev.kind == "sale" then
    local mismatch
    if m.wasRead == false and (m.money or 0) > 0
       and m.money ~= ev.bid - ev.cut + ev.deposit then
      mismatch = m.money
    end
    local rec = A.Match.RecordSale({ itemName = ev.itemName, qty = ev.qty, gross = ev.bid,
      cut = ev.cut, depositBack = ev.deposit, buyer = ev.who, t = t,
      moneyMismatch = mismatch })
    if (m.money or 0) > 0 or (ev.delay or 0) > 0 then M.Wait(rec, t) end
  elseif ev.kind == "purchase" then
    A.Purchase.Record({ itemName = ev.itemName, qty = ev.qty, price = ev.bid,
      seller = ev.who, t = t, itemID = ev.itemID, link = ev.link })
  else
    A.Match.RecordFailure(ev.kind, { itemName = ev.itemName, qty = ev.qty, t = t, itemID = ev.itemID, link = ev.link })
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
       and math.abs((r.mailT or r.t or 0) - t) <= 7200
       and (ev.kind ~= "sale" or r.gross == ev.bid - ev.cut + ev.deposit) then
      r.provisional, r.estimated = nil, nil
      if ev.kind == "sale" then
        r.gross, r.cut, r.depositBack, r.buyer = ev.bid, ev.cut, ev.deposit, ev.who
        r.ah = r.ah or A.Util.AHFromCut(ev.bid, ev.cut)
      else
        r.price, r.seller = ev.bid, ev.who
        r.unit = r.qty > 0 and math.floor(ev.bid / r.qty) or ev.bid
        r.itemID = ev.itemID or r.itemID
        r.link = ev.link or r.link
      end
      A.Data.Changed()
      return true
    end
  end
  return false
end

-- ## Provisional rows ------------------------------------------------------------------------

local PENDING_SLACK = 7200 -- seconds an unread mail's send time estimate may move between two scans
local waiting = { byChar = {} } -- character -> the sale records of this save still waiting for their money (inMail)
local pending = {}   -- pkey -> { subject, kind, name, count, occ, occOld, t, money, daysLeft, taken, now, scan }
local indexKey = {}  -- inbox index -> pkey, from the latest scan
local pendingSeq = 0
local MAINT_GAP = 300 -- seconds between the prune / MarkLost passes of the inbox scans
local lastMaint

-- The pending entry of this subject, not yet claimed by a mail of scan scanId, whose send time is
-- nearest t. Matching by time, not by clock-hour bucket, keeps two mails of one subject apart wherever
-- the hour boundary falls: each claims its own entry. An unread mail may be matched within PENDING_SLACK
-- (a cached inbox serves a stale daysLeft, a reload corrects it again); a readable one (readable = true)
-- only within the drift the clock allows since the entry was last seen, so it never takes the entry of
-- another, unread mail that has left the inbox. A mail whose money differs from the entry's is another
-- mail. A readable mail whose money is known and equal to the entry's may match within PENDING_SLACK too:
-- the same mail can come back readable with a corrected daysLeft, and a provisional row left for a mail
-- that was in fact read is worse than the ambiguity this reopens (two same-price mails more than the
-- drift allowance apart, one readable, the other gone unread). Two identical mails closer than the drift
-- allowance cannot be told apart.
local function findPending(subject, t, scanId, money, now, readable)
  local best, bd
  for k, e in pairs(pending) do
    if e.subject == subject and e.scan ~= scanId
       and not (type(money) == "number" and type(e.money) == "number" and money > 0 and e.money > 0
                and money ~= e.money) then
      local d = math.abs(t - e.t)
      local sameMoney = type(money) == "number" and type(e.money) == "number" and money > 0 and money == e.money
      local limit = (not readable or sameMoney) and PENDING_SLACK or (now - e.now + SEND_SLACK)
      if d <= limit and (not bd or d < bd or (d == bd and k < best)) then best, bd = k, d end
    end
  end
  return best, best and pending[best]
end

-- Forgets the unread mails being tracked (tests start each case from a clean slate).
function M.Reset()
  pending, indexKey, pendingSeq, lastMaint, live = {}, {}, 0, nil, {}
  waiting = { byChar = {} }
end

-- A sold or won mail is gone and its invoice was never read: record it from the subject, once per
-- character, subject, money and occurrence within SEND_SLACK of its send time. A sale takes the money
-- taken; a purchase the market price (estimated), and is not recorded when there is none.
function M.RecordProvisional(e)
  local db = A.DB.Get()
  local t = math.floor(sendTimeOf(e.daysLeft, e.now))
  local gk = "prov|" .. A.Util.Char() .. "|" .. e.subject .. "|" .. tostring(e.money or "") .. ":" .. tostring(e.occ or 1)
  local list = db.seenMail[gk] or {}
  for _, st in ipairs(list) do
    if math.abs(t - st) <= PROV_SLACK then return false end -- the mail of a listed time is gone: only itself shows again
  end
  local qty, unit, itemID = e.count or 1, nil, nil
  if e.kind == "won" then
    unit, itemID = A.Purchase.MarketUnit(e.name, t)
    if not unit then
      A.Debug("won mail left the inbox before its invoice loaded, no market price: " .. tostring(e.subject) .. " (recorded if it shows again)")
      return false
    end
  end
  list[#list + 1] = t
  db.seenMail[gk] = list
  if takeOld(db, "prov|" .. e.subject, t, e.occOld or e.occ) then return false end
  local rec
  if e.kind == "won" then
    rec = A.Purchase.Record({ itemName = e.name, qty = qty, price = unit * qty, t = t, itemID = itemID, mkt = unit })
    rec.estimated = true
  else
    rec = A.Match.RecordSale({ itemName = e.name, qty = qty, gross = e.money or 0, cut = 0, depositBack = 0, t = t })
  end
  rec.provisional = true
  if e.kind ~= "won" then rec.takenT = math.floor(time()) end -- the mail is gone: its money was taken
  return true
end

-- ## Sale money in the mail ------------------------------------------------------------------

local WAIT_LOOKBACK = 34 * 86400 -- a waiting sale's mail is at most 30 days old, the sale at most a day older
-- The waiting sales of char: read from the sales (newest first, as far back as a mail can be) once per save and
-- character, then kept as sales are added and taken.
local function waitingOf(db, char, now)
  if waiting.db ~= db then waiting = { db = db, byChar = {} } end
  local list = waiting.byChar[char]
  if not list then
    list = {}
    for i = #db.sales, 1, -1 do
      local r = db.sales[i]
      if (r.t or 0) < now - WAIT_LOOKBACK then break end
      if r.char == char and type(r.inMail) == "number" and not r.takenT then list[#list + 1] = r end
    end
    waiting.byChar[char] = list
  end
  return list
end

-- A sale recorded from a mail that still holds its money: waits for the take. t: the mail's send time estimate.
function M.Wait(rec, t)
  local list = waitingOf(A.DB.Get(), rec.char or A.Util.Char(), time()) -- reads the sales: rec may be in it
  rec.inMail = t
  for _, r in ipairs(list) do if r == rec then return end end
  list[#list + 1] = rec
end

-- After a complete scan: a waiting sale whose mail the inbox no longer holds money for was taken, now. evs, mails: the
-- scan's Classify results and mails by inbox index. A mail is its sale by item, count and amounts; among identical
-- ones the nearest send time estimate is the sale's, however far off (a cached inbox serves a stale daysLeft until
-- the next reload, so the estimate drifts by hours), and two mails of the same time are interchangeable.
local function markTaken(db, evs, mails, n, now)
  local list = waitingOf(db, A.Util.Char(), now)
  if #list == 0 then return end
  local held = {}
  for i = 1, n do
    local ev, m = evs[i], mails[i]
    if type(ev) == "table" and ev.kind == "sale" and m and ((m.money or 0) > 0 or (ev.delay or 0) > 0) then
      local t, best, bd = math.floor(sendTimeOf(m.daysLeft, now)), nil, nil
      for j, r in ipairs(list) do
        if not held[j] and r.itemName == ev.itemName and r.qty == ev.qty and r.gross == ev.bid and r.cut == ev.cut
           and (r.depositBack or 0) == ev.deposit then
          local d = math.abs(r.inMail - t)
          if not bd or d < bd then best, bd = j, d end
        end
      end
      if best then held[best] = true end
    end
  end
  local keep, changed = {}, false
  for j, r in ipairs(list) do
    if held[j] then
      keep[#keep + 1] = r
    else
      -- Past its 30 days the money is lost, not taken, and stays a visible gap. inMail is an estimate of the send time, an hour
      -- either way, so a mail gone near its 30 days counts as taken.
      r.takenT = now - r.inMail < MAIL_LIFETIME_DAYS * 86400 + 3600 and now or nil
      r.inMail, changed = nil, true
    end
  end
  waiting.byChar[A.Util.Char()] = keep
  if changed then A.Data.Changed() end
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

-- Drops send times older than PRUNE, and old-format keys first seen longer ago than that.
local function prune(db, now)
  for gk, list in pairs(db.seenMail) do
    local j = 0
    for i = 1, #list do
      if now - list[i] <= PRUNE then j = j + 1; list[j] = list[i] end
    end
    for i = #list, j + 1, -1 do list[i] = nil end
    if j == 0 then db.seenMail[gk] = nil end
  end
  local old = db.seenMailOld
  if old then
    for k, t in pairs(old) do
      if now - t > PRUNE then old[k] = nil end
    end
    if next(old) == nil then db.seenMailOld = nil end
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
  local _, _, _, subject, money, _, daysLeft, _, wasRead, _, _, canReply = GetInboxHeaderInfo(i)
  if not subject or subject == RETRIEVING_DATA then return nil end
  local link
  if GetInboxItemLink then
    local okL, l = pcall(GetInboxItemLink, i, 1)
    if okL then link = A.Util.ReadableString(l, "mail item link") end
  end
  return { subject = subject, money = money, daysLeft = daysLeft, wasRead = wasRead, canReply = canReply,
           invoice = { GetInboxInvoiceInfo(i) }, link = link }
end

local scanSeq = 0

-- opts.open: first scan after MAIL_SHOW. The inbox list may not be loaded yet, so mails that
-- vanished are only settled when a take was seen on them.
function M.Scan(opts)
  if not A.DB.ready then return end
  local okN, n, total = pcall(GetInboxNumItems)
  if not okN or not n then return end
  local scan, pcounts, mails, retry, evs = {}, {}, {}, {}, {}
  scanSeq = scanSeq + 1
  if A.MailSummary and A.MailSummary.ClearWaiting then A.MailSummary.ClearWaiting() end -- re-noted from this inbox read
  indexKey = {}
  local db, now = A.DB.Get(), time()
  for i = 1, n do
    local ok, m = pcall(readMail, i)
    if not (ok and m) then scan.incomplete = true end
    mails[i] = ok and m or false
    -- listed send times a mail of this scan matches within SEND_SLACK are its own
    local okC, ev = false, nil
    if mails[i] then okC, ev = pcall(M.Classify, m) end
    retry[i] = okC and ev == "retry"
    if okC then evs[i] = ev or false elseif mails[i] then scan.incomplete = true end -- not read: not the whole inbox
    if okC and type(ev) == "table" and ev.kind == "sale" and (ev.delay or 0) > 0 then
      -- pending sale invoice: log what the client says so a PC session can confirm the delay (research.md probes)
      A.Util.DebugLog("invoice-eta|" .. tostring(m.subject) .. "|" .. tostring(m.daysLeft),
        "pending sale invoice: moneyDelay " .. tostring(ev.delay) .. ", eta " .. tostring(ev.etaHour) .. ":" .. tostring(ev.etaMin))
      if A.MailSummary and A.MailSummary.NoteWaiting then
        A.MailSummary.NoteWaiting(tostring(m.subject) .. "|" .. tostring(m.daysLeft), ev.delay)
      end
    end
    if okC and type(ev) == "table" then
      register(scan, m, A.Util.Char() .. "|" .. baseKey(m, ev), math.floor(sendTimeOf(m.daysLeft, now)))
    end
  end
  -- Sold and won mails: those with an unreadable invoice claim their pending entry first, readable ones
  -- (which only drop an entry of their own) after, so a readable mail never takes an unread mail's entry.
  local sw, occs, pnow = {}, {}, time()
  for i = 1, n do
    local m = mails[i]
    local kind, name, count = M.AHSubject(m and m.subject, m and m.canReply)
    if kind == "sold" or kind == "won" then
      local t = sendTimeOf(m.daysLeft, pnow)
      -- occ numbers the mails of one subject in this scan; occOld the old "<subject>|<send hour>:<occurrence>"
      -- keys' numbering, which takeOld still reads
      local pb = m.subject .. "|" .. math.floor(t / 3600 + 0.5)
      pcounts[pb] = (pcounts[pb] or 0) + 1
      occs[m.subject] = (occs[m.subject] or 0) + 1
      sw[i] = { kind = kind, name = name, count = count, t = t, occOld = pcounts[pb], occ = occs[m.subject] }
    end
  end
  for i = 1, n do
    local w = sw[i]
    if w and retry[i] then
      local m = mails[i]
      local fk, e = findPending(m.subject, w.t, scanSeq, m.money, pnow, false)
      if not fk then pendingSeq = pendingSeq + 1; fk = pendingSeq end
      e = e or { subject = m.subject, kind = w.kind, name = w.name, count = w.count, occ = w.occ, occOld = w.occOld }
      e.t = w.t
      e.money, e.daysLeft, e.now, e.scan = m.money or e.money, m.daysLeft, pnow, scanSeq
      pending[fk] = e
      indexKey[i] = fk
    end
  end
  for i = 1, n do
    local w = sw[i]
    if w and not retry[i] then
      local fk = findPending(mails[i].subject, w.t, scanSeq, mails[i].money, pnow, true)
      if fk then pending[fk] = nil end -- invoice readable: Handle records it
    end
  end
  for i = 1, n do
    if mails[i] then pcall(M.Handle, mails[i], scan, evs[i]) end
  end
  local open = type(opts) == "table" and opts.open
  settle(scanSeq, not open)
  -- the inbox is the whole truth only when every mail was read and listed, and not the first scan of a visit
  if not (scan.incomplete or open or (type(total) == "number" and total > n)) then
    pcall(markTaken, db, evs, mails, n, now)
    pcall(markGone, db, scan)
  end
  -- A complete scan saw every listed mail: claims it did not renew belong to mail that left. The first
  -- scan of a visit may see an inbox not loaded yet, so it only adds.
  if scan.incomplete or open then
    for gk, claims in pairs(scan.live or {}) do
      live[gk] = live[gk] or {}
      for st, c in pairs(claims) do live[gk][st] = c end
    end
  else
    live = scan.live or {}
  end
  -- Pruning and marking lost postings depend on the clock, not on the inbox, so a burst of inbox updates
  -- runs them once per MAINT_GAP (the first scan of a visit and the login pass always do).
  local now = time()
  if open or not lastMaint or now < lastMaint or now - lastMaint >= MAINT_GAP then
    lastMaint = now
    prune(A.DB.Get(), now)
    A.Match.MarkLost(now)
  end
end

A.Events.Register("MAIL_INBOX_UPDATE", function() M.Scan() end)
-- Read headers and invoices as soon as the mailbox opens, before any opener acts. Claims carry over
-- from earlier visits: the client may serve the cached inbox (old daysLeft) to this first scan.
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

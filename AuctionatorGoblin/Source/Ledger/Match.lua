-- Records sales and failures and ties them to postings.
local A = AGB
local M = {}
A.Match = M

local NOTICE_WINDOW = 2 * 3600
local PRICE_TOL = 0.02 -- a sale within this share of a posting's unit price (at least 1 copper) is at its price
local TIME_SLACK = 300 -- a record's time is an estimate: it may predate its posting by this much
local END_SLACK = 3600 -- an expiry may predate the end of its posting by this much
local LONGEST = 24 -- hours, the longest duration; imported postings carry none
local HOURS = { [1] = 2, [2] = 8, [3] = 24 }
-- A posting whose duration + 30 days have passed can no longer produce mail (mail is kept 30 days).
M.LOST_GRACE = 30 * 86400
local MAIL_SPAN = M.LOST_GRACE + 86400 -- plus a day for estimated send times
-- A Journalator failure is the twin of a native one when it is the same event: the import's dedupe window before
-- ours (NATIVE_BEFORE in Import/Journalator.lua), but after ours only hours, not its 31 days. The import skips a twin
-- without keeping it, so a native failure whose twin is gone looks unused here; a wide window would let it take a real
-- failure of the same item and quantity days later. The cost: a real second failure of the same item and quantity
-- within TWIN_AFTER of a native one, whose own native record was missed, is dropped as that native's twin.
-- (Measured twins sat about 3.4 hours after their native record.)
local TWIN_BEFORE, TWIN_AFTER = 2 * 3600, 6 * 3600

local function postingName(p)
  if p.itemName then return p.itemName end
  if p.link then return A.Util.NameFromLink(p.link) end
  if p.itemID and C_Item and C_Item.GetItemNameByID then
    local ok, n = pcall(C_Item.GetItemNameByID, p.itemID)
    if ok then return n end
  end
end

local function hoursOf(p)
  return (A.Query and A.Query.DURATION_HOURS or HOURS)[p.duration]
end

-- By id when both sides know one, else by name. Each random-suffix version of gear is an item of its own (AGB-540) and
-- its name tells it ("Boots of the Owl"), so with ids alike the names must be alike too when the posting has a name of
-- its own. A posting imported from Auctionator keeps only the item's own name, not its version: it stays open to every
-- version.
local function sameItem(p, itemName, itemID)
  if itemID and p.itemID then
    if p.itemID ~= itemID then return false end
    if p.state == "imported" and not p.link then return true end
    local name = p.itemName or (p.link and A.Util.NameFromLink(p.link))
    return not (name and itemName) or name == itemName
  end
  return postingName(p) == itemName
end

-- Can posting p have produced a record of kind doneState ("sold", "expired", "cancelled") at time t? Not one
-- the record predates, not an expiry before the posting ran out, not a mail later than a mail is kept.
local function plausible(p, doneState, t)
  local pt = p.t or 0
  if pt > t + TIME_SLACK then return false end
  local hours = hoursOf(p)
  local over = pt + (hours or LONGEST) * 3600
  if doneState == "expired" and hours and over > t + END_SLACK then return false end
  return t <= over + MAIL_SPAN
end

local function priceFits(unit, posted)
  return unit ~= nil and posted ~= nil and posted > 0 and math.abs(unit - posted) <= math.max(1, posted * PRICE_TOL)
end

-- How well posting p fits a record of qty units (a sale at unit price unit; unit is nil for a failure) at time t,
-- as a score: for a cancel, a posting the player cancelled (cancelN, Posting.OnCancel) outranks the rest; then a
-- posting from before the record, then one at the sale's price, then one of the same quantity. Equal scores go to
-- the first cancelled, else the older posting (the caller breaks the tie, see before).
local function fit(p, qty, unit, doneState, t)
  local s = t and plausible(p, doneState, t) and 4 or 0
  if doneState == "cancelled" and p.cancelN then s = s + 8 end
  if priceFits(unit, p.unit) then s = s + 2 end
  if p.remaining == qty or p.qty == qty then s = s + 1 end
  return s
end

-- The open postings and the imported postings (a Journalator post whose outcome nobody recorded) of this item
-- and character, one pass over the postings. A list is nil when it would be empty.
local function gather(itemName, itemID, char)
  local open, imported
  for _, p in pairs(A.DB.Get().postings) do
    local state = p.state
    if p.char == char and (state == "open" or state == "imported") and sameItem(p, itemName, itemID) then
      if state == "open" then
        open = open or {}
        open[#open + 1] = p
      else
        imported = imported or {}
        imported[#imported + 1] = p
      end
    end
  end
  return open, imported
end

-- Whether p goes before q at an equal fit: for a cancel, the one cancelled first; else the older posting.
local function before(p, q, doneState)
  if doneState == "cancelled" and p.cancelN and q.cancelN and p.cancelN ~= q.cancelN then return p.cancelN < q.cancelN end
  return p.id < q.id
end

-- The best fitting open posting of the list with enough remaining (see fit), the first in order among equals
-- (see before). strict: only a plausible one.
local function pickOpen(list, qty, unit, doneState, t, strict)
  local best, bs
  for _, p in ipairs(list or {}) do
    if p.state == "open" and (p.remaining or 0) >= qty and (not strict or not t or plausible(p, doneState, t)) then
      local s = fit(p, qty, unit, doneState, t)
      if not best or s > bs or (s == bs and before(p, best, doneState)) then best, bs = p, s end
    end
  end
  return best, bs
end

-- The open posting of this item and character that a record of qty units belongs to: the best fit, else the
-- oldest with enough remaining. unit (a sale's price per unit), doneState, t and itemID are optional.
function M.FindOpen(itemName, char, qty, unit, doneState, t, itemID)
  return (pickOpen((gather(itemName, itemID, char)), qty, unit, doneState, t))
end

-- When a posting's auction ran out (post time + duration); nil when the duration is not known (imports).
function M.EndOf(p)
  local hours = p and type(p.t) == "number" and hoursOf(p)
  return hours and p.t + hours * 3600 or nil
end

-- t: when the units went (sale or mail time). A posting that runs out closes at t (endT), never after its
-- auction ran out: the mail can be read days later.
local function consume(p, qty, doneState, t)
  p.remaining = p.remaining - qty
  if doneState == "sold" then p.soldQty = (p.soldQty or 0) + qty end
  if p.remaining <= 0 then
    p.remaining = 0
    p.state = doneState
    local e = M.EndOf(p)
    p.endT = (e and t and t > e) and e or t
  end
end

local function byId(a, b) return a.id < b.id end

-- The open postings at a sale's price that can have produced it, oldest first, when together they hold its qty
-- units and no one of them does (a mail for two auctions of one price); else nil.
local function priceSpan(open, qty, doneState, t, unit)
  local list, have
  for _, q in ipairs(open or {}) do
    if q.state == "open" and (q.remaining or 0) > 0 and priceFits(unit, q.unit) and plausible(q, doneState, t) then
      list = list or {}
      list[#list + 1] = q
      have = (have or 0) + q.remaining
    end
  end
  if list and have >= qty then
    table.sort(list, byId)
    return list
  end
end

-- Takes qty units for a record of kind doneState at time t from the postings of its item: the best fitting
-- open posting with enough units left, else the imported posting it closes (same quantity, and for a sale its
-- price, from before the record): an open posting that can cover the record and can have produced it (plausible)
-- outranks an imported one, whatever the other scores; one that cannot have produced it (an expiry of a posting
-- still running, a sale before the posting) only wins over an imported posting that fits worse. Nothing fits
-- whole: a commodity sale spans the open postings, oldest first. A sale whose chosen posting is not at its price
-- spans the postings that are (priceSpan), if they cover it. strict (the migration): only plausible postings,
-- and a span must cover the quantity.
-- Returns the first posting used and the deposit share of the quantity taken (nil if no posting matched).
local function claim(open, imported, qty, doneState, t, unit, strict)
  local pick, score = pickOpen(open, qty, unit, doneState, t, strict)
  for _, p in ipairs((not pick or score < 4) and imported or {}) do
    if p.state == "imported" and p.qty == qty and plausible(p, doneState, t)
       and (doneState ~= "sold" or priceFits(unit, p.unit)) then
      local s = fit(p, qty, unit, doneState, t)
      if not pick or s > score or (s == score and p.id < pick.id) then pick, score = p, s end
    end
  end
  if pick and pick.state == "imported" then
    pick.state, pick.endT = doneState, t
    if doneState == "sold" then pick.soldQty = pick.qty end
    return pick, pick.deposit and A.Util.Round(pick.deposit)
  end
  local list
  if doneState == "sold" and unit and not (pick and priceFits(unit, pick.unit)) then
    list = priceSpan(open, qty, doneState, t, unit)
  end
  if not list then
    list = { pick }
    if not pick then
      local have = 0
      for _, q in ipairs(open or {}) do
        if q.state == "open" and (not strict or plausible(q, doneState, t)) then
          list[#list + 1] = q
          have = have + (q.remaining or 0)
        end
      end
      table.sort(list, byId)
      if strict and have < qty then return nil end
    end
  end
  local first, share, left = list[1], nil, qty
  for _, q in ipairs(list) do
    if left <= 0 then break end
    local n = math.min(left, q.remaining or 0)
    if n > 0 then
      if q.deposit and q.qty and q.qty > 0 then
        share = (share or 0) + q.deposit * n / q.qty
      end
      consume(q, n, doneState, t)
      left = left - n
    end
  end
  return first, share and A.Util.Round(share)
end

-- One pass over the postings, however many match.
local function take(itemName, itemID, char, qty, doneState, t, unit)
  local open, imported = gather(itemName, itemID, char)
  if not open and not imported then return nil end
  return claim(open, imported, qty, doneState, t, unit)
end

-- Closest unused "buyer found" chat notice within the window; removes it.
local function takeNotice(itemName, char, t)
  local list = A.DB.Get().soldNotices
  local bi, bd
  for i, n in ipairs(list) do
    if n.itemName == itemName and n.char == char then
      local d = math.abs(n.t - t)
      if d <= NOTICE_WINDOW and (not bd or d < bd) then bi, bd = i, d end
    end
  end
  if bi then return table.remove(list, bi).t end
end

-- A sale mail gives the time the mailbox was read, often days after the sale (AGB-306). A sale linked to a
-- posting with a known duration happened before that auction ran out: t is moved back to that end and the mail
-- time is kept as mailT. Returns true when rec was moved.
local function clampSale(rec, p)
  local e = M.EndOf(p)
  if not (e and type(rec.t) == "number" and rec.t > e) then return false end
  rec.mailT = rec.mailT or rec.t
  rec.t = e
  return true
end

-- info: itemName, itemID?, link?, qty, gross, cut, depositBack, buyer?, t (mail-derived)
function M.RecordSale(info)
  local db = A.DB.Get()
  local char = info.char or A.Util.Char()
  local t = takeNotice(info.itemName, char, info.t) or info.t
  local unit = info.qty > 0 and info.gross and info.gross > 0 and info.gross / info.qty or nil
  local p = take(info.itemName, info.itemID, char, info.qty, "sold", t, unit)
  local rec = {
    itemName = info.itemName, itemID = info.itemID or (p and p.itemID) or A.Purchase.IDForName(info.itemName),
    link = info.link or (p and p.link),
    qty = info.qty, gross = info.gross, cut = info.cut,
    depositBack = info.depositBack, buyer = info.buyer,
    postingId = p and p.id, char = char, house = p and p.house, t = t,
    ah = (p and p.ah) or A.Util.AHFromCut(info.gross, info.cut),
    moneyMismatch = info.moneyMismatch,
  }
  -- a posting that knows no AH (imported from Journalator) takes the one the sale's cut names; the deposit learners
  -- read it again (Util.LearnPostings)
  if p and p.ah == nil and rec.ah ~= nil then p.ah = rec.ah; A.Util.PostingsEdited() end
  A.DB.Stamp(rec)
  -- a moved sale goes where its time puts it: the list stays in time order for the range queries
  local list, i = db.sales, #db.sales
  if clampSale(rec, p) then
    while i > 0 and (list[i].t or 0) > rec.t do i = i - 1 end
  end
  table.insert(list, i + 1, rec)
  A.Debug("sale recorded: " .. tostring(rec.itemName) .. " x" .. tostring(rec.qty))
  A.Data.Changed()
  return rec
end

-- Migration (AGB-306): moves every linked sale recorded at its mail time back to the end of its posting, live
-- and archived, and closes those postings no later than their end. Idempotent.
function M.ClampSales(db)
  local byId, lists = {}, { db.sales }
  local function postings(map) for _, p in pairs(map or {}) do if p.id then byId[p.id] = p end end end
  postings(db.postings)
  for _, m in pairs(db.archive or {}) do postings(m.postings); lists[#lists + 1] = m.sales end
  for _, p in pairs(byId) do
    local e = M.EndOf(p)
    if e and type(p.endT) == "number" and p.endT > e then p.endT = e end
  end
  for _, list in ipairs(lists) do
    local moved = false
    for _, s in ipairs(list or {}) do
      if s.postingId and clampSale(s, byId[s.postingId]) then moved = true end
    end
    -- a clamp keeps the list's length and data version, so the cached sorted check would skip the sort
    if moved and A.Query then A.Data.Invalidate(); A.Query.SortByTime(list) end
  end
end

-- kind: "expired" | "cancelled". info: itemName, itemID? and link? (from the mail's attached item), qty, t
function M.RecordFailure(kind, info)
  local db = A.DB.Get()
  local char = info.char or A.Util.Char()
  local p, lost = take(info.itemName, info.itemID, char, info.qty, kind, info.t)
  local rec = {
    itemName = info.itemName, itemID = info.itemID or (p and p.itemID) or A.Purchase.IDForName(info.itemName),
    link = info.link or (p and p.link),
    qty = info.qty, kind = kind, depositLost = lost, fee = kind == "cancelled" and p and p.cancelFee or nil,
    postingId = p and p.id, char = char, house = p and p.house, t = info.t,
    ah = p and p.ah,
  }
  A.DB.Stamp(rec)
  table.insert(db.failures, rec)
  A.Data.Changed()
  return rec
end

-- An open posting whose duration + 30 days have passed can no longer produce mail (mail is kept
-- 30 days). It becomes state "lost": no longer on the AH, and an expiry record (lost = true,
-- outcome unknown) holds its deposit as lost, since the deposit only comes back on a sale.
-- Postings without a known duration are left alone. A posting the sale links repair gave units back to (`reopened`:
-- RelinkSales) becomes lost the same way but books no lost deposit: its outcome is unknown, and its expiry mail may
-- already be booked on the posting the old matching chose. Returns how many were marked.
function M.MarkLost(now)
  local db = A.DB.Get()
  local n = 0
  for _, p in pairs(db.postings) do
    local hours = p.state == "open" and hoursOf(p)
    if hours and (p.t or 0) + hours * 3600 + M.LOST_GRACE <= now then
      p.state = "lost"
      p.endT = (p.t or 0) + hours * 3600
      if not p.reopened then
        local left = p.remaining or p.qty or 0
        local share = p.deposit and p.qty and p.qty > 0 and A.Util.Round(p.deposit * left / p.qty) or p.deposit
        local rec = {
          itemName = postingName(p), itemID = p.itemID, link = p.link, qty = left, kind = "expired",
          lost = true, depositLost = share, postingId = p.id, char = p.char, house = p.house, ah = p.ah,
          t = (p.t or 0) + hours * 3600,
        }
        A.DB.Stamp(rec)
        table.insert(db.failures, rec)
      end
      n = n + 1
    end
  end
  if n > 0 then A.Data.Changed() end
  return n
end

-- ## Relink (DB step "relink")
-- Native sales and failures that matched no posting (postingId and usually itemID nil) are tied to the posting
-- they belong to, the way the recorder does it now, but only to postings that fit in time as well (`plausible`),
-- oldest record first. Each link closes its posting (state, soldQty, endT) and gives a failure its depositLost; a
-- linked sale read after its auction ran out moves back to that end, as RecordSale does (AGB-306).
-- A Journalator failure that nothing links to and that is a native failure's twin (the import's dedupe rule: same
-- item, character, quantity and kind, within its window) is dropped first, once per save (db.twinsFixed, like
-- db.restrictedFixed and not a STEPS mark: a run after an import or merge would drop a second imported failure
-- of the same item that the first twin's native record already stands beside). The relink itself is idempotent:
-- a linked record is not touched.
-- copy: take a safety copy before dropping records (the login load; a restore or import took its own).
-- Returns how many records were linked and how many were dropped.

-- Journalator failures nobody links to that duplicate a native failure, removed from db.failures.
local function dropTwins(db, copy)
  if db.twinsFixed then return 0 end
  db.twinsFixed = true
  local J = A.JImport
  local native, orphans = false, false
  for _, f in ipairs(db.failures) do
    if f.src == "journalator" then orphans = orphans or not f.postingId else native = native or not f.src end
  end
  if not (J and native and orphans) then return 0 end
  local idx, drop, n = J.NativeIndex(db), {}, 0
  for i, f in ipairs(db.failures) do
    if f.src == "journalator" and not f.postingId and f.itemName
       and J.ClaimNative(idx, "fail", f.itemName, f.t or 0, TWIN_BEFORE,
         function(r) return r.char == f.char and r.qty == f.qty and r.kind == f.kind end, TWIN_AFTER) then
      drop[i], n = true, n + 1
    end
  end
  if n == 0 then return 0 end
  if copy then A.DB.MigrationCopy() end
  local out = {}
  for i, f in ipairs(db.failures) do
    if not drop[i] then out[#out + 1] = f end
  end
  for i = 1, #db.failures do db.failures[i] = out[i] end
  return n
end

local function byTime(a, b)
  if (a.t or 0) ~= (b.t or 0) then return (a.t or 0) < (b.t or 0) end
  return (a.id or 0) < (b.id or 0)
end

-- Gives record r the posting p it belongs to; share is the deposit share of a failure. A sale and its posting
-- share an AH: the posting's, else the one the sale's cut names (an imported posting knows none).
local function link(r, p, share)
  r.postingId = p.id
  r.itemID = r.itemID or p.itemID
  r.link = r.link or p.link
  r.house = p.house or r.house
  r.ah = p.ah or r.ah or (not r.kind and A.Util.AHFromCut(r.gross, r.cut) or nil)
  if p.ah == nil and not r.kind and r.ah ~= nil then p.ah = r.ah; A.Util.PostingsEdited() end
  if r.kind then
    r.depositLost = r.depositLost or share
    if r.kind == "cancelled" and not r.fee then r.fee = p.cancelFee end
  end
end

function M.Relink(db, copy)
  db = db or A.DB.Get()
  local dropped = dropTwins(db, copy)
  local recs = {}
  for _, r in ipairs(db.sales) do
    if not r.postingId and not r.src and not r.noPosting then recs[#recs + 1] = r end
  end
  for _, r in ipairs(db.failures) do
    if not r.postingId and not r.src and not r.lost then recs[#recs + 1] = r end
  end
  if #recs == 0 then return 0, dropped end
  -- the postings a record can still close, by character and name or item id
  local byKey = {}
  local function add(key, p)
    local e = byKey[key]
    if not e then e = {}; byKey[key] = e end
    e[#e + 1] = p
  end
  for _, p in pairs(db.postings) do
    if p.char and (p.state == "open" or p.state == "imported") then
      local name = postingName(p)
      if name then add(p.char .. "\n" .. name, p) end
      if p.itemID then add(p.char .. "\n#" .. p.itemID, p) end
    end
  end
  table.sort(recs, byTime)
  local linked, moved = 0, false
  for _, r in ipairs(recs) do
    local e = r.char and (r.itemName and byKey[r.char .. "\n" .. r.itemName] or r.itemID and byKey[r.char .. "\n#" .. r.itemID])
    if e and (r.qty or 0) > 0 then
      local open, imported
      for _, p in ipairs(e) do
        if sameItem(p, r.itemName, r.itemID) then
          if p.state == "open" then
            open = open or {}
            open[#open + 1] = p
          elseif p.state == "imported" then
            imported = imported or {}
            imported[#imported + 1] = p
          end
        end
      end
      local doneState = r.kind or "sold"
      local unit = doneState == "sold" and (r.gross or 0) > 0 and r.gross / r.qty or nil
      local p, share = claim(open, imported, r.qty, doneState, r.t or 0, unit, true)
      if p then
        link(r, p, share)
        if not r.kind and clampSale(r, p) then moved = true end
        linked = linked + 1
      end
    end
  end
  if moved and A.Query then A.Data.Invalidate(); A.Query.SortByTime(db.sales) end
  return linked, dropped
end

-- ## Sale links (DB step "saleLinks")
-- Before the best-fit match (AGB-304) a sale went to the oldest open posting that held its units, whatever its price:
-- the sale sat on a stale posting at another price, the posting it came from stayed open (or closed with no sale),
-- and a posting could carry more sale units than it held. This repair puts those sales on the posting they came from,
-- the way the recorder picks one now. Native sales only (Journalator's pairing is J.Pair's), live and archived.
--   A sale is bad when its posting carries more sale units than it holds (the excess: the sales that fit the
--   posting's price stay, oldest first), or when its price is not the posting's (priceFits) though the posting knows
--   its price.
--   A mail for several postings of one price links the first of them only (RecordSale), so that posting carries the
--   whole sale: it is a span, not an excess, when the other postings at the sale's price hold sold units no sale
--   claims, as many as the first one overflows. Those units are kept for it.
--   A bad sale goes to a posting of the same character and item, at its price (priceFits), from before the sale
--   (plausible), in its AH, that has the units free and takes no more sale units than it holds: sold units no sale
--   claims (the posting is closed, waiting for its sale) first, else open units; then the better fit, then the older
--   posting. When no posting is such a home a sale at another price than its posting's stays, an excess sale is
--   unlinked. A sale that leaves a posting gives back the units only it consumed (the posting is open again) and
--   takes its time back: moved back to its new posting's end when read after it (AGB-306), else the time its mail
--   gave. The gold of a sale is never touched. Idempotent: a moved sale is at its posting's price and takes no more
--   than the posting holds, so a second run finds nothing bad but the spans.
-- Returns how many sales moved and how many were unlinked.
local function saleUnit(s) return s.gross / s.qty end
local function saleTime(s) return s.mailT or s.t end

function M.RelinkSales(db, copy)
  db = db or A.DB.Get()
  local posts, lists, linked, units, home = {}, { { list = db.sales } }, {}, {}, {}
  local function addPostings(map)
    for _, p in pairs(map or {}) do
      if type(p) == "table" and p.id then posts[p.id] = p end
    end
  end
  addPostings(db.postings)
  for month, m in pairs(db.archive or {}) do
    addPostings(m.postings)
    lists[#lists + 1] = { list = m.sales, month = month }
  end
  for _, h in ipairs(lists) do
    for _, s in ipairs(h.list or {}) do
      local id = s.postingId
      if id then
        local e = linked[id]
        if not e then e = {}; linked[id] = e end
        e[#e + 1] = s
        units[id] = (units[id] or 0) + (s.qty or 0)
        home[s] = h
      end
    end
  end
  local function native(p) return p.src == nil and p.state ~= "imported" and p.state ~= "pending" end
  -- a sale of ours that is final: Journalator's, TSM's and a provisional row (an unread mail's estimate) are not
  local function movable(s)
    return s.src == nil and not s.provisional and s.char ~= nil and type(s.qty) == "number" and s.qty > 0
      and type(s.gross) == "number" and s.gross > 0 and type(saleTime(s)) == "number"
  end
  -- the AH the sale's cut names is the posting's, where both say
  local function atAH(s, p)
    local ah = A.Util.AHFromCut(s.gross, s.cut)
    return ah == nil or p.ah == nil or ah == p.ah
  end
  -- a sale and its posting share a house, where both say
  local function atHouse(s, p) return s.house == nil or p.house == nil or s.house == p.house end
  -- units a closed posting says it sold that no sale claims, less those a span stands on
  local held = {}
  local function spare(p) return (p.soldQty or 0) - (units[p.id] or 0) - (held[p.id] or 0) end
  -- the one safety copy of a migrate run, before the first edit
  local backedUp = false
  local function backup()
    if copy and not backedUp then backedUp = true; A.DB.MigrationCopy() end
  end

  -- the native postings of the sale's character and item, oldest first
  local byKey
  local function homes(s)
    if not byKey then
      byKey = {}
      local ids = {}
      for id in pairs(posts) do ids[#ids + 1] = id end
      table.sort(ids)
      local function add(key, p)
        local e = byKey[key]
        if not e then e = {}; byKey[key] = e end
        e[#e + 1] = p
      end
      for _, id in ipairs(ids) do
        local p = posts[id]
        if p.char and native(p) then
          local name = postingName(p)
          if name then add(p.char .. "\n" .. name, p) end
          if p.itemID then add(p.char .. "\n#" .. p.itemID, p) end
        end
      end
    end
    return byKey[s.char .. "\n" .. (s.itemName or "")] or (s.itemID and byKey[s.char .. "\n#" .. s.itemID]) or {}
  end

  -- Is sale s on posting a a mail for several postings? over: the units a does not hold. Keeps the sold units of the
  -- other postings for it when they cover over: those of its own price, or with mixed, those of any price when its
  -- price lies among theirs (the old recorder spread a sale over the open postings, oldest first, at any price).
  local function span(s, a, over, mixed)
    local unit, t = saleUnit(s), saleTime(s)
    local use, got = {}, 0
    local lo, hi = a.unit, a.unit
    for _, q in ipairs(homes(s)) do
      if q ~= a and sameItem(q, s.itemName, s.itemID) and (mixed or priceFits(unit, q.unit)) and atAH(s, q)
         and atHouse(s, q) and plausible(q, "sold", t) then
        local n = math.min(spare(q), over - got)
        if n > 0 then
          use[#use + 1] = { q, n }; got = got + n
          if type(q.unit) == "number" then lo, hi = math.min(lo, q.unit), math.max(hi, q.unit) end
        end
      end
    end
    if got < over then return false end
    if mixed and not (priceFits(unit, lo) or priceFits(unit, hi) or (unit > lo and unit < hi)) then return false end
    for _, u in ipairs(use) do held[u[1].id] = (held[u[1].id] or 0) + u[2] end
    return true
  end

  local bad, queued = {}, {}
  local ids = {}
  for id in pairs(units) do ids[#ids + 1] = id end
  table.sort(ids)
  for _, id in ipairs(ids) do
    local a = posts[id]
    -- the price tells which sale of a full posting is the extra one: a posting with none is left as it is
    if a and native(a) and type(a.qty) == "number" and type(a.unit) == "number" and a.unit > 0
       and units[id] > a.qty then
      local mine, final = {}, true
      for _, s in ipairs(linked[id]) do
        if movable(s) then mine[#mine + 1] = s else final = false end
      end
      -- with a sale on it that is not ours to judge (Journalator's, a provisional row), which sale is the extra is not
      -- ours to tell either: the posting is left as it is
      if final then
        local used = 0
        table.sort(mine, function(x, y)
          local fx, fy = priceFits(saleUnit(x), a.unit), priceFits(saleUnit(y), a.unit)
          if fx ~= fy then return fx end
          if saleTime(x) ~= saleTime(y) then return saleTime(x) < saleTime(y) end
          return (x.id or 0) < (y.id or 0)
        end)
        for _, s in ipairs(mine) do
          if used + s.qty <= a.qty then
            used = used + s.qty
          elseif priceFits(saleUnit(s), a.unit) and span(s, a, math.min(s.qty, used + s.qty - a.qty)) then
            used = a.qty
          else
            bad[#bad + 1] = { s = s, from = a, excess = true }
            queued[s] = true
          end
        end
      end
    end
  end
  for _, h in ipairs(lists) do
    for _, s in ipairs(h.list or {}) do
      local a = s.postingId and posts[s.postingId]
      if a and not queued[s] and movable(s) and native(a) and type(a.unit) == "number" and a.unit > 0
         and not priceFits(saleUnit(s), a.unit) then
        bad[#bad + 1] = { s = s, from = a }
      end
    end
  end
  if #bad == 0 then return 0, 0 end
  table.sort(bad, function(x, y)
    if saleTime(x.s) ~= saleTime(y.s) then return saleTime(x.s) < saleTime(y.s) end
    return (x.s.id or 0) < (y.s.id or 0)
  end)

  -- the posting sale s belongs to now, and whether it takes open units (else it takes the sold ones nobody claims)
  local function target(s, a)
    local q, unit, t = s.qty, saleUnit(s), saleTime(s)
    local best, bestKey, take
    for _, b in ipairs(homes(s)) do
      if b ~= a and sameItem(b, s.itemName, s.itemID) and priceFits(unit, b.unit) and atAH(s, b) and atHouse(s, b)
         and plausible(b, "sold", t) and (units[b.id] or 0) + q <= (b.qty or 0) then
        local attach = spare(b) >= q
        local open = not attach and b.state == "open" and (b.remaining or 0) >= q
        if attach or open then
          local key = fit(b, q, unit, "sold", t) + (attach and 100 or 0)
          if not best or key > bestKey then best, bestKey, take = b, key, open end
        end
      end
    end
    return best, take
  end
  -- the sale's time: its mail time, moved back to the end of its posting when read after it (an archived sale
  -- stays in its month's list)
  local function retime(s, p)
    local o = saleTime(s)
    local e = p and M.EndOf(p)
    local t = (e and o > e) and e or o
    local h = home[s]
    if t == s.t or (h.month and date("%Y-%m", t) ~= h.month) then return end
    s.t = t
    s.mailT = t ~= o and o or nil
    h.moved = true
  end
  -- the sale leaves posting a: the units only it consumed come back. The posting is then marked: its outcome is not
  -- known (its expiry mail may be booked on the posting the old matching chose), so MarkLost books no lost deposit
  local function release(s, a)
    backup()
    local e = linked[a.id]
    for i, x in ipairs(e) do
      if x == s then table.remove(e, i); break end
    end
    units[a.id] = units[a.id] - s.qty
    local back = math.min(s.qty, spare(a))
    if back > 0 and (a.state == "open" or a.state == "sold") then
      a.remaining = math.min(a.qty or math.huge, (a.remaining or 0) + back)
      a.soldQty = a.soldQty - back
      if a.soldQty <= 0 then a.soldQty = nil end
      if a.state == "sold" then a.state, a.endT = "open", nil end
      a.reopened = true
    end
  end
  local function place(s, b, take)
    if take then consume(b, s.qty, "sold", saleTime(s)) end
    local e = linked[b.id]
    if not e then e = {}; linked[b.id] = e end
    e[#e + 1] = s
    units[b.id] = (units[b.id] or 0) + s.qty
    if b.ah == nil then s.ah = A.Util.AHFromCut(s.gross, s.cut) end -- the posting takes the AH the cut names
    local house, itemID, itemLink = s.house, s.itemID, s.link
    link(s, b)
    s.house, s.itemID, s.link = house, itemID, itemLink -- they are part of a record's identity (Export): its own stay
    retime(s, b)
  end

  local moved, unlinked = 0, 0
  -- a move frees units another sale may take: repeat until none moves
  local function settle()
    local again = true
    while again do
      again = false
      for _, r in ipairs(bad) do
        if not r.done then
          local b, take = target(r.s, r.from)
          if b then
            release(r.s, r.from)
            place(r.s, b, take)
            r.done, again = true, true
            moved = moved + 1
          end
        end
      end
    end
  end
  settle()
  for _, r in ipairs(bad) do
    if r.excess and not r.done then
      local over = math.min(r.s.qty, (units[r.from.id] or 0) - (r.from.qty or 0))
      r.done = true
      -- a sale spread over postings at other prices fits none of them, but the units are there: it stays
      if over > 0 and not span(r.s, r.from, over, true) then
        release(r.s, r.from)
        r.s.postingId, r.s.noPosting = nil, true -- Relink must not tie it to a running auction at another price
        retime(r.s, nil)
        unlinked = unlinked + 1
      end
    end
  end
  settle() -- the units an unlinked excess gave back may be a home
  if moved + unlinked > 0 then
    A.Util.PostingsEdited()
    if A.Data and A.Data.Invalidate then A.Data.Invalidate() end
    for _, h in ipairs(lists) do
      if h.moved and A.Query then A.Query.SortByTime(h.list) end
    end
  end
  return moved, unlinked
end

A.OnReady(function() M.MarkLost(time()) end)

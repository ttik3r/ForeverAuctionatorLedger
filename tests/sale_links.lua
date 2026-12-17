-- Tests for the sale links that name the wrong posting: the recorder's price-aware span and the saleLinks repair
-- (Match.RelinkSales, DB step "saleLinks"). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local H, D = 3600, 86400
  local char = A.Util.Char()
  local M = A.Match
  local HOURS = { [1] = 2, [2] = 8, [3] = 24 }

  local function ends(p) return p.t + HOURS[p.duration] * H end
  local function post(extra) -- a native posting, still open
    local p = { id = A.DB.NextId(), t = NOW - 60 * H, state = "open", char = char, house = "Realm-Alliance", ah = "faction",
      itemName = "Linen Cloth", itemID = 2589, qty = 5, remaining = 5, unit = 100, deposit = 10, duration = 2 }
    for k, v in pairs(extra or {}) do p[k] = v end
    AHLEDGER_DB.postings[p.id] = p
    return p
  end
  -- what the recorder leaves on a posting once q of its units sold at t
  local function sold(p, q, t)
    p.remaining = p.remaining - q
    p.soldQty = (p.soldQty or 0) + q
    if p.remaining <= 0 then p.remaining = 0; p.state = "sold"; p.endT = math.min(t, ends(p)) end
    return p
  end
  -- a native sale of q units at the posting's price (or extra.unit), linked to p; t is the mail time, clamped to the
  -- posting's end as the recorder does (FAL-306)
  local function sale(p, q, extra)
    extra = extra or {}
    local unit = extra.unit or p.unit
    local s = { id = A.DB.NextId(), t = (p.t or NOW) + 3 * H, itemName = p.itemName, itemID = p.itemID, qty = q,
      gross = q * unit, cut = math.floor(q * unit * 0.05), depositBack = q, char = p.char, house = p.house,
      ah = p.ah, postingId = p.id }
    for k, v in pairs(extra) do if k ~= "unit" then s[k] = v end end
    if extra.t == nil then
      local e = ends(p)
      if s.t > e then s.mailT, s.t = s.t, e end
    end
    table.insert(AHLEDGER_DB.sales, s)
    return s
  end
  -- the whole save as text, to compare a run against the one before
  local function dump(v, out)
    out = out or {}
    if type(v) == "table" then
      local keys = {}
      for k in pairs(v) do keys[#keys + 1] = k end
      table.sort(keys, function(a, b)
        if type(a) ~= type(b) then return type(a) < type(b) end
        return a < b
      end)
      out[#out + 1] = "{"
      for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "="; dump(v[k], out); out[#out + 1] = "," end
      out[#out + 1] = "}"
    else
      out[#out + 1] = tostring(v)
    end
    return table.concat(out)
  end
  local function state(db) return dump({ db.sales, db.postings, db.archive }) end
  -- a second run finds nothing to do and leaves every field as it was
  local function again(db, label)
    local before = state(db)
    local m, u = M.RelinkSales(db)
    eq(m + u, 0, label .. ": a second run moves and unlinks nothing")
    eq(state(db) == before, true, label .. ": and changes no field")
  end

  local db

  -- ## The 12-03 shape: two sales on a posting that holds one of them
  -- A (4 at 329) sold to S1; S2 (2 at 503) was linked to A as well, though it belongs to B (2 at 503), which is closed
  -- as sold and has no sale
  fresh(); db = AHLEDGER_DB
  local a = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 })
  sold(a, 4, a.t + 3 * H)
  local s1 = sale(a, 4)
  local b = post({ t = a.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11 })
  sold(b, 2, b.t + 2 * H)
  local s2 = sale(a, 2, { unit = 503, t = b.t + 3 * H + 1000, depositBack = 11 })
  s2.mailT, s2.t = s2.t, ends(a) -- clamped to A's end, as the recorder does
  local gross, cut, dep, readT = s2.gross, s2.cut, s2.depositBack, s2.mailT
  local aSnap = dump(a)
  eq(M.RelinkSales(db), 1, "overfill: the excess sale moves")
  eq(s2.postingId, b.id, "overfill: the sale goes to the posting at its price that has no sale")
  eq(s1.postingId, a.id, "overfill: the sale that fits stays")
  eq(dump(a), aSnap, "overfill: the posting that lost the sale needs no unit back, its units are S1's")
  eq(b.state, "sold", "overfill: the target is still closed as sold"); eq(b.soldQty, 2, "overfill: with its sold units")
  eq(s2.t, readT, "overfill: a sale read within its new posting's run is at its mail time again")
  eq(s2.mailT, nil, "overfill: and the clamp to the wrong posting goes")
  eq(s2.gross, gross, "overfill: gross is untouched"); eq(s2.cut, cut, "cut"); eq(s2.depositBack, dep, "deposit back")
  eq(s2.qty, 2, "qty")
  again(db, "overfill")

  -- the money's own marks stay on a moved sale: one still in the mailbox (inMail) and one taken from it (takenT)
  for _, field in ipairs({ "inMail", "takenT" }) do
    fresh(); db = AHLEDGER_DB
    a = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 })
    sold(a, 4, a.t + 3 * H); sale(a, 4)
    b = post({ t = a.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11 })
    sold(b, 2, b.t + 2 * H)
    s2 = sale(a, 2, { unit = 503, t = b.t + 3 * H })
    s2[field] = b.t + 4 * H
    local mark = s2[field]
    eq(M.RelinkSales(db), 1, field .. ": the sale moves")
    eq(s2.postingId, b.id, field .. ": to its posting")
    eq(s2[field], mark, field .. ": and keeps its mark")
    again(db, field)
  end

  -- the same shape through the login step
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 })
  sold(a, 4, a.t + 3 * H); sale(a, 4)
  b = post({ t = a.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11 })
  sold(b, 2, b.t + 2 * H)
  s2 = sale(a, 2, { unit = 503, t = b.t + 3 * H + 1000 })
  db.applied = db.applied or {}
  db.applied.saleLinks = nil
  A.DB.Init(); db = AHLEDGER_DB
  eq(s2.postingId, b.id, "step: the login repair relinks")
  eq(db.applied.saleLinks, true, "step: and marks itself done")

  -- ## A stale posting that took sales it did not make; the posting at their price is still open
  -- old (33 at 130, 11-30) took Sa (20 at 188) and Sb (11 at 195); pa (20 at 188) lost 3 units to Sc (3 at 175), whose
  -- posting pc (3 at 175) is open; pb (11 at 195) is open
  fresh(); db = AHLEDGER_DB
  local old = post({ t = NOW - 140 * H, qty = 33, remaining = 33, unit = 130, deposit = 66 })
  local pa = post({ t = NOW - 70 * H, qty = 20, remaining = 20, unit = 188, deposit = 40 })
  local pb = post({ t = NOW - 69 * H, qty = 11, remaining = 11, unit = 195, deposit = 22 })
  local pc = post({ t = NOW - 40 * H, qty = 3, remaining = 3, unit = 175, deposit = 6 })
  local sc = sale(pa, 3, { unit = 175, t = NOW - 38 * H }) -- recorded at pa: the oldest with room
  sold(pa, 3, sc.t)
  local sa = sale(old, 20, { unit = 188, t = pa.t + 3 * H })
  sold(old, 20, sa.t)
  local sb = sale(old, 11, { unit = 195, t = pb.t + 3 * H })
  sold(old, 11, sb.t)
  gross = { sa.gross, sb.gross, sc.gross }
  eq(M.RelinkSales(db), 3, "stale: three sales move")
  eq(sa.postingId, pa.id, "stale: the sale at 188 goes to the posting at 188, once Sc has left it")
  eq(sb.postingId, pb.id, "stale: the sale at 195 goes to the posting at 195")
  eq(sc.postingId, pc.id, "stale: the sale at 175 goes to the posting at 175")
  eq(old.state, "open", "stale: the old posting is open again"); eq(old.remaining, 33, "with all its units")
  eq(old.soldQty, nil, "and no sold units"); eq(old.endT, nil, "and no end")
  eq(pa.state, "sold", "stale: the posting the big sale belongs to is closed"); eq(pa.soldQty, 20, "with its 20 sold")
  eq(pa.remaining, 0, "remaining 0"); eq(pa.endT, sa.t, "closed at its sale")
  eq(pb.state, "sold", "stale: pb sold"); eq(pc.state, "sold", "pc sold"); eq(pc.soldQty, 3, "with 3 sold")
  eq(sa.t, pa.t + 3 * H, "stale: a sale is dated by its mail again, not by the old posting's end")
  eq(sa.mailT, nil, "stale: no clamp left")
  eq(sa.gross + sb.gross + sc.gross, gross[1] + gross[2] + gross[3], "stale: the gold is untouched")
  again(db, "stale")

  -- a move out of order in the list is sorted back: the sale was clamped to a posting long before
  fresh(); db = AHLEDGER_DB
  old = post({ t = NOW - 140 * H, qty = 10, remaining = 10, unit = 130, deposit = 20 })
  local right = post({ t = NOW - 70 * H, qty = 10, remaining = 10, unit = 188, deposit = 20 })
  local early = sale(old, 5, { unit = 188, t = NOW - 100 * H })
  sold(old, 5, early.t)
  local mid = sale(old, 1, { unit = 130, t = NOW - 90 * H })
  sold(old, 1, mid.t)
  local late = sale(right, 5, { unit = 188, t = NOW - 50 * H })
  sold(right, 5, late.t)
  early.mailT, early.t = NOW - 60 * H, ends(old) -- read at 60 h ago, clamped to the old posting's end (132 h ago)
  table.sort(db.sales, function(x, y) return x.t < y.t end)
  M.RelinkSales(db)
  eq(early.postingId, right.id, "sort: the sale moves")
  eq(early.t, ends(right), "sort: and is read after its new posting ran out: dated by that end")
  eq(early.mailT, NOW - 60 * H, "sort: with its mail time kept")
  local order = {}
  for _, r in ipairs(db.sales) do order[#order + 1] = r.id end
  eq(table.concat(order, ","), table.concat({ mid.id, early.id, late.id }, ","), "sort: the list is in time order again")

  -- ## Look-alikes the repair leaves alone
  -- partial sales of one posting
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 20, remaining = 20, unit = 100, deposit = 40 })
  sale(a, 5); sold(a, 5, a.t + 3 * H)
  sale(a, 7, { t = a.t + 4 * H }); sold(a, 7, a.t + 4 * H)
  local before = state(db)
  eq(M.RelinkSales(db), 0, "partial sales: nothing moves"); eq(state(db) == before, true, "partial sales: nothing changes")

  -- several postings of one item at other prices that all sold at their own
  fresh(); db = AHLEDGER_DB
  for i, unit in ipairs({ 100, 140, 190, 260 }) do
    local p = post({ t = NOW - (60 - i) * H, qty = 5, remaining = 5, unit = unit, deposit = 10 })
    sale(p, 5); sold(p, 5, p.t + 3 * H)
  end
  before = state(db)
  eq(M.RelinkSales(db), 0, "different prices: nothing moves"); eq(state(db) == before, true, "different prices: nothing changes")

  -- within the recorder's price rounding (2%): the sale is at its posting's price
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 5, remaining = 5, unit = 100 })
  s1 = sale(a, 5, { unit = 101 }); sold(a, 5, s1.t)
  b = post({ qty = 5, remaining = 5, unit = 101 })
  before = state(db)
  eq(M.RelinkSales(db), 0, "rounding: a sale within 2% of its posting stays though another posting is closer")

  -- a price far from the posting and no posting at the sale's price: it stays (a bid, a price edit)
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 2, remaining = 2, unit = 148, deposit = 6 })
  s1 = sale(a, 1, { unit = 297 }); sold(a, 1, s1.t)
  s2 = sale(a, 1, { unit = 297, t = s1.t + 60 }); sold(a, 1, s2.t)
  post({ qty = 1, remaining = 1, unit = 600 })
  before = state(db)
  eq(M.RelinkSales(db), 0, "no better posting: nothing moves"); eq(state(db) == before, true, "no better posting: nothing changes")

  -- a posting at the sale's price that cannot take it
  local function stays(label, build)
    fresh(); db = AHLEDGER_DB
    local wrong = post({ t = NOW - 90 * H, qty = 10, remaining = 10, unit = 300, deposit = 20 })
    local r = sale(wrong, 4, { unit = 200, t = NOW - 50 * H })
    sold(wrong, 4, r.t)
    build(r, wrong)
    local snap = state(db)
    eq(M.RelinkSales(db), 0, label .. ": the sale stays"); eq(state(db) == snap, true, label .. ": nothing changes")
  end
  stays("candidate with fewer units left", function() post({ t = NOW - 80 * H, qty = 10, remaining = 3, unit = 200 }) end)
  stays("candidate posted after the sale", function(r) post({ t = r.t + H, qty = 4, remaining = 4, unit = 200 }) end)
  stays("candidate of another character", function() post({ t = NOW - 80 * H, qty = 4, remaining = 4, unit = 200, char = "Other-Realm" }) end)
  stays("candidate of another item", function() post({ t = NOW - 80 * H, qty = 4, remaining = 4, unit = 200, itemName = "Wool Cloth", itemID = 2592 }) end)
  stays("candidate of the other AH", function() post({ t = NOW - 80 * H, qty = 4, remaining = 4, unit = 200, ah = "blackwater" }) end)
  stays("candidate whose sold units a sale has", function()
    local c = post({ t = NOW - 80 * H, qty = 4, remaining = 4, unit = 200 })
    local r = sale(c, 4, { t = NOW - 70 * H }); sold(c, 4, r.t)
  end)
  stays("candidate whose posting is expired", function() post({ t = NOW - 80 * H, qty = 4, remaining = 0, unit = 200, state = "expired", endT = NOW - 70 * H }) end)

  -- a sale that overfills no posting and sits at its price is never moved, whatever else is open
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 5, remaining = 5, unit = 100 }); s1 = sale(a, 5); sold(a, 5, s1.t)
  b = post({ qty = 5, remaining = 5, unit = 100 })
  before = state(db)
  eq(M.RelinkSales(db), 0, "a fitting sale: the same price on another open posting changes nothing")
  eq(state(db) == before, true, "a fitting sale: nothing changes")

  -- ## A sale that several postings made: one mail of 7 for two postings of 1 and 6 at the same price
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 1, remaining = 1, unit = 230, deposit = 1 })
  b = post({ t = a.t + 2 * H, qty = 6, remaining = 6, unit = 230, deposit = 1 })
  local span = sale(a, 7, { t = b.t + 3 * H, depositBack = 2 })
  sold(a, 1, span.t); sold(b, 6, span.t)
  -- another sale at that price that sits on a wrong posting: the span's units are not its to take
  local stale = post({ t = NOW - 100 * H, qty = 2, remaining = 2, unit = 400, deposit = 4 })
  local other = sale(stale, 2, { unit = 230, t = b.t + 4 * H }); sold(stale, 2, other.t)
  before = dump(span)
  eq(M.RelinkSales(db), 0, "span: one mail over two postings is a link, not an excess")
  eq(dump(span), before, "span: the sale keeps its link to the first posting")
  eq(other.postingId, stale.id, "span: the units the span stands on are not given to another sale")
  eq(b.state, "sold", "span: the second posting stays closed")
  -- ... but a span the other postings do not explain is an excess
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 1, remaining = 1, unit = 230, deposit = 1 })
  span = sale(a, 7, { depositBack = 2 }); sold(a, 1, span.t)
  local m, u = M.RelinkSales(db)
  eq(m, 0, "span: with no other posting that sold at its price nothing moves"); eq(u, 1, "span: the sale is an excess, unlinked")
  eq(span.postingId, nil, "span: and has no posting")

  -- ## An excess sale no posting can take is left with no posting
  fresh(); db = AHLEDGER_DB
  a = post({ qty = 4, remaining = 4, unit = 100, deposit = 8 })
  s1 = sale(a, 4); sold(a, 4, s1.t)
  s2 = sale(a, 2, { t = s1.t + 600 })
  s2.mailT, s2.t = s2.t, ends(a)
  local aBefore = dump(a)
  local m, u = M.RelinkSales(db)
  eq(m, 0, "no home: nothing moves"); eq(u, 1, "no home: one sale is unlinked")
  eq(s2.postingId, nil, "no home: the sale has no posting"); eq(s1.postingId, a.id, "no home: the first sale keeps it")
  eq(dump(a), aBefore, "no home: the posting is as it was")
  eq(s2.t, s1.t + 600, "no home: the sale is dated by its mail again"); eq(s2.mailT, nil, "no home: no clamp")
  eq(s2.gross, 200, "no home: its gold stays")
  again(db, "no home")

  -- the unlinked excess can find a home freed by another move: both are settled in one run
  fresh(); db = AHLEDGER_DB
  old = post({ t = NOW - 140 * H, qty = 2, remaining = 2, unit = 90, deposit = 4 })
  a = post({ qty = 4, remaining = 4, unit = 100, deposit = 8 })
  s1 = sale(a, 4); sold(a, 4, s1.t)
  s2 = sale(a, 2, { unit = 90, t = s1.t + 600 }); s2.mailT, s2.t = s2.t, ends(a)
  M.RelinkSales(db)
  eq(s2.postingId, old.id, "freed home: the excess goes to the posting at its price")
  eq(old.state, "sold", "freed home: and closes it")

  -- ## What is not ours or not final stays as it is: the 12-03 shape with one part not ours, each time a fresh save
  local function shape(label, change)
    fresh(); db = AHLEDGER_DB
    local pa = post({ qty = 4, remaining = 4, unit = 329, deposit = 22 }); sold(pa, 4, pa.t + 3 * H)
    local r1 = sale(pa, 4)
    local pb = post({ t = pa.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11 }); sold(pb, 2, pb.t + 2 * H)
    local r2 = sale(pa, 2, { unit = 503, t = pb.t + 3 * H })
    change(pa, pb, r1, r2)
    local snap = state(db)
    local m, u = M.RelinkSales(db)
    eq(m + u, 0, label .. ": nothing moves or unlinks")
    eq(state(db) == snap, true, label .. ": nothing changes")
    return pa, pb, r1, r2
  end
  shape("provisional", function(_, _, _, r2) r2.provisional, r2.estimated = true, true end) -- an unread mail's estimate
  shape("journalator sale", function(_, _, _, r2) r2.src = "journalator" end)
  shape("tsm sale", function(_, _, _, r2) r2.src = "tsm" end)
  shape("journalator posting", function(pa) pa.src = "journalator" end)
  shape("auctionator posting", function(pa) pa.src = "auctionator" end)
  shape("a link to a posting that is gone", function(pa, _, _, r2) r2.postingId = 999999 end)
  shape("a sale with no character", function(_, _, _, r2) r2.char = nil end)
  shape("a sale with no gold", function(_, _, _, r2) r2.gross = 0 end)
  -- the price tells which sale of a full posting is the extra one: with none, the posting is left as it is
  local pa, _, _, r2 = shape("a posting with no price", function(pa) pa.unit = nil end)
  eq(r2.postingId, pa.id, "a posting with no price: the sale keeps it")
  -- a posting imported from Journalator is no home: the excess has none, and is unlinked
  fresh(); db = AHLEDGER_DB
  pa = post({ qty = 4, remaining = 4, unit = 329, deposit = 22 }); sold(pa, 4, pa.t + 3 * H)
  sale(pa, 4)
  local pb = post({ t = pa.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11, src = "journalator" }); sold(pb, 2, pb.t + 2 * H)
  r2 = sale(pa, 2, { unit = 503, t = pb.t + 3 * H })
  local m, u = M.RelinkSales(db)
  eq(m, 0, "journalator home: nothing moves to it"); eq(u, 1, "journalator home: the excess is unlinked"); eq(r2.postingId, nil, "journalator home: and has no posting")

  -- ## Archived months: both postings and the sale in a month, and across live and archive
  local MONTH = "2026-01"
  local jan = 1768478400 -- 15 Jan 2026 12:00 UTC: mid-month in every time zone
  fresh(); db = AHLEDGER_DB
  db.archive = { [MONTH] = { sales = {}, purchases = {}, failures = {}, postings = {} } }
  local arch = db.archive[MONTH]
  local function aPost(extra)
    local p = post(extra); db.postings[p.id] = nil; arch.postings[p.id] = p; return p
  end
  local function aSale(p, q, extra)
    local r = sale(p, q, extra); table.remove(db.sales); table.insert(arch.sales, r); return r
  end
  a = aPost({ t = jan, qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 }); sold(a, 4, jan + 3 * H)
  s1 = aSale(a, 4)
  b = aPost({ t = jan + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11 }); sold(b, 2, b.t + 2 * H)
  s2 = aSale(a, 2, { unit = 503, t = b.t + 3 * H }); s2.mailT, s2.t = s2.t, ends(a)
  -- a live sale of an archived posting
  local liveP = post({ t = jan + 30 * H, qty = 9, remaining = 9, unit = 600, deposit = 18 }) -- a live record from that time
  local c = aPost({ t = jan + 60 * H, qty = 3, remaining = 3, unit = 250, deposit = 6 }); sold(c, 3, c.t + 2 * H)
  local liveS = sale(liveP, 3, { unit = 250, t = c.t + 5 * H }); sold(liveP, 3, liveS.t)
  M.RelinkSales(db)
  eq(s2.postingId, b.id, "archive: an archived sale moves to an archived posting")
  eq(s2.t, jan + 25 * H + 3 * H, "archive: and is dated by its mail again, in its own month")
  eq(liveS.postingId, c.id, "archive: a live sale moves to an archived posting that has no sale")
  eq(liveP.state, "open", "archive: the live posting that lost it is open again"); eq(liveP.remaining, 9, "archive: with its units")
  eq(#arch.sales, 2, "archive: no sale leaves its list")
  again(db, "archive")

  -- an archived sale whose new date falls into another month keeps its date: the month's list stays in its month
  fresh(); db = AHLEDGER_DB
  db.archive = { [MONTH] = { sales = {}, purchases = {}, failures = {}, postings = {} } }
  arch = db.archive[MONTH]
  local jan28, feb3 = 1769601600, 1770120000 -- noon UTC: the same month in every time zone
  a = aPost({ t = jan28, qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 }); sold(a, 4, a.t + 3 * H)
  s1 = aSale(a, 4)
  b = aPost({ t = feb3, qty = 2, remaining = 2, unit = 503, deposit = 11 }); sold(b, 2, b.t + 2 * H) -- in February
  s2 = aSale(a, 2, { unit = 503, t = b.t + 3 * H }); s2.mailT, s2.t = s2.t, ends(a)
  local was = s2.t
  M.RelinkSales(db)
  eq(s2.postingId, b.id, "month edge: the link moves")
  eq(s2.t, was, "month edge: the date stays in the month's list"); eq(s2.mailT, b.t + 3 * H, "month edge: with its mail time")

  -- ## The recorder: a sale at a price that postings at that price make together
  fresh(); db = AHLEDGER_DB
  local dear = post({ qty = 20, remaining = 20, unit = 300, deposit = 20 }) -- the oldest, holds all 7
  local p1 = post({ qty = 1, remaining = 1, unit = 230, deposit = 1 })
  local p2 = post({ qty = 6, remaining = 6, unit = 230, deposit = 1 })
  local s = M.RecordSale({ itemName = "Linen Cloth", qty = 7, gross = 1610, cut = 80, depositBack = 2, t = NOW, char = char })
  eq(s.postingId, p1.id, "span: seven at 230 are the postings at 230, not the older posting of 20 at 300")
  eq(p1.state, "sold", "span: the first closes"); eq(p2.state, "sold", "span: and the second"); eq(p2.soldQty, 6, "with its units")
  eq(dear.remaining, 20, "span: the posting at another price is untouched")
  -- the postings at the price cannot make it: the posting that holds it is the match, as before
  fresh(); db = AHLEDGER_DB
  dear = post({ qty = 20, remaining = 20, unit = 300, deposit = 20 })
  p1 = post({ qty = 1, remaining = 1, unit = 230, deposit = 1 })
  p2 = post({ qty = 4, remaining = 4, unit = 230, deposit = 1 })
  s = M.RecordSale({ itemName = "Linen Cloth", qty = 7, gross = 1610, cut = 80, depositBack = 2, t = NOW, char = char })
  eq(s.postingId, dear.id, "span: postings at the price that cannot cover it leave the match to the posting that holds it")
  eq(p1.state, "open", "span: and stay open")
  -- a posting at the price that holds the sale alone is still the match
  fresh(); db = AHLEDGER_DB
  dear = post({ qty = 20, remaining = 20, unit = 300, deposit = 20 })
  p1 = post({ qty = 1, remaining = 1, unit = 230, deposit = 1 })
  p2 = post({ qty = 8, remaining = 8, unit = 230, deposit = 1 })
  s = M.RecordSale({ itemName = "Linen Cloth", qty = 7, gross = 1610, cut = 80, depositBack = 2, t = NOW, char = char })
  eq(s.postingId, p2.id, "span: one posting at the price that holds it is the match")
  eq(p1.state, "open", "span: the other stays open")
  -- a posting at the price from after the sale is no part of it
  fresh(); db = AHLEDGER_DB
  dear = post({ qty = 20, remaining = 20, unit = 300, deposit = 20 })
  p1 = post({ qty = 1, remaining = 1, unit = 230, deposit = 1 })
  p2 = post({ t = NOW + 2 * H, qty = 6, remaining = 6, unit = 230, deposit = 1 })
  s = M.RecordSale({ itemName = "Linen Cloth", qty = 7, gross = 1610, cut = 80, depositBack = 2, t = NOW, char = char })
  eq(s.postingId, dear.id, "span: a posting made after the sale is no part of it")
  eq(p2.state, "open", "span: and stays open")

  -- ## An unlinked excess stays unlinked: Relink (it runs again after an import, a merge or a character key merge) would
  -- tie it to a running auction at another price, since there only the units and the time must fit
  do
    fresh(); db = AHLEDGER_DB
    local pa = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 }); sold(pa, 4, pa.t + 3 * H)
    sale(pa, 4)
    local gone = sale(pa, 2, { unit = 503, t = pa.t + 20 * H }) -- no posting at 503 can take it
    local running = post({ t = gone.t - 2 * H, qty = 5, remaining = 5, unit = 100, deposit = 10, duration = 3 })
    local str = A.Export.Build(db, NOW)
    local m, u = M.RelinkSales(db)
    eq(m, 0, "unlinked excess: nothing moves"); eq(u, 1, "unlinked excess: the sale is unlinked")
    eq(gone.postingId, nil, "unlinked excess: it has no posting"); eq(gone.noPosting, true, "unlinked excess: and says so")
    eq(M.Relink(db), 0, "unlinked excess: Relink does not tie it to the running auction")
    eq(gone.postingId, nil, "unlinked excess: it stays without a posting")
    eq(running.state, "open", "unlinked excess: the running auction is still open"); eq(running.remaining, 5, "unlinked excess: with its units")
    again(db, "unlinked excess")
    -- the mark is no part of a record's identity: a copy exported before the repair merges back without a duplicate
    local n = #db.sales
    A.Export.Import(str, "merge")
    eq(#db.sales, n, "unlinked excess: an export from before the repair adds no copy of the sale")
    eq(gone.postingId, nil, "unlinked excess: and the merge's own relink leaves it without a posting")
    -- control: without the mark Relink does tie such a sale to the running auction
    gone.noPosting = nil
    eq(M.Relink(db), 1, "unlinked excess: a sale that is not marked is still tied by Relink")
  end

  -- ## A posting the repair gives units back to is no lost deposit later: its expiry mail may be booked on another
  -- posting (the old matching took the oldest open posting), and MarkLost would book the deposit a second time
  do
    fresh(); db = AHLEDGER_DB
    local stale = post({ t = NOW - 90 * H, qty = 10, remaining = 10, unit = 130, deposit = 20, duration = 2 })
    local mine = post({ t = NOW - 60 * H, qty = 6, remaining = 6, unit = 188, deposit = 12, duration = 2 })
    local wrong = sale(stale, 6, { unit = 188, t = NOW - 55 * H }); sold(stale, 6, wrong.t)
    local plain = post({ t = NOW - 100 * H, qty = 3, remaining = 3, unit = 50, deposit = 6, duration = 2 }) -- never touched
    eq(M.RelinkSales(db), 1, "lost: the sale moves")
    eq(wrong.postingId, mine.id, "lost: to its posting")
    eq(stale.state, "open", "lost: the posting it left is open again"); eq(stale.remaining, 10, "lost: with its units")
    local failures = #db.failures
    eq(M.MarkLost(NOW + 40 * D), 2, "lost: both stale postings are out of the open list after their 30 days")
    eq(stale.state, "lost", "lost: the posting that got units back is lost")
    eq(plain.state, "lost", "lost: so is the one nobody touched")
    eq(#db.failures, failures + 1, "lost: only the untouched posting books a lost deposit")
    eq(db.failures[#db.failures].postingId, plain.id, "lost: it is the untouched one")
    -- its mail still closes it normally when it comes first
    fresh(); db = AHLEDGER_DB
    stale = post({ t = NOW - 90 * H, qty = 10, remaining = 10, unit = 130, deposit = 20, duration = 2 })
    mine = post({ t = NOW - 60 * H, qty = 6, remaining = 6, unit = 188, deposit = 12, duration = 2 })
    wrong = sale(stale, 6, { unit = 188, t = NOW - 55 * H }); sold(stale, 6, wrong.t)
    M.RelinkSales(db)
    local f = M.RecordFailure("expired", { itemName = "Linen Cloth", itemID = 2589, qty = 10, t = ends(stale) + H })
    eq(f.postingId, stale.id, "lost: an expiry mail that arrives in time closes the reopened posting")
    eq(stale.state, "expired", "lost: as expired"); eq(f.depositLost, 20, "lost: with its deposit")
  end

  -- ## A moved sale keeps its own house, item id and link: they are part of a record's identity (Export), so a copy
  -- exported before the repair would come back as a duplicate
  do
    fresh(); db = AHLEDGER_DB
    local item = "|cffffffff|Hitem:2589::::::::::|h[Linen Cloth]|h|r"
    local pa = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1, link = item }); sold(pa, 4, pa.t + 3 * H)
    sale(pa, 4)
    local pb = post({ t = pa.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11, link = item }); sold(pb, 2, pb.t + 2 * H)
    local moves = sale(pa, 2, { unit = 503, t = pb.t + 3 * H })
    moves.itemID, moves.link, moves.house = nil, nil, nil -- a record the older builds wrote without them
    local str = A.Export.Build(db, NOW)
    eq(M.RelinkSales(db), 1, "identity: the sale moves")
    eq(moves.postingId, pb.id, "identity: to its posting")
    eq(moves.itemID, nil, "identity: its item id is still none"); eq(moves.link, nil, "identity: and its link")
    eq(moves.house, nil, "identity: and its house")
    local n = #db.sales
    A.Export.Import(str, "merge")
    eq(#db.sales, n, "identity: an export from before the repair adds no copy of the sale")
    -- a posting in another house is no home for it
    fresh(); db = AHLEDGER_DB
    pa = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 }); sold(pa, 4, pa.t + 3 * H)
    sale(pa, 4)
    pb = post({ t = pa.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11, house = "Realm-Horde" }); sold(pb, 2, pb.t + 2 * H)
    moves = sale(pa, 2, { unit = 503, t = pb.t + 3 * H })
    local m, u = M.RelinkSales(db)
    eq(m, 0, "house: a posting in another house takes no sale"); eq(pb.soldQty, 2, "house: and keeps its units")
    eq(u, 1, "house: the sale has no home")
  end

  -- ## A sale the old recorder spread over postings at different prices fits none of them: it stays on the first
  -- posting when the other postings' unclaimed sold units cover the rest, since the units are there
  do
    local function spread(unit, tail)
      fresh(); db = AHLEDGER_DB
      local first = post({ qty = 1, remaining = 1, unit = 220, deposit = 2 })
      local second = post({ t = first.t + H, qty = tail, remaining = tail, unit = 240, deposit = 12 })
      local s = sale(first, 7, { unit = unit, depositBack = 14 })
      sold(first, 1, s.t); sold(second, tail, s.t)
      return s, first, second
    end
    local s, first, second = spread(230, 6)
    local snap = state(db)
    local m, u = M.RelinkSales(db)
    eq(m + u, 0, "spread: nothing moves or unlinks"); eq(state(db) == snap, true, "spread: nothing changes")
    eq(s.postingId, first.id, "spread: the sale stays on its first posting")
    again(db, "spread")
    -- a posting at the sale's own price that can take it all wins over the spread
    local clean = post({ t = first.t + 2 * H, qty = 7, remaining = 7, unit = 230, deposit = 7 })
    m, u = M.RelinkSales(db)
    eq(m, 1, "spread: a posting at the sale's price takes it"); eq(s.postingId, clean.id, "spread: and it is that one")
    -- priced outside the postings' prices it is no spread
    s, first, second = spread(300, 6)
    m, u = M.RelinkSales(db)
    eq(u, 1, "spread: a price outside the postings' is an excess, unlinked"); eq(s.postingId, nil, "spread: with no posting")
    -- with too few units on the others it is no spread either
    s, first, second = spread(230, 3)
    m, u = M.RelinkSales(db)
    eq(u, 1, "spread: units that do not cover it make it an excess"); eq(s.postingId, nil, "spread: with no posting")
  end

  -- ## The migration's safety copy comes before the first edit, once, and not at all when nothing changes
  do
    fresh(); db = AHLEDGER_DB
    local real, took = A.DB.MigrationCopy, 0
    A.DB.MigrationCopy = function() took = took + 1 end
    local pa = post({ qty = 4, remaining = 4, unit = 329, deposit = 22, duration = 1 }); sold(pa, 4, pa.t + 3 * H)
    sale(pa, 4)
    eq(M.RelinkSales(db, true), 0, "copy: nothing to repair"); eq(took, 0, "copy: no safety copy when nothing changes")
    local pb = post({ t = pa.t + 25 * H, qty = 2, remaining = 2, unit = 503, deposit = 11 }); sold(pb, 2, pb.t + 2 * H)
    local pc = post({ t = pb.t + 25 * H, qty = 1, remaining = 1, unit = 700, deposit = 5 }); sold(pc, 1, pc.t + 2 * H)
    sale(pa, 2, { unit = 503, t = pb.t + 3 * H }); sale(pa, 1, { unit = 700, t = pc.t + 3 * H })
    eq(M.RelinkSales(db, true), 2, "copy: two sales move"); eq(took, 1, "copy: one safety copy for both")
    eq(M.RelinkSales(db, true), 0, "copy: a second run changes nothing"); eq(took, 1, "copy: and takes none")
    A.DB.MigrationCopy = real
  end
end

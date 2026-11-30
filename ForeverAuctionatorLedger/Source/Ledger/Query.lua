-- Pure query functions over AHLEDGER_DB tables: filters, totals, sorted rows.
-- No frames, no globals except date() so they can be tested offline.
local A = AHLedger
local U = A.Util
local Q = {}
A.Query = Q

Q.RANGES = {
  { key = "session", label = "This session" },
  { key = "today", label = "Today" },
  { key = "7d", label = "Last week" },
  { key = "30d", label = "Last month" },
  { key = "90d", label = "Last 3 months" },
  { key = "reset", label = "Since weekly reset" },
  { key = "all", label = "All time" },
}

-- ## Session and weekly reset
-- The session starts at login (AHLEDGER_DB.sessionStart, kept across /reload; set by
-- Recorder/Gold.lua); before that is known it is the time this file loaded.
Q.loadedAt = time and time() or 0
function Q.SessionStart()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return (db and db.sessionStart) or Q.loadedAt
end

-- Weekly reset in unix seconds: the most recent one at or before now. secsUntil is
-- C_DateAndTime.GetSecondsUntilWeeklyReset() when the client has it (exact, any region); else
-- the US schedule, Tuesday 15:00 UTC (TO VERIFY in game; EU resets on Wednesday).
Q.RESET_FALLBACK_ANCHOR = 5 * 86400 + 15 * 3600 -- 1970-01-06 15:00 UTC, a Tuesday
function Q.LastWeeklyReset(now, secsUntil)
  if type(secsUntil) == "number" and secsUntil > 0 and secsUntil <= 7 * 86400 then
    return now + secsUntil - 7 * 86400
  end
  return now - ((now - Q.RESET_FALLBACK_ANCHOR) % (7 * 86400))
end

local function weeklyResetNow(now)
  local secs
  if C_DateAndTime and C_DateAndTime.GetSecondsUntilWeeklyReset then
    local ok, v = pcall(C_DateAndTime.GetSecondsUntilWeeklyReset)
    if ok then secs = v end
  end
  return Q.LastWeeklyReset(now, secs)
end

-- Start timestamp (inclusive) for a range key, or nil for no lower bound.
function Q.RangeStart(range, now)
  if range == "today" then
    local d = date("*t", now)
    return now - (d.hour * 3600 + d.min * 60 + d.sec)
  elseif range == "7d" then return now - 7 * 86400
  elseif range == "30d" then return now - 30 * 86400
  elseif range == "90d" then return now - 90 * 86400
  elseif range == "session" then return math.min(now, Q.SessionStart())
  elseif range == "reset" then return weeklyResetNow(now) end
  return nil
end

-- Lower time bound of a range (key or { start, stop }); nil = unbounded.
function Q.StartOf(range, now)
  if type(range) == "table" then return range.start end
  return Q.RangeStart(range, now)
end

-- Characters hidden from totals and lists (settings.ignoredChars = { [char] = true }).
function Q.IsIgnored(char)
  local db = A.DB and A.DB.ready and A.DB.Get()
  local ig = db and db.settings and db.settings.ignoredChars
  return ig ~= nil and char ~= nil and ig[char] == true
end

-- Ignore (on = true) or stop ignoring a character in settings.ignoredChars.
function Q.SetIgnored(settings, char, on)
  settings.ignoredChars = settings.ignoredChars or {}
  settings.ignoredChars[char] = on and true or nil
end

-- extra (optional): { search = "text", house = "Realm-Faction", ah = "faction"|"blackwater", tagMatch = fn(record) } (Tags.Matcher).
local function matches(r, extra)
  if not extra then return true end
  if extra.house and r.house ~= extra.house then return false end
  if extra.ah and r.ah ~= extra.ah then return false end -- records without an ah are unknown: only "all" shows them
  if extra.tagMatch and not extra.tagMatch(r) then return false end
  if extra.search and extra.search ~= "" then
    if not (r.itemName or ""):lower():find(extra.search:lower(), 1, true) then return false end
  end
  return true
end

-- Records of list within the range, for char (nil = all characters).
-- range: a key ("7d") or { start = t, stop = t } (stop exclusive).
function Q.Filter(list, range, char, now, extra)
  local start, stop, out
  if type(range) == "table" then start, stop = range.start, range.stop else start = Q.RangeStart(range, now) end
  out = {}
  for _, r in ipairs(list or {}) do
    if (not start or (r.t or 0) >= start) and (not stop or (r.t or 0) < stop) and (not char or r.char == char) and (char or not Q.IsIgnored(r.char))
      and matches(r, extra) then
      out[#out + 1] = r
    end
  end
  return out
end

-- A copy of db holding only the records that pass char / extra (all time), for code that reads
-- db tables directly (Market.NetSeries).
function Q.Scoped(db, char, now, extra)
  db = A.Archive.View(db, nil)
  return { sales = Q.Filter(db.sales, "all", char, now, extra), purchases = Q.Filter(db.purchases, "all", char, now, extra),
    failures = Q.Filter(db.failures, "all", char, now, extra),
    postings = Q.Filter(Q.PostingList(db), "all", char, now, extra), candles = db.candles }
end

-- Posts imported from Auctionator's posting history have no known outcome (no sale, expiry or
-- cancel is ever recorded for them). They must not count as unsold: PostingList leaves them out
-- unless asked, so rates, expiry / cancel stats, active listings, time to sell, best times and
-- post counts never see them. Price history and post hints ask for them.
function Q.NoOutcome(p) return p.imported == "auctionator" end

-- Postings as a list (db.postings is keyed by id). Unconfirmed "pending" ones
-- are left out: they were never created on the AH. Archived postings are included when a query
-- starting at startT (nil = all time) can reach them. withImported = also the Auctionator-imported
-- posts without an outcome (Q.NoOutcome); everything that measures outcomes leaves it off.
function Q.PostingList(db, startT, withImported)
  local out = {}
  local src = A.Archive.Reaches(db, startT) and A.Archive.Postings(db) or db.postings
  for _, p in pairs(src or {}) do
    if p.state ~= "pending" and (withImported or not Q.NoOutcome(p)) then out[#out + 1] = p end
  end
  table.sort(out, function(a, b) return (a.id or 0) < (b.id or 0) end)
  return out
end

-- Sorted list of auction houses (realm-faction) seen in any record.
function Q.Houses(db)
  db = A.Archive.View(db, nil)
  local seen, out = {}, {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {}, Q.PostingList(db) }) do
    for _, r in ipairs(list) do
      if r.house and not seen[r.house] then seen[r.house] = true; out[#out + 1] = r.house end
    end
  end
  table.sort(out)
  return out
end

-- Set of AH kinds ({ faction = true, blackwater = true }) tagged on any record.
function Q.AHs(db)
  db = A.Archive.View(db, nil)
  local seen = {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {}, Q.PostingList(db) }) do
    for _, r in ipairs(list) do if r.ah then seen[r.ah] = true end end
  end
  return seen
end

-- Sorted list of characters seen in any record.
function Q.Chars(db)
  db = A.Archive.View(db, nil)
  local seen, out = {}, {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {}, Q.PostingList(db) }) do
    for _, r in ipairs(list) do
      if r.char and not seen[r.char] then seen[r.char] = true; out[#out + 1] = r.char end
    end
  end
  table.sort(out)
  return out
end

-- Cash flow definitions (net = real AH cash flow):
--   In  = gross sales + deposits refunded
--   Out = AH cut + deposits paid when posting + purchases
-- Deposits lost on expiry/cancel are NOT a separate outflow: they are part of
-- the deposits paid (the refund never came back). They are reported as
-- informational numbers only (depositLostExpired / depositLostCancelled) and
-- must never be added to Out.
function Q.Totals(db, range, char, now, extra)
  local start = Q.StartOf(range, now)
  db = A.Archive.View(db, start)
  local T = { gross = 0, cut = 0, depositBack = 0, depositLost = 0, depositPaid = 0, spent = 0,
    depositLostExpired = 0, depositLostCancelled = 0,
    soldQty = 0, expiredQty = 0, cancelledQty = 0, soldCount = 0, expiredCount = 0,
    cancelledCount = 0, purchaseCount = 0, postCount = 0 }
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, extra)) do
    T.gross = T.gross + (r.gross or 0)
    T.cut = T.cut + (r.cut or 0)
    T.depositBack = T.depositBack + (r.depositBack or 0)
    T.soldQty = T.soldQty + (r.qty or 0)
    T.soldCount = T.soldCount + 1
  end
  for _, r in ipairs(Q.Filter(Q.PostingList(db, start), range, char, now, extra)) do
    T.depositPaid = T.depositPaid + (r.deposit or 0)
    T.postCount = T.postCount + 1
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now, extra)) do
    local lost = r.depositLost or 0
    T.depositLost = T.depositLost + lost
    if r.kind == "expired" then
      T.expiredQty = T.expiredQty + (r.qty or 0); T.expiredCount = T.expiredCount + 1
      T.depositLostExpired = T.depositLostExpired + lost
    elseif r.kind == "cancelled" then
      T.cancelledQty = T.cancelledQty + (r.qty or 0); T.cancelledCount = T.cancelledCount + 1
      T.depositLostCancelled = T.depositLostCancelled + lost
    end
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, extra)) do
    T.spent = T.spent + (r.price or 0)
    T.purchaseCount = T.purchaseCount + 1
  end
  T.netSales = T.gross - T.cut
  T.netCash = T.netSales - T.depositLost - T.spent
  T.inflow = T.gross + T.depositBack
  T.outflow = T.cut + T.depositPaid + T.spent
  T.net = T.inflow - T.outflow
  local total = T.soldQty + T.expiredQty + T.cancelledQty
  T.saleRate = total > 0 and T.soldQty / total or nil
  return T
end

-- The period of equal length right before a range key ("7d" | "30d" | "90d"), or nil for "all".
function Q.PrevRange(range, now)
  local start = Q.RangeStart(range, now)
  if not start then return nil end
  return { start = start - (now - start), stop = start }
end

-- Net for the range and for the previous period of equal length:
-- { net, prev (nil for "all"), diff, pct (nil when prev is 0) }.
function Q.NetChange(db, range, char, now, extra)
  local R = { net = Q.Totals(db, range, char, now, extra).net }
  local prevRange = Q.PrevRange(range, now)
  if prevRange then
    R.prev = Q.Totals(db, prevRange, char, now, extra).net
    R.diff = R.net - R.prev
    if R.prev ~= 0 then R.pct = R.diff / math.abs(R.prev) * 100 end
  end
  return R
end

-- Auction durations on Forever: duration code 1 / 2 / 3 = 2 / 8 / 24 hours (Auctionator Constants.Durations).
Q.DURATION_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
Q.SOON_SECONDS = 2 * 3600

-- Open postings still on the AH: { gold (unit x remaining), count, qty, soon (expire within
-- 2 h), overdue (past their time, waiting for the expiry mail; not counted as listed) }.
function Q.OpenListings(db, now, char, extra)
  local L = { gold = 0, count = 0, qty = 0, soon = 0, overdue = 0 }
  local open = {}
  for _, p in ipairs(Q.PostingList(db, math.huge)) do if p.state == "open" then open[#open + 1] = p end end
  for _, p in ipairs(Q.Filter(open, "all", char, now, extra)) do
    local hours = Q.DURATION_HOURS[p.duration]
    local expires = hours and (p.t or 0) + hours * 3600 or nil
    if expires and expires <= now then
      L.overdue = L.overdue + 1
    else
      local q = p.remaining or p.qty or 0
      L.gold = L.gold + (p.unit or 0) * q
      L.qty = L.qty + q
      L.count = L.count + 1
      if expires and expires - now <= Q.SOON_SECONDS then L.soon = L.soon + 1 end
    end
  end
  return L
end

-- Units per day: sold units over the days since startT (nil = since the first record, firstT),
-- at least one day. nil without units or a starting point.
function Q.PerDay(sold, startT, firstT, now)
  local from = startT or firstT
  if not from or (sold or 0) <= 0 then return nil end
  return sold / math.max(1, (now - from) / 86400)
end

-- Units still listed on the AH (open postings that have not run out), per item:
-- { byID = { [itemID] = qty }, byName = { [name] = qty } }.
function Q.ListedQty(db, now, char, extra)
  local L = { byID = {}, byName = {} }
  local open = {}
  for _, p in ipairs(Q.PostingList(db, math.huge)) do if p.state == "open" then open[#open + 1] = p end end
  for _, p in ipairs(Q.Filter(open, "all", char, now, extra)) do
    local hours = Q.DURATION_HOURS[p.duration]
    if not (hours and (p.t or 0) + hours * 3600 <= now) then
      local q = p.remaining or p.qty or 0
      local id = p.itemID or U.ItemIDFromLink(p.link)
      local name = p.itemName or U.NameFromLink(p.link)
      if id then L.byID[id] = (L.byID[id] or 0) + q end
      if name then L.byName[name] = (L.byName[name] or 0) + q end
    end
  end
  return L
end

-- Per-item aggregate rows (one per item name).
function Q.Items(db, range, char, now, extra, sortKey, asc)
  db = A.Archive.View(db, Q.StartOf(range, now))
  local by, rows = {}, {}
  -- Group by item id when a record has one. A record with only a name joins the id group when that
  -- name belongs to exactly one id in the data; same-name items with different ids stay apart.
  local idsOfName = {}
  for _, list in ipairs({ db.sales, db.failures, db.purchases }) do
    for _, r in ipairs(list) do
      local id = r.itemID or U.ItemIDFromLink(r.link)
      if id and r.itemName then
        local s = idsOfName[r.itemName] or {}
        s[id] = true; idsOfName[r.itemName] = s
      end
    end
  end
  local function groupKey(r)
    local name = r.itemName or "?"
    local id = r.itemID or U.ItemIDFromLink(r.link)
    if id then return "i" .. id end
    local only = idsOfName[name]
    if only then
      local first, n = next(only), 0
      for _ in pairs(only) do n = n + 1 end
      if n == 1 then return "i" .. first end
    end
    return "n" .. name
  end
  local function get(r)
    local name = r.itemName or "?"
    local gk = groupKey(r)
    local it = by[gk]
    if not it then
      it = { itemName = name, link = r.link, itemID = r.itemID, soldQty = 0, gross = 0, cut = 0, depositLost = 0,
        expiredQty = 0, cancelledQty = 0, boughtQty = 0, spent = 0 }
      by[gk] = it; rows[#rows + 1] = it
    end
    it.link = it.link or r.link
    it.itemID = it.itemID or r.itemID or U.ItemIDFromLink(r.link)
    return it
  end
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, extra)) do
    local it = get(r)
    it.soldQty = it.soldQty + (r.qty or 0); it.gross = it.gross + (r.gross or 0); it.cut = it.cut + (r.cut or 0)
    if r.t and (not it.firstSoldT or r.t < it.firstSoldT) then it.firstSoldT = r.t end
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now, extra)) do
    local it = get(r)
    it.depositLost = it.depositLost + (r.depositLost or 0)
    if r.kind == "expired" then it.expiredQty = it.expiredQty + (r.qty or 0)
    elseif r.kind == "cancelled" then it.cancelledQty = it.cancelledQty + (r.qty or 0) end
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, extra)) do
    local it = get(r)
    it.boughtQty = it.boughtQty + (r.qty or 0); it.spent = it.spent + (r.price or 0)
  end
  for _, it in ipairs(rows) do
    it.avgPrice = it.soldQty > 0 and math.floor(it.gross / it.soldQty) or nil
    it.perDay = Q.PerDay(it.soldQty, Q.StartOf(range, now), it.firstSoldT, now)
    it.net = it.gross - it.cut - it.depositLost
    local total = it.soldQty + it.expiredQty + it.cancelledQty
    it.saleRate = total > 0 and it.soldQty / total or nil
    it.avgBuy = it.boughtQty > 0 and math.floor(it.spent / it.boughtQty) or nil
    -- Cost basis (all time, see Ledger/Cost.lua) and the profit of the units sold in the range.
    if A.Cost then
      it.avgCost, it.costSource = A.Cost.Basis(db, { itemID = it.itemID, name = it.itemName })
      it.profit, it.profitPct = A.Cost.Profit(it.soldQty, it.gross, it.cut, it.depositLost, it.avgCost)
    end
  end
  return Q.Sort(rows, sortKey or "net", asc)
end

-- CSV text from a header array and an array of value arrays.
function Q.CSV(headers, lines)
  local function cell(v)
    v = v == nil and "" or tostring(v)
    if v:find('[,"\n]') then v = '"' .. v:gsub('"', '""') .. '"' end
    return v
  end
  local out = {}
  for _, line in ipairs({ headers, unpack(lines) }) do
    local cells = {}
    for i = 1, #headers do cells[i] = cell(line[i]) end
    out[#out + 1] = table.concat(cells, ",")
  end
  return table.concat(out, "\n")
end


local function sortValue(v)
  if type(v) == "string" then return v:lower() end
  return v
end

-- Sort rows in place by key. Missing values go last; ties break newest first.
function Q.Sort(rows, key, asc)
  table.sort(rows, function(a, b)
    local x, y = sortValue(a[key]), sortValue(b[key])
    if x == nil or y == nil then
      if x ~= y then return x ~= nil end
    elseif x ~= y then
      if asc then return x < y else return x > y end
    end
    return (a.id or 0) > (b.id or 0)
  end)
  return rows
end

-- ## Activity feed ------------------------------------------------------------

Q.KINDS = { "sold", "bought", "posted", "expired", "cancelled" }

-- One feed of every event in the range, newest first. inn/out follow the cash flow
-- definitions of Totals, so the amounts of all events add up to Totals.net:
--   sold   inn = gross + deposit refunded, out = AH cut
--   bought out = price;  posted out = deposit;  expired / cancelled 0 (the deposit is in "posted")
-- amount = inn - out (nil for expired / cancelled). Row fields: id, kind, t, itemName, link,
-- itemID, qty, unit, inn, out, amount, char, depositLost (failures).
function Q.Activity(db, range, char, now, extra)
  local start = Q.StartOf(range, now)
  db = A.Archive.View(db, start)
  local out = {}
  local function add(kind, r, e)
    e.kind, e.id, e.t, e.itemName, e.link = kind, r.id, r.t, r.itemName or "?", r.link
    e.itemID = r.itemID or U.ItemIDFromLink(r.link)
    e.qty, e.char, e.house = r.qty or 0, r.char or "", r.house
    e.inn, e.out = e.inn or 0, e.out or 0
    if kind ~= "expired" and kind ~= "cancelled" then e.amount = e.inn - e.out end
    out[#out + 1] = e
  end
  for _, r in ipairs(Q.Filter(db.sales, range, char, now, extra)) do
    local g, q = r.gross or 0, r.qty or 0
    add("sold", r, { unit = q > 0 and math.floor(g / q) or g, inn = g + (r.depositBack or 0), out = r.cut or 0,
      buyer = r.buyer })
  end
  for _, r in ipairs(Q.Filter(db.purchases, range, char, now, extra)) do
    add("bought", r, { unit = r.unit or 0, out = r.price or 0, seller = r.seller })
  end
  for _, r in ipairs(Q.Filter(Q.PostingList(db, start), range, char, now, extra)) do
    add("posted", r, { unit = r.unit or 0, out = r.deposit or 0 })
  end
  for _, r in ipairs(Q.Filter(db.failures, range, char, now, extra)) do
    add(r.kind == "cancelled" and "cancelled" or "expired", r, { depositLost = r.depositLost })
  end
  return Q.Sort(out, "t", false)
end

-- Keep only events whose kind is true in kinds ({ sold = true, ... }); nil keeps all.
function Q.FilterKinds(events, kinds)
  if not kinds then return events end
  local out = {}
  for _, e in ipairs(events) do if kinds[e.kind] then out[#out + 1] = e end end
  return out
end

-- mode: "type" | "char" | "day" | "month". Rows { key, name, kind (type mode), count, inn, out, net }:
-- types in feed order, characters by name, days and months newest first.
function Q.GroupEvents(events, mode)
  local buckets, order = {}, {}
  for _, e in ipairs(events) do
    local k
    if mode == "type" then k = e.kind
    elseif mode == "char" then k = e.char ~= "" and e.char or "?"
    else k = date(mode == "day" and "%Y-%m-%d" or "%Y-%m", e.t or 0) end
    local b = buckets[k]
    if not b then
      b = { key = k, name = k, kind = mode == "type" and k or nil, count = 0, inn = 0, out = 0 }
      buckets[k] = b; order[#order + 1] = b
    end
    b.count = b.count + 1; b.inn = b.inn + e.inn; b.out = b.out + e.out
  end
  for _, b in ipairs(order) do b.net = b.inn - b.out end
  local rank = {}
  for i, k in ipairs(Q.KINDS) do rank[k] = i end
  table.sort(order, function(a, b)
    if mode == "type" then return rank[a.key] < rank[b.key] end
    if mode == "char" then return a.name:lower() < b.name:lower() end
    return a.name > b.name
  end)
  return order
end

local KIND_LABEL = { sold = "Sold", bought = "Bought", posted = "Posted", expired = "Expired", cancelled = "Cancelled" }

-- CSV text for a feed (events) or grouped rows (mode given).
function Q.ActivityCSV(events)
  local lines = {}
  for _, e in ipairs(events) do
    lines[#lines + 1] = { date("%Y-%m-%d %H:%M:%S", e.t or 0), KIND_LABEL[e.kind], e.itemName, e.qty, e.unit,
      e.amount, e.char }
  end
  return Q.CSV({ "Time", "Type", "Item", "Quantity", "Unit price", "Amount", "Character" }, lines)
end

function Q.GroupCSV(groups)
  local lines = {}
  for _, g in ipairs(groups) do
    lines[#lines + 1] = { g.kind and KIND_LABEL[g.kind] or g.name, g.count, g.inn, g.out, g.net }
  end
  return Q.CSV({ "Group", "Events", "In", "Out", "Net" }, lines)
end

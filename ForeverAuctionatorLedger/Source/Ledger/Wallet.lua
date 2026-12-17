-- Gold over time from the daily wallet snapshots (AHLEDGER_DB.gold[char][unixDay] = copper held at
-- the end of that day, written by Recorder/Gold.lua). Pure Lua. Per character or the account total
-- (ignored characters left out). A character first seen on day d counts with its first value
-- before d, so a new alt does not show up as a jump in the account curve.
-- Net worth also counts the gold waiting in the mailbox (AHLEDGER_DB.inv[char].mailGold[unixDay] = copper, the last
-- reading of that day, written by Recorder/Inventory.lua at each mailbox read, FAL-435): its own part next to cash and
-- items. A day takes the last reading at or before it, and no reading older than MAIL_DAYS counts (mail expires; an alt
-- never opened again must not hold gold forever), so taking the gold later leaves the days before as they were. Cash
-- stays the money in the bags (the gold curve).
local A = FAL
local W = {}
A.Wallet = W

W.KEEP_DAYS = 800
W.MAIL_DAYS = 30 -- days a mailbox reading counts after the day it was read
W.MAX_BREAKDOWN = 12 -- characters listed per day in the hover text

function W.DayOf(t) return math.floor(t / 86400) end

-- Moves with every gold, holdings or mailbox snapshot write, which move no data version (A.Data.version): with it
-- the PerChar memo stays right between two record changes.
W.version = 0

-- Record copper for char at time t (the last call of a day wins).
function W.Record(db, char, copper, t)
  if not (db and char and type(copper) == "number") then return end
  db.gold = db.gold or {}
  db.gold[char] = db.gold[char] or {}
  db.gold[char][W.DayOf(t)] = copper
  W.version = W.version + 1
end

-- Drop snapshots (and mailbox readings) older than KEEP_DAYS.
function W.Prune(db, now)
  local cut = W.DayOf(now) - W.KEEP_DAYS
  for _, days in pairs(db.gold or {}) do
    for d in pairs(days) do if d < cut then days[d] = nil end end
  end
  for _, inv in pairs(db.inv or {}) do
    if type(inv) == "table" and type(inv.mailGold) == "table" then
      for d in pairs(inv.mailGold) do if d < cut then inv.mailGold[d] = nil end end
    end
  end
  W.version = W.version + 1
end

-- Characters with snapshots in db[store] ("gold" or "worth") that a series covers: char alone, or
-- every character not ignored. realm (optional): leave out characters whose records are on another realm
-- (Query.CharRealms); characters without records stay.
function W.Chars(db, char, store, realm)
  store = store or "gold"
  local out = {}
  if char then
    if db[store] and db[store][char] then out[1] = char end
    return out
  end
  local realms = realm and A.Query.CharRealms(db)
  for c in pairs(db[store] or {}) do
    if not A.Query.IsIgnored(c) and not (realms and realms[c] and realms[c] ~= realm) then out[#out + 1] = c end
  end
  table.sort(out)
  return out
end

-- The mailbox readings of each character covered by the gold series (ignored ones left out): a list of
-- { days = { [unixDay] = copper }, list = sorted days, i = cursor for MailAt }.
local function mailReadings(db, char, realm)
  local out = {}
  for _, c in ipairs(W.Chars(db, char, "gold", realm)) do
    local inv = db.inv and db.inv[c]
    local days = type(inv) == "table" and type(inv.mailGold) == "table" and inv.mailGold
    if days then
      local list = {}
      for d, v in pairs(days) do if type(d) == "number" and type(v) == "number" then list[#list + 1] = d end end
      if #list > 0 then table.sort(list); out[#out + 1] = { days = days, list = list, i = 0 } end
    end
  end
  return out
end

-- What a character's mailbox held on a day: the last reading at or before it, 0 when that is MAIL_DAYS old or more.
-- Days are asked in rising order (the cursor only moves forward).
local function mailAt(r, day)
  local list = r.list
  while list[r.i + 1] and list[r.i + 1] <= day do r.i = r.i + 1 end
  local d = list[r.i]
  return d and day - d <= W.MAIL_DAYS and r.days[d] or 0
end

-- Every day from the first snapshot to today for db[store]: array { uday, value }, with breakdown also chars, more and
-- moreValue: chars holds the W.MAX_BREAKDOWN characters with the most that day, more and moreValue count and sum the
-- others (FAL-639).
local function full(db, store, char, now, realm, breakdown)
  local chars = W.Chars(db, char, store, realm)
  local first
  local sorted = {}
  for i, c in ipairs(chars) do
    local days = {}
    for d in pairs(db[store][c]) do days[#days + 1] = d end
    table.sort(days)
    sorted[i] = days
    if days[1] and (not first or days[1] < first) then first = days[1] end
  end
  if not first then return {} end
  local today = W.DayOf(now)
  local out, cursor, order = {}, {}, {}
  for i = 1, #chars do cursor[i] = 1 end
  local fold, per = breakdown and #chars > W.MAX_BREAKDOWN, nil
  local function richer(a, b) if per[a] ~= per[b] then return per[a] > per[b] end return a < b end
  for d = first, today do
    local total = 0
    per = breakdown and {} or nil
    for i, c in ipairs(chars) do
      local days = sorted[i]
      while days[cursor[i] + 1] and days[cursor[i] + 1] <= d do cursor[i] = cursor[i] + 1 end
      local v = db[store][c][days[cursor[i]]] or 0 -- before the first snapshot: the first value
      total = total + v
      if per then per[c] = v; order[i] = c end
    end
    local p = { uday = d, value = total, chars = per }
    if fold then
      table.sort(order, richer)
      p.more, p.moreValue = #order - W.MAX_BREAKDOWN, 0
      for i = W.MAX_BREAKDOWN + 1, #order do
        p.moreValue = p.moreValue + per[order[i]]
        per[order[i]] = nil
      end
    end
    out[#out + 1] = p
  end
  return out
end

-- Points from the day of startT on, with t and change (vs the day before, nil on the very first day).
local function cut(points, startT, now)
  if #points == 0 then return {} end
  local from = points[1].uday
  if startT then from = math.max(from, W.DayOf(startT)) end
  local today = W.DayOf(now)
  if from > today then from = today end
  local out = {}
  for i, p in ipairs(points) do
    if p.uday >= from then
      p.t = p.uday * 86400
      p.change = points[i - 1] and (p.value - points[i - 1].value) or nil
      out[#out + 1] = p
    end
  end
  return out
end

-- Gold per day from max(startT, first snapshot) to today:
-- { uday, t, value, change, chars = { [char] = copper }, more, moreValue } (see full). realm: as in W.Chars.
function W.Series(db, char, startT, now, realm)
  return cut(full(db, "gold", char, now, realm, true), startT, now)
end

-- What a comparison of the wallet with the records since the start of UTC day `day` needs, per character with a gold
-- snapshot (W.Chars order): { char, from, base, last }. A character with a snapshot from the day before `day` or
-- earlier is compared from the start of `day` (from = day) against that snapshot (base). A character first seen on
-- `day` or later has no such snapshot: unlike Series, which backfills its first value, this counts it from its first
-- snapshot (base) and the day after it (from = first day + 1), so its records and its wallet cover the same span and a
-- new character adds nothing to a gap. last = its newest snapshot up to today. realm: as in W.Chars.
function W.Span(db, char, day, now, realm)
  local out, today = {}, W.DayOf(now)
  for _, c in ipairs(W.Chars(db, char, "gold", realm)) do
    local bd, before, fd, first, ld, last
    for d, v in pairs(db.gold[c]) do
      if type(d) == "number" and type(v) == "number" and d <= today then
        if d < day and (not bd or d > bd) then bd, before = d, v end
        if not fd or d < fd then fd, first = d, v end
        if not ld or d > ld then ld, last = d, v end
      end
    end
    if ld then
      if bd then out[#out + 1] = { char = c, from = day, base = before, last = last }
      else out[#out + 1] = { char = c, from = fd + 1, base = first, last = last } end
    end
  end
  return out
end

-- Net worth per day: gold plus the value of holdings and open auctions (db.worth, see
-- Ledger/Inventory.lua). Days before the first value snapshot use that first value, like a new
-- alt. Points add gold, items and the mailbox gold (from the day it was first read: no jump into the past). realm: as in W.Chars.
function W.NetWorth(db, char, startT, now, realm)
  local g, it = full(db, "gold", char, now, realm), full(db, "worth", char, now, realm)
  local mails = mailReadings(db, char, realm)
  local byDay = {}
  for _, p in ipairs(it) do byDay[p.uday] = p.value end
  local firstItems = it[1] and it[1].value or 0
  local firstDay = it[1] and it[1].uday
  for _, p in ipairs(g) do
    local items = byDay[p.uday] or ((firstDay and p.uday < firstDay) and firstItems or 0)
    local mail = 0
    for _, r in ipairs(mails) do mail = mail + mailAt(r, p.uday) end
    p.gold, p.items, p.mail, p.value = p.value, items, mail, p.value + items + mail
  end
  return cut(g, startT, now)
end

local function perChar(db, char, now, realm)
  local realms = realm and A.Query.CharRealms(db)
  local names, seen, out = {}, {}, {}
  for _, store in ipairs({ "gold", "worth" }) do
    for c in pairs(db[store] or {}) do
      if not seen[c] and (not char or c == char) and not A.Query.IsIgnored(c)
          and not (realms and realms[c] and realms[c] ~= realm) then seen[c] = true; names[#names + 1] = c end
    end
  end
  for _, c in ipairs(names) do
    local nw = W.NetWorth(db, c, nil, now)
    local last = nw[#nw]
    if last then
      local newest, newestWorth = 0, nil
      for _, store in ipairs({ "gold", "worth" }) do
        for d in pairs(db[store] and db[store][c] or {}) do
          if d > newest then newest = d end
          if store == "worth" and (not newestWorth or d > newestWorth) then newestWorth = d end
        end
      end
      local parts = db.inv and db.inv[c] and db.inv[c].worth
      if not (parts and parts.t and newestWorth == math.floor(parts.t / 86400)) then parts = nil end
      out[#out + 1] = { char = c, value = last.value, gold = last.gold, items = last.items, mail = last.mail, t = newest * 86400, parts = parts }
    end
  end
  table.sort(out, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    return a.char < b.char
  end)
  return out
end

-- Latest net worth per character (ignored ones left out), biggest first, same numbers as the last
-- point of NetWorth(db, char): { { char, value, gold, items, mail, t, parts } } (mail: the gold waiting in the mailbox, part of
-- value), t = unix time of the newest
-- gold or holdings snapshot, parts = db.inv[char].worth (Inventory.RecordWorth) when it was taken with
-- the newest holdings value, else nil. char limits it to that character.
-- Built once per char and realm until the data version, W.version, db.nextId or the day moves (the title bar and the
-- Ledger page's Net worth panel ask on every refresh); the result is shared, callers treat it as read-only.
local memo = setmetatable({}, { __mode = "k" })
function W.PerChar(db, char, now, realm)
  now = now or time()
  local stamp = A.Data.version .. ":" .. W.version .. ":" .. tostring(db.nextId) .. ":" .. W.DayOf(now)
  local m = memo[db]
  if not m then m = {}; memo[db] = m end
  local key = (char or "") .. "\1" .. (realm or "")
  local e = m[key]
  if not (e and e.stamp == stamp) then e = { stamp = stamp, rows = perChar(db, char, now, realm) }; m[key] = e end
  return e.rows
end

-- High, low and first/last value of a series: { high, low, first, last, diff, pct }.
function W.Summary(series)
  if #series == 0 then return nil end
  local R = { high = series[1].value, low = series[1].value, first = series[1].value, last = series[#series].value }
  for _, p in ipairs(series) do
    R.high = math.max(R.high, p.value); R.low = math.min(R.low, p.value)
  end
  R.diff = R.last - R.first
  R.pct = R.first > 0 and R.diff / R.first * 100 or nil
  return R
end

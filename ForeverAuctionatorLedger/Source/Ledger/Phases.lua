-- Phases: your dated markers and a before/after price compare around a marker. Pure Lua; the UI lives in
-- Stats > Before & after (UI/PhasesPanel.lua) and the Market chart.
--   settings.phaseMarkers = { { id = "u1", t = <local midnight>, label = "...", short = "..." }, ... }
local A = FAL
local L = A.L
local P = {}
A.Phases = P

P.DAYS = 7          -- days compared on each side of a marker
P.MIN_DAYS = 3      -- days with a close needed on each side
P.MAX_ITEMS = 15    -- watched items compared (the first of the watchlist)

-- Local midnight of a calendar date. WoW has no os table; time(table) does the same there.
function P.Midnight(y, m, d)
  local f = (os and os.time) or time
  return f({ year = y, month = m, day = d, hour = 0, min = 0, sec = 0 })
end

-- "YYYY-MM-DD" (one-digit month and day allowed) -> the normalised day and its local midnight, or nil and a reason.
function P.ParseDay(text)
  local y, m, d = tostring(text or ""):match("^%s*(%d%d%d%d)-(%d%d?)-(%d%d?)%s*$")
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if not y or m < 1 or m > 12 or d < 1 or d > 31 then return nil, L["date must be YYYY-MM-DD"] end
  local day = string.format("%04d-%02d-%02d", y, m, d)
  local t = P.Midnight(y, m, d)
  if not t or date("%Y-%m-%d", t) ~= day then return nil, L["not a real date"] end
  return day, t
end

-- A marker as the player types it: a "YYYY-MM-DD" date and a name, in either order ("2026-12-05 Raid release" or
-- "Raid release 2026-12-05"). Returns the day, its local midnight and the name, or nil and what to fix.
function P.ParseEntry(text)
  text = tostring(text or "")
  local s, e = text:find("%f[%d]%d%d%d%d%-%d%d?%-%d%d?%f[%D]")
  if not s then return nil, L["No date found: write it as 2026-12-05"] end
  local token = text:sub(s, e)
  local day, t = P.ParseDay(token)
  if not day then return nil, L["%s is not a real date"]:format(token) end
  local label = (text:sub(1, s - 1) .. " " .. text:sub(e + 1)):gsub("%s+", " ")
  label = label:match("^[%s%-:,]*(.-)[%s%-:,]*$")
  if label == "" then return nil, L["Add a name for the date"] end
  return day, t, label
end

-- Short chart label of a marker.
function P.Short(m)
  if m.short then return m.short end
  local s = m.label or ""
  return #s > 22 and (s:sub(1, 21) .. "...") or s
end

-- Your markers, oldest first.
function P.Markers(settings)
  local out = {}
  for _, m in ipairs((settings or {}).phaseMarkers or {}) do
    if type(m) == "table" and m.t and m.id then out[#out + 1] = m end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  return out
end

-- Your markers plus the computed event markers (Ledger/WorldEvents.lua, A.WorldEvents: Darkmoon Faire weeks, the raid
-- unlock, its hotfixes), oldest first. An event marker on a day you already have a marker for is dropped, yours kept as
-- you made it. The raid marker migrated into your save (DB.LEGACY_MARKER, stored on the unlock's UTC day) stands for
-- the raid unlock event in every time zone: in this list a copy of it takes the event's local day and instant (at), so
-- it compares from the first full day after the unlock; your save keeps it as stored. Event markers cannot be removed.
function P.All(settings, now)
  local out = P.Markers(settings)
  local events = A.WorldEvents and A.WorldEvents.Markers(now) or {}
  local legacy, raid = A.DB.LEGACY_MARKER, nil
  for _, e in ipairs(events) do if e.id == "raid:unlock" then raid = e end end
  for i, m in ipairs(out) do
    if raid and m.label == legacy.label and date("%Y-%m-%d", m.t) == legacy.day then
      local c = {}
      for k, v in pairs(m) do c[k] = v end
      c.t, c.at, out[i], raid.replaced = raid.t, raid.at, c, true
      break
    end
  end
  local days = {}
  for _, m in ipairs(out) do days[date("%Y-%m-%d", m.t)] = true end
  for _, m in ipairs(events) do
    if not m.replaced and not days[date("%Y-%m-%d", m.t)] then out[#out + 1] = m end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  return out
end

-- Local calendar days from the day of time a to the day of time b: their local midnights apart, rounded so a 23 or 25
-- hour day (a summer time change) still counts as one. Market days (A.Market.DayOf) start at Auctionator's day 0, not
-- at your midnight, so they do not count your days.
local function daysApart(a, b)
  local U = A.Util
  return math.floor((U.DayStart(b) - U.DayStart(a)) / 86400 + 0.5)
end

-- The Market day that holds the local day of time t: the one its noon falls in, wherever Auctionator's day 0 puts the
-- day boundary (UTC, or an hour off your midnight in summer time).
function P.MarketDay(t, day0) return A.Market.DayOf(A.Util.DayStart(t) + 43200, day0) end

-- The local midnight the marker's after side starts on: the marker day, or the day after it when the marker carries an
-- instant (at) past its day's midnight, such as the raid unlock at 23:00 UTC (the afternoon or evening in the
-- Americas). That part day belongs to neither side.
function P.AfterStart(marker)
  if marker.at and marker.at > marker.t then return A.Util.DayStart(marker.t, 1) end
  return marker.t
end

-- Days of the marker's after side that have begun by now (P.AfterStart's day is the first), 0..P.DAYS; 0 for a marker
-- in the future.
function P.DaysIn(marker, now)
  return math.max(0, math.min(P.DAYS, daysApart(P.AfterStart(marker), now) + 1))
end

-- The marker a first look compares around, from P.All's list: the latest whose after side has P.MIN_DAYS days, else
-- the latest that has started, else the first.
function P.Default(ms, now)
  local ready, started
  for _, m in ipairs(ms) do
    if P.DaysIn(m, now) >= P.MIN_DAYS then ready = m end
    if m.t <= now then started = m end
  end
  return ready or started or ms[1]
end

-- The days a compare around marker covers: { beforeFrom, beforeTo, afterFrom, afterTo } (local midnights), days (of the
-- after side begun, P.DaysIn) and startsIn (days until the after side starts, 0 once it has begun).
function P.Window(marker, now)
  local U, from = A.Util, P.AfterStart(marker)
  return { beforeFrom = U.DayStart(marker.t, -P.DAYS), beforeTo = U.DayStart(marker.t, -1), afterFrom = from,
    afterTo = U.DayStart(from, P.DAYS - 1), days = P.DaysIn(marker, now),
    startsIn = math.max(0, daysApart(now, from)) }
end

-- Add a marker from "YYYY-MM-DD" and a label (short: its chart label, optional). Returns the marker, or nil and a
-- reason.
function P.Add(settings, dateStr, label, short)
  local day, t = P.ParseDay(dateStr)
  if not day then return nil, t end
  label = (label or ""):match("^%s*(.-)%s*$")
  if label == "" then return nil, L["a label is needed"] end
  local list = settings.phaseMarkers
  if type(list) ~= "table" then list = {}; settings.phaseMarkers = list end
  local n = 0
  for _, e in ipairs(list) do n = math.max(n, tonumber(tostring(e.id):match("^u(%d+)$")) or 0) end
  local mk = { id = "u" .. (n + 1), t = t, label = label, short = short }
  list[#list + 1] = mk
  return mk
end

-- Remove one of your markers by id. Returns true, or false and a reason.
function P.Remove(settings, id)
  local list = settings.phaseMarkers or {}
  for i, e in ipairs(list) do
    if e.id == id then
      table.remove(list, i)
      if #list == 0 then settings.phaseMarkers = nil end
      return true
    end
  end
  return false, L["no marker with that id"]
end

-- ## Before / after --------------------------------------------------------------------------

local function median(t)
  table.sort(t)
  local n = #t
  if n == 0 then return nil end
  return n % 2 == 1 and t[(n + 1) / 2] or (t[n / 2] + t[n / 2 + 1]) / 2
end

local function pct(before, after)
  if before and after and before > 0 then return (after - before) / before * 100 end
  return nil
end

-- Median close and volume in the `days` days before the marker day versus afterDay (default: the marker day) and the
-- days after it. byDay = candles[key] ({[day] = {c, n, a}}); markerDay, afterDay = Market day numbers.
-- Volume per day is the listed quantity (a) only: the scan count (n) measures how often it was scanned, not what was
-- listed. A side's volume is the median of its days with an a, and nil with fewer than MIN_DAYS such days, so
-- volumePct is nil unless both sides have it.
-- Returns { ok, reason, before = {days, close, volume}, after = {...}, closePct, volumePct }.
-- weeks (optional) = weeks[key]: a day with no daily candle falls back to its week's bucket, counted
-- once per week (its close; volume only from the week's a).
function P.CompareDays(byDay, markerDay, days, weeks, afterDay)
  days = days or P.DAYS
  local function side(from, to)
    local closes, vols, seen = {}, {}, {}
    for d = from, to do
      local c = byDay and byDay[d]
      if not (c and c.c) and weeks then
        local ws = math.floor(d / 7) * 7
        if not seen[ws] and weeks[ws] and weeks[ws].c then seen[ws] = true; c = weeks[ws] end
      end
      if c and c.c then
        closes[#closes + 1] = c.c
        if c.a then vols[#vols + 1] = c.a end
      end
    end
    return { days = #closes, close = median(closes), volume = #vols >= P.MIN_DAYS and median(vols) or nil }
  end
  afterDay = afterDay or markerDay
  local R = { before = side(markerDay - days, markerDay - 1), after = side(afterDay, afterDay + days - 1) }
  if R.before.days < P.MIN_DAYS or R.after.days < P.MIN_DAYS then
    R.ok, R.reason = false, L["not enough data"]
    return R
  end
  R.ok = true
  R.closePct = pct(R.before.close, R.after.close)
  R.volumePct = pct(R.before.volume, R.after.volume)
  return R
end

-- Compare(key, marker, days, db, day0): the item's recorded home candles around the marker, from its Market day (the
-- after side from P.AfterStart's). When they have too few days, Auctionator's daily history of the item instead (each
-- day's lowest price as the close, its listed quantity as the volume; R.source = "auctionator"), one source for both
-- sides so the two measures never mix; when that is thin too, the candles' result.
function P.Compare(key, marker, days, db, day0)
  db, key = db or A.DB.Get(), tostring(key)
  local markerDay, afterDay = P.MarketDay(marker.t, day0), P.MarketDay(P.AfterStart(marker), day0)
  local R = P.CompareDays((db.candles or {})[key], markerDay, days, (db.weeks or {})[key], afterDay)
  if R.ok then return R end
  local byDay = {}
  for _, h in ipairs(A.History.History(key, markerDay - (days or P.DAYS))) do byDay[h.day] = { c = h.low, a = h.available } end
  local H = P.CompareDays(byDay, markerDay, days, nil, afterDay)
  if not H.ok then return R end
  H.source = "auctionator"
  return H
end

-- The compare rows around marker for the watched items: the first P.MAX_ITEMS items of the Market watchlist (your
-- pinned items, else your best sellers), the biggest price move first and the ones without enough data last.
-- Returns rows ({ itemName, itemID, R = P.Compare }) and the source: { pinned (the list is yours), total (items in it) }.
function P.Rows(db, settings, now, marker)
  local M = A.Market
  local list, default = M.Watchlist(settings, db, now)
  local rows, total = {}, 0
  for _, key in ipairs(list) do
    local d = M.ParseKey(key)
    if d.kind == "item" then
      total = total + 1
      if #rows < P.MAX_ITEMS then
        rows[#rows + 1] = { itemName = M.NameOf(d.itemID) or L["Item %s"]:format(d.itemID), itemID = d.itemID,
          R = P.Compare(key, marker, P.DAYS, db) }
      end
    end
  end
  local function move(r) return r.R.ok and r.R.closePct and math.abs(r.R.closePct) or -1 end
  table.sort(rows, function(a, b)
    local ma, mb = move(a), move(b)
    if ma ~= mb then return ma > mb end
    return a.itemID < b.itemID
  end)
  return rows, { pinned = not default, total = total }
end

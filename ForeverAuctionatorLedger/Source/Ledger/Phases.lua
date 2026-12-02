-- Phases: dated markers (the 9 Dec raid unlock, your own), a before/after price compare around a
-- marker, and the raid-prep list (target, owned across alts, gap, cost, Auctionator shopping list).
-- Pure Lua; the UI lives in Stats > Phases and the Market chart.
--   settings.phaseMarkers = { { id = "u1", t = <local midnight>, label = "..." }, ... }  (yours)
--   settings.raidTargets  = { [itemID] = quantity }                                       (your targets)
local A = AHLedger
local P = {}
A.Phases = P

P.DAYS = 7          -- days compared on each side of a marker
P.MIN_DAYS = 3      -- days with a close needed on each side
P.LIST_NAME = "Ledger Raid prep"

-- Local midnight of a calendar date. WoW has no os table; time(table) does the same there.
local function midnight(y, m, d)
  local f = (os and os.time) or time
  return f({ year = y, month = m, day = d, hour = 0, min = 0, sec = 0 })
end

-- Built-in markers (a function: the time zone is read when asked).
function P.Builtin()
  return { { id = "raids-2026-12-09", t = midnight(2026, 12, 9), builtin = true,
    label = "Raids open (Onyxia, Hyjal, Barrow Deeps)", short = "Raids open" } }
end

-- Short chart label of a marker.
function P.Short(m)
  if m.short then return m.short end
  local s = m.label or ""
  return #s > 22 and (s:sub(1, 21) .. "...") or s
end

-- Built-in plus your markers, oldest first.
function P.Markers(settings)
  local out = P.Builtin()
  for _, m in ipairs((settings or {}).phaseMarkers or {}) do
    if type(m) == "table" and m.t and m.id then out[#out + 1] = m end
  end
  table.sort(out, function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
  return out
end

-- Add a marker from "YYYY-MM-DD" and a label. Returns the marker, or nil and a reason.
function P.Add(settings, dateStr, label)
  local y, m, d = tostring(dateStr or ""):match("^(%d%d%d%d)-(%d%d?)-(%d%d?)$")
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if not y or m < 1 or m > 12 or d < 1 or d > 31 then return nil, "date must be YYYY-MM-DD" end
  label = (label or ""):match("^%s*(.-)%s*$")
  if label == "" then return nil, "a label is needed" end
  local t = midnight(y, m, d)
  if not t or date("%Y-%m-%d", t) ~= string.format("%04d-%02d-%02d", y, m, d) then return nil, "not a real date" end
  local list = settings.phaseMarkers
  if type(list) ~= "table" then list = {}; settings.phaseMarkers = list end
  local n = 0
  for _, e in ipairs(list) do n = math.max(n, tonumber(tostring(e.id):match("^u(%d+)$")) or 0) end
  local mk = { id = "u" .. (n + 1), t = t, label = label }
  list[#list + 1] = mk
  return mk
end

-- Remove one of your markers by id. Returns true, or false and a reason.
function P.Remove(settings, id)
  for _, b in ipairs(P.Builtin()) do
    if b.id == id then return false, "built-in markers cannot be removed" end
  end
  local list = settings.phaseMarkers or {}
  for i, e in ipairs(list) do
    if e.id == id then
      table.remove(list, i)
      if #list == 0 then settings.phaseMarkers = nil end
      return true
    end
  end
  return false, "no marker with that id"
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

-- Median close and volume in the `days` days before the marker day versus the marker day and the
-- days after it. byDay = candles[key] ({[day] = {c, n, a}}); markerDay = Market day number.
-- Volume per day is the listed quantity (a), else the sample count (n).
-- Returns { ok, reason, before = {days, close, volume}, after = {...}, closePct, volumePct }.
-- weeks (optional) = weeks[key]: a day with no daily candle falls back to its week's bucket, counted
-- once per week (its close; volume only from the week's a).
function P.CompareDays(byDay, markerDay, days, weeks)
  days = days or P.DAYS
  local function side(from, to)
    local closes, vols, seen = {}, {}, {}
    for d = from, to do
      local c = byDay and byDay[d]
      local weekly
      if not (c and c.c) and weeks then
        local ws = math.floor(d / 7) * 7
        if not seen[ws] and weeks[ws] and weeks[ws].c then seen[ws] = true; c, weekly = weeks[ws], true end
      end
      if c and c.c then
        closes[#closes + 1] = c.c
        local v = weekly and c.a or (not weekly and (c.a or c.n)) or nil
        if v then vols[#vols + 1] = v end
      end
    end
    return { days = #closes, close = median(closes), volume = median(vols) }
  end
  local R = { before = side(markerDay - days, markerDay - 1), after = side(markerDay, markerDay + days - 1) }
  if R.before.days < P.MIN_DAYS or R.after.days < P.MIN_DAYS then
    R.ok, R.reason = false, "not enough data"
    return R
  end
  R.ok = true
  R.closePct = pct(R.before.close, R.after.close)
  R.volumePct = pct(R.before.volume, R.after.volume)
  return R
end

-- Compare(key, marker, days, db, day0): the item's recorded home candles around the marker.
function P.Compare(key, marker, days, db, day0)
  db = db or A.DB.Get()
  return P.CompareDays((db.candles or {})[tostring(key)], A.Market.DayOf(marker.t, day0), days,
    (db.weeks or {})[tostring(key)])
end

-- ## Raid prep -------------------------------------------------------------------------------

-- Verified item ids (docs/research-next.md) with a default target quantity each.
P.RAID_PREP = {
  { id = 13457, name = "Greater Fire Protection Potion", target = 20 },
  { id = 6049, name = "Fire Protection Potion", target = 10 },
  { id = 13510, name = "Flask of the Titans", target = 2 },
  { id = 13511, name = "Flask of Distilled Wisdom", target = 2 },
  { id = 13512, name = "Flask of Supreme Power", target = 2 },
  { id = 13452, name = "Elixir of the Mongoose", target = 10 },
  { id = 13454, name = "Greater Arcane Elixir", target = 10 },
  { id = 9264, name = "Elixir of Shadow Power", target = 10 },
  { id = 13442, name = "Mighty Rage Potion", target = 10 },
  { id = 13446, name = "Major Healing Potion", target = 20 },
  { id = 13444, name = "Major Mana Potion", target = 20 },
  { id = 13468, name = "Black Lotus", target = 2 },
  { id = 7068, name = "Elemental Fire", target = 10 },
  { id = 13463, name = "Dreamfoil", target = 20 },
  { id = 4402, name = "Small Flame Sac", target = 10 },
}

function P.RaidIDs()
  local out = {}
  for i, e in ipairs(P.RAID_PREP) do out[i] = e.id end
  return out
end

-- Target quantity for an item: your setting, else the default.
function P.Target(settings, id)
  local t = ((settings or {}).raidTargets or {})[id]
  if type(t) == "number" and t >= 0 then return math.floor(t) end
  for _, e in ipairs(P.RAID_PREP) do if e.id == id then return e.target end end
  return 0
end

-- Set a target (qty nil resets to the default). Returns true, or false and a reason.
function P.SetTarget(settings, id, qty)
  local known = false
  for _, e in ipairs(P.RAID_PREP) do if e.id == id then known = true end end
  if not known then return false, "not a raid prep item" end
  if qty == nil then
    if settings.raidTargets then
      settings.raidTargets[id] = nil
      if next(settings.raidTargets) == nil then settings.raidTargets = nil end
    end
    return true
  end
  if type(qty) ~= "number" or qty < 0 or qty ~= math.floor(qty) then return false, "quantity must be a whole number" end
  settings.raidTargets = settings.raidTargets or {}
  settings.raidTargets[id] = qty
  return true
end

-- Rows { id, name, target, owned, gap, price, cost } and totals { cost, unpriced, gapUnits }.
-- owned counts every character's bags, bank, mail and open auctions (ignored characters left out).
-- priceOf(id) = home market price in copper or nil; nameOf(id) optional.
function P.RaidPrep(db, settings, now, priceOf, nameOf)
  local rows, T = {}, { cost = 0, unpriced = 0, gapUnits = 0 }
  for _, e in ipairs(P.RAID_PREP) do
    local target = P.Target(settings, e.id)
    local o = A.Inventory.Owned(db, e.id, now, nil)
    local owned = o and o.total or 0
    local gap = math.max(0, target - owned)
    local price = priceOf and priceOf(e.id) or nil
    if price and price <= 0 then price = nil end
    local cost = (gap > 0 and price) and gap * price or 0
    if gap > 0 then
      T.gapUnits = T.gapUnits + gap
      if price then T.cost = T.cost + cost else T.unpriced = T.unpriced + 1 end
    end
    rows[#rows + 1] = { id = e.id, name = (nameOf and nameOf(e.id)) or e.name, target = target, owned = owned,
      gap = gap, price = price, cost = cost }
  end
  return rows, T
end

-- Auctionator shopping specs for the rows with a gap: exact name, quantity = gap.
function P.ShoppingSpecs(rows)
  local specs = {}
  for _, r in ipairs(rows) do
    if r.gap > 0 and r.name then
      specs[#specs + 1] = { searchString = r.name, isExact = true, quantity = r.gap }
    end
  end
  return specs
end

-- Raid prep items get their own watch group (created on first use). An empty watchlist starts from the
-- default list. Returns how many items were added to the group.
P.WATCH_GROUP = "Raid prep"
function P.Watch(settings, db, now)
  local M, W = A.Market, A.Watch
  if #W.All(settings) == 0 then
    for _, k in ipairs(M.DefaultWatchlist(db, now, 10)) do W.Add(settings, k) end
  end
  local group = W.Find(settings, P.WATCH_GROUP) or W.Create(settings, P.WATCH_GROUP)
  local added = 0
  for _, id in ipairs(P.RaidIDs()) do
    if W.GroupOf(settings, tostring(id)) ~= group then
      W.Add(settings, tostring(id), group)
      added = added + 1
    end
  end
  return added
end

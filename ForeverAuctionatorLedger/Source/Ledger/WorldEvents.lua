-- Events: the Darkmoon Faire, the raid unlock and (on a Hardcore character) the Hardcore launch as dated windows and
-- chart markers. Pure Lua; data in Data/WorldEvents.lua. The Faire follows a rule (setup the first Friday, open the
-- Monday after through Sunday, Elwynn Forest in odd months, Mulgore in even), from the realms' launch on; a calendar
-- list (opts.calendar, from the in-game calendar) replaces the rule's window for the same month. Markers are computed,
-- never stored in settings.
--   window = { kind = "faire"|"raid"|"hardcore", id, label, short, where, setup, open, close }  (local midnights; close exclusive)
local A = FAL
local E = {}
A.WorldEvents = E

local DAY = 86400
E.BEFORE = 90 * DAY   -- Windows reaches this far back (Markers reach back to the launch) ...
E.AHEAD = 45 * DAY    -- ... and this far ahead

local function mid(y, m, d) return A.Phases.Midnight(y, m, d) end

local function faireLabel(where) return "Darkmoon Faire" .. (where and (" (" .. where .. ")") or "") end

-- The rule's Faire of a month: setup the first Friday, open the Monday after, close the Monday after its Sunday.
function E.FaireWindow(year, month)
  local first = date("*t", mid(year, month, 1))
  local fri = 1 + (6 - first.wday) % 7 -- wday: Sunday = 1, Friday = 6
  local where = (month % 2 == 1) and A.WorldEventData.FAIRE.WHERE.odd or A.WorldEventData.FAIRE.WHERE.even
  return { kind = "faire", id = string.format("faire:%04d-%02d", year, month), label = faireLabel(where),
    short = "Darkmoon", where = where, setup = mid(year, month, fri), open = mid(year, month, fri + 3),
    close = mid(year, month, fri + 10) }
end

-- "YYYY-MM-DD HH:MM" in UTC -> that instant. Pure arithmetic (days from the civil date), so no time zone or
-- summer time can shift it.
local function utcInstant(text)
  local y, m, d, h, mi = tostring(text or ""):match("^(%d+)-(%d+)-(%d+) (%d+):(%d+)$")
  if not y then return nil end
  y, m, d = tonumber(y), tonumber(m), tonumber(d)
  if m <= 2 then y = y - 1 end
  local era = math.floor(y / 400)
  local yoe = y - era * 400
  local doy = math.floor((153 * (m > 2 and m - 3 or m + 9) + 2) / 5) + d - 1
  local days = era * 146097 + yoe * 365 + math.floor(yoe / 4) - math.floor(yoe / 100) + doy - 719468
  return days * 86400 + tonumber(h) * 3600 + tonumber(mi) * 60
end

-- A dated event (RAID.UNLOCK, HARDCORE.LAUNCH): open on the local day its instant falls on (9 Dec in the Americas,
-- 10 Dec in Europe for the raids), closed the local midnight after.
local function dayWindow(kind, id, u)
  local at = utcInstant(u.utc)
  if not at then return nil end
  local l = date("*t", at)
  local t = mid(l.year, l.month, l.day)
  return { kind = kind, id = id, label = u.label, short = u.short, at = at, open = t, close = mid(l.year, l.month, l.day + 1) }
end

-- Hardcore is a world apart (FAL-649): its launch shows on a Hardcore character only.
local function onHardcore() return A.Util.Ruleset() == "Hardcore" end

-- Local midnight of the realms' launch day; no Faire ran before it.
function E.Launch()
  local _, t = A.Phases.ParseDay(A.WorldEventData.LAUNCH)
  return t
end

local function monthKey(t) return date("%Y-%m", t) end

-- Every window touching [now - 90 days (opts.from instead, if given), now + 45 days], sorted by open; a Faire opening
-- before the launch is left out. opts.calendar = { { kind, open, close, where, setup }, ... } replaces the rule's
-- window of the same kind and month.
function E.Windows(now, opts)
  local lo, hi = (opts or {}).from or now - E.BEFORE, now + E.AHEAD
  local launch = E.Launch() or lo
  local cal = (opts or {}).calendar or {}
  local out = {}
  local a, b = date("*t", lo), date("*t", hi)
  local y, m = a.year, a.month
  while y < b.year or (y == b.year and m <= b.month) do
    local w = E.FaireWindow(y, m)
    for _, c in ipairs(cal) do
      if c.kind == "faire" and c.open and c.close and monthKey(c.open) == monthKey(w.open) then
        w.open, w.close = c.open, c.close
        w.setup = c.setup or (w.setup < c.open and w.setup or c.open)
        if c.where then w.where, w.label = c.where, faireLabel(c.where) end
        break
      end
    end
    if w.close > lo and w.setup <= hi and w.open >= launch then out[#out + 1] = w end
    m = m + 1
    if m > 12 then y, m = y + 1, 1 end
  end
  local dated = { dayWindow("raid", "raid:unlock", A.WorldEventData.RAID.UNLOCK) }
  if onHardcore() then dated[#dated + 1] = dayWindow("hardcore", "hardcore:launch", A.WorldEventData.HARDCORE.LAUNCH) end
  for _, r in ipairs(dated) do
    if r.open >= lo and r.open <= hi then out[#out + 1] = r end
  end
  table.sort(out, function(p, q) if p.open ~= q.open then return p.open < q.open end return p.id < q.id end)
  return out
end

-- "ahead" (not started), "setup" (Faire only: the days before it opens), "open", "closed". The raid unlock is open
-- on its day.
function E.State(w, now)
  if now < (w.setup or w.open) then return "ahead" end
  if now < w.open then return "setup" end
  if now < w.close then return "open" end
  return "closed"
end

-- The open window, else the next one ahead (one in setup counts as ahead); nil when none is in range.
function E.Next(now)
  local ws = E.Windows(now)
  for _, w in ipairs(ws) do if E.State(w, now) == "open" then return w end end
  for _, w in ipairs(ws) do if w.open > now then return w end end
  return nil
end

-- One computed marker per window from the launch to 45 days ahead, plus one per raid hotfix (RAID.HOTFIXES, on its
-- day's local midnight) up to 45 days ahead, shaped like a Phases marker plus event = true, sorted by time. A dated
-- event's (the raid unlock, the Hardcore launch) carries its instant as at (Phases.AfterStart leaves the part day out
-- of a compare).
function E.Markers(now)
  local out = {}
  for _, w in ipairs(E.Windows(now, { from = E.Launch() })) do
    out[#out + 1] = { id = w.id, t = w.open, at = w.at, label = w.label, short = w.short, event = true }
  end
  for _, h in ipairs(A.WorldEventData.RAID.HOTFIXES) do
    local day, t = A.Phases.ParseDay(h.day)
    if day and t <= now + E.AHEAD then
      out[#out + 1] = { id = "hotfix:" .. day, t = t, label = h.label, short = h.short, event = true }
    end
  end
  table.sort(out, function(p, q) if p.t ~= q.t then return p.t < q.t end return p.id < q.id end)
  return out
end

-- The Faire's turn-ins a character of that level can do (nil level = all), in table order.
function E.TurnIns(level)
  local out = {}
  for _, row in ipairs(A.WorldEventData.FAIRE.TURNINS) do
    if not level or row.level <= level then out[#out + 1] = row end
  end
  return out
end

function E.RaidItems() return A.WorldEventData.RAID.ITEMS end

-- The watch groups a game event brings (FAL-664): the Market page lists them under Game events, never saved in the
-- account's watch groups. Hardcore levelling (HARDCORE.WATCH) on a Hardcore character that can use the AH only: none on
-- another ruleset or on a Self-Found character. { { id, name, note, items = { item key, ... } } }, a new table each call.
E.HARDCORE_GROUP = "event:hardcore"
function E.WatchGroups()
  if not onHardcore() or A.Util.SelfFound() then return {} end
  local w = A.WorldEventData.HARDCORE.WATCH
  local items = {}
  for i, id in ipairs(w.items) do items[i] = tostring(id) end
  return { { id = E.HARDCORE_GROUP, name = w.name, note = w.note, items = items } }
end

-- The event watch group of that id, or nil (also when this character does not get it).
function E.WatchGroup(id)
  for _, g in ipairs(E.WatchGroups()) do if g.id == id then return g end end
end

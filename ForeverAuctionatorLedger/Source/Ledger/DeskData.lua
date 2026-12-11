-- Numbers for the Ledger page (UI/LedgerPage.lua), kept pure so they can be tested offline: the Today / Week / range
-- tiles with the change against the previous period, the "Where gold came from" panel, the gold the profit curve
-- counts, the Recent activity feed, the session start and the chart verdict.
-- The page counts all gold: the AH net (Query.Totals) plus the other gold (Ledger/Other.lua: quests, loot, vendors,
-- repairs, ...). Transfers between your own characters are left out unless settings.includeTransfers is on. The realm
-- in extra (UI.Extra: the current ruleset) scopes everything; item, tag and AH filters narrow the AH records only,
-- as in Stats > Money.
local A = AHLedger
local Q, U = A.Query, A.Util
local D = {}
A.DeskData = D

-- Other records (live and archived) in the range for char (nil = every character not ignored) on extra's realm,
-- oldest first. withTransfers: keep transfers even while settings.includeTransfers is off.
local function otherRecords(db, range, char, now, extra, withTransfers)
  local list = Q.Filter(A.Archive.OtherList(db), range, char, now, Q.RealmScope(extra))
  if withTransfers or A.Other.IncludeTransfers(db) then return list end
  local own, out = A.Other.OwnSet(db), {}
  for _, r in ipairs(list) do
    if A.Other.Kind(r, own) ~= "transfer" then out[#out + 1] = r end
  end
  return out
end

local function sum(list)
  local n = 0
  for _, r in ipairs(list) do n = n + (r.amount or 0) end
  return n
end

-- The other gold the page counts, all time, for char on extra's realm: the records the profit curve adds to the AH.
function D.OtherCounted(db, char, now, extra)
  return otherRecords(db, "all", char, now, extra)
end

-- All-gold net of a range (key or { start, stop }): the AH net plus the other gold.
function D.Net(db, range, char, now, extra)
  return Q.Totals(db, range, char, now, extra).net + sum(otherRecords(db, range, char, now, extra))
end

local PCT_MIN_PREV = 10000 -- copper: the smallest previous net a % is shown against

-- { net, prev (nil for "all"), diff, pct } of the all-gold net against the period before. pct is nil unless prev is
-- at least 1 gold and has the sign of net (a % across zero or against pocket change says nothing).
local function change(db, range, char, now, extra)
  local prev
  if range == "today" then
    -- the same stretch of the day before (from its local midnight, as long as today has run so far), not the
    -- stretch right before midnight; days are calendar days, so a clock change day is 23 or 25 hours
    local start, prevStart = Q.RangeStart("today", now), U.DayStart(now, -1)
    prev = { start = prevStart, stop = math.min(start, prevStart + (now - start)) }
  else
    prev = Q.PrevRange(range, now)
  end
  local R = { net = D.Net(db, range, char, now, extra) }
  if prev then
    R.prev = D.Net(db, prev, char, now, extra)
    R.diff = R.net - R.prev
    -- a % means something against a real base of the same kind: a previous net under 1 gold, or of the other sign
    -- (a loss turned into a gain), gives -6926% and the like
    if math.abs(R.prev) >= PCT_MIN_PREV and R.prev * R.net >= 0 then
      R.pct = R.diff / math.abs(R.prev) * 100
    end
  end
  return R
end

-- { today, week, range } each { net, prev (nil when unbounded), diff, pct }. Week = last 7 days.
function D.Tiles(db, range, char, now, extra)
  return { today = change(db, "today", char, now, extra), week = change(db, "7d", char, now, extra),
    range = change(db, range, char, now, extra) }
end

-- "Where gold came from" for a range key: { rows, total, held, unexplained, since }.
--   rows: StatsMore.GoldFlow rows (key, label, color, inn, out, net, count): the AH always, first; then every source
--     that moved gold, the most gold (in plus out) first. The transfer row has excluded = true and comes last while
--     transfers are left out of the total.
--   total: GoldFlow's total (in, out, net, count).
--   held: how much the gold your characters on extra's realm hold changed since `since`, the start of the UTC day the
--     range starts in (wallet snapshots are per UTC day, Ledger/Wallet.lua), up to now; unexplained: the part of held
--     no record covers (held minus the AH net and every other record, transfers included, since then, on that realm).
--     Both nil for "all", without a snapshot from the day before, or while extra narrows the records within the realm.
function D.Sources(db, range, char, now, extra)
  local F = A.StatsMore.GoldFlow(db, range, char, now, extra)
  local with = A.Other.IncludeTransfers(db)
  local rows = {}
  for _, r in ipairs(F.rows) do
    if r.key == "ah" or r.inn ~= 0 or r.out ~= 0 then
      r.excluded = r.key == "transfer" and not with or nil
      rows[#rows + 1] = r
    end
  end
  table.sort(rows, function(a, b)
    if (a.key == "ah") ~= (b.key == "ah") then return a.key == "ah" end
    if (a.excluded or false) ~= (b.excluded or false) then return not a.excluded end
    local va, vb = a.inn + a.out, b.inn + b.out
    if va ~= vb then return va > vb end
    return a.label < b.label
  end)
  local S = { rows = rows, total = F.total }
  local start = Q.RangeStart(range, now)
  if start and not Q.Narrowed(extra) then
    local realm = extra and extra.realm
    local day = A.Wallet.DayOf(start)
    local series = A.Wallet.Series(db, char, (day - 1) * 86400, now, realm)
    local first, last = series[1], series[#series]
    if first and first.uday == day - 1 then
      local since = day * 86400
      S.since, S.held = since, last.value - first.value
      S.unexplained = S.held - Q.Totals(db, { start = since }, char, now, Q.RealmScope(extra)).net
        - sum(otherRecords(db, { start = since }, char, now, extra, true))
    end
  end
  return S
end

-- The Recent activity feed: the newest n events of the AH (Query.Activity) and of the other gold on extra's realm
-- (Other.Rows, repairs folded), newest first, ties by id. Other rows have other = true and no item.
function D.Recent(db, char, now, extra, n)
  local ah, oth = Q.Activity(db, "all", char, now, extra, n), A.Other.Rows(db, "all", char, now, nil, n, extra)
  local out, i, j = {}, 1, 1
  while #out < n and (ah[i] or oth[j]) do
    local a, o = ah[i], oth[j]
    local ot, at = o and (o.t or 0), a and (a.t or 0)
    if o and (not a or ot > at or (ot == at and (o.id or 0) > (a.id or 0))) then
      o.other = true
      out[#out + 1] = o; j = j + 1
    else
      out[#out + 1] = a; i = i + 1
    end
  end
  return out
end

-- Marks a new session at login (db.sessionStart, the "session" range). A /reload (isReload with a session known)
-- keeps it.
function D.StartSession(db, now, isReload)
  if isReload and db.sessionStart then return end
  db.sessionStart = now
end

-- Line colour for the profit curve: green when the period ended up (or flat), red when down.
function D.Verdict(cum) return (cum or 0) >= 0 and "green" or "red" end

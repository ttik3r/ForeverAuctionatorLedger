-- Numbers for the Ledger page (UI/LedgerPage.lua), kept pure so they can be tested offline: the Today / Week / range
-- tiles with the change against the previous period, the "Where gold came from" panel, the gold the profit curve
-- counts, the Recent activity feed, the session start and the chart verdict.
-- The page counts all gold: the AH net (Query.Totals) plus the other gold (Ledger/Other.lua: quests, loot, vendors,
-- repairs, ...). Transfers between your own characters are left out unless settings.includeTransfers is on. The realm
-- in extra (UI.Extra: the current ruleset) scopes everything; item, tag and AH filters narrow the AH records only,
-- as in Stats > Gold flow.
local A = FAL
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

-- A sale's money is taken from the mail up to 30 days after the mail, and the sale is booked at most a day before the
-- mail: how far before a window a sale may be booked and still have its money taken inside it.
local SALE_LOOKBACK = 34 * 86400

-- The wallet change of the characters in spans (Wallet.Span) against what the records say, each character over its own
-- span: held, the records' net, and the sale money still in the mail. A record counts for a character from the start of
-- its span; a character with no snapshot has no span and no records counted. A sale counts when its money was taken
-- (takenT); one with no take time at its mail time (mailT, the time the mail was first seen, set on sales moved to their posting), else at its sale time (t), since an old sale's money came with its mail; one still in the mail (inMail, no takenT)
-- not at all, its money is not in the wallet yet.
local function reconcile(db, spans, char, now, extra)
  local from, minFrom, held = {}, nil, 0
  for _, s in ipairs(spans) do
    from[s.char] = s.from * 86400
    minFrom = math.min(minFrom or from[s.char], from[s.char])
    held = held + s.last - s.base
  end
  local scope = Q.RealmScope(extra)
  local view = A.Archive.View(db, minFrom - SALE_LOOKBACK)
  local per, inMail = {}, 0
  local function of(r)
    local f = from[r.char]
    if not f then return nil end
    local g = per[r.char]
    if not g then g = { sold = {}, posted = {}, failed = {}, bought = {}, other = 0 }; per[r.char] = g end
    return g, f
  end
  for _, r in ipairs(Q.Filter(view.sales, { start = minFrom - SALE_LOOKBACK }, char, now, scope)) do
    local g, f = of(r)
    if g then
      local t = r.takenT or r.mailT or r.t or 0
      if r.inMail and not r.takenT then
        if t >= f then inMail = inMail + (r.gross or 0) - (r.cut or 0) + (r.depositBack or 0) end
      elseif t >= f then
        g.sold[#g.sold + 1] = r
      end
    end
  end
  local from0 = { start = minFrom }
  local lists = { { Q.PostingList(view, minFrom), "posted" }, { view.failures, "failed" }, { view.purchases, "bought" } }
  for _, l in ipairs(lists) do
    for _, r in ipairs(Q.Filter(l[1], from0, char, now, scope)) do
      local g, f = of(r)
      if g and (r.t or 0) >= f then g[l[2]][#g[l[2]] + 1] = r end
    end
  end
  for _, r in ipairs(otherRecords(db, from0, char, now, extra, true)) do
    local g, f = of(r)
    if g and (r.t or 0) >= f then g.other = g.other + (r.amount or 0) end
  end
  local recorded = 0
  for _, g in pairs(per) do
    recorded = recorded + Q.TotalsOf(g.sold, g.posted, g.failed, g.bought).net + g.other
  end
  return held, held - recorded, inMail
end

-- "Where gold came from" for a range key: { rows, total, held, unexplained, inMail, since }.
--   rows: StatsMore.GoldFlow rows (key, label, color, inn, out, net, count): the AH always, first; then every source
--     that moved gold, the most gold (in plus out) first. The transfer row has excluded = true and comes last while
--     transfers are left out of the total.
--   total: GoldFlow's total (in, out, net, count).
--   held: how much the gold your characters on extra's realm hold changed since `since`, the start of the UTC day the
--     range starts in (wallet snapshots are per UTC day, Ledger/Wallet.lua), up to now. The rows start at the range's
--     own start, which falls inside that day, so `since` is the footer's window to show. A character first seen after
--     `since` counts from the day after its first snapshot (Wallet.Span).
--     unexplained: the part of held no record covers (held minus the AH net and every other record, transfers
--     included, over the same span of each character, on that realm). A sale counts at the time its money was taken
--     from the mail when that was stored; inMail: the money of sales in the window still in the mailbox, which the
--     wallet does not hold yet and unexplained leaves out.
--     All nil for "all", without a snapshot from the day before, or while extra narrows the records within the realm.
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
    local day = A.Wallet.DayOf(start)
    local spans, anchored = A.Wallet.Span(db, char, day, now, extra and extra.realm), false
    for _, s in ipairs(spans) do anchored = anchored or s.from == day end
    if anchored then
      S.since = day * 86400
      S.held, S.unexplained, S.inMail = reconcile(db, spans, char, now, extra)
      if S.inMail == 0 then S.inMail = nil end
    end
  end
  return S
end

-- The Recent activity feed: the newest n events of the AH (Query.Activity) and of the other gold on extra's realm
-- (Other.Recent, runs folded), newest first, ties by id. Other rows have other = true and no item.
function D.Recent(db, char, now, extra, n)
  local ah, oth = Q.Activity(db, "all", char, now, extra, n), A.Other.Recent(db, char, now, n, extra)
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

-- ## Home page layouts (FAL-402): Simple and Detailed, one pick per mode --------------------------------------------
-- settings.homeLedger / homeGob: "simple" | "detailed" (nil: Simple in Ledger mode, Detailed in Goblinomics);
-- settings.homeSame: one pick for both modes.
function D.Layout(settings, pro)
  local v = pro and settings.homeGob or not pro and settings.homeLedger
  if v == "simple" or v == "detailed" then return v end
  return pro and "detailed" or "simple"
end
function D.SetLayout(settings, pro, v)
  if settings.homeSame then settings.homeLedger, settings.homeGob = v, v
  elseif pro then settings.homeGob = v
  else settings.homeLedger = v end
end
-- Turning Same on gives the other mode the current mode's pick.
function D.SetSame(settings, on, pro)
  settings.homeSame = on and true or nil
  if on then
    local v = D.Layout(settings, pro)
    settings.homeLedger, settings.homeGob = v, v
  end
end

local GOLD = 10000
local function byNet(a, b)
  local x, y = math.abs(a.net), math.abs(b.net)
  if x ~= y then return x > y end
  return a.label < b.label
end

-- The profit chart's buckets: Market.NetSeries points (an hour each for a range of a day or less, Market.CurveStep,
-- else a day) with parts = { [key] = net }: "ah" and "rest" (everything else), or with bySource the AH and every
-- Other kind. Returns { step, buckets, keys (the parts that moved, the AH first, then by size), best, worst (bucket
-- indexes: the biggest gain, the biggest loss; nil without one), lo, hi, ticks (Market.Scale over the stacks and the
-- running total, 0 always on it) }.
function D.ProfitBuckets(db, range, char, now, extra, bySource)
  local M = A.Market
  local startT = M.StartT(range, now)
  local step, day0 = M.CurveStep(startT, now), M.Day0()
  local other = D.OtherCounted(db, char, now, extra)
  local pts = M.NetSeries(Q.Scoped(db, char, now, extra), startT, now, day0, other, step)
  local R = { step = step, buckets = pts, keys = {} }
  local idx, size = {}, {}
  local function put(p, k, v)
    if v == 0 then return end
    p.parts[k] = (p.parts[k] or 0) + v
    size[k] = (size[k] or 0) + math.abs(v)
  end
  for i, p in ipairs(pts) do
    idx[p.day], p.parts = i, {}
    put(p, "ah", p.ah)
    if not bySource then put(p, "rest", p.other) end
  end
  if bySource then
    local own = A.Other.OwnSet(db)
    for _, r in ipairs(other) do
      local i = r.t and not (startT and r.t < startT) and idx[math.floor((r.t - day0) / step)]
      if i then
        local p, kind = pts[i], A.Other.Kind(r, own)
        put(p, kind, r.amount or 0)
        if kind == "other" then
          local key = "other:" .. tostring(A.Other.SourceText(r.source, r.kind) or A.L["Unknown"])
          local parts = p.otherSources or {}
          parts[key] = (parts[key] or 0) + (r.amount or 0)
          p.otherSources = parts
        end
      end
    end
  end
  for k in pairs(size) do R.keys[#R.keys + 1] = k end
  table.sort(R.keys, function(a, b)
    if (a == "ah") ~= (b == "ah") then return a == "ah" end
    if size[a] ~= size[b] then return size[a] > size[b] end
    return a < b
  end)
  local lo, hi = 0, 0
  for i, p in ipairs(pts) do
    local up, down = 0, 0
    for _, v in pairs(p.parts) do if v > 0 then up = up + v else down = down + v end end
    lo, hi = math.min(lo, down, p.cum), math.max(hi, up, p.cum)
    if p.net > 0 and (not R.best or p.net > pts[R.best].net) then R.best = i end
    if p.net < 0 and (not R.worst or p.net < pts[R.worst].net) then R.worst = i end
  end
  R.lo, R.hi, R.ticks = M.Scale(lo, hi, 5)
  return R
end

-- The sources there is no room for: rows (sorted by size of net, biggest first) longer than fit fold their smallest
-- rows under 1 gold into one row, just enough to fit; rows that fit come back as they are. A fold row is { key = "more",
-- fold = true, rows, inn, out, net, count }. Without enough rows under 1 gold the list stays longer than fit.
function D.FoldSources(rows, fit)
  local n = #rows
  if n <= fit then return rows end
  local small = 0
  for i = n, 1, -1 do
    if math.abs(rows[i].net) >= GOLD then break end
    small = small + 1
  end
  local k = math.min(n - math.max(1, fit) + 1, small)
  if k < 2 then return rows end -- one row folded into one saves nothing
  local out = {}
  for i = 1, n - k do out[i] = rows[i] end
  local fold = { key = "more", fold = true, rows = {}, inn = 0, out = 0, net = 0, count = 0 }
  for i = n - k + 1, n do
    local r = rows[i]
    fold.rows[#fold.rows + 1] = r
    fold.inn, fold.out, fold.net, fold.count = fold.inn + r.inn, fold.out + r.out, fold.net + r.net, fold.count + (r.count or 0)
  end
  out[#out + 1] = fold
  return out
end

-- The Detailed layout's sources: DeskData.Sources rows that moved gold and count in the total, by size of net; the
-- Other row has kids, its records grouped by source text, the same way.
function D.FlowRows(db, range, char, now, extra)
  local S = D.Sources(db, range, char, now, extra)
  local rows = {}
  for _, r in ipairs(S.rows) do
    if not r.excluded and (r.inn ~= 0 or r.out ~= 0) then rows[#rows + 1] = r end
  end
  table.sort(rows, byNet)
  for _, r in ipairs(rows) do
    if r.key == "other" then
      local own, by, kids = A.Other.OwnSet(db), {}, {}
      for _, o in ipairs(otherRecords(db, range, char, now, extra)) do
        if A.Other.Kind(o, own) == "other" then
          local label = tostring(A.Other.SourceText(o.source, o.kind) or A.L["Unknown"])
          local k = by[label]
          if not k then
            k = { key = "other:" .. label, label = label, color = r.color, kind = "other", inn = 0, out = 0, net = 0, count = 0 }
            by[label] = k; kids[#kids + 1] = k
          end
          local a = o.amount or 0
          if a > 0 then k.inn = k.inn + a else k.out = k.out - a end
          k.net, k.count = k.net + a, k.count + 1
        end
      end
      table.sort(kids, byNet)
      r.kids = kids
    end
  end
  return { rows = rows, sources = S }
end

-- The days of held stock change that match a range: 1 for a day or less, 3 up to three days, else 7 (the most
-- Inventory.Storage is asked for).
function D.HeldDays(range, now)
  local start = Q.RangeStart(range, now)
  local span = start and now - start or math.huge
  return span <= 86400 and 1 or span <= 3 * 86400 and 3 or 7
end

-- The sparkline follows recorded gold. Net worth is the latest snapshot; delta adds recorded gold and the price
-- change of current holdings, which can use a different window than the selected range.
function D.Wealth(db, range, char, now, extra, storage, wdays, totalPoints)
  local M = A.Market
  local startT, day0 = M.StartT(range, now), M.Day0()
  local step = M.CurveStep(startT, now)
  local function series(c)
    return M.NetSeries(Q.Scoped(db, c, now, extra), startT, now, day0, D.OtherCounted(db, c, now, extra), step)
  end
  local function make(c, value, snapshot, points)
    local pts = points or series(c)
    local recorded = D.Net(db, range, c, now, extra)
    -- All time can contain records older than the chart's two-year plot. Start the trend at their net.
    local opening = recorded - (#pts > 0 and pts[#pts].cum or 0)
    local spark = { opening }
    for _, p in ipairs(pts) do spark[#spark + 1] = opening + p.cum end
    local w = snapshot and snapshot.win[wdays]
    local held = w and w.now - w.before or 0
    return { char = c, value = value, spark = spark, recorded = recorded, held = held, delta = recorded + held }
  end
  local rows, value = {}, 0
  for _, w in ipairs(A.Wallet.PerChar(db, char, now, extra and extra.realm)) do
    rows[#rows + 1] = make(w.char, w.value, storage and storage.chars[w.char])
    value = value + w.value
  end
  return { rows = rows, total = make(char, value, storage, totalPoints) }
end

-- The held stock block from Inventory.Storage at wdays: { now, before, change, pct, losers, gainers (up to n each,
-- { itemID, change }, biggest first), other (the change of every other item), missing (items left out: no price
-- then) }.
function D.HeldBlock(R, wdays, n)
  n = n or 3
  local w = R.win and R.win[wdays] or {}
  local H = { now = w.now or 0, before = w.before or 0, missing = w.missing or 0, losers = {}, gainers = {} }
  H.change = H.now - H.before
  H.pct = H.before > 0 and H.change / H.before * 100 or nil
  local list = {}
  for id, it in pairs(R.items or {}) do
    local iw = it.win and it.win[wdays]
    if iw and iw.now ~= iw.before then list[#list + 1] = { itemID = id, change = iw.now - iw.before } end
  end
  table.sort(list, function(a, b)
    if a.change ~= b.change then return a.change < b.change end
    return a.itemID < b.itemID
  end)
  local shown = 0
  for i = 1, math.min(n, #list) do
    if list[i].change < 0 then H.losers[#H.losers + 1] = list[i]; shown = shown + list[i].change end
  end
  for i = #list, math.max(1, #list - n + 1), -1 do
    if list[i].change > 0 then H.gainers[#H.gainers + 1] = list[i]; shown = shown + list[i].change end
  end
  H.other = H.change - shown
  return H
end

-- Today's farming from the loot records (Ledger/Farming.lua): { gph, secs } over the gathering trips and mob runs,
-- nil without any. price(itemID, vk) -> copper a unit.
function D.FarmingToday(db, char, now, extra, price)
  local F, scope = A.Farming, Q.RealmScope(extra)
  local loot = Q.Filter(A.Archive.LootList(db), "today", char, now, scope)
  Q.SortByTime(loot)
  local coins = {}
  for _, r in ipairs(Q.Filter(A.Archive.OtherList(db), "today", char, now, scope)) do
    if r.kind == "loot" then coins[#coins + 1] = r end
  end
  local G, mobs = F.Gathering(loot, { price = price }), F.Mobs(loot, coins, { price = price })
  local intervals, trips = {}, {}
  for _, g in ipairs(G.list) do
    local trip = trips[g.trip]
    if not trip then
      trip = { char = g.char, start = g.trip.start, secs = 0 }
      trips[g.trip], intervals[#intervals + 1] = trip, trip
    end
    trip.secs = trip.secs + g.secs
  end
  local value = G.value
  for _, m in ipairs(mobs) do
    value = value + m.value + m.coin
    for _, r in ipairs(m.runs) do intervals[#intervals + 1] = r end
  end
  table.sort(intervals, function(a, b)
    if a.char ~= b.char then return a.char < b.char end
    return a.start < b.start
  end)
  local secs, who, ends = 0, nil, 0
  for _, r in ipairs(intervals) do
    if r.char ~= who then who, ends = r.char, r.start end
    local finish = r.start + r.secs
    secs = secs + math.max(0, finish - math.max(ends, r.start))
    ends = math.max(ends, finish)
  end
  if secs <= 0 then return nil end
  return { gph = value * 3600 / secs, secs = secs }
end

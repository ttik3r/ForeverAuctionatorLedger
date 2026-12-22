-- Pure query functions over AHLEDGER_DB tables: filters, totals, sorted rows.
-- No frames, no globals except date() so they can be tested offline.
local A = FAL
local U = A.Util
local Q = {}
A.Query = Q

Q.RANGES = {
  { key = "session", label = A.L["This session"] },
  { key = "today", label = A.L["Today"] },
  { key = "1d", label = A.L["Last 24 hours"] },
  { key = "7d", label = A.L["Last week"] },
  { key = "30d", label = A.L["Last month"] },
  { key = "90d", label = A.L["Last 3 months"] },
  { key = "reset", label = A.L["Since weekly reset"] },
  { key = "all", label = A.L["All time"] },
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
  if range == "today" then return U.DayStart(now)
  elseif range == "1d" then return now - 86400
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

-- Characters marked ignored in Settings (settings.ignoredChars = { [char] = true }).
function Q.MarkedIgnored(char)
  local db = A.DB and A.DB.ready and A.DB.Get()
  local ig = db and db.settings and db.settings.ignoredChars
  return ig ~= nil and char ~= nil and ig[char] == true
end

-- Characters hidden from totals, lists and tooltips: marked ignored, or one this character can share nothing with
-- (Util.Unreachable: the other side of the Hardcore line, or Self-Found).
function Q.IsIgnored(char)
  return Q.MarkedIgnored(char) or A.Util.Unreachable(char)
end

-- Ignore (on = true) or stop ignoring a character in settings.ignoredChars.
function Q.SetIgnored(settings, char, on)
  settings.ignoredChars = settings.ignoredChars or {}
  settings.ignoredChars[char] = on and true or nil
end

-- House keys are few ("Realm-Alliance"), records are many: each key is split once.
local realmOfHouse, factionOfHouse, houseKeys = {}, {}, 0
local HOUSE_KEYS_MAX = 300

-- Count a newly split key; past HOUSE_KEYS_MAX distinct keys both caches start over.
local function houseSplit()
  houseKeys = houseKeys + 1
  if houseKeys > HOUSE_KEYS_MAX then realmOfHouse, factionOfHouse, houseKeys = {}, {}, 1 end
end

-- Forget the split house keys (tests count the cold splits).
function Q.ResetHouseCache() realmOfHouse, factionOfHouse, houseKeys = {}, {}, 0 end

-- Realm part of a house key ("Normal-Alliance" -> "Normal"); nil for a missing or malformed key.
function Q.RealmOf(house)
  if type(house) ~= "string" then return nil end
  local v = realmOfHouse[house]
  if v == nil then houseSplit(); v = house:match("^(.*)%-%a+$") or false; realmOfHouse[house] = v end
  return v or nil
end

-- Faction part of a house key ("Normal-Alliance" -> "Alliance"); nil for a missing or malformed key.
function Q.FactionOf(house)
  if type(house) ~= "string" then return nil end
  local v = factionOfHouse[house]
  if v == nil then houseSplit(); v = house:match("%-(%a+)$") or false; factionOfHouse[house] = v end
  return v or nil
end

-- extra (optional): { search = "text", realm = ruleset (Util.Ruleset), ah = "faction"|"blackwater",
-- faction = "Alliance"|"Horde", tagMatch = fn(record) } (Tags.Matcher). realm keeps records whose house is on that
-- realm; records without a house stay (unknown). faction keeps records whose house is that faction's, so ah =
-- "faction" with faction = "Horde" is the Horde auction house.
local function matcher(extra)
  if not extra then return nil end
  local realm, ah, faction, tagMatch, search = extra.realm, extra.ah, extra.faction, extra.tagMatch, extra.search
  if search == "" then search = nil end
  if search then search = search:lower() end -- once per query, not per record
  if not (realm or ah or faction or tagMatch or search) then return nil end
  return function(r)
    if realm and r.house and Q.RealmOf(r.house) ~= realm then return false end
    if ah and r.ah ~= ah then return false end -- records without an ah are unknown: only "all" shows them
    if faction and Q.FactionOf(r.house) ~= faction then return false end
    if tagMatch and not tagMatch(r) then return false end
    if search and not (r.itemName or ""):lower():find(search, 1, true) then return false end
    return true
  end
end

-- The record test of extra (realm, AH, faction, tags, search) as Filter applies it; nil when extra narrows nothing.
Q.Matcher = matcher

-- Is the list ordered by time (oldest first)? Checked once per data version (A.Data.version) and
-- list; the recorder appends in time order, so the sales / purchases / failures lists and the
-- posting list are sorted unless an import added older records.
local sortedInfo = setmetatable({}, { __mode = "k" })
local function isTimeSorted(list)
  local n, v = #list, A.Data.version
  local e = sortedInfo[list]
  if e and e.v == v and e.n == n then return e.sorted end
  local sorted, prev = true, -math.huge
  for i = 1, n do
    local t = list[i].t or 0
    if t < prev then sorted = false; break end
    prev = t
  end
  sortedInfo[list] = { v = v, n = n, sorted = sorted }
  return sorted
end

-- Puts a record list in time order (ties by id) when an import or restore left it out of order,
-- so range queries can skip the old records again. Sorts in place: other code holds the table.
function Q.SortByTime(list)
  if not list or isTimeSorted(list) then return false end
  table.sort(list, function(a, b)
    local x, y = a.t or 0, b.t or 0
    if x ~= y then return x < y end
    return (a.id or 0) < (b.id or 0)
  end)
  sortedInfo[list] = nil
  return true
end

-- First index of a time-sorted list whose time is >= t (#list + 1 when none).
local function lowerBound(list, t)
  local lo, hi = 1, #list + 1
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if (list[mid].t or 0) < t then lo = mid + 1 else hi = mid end
  end
  return lo
end

local function ignoredSet()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings and db.settings.ignoredChars
end

-- Index bounds of list for [start, stop): the whole list, or the slice found by bisection when the
-- list is time-sorted and long enough to matter.
local function bounds(list, start, stop)
  local i0, i1 = 1, #list
  if (start or stop) and i1 > 32 and isTimeSorted(list) then
    if start then i0 = lowerBound(list, start) end
    if stop then i1 = lowerBound(list, stop) - 1 end
  end
  return i0, i1
end

-- Records of list within the range, for char (nil = all characters).
-- range: a key ("7d") or { start = t, stop = t } (stop exclusive). Records older than the range are
-- not visited when the list is time-sorted.
function Q.Filter(list, range, char, now, extra)
  local start, stop, out
  if type(range) == "table" then start, stop = range.start, range.stop else start = Q.RangeStart(range, now) end
  out = {}
  list = list or {}
  local ig = (not char) and ignoredSet() or nil
  if ig and next(ig) == nil then ig = nil end
  local match = matcher(extra)
  local i0, i1 = bounds(list, start, stop)
  for i = i0, i1 do
    local r = list[i]
    local t = r.t or 0
    if (not start or t >= start) and (not stop or t < stop) and (not char or r.char == char)
      and not (ig and r.char ~= nil and ig[r.char] == true) and (not match or match(r)) then
      out[#out + 1] = r
    end
  end
  return out
end

-- Like Filter, but only the newest records: at least the n newest by time (more when the nth
-- shares its time), oldest first. Falls back to the full Filter when the list is not time-sorted.
-- Second result: true when every record that passes was returned.
function Q.FilterNewest(list, range, char, now, extra, n)
  list = list or {}
  if not n or #list <= 32 or not isTimeSorted(list) then return Q.Filter(list, range, char, now, extra), true end
  local start, stop
  if type(range) == "table" then start, stop = range.start, range.stop else start = Q.RangeStart(range, now) end
  local ig = (not char) and ignoredSet() or nil
  if ig and next(ig) == nil then ig = nil end
  local match = matcher(extra)
  local i0, i1 = bounds(list, start, stop)
  local rev, nth, all = {}, nil, true
  for i = i1, i0, -1 do
    local r = list[i]
    local t = r.t or 0
    if (not char or r.char == char) and not (ig and r.char ~= nil and ig[r.char] == true) and (not match or match(r))
      and (not start or t >= start) and (not stop or t < stop) then
      if #rev >= n then
        if not nth then nth = (rev[#rev].t or 0) end
        if t < nth then all = false; break end
      end
      rev[#rev + 1] = r
    end
  end
  local out = {}
  for i = #rev, 1, -1 do out[#out + 1] = rev[i] end
  return out, all
end

-- True when extra narrows the records (realm, AH, faction, tag or a search), so totals cover only some of them.
function Q.Filtered(extra)
  return extra ~= nil and (extra.realm and true or Q.Narrowed(extra))
end

-- True when extra narrows the records within the realm (AH, faction, tag or a search). The realm is the scope every
-- page has (UI.Extra), not a filter the player set.
function Q.Narrowed(extra)
  return extra ~= nil and (extra.ah or extra.faction or extra.tagMatch
    or (extra.search and extra.search ~= "")) and true or false
end

-- The part of extra that applies to records without an item or an AH (the other gold): the realm only.
function Q.RealmScope(extra)
  return extra and extra.realm and { realm = extra.realm } or nil
end

-- A copy of db holding only the records that pass char / extra (all time), for code that reads
-- db tables directly (Market.NetSeries).
function Q.Scoped(db, char, now, extra)
  db = A.Archive.View(db, nil)
  -- No character, filter or ignored character: nothing to drop, so share the lists (read-only).
  local ig = ignoredSet()
  if not char and not (ig and next(ig)) and not Q.Filtered(extra) then
    return { sales = db.sales or {}, purchases = db.purchases or {}, failures = db.failures or {},
      postings = Q.PostingList(db), candles = db.candles }
  end
  return { sales = Q.Filter(db.sales, "all", char, now, extra), purchases = Q.Filter(db.purchases, "all", char, now, extra),
    failures = Q.Filter(db.failures, "all", char, now, extra),
    postings = Q.Filter(Q.PostingList(db), "all", char, now, extra), candles = db.candles }
end

-- Posts imported from Auctionator's posting history have no known outcome (no sale, expiry or
-- cancel is ever recorded for them). They must not count as unsold: PostingList leaves them out
-- unless asked, so rates, expiry / cancel stats, active listings, time to sell, best times and
-- post counts never see them. Price history and post hints ask for them.
function Q.NoOutcome(p) return p.imported == "auctionator" end

-- Q.PostingList's build, in three parts a caller may run a frame apart (Q.PostingListSteps): collect, sort, fill.
-- A posting's (t, id) packs into one number, t * ID_SPAN + id, that sorts as the pair does and is exact (below 2^53)
-- for an integer time before 2038 and an id under 2^22, so the sort compares numbers instead of calling a function
-- per comparison; a posting outside those bounds sorts the whole list by the pair.
local ID_SPAN, T_SPAN = 4194304, 2147483648

local function plKey(db, startT, withImported)
  local reach = A.Archive.Reaches(db, startT)
  return "pl" .. (reach and "a" or "l") .. (withImported and "i" or "n"), reach
end

local function plCollect(j)
  local src = j.reach and A.Archive.Postings(j.db) or j.db.postings or {}
  local keys, n, packed, wi = {}, 0, true, j.withImported
  for id, p in pairs(src) do
    if p.state ~= "pending" and (wi or not Q.NoOutcome(p)) then
      n = n + 1
      local t = p.t or 0
      if packed and p.id == id and type(id) == "number" and id >= 0 and id < ID_SPAN and id % 1 == 0
        and t >= 0 and t < T_SPAN and t % 1 == 0 then
        keys[n] = t * ID_SPAN + id
      else
        if packed then
          packed = false
          for i = 1, n - 1 do keys[i] = keys[i] % ID_SPAN end
        end
        keys[n] = id
      end
    end
  end
  j.src, j.keys, j.packed = src, keys, packed
end

local function byTimeThenId(a, b)
  local x, y = a.t or 0, b.t or 0
  if x ~= y then return x < y end
  return (a.id or 0) < (b.id or 0)
end

local function plSort(j)
  local keys = j.keys
  if j.packed then table.sort(keys); return end
  local src, out = j.src, {}
  for i = 1, #keys do out[i] = src[keys[i]] end
  table.sort(out, byTimeThenId)
  j.out = out
end

local function plFill(j)
  if j.out then return j.out end
  local src, keys, out = j.src, j.keys, {}
  for i = 1, #keys do out[i] = src[keys[i] % ID_SPAN] end
  return out
end

-- Postings as a list (db.postings is keyed by id). Unconfirmed "pending" ones
-- are left out: they were never created on the AH. Archived postings are included when a query
-- starting at startT (nil = all time) can reach them. withImported = also the Auctionator-imported
-- posts without an outcome (Q.NoOutcome); everything that measures outcomes leaves it off.
-- Ordered by time, ties by id. The list is cached for the trade version (A.Data.tradeVersion) and shared: callers must not modify it.
function Q.PostingList(db, startT, withImported)
  local key, reach = plKey(db, startT, withImported)
  return A.Data.TradeMemo(db, key, function()
    local j = { db = db, reach = reach, withImported = withImported }
    plCollect(j); plSort(j)
    return plFill(j)
  end)
end

-- Q.PostingList(db, startT, withImported) as steps (fn()) for a caller that spreads its work over frames (DEDeals'
-- walk, the AH panel): collect, sort, fill, each about a third of the build. The last keeps the list for the trade
-- version. A list already kept makes them no-ops; a trade record between them drops the build (the next
-- Q.PostingList builds it at once).
function Q.PostingListSteps(db, startT, withImported)
  local key, reach = plKey(db, startT, withImported)
  local D, j = A.Data, nil
  local function live() return j and j.ver == D.tradeVersion end
  return {
    function()
      if D.TradePeek(db, key) then return end
      j = { db = db, reach = reach, withImported = withImported, ver = D.tradeVersion }
      plCollect(j)
    end,
    function() if live() then plSort(j) end end,
    function()
      if live() then
        local out = plFill(j)
        D.TradeMemo(db, key, function() return out end)
      end
      j = nil
    end,
  }
end

-- Is Q.PostingList(db, startT, withImported) kept for this trade version (its next call builds nothing)?
function Q.PostingListKept(db, startT, withImported)
  return A.Data.TradePeek(db, (plKey(db, startT, withImported))) ~= nil
end

-- The steps (Q.PostingListSteps) of the posting lists a query of each range in ranges reads (Q.Totals, Q.Activity:
-- the list of Archive.View(db, start)) that are not kept yet; empty when every one is.
function Q.ColdPostingSteps(db, ranges, now)
  local steps = {}
  for _, range in ipairs(ranges) do
    local start = Q.StartOf(range, now)
    local v = A.Archive.View(db, start)
    if not Q.PostingListKept(v, start) then
      for _, fn in ipairs(Q.PostingListSteps(v, start)) do steps[#steps + 1] = fn end
    end
  end
  return steps
end

-- Open postings (state index over the live postings), by id. Open postings are never archived.
-- The list is shared and cached for the trade version: read-only.
function Q.OpenPostings(db)
  return A.Data.TradeMemo(db, "open", function()
    local out = {}
    for _, p in pairs(db.postings or {}) do
      if p.state == "open" and not Q.NoOutcome(p) then out[#out + 1] = p end
    end
    table.sort(out, function(a, b) return (a.id or 0) < (b.id or 0) end)
    return out
  end)
end

-- The auction houses within reach, in menu order: the faction AH of each character on the realm ("Alliance",
-- "Horde", told by the house of its records), or only that character's when char is given (an Alliance character
-- never reaches the Horde AH), then "blackwater" (the neutral AH, open to everyone).
function Q.AuctionHouses(db, realm, char)
  return A.Data.TradeMemo(db, "ahs|" .. tostring(realm) .. "|" .. tostring(char), function()
    local v = A.Archive.View(db, nil)
    local seen = {}
    for _, list in ipairs({ v.sales or {}, v.purchases or {}, v.failures or {}, Q.PostingList(v) }) do
      for _, r in ipairs(list) do
        if r.house and (not char or r.char == char) and not (realm and Q.RealmOf(r.house) ~= realm) then
          local f = Q.FactionOf(r.house)
          if f then seen[f] = true end
        end
      end
    end
    local out = {}
    for _, k in ipairs({ "Alliance", "Horde" }) do if seen[k] then out[#out + 1] = k end end
    out[#out + 1] = "blackwater"
    return out
  end)
end

-- Sorted list of characters seen in any record, AH or other gold (on that realm when realm is given: a record on
-- another realm does not list its character).
function Q.Chars(db, realm)
  local other = A.Archive.OtherList(db)
  db = A.Archive.View(db, nil)
  local seen, out = {}, {}
  for _, list in ipairs({ db.sales or {}, db.purchases or {}, db.failures or {}, Q.PostingList(db), other }) do
    for _, r in ipairs(list) do
      if r.char and not seen[r.char] and not (realm and r.house and Q.RealmOf(r.house) ~= realm) then
        seen[r.char] = true; out[#out + 1] = r.char
      end
    end
  end
  table.sort(out)
  return out
end

-- The realm (Util.Ruleset) of each character, told by the house of its first record that has one (AH or other gold,
-- archived too). Characters without such a record are missing. Cached for the data version: read-only.
function Q.CharRealms(db)
  return A.Data.Memo(db, "charRealms", function()
    local other = A.Archive.OtherList(db)
    local v = A.Archive.View(db, nil)
    local out = {}
    for _, list in ipairs({ v.sales or {}, v.purchases or {}, v.failures or {}, Q.PostingList(v), other }) do
      for _, r in ipairs(list) do
        if r.char and out[r.char] == nil then out[r.char] = Q.RealmOf(r.house) end
      end
    end
    return out
  end)
end

-- Cash flow definitions (net = real AH cash flow):
--   In  = gross sales + deposits refunded
--   Out = AH cut + deposits paid when posting + purchases + cancel fees
-- Deposits lost on expiry/cancel are NOT a separate outflow: they are part of
-- the deposits paid (the refund never came back). They are reported as
-- informational numbers only (depositLostExpired / depositLostCancelled) and
-- must never be added to Out. A cancel fee (failure field fee: money the game took
-- for cancelling, on top of the lost deposit) is real money out: cancelFees.
function Q.Totals(db, range, char, now, extra)
  local start = Q.StartOf(range, now)
  db = A.Archive.View(db, start)
  return Q.TotalsOf(Q.Filter(db.sales, range, char, now, extra), Q.Filter(Q.PostingList(db, start), range, char, now, extra),
    Q.Filter(db.failures, range, char, now, extra), Q.Filter(db.purchases, range, char, now, extra))
end

-- Totals of records already filtered the way Q.Totals filters them (sales, postings, failures, purchases), so a
-- caller that holds the lists, or splits them per character or tag (Q.Partition), does not filter again.
function Q.TotalsOf(sales, posts, fails, buys)
  local T = { gross = 0, cut = 0, depositBack = 0, depositLost = 0, depositPaid = 0, spent = 0,
    depositLostExpired = 0, depositLostCancelled = 0, cancelFees = 0, cancelFeeCount = 0,
    soldQty = 0, expiredQty = 0, cancelledQty = 0, soldCount = 0, expiredCount = 0,
    cancelledCount = 0, purchaseCount = 0, postCount = 0 }
  for _, r in ipairs(sales) do
    T.gross = T.gross + (r.gross or 0)
    T.cut = T.cut + (r.cut or 0)
    T.depositBack = T.depositBack + (r.depositBack or 0)
    T.soldQty = T.soldQty + (r.qty or 0)
    T.soldCount = T.soldCount + 1
  end
  for _, r in ipairs(posts) do
    T.depositPaid = T.depositPaid + (r.deposit or 0)
    T.postCount = T.postCount + 1
  end
  for _, r in ipairs(fails) do
    local lost = r.depositLost or 0
    T.depositLost = T.depositLost + lost
    if r.kind == "expired" then
      T.expiredQty = T.expiredQty + (r.qty or 0); T.expiredCount = T.expiredCount + 1
      T.depositLostExpired = T.depositLostExpired + lost
    elseif r.kind == "cancelled" then
      T.cancelledQty = T.cancelledQty + (r.qty or 0); T.cancelledCount = T.cancelledCount + 1
      T.depositLostCancelled = T.depositLostCancelled + lost
      T.cancelFees = T.cancelFees + (r.fee or 0)
      if (r.fee or 0) > 0 then T.cancelFeeCount = T.cancelFeeCount + 1 end
    end
  end
  for _, r in ipairs(buys) do
    T.spent = T.spent + (r.price or 0)
    T.purchaseCount = T.purchaseCount + 1
  end
  T.netSales = T.gross - T.cut
  T.netCash = T.netSales - T.depositLost - T.spent - T.cancelFees
  T.inflow = T.gross + T.depositBack
  T.outflow = T.cut + T.depositPaid + T.spent + T.cancelFees
  T.net = T.inflow - T.outflow
  T.saleRate = A.Rate.SaleRate(T.soldQty, T.expiredQty)
  return T
end

-- Split a record list into one sublist per group, in one pass: keys = the group keys (each gets a list, maybe
-- empty), groupsOf(record) = an array of the keys the record belongs to, or nil (it may return the same table every
-- call). Records of a key not in keys are dropped; the order within a sublist is the list's.
function Q.Partition(keys, groupsOf, list)
  local out = {}
  for _, k in ipairs(keys) do out[k] = {} end
  for _, r in ipairs(list) do
    local gs = groupsOf(r)
    if gs then
      for i = 1, #gs do
        local sub = out[gs[i]]
        if sub then sub[#sub + 1] = r end
      end
    end
  end
  return out
end

-- The period of equal length right before a range key ("1d" | "7d" | "30d" | "90d"), or nil for "all".
function Q.PrevRange(range, now)
  local start = Q.RangeStart(range, now)
  if not start then return nil end
  return { start = start - (now - start), stop = start }
end

-- Auction durations on Forever: duration code 1 / 2 / 3 = 2 / 8 / 24 hours (Auctionator Constants.Durations).
Q.DURATION_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
Q.SOON_SECONDS = 2 * 3600

-- Open postings still on the AH: { gold (unit x remaining), count, qty, soon (expire within
-- 2 h), overdue (past their time, waiting for the expiry mail; not counted as listed) }.
function Q.OpenListings(db, now, char, extra)
  local L = { gold = 0, count = 0, qty = 0, soon = 0, overdue = 0 }
  for _, p in ipairs(Q.Filter(Q.OpenPostings(db), "all", char, now, extra)) do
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
-- { byID = { [itemID] = qty } (the item itself: a random-suffix version counts at its own key only), byVK = { [vk] =
-- qty } (each version, rec.vk), byName = { [name] = qty } }.
function Q.ListedQty(db, now, char, extra)
  local L = { byID = {}, byVK = {}, byName = {} }
  for _, p in ipairs(Q.Filter(Q.OpenPostings(db), "all", char, now, extra)) do
    local hours = Q.DURATION_HOURS[p.duration]
    if not (hours and (p.t or 0) + hours * 3600 <= now) then
      local q = p.remaining or p.qty or 0
      local id = p.itemID or U.ItemIDFromLink(p.link)
      local name = p.itemName or U.NameFromLink(p.link)
      if p.vk then L.byVK[p.vk] = (L.byVK[p.vk] or 0) + q
      elseif id then L.byID[id] = (L.byID[id] or 0) + q end
      if name then L.byName[name] = (L.byName[name] or 0) + q end
    end
  end
  return L
end

-- Per-item aggregate rows (one per item name). saleRate and sellThrough: Rate.SaleRate of the range; sellChance (nil while
-- there is no data yet), exposure (SellChance.Chance: its own window and horizon, the range's AH filter; its chance is the
-- prior then), confidence (SellChance.Badge).
-- A random-suffix version of gear is an item of its own: its row (vk = rec.vk) holds only its own records, and the
-- plain item's none of any version's.
function Q.Items(db, range, char, now, extra, sortKey, asc)
  local view = A.Archive.View(db, Q.StartOf(range, now))
  return Q.ItemsOf(db, range, now, extra, Q.Filter(view.sales, range, char, now, extra),
    Q.Filter(view.failures, range, char, now, extra), Q.Filter(view.purchases, range, char, now, extra), sortKey, asc)
end

-- What Q.Items shares between calls over the same range: the items (the version's key, else the item id) each name
-- belongs to (a record with only a name joins that item when the name belongs to exactly one) and the sell-chance
-- build. Q.ItemsShared builds it once for a caller that aggregates several record sets (one per tag) over the same
-- range; pass the result to Q.ItemsOf.
function Q.ItemsShared(raw, range, now, extra)
  local db = A.Archive.View(raw, Q.StartOf(range, now))
  local idsOfName = {}
  for _, list in ipairs({ db.sales, db.failures, db.purchases }) do
    for _, r in ipairs(list) do
      local id = r.vk or r.itemID or U.ItemIDFromLink(r.link)
      if id and r.itemName then
        local s = idsOfName[r.itemName] or {}
        s[id] = true; idsOfName[r.itemName] = s
      end
    end
  end
  return { db = db, idsOfName = idsOfName, build = A.SellChance.Build(raw, now, extra and extra.ah) }
end

-- Q.Items over records already filtered the way Q.Items filters them (sales, failures, purchases of the range, the
-- character and the filters). raw = the database Q.Items was given; shared = Q.ItemsShared(raw, range, now, extra),
-- built here when nil.
function Q.ItemsOf(raw, range, now, extra, salesF, failsF, buysF, sortKey, asc, shared)
  shared = shared or Q.ItemsShared(raw, range, now, extra)
  local db, idsOfName, build = shared.db, shared.idsOfName, shared.build
  local by, rows = {}, {}
  -- Group by item (the record's version, else its item id) when a record has one. A record with only a name joins
  -- that item when the name belongs to exactly one item in the data; same-name items with different ids stay apart.
  local function groupKey(r)
    local name = r.itemName or "?"
    local id = r.vk or r.itemID or U.ItemIDFromLink(r.link)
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
      it = { itemName = name, link = r.link, itemID = r.itemID, vk = r.vk, soldQty = 0, gross = 0, cut = 0, depositLost = 0,
        expiredQty = 0, cancelledQty = 0, boughtQty = 0, spent = 0, cancelFees = 0, closed = 0 }
      by[gk] = it; rows[#rows + 1] = it
    end
    it.link = it.link or r.link
    it.itemID = it.itemID or r.itemID or U.ItemIDFromLink(r.link)
    it.vk = it.vk or r.vk
    return it
  end
  local seen = {} -- posting ids already counted in a row's closed postings
  for _, r in ipairs(salesF) do
    local it = get(r)
    it.soldQty = it.soldQty + (r.qty or 0); it.gross = it.gross + (r.gross or 0); it.cut = it.cut + (r.cut or 0)
    it.closed = it.closed + A.Rate.NewPosting(seen, r)
    it.depositBack = (it.depositBack or 0) + (r.depositBack or 0)
    if r.t and (not it.firstSoldT or r.t < it.firstSoldT) then it.firstSoldT = r.t end
    local sah = r.ah or U.AHFromCut(r.gross, r.cut)
    if sah then it.ahQty = it.ahQty or {}; it.ahQty[sah] = (it.ahQty[sah] or 0) + (r.qty or 0) end
  end
  for _, r in ipairs(failsF) do
    local it = get(r)
    it.depositLost = it.depositLost + (r.depositLost or 0)
    if r.kind == "expired" then
      it.expiredQty = it.expiredQty + (r.qty or 0); it.closed = it.closed + A.Rate.NewPosting(seen, r)
    elseif r.kind == "cancelled" then
      it.cancelledQty = it.cancelledQty + (r.qty or 0); it.cancelFees = it.cancelFees + (r.fee or 0)
    end
  end
  for _, r in ipairs(buysF) do
    local it = get(r)
    it.boughtQty = it.boughtQty + (r.qty or 0); it.spent = it.spent + (r.price or 0)
  end
  local SC = A.SellChance
  for _, it in ipairs(rows) do
    -- The AH most of the item's units sold through (nil when no sale says), for the per-AH cut.
    if it.ahQty then
      local best
      for k, n in pairs(it.ahQty) do if not best or n > it.ahQty[best] or (n == it.ahQty[best] and k < best) then best = k end end
      it.ah = best
    end
    it.avgPrice = it.soldQty > 0 and math.floor(it.gross / it.soldQty) or nil
    it.perDay = Q.PerDay(it.soldQty, Q.StartOf(range, now), it.firstSoldT, now)
    it.net = it.gross - it.cut - it.depositLost - it.cancelFees
    it.saleRate = A.Rate.SaleRate(it.soldQty, it.expiredQty)
    it.avgBuy = it.boughtQty > 0 and math.floor(it.spent / it.boughtQty) or nil
    -- Cost basis (all time, see Ledger/Cost.lua) and the profit of the units sold in the range.
    if A.Cost then
      it.avgCost, it.costSource = A.Cost.Basis(db, { itemID = it.itemID, name = it.itemName, vk = it.vk })
      it.profit, it.profitPct = A.Cost.Profit(it.soldQty, it.gross, it.cut, it.depositLost, it.avgCost)
    end
    local fl = A.Rate.Flags({ sold = it.soldQty, expired = it.expiredQty, closed = it.closed,
      depositLost = it.depositLost, depositBack = it.depositBack, gross = it.gross, cut = it.cut, cost = it.avgCost })
    it.sellThrough, it.lostDepositRate, it.stop, it.stopEn = fl.sellThrough, fl.lostDepositRate, fl.stop, fl.stopEn
    it.exposure = SC.Chance(it.itemID, { build = build, now = now, name = it.itemName, vk = it.vk })
    it.sellChance = not it.exposure.noData and it.exposure.chance or nil -- no data yet: the prior stays in it.exposure
    it.confidence = SC.Badge(it.exposure.confidence, it.exposure.scanOnly)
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
  local out, n = {}, #headers
  local function row(line)
    local cells = {}
    for i = 1, n do cells[i] = cell(line[i]) end
    out[#out + 1] = table.concat(cells, ",")
  end
  row(headers)
  for _, line in ipairs(lines) do row(line) end -- no unpack: Lua 5.1 caps it near 8000 values
  return table.concat(out, "\n")
end


-- Sort rows in place by key. Missing values go last; ties break newest first. Each row's value (strings lowered)
-- is read once per sort, not once per comparison. valueOf(row), when given, is the row's value in place of r[key]
-- (nil sorts last, like a missing field).
function Q.Sort(rows, key, asc, valueOf)
  local val = {}
  for _, r in ipairs(rows) do
    local v
    if valueOf then v = valueOf(r) else v = r[key] end
    if type(v) == "string" then v = v:lower() end
    val[r] = v
  end
  table.sort(rows, function(a, b)
    local x, y = val[a], val[b]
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
--   bought out = price;  posted out = deposit;  expired 0 (the deposit is in "posted");  cancelled out = the
--   cancel fee (0 without one)
-- amount = inn - out (nil for expired and for cancelled without a fee). Row fields: id, kind, t, itemName, link,
-- itemID, qty, unit, inn, out, amount, char, depositLost (failures).
-- limit (optional): only the newest `limit` events; older records are not turned into rows.
function Q.Activity(db, range, char, now, extra, limit)
  local start = Q.StartOf(range, now)
  db = A.Archive.View(db, start)
  local out = {}
  local function add(kind, r, e)
    e.kind, e.id, e.t, e.itemName, e.link = kind, r.id, r.t, r.itemName or "?", r.link
    e.itemID = r.itemID or U.ItemIDFromLink(r.link)
    e.qty, e.char, e.house = r.qty or 0, r.char or "", r.house
    e.manual, e.edited, e.orig, e.provisional, e.estimated = r.manual, r.edited, r.orig, r.provisional, r.estimated
    e.inn, e.out = e.inn or 0, e.out or 0
    if (kind ~= "expired" and kind ~= "cancelled") or e.out > 0 then e.amount = e.inn - e.out end
    out[#out + 1] = e
  end
  for _, r in ipairs(Q.FilterNewest(db.sales, range, char, now, extra, limit)) do
    local g, q = r.gross or 0, r.qty or 0
    add("sold", r, { unit = q > 0 and math.floor(g / q) or g, inn = g + (r.depositBack or 0), out = r.cut or 0,
      buyer = r.buyer })
  end
  for _, r in ipairs(Q.FilterNewest(db.purchases, range, char, now, extra, limit)) do
    add("bought", r, { unit = r.unit or 0, out = r.price or 0, seller = r.seller })
  end
  for _, r in ipairs(Q.FilterNewest(Q.PostingList(db, start), range, char, now, extra, limit)) do
    add("posted", r, { unit = r.unit or 0, out = r.deposit or 0 })
  end
  for _, r in ipairs(Q.FilterNewest(db.failures, range, char, now, extra, limit)) do
    local cancelled = r.kind == "cancelled"
    add(cancelled and "cancelled" or "expired", r, { depositLost = r.depositLost, out = cancelled and r.fee or nil })
  end
  Q.Sort(out, "t", false)
  if limit then for i = #out, limit + 1, -1 do out[i] = nil end end
  return out
end

-- ## Row selection (Activity multi-select) ---------------------------------------------------------
-- sel = { [row.id] = true }. Rows are Activity events or Other rows (id, inn, out).

-- Count and cash flow of the rows that are selected: { n, inn, out, net }.
function Q.SumSelected(rows, sel)
  local n, inn, out = 0, 0, 0
  for _, r in ipairs(rows or {}) do
    if r.id ~= nil and sel[r.id] then n = n + 1; inn = inn + (r.inn or 0); out = out + (r.out or 0) end
  end
  return { n = n, inn = inn, out = out, net = inn - out }
end

-- Select every row from the row with id fromId to the row with id toId in display order (either way
-- round). Without a visible fromId only toId is selected. A folded Other row (ids, Other.Fold) holds every id in
-- its ids and selects them all. Returns how many rows it selected.
function Q.SelectRange(rows, sel, fromId, toId)
  local function holds(r, id)
    if id == nil then return false end
    if r.id == id then return true end
    if r.ids then for _, x in ipairs(r.ids) do if x == id then return true end end end
    return false
  end
  local a, b
  for i, r in ipairs(rows or {}) do
    if holds(r, fromId) then a = i end
    if holds(r, toId) then b = i end
  end
  if not b then return 0 end
  a = a or b
  if a > b then a, b = b, a end
  for i = a, b do
    local r = rows[i]
    if r.ids then for _, id in ipairs(r.ids) do sel[id] = true end
    elseif r.id ~= nil then sel[r.id] = true end
  end
  return b - a + 1
end

-- Keep only events whose kind is true in kinds ({ sold = true, ... }); nil keeps all.
function Q.FilterKinds(events, kinds)
  if not kinds then return events end
  local out = {}
  for _, e in ipairs(events) do if kinds[e.kind] then out[#out + 1] = e end end
  return out
end

-- mode: "type" | "char" | "day" | "month". Rows { key, name, kind (type mode), count, inn, out, net }:
-- types in `kinds` order (default: the feed's), characters by name, days and months newest first.
function Q.GroupEvents(events, mode, kinds)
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
  for i, k in ipairs(kinds or Q.KINDS) do rank[k] = i end
  table.sort(order, function(a, b)
    if mode == "type" then return (rank[a.key] or 99) < (rank[b.key] or 99) end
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
    lines[#lines + 1] = { g.kind and (KIND_LABEL[g.kind] or A.Other.KIND_NAME[g.kind]) or g.name, g.count, g.inn, g.out, g.net }
  end
  return Q.CSV({ "Group", "Events", "In", "Out", "Net" }, lines)
end

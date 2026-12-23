-- Pure helpers for the Market view: item keys, per-day series (Auctionator
-- history merged with our trades), change %, chart scaling, cumulative net
-- curve, default watchlist, search. Only the name cache at the bottom touches
-- the game (C_Item); everything else runs offline in tests.
local A = FAL
local L = A.L
local Q = A.Query
local U = A.Util
local M = {}
A.Market = M

M.GOLD_KEY = "__gold"       -- profit curve of the AH ("AH Gold Gains")
function M.IsSpecialKey(key) return key == M.GOLD_KEY end
M.FALLBACK_DAY0 = 1577836800 -- 2020-01-01 UTC; the adapter supplies Auctionator's real value
-- Shortest to longest (the range dropdown keeps this order). label: the dropdown's own text; full: the menu entry.
M.RANGES = { { key = "session", label = L["Session"], full = L["This session"] },
  { key = "today", label = L["Today"] },
  { key = "1d", label = L["1d"], full = L["24 hours"] },
  { key = "reset", label = L["Reset"], full = L["Since weekly reset"] },
  { key = "7d", label = L["7d"], full = L["7 days"], days = 7 },
  { key = "30d", label = L["30d"], full = L["30 days"], days = 30 },
  { key = "90d", label = L["90d"], full = L["90 days"], days = 90 },
  { key = "all", label = L["All"], full = L["All time"] } }

function M.Day0()
  return (A.History and A.History.Day0 and A.History.Day0()) or M.FALLBACK_DAY0
end

function M.DayOf(t, day0) return math.floor((t - (day0 or M.Day0())) / 86400) end
function M.DayStart(day, day0) return day * 86400 + (day0 or M.Day0()) end

-- Start time of a range key, nil = no lower bound.
function M.StartT(range, now)
  for _, r in ipairs(M.RANGES) do
    if r.key == range then return Q.RangeStart(range, now) end
  end
  return nil
end

-- ## Item keys ----------------------------------------------------------------

-- "123" | "gr:123:7" | "g:123:200" | "p:55" | "n:Some Name" -> descriptor. A random-suffix version ("gr:") is an item of
-- its own (FAL-540): its vk is its key, and nil on every other descriptor (the plain item).
function M.ParseKey(key)
  key = tostring(key)
  local id = key:match("^(%d+)$")
  if id then return { key = key, kind = "item", itemID = tonumber(id) } end
  local pre, gid, variant = key:match("^(g[r]?):(%d+):(.+)$")
  if pre then
    return { key = key, kind = "gear", itemID = tonumber(gid), variant = variant, variantKind = pre,
      vk = pre == "gr" and key or nil }
  end
  local pid = key:match("^p:(%d+)$")
  if pid then return { key = key, kind = "pet", petID = tonumber(pid) } end
  local name = key:match("^n:(.+)$")
  if name then return { key = key, kind = "name", name = name } end
  return { key = key, kind = "name", name = key }
end

local function recItemID(r) return r.itemID or U.ItemIDFromLink(r.link) end

-- Items we have records for: map key -> { key, itemID, vk, name, link, sold30, lastT }, plus list. Each random-suffix
-- version of an item is an item of its own (FAL-540): key = its vk (rec.vk, "gr:<id>:<suffix>"), vk nil and key = the item
-- id for the plain item. Records with only a name join the item id (and version) seen elsewhere under the same name:
-- a version's name carries its suffix.
-- Cached per trade version and hour of `now` (sold30 counts from the start of that hour), one entry only: the
-- price recorder asks on every Auctionator update. The map and list are shared, callers must not modify them.
-- A rebuild walks every record: M.OurItems does it at once, M.OurItemsStep in slices for a caller that must not hold
-- a frame (the deal walks).
local ours, building
local OURS_CHUNK = 512 -- records between two looks at the clock of a sliced build

-- A rebuild's state: the record lists, pass 1 (names to item ids) then pass 2 (the items), at record i of list li.
local function newBuild(db, hour)
  local view = A.Archive.View(db, nil)
  return { db = db, v = A.Data.tradeVersion, hour = hour, cut30 = hour - 30 * 86400, pass = 1, li = 1, i = 1,
    lists = { view.sales or {}, view.purchases or {}, view.failures or {}, Q.PostingList(view, nil, true) },
    nameToID = {}, nameToVK = {}, map = {}, order = {} }
end

local function nameIDs(nameToID, nameToVK, list, from, to)
  for i = from, to do
    local r = list[i]
    local id = recItemID(r)
    if id and r.itemName then
      nameToID[r.itemName] = id
      if r.vk then nameToVK[r.itemName] = r.vk end
    end
  end
end

local function items(b, li, list, from, to)
  local map, order, nameToID, nameToVK, cut30 = b.map, b.order, b.nameToID, b.nameToVK, b.cut30
  for i = from, to do
    local r = list[i]
    local id = recItemID(r)
    local vk = r.vk
    if not id and r.itemName then id, vk = nameToID[r.itemName], nameToVK[r.itemName] end
    local key = vk or (id and tostring(id)) or (r.itemName and ("n:" .. r.itemName))
    if key then
      local it = map[key]
      if not it then
        it = { key = key, itemID = id, vk = vk, name = r.itemName, link = r.link, sold30 = 0, lastT = 0 }
        map[key] = it; order[#order + 1] = it
      end
      it.name = it.name or r.itemName
      it.link = it.link or r.link
      if (r.t or 0) > it.lastT then it.lastT = r.t end
      if li == 1 and (r.t or 0) >= cut30 then it.sold30 = it.sold30 + (r.qty or 0) end
    end
  end
end

-- Work on b until stop() (asked every OURS_CHUNK records; nil: never) says the slice is spent. True when b is done.
local function runBuild(b, stop)
  local lists = b.lists
  while b.pass <= 2 do
    local list = lists[b.li]
    if not list then
      b.pass, b.li, b.i = b.pass + 1, 1, 1
    else
      local len = #list
      while b.i <= len do
        local to = math.min(len, b.i + OURS_CHUNK - 1)
        if b.pass == 1 then nameIDs(b.nameToID, b.nameToVK, list, b.i, to) else items(b, b.li, list, b.i, to) end
        b.i = to + 1
        if stop and stop() then return false end
      end
      b.li, b.i = b.li + 1, 1
    end
  end
  return true
end

local function current(c, db, hour) return c and c.db == db and c.v == A.Data.tradeVersion and c.hour == hour end

-- Run the build under way for db at this hour and trade version, else a new one (a record arriving between two slices
-- starts it over: the lists moved under it); it stays in `building` only while unfinished, so an error drops it.
-- True when it is done and cached.
local function advance(db, hour, stop)
  local b = building
  if not current(b, db, hour) then b = newBuild(db, hour) end
  building = nil
  if not runBuild(b, stop) then building = b; return false end
  ours = { db = b.db, v = b.v, hour = b.hour, map = b.map, order = b.order }
  return true
end

function M.OurItems(db, now)
  local hour = now - now % 3600
  if not current(ours, db, hour) then advance(db, hour) end
  return ours.map, ours.order
end

-- Fills the itemID of item rows (Query.Items) that have none, by the name of an item we have records for: a sale taken
-- from the mail has only a name (Recorder/Mail.lua). Stats > By item and Categories both use it, so they agree.
function M.FillItemIDs(db, now, rows)
  local byName
  for _, r in ipairs(rows) do
    if not r.itemID then
      if not byName then
        byName = {}
        for _, it in ipairs(select(2, M.OurItems(db, now))) do
          if it.itemID and it.name then byName[it.name] = it.itemID end
        end
      end
      r.itemID = byName[r.itemName]
    end
  end
  return rows
end

-- M.OurItems when it is cached (map, order), else nil: it never builds.
function M.OurItemsReady(db, now)
  local c = ours
  if current(c, db, now - now % 3600) then return c.map, c.order end
end

-- One slice of M.OurItems: map, order once it is built (cached from then on), else nil. stop() says when the slice is
-- spent; at least one chunk of records is done per call.
function M.OurItemsStep(db, now, stop)
  local hour = now - now % 3600
  if not current(ours, db, hour) and not advance(db, hour, stop) then return nil end
  return ours.map, ours.order
end

-- Top n item keys by units sold in the last 30 days (only items that sold).
function M.DefaultWatchlist(db, now, n)
  local _, order = M.OurItems(db, now)
  local list = {}
  for _, it in ipairs(order) do if it.sold30 > 0 then list[#list + 1] = it end end
  table.sort(list, function(a, b)
    if a.sold30 ~= b.sold30 then return a.sold30 > b.sold30 end
    if a.lastT ~= b.lastT then return a.lastT > b.lastT end
    return a.key < b.key
  end)
  local out = {}
  for i = 1, math.min(n or 10, #list) do out[i] = list[i].key end
  return out
end

-- The watchlist lives in groups; Ledger/Watch.lua owns settings.watchGroups. Readers take the pinned keys
-- from WatchItems; pins and groups change only through A.Watch.

-- Flat union of every group's keys, in group order (A.Watch.All).
function M.WatchItems(settings)
  if type(settings) ~= "table" then return {} end
  return A.Watch.All(settings)
end

-- Copy of the Ungrouped group's keys (A.Watch.Items).
function M.UngroupedItems(settings)
  return A.Watch.Items(settings, A.Watch.UNGROUPED)
end

-- Saved watchlist (flat), or the default when nothing is pinned.
function M.Watchlist(settings, db, now)
  local w = M.WatchItems(settings)
  if #w > 0 then return w, false end
  return M.DefaultWatchlist(db, now, 10), true
end

-- Pin or unpin key. An empty watchlist starts from the default list. Returns true if now pinned.
function M.TogglePin(settings, key, db, now)
  local W = A.Watch
  if #W.All(settings) == 0 then
    for _, k in ipairs(M.DefaultWatchlist(db, now, 10)) do W.Add(settings, k) end
  end
  if W.GroupOf(settings, key) then W.Remove(settings, key); return false end
  W.Add(settings, key)
  return true
end

-- Pins key into the group (an empty watchlist starts from the default list first, as TogglePin does). A key
-- already watched moves to that group.
function M.PinTo(settings, key, groupId, db, now)
  local W = A.Watch
  if #W.All(settings) == 0 then
    for _, k in ipairs(M.DefaultWatchlist(db, now, 10)) do W.Add(settings, k) end
  end
  return W.Add(settings, key, groupId)
end

function M.IsPinned(list, key)
  for _, k in ipairs(list) do if k == key then return true end end
  return false
end

-- Does one of our records belong to the item? Ids decide when both sides have one, else names. A version of an item
-- (rec.vk, item.vk) is an item of its own: the plain item (vk nil) takes no version's records and the other way round.
function M.RecMatches(r, item, baseName)
  local id = recItemID(r)
  if id and item.itemID then return id == item.itemID and r.vk == item.vk end
  local name = baseName or item.name
  return name ~= nil and r.itemName == name
end

-- Per-list record index for ItemRecords, valid for one trade version and list length: records by
-- identity (the version's vk, else the item id), by name, and the ones without any item id by name. Built in one pass, so looking up an
-- item costs its own records, not the whole list.
local indexes = setmetatable({}, { __mode = "k" })
local function indexOf(list)
  local n, v = #list, A.Data.tradeVersion
  local ix = indexes[list]
  if ix and ix.v == v and ix.n == n then return ix end
  local byID, byName, noID = {}, {}, {}
  for i = 1, n do
    local r = list[i]
    local id = recItemID(r)
    local name = r.itemName
    if id then
      local k = r.vk or id
      local l = byID[k]
      if l then l[#l + 1] = r else byID[k] = { r } end
    end
    if name then
      local l = byName[name]
      if l then l[#l + 1] = r else byName[name] = { r } end
      if not id then
        l = noID[name]
        if l then l[#l + 1] = r else noID[name] = { r } end
      end
    end
  end
  ix = { v = v, n = n, list = list, byID = byID, byName = byName, noID = noID }
  indexes[list] = ix
  return ix
end

-- Position of every record in the indexed list (built on first use), to merge record sets back into list order.
local function positions(ix)
  if not ix.pos then
    ix.pos = {}
    for i = 1, ix.n do ix.pos[ix.list[i]] = i end
  end
  return ix.pos
end

-- The record index of a trade list and its positions, for Results.StopOf.
M.IndexOf, M.Positions = indexOf, positions

-- Records of list that RecMatches the item, in list order (unfiltered by time or character).
local function matching(list, item, name)
  local ix = indexOf(list)
  if not item.itemID then
    return name ~= nil and ix.byName[name] or {}
  end
  local a, b = ix.byID[item.vk or item.itemID], name ~= nil and ix.noID[name] or nil
  if not b then return a or {} end
  if not a then return b end
  local pos = positions(ix)
  local out = {}
  for i = 1, #a do out[i] = a[i] end
  for i = 1, #b do out[#out + 1] = b[i] end
  table.sort(out, function(x, y) return pos[x] < pos[y] end)
  return out
end

-- Our records for an item at or after startT: { sales, purchases, failures }. char (nil = every character not
-- ignored) and extra (realm, AH, faction as Query.Filter) narrow them as the page's Filters do.
function M.ItemRecords(db, item, startT, baseName, char, extra)
  db = A.Archive.View(db, startT)
  local name = baseName or item.name
  local match = Q.Matcher(extra)
  local function pick(list)
    local out = {}
    for _, r in ipairs(matching(list or {}, item, name)) do
      if (not startT or (r.t or 0) >= startT) and (char and r.char == char or not char and not Q.IsIgnored(r.char))
        and (not match or match(r)) then
        out[#out + 1] = r
      end
    end
    return out
  end
  return { sales = pick(db.sales), purchases = pick(db.purchases), failures = pick(db.failures) }
end

-- Our postings of an item at or after startT (imported Auctionator posts included), in time order.
function M.ItemPostings(db, item, startT, baseName)
  local out = {}
  for _, p in ipairs(matching(Q.PostingList(db, startT, true), item, baseName or item.name)) do
    if (not startT or (p.t or 0) >= startT) and not Q.IsIgnored(p.char) then out[#out + 1] = p end
  end
  return out
end

-- Footer numbers for an item (records already filtered by item and range). net = gross - cut - deposits lost -
-- cancel fees (the item's share of Query.Totals' net, purchases left out).
function M.ItemStats(recs)
  local S = { soldQty = 0, gross = 0, cut = 0, depositLost = 0, cancelFees = 0, boughtQty = 0, spent = 0, lostQty = 0,
    expiredQty = 0 }
  local last
  for _, r in ipairs(recs.sales) do
    S.soldQty = S.soldQty + (r.qty or 0); S.gross = S.gross + (r.gross or 0); S.cut = S.cut + (r.cut or 0)
    if not last or (r.t or 0) > (last.t or 0) then last = r end
  end
  for _, r in ipairs(recs.purchases) do
    S.boughtQty = S.boughtQty + (r.qty or 0); S.spent = S.spent + (r.price or 0)
  end
  for _, r in ipairs(recs.failures) do
    S.lostQty = S.lostQty + (r.qty or 0); S.depositLost = S.depositLost + (r.depositLost or 0)
    if r.kind ~= "cancelled" then S.expiredQty = S.expiredQty + (r.qty or 0) else S.cancelFees = S.cancelFees + (r.fee or 0) end
  end
  S.avgSell = S.soldQty > 0 and math.floor(S.gross / S.soldQty) or nil
  S.avgBuy = S.boughtQty > 0 and math.floor(S.spent / S.boughtQty) or nil
  S.saleRate = A.Rate.SaleRate(S.soldQty, S.expiredQty)
  S.net = S.gross - S.cut - S.depositLost - S.cancelFees
  S.hasTrades = S.soldQty > 0 or S.boughtQty > 0 or S.lostQty > 0
  if last then
    local q = last.qty or 0
    S.lastT = last.t
    S.lastUnit = q > 0 and math.floor((last.gross or 0) / q) or (last.gross or 0)
  end
  return S
end

-- ## Series -------------------------------------------------------------------

-- history: oldest-first { day, t, low, high, available }. recs: ItemRecords result.
-- Returns points sorted by day: { day, t, low, high, available, sells, buys, soldQty, lostQty,
-- boughtQty, open, close, samples }. low/high/available are nil on days we only traded.
-- candles: [day] = {o,h,l,c,n,a} for this item; with n >= 2 open/close/high/low/samples come from it.
-- p.value is the line-chart price: close when we have a candle, else the daily low.
-- weeks (optional): [weekStart] = {o,h,l,c,n,a} rolled-up candles older than the daily window; each
-- becomes one point on its first day (p.weekly = true) unless a daily candle exists for that day.
function M.Series(history, recs, startT, day0, candles, weeks)
  day0 = day0 or M.Day0()
  local byDay, days = {}, {}
  local function point(day)
    local p = byDay[day]
    if not p then
      p = { day = day, t = M.DayStart(day, day0), sells = {}, buys = {}, soldQty = 0, lostQty = 0, boughtQty = 0 }
      byDay[day] = p; days[#days + 1] = day
    end
    return p
  end
  for _, h in ipairs(history or {}) do
    if not startT or h.t >= startT then
      local p = point(h.day)
      p.low, p.high, p.available = h.low, h.high, h.available
    end
  end
  for ws, w in pairs(weeks or {}) do
    if w.c and not (candles and candles[ws]) and (not startT or M.DayStart(ws + 6, day0) >= startT) then
      local p = point(ws)
      p.open, p.close, p.high, p.low, p.samples = w.o, w.c, w.h, w.l, w.n
      p.available = w.a or p.available
      p.weekly = true
    end
  end
  -- Our own candles (Recorder/Prices) win over Auctionator's low/high when n >= 2.
  for day, c in pairs(candles or {}) do
    if c.n and c.n >= 2 and (not startT or M.DayStart(day, day0) >= startT) then
      local p = point(day)
      p.open, p.close, p.high, p.low, p.samples = c.o, c.c, c.h, c.l, c.n
      p.available = c.a or p.available
    end
  end
  recs = recs or {}
  for _, r in ipairs(recs.sales or {}) do
    if r.t and (not startT or r.t >= startT) then
      local p, q = point(M.DayOf(r.t, day0)), r.qty or 0
      p.soldQty = p.soldQty + q
      p.sells[#p.sells + 1] = { qty = q, unit = q > 0 and math.floor((r.gross or 0) / q) or (r.gross or 0), t = r.t }
    end
  end
  for _, r in ipairs(recs.purchases or {}) do
    if r.t and (not startT or r.t >= startT) then
      local p, q = point(M.DayOf(r.t, day0)), r.qty or 0
      p.boughtQty = p.boughtQty + q
      p.buys[#p.buys + 1] = { qty = q, unit = q > 0 and math.floor((r.price or 0) / q) or (r.price or 0), t = r.t }
    end
  end
  for _, r in ipairs(recs.failures or {}) do
    if r.t and (not startT or r.t >= startT) then
      local p = point(M.DayOf(r.t, day0))
      p.lostQty = p.lostQty + (r.qty or 0)
    end
  end
  table.sort(days)
  local out, priced = {}, 0
  for i, d in ipairs(days) do
    out[i] = byDay[d]
    byDay[d].value = byDay[d].close or byDay[d].low
    if byDay[d].low then priced = priced + 1 end
  end
  return out, priced
end

-- First vs last priced point (field "low" by default): { first, last, diff, pct } or nil.
function M.Change(points, field)
  field = field or "low"
  local first, last
  for _, p in ipairs(points or {}) do
    local v = p[field]
    if v then
      if not first then first = v end
      last = v
    end
  end
  if not first then return nil end
  local diff = last - first
  return { first = first, last = last, diff = diff, pct = first > 0 and diff / first * 100 or nil }
end

-- Same from a history array limited to startT (used for watchlist rows).
function M.HistoryChange(history, startT)
  local pts = {}
  for _, h in ipairs(history or {}) do
    if not startT or h.t >= startT then pts[#pts + 1] = h end
  end
  return M.Change(pts, "low"), pts
end

-- The ranges of a day or less. Auctionator keeps one price a day, at the start of the day, so the price of yesterday
-- lies before the start of 1d (now - 86400) and at most today's is in range: they read the 24h change (Change24h).
M.DAY_RANGES = { session = true, today = true, ["1d"] = true }

-- The change of one item over a range, the one rule behind the Trend column, the item header and the watch groups'
-- percent. range is the range's key and startT its start (Q.RangeStart; nil for all history). A day range reads
-- Change24h; any other the change from startT (HistoryChange), but only with two priced days at or after it: one
-- day is no change, and a 0% for it would pass as one. Returns { first, last, diff, pct } or nil.
function M.RangeChange(history, range, startT)
  if M.DAY_RANGES[range] then return M.Change24h(history) end
  local change, pts = M.HistoryChange(history, startT)
  if #pts < 2 then return nil end
  return change
end

-- Latest priced day vs the day before it (only when they are at most 3 days apart): the
-- watchlist's "24h" change. history is oldest-first { day, low }. Returns { first, last, diff, pct } or nil.
function M.Change24h(history)
  local n = history and #history or 0
  if n < 2 then return nil end
  local last, prev = history[n], history[n - 1]
  if not (last.low and prev.low) or last.day - prev.day > 3 then return nil end
  local diff = last.low - prev.low
  return { first = prev.low, last = last.low, diff = diff, pct = prev.low > 0 and diff / prev.low * 100 or nil }
end

-- Change of a set of items as one basket: the summed last prices against the summed first prices of the
-- keys whose changeOf(key) gives a { first, last } (RangeChange for the watch group rows); other keys are left
-- out. Returns { first, last, diff, pct } or nil when no key has a change.
function M.SumChange(keys, changeOf)
  local first, last = 0, 0
  for _, k in ipairs(keys) do
    local c = changeOf(k)
    if c then first, last = first + c.first, last + c.last end
  end
  if first <= 0 then return nil end
  local diff = last - first
  return { first = first, last = last, diff = diff, pct = diff / first * 100 }
end

-- Header stats over charted points (Market.Series output): high and low of the range, average
-- listed quantity per priced day, units sold per day (over the range length, or the span of the
-- points for "All"). Each field nil when unknown.
function M.RangeStats(points, startT, now)
  local hi, lo, supply, nSupply, sold, first, last = nil, nil, 0, 0, 0, nil, nil
  for _, p in ipairs(points or {}) do
    if p.high then hi = math.max(hi or p.high, p.high) end
    if p.low then lo = math.min(lo or p.low, p.low) end
    if p.available then supply = supply + p.available; nSupply = nSupply + 1 end
    sold = sold + (p.soldQty or 0)
    first = first or p.day; last = p.day
  end
  local days
  if startT and now then days = math.max(1, math.floor((now - startT) / 86400 + 0.5))
  elseif first then days = last - first + 1 end
  return { high = hi, low = lo, avgSupply = nSupply > 0 and supply / nSupply or nil,
    soldPerDay = (days and first) and sold / days or nil }
end

function M.PctText(pct)
  if not pct then return "" end
  return string.format("%s%.1f%%", pct > 0 and "+" or "", pct)
end

-- ## Market value ---------------------------------------------------------------

-- A trade's price is one data point in a volatile market, so "what is it worth" is a robust
-- statistic: the median of the daily closes over the last VALUE_DAYS days. A day's close is our
-- own recorder candle's close when we have one, else Auctionator's daily low. With fewer than
-- VALUE_MIN_DAYS such days the value falls back to Auctionator's current price. A price that stepped
-- (FAL-645) is the median of the step's days instead: see stepRun.
M.VALUE_DAYS = 14
M.VALUE_MIN_DAYS = 3
M.VALUE_STEP = 0.6 -- a close under VALUE_STEP x, or over 1 / VALUE_STEP x, the window's median is a step's
M.VALUE_STEP_LISTED = 5 -- units listed on each of a step down's latest days (DealMath.MIN_VOLUME)

local function medianOf(list)
  local n = #list
  if n == 0 then return nil end
  table.sort(list)
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- The closes of a price step, or nil. closes: oldest first; listed[i]: the units listed on closes[i]'s day, or nil.
-- The latest VALUE_MIN_DAYS priced days all under VALUE_STEP x the median of the window's closes, or all over
-- 1 / VALUE_STEP x it, are a step (with at least VALUE_MIN_DAYS days before them); it runs back over the days on the
-- same side. One or two odd days are not one, so a spike keeps the median, but a price that moved and held is the
-- price from its third day rather than after a week. A day's close can be one listing's price, so a step down also
-- needs VALUE_STEP_LISTED units listed on each of those latest days: on a thinner market one cheap listing left
-- unsold would read as the new price. A step up needs no count: the low rose past every cheaper listing.
local function stepRun(closes, listed)
  local n, k = #closes, M.VALUE_MIN_DAYS
  if n < 2 * k then return nil end
  local all = {}
  for i = 1, n do all[i] = closes[i] end
  local ref = medianOf(all) -- sorts its list: closes keep their day order
  if not (ref > 0) then return nil end
  local lo, hi = ref * M.VALUE_STEP, ref / M.VALUE_STEP
  local down = closes[n] < lo
  if not (down or closes[n] > hi) then return nil end
  if down then
    for j = n - k + 1, n do
      if not ((listed[j] or 0) >= M.VALUE_STEP_LISTED) then return nil end
    end
  end
  local i = n
  while i >= 1 and ((down and closes[i] < lo) or (not down and closes[i] > hi)) do i = i - 1 end
  if n - i < k then return nil end
  local run = {}
  for j = i + 1, n do run[#run + 1] = closes[j] end
  return run
end

-- history: oldest-first { day, low, available } (Auctionator). candles: [day] = {c, a, ...} or nil.
-- current: Auctionator's current price or nil. Returns
-- { value (copper, nil when nothing is known), source ("median" | "current" | "thin"), days (days of data),
--   volatility (median absolute deviation of the closes the value rests on, as % of the value; nil under VALUE_MIN_DAYS),
--   volume (median listed quantity per day, nil without data) }.
function M.ComputeValue(history, candles, current, now, day0)
  day0 = day0 or M.Day0()
  local today = M.DayOf(now, day0)
  local from = today - M.VALUE_DAYS + 1
  local byDay = {}
  for _, h in ipairs(history or {}) do
    if h.day and h.day >= from and h.day <= today and h.low then
      byDay[h.day] = { close = h.low, avail = h.available }
    end
  end
  if candles then
    for day = from, today do -- the window only: candles hold months of days
      local c = candles[day]
      if c and c.c then
        local e = byDay[day] or {}
        e.close = c.c
        e.avail = c.a or e.avail
        byDay[day] = e
      end
    end
  end
  local closes, listed, avails = {}, {}, {}
  for day = from, today do -- oldest first: a step is read from the latest days
    local e = byDay[day]
    if e then
      closes[#closes + 1] = e.close
      listed[#closes] = e.avail
      if e.avail then avails[#avails + 1] = e.avail end
    end
  end
  local R = { days = #closes, volume = medianOf(avails) }
  if R.days >= M.VALUE_MIN_DAYS then
    local used = stepRun(closes, listed) or closes
    R.value = math.floor(medianOf(used))
    R.source = "median"
    local dev = {}
    for _, c in ipairs(used) do dev[#dev + 1] = math.abs(c - R.value) end
    if R.value > 0 then R.volatility = medianOf(dev) / R.value * 100 end
  elseif type(current) == "number" and current > 0 then
    R.value, R.source = math.floor(current), "current"
  elseif R.days > 0 then
    R.value, R.source = math.floor(medianOf(closes)), "thin"
  end
  return R
end

-- The usual price (FAL-567): the mean of the daily lows over the last USUAL_DAYS days, a longer memory than the
-- market value's 14-day median, so a price that sank lately still reads what the item normally fetches. Needs
-- USUAL_MIN_DAYS days with a low.
M.USUAL_DAYS = 60
M.USUAL_MIN_DAYS = 7

-- history: { day, low } entries. Returns the mean low in copper (floored), nil under USUAL_MIN_DAYS days with a low.
function M.MeanLow(history)
  local sum, n = 0, 0
  for _, h in ipairs(history or {}) do
    if type(h.low) == "number" and h.low > 0 then sum, n = sum + h.low, n + 1 end
  end
  if n < M.USUAL_MIN_DAYS then return nil end
  return math.floor(sum / n)
end

-- Word and colour token for a volatility percentage.
function M.VolatilityLabel(pct)
  if not pct then return nil end
  if pct < 5 then return L["steady"], "green" end
  if pct < 15 then return L["moderate"], "orange" end
  return L["volatile"], "red"
end

-- Current Auctionator price for an item key (plain items through the id API, other keys by db key).
function M.CurrentPrice(key)
  local H = A.History
  if not H then return nil end
  local d = M.ParseKey(key)
  return H.HomePrice(d.kind == "item" and d.itemID or nil, key)
end

-- Auctionator's current price of an item key at an AH: the home price (M.CurrentPrice) at the faction AH; at Blackwater
-- (ah = "blackwater") only while it is the neutral AH (Auctionator keeps no Blackwater prices), else nil.
function M.CurrentAt(key, ah)
  if ah ~= "blackwater" then return M.CurrentPrice(key) end
  local H = A.History
  if not H then return nil end
  local cur, neutral
  local d = M.ParseKey(key)
  if d.kind == "item" and H.Current then cur, neutral = H.Current(d.itemID) end
  if not cur and H.PriceByKey then cur, neutral = H.PriceByKey(key) end
  return neutral and cur or nil
end

-- The high of the newest day an item key has a price on at an AH, nil without one: Auctionator's (History.LastDay) at the
-- faction AH, our newest Blackwater candle's at Blackwater (ah = "blackwater"). The sell verdict's price today never stays
-- above it (Verdict.Compute, FAL-701).
function M.LastHighAt(key, ah, db)
  key = tostring(key)
  if ah ~= "blackwater" then
    local H = A.History
    if not (H and H.LastDay) then return nil end
    local _, high = H.LastDay(key)
    return high
  end
  local last, c
  for day, x in pairs(((db or A.DB.Get()).candlesBW or {})[key] or {}) do
    if type(day) == "number" and type(x) == "table" and (not last or day > last) then last, c = day, x end
  end
  return c and (c.h or c.c) or nil
end

-- ValueOf's results: valid while the db and Auctionator's data and our candles (History.Stamp) stay, each for a
-- minute of `now`. Records do not change a value.
local valueCache, valueDB, valueStamp = {}, nil, nil
local VALUE_TTL = 60

-- ComputeValue for an item key with the game's data, cached for a minute of `now`. ah = "blackwater" values it at
-- the Blackwater AH: our Blackwater candles (db.candlesBW) and Auctionator's current price only while it is the
-- neutral one (Auctionator keeps no Blackwater history); anything else = the home AH (Auctionator history, our
-- home candles, History.HomePrice). Returns the result table (value nil when the item has no price there).
function M.ValueOf(key, now, db, ah)
  key = tostring(key)
  now = now or time()
  db = db or A.DB.Get()
  local H = A.History
  local stamp = H and H.Stamp() or 0
  if db ~= valueDB or stamp ~= valueStamp then valueCache, valueDB, valueStamp = {}, db, stamp end
  local bw = ah == "blackwater"
  local ck = bw and ("bw|" .. key) or key -- one entry per AH: faction and Blackwater values never collide
  local e = valueCache[ck]
  if e and now >= e.t and now - e.t < VALUE_TTL then return e.v end
  local v
  if bw then
    v = M.ComputeValue(nil, (db.candlesBW or {})[key], M.CurrentAt(key, ah), now, M.Day0())
  else
    v = M.ComputeValue(H and H.History(key, M.DayOf(now, M.Day0()) - M.VALUE_DAYS + 1) or {}, (db.candles or {})[key],
      M.CurrentAt(key, ah), now, M.Day0())
  end
  valueCache[ck] = { t = now, v = v }
  return v
end

-- The usual price of an item key at an AH (MeanLow of its last USUAL_DAYS days), or nil.
function M.UsualPrice(key, now, db, ah)
  return M.MeanLow(M.History(key, ah, db, M.DayOf(now, M.Day0()) - M.USUAL_DAYS + 1))
end

-- ## The Market page at one AH (FAL-550) ---------------------------------------------------------------------------
-- The page shows your faction's AH (Auctionator's prices and history, our home candles) or Blackwater (only our
-- Blackwater candles, and Auctionator's current price while it is the neutral one). ah = "blackwater" picks the
-- second; anything else is the first.

-- The daily prices of an item key at an AH, oldest first, as History.History gives them ({ day, t, low, high,
-- available }). Blackwater's come from our candles of it: a day's low and high when the candle has several samples, else
-- its one close. Days before fromDay are left out.
function M.History(key, ah, db, fromDay)
  if ah ~= "blackwater" then return A.History.History(key, fromDay) end
  db, key = db or A.DB.Get(), tostring(key)
  local out, candles = {}, (db.candlesBW or {})[key] or {}
  for day, c in pairs(candles) do
    if type(day) == "number" and c.c and (not fromDay or day >= fromDay) then
      out[#out + 1] = { day = day, t = M.DayStart(day), low = c.l or c.c, high = c.h or c.c, available = c.a }
    end
  end
  -- the weeks our older candles were rolled into (the chart draws them, so the Trend and Change follow): one point on
  -- the week's first day, unless a day candle of that day is there
  for ws, w in pairs((db.weeksBW or {})[key] or {}) do
    if type(ws) == "number" and w.c and not candles[ws] and (not fromDay or ws >= fromDay) then
      out[#out + 1] = { day = ws, t = M.DayStart(ws), low = w.l or w.c, high = w.h or w.c, available = w.a }
    end
  end
  table.sort(out, function(a, b) return a.day < b.day end)
  return out
end

-- extra (Query.Filter's: realm, AH, faction, tags) narrowed to the AH the Market page reads: Blackwater keeps only its
-- records; your faction's AH keeps the picked AH filter and drops the Blackwater ones (records without an AH stay: they
-- are unknown, not Blackwater). Returns a new table; extra is left as it was.
function M.ScopeAH(extra, ah)
  local x = {}
  for k, v in pairs(extra or {}) do x[k] = v end
  if ah == "blackwater" then
    x.ah, x.faction = "blackwater", nil
  else
    if x.ah == "blackwater" then x.ah = nil end
    local prev = x.tagMatch
    x.tagMatch = function(r) return r.ah ~= "blackwater" and (not prev or prev(r)) end
  end
  return x
end

-- What the Market page draws of one item at an AH: { history (M.History), candles and weeks (our own, by day and by
-- week, for M.Series), price (copper now, nil without one), age (days; nil unknown) }. item: a descriptor (key, itemID,
-- kind). The price at Blackwater is DEDeals.PriceAt: Auctionator's while the neutral AH is open, else our latest close.
function M.AHData(item, ah, db, now)
  db = db or A.DB.Get()
  local key = item.key
  if ah == "blackwater" then
    local price, age = A.DEDeals.PriceAt(key, "blackwater", db, now or time(), item)
    return { history = M.History(key, ah, db), candles = (db.candlesBW or {})[key], weeks = (db.weeksBW or {})[key],
      price = price, age = age }
  end
  return { history = M.History(key, ah, db), candles = (db.candles or {})[key], weeks = (db.weeks or {})[key],
    price = A.History.HomePrice(item.itemID and item.kind == "item" and item.itemID or nil, key) }
end

-- Fair price of an item id in copper at an AH kind (nil = home), or nil: what stock value and crafts use.
function M.FairPrice(itemID, now, ah)
  if not itemID then return nil end
  return M.ValueOf(tostring(itemID), now, nil, ah).value
end

-- What to price one version of an item by (FAL-358, FAL-539): its version key (a random-suffix version, "gr:<id>:<suffix>")
-- whether or not Auctionator has prices for it, else the item id itself. Each version is an item of its own: one without
-- prices has none, never the item id's. vkey is the version key a record or snapshot kept (History.VersionKey), nil for
-- none. The valueOf / priceOf callbacks of the held stock, Flips, Results and Capture take either and price a key string
-- by that key, an id by the item id.
function M.PriceKey(itemID, vkey)
  local H = A.History
  if vkey and H and H.PriceKey then
    local k = H.PriceKey(itemID, vkey)
    if k ~= tostring(itemID) then return k end
  end
  return itemID
end

-- M.PriceKey of the version a link names (History.VersionKey); the item id without a link.
function M.LinkPriceKey(itemID, link)
  local H = A.History
  return M.PriceKey(itemID, link and H and H.VersionKey and H.VersionKey(link))
end

-- Value after the cut: value - floor(value x cut), the sale's own rounding, the one every after-cut figure uses
-- (Sniper profit, Sells for, stock value). The cut is `cut` when given (a fraction), else that of the AH kind
-- (nil = faction).
function M.AfterCut(value, ah, cut)
  if not value then return nil end
  return value - math.floor(value * (cut or A.Util.Cut(ah)))
end

-- The least profit (copper) a deal needs to be listed: settings.dealMinProfit, 0 = every deal. The Sniper buy list
-- counts a listing's whole quantity, Crafts one craft, Disenchant, Vendor and Blackwater one item.
-- settings: the settings table (default the saved one).
function M.MinDealProfit(settings)
  settings = settings or (A.DB and A.DB.ready and A.DB.Get().settings)
  local v = settings and settings.dealMinProfit
  return type(v) == "number" and v >= 1 and v < 1e12 and math.floor(v) or 0
end

-- The vendor price of a plain item Auctionator has never priced (FAL-475): no current price and no history at all, not
-- just none today; else nil. Whole, with no AH cut. A gear or variant key has none. list = the key's History.History
-- when the caller has read it. HeldValue and HeldPrices both fall back to it, so Stock, Held stock and the recorded net
-- worth agree on such an item.
function M.VendorOnlyPrice(key, list)
  local H = A.History
  if not (H and H.VendorPrice) then return nil end
  local d = M.ParseKey(key)
  if d.kind ~= "item" or M.CurrentPrice(key) then return nil end
  local v = H.VendorPrice(d.itemID)
  if not (v and v > 0) then return nil end
  list = list or H.History(key) or {}
  return #list == 0 and v or nil
end

-- What one unit of an item key is worth to you held: its market value (ValueOf) after the faction AH
-- cut, else the vendor price of an item Auctionator has never priced (VendorOnlyPrice). Stock (Capital), the net worth
-- item columns and the recorded net worth use it. Nil without a price.
function M.HeldValue(key, now, db)
  local v = M.ValueOf(key, now, db).value
  if v and v > 0 then return M.AfterCut(v) end
  return M.VendorOnlyPrice(tostring(key))
end

-- How many days older than asked an old price may be: no priced day within it counts as no old price, so a 7d change
-- never compares with a price from months back.
M.HELD_STALE_DAYS = 2

-- The two price callbacks of Inventory.Storage (FAL-385): priceOf(key) = today's price of one unit after the faction AH
-- cut (Auctionator's current price), priceThenOf(key, days) = the price on the newest priced day at or before `days`
-- days ago and at most HELD_STALE_DAYS older (Auctionator's daily low, History.History), after the same cut. A plain
-- item Auctionator has never priced is worth its vendor price (M.VendorOnlyPrice; no AH cut), now and then, so its
-- change is 0; an item with a history but no price today stays unpriced. Nil without a price. key is a number or a key
-- string (M.PriceKey). Each key's lookups are made once per pair, so make a new pair per pass. Third result:
-- vendorOnly(key), the vendor price priceOf gives for an item never priced (nil otherwise), so a list can say so.
function M.HeldPrices(now)
  now = now or time()
  local H = A.History
  local today = M.DayOf(now, M.Day0())
  local hist, vendor, cur = {}, {}, {}
  -- Auctionator's current price of the key (false for none), read once per key.
  local function currentOf(key)
    local p = cur[key]
    if p == nil then
      p = M.CurrentPrice(key)
      p = p and p > 0 and p or false
      cur[key] = p
    end
    return p or nil
  end
  local function historyOf(key)
    local list = hist[key]
    if not list then list = H.History(key) or {}; hist[key] = list end
    return list
  end
  -- The key's vendor-only price (false for none), read once per key.
  local function vendorOf(key)
    local v = vendor[key]
    if v == nil then
      v = H and not currentOf(key) and M.VendorOnlyPrice(key, historyOf(key)) or false
      vendor[key] = v
    end
    return v or nil
  end
  local function priceOf(key)
    key = tostring(key)
    local p = currentOf(key)
    return p and M.AfterCut(p) or vendorOf(key)
  end
  local function priceThenOf(key, days)
    if not H then return nil end
    key = tostring(key)
    local v = vendorOf(key) -- valued at its vendor price now: the same price then
    if v then return v end
    local list = historyOf(key)
    local want, low = today - days, nil
    for i = #list, 1, -1 do
      local d = list[i].day
      if d <= want then
        if d >= want - M.HELD_STALE_DAYS then low = list[i].low end
        break
      end
    end
    return low and low > 0 and M.AfterCut(low) or nil
  end
  return priceOf, priceThenOf, function(key) return vendorOf(tostring(key)) end
end

-- ## Scaling ------------------------------------------------------------------

local function niceStep(raw)
  if raw <= 0 then return 1 end
  local e = 10 ^ math.floor(math.log10(raw))
  local f = raw / e
  local nf = f <= 1 and 1 or f <= 2 and 2 or f <= 5 and 5 or 10
  return nf * e
end
M.NiceStep = niceStep

-- Min/max with 5% padding, widened to a nice grid of n evenly spaced ticks (default 4).
-- Returns lo, hi, ticks (ascending). Data that is never negative stays at or above 0.
function M.Scale(vmin, vmax, n)
  if not vmin or not vmax then return nil end
  n = n or 4
  local steps = n - 1
  local span = vmax - vmin
  local pad = span > 0 and span * 0.05 or math.max(1, math.abs(vmax) * 0.05)
  local lo, hi = vmin - pad, vmax + pad
  if vmin >= 0 and lo < 0 then lo = 0 end
  local step = math.max(1, niceStep((hi - lo) / steps))
  for _ = 1, 30 do
    local start = math.floor(lo / step) * step
    if start + steps * step >= hi then
      local ticks = {}
      for i = 0, steps do ticks[#ticks + 1] = start + i * step end
      return start, start + steps * step, ticks
    end
    step = niceStep(step * 1.5)
  end
  return lo, hi, { lo, hi }
end

-- ## AH Gold Gains -------------------------------------------------------------

-- Bucket size of the profit curve for a range starting at startT: an hour when the range spans a day or less
-- (session, today, 1d: a single bar per day says nothing), else a day.
function M.CurveStep(startT, now)
  if startT and now - startT <= 86400 then return 3600 end
  return 86400
end

-- A curve point's date for an export: with the hour when the curve is hourly (step from M.CurveStep).
function M.CurveDate(t, step) return date(step < 86400 and "%Y-%m-%d %H:00" or "%Y-%m-%d", t) end

-- Daily net AH cash (In - Out, as Query.Totals defines them, cancel fees included) and its running sum from
-- startT (nil = first record) up to today. other (optional): Other records ({ t, amount }) counted in as well.
-- step (seconds, default a day): the bucket size; M.CurveStep picks an hour for a range of a day or less.
-- Returns points { day, t, inn, out, net, cum, ah, other } (ah / other: the bucket's net of each part; day is the
-- bucket number, t its start).
function M.NetSeries(db, startT, now, day0, other, step)
  day0 = day0 or M.Day0()
  step = step or 86400
  db = A.Archive.View(db, startT)
  local b = {}
  local first
  local function add(r, inn, out, isOther)
    if not r.t or (startT and r.t < startT) then return end
    local d = math.floor((r.t - day0) / step)
    local e = b[d]
    if not e then e = { inn = 0, out = 0, other = 0 }; b[d] = e end
    e.inn = e.inn + inn; e.out = e.out + out
    if isOther then e.other = e.other + inn - out end
    if not first or d < first then first = d end
  end
  for _, r in ipairs(db.sales or {}) do add(r, (r.gross or 0) + (r.depositBack or 0), r.cut or 0) end
  for _, r in ipairs(Q.PostingList(db, startT)) do add(r, 0, r.deposit or 0) end
  for _, r in ipairs(db.purchases or {}) do add(r, 0, r.price or 0) end
  for _, r in ipairs(db.failures or {}) do
    if r.kind == "cancelled" and (r.fee or 0) > 0 then add(r, 0, r.fee) end
  end
  for _, r in ipairs(other or {}) do
    local a = r.amount or 0
    add(r, a > 0 and a or 0, a < 0 and -a or 0, true)
  end
  if not first then return {} end
  local today = math.max(math.floor((now - day0) / step), first)
  first = math.max(first, today - math.floor(730 * 86400 / step))
  local out, cum = {}, 0
  for d = first, today do
    local e = b[d] or { inn = 0, out = 0, other = 0 }
    local net = e.inn - e.out
    cum = cum + net
    out[#out + 1] = { day = d, t = d * step + day0, inn = e.inn, out = e.out, net = net, cum = cum,
      ah = net - e.other, other = e.other }
  end
  return out
end

-- ## Search -------------------------------------------------------------------

-- Display name of a descriptor: base name, plus a variant suffix for gear keys.
-- nameOf(itemID) -> name|nil. Returns nil while the base name is unknown.
function M.DisplayName(item, nameOf)
  local base = item.name
  if not base and item.itemID and nameOf then base = nameOf(item.itemID) end
  if not base and item.kind == "pet" then base = L["Pet #%s"]:format(item.petID) end
  if not base then return nil end
  if item.kind == "gear" then
    if item.variantKind == "g" then return base .. " " .. L["(ilvl %s)"]:format(item.variant) end
    return base .. " " .. L["(variant %s)"]:format(item.variant)
  end
  return base
end

-- ## Search index ------------------------------------------------------------------

-- Bumped when an item name may have become known (a client load event, or M.NameOf learning one): the index then asks
-- again for the names it could not give before.
local nameEpoch = 0
local KEYS_TTL = 60 -- seconds an index trusts its key list even when the stamp has not moved
local KEYS_TTL_LOOSE = 5 -- the same while the stamp does not follow Auctionator's updates (H.Stamp's second value is false)

-- A per-session list of the db keys of a price database with the display name of each (and its lowercase), so a
-- search is one plain find per key instead of parsing every key and rebuilding its name. src:
--   keys()      iterator over the db keys (each once)
--   name(item)  display name of a ParseKey descriptor, nil while unknown
--   stamp()     optional: a value that changes when the key set may have (H.Stamp), and optionally false as a second
--               value when the stamp is not tracking updates, so the key list is trusted for less time
--   epoch()     optional: a number that changes when an unknown name may have become known
-- The list is rebuilt when the stamp moves or after KEYS_TTL seconds (KEYS_TTL_LOOSE without a tracking stamp) (keys that were there keep their names; only new
-- keys are named), and the unnamed items are asked again when the epoch moves.
function M.NewSearchIndex(src)
  return { src = src, keys = {}, names = {}, lows = {}, pend = {}, pendAt = {} }
end

local defaultIndex
-- The index over Auctionator's price database (A.History) with the game's item names.
function M.SearchIndex()
  if not defaultIndex then
    defaultIndex = M.NewSearchIndex({
      keys = function() return A.History.Keys() end,
      name = function(item) return M.DisplayName(item, M.NameOf) end,
      stamp = function() return A.History.Stamp() end,
      epoch = function() return nameEpoch end,
    })
  end
  return defaultIndex
end

local function rebuildIndex(ix, token, now)
  local src, keys, names, lows, pend = ix.src, ix.keys, ix.names, ix.lows, ix.pend
  local oldName, oldLow = {}, {}
  for i = 1, #keys do oldName[keys[i]] = names[i]; oldLow[keys[i]] = lows[i] end
  local retry = (src.epoch and src.epoch() or 0) ~= ix.epoch
  local nk, nn, nl, np, npa, n = {}, {}, {}, {}, {}, 0
  for key in src.keys() do
    n = n + 1
    nk[n] = key
    local name, low = oldName[key], oldLow[key]
    if name == nil or (name == false and retry) then
      name = src.name(M.ParseKey(key)) or false
      low = name and name:lower() or false
    end
    nn[n], nl[n] = name, low
    if not name then
      np[#np + 1] = key
      npa[#np] = n
    end
  end
  ix.keys, ix.names, ix.lows, ix.pend, ix.pendAt = nk, nn, nl, np, npa
  ix.token, ix.at, ix.epoch = token, now, src.epoch and src.epoch() or 0
end

local function renameIndex(ix)
  local src, names, lows, pend, pendAt = ix.src, ix.names, ix.lows, ix.pend, ix.pendAt
  local kept = 0
  for j = 1, #pend do
    local key, pos = pend[j], pendAt[j]
    local name = src.name(M.ParseKey(key))
    if name then
      names[pos], lows[pos] = name, name:lower()
    else
      kept = kept + 1
      pend[kept], pendAt[kept] = key, pos
    end
  end
  for j = #pend, kept + 1, -1 do pend[j], pendAt[j] = nil, nil end
  ix.epoch = src.epoch and src.epoch() or 0
end

local function syncIndex(ix)
  local src, now = ix.src, time()
  local token, follows
  if src.stamp then token, follows = src.stamp() end
  if not ix.at or token ~= ix.token or now - ix.at >= (follows == false and KEYS_TTL_LOOSE or KEYS_TTL) then
    rebuildIndex(ix, token, now)
  elseif src.epoch and src.epoch() ~= ix.epoch and #ix.pend > 0 then
    renameIndex(ix)
  end
end

-- ours: array of items (OurItems order). onMissing(item) is called for unnamed items. index: a M.NewSearchIndex
-- (default M.SearchIndex()) gives the other keys and every item's display name.
-- Matches names containing the query (min 2 chars) or item ids starting with it.
-- Rank: name starts with query, then our items, then name. Returns up to limit (default 50) items,
-- each a descriptor with .displayName set to the display name.
function M.Search(query, ours, limit, onMissing, index)
  local q = (query or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  limit = limit or 50
  if #q < 2 or limit < 1 then return {} end
  local ix = index or M.SearchIndex()
  syncIndex(ix)
  local idQuery = q:match("^%d+$")
  local find = string.find
  local seen, top = {}, {}
  -- top: the best `limit` candidates so far, ordered by rank, then name, then key; a candidate is built only when it gets in.
  -- wRank and wName: rank and name of the last one once the list is full.
  local wRank, wName
  local function add(rank, name, key, item)
    local n = #top
    if n >= limit then
      local w = top[n]
      if rank ~= w.rank then if rank > w.rank then return end
      elseif name ~= w.name then if name > w.name then return end
      elseif key >= w.key then return end
    end
    local lo, hi = 1, n
    while lo <= hi do
      local mid = math.floor((lo + hi) / 2)
      local b = top[mid]
      local before
      if rank ~= b.rank then before = rank < b.rank
      elseif name ~= b.name then before = name < b.name
      else before = key < b.key end
      if before then hi = mid - 1 else lo = mid + 1 end
    end
    table.insert(top, lo, { rank = rank, name = name, key = key, item = item })
    if n >= limit then top[n + 1] = nil end
    if #top >= limit then local w = top[#top]; wRank, wName = w.rank, w.name end
  end
  local nameFn = ix.src.name
  for _, item in ipairs(ours or {}) do
    local key = item.key
    if not seen[key] then
      seen[key] = true
      local name = nameFn(item)
      local rank
      if name then
        local at = name:lower():find(q, 1, true)
        if at then rank = at == 1 and 0 or 2 end
      elseif onMissing then
        onMissing(item)
      end
      if not rank and idQuery and key:find(q, 1, true) == 1 then rank = 4 end
      if rank then add(rank, name or key, key, item) end
    end
  end
  local keys, names, lows = ix.keys, ix.names, ix.lows
  for i = 1, #keys do
    local low, rank = lows[i], nil
    if low then
      local at = find(low, q, 1, true)
      if at then rank = at == 1 and 1 or 3 end
    end
    local key = keys[i]
    if not rank and idQuery and find(key, q, 1, true) == 1 then rank = 4 end
    if rank then
      local name = names[i] or key
      -- full buffer and clearly after its last candidate: skip without a call (a broad query matches every key)
      if not (wRank and (rank > wRank or (rank == wRank and name > wName))) and not seen[key] then add(rank, name, key) end
    end
  end
  if onMissing then
    for _, key in ipairs(ix.pend) do
      if not seen[key] then onMissing(M.ParseKey(key)) end
    end
  end
  local out = {}
  for i, c in ipairs(top) do
    local item
    if c.item then
      item = {}
      for k, v in pairs(c.item) do item[k] = v end
    else
      item = M.ParseKey(c.key)
    end
    item.displayName = c.name
    out[i] = item
  end
  return out
end

-- ## Item names (game side) ------------------------------------------------------

local names, requested = {}, {}
M.waiting = false  -- set when a name was requested; cleared by the view on refresh

-- Session-cached C_Item.GetItemNameByID.
function M.NameOf(itemID)
  local n = names[itemID]
  if n then return n end
  if C_Item and C_Item.GetItemNameByID then
    local ok, v = pcall(C_Item.GetItemNameByID, itemID)
    if ok and type(v) == "string" and v ~= "" then names[itemID] = v; nameEpoch = nameEpoch + 1; return v end
  end
  return nil
end

-- Item data arrived: the search index asks again for the names it was missing.
local function nameLoaded() nameEpoch = nameEpoch + 1 end
A.Events.Register("GET_ITEM_INFO_RECEIVED", nameLoaded)
A.Events.Register("ITEM_DATA_LOAD_RESULT", nameLoaded)

-- Ask the client to load an item once per session; the view refreshes on the load event. True when it asked just now,
-- false when the item was asked for before (or has no id).
function M.RequestName(itemID)
  if not itemID or requested[itemID] then return false end
  requested[itemID] = true
  if C_Item and C_Item.RequestLoadItemDataByID then
    if pcall(C_Item.RequestLoadItemDataByID, itemID) then M.waiting = true end
  end
  return true
end

-- Descriptor for an item key: our record when we have one (ours = OurItems map; a random-suffix version's entry has its
-- own name and link), else the parsed key. Adds displayName (nil while the name loads; a load is requested).
function M.Resolve(key, ours)
  local item = ours and ours[key]
  if item then
    local copy = {}
    for k, v in pairs(item) do copy[k] = v end
    item = copy
  else
    item = M.ParseKey(key)
    if item.variantKind == "g" then
      -- an item level version: borrow our record's link for the base item when we have one. A "gr:" version is an item
      -- of its own: the base item's link is another item's.
      local base = ours and ours[tostring(item.itemID)]
      if base then item.link = base.link end
    end
  end
  item.displayName = M.DisplayName(item, M.NameOf)
  if not item.displayName and item.itemID then M.RequestName(item.itemID) end
  return item
end

-- ## Gear variants (FAL-449) -------------------------------------------------------

-- Auctionator keeps one price entry per version of a piece of gear: "g:<id>:<item level>" for gear that scales with its
-- level, "gr:<id>:<suffix>" for random-suffix gear ("of the Bear"). Groups the keys of `keys` (an iterator) by item id:
-- map item id -> list of { key, kind ("g" | "gr"), variant (the key's last part), ilvl (g keys only) }, item level
-- versions first by level, then the suffix versions by suffix.
local function variantBefore(a, b)
  if a.kind ~= b.kind then return a.kind == "g" end
  if a.kind == "g" then
    if a.ilvl ~= b.ilvl then return (a.ilvl or math.huge) < (b.ilvl or math.huge) end
  else
    local x, y = tonumber(a.variant), tonumber(b.variant)
    if x and y and x ~= y then return x < y end
    if (x ~= nil) ~= (y ~= nil) then return x ~= nil end
  end
  return a.key < b.key
end

function M.GroupVariants(keys)
  local map = {}
  for key in keys do
    local pre, id, v = key:match("^(g[r]?):(%d+):(.+)$")
    if pre then
      id = tonumber(id)
      local list = map[id]
      if not list then list = {}; map[id] = list end
      list[#list + 1] = { key = key, kind = pre, variant = v, ilvl = pre == "g" and tonumber(v) or nil }
    end
  end
  for _, list in pairs(map) do table.sort(list, variantBefore) end
  return map
end

-- The versions Auctionator prices, by item id (see GroupVariants): one map built from the price database once and kept while
-- History.Stamp holds (a minute, or five seconds without a tracking stamp, as the search index). The map and its lists are
-- shared, callers must not change them. A caller that looks up many items takes the map once.
local variantMap, variantStamp, variantAt
local NO_VARIANTS = {}
function M.VariantMap()
  local H = A.History
  if not (H and H.Keys and H.Stamp) then return NO_VARIANTS end
  local stamp, follows = H.Stamp()
  local now = time()
  if not variantMap or stamp ~= variantStamp or now - variantAt >= (follows and KEYS_TTL or KEYS_TTL_LOOSE) then
    variantMap, variantStamp, variantAt = M.GroupVariants(H.Keys()), stamp, now
  end
  return variantMap
end

-- ## Item facts and the search filters (FAL-448) ----------------------------------

-- What the filters read of an item, cached per item id once known: class and subclass at once (GetItemInfoInstant, the
-- client knows them before the item loads), and once the item is in the client's cache its quality, item level and
-- required level (`full`). An item the client does not know is not cached, so a later call asks again. request: ask the
-- client to load a missing item (RequestName: once per item and session); the view refreshes when it arrives.
local facts = {}
function M.ItemFacts(itemID, request)
  if type(itemID) ~= "number" then return nil end
  local f = facts[itemID]
  if f and f.full then return f end
  if not f and C_Item and C_Item.GetItemInfoInstant then
    local ok, _, _, _, equip, _, class, sub = pcall(C_Item.GetItemInfoInstant, itemID)
    if ok and class then f = { class = class, sub = sub or 0, equip = equip } end
  end
  local info = C_Item and C_Item.GetItemInfo or GetItemInfo
  if info then
    local ok, name, _, quality, ilvl, req, _, _, _, equip, _, _, class, sub = pcall(info, itemID)
    if ok and name then
      f = f or (class and { class = class, sub = sub or 0, equip = equip }) or nil
      if f then f.quality, f.ilvl, f.req, f.full = quality or 1, ilvl or 0, req or 0, true end
    end
  end
  if f then facts[itemID] = f end
  if not (f and f.full) and request then M.RequestName(itemID) end
  return f
end

-- The item level a row stands for: a "g:<id>:<ilvl>" key names its own level, any other key has the item's.
function M.RowLevel(item, fact)
  if item.kind == "gear" and item.variantKind == "g" then return tonumber(item.variant) end
  local lvl = fact and fact.full and fact.ilvl
  return lvl and lvl > 0 and lvl or nil
end

-- What the Usable filter means: the character's level is at least the item's required level, and armor is a type the
-- class wears (cloth to plate by class, class-only shields, librams, idols, totems and sigils; cloaks and jewelry are for
-- everyone). Classic rules: warriors and paladins wear mail until HEAVY_ARMOR_LEVEL and plate from it, hunters and shamans
-- leather until then and mail from it. Weapons, professions and class-only items are not checked. who = { level, class
-- (the class file, "MAGE") }; a part that is nil is not checked (no level: the class's best type). fact = M.ItemFacts.
M.HEAVY_ARMOR_LEVEL = 40
local ARMOR_MAX = { WARRIOR = 4, PALADIN = 4, DEATHKNIGHT = 4, HUNTER = 3, SHAMAN = 3, EVOKER = 3, ROGUE = 2, DRUID = 2,
  MONK = 2, DEMONHUNTER = 2, PRIEST = 1, MAGE = 1, WARLOCK = 1 }
local ARMOR_BEFORE_HEAVY = { WARRIOR = 3, PALADIN = 3, HUNTER = 2, SHAMAN = 2 } -- the best type below HEAVY_ARMOR_LEVEL
local ARMOR_ONLY = { [6] = { WARRIOR = true, PALADIN = true, SHAMAN = true }, [7] = { PALADIN = true }, [8] = { DRUID = true },
  [9] = { SHAMAN = true }, [10] = { DEATHKNIGHT = true } }
function M.UsableBy(fact, who)
  if not (fact and who) then return false end
  if who.level and (fact.req or 0) > who.level then return false end
  if fact.class == 4 and fact.equip ~= "INVTYPE_CLOAK" and who.class then
    local sub = fact.sub
    if sub >= 1 and sub <= 4 then
      local max = ARMOR_MAX[who.class]
      if who.level and who.level < M.HEAVY_ARMOR_LEVEL and ARMOR_BEFORE_HEAVY[who.class] then max = ARMOR_BEFORE_HEAVY[who.class] end
      if max and sub > max then return false end
    elseif ARMOR_ONLY[sub] and not ARMOR_ONLY[sub][who.class] then
      return false
    end
  end
  return true
end

-- The search filters as one table: cat (item class id), sub (subclass id), quality (exact), reqMin/reqMax (required level),
-- ilvlMin/ilvlMax (item level), usable (a `who` for M.UsableBy), exact (lowercase name the item must have). A nil field is
-- no filter.
function M.FilterActive(f)
  return f ~= nil and (f.cat ~= nil or f.sub ~= nil or f.quality ~= nil or f.reqMin ~= nil or f.reqMax ~= nil
    or f.ilvlMin ~= nil or f.ilvlMax ~= nil or f.usable ~= nil or f.exact ~= nil)
end

-- True when the filter reads what only a loaded item has (quality, levels, usable).
function M.FilterNeedsInfo(f)
  return f.quality ~= nil or f.reqMin ~= nil or f.reqMax ~= nil or f.ilvlMin ~= nil or f.ilvlMax ~= nil or f.usable ~= nil
end

-- Does this item need its loaded info to pass the filter? An item level filter on a "g:<id>:<ilvl>" key reads the key's own
-- level, so it waits for nothing.
function M.ItemNeedsInfo(item, f)
  if f.quality ~= nil or f.reqMin ~= nil or f.reqMax ~= nil or f.usable ~= nil then return true end
  return (f.ilvlMin ~= nil or f.ilvlMax ~= nil) and M.RowLevel(item, nil) == nil
end

-- Does the item pass the filter? item = a ParseKey / Resolve descriptor, fact = M.ItemFacts of its id (nil for a key with
-- no item id). An item whose info has not loaded fails a filter that needs it, so it shows once the data arrives.
function M.MatchesFilter(item, f, fact)
  if f.exact then
    local n = item.name or (item.itemID and M.NameOf(item.itemID))
    if not n or n:lower() ~= f.exact then return false end
  end
  if f.cat and not (fact and fact.class == f.cat) then return false end
  if f.sub and not (fact and fact.sub == f.sub) then return false end
  if M.ItemNeedsInfo(item, f) and not (fact and fact.full) then return false end
  if f.quality and fact.quality ~= f.quality then return false end
  if f.reqMin and fact.req < f.reqMin then return false end
  if f.reqMax and fact.req > f.reqMax then return false end
  if f.ilvlMin or f.ilvlMax then
    local lvl = M.RowLevel(item, fact)
    if not lvl or (f.ilvlMin and lvl < f.ilvlMin) or (f.ilvlMax and lvl > f.ilvlMax) then return false end
  end
  if f.usable and not M.UsableBy(fact, f.usable) then return false end
  return true
end

-- The category tree: one entry per item class of `classes` ({ { classID, name }, ... } in menu order), with `subs` = the
-- subclasses the client names (GetItemSubClassInfo), { { sub, name }, ... } in id order; nil when it names none (or the
-- API is missing, which leaves the flat class list).
function M.CategoryTree(classes)
  local tree = {}
  local subName = C_Item and C_Item.GetItemSubClassInfo
  for _, c in ipairs(classes) do
    local subs
    if subName then
      for s = 0, 24 do
        local ok, n = pcall(subName, c[1], s)
        if ok and type(n) == "string" and n ~= "" then
          subs = subs or {}
          subs[#subs + 1] = { sub = s, name = n }
        end
      end
    end
    tree[#tree + 1] = { class = c[1], name = c[2], subs = subs }
  end
  return tree
end

-- A level range as the player types it: "10-40" (typed the other way round, "40-10", is the same), "10+" (at least), "-40" (at most) or "25" (exactly). Returns lo, hi
-- (either nil for no bound) and true; empty text is no range at all (nil, nil, true); anything else returns nil, nil, false.
function M.ParseRange(text)
  text = (text or ""):match("^%s*(.-)%s*$")
  if text == "" then return nil, nil, true end
  local a, b = text:match("^(%d+)%s*%-%s*(%d+)$")
  if a then
    a, b = tonumber(a), tonumber(b)
    if a > b then a, b = b, a end
    return a, b, true
  end
  a = text:match("^(%d+)%s*%+$")
  if a then return tonumber(a), nil, true end
  b = text:match("^%-%s*(%d+)$")
  if b then return nil, tonumber(b), true end
  a = text:match("^(%d+)$")
  if a then return tonumber(a), tonumber(a), true end
  return nil, nil, false
end

-- Biggest price moves. entries: array of { key, history (oldest-first { t, low }) ... any extra
-- fields are kept }. Returns up to n of { entry, change { first, last, diff, pct }, values }
-- ordered by absolute % change, largest first; entries with fewer than 2 priced points are skipped.
function M.Movers(entries, startT, n)
  local out = {}
  for _, e in ipairs(entries) do
    local change, pts = M.HistoryChange(e.history, startT)
    if change and change.pct and #pts >= 2 then
      local values = {}
      for i, p in ipairs(pts) do values[i] = p.low end
      out[#out + 1] = { entry = e, change = change, values = values }
    end
  end
  table.sort(out, function(a, b)
    local x, y = math.abs(a.change.pct), math.abs(b.change.pct)
    if x ~= y then return x > y end
    return tostring(a.entry.key) < tostring(b.entry.key)
  end)
  while #out > (n or 5) do out[#out] = nil end
  return out
end

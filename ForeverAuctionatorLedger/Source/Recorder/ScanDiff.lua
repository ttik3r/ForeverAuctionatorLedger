-- Sell speed from Auctionator's scans (AHL-222). Listen only: the addon never asks the AH for a scan or a search.
-- After each Auctionator full or incremental scan, H.RegisterForScanComplete hands over the scan's rows (incremental:
-- per item key, units listed and the lowest unit price; full: one row per listing with its time left). A full scan
-- another addon asked for is read from the client's replicate list on REPLICATE_ITEM_LIST_UPDATE (H.ReplicateList,
-- FAL-73), and that list stops being read when the AH closes. Rows are read within FRAME_MS of profiler time (at most
-- BATCH rows) per frame
-- and, for tracked items only (SD.Tracked: the price recorder's keys, i.e. traded items and the watchlist, plus
-- the outputs of known recipes, then the items your characters hold), one entry { t, units, lowest price, own,
-- listings, short, medium, long, very long } is added to a ring of the last SD.RING
-- scans in AHLEDGER_DB.scanDiff[house][itemID]. house (SD.House): "<ruleset>-<faction>" at a faction AH,
-- "<ruleset>-Blackwater" at the neutral AH, so the two never mix. Gear variants of an id add up. own = units we
-- bought or cancelled since the previous entry (Purchases and cancels from the records). listings (full scans only)
-- is the listing count, and short..very long the units by time-left band (only when every listing of the item had
-- one). A tracked item missing
-- from a scan gets { t, 0 } once (sold out or ran out), but only when the scan is whole (SD.WholeScan: its row count
-- is at least FULL_SHARE of the median of the house's last ROWS_KEEP whole scans of that kind; never with no
-- history), so a cut-short scan can't fake a sell-out. A scan under MIN_GAP after the last entry is not stored, and
-- not even read when the last pass at that house stored entries under MIN_GAP ago (Auctionator's report of a full
-- scan already read from the list).
-- Size: a house keeps the MAX_ITEMS most recently written rings (longer rings win a tie), RING entries each, about
-- 80 B an entry saved (120 B with bands): under 1.5 MB a house.
--
-- Signal (SD.Pair; inferred, the scans hold no sales): between two entries MIN_GAP..MAX_GAP apart with units listed
-- before, the drop d = before - after - own - the units of the bands that could have run out in the gap
-- (SD.Expirable) counts as cleared units ("floor cleared") when the lowest price rose
-- (or nothing is left), or when it held (within STEADY) and d is more than DROP_SHARE of the units before. Anything
-- else counts 0: a repost (more units, lower price), a lower floor, a small drop. Without bands expired listings
-- look the same as sales, so this ranks items; it is not a sales count.
-- Speed (SD.Speed, SD.Build): share = sum of cleared / before over the pairs, hours = their summed gaps; turnover =
-- share / hours, the part of the listed units that clears per hour. It is shrunk toward the median turnover of the
-- item's class (StatsMore.ClassOf; every item when the class has under CLASS_MIN with enough scans) by PRIOR_HOURS
-- hours of that median (never under MIN_TURNOVER, so in a class that hardly ever clears one clearing isn't Fast).
-- Rating, against the class: shrunk / median >= FAST is Fast, >= STEADY_R Steady, >= RARE_R Slow, else Rare; an
-- item that never cleared is Rare. Under MIN_PAIRS pairs or MIN_HOURS watched: "Not enough scans" and no prior.
-- Confidence: low under MED_PAIRS pairs, high from HIGH_PAIRS, else medium. A ring with no entry in FRESH_DAYS is
-- ignored (no rating, no prior) until a new scan.
-- SellChance uses the shrunk turnover x 24 (per unit-day) as the item's prior in place of lambda0 (SD.Speeds, once
-- per SellChance.Build), and with no postings of yours reads the chance from it and the units listed in the newest
-- scan (SellChance.ScanChance).
local A = FAL
local L = A.L
local H = A.History
local U = A.Util
local SD = {}
A.ScanDiff = SD

SD.BATCH = 5000 -- most rows a frame
SD.FRAME_MS = 6 -- profiler ms per frame a pass may take
SD.RING = 24
SD.MAX_ITEMS = 500
SD.MIN_GAP = 5 * 60
SD.MAX_GAP = 12 * 3600
SD.BAND_MIN = { 0, 30 * 60, 2 * 3600, 12 * 3600 } -- least time left of each band (short, medium, long, very long)
SD.STEADY = 0.02
SD.DROP_SHARE = 0.1
SD.MIN_PAIRS, SD.MIN_HOURS = 4, 3
SD.MED_PAIRS, SD.HIGH_PAIRS = 8, 16
SD.PRIOR_HOURS = 6
SD.CLASS_MIN = 3
SD.FAST, SD.STEADY_R, SD.RARE_R = 1.5, 0.67, 0.25
SD.MIN_TURNOVER = 0.005 -- floor of a class median: half a percent of the listed units an hour
SD.FRESH_DAYS = 7
SD.KEEP_DAYS = 60 -- a ring with no entry for this long is dropped at login
SD.NOT_ENOUGH = L["Not enough scans"]
SD.ROWS_KEEP, SD.FULL_SHARE = 5, 0.8
SD.state = { running = false, pending = nil, passes = 0, lastT = nil, lastAt = {} }
SD.version = 0

-- Overridable in tests: after(fn) runs fn on a later frame.
function SD.after(fn)
  if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end

-- The store key of an AH kind ("faction" | "blackwater"; nil = the AH that is open, else faction).
function SD.House(ah)
  ah = ah or U.AH() or "faction"
  if ah == "blackwater" then return U.Ruleset() .. "-Blackwater" end
  return U.House()
end

-- Item ids to keep: price recorder keys (traded items, watchlist; gear variants by id) and recipe outputs first, then the
-- items your characters hold (db.inv bags and bank, ignored characters left out, an item bound everywhere left out too:
-- it never reaches the AH), lowest item id first, while the set
-- is under MAX_ITEMS: the held items never push out a traded, watched or crafted one, and the same ones are kept
-- every scan.
function SD.Tracked(db, now)
  local set, M = {}, A.Market
  local n = 0
  local function add(id)
    if not set[id] then set[id] = true; n = n + 1 end
  end
  for _, k in ipairs(A.Prices.TrackedKeys(db, db.settings, now)) do
    local d = M.ParseKey(k)
    if d.itemID then add(d.itemID) end
  end
  for _, r in pairs(type(db.recipes) == "table" and db.recipes or {}) do
    if type(r) == "table" and type(r.o) == "number" then add(r.o) end
  end
  if n < SD.MAX_ITEMS then
    local held, seen = {}, {}
    for char, inv in pairs(type(db.inv) == "table" and db.inv or {}) do
      if type(inv) == "table" and not A.Query.IsIgnored(char) then
        for _, loc in ipairs({ "bags", "bank" }) do
          local bound = A.Inventory.BoundAt(inv, loc) or {}
          for id, count in pairs(type(inv[loc]) == "table" and inv[loc] or {}) do
            -- a unit bound to the character or account never goes to the AH: only free units count
            if type(id) == "number" and type(count) == "number" and count > (bound[id] or 0) and not set[id] and not seen[id] then
              seen[id] = true
              held[#held + 1] = id
            end
          end
        end
      end
    end
    table.sort(held)
    for _, id in ipairs(held) do
      if n >= SD.MAX_ITEMS then break end
      add(id)
    end
  end
  return set
end

-- Units we bought or cancelled after sinceT: { [itemID] = { {t, units}, ... } }. The record lists are time-sorted, so
-- each is walked from its newest end.
function SD.OwnUnits(db, sinceT)
  local out = {}
  local function walk(list, pick)
    for i = #list, 1, -1 do
      local r = list[i]
      if (r.t or 0) <= sinceT then break end
      local id = pick(r) and (r.itemID or U.ItemIDFromLink(r.link))
      if id and (r.qty or 0) > 0 then
        local l = out[id]
        if not l then l = {}; out[id] = l end
        l[#l + 1] = { r.t, r.qty }
      end
    end
  end
  walk(db.purchases or {}, function() return true end)
  walk(db.failures or {}, function(r) return r.kind == "cancelled" end)
  return out
end

-- Whether a scan of n rows is whole, against the row counts of this house's last whole scans of the same family
-- (AHLEDGER_DB.scanRows[house][family]). Only a whole scan (or the first) joins them, so short scans in a row can't
-- drag the median down. No history: not whole.
function SD.WholeScan(db, house, family, n)
  db.scanRows = type(db.scanRows) == "table" and db.scanRows or {}
  local byFamily = db.scanRows[house]
  if not byFamily then byFamily = {}; db.scanRows[house] = byFamily end
  local hist = byFamily[family]
  if not hist then hist = {}; byFamily[family] = hist end
  local whole = false
  if #hist > 0 then
    local s = {}
    for i, v in ipairs(hist) do s[i] = v end
    table.sort(s)
    local m = #s
    local med = m % 2 == 1 and s[(m + 1) / 2] or (s[m / 2] + s[m / 2 + 1]) / 2
    whole = n >= SD.FULL_SHARE * med
  end
  if whole or #hist == 0 then hist[#hist + 1] = n end
  while #hist > SD.ROWS_KEEP do table.remove(hist, 1) end
  return whole
end

-- Keeps the MAX_ITEMS rings of a house written last; a tie (same scan) keeps the longer ring, so a full house stays
-- stable instead of swapping items every scan.
local function cap(rings)
  local l = {}
  for id, r in pairs(rings) do l[#l + 1] = { id, r[#r] and r[#r][1] or 0, #r } end
  if #l <= SD.MAX_ITEMS then return end
  table.sort(l, function(a, b)
    if a[2] ~= b[2] then return a[2] > b[2] end
    if a[3] ~= b[3] then return a[3] > b[3] end
    return a[1] < b[1]
  end)
  for i = SD.MAX_ITEMS + 1, #l do rings[l[i][1]] = nil end
end

-- Adds this scan's entries to the rings of `house`. agg: { [itemID] = { q, p } } (units, lowest price) of the
-- tracked items in the scan; tracked: SD.Tracked; own: SD.OwnUnits; whole: SD.WholeScan (missing items get 0 units
-- only then). Then caps the house (cap). Returns entries added.
function SD.Commit(db, house, agg, tracked, now, own, whole)
  db.scanDiff = type(db.scanDiff) == "table" and db.scanDiff or {}
  local rings = db.scanDiff[house]
  if not rings then rings = {}; db.scanDiff[house] = rings end
  local added = 0
  for id in pairs(tracked) do
    local ring, a = rings[id], agg[id]
    local last = ring and ring[#ring]
    local q = a and a.q or 0
    if not (last and now - last[1] < SD.MIN_GAP) and (q > 0 or (whole and last and last[2] > 0)) then
      local e = { now, q }
      e[3] = q > 0 and a.p or nil
      if last then
        local o = 0
        for _, u in ipairs(own[id] or {}) do
          if u[1] > last[1] and u[1] <= now then o = o + u[2] end
        end
        if o > 0 then e[4] = o end
      end
      if a and a.l then
        e[5] = a.l
        if a.b then for k = 1, 4 do e[5 + k] = a.b[k] end end
      end
      if not ring then ring = {}; rings[id] = ring end
      ring[#ring + 1] = e
      while #ring > SD.RING do table.remove(ring, 1) end
      added = added + 1
    end
  end
  if added > 0 then cap(rings); SD.version = SD.version + 1 end
  return added
end

-- Units of entry a in the time-left bands that could have run out within gap seconds (0 without bands).
function SD.Expirable(a, gap)
  if a[6] == nil then return 0 end
  local n = 0
  for k = 1, 4 do
    if SD.BAND_MIN[k] < gap then n = n + (a[5 + k] or 0) end
  end
  return n
end

-- Units cleared between entries a and b, the hours between them and the units before; nil when they are no pair
-- (too close, too far apart, nothing listed before).
function SD.Pair(a, b)
  local gap, before = b[1] - a[1], a[2] or 0
  if gap < SD.MIN_GAP or gap > SD.MAX_GAP or before <= 0 then return nil end
  local after, p0, p1 = b[2] or 0, a[3], b[3]
  local d = before - after - (b[4] or 0) - SD.Expirable(a, gap)
  local cleared = 0
  if d > 0 then
    if after == 0 or (p0 and p1 and p1 > p0) then cleared = d
    elseif p0 and p1 and p1 >= p0 * (1 - SD.STEADY) and d > before * SD.DROP_SHARE then cleared = d end
  end
  return cleared, gap / 3600, before
end

-- Raw speed of a ring: { pairs, hours, cleared (units), share, turnover (share / hours, nil without hours), enough,
-- listed (units in the newest entry), lastT (its time) }.
function SD.Speed(ring)
  local last = ring[#ring]
  local s = { pairs = 0, hours = 0, cleared = 0, share = 0, listed = last and last[2] or 0, lastT = last and last[1] }
  for i = 2, #ring do
    local c, h, before = SD.Pair(ring[i - 1], ring[i])
    if c then
      s.pairs, s.hours, s.cleared, s.share = s.pairs + 1, s.hours + h, s.cleared + c, s.share + c / before
    end
  end
  s.turnover = s.hours > 0 and s.share / s.hours or nil
  s.enough = s.pairs >= SD.MIN_PAIRS and s.hours >= SD.MIN_HOURS
  return s
end

local function median(t)
  if #t == 0 then return nil end
  table.sort(t)
  local n = #t
  return n % 2 == 1 and t[(n + 1) / 2] or (t[n / 2] + t[n / 2 + 1]) / 2
end

-- Rating of a ring's speed against its class median (see the header; med >= MIN_TURNOVER).
function SD.Rate(s, med)
  if s.cleared == 0 then return L["Rare"] end
  local r = s.shrunk / med
  if r >= SD.FAST then return L["Fast"] end
  if r >= SD.STEADY_R then return L["Steady"] end
  if r >= SD.RARE_R then return L["Slow"] end
  return L["Rare"]
end

function SD.Confidence(pairs)
  if pairs < SD.MED_PAIRS then return L["low"] end
  if pairs >= SD.HIGH_PAIRS then return L["high"] end
  return L["medium"]
end

-- Speeds of every item with a fresh ring in `house` (last entry within FRESH_DAYS of now): { [itemID] = SD.Speed
-- plus rating, confidence (nil when not enough), shrunk, median (of its group), prior (shrunk x 24, per unit-day;
-- nil when not enough) }. Cached per house until the next stored scan or the next hour.
local cache = {}
function SD.Build(db, house, now)
  now = now or time()
  local hour = math.floor(now / 3600)
  local c = cache[house]
  if c and c.db == db and c.ver == SD.version and c.hour == hour then return c.v end
  local out, byClass, all = {}, {}, {}
  local SM = A.StatsMore
  local cut = now - SD.FRESH_DAYS * 86400
  for id, ring in pairs(type(db.scanDiff) == "table" and db.scanDiff[house] or {}) do
    local last = ring[#ring]
    if last and last[1] >= cut then
      local s = SD.Speed(ring)
      out[id] = s
      if s.enough then
        local classID = SM and SM.ClassOf(id)
        s.class = classID or false
        all[#all + 1] = s.turnover
        if classID then
          local l = byClass[classID]
          if not l then l = {}; byClass[classID] = l end
          l[#l + 1] = s.turnover
        end
      end
    end
  end
  local meds = {}
  for cl, l in pairs(byClass) do
    if #l >= SD.CLASS_MIN then meds[cl] = median(l) end
  end
  local allMed = median(all)
  for _, s in pairs(out) do
    if s.enough then
      local med = math.max((s.class and meds[s.class]) or allMed or 0, SD.MIN_TURNOVER)
      s.median = med
      s.shrunk = (s.share + SD.PRIOR_HOURS * med) / (s.hours + SD.PRIOR_HOURS)
      s.rating, s.confidence, s.prior = SD.Rate(s, med), SD.Confidence(s.pairs), s.shrunk * 24
    else
      s.rating = SD.NOT_ENOUGH
    end
  end
  cache[house] = { db = db, ver = SD.version, hour = hour, v = out }
  return out
end

-- The speeds at an AH (SD.Build), nil while the module is off or nothing is stored. ah: see SD.House. Resolve once
-- per pass (SellChance.Build does) and index by item id.
function SD.Speeds(db, ah, now)
  if not A.Modules.On("scanspeed") then return nil end
  db = db or (A.DB.ready and A.DB.Get())
  if type(db) ~= "table" or type(db.scanDiff) ~= "table" or next(db.scanDiff) == nil then return nil end
  return SD.Build(db, SD.House(ah), now)
end

-- The scan speed of one item at an AH (an SD.Build entry), nil without a fresh stored scan or while the module is
-- off. opts: { db, ah (see SD.House), now }.
function SD.Get(itemID, opts)
  opts = opts or {}
  local sp = itemID and SD.Speeds(opts.db, opts.ah, opts.now)
  return sp and sp[itemID] or nil
end

-- "Fast (inferred, low confidence)", short: "Fast (inferred, low)"; "Not enough scans" (s: SD.Get).
function SD.Text(s, short)
  if not s.confidence then return s.rating end
  return (short and L["%s (inferred, %s)"] or L["%s (inferred, %s confidence)"]):format(s.rating, s.confidence)
end

-- ## Recorder

local function finish(st)
  st.running = false
  st.passes, st.lastT = st.passes + 1, time()
  if st.pending then
    local nxt = st.pending
    st.pending = nil
    SD.Run(nxt)
  end
end

-- Read one scan in batches and store it. A scan that arrives during a pass waits for it (only the newest waits).
-- The pass is dropped when the row count changes under it (Auctionator reused the table), when no AH is open, or,
-- for the replicate list, when the AH closes. Skipped when the last pass at this house stored entries under
-- MIN_GAP ago (none of them could be stored).
function SD.Run(scan)
  if not scan then return end
  local st = SD.state
  if st.running then st.pending = scan; return end
  if not (A.DB.ready and (scan.n or 0) > 0) or not A.Modules.On("scanspeed") then return end
  local ah = U.AH()
  if not ah then return end
  local db, now = A.DB.Get(), time()
  local house = SD.House(ah)
  if st.lastDb ~= db then st.lastDb, st.lastAt = db, {} end
  local lastAt = st.lastAt[house]
  if lastAt and now >= lastAt and now - lastAt < SD.MIN_GAP then return end
  local tracked = SD.Tracked(db, now)
  if not next(tracked) then return end
  st.running = true
  local full = scan.family == "full"
  local agg, i, n = {}, 1, scan.n
  local function step()
    if H.ScanRows(scan) ~= n or (scan.live and not U.AH()) then return finish(st) end
    local clock = C_Timer and debugprofilestop
    local stop = clock and clock() + SD.FRAME_MS
    local last = math.min(i + SD.BATCH - 1, n)
    local j = i
    while j <= last do
      local id, q, p = H.ScanRow(scan, j)
      if id and tracked[id] then
        local a = agg[id]
        if not a then
          a = { q = 0 }
          if full then a.l, a.b = 0, { 0, 0, 0, 0 } end
          agg[id] = a
        end
        a.q = a.q + q
        if p and (not a.p or p < a.p) then a.p = p end
        if full then
          a.l = a.l + 1
          local band = a.b and H.ScanBand(scan, j)
          if band then a.b[band] = a.b[band] + q else a.b = nil end
        end
      end
      j = j + 1
      if stop and clock() >= stop then break end
    end
    i = j
    if i <= n then return SD.after(step) end
    local ok, err = pcall(function()
      local whole = SD.WholeScan(db, house, scan.family or "incremental", n)
      if SD.Commit(db, house, agg, tracked, now, SD.OwnUnits(db, now - SD.MAX_GAP), whole) > 0 then
        st.lastAt[house] = now
        if A.Data then A.Data.Changed() end
      end
    end)
    if not ok then A.LogError("scan speed", err) end
    finish(st)
  end
  SD.after(step)
end

-- Drop rings with no entry in KEEP_DAYS days (items no longer tracked); houses left empty go too.
function SD.Prune(db, now)
  local cut = now - SD.KEEP_DAYS * 86400
  for house, rings in pairs(type(db.scanDiff) == "table" and db.scanDiff or {}) do
    for id, ring in pairs(rings) do
      local last = ring[#ring]
      if not last or last[1] < cut then rings[id] = nil end
    end
    if not next(rings) then db.scanDiff[house] = nil end
  end
  SD.version = SD.version + 1
end

function SD.Install()
  local db = A.DB.Get()
  SD.Prune(db, time())
  SD.hooked = H.RegisterForScanComplete(SD.Run)
end

A.OnReady(SD.Install)

-- A full scan another addon (or Auctionator) asked for: the client's replicate list, read only.
A.Events.Register("REPLICATE_ITEM_LIST_UPDATE", function()
  if A.DB.ready then SD.Run(H.ReplicateList()) end
end)

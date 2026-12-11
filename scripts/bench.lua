-- Benchmark on a synthetic heavy year (40k postings, 25k sales, 5k purchases, 10k failures, 20k other
-- records, candles for 2,000 items x 365 days): builds the data, reports the saved-file size and times
-- the hot paths. Run from the repo root: lua5.1 scripts/bench.lua [archiveMonths]
-- PART2=1 skips the query benches (build, size and load only the rest). Exits 1 when a full-size limit is missed:
--   RefreshAHPanel < 100 ms, Q.Items all < 1 s, U.DepositRate < 15 ms after a posting (< 5 ms after another
--   record), SA.Context < 20 ms after a posting, warm Plan.Refresh < 100 ms. The Auctionator stub has ~59k keys (51k gear
--   keys) and the queries use the realm filter, as a real page does. Limits set about 2x above what the code measured when
--   they were added (each names the FAL task that should tighten it): a Stats page refresh (all, 30d), a cold tooltip
--   after an other-gold record, a Market search (broad, narrow), the DE + Vendor walk (cold item info, re-walk, longest frame).
-- The regression check that runs with the normal tests is tests/perf.lua (scaled data, call counters).
io.stdout:setvbuf("no")
local NOW = 1800000000
function time() return NOW end
date = os.date
ERR_AUCTION_SOLD_S="x"; AUCTION_EXPIRED_MAIL_SUBJECT="x"; AUCTION_REMOVED_MAIL_SUBJECT="x"; AUCTION_SOLD_MAIL_SUBJECT="x"; AUCTION_WON_MAIL_SUBJECT="x"
SlashCmdList = {}
function UnitName() return "Char1" end
function GetRealmName() return "Realm" end
function UnitFactionGroup() return "Alliance" end
function GetInboxNumItems() return 0 end
for _, f in ipairs({ "Core/Init", "Core/Locale", "Core/Util", "Core/Data", "Core/DB", "Core/Settings", "Core/Mode", "Core/Modules", "Ledger/Match", "Ledger/Archive", "Ledger/Other", "Ledger/Query", "Ledger/Stats", "Ledger/Market", "Ledger/Sniper", "Ledger/SellChance", "Ledger/DealMath", "Ledger/Trust", "Ledger/Cost", "Ledger/Wallet", "Ledger/Inventory", "Ledger/Tags", "Ledger/Crafting", "Ledger/Indicators", "Ledger/Destroy", "Integration/AuctionatorHistory", "Import/Journalator", "Ledger/Rate", "Ledger/ItemStats", "Ledger/Verdict", "Ledger/Kept", "Ledger/IgnoredItems", "Ledger/SellAdvisor", "Ledger/API", "Ledger/StatsMore", "Ledger/DeskData", "Ledger/Flips", "Ledger/Outcomes", "Ledger/Capture", "Ledger/CraftLoop", "Ledger/Results", "Ledger/PriceCurve", "Ledger/LevelUp", "Ledger/DEDeals", "Ledger/VendorDeals", "Ledger/Phases", "Ledger/CraftStock", "Ledger/Targets", "Ledger/Plan", "Recorder/Prices", "Recorder/Inventory", "Recorder/Posting", "Recorder/Mail", "Recorder/MailExpiry", "UI/Common" }) do
  dofile("ForeverAuctionatorLedger/Source/" .. f .. ".lua")
end
local A = AHLedger
local Q, M, ST, SM, S = A.Query, A.Market, A.Stats, A.StatsMore, A.Sniper
local ARCH = tonumber(arg and arg[1]) or 0
math.randomseed(42)
local rnd = math.random
local N_ITEMS, DAYS = 2000, 365
local chars = { "Char1-Realm", "Char2-Realm", "Char3-Realm", "Char4-Realm", "Char5-Realm" }
local house = "Normal-Alliance" -- the ruleset UI.Extra() filters on (Util.Ruleset: Normal)

-- Auctionator stub shaped like a real realm's price database: ~59k keys, 51k of them gr:id:suffix gear keys over 1,600
-- item ids (the rest plain item ids, the 2,000 bench items among them). Entries are { h = {[day]=high}, l = {[day]=low},
-- a = {[day]=available} } with the day numbers as strings; the bench items have a 90-day history, the rest a few days.
local hist = {}
local N_GR, N_GEAR_IDS, N_PLAIN = 51000, 1600, 8000
local aucDB = {}
local function entry(day0, days, base)
  local h, l, a = {}, {}, {}
  for d = day0, day0 + days - 1 do
    local k = tostring(d)
    l[k] = base + rnd(0, 200); h[k] = l[k] + rnd(0, 300); a[k] = rnd(5, 400)
  end
  return { h = h, l = l, a = a }
end
-- GetPriceHistory as Auctionator's: the key's days, built from its entry per call (the bench items' 90 days from hist)
local function history(k)
  if hist[k] then return hist[k] end
  local e, out = aucDB[k], {}
  if e then
    for d, low in pairs(e.l) do
      out[#out + 1] = { rawDay = tonumber(d), minSeen = low, maxSeen = e.h[d], available = e.a[d] }
    end
    table.sort(out, function(x, y) return x.rawDay < y.rawDay end)
  end
  return out
end
Auctionator = { Database = { db = aucDB, GetPriceHistory = function(_, k) return history(k) end,
  GetPrice = function(_, k) local e = aucDB[k]; return e and e.l[tostring(399)] or 1000 end },
  Constants = { SCAN_DAY_0 = NOW - 400 * 86400 },
  API = { v1 = { GetAuctionPriceByItemID = function(_, id) return 900 + id % 5000 end, GetAuctionAgeByItemID = function() return 0 end,
    RegisterForDBUpdate = function() end } } }
-- item info for the deal walks (ids from 20000 are gear: GetItemInfoInstant's class, GetItemInfo's quality, item level and
-- vendor price). Gear facts vary by id with a fixed hash (no random numbers, so the later seeded data stays the same and runs
-- compare): quality green/blue/epic, item level 5-65, armor or weapon, so the DE walk's yield memo (quality, level, class)
-- misses for each new combination; the vendor price lands around the keys' prices, so some keys are Vendor deals.
local function gearFacts(id)
  local x = (id * 2654435761) % 4294967296
  local r = math.floor(x / 65536) % 100
  local quality = r < 60 and 2 or r < 90 and 3 or 4
  local ilvl = (quality == 4 and 40 or 5) + math.floor(x / 4096) % (quality == 4 and 26 or 61)
  local class = math.floor(x / 256) % 4 == 0 and 2 or 4
  local vendor = 1500 + math.floor(x / 16) % 9500
  return quality, ilvl, class, vendor
end
C_Item = {
  GetItemInfoInstant = function(id) return id, nil, nil, nil, nil, id >= 20000 and select(3, gearFacts(id)) or 7 end,
  GetItemInfo = function(id)
    if id >= 20000 then
      local q, ilvl, class, vendor = gearFacts(id)
      return "Name" .. id, "|cff1eff00|Hitem:" .. id .. "::::::::|h[Name" .. id .. "]|h|r", q, ilvl, 0, "", "", 1, "INVTYPE_CHEST", 0, vendor, class, 1 end
    return "Item " .. (id - 1000), "|Hitem:" .. id .. "|h", 1, 10, 0, "", "", 20, "", 0, 5, 7, 1 end,
  GetItemNameByID = function(id) return id >= 20000 and ("Name" .. id) or ("Item " .. (id - 1000)) end }
for i = 1, N_ITEMS do
  local h = {}
  for d = 310, 399 do h[#h + 1] = { rawDay = d, minSeen = 1000 + (i % 50) * 10 + rnd(0, 200), maxSeen = 1500 + rnd(0, 300), available = rnd(5, 400) } end
  hist[tostring(1000 + i)] = h; aucDB[tostring(1000 + i)] = entry(310, 90, 1000 + (i % 50) * 10)
end
-- The disenchanting materials sell fast: DealMath (FAL-344) trusts a material's market only with two weeks of steady
-- prices and sales, so 14 days of history with 40 and 10 listed on alternate days (30 bought every other day, 10 listed
-- on the last day). Without them every gear key is a would-be deal and the DE walk never builds a row.
do
  local mats = {}
  for q = 2, 4 do
    for ilvl = 5, 65 do
      for _, class in ipairs({ 2, 4 }) do
        for _, m in ipairs(A.DEDeals.TableYield(q, ilvl, class) or {}) do mats[m[1]] = true end
      end
    end
  end
  for id in pairs(mats) do
    local h = {}
    for d = 386, 399 do h[#h + 1] = { rawDay = d, minSeen = 1800, maxSeen = 2200, available = d % 2 == 0 and 40 or 10 } end
    hist[tostring(id)] = h
  end
end
for i = 1, N_PLAIN - N_ITEMS do aucDB[tostring(5000 + i)] = entry(397, 3, 1000 + i % 3000) end
for i = 1, N_GR do aucDB["gr:" .. (20000 + i % N_GEAR_IDS) .. ":" .. math.floor(i / N_GEAR_IDS)] = entry(397, 3, 2000 + (i * 37) % 9000) end

local function build()
  AHLEDGER_DB = nil; A.DB.Init()
  local db = A.DB.Get()
  local nid = 1
  local function id() local v = nid; nid = nid + 1; return v end
  local function item() local i = rnd(1, N_ITEMS); -- skewed
    if rnd() < 0.6 then i = rnd(1, 300) end
    return 1000 + i, "Item " .. i, "|cff1eff00|Hitem:" .. (1000 + i) .. "::::::::|h[Item " .. i .. "]|h|r" end
  -- records are recorded in time order, so each list is time-sorted (and ids rise with time)
  local function times(n) local t = {}; for i = 1, n do t[i] = NOW - rnd(0, DAYS * 86400 - 1) end; table.sort(t); return t end
  local ids = {}
  local ts = times(40000)
  for i = 1, 40000 do
    local it, nm, lk = item(); local t = ts[i]; local pid = id()
    local age = NOW - t
    local st = (age < 86400 and rnd() < 0.3) and "open" or ({ "sold", "sold", "expired", "cancelled" })[rnd(1, 4)]
    db.postings[pid] = { id = pid, t = t, char = chars[rnd(1, 5)], house = house, itemID = it, itemName = nm, link = lk,
      qty = rnd(1, 20), remaining = rnd(1, 20), unit = rnd(100, 500000), duration = rnd(1, 3), deposit = rnd(10, 5000), state = st,
      ah = "faction" }
    ids[#ids + 1] = pid
  end
  ts = times(25000)
  for i = 1, 25000 do
    local it, nm, lk = item(); local g = rnd(100, 800000)
    db.sales[#db.sales + 1] = { id = id(), t = ts[i], char = chars[rnd(1, 5)], house = house, itemID = it, itemName = nm, link = lk,
      qty = rnd(1, 20), gross = g, cut = math.floor(g * .05), depositBack = rnd(0, 3000), postingId = ids[rnd(1, #ids)], buyer = "Buyer" .. rnd(1, 999) }
  end
  ts = times(5000)
  for i = 1, 5000 do
    local it, nm, lk = item()
    db.purchases[#db.purchases + 1] = { id = id(), t = ts[i], char = chars[rnd(1, 5)], house = house, itemID = it, itemName = nm, link = lk,
      qty = rnd(1, 50), unit = rnd(50, 100000), price = rnd(100, 2000000), seller = "Seller" .. rnd(1, 999) }
  end
  ts = times(10000)
  for i = 1, 10000 do
    local it, nm, lk = item()
    db.failures[#db.failures + 1] = { id = id(), t = ts[i], char = chars[rnd(1, 5)], house = house, itemID = it, itemName = nm, link = lk,
      qty = rnd(1, 20), kind = rnd() < .7 and "expired" or "cancelled", depositLost = rnd(10, 3000) }
  end
  local kinds = { "loot", "quest", "mail", "trade", "vendor", "repair", "taxi", "trainer" }
  ts = times(20000)
  for i = 1, 20000 do
    db.other[#db.other + 1] = { id = id(), t = ts[i], char = chars[rnd(1, 5)], kind = kinds[rnd(1, 8)], amount = rnd(-50000, 50000), source = "src" .. rnd(1, 200), itemCount = rnd(0, 5) }
  end
  local today = M.DayOf(NOW)
  for i = 1, N_ITEMS do
    local byDay = {}
    for d = today - DAYS + 1, today do
      local p = 1000 + rnd(0, 5000)
      local n = rnd(1, 6)
      if n == 1 then byDay[d] = { c = p, n = 1, a = rnd(1, 500) } -- one-sample candles are stored compact
      else byDay[d] = { o = p, h = p + 100, l = p - 100, c = p + rnd(-50, 50), n = n, a = rnd(1, 500) } end
    end
    db.candles[tostring(1000 + i)] = byDay
  end
  for _, c in ipairs(chars) do
    db.gold[c], db.worth[c] = {}, {}
    for d = 0, DAYS - 1 do db.gold[c][math.floor(NOW / 86400) - d] = rnd(1e6, 1e9); db.worth[c][math.floor(NOW / 86400) - d] = rnd(1e6, 1e9) end
  end
  db.watchlist = nil
  db.nextId = nid -- what A.DB.NextId hands out next: a new record never reuses an id built above (FAL-370)
  if ARCH > 0 then A.Archive.Run(db, ARCH, NOW) end
  return db
end

local t0 = os.clock()
local db = build()
print(string.format("build %.2fs  archiveMonths=%d  live: sales=%d post=%d other=%d", os.clock() - t0, ARCH, #db.sales, (function() local n=0 for _ in pairs(db.postings) do n=n+1 end return n end)(), #db.other))

-- serializer
local function ser(v, buf)
  local t = type(v)
  if t == "table" then
    buf[#buf + 1] = "{"
    for k, x in pairs(v) do
      buf[#buf + 1] = type(k) == "string" and ("[" .. string.format("%q", k) .. "]=") or ("[" .. k .. "]=")
      ser(x, buf); buf[#buf + 1] = ","
    end
    buf[#buf + 1] = "}"
  elseif t == "string" then buf[#buf + 1] = string.format("%q", v)
  else buf[#buf + 1] = tostring(v) end
end
t0 = os.clock()
local buf = {}; ser(db, buf)
local s = table.concat(buf)
local tser = os.clock() - t0
local function mb(n) return n / 1048576 end
print(string.format("serialized %.1f MB (%.2fs to serialize)", mb(#s), tser))
local fullB, compactB = 0, 0
do -- candle file size: compact one-sample candles against the full six-field form (per item, to stay light)

  for k, byDay in pairs(db.candles) do
    local nd = {}
    for d, c in pairs(byDay) do nd[d] = { o = c.o or c.c, h = c.h or c.c, l = c.l or c.c, c = c.c, n = c.n, a = c.a } end
    local a, b = {}, {}
    ser(nd, a); ser(byDay, b)
    fullB, compactB = fullB + #table.concat(a), compactB + #table.concat(b)
  end
  print(string.format("candles: %.1f MB full form -> %.1f MB compact (%.0f%% smaller)", mb(fullB), mb(compactB),
    (1 - compactB / fullB) * 100))
end
do -- weekly roll-up: the full cap (candleWeeks = 156) for every item, on top of the daily window
  local weeks = {}
  for i = 1, N_ITEMS do
    local byWeek = {}
    for w = 1, 156 do
      local p = 1000 + rnd(0, 5000)
      byWeek[w * 7] = { o = p, h = p + 150, l = p - 150, c = p + rnd(-50, 50), n = rnd(7, 40), a = rnd(1, 500) }
    end
    weeks[tostring(1000 + i)] = byWeek
  end
  local b = {}; ser(weeks, b)
  print(string.format("weeks: %.1f MB for %d items x 156 weeks (added once the daily window is full; %.1f%% of the daily candles)",
    mb(#table.concat(b)), N_ITEMS, #table.concat(b) / (compactB + 0.0001) * 100))
end
local sizes = {}
for k, v in pairs(db) do local b = {}; ser(v, b); sizes[#sizes + 1] = { k, #table.concat(b) } end
table.sort(sizes, function(a, b) return a[2] > b[2] end)
for i = 1, 6 do print(string.format("   %-10s %.1f MB", sizes[i][1], mb(sizes[i][2]))) end
-- load: parse per-record chunks (one statement per record, like a real SavedVariables file)
local chunks = {}
for k, v in pairs(db) do
  if type(v) == "table" then
    for kk, vv in pairs(v) do local b = {}; ser(vv, b); chunks[#chunks + 1] = "X[" .. string.format("%q", k) .. "][" .. (type(kk) == "string" and string.format("%q", kk) or kk) .. "]=" .. table.concat(b) end
  end
end
t0 = os.clock()
X = setmetatable({}, { __index = function(t, k) local n = {}; rawset(t, k, n); return n end })
for _, c in ipairs(chunks) do assert(loadstring(c))() end
print(string.format("load (parse+exec, %d statements) %.2fs; heap after %.0f MB", #chunks, os.clock() - t0, collectgarbage("count") / 1024))
chunks = nil; X = nil
s, buf = nil, nil; collectgarbage()

local function bench(name, fn, runs)
  runs = runs or 5
  collectgarbage(); if runs > 1 then fn() end
  local best, tot = 1e9, 0
  for i = 1, runs do
    local a = os.clock(); fn(); local d = (os.clock() - a) * 1000
    tot = tot + d; if d < best then best = d end
  end
  print(string.format("%-46s avg %8.1f  min %8.1f ms", name, tot / runs, best))
  return best
end
-- as UI.Extra() builds it for a page with no AH picked: the realm filter runs on every record
local extra = { realm = A.Util.Ruleset() }
assert(Q.RealmOf(house) == extra.realm, "bench houses must be on the filtered realm")
local PART2 = os.getenv("PART2")
A.DB.ready = true -- the tooltip reads and the deal walks need it
local limits, misses = {}, 0
local function limit(name, ms, got)
  if got == nil then print(string.format("  LIMIT %-40s skipped (not run)", name)); return end
  local ok = got < ms
  if not ok then misses = misses + 1 end
  print(string.format("  LIMIT %-40s %8.1f ms < %d ms  %s", name, got, ms, ok and "ok" or "MISSED"))
end
-- Limits (ms) of the paths added for the report's bench gaps: 2x the quiet-machine value measured on origin/next (07c7dbb), because other jobs on the box add up to 40%.
local STATS_SHARED_ALL_MS, STATS_SHARED_30D_MS = 1100, 280
local STATS_ALL_MS, STATS_30D_MS, TIP_MS, SEARCH_BROAD_MS, SEARCH_NARROW_MS, WALK_COLD_MS, WALK_WARM_MS, WALK_FRAME_MS, WALK_REWALK_FRAME_MS = 2000, 500, 1, 200, 14, 800, 700, 20, 20 -- the walk frames: 2x the 8 ms DD.FRAME_MS (FAL-268)
local PANEL_FRAME_MS = 16 -- FAL-363: a frame of the AH panel's refresh after a record
if PART2 then local _b = bench; bench = function(n, f, r) if n:find("^Q%.") or n:find("^Archive") or n:find("^Stats.Compute") or n:find("^StatsMore") or n:find("^Market.[ONVD]") or n:find("^Stats refresh") or n:find("^Stats shared") or n:find("^Tooltip") or n:find("^Market.Search") then return end return _b(n, f, r) end end
local now = NOW
for _, r in ipairs({ "today", "7d", "all" }) do
  bench("Q.Totals " .. r, function() Q.Totals(db, r, nil, now, extra) end)
  bench("Q.Activity " .. r, function() Q.Activity(db, r, nil, now, extra) end)
end
bench("DeskData.Tiles 7d (all gold, 3 changes)", function() A.DeskData.Tiles(db, "7d", nil, now, extra) end)
bench("Q.OpenListings", function() Q.OpenListings(db, now, nil, extra) end)
bench("Q.ListedQty", function() Q.ListedQty(db, now, nil, extra) end)
bench("Q.Items 7d", function() Q.Items(db, "7d", nil, now, extra) end)
limit("Q.Items all", 1000, bench("Q.Items all", function() Q.Items(db, "all", nil, now, extra) end, 3))
bench("Q.PostingList(nil)", function() Q.PostingList(db, nil) end)
bench("Q.PostingList(today)", function() Q.PostingList(db, now - 86400) end)
bench("Q.PostingList (cold, as after a record)", function() A.Data.Changed(); Q.PostingList(db, nil) end, 3)
do -- FAL-363: postings out of time order (an import: old times, new ids) sort as fast as recorded ones
  local added = {}
  for i = 1, 2000 do
    local pid = 1000000 + i -- above every id the build gives (it leaves db.nextId alone)
    db.postings[pid] = { id = pid, t = NOW - 300 * 86400 + i * 60, char = chars[1], house = house, ah = "faction", itemID = 1001,
      itemName = "Item 1", qty = 1, remaining = 0, unit = 1000, duration = 1, deposit = 50, state = "sold" }
    added[i] = pid
  end
  bench("Q.PostingList (cold, 2000 imported out of time order)", function() A.Data.Changed(); Q.PostingList(db, nil) end, 3)
  for _, pid in ipairs(added) do db.postings[pid] = nil end
  A.Data.Changed()
end
bench("Archive.View(nil)", function() A.Archive.View(db, nil) end)
bench("Archive.View cold (Invalidate)", function() A.Archive.Invalidate(); A.Archive.View(db, nil) end)
bench("Archive.Postings", function() A.Archive.Postings(db) end)
for _, r in ipairs({ "7d", "all" }) do
  bench("Stats.Compute " .. r, function() ST.Compute(db, r, nil, now, extra) end, 3)
end
bench("StatsMore.Overview 7d (incl Compute)", function() SM.Overview(db, "7d", nil, now, extra) end, 1)
bench("StatsMore.TimeToSell all", function() SM.TimeToSell(db, "all", nil, now, extra) end, 1)
bench("StatsMore.VsMarket all", function() SM.VsMarket(db, "all", nil, now, extra, SM.CandleValueAt(db)) end, 1)
bench("Market.OurItems", function() M.OurItems(db, now) end)
bench("Market.DefaultWatchlist", function() M.DefaultWatchlist(db, now, 10) end)
bench("Market.NetSeries all", function() M.NetSeries(db, nil, now) end)
bench("Q.Scoped (Desk chart)", function() Q.Scoped(db, nil, now, extra) end)
bench("Market.ValueOf x2000 (cold)", function() for i = 1, N_ITEMS do M.ValueOf(tostring(1000 + i), now + math.random(), db) end end, 3)
bench("Market.ValueOf x2000 (cached)", function() for i = 1, N_ITEMS do M.ValueOf(tostring(1000 + i), now, db) end end, 3)
bench("Market.Series 1 item all (cands+recs)", function()
  local recs = M.ItemRecords(db, { itemID = 1005, name = "Item 5" }, nil)
  M.Series(A.History.History("1005"), recs, nil, nil, db.candles["1005"]) end)
bench("Cost.Basis x300 items", function() for i = 1, 300 do A.Cost.Basis(db, { itemID = 1000 + i, name = "Item " .. i }) end end, 3)
bench("Wallet.PerChar", function() A.Wallet.PerChar(db, nil, now) end)
bench("Wallet.NetWorth all", function() A.Wallet.NetWorth(db, nil, nil, now) end)
bench("Other.Rows all", function() A.Other.Rows(db, "all", nil, now) end)
bench("Other.Rows today", function() A.Other.Rows(db, "today", nil, now) end)
bench("Prices.Prune", function() A.Prices.Prune(db.candles, M.DayOf(now), 365) end)
bench("Prices.Status (scan candles)", function() A.Prices.Status() end)
-- Paths the report's "Bench gaps" named, each with the realm filter on. Their limits are 2x what origin/next measured
-- when they were added; the FAL task expected to tighten each one is named at it.
-- A Stats page refresh after a record, five tags of 40 items on the page, with the Overview (the default section)
-- selected: page:Refresh reads ST.Cached (the memoised ST.Compute, cold after the data change), and the Overview
-- computes SM.Overview from that result. Other sections compute only their own numbers, so this is the heaviest one.
do
  db.tags = {}
  for t = 1, 5 do
    local set = {}
    for i = 1, 40 do set[tostring(1000 + t * 40 + i)] = true end
    db.tags["Tag " .. t] = set
  end
  local function statsRefresh(range)
    return function()
      A.Data.Changed()
      local st = ST.Cached(db, range, nil, now, extra)
      SM.Overview(db, range, nil, now, extra, st, SM.BestTimes(db, range, nil, now, extra)) -- the page's headline passes it
    end
  end
  limit("Stats refresh all", STATS_ALL_MS, bench("Stats refresh all (cold, as after a record)", statsRefresh("all"), 1))
  limit("Stats refresh 30d", STATS_30D_MS, bench("Stats refresh 30d (cold, as after a record)", statsRefresh("30d"), 2))
  -- Any other section selected (Money, Fees, ...): the refresh is ST.Cached and that section's own numbers, which are
  -- smaller than the Overview's; this times the part every section pays after a record: ST.Cached and the best post
  -- hour behind Timing's headline.
  local function sharedRefresh(range)
    return function()
      A.Data.Changed()
      ST.Cached(db, range, nil, now, extra)
      SM.BestTimes(db, range, nil, now, extra) -- Timing's headline in the section list
    end
  end
  limit("Stats shared numbers all", STATS_SHARED_ALL_MS, bench("Stats shared numbers all (cold, as after a record)", sharedRefresh("all"), 1))
  limit("Stats shared numbers 30d", STATS_SHARED_30D_MS, bench("Stats shared numbers 30d (cold, as after a record)", sharedRefresh("30d"), 2))
  db.tags = nil
end
-- The first tooltip after an other-gold record (loot and coin land here): what the tooltip reads for an item, from cold
-- caches, with the default period (7d); it leaves out the bag-slot and flip lines. A new item each run, so only the records-wide inputs are rebuilt. FAL-255 (a version for auction records only) tightens it.
do
  local IS, k = A.ItemStats, 0
  local function tip(id)
    local item = { itemID = id, name = "Item " .. (id - 1000) }
    IS.Stats(db, item, "7d", now); IS.MarketFor(tostring(id), "7d", { trendThreshold = 5, lowSupply = 5 }, now)
    IS.LastTrades(db, item, now); IS.Hint(db, item, now); IS.Owned(db, id, now)
    M.ValueOf(tostring(id), now)
  end
  limit("Tooltip after an other-gold record", TIP_MS, bench("Tooltip (cold, after an other-gold record)", function()
    local rec = { id = A.DB.NextId(), t = now, char = chars[1], kind = "loot", amount = 100, source = "bench", itemCount = 0 }
    A.DB.Stamp(rec); table.insert(db.other, rec); A.Data.OtherChanged()
    k = k + 1; tip(1001 + k) end, 5))
  bench("Tooltip (warm, another item)", function() k = k + 1; tip(1001 + k) end, 5)
end
-- The tooltip's disenchant value on a cache miss with 3000 casts: ItemStats.DestroyFor (DEDeals.Yield, Value and
-- PriceAt for the materials, Destroy.Value for the item), the GetItemInfo call stubbed, each from a fresh db table so
-- the Destroy memo is cold. FAL-279: one pass over the casts, not one per lookup.
do
  local casts = {}
  for i = 1, 3000 do casts[i] = { t = now, method = "de", srcItemID = 1000 + i, srcQty = 1, q = 2 + i % 3, il = 20 + (i % 12) * 5, results = { { 10940 + i % 4, 1 + i % 3 } } } end
  limit("Tooltip DE value cold, 3000 casts", 3, bench("Tooltip DE value (cold, 3000 casts)", function()
    local d = { destroys = casts }
    A.ItemStats.DestroyFor(d, { itemID = 1001 }, { quality = 3, ilvl = 40, classID = 4 }, "faction", now) end, 5))
end
-- Market search over the 59k Auctionator keys, as MarketResults:Build calls it (the default search index over the
-- whole key list, item names from the client): "na" matches every gear key (the worst case), "name2000" a handful.
-- The first search of a session builds the index (one call here, not timed); the numbers are warm searches, which is
-- what each keystroke costs after that. FAL-256 tightens both.
do
  local ours, order = M.OurItems(db, now)
  local function search(q) return function() M.Search(q, order, 50 + #order, function() end) end end
  local t = os.clock(); search("na")()
  print(string.format("Market search index build + first search: %.1f ms", (os.clock() - t) * 1000))
  limit("Market search 59k keys, broad query", SEARCH_BROAD_MS, bench("Market.Search 59k keys, \"na\" (matches all gear), warm", search("na"), 5))
  limit("Market search 59k keys, narrow query", SEARCH_NARROW_MS, bench("Market.Search 59k keys, \"name2000\", warm", search("name2000"), 5))
end
-- The learned deposit rate (Util.DepositRate) and the sell advisor's inputs as they run while the AH is open: after a
-- new posting the rate is learned again, after any other record it is not.
local function newPosting()
  local pid = A.DB.NextId()
  db.postings[pid] = { id = pid, t = now, char = chars[1], house = house, ah = "faction", itemID = 1001, itemName = "Item 1",
    qty = 1, remaining = 1, unit = 1000, duration = 1, deposit = 50, state = "open" }
  A.Data.Changed()
end
limit("U.DepositRate after a posting", 15, bench("U.DepositRate (cold, after a posting)", function()
  newPosting(); A.Util.DepositRate("faction") end))
limit("U.DepositRate after a record", 5, bench("U.DepositRate (after another record)", function()
  A.Data.Changed(); A.Util.DepositRate("faction") end))
limit("SA.Context after a posting", 20, bench("SA.Context (cold, after a posting)", function()
  newPosting(); A.SellAdvisor.Context(db, now) end))
-- composites
-- one recorded event first: every refresh follows a Changed, so the caches start cold
limit("RefreshAHPanel", 100, bench("COMPOSITE RefreshAHPanel (cold, as after a record)", function()
  A.Data.Changed()
  Q.Totals(db, "today", nil, now, extra); Q.OpenListings(db, now, nil, extra); Q.Activity(db, "all", nil, now, extra, 30) end))
-- FAL-363: the AH panel after a record builds its posting lists a step a frame (UI.RefreshAHPanel through
-- Query.ColdPostingSteps), then refreshes with them kept: the longest of those frames
do
  local worst = 0
  for _ = 1, 3 do
    A.Data.Changed()
    for _, fn in ipairs(Q.ColdPostingSteps(db, { "today", "all" }, now)) do
      local a = os.clock(); fn(); worst = math.max(worst, (os.clock() - a) * 1000)
    end
    local a = os.clock()
    Q.Totals(db, "today", nil, now, extra); Q.OpenListings(db, now, nil, extra); Q.Activity(db, "all", nil, now, extra, 30)
    worst = math.max(worst, (os.clock() - a) * 1000)
  end
  print(string.format("RefreshAHPanel after a record, posting lists over frames: longest frame %.1f ms", worst))
  limit("RefreshAHPanel after a record, longest frame", PANEL_FRAME_MS, worst)
end
bench("part Totals today", function() A.Data.Changed(); Q.Totals(db, "today", nil, now, extra) end, 3)
bench("part Totals 7d", function() A.Data.Changed(); Q.Totals(db, "7d", nil, now, extra) end, 3)
bench("part Totals prev7d", function() A.Data.Changed(); Q.Totals(db, Q.PrevRange("7d", now), nil, now, extra) end, 3)
bench("part Totals 30d", function() A.Data.Changed(); Q.Totals(db, "30d", nil, now, extra) end, 3)
bench("part Totals prev30d", function() A.Data.Changed(); Q.Totals(db, Q.PrevRange("30d", now), nil, now, extra) end, 3)
bench("part Items 30d", function() A.Data.Changed(); Q.Items(db, "30d", nil, now, extra) end, 3)
bench("part Scoped+NetSeries", function() A.Data.Changed(); M.NetSeries(Q.Scoped(db, nil, now, extra), M.StartT("30d", now), now, M.Day0()) end, 3)
bench("part Activity100", function() A.Data.Changed(); Q.Activity(db, "all", nil, now, extra, 100) end, 3)
bench("part OpenListings", function() A.Data.Changed(); Q.OpenListings(db, now, nil, extra) end, 3)
bench("COMPOSITE Desk.Refresh range=30d (cold, as after a record)", function()
  A.Data.Changed()
  local DD = A.DeskData
  DD.Tiles(db, "30d", nil, now, extra); Q.OpenListings(db, now, nil, extra)
  DD.Sources(db, "30d", nil, now, extra)
  M.NetSeries(Q.Scoped(db, nil, now, extra), M.StartT("30d", now), now, M.Day0(), DD.OtherCounted(db, nil, now, extra))
  A.Wallet.PerChar(db, nil, now)
  DD.Recent(db, nil, now, extra, 40) end, 3)
-- Plan (Ledger/Plan.lua) as the Plan page runs it: synthetic recipes and crafts on top of the year. Cold = after a
-- record (every input rebuilt); warm = a new invest amount (cached inputs, only buys, rank and fill).
do
  local P, SA, CR = A.Plan, A.SellAdvisor, A.Crafting
  local char = A.Util.Char()
  db.recipes = {}
  for i = 1, 300 do db.recipes[i] = { n = "Recipe " .. i, o = 1000 + i, q = 1, r = { { 1300 + i, 2 }, { 1600 + i, 1 }, { 1900 + i % 100, 3 } }, p = "Tailoring" } end
  db.crafts = {}
  for i = 1, 3000 do local r = (i * 37) % 300 + 1; db.crafts[i] = { t = now - (3000 - i) * 9000, char = char, recipeID = r, itemID = 1000 + r, qty = 1, reagents = { { 1300 + r, 2 } } } end
  db.ahVisits = {}
  for i = 1, 1500 do local t = now - (1500 - i) * 20000; db.ahVisits[i] = { t = t, stop = t + 600, char = chars[i % 5 + 1], house = house } end
  db.mailExpiry = { [char] = { t = now, mails = {} } }
  for i = 1, 30 do db.mailExpiry[char].mails[i] = { s = "Auction expired: Item " .. i, n = 1, x = now + i * 7200 } end
  db.inv = { [char] = { bags = {}, mail = {}, free = 20, t = { bags = now, mail = now, free = now } } }
  for i = 1, 60 do db.inv[char].mail[1000 + i] = 5 end
  A.Data.Changed()
  local function nameOf(id) return "Item " .. id end
  local opts = { char = char, range = "30d", settings = db.settings, gold = 5e7, bagsT = now, nameOf = nameOf,
    crafts = function() -- as page:PlanCrafts: every priced recipe, at the deal math's markets
      local markets = { db = db, now = now }
      local _, st = CR.Rows(db, (CR.Chains(db)), Q.Items(db, "all", nil, now, extra, "net", false), function() return 0 end, nameOf,
        function(id, ah) return A.DEDeals.ItemMarket(id, ah, markets) end, (CR.Floor(db.settings)))
      return st.priced
    end,
    buys = function(hours) return S.BuyList({ budget = math.huge, hours = hours }).rows end,
    de = function() return (A.DEDeals.Compute({ plan = true })) end, vendor = function() return (A.VendorDeals.Compute({})) end }
  -- The DE and Vendor walks over the 59k price keys run over frames (DD.FRAME_MS of profiler time each): drive them to
  -- the end the way the game does, a frame being one C_Timer queue pass with GetTime moving, on the real clock.
  if not PART2 then
    local queue, frameNo, savedCT, savedDPS, savedGT, savedTime, shift = {}, 0, C_Timer, debugprofilestop, GetTime, time, 0
    time = function() return NOW + shift end
    C_Timer = { After = function(_, fn) queue[#queue + 1] = fn end }
    debugprofilestop = function() return os.clock() * 1000 end
    GetTime = function() return frameNo end
    local frames, worst, total
    local function walk(cold)
      if cold then A.DEDeals.ResetCache(); A.VendorDeals.ResetCache()
      else shift = shift + A.DEDeals.TTL + 1; A.History.Bump() end -- an Auctionator update, DD.TTL after the last walk
      queue, frameNo, frames = {}, 0, 0
      local a = os.clock()
      local _, dst = A.DEDeals.Compute({}); local _, vst = A.VendorDeals.Compute({})
      worst = (os.clock() - a) * 1000 -- the first frame: the key lists are copied up front
      assert(#queue > 0 and (not cold or dst.pending and vst.pending), "both walks start")
      while #queue > 0 do
        local q = queue; queue = {}; frameNo = frameNo + 1; frames = frames + 1
        local f = os.clock()
        for _, fn in ipairs(q) do fn() end
        worst = math.max(worst, (os.clock() - f) * 1000)
      end
      total = (os.clock() - a) * 1000
    end
    -- the first walk of a session (item info cold) and a re-walk after an Auctionator update (item info cached): the
    -- time from the Compute that starts it to the last frame.
    walk(true)
    print(string.format("DE + Vendor walk over %d keys, cold item info: %.0f ms in %d frames, longest frame %.1f ms",
      N_GR + N_PLAIN, total, frames, worst))
    do -- the walks do real work: deals found, and how often a gear key's yield came from the memo
      local _, dst = A.DEDeals.Compute({}); local _, vst = A.VendorDeals.Compute({})
      local combos, n = {}, 0
      for i = 1, N_GR do
        local q, ilvl, class = gearFacts(20000 + i % N_GEAR_IDS)
        if A.DEDeals.TableYield(q, ilvl, class) then combos[q .. ":" .. ilvl .. ":" .. class] = true; n = n + 1 end
      end
      local distinct = 0; for _ in pairs(combos) do distinct = distinct + 1 end
      print(string.format("  DE: %d deals + %d without enough data (%d seen); Vendor: %d under + %d use + %d stale; yield memo: %d distinct yields over %d gear keys (%.2f%% hits)",
        dst.rows, dst.stale + dst.thin, dst.seen, vst.under, vst.use, vst.stale, distinct, n, 100 * (1 - distinct / n)))
      assert(dst.rows + dst.stale + dst.thin > 0 and vst.under + vst.stale > 0, "both walks find would-be deals")
    end
    limit("DE + Vendor walk 59k keys, cold info", WALK_COLD_MS, total)
    limit("DE + Vendor walk 59k keys, longest frame", WALK_FRAME_MS, worst)
    local bestWarm, worstFrame = 1e9, 0
    for _ = 1, 3 do walk(false); bestWarm = math.min(bestWarm, total); worstFrame = math.max(worstFrame, worst) end
    print(string.format("DE + Vendor re-walk, item info cached: %.0f ms (best of 3), longest frame %.1f ms", bestWarm, worstFrame))
    limit("DE + Vendor re-walk 59k keys", WALK_WARM_MS, bestWarm)
    limit("DE + Vendor re-walk, longest frame", WALK_REWALK_FRAME_MS, worstFrame)
    local rows, st = A.DEDeals.Compute({})
    assert(#rows > 0 and not st.pending, "the DE walk finished with rows")
    C_Timer, debugprofilestop, GetTime, time = savedCT, savedDPS, savedGT, savedTime
  end
  local res = P.Refresh(db, now, opts)
  print(string.format("Plan: %d actions, %d picked", #res.actions, #res.steps))
  bench("Plan.Refresh (cold, as after a record)", function() A.Data.Changed(); P.Refresh(db, now, opts) end, 3)
  local m = 30
  limit("Plan.Refresh (warm, new amount)", 100, bench("Plan.Refresh (warm, new amount)", function()
    m = m % 90 + 5; db.settings.planInvest = m * 10000; P.Refresh(db, now, opts) end, 5))
  db.settings.planInvest = nil
end
if misses > 0 then print(misses .. " limit(s) missed"); os.exit(1) end
print("all limits met")

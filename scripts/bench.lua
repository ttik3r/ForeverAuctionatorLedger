-- Benchmark on a synthetic heavy year (40k postings, 25k sales, 5k purchases, 10k failures, 20k other
-- records, candles for 2,000 items x 365 days): builds the data, reports the saved-file size and times
-- the hot paths. Run from the repo root: lua5.1 scripts/bench.lua [archiveMonths]
-- PART2=1 skips the query benches (build, size and load only the rest). Exits 1 when a full-size limit is missed:
--   RefreshAHPanel < 100 ms, Q.Items all < 1 s, U.DepositRate < 15 ms after a posting (< 5 ms after another
--   record), SA.Context < 20 ms after a posting, warm Plan.Refresh < 100 ms.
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
for _, f in ipairs({ "Core/Init", "Core/Util", "Core/Data", "Core/DB", "Core/Settings", "Core/Mode", "Core/Modules", "Ledger/Match", "Ledger/Archive", "Ledger/Other", "Ledger/Query", "Ledger/Stats", "Ledger/Market", "Ledger/Sniper", "Ledger/SellChance", "Ledger/Trust", "Ledger/Cost", "Ledger/Wallet", "Ledger/Inventory", "Ledger/Tags", "Ledger/Crafting", "Ledger/Indicators", "Ledger/Destroy", "Integration/AuctionatorHistory", "Integration/Mastercraft", "Ledger/Rate", "Ledger/ItemStats", "Ledger/Verdict", "Ledger/SellAdvisor", "Ledger/API", "Ledger/StatsMore", "Ledger/DeskData", "Ledger/Flips", "Ledger/Outcomes", "Ledger/Capture", "Ledger/CraftLoop", "Ledger/Results", "Ledger/PriceCurve", "Ledger/LevelUp", "Ledger/DEDeals", "Ledger/Phases", "Ledger/CraftStock", "Ledger/Targets", "Ledger/Plan", "Recorder/Prices", "Recorder/Inventory", "Recorder/Posting", "Recorder/Mail", "Recorder/MailExpiry", "UI/Common" }) do
  dofile("ForeverAuctionatorLedger/Source/" .. f .. ".lua")
end
local A = AHLedger
local Q, M, ST, SM, S = A.Query, A.Market, A.Stats, A.StatsMore, A.Sniper
local ARCH = tonumber(arg and arg[1]) or 0
math.randomseed(42)
local rnd = math.random
local N_ITEMS, DAYS = 2000, 365
local chars = { "Char1-Realm", "Char2-Realm", "Char3-Realm", "Char4-Realm", "Char5-Realm" }
local house = "Realm-Alliance"

-- Auctionator stub: 90-day history per item
local hist = {}
Auctionator = { Database = { db = {}, GetPriceHistory = function(_, k) return hist[k] or {} end,
  GetPrice = function(_, k) return 1000 + (tonumber(k) or 0) % 5000 end },
  Constants = { SCAN_DAY_0 = NOW - 400 * 86400 }, API = { v1 = { GetAuctionPriceByItemID = function(_, id) return 900 + id % 5000 end } } }
for i = 1, N_ITEMS do
  local h = {}
  for d = 310, 399 do h[#h + 1] = { rawDay = d, minSeen = 1000 + (i % 50) * 10 + rnd(0, 200), maxSeen = 1500 + rnd(0, 300), available = rnd(5, 400) } end
  hist[tostring(1000 + i)] = h; Auctionator.Database.db[tostring(1000 + i)] = {}
end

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
local extra = { house = house }
local PART2 = os.getenv("PART2")
local limits, misses = {}, 0
local function limit(name, ms, got)
  if got == nil then print(string.format("  LIMIT %-40s skipped (not run)", name)); return end
  local ok = got < ms
  if not ok then misses = misses + 1 end
  print(string.format("  LIMIT %-40s %8.1f ms < %d ms  %s", name, got, ms, ok and "ok" or "MISSED"))
end
if PART2 then local _b = bench; bench = function(n, f, r) if n:find("^Q%.") or n:find("^Archive") or n:find("^Stats.Compute") or n:find("^StatsMore") or n:find("^Market.[ONVD]") then return end return _b(n, f, r) end end
local now = NOW
for _, r in ipairs({ "today", "7d", "all" }) do
  bench("Q.Totals " .. r, function() Q.Totals(db, r, nil, now, extra) end)
  bench("Q.Activity " .. r, function() Q.Activity(db, r, nil, now, extra) end)
end
bench("Q.NetChange 7d (2x Totals)", function() Q.NetChange(db, "7d", nil, now, extra) end)
bench("Q.OpenListings", function() Q.OpenListings(db, now, nil, extra) end)
bench("Q.ListedQty", function() Q.ListedQty(db, now, nil, extra) end)
bench("Q.Items 7d", function() Q.Items(db, "7d", nil, now, extra) end)
limit("Q.Items all", 1000, bench("Q.Items all", function() Q.Items(db, "all", nil, now, extra) end, 3))
bench("Q.PostingList(nil)", function() Q.PostingList(db, nil) end)
bench("Q.PostingList(today)", function() Q.PostingList(db, now - 86400) end)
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
do -- Mastercraft absent in a client with ~60k globals: the _G scan runs once, not per lookup (AHL-178)
  for i = 1, 60000 do _G["AHLBenchGlobal" .. i] = true end
  A.Mastercraft.Recheck()
  limit("Cost.Basis x300, no Mastercraft, 60k globals", 100, bench("Cost.Basis x300, no Mastercraft, 60k globals", function()
    for i = 1, 300 do A.Cost.Basis(db, { itemID = 900000 + i, name = "Unrecorded " .. i }) end end, 3))
  for i = 1, 60000 do _G["AHLBenchGlobal" .. i] = nil end
end
bench("Wallet.PerChar", function() A.Wallet.PerChar(db, nil, now) end)
bench("Wallet.NetWorth all", function() A.Wallet.NetWorth(db, nil, nil, now) end)
bench("Other.Rows all", function() A.Other.Rows(db, "all", nil, now) end)
bench("Other.Rows today", function() A.Other.Rows(db, "today", nil, now) end)
bench("Prices.Prune", function() A.Prices.Prune(db.candles, M.DayOf(now), 365) end)
bench("Prices.Status (scan candles)", function() A.Prices.Status() end)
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
  db.lastSessionStart = now - 86400; db.settings.goldGoal = 5e9
  DD.Tiles(db, "30d", nil, now, extra); Q.OpenListings(db, now, nil, extra)
  DD.Waterfall(Q.Totals(db, "30d", nil, now, extra)); DD.SinceLogin(db, nil, now, extra)
  M.NetSeries(Q.Scoped(db, nil, now, extra), M.StartT("30d", now), now, M.Day0())
  local pc = A.Wallet.PerChar(db, nil, now); DD.Movers(db, "30d", nil, now, extra, 3); DD.Goal(db, 1e9, now, extra)
  Q.Activity(db, "all", nil, now, extra, 100) end, 3)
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
    crafts = function() -- as page:CraftRows
      local src = CR.DefaultSources(db)
      return CR.Rows(db, CR.PriceChain(src), Q.Items(db, "all", nil, now, extra, "net", false), function() return 0 end, nameOf,
        CR.PriceChain(src, CR.SELL_ORDER))
    end,
    buys = function(hours) return S.BuyList({ budget = math.huge, hours = hours }).rows end }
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

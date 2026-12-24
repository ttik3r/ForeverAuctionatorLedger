-- Backtest of AGB's own gold-making calls (AGB-675): the saves' Auctionator history is rewound to each of several past
-- days, the tools that make calls run on what was known then, and every call is scored against what the market did on
-- the next scanned days (and against ahprice.com's True Value and floor today, when a snapshot is there). Prints a hit
-- rate per tool and per reason, the worst misses, and for each pattern of misses the rule to fix.
--   lua5.1 scripts/calls_backtest.lua [saves dir] [--days N] [--later N] [--limit N] [--top N] [--tools a,b] [--gold G]
--                                     [--no-relax] [--sweep] [--item id,id]
-- --days N     the last N days of the saves' scans are tried as "today" (21)
-- --later N    scanned days that must follow a day for it to be scored (3); a call is judged on up to that many
-- --limit N    rows taken from each tool a day, best first (50: what Scan searches by default)
-- --top N      worst misses listed per tool (8)
-- --tools      sniper,crafts,de,vendor,plan (all)
-- --gold G     the amount the Plan spends, in gold (500); the saves' Invest and Min profit are set aside, so the Plan
--              spends G with the default Min profit for it
-- --no-relax   skip the runs that ask the Sniper again with one rule off at a time (what each rule leaves out)
-- --sweep      ask the Sniper again with each deal-math constant nudged (one at a time) and score each variant on the
--              older and the newer half of the replayed days: a variant better on both is evidence for a new value;
--              with the Plan, also plan 5s, 50s, 5g and 50g under each bankroll curve (Plan.BANKROLL, AGB-687)
-- --item       every call on these items, day by day
-- The replay: for a day D the clock is D at noon, every Auctionator day after D is taken out of the price database
-- (its per-day lows, highs and listed counts) and its current price is the last scan on or before D, then the tools
-- are asked as the add-on asks them (SniperPicks.Compute, Crafting.Rows, DEDeals.Compute, VendorDeals.Compute and
-- Plan.Refresh over those rows). The days come back afterwards. Same saves, same output. Nothing reads the network and
-- nothing buys: the purchase APIs raise. Limits: the ledger records (sales, postings, stock) are as of the save, not
-- of D, so own sell chances, held units and trust checks that read them look ahead a little; prices do not.
-- Scoring (docs/deal-math.md for what AGB assumes): the market's floor after the call is the median of the item's
-- daily lows on the next scanned days it was listed on. A call "made money" when what a unit resells for, AGB's own
-- resale price at most (a unit you list is the floor, undercut, but never above what AGB planned on), less the AH
-- cut beats what it cost. It "reached plan" when the floor got to AGB's resale price. A call whose item is not listed
-- again in those days is not scored.
-- Exits 1 on a Lua error in the add-on, else 0; without saves it prints a note and exits 0. The output names items and
-- prices only, but the saves are personal: do not paste whole runs into issues or PRs.
local say, fmt = print, string.format
io.stdout:setvbuf("no")
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end

local DAYS, LATER, LIMIT, TOP, GOLD, savesDir = 21, 3, 50, 8, 500, nil
local RELAX, ITEMS, SWEEP = true, nil, false
local TOOLS = { sniper = true, crafts = true, de = true, vendor = true, plan = true }
do
  local i, args = 1, arg or {}
  local function value(a)
    i = i + 1
    local v = args[i]
    if not v or v:find("^%-%-") then say("calls_backtest: " .. a .. " needs a value"); os.exit(2) end
    return v
  end
  while args[i] do
    local a = args[i]
    if a == "--days" then DAYS = tonumber(value(a)) or DAYS
    elseif a == "--later" then LATER = tonumber(value(a)) or LATER
    elseif a == "--limit" then LIMIT = tonumber(value(a)) or LIMIT
    elseif a == "--top" then TOP = tonumber(value(a)) or TOP
    elseif a == "--gold" then GOLD = tonumber(value(a)) or GOLD
    elseif a == "--no-relax" then RELAX = false
    elseif a == "--sweep" then SWEEP = true
    elseif a == "--item" then
      ITEMS = {}
      for id in value(a):gmatch("%d+") do ITEMS[tonumber(id)] = true end
    elseif a == "--tools" then
      TOOLS = {}
      for t in value(a):gmatch("%a+") do TOOLS[t] = true end
    elseif a:find("^%-%-") then say("calls_backtest: unknown option " .. a); os.exit(2)
    else savesDir = a end
    i = i + 1
  end
end
local named = savesDir ~= nil or os.getenv("AGB_SAVES") ~= nil
savesDir = (savesDir or os.getenv("AGB_SAVES") or "playground/data/real"):gsub("/*$", "") .. "/"
local LIVE = (os.getenv("AGB_LIVE") or "playground/data/live"):gsub("/*$", "") .. "/"

local function lines(path)
  local f = io.open(path, "r")
  if not f then return function() return nil end end
  return function()
    local l = f:read("*l")
    if not l then f:close() end
    return l
  end
end

-- ## the snapshot (optional): today's True Value and floor, a check on the calls that reaches past the next days ----------
local META, TV, FLOOR, NAMES = {}, {}, {}, {}
local haveLive = false
do
  local f = io.open(LIVE .. "ahprice.csv", "r")
  if f then
    f:close()
    haveLive = true
    for l in lines(LIVE .. "meta.tsv") do local k, v = l:match("^(%w+)\t(.*)$"); if k then META[k] = v end end
    for l in lines(LIVE .. "ahprice.csv") do
      -- item_id,name,market_avg_copper,latest_floor_copper,samples,last_seen_at,true_value_copper (a name may be quoted)
      local id, rest = l:match("^(%d+),(.*)$")
      if id then
        NAMES[tonumber(id)] = rest:match('^"(.-)",') or rest:match("^([^,]*),")
        rest = rest:find('^"') and rest:gsub('^".-",', "", 1) or rest:gsub("^[^,]*,", "", 1)
        local _, floor, samples, _, tv = rest:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*)$")
        id = tonumber(id)
        if tonumber(tv) then TV[id] = { tv = tonumber(tv), samples = tonumber(samples) or 0 } end
        if tonumber(floor) then FLOOR[id] = tonumber(floor) end
      end
    end
  end
end

-- ## boot on the saves ------------------------------------------------------------------------------------------------
dofile("playground/wow/load.lua")
local PG = PG
PG.realDir = savesDir
if not PG.real.available(savesDir) then
  say("calls_backtest: no saves in " .. savesDir .. " (scripts/fetch-saves.sh makes them)")
  os.exit(named and 2 or 0)
end
PG.boot({ seed = 1, real = true })
if PG.realError then say("calls_backtest: " .. tostring(PG.realError)); os.exit(1) end
local A, D = AGB, PG.data
local luaErrors = 0
local function drain(where)
  for _, e in ipairs(PG.errors) do
    luaErrors = luaErrors + 1
    say("LUA ERROR [" .. where .. "] " .. tostring(type(e) == "table" and (e.msg or e[1]) or e):gsub("[\r\n]+", " "):sub(1, 400))
  end
  for i = #PG.errors, 1, -1 do PG.errors[i] = nil end
end
drain("boot")
do -- the tools never spend: the purchase APIs raise (the backtest calls none of them)
  local AH = C_AuctionHouse
  local function never() error("calls_backtest never buys") end
  AH.StartCommoditiesPurchase, AH.ConfirmCommoditiesPurchase, AH.PlaceBid = never, never, never
end

-- ## the price database and its days ----------------------------------------------------------------------------------
local DAY0 = PG.real.DAY0
local db = Auctionator.Database.db
local names = PG.itemNames
for id, name in pairs(NAMES) do -- items the saves do not name: ahprice.com's name
  if not names[id] and name ~= "" then names[id] = { id = id, name = name, quality = 1 } end
end
local byDay, count, newest = {}, {}, 0 -- byDay[day] = keys with a price that day
local totalDays = 0
for k, e in pairs(db) do
  if type(e) == "table" and type(e.h) == "table" then
    for ds in pairs(e.h) do
      local d = tonumber(ds)
      if d then
        local list = byDay[d]
        if not list then list = {}; byDay[d] = list end
        list[#list + 1] = k
        totalDays = totalDays + 1
        if d > newest then newest = d end
      end
    end
  end
end
local biggest = 0
for d, list in pairs(byDay) do count[d] = #list; if #list > biggest then biggest = #list end end
local scanned = {} -- days of a (nearly) full scan: a partial scan day has most items missing, not unchanged
for d, n in pairs(count) do if n >= biggest * 0.2 then scanned[#scanned + 1] = d end end
table.sort(scanned)
if #scanned == 0 then say("calls_backtest: the saves hold no Auctionator history"); os.exit(named and 2 or 0) end
local lastScan = scanned[#scanned]
local function scannedAfter(day, n) -- the first n scanned days after day
  local out = {}
  for _, d in ipairs(scanned) do
    if d > day then out[#out + 1] = d; if #out >= n then break end end
  end
  return out
end
local replay = {} -- the days to try, newest first
for i = #scanned, 1, -1 do
  local d = scanned[i]
  if d > lastScan - DAYS and #scannedAfter(d, LATER) >= LATER then replay[#replay + 1] = d end
end
if #replay == 0 then say(fmt("calls_backtest: no scanned day in the last %d days has %d scanned days after it", DAYS, LATER)); os.exit(named and 2 or 0) end

-- Rewinding: days after the current one leave the database (kept in stash[key][day] = { high, low, listed }); the
-- key's current price becomes its last scan on or before the day. Only downwards, so everything later is in the stash.
local stash, origM, cur = {}, {}, newest
local function rewind(day)
  local touched = {}
  for d = cur, day + 1, -1 do
    local list = byDay[d]
    if list then
      local ds = tostring(d)
      for _, k in ipairs(list) do
        local e = db[k]
        local st = stash[k]
        if not st then st = {}; stash[k] = st; origM[k] = e.m or false end
        st[d] = { e.h[ds], e.l and e.l[ds], e.a and e.a[ds] }
        e.h[ds] = nil
        if e.l then e.l[ds] = nil end
        if e.a then e.a[ds] = nil end
        touched[k] = true
      end
    end
  end
  cur = day
  for k in pairs(touched) do
    local e = db[k]
    local last
    for ds in pairs(e.h) do local d = tonumber(ds); if d and (not last or d > last) then last = d end end
    if last then
      local ds = tostring(last)
      e.m = e.l and e.l[ds] or e.h[ds]
    else
      e.m = nil
    end
  end
end
local function restore()
  for k, st in pairs(stash) do
    local e = db[k]
    for d, v in pairs(st) do
      local ds = tostring(d)
      e.h[ds] = v[1]
      if v[2] ~= nil then e.l = e.l or {}; e.l[ds] = v[2] end
      if v[3] ~= nil then e.a = e.a or {}; e.a[ds] = v[3] end
    end
    e.m = origM[k] or nil
  end
  stash, origM, cur = {}, {}, newest
end

-- The item's daily lows on the next n scanned days after day (those it was listed on): { { day, low, high, listed } }.
local function after(key, day, n)
  local out, st = {}, stash[key]
  if not st then return out end
  for _, d in ipairs(scannedAfter(day, n)) do
    local v = st[d]
    if v then out[#out + 1] = { day = d, low = v[2] or v[1], high = v[1], listed = v[3] } end
  end
  return out
end
local function median(list)
  local n = #list
  if n == 0 then return nil end
  local c = { unpack(list) }
  table.sort(c)
  if n % 2 == 1 then return c[(n + 1) / 2] end
  return math.floor((c[n / 2] + c[n / 2 + 1]) / 2)
end
-- What the item's floor was after day: the median of its daily lows on the next scanned days it was listed on; the
-- number of those days; the lows.
local function floorAfter(key, day)
  local o = after(key, day, LATER)
  if #o == 0 then return nil, 0, o end
  local lows = {}
  for i, v in ipairs(o) do lows[i] = v.low end
  return median(lows), #o, o
end

-- ## helpers -------------------------------------------------------------------------------------------------------------------
local function g(c)
  if not c then return "-" end
  local s = math.abs(c) >= 10000 and fmt("%.2fg", c / 10000) or math.abs(c) >= 100 and fmt("%.2fs", c / 100) or fmt("%dc", c)
  return (c < 0 and s:sub(1, 1) ~= "-") and "-" .. s or s
end
local function nm(id)
  local n = names[id]
  return (n and n.name or ("item " .. tostring(id))):sub(1, 28)
end
local function dateOf(day) return os.date("!%m-%d", (DAY0 + day * 86400)) end
local function head(s) say("\n=== " .. s) end
local function col(s, w) s = tostring(s); return w < 0 and fmt("%-" .. -w .. "s", s:sub(1, -w)) or fmt("%" .. w .. "s", s) end
local function pct(a, b) if not b or b == 0 then return "-" end; return fmt("%3.0f%%", a / b * 100) end
local function bucket(v, cuts, labels)
  for i, c in ipairs(cuts) do if v < c then return labels[i] end end
  return labels[#labels]
end
local function afterCut(v, cut) return v - math.floor(v * cut) end
local FCUT = A.Util.Cut("faction")
local function tvOf(id) local t = TV[id]; return t and t.samples >= 20 and t.tv or nil end

-- A call: { tool, day, id, key, name, paid, plan (AGB's resale or value per unit), promised (profit AGB promised), made
-- (profit if everything sells at the floor that followed, never above AGB's price), hit, reached, floor, days, lows,
-- feats (reason -> bucket), tvOK (True Value agrees; nil without a snapshot value), note }
local calls = {}
local function add(c) calls[#calls + 1] = c; return c end

-- ## one day: the tools --------------------------------------------------------------------------------------------------------
local function changed()
  A.Data.Changed(); D.fireScan()
  for _ = 1, 8 do PG.tick(0.25) end
  drain("scan")
end

local RS = A.RecipeSources
local DM = A.DealMath

-- One pick scored: bought at its current price, resold at the floor that followed, AGB's safe price at most.
local function pickCall(tool, r, day, now, withTrust)
  local q = DM.Quality(r.key, now)
  local floor, n, lows = floorAfter(r.key, day)
  local c = { tool = tool, day = day, id = r.itemID, key = r.key, name = nm(r.itemID), paid = r.current, plan = r.safe,
    promised = r.profit, floor = floor, days = n, lows = lows }
  if floor then
    c.made = afterCut(math.min(r.safe, floor), FCUT) - r.current
    c.hit, c.reached = c.made > 0, floor >= r.safe * 0.95
    c.settled = floor <= r.current * 1.05
  end
  local id = tonumber(r.key)
  local tv = id and tvOf(id)
  if tv then c.tvOK = tv >= r.safe end
  local trust = withTrust and A.SniperPicks.Trust(r, now)
  c.feats = {
    ["dip (price / usual)"] = bucket(r.pct, { 0.4, 0.55, 0.7 }, { "<40%", "40-55%", "55-70%", "70%+" }),
    ["listed a day"] = bucket(r.volume, { 10, 25, 100 }, { "5-9", "10-24", "25-99", "100+" }),
    ["days of data"] = bucket(r.days, { 5, 8, 11 }, { "3-4", "5-7", "8-10", "11+" }),
    ["volatility"] = bucket(q.sigma or 9, { 0.1, 0.25 }, { "calm <.10", "mid .10-.25", "wild .25+" }),
    ["listed now / usual"] = bucket((q.listed or 0) / math.max(1, r.volume), { 0.7, 1.2 }, { "fewer", "usual", "more" }),
    ["safe / usual"] = bucket(r.safe / r.value, { 0.8, 0.95 }, { "<80%", "80-95%", "95%+" }),
    ["profit a unit"] = bucket(r.profit, { 20000, 100000 }, { "1-2g", "2-10g", "10g+" }),
    ["price a unit"] = bucket(r.current, { 10000, 100000 }, { "<1g", "1-10g", "10g+" }),
    ["kind"] = r.key:find("^%d+$") and "item" or "gear",
  }
  if withTrust then c.feats["trust"] = trust and trust.level or "unrated" end
  return c
end

-- Sniper rules, each asked again with that rule off (SniperPicks candidate() checks them in this order: an item that
-- shows up only then was left out by that rule alone). where: the rule's file and function.
local function with(q, field, value) local c = {}; for k, v in pairs(q) do c[k] = v end; c[field] = value; return c end
local RULES = {
  { name = "volatile", where = "Ledger/DealMath.lua MAX_SIGMA (SniperPicks candidate())",
    opts = function(o) o.qualityOf = function(k, t) local q = DM.Quality(k, t, A.Sniper.ResaleAH()); return with(q, "sigma", math.min(q.sigma or 0, DM.MAX_SIGMA - 1e-6)) end end }, -- safe keeps its sigma
  { name = "lowVolume", where = "Ledger/SniperPicks.lua P.DEFAULT_MIN_VOLUME", opts = function(o) o.minVolume = 0 end },
  { name = "notCheap", where = "Ledger/Sniper.lua S.DEFAULT_PCT (the buy share)", opts = function(o) o.pct = 0.9 end },
  { name = "flooded", where = "Ledger/DealMath.lua QualityOf(): DM.FLOOD",
    opts = function(o) o.qualityOf = function(k, t) return with(DM.Quality(k, t, A.Sniper.ResaleAH()), "flooded", false) end end },
  { name = "settled", where = "Ledger/DealMath.lua QualityOf(): held, DM.FRESH",
    opts = function(o) o.qualityOf = function(k, t) return with(DM.Quality(k, t, A.Sniper.ResaleAH()), "held", false) end end },
  { name = "lowProfit", where = "Ledger/SniperPicks.lua P.DEFAULT_MIN_PROFIT (20 silver kept: under that it is noise)", opts = function(o) o.minProfit = 2000 end },
}
local function sniperCalls(day, now)
  local rows = A.SniperPicks.Compute({ now = now, limit = LIMIT })
  drain("picks")
  for _, r in ipairs(rows) do add(pickCall("sniper", r, day, now, true)) end
  if RELAX and TOOLS.sniper then
    local all, have = A.SniperPicks.Compute({ now = now, limit = 1e9 }), {}
    for _, r in ipairs(all) do have[r.key] = true end
    for _, rule in ipairs(RULES) do
      local o = { now = now, limit = 1e9 }
      rule.opts(o)
      local more, n = A.SniperPicks.Compute(o), 0
      drain("relax")
      for _, r in ipairs(more) do
        if not have[r.key] and n < LIMIT then n = n + 1; add(pickCall("left out: " .. rule.name, r, day, now, false)) end
      end
    end
  end
  return rows
end

-- --sweep: each constant nudged, one at a time. A variant sets module constants (set: { module, key, value }) or Sniper
-- options (opts) for one more Sniper run a day, at now + 61 s x its number: DealMath.Quality caches a key's numbers for
-- 60 s, so a variant never reads another's. The constants come back after each run.
local SWEEP_SPEC = {
  { "DealMath", "RISK_Z", { 0.35, 1.05 } }, { "DealMath", "MAX_SIGMA", { 0.35, 0.7 } }, { "DealMath", "FLOOD", { 1.25, 2, 3 } },
  { "DealMath", "FLOOD_MIN", { 3, 10 } },
  { "DealMath", "FRESH", { 0.75, 0.95 } }, { "DealMath", "HALF_LIFE", { 1.5, 6 } }, { "DealMath", "MIN_DAYS", { 2, 5 }, "SniperPicks" },
  { "opts", "minVolume", { 3, 10 } }, { "opts", "pct", { 0.6, 0.8 } }, { "opts", "minProfit", { 5000, 20000 } },
}
local VARIANTS = {}
for _, s in ipairs(SWEEP_SPEC) do
  for _, v in ipairs(s[3]) do
    local var = { name = s[1] .. "." .. s[2] .. "=" .. v, set = {}, opts = {} }
    if s[1] == "opts" then var.opts[s[2]] = v
    else
      var.set[1] = { s[1], s[2], v }
      if s[4] then var.set[2] = { s[4], s[2], v } end -- a copy of the constant another module took at load
    end
    VARIANTS[#VARIANTS + 1] = var
  end
end
local swept = {} -- the variants' scored picks
local function sweepCalls(day, now)
  for i, v in ipairs(VARIANTS) do
    local old = {}
    for j, s in ipairs(v.set) do old[j] = A[s[1]][s[2]]; A[s[1]][s[2]] = s[3] end
    local t = now + 61 * i
    local o = { now = t, limit = LIMIT }
    for k, x in pairs(v.opts) do o[k] = x end
    local rows = A.SniperPicks.Compute(o)
    drain("sweep " .. v.name)
    for _, r in ipairs(rows) do
      local c = pickCall("sniper", r, day, t, false)
      c.variant = v.name
      swept[#swept + 1] = c
    end
    for j = #v.set, 1, -1 do local s = v.set[j]; A[s[1]][s[2]] = old[j] end
  end
end

local function craftCalls(day, now)
  local fdb = A.DB.Get()
  local favor = RS.FavorRate(fdb)
  local unlearned = { list = RS.Unlearned(fdb), offer = function(r) return RS.Offer(r, A.History and A.History.HomePrice, favor) end }
  local items = A.Query.Items(fdb, "all", nil, now, {}, "net", false)
  local markets = { db = fdb, now = now }
  local rows, st = A.Crafting.Rows(fdb, (A.Crafting.Chains(fdb)), items, function() return 0 end, function(id) return A.Market.NameOf(id) end,
    function(id, ah) return A.DEDeals.ItemMarket(id, ah, markets) end, 0, nil)
  drain("crafts")
  local n = 0
  for _, r in ipairs(rows) do
    if n >= LIMIT then break end
    n = n + 1
    local rec = r.recipe
    local m = A.DEDeals.ItemMarket(r.itemID, r.ah, markets)
    local per = rec.q or 1
    local floor, nd, lows = floorAfter(tostring(r.itemID), day)
    local c = { tool = "crafts", day = day, id = r.itemID, key = tostring(r.itemID), name = nm(r.itemID), paid = r.cost, plan = m.sell,
      promised = r.profit, floor = floor, days = nd, lows = lows, per = per }
    if floor and m.sell then
      local sells = math.min(m.sell, floor)
      c.made = afterCut(sells * per, r.cutRatio) - r.cost
      c.hit, c.reached = c.made > 0, floor >= m.sell * 0.95
      c.settled = floor <= (r.cost / per) * 1.05
    end
    -- True Value: the product after the cut less the materials, all at True Value
    local tvp, cost, ok = tvOf(r.itemID), 0, true
    for _, e in ipairs(rec.r) do
      local t = tvOf(e[1])
      if t then cost = cost + t * e[2] else ok = false end
    end
    if tvp and ok then c.tvOK = afterCut(tvp * per, r.cutRatio) - cost > 0 end
    local own = r.saleRate
    c.feats = {
      ["margin (profit / cost)"] = bucket(r.margin or 0, { 0.25, 0.75, 2 }, { "<25%", "25-75%", "75-200%", "200%+" }),
      ["sell chance"] = bucket(r.chance or 0, { 0.5, 0.8 }, { "<50%", "50-80%", "80%+" }),
      ["profit a craft"] = bucket(r.profit, { 10000, 50000 }, { "<1g", "1-5g", "5g+" }),
      ["your own sales"] = (r.soldQty or 0) > 0 and "sold before" or "never sold",
      ["through sub-crafts"] = r.sub and "yes" or "no",
      ["units a craft"] = per > 1 and "several" or "one",
    }
    add(c)
  end
  return rows, st
end

-- The disenchant deals: bought at the listing, the materials sold at the floor that followed (every unit sells, after
-- the cut), none of AGB's sell chances or deposits.
local function deCalls(day, now, plan)
  local rows = A.DEDeals.Compute({ now = now, limit = LIMIT, plan = plan or nil })
  drain("disenchant")
  if plan then return rows end
  for _, r in ipairs(rows) do
    local value, seen, missing, tvValue, tvAll = 0, 0, false, 0, true
    for _, m in ipairs(r.mats) do
      if m.price then
        local units = m.chance * m.qty
        local f = floorAfter(tostring(m.id), day)
        local twin = A.DEDeals.EssenceTwin(m.id)
        local alt = twin and floorAfter(tostring(twin), day)
        local unit = f
        if alt then
          alt = A.DEDeals.EssenceConvert(m.id, alt)
          if not unit or alt > unit then unit = alt end
        end
        if unit then value = value + units * afterCut(unit, FCUT); seen = seen + 1 else missing = true end
        local t = tvOf(m.id)
        if t then tvValue = tvValue + units * afterCut(t, FCUT) else tvAll = false end
      end
    end
    local c = { tool = "de", day = day, id = r.itemID, key = r.key, name = nm(r.itemID), paid = r.price, plan = r.de, promised = r.profit,
      days = 0, lows = {} }
    if seen > 0 and not missing then
      c.floor, c.days = value, LATER
      c.made = math.floor(value) - r.price
      c.hit, c.reached = c.made > 0, value >= r.de
      c.settled = false
    end
    if tvAll and tvValue > 0 then c.tvOK = tvValue > r.price end
    c.feats = {
      ["yield from"] = r.source == "measured" and "measured" or "estimate",
      ["quality"] = ({ [2] = "green", [3] = "blue", [4] = "epic" })[r.quality] or "other",
      ["profit a unit"] = bucket(r.profit, { 10000, 50000 }, { "<1g", "1-5g", "5g+" }),
      ["margin"] = bucket(r.margin or 0, { 0.25, 1 }, { "<25%", "25-100%", "100%+" }),
      ["price a unit"] = bucket(r.price, { 10000, 100000 }, { "<1g", "1-10g", "10g+" }),
      ["untrusted materials"] = (r.untrusted or 0) > 0 and "some" or "none",
    }
    add(c)
  end
  return rows
end

local function vendorCalls(day, now)
  local rows = A.VendorDeals.Compute({ now = now, limit = LIMIT })
  drain("vendor")
  for _, r in ipairs(rows) do
    if r.kind == "under" then
      local floor, n, lows = floorAfter(r.key or tostring(r.itemID), day)
      local c = { tool = "vendor", day = day, id = r.itemID, key = r.key or tostring(r.itemID), name = nm(r.itemID), paid = r.price,
        plan = r.vendor, promised = r.profit, floor = floor, days = n, lows = lows }
      if floor then
        -- the deal is the vendor's price over the listing: it held when the floor that followed was still under it
        c.made = math.max(0, r.vendor - floor)
        c.hit, c.reached = floor < r.vendor, floor <= r.price * 1.1
      end
      c.feats = {
        ["profit a unit"] = bucket(r.profit, { 10000, 50000 }, { "<1g", "1-5g", "5g+" }),
        ["price / vendor"] = bucket(r.price / r.vendor, { 0.3, 0.6 }, { "<30%", "30-60%", "60%+" }),
        ["kind"] = (r.key and not r.key:find("^%d+$")) and "gear" or "item",
      }
      add(c)
    end
  end
  return rows
end

-- ## the Plan over those rows ------------------------------------------------------------------------------------------------
-- The Plan reads the saves' settings without their Invest and Min profit: the amount is --gold and the floor the default.
local function planSettings()
  local s = {}
  for k, v in pairs(A.DB.Get().settings or {}) do s[k] = v end
  s.planInvest, s.planMinProfit = nil, nil
  return s
end
-- The Plan of gold (gold) over the day's rows ({ picks, craftSt, de, vendor }); out(c) takes each funded step's call.
local function planCalls(day, now, rows, gold, out)
  local fdb = A.DB.Get()
  local res = A.Plan.Refresh(fdb, now, { gold = gold * 10000, settings = planSettings(), key = "bt" .. day, crafts = function() return rows.craftSt.priced end,
    picks = function() return rows.picks end, de = function() return rows.de end, vendor = function() return rows.vendor end })
  drain("plan")
  local deByID = {}
  for _, c in ipairs(calls) do if c.tool == "de" and c.day == day then deByID[c.id] = c end end
  local vdByID = {}
  for _, c in ipairs(calls) do if c.tool == "vendor" and c.day == day then vdByID[c.id] = c end end
  for _, a in ipairs(res.steps) do
    local c = { tool = "plan", day = day, id = a.itemID, key = tostring(a.itemID), name = nm(a.itemID) .. " (" .. a.kind .. ")",
      paid = a.cost, plan = a.sale, promised = a.profit, expected = a.net, kind = a.kind, days = 0, lows = {} }
    if a.kind == "buy" or a.kind == "craft" then
      local units = a.units or a.qty
      local floor, n, lows = floorAfter(tostring(a.itemID), day)
      c.floor, c.days, c.lows = floor, n, lows
      if floor and units and units > 0 and a.sale then
        local unit = a.sale / units
        c.made = afterCut(math.floor(math.min(unit, floor) * units), FCUT) - a.cost
        c.hit, c.reached = c.made > 0, floor >= unit * 0.95
        c.settled = floor <= a.cost / units * 1.05
      end
    elseif a.kind == "de" then
      local s = deByID[a.itemID]
      if s and s.made then c.made, c.hit, c.reached, c.days = s.made, s.hit, s.reached, s.days end
    elseif a.kind == "vendor" then
      local s = vdByID[a.itemID]
      if s and s.made then c.made, c.hit, c.reached, c.days = s.made, s.hit, s.reached, s.days end
    end
    c.feats = { ["action"] = a.kind }
    if a.kind == "buy" or a.kind == "craft" then -- vendor and disenchant actions are scored as their deals (still there), not as a resale
      c.feats["confidence"] = a.confidence or "?"
      c.feats["expected return"] = bucket(a.ret or 0, { 0.2, 0.5 }, { "10-20%", "20-50%", "50%+" })
    end
    out(c)
  end
  return res
end

-- --sweep with the Plan (AGB-687): the plan of each small amount (PLAN_GOLDS) under each bankroll curve, scored as the
-- Plan's own calls. A variant sets Plan.BANKROLL (0: no scaling, the full limits at every amount) or swaps Plan.Limits
-- for the square-root curve at that threshold. Both come back after each run.
local PLAN_GOLDS = { 0.05, 0.5, 5, 50 }
local PLAN_VARIANTS = { { name = "no scaling", bankroll = 0 } }
for _, v in ipairs({ 25, 50, 100, 200, 500 }) do PLAN_VARIANTS[#PLAN_VARIANTS + 1] = { name = "BANKROLL=" .. v .. "g", bankroll = v * 10000 } end
for _, v in ipairs({ 100, 500 }) do PLAN_VARIANTS[#PLAN_VARIANTS + 1] = { name = "sqrt BANKROLL=" .. v .. "g", bankroll = v * 10000, sqrt = true } end
local function sqrtLimits(amount)
  local P = A.Plan
  local f = (amount and amount < P.BANKROLL) and math.sqrt(math.max(0, amount) / P.BANKROLL) or 1
  local function scale(v) return f < 1 and math.max(1, math.floor(v * f + 0.5)) or v end
  return { trade = scale(P.TRADE_COST), minCost = scale(P.MIN_COST), minProfit = scale(P.DEFAULT_MIN_PROFIT) }
end
local planSwept = {} -- the variants' scored steps
local function withVariant(v, fn)
  local P = A.Plan
  local bankroll, limits = P.BANKROLL, P.Limits
  P.BANKROLL = v.bankroll
  if v.sqrt then P.Limits = sqrtLimits end
  local ok, err = pcall(fn)
  P.BANKROLL, P.Limits = bankroll, limits
  if not ok then error(err, 0) end
end
local function planSweep(day, now, rows)
  for _, v in ipairs(PLAN_VARIANTS) do
    withVariant(v, function()
      for _, gold in ipairs(PLAN_GOLDS) do
        planCalls(day, now, rows, gold, function(c) c.variant, c.gold = v.name, gold; planSwept[#planSwept + 1] = c end)
      end
    end)
  end
end

-- ## replay -------------------------------------------------------------------------------------------------------------------------
local before = totalDays
local planRuns = 0
for _, day in ipairs(replay) do
  rewind(day)
  PG.BASE = DAY0 + day * 86400 + 12 * 3600
  PG.startClock = PG.clock
  changed()
  local now = time()
  local picks, craftRows, craftSt, vdRows
  if TOOLS.sniper or TOOLS.plan then picks = sniperCalls(day, now) end
  if SWEEP and TOOLS.sniper then sweepCalls(day, now) end
  if TOOLS.crafts or TOOLS.plan then craftRows, craftSt = craftCalls(day, now) end
  if TOOLS.de or TOOLS.plan then deCalls(day, now) end
  if TOOLS.vendor or TOOLS.plan then vdRows = vendorCalls(day, now) end
  if TOOLS.plan then
    local rows = { picks = picks, craftSt = craftSt, de = deCalls(day, now, true), vendor = vdRows }
    planCalls(day, now, rows, GOLD, add); planRuns = planRuns + 1
    if SWEEP then planSweep(day, now, rows) end
  end
end
restore()
changed()
do -- the days came back
  local n = 0
  for _, e in pairs(db) do if type(e) == "table" and type(e.h) == "table" then for _ in pairs(e.h) do n = n + 1 end end end
  if n ~= before then say(fmt("calls_backtest: restore lost days: %d before, %d after", before, n)); luaErrors = luaErrors + 1 end
end

-- ## report -----------------------------------------------------------------------------------------------------------------------------
local ORDER = {}
local LABEL = { sniper = "Sniper picks", crafts = "Crafts (known)", de = "Disenchant deals", vendor = "Vendor deals (under)", plan = "Plan actions" }
for _, t in ipairs({ "sniper", "crafts", "de", "vendor", "plan" }) do if TOOLS[t] then ORDER[#ORDER + 1] = t end end
local function stats(list)
  local s = { calls = #list, scored = 0, hit = 0, reached = 0, settled = 0, settledN = 0, promised = 0, made = 0, tvN = 0, tvOK = 0 }
  for _, c in ipairs(list) do
    if c.tvOK ~= nil then s.tvN = s.tvN + 1; if c.tvOK then s.tvOK = s.tvOK + 1 end end
    if c.made then
      s.scored = s.scored + 1
      if c.hit then s.hit = s.hit + 1 end
      if c.reached then s.reached = s.reached + 1 end
      if c.settled ~= nil then s.settledN = s.settledN + 1 end
      if c.settled then s.settled = s.settled + 1 end
      s.promised, s.made = s.promised + (c.promised or 0), s.made + c.made
    end
  end
  return s
end
local byTool = {}
for _, c in ipairs(calls) do byTool[c.tool] = byTool[c.tool] or {}; table.insert(byTool[c.tool], c) end

head(fmt("calls_backtest: %d day(s) replayed (%s to %s), each call judged on the next %d scanned days; saves' scans %s to %s (%d full-scan days)",
  #replay, dateOf(replay[#replay]), dateOf(replay[1]), LATER, dateOf(scanned[1]), dateOf(lastScan), #scanned))
if haveLive then
  say(fmt("  today's check: ahprice.com snapshot %s %s, scanned %s (%d True Values)", tostring(META.realm), tostring(META.faction),
    tostring(META.scanned), (function() local n = 0; for _ in pairs(TV) do n = n + 1 end; return n end)()))
else
  say("  no ahprice.com snapshot in " .. LIVE .. ": the True Value column is empty")
end
say("  made money = a unit resells (at the floor that followed, AGB's resale price at most) for more than it cost, after the cut")
say("  reached plan = the floor that followed got to the resale price AGB planned on (vendor: the floor was still under the vendor price)")
say("  settled = the floor that followed stayed at the price paid: the dip was the new price")
say("  vendor deals: made = what buying at the floor that followed would have made (0 when the deal was gone); the Plan's vendor")
say("  and disenchant actions are scored the same way, so they count in its action bucket only, not its confidence or return")
say("  TV ok = today's True Value (20 samples or more) agrees with the call: resale price at or under it, a craft that pays at it")
if TOOLS.de and not (byTool.de and #byTool.de > 0) then
  say("  disenchant deals: none on any day: the saves and the snapshot hold no item class, level or slot, and DEDeals reads gear only through them")
end

head("Hit rate per tool")
say("  " .. col("tool", -22) .. col("calls", 6) .. col("scored", 7) .. col("made $", 8) .. col("plan", 6) .. col("settled", 8)
  .. col("promised", 11) .. col("made", 11) .. col("TV ok", 8))
for _, t in ipairs(ORDER) do
  local list = byTool[t]
  if list then
    local s = stats(list)
    say("  " .. col(LABEL[t], -22) .. col(s.calls, 6) .. col(s.scored, 7) .. col(pct(s.hit, s.scored), 8) .. col(pct(s.reached, s.scored), 6)
      .. col(pct(s.settled, s.settledN), 8) .. col(g(s.promised), 11) .. col(g(s.made), 11) .. col(s.tvN > 0 and pct(s.tvOK, s.tvN) or "-", 8))
  end
end
say("  promised / made: profit summed over the scored calls, one unit (one craft, one action) each")

head("Hit rate per day (made money / scored)")
do
  local perDay = {}
  for _, c in ipairs(calls) do
    if c.made and TOOLS[c.tool] then
      local p = perDay[c.day] or {}
      perDay[c.day] = p
      local s = p[c.tool] or { 0, 0 }
      p[c.tool] = s
      s[2] = s[2] + 1
      if c.hit then s[1] = s[1] + 1 end
    end
  end
  local line = "  " .. col("day", -6)
  for _, t in ipairs(ORDER) do line = line .. col(t, 12) end
  say(line)
  for i = #replay, 1, -1 do
    local d = replay[i]
    line = "  " .. col(dateOf(d), -6)
    for _, t in ipairs(ORDER) do
      local s = perDay[d] and perDay[d][t]
      line = line .. col(s and fmt("%d/%d", s[1], s[2]) or "-", 12)
    end
    say(line)
  end
end

-- A bucket is a pattern when its calls made money fewer times than the tool's own (15 points or more, about 1.5 standard
-- errors, 8 scored calls at least), or, for resales, stayed at the price paid more often.
local function z(base, r, n)
  local sd = math.sqrt(math.max(base * (1 - base), 0.05) / n)
  return (base - r) / sd
end
local patterns = {}
head("Hit rate per reason (made money, plan reached, settled; <- misses: the bucket makes money 15 points less often than the tool's calls with that reason, <- settles: 15 points more settled)")
for _, t in ipairs(ORDER) do
  local list = byTool[t]
  if list then
    local base = stats(list)
    say(fmt("  %s: %d scored, %s made money", LABEL[t], base.scored, pct(base.hit, base.scored)))
    local feats, order = {}, {}
    for _, c in ipairs(list) do
      if c.made then
        for f, b in pairs(c.feats or {}) do
          if not feats[f] then feats[f] = {}; order[#order + 1] = f end
          feats[f][b] = feats[f][b] or {}
          table.insert(feats[f][b], c)
        end
      end
    end
    table.sort(order)
    for _, f in ipairs(order) do
      local bs, all = {}, {}
      for b, s in pairs(feats[f]) do bs[#bs + 1] = b; for _, c in ipairs(s) do all[#all + 1] = c end end
      table.sort(bs)
      -- the baseline is the tool's calls that carry this reason (the Plan's confidence and return: its buys and crafts)
      local fb = stats(all)
      local rate, settledRate = fb.hit / fb.scored, fb.settledN > 0 and fb.settled / fb.settledN or 0
      for _, b in ipairs(bs) do
        local s = feats[f][b]
        local st = stats(s)
        local r, sr = st.hit / st.scored, st.settled / math.max(1, st.settledN)
        local flag = ""
        if st.scored >= 8 and rate - r >= 0.15 and z(rate, r, st.scored) >= 1.5 then
          flag = flag .. "  <- misses"
          patterns[#patterns + 1] = { tool = t, feat = f, bucket = b, n = st.scored, rate = r, base = rate, made = st.made, list = s, kind = "miss" }
        end
        if st.settledN >= 8 and sr - settledRate >= 0.15 and z(1 - settledRate, 1 - sr, st.scored) >= 1.5 then
          flag = flag .. "  <- settles"
          patterns[#patterns + 1] = { tool = t, feat = f, bucket = b, n = st.scored, rate = sr, base = settledRate, made = st.made, list = s, kind = "settle" }
        end
        say("    " .. col(f, -24) .. col(b, -14) .. col(st.scored, 5) .. " " .. col(pct(st.hit, st.scored), 5) .. col(pct(st.reached, st.scored), 6)
          .. col(pct(st.settled, st.settledN), 6) .. col(g(st.made), 11) .. flag)
      end
    end
  end
end

-- what each rule left out of the Sniper's picks, scored the same way
if RELAX and TOOLS.sniper and byTool.sniper then
  head("What each Sniper rule left out (items that rule alone dropped, scored like the picks)")
  local base = stats(byTool.sniper)
  local baseRate = base.scored > 0 and base.hit / base.scored or 0
  say("  " .. col("rule", -12) .. col("left out", 9) .. col("scored", 7) .. col("made $", 8) .. col("plan", 6) .. col("settled", 8) .. col("made", 11) .. "  verdict")
  say("  " .. col("the picks", -12) .. col(base.calls, 9) .. col(base.scored, 7) .. col(pct(base.hit, base.scored), 8) .. col(pct(base.reached, base.scored), 6)
    .. col(pct(base.settled, base.settledN), 8) .. col(g(base.made), 11))
  for _, rule in ipairs(RULES) do
    local list = byTool["left out: " .. rule.name]
    if list then
      local s = stats(list)
      local r = s.scored > 0 and s.hit / s.scored or 0
      local verdict = "about as expected"
      if s.scored < 10 then verdict = "too few to say"
      elseif r >= baseRate - 0.03 and s.made > 0 then verdict = "too strict: these paid as often as the picks, rule: " .. rule.where
      elseif r <= baseRate - 0.15 then verdict = "right to drop them" end
      say("  " .. col(rule.name, -12) .. col(s.calls, 9) .. col(s.scored, 7) .. col(pct(s.hit, s.scored), 8) .. col(pct(s.reached, s.scored), 6)
        .. col(pct(s.settled, s.settledN), 8) .. col(g(s.made), 11) .. "  " .. verdict)
    end
  end
end

head("Worst misses (a call that lost money, the most lost first)")
for _, t in ipairs(ORDER) do
  local list = byTool[t]
  if list then
    local misses = {}
    for _, c in ipairs(list) do if c.made and not c.hit then misses[#misses + 1] = c end end
    table.sort(misses, function(a, b)
      if a.made ~= b.made then return a.made < b.made end
      if (a.promised or 0) ~= (b.promised or 0) then return (a.promised or 0) > (b.promised or 0) end
      if a.day ~= b.day then return a.day < b.day end
      return a.key < b.key
    end)
    say(fmt("  %s: %d misses of %d scored", LABEL[t], #misses, stats(list).scored))
    for i = 1, math.min(TOP, #misses) do
      local c = misses[i]
      local lows = {}
      for _, v in ipairs(c.lows or {}) do lows[#lows + 1] = g(v.low) end
      say(fmt("    %s %-28s paid %s, AGB's value %s, promised %s -> %s (%s), made %s", dateOf(c.day), c.name, g(c.paid), g(c.plan),
        g(c.promised), t == "vendor" and "deal gone, floor after" or "floor after", #lows > 0 and table.concat(lows, " ") or g(c.floor), g(c.made)))
    end
  end
end

-- what each pattern means for the add-on: file and function, and what the rule does today
local FIX = {
  sniper = {
    ["dip (price / usual)"] = { "Ledger/SniperPicks.lua candidate(), Ledger/Sniper.lua S.DEFAULT_PCT", fmt("buys anything at or under %d%% of the usual price (the recency-weighted median of the daily lows)", math.floor(A.Sniper.DefaultPct() * 100 + 0.5)) },
    ["listed a day"] = { "Ledger/SniperPicks.lua candidate() (P.DEFAULT_MIN_VOLUME), Ledger/DealMath.lua QualityOf() volume", fmt("the only liquidity rule is units listed a day (%d or more)", A.SniperPicks.MinVolume(A.DB.Get().settings or {})) },
    ["days of data"] = { "Ledger/DealMath.lua QualityOf(): DM.MIN_DAYS, RISK_Z", fmt("trusts a usual price from %d days and discounts it by the volatility of those days alone", DM.MIN_DAYS) },
    ["volatility"] = { "Ledger/DealMath.lua QualityOf(): sigma, RISK_Z (safe = price x exp(-RISK_Z x sigma)), DM.MAX_SIGMA", fmt("the safe resale price is the usual price less %s sigma; items under %s sigma are picks", DM.RISK_Z, DM.MAX_SIGMA) },
    ["listed now / usual"] = { "Ledger/DealMath.lua QualityOf(): flooded, DM.FLOOD, DM.FLOOD_MIN", fmt("a dip counts as a flood only at %s times the usual listed units and %d more", DM.FLOOD, DM.FLOOD_MIN) },
    ["safe / usual"] = { "Ledger/DealMath.lua QualityOf(): safe", "the resale price the profit rests on" },
    ["profit a unit"] = { "Ledger/SniperPicks.lua candidate(): minProfit, score", "ranks by profit a unit on the safe price" },
    ["price a unit"] = { "Ledger/SniperPicks.lua candidate()", "no rule looks at the price band" },
    ["kind"] = { "Ledger/SniperPicks.lua candidate(), Ledger/Market.lua ParseKey()", "gear keys (g:/gr:) carry a price per item level or suffix" },
    ["trust"] = { "Ledger/Trust.lua Assess()", "the trust level hides the low ones unless Show low-trust is on" },
  },
  crafts = {
    ["margin (profit / cost)"] = { "Ledger/Crafting.lua Breakdown()", "profit = chance x net sale - (1 - chance) x deposit - material cost, the product at DEDeals.ItemMarket's sell price" },
    ["sell chance"] = { "Ledger/Crafting.lua Breakdown(), Ledger/DealMath.lua Sold(), OwnScale()", "the share of a craft's units sold within a day" },
    ["profit a craft"] = { "Ledger/Crafting.lua Rows(): C.Floor", "keeps rows at the minimum profit" },
    ["your own sales"] = { "Ledger/DealMath.lua OwnScale()", "your own sell chance is blended in once you have posted the product" },
    ["through sub-crafts"] = { "Ledger/Crafting.lua Breakdown(): opts.parts", "prices a craft through its sub-crafts when that is cheaper" },
    ["units a craft"] = { "Ledger/DealMath.lua Sold()", "a craft of several units sells them against its own supply" },
  },
  de = {
    ["yield from"] = { "Ledger/DEDeals.lua Yield(), TableYield()", "the measured or table yield of a disenchant" },
    ["quality"] = { "Ledger/DEDeals.lua TableYield(): GREEN, BLUE, PURPLE", "the table's chances and quantities by quality and item level" },
    ["profit a unit"] = { "Ledger/DEDeals.lua RowOf()", "the minimum deal profit" },
    ["margin"] = { "Ledger/DEDeals.lua Worth()", "materials at their realistic sell prices" },
    ["price a unit"] = { "Ledger/DEDeals.lua Candidate(), RowOf()", "no rule looks at the price band" },
    ["untrusted materials"] = { "Ledger/DEDeals.lua Worth()", "a material DealMath does not trust counts as nothing" },
  },
  vendor = {
    ["profit a unit"] = { "Ledger/VendorDeals.lua RowOf()", "vendor price less the AH price, a listing seen within a day" },
    ["price / vendor"] = { "Ledger/VendorDeals.lua RowOf(), Ledger/DEDeals.lua LISTING_DAYS", "a listing seen today at any price under the vendor's is a deal" },
    ["kind"] = { "Ledger/VendorDeals.lua Candidate()", "item or gear key" },
  },
  plan = {
    ["action"] = { "Ledger/Plan.lua FromPicks(), FromCrafts(), FromDE(), FromVendor()", "each kind's feed; see that tool's rows above" },
    ["confidence"] = { "Ledger/Plan.lua Level(), MarketLevel()", "the confidence floor hides the low ones" },
    ["expected return"] = { "Ledger/Plan.lua Pays(): P.MIN_RETURN, P.BIG_RETURN", fmt("keeps an action from %d%% expected return, takes more of the amount on the convinced ones", math.floor(A.Plan.MIN_RETURN * 100 + 0.5)) },
  },
}
local SETTLE = { "Ledger/DealMath.lua QualityOf(): held (DM.FRESH), flooded (DM.FLOOD)", "a dip is told from a new price by the previous scan's low and by the units listed" }
head("Patterns of misses and the rule to fix (skills/agb-goldmaking/SKILL.md: name the rule, then task and failing test)")
if #patterns == 0 then
  say("  no bucket stood out from its tool")
else
  table.sort(patterns, function(a, b)
    local ka, kb = a.n * math.abs(a.base - a.rate), b.n * math.abs(b.base - b.rate)
    if ka ~= kb then return ka > kb end
    if a.tool ~= b.tool then return a.tool < b.tool end
    return a.feat .. a.bucket < b.feat .. b.bucket
  end)
  for _, p in ipairs(patterns) do
    if p.kind == "miss" then
      say(fmt("  %s / %s = %s: %d scored, %.0f%% made money against %.0f%% across its %s buckets; the bucket made %s", LABEL[p.tool], p.feat, p.bucket, p.n,
        p.rate * 100, p.base * 100, p.feat, g(p.made)))
    else
      say(fmt("  %s / %s = %s: %d scored, %.0f%% settled at the price paid against %.0f%% across its %s buckets (the dip was the new price); the bucket made %s",
        LABEL[p.tool], p.feat, p.bucket, p.n, p.rate * 100, p.base * 100, p.feat, g(p.made)))
    end
    local items, seen = {}, {}
    table.sort(p.list, function(a, b) if a.made ~= b.made then return a.made < b.made end; return a.key < b.key end)
    for _, c in ipairs(p.list) do
      if not c.hit and not seen[c.key] and #items < 4 then seen[c.key] = true; items[#items + 1] = c.name end
    end
    if #items > 0 then say("      e.g. " .. table.concat(items, ", ")) end
    local fix = p.kind == "settle" and SETTLE or (FIX[p.tool] and FIX[p.tool][p.feat])
    if fix then say(fmt("      rule: %s: %s; adjust it for %s = %s", fix[1], fix[2], p.feat, p.bucket)) end
  end
end

if ITEMS then
  head("Calls on the named items")
  for _, c in ipairs(calls) do
    if ITEMS[c.id] and TOOLS[(c.tool:gsub("^left out: .*", "sniper"))] ~= nil then
      local lows = {}
      for _, v in ipairs(c.lows or {}) do lows[#lows + 1] = dateOf(v.day) .. " " .. g(v.low) end
      say(fmt("  %s %-14s %-28s paid %s, AGB's value %s, promised %s; floor after %s [%s]; made %s%s", dateOf(c.day), c.tool, c.name, g(c.paid), g(c.plan),
        g(c.promised), g(c.floor), table.concat(lows, ", "), g(c.made), c.hit == nil and " (not listed again)" or c.hit and "" or "  MISS"))
    end
  end
end

local mid = replay[math.ceil(#replay / 2)]
local function sum(list)
  local st, paid = stats(list), 0
  for _, c in ipairs(list) do if c.made then paid = paid + c.paid end end
  st.ret = paid > 0 and st.made / paid or 0
  return st
end
local function halves(list)
  local a, b = {}, {}
  for _, c in ipairs(list) do if c.day < mid then a[#a + 1] = c else b[#b + 1] = c end end
  return sum(a), sum(b)
end
local function cell(s) return col(s.scored, 5) .. col(s.scored > 0 and pct(s.hit, s.scored) or "-", 6) .. col(g(s.made), 10) .. col(fmt("%.0f%%", s.ret * 100), 7) end

if SWEEP and TOOLS.sniper then
  head("Sweep: the Sniper's picks with one constant nudged at a time (older and newer half of the replayed days)")
  say("  made = one unit a pick, resold at the floor that followed (AGB's resale price at most) after the cut; return = made")
  say("  over the gold paid. A loosened rule adds picks that mostly pay, so made alone favours it: a variant is marked when it")
  say("  makes more on both halves at no lower return (2 points) and no lower made $ (3 points)")
  say("  RISK_Z also moves the resale price the score caps at: a lower one plans a higher price, so it scores higher by itself")
  local s = A.DB.Get().settings or {}
  say(fmt("  as shipped: RISK_Z %s, MAX_SIGMA %s, FLOOD %s, FLOOD_MIN %s, FRESH %s, HALF_LIFE %s, MIN_DAYS %s; the saves' Sniper settings: minVolume %s, pct %s, minProfit %s",
    DM.RISK_Z, DM.MAX_SIGMA, DM.FLOOD, DM.FLOOD_MIN, DM.FRESH, DM.HALF_LIFE, DM.MIN_DAYS, A.SniperPicks.MinVolume(s), A.Sniper.DefaultPct(), A.SniperPicks.MinProfit(s)))
  local baseA, baseB = halves(byTool.sniper or {})
  say("  " .. col("variant", -26) .. col("older: picks", 13) .. col("made $", 8) .. col("made", 8) .. col("return", 7) .. col("newer: picks", 15) .. col("made $", 8) .. col("made", 8) .. col("return", 7))
  say("  " .. col("as shipped", -26) .. col("", 8) .. cell(baseA) .. col("", 10) .. cell(baseB))
  local byVar = {}
  for _, c in ipairs(swept) do byVar[c.variant] = byVar[c.variant] or {}; table.insert(byVar[c.variant], c) end
  local function rate(s) return s.scored > 0 and s.hit / s.scored or 0 end
  for _, v in ipairs(VARIANTS) do
    local sa, sb = halves(byVar[v.name] or {})
    local function holds(v, b) return v.made > b.made and v.ret >= b.ret - 0.02 and rate(v) >= rate(b) - 0.03 end
    local better = holds(sa, baseA) and holds(sb, baseB)
    local worse = sa.made < baseA.made and sb.made < baseB.made
    say("  " .. col((v.name:gsub("^opts%.", "Sniper ")), -26) .. col("", 8) .. cell(sa) .. col("", 10) .. cell(sb)
      .. (better and "  <- better on both" or worse and "  (worse on both)" or ""))
  end
end

if SWEEP and TOOLS.plan then
  head("Sweep: the Plan of a small amount under each bankroll curve (older and newer half of the replayed days)")
  say("  steps = actions funded over those days; scored, made $, made and return as the Plan's own calls (one unit, one action")
  say("  each; vendor and disenchant actions scored as their deals). limits = trade cost / minimum cost / default Min profit")
  say("  at that amount; sqrt scales them by the square root of amount / BANKROLL in place of the amount itself")
  local P = A.Plan
  say(fmt("  as shipped: BANKROLL %s, TRADE_COST %s, MIN_COST %s, DEFAULT_MIN_PROFIT %s", g(P.BANKROLL), g(P.TRADE_COST), g(P.MIN_COST), g(P.DEFAULT_MIN_PROFIT)))
  local byVar = {}
  for _, c in ipairs(planSwept) do
    local k = c.variant .. "|" .. c.gold
    byVar[k] = byVar[k] or {}
    table.insert(byVar[k], c)
  end
  for _, gold in ipairs(PLAN_GOLDS) do
    say(fmt("  amount %s", g(gold * 10000)))
    say("    " .. col("variant", -20) .. col("limits", -26) .. col("older: steps", 12) .. col("scored", 7) .. col("made $", 6) .. col("made", 10) .. col("return", 7)
      .. col("newer: steps", 14) .. col("scored", 7) .. col("made $", 6) .. col("made", 10) .. col("return", 7))
    for _, v in ipairs(PLAN_VARIANTS) do
      local lim
      withVariant(v, function() lim = P.Limits(gold * 10000) end)
      local sa, sb = halves(byVar[v.name .. "|" .. gold] or {})
      say("    " .. col(v.name, -20) .. col(g(lim.trade) .. " / " .. g(lim.minCost) .. " / " .. g(lim.minProfit), -26)
        .. col(sa.calls, 12) .. col("", 2) .. cell(sa) .. col(sb.calls, 14) .. col("", 2) .. cell(sb))
    end
  end
end

drain("end")
say(fmt("\ncalls_backtest: %d Lua error(s)", luaErrors))
os.exit(luaErrors > 0 and 1 or 0)

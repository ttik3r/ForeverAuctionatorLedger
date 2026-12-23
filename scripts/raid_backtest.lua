-- Raid checklist backtest (FAL-674): FAL's raid list (WorldEventData.RAID.ITEMS, keep = N) against what the prices did
-- around the raid unlock, from your saves' Auctionator history and today's ahprice.com snapshot. docs/research-next.md
-- ("Raid unlock") predicts: stockpile before, spike at the unlock (raid weeks 1 and 2), then a fade. This prints, per item,
-- whether each step happened, whether holding keep = N units was worth it, and what Phases.Compare (Stats > Before & after)
-- says for the same markers. See playground/README.md, "Live data".
--   scripts/fetch-live.sh                       # the snapshot (ahprice.com), into playground/data/live (or $FAL_LIVE)
--   lua5.1 scripts/raid_backtest.lua [saves dir]
-- Days are Auctionator's (UTC, counted from PG.real.DAY0); a day's price is the mean of its lowest and highest scanned floor
-- (one scan: that floor). Windows, in days from the unlock day U (the unlock instant, 23:00 UTC, falls late on U):
--   base U-14..U-8   stock U-7..U-1   buy U-3..U-1 (the checklist's day: nobody saw the unlock yet)
--   wk1 U+1..U+7     wk2 U+8..U+14    today = the snapshot's floor (the saves end before it; the days between stay empty)
-- A step "happened" at 15% or more (THRESH). A sale after the 5% cut. No network; no buying: the buy APIs raise an error.
-- Exits 1 on a Lua error in the add-on, else 0; without saves it prints a note and exits 0, without a snapshot 2.
-- The output names items and market prices only, but the saves are personal: do not paste whole runs into issues or PRs.
local say, fmt = print, string.format
io.stdout:setvbuf("no")
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local savesDir = (arg or {})[1]
local named = savesDir ~= nil or os.getenv("FAL_SAVES") ~= nil
savesDir = (savesDir or os.getenv("FAL_SAVES") or "playground/data/real"):gsub("/*$", "") .. "/"
local LIVE = (os.getenv("FAL_LIVE") or "playground/data/live"):gsub("/*$", "") .. "/"
local THRESH, CUT = 0.15, 0.95

local function lines(path)
  local f = io.open(path, "r")
  if not f then return function() return nil end end
  return function()
    local l = f:read("*l")
    if not l then f:close() end
    return l
  end
end
local function exists(path) local f = io.open(path, "r"); if f then f:close() end; return f ~= nil end

-- ## the snapshot (as live_smoke reads it) ---------------------------------------------------------------------------
if not exists(LIVE .. "ahprice.csv") then
  say("raid_backtest: no snapshot in " .. LIVE .. ": run scripts/fetch-live.sh first")
  os.exit(2)
end
local META = {}
for l in lines(LIVE .. "meta.tsv") do local k, v = l:match("^(%w+)\t(.*)$"); if k then META[k] = v end end
local AHNOW = {} -- [id] = { name, floor }: ahprice.com's latest floor of the items it saw in its last day
local TV = {}    -- [id] = { name, tv, avg, samples }
do
  local rows, newest = {}, ""
  for l in lines(LIVE .. "ahprice.csv") do
    -- item_id,name,market_avg_copper,latest_floor_copper,samples,last_seen_at,true_value_copper (a name may be quoted)
    local id, rest = l:match("^(%d+),(.*)$")
    if id then
      local name = rest:match('^"(.-)",') or rest:match("^([^,]*),")
      rest = rest:find('^"') and rest:gsub('^".-",', "", 1) or rest:gsub("^[^,]*,", "", 1)
      local avg, floor, samples, seen, tv = rest:match("^([^,]*),([^,]*),([^,]*),([^,]*),([^,]*)$")
      id = tonumber(id)
      if tonumber(tv) then TV[id] = { name = name, tv = tonumber(tv), avg = tonumber(avg), samples = tonumber(samples) or 0 } end
      if tonumber(floor) and seen then
        rows[#rows + 1] = { id = id, name = name, floor = tonumber(floor), seen = seen }
        if seen > newest then newest = seen end
      end
    end
  end
  local y, mo, d, h, mi, s = newest:match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
  local from = y and os.date("%Y-%m-%dT%H:%M:%S", os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d),
    hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) }) - 86400) or ""
  for _, r in ipairs(rows) do if r.seen >= from then AHNOW[r.id] = { name = r.name, floor = r.floor } end end
end

-- ## boot on the saves ------------------------------------------------------------------------------------------------
dofile("playground/wow/load.lua")
local PG = PG
PG.realDir = savesDir
if not PG.real.available(savesDir) then
  say("raid_backtest: no saves in " .. savesDir .. " (scripts/fetch-saves.sh makes them)")
  os.exit(named and 2 or 0)
end
PG.boot({ seed = 1, real = true })
if PG.realError then say("raid_backtest: " .. tostring(PG.realError)); os.exit(1) end
local A = FAL
local luaErrors = 0
local function drain(where)
  for _, e in ipairs(PG.errors) do
    luaErrors = luaErrors + 1
    say("LUA ERROR [" .. where .. "] " .. tostring(type(e) == "table" and (e.msg or e[1]) or e):gsub("[\r\n]+", " "):sub(1, 400))
  end
  for i = #PG.errors, 1, -1 do PG.errors[i] = nil end
end
drain("boot")
do -- this tool never buys or posts
  local AH = C_AuctionHouse
  local function never() error("raid_backtest never buys or posts") end
  AH.StartCommoditiesPurchase, AH.ConfirmCommoditiesPurchase, AH.PlaceBid = never, never, never
  AH.PostCommodity, AH.PostItem = never, never
end
PG.BASE = os.time()
local DAY0 = PG.real.DAY0
local today = math.floor((time() - DAY0) / 86400)
local db = Auctionator.Database.db -- the decoded price database of the saves
local names = PG.itemNames

-- ## helpers ------------------------------------------------------------------------------------------------------------------
local function g(c)
  if not c then return "-" end
  c = math.floor(c + 0.5)
  local s = math.abs(c) >= 10000 and fmt("%.2fg", c / 10000) or math.abs(c) >= 100 and fmt("%.2fs", c / 100) or fmt("%dc", c)
  return (c < 0 and s:sub(1, 1) ~= "-") and "-" .. s or s
end
local function nm(id)
  local n = names[id]
  return (n and n.name or (TV[id] and TV[id].name) or ("item " .. tostring(id))):sub(1, 34)
end
local function pct(a, b) if not (a and b and b > 0) then return nil end; return a / b - 1 end
local function pcts(p) return p and fmt("%+.0f%%", p * 100) or "-" end
local function head(s) say("\n=== " .. s) end
local function col(s, w) s = tostring(s); return w < 0 and fmt("%-" .. -w .. "s", s:sub(1, -w)) or fmt("%" .. w .. "s", s) end
local function row(cols) say("  " .. table.concat(cols, " ")) end
local function median(t)
  if #t == 0 then return nil end
  local c = {}
  for i, v in ipairs(t) do c[i] = v end
  table.sort(c)
  local n = #c
  return n % 2 == 1 and c[(n + 1) / 2] or (c[n / 2] + c[n / 2 + 1]) / 2
end

-- A db entry's price on one Auctionator day: the mean of the day's lowest and highest scanned floor, nil without a scan.
local function dayPrice(e, d)
  local k = tostring(d)
  local l, h = tonumber(e.l and e.l[k]), tonumber(e.h and e.h[k])
  if l and h then return (l + h) / 2 end
  return l or h
end
-- An item's prices over days a..b: the prices, their days, and the listed quantities (where scanned).
local function window(e, a, b)
  local p, d, q = {}, {}, {}
  if not e then return p, d, q end
  for day = a, b do
    local v = dayPrice(e, day)
    if v then
      p[#p + 1], d[#d + 1] = v, day
      local n = tonumber(e.a and e.a[tostring(day)])
      if n then q[#q + 1] = n end
    end
  end
  return p, d, q
end

-- The unlock and the hotfixes as Auctionator days. U: the day the unlock instant falls on (UTC), from the markers FAL draws.
local U, HOTFIX
do
  for _, m in ipairs(A.WorldEvents.Markers(time())) do
    if m.id == "raid:unlock" and m.at then U = math.floor((m.at - DAY0) / 86400) end
  end
  if not U then say("raid_backtest: the raid unlock marker has no instant"); os.exit(1) end
  HOTFIX = {}
  for _, h in ipairs(A.WorldEventData.RAID.HOTFIXES) do
    local y, mo, d = h.day:match("^(%d+)-(%d+)-(%d+)$")
    if y then
      local noon = os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = 12, min = 0, sec = 0 })
      HOTFIX[#HOTFIX + 1] = { day = math.floor((noon - DAY0) / 86400), label = h.label, date = h.day }
    end
  end
end
local function dayText(d) return d == nil and "-" or fmt("U%+d", d - U) end
local function dateOf(d) return date("!%m-%d", DAY0 + d * 86400 + 43200) end

-- ## one item's series ----------------------------------------------------------------------------------------------------------
local ITEMS = A.WorldEvents.RaidItems()
local function analyse(id, it)
  local e = db[tostring(id)]
  local R = { id = id, it = it }
  local base = window(e, U - 14, U - 8)
  local stock, _, stockQ = window(e, U - 7, U - 1)
  local buyP = window(e, U - 3, U - 1)
  local w1, w1d, w1Q = window(e, U + 1, U + 7)
  local w2 = window(e, U + 8, U + 14)
  R.nBase, R.nStock, R.nW1, R.nW2 = #base, #stock, #w1, #w2
  R.base, R.stock, R.w1, R.w2 = median(base), median(stock), median(w1), median(w2)
  R.buy = median(buyP) or R.stock or R.base
  for i, v in ipairs(w1) do if not R.peak or v > R.peak then R.peak, R.peakDay = v, w1d[i] end end
  R.listedP = pct(median(w1Q), median(stockQ))
  if e then for k in pairs(e.h or {}) do local d = tonumber(k); if d and (not R.lastDay or d > R.lastDay) then R.lastDay = d end end end
  R.last = R.lastDay and dayPrice(e, R.lastDay)
  R.tv = TV[id] and TV[id].tv
  R.today = AHNOW[id] and AHNOW[id].floor
  R.onAH = AHNOW[id] ~= nil
  local hold = R.today or R.last
  -- the three steps, each against the one before: the stockpile over the base, the spike week over the stockpile, the fade
  -- from the highest level reached (the stockpile or the spike week) to today
  R.stockP = pct(R.stock, R.base)
  R.spikeP = pct(R.w1, R.stock)
  R.peakP = pct(R.peak, R.stock)
  R.top = math.max(R.stock or 0, R.w1 or 0)
  R.fadeP = pct(hold, R.top > 0 and R.top or nil)
  R.steps = {}
  if R.stockP and R.stockP >= THRESH then R.steps[#R.steps + 1] = "stockpile" end
  if R.spikeP and R.spikeP >= THRESH then R.steps[#R.steps + 1] = "spike" end
  if R.fadeP and R.fadeP <= -THRESH then R.steps[#R.steps + 1] = "fade" end
  R.pattern = #R.steps > 0 and table.concat(R.steps, "+") or ((R.stock or R.w1) and "none" or "no data")
  -- keep = N: bought at the buy price; sold after the cut, or kept for your own use (no cut, the saving over buying then)
  local n = it.keep or 0
  R.n = n
  if R.buy then
    R.cost = n * R.buy
    R.atPeak = R.peak and (n * R.peak * CUT - R.cost)
    R.atMedian = R.w1 and (n * R.w1 * CUT - R.cost)
    R.atToday = hold and (n * hold * CUT - R.cost)
    R.use = R.w1 and (n * (R.w1 - R.buy))
    if not R.peak then R.verdict = "no wk1 data"
    elseif R.atMedian > 0 then R.verdict = "worth it"
    elseif R.atPeak > 0 then R.verdict = "only at the peak"
    else R.verdict = "lost" end
    if R.atToday then R.holdVerdict = R.atToday > 0 and "hold wins" or "hold loses" end
  else
    R.verdict = "no pre-unlock price"
  end
  return R
end

local results, order = {}, {}
for id in pairs(ITEMS) do order[#order + 1] = id end
table.sort(order)
for _, id in ipairs(order) do results[#results + 1] = analyse(id, ITEMS[id]) end

-- ## the market as a control ----------------------------------------------------------------------------------------------------
-- Every other item in the saves with prices on 3 days or more in each window, a base of 10s or more and 100 or more units
-- listed: how the whole market moved, so a raid item's move is read against it. (A peak of one scan sits above any median,
-- so only medians are compared with the control.)
local ctl = { stock = {}, spike = {}, fade = {}, list = {} }
do
  for k, e in pairs(db) do
    local id = tonumber(k)
    if id and not ITEMS[id] and type(e) == "table" and type(e.h) == "table" then
      local b = window(e, U - 14, U - 8)
      local s, _, sq = window(e, U - 7, U - 1)
      local w1 = window(e, U + 1, U + 7)
      if #b >= 3 and #s >= 3 and #w1 >= 3 and (median(sq) or 0) >= 100 then
        local mb, ms, mw = median(b), median(s), median(w1)
        if mb >= 1000 then
          ctl.list[#ctl.list + 1] = { e = e, base = mb, id = id }
          ctl.stock[#ctl.stock + 1] = ms / mb - 1
          ctl.spike[#ctl.spike + 1] = mw / ms - 1
          local now = AHNOW[id]
          if now and now.floor then ctl.fade[#ctl.fade + 1] = now.floor / math.max(ms, mw) - 1 end
        end
      end
    end
  end
end
local CS, CP, CF = median(ctl.stock), median(ctl.spike), median(ctl.fade)

-- ## the report -------------------------------------------------------------------------------------------------------------------
local newest = U
for _, r in ipairs(results) do if r.lastDay and r.lastDay > newest then newest = r.lastDay end end
say(fmt("raid_backtest: snapshot %s %s, scanned %s; unlock = day %d (%s UTC, called U), today = U%+d; the saves' newest price day U%+d",
  tostring(META.realm), tostring(META.faction), tostring(META.scanned), U, date("!%Y-%m-%d %H:%M", DAY0 + U * 86400 + 23 * 3600), today - U, newest - U))
for _, h in ipairs(HOTFIX) do say(fmt("  hotfix %s = U%+d: %s", h.date, h.day - U, h.label)) end

head("Prices around the unlock (a day's price = mean of its lowest and highest scanned floor; median over the window)")
row({ col("item", -34), col("keep", 4), col("base", 8), col("stock", 8), col("buy", 8), col("wk1 med", 8), col("wk1 peak", 8), col("@", 4), col("wk2", 8), col("last", 8), col("today", 8), col("TV", 8), col("days b/s/1/2", 12) })
for _, r in ipairs(results) do
  row({ col(nm(r.id), -34), col(r.n, 4), col(g(r.base), 8), col(g(r.stock), 8), col(g(r.buy), 8), col(g(r.w1), 8), col(g(r.peak), 8),
    col(dayText(r.peakDay), 4), col(g(r.w2), 8), col(g(r.last), 8), col(r.onAH and g(r.today) or "off AH", 8), col(g(r.tv), 8),
    col(fmt("%d/%d/%d/%d", r.nBase, r.nStock, r.nW1, r.nW2), 12) })
end

head(fmt("Prediction: stockpile (stock/base), spike (wk1 median/stock), fade (today/higher of stock and wk1); a step is %d%% or more", THRESH * 100))
row({ col("item", -34), col("need", -11), col("stockpile", 9), col("spike", 7), col("peak", 7), col("listed", 7), col("fade", 7), col("now/TV", 7), col("pattern", -24) })
for _, r in ipairs(results) do
  row({ col(nm(r.id), -34), col(r.it.need or (r.it.role == "consumable" and "(none)" or r.it.role), -11), col(pcts(r.stockP), 9), col(pcts(r.spikeP), 7),
    col(pcts(r.peakP), 7), col(pcts(r.listedP), 7), col(pcts(r.fadeP), 7), col(pcts(pct(r.today, r.tv)), 7), col(r.pattern, -24) })
end
say(fmt("  market control (%d other items with 100+ listed): stockpile %s, spike %s, fade %s (medians). peak = best day of wk1 over the stockpile; listed = units listed, wk1 over stock", #ctl.list, pcts(CS), pcts(CP), pcts(CF)))

head("keep = N: N units bought at the buy price, then sold after the 5% cut at the wk1 peak / wk1 median / held to today; use = N x (wk1 median - buy): kept for your own raiding")
row({ col("item", -34), col("keep", 4), col("cost", 9), col("at peak", 9), col("at med", 9), col("today", 9), col("use wk1", 9), col("verdict", -20), col("held", -11) })
local tot = { cost = 0, peak = 0, med = 0, today = 0, use = 0, n = 0 }
local groups, gorder = {}, {}
local function groupOf(r)
  if r.it.role == "newmat" then return "new mat" end
  if r.it.role == "mat" then return "mat" end
  return r.it.need or "consumable, no resist"
end
for _, r in ipairs(results) do
  row({ col(nm(r.id), -34), col(r.n, 4), col(g(r.cost), 9), col(g(r.atPeak), 9), col(g(r.atMedian), 9), col(g(r.atToday), 9), col(g(r.use), 9), col(r.verdict, -20), col(r.holdVerdict or "-", -11) })
  if r.cost and r.atPeak and r.atMedian and r.atToday then
    tot.cost, tot.peak, tot.med, tot.today, tot.use, tot.n = tot.cost + r.cost, tot.peak + r.atPeak, tot.med + r.atMedian, tot.today + r.atToday, tot.use + r.use, tot.n + 1
    local k = groupOf(r)
    local gr = groups[k]
    if not gr then gr = { name = k, cost = 0, peak = 0, med = 0, today = 0, n = 0, worth = 0 }; groups[k] = gr; gorder[#gorder + 1] = gr end
    gr.cost, gr.peak, gr.med, gr.today, gr.n = gr.cost + r.cost, gr.peak + r.atPeak, gr.med + r.atMedian, gr.today + r.atToday, gr.n + 1
    if r.verdict == "worth it" then gr.worth = gr.worth + 1 end
  end
end
say(fmt("  basket of %d items (the whole list at its keep): cost %s; resold at the wk1 peak %s, at the wk1 median %s, held to today %s; kept for use %s over buying in wk1",
  tot.n, g(tot.cost), g(tot.peak), g(tot.med), g(tot.today), g(tot.use)))
table.sort(gorder, function(a, b) return a.name < b.name end)
for _, gr in ipairs(gorder) do
  say(fmt("    %-22s %2d items, cost %9s: peak %9s (%s), median %9s (%s), today %9s (%s); %d worth it at the median",
    gr.name, gr.n, g(gr.cost), g(gr.peak), pcts(gr.cost > 0 and gr.peak / gr.cost), g(gr.med), pcts(gr.cost > 0 and gr.med / gr.cost),
    g(gr.today), pcts(gr.cost > 0 and gr.today / gr.cost), gr.worth))
end

-- ## when each step happened ------------------------------------------------------------------------------------------------------
-- The raid items' day price over their base, the median over the items with a price that day, against the control's.
head("When: the median day price over the item's base (U-14..U-8), raid items against the control")
local index = {}
do
  local function daily(list, from, to)
    local out = {}
    for d = from, to do
      local v = {}
      for _, x in ipairs(list) do
        local p = dayPrice(x.e, d)
        if p and x.base then v[#v + 1] = p / x.base end
      end
      out[d] = { med = median(v), n = #v }
    end
    return out
  end
  local rl = {}
  for _, r in ipairs(results) do if r.base then rl[#rl + 1] = { e = db[tostring(r.id)], base = r.base } end end
  local first = U - 14
  local ri, ci = daily(rl, first, newest), daily(ctl.list, first, newest)
  row({ col("day", -9), col("date", -6), col("raid", 6), col("n", 3), col("market", 7), col("event", -24) })
  for d = first, newest do
    local ev = d == U and "unlock 23:00 UTC" or ""
    for _, h in ipairs(HOTFIX) do if h.day == d then ev = "hotfix " .. h.date:sub(6) end end
    if ri[d].n >= 3 then
      index[d] = { raid = ri[d].med, mkt = ci[d].med, n = ri[d].n }
      row({ col(dayText(d), -9), col(dateOf(d), -6), col(pcts(ri[d].med and ri[d].med - 1), 6), col(ri[d].n, 3), col(pcts(ci[d].med and ci[d].med - 1), 7), col(ev, -24) })
    end
  end
  local n, m = {}, {}
  for _, r in ipairs(results) do
    if r.today and r.base then n[#n + 1] = r.today / r.base end
  end
  for _, x in ipairs(ctl.list) do local now = AHNOW[x.id]; if now and now.floor then m[#m + 1] = now.floor / x.base end end
  row({ col("today", -9), col("", -6), col(pcts(median(n) and median(n) - 1), 6), col(#n, 3), col(pcts(median(m) and median(m) - 1), 7), col("ahprice floors", -24) })
  index.today = { raid = median(n), mkt = median(m) }
end

-- ## the hotfixes ------------------------------------------------------------------------------------------------------------------
head("Hotfix days: the 3 days from the hotfix day against the median of the 3 days before it")
local hotCells = {}
do
  local hdr = {}
  for _, h in ipairs(HOTFIX) do hdr[#hdr + 1] = col(h.date:sub(6), 12) end
  row({ col("item", -34), table.concat(hdr, " ") })
  for _, r in ipairs(results) do
    local e = db[tostring(r.id)]
    local cells = {}
    for i, h in ipairs(HOTFIX) do
      local mb, ma = median((window(e, h.day - 3, h.day - 1))), median((window(e, h.day, h.day + 2)))
      local p = mb and ma and ma / mb - 1
      hotCells[i] = hotCells[i] or {}
      hotCells[i][r.id] = p
      cells[#cells + 1] = col(p and pcts(p) or "-", 12)
    end
    row({ col(nm(r.id), -34), table.concat(cells, " ") })
  end
end

-- ## Phases.Compare, offline ----------------------------------------------------------------------------------------------------
-- The same markers Stats > Before & after offers, over the same history: P.Compare(key, marker, 7): the median close of the
-- 7 days before against the 7 days after (the recorded candles first, else Auctionator's history). The markers sit on the
-- machine's local days, so the sides shift by a day with the time zone.
head("Phases.Compare (Stats > Before & after): median close 7 days before -> 7 days after each marker")
local P = A.Phases
local markers = {}
for _, m in ipairs(P.All({}, time())) do if m.id == "raid:unlock" or m.id:find("^hotfix:") then markers[#markers + 1] = m end end
for _, m in ipairs(markers) do
  local w = P.Window(m, time())
  say(fmt("  %s: after side from %s, %d of %d days begun", m.id, date("%Y-%m-%d", P.AfterStart(m)), w.days, P.DAYS))
end
local PC = {}
for _, m in ipairs(markers) do
  say(fmt("\n  -- %s", m.id))
  row({ col("item", -34), col("before", 8), col("after", 8), col("price", 7), col("listed", 7), col("source", -11), col("note", -24) })
  PC[m.id] = {}
  for _, r in ipairs(results) do
    local ok, C = pcall(P.Compare, tostring(r.id), m, P.DAYS, nil, nil)
    if not ok then
      luaErrors = luaErrors + 1
      say("LUA ERROR [Phases.Compare] " .. tostring(C))
    else
      PC[m.id][r.id] = C
      row({ col(nm(r.id), -34), col(g(C.before and C.before.close), 8), col(g(C.after and C.after.close), 8), col(pcts(C.closePct and C.closePct / 100), 7),
        col(pcts(C.volumePct and C.volumePct / 100), 7), col(C.source or (C.ok and "candles" or "-"), -11),
        col(C.ok and "" or fmt("%s (%s/%s days)", tostring(C.reason), tostring(C.before and C.before.days), tostring(C.after and C.after.days)), -24) })
    end
  end
end
drain("compare")

-- ## summary ------------------------------------------------------------------------------------------------------------------------
head("Summary")
local cnt = { data = 0, stockpile = 0, spike = 0, fade = 0, full = 0, none = 0, worth = 0, peakOnly = 0, lost = 0, holdLoses = 0, holdN = 0,
  useWins = 0, useN = 0, peakDayOne = 0, peakN = 0, peakUp = 0, beatSpike = 0, spikeN = 0 }
for _, r in ipairs(results) do
  if r.stock or r.w1 then
    cnt.data = cnt.data + 1
    local s = {}
    for _, x in ipairs(r.steps) do s[x] = true end
    if s.stockpile then cnt.stockpile = cnt.stockpile + 1 end
    if s.spike then cnt.spike = cnt.spike + 1 end
    if s.fade then cnt.fade = cnt.fade + 1 end
    if s.stockpile and s.spike and s.fade then cnt.full = cnt.full + 1 end
    if #r.steps == 0 then cnt.none = cnt.none + 1 end
    if r.spikeP then cnt.spikeN = cnt.spikeN + 1; if CP and r.spikeP - CP >= THRESH then cnt.beatSpike = cnt.beatSpike + 1 end end
    if r.verdict == "worth it" then cnt.worth = cnt.worth + 1 elseif r.verdict == "only at the peak" then cnt.peakOnly = cnt.peakOnly + 1 elseif r.verdict == "lost" then cnt.lost = cnt.lost + 1 end
    if r.atToday then cnt.holdN = cnt.holdN + 1; if r.atToday <= 0 then cnt.holdLoses = cnt.holdLoses + 1 end end
    if r.use then cnt.useN = cnt.useN + 1; if r.use > 0 then cnt.useWins = cnt.useWins + 1 end end
    if r.peakDay then
      cnt.peakN = cnt.peakN + 1
      if r.peakDay <= U + 2 then cnt.peakDayOne = cnt.peakDayOne + 1 end
      if r.peakP and r.peakP >= THRESH then cnt.peakUp = cnt.peakUp + 1 end
    end
  end
end
-- The first day from which the raid items' index stays at +THRESH or more up to the day before the unlock.
local firstUp
for d = U - 14, U - 1 do
  local ok, any = true, false
  for e = d, U - 1 do if index[e] and index[e].raid then any = true; if index[e].raid < 1 + THRESH then ok = false; break end end end
  if ok and any then firstUp = d; break end
end
local topDay, topV -- the day the raid items stood furthest over the control before the unlock
for d = U - 14, U - 1 do
  local x = index[d]
  if x and x.raid and x.mkt and (not topV or x.raid - x.mkt > topV) then topDay, topV = d, x.raid - x.mkt end
end

say(fmt("  The prediction (stockpile, spike, fade), %d list items with prices around the unlock:", cnt.data))
say(fmt("    stockpile: %d of %d rose %d%% or more before the unlock (the control %s). The raid items' index stayed at +%d%% or more from %s (%s), %d day(s) before the unlock,",
  cnt.stockpile, cnt.data, THRESH * 100, pcts(CS), THRESH * 100, firstUp and dayText(firstUp) or "never", firstUp and dateOf(firstUp) or "-", firstUp and (U - firstUp) or 0))
say(fmt("      furthest over the control on %s: %s against %s. Today the raid items stand at %s against their base, the control at %s.",
  topDay and (dayText(topDay) .. " (" .. dateOf(topDay) .. ")") or "-", pcts(topDay and index[topDay].raid - 1), pcts(topDay and index[topDay].mkt - 1),
  pcts(index.today.raid and index.today.raid - 1), pcts(index.today.mkt and index.today.mkt - 1)))
say(fmt("    spike: %d of %d had a wk1 median %d%% or more over the stockpile (the control %s); %d beat the control by %d points. %d of %d had a day of wk1 %d%% or more over it, and %d of %d peaked on U+1 or U+2.",
  cnt.spike, cnt.spikeN, THRESH * 100, pcts(CP), cnt.beatSpike, THRESH * 100, cnt.peakUp, cnt.peakN, THRESH * 100, cnt.peakDayOne, cnt.peakN))
say(fmt("    fade: %d of %d are %d%% or more under the level they reached (the control %s). All three steps: %d; none: %d.",
  cnt.fade, cnt.data, THRESH * 100, pcts(CF), cnt.full, cnt.none))
say(fmt("  keep = N bought at the buy price and resold after the cut: worth it at the wk1 median for %d, only at the wk1 peak for %d, a loss for %d; held to today %d of %d lose.",
  cnt.worth, cnt.peakOnly, cnt.lost, cnt.holdLoses, cnt.holdN))
if tot.n > 0 and tot.cost > 0 then
  say(fmt("    the whole list at keep: cost %s, resold at the wk1 peak %s (%s), at the wk1 median %s (%s), held to today %s (%s). Kept for your own raiding, the saving over buying in wk1 is %s (%d of %d items cheaper than the wk1 median).",
    g(tot.cost), g(tot.peak), pcts(tot.peak / tot.cost), g(tot.med), pcts(tot.med / tot.cost), g(tot.today), pcts(tot.today / tot.cost), g(tot.use), cnt.useWins, cnt.useN))
end
do -- what the data says about the list's own columns
  local ranked = {}
  for _, r in ipairs(results) do if r.cost and r.atMedian then ranked[#ranked + 1] = r end end
  table.sort(ranked, function(a, b) return a.atMedian / a.cost > b.atMedian / b.cost end)
  local function list(from, to, step)
    local s = {}
    for i = from, to, step do
      local r = ranked[i]
      if r then s[#s + 1] = fmt("%s (keep %d: %s at the wk1 median, %s held)", nm(r.id), r.n, pcts(r.atMedian / r.cost), pcts(r.atToday and r.atToday / r.cost)) end
    end
    return table.concat(s, "; ")
  end
  say("    best against their cost: " .. list(1, math.min(3, #ranked), 1))
  say("    worst against their cost: " .. list(#ranked, math.max(1, #ranked - 2), -1))
end
do
  local function grp(name) for _, gr in ipairs(gorder) do if gr.name == name then return gr end end end
  local function med(pred, key)
    local v = {}
    for _, r in ipairs(results) do if pred(r) and r[key] then v[#v + 1] = r[key] end end
    return median(v)
  end
  local isC = function(r) return r.it.need == "confirmed" end
  local isS = function(r) return r.it.need == "speculative" end
  local c, sp = grp("confirmed"), grp("speculative")
  if c and sp then
    say(fmt("  need: confirmed fire potions: stockpile %s, wk1 peak %s over the stockpile, resold at the wk1 median %s, held %s; speculative resist potions: %s, %s, %s, %s.",
      pcts(med(isC, "stockP")), pcts(med(isC, "peakP")), pcts(c.med / c.cost), pcts(c.today / c.cost),
      pcts(med(isS, "stockP")), pcts(med(isS, "peakP")), pcts(sp.med / sp.cost), pcts(sp.today / sp.cost)))
  end
  for i, h in ipairs(HOTFIX) do
    local v = {}
    for _, r in ipairs(results) do local p = hotCells[i] and hotCells[i][r.id]; if p and r.it.role == "consumable" then v[#v + 1] = p end end
    local m = median(v)
    if m then say(fmt("  hotfix %s: the consumables' prices moved %s (median of %d) in the 3 days from it against the 3 before.", h.date, pcts(m), #v)) end
  end
  for _, m in ipairs(markers) do
    local v, ok, n = {}, 0, 0
    for _, r in ipairs(results) do
      local C = PC[m.id] and PC[m.id][r.id]
      if C then n = n + 1; if C.ok then ok = ok + 1; if C.closePct then v[#v + 1] = C.closePct / 100 end end end
    end
    say(fmt("  Phases.Compare %s: %d of %d items have %d days on both sides; the median price move %s%s.", m.id, ok, n, P.MIN_DAYS, ok > 0 and pcts(median(v)) or "-",
      m.id == "raid:unlock" and fmt(" (the wk1 median over the stockpile above: %s, over the control %s)", pcts(med(function() return true end, "spikeP")), pcts(CP)) or ""))
  end
  local drop, sell, keep = {}, {}, {}
  for _, r in ipairs(results) do
    if r.verdict == "lost" then drop[#drop + 1] = fmt("%s (%d)", nm(r.id), r.n)
    elseif r.verdict == "only at the peak" then sell[#sell + 1] = fmt("%s (%d, best day %s)", nm(r.id), r.n, dayText(r.peakDay))
    elseif r.verdict == "worth it" then keep[#keep + 1] = fmt("%s (%d)", nm(r.id), r.n) end
  end
  say("  keep that paid at the wk1 median: " .. (#keep > 0 and table.concat(keep, ", ") or "none"))
  say("  keep that paid only if sold on the peak day: " .. (#sell > 0 and table.concat(sell, ", ") or "none"))
  say("  keep that lost even at the wk1 median (a candidate for keep = 0 when the buy is a resale): " .. (#drop > 0 and table.concat(drop, ", ") or "none"))
end
say("  Rules to review:")
say("   - Data/WorldEvents.lua RAID.ITEMS (keep, need) and its header: the sources are dated 8 Dec, one day before the unlock; by then the raid items sat well over")
say("     their base (the When table), so a list read as \"buy before the unlock\" bought at the stockpile price. keep is a count to use, not a trade signal: the items")
say("     above that lost even at the wk1 median are use counts only; the 11 Dec hotfix cut the consumables' prices within two days of the unlock.")
say("   - docs/research-next.md \"Raid unlock\": the stockpile/spike/fade prediction held as stockpile and fade; the spike was one to two days (the hotfix), and the fade went")
say("     under the base for most items (the When table, today).")
say("   - Ledger/WorldEvents.lua E.RaidItems: no caller outside tests/world_events.lua, so no screen shows RAID.ITEMS yet (docs/plan-events.md layer 2).")
say("   - Ledger/Phases.lua P.Compare / P.DAYS: the 7 days before the unlock are the stockpile, so Before & after shows the spike over the stockpile and never the")
say("     stockpile over a base; medians of one scan a day hide a one-day spike; a marker with fewer than P.MIN_DAYS days on a side shows \"not enough data\".")

drain("end")
say(fmt("\nraid_backtest: %d Lua error(s)", luaErrors))
os.exit(luaErrors > 0 and 1 or 0)

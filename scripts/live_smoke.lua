-- Gold making on live data (AGB-672): your saves with a live auction house snapshot from ahprice.com. Each gold-making
-- tool's picks are shown next to what the snapshot shows by itself (the "market" tables: plain arithmetic on live
-- floors and ahprice.com's True Value), and Findings lists where the two disagree. See playground/README.md, "Live
-- data", and skills/agb-goldmaking/SKILL.md for the research loop this feeds.
--   scripts/fetch-live.sh                                # the snapshot, into playground/data/live (or $AGB_LIVE)
--   lua5.1 scripts/live_smoke.lua [saves dir] [--top N] [--item id,id]
-- Today is now: each item's latest floor in the snapshot is written into Auctionator's price database as today's scan,
-- and the Sniper's searches find one listing at it. The days between the saves' last scan and today stay empty, as
-- after a player's own days without a scan. No network: everything comes from the snapshot and the saves.
-- Exits 1 on a Lua error in the add-on, else 0; without saves it prints a note and exits 0, without a snapshot 2.
-- The output names items and prices only, but the saves are personal: do not paste whole runs into issues or PRs.
local say, fmt = print, string.format
io.stdout:setvbuf("no")
__read = function(path)
  local f = io.open(path, "rb")
  if not f then return nil end
  local s = f:read("*a"); f:close(); return s
end
local top, savesDir, detail = 25, nil, nil
do
  local i, args = 1, arg or {}
  local function value(a)
    i = i + 1
    local v = args[i]
    if not v or v:find("^%-%-") then say("live_smoke: " .. a .. " needs a value"); os.exit(2) end
    return v
  end
  while args[i] do
    local a = args[i]
    if a == "--top" then top = tonumber(value(a)) or top
    elseif a == "--item" then -- only these items, in detail: their days, floor and what DealMath makes of them
      detail = {}
      for id in value(a):gmatch("%d+") do detail[#detail + 1] = tonumber(id) end
      if #detail == 0 then say("live_smoke: --item needs item ids (--item 2589,2592)"); os.exit(2) end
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
local function exists(path) local f = io.open(path, "r"); if f then f:close() end; return f ~= nil end

-- ## the snapshot ----------------------------------------------------------------------------------------------------
if not exists(LIVE .. "ahprice.csv") then
  say("live_smoke: no snapshot in " .. LIVE .. ": run scripts/fetch-live.sh first")
  os.exit(2)
end
local META = {}
for l in lines(LIVE .. "meta.tsv") do local k, v = l:match("^(%w+)\t(.*)$"); if k then META[k] = v end end
local AHNOW = {} -- [id] = { name, floor }: the AH now, ahprice.com's latest floor of the items it saw in its last day
local TV = {} -- [id] = { tv, avg, samples }: ahprice.com, the reference price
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
  for _, r in ipairs(rows) do if r.seen >= from then AHNOW[r.id] = { name = r.name, floor = r.floor, seen = r.seen } end end
end
local APCRAFTS = {} -- ahprice.com's top trusted crafts
for l in lines(LIVE .. "ahprice_crafts.tsv") do
  local spell, name, prof, skill, cost, sale, profit = l:match("^(%d+)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)\t([^\t]*)")
  if spell then APCRAFTS[#APCRAFTS + 1] = { spell = tonumber(spell), name = name, prof = prof, skill = tonumber(skill),
    cost = tonumber(cost), sale = tonumber(sale), profit = tonumber(profit) } end
end

-- The item's listings now: one at its floor (the snapshot has floors only).
local function listingsOf(id)
  local w = AHNOW[id]
  return w and { { unit = w.floor, qty = 1, id = id } } or {}
end

-- ## boot on the saves ------------------------------------------------------------------------------------------------
dofile("playground/wow/load.lua")
local PG = PG
PG.realDir = savesDir
if not PG.real.available(savesDir) then
  say("live_smoke: no saves in " .. savesDir .. " (scripts/fetch-saves.sh makes them)")
  os.exit(named and 2 or 0)
end
PG.boot({ seed = 1, real = true })
if PG.realError then say("live_smoke: " .. tostring(PG.realError)); os.exit(1) end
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
do
  local realm, faction = GetRealmName(), UnitFactionGroup("player")
  local ruleset = META.realm and META.realm:match("^(%a+)%-") or "?"
  if tostring(realm):lower() ~= ruleset or tostring(faction):lower() ~= (META.faction or "?") then
    say(fmt("live_smoke: note: the saves are %s %s, the snapshot %s %s", tostring(realm), tostring(faction), ruleset, tostring(META.faction)))
  end
end

-- ## today's scan --------------------------------------------------------------------------------------------------------
PG.BASE = os.time()
local DAY0 = PG.real.DAY0
local today = math.floor((time() - DAY0) / 86400)
local db = Auctionator.Database.db -- the decoded price database the Auctionator mock answers from
local lastSaved = 0
for _, e in pairs(db) do
  for k in pairs(e.h or {}) do local d = tonumber(k); if d and d < today and d > lastSaved then lastSaved = d end end
end
local names = PG.itemNames
for id, w in pairs(AHNOW) do
  if w.floor and w.floor > 0 then
    local k = tostring(id)
    local e = db[k]
    if not e then e = {}; db[k] = e end
    e.h, e.l, e.a = e.h or {}, e.l or {}, e.a or {}
    local d = tostring(today)
    e.m, e.h[d], e.l[d], e.a[d] = w.floor, w.floor, w.floor, nil
  end
  if not names[id] then names[id] = { id = id, name = w.name, quality = 1 } end
end
for id, t in pairs(TV) do -- items off the AH now: ahprice.com's name
  if not names[id] and t.name and t.name ~= "" then names[id] = { id = id, name = t.name, quality = 1 } end
end

-- The Sniper's searches: one listing at the item's floor (gear by its item id).
do
  local AH = C_AuctionHouse
  local function isGear(id) local c = select(6, C_Item.GetItemInfoInstant(id)); return c == 2 or c == 4 end
  local function rowsOf(id)
    local out, _, link = {}, C_Item.GetItemInfo(id)
    link = link or ("|cffffffff|Hitem:" .. id .. "::::::::|h[Item " .. id .. "]|h|r")
    for i, l in ipairs(listingsOf(id)) do
      out[i] = { auctionID = l.id, quantity = l.qty, unitPrice = l.unit, buyoutAmount = l.unit * l.qty, itemLink = link,
        itemKey = isGear(id) and AH.MakeItemKey(id, 0, 0) or nil }
    end
    return out
  end
  local function later(sec, event, ...) local a = { ... }; C_Timer.After(sec, function() PG.fireEvent(event, unpack(a)) end) end
  AH.SendSearchQuery = function(key)
    if isGear(key.itemID) then later(0.5, "ITEM_SEARCH_RESULTS_UPDATED", key) else later(0.5, "COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end
  end
  AH.GetNumCommoditySearchResults = function(id) return #rowsOf(id) end
  AH.GetCommoditySearchResultInfo = function(id, i) return rowsOf(id)[i] end
  AH.GetNumItemSearchResults = function(key) return #rowsOf(key.itemID) end
  AH.GetItemSearchResultInfo = function(key, i) return rowsOf(key.itemID)[i] end
  local function never() error("live_smoke never buys") end
  AH.StartCommoditiesPurchase, AH.ConfirmCommoditiesPurchase, AH.PlaceBid = never, never, never
end

local function changed() A.Data.Changed(); D.fireScan(); for _ = 1, 8 do PG.tick(0.25) end; drain("scan") end
changed()

-- ## report helpers --------------------------------------------------------------------------------------------------------
local function g(c)
  if not c then return "-" end
  local s = math.abs(c) >= 10000 and fmt("%.2fg", c / 10000) or math.abs(c) >= 100 and fmt("%.2fs", c / 100) or fmt("%dc", c)
  return (c < 0 and s:sub(1, 1) ~= "-") and "-" .. s or s
end
local function nm(id) local n = names[id]; return (n and n.name or ("item " .. tostring(id))):sub(1, 30) end
local function tvOf(id) local t = TV[id]; return t and t.tv end
local function pct(a, b) if not (a and b and b > 0) then return "-" end; return fmt("%+.0f%%", (a / b - 1) * 100) end
local function head(s) say("\n=== " .. s) end
local function row(cols) say("  " .. table.concat(cols, " ")) end
local function col(s, w) s = tostring(s); return w < 0 and fmt("%-" .. -w .. "s", s:sub(1, -w)) or fmt("%" .. w .. "s", s) end
local CUT = 0.95
local findings = {}
local function finding(kind, text) findings[#findings + 1] = { kind, text } end
local now = time()
local fdb = A.DB.Get()
local function qualityText(id)
  local q = A.DealMath.Quality(tostring(id), now, "faction")
  if not q then return "no data" end
  if not q.ok then return "DealMath " .. tostring(q.reason) end
  local s = {}
  if q.held then s[#s + 1] = "held" end
  if q.flooded then s[#s + 1] = "flooded" end
  if (q.sigma or 0) >= 0.5 then s[#s + 1] = fmt("sigma %.2f", q.sigma) end
  if (q.volume or 0) < 5 then s[#s + 1] = fmt("volume %s", tostring(q.volume)) end
  return #s > 0 and table.concat(s, ", ") or fmt("ok, value %s", g(A.Market.FairPrice(id, now, "faction")))
end
say(fmt("live_smoke: snapshot %s %s, scanned %s (%d items on the AH, %d True Values); saves' last scan %d day(s) ago",
  tostring(META.realm), tostring(META.faction), tostring(META.scanned), (function() local n = 0; for _ in pairs(AHNOW) do n = n + 1 end; return n end)(),
  (function() local n = 0; for _ in pairs(TV) do n = n + 1 end; return n end)(), today - lastSaved))
local function salesOf(id) return A.DealMath.SalesPerDay(id, now, "faction") end -- AGB's own estimate, from the saves

if detail then
  for _, id in ipairs(detail) do
    local w, t = AHNOW[id], TV[id]
    head(fmt("%s (%d)", nm(id), id))
    say(fmt("  now: floor %s; True Value %s (%s samples, market avg %s); AGB's sales a day %s",
      g(w and w.floor), g(t and t.tv), tostring(t and t.samples), g(t and t.avg), tostring(salesOf(id))))
    local e, days = db[tostring(id)], {}
    if e then
      for d in pairs(e.h or {}) do days[#days + 1] = tonumber(d) end
      table.sort(days)
      local s2 = {}
      for i = math.max(1, #days - 13), #days do
        local k = tostring(days[i])
        s2[#s2 + 1] = fmt("%s:%s-%s/%s", days[i] - today, g(e.l[k]), g(e.h[k]), tostring(e.a[k]))
      end
      say("  days (from today; low-high/listed): " .. table.concat(s2, " "))
    end
    local q = A.DealMath.Quality(tostring(id), now, "faction")
    if q then
      say(fmt("  DealMath: ok %s reason %s; days %s, price %s, safe %s, median %s, prev %s, current %s, age %s",
        tostring(q.ok), tostring(q.reason), tostring(q.days), g(q.price), g(q.safe), g(q.median), g(q.prev), g(q.current), tostring(q.age)))
      say(fmt("    held %s, flooded %s (listed %s), sigma %s, volume %s, demand %s a day",
        tostring(q.held), tostring(q.flooded), tostring(q.listed), q.sigma and fmt("%.2f", q.sigma) or "-", tostring(q.volume), q.demand and fmt("%.1f", q.demand) or "-"))
    end
    say(fmt("  AGB value %s", g(A.Market.FairPrice(id, now, "faction"))))
  end
  drain("item")
  say(fmt("\nlive_smoke: %d Lua error(s)", luaErrors))
  os.exit(luaErrors > 0 and 1 or 0)
end

-- ## market: under True Value now -------------------------------------------------------------------------------------------
-- Items whose floor is a quarter or more under True Value (20 samples or more): one unit bought at the floor and sold
-- again at True Value after the cut.
local market, marketAll = {}, {} -- marketAll: every such item (Doable now reads it); market: the top rows, shown below
do
  local cand = {}
  for id, w in pairs(AHNOW) do
    local t = TV[id]
    if t and t.samples >= 20 and w.floor <= t.tv * 0.75 and math.floor(t.tv * CUT) - w.floor >= 2000 then cand[#cand + 1] = id end
  end
  table.sort(cand, function(a, b) return (TV[a].tv * CUT - AHNOW[a].floor) > (TV[b].tv * CUT - AHNOW[b].floor) end)
  for i, id in ipairs(cand) do
    local tv, floor = TV[id].tv, AHNOW[id].floor
    marketAll[i] = { id = id, tv = tv, floor = floor, profit = math.floor(tv * CUT) - floor, sold = salesOf(id) }
    if i <= top then market[i] = marketAll[i] end
  end
  table.sort(market, function(a, b) return a.profit > b.profit end)
end

-- ## AGB's picks --------------------------------------------------------------------------------------------------------------
local picks, pst = A.SniperPicks.Compute({ limit = 60 })
drain("picks")
-- The calls this run makes, kept in the snapshot folder (calls.tsv) with when ahprice.com saw the floor: a later run on a newer
-- snapshot scores them ("Past calls" below). tool: pick (Sniper picks: buy at today's price, resell at AGB's safe price)
-- or doable (Doable now buys: at the floor, resold at True Value); agb: what AGB said of a doable buy (pick or skip).
local CALLS = {}
local function call(tool, id, buy, sell, agb, flags) CALLS[#CALLS + 1] = { tool, id, buy, sell, agb or "-", flags or "-" } end
for _, r in ipairs(picks) do call("pick", r.itemID, r.current, r.safe, "pick") end

-- ## AGB: Sniper picks --------------------------------------------------------------------------------------------------------
head("AGB Sniper picks (SniperPicks.Compute), next to True Value")
do
  local s = {}
  for k, v in pairs(pst) do if type(v) == "number" then s[#s + 1] = k .. "=" .. v end end
  table.sort(s)
  say("  dropped: " .. table.concat(s, " "))
  row({ col("item", -30), col("now", 9), col("AGBvalue", 9), col("profit", 9), col("TV", 9), col("now/TV", 7), col("val/TV", 7) })
  for i, r in ipairs(picks) do
    local tv = tvOf(r.itemID)
    if i <= top then row({ col(nm(r.itemID), -30), col(g(r.current), 9), col(g(r.value), 9), col(g(r.profit), 9), col(g(tv), 9), col(pct(r.current, tv), 7), col(pct(r.value, tv), 7) }) end
    if tv and r.current >= tv * 0.95 then finding("pick at or over True Value", fmt("%s: bought at %s, AGB value %s, True Value %s", nm(r.itemID), g(r.current), g(r.value), g(tv))) end
  end
end

-- ## AGB: the Sniper over real listings ---------------------------------------------------------------------------------------
local Sn = A.Sniper
local function sniper(title, list, quiet)
  local say, row, head, finding = say, row, head, finding
  if quiet then say, row, head, finding = function() end, function() end, function() end, function() end end -- the Plan's own scan
  head(title)
  if not AuctionHouseFrame or not AuctionHouseFrame:IsShown() then PG.ensureAH(); AuctionHouseFrame:Show(); PG.tick(0) end
  local ok, why = Sn.Start(list)
  if not ok then say("  Sniper.Start: " .. tostring(why)); return {} end
  for _ = 1, 5000 do
    local stepped, r = Sn.Step()
    if not stepped and r == "done" then break end
    for _ = 1, 3 do PG.tick(0.25) end
  end
  drain("sniper")
  local st = Sn.Status() or {}
  local bl = Sn.BuyList({ budget = math.huge })
  say(fmt("  searched %s (failed %s); buy list %d listings, %s hidden as low trust", tostring(st.scanned), tostring(st.failed), #bl.rows, tostring(bl.hidden)))
  local by, order = {}, {}
  for _, r in ipairs(bl.rows) do
    local b = by[r.itemID]
    if not b then b = { id = r.itemID, n = 0, units = 0, unit = r.unitPrice, value = r.value, profit = 0 }; by[r.itemID] = b; order[#order + 1] = b end
    b.n, b.units = b.n + 1, b.units + (r.qty or 1)
    b.profit = b.profit + (r.estProfit or 0)
    if r.unitPrice < b.unit then b.unit = r.unitPrice end
  end
  row({ col("item", -30), col("listings", 8), col("cheapest", 9), col("AGBvalue", 9), col("estProfit", 9), col("TV", 9), col("buy/TV", 7) })
  for i, b in ipairs(order) do
    local tv = tvOf(b.id)
    if i <= top then row({ col(nm(b.id), -30), col(b.n, 8), col(g(b.unit), 9), col(g(b.value), 9), col(g(b.profit), 9), col(g(tv), 9), col(pct(b.unit, tv), 7) }) end
    if tv and b.unit >= tv * 0.95 then finding("Sniper buy at or over True Value", fmt("%s: %s, AGB value %s, True Value %s", nm(b.id), g(b.unit), g(b.value), g(tv))) end
  end
  return by
end
sniper("AGB Sniper scan (Sniper.Start: your snipe list and the picks), one listing at the floor")

-- ## market deals and what AGB says about each ---------------------------------------------------------------------------------
local marketIDs = {}
for _, m in ipairs(market) do marketIDs[#marketIDs + 1] = m.id end
local hits = #marketIDs > 0 and sniper("AGB Sniper on the market's under-True-Value items (below)", marketIDs) or {}
head("Market: under True Value now (floor <= 75% of it, one unit resold at it after the cut)")
do
  local picked = {}
  for _, r in ipairs(picks) do picked[r.itemID] = true end
  row({ col("item", -30), col("floor", 9), col("TV", 9), col("profit", 9), col("sold/d", 6), col("AGB", -40) })
  for i, m in ipairs(market) do
    local h = hits[m.id]
    local agb = picked[m.id] and "pick" or h and fmt("Sniper hit, value %s", g(h.value)) or qualityText(m.id)
    if i <= top then row({ col(nm(m.id), -30), col(g(m.floor), 9), col(g(m.tv), 9), col(g(m.profit), 9), col(m.sold and fmt("%.1f", m.sold) or "?", 6), col(agb, -40) }) end
    -- a finding only where the item sells: AGB's own sales a day from the saves, at least one
    if not (picked[m.id] or h) and (m.sold or 0) >= 1 then finding("market deal AGB skips", fmt("%s: floor %s, True Value %s, %s profit a unit, %.1f sold a day; AGB: %s", nm(m.id), g(m.floor), g(m.tv), g(m.profit), m.sold, agb)) end
  end
end

-- ## crafts ---------------------------------------------------------------------------------------------------------------------
local RS = A.RecipeSources
local favor = RS.FavorRate(fdb)
local unlearned = { list = RS.Unlearned(fdb), offer = function(r) return RS.Offer(r, A.History and A.History.HomePrice, favor) end }
local items = A.Query.Items(fdb, "all", nil, now, {}, "net", false)
local markets = { db = fdb, now = now }
local craftRows, cst = A.Crafting.Rows(fdb, (A.Crafting.Chains(fdb)), items, function() return 0 end, function(id) return A.Market.NameOf(id) end,
  function(id, ah) return A.DEDeals.ItemMarket(id, ah, markets) end, 0, unlearned)
drain("crafts")
local function tvCraft(out, count, reagents) -- True Value profit of a craft: product after the cut less the materials
  local c = 0
  for _, m in ipairs(reagents) do local t = tvOf(m[1]); if not t then return nil end; c = c + t * m[2] end
  local o = tvOf(out)
  if not o then return nil end
  local sell = math.floor(o * (count or 1) * CUT)
  return sell - c, c, sell
end
local function recReagents(rec) return rec.r or {} end
local bySpell, byOut = {}, {}
for _, list in ipairs({ { cst.priced, "known" }, { cst.unlearned, "unlearned" } }) do
  for _, r in ipairs(list[1]) do
    local x = { r = r, kind = list[2] }
    bySpell[r.recipeID] = bySpell[r.recipeID] or x
    byOut[r.itemID] = byOut[r.itemID] or x
  end
end
local chains = (A.Crafting.Chains(fdb))
local unl = {} -- RS.Unlearned's entries by spell and by product
for _, x in ipairs(unlearned.list) do unl[x.id] = x; unl["o" .. x.recipe.o] = unl["o" .. x.recipe.o] or x end
local function agbCraft(spell, out)
  local x = bySpell[spell] or byOut[out]
  if x then
    local r = x.r
    if r.profit and r.profit >= 1 then return fmt("%s row, profit %s (sells %s, chance %.0f%%)", x.kind, g(r.profit), g(r.sell), (r.chance or 0) * 100), true end
    return fmt("%s, no row: cost %s, sells %s%s", x.kind, g(r.cost), g(r.sell), r.profit and "" or " (no trusted price)"), false
  end
  if fdb.recipes and fdb.recipes[spell] then return "known, not priced", false end
  local u = unl[spell] or (out and unl["o" .. out])
  if u then -- Crafting.Rows keeps an unlearned recipe only while its Breakdown makes money
    local B = A.Crafting.Breakdown(u.recipe, chains, A.Util.Cut("faction"), nil,
      { market = function(id) return A.DEDeals.ItemMarket(id, "faction", markets) end })
    if not B.profit then return "unlearned, no row: " .. tostring(B.reason), false end
    return fmt("unlearned, no row: cost %s, sells %s, chance %.0f%%, profit %s%s", g(B.cost), g(B.unitSell), (B.chance or 0) * 100,
      g(B.profit), B.noData and " (untrusted data)" or ""), false
  end
  if RS.StaticTrainer(spell) then return "trainer recipe (the Crafts list's unlearned rows are recipe items only)", false end
  for itemID, raw in pairs(RS.Data() and RS.Data().recipes or {}) do
    if out and raw[5] == out then return "recipe item " .. itemID .. ", a character knows it", false end
  end
  return "not in AGB's recipe data", false
end
local function craftTable(title, list)
  head(title)
  row({ col("craft", -30), col("AGBcost", 9), col("AGBsell", 9), col("AGBprof", 9), col("chance", 6), col("TVcost", 9), col("TVsell", 9), col("TVprof", 9) })
  for i, r in ipairs(list) do
    if i > top then break end
    local tp, tc, ts = tvCraft(r.itemID, r.recipe.q, recReagents(r.recipe))
    row({ col(tostring(r.itemName), -30), col(g(r.cost), 9), col(g(r.sell), 9), col(g(r.profit), 9), col(r.chance and fmt("%.0f%%", r.chance * 100) or "-", 6), col(g(tc), 9), col(g(ts), 9), col(g(tp), 9) })
  end
end
local byProfit = function(a, b) return (a.profit or -1e12) > (b.profit or -1e12) end
table.sort(craftRows, byProfit)
craftTable(fmt("AGB crafts, known recipes (%d rows; %d priced; %d without trusted data)", #craftRows, #cst.priced, cst.noData), craftRows)
table.sort(cst.unlearned, byProfit)
craftTable(fmt("AGB crafts, unlearned recipes (%d rows)", #cst.unlearned), cst.unlearned)
for _, list in ipairs({ craftRows, cst.unlearned }) do
  for _, r in ipairs(list) do
    local tp = tvCraft(r.itemID, r.recipe.q, recReagents(r.recipe))
    if tp and r.profit and r.profit >= 1 and tp < 0 then finding("craft AGB lists, True Value loses", fmt("%s: AGB %s, True Value %s", tostring(r.itemName), g(r.profit), g(tp))) end
  end
end
head("ahprice.com top crafts, and what AGB says")
for _, c in ipairs(APCRAFTS) do
  local text = agbCraft(c.spell, nil)
  row({ col(c.name, -28), col(c.prof, -14), col(c.skill, 4), col(g(c.profit), 9), col(text, -60) })
end

-- ## disenchant and vendor deals ------------------------------------------------------------------------------------------------------
local deRows, dst = A.DEDeals.Compute({ now = now, limit = 200 })
drain("disenchant")
head(fmt("AGB disenchant deals (DEDeals.Compute: %d rows; %s items without facts count as loading)", #deRows, tostring(dst and dst.loading)))
row({ col("item", -30), col("price", 9), col("AGB DE", 9), col("profit", 9), col("TV DE", 9), col("TVprofit", 9), col("source", -9) })
for i, r in ipairs(deRows) do
  local tvde, miss = 0, false
  for _, m in ipairs(r.mats or {}) do
    local t = tvOf(m.id)
    if t then tvde = tvde + (m.chance or 0) * (m.qty or 1) * math.floor(t * CUT) else miss = true end
  end
  tvde = not miss and math.floor(tvde) or nil
  if i <= top then row({ col(nm(r.itemID), -30), col(g(r.price), 9), col(g(r.de), 9), col(g(r.profit), 9), col(g(tvde), 9), col(g(tvde and tvde - r.price), 9), col(r.source, -9) }) end
  if tvde and tvde < r.price then finding("disenchant deal True Value loses", fmt("%s: %s, AGB DE %s, True Value DE %s", nm(r.itemID), g(r.price), g(r.de), g(tvde))) end
end
local vdRows, vst = A.VendorDeals.Compute({ now = now, limit = 200 })
drain("vendor")
head(fmt("AGB vendor deals (VendorDeals.Compute: %d rows; %s stale, %s items without facts count as loading)", #vdRows, tostring(vst and vst.stale), tostring(vst and vst.loading)))
row({ col("item", -30), col("kind", -5), col("price", 9), col("vendor", 9), col("profit", 9) })
for i, r in ipairs(vdRows) do
  if i <= top then row({ col(nm(r.itemID), -30), col(r.kind, -5), col(g(r.price), 9), col(g(r.vendor), 9), col(g(r.profit), 9) }) end
end

-- ## the other Goblinomics tools ---------------------------------------------------------------------------------------------
-- Each runs the real module on the saves with today's floors and shows its rows next to the snapshot's True Value and floor. A tool
-- with nothing in the snapshot to compare says so in one line. A section that raises counts as a Lua error.
local function section(name, fn)
  local ok, err = pcall(fn)
  drain(name)
  if not ok then
    luaErrors = luaErrors + 1
    say("LUA ERROR [" .. name .. "] " .. (tostring(err):gsub("[\r\n]+", " "):sub(1, 400)))
  end
end
local function tvSure(id) local t = TV[id]; return t and t.samples >= 20 and t.tv or nil end -- a True Value with 20 samples or more
local function floorOf(id) local w = AHNOW[id]; return w and w.floor end
local function off(a, b, limit) return a and b and b > 0 and math.abs(a / b - 1) >= limit end -- a is `limit` or more away from b
local function plain(s) return (tostring(s):gsub("|T[^|]*|t", ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
-- Items that sell in variants (per item level or random suffix): the client's gear class when it knows one (the mock has none), or an
-- item Auctionator priced as a variant ("gr:<id>:<suffix>" keys of the saves' price database). The snapshot has one floor per item id.
local gearSeen = {}
for k in pairs(db) do
  local id = type(k) == "string" and k:match("^gr:(%d+):")
  if id then gearSeen[tonumber(id)] = true end
end
local function isGearItem(id)
  local class = select(6, C_Item.GetItemInfoInstant(id))
  return class == 2 or class == 4 or gearSeen[id] == true
end
-- The under-True-Value items to buy as one product: the ones that sell in variants are left out (their floor says nothing of one variant).
local buyable = {}
for _, m in ipairs(marketAll) do if not isGearItem(m.id) then buyable[#buyable + 1] = m end end

-- Flips: AGB's medians at the faction AH and Blackwater. The snapshot is the faction AH only, so only that side is checked.
section("flips", function()
  local B = A.Blackwater
  local todayC, newest = A.Market.DayOf(now), nil
  for _, byDay in pairs(fdb.candlesBW or {}) do
    for k in pairs(byDay) do
      local d = tonumber(k)
      if d and (not newest or d > newest) then newest = d end
    end
  end
  if not newest then
    head("AGB Flips between AHs (Blackwater.Flips)")
    say("  no Blackwater prices in the saves: nothing to run")
    return
  end
  local age = todayC - newest
  local days = math.max(B.DAYS, age + B.DAYS)
  local R = B.Flips(fdb, now, { days = days })
  head(fmt("AGB Flips between AHs (Blackwater.Flips: %d rows of %d items), buy and sell are AGB's medians; the faction side is checked now", #R.rows, R.count or 0))
  say(fmt("  the snapshot has no Blackwater prices; the saves' newest Blackwater price is %d day(s) old, so the %d-day window is widened to %d", age, B.DAYS, days))
  say("  live profit: toBW = AGB's Blackwater after-cut price less today's floor; toHome = True Value after the cut less AGB's Blackwater buy")
  row({ col("item", -30), col("dir", -6), col("AGBbuy", 9), col("AGBsell", 9), col("afterCut", 9), col("AGBprof", 9), col("floor", 9), col("TV", 9), col("liveprof", 9), col("trust", -8) })
  for i, r in ipairs(R.rows) do
    local fl, tv = floorOf(r.itemID), tvSure(r.itemID)
    local live
    if r.dir == "toBW" then live = fl and (r.afterCut - fl) else live = tv and (math.floor(tv * CUT) - r.buy) end
    if i <= top then
      row({ col(nm(r.itemID), -30), col(r.dir, -6), col(g(r.buy), 9), col(g(r.sell), 9), col(g(r.afterCut), 9), col(g(r.profit), 9), col(g(fl), 9), col(g(tvOf(r.itemID)), 9),
        col(g(live), 9), col(tostring(r.trust and r.trust.level or r.confidence), -8) })
    end
    if r.profit > 0 and live and live <= 0 then
      finding("flip AGB lists, the faction side loses today", fmt("%s %s: AGB profit %s, with today's faction side %s (floor %s, True Value %s)",
        nm(r.itemID), r.dir, g(r.profit), g(live), g(fl), g(tvOf(r.itemID))))
    end
  end
end)

-- Crates and Writs (Favor)
section("favor", function()
  local rows = A.Favor.Crates(fdb, now, { nameOf = function(id) return A.Market.NameOf(id) end })
  local priced = {}
  for _, r in ipairs(rows) do if r.perFavor and r.best then priced[#priced + 1] = r end end
  head(fmt("AGB Crates (Favor.Crates: %d crates, %d with a priced fill): the cheapest bundle at today's prices, next to True Value", #rows, #priced))
  say("  Merchant's Favor has no AH price, so only what a fill costs is checked (the snapshot's floor is one listing; a big bundle buys deeper)")
  row({ col("crate", -30), col("bundle", -28), col("AGBfill", 9), col("TVfill", 9), col("favor", 6), col("AGB/favor", 9), col("TV/favor", 9), col("TVbest", -24) })
  for i, r in ipairs(priced) do
    local b = r.best
    local tvb = tvSure(b.itemID)
    local tvFill = tvb and math.floor(tvb * b.qty)
    local tvBest, tvBestCost -- the cheapest bundle at True Value
    for _, e in ipairs(r.bundles or {}) do
      local t = tvSure(e.itemID)
      if t and (not tvBestCost or t * e.qty < tvBestCost) then tvBest, tvBestCost = e, math.floor(t * e.qty) end
    end
    local tvPer = tvFill and r.favor and r.favor > 0 and (tvFill + (r.cratePrice or 0)) / r.favor
    if i <= top then
      row({ col(nm(r.crateID), -30), col(fmt("%d %s", b.qty, nm(b.itemID)), -28), col(g(b.cost), 9), col(g(tvFill), 9), col(r.favor, 6), col(g(r.perFavor and math.floor(r.perFavor)), 9),
        col(g(tvPer and math.floor(tvPer)), 9), col(tvBest and tvBest.itemID ~= b.itemID and nm(tvBest.itemID) or "same", -24) })
    end
    if tvFill and off(b.cost, tvFill, 0.25) then
      finding("crate fill off True Value", fmt("%s: %d %s costs %s, True Value %s", nm(r.crateID), b.qty, nm(b.itemID), g(b.cost), g(tvFill)))
    elseif tvFill and tvBest and tvBest.itemID ~= b.itemID and tvBestCost <= tvFill * 0.9 then
      finding("crate: another bundle is cheaper at True Value", fmt("%s: AGB picks %d %s (%s, True Value %s), True Value picks %d %s (%s)",
        nm(r.crateID), b.qty, nm(b.itemID), g(b.cost), g(tvFill), tvBest.qty, nm(tvBest.itemID), g(tvBestCost)))
    end
  end
  local writs = A.Favor.Writs(fdb, now)
  local wp = {}
  for _, w in ipairs(writs) do if w.perRep then wp[#wp + 1] = w end end
  head(fmt("AGB Writs (Favor.Writs: %d writs, %d priced): copper per reputation point, next to True Value", #writs, #wp))
  say("  reputation has no AH price: only the writ item's price is checked")
  row({ col("writ", -30), col("how", -6), col("AGBunit", 9), col("TVunit", 9), col("qty", 4), col("rep", 5), col("AGB c/rep", 9), col("TV c/rep", 9) })
  for i, w in ipairs(wp) do
    local tv = w.itemID and tvSure(w.itemID)
    local tvPer = tv and w.rep and w.rep > 0 and tv * (w.qty or 1) / w.rep
    if i <= top then
      row({ col(w.name, -30), col(w.how, -6), col(g(w.unit), 9), col(g(tv), 9), col(w.qty, 4), col(w.rep, 5), col(fmt("%.1f", w.perRep), 9), col(tvPer and fmt("%.1f", tvPer) or "-", 9) })
    end
    if tv and w.how == "buy" and off(w.unit, tv, 0.25) then
      finding("writ item off True Value", fmt("%s: AGB buys at %s, True Value %s", w.name, g(w.unit), g(tv)))
    elseif tv and w.how == "craft" and w.unit and tv < w.unit * 0.9 then
      finding("writ: AGB crafts, buying at True Value is cheaper", fmt("%s: AGB craft %s a unit, True Value %s", w.name, g(w.unit), g(tv)))
    end
  end
end)

-- Plan: what the Plan page would list for 2000g, after a fresh Sniper scan (the Plan's buys are that scan's hits)
section("plan", function()
  sniper(nil, nil, true)
  local ps = {}
  for k, v in pairs(fdb.settings or {}) do ps[k] = v end
  ps.planInvest, ps.planKindsOff, ps.planRisk, ps.planMinProfit = nil, nil, nil, nil -- the saves' own limits would cap the amount
  local R = A.Plan.Refresh(fdb, now, {
    char = A.Util.Char(), settings = ps, range = "30d", gold = 2000 * 10000,
    crafts = function() return cst.priced end,
    buys = function(h) return Sn.BuyList({ budget = math.huge, hours = h }).rows end,
    picks = function() return (A.SniperPicks.Shown()) end,
    searched = function() return Sn.Searched() end,
    de = function() return (A.DEDeals.Compute({ plan = true })) end,
    vendor = function() return (A.VendorDeals.Compute({})) end,
  })
  drain("plan")
  local acts = R and R.actions or {}
  local kinds = {}
  for _, a in ipairs(acts) do kinds[a.kind] = (kinds[a.kind] or 0) + 1 end
  local kt = {}
  for k, n in pairs(kinds) do kt[#kt + 1] = k .. " " .. n end
  table.sort(kt)
  head(fmt("AGB Plan (Plan.Refresh with 2000g to invest, synthetic listings: one at the floor): %d actions (%s); thin data %s, dropped %s", #acts, #kt > 0 and table.concat(kt, ", ") or "none", tostring(R and R.noData), tostring(R and R.dropped)))
  row({ col("kind", -7), col("item", -30), col("qty", 4), col("cost", 9), col("profit", 9), col("net", 9), col("chance", 6), col("conf", -6), col("against the market", -34) })
  for i, a in ipairs(acts) do
    local id, check = a.itemID, "-"
    local unit = a.qty and a.qty > 0 and a.cost and a.cost / a.qty
    local tv = id and tvSure(id)
    if a.kind == "buy" then
      check = fmt("unit %s, TV %s (%s)", g(unit and math.floor(unit)), g(tv), pct(unit, tv))
      if tv and unit and unit >= tv * 0.95 then
        finding("plan buy at or over True Value", fmt("%s: %s a unit, True Value %s, plan profit %s (AGB value over the market)", nm(id), g(unit and math.floor(unit)), g(tv), g(a.profit)))
      end
    elseif a.kind == "craft" or a.kind == "cooldown" then
      local x = a.target and bySpell[a.target.recipeID]
      if x then
        local tp = tvCraft(x.r.itemID, x.r.recipe.q, recReagents(x.r.recipe))
        check = tp and ("TV profit " .. g(tp) .. " a craft") or "no True Value for a material"
        if tp and tp <= 0 then finding("plan craft loses at True Value", fmt("%s: TV profit %s a craft, plan profit %s", nm(id), g(tp), g(a.profit))) end
      end
    end
    if i <= top then
      row({ col(a.kind, -7), col(a.itemName or (id and nm(id)) or "-", -30), col(a.qty, 4), col(g(a.cost and math.floor(a.cost)), 9), col(g(a.profit and math.floor(a.profit)), 9),
        col(g(a.net and math.floor(a.net)), 9), col(a.chance and fmt("%.0f%%", a.chance * 100) or "-", 6), col(tostring(a.confidence), -6), col(check, -34) })
    end
  end
end)

-- Bags: SellAdvisor on the saved bags of the logged-in character
section("bags", function()
  local SA = A.SellAdvisor
  SA.state.result = nil
  head("AGB Bags sell advice (SellAdvisor.Scan on the saved bags): net a unit after the AH cut and the deposit, next to True Value after the cut")
  if not SA.Scan() then say("  SellAdvisor.Scan did not run (nothing in the bags, or the module is off)"); return end
  for _ = 1, 2000 do
    if SA.state.result and not SA.state.running then break end
    PG.tick(0.25)
  end
  local R = SA.state.result
  if not R then say("  no result after the scan"); return end
  local items = R.items or {}
  say(fmt("  %d items", #items))
  row({ col("item", -30), col("n", 4), col("best", -7), col("AGBnet", 9), col("AHprice", 9), col("AHnet", 9), col("vendor", 9), col("floor", 9), col("TV", 9), col("TV-cut", 9) })
  for i, it in ipairs(items) do
    local v = it.verdict or {}
    local o = v.options or {}
    local ah, vend = o.ah, o.vendor
    local tv, fl = tvOf(it.itemID), floorOf(it.itemID)
    local tvNet = tvSure(it.itemID) and math.floor(tvSure(it.itemID) * CUT)
    if i <= top then
      row({ col(nm(it.itemID), -30), col(it.count, 4), col(tostring(v.best or "-"), -7), col(g(v.net and math.floor(v.net)), 9), col(g(ah and ah.price), 9), col(g(ah and ah.net and math.floor(ah.net)), 9),
        col(g(vend and vend.net), 9), col(g(fl), 9), col(g(tv), 9), col(g(tvNet), 9) })
    end
    if ah and ah.price and tvSure(it.itemID) and ah.price >= tvSure(it.itemID) * 1.25 then
      finding("bags: AH price over True Value", fmt("%s: AGB prices at %s, True Value %s, floor %s", nm(it.itemID), g(ah.price), g(tvSure(it.itemID)), g(fl)))
    end
    if v.best and v.best ~= "ah" and tvNet and v.net and tvNet >= v.net * 1.25 and tvNet - v.net >= 100 and (salesOf(it.itemID) or 0) >= 1 then
      finding("bags: AGB advises the " .. v.best .. ", the AH at True Value pays more", fmt("%s: %s a unit, the AH at True Value after the cut %s", nm(it.itemID), g(math.floor(v.net)), g(tvNet)))
    end
    if v.best == "ah" and tvNet and vend and vend.net and vend.net > tvNet then
      finding("bags: AH advised, the vendor pays more than True Value", fmt("%s: vendor %s, True Value after the cut %s", nm(it.itemID), g(vend.net), g(tvNet)))
    end
  end
end)

-- Level up: each saved profession from its skill to the next cap; characters are not named
section("levelup", function()
  local LU = A.LevelUp
  head("AGB Level up (LevelUp.ForChar, each saved profession to its next cap): materials and resale at AGB's prices and at True Value")
  say("  AGB counts the cost basis you paid for materials you hold; True Value prices every material fresh. Net = cost less resale: positive = the climb costs money")
  row({ col("profession", -16), col("range", 9), col("crafts", 6), col("AGBcost", 10), col("TVcost", 10), col("AGBresale", 10), col("TVresale", 10), col("AGBnet", 10), col("TVnet", 10) })
  local opts = LU.PageOpts(fdb)
  local n, shown = 0, 0
  for _, c in ipairs(LU.Roster(fdb)) do
    for _, p in ipairs(c.profs or {}) do
      local target
      for _, cap in ipairs(LU.CAPS) do if cap > p.cur then target = cap; break end end
      if target and p.cur < (p.max or target) then
        local res = LU.ForChar(fdb, target, p.key, now, p.en, false, c.char, opts)
        n = n + 1
        if res and res.steps and #res.steps > 0 then
          local tvCost, tvCredit, missing = 0, 0, false
          for _, st in ipairs(res.steps) do
            local mats = 0
            for _, e in ipairs(st.r or {}) do
              local t = tvSure(e[1])
              if t then mats = mats + t * e[2] else missing = true end
            end
            tvCost = tvCost + (st.crafts or 0) * math.floor(mats)
            local pc = st.perCraft
            local f = (pc and pc.market and pc.market > 0 and st.itemID and tvSure(st.itemID) and pc.cap ~= 0) and tvSure(st.itemID) / pc.market or 1
            tvCredit = tvCredit + (st.credit or 0) * f
          end
          local range = fmt("%d-%d", p.cur, target)
          local agbNet, tvNet = res.net, math.floor(tvCost - tvCredit)
          shown = shown + 1
          if shown <= top then
            row({ col(p.en or p.key, -16), col(range, 9), col(#res.steps, 6), col(g(res.gross), 10), col(missing and "-" or g(math.floor(tvCost)), 10), col(g(res.credit), 10),
              col(missing and "-" or g(math.floor(tvCredit)), 10), col(g(agbNet), 10), col(missing and "-" or g(tvNet), 10) })
          end
          if not missing and res.gross and res.gross > 0 then
            local gap = math.abs(tvNet - agbNet)
            if (tvNet > 0) ~= (agbNet > 0) and gap >= 10000 or gap >= res.gross * 0.25 and gap >= 10000 then
              finding("level up plan changes at True Value", fmt("%s %s: AGB cost %s, net %s; at True Value cost %s, net %s", p.en or p.key, range, g(res.gross), g(agbNet),
                g(math.floor(tvCost)), g(tvNet)))
            end
          end
        else
          if shown < top then say(fmt("  %-16s %d-%d: %s", p.en or p.key, p.cur, target, plain(res and LU.SummaryText(res) or "no plan"))) end
        end
      end
    end
  end
  if n == 0 then say("  no saved profession below its cap") end
end)

-- Services: what the saved enchants, conjures and portals cost in materials
section("services", function()
  local Sv = A.Services
  head("AGB Services (Services.PriceList): materials at AGB's prices and at True Value")
  say("  the charge adds your own average tip, from trades with players: the snapshot has nothing to compare it with, only the materials")
  local chains = (A.Crafting.Chains(fdb))
  local any = false
  row({ col("service", -40), col("AGBmats", 9), col("TVmats", 9), col("tip", 9), col("charge", 9) })
  for _, page in ipairs(Sv.Pages(fdb, nil, now) or {}) do
    if page ~= "overview" then
      for _, r in ipairs(Sv.PriceList(fdb, nil, chains, now, page) or {}) do
        any = true
        local reg = r.spellID and ((fdb.enchants and fdb.enchants[r.spellID] and fdb.enchants[r.spellID].r) or (RS.StaticTrainer(r.spellID) or {}).reagents)
        local tvMats, missing = 0, false
        for _, e in ipairs(reg or {}) do
          local t = tvSure(e[1])
          if t then tvMats = tvMats + t * e[2] else missing = true end
        end
        local known = reg and #reg > 0 and not missing
        row({ col(plain(r.name), -40), col(g(r.mats), 9), col(known and g(math.floor(tvMats)) or "-", 9), col(g(r.tip), 9), col(g(r.charge), 9) })
        if known and r.mats and off(r.mats, tvMats, 0.25) and math.abs(r.mats - tvMats) >= 100 then
          finding("service materials off True Value", fmt("%s: AGB %s, True Value %s", plain(r.name), g(r.mats), g(math.floor(tvMats))))
        end
      end
    end
  end
  if not any then say("  no service the saved characters can offer") end
end)

-- Mass buy: the order is the player's (quantity and a price cap); AGB's own call is the days-of-sales warning
section("massbuy", function()
  local MB = A.MassBuy
  head("AGB Mass buy (MassBuy.Start on the under-True-Value items, variant gear left out): 20 units, at most True Value after the cut")
  say("  the order (quantity, minimum, maximum) is yours, so AGB makes no price call; checked: the cheapest listing is in range, and the days-of-sales warning")
  row({ col("item", -30), col("floor", 9), col("max", 9), col("inRange", 7), col("next", -16), col("sold/d", 6), col("warn days", 9) })
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then PG.ensureAH(); AuctionHouseFrame:Show(); PG.tick(0) end
  for i, m in ipairs(buyable) do
    if i > math.min(top, 10) then break end
    MB.Clear()
    local max = math.floor(m.tv * CUT)
    local ok, why = MB.Start({ itemID = m.id, link = "item:" .. m.id, qty = 20, max = max })
    for _ = 1, 12 do PG.tick(0.25) end
    local st = ok and MB.Status() or {}
    local nx = st.next
    local warn = Sn.BuyWarning(m.id, 20)
    row({ col(nm(m.id), -30), col(g(m.floor), 9), col(g(max), 9), col(ok and tostring(st.inRange) or "-", 7), col(nx and fmt("%d at %s", nx.qty or 0, g(nx.unit)) or (ok and "none" or tostring(why)), -16),
      col(m.sold and fmt("%.1f", m.sold) or "-", 6), col(warn and tostring(warn) or "-", 9) })
    if not ok then
      finding("mass buy cannot start on an under-True-Value item", fmt("%s: floor %s, max %s: %s", nm(m.id), g(m.floor), g(max), tostring(why)))
    elseif m.floor <= max and (st.inRange or 0) == 0 then
      finding("mass buy finds nothing in range", fmt("%s: floor %s is under the max %s, Status inRange %s", nm(m.id), g(m.floor), g(max), tostring(st.inRange)))
    end
    MB.Clear()
  end
  if #buyable == 0 then say("  no under-True-Value item to order") end
  drain("massbuy")
end)

-- Undercut: the saved own auctions as if still up today (they expired since the save); one scan of the AH, nothing is cancelled
section("undercut", function()
  local US, PH = A.UndercutScan, A.PanelHints
  head("AGB Undercut (UndercutScan, PanelHints.Undercuts): your saved auctions as if still up today, against today's floor")
  say("  the snapshot has one floor per item id, not per item level or suffix: gear that sells in variants is left out. Advice is AGB's repost price")
  local chars, queue = {}, {}
  for char, snap in pairs(fdb.owned or {}) do
    if type(snap) == "table" and snap.t then
      local rows = PH.Undercuts(fdb, char, snap.t) or {}
      local keep = {}
      for _, r in ipairs(rows) do if r.itemID and r.ilvl and not isGearItem(r.itemID) then keep[#keep + 1] = r; queue[#queue + 1] = r end end
      if #keep > 0 then chars[#chars + 1] = { char = char, t = snap.t } end
    end
  end
  if #queue == 0 then say("  no saved auction of a commodity"); return end
  if not (AuctionHouseFrame and AuctionHouseFrame:IsShown()) then PG.ensureAH(); AuctionHouseFrame:Show(); PG.tick(0) end
  US.Clear()
  for _ = 1, 3000 do
    US.Press(queue)
    for _ = 1, 3 do PG.tick(0.25) end
    local st = US.Status()
    if st and st.done then break end
  end
  drain("undercut")
  row({ col("item", -30), col("qty", 4), col("own unit", 9), col("cheapest", 9), col("TV", 9), col("status", -9), col("advice", -30) })
  local shown, n = 0, 0
  for _, c in ipairs(chars) do
    for _, r in ipairs(PH.Undercuts(fdb, c.char, c.t) or {}) do
      if r.status and not isGearItem(r.itemID) then
        n = n + 1
        local tv = tvSure(r.itemID)
        local adv = r.advice
        local text = adv and fmt("%s; repost price %s (%s vs TV)", tostring(adv.action), g(adv.newUnit), pct(adv.newUnit, tv)) or "-"
        shown = shown + 1
        if shown <= top then
          row({ col(nm(r.itemID), -30), col(r.qty, 4), col(g(r.unit), 9), col(g(r.cheapest), 9), col(g(tv), 9), col(r.status, -9), col(text, -30) })
        end
        if adv and adv.newUnit and tv and adv.newUnit < tv * 0.75 then
          finding("undercut advice reposts far under True Value", fmt("%s: cheapest %s, repost %s, True Value %s", nm(r.itemID), g(r.cheapest), g(adv.newUnit), g(tv)))
        end
      end
    end
  end
  say(fmt("  %d saved auction rows checked", n))
end)

-- ## doable now -----------------------------------------------------------------------------------------------------------------
-- Actions whose edge stands on the market: the floor is far under a True Value with 20+ samples and AGB's own sales a day are
-- 1 or more, or a known craft makes money at True Values. Never one whose only edge is AGB's own value.
do
  local function risk(id)
    local q = A.DealMath.Quality(tostring(id), now, "faction")
    local s = {}
    if not q then s[#s + 1] = "unscanned"
    else
      if q.reason and q.reason ~= "volatile" then s[#s + 1] = "unscanned (" .. q.reason .. ")" end
      if q.held then s[#s + 1] = "held" end
      if q.flooded then s[#s + 1] = "flooded" end
      if (q.sigma or 0) >= 0.5 then s[#s + 1] = fmt("volatile, sigma %.2f", q.sigma) end
    end
    return s
  end
  local acts = {}
  for _, m in ipairs(buyable) do
    if (m.sold or 0) >= 1 then
      local flags = risk(m.id)
      acts[#acts + 1] = { net = m.profit, text = fmt("buy %s at %s, sell at %s, net %s a unit", nm(m.id), g(m.floor), g(m.tv), g(m.profit)),
        risk = fmt("one listing at the floor only, %d samples, %.1f sold a day%s", TV[m.id].samples, m.sold, #flags > 0 and ", " .. table.concat(flags, ", ") or "") }
      local picked, keys = false, {}
      for _, r in ipairs(picks) do if r.itemID == m.id then picked = true end end
      for _, f in ipairs(flags) do keys[#keys + 1] = f:match("^%a+") end
      call("doable", m.id, m.floor, m.tv, picked and "pick" or "skip", #keys > 0 and table.concat(keys, ",") or nil)
    end
  end
  local buys = #acts
  for _, r in ipairs(cst.priced) do
    local id = r.itemID
    local tp, tc, ts = tvCraft(id, r.recipe.q, recReagents(r.recipe))
    local sure = tp and tp > 0 and tvSure(id) and (salesOf(id) or 0) >= 1
    for _, m in ipairs(sure and recReagents(r.recipe) or {}) do if not tvSure(m[1]) then sure = false end end
    if sure then
      local flags = risk(id)
      acts[#acts + 1] = { net = tp, text = fmt("craft %s (materials %s at True Value), sell at %s, net %s a craft", nm(id), g(math.floor(tc)), g(ts), g(tp)),
        risk = fmt("materials at True Value, not today's floors, %d samples, %.1f sold a day%s", TV[id].samples, salesOf(id), #flags > 0 and ", " .. table.concat(flags, ", ") or "") }
    end
  end
  table.sort(acts, function(a, b) return a.net > b.net end)
  head(fmt("Doable now (%d: %d buys, %d crafts): market data only, synthetic listings (one unit at the floor), ranked by net after the 5%% cut", #acts, buys, #acts - buys))
  say("  listings are synthetic: one unit at the floor, not the real book. Sell price = True Value, an estimate; the first sale may land under it. Buys leave out gear that sells in variants")
  for i, a in ipairs(acts) do
    if i > top then break end
    say(fmt("  %2d. %s; risk: %s", i, a.text, a.risk))
  end
  if #acts == 0 then say("  nothing today clears the bar (20+ samples, 1+ sold a day, under 75% of True Value or a True Value craft profit)") end
end

-- ## past calls -----------------------------------------------------------------------------------------------------------------
-- The self-learning loop: every earlier run's calls (calls.tsv) scored on this snapshot's floors. A call made money when a
-- unit bought at its price resells, at today's floor but never above the price it planned on, for more after the cut.
-- A call's time is when ahprice.com saw the floor it was made at: the snapshot is per item, most floors hours older than
-- its scan time. Not scored: an item not on the AH now (sold out or expired), a floor ahprice.com has not seen again
-- since the call, and a floor still at the price paid (most likely the same listing, unbought). Then this run's calls
-- are added for the next one, except a call an earlier run already made at the same price (the same listing): it stays
-- once, with its first time.
do
  local function epoch(iso)
    local y, mo, d, h, mi, s = tostring(iso):match("^(%d+)-(%d+)-(%d+)T(%d+):(%d+):(%d+)")
    return y and os.time({ year = tonumber(y), month = tonumber(mo), day = tonumber(d), hour = tonumber(h), min = tonumber(mi), sec = tonumber(s) })
  end
  local stamp, path = tostring(META.scanned), LIVE .. "calls.tsv"
  local nowT, kept, seen, groups, order, misses, gone, unseen, same = epoch(stamp), {}, {}, {}, {}, {}, 0, 0, 0
  local function group(name)
    if not groups[name] then groups[name] = { n = 0, hit = 0, reached = 0, made = 0 }; order[#order + 1] = name end
    return groups[name]
  end
  for l in lines(path) do
    local st, tool, id, buy, sell, agb, flags = l:match("^(%S+)\t(%a+)\t(%d+)\t(%d+)\t(%d+)\t(%S+)\t(%S+)$")
    if st then
      kept[#kept + 1] = l
      seen[tool .. "|" .. id .. "|" .. buy] = true
      local t = epoch(st)
      id, buy, sell = tonumber(id), tonumber(buy), tonumber(sell)
      local w = AHNOW[id]
      local wT = w and epoch(w.seen)
      if t and nowT and t < nowT then
        if not w then gone = gone + 1
        elseif not (wT and wT > t) then unseen = unseen + 1
        elseif w.floor == buy then same = same + 1
        else
          local hours = (wT - t) / 3600
          local made = math.floor(math.min(w.floor, sell) * CUT) - buy
          local age = hours < 6 and "under 6 h" or hours < 24 and "6-24 h" or hours < 72 and "1-3 days" or "3 days+"
          for _, name in ipairs({ tool .. " (AGB: " .. agb .. ")", tool .. ", " .. age, flags ~= "-" and tool .. " flagged " .. flags or tool .. " no risk flag" }) do
            local s = group(name)
            s.n, s.made = s.n + 1, s.made + made
            if made > 0 then s.hit = s.hit + 1 end
            if w.floor >= sell then s.reached = s.reached + 1 end
          end
          if made <= 0 then misses[#misses + 1] = { made = made, text = fmt("%s %s: %s %s at %s, planned %s, floor now %s (%.0f h later)", st:sub(6, 16), tool, agb, nm(id), g(buy), g(sell), g(w.floor), hours) } end
        end
      end
    end
  end
  head(fmt("Past calls, scored on this snapshot (%s): %d not on the AH now, %d not seen again since the call, %d still at the price paid (not scored)",
    stamp, gone, unseen, same))
  if #order == 0 then say("  none yet: this run's calls are kept for the next snapshot (scripts/fetch-live.sh, then run again)") end
  table.sort(order)
  row({ col("calls", -40), col("scored", 6), col("made $", 7), col("reached", 7), col("made", 10) })
  for _, name in ipairs(order) do
    local s = groups[name]
    row({ col(name, -40), col(s.n, 6), col(fmt("%.0f%%", s.hit / s.n * 100), 7), col(fmt("%.0f%%", s.reached / s.n * 100), 7), col(g(s.made), 10) })
  end
  table.sort(misses, function(a, b) return a.made < b.made end)
  for i, m in ipairs(misses) do
    if i > top then break end
    say("  miss: " .. m.text)
  end
  local f = io.open(path, "w")
  if f then
    for _, l in ipairs(kept) do f:write(l, "\n") end
    local n = 0
    for _, c in ipairs(CALLS) do
      if not seen[c[1] .. "|" .. c[2] .. "|" .. c[3]] then
        n = n + 1
        f:write(AHNOW[c[2]] and AHNOW[c[2]].seen or stamp, "\t", table.concat({ c[1], c[2], c[3], c[4], c[5], c[6] }, "\t"), "\n")
      end
    end
    f:close()
    say(fmt("  %d call(s) of this run kept in %s for the next snapshot (%d made before at the same price: kept once, from then)", n, path, #CALLS - n))
  end
end

-- ## findings ----------------------------------------------------------------------------------------------------------------------
drain("end")
head(fmt("Findings (%d): where AGB and the market disagree", #findings))
local order, byKind = {}, {}
for _, f in ipairs(findings) do
  if not byKind[f[1]] then byKind[f[1]] = {}; order[#order + 1] = f[1] end
  table.insert(byKind[f[1]], f[2])
end
for _, k in ipairs(order) do
  say(fmt("  %s (%d):", k, #byKind[k]))
  for i, t in ipairs(byKind[k]) do if i <= top then say("    " .. t) end end
end
say(fmt("\nlive_smoke: %d Lua error(s)", luaErrors))
os.exit(luaErrors > 0 and 1 or 0)

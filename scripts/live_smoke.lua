-- Gold making on live data (FAL-672): your saves with a live auction house snapshot from ahprice.com. Each gold-making
-- tool's picks are shown next to what the snapshot shows by itself (the "market" tables: plain arithmetic on live
-- floors and ahprice.com's True Value), and Findings lists where the two disagree. See playground/README.md, "Live
-- data", and skills/fal-goldmaking/SKILL.md for the research loop this feeds.
--   scripts/fetch-live.sh                                # the snapshot, into playground/data/live (or $FAL_LIVE)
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
local named = savesDir ~= nil or os.getenv("FAL_SAVES") ~= nil
savesDir = (savesDir or os.getenv("FAL_SAVES") or "playground/data/real"):gsub("/*$", "") .. "/"
local LIVE = (os.getenv("FAL_LIVE") or "playground/data/live"):gsub("/*$", "") .. "/"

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
  for _, r in ipairs(rows) do if r.seen >= from then AHNOW[r.id] = { name = r.name, floor = r.floor } end end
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
local A, D = FAL, PG.data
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
local function salesOf(id) return A.DealMath.SalesPerDay(id, now, "faction") end -- FAL's own estimate, from the saves

if detail then
  for _, id in ipairs(detail) do
    local w, t = AHNOW[id], TV[id]
    head(fmt("%s (%d)", nm(id), id))
    say(fmt("  now: floor %s; True Value %s (%s samples, market avg %s); FAL's sales a day %s",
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
    say(fmt("  FAL value %s", g(A.Market.FairPrice(id, now, "faction"))))
  end
  drain("item")
  say(fmt("\nlive_smoke: %d Lua error(s)", luaErrors))
  os.exit(luaErrors > 0 and 1 or 0)
end

-- ## market: under True Value now -------------------------------------------------------------------------------------------
-- Items whose floor is a quarter or more under True Value (20 samples or more): one unit bought at the floor and sold
-- again at True Value after the cut.
local market = {}
do
  local cand = {}
  for id, w in pairs(AHNOW) do
    local t = TV[id]
    if t and t.samples >= 20 and w.floor <= t.tv * 0.75 and math.floor(t.tv * CUT) - w.floor >= 2000 then cand[#cand + 1] = id end
  end
  table.sort(cand, function(a, b) return (TV[a].tv * CUT - AHNOW[a].floor) > (TV[b].tv * CUT - AHNOW[b].floor) end)
  for i = 1, math.min(#cand, top) do
    local id = cand[i]
    local tv, floor = TV[id].tv, AHNOW[id].floor
    market[#market + 1] = { id = id, tv = tv, floor = floor, profit = math.floor(tv * CUT) - floor, sold = salesOf(id) }
  end
  table.sort(market, function(a, b) return a.profit > b.profit end)
end

-- ## FAL's picks --------------------------------------------------------------------------------------------------------------
local picks, pst = A.SniperPicks.Compute({ limit = 60 })
drain("picks")

-- ## FAL: Sniper picks --------------------------------------------------------------------------------------------------------
head("FAL Sniper picks (SniperPicks.Compute), next to True Value")
do
  local s = {}
  for k, v in pairs(pst) do if type(v) == "number" then s[#s + 1] = k .. "=" .. v end end
  table.sort(s)
  say("  dropped: " .. table.concat(s, " "))
  row({ col("item", -30), col("now", 9), col("FALvalue", 9), col("profit", 9), col("TV", 9), col("now/TV", 7), col("val/TV", 7) })
  for i, r in ipairs(picks) do
    local tv = tvOf(r.itemID)
    if i <= top then row({ col(nm(r.itemID), -30), col(g(r.current), 9), col(g(r.value), 9), col(g(r.profit), 9), col(g(tv), 9), col(pct(r.current, tv), 7), col(pct(r.value, tv), 7) }) end
    if tv and r.current >= tv * 0.95 then finding("pick at or over True Value", fmt("%s: bought at %s, FAL value %s, True Value %s", nm(r.itemID), g(r.current), g(r.value), g(tv))) end
  end
end

-- ## FAL: the Sniper over real listings ---------------------------------------------------------------------------------------
local Sn = A.Sniper
local function sniper(title, list)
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
  row({ col("item", -30), col("listings", 8), col("cheapest", 9), col("FALvalue", 9), col("estProfit", 9), col("TV", 9), col("buy/TV", 7) })
  for i, b in ipairs(order) do
    local tv = tvOf(b.id)
    if i <= top then row({ col(nm(b.id), -30), col(b.n, 8), col(g(b.unit), 9), col(g(b.value), 9), col(g(b.profit), 9), col(g(tv), 9), col(pct(b.unit, tv), 7) }) end
    if tv and b.unit >= tv * 0.95 then finding("Sniper buy at or over True Value", fmt("%s: %s, FAL value %s, True Value %s", nm(b.id), g(b.unit), g(b.value), g(tv))) end
  end
  return by
end
sniper("FAL Sniper scan (Sniper.Start: your snipe list and the picks), one listing at the floor")

-- ## market deals and what FAL says about each ---------------------------------------------------------------------------------
local marketIDs = {}
for _, m in ipairs(market) do marketIDs[#marketIDs + 1] = m.id end
local hits = #marketIDs > 0 and sniper("FAL Sniper on the market's under-True-Value items (below)", marketIDs) or {}
head("Market: under True Value now (floor <= 75% of it, one unit resold at it after the cut)")
do
  local picked = {}
  for _, r in ipairs(picks) do picked[r.itemID] = true end
  row({ col("item", -30), col("floor", 9), col("TV", 9), col("profit", 9), col("sold/d", 6), col("FAL", -40) })
  for i, m in ipairs(market) do
    local h = hits[m.id]
    local fal = picked[m.id] and "pick" or h and fmt("Sniper hit, value %s", g(h.value)) or qualityText(m.id)
    if i <= top then row({ col(nm(m.id), -30), col(g(m.floor), 9), col(g(m.tv), 9), col(g(m.profit), 9), col(m.sold and fmt("%.1f", m.sold) or "?", 6), col(fal, -40) }) end
    -- a finding only where the item sells: FAL's own sales a day from the saves, at least one
    if not (picked[m.id] or h) and (m.sold or 0) >= 1 then finding("market deal FAL skips", fmt("%s: floor %s, True Value %s, %s profit a unit, %.1f sold a day; FAL: %s", nm(m.id), g(m.floor), g(m.tv), g(m.profit), m.sold, fal)) end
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
local function falCraft(spell, out)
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
  return "not in FAL's recipe data", false
end
local function craftTable(title, list)
  head(title)
  row({ col("craft", -30), col("FALcost", 9), col("FALsell", 9), col("FALprof", 9), col("chance", 6), col("TVcost", 9), col("TVsell", 9), col("TVprof", 9) })
  for i, r in ipairs(list) do
    if i > top then break end
    local tp, tc, ts = tvCraft(r.itemID, r.recipe.q, recReagents(r.recipe))
    row({ col(tostring(r.itemName), -30), col(g(r.cost), 9), col(g(r.sell), 9), col(g(r.profit), 9), col(r.chance and fmt("%.0f%%", r.chance * 100) or "-", 6), col(g(tc), 9), col(g(ts), 9), col(g(tp), 9) })
  end
end
local byProfit = function(a, b) return (a.profit or -1e12) > (b.profit or -1e12) end
table.sort(craftRows, byProfit)
craftTable(fmt("FAL crafts, known recipes (%d rows; %d priced; %d without trusted data)", #craftRows, #cst.priced, cst.noData), craftRows)
table.sort(cst.unlearned, byProfit)
craftTable(fmt("FAL crafts, unlearned recipes (%d rows)", #cst.unlearned), cst.unlearned)
for _, list in ipairs({ craftRows, cst.unlearned }) do
  for _, r in ipairs(list) do
    local tp = tvCraft(r.itemID, r.recipe.q, recReagents(r.recipe))
    if tp and r.profit and r.profit >= 1 and tp < 0 then finding("craft FAL lists, True Value loses", fmt("%s: FAL %s, True Value %s", tostring(r.itemName), g(r.profit), g(tp))) end
  end
end
head("ahprice.com top crafts, and what FAL says")
for _, c in ipairs(APCRAFTS) do
  local text = falCraft(c.spell, nil)
  row({ col(c.name, -28), col(c.prof, -14), col(c.skill, 4), col(g(c.profit), 9), col(text, -60) })
end

-- ## disenchant and vendor deals ------------------------------------------------------------------------------------------------------
local deRows, dst = A.DEDeals.Compute({ now = now, limit = 200 })
drain("disenchant")
head(fmt("FAL disenchant deals (DEDeals.Compute: %d rows; %s items without facts count as loading)", #deRows, tostring(dst and dst.loading)))
row({ col("item", -30), col("price", 9), col("FAL DE", 9), col("profit", 9), col("TV DE", 9), col("TVprofit", 9), col("source", -9) })
for i, r in ipairs(deRows) do
  local tvde, miss = 0, false
  for _, m in ipairs(r.mats or {}) do
    local t = tvOf(m.id)
    if t then tvde = tvde + (m.chance or 0) * (m.qty or 1) * math.floor(t * CUT) else miss = true end
  end
  tvde = not miss and math.floor(tvde) or nil
  if i <= top then row({ col(nm(r.itemID), -30), col(g(r.price), 9), col(g(r.de), 9), col(g(r.profit), 9), col(g(tvde), 9), col(g(tvde and tvde - r.price), 9), col(r.source, -9) }) end
  if tvde and tvde < r.price then finding("disenchant deal True Value loses", fmt("%s: %s, FAL DE %s, True Value DE %s", nm(r.itemID), g(r.price), g(r.de), g(tvde))) end
end
local vdRows, vst = A.VendorDeals.Compute({ now = now, limit = 200 })
drain("vendor")
head(fmt("FAL vendor deals (VendorDeals.Compute: %d rows; %s stale, %s items without facts count as loading)", #vdRows, tostring(vst and vst.stale), tostring(vst and vst.loading)))
row({ col("item", -30), col("kind", -5), col("price", 9), col("vendor", 9), col("profit", 9) })
for i, r in ipairs(vdRows) do
  if i <= top then row({ col(nm(r.itemID), -30), col(r.kind, -5), col(g(r.price), 9), col(g(r.vendor), 9), col(g(r.profit), 9) }) end
end

-- ## findings ----------------------------------------------------------------------------------------------------------------------
drain("end")
head(fmt("Findings (%d): where FAL and the market disagree", #findings))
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

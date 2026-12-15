-- Tests for AHL-160: Sniper recommendations (Ledger/SniperPicks.lua), the stock cap in the buy list
-- (SellChance.BuyList room) and the Sniper scanning recommendations after the snipe list. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local P, SC = A.SniperPicks, A.SellChance

  -- ## Compute: filters and the counts of why items dropped out
  fresh()
  local db = A.DB.Get()
  -- key -> { current, age, value, days, volume }
  local data = {
    ["1"] = { 600, 0, 1000, 14, 20 },             -- picked: 60% of usual, profit 950 - 600 = 350
    ["2"] = { nil, 0, 1000, 14, 20 },             -- no current price
    ["3"] = { 600, 1, 1000, 14, 20 },             -- seen yesterday
    ["4"] = { 600, nil, 1000, 14, 20 },           -- age unknown: not today
    ["5"] = { 600, 0, 1000, 2, 20 },              -- 2 days of data: no usual price
    ["6"] = { 600, 0, 1000, 14, 4 },              -- 4 listed per day: under 5
    ["7"] = { 600, 0, 1000, 14, nil },            -- volume unknown
    ["8"] = { 800, 0, 1000, 14, 20 },             -- 80% of usual: not cheap at 70%
    ["9"] = { 690, 0, 1000, 14, 20 },             -- 69%: cheap, but 950 - 690 = 260 profit
    ["10"] = { 300, 0, 1000, 14, 20 },            -- held 20: at the cap
    ["11"] = { 650, 0, 1000, 14, 50 },            -- picked: profit 300, high volume
    ["12"] = { 600, 0, 1000, 14, 20, true },      -- as cheap as 1: but yesterday's low was already that low (held 2 days)
  }
  -- DealMath.Quality's fields the picks read: a steady price (sigma 0), so the safe price is the usual one
  local function qualityOf(key)
    local d = data[key]
    if not d then return { days = 0 } end
    return { price = d[3], days = d[4], volume = d[5], sigma = 0, safe = d[3], held = d[6] }
  end
  local held = { [10] = 20, [11] = 3 }
  local keys = { "1", "2", "3", "4", "5", "6", "7", "8", "9", "10", "11", "12", "g:12:200", "p:55", "n:Thing" }
  local function run(extra, fn)
    local o = { db = db, now = NOW, keys = keys, cut = 0.05, pct = 0.7, minVolume = 5, minProfit = 300, keepOf = function() return 20 end,
      qualityOf = qualityOf, currentOf = function(k) return data[k] and data[k][1] end,
      ageOf = function(id) local d = data[tostring(id)]; return d and d[2] end,
      heldOf = function(id) return held[id] end, roiOf = function() return nil end }
    for k, v in pairs(extra or {}) do o[k] = v end
    if fn then return fn(o) end
    local rows, st = P.Compute(o)
    local by = {}
    for i, r in ipairs(rows) do by[r.itemID] = r; r.rank = i end
    return rows, by, st
  end
  local rows, by, st = run()
  eq(#rows, 2, "picks: two items pass every check")
  eq(by[1] and by[1].profit, 350, "picks: profit = usual after the 5% cut - price now")
  eq(by[1] and by[1].pct, 0.6, "picks: share of the usual price")
  eq(by[11] and by[11].held, 3, "picks: units held carried on the row")
  eq(rows[1].itemID, 1, "picks: best profit first")
  eq(by[12], nil, "picks: a cheap price that held since yesterday is the new price, not a dip")
  eq(st.settled, 1, "picks: the held low has its own reason in the counts")
  eq(st.seen, 12, "picks: only plain item keys are looked at")
  eq(st.noPrice, 1, "picks: no current price counted")
  eq(st.stale, 2, "picks: yesterday and unknown age count as not seen today")
  eq(st.noHistory, 1, "picks: thin price history counted")
  eq(st.lowVolume, 2, "picks: low and unknown volume counted")
  eq(st.notCheap, 1, "picks: above the buy share counted")
  eq(st.lowProfit, 1, "picks: profit under the minimum counted")
  eq(st.held, 1, "picks: at the stock cap counted")
  eq(st.picked, 2, "picks: picked count")

  -- no keep (cap off, no target) lets a held item through, so does a target above the holdings; a lower buy share
  -- and minimum profit change what passes
  _, by = run({ keepOf = function() return nil end })
  eq(by[10] ~= nil, true, "picks: stock cap off lets a held item through")
  _, by = run({ keepOf = function(id) return id == 10 and 25 or 20 end })
  eq(by[10] ~= nil, true, "picks: a target above the holdings lets a held item through")
  _, by = run({ pct = 0.62 })
  eq(by[1] ~= nil and by[11] == nil, true, "picks: 65% of usual fails a 62% buy share")
  _, by = run({ minProfit = 351 })
  eq(by[1] == nil, true, "picks: profit 350 fails a 351 minimum")

  -- ## Shown (FAL-531): the deals the Deals list, the Plan, the chime and the Ledger card may show. Low-trust deals are
  -- left out unless Show low-trust is on (settings.sniperShowRisky) and counted; each shown row carries its trust.
  do
    local ctxKept, assessKept = A.Trust.Context, A.Trust.Assess
    A.Trust.Context = function(id, now, search, ah, key) return { id = id, key = key } end
    A.Trust.Assess = function(ctx, price)
      local low = ctx.id == 1
      return { score = low and 0 or 55, level = low and "low" or "medium", checks = {} }
    end
    db.settings.sniperShowRisky = nil
    local shown, st2, hidden = run(nil, P.Shown)
    eq(#shown, 1, "shown: the low-trust deal is left out by default")
    eq(shown[1] and shown[1].itemID, 11, "shown: the medium-trust deal stays")
    eq(hidden, 1, "shown: the hidden deals are counted")
    eq(shown[1] and shown[1].trust and shown[1].trust.level, "medium", "shown: a shown row carries its trust")
    eq(st2.picked, 2, "shown: the status still counts every deal found")
    db.settings.sniperShowRisky = true
    shown, st2, hidden = run(nil, P.Shown)
    eq(#shown, 2, "shown: Show low-trust brings the low-trust deal back")
    eq(hidden, 0, "shown: nothing is hidden with Show low-trust on")
    eq(shown[1] and shown[1].trust and shown[1].trust.level, "low", "shown: the low-trust row carries its trust too")
    db.settings.sniperShowRisky = nil
    A.Trust.Context, A.Trust.Assess = ctxKept, assessKept
  end

  -- flip history: two profitable flips boost the score; one flip or a losing ROI does not
  local roi = { [11] = { flips = 3, avgROI = 0.4 } }
  rows = run({ roiOf = function(id) return roi[id] end })
  eq(rows[1].itemID, 11, "picks: a profitable flip history ranks the item first")
  eq(rows[1].score, 300 * 1.4, "picks: score = profit x (1 + flip ROI)")
  eq(rows[1].flips, 3, "picks: flips on the row")
  roi[11] = { flips = 1, avgROI = 0.9 }
  rows = run({ roiOf = function(id) return roi[id] end })
  eq(rows[1].itemID, 1, "picks: a single flip does not boost")
  roi[11] = { flips = 5, avgROI = -0.2 }
  rows = run({ roiOf = function(id) return roi[id] end })
  eq(rows[1].itemID, 1, "picks: a losing flip history does not boost")
  roi[11] = { flips = 5, avgROI = 3 }
  rows = run({ roiOf = function(id) return roi[id] end })
  eq(rows[1].score, 600, "picks: the flip boost is capped at x2")

  rows = run({ limit = 1 })
  eq(#rows, 1, "picks: limit")
  -- Max price goes before the limit: a cheaper deal ranked below the limit takes the place of the dearer one
  local boost = function(id) return id == 11 and { flips = 3, avgROI = 0.4 } or nil end
  rows = run({ limit = 1, roiOf = boost })
  eq(rows[1].itemID, 11, "picks: without Max price the boosted 650 deal fills the limit")
  rows, _, st = run({ limit = 1, roiOf = boost, maxPrice = 620 })
  eq(#rows == 1 and rows[1].itemID, 1, "picks: Max price 620 drops the 650 deal before the limit, the 600 deal shows")
  eq(st.over, 1, "picks: rows over Max price counted")
  eq(st.picked, 1, "picks: picked counts the rows under Max price")

  -- ## Held: bags, bank and mail of every character plus open auctions; ignored characters left out
  fresh()
  db = A.DB.Get()
  db.inv = { ["Hero-Realm"] = { bags = { [50] = 2 }, bank = { [50] = 3 }, mail = { [50] = 1 }, t = {} },
    ["Alt-Realm"] = { bags = { [50] = 4 }, t = {} } }
  local pid = A.DB.NextId()
  db.postings[pid] = { id = pid, t = NOW - 3600, itemID = 50, itemName = "Fifty", qty = 5, remaining = 5, unit = 100,
    duration = 3, state = "open", char = "Hero-Realm", house = "R-A" }
  A.Data.Changed()
  eq(P.Held(50, db, NOW), 15, "held: bags + bank + mail on two characters + 5 on the AH")
  eq(P.Held(51, db, NOW), 0, "held: an item nobody holds")
  db.settings.ignoredChars = { ["Alt-Realm"] = true }
  A.Data.Changed()
  eq(P.Held(50, db, NOW), 11, "held: an ignored character is left out")

  -- ## Settings defaults and bounds
  eq(P.MinVolume({}), 5, "settings: min volume default")
  eq(P.MinProfit({}), 10000, "settings: min profit default 1g")
  eq(A.Targets.Cap(A.DB.Get()), 20, "settings: stock cap default")
  eq(P.ScanTop({ sniperScanTop = 0 }), 50, "settings: scan top below 1 falls back to the default")
  eq(P.MinProfit({ sniperMinProfit = 0 }), 0, "settings: Min profit 0 means any profit")
  eq(P.MaxPrice({}), nil, "settings: no Max price is no limit")
  eq(P.MaxPrice({ sniperMaxPrice = 0 }), nil, "settings: a Max price of 0 is no limit")
  eq(P.MaxPrice({ sniperMaxPrice = 500.7 }), 500, "settings: Max price is whole copper")
  eq(P.MaxPrice({ sniperMaxPrice = "5g" }), nil, "settings: a Max price that is not a number is no limit")

  -- ## Buy list: the stock cap (room) limits units across rows; DE and vendor hits are never capped
  local function hit(id, unit, qty, commodity, extra)
    local h = { itemID = id, unitPrice = unit, qty = qty, estProfitUnit = 100, commodity = commodity,
      buyout = not commodity and unit * qty or nil, auctionID = id * 100 + qty }
    for k, v in pairs(extra or {}) do h[k] = v end
    return h
  end
  local build = SC.Build(db, NOW)
  local function units(r) local out = {}; for _, x in ipairs(r.rows) do out[#out + 1] = x.units end; return table.concat(out, ",") end
  local room = { [60] = 5, [61] = 3, [62] = 0 }
  local r = SC.BuyList({ hit(60, 10, 4, true), hit(60, 11, 4, true) }, { build = build, now = NOW, room = function(id) return room[id] end })
  eq(units(r), "4,1", "room: commodity rows share 5 units of room")
  r = SC.BuyList({ hit(61, 10, 4, false) }, { build = build, now = NOW, room = function(id) return room[id] end })
  eq(units(r), "0", "room: a single auction of 4 does not fit 3 units of room")
  r = SC.BuyList({ hit(62, 10, 2, true) }, { build = build, now = NOW, room = function(id) return room[id] end })
  eq(units(r), "0", "room: no room left buys nothing")
  eq(r.rows[1].capped, true, "room: the capped row says so")
  eq(#A.Plan.FromBuys(r.rows, { stop = {}, cut = 0.05, hours = 48 }), 0, "room: Plan funds no capped buy")
  r = SC.BuyList({ hit(61, 10, 4, false) }, { build = build, now = NOW, room = function() return 3 end })
  eq(#A.Plan.FromBuys(r.rows, { stop = {}, cut = 0.05, hours = 48 }), 0, "room: Plan funds no single auction over the room")
  r = SC.BuyList({ hit(63, 10, 2, true) }, { build = build, now = NOW, room = function(id) return room[id] end })
  eq(units(r), "2", "room: nil room = no cap")

  -- ## Sniper: Scan works through the snipe list, then the recommendations; the buy list keeps to the stock cap
  local SN = A.Sniper
  local calls, results = {}, {}
  local savedAH, savedEnum, savedTime, savedScanIDs = C_AuctionHouse, Enum, GetTime, P.ScanIDs
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) calls[#calls + 1] = key.itemID end,
    IsThrottledMessageSystemReady = function() return true end,
    GetNumCommoditySearchResults = function(id) return #(results[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return results[id][i] end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  GetTime = function() return 1000 end
  local picked, skipped = {}, nil
  P.ScanIDs = function(skip) skipped = skip; local out = {}; for _, id in ipairs(picked) do if not skip[id] then out[#out + 1] = id end end; return out end
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); fresh(); A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  SN.SetValueProvider(function() return 1000 end); SN.SetAgeProvider(function() return 0 end)
  local ok, why = SN.Start()
  eq(ok, false, "scan: nothing on the list and nothing recommended"); eq(why, "nothing to scan", "scan: reason")
  picked = { 300, 400 }
  eq(SN.Start(), true, "scan: an empty snipe list scans the recommendations")
  local st = SN.Status()
  eq(st.watched, 0, "scan: no snipe-list items"); eq(st.recommended, 2, "scan: two recommendations")
  SN.Add(400); SN.Add(500)
  picked = { 400, 300, 600 }
  SN.Start()
  st = SN.Status()
  eq(skipped[400] and skipped[500], true, "scan: snipe-list items are not asked for again")
  eq(st.watched, 2, "scan: two snipe-list items first"); eq(st.recommended, 2, "scan: the recommendations not on the list")
  calls = {}
  SN.Start()
  for _ = 1, 4 do SN.Step(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", calls[#calls]) end
  eq(table.concat(calls, ","), "400,500,300,600", "scan: snipe list first, then recommendations in rank order")
  -- what a scan searched stays searched for the day at that AH, after the AH closes (FAL-382): Plan does not offer
  -- those Recommended picks again on the next visit
  local function searched() local s = SN.Searched(); local out = {}; for id in pairs(s) do out[#out + 1] = id end; table.sort(out); return table.concat(out, ",") end
  local s0 = SN.Searched()
  eq(s0[300] and s0[400] and s0[500] and s0[600], true, "searched: the scan's items")
  local all = searched()
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(searched(), all, "searched: kept after the AH closes")
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  local savedResale = SN.ResaleAH
  SN.ResaleAH = function() return "neutral" end
  eq(searched(), "", "searched: another AH's searches do not count")
  SN.ResaleAH = savedResale
  local savedT = time
  time = function() return savedT() + 86400 end
  eq(searched(), "", "searched: the next day starts empty")
  time = savedT
  eq(SN.Start({ 700 }), true, "scan: an explicit list (Disenchant, Vendor) gets no recommendations")
  eq(SN.Status().recommended, 0, "scan: explicit list has no recommendations")

  -- stock cap: 18 held + cap 20 leaves room for 2 units of a commodity listing of 5
  db = A.DB.Get()
  db.inv = { ["Hero-Realm"] = { bags = { [400] = 18 }, t = {} } }
  A.Data.Changed()
  results[400] = { { unitPrice = 500, quantity = 5, auctionID = 41 } }
  SN.Start({ 400 }); SN.Step(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 400)
  local buy = SN.BuyList({ budget = 1e9 })
  eq(buy.rows[1] and buy.rows[1].units, 2, "cap: buys only the 2 units the cap leaves")
  A.Targets.SetCap(db, 0)
  buy = SN.BuyList({ budget = 1e9 })
  eq(buy.rows[1] and buy.rows[1].units, 5, "cap off: buys the whole listing")
  A.Targets.SetCap(db, 10)
  buy = SN.BuyList({ budget = 1e9 })
  eq(buy.rows[1] and buy.rows[1].inBudget, false, "cap: holding more than the cap buys nothing")
  A.Targets.SetKeep(db, 400, 21)
  buy = SN.BuyList({ budget = 1e9 })
  eq(buy.rows[1] and buy.rows[1].units, 3, "target: an item's own keep overrides the cap (21 - 18 held)")
  A.Targets.SetKeep(db, 400, nil); A.Targets.SetCap(db, nil)

  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  SN.SetValueProvider(nil); SN.SetAgeProvider(nil)
  C_AuctionHouse, Enum, GetTime, P.ScanIDs = savedAH, savedEnum, savedTime, savedScanIDs
end

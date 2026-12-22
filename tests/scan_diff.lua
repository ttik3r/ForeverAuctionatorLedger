-- AHL-222: sell speed from Auctionator's scans (Recorder/ScanDiff) and its prior in SellChance.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SD, SC, U, H, SM = A.ScanDiff, A.SellChance, A.Util, A.History, A.StatsMore
  local HOUR = 3600
  local origTime, origAH, origAfter, origBatch, origClass = time, U.AH, SD.after, SD.BATCH, SM.ClassOf
  local clock, ah = NOW, "faction"
  time = function() return clock end
  U.AH = function() return ah end
  SD.after = function(fn) fn() end

  local db
  local function reset(items)
    fresh(); db = A.DB.Get()
    db.settings.watchGroups = { { id = "ungrouped", name = "Ungrouped", items = items or { "100", "200" } } }
    clock, ah = NOW, "faction"
    SD.state.running, SD.state.pending, SD.state.lastAt = false, nil, {}
  end
  -- an incremental scan's rows (browse results): { {itemID, units, lowest price}, ... }, padded with untracked rows
  -- to `size` (default 10), so the scans look whole to each other
  local function scan(rows, size)
    local data = {}
    for i, r in ipairs(rows) do
      data[i] = { itemKey = { itemID = r[1], itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 },
        totalQuantity = r[2], minPrice = r[3], containsOwnerItem = false }
    end
    for i = #data + 1, size or 10 do
      data[i] = { itemKey = { itemID = 5000 + i }, totalQuantity = 1, minPrice = 1, containsOwnerItem = false }
    end
    return { family = "incremental", data = data, n = #data }
  end
  local function ringOf(id, house) return ((db.scanDiff or {})[house or SD.House("faction")] or {})[id] end

  -- ## the signal between two scans
  local t0 = NOW
  eq(SD.Pair({ t0, 10, 50 }, { t0 + HOUR, 6, 55 }), 4, "floor cleared: fewer units, higher floor")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + HOUR, 0 }), 10, "sold out counts")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + HOUR, 7, 50 }), 3, "price held and a big drop counts")
  eq(SD.Pair({ t0, 100, 50 }, { t0 + HOUR, 95, 50 }), 0, "price held and a small drop does not")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + HOUR, 14, 40 }), 0, "repost (more units, lower price) does not")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + HOUR, 6, 40 }), 0, "a lower floor does not")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + HOUR, 6, 55, 4 }), 0, "own buys or cancels in the window do not")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + 60, 6, 55 }), nil, "scans too close are no pair")
  eq(SD.Pair({ t0, 10, 50 }, { t0 + 13 * HOUR, 6, 55 }), nil, "scans too far apart are no pair")
  eq(SD.Pair({ t0, 0 }, { t0 + HOUR, 6, 55 }), nil, "nothing listed before is no pair")

  -- ## the recorder: tracked items only, own buys and cancels kept apart
  reset()
  db.recipes = { [1] = { o = 900 } }
  local tr = SD.Tracked(db, NOW)
  eq(tr[100] and tr[200] and tr[900], true, "watchlist and recipe outputs are tracked")
  SD.Run(scan({ { 100, 10, 50 }, { 200, 5, 80 }, { 300, 7, 10 }, { 100, 2, 60 } }))
  eq(#ringOf(100), 1, "first scan stored")
  eq(ringOf(100)[1][2], 12, "gear variants of an id add up")
  eq(ringOf(100)[1][3], 50, "the lowest price of the id")
  eq(ringOf(300), nil, "untracked item not stored")
  eq(ringOf(900), nil, "tracked item never listed: nothing stored")
  db.purchases[#db.purchases + 1] = { t = clock + 1800, itemID = 200, qty = 2, price = 160 }
  db.failures[#db.failures + 1] = { t = clock + 1900, itemID = 200, qty = 1, kind = "cancelled" }
  db.failures[#db.failures + 1] = { t = clock + 2000, itemID = 200, qty = 1, kind = "expired" }
  db.purchases[#db.purchases + 1] = { t = clock - 1, itemID = 100, qty = 5, price = 1 } -- before the window
  clock = clock + HOUR
  SD.Run(scan({ { 100, 6, 55 }, { 200, 1, 85 } }))
  local r100, r200 = ringOf(100), ringOf(200)
  eq(r100[2][4], nil, "no own units for 100 in the window")
  eq(r200[2][4], 3, "own buys and cancels counted, expiries not")
  eq(SD.Pair(r100[1], r100[2]), 6, "cleared floor counts")
  eq(SD.Pair(r200[1], r200[2]), 1, "own buys and cancels excluded from the cleared units")
  clock = clock + HOUR
  SD.Run(scan({ { 100, 15, 40 }, { 200, 1, 85 } }))
  eq(SD.Pair(r100[2], r100[3]), 0, "repost does not count")
  clock = clock + 60
  SD.Run(scan({ { 100, 1, 99 } }))
  eq(#r100, 3, "a scan under 5 minutes after the last is not stored")
  clock = clock + HOUR
  SD.Run(scan({ { 200, 1, 85 } }))
  eq(r100[4][2], 0, "a tracked item missing from the scan gets 0 units")
  eq(SD.Pair(r100[3], r100[4]), 15, "and its units count as cleared")
  clock = clock + HOUR
  SD.Run(scan({ { 200, 1, 85 } }))
  eq(#r100, 4, "still missing: no second empty entry")

  -- ## a cut-short scan never fakes a sell-out
  reset()
  SD.Run(scan({ { 100, 10, 50 }, { 200, 5, 80 } }, 100))
  clock = clock + HOUR
  SD.Run(scan({ { 100, 10, 50 }, { 200, 5, 80 } }, 100))
  clock = clock + HOUR
  SD.Run(scan({ { 200, 4, 85 } }, 70))
  eq(#ringOf(100), 2, "a scan under 80% of the usual rows writes no 0 entry")
  eq(#ringOf(200), 3, "but keeps the items it saw")
  clock = clock + HOUR
  SD.Run(scan({ { 200, 4, 85 } }, 85))
  eq(ringOf(100)[3][2], 0, "a whole scan writes the 0 entry")
  clock = clock + HOUR
  SD.Run(scan({ { 100, 3, 50 } }, 100))
  db.scanRows = {}
  clock = clock + HOUR
  SD.Run(scan({}, 100))
  eq(#ringOf(100), 4, "no row history (new save): no 0 entry")
  ah = "blackwater"
  SD.Run(scan({}, 100))
  eq(SD.WholeScan(db, SD.House("blackwater"), "incremental", 100), true, "each house keeps its own sizes")
  eq(SD.WholeScan(db, SD.House("blackwater"), "full", 100), false, "and each scan kind")
  ah = "faction"

  -- ## AH keys kept apart
  ah = "blackwater"
  clock = clock + HOUR
  SD.Run(scan({ { 100, 99, 10 } }))
  eq(#r100, 4, "a Blackwater scan never reaches the faction ring")
  eq(SD.House("blackwater") ~= SD.House("faction"), true, "Blackwater and faction are separate houses")
  eq(#ringOf(100, SD.House("blackwater")), 1, "the Blackwater scan has its own ring")
  eq(SD.House("blackwater"):find("Blackwater", 1, true) ~= nil, true, "Blackwater house names it")
  ah = nil
  clock = clock + HOUR
  SD.Run(scan({ { 100, 50, 10 } }))
  eq(#ringOf(100, SD.House("blackwater")), 1, "no AH open: nothing stored")
  ah = "faction"
  A.Modules.Set("scanspeed", false)
  clock = clock + HOUR
  SD.Run(scan({ { 100, 50, 10 } }))
  eq(#r100, 4, "module off: nothing stored")
  A.Modules.Set("scanspeed", true)

  -- ## batches across frames; a reused table drops the pass; a scan during a pass waits
  reset()
  local queue = {}
  SD.after = function(fn) queue[#queue + 1] = fn end
  SD.BATCH = 1
  local function drain() while #queue > 0 do table.remove(queue, 1)() end end
  local s1 = scan({ { 100, 10, 50 }, { 200, 5, 80 }, { 300, 1, 1 } }, 3)
  SD.Run(s1)
  table.remove(queue, 1)() -- row 1
  eq(ringOf(100), nil, "nothing stored mid pass")
  s1.data[4] = { itemKey = { itemID = 100 }, totalQuantity = 1, minPrice = 1 } -- Auctionator reused the table
  drain()
  eq(ringOf(100), nil, "rows changed under the pass: dropped")
  eq(SD.state.running, false, "dropped pass ends")
  SD.Run(scan({ { 100, 10, 50 } }))
  clock = clock + HOUR
  SD.Run(scan({ { 100, 4, 60 } })) -- arrives during the first pass
  drain()
  eq(ringOf(100) and #ringOf(100), 2, "the waiting scan runs after the pass")
  SD.after, SD.BATCH = function(fn) fn() end, origBatch

  -- ## a scan more than 12 h after the last is stored but makes no pair
  reset()
  SD.Run(scan({ { 100, 10, 50 } }))
  clock = clock + 13 * HOUR
  SD.Run(scan({ { 100, 4, 60 } }))
  eq(#ringOf(100), 2, "stored after a long gap")
  eq(SD.Pair(ringOf(100)[1], ringOf(100)[2]), nil, "no pair across 12 h")
  eq(SD.Speed(ringOf(100)).pairs, 0, "so nothing counts as cleared")

  -- ## short scans in a row never become the norm
  reset()
  for _ = 1, 3 do SD.Run(scan({ { 100, 10, 50 } }, 100)); clock = clock + HOUR end
  for _ = 1, 4 do SD.Run(scan({}, 70)); clock = clock + HOUR end
  eq(#ringOf(100), 3, "four 70-row scans after 100-row ones write no 0 entry")
  eq(#db.scanRows[SD.House("faction")].incremental, 3, "only whole scans join the sizes")

  -- ## a house keeps the MAX_ITEMS rings written last; a full house stays stable
  reset({ "100", "200", "300", "400", "500" })
  local origMax = SD.MAX_ITEMS
  SD.MAX_ITEMS = 3
  SD.Run(scan({ { 100, 10, 50 }, { 200, 10, 50 }, { 300, 10, 50 } }))
  clock = clock + HOUR
  SD.Run(scan({ { 100, 9, 51 }, { 200, 9, 51 }, { 300, 9, 51 }, { 400, 9, 51 }, { 500, 9, 51 } }))
  local kept = 0
  for _ in pairs(db.scanDiff[SD.House("faction")]) do kept = kept + 1 end
  eq(kept, 3, "capped at MAX_ITEMS rings")
  eq(#ringOf(100) == 2 and ringOf(400) == nil and ringOf(500) == nil, true, "the longer rings win a tie")
  SD.MAX_ITEMS = origMax

  -- ## ring bounded
  reset()
  for i = 1, SD.RING + 10 do
    clock = NOW + i * HOUR
    SD.Run(scan({ { 100, 10 + i % 3, 50 } }))
  end
  eq(#ringOf(100), SD.RING, "ring keeps the last RING scans")
  eq(ringOf(100)[SD.RING][1], NOW + (SD.RING + 10) * HOUR, "the newest scan is last")
  SD.Prune(db, NOW + (SD.RING + 10) * HOUR + (SD.KEEP_DAYS + 1) * 86400)
  eq(ringOf(100), nil, "prune drops a ring with no scan in KEEP_DAYS")

  -- ## speed, class-relative rating
  reset()
  local classes = { [101] = 1, [102] = 1, [103] = 1, [104] = 1, [201] = 2, [202] = 2, [203] = 2, [204] = 2 }
  SM.ClassOf = function(id) return classes[id] end
  local function ring(share, n)
    local r, q = {}, 1000
    for i = 0, n do r[#r + 1] = { NOW - (n - i) * HOUR, q, 100 + i }; q = q * (1 - share) end
    return r
  end
  local house = SD.House("faction")
  db.scanDiff = { [house] = { [101] = ring(0.5, 6), [102] = ring(0.5, 6), [103] = ring(0.5, 6), [104] = ring(0.1, 6),
    [201] = ring(0.02, 6), [202] = ring(0.02, 6), [203] = ring(0.02, 6), [204] = ring(0.1, 6),
    [301] = ring(0.5, 2), [302] = { { NOW - 6 * HOUR, 10, 5 }, { NOW - 5 * HOUR, 10, 5 }, { NOW - 4 * HOUR, 10, 5 },
      { NOW - 3 * HOUR, 10, 5 }, { NOW - 2 * HOUR, 10, 5 } } } }
  SD.version = SD.version + 1
  local s104, s204 = SD.Get(104, { db = db, ah = "faction" }), SD.Get(204, { db = db, ah = "faction" })
  eq(math.abs(s104.turnover - s204.turnover) < 1e-9, true, "same raw turnover in both classes")
  eq(s104.rating, "Slow", "slow against a fast class")
  eq(s204.rating, "Fast", "fast against a slow class")
  eq(SD.Get(101, { db = db, ah = "faction" }).rating, "Steady", "at the class median: Steady")
  eq(SD.Get(301, { db = db, ah = "faction" }).rating, SD.NOT_ENOUGH, "two pairs: not enough scans")
  eq(SD.Get(301, { db = db, ah = "faction" }).prior, nil, "not enough scans: no prior")
  eq(SD.Get(302, { db = db, ah = "faction" }).rating, "Rare", "never cleared: Rare")
  eq(s104.confidence, "low", "six pairs: low confidence")
  eq(SD.Text(s104), "Slow (inferred, low confidence)", "rating text names inferred and its confidence")
  eq(SD.Text(s104, true), "Slow (inferred, low)", "short rating text")
  eq(SD.Get(104, { db = db, ah = "blackwater" }), nil, "no Blackwater scans for it")

  -- ## the prior in SellChance
  local prior = s104.prior
  eq(math.abs(prior - s104.shrunk * 24) < 1e-9, true, "prior is the shrunk turnover per unit-day")
  local c = SC.Chance(104, { db = db, now = NOW, ah = "faction" })
  local b = SC.Build(db, NOW, "faction")
  eq(c.scanOnly, true, "no postings: scan only")
  eq(c.confidence, "inferred", "scan only reads inferred")
  eq(SC.Badge(c.confidence, c.scanOnly), "inferred", "badge inferred")
  eq(SC.Badge("inferred"), nil, "the class prior alone has no badge")
  eq(c.speed, s104, "the chance carries the speed")
  eq(s104.listed, db.scanDiff[house][104][#db.scanDiff[house][104]][2], "the speed carries the units of the newest scan")
  eq(s104.lastT, db.scanDiff[house][104][#db.scanDiff[house][104]][1], "the speed carries the time of the newest scan")
  local DM = A.DealMath
  local function near(got, want, label) eq(math.abs((got or -1e9) - want) < 1e-9, true, label .. " (" .. tostring(got) .. " vs " .. tostring(want) .. ")") end
  near(c.chance, math.min(SC.SCAN_CAP, DM.Sold(s104.pairs / SD.HIGH_PAIRS * DM.MARKET_SHARE * prior * s104.listed, 1, 1,
    s104.listed)), "no postings: one unit at the front of the queue the market clears, shrunk by its pairs, capped")
  eq(c.chance ~= SC.FromCounts(0, 0, prior, 24, SC.PRIOR_SALES).chance, true, "not the one-sale prior any more")
  -- the chance of an item you never sold follows how fast the AH clears it, not a one-sale prior
  do
    -- a scan speed of item 7001: prior per unit-day, units listed, pairs, seconds since its newest scan
    local function speed(prior, listed, pairs, age)
      return { prior = prior, listed = listed, pairs = pairs or 20, lastT = NOW - (age or 0), rating = "Steady" }
    end
    local function chanceOf(sp, e, hours)
      local build = { byItem = { [7001] = e }, byName = {}, lambda0 = 4, speeds = { [7001] = sp } }
      return SC.Chance(7001, { build = build, now = NOW, hours = hours })
    end
    local busy = chanceOf(speed(0.6, 1401))
    eq(busy.chance, SC.SCAN_CAP, "a steady seller with 1401 listed reaches the cap")
    eq(SC.SCAN_CAP <= 0.9, true, "the scans alone never read over 90%: expiries look like sales")
    eq(busy.confidence, "inferred", "still inferred")
    eq(busy.scanOnly, true, "still scan only")
    eq(chanceOf(speed(0.05, 2)).chance < 0.1, true, "a thin market (prior 0.05, 2 listed) stays low")
    eq(chanceOf(speed(0.1, 1)).chance < 0.1, true, "a thin market (prior 0.1, 1 listed) stays low")
    eq(chanceOf(speed(0.1, 0)).chance > 0, true, "a sold-out ring still has a chance")
    local mid = chanceOf(speed(0.1, 20))
    eq(chanceOf(speed(0.1, 20), nil, 2).chance < mid.chance, true, "a shorter post sells less surely")
    -- confidence: fewer pairs read lower; a newest scan over SCAN_FRESH_DAYS old falls back to the one-sale prior
    eq(chanceOf(speed(0.1, 20, 5)).chance < mid.chance, true, "five pairs read lower than sixteen")
    local stale = chanceOf(speed(0.6, 1401, 20, (SC.SCAN_FRESH_DAYS + 1) * 86400))
    eq(stale.chance, SC.FromCounts(0, 0, 0.6, 24, SC.PRIOR_SALES).chance, "newest scan too old: the one-sale prior")
    -- the rate is the one the chance implies (Stats' "Rate", Capital's days to sell)
    near(1 - math.exp(-busy.lambda), busy.chance, "inferred: the rate the chance implies")
    near(1 - math.exp(-busy.lambdaLow), busy.chance, "inferred: its lower rate too")
    -- your own postings: under SMALL_SAMPLE sold, your chance and the scans' blend by your closed postings
    local one = { sold = 0, unitDays = 1, hours = 24, posts = 1, closed = 1, lastT = NOW - 3600 }
    local c1 = chanceOf(speed(0.6, 1401), one)
    local w1 = 1 / (1 + DM.OWN_K)
    near(c1.chance, w1 * c1.ownChance + (1 - w1) * SC.SCAN_CAP, "one closed post weighs 1 / (1 + OWN_K)")
    eq(c1.chance >= 0.6 and c1.chance < busy.chance, true, "one unsold post of a steady seller pulls it down a little (" .. c1.chance .. ")")
    near(1 - math.exp(-c1.lambda), c1.chance, "blend: the rate the chance implies")
    -- maxPrior still caps the scan prior in your own part
    eq(c1.ownChance, SC.FromSummary(one, 0.6, 24, NOW).chance, "your own part: the scan prior as lambda0, at most PRIOR_SALES")
    eq(c1.ownChance < SC.FromCounts(0, 1, 0.6, 24).chance, true, "maxPrior still caps the scan prior")
    local many = { sold = 0, unitDays = 30, hours = 720, posts = 30, closed = 30, lastT = NOW - 3600 }
    eq(chanceOf(speed(0.6, 1401), many).chance < 0.3, true, "thirty unsold posts pull it well down")
    local lots = { sold = 12, unitDays = 40, hours = 960, posts = 15, closed = 15, lastT = NOW - 3600 }
    local cl = chanceOf(speed(0.6, 1401), lots)
    eq(cl.chance, SC.FromSummary(lots, 0.6, 24, NOW).chance, "SMALL_SAMPLE sold or more: your own data alone")
    eq(cl.ownChance, nil, "no blend then")
    local oldScan = chanceOf(speed(0.6, 1401, 20, (SC.SCAN_FRESH_DAYS + 1) * 86400), one)
    eq(oldScan.chance, SC.FromSummary(one, 0.6, 24, NOW).chance, "newest scan too old: your own data alone")
  end
  -- the house resolves once per SellChance build, and not at all with nothing stored
  do
    local houses, origHouse = 0, SD.House
    SD.House = function(a) houses = houses + 1; return origHouse(a) end
    A.Data.Changed()
    for k = 1, 50 do SC.Chance(100 + k, { db = db, now = NOW, ah = "faction" }) end
    eq(houses, 1, "one house lookup for 50 chances")
    local saved = db.scanDiff
    db.scanDiff, houses = {}, 0
    eq(SD.Speeds(db, "faction"), nil, "nothing stored: no speeds")
    eq(houses, 0, "nothing stored: no house lookup")
    db.scanDiff = saved
    SD.House = origHouse
  end
  -- the tooltip shows the inferred chance and the speed with its confidence
  do
    local T = A.Tooltip
    local savedShift = IsShiftKeyDown
    IsShiftKeyDown = function() return false end
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 100, qty = 1, gross = 100, cut = 5, itemID = 104, itemName = "Leaf", char = "A-R" }
    A.Data.Changed(); A.ItemStats.Invalidate()
    T.Config().lines.sold, T.Config().lines.rateSpeed, T.Config().lines.rate = "always", "always", "always"
    local texts = {}
    T.Process({ GetItem = function() return "Leaf", "|cffffffff|Hitem:104::::::::70:::::|h[Leaf]|h|r" end, Show = function() end,
      AddLine = function(_, l) texts[#texts + 1] = l end, AddDoubleLine = function(_, l, r) texts[#texts + 1] = l .. "|" .. r end }, nil)
    local plain = table.concat(texts, "\n"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
    eq(plain:find("(inferred)", 1, true) ~= nil, true, "tooltip: the chance is badged inferred")
    eq(plain:find("Speed|Slow (inferred, low confidence)", 1, true) ~= nil, true, "tooltip: speed and its confidence")
    IsShiftKeyDown = savedShift
  end
  -- the Stats rows and the Post near hint badge a scan-only chance too
  do
    local qrow
    for _, r in ipairs(A.Query.Items(db, "all", nil, NOW)) do if r.itemID == 104 then qrow = r end end
    eq(qrow and qrow.confidence, "inferred", "Stats row: badged inferred")
    near(1 - math.exp(-qrow.exposure.lambda), qrow.sellChance, "Stats row: its Rate is the one its Sell chance implies")
    A.ItemStats.Invalidate()
    local hint = A.ItemStats.Hint(db, { itemID = 104, name = "Leaf" }, NOW)
    eq(hint and hint.badge, "inferred", "Post near hint: badged inferred")
  end
  eq(SC.Chance(104, { db = db, now = NOW, ah = "blackwater" }).speed, nil, "Blackwater chance: no faction scans")
  local plain = SC.Chance(999, { db = db, now = NOW, ah = "faction" })
  eq(plain.scanOnly, nil, "no scans: no scan flag")
  eq(plain.chance, SC.FromCounts(0, 0, b.lambda0, 24, SC.PRIOR_SALES).chance, "no scans: lambda0")
  local char = U.Char()
  local pid = A.DB.NextId()
  db.postings[pid] = { id = pid, t = NOW - 2 * 86400, itemID = 104, itemName = "Leaf", qty = 1, remaining = 1, unit = 100,
    deposit = 1, duration = 3, state = "expired", endT = NOW - 86400, char = char, house = "R-A" }
  A.Data.Changed()
  local cp = SC.Chance(104, { db = db, now = NOW, ah = "faction" })
  eq(cp.scanOnly, nil, "with postings: not scan only")
  local own = SC.FromSummary(SC.Build(db, NOW, "faction").byItem[104], prior, 24, NOW).chance
  eq(cp.ownChance, own, "with postings the scan prior still replaces lambda0 in your own part")
  local wp = 1 / (1 + DM.OWN_K)
  near(cp.chance, wp * own + (1 - wp) * c.chance, "one closed posting: blended with the scans' chance")
  A.Modules.Set("scanspeed", false)
  eq(SC.Chance(104, { db = db, now = NOW, ah = "faction" }).speed, nil, "module off: no scan speed")
  A.Modules.Set("scanspeed", true)

  -- ## a ring idle over FRESH_DAYS is ignored; a class that never clears doesn't make one clearing Fast
  do
    local old = ring(0.5, 6)
    for _, e in ipairs(old) do e[1] = e[1] - (SD.FRESH_DAYS + 1) * 86400 end
    db.scanDiff[house][105] = old
    classes[401], classes[402], classes[403], classes[404] = 3, 3, 3, 3
    db.scanDiff[house][401], db.scanDiff[house][402], db.scanDiff[house][403] = ring(0, 6), ring(0, 6), ring(0, 6)
    local once = ring(0, 6)
    once[#once][2] = 999
    db.scanDiff[house][404] = once
    SD.version = SD.version + 1
    eq(SD.Get(105, { db = db, ah = "faction" }), nil, "idle ring: no speed")
    eq(SD.Get(401, { db = db, ah = "faction" }).rating, "Rare", "never cleared: Rare")
    eq(SD.Get(404, { db = db, ah = "faction" }).rating, "Slow", "one small clearing in a class that never clears: Slow")
  end

  -- ## the Integration wrapper: rows of both scan kinds, guarded
  local inc = scan({ { 55, 4, 25 } }, 1)
  local id, q, p = H.ScanRow(inc, 1)
  eq(id, 55, "browse row id"); eq(q, 4, "browse row units"); eq(p, 25, "browse row price")
  id, q, p = H.ScanRow({ family = "full", data = { { replicateInfo = { [3] = 4, [10] = 400, [17] = 56 } } } }, 1)
  eq(id, 56, "replicate row id"); eq(q, 4, "replicate row units"); eq(p, 100, "replicate row unit price")
  eq(H.ScanRow({ family = "incremental", data = { { nope = true } } }, 1), nil, "odd row: nil")
  local poison = setmetatable({}, { __index = function() error("boom") end })
  eq(H.ScanRow({ family = "incremental", data = poison }, 1), nil, "poisoned rows: nil")
  eq(H.ScanRows({ data = poison }) >= -1, true, "poisoned count does not raise")
  local savedSecret = issecretvalue
  issecretvalue = function(v) return v == 4 end
  eq(H.ScanRow(inc, 1), nil, "secret values are skipped")
  issecretvalue = savedSecret
  local savedA = Auctionator
  local got, seen
  Auctionator = { FullScan = { Events = { ScanComplete = "FS" } }, IncrementalScan = { Events = { ScanComplete = "IS" } },
    EventBus = { Register = function(_, l, ev) got = { l = l, ev = ev } end } }
  eq(H.RegisterForScanComplete(function(s) seen = s end), true, "registered")
  got.l:ReceiveEvent("IS", inc.data)
  eq(seen and seen.family, "incremental", "incremental rows passed through"); eq(seen and seen.n, 1, "row count")
  got.l:ReceiveEvent("FS", {})
  eq(seen and seen.family, "full", "full scan rows passed through")
  H.RegisterForScanComplete(function() error("listener bug") end)
  eq(pcall(got.l.ReceiveEvent, got.l, "IS", inc.data), true, "a listener error never reaches Auctionator")
  Auctionator = savedA

  -- ## FAL-73: a full scan's listings (replicate rows): listing count and time-left bands, expiry left out
  do
    -- entry { t, units, lowest, own, listings, short, medium, long, very long }: units in a band that could run
    -- out within the gap may have expired, so they are not counted as cleared
    local a = { t0, 10, 50, nil, 4, 4, 0, 0, 6 }
    eq(SD.Pair(a, { t0 + HOUR, 2, 55 }), 4, "short-band units gone may have expired: left out")
    eq(SD.Pair(a, { t0 + HOUR, 6, 55 }), 0, "only the short band gone: nothing counts")
    local b = { t0, 10, 50, nil, 3, 0, 2, 3, 5 }
    eq(SD.Pair(b, { t0 + 3 * HOUR, 2, 55 }), 3, "after 3 h the medium and long bands may have run out too")
    eq(SD.Pair(b, { t0 + 20 * 60, 2, 55 }), 8, "after 20 min only the short band could run out")
    eq(SD.Pair({ t0, 10, 50, nil, 3, 0, 0, 0, 10 }, { t0 + HOUR, 14, 40 }), 0, "a repost still does not count")
    eq(SD.Pair({ t0, 10, 50, nil, 3 }, { t0 + HOUR, 6, 55 }), 4, "no bands: as before")

    -- the band of a row follows the client's enum
    local fullRow = { family = "full", data = { { replicateInfo = { [3] = 4, [10] = 400, [17] = 56 }, timeLeft = 2 } } }
    eq(H.ScanBand(fullRow, 1), 3, "replicate row: band 2 (Long) is the third band")
    local savedEnum = Enum
    Enum = { AuctionHouseTimeLeftBand = { Short = 1, Medium = 2, Long = 3, VeryLong = 4 } }
    eq(H.ScanBand(fullRow, 1), 2, "an enum from 1: band 2 is the second band")
    fullRow.data[1].timeLeft = 9
    eq(H.ScanBand(fullRow, 1), nil, "an unknown band: none")
    eq(H.ScanRow(fullRow, 1), 56, "and the row still reads")
    eq(H.ScanBand({ data = { { itemKey = { itemID = 56 }, totalQuantity = 1 } } }, 1), nil, "a browse row: no band")
    Enum = savedEnum

    -- Auctionator's full scan rows: { itemID, units, unit buyout, band (0..3, nil = none) }
    local function full(rows, size)
      local data = {}
      for i, r in ipairs(rows) do data[i] = { replicateInfo = { [3] = r[2], [10] = r[3] * r[2], [17] = r[1] }, timeLeft = r[4] } end
      for i = #data + 1, size or 10 do data[i] = { replicateInfo = { [3] = 1, [10] = 1, [17] = 5000 + i }, timeLeft = 3 } end
      return { family = "full", data = data, n = #data }
    end
    reset()
    SD.Run(full({ { 100, 3, 50, 0 }, { 100, 2, 60, 3 }, { 100, 5, 55, 3 }, { 200, 1, 80 } }))
    local e = ringOf(100)[1]
    eq(e[2], 10, "full scan: units summed over the listings")
    eq(e[3], 50, "full scan: the lowest unit buyout")
    eq(e[5], 3, "full scan: listings counted")
    eq(table.concat({ e[6] or "-", e[7] or "-", e[8] or "-", e[9] or "-" }, ","), "3,0,0,7", "full scan: units by time-left band")
    eq(ringOf(200)[1][5], 1, "one listing")
    eq(ringOf(200)[1][6], nil, "a listing with no band: no bands for the item")
    clock = clock + HOUR
    SD.Run(scan({ { 100, 4, 60 } }))
    eq(ringOf(100)[2][5], nil, "browse rows: no listing count")
    eq(SD.Pair(ringOf(100)[1], ringOf(100)[2]), 3, "the 3 short-band units that went are left out")

    -- another addon's full scan: the replicate list read on REPLICATE_ITEM_LIST_UPDATE (0-based, as the client)
    reset()
    local list, savedCAH, timeLefts = {}, C_AuctionHouse, 0
    C_AuctionHouse = {
      GetNumReplicateItems = function() return #list end,
      GetReplicateItemInfo = function(i)
        local r = list[i + 1]
        return "name", 1, r[2], 1, true, 1, "", 0, 0, r[3] * r[2], 0, false, nil, nil, nil, 0, r[1], true
      end,
      GetReplicateItemTimeLeft = function(i) timeLefts = timeLefts + 1; return list[i + 1][4] end,
    }
    for i, r in ipairs({ { 100, 4, 70, 1 }, { 100, 6, 65, 2 }, { 200, 2, 90, 3 } }) do list[i] = r end
    for i = 4, 10 do list[i] = { 6000 + i, 1, 1, 3 } end
    A.Events.Dispatch("REPLICATE_ITEM_LIST_UPDATE")
    eq(timeLefts, 3, "the time left is read for the tracked items' 3 listings only, not the 7 others")
    e = ringOf(100) and ringOf(100)[1]
    eq(e and e[2], 10, "replicate list: units")
    eq(e and e[3], 65, "replicate list: lowest unit buyout")
    eq(e and e[5], 2, "replicate list: listings")
    eq(e and table.concat({ e[6] or "-", e[7] or "-", e[8] or "-", e[9] or "-" }, ","), "0,4,6,0", "replicate list: bands")
    -- Auctionator's report of the same scan a minute later is not read again
    clock = clock + 60
    local origRow, reads = H.ScanRow, 0
    H.ScanRow = function(...) reads = reads + 1; return origRow(...) end
    SD.Run(full({ { 100, 9, 10, 3 } }))
    H.ScanRow = origRow
    eq(reads, 0, "the same scan a minute later is not read again")
    eq(#ringOf(100), 1, "nor stored")
    -- closing the AH ends a read of the list
    clock = clock + HOUR
    local queue = {}
    SD.after, SD.BATCH = function(fn) queue[#queue + 1] = fn end, 2
    A.Events.Dispatch("REPLICATE_ITEM_LIST_UPDATE")
    if queue[1] then table.remove(queue, 1)() end
    ah = nil
    while #queue > 0 do table.remove(queue, 1)() end
    eq(#ringOf(100), 1, "AH closed mid read: nothing stored")
    eq(SD.state.running, false, "AH closed mid read: the read ends")
    ah = "faction"
    SD.after, SD.BATCH = function(fn) fn() end, origBatch
    list = {}
    A.Events.Dispatch("REPLICATE_ITEM_LIST_UPDATE")
    eq(SD.state.running, false, "an empty list: no read")
    C_AuctionHouse = nil
    A.Events.Dispatch("REPLICATE_ITEM_LIST_UPDATE")
    eq(SD.state.running, false, "no replicate API: no read")
    C_AuctionHouse = savedCAH
  end

  -- ## listen only: no source file calls ReplicateItems
  local bad = {}
  local pipe = io.popen("find ForeverAuctionatorLedger/Source -name '*.lua'")
  for f in pipe:lines() do
    local fh = io.open(f, "rb")
    local src = fh:read("*a")
    fh:close()
    if src:find("%f[%w_]ReplicateItems%f[^%w_]") then bad[#bad + 1] = f end
  end
  pipe:close()
  eq(table.concat(bad, ", "), "", "ReplicateItems appears nowhere in Source/")

  time, U.AH, SD.after, SD.BATCH, SM.ClassOf = origTime, origAH, origAfter, origBatch, origClass
  fresh()
end

-- FAL-558: an item with no postings of yours and no usable scan chance reads "no data yet" on every surface that
-- prints a sell chance (SellChance.Chance carries noData; the prior stays in the number for the callers that compute
-- with it); the items your characters hold are tracked by the scans (ScanDiff.Tracked); a random-suffix version reads
-- its share of the item's scan ring.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SC, SD, IS, Q, T, SA, U, H, DM, CP = A.SellChance, A.ScanDiff, A.ItemStats, A.Query, A.Tooltip, A.SellAdvisor,
    A.Util, A.History, A.DealMath, A.Capital
  local DAY, HOUR = 86400, 3600
  local origTime, origAH, origAfter = time, U.AH, SD.after
  local clock = NOW
  time = function() return clock end
  U.AH = function() return "faction" end
  SD.after = function(fn) fn() end
  local function near(got, want, label) eq(math.abs((got or -1e9) - want) < 1e-9, true, label .. " (" .. tostring(got) .. " vs " .. tostring(want) .. ")") end

  local db, char
  local function reset()
    fresh(); db = A.DB.Get(); char = U.Char(); clock = NOW
    SD.state.running, SD.state.pending = false, nil
    IS.Invalidate()
  end
  local function post(id, name, t, extra)
    local p = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = 1, remaining = 1, unit = 1000, mkt = 1000,
      deposit = 60, duration = 3, state = "open", char = char, house = "R-A" }
    for k, v in pairs(extra or {}) do p[k] = v end
    db.postings[p.id] = p
    return p
  end
  local function sell(p, after)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = p.t + after, itemID = p.itemID, itemName = p.itemName, qty = 1,
      gross = p.unit, cut = 50, depositBack = p.deposit, postingId = p.id, char = char, house = "R-A" }
    p.state, p.remaining = "sold", 0
  end
  local function lineWith(lines, s)
    for _, l in ipairs(lines) do if l.text:find(s, 1, true) then return l.text .. " " .. (l.right or "") end end
  end
  -- hourly scan entries { t, units, lowest price } of the last n hours: `share` of the units clear each hour while the
  -- lowest price rises
  local function ring(units, share, n)
    local r = {}
    for i = 0, n do
      r[#r + 1] = { NOW - (n - i) * HOUR, math.floor(units + 0.5), 100 + (share > 0 and i or 0) }
      units = units * (1 - share)
    end
    return r
  end
  local function setRing(id, r)
    db.scanDiff = db.scanDiff or {}
    local house = SD.House("faction")
    db.scanDiff[house] = db.scanDiff[house] or {}
    db.scanDiff[house][id] = r
    SD.version = SD.version + 1
    A.Data.Changed(); IS.Invalidate()
  end

  -- ## the flag: no postings and no scan chance
  reset()
  local ID, NAME = 4242, "Bent Large Shield"
  local c = SC.Chance(ID, { db = db, now = NOW, name = NAME, ah = "faction" })
  eq(c.confidence, "inferred", "never posted: inferred"); eq(c.noData, true, "no postings and no scans: no data yet")
  eq(c.chance > 0 and c.chance < 1, true, "the prior stays in the number for the callers that compute with it")
  eq(SC.Chance(nil, { db = db, now = NOW }).noData, true, "no item at all: no data yet")
  eq(SC.Chance(ID, { db = db, now = NOW, ah = "faction", vk = "gr:4242:7" }).noData, true, "a version with no ring: no data yet")
  setRing(ID, ring(40, 0.05, 8))
  local scanned = SC.Chance(ID, { db = db, now = NOW, name = NAME, ah = "faction" })
  eq(scanned.scanOnly, true, "a ring with enough scans: the scans' chance"); eq(scanned.noData, nil, "so it has data")
  setRing(ID, ring(40, 0.05, 2))
  eq(SC.Chance(ID, { db = db, now = NOW, name = NAME, ah = "faction" }).noData, true, "a ring with too few scans: still no data")
  eq(SC.Chance(ID, { db = db, now = NOW, name = NAME, ah = "faction" }).speed ~= nil, true, "and the speed row has its entry")
  reset()
  sell(post(900, "Pin Herb", NOW - 3 * DAY), HOUR)
  A.Data.Changed()
  eq(SC.Chance(900, { db = db, now = NOW }).noData, nil, "your own postings: as before")
  eq(SC.Chance(900, { db = db, now = NOW }).confidence ~= "inferred", true, "and not inferred")

  -- ## every printed chance says "no data yet"; the numbers that compute keep the prior
  reset()
  local saveGI, saveValue = GetItemInfo, A.Market.ValueOf
  GetItemInfo = function() return NAME, nil, nil, nil, nil, nil, nil, nil, nil, nil, 100 end
  A.Market.ValueOf = function() return { value = 1000, source = "median", days = 14 } end
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 100, qty = 1, gross = 100, cut = 5, itemID = ID, itemName = NAME, char = char }
  A.Data.Changed(); IS.Invalidate()
  local prior = SC.Chance(ID, { db = db, now = NOW, name = NAME }).chance
  -- the tooltip's Sell chance row
  local cfg = T.Config({})
  cfg.lines.rate, cfg.lines.postHint = "always", "always"
  local S, Mk = T.Gather({ itemID = ID, name = NAME }, nil, cfg, NOW)
  eq(S.sellChance, nil, "the item's stats print no chance"); near(S.exposure.chance, prior, "but keep the prior in exposure")
  local lines = T.BuildLines(S, Mk, cfg, false, NOW)
  local row = lineWith(lines, "Sell chance")
  eq(row ~= nil and row:find("no data yet", 1, true) ~= nil, true, "tooltip: Sell chance reads no data yet: " .. tostring(row))
  eq(row ~= nil and not row:find("%d%%") and not row:find("estimate", 1, true) and not row:find("(24h)", 1, true), true,
    "tooltip: no percent, no estimate, no horizon: " .. tostring(row))
  eq(row ~= nil and row:find("|cff9d9d9dno data yet", 1, true) ~= nil, true, "tooltip: in grey")
  -- Stats by item
  local qr
  for _, r in ipairs(Q.Items(db, "all", nil, NOW, nil)) do if r.itemID == ID then qr = r end end
  eq(qr ~= nil and qr.sellChance, nil, "Stats by item: no chance to print"); eq(qr and qr.exposure.noData, true, "Stats by item: no data yet")
  near(qr.exposure.chance, prior, "Stats by item: the prior stays in exposure")
  -- the post hint prints no chance either
  local hint = IS.Hint(db, { itemID = ID, name = NAME }, NOW)
  eq(hint ~= nil and hint.chance, nil, "post hint: no chance"); eq(hint and hint.badge, nil, "post hint: no badge")
  -- the verdict computes with the prior
  local v = SA.Evaluate({ itemID = ID, name = NAME }, SA.Context(db, NOW))
  near(v.chance, prior, "verdict: the deposit loss reads the prior"); eq(v.noData, true, "verdict: flagged no data")
  near(v.options.ah.depositLoss, math.floor(v.deposit * (1 - prior) + 0.5), "verdict: the deposit loss uses the prior")
  GetItemInfo, A.Market.ValueOf = saveGI, saveValue
  -- Capital: break-even reads the prior, the panel says no data
  do
    local C1 = "Aldric-Realm"
    db.inv = { [C1] = { bags = { [ID] = 5 }, bank = {}, mail = {}, t = { bags = NOW } } }
    A.Data.Changed()
    local build = { lambda0 = 0.25, byItem = {} }
    local R = CP.Compute(db, nil, NOW, nil, { build = build, valueOf = function() return 1000 end, vendorOf = function() return 1000 end,
      nameOf = function() return NAME end, latestOf = function() return nil end })
    local r
    for _, x in ipairs(R.rows) do if x.itemID == ID then r = x end end
    eq(r ~= nil and r.noData, true, "Capital: flagged no data")
    near(r.chance, SC.Chance(ID, { build = build, now = NOW, hours = 24 }).chance, "Capital: the prior stays in the chance")
    eq(r.depositLoss, math.floor(r.deposit * (1 - r.chance) + 0.5), "Capital: the deposit loss uses the prior")
  end

  -- ## the Sniper's buy list: no data ranks after every listing with data, and is no expected profit
  reset()
  sell(post(900, "Pin Herb", NOW - 3 * DAY), HOUR)
  A.Data.Changed()
  local hits = {
    { itemID = ID, unitPrice = 500, qty = 1, buyout = 500, estProfitUnit = 900, auctionID = 1 },
    { itemID = 900, unitPrice = 500, qty = 1, buyout = 500, estProfitUnit = 100, auctionID = 2 },
  }
  local bl = SC.BuyList(hits, { db = db, now = NOW })
  eq(bl.rows[1].itemID, 900, "buy list: the listing with data first, though it profits less")
  eq(bl.rows[2].itemID, ID, "buy list: the no-data listing after it"); eq(bl.rows[2].noData, true, "buy list: flagged")
  eq(bl.rows[1].noData, nil, "buy list: the other is not")
  eq(bl.rows[2].inBudget and bl.rows[2].units, 1, "buy list: it can still be bought within the budget")
  eq(bl.rows[2].score > 0, true, "buy list: its score keeps the prior (the Plan reads it)")
  near(bl.expected, bl.rows[1].expected, "buy list: no-data units are no expected profit")
  eq(bl.picked, 2, "buy list: both picked")
  local only = SC.BuyList({ hits[1] }, { db = db, now = NOW })
  eq(only.rows[1].inBudget, true, "buy list: a no-data listing alone is still picked")
  near(only.expected, 0, "buy list: with nothing expected")

  -- ## sorting the Sniper's Sells column: no-data rows have no chance, they sort last either way
  do
    local rows = { { id = 1, chance = 0.5 }, { id = 2, chance = 0.95, noData = true }, { id = 3, chance = 0.2 }, { id = 4, chance = 0.7 } }
    local function sortValue(h) return not h.noData and h.chance or nil end
    local function ids(asc)
      Q.Sort(rows, "chance", asc, sortValue)
      local t = {}
      for _, r in ipairs(rows) do t[#t + 1] = r.id end
      return table.concat(t, ",")
    end
    eq(ids(false), "4,1,3,2", "Sells descending: the no-data row last, not first by its prior")
    eq(ids(true), "3,1,4,2", "Sells ascending: still last")
  end

  -- ## ScanDiff.Tracked: the items your characters hold (bags and bank)
  reset()
  db.settings.watchGroups = { { id = "ungrouped", name = "Ungrouped", items = { "100", "200" } } }
  db.recipes = { [1] = { o = 900 } }
  db.inv = {
    ["Aldric-Realm"] = { bags = { [700] = 3 }, bank = { [701] = 1 }, mail = { [702] = 1 }, t = {} },
    ["Bryn-Realm"] = { bags = { [700] = 1, [703] = 2 }, bank = {}, t = {} },
  }
  local tr = SD.Tracked(db, NOW)
  eq(tr[100] and tr[200] and tr[900], true, "watched items and recipe outputs stay tracked")
  eq(tr[700] and tr[701] and tr[703], true, "held items are tracked, bags and bank, every character")
  eq(tr[702], nil, "mail is not held stock yet")
  -- gear bound everywhere never reaches the AH: it takes no slot; a stack that is partly free still counts
  db.inv["Aldric-Realm"].bags[710], db.inv["Aldric-Realm"].bank[711] = 1, 4
  db.inv["Aldric-Realm"].bound = { bags = { [710] = 1 }, bank = { [711] = 1 } }
  db.inv["Bryn-Realm"].bags[710], db.inv["Bryn-Realm"].bound = 2, { bags = { [710] = 2 } }
  tr = SD.Tracked(db, NOW)
  eq(tr[710], nil, "an item bound in every place is not tracked")
  eq(tr[711], true, "an item with free units left is")
  db.inv["Aldric-Realm"].bags[710], db.inv["Aldric-Realm"].bank[711], db.inv["Aldric-Realm"].bound = nil, nil, nil
  db.inv["Bryn-Realm"].bags[710], db.inv["Bryn-Realm"].bound = nil, nil
  local origMax = SD.MAX_ITEMS
  SD.MAX_ITEMS = 4
  tr = SD.Tracked(db, NOW)
  local n = 0
  for _ in pairs(tr) do n = n + 1 end
  eq(n, 4, "the cap holds"); eq(tr[100] and tr[200] and tr[900], true, "watched and recipe outputs first")
  eq(tr[700], true, "the held item that fits comes next, the same every scan")
  SD.MAX_ITEMS = 3
  tr = SD.Tracked(db, NOW)
  eq(tr[700] or tr[701] or tr[703], nil, "a full cap leaves no room for held items")
  SD.MAX_ITEMS = origMax
  -- a held item gets a ring after the scans, then the scan-based chance
  local function scan(rows)
    local data = {}
    for i, r in ipairs(rows) do
      data[i] = { itemKey = { itemID = r[1], itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 }, totalQuantity = r[2],
        minPrice = r[3], containsOwnerItem = false }
    end
    for i = #data + 1, 10 do data[i] = { itemKey = { itemID = 5000 + i }, totalQuantity = 1, minPrice = 1, containsOwnerItem = false } end
    return { family = "incremental", data = data, n = #data }
  end
  eq(SC.Chance(700, { db = db, now = NOW, ah = "faction" }).noData, true, "held, before any scan: no data yet")
  for i = 0, 6 do
    clock = NOW + i * HOUR
    SD.Run(scan({ { 700, 100 - 8 * i, 50 + i } }))
  end
  local held = SC.Chance(700, { db = db, now = clock, ah = "faction" })
  eq(#db.scanDiff[SD.House("faction")][700], 7, "the held item has its ring")
  eq(held.scanOnly, true, "after the scans: the scan-based chance"); eq(held.noData, nil, "no longer no data")
  eq(db.scanDiff[SD.House("faction")][999], nil, "an item nobody holds has none")

  -- ## a random-suffix version reads its share of the item's scan ring
  reset()
  local GID, OWL, BEAR, THIRD = 7455, "gr:7455:4", "gr:7455:12", "gr:7455:99"
  local day, avail, known = 2540, { ["7455"] = 100, [OWL] = 75, [BEAR] = 25 }, { ["7455"] = true, [OWL] = true, [BEAR] = true }
  local saveLast, saveHas, saveAvail = H.LastDay, H.Has, H.AvailableOn
  H.LastDay = function(k) return known[tostring(k)] and day or nil end
  H.Has = function(k) return known[k] == true end
  H.AvailableOn = function(k, d) return d == day and avail[tostring(k)] or nil end
  setRing(GID, ring(100, 0.003, 10))
  local sp = SD.Get(GID, { db = db, ah = "faction", now = NOW })
  local L0 = sp and sp.listed
  eq(sp ~= nil and sp.prior ~= nil and L0 > 40, true, "the item's ring: its newest scan lists the units")
  local function chanceOf(vk) return SC.Chance(GID, { db = db, now = NOW, ah = "faction", vk = vk }) end
  local plain, owl, bear = chanceOf(nil), chanceOf(OWL), chanceOf(BEAR)
  near(plain.speed.listed, L0, "the item itself: the whole ring")
  eq(owl.scanOnly, true, "a version with no postings: the scans' chance, not an estimate"); eq(owl.noData, nil, "so it has data")
  near(owl.speed.listed, L0 * 0.75, "the Owl: its 75 of the 100 units listed"); near(bear.speed.listed, L0 * 0.25, "the Bear: 25 of 100")
  eq(sp.listed, L0, "the item's own speed entry is left alone")
  local function scanChance(listed)
    local w = math.min(1, sp.pairs / SD.HIGH_PAIRS)
    return math.min(SC.SCAN_CAP, DM.Sold(w * DM.MARKET_SHARE * sp.prior * math.max(listed, 1), 1, 1, listed))
  end
  near(owl.chance, scanChance(L0 * 0.75), "the Owl's chance: the ring scaled to its share"); near(bear.chance, scanChance(L0 * 0.25), "the Bear's")
  eq(owl.chance ~= bear.chance, true, "unequal listings: unequal chances")
  near(plain.chance, scanChance(L0), "the item itself reads the full ring")
  -- a version Auctionator has no history for: one share of the versions seen in your records
  sell(post(GID, "Shield of the Owl", NOW - 3 * DAY, { vk = OWL }), HOUR)
  sell(post(GID, "Shield of the Bear", NOW - 3 * DAY, { vk = BEAR }), HOUR)
  A.Data.Changed()
  local third = chanceOf(THIRD)
  near(third.speed.listed, L0 / 3, "no listing data: 1 of the 3 versions seen")
  eq(third.scanOnly, true, "and it still reads the scans' chance")
  -- no Auctionator at all: the same fallback
  H.LastDay, H.Has, H.AvailableOn = function() return nil end, function() return false end, function() return nil end
  A.Data.Changed()
  near(chanceOf(THIRD).speed.listed, L0 / 3, "no Auctionator history: the same")
  -- a version that is not on the AH today holds none of today's listings
  H.LastDay = function(k) return k == "7455" and day or nil end
  H.Has = function(k) return k == "7455" or k == OWL end
  H.AvailableOn = function(k, d) return d == day and k == "7455" and 100 or nil end
  A.Data.Changed()
  eq(chanceOf(OWL).speed.listed, 0, "a known version with no listing on the newest day: none of the units")
  H.LastDay, H.Has, H.AvailableOn = saveLast, saveHas, saveAvail

  time, U.AH, SD.after = origTime, origAH, origAfter
  fresh()
end

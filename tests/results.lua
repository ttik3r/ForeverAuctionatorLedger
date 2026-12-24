-- Tests for AHL-78: your results first (Ledger/Results.lua) and AH visit capture (Ledger/Capture.lua AHVisits).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local RS, V = A.Results, A.AHVisits
  local CHAR = "Hero-Realm"
  local DAY, HOUR = 86400, 3600
  local WEEK = { start = NOW - 7 * DAY, stop = NOW }
  local db, nextId

  local function reset()
    fresh()
    db = A.DB.Get()
    nextId = 0
  end
  local function id() nextId = nextId + 1; return 5000 + nextId end
  -- One posting of qty units; dur 1..3 (2 h, 8 h, 24 h), mkt = market price at post time (nil = unknown).
  local function post(itemID, opts)
    local p = { id = id(), t = opts.t or (NOW - 3 * DAY), char = CHAR, itemID = itemID, itemName = "Item " .. itemID,
      qty = opts.qty or 1, unit = opts.unit or 1000, mkt = opts.mkt, deposit = opts.deposit or 100,
      duration = opts.dur or 3, state = "done" }
    db.postings[p.id] = p
    return p
  end
  local function sell(p, t)
    table.insert(db.sales, { id = id(), t = t or (p.t + HOUR), char = CHAR, itemID = p.itemID, itemName = p.itemName,
      qty = p.qty, gross = p.unit * p.qty, cut = p.unit * p.qty * 0.05, depositBack = p.deposit, postingId = p.id })
  end
  local function expire(p)
    table.insert(db.failures, { id = id(), t = p.t + 2 * HOUR, char = CHAR, kind = "expired", itemID = p.itemID,
      itemName = p.itemName, qty = p.qty, depositLost = p.deposit, postingId = p.id })
  end
  local function cancel(p, fee)
    table.insert(db.failures, { id = id(), t = p.t + HOUR, char = CHAR, kind = "cancelled", itemID = p.itemID,
      itemName = p.itemName, qty = p.qty, depositLost = p.deposit, fee = fee, postingId = p.id })
  end
  local function sorted(list) table.sort(list, function(a, b) return a.t < b.t end) end
  local function compute(range, opts)
    sorted(db.sales); sorted(db.failures)
    A.Data.Changed()
    opts = opts or {}
    opts.valueOf = opts.valueOf or function() return nil end
    opts.vendorOf = opts.vendorOf or function() return nil end
    opts.classOf = opts.classOf or function() return nil end
    opts.nameOf = opts.nameOf or function(i) return "Item " .. i end
    return RS.Compute(db, range or WEEK, nil, NOW, nil, opts)
  end
  local function row(R, itemID)
    for _, r in ipairs(R.stop.rows) do if r.itemID == itemID then return r end end
  end

  -- ## Stop posting: ranked by gold lost --------------------------------------------------------
  reset()
  for _ = 1, 5 do expire(post(101, { deposit = 100 })) end          -- 500 lost
  for _ = 1, 6 do expire(post(102, { deposit = 150 })) end          -- 900 lost
  local p = post(103, { deposit = 50 }); cancel(p, 400)             -- 450 lost with the fee, no flag
  for _ = 1, 4 do sell(post(103, { deposit = 50 })) end
  for _ = 1, 6 do sell(post(104, { deposit = 100 })) end            -- sells fine: not listed
  local R = compute()
  eq(#R.stop.rows, 2, "flagged items only")
  eq(R.stop.rows[1].itemID, 102, "most gold lost first")
  eq(R.stop.rows[2].itemID, 101, "then the next")
  eq(R.stop.rows[1].lost, 900, "lost = deposits lost")
  eq(R.stop.rows[1].weekly, math.floor(900 / 30 * 7 + 0.5), "weekly = the 30-day loss scaled to a week")
  eq(R.stop.lost, 1400, "total lost")
  eq(R.stop.rows[1].action, "stop", "no better option: stop")
  eq(R.drains.expired, 1400, "drain: deposits lost on expiry")
  eq(R.drains.cancelled, 50, "drain: deposits lost on cancel")
  eq(R.drains.fees, 400, "drain: cancel fees")
  eq(R.drains.total, 1850, "drain total")
  local R2 = compute({ start = NOW - 14 * DAY, stop = NOW })
  eq(R2.stop.rows[1].weekly, R.stop.rows[1].weekly, "the stop list covers the last 30 days whatever the range")
  eq(R2.stop.rows[1].lost, 900, "and its loss")

  -- A high lost-deposit rate lists an item the stop flag misses; the cancel fee counts as lost.
  reset()
  for _ = 1, 3 do sell(post(110, { deposit = 100, unit = 5000 })) end
  for _ = 1, 3 do expire(post(110, { deposit = 100, unit = 5000 })) end
  local c = post(110, { deposit = 400, unit = 5000 }); cancel(c, 200) -- lost 300 + 400 = 700, back 300: rate 0.7
  R = compute()
  local r = row(R, 110)
  eq(r ~= nil and r.flag, nil, "no stop flag (sells half, profitable)")
  eq(r and r.lost, 900, "listed by lost-deposit rate; lost = deposits 700 + fee 200")
  reset()
  for _ = 1, 3 do sell(post(111, { deposit = 100, unit = 5000 })) end
  for _ = 1, 2 do expire(post(111, { deposit = 100, unit = 5000 })) end -- 200 lost of 500: 0.4
  eq(row(compute(), 111), nil, "lost-deposit rate under 50%: not listed")
  -- One expired stack is no verdict, however big: the stop list needs Rate.STOP_MIN_POSTS closed postings.
  reset()
  expire(post(112, { qty = 20, deposit = 500 }))
  eq(row(compute(), 112), nil, "one expired 20-stack: not listed")
  reset()
  for _ = 1, 3 do expire(post(113, { qty = 2, deposit = 500 })) end
  eq(row(compute(), 113) ~= nil, true, "three expired postings: listed")
  -- One 20-stack closed by four records (part sold, the rest expired in three records) is one posting.
  reset()
  local big = post(114, { qty = 20, deposit = 500 })
  table.insert(db.sales, { id = id(), t = big.t + HOUR, char = CHAR, itemID = 114, itemName = big.itemName, qty = 4,
    gross = 4000, cut = 200, depositBack = 0, postingId = big.id })
  for k = 1, 3 do
    table.insert(db.failures, { id = id(), t = big.t + 2 * HOUR + k, char = CHAR, kind = "expired", itemID = 114,
      itemName = big.itemName, qty = k == 1 and 6 or 5, depositLost = k == 1 and 500 or 0, postingId = big.id })
  end
  eq(row(compute(), 114), nil, "one posting closed by four records: not listed")
  eq(RS.StopOf(db, { itemID = 114, name = big.itemName }, NOW), nil, "and the tooltip agrees")

  -- ## Vendor tipping point -----------------------------------------------------------------------
  -- 5 expired, 0 sold: the AH net is 950 less the deposit loss, about 850. Nets stay fractional (AGB-603).
  local function vendorCase(vendor)
    reset()
    for _ = 1, 5 do expire(post(120, { deposit = 100 })) end
    local res = compute(WEEK, { valueOf = function() return 1000 end, vendorOf = function() return vendor end })
    return row(res, 120)
  end
  local ahNet = vendorCase(nil).verdict.options.ah.net
  eq(ahNet >= 850 and ahNet < 860, true, "AH net about 850: " .. tostring(ahNet))
  eq(vendorCase(math.ceil(ahNet)).action, "vendor", "vendor = expected AH net: vendor it")
  eq(vendorCase(math.ceil(ahNet)).label, "Vendor it", "vendor label")
  eq(vendorCase(math.ceil(ahNet) - 1).action, "stop", "vendor 1c under the AH net: not vendor")
  eq(vendorCase(nil).action, "stop", "no vendor price: not vendor")

  -- ## Post longer tipping point ------------------------------------------------------------------
  local function split(item, a, b, field)
    reset()
    local function mk(sold, failed, opts)
      for _ = 1, sold do sell(post(item, opts)) end
      for _ = 1, failed do expire(post(item, opts)) end
    end
    if field == "duration" then
      mk(a[1], a[2], { dur = 3 }); mk(b[1], b[2], { dur = 1 })
    else
      mk(a[1], a[2], { dur = 3, unit = 900, mkt = 1000 }); mk(b[1], b[2], { dur = 3, unit = 1100, mkt = 1000 })
    end
    -- Deposits lost so the item is listed: sales refund little.
    for _, s in ipairs(db.sales) do s.depositBack = 10 end
    return row(compute(), item)
  end
  local function action(rw) return rw and rw.action or "not listed" end
  eq(action(split(130, { 3, 3 }, { 0, 4 }, "duration")), "longer", "24 h sells 50%, short 0%: post longer")
  eq(action(split(130, { 3, 4 }, { 0, 4 }, "duration")), "stop", "24 h at 43%: not longer")
  eq(action(split(130, { 3, 3 }, { 1, 3 }, "duration")), "stop", "short at 25% (not under the stop line): not longer")
  eq(action(split(130, { 3, 3 }, { 0, 2 }, "duration")), "stop", "2 short units: too few to tell")
  eq(action(split(130, { 3, 3 }, { 1, 4 }, "duration")), "longer", "short at 20%: post longer")
  local lr = split(130, { 3, 3 }, { 0, 4 }, "duration")
  eq(lr.long.sellThrough, 0.5, "long split sell-through"); eq(lr.short.resolved, 4, "short split units")
  -- One 24 h stack that sold against two short ones that expired: units enough, postings too few to tell.
  reset()
  sell(post(135, { dur = 3, qty = 3 }))
  for _ = 1, 2 do expire(post(135, { dur = 1, qty = 2 })) end
  local one = row(compute(), 135)
  eq(one and one.action, "stop", "one 24 h stack is no longer-duration tip")
  -- Exactly RS.MIN_POSTS postings each side give the tip; two on the short side do not.
  local function longVsShort(shortPosts, shortQty)
    reset()
    for _ = 1, 2 do sell(post(136, { dur = 3, qty = 2 })) end
    expire(post(136, { dur = 3, qty = 1 }))
    for _ = 1, shortPosts do expire(post(136, { dur = 1, qty = shortQty })) end
    for _, s in ipairs(db.sales) do s.depositBack = 10 end
    return row(compute(), 136)
  end
  eq(action(longVsShort(3, 1)), "longer", "three postings each side: post longer")
  eq(action(longVsShort(2, 2)), "stop", "two short postings (4 units): too few to tell")

  -- ## Price lower tipping point ------------------------------------------------------------------
  eq(action(split(140, { 3, 3 }, { 0, 4 }, "price")), "lower", "at or under market sells, above does not: price lower")
  eq(action(split(140, { 3, 4 }, { 0, 4 }, "price")), "stop", "under-market at 43%: not lower")
  eq(action(split(140, { 3, 3 }, { 1, 3 }, "price")), "stop", "above at 25%: not lower")
  eq(split(140, { 3, 3 }, { 0, 4 }, "price").under.sold, 3, "posted at market counts as under")

  -- ## Earners and AH hours ---------------------------------------------------------------------
  reset()
  sell(post(150, { unit = 10000, deposit = 0, t = NOW - 5 * DAY }))   -- net 9500, before the first visit
  sell(post(151, { unit = 4000, deposit = 0, t = NOW - 2 * DAY }))    -- net 3800
  sell(post(152, { unit = 2000, deposit = 0, t = NOW - 2 * DAY }))    -- net 1900
  db.ahVisits = {
    { t = NOW - 3 * DAY, stop = NOW - 3 * DAY + HOUR, char = CHAR },
    { t = NOW - 1 * DAY, stop = NOW - 1 * DAY + HOUR / 2, char = CHAR },
    { t = NOW - 2 * DAY, stop = NOW - 2 * DAY + HOUR, char = "Other-Realm" },
  }
  local classes = { [150] = 7, [151] = 4, [152] = 4 }
  R = compute(WEEK, { classOf = function(i) return classes[i] end, className = function(cid) return "Class " .. cid end })
  local E = R.earners
  eq(E.items[1].itemID, 150, "best earner first"); eq(E.items[1].net, 9500, "earner net")
  eq(E.net, 15200, "net in range")
  eq(E.classes[1].name, "Class 7", "best class first"); eq(E.classes[2].net, 5700, "class net adds its items")
  eq(E.classes[2].items, 2, "class item count")
  eq(E.ah.seconds, 2.5 * HOUR, "AH seconds of every character")
  eq(E.ah.short, true, "first visit after the range start: short history")
  eq(E.since, NOW - 3 * DAY, "since the first visit")
  eq(E.hourNet, 5700, "per-hour net counts only since the first visit")
  eq(E.perHour, math.floor(5700 / 2.5 + 0.5), "net per AH hour")
  local mine = RS.Compute(db, WEEK, CHAR, NOW, nil, { valueOf = function() return nil end, vendorOf = function() return nil end })
  eq(mine.earners.ah.seconds, 1.5 * HOUR, "one character's visits")
  -- A visit across the range start is clipped; the history is not short then.
  local clip = RS.AHTime(db, { start = NOW - 3 * DAY + HOUR / 2, stop = NOW }, CHAR, NOW)
  eq(clip.seconds, HOUR, "clipped at the range start (30 min + 30 min)"); eq(clip.short, false, "visit before the start: not short")
  local R3 = compute({ start = NOW - 3 * DAY + HOUR / 2, stop = NOW })
  eq(R3.earners.since, nil, "no since when the history covers the range")
  eq(R3.earners.hourNet, R3.earners.net, "full range net per hour")
  -- House / AH filters apply to visits.
  db.ahVisits[1].ah = "blackwater"
  eq(RS.AHTime(db, WEEK, CHAR, NOW, { ah = "blackwater" }).seconds, HOUR, "AH filter")
  -- An open visit counts up to the cap.
  db.ahVisits = { { t = NOW - 5 * HOUR, char = CHAR } }
  eq(RS.AHTime(db, WEEK, CHAR, NOW).seconds, V.MAX_SECONDS, "open visit capped at MAX_SECONDS")
  db.ahVisits = { { t = NOW - 30, stop = NOW - 1, char = CHAR } }
  eq(compute().earners.perHour, nil, "under a minute of AH time: no rate")
  db.ahVisits = {}
  R = compute()
  eq(R.earners.perHour, nil, "no visits: no rate"); eq(R.earners.ah.first, nil, "no visits: no first")

  -- ## Aging stock ------------------------------------------------------------------------------
  reset()
  db.inv[CHAR] = { bags = { [201] = 10, [202] = 2 }, bank = { [203] = 2 }, mail = {}, t = {} }
  db.loot = {
    { t = NOW - 40 * DAY, char = CHAR, itemID = 201, qty = 4 },
    { t = NOW - 20 * DAY, char = CHAR, itemID = 201, qty = 3 },
    { t = NOW - 5 * DAY, char = CHAR, itemID = 201, qty = 2 },
  }
  table.insert(db.purchases, { id = id(), t = NOW - 70 * DAY, char = CHAR, itemID = 202, itemName = "Item 202", qty = 2, price = 400 })
  db.crafts = { { t = NOW - 15 * DAY, char = CHAR, itemID = 203, qty = 2, cost = 300 } }
  local values = { [201] = 100, [203] = 50 }
  R = compute(WEEK, { valueOf = function(i) return values[i] end })
  local ag = R.drains.aging
  eq(ag.qty, 7 + 2 + 2, "aged units: 7 looted (newest 2 too young), 2 bought, 2 crafted")
  eq(ag.unknownQty, 1, "a held unit no record explains")
  eq(ag.buckets[1].qty, 3 + 2, "14-30 days: 3 looted + 2 crafted")
  eq(ag.buckets[2].qty, 4, "30-60 days: 4 looted")
  eq(ag.buckets[3].qty, 2, "60+ days: the flip lot")
  eq(ag.cost, 400 + 300, "at cost: lot 400 + crafts 300, loot is free")
  eq(ag.value, 700 + 100, "at market: priced rows only")
  eq(ag.unpriced, 1, "the flip lot has no price")
  eq(ag.rows[1].itemID, 201, "most gold first")
  eq(ag.rows[2].itemID, 202, "unpriced row sorts by cost")
  eq(ag.rows[1].age, 40 * DAY, "row age = oldest unit")
  eq(#R.changes, 0, "no stop-posting row: nothing in the weekly list")
  eq(#R.aged, 3, "aged stock has its own list")
  eq(R.aged[1].kind, "aged", "aged stock to sell"); eq(R.aged[1].impact, 700, "impact = market value")
  eq(R.aged[2].impact, 400, "unpriced impact = cost")
  eq(RS.ImpactText(R.aged[1]), A.Util.CoinsShort(700), "stock impact has no per-week")
  eq(RS.Top(R), R.aged[1], "no weekly change: the tile shows the top aged stock")

  -- Bound units cannot go on the AH (AGB-629): aging stock, never stock to sell.
  db.inv[CHAR].bags[205] = 2
  db.inv[CHAR].bound = { bags = { [205] = 2 } }
  table.insert(db.purchases, { id = id(), t = NOW - 25 * DAY, char = CHAR, itemID = 205, itemName = "Item 205", qty = 2, price = 5000 })
  R = compute(WEEK, { valueOf = function(i) return values[i] end })
  local boundRow
  for _, r in ipairs(R.drains.aging.rows) do if r.bound then boundRow = r end end
  eq(boundRow and boundRow.itemID, 205, "bound units are aging stock")
  eq(boundRow and boundRow.cost > 700, true, "worth more than the top free stock")
  local listed = false
  for _, c in ipairs(R.aged) do listed = listed or c.itemID == 205 end
  eq(listed, false, "bound units are not stock to sell")
  eq(R.aged[1].impact, 700, "the top aged stock is the free units")
  db.inv[CHAR].bags[205], db.inv[CHAR].bound = nil, nil
  table.remove(db.purchases)

  -- Changes across kinds: a weekly loss outranks smaller aged stock.
  for _ = 1, 5 do expire(post(120, { deposit = 1000 })) end
  R = compute(WEEK, { valueOf = function(i) return values[i] end })
  local wk = math.floor(5000 / 30 * 7 + 0.5)
  eq(R.changes[1].kind, "stop", "1167 lost per week first"); eq(R.changes[1].impact, wk, "weekly impact")
  eq(R.changes[1].perWeek, true, "weekly change")
  eq(RS.ImpactText(R.changes[1]), A.Util.CoinsShort(wk) .. "/week", "weekly impact text")
  eq(RS.ImpactText({ impact = 6287, perWeek = true }, A.Util.CoinsUnit), A.Util.CoinsUnit(6287) .. "/week",
    "the Stats section list's narrow text: under 1g the copper is dropped")
  eq(RS.ImpactText({ impact = 6287, perWeek = true }), A.Util.CoinsShort(6287) .. "/week", "elsewhere the copper stays")
  eq(R.changes[2], nil, "aged stock never ranks against a weekly loss")
  eq(R.aged[1].impact, 700, "it stays in its own list")
  eq(RS.Top(R), R.changes[1], "the tile shows the weekly change first")

  -- Flip lots no longer held (crafted into products, used, vendored, destroyed) are no aged stock: open lots
  -- are capped per item at the units held, the newest lots kept.
  reset()
  db.inv[CHAR] = { bags = { [204] = 4 }, bank = {}, mail = {}, t = {} }
  table.insert(db.purchases, { id = id(), t = NOW - 40 * DAY, char = CHAR, itemID = 204, itemName = "Item 204", qty = 5, price = 500 })
  table.insert(db.purchases, { id = id(), t = NOW - 30 * DAY, char = CHAR, itemID = 205, itemName = "Item 205", qty = 6, price = 600 })
  table.insert(db.purchases, { id = id(), t = NOW - 20 * DAY, char = CHAR, itemID = 204, itemName = "Item 204", qty = 3, price = 300 })
  ag = compute(WEEK).drains.aging
  eq(ag.qty, 4, "lots capped at the 4 units held; the item no longer held is gone")
  eq(ag.buckets[1].qty, 3, "newest lot kept whole (20 days)"); eq(ag.buckets[2].qty, 1, "one unit of the older lot")
  eq(ag.cost, 300 + 100, "at cost: the kept units only"); eq(ag.unknownQty, 0, "held units explained by the lots")

  -- Results.Cached follows inventory changes, and reuses the result for an unchanged snapshot.
  local c1 = RS.Cached(db, WEEK, CHAR, NOW)
  eq(c1.drains.aging.qty, 4, "cached: 4 aged units")
  A.Inventory.Set(db, CHAR, "bags", { [204] = 1 }, NOW)
  local c2 = RS.Cached(db, WEEK, CHAR, NOW)
  eq(c2.drains.aging.qty, 1, "cached result follows an inventory change")
  A.Inventory.Set(db, CHAR, "bags", { [204] = 1 }, NOW + 5)
  eq(RS.Cached(db, WEEK, CHAR, NOW) == c2, true, "same counts again: cached result reused")

  -- ## AH visit capture ------------------------------------------------------------------------
  reset()
  local v1 = V.Open(db, CHAR, NOW - 1000, "H", "faction")
  eq(#db.ahVisits, 1, "visit opened"); eq(v1.stop, nil, "open visit has no stop")
  V.Close(v1, NOW - 400)
  eq(v1.stop, NOW - 400, "closed")
  local v2 = V.Open(db, CHAR, NOW - 400 + V.RESUME, "H", "faction")
  eq(v2, v1, "reopened within RESUME seconds: same visit"); eq(v1.stop, nil, "resumed visit open again")
  V.Close(v2, NOW - 300)
  local v3 = V.Open(db, CHAR, NOW - 300 + V.RESUME + 1, "H", "faction")
  eq(#db.ahVisits, 2, "later reopen: new visit")
  local v4 = V.Open(db, CHAR, NOW, "H", "faction")
  eq(v3.stop, v3.t, "a visit left open (crash) ends at its start")
  eq(#db.ahVisits, 3, "and a new one starts")
  V.Close(v4, NOW - 10)
  eq(v4.stop, NOW, "close never before the start")
  eq(V.End({ t = NOW - 10 * HOUR, stop = NOW }, NOW), NOW - 10 * HOUR + V.MAX_SECONDS, "End capped")
  for i = 1, V.MAX_KEEP + 5 do db.ahVisits[#db.ahVisits + 1] = { t = i, stop = i, char = CHAR } end
  V.Open(db, CHAR, NOW, "H", "faction")
  eq(#db.ahVisits, V.MAX_KEEP, "list capped at MAX_KEEP")

  -- Recorder: AH show / close events.
  reset()
  A.CaptureRec.Reset()
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  eq(#db.ahVisits, 1, "AUCTION_HOUSE_SHOW opens a visit")
  A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  eq(#db.ahVisits, 1, "a second show while open: same visit")
  eq(db.ahVisits[1].char, A.Util.Char(), "visit character")
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(db.ahVisits[1].stop, NOW, "AUCTION_HOUSE_CLOSED closes it")
  eq(A.CaptureRec.Visit(), nil, "no live visit after close")
  A.CaptureRec.Reset()

  -- ## StopOf (AGB-255): an item's stop flag worked out from its own records equals its row of the catalogue-wide list
  do
    reset()
    local seed = 12345
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n + 1 end
    local ME, ALT = CHAR, "Alt-Realm"
    db.settings.ignoredChars = { [ALT] = true }
    local function nameOf(i) return (i == 2 or i == 3) and "Twin" or ("Thing " .. i) end -- ids 2002 and 2003 share a name
    local nameOnly = 0
    local function ident(i)
      local k = rnd(100)
      local id, name = 2000 + i, nameOf(i)
      if k <= 60 then return { itemID = id, itemName = name, link = "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r" } end
      if k <= 75 then return { itemName = name, link = "|cff1eff00|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r" } end
      nameOnly = nameOnly + 1
      return { itemName = name } -- mail-derived: a name only
    end
    local function stamp(r, i)
      for k, v in pairs(ident(i)) do r[k] = v end
      r.id = id(); r.t = NOW - rnd(60 * DAY); r.char = rnd(5) == 1 and ALT or ME
      return r
    end
    for _ = 1, 700 do
      local i = rnd(30)
      local k = rnd(10)
      if k <= 3 then
        local g = rnd(5000)
        table.insert(db.sales, stamp({ qty = rnd(4), gross = g, cut = math.floor(g / 20), depositBack = rnd(50) }, i))
      elseif k <= 8 then
        table.insert(db.failures, stamp({ kind = rnd(4) == 1 and "cancelled" or "expired", qty = rnd(4), depositLost = rnd(400), fee = rnd(30) }, i))
      else
        local q = rnd(5)
        table.insert(db.purchases, stamp({ qty = q, price = q * rnd(300), unit = 1 }, i))
      end
    end
    -- ids whose records are all outside the 30 days, their name carried by recent name-only records
    for n = 1, 8 do
      table.insert(db.failures, { id = id(), t = NOW - 5 * DAY, char = ME, kind = "expired", itemName = "Ghost", qty = 1, depositLost = 500 })
    end
    table.insert(db.sales, { id = id(), t = NOW - 50 * DAY, char = ME, itemID = 2040, itemName = "Ghost", qty = 1, gross = 10, cut = 0 })
    -- a name two ids carry: its name-only records belong to neither id
    for _, tid in ipairs({ 2050, 2051 }) do
      table.insert(db.sales, { id = id(), t = NOW - 3 * DAY, char = ME, itemID = tid, itemName = "Pair", qty = 5, gross = 5000, cut = 0, depositBack = 10 })
    end
    for n = 1, 8 do
      table.insert(db.failures, { id = id(), t = NOW - 2 * DAY, char = ME, kind = "expired", itemName = "Pair", qty = 1, depositLost = 500 })
    end
    -- plain names no id ever carries
    for n = 1, 8 do
      table.insert(db.failures, { id = id(), t = NOW - 2 * DAY, char = ME, kind = "expired", itemName = "Orphan", qty = 1, depositLost = 500 })
    end
    db.costOverrides = { ["2004"] = 1, ["2005"] = 100000, ["2006"] = 0 }
    for _, name in ipairs({ "sales", "failures", "purchases" }) do
      table.sort(db[name], function(a, b) if a.t ~= b.t then return a.t < b.t end return a.id < b.id end)
    end
    A.Data.Changed()
    eq(nameOnly > 40, true, "the data has name-only records (" .. nameOnly .. ")")

    -- the list is built by whoever asks first in the hour; an item's own flag agrees with it from any minute
    local hour = math.floor(NOW / 3600) * 3600
    for n = 1, 8 do -- a stop-worthy item whose records sit just inside the window the hour's start gives
      table.insert(db.failures, { id = id(), t = hour - 30 * DAY + 600, char = ME, kind = "expired", itemID = 2060, itemName = "Edge",
        qty = 1, depositLost = 500 })
    end
    A.Data.Changed()
    local late = RS.StopList(db, hour + 3500)
    eq(late.byID[2060] ~= nil, true, "the edge item is on the list built late in the hour")
    eq(RS.StopOf(db, { itemID = 2060, name = "Edge" }, hour + 100), late.byID[2060], "an early minute gives the list's answer")
    eq(RS.StopOf(db, { itemID = 2060, name = "Edge" }, hour + 3599), late.byID[2060], "and so does the last second")

    local function compare(tag)
      local list = RS.StopList(db, NOW)
      local stops, clear = 0, 0
      for i = 0, 41 do
        local want = list.byID[2000 + i]
        local got = RS.StopOf(db, { itemID = 2000 + i, name = nameOf(i) }, NOW)
        eq(got, want, tag .. ": stop reason of item " .. (2000 + i))
        if want then stops = stops + 1 else clear = clear + 1 end
      end
      eq(stops >= 3 and clear >= 3, true, tag .. ": the data has stops and non-stops (" .. stops .. "/" .. clear .. ")")
      eq(list.byName.Pair ~= nil and list.byID[2050] == nil and RS.StopOf(db, { itemID = 2050, name = "Pair" }, NOW) == nil, true,
        tag .. ": a name of two ids keeps its id-less records out of both")
      eq(list.byName.Ghost ~= nil, true, tag .. ": the id-less row of a merged name is listed by name")
      eq(RS.StopOf(db, { itemID = 2040, name = "Ghost" }, NOW), nil, tag .. ": ...and not by its id")
      eq(RS.StopOf(db, { name = "Orphan" }, NOW), list.byName.Orphan, tag .. ": a name only reads the list")
      eq(list.byName.Orphan ~= nil, true, tag .. ": an unknown name is listed")
    end
    compare("live")
    eq(#A.Archive.View(db, nil).sales, #db.sales, "nothing archived yet")
    A.Archive.Run(db, 1, NOW)
    eq(next(db.archive) ~= nil, true, "records are archived")
    compare("archived")
    A.Archive.Restore(db)
    db.settings.ignoredChars = nil
    A.Data.Changed()
    compare("no ignored character")
  end
end

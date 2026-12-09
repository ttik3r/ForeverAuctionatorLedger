-- Tests for the Sniper speed work (AHL-32): sell chance model, budget buy list, stale-price skip,
-- re-validation before PlaceBid, Buy next / wheel (one purchase action per press), key bindings.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SC, SN, DAY = A.SellChance, A.Sniper, 86400
  local function near(got, want, tol, label)
    eq(got ~= nil and math.abs(got - want) <= tol, true, label .. " (got " .. tostring(got) .. ")")
  end

  -- ## Sell chance model ------------------------------------------------------------------
  fresh()
  local db = A.DB.Get()
  local function post(id, t, qty, duration, state)
    local pid = A.DB.NextId()
    db.postings[pid] = { id = pid, t = t, itemID = id, itemName = "Item" .. id, qty = qty, unit = 100,
      duration = duration, state = state or "open", char = "Hero-Realm", house = "R-A" }
    return pid
  end
  local function sale(pid, id, t, qty)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = id, qty = qty, gross = qty * 100, cut = 0, postingId = pid, char = "Hero-Realm" }
  end
  local function failure(pid, id, t, qty, kind)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = id, qty = qty, kind = kind, postingId = pid, char = "Hero-Realm" }
  end
  -- item 1: 12 postings of 1 unit (24 h), each sells after 12 h -> S = 12, H = 6 unit-days, 144 h listed
  for i = 1, 12 do
    local t = NOW - i * 3600 * 2
    local pid = post(1, t, 1, 3, "sold"); sale(pid, 1, t + 12 * 3600, 1)
  end
  -- item 2: one posting that expired (full 24 h exposure, nothing sold), recent
  post(2, NOW - 2 * 3600 * 24, 1, 3, "expired")
  -- item 3: cancelled after 6 h (exposure 6 h, not a failure) and a sale without a posting (ignored)
  local p3 = post(3, NOW - 3600 * 10, 1, 3, "cancelled"); failure(p3, 3, NOW - 3600 * 4, 1, "cancelled")
  sale(nil, 3, NOW - 3600, 5)
  -- item 4: still open after 1 h
  post(4, NOW - 3600, 4, 3, "open")
  -- item 5: old (outside the 30-day window)
  local pid5 = post(5, NOW - 40 * DAY, 1, 3, "sold"); sale(pid5, 5, NOW - 40 * DAY + 3600, 1)
  A.Data.Changed()
  local b = SC.Build(db, NOW)
  near(b.byItem[1].sold, 12, 0, "item 1 sold units"); near(b.byItem[1].unitDays, 6, 1e-9, "item 1 unit-days (sold after 12 h)")
  near(b.byItem[2].unitDays, 1, 1e-9, "expired = full 24 h"); eq(b.byItem[2].sold, 0, "expired sold nothing")
  near(b.byItem[3].unitDays, 0.25, 1e-9, "cancel counts as exposure until the cancel (6 h)")
  eq(b.byItem[3].sold, 0, "a sale without a posting is not counted")
  near(b.byItem[4].unitDays, 4 / 24, 1e-9, "open posting: qty x time listed so far")
  eq(b.byItem[5], nil, "posting outside the 30-day window ignored")
  -- class median of S/H: item1 2.0, item2 0, item3 0, item4 0 -> median 0
  near(b.lambda0, 0, 1e-9, "class median rate")

  local c1 = SC.Chance(1, { db = db, now = NOW })
  eq(c1.confidence, "high", "12 sold over 144 h: high")
  eq(c1.small, false, "12 sold is not a small sample")
  -- point estimate: alpha = 12 + 4*0 = 12, beta = 6 + 4 = 10, T = 1 day (the horizon: every posting is 24 h)
  eq(c1.horizon, 24, "horizon: 24 h")
  near(c1.point, 1 - (10 / 11) ^ 12, 1e-9, "negative-binomial sell chance"); eq(c1.chance, c1.point, "large sample uses the point estimate")
  near(c1.lambda, 12 / 10, 1e-9, "shrunk rate")
  local c2 = SC.Chance(2, { db = db, now = NOW })
  eq(c2.confidence, "low", "no sales: low"); eq(c2.small, true, "small sample")
  eq(c2.chance <= c2.point, true, "small sample uses the lower bound")
  eq(c2.chance < c1.chance, true, "a better record means a better chance")
  local c9 = SC.Chance(999, { db = db, now = NOW })
  eq(c9.confidence, "inferred", "no data of ours: inferred"); eq(c9.posts, 0, "no postings")
  eq(c9.chance > 0 and c9.chance < 1, true, "inferred chance stays between 0 and 1")
  -- stale: last activity over 3 days ago
  local cOld = SC.Chance(1, { db = db, now = NOW + 5 * DAY })
  eq(cOld.confidence, "stale", "data older than 3 days is stale")
  -- low by hours: a single 1 h-old posting with 3 sales -> still low (under 2 h listed)
  local pq = post(6, NOW - 3000, 3, 3, "sold"); sale(pq, 6, NOW - 1800, 3); A.Data.Changed()
  eq(SC.Chance(6, { db = db, now = NOW }).confidence, "low", "under 2 hours watched is low")
  -- window clamps and garbage
  near(SC.Chance(1, { db = db, now = NOW, hours = 48 }).point, 1 - (10 / 12) ^ 12, 1e-9, "a longer target raises the chance")
  eq(SC.Chance(nil, { db = db, now = NOW }).confidence, "inferred", "nil item id")
  local emptyB = SC.Build({ sales = {}, failures = {}, postings = {} }, NOW)
  eq(emptyB.lambda0, SC.DEFAULT_RATE, "no exposure anywhere: default class rate")
  -- the prior stands for one sale at most: a fast class (7.2 units a day) no longer reads 10 unsold unit-days as sure
  local b0 = 1 / 7.2
  near(SC.FromCounts(0, 10, 7.2, 48, SC.PRIOR_SALES).point, 1 - (10 + b0) / (10 + b0 + 2), 1e-9, "fast class, 10 unsold unit-days: about 16%")
  eq(SC.FromCounts(0, 10, 7.2, 48, SC.PRIOR_SALES).chance < 0.2, true, "and the reported chance is low")
  near(SC.FromCounts(2, 3, 0.25, 48, SC.PRIOR_SALES).point, 1 - (7 / 9) ^ 3, 1e-9, "a slow class (4 days worth one sale) is unchanged")
  near(SC.FromCounts(0, 0, 2, 48).point, 1 - (4 / 6) ^ 8, 1e-9, "no cap asked (price advice): the full 4 days of prior")

  -- ## Buy list --------------------------------------------------------------------------
  local build = { byItem = { [1] = { sold = 20, unitDays = 10, hours = 240, posts = 10, lastT = NOW },
    [2] = { sold = 1, unitDays = 10, hours = 240, posts = 5, lastT = NOW } }, lambda0 = 0.5 }
  local function hit(id, unit, qty, profitUnit, commodity, auctionID, buyout)
    return { itemID = id, unitPrice = unit, qty = qty, estProfitUnit = profitUnit, commodity = commodity,
      auctionID = auctionID, buyout = buyout, threshold = unit + 1 }
  end
  local hits = {
    hit(1, 100, 10, 50, true, 11),            -- fast seller, 50 per unit
    hit(2, 100, 10, 200, true, 12),           -- slow seller, 200 per unit
    hit(1, 300, 1, -5, false, 13, 300),       -- no profit after the cut: never ranks
    hit(1, 400, 2, 80, false, 14, 800),       -- single auction, 2 units
  }
  local bl = SC.BuyList(hits, { build = build, now = NOW, budget = nil })
  local s1, s2 = SC.Chance(1, { build = build, now = NOW }).chance * 50, SC.Chance(2, { build = build, now = NOW }).chance * 200
  eq(#bl.rows, 4, "all hits returned")
  eq(bl.rows[1].auctionID, s2 > SC.Chance(1, { build = build, now = NOW }).chance * 80 and 12 or 14, "ranked by profit x chance")
  eq(s1 < SC.Chance(1, { build = build, now = NOW }).chance * 80, true, "fixture: the 80 profit listing beats the 50 one of the same item")
  for i = 2, 4 do eq(bl.rows[i - 1].score >= bl.rows[i].score, true, "rows in score order " .. i) end
  eq(bl.rows[4].auctionID, 13, "no-profit listing last"); eq(bl.rows[4].inBudget, false, "no-profit listing not on the list")
  eq(bl.rows[4].rank > 1000, true, "outside the list ranks after it"); eq(bl.picked, 3, "three on the buy list")
  eq(bl.rows[1].rank, 1, "rank 1"); eq(bl.rows[1].confidence ~= nil and bl.rows[1].confText ~= nil, true, "confidence badge fields")
  near(bl.rows[1].expected, bl.rows[1].score * bl.rows[1].units, 1e-9, "expected = score x units")
  -- budget: 1500 buys the 800 auction and 7 commodity units, never more than it can pay
  local bl2 = SC.BuyList(hits, { build = build, now = NOW, budget = 1500 })
  local spent = 0
  for _, r in ipairs(bl2.rows) do spent = spent + r.cost end
  eq(spent <= 1500, true, "spend stays within the budget"); eq(bl2.spent, spent, "spent total")
  for _, r in ipairs(bl2.rows) do
    if r.inBudget and not r.commodity then eq(r.units, r.qty, "a single auction is all or nothing") end
  end
  local bl3 = SC.BuyList(hits, { build = build, now = NOW, budget = 50 })
  eq(bl3.picked, 0, "budget below every price buys nothing"); eq(bl3.rows[1].inBudget, false, "nothing in budget")
  -- ties: the item with the better realised flip ROI wins; a failing roi provider is ignored
  local tie = { hit(1, 100, 1, 50, false, 21, 100), hit(1, 100, 1, 50, false, 22, 100) }
  local bt = SC.BuyList(tie, { build = build, now = NOW, roi = function() error("boom") end })
  eq(#bt.rows, 2, "roi provider error ignored")
  local bt2 = SC.BuyList({ hit(1, 100, 1, 50, false, 21, 100), hit(1, 100, 1, 50, false, 22, 100) },
    { build = build, now = NOW, roi = function() return { avgROI = 0.3, flips = 4 } end })
  eq(bt2.rows[1].flipROI, 0.3, "flip ROI carried on the row"); eq(bt2.rows[1].flipN, 4, "flip count carried")
  local rf = SC.BuyList({ hit(1, 100, 1, 50, false, 21, 100), hit(2, 100, 1, 50 * 100, false, 22, 100) }, { build = build, now = NOW })
  eq(#rf.rows, 2, "mixed items ranked")
  eq(#SC.BuyList(nil, { build = build }).rows, 0, "nil hits"); eq(#SC.BuyList({ "junk", {} }, { build = build }).rows, 0, "garbage hits")

  -- ## Auctionator data age ---------------------------------------------------------------
  local oldAuctionator = Auctionator
  Auctionator = { API = { v1 = { GetAuctionAgeByItemID = function(caller, id) return id == 100 and 5 or nil end } } }
  eq(A.History.AuctionAge(100), 5, "age from Auctionator"); eq(A.History.AuctionAge(200), nil, "unknown age is nil")
  eq(A.History.AuctionAge("x"), nil, "garbage id")
  Auctionator = { API = { v1 = { GetAuctionAgeByItemID = function() error("x") end } } }
  eq(A.History.AuctionAge(100), nil, "API error is nil")
  Auctionator = {}
  eq(A.History.AuctionAge(100), nil, "missing API is nil")
  Auctionator = oldAuctionator

  -- ## Sniper engine with a stubbed AH ----------------------------------------------------
  local calls, throttledNow, rows = {}, false, {}
  local savedAH, savedEnum, savedMoney = C_AuctionHouse, Enum, GetMoney
  GetMoney = function() return 1000000 end
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) calls[#calls + 1] = "search:" .. key.itemID end,
    IsThrottledMessageSystemReady = function() return not throttledNow end,
    GetNumCommoditySearchResults = function(id) return #(rows[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return rows[id][i] end,
    GetNumItemSearchResults = function(key) return #(rows[key.itemID] or {}) end,
    GetItemSearchResultInfo = function(key, i) return rows[key.itemID][i] end,
    PlaceBid = function(id, price) calls[#calls + 1] = "bid:" .. id .. ":" .. price end,
    StartCommoditiesPurchase = function(id, q) calls[#calls + 1] = "startc:" .. id .. ":" .. q end,
    ConfirmCommoditiesPurchase = function(id, q) calls[#calls + 1] = "confirmc:" .. id .. ":" .. q end,
    CancelCommoditiesPurchase = function() calls[#calls + 1] = "cancelc" end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  local values = { [100] = 1000, [200] = 5000, [300] = 2000 }
  local ages = {}
  local clock = 1000
  GetTime = function() return clock end
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  local function reset()
    close(); fresh(); calls = {}; throttledNow = false; rows = {}; ages = {}
    AHLEDGER_DB.settings.sniperAsk = "above" -- the quotes below rise over the scan; the ask window has its own tests (sniper_safety)
    SN.SetValueProvider(function(id) return values[id] end)
    SN.SetAgeProvider(function(id) return ages[id] end)
    open()
  end
  local function ncalls(prefix)
    local n = 0
    for _, c in ipairs(calls) do if c:sub(1, #prefix) == prefix then n = n + 1 end end
    return n
  end

  -- stale prices: the item is not searched, nothing is hit; a max-mode item and unknown ages are searched
  reset()
  ages[100] = 5; ages[200] = 1
  SN.Add(100); SN.Add(200); SN.Add(300, { mode = "max", max = 500 }); ages[300] = 50
  eq(SN.Start(SN.List()), true, "start with ages")
  local ok, why = SN.Step(); eq(ok, true, "step"); eq(calls[1], "search:200", "stale item 100 skipped, 200 searched")
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 200)
  ok = SN.Step(); eq(calls[2], "search:300", "fixed max ignores the price age")
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 300)
  ok = SN.Step(); eq(ok, false, "queue done")
  eq(SN.Status().stale, 1, "one stale item"); eq(SN.Status().skipped, 0, "stale is not 'no value'")
  AHLEDGER_DB.settings.sniperMaxAgeDays = 0
  eq(SN.MaxAgeDays(), 0, "0 turns the check off")
  SN.Start(SN.List()); SN.Step(); eq(calls[#calls], "search:100", "check off: the old price is searched")
  AHLEDGER_DB.settings.sniperMaxAgeDays = 7
  eq(SN.MaxAgeDays(), 7, "setting read")
  AHLEDGER_DB.settings.sniperMaxAgeDays = nil; eq(SN.MaxAgeDays(), 3, "default 3 days")
  SN.SetAgeProvider(function() error("boom") end)
  SN.Start({ 100 }); ok = SN.Step(); eq(ok, true, "age provider error never skips")
  -- a new scan announces itself as "start" (not "progress", which the Plan tab skips), so stale buy rows reset
  local startKinds = {}; local offStart = SN.OnUpdate(function(k) startKinds[#startKinds + 1] = k end)
  SN.Start({ 100 }); offStart()
  eq(startKinds[1], "start", "Start fires start"); eq(#startKinds, 1, "Start fires once")

  -- scan press: starts and steps; a second press while waiting does not search again
  reset()
  SN.Add(100); SN.Add(200)
  ok = SN.ScanPress(); eq(ok, true, "scan press"); eq(#calls, 1, "one search per press")
  ok = SN.ScanPress(); eq(ok, false, "second press waits"); eq(#calls, 1, "still one search")
  close(); ok = SN.ScanPress(); eq(ok, false, "scan press needs the AH")

  -- re-validate before PlaceBid
  local function scanItem(listing)
    reset()
    SN.Add(200, { pct = 0.5 }) -- threshold 2500
    rows[200] = listing
    SN.ScanPress()
    A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
    calls = {}
  end
  local listing = { { buyoutAmount = 2000, quantity = 1, auctionID = 22 } }
  scanItem(listing)
  eq(#SN.Hits(), 1, "hit found")
  ok = SN.BuyPress(); eq(ok, true, "press 1 starts"); eq(calls[1], "search:200", "press 1 searches again")
  eq(ncalls("bid"), 0, "press 1 never bids"); eq(SN.Pending().status, "waiting", "waiting for the re-check")
  ok, why = SN.BuyPress(); eq(ok, false, "press while waiting does nothing"); eq(ncalls("bid"), 0, "no bid while waiting")
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  eq(SN.Pending().armed, true, "re-check passed: armed"); eq(SN.Pending().kind, "item", "item purchase")
  eq(ncalls("bid"), 0, "arming is not buying")
  ok = SN.BuyPress(); eq(ok, true, "press 2 confirms"); eq(calls[#calls], "bid:22:2000", "PlaceBid with the fresh buyout")
  eq(ncalls("bid"), 1, "exactly one bid"); eq(SN.Pending(), nil, "pending cleared after the bid")
  -- AHL-162: an AH error while that bid is in flight is the bid's, so a pending post stays; later it counts
  do
    local posted = A.Posting.Add({ itemID = 300, qty = 1, unit = 100, duration = 2, deposit = 2 })
    clock = clock + 1; A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR")
    eq(AHLEDGER_DB.postings[posted.id], posted, "error during a Sniper bid: the post stays")
    clock = clock + 6; A.Posting.OnShowError("AUCTION_HOUSE_SHOW_ERROR")
    eq(AHLEDGER_DB.postings[posted.id], nil, "error after the bid window: the post is dropped")
    clock = clock - 7
  end
  -- the price rose between scan and re-check
  scanItem({ { buyoutAmount = 2000, quantity = 1, auctionID = 22 } })
  SN.BuyPress(); rows[200] = { { buyoutAmount = 2600, quantity = 1, auctionID = 22 } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  local offer = SN.AskInfo()
  eq(offer and offer.totalPrice, 2600, "a single auction's new price is offered")
  eq((SN.Confirm()), false, "the regular confirm cannot buy at the higher price")
  eq(ncalls("bid"), 0, "no bid without accepting the new price")
  SN.CancelPurchase()
  -- the auction is gone
  scanItem({ { buyoutAmount = 2000, quantity = 1, auctionID = 22 } })
  SN.BuyPress(); rows[200] = { { buyoutAmount = 2000, quantity = 1, auctionID = 99 } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  eq(SN.LastReject().reason, "no longer listed", "reason gone"); eq(#SN.Hits(), 0, "gone listing leaves the results")
  eq(ncalls("bid"), 0, "no bid on a gone auction")
  -- now our own listing
  scanItem({ { buyoutAmount = 2000, quantity = 1, auctionID = 22 } })
  SN.BuyPress(); rows[200] = { { buyoutAmount = 2000, quantity = 1, auctionID = 22, containsOwnerItem = true } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  eq(SN.Pending(), nil, "own listing dropped")
  -- an armed purchase left alone expires, a search never answered expires
  scanItem({ { buyoutAmount = 2000, quantity = 1, auctionID = 22 } })
  SN.BuyPress(); A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  clock = clock + 60
  ok, why = SN.Confirm(); eq(ok, false, "stale quote refused"); eq(why, "quote expired", "reason expired"); eq(ncalls("bid"), 0, "no bid on an old quote")
  scanItem({ { buyoutAmount = 2000, quantity = 1, auctionID = 22 } })
  SN.BuyPress(); clock = clock + 60
  ok, why = SN.BuyPress(); eq(ok, true, "after the timeout the next press starts again"); eq(calls[#calls], "search:200", "searched again")
  -- throttled search: no purchase start
  scanItem({ { buyoutAmount = 2000, quantity = 1, auctionID = 22 } })
  throttledNow = true
  ok, why = SN.BuyPress(); eq(ok, false, "throttled: not started"); eq(why, "throttled", "throttle reason"); eq(SN.Pending(), nil, "nothing pending")

  -- commodity: armed when the price passes the threshold, refused above it; one action per press
  reset()
  SN.Add(100) -- threshold 700
  rows[100] = { { unitPrice = 600, quantity = 5, auctionID = 12 } }
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
  ok = SN.BuyPress(); eq(ok, true, "commodity press 1"); eq(calls[#calls], "startc:100:5", "quote requested"); eq(ncalls("confirmc"), 0, "no confirm yet")
  ok = SN.BuyPress(); eq(ok, false, "press before the price waits"); eq(ncalls("confirmc"), 0, "still nothing confirmed")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 650, 3250)
  eq(SN.Pending().armed, true, "armed once the price is within the threshold")
  eq(ncalls("confirmc"), 0, "arming never confirms by itself")
  ok = SN.BuyPress(); eq(ok, true, "press 2 confirms"); eq(calls[#calls], "confirmc:100:5", "confirmed"); eq(ncalls("confirmc"), 1, "one confirm")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  -- price rose above the threshold: not armed, the press offers the new price (nothing is sent), Cancel drops it
  rows[100] = { { unitPrice = 600, quantity = 5, auctionID = 12 }, { unitPrice = 650, quantity = 1, auctionID = 13 } }
  SN.Start(); SN.Step(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
  SN.BuyPress(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 800, 4000)
  eq(SN.Pending().armed, false, "price over the threshold: not armed"); eq(SN.Pending().status, "refused", "refused")
  local n = #SN.Hits()
  ok, why = SN.BuyPress(); eq(ok, false, "press on a refused quote"); eq(why, "ask", "the new price is offered"); eq(SN.Pending().offer, true, "still pending")
  eq(ncalls("confirmc"), 0, "nothing sent")
  SN.CancelPurchase(); eq(SN.Pending(), nil, "cleared"); eq(#SN.Hits(), n, "the listing stays")

  -- wheel: up starts, its confirm needs WHEEL_PAUSE with no tick; down scrolls (buys, skips, cancels nothing)
  reset()
  SN.Add(100)
  rows[100] = { { unitPrice = 500, quantity = 2, auctionID = 31 }, { unitPrice = 600, quantity = 2, auctionID = 32 } }
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
  ok, why = SN.WheelPress(-1); eq(ok, false, "wheel down does nothing to the listings"); eq(why, "scroll", "wheel down scrolls")
  eq(#SN.Hits(), 2, "wheel down skips nothing"); eq(#calls, 0, "wheel down buys nothing")
  ok = SN.WheelPress(1); eq(ok, true, "wheel up starts the purchase"); eq(ncalls("startc"), 1, "one start")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 500, 1000)
  eq(SN.WheelProgress(), 0, "the pause bar starts empty at the quote")
  clock = clock + 0.3; eq(math.abs(SN.WheelProgress() - 0.5) < 1e-6, true, "the bar fills over the pause")
  ok = SN.WheelPress(-1); eq(SN.Pending().armed, true, "wheel down keeps the armed purchase"); eq(SN.WheelProgress(), 0, "a down tick restarts the pause")
  clock = clock + 0.5; ok, why = SN.WheelPress(1)
  eq(ok, false, "wheel up 0.5 s after a tick does not confirm"); eq(ncalls("confirmc"), 0, "nothing confirmed early")
  clock = clock + 0.59; ok = SN.WheelPress(1); eq(ok, false, "every tick restarts the pause"); eq(ncalls("confirmc"), 0, "still nothing")
  clock = clock + 0.61; eq(SN.WheelProgress(), 1, "bar full after the pause")
  ok = SN.WheelPress(1); eq(ok, true, "wheel up after the pause confirms"); eq(ncalls("confirmc"), 1, "one confirm")
  eq((SN.WheelPress(0)), false, "no movement"); eq((SN.WheelPress("x")), false, "garbage delta")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  close(); ok = SN.WheelPress(1); eq(ok, false, "wheel needs the AH")
  ok, why = SN.BuyPress(); eq(ok, false, "buy next needs the AH")
  -- a 10-tick flick never buys, whenever the quote lands inside it
  for quoteAt = 1, 9 do
    reset()
    SN.Add(100)
    rows[100] = { { unitPrice = 500, quantity = 2, auctionID = 33 } }
    SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
    for tick = 1, 10 do
      SN.WheelPress(1); clock = clock + 0.04
      if tick == quoteAt then A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 500, 1000) end
    end
    eq(ncalls("confirmc"), 0, "a flick never buys (quote after tick " .. quoteAt .. ")")
    SN.CancelPurchase()
  end
  -- keyboard / click Buy next confirms at once, no pause
  reset()
  SN.Add(100)
  rows[100] = { { unitPrice = 500, quantity = 2, auctionID = 34 } }
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
  SN.WheelPress(1); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 500, 1000)
  ok = SN.BuyPress(); eq(ok, true, "the key confirms right after a wheel tick"); eq(ncalls("confirmc"), 1, "key confirm")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")

  -- sent: Buy next, wheel and Sniper off never cancel it; it times out honestly and is reconciled later
  local function sendOne(id)
    reset()
    SN.Add(100)
    rows[100] = { { unitPrice = 500, quantity = 2, auctionID = id }, { unitPrice = 550, quantity = 2, auctionID = id + 1 } }
    SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
    SN.BuyPress(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 500, 1000); SN.BuyPress()
    eq(SN.Pending().status, "sent", "purchase sent")
  end
  sendOne(71)
  local nh = #SN.Hits()
  ok, why = SN.BuyPress(); eq(ok, false, "buy next while sent"); eq(why, "purchase in progress", "sent reason")
  SN.WheelPress(-1); SN.WheelPress(1); eq((SN.CancelPurchase()), false, "cancel refuses a sent purchase")
  eq(SN.Pending().status, "sent", "still sent"); eq(ncalls("cancelc"), 0, "never cancelled"); eq(#SN.Hits(), nh, "no listing skipped")
  eq(ncalls("startc"), 1, "nothing new started while sent")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED"); eq(SN.Pending(), nil, "bought"); eq(#SN.Hits(), 0, "bought item leaves the results")
  -- timeout: reported, not cancelled, and a late success still lands
  sendOne(73)
  local kinds = {}; local off = SN.OnUpdate(function(k) kinds[#kinds + 1] = k end)
  clock = clock + SN.SENT_TIMEOUT - 1; ok, why = SN.BuyPress(); eq(why, "purchase in progress", "before the timeout")
  clock = clock + 1; ok, why = SN.BuyPress()
  eq(ok, false, "timeout press buys nothing"); eq(why, "no answer to the purchase yet, it may still go through", "honest timeout")
  eq(SN.Pending(), nil, "timed out purchase leaves pending"); eq(ncalls("cancelc"), 0, "timeout never cancels")
  eq(ncalls("startc"), 1, "timeout press starts nothing")
  kinds = {}; A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED"); eq(kinds[1], "bought", "late success reconciled")
  eq(#SN.Hits(), 0, "late success removes the listings")
  off()
  -- Sniper off while sent: not cancelled, late result still reconciled
  sendOne(75)
  A.Modules.Set("sniper", false)
  eq(ncalls("cancelc"), 0, "Sniper off never cancels a sent purchase")
  local okState = A.Modules.On("sniper"); A.Modules.Set("sniper", true)
  local gotFail; off = SN.OnUpdate(function(k) if k == "lateFailed" then gotFail = true end end)
  A.Events.Dispatch("COMMODITY_PURCHASE_FAILED"); eq(gotFail, true, "late failure reconciled"); off()
  eq(okState, false, "module was off")
  -- results come in send order: a timed-out A's late result never lands on the next purchase B
  for _, ev in ipairs({ "COMMODITY_PURCHASE_FAILED", "COMMODITY_PURCHASE_SUCCEEDED" }) do
    sendOne(77)
    clock = clock + SN.SENT_TIMEOUT; SN.BuyPress() -- A times out
    ok = SN.BuyPress(); eq(ok, true, "B starts after A's timeout"); eq(SN.Pending().status, "waiting", "B waits for its quote")
    A.Events.Dispatch(ev)
    eq(SN.Pending() and SN.Pending().status, "waiting", "A's late " .. ev .. " leaves B pending")
    A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 550, 1100); SN.BuyPress(); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    eq(SN.Pending(), nil, "B's own result after " .. ev .. " is B's")
  end

  -- one purchase per hardware event: a press that confirms never also starts another purchase
  reset()
  SN.Add(100)
  rows[100] = { { unitPrice = 500, quantity = 2, auctionID = 41 }, { unitPrice = 520, quantity = 2, auctionID = 42 } }
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
  SN.BuyPress(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 500, 1000); SN.BuyPress()
  eq(ncalls("startc"), 1, "one start in two presses"); eq(ncalls("confirmc"), 1, "one confirm in two presses")

  -- budget: nothing within the budget -> no purchase
  reset()
  AHLEDGER_DB.settings.sniperBudget = 100
  SN.Add(100)
  rows[100] = { { unitPrice = 500, quantity = 2, auctionID = 51 } }
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100); calls = {}
  eq(SN.Budget(), 100, "budget setting"); ok, why = SN.BuyPress()
  eq(ok, false, "over budget: no purchase"); eq(why, "nothing within the budget", "budget reason"); eq(#calls, 0, "nothing sent")
  AHLEDGER_DB.settings.sniperBudget = nil
  local gm = GetMoney; GetMoney = function() return 12345 end
  eq(SN.Budget(), 12345, "no setting: gold on hand"); GetMoney = nil; eq(SN.Budget(), nil, "no limit without GetMoney"); GetMoney = gm

  -- Blackwater: the buy list profit uses the 15% cut
  reset()
  local cut = SN.Cut; SN.Cut = function() return 0.15 end
  SN.Add(100, { pct = 1 }); rows[100] = { { unitPrice = 800, quantity = 1, auctionID = 61 } }
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  eq(SN.Hits()[1].estProfitUnit, 1000 - 150 - 800, "profit after the 15% Blackwater cut"); SN.Cut = cut

  -- AHL-166: at the Blackwater AH the scan picks the resale AH once and takes its price and cut together
  local savedFrame, savedFaction = AuctionHouseFrame, UnitFactionGroup
  reset()
  A.Util.ResetAH()
  AuctionHouseFrame = { IsShown = function() return true end }
  UnitFactionGroup = function(unit) if unit == "npc" then return "Neutral" end return "Alliance" end
  local seen = {}
  SN.SetValueProvider(function(id, ah) seen[#seen + 1] = ah; return ah == "blackwater" and 2000 or values[id] end)
  SN.Add(100, { pct = 1 }); rows[100] = { { unitPrice = 800, quantity = 1, auctionID = 62 } }
  eq(SN.ResaleAH(), "blackwater", "the open Blackwater AH is the resale AH")
  SN.ScanPress(); A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
  local bh = SN.Hits()[1]
  eq(bh and bh.ah, "blackwater", "the hit carries its resale AH")
  eq(bh and bh.value, 2000, "the value is the Blackwater one"); eq(seen[1], "blackwater", "the value was asked at Blackwater")
  eq(bh and bh.cut, A.Util.Cut("blackwater"), "the cut is the Blackwater one")
  eq(bh and bh.estProfitUnit, 2000 - 300 - 800, "profit = Blackwater value after the Blackwater cut - price")
  close()
  AuctionHouseFrame, UnitFactionGroup = savedFrame, savedFaction
  A.Util.ResetAH()
  SN.SetValueProvider(function(id) return values[id] end)

  close()
  C_AuctionHouse, Enum, GetMoney = savedAH, savedEnum, savedMoney
  SN.SetAgeProvider(nil); SN.SetValueProvider(nil); GetTime = nil

  -- ## Bindings and strings ------------------------------------------------------------------
  local x = io.open("ForeverAuctionatorLedger/Bindings.xml"):read("*a")
  eq(x:find('<Binding name="AHLEDGER_SNIPE_SCAN" category="ADDONS">AHLedger_SnipeScan()</Binding>', 1, true) ~= nil, true, "bindings.xml declares Snipe scan")
  eq(x:find('<Binding name="AHLEDGER_SNIPE_BUY" category="ADDONS">AHLedger_SnipeBuy()</Binding>', 1, true) ~= nil, true, "bindings.xml declares Buy next")
  local _, headers = x:gsub('header="AHLEDGER"', "")
  eq(headers, 1, "the AHLEDGER binding header is declared once (the client errors on a repeat)")
  local page = io.open("ForeverAuctionatorLedger/Source/UI/SniperPage.lua"):read("*a")
  eq(page:find("\nfunction AHLedger_SnipeScan()", 1, true) ~= nil, true, "scan key global defined")
  eq(page:find("\nfunction AHLedger_SnipeBuy()", 1, true) ~= nil, true, "buy key global defined")
  local opt = io.open("ForeverAuctionatorLedger/Source/UI/Options.lua"):read("*a")
  eq(opt:find("BINDING_NAME_AHLEDGER_SNIPE_SCAN", 1, true) ~= nil and opt:find("BINDING_NAME_AHLEDGER_SNIPE_BUY", 1, true) ~= nil, true, "binding names defined")
  local toc = io.open("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc"):read("*a")
  eq(toc:find("Source/Ledger/SellChance.lua", 1, true) ~= nil, true, "SellChance in the toc")
end

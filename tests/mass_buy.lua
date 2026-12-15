-- Tests for Source/Ledger/MassBuy.lua (FAL-489): the order, the next purchase, and the run through the Sniper with the AH,
-- gold and bags mocked. Every purchase step needs a press. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local MB, SN = A.MassBuy, A.Sniper

  -- ## The order ----------------------------------------------------------------------------------------
  local o, why = MB.Validate({ itemID = 2589, qty = 100, min = 100, max = 110 })
  eq(o and o.target, 100, "order: the quantity is the target"); eq(o and o.min, 100, "order: min kept"); eq(o and o.max, 110, "order: max kept")
  eq((MB.Validate({ qty = 5, max = 100 })), nil, "order: an item is needed")
  eq((MB.Validate({ itemID = 2589, qty = 0, max = 100 })), nil, "order: at least one")
  eq((MB.Validate({ itemID = 2589, qty = 10000, max = 100 })), nil, "order: at most 9999")
  eq((MB.Validate({ itemID = 2589, qty = 2.5, max = 100 })), nil, "order: whole units")
  o, why = MB.Validate({ itemID = 2589, qty = 5 })
  eq(o, nil, "order: a max is needed"); eq(type(why), "string", "order: says why")
  eq((MB.Validate({ itemID = 2589, qty = 5, min = 101, max = 100 })), nil, "order: min above max")
  eq(MB.Validate({ itemID = 2589, qty = 5, min = 0, max = 100 }).min, 0, "order: min 0 is none")
  eq(MB.Validate({ itemID = 2589, qty = 5, max = 100 }).min, 0, "order: no min is none")

  -- ## The next purchase (pure) ------------------------------------------------------------------------------
  local n = MB.Next({ commodity = true, target = 100, bought = 30, listings = { { unit = 100, qty = 50 }, { unit = 105, qty = 40 } } })
  eq(n.qty, 70, "commodity: capped by what is left"); eq(n.unit, 102, "commodity: the average of the cheapest 70, rounded up")
  eq(n.cost, 50 * 100 + 20 * 105, "commodity: the cost of the cheapest 70")
  n = MB.Next({ commodity = true, target = 100, bought = 0, listings = { { unit = 100, qty = 10 }, { unit = 110, qty = 5 } } })
  eq(n.qty, 15, "commodity: capped by the units in range")
  n = MB.Next({ commodity = false, target = 10, bought = 5, listings = {
    { unit = 100, qty = 20, auctionID = 1, buyout = 2000 }, { unit = 105, qty = 5, auctionID = 2, buyout = 525 } } })
  eq(n.auctionID, 2, "item: a listing bigger than what is left is skipped"); eq(n.qty, 5, "item: the whole listing"); eq(n.index, 2, "item: its place")
  eq(MB.Next({ commodity = true, target = 10, bought = 10, listings = { { unit = 1, qty = 5 } } }), nil, "nothing once the target is met")
  eq(MB.Next({ commodity = true, target = 10, bought = 0 }), nil, "nothing before a search")

  -- ## The run with the AH, gold and bags mocked ----------------------------------------------------------------
  local names = { "C_AuctionHouse", "Enum", "C_Container", "C_Item", "GetMoney", "time", "GetTime", "NUM_BAG_SLOTS" }
  local saved = {}
  for _, k in ipairs(names) do saved[k] = rawget(_G, k) end
  local clock = NOW
  time = function() return clock end
  GetTime = function() return clock end
  local gold, freeSlots = 10000000, 16
  GetMoney = function() return gold end
  local calls, rows = {}, {}
  local function ncalls(prefix) local c = 0; for _, x in ipairs(calls) do if x:find(prefix, 1, true) == 1 then c = c + 1 end end; return c end
  local function last() return calls[#calls] end
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function(key) calls[#calls + 1] = "search:" .. key.itemID end,
    IsThrottledMessageSystemReady = function() return true end,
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
  NUM_BAG_SLOTS = 1
  C_Container = {
    GetContainerNumFreeSlots = function() return freeSlots, 0 end,
    GetContainerNumSlots = function() return 16 end,
    GetContainerItemInfo = function() return nil end,
  }
  C_Item = { GetItemMaxStackSizeByID = function() return 200 end }
  local function reset()
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
    A.Events.Dispatch("COMMODITY_PURCHASE_FAILED") -- settles a purchase an earlier test left sent
    fresh(); MB.Clear(); calls, rows = {}, {}
    A.Events.Dispatch("AUCTION_HOUSE_SHOW")
  end
  local function commodityAnswer(id) A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", id) end
  local function itemAnswer(id) A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id }) end
  -- nothing but a press may start or confirm a purchase: events and time alone send nothing
  local function noBuyWithoutPress(label)
    local before = #calls
    clock = clock + 5
    A.Events.Dispatch("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
    A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
    eq(#calls, before, label .. ": no AH call without a press")
  end
  local tagged = 0
  local snipeTag = SN.SnipeTag
  SN.SnipeTag = function(...) tagged = tagged + 1; return snipeTag(...) end

  -- Linen Cloth x100 at 1s..1.1s each: a commodity, cheapest first, Min ignored, own units and dearer ones left out
  reset()
  eq((MB.Press()), false, "no run: a press does nothing"); eq(#calls, 0, "no run: no call")
  local ok = MB.Start({ itemID = 2589, qty = 100, min = 100, max = 110 })
  eq(ok, true, "Start sends a search"); eq(last(), "search:2589", "the item's search"); eq(MB.Busy(), true, "busy while it waits")
  eq((MB.Press()), false, "a press while the search waits does nothing"); eq(#calls, 1, "still one search")
  rows[2589] = { { unitPrice = 95, quantity = 30 }, { unitPrice = 100, quantity = 50, numOwnerItems = 10 },
    { unitPrice = 108, quantity = 40 }, { unitPrice = 120, quantity = 500 } }
  commodityAnswer(2589)
  local st = MB.Status()
  eq(st.commodity, true, "the commodity event marks a commodity"); eq(st.inRange, 110, "units at or below max, own ones left out")
  eq(st.cheapest, 95, "Min does not apply to a commodity"); eq(st.step, "buy", "next: buy"); eq(st.next.qty, 100, "the whole order")
  eq(st.next.unit, 101, "at the average of the cheapest 100 (30x95, 40x100, 30x108)")
  noBuyWithoutPress("after the results")
  ok = MB.Press()
  eq(ok, true, "a press starts the purchase"); eq(last(), "startc:2589:100", "one quote for 100 units")
  eq(tagged, 0, "a mass buy stashes no snipe tag")
  eq(MB.Status().step, "waiting", "waiting for the quote")
  eq((MB.Press()), false, "a press before the quote does nothing"); eq(ncalls("confirmc"), 0, "no confirm before the quote")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 108, 10090)
  st = MB.Status()
  eq(st.step, "confirm", "the quote arms the confirm"); eq(st.quote and st.quote.qty, 100, "the quote's quantity")
  eq(ncalls("confirmc"), 0, "the quote confirms nothing by itself")
  noBuyWithoutPress("armed")
  ok = MB.Press()
  eq(ok, true, "the next press confirms"); eq(last(), "confirmc:2589:100", "confirm 100")
  eq(MB.Status().step, "sent", "sent")
  local sent = #calls
  eq((MB.Press()), false, "a press while it is sent does nothing"); eq(#calls, sent, "no call while sent")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  st = MB.Status()
  eq(st.bought, 100, "100 bought"); eq(st.spent, 10090, "for the quoted total"); eq(st.ended, "target", "the run ends at the target")
  eq(st.active, false, "no longer active"); eq(MB.EndText(st):find("100", 1, true) ~= nil, true, "the end text counts them")
  eq((MB.Press()), false, "a press after the end does nothing"); eq(#calls, sent, "no call after the end")

  -- a quote above max (the average of the tiers) is cancelled, never offered, and the next press searches again
  reset()
  MB.Start({ itemID = 2589, qty = 50, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 60 } }
  commodityAnswer(2589)
  MB.Press(); eq(last(), "startc:2589:50", "quote 50")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 100, 50 * 115)
  eq(SN.Pending(), nil, "the quote over max is dropped"); eq(ncalls("cancelc") >= 1, true, "the purchase is cancelled")
  st = MB.Status()
  eq(st.bad, true, "says why"); eq(st.note:find("max", 1, true) ~= nil, true, "the note names the max"); eq(st.step, "search", "next: search again")
  local searches = ncalls("search")
  MB.Press()
  eq(ncalls("confirmc"), 0, "never confirmed"); eq(ncalls("search"), searches + 1, "the press searches again")
  commodityAnswer(2589)
  MB.Press(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 111, 50 * 111)
  eq(SN.Pending(), nil, "a quote unit over max is dropped too"); eq(ncalls("confirmc"), 0, "still never confirmed")

  -- a failed purchase counts nothing; the run goes on and the next press searches
  reset()
  MB.Start({ itemID = 2589, qty = 20, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 60 } }
  commodityAnswer(2589)
  MB.Press(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 100, 2000); MB.Press()
  eq(last(), "confirmc:2589:20", "sent 20")
  A.Events.Dispatch("COMMODITY_PURCHASE_FAILED")
  st = MB.Status()
  eq(st.bought, 0, "a failure counts nothing"); eq(st.active, true, "the run goes on"); eq(st.bad, true, "says why")
  searches = ncalls("search")
  MB.Press(); eq(ncalls("search"), searches + 1, "after a failure the press searches")

  -- stale listings and used-up listings search again; a search with nothing in range ends the run
  reset()
  MB.Start({ itemID = 2589, qty = 100, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 30 } }
  commodityAnswer(2589)
  clock = clock + MB.STALE + 1
  searches = ncalls("search")
  MB.Press(); eq(ncalls("search"), searches + 1, "stale listings: the press searches"); eq(ncalls("startc"), 0, "and buys nothing")
  commodityAnswer(2589)
  MB.Press(); eq(last(), "startc:2589:30", "fresh listings: buy the 30 in range")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 100, 3000); MB.Press(); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  st = MB.Status()
  eq(st.bought, 30, "30 bought"); eq(st.inRange, 0, "the bought units left the listings"); eq(st.step, "search", "used up: search next")
  searches = ncalls("search")
  MB.Press(); eq(ncalls("search"), searches + 1, "used up: the press searches")
  rows[2589] = { { unitPrice = 150, quantity = 30 } }
  commodityAnswer(2589)
  st = MB.Status()
  eq(st.ended, "none", "nothing in range ends the run"); eq(MB.EndText(st):find("30", 1, true) ~= nil, true, "the end text counts what was bought")
  MB.Press(); eq(ncalls("search"), searches + 2, "a press after that searches once more")

  -- single auctions: [min, max] cheapest first, own and bid-only ones skipped, one listing per purchase
  reset()
  MB.Start({ itemID = 300, qty = 5, min = 100, max = 110 })
  rows[300] = {
    { buyoutAmount = 950, quantity = 10, auctionID = 1 },          -- 95 each: under min
    { buyoutAmount = 312, quantity = 3, auctionID = 2 },           -- 104
    { buyoutAmount = 202, quantity = 2, auctionID = 3 },           -- 101
    { buyoutAmount = 1080, quantity = 10, auctionID = 4 },         -- 108, but bigger than the order
    { buyoutAmount = 115, quantity = 1, auctionID = 5 },           -- over max
    { buyoutAmount = 100, quantity = 1, auctionID = 6, containsOwnerItem = true },
    { quantity = 1, auctionID = 7 },                               -- bid only
  }
  itemAnswer(300)
  st = MB.Status()
  eq(st.commodity, false, "the item event marks single auctions"); eq(#st.listings, 3, "three listings in [min, max]")
  eq(st.listings[1].auctionID, 3, "cheapest first"); eq(st.next.auctionID, 3, "the next buy is the cheapest")
  searches = ncalls("search")
  MB.Press(); eq(ncalls("search"), searches + 1, "the Sniper checks the listing again first"); eq(ncalls("bid"), 0, "no bid yet")
  itemAnswer(300)
  eq(MB.Status().step, "confirm", "the listing is still there: armed"); eq(ncalls("bid"), 0, "the check bids nothing")
  MB.Press(); eq(last(), "bid:3:202", "the press bids on it")
  A.Events.Dispatch("BID_PLACED", 3)
  st = MB.Status(); eq(st.bought, 2, "2 bought"); eq(st.spent, 202, "for its buyout")
  MB.Press(); itemAnswer(300); MB.Press()
  eq(last(), "bid:2:312", "the next press goes to the next cheapest that fits")
  A.Events.Dispatch("BID_PLACED", 2)
  st = MB.Status(); eq(st.bought, 5, "5 bought"); eq(st.ended, "target", "done")
  eq(ncalls("bid:4"), 0, "the listing bigger than the order is never bought")

  -- an item listing is in range by its exact price: 1001 for 10 at max 100 is 100.1 each, which the Sniper's re-check
  -- refuses, so it is never offered (it would be searched, bought, refused and searched again forever)
  local function itemRun(id, qty, max, list, min)
    reset()
    MB.Start({ itemID = id, qty = qty, min = min, max = max })
    rows[id] = list
    itemAnswer(id)
  end
  itemRun(400, 10, 100, { { buyoutAmount = 1001, quantity = 10, auctionID = 11 }, { buyoutAmount = 1000, quantity = 10, auctionID = 12 },
    { buyoutAmount = 1999, quantity = 20, auctionID = 13 } }, 100)
  st = MB.Status()
  eq(#st.listings, 1, "exact price: 100.1 each is over max 100, 99.95 under min 100"); eq(st.next.auctionID, 12, "the one at exactly 100")
  MB.Press(); itemAnswer(400)
  eq(MB.Status().step, "confirm", "the re-check accepts it"); MB.Press()
  eq(last(), "bid:12:1000", "bought at its exact price"); eq(ncalls("search"), 2, "one search and one re-check, no loop")
  A.Events.Dispatch("BID_PLACED", 12)
  eq(MB.Status().ended, "target", "done"); eq(ncalls("bid:11"), 0, "the 100.1 listing is never bought")

  -- the price went over max at the re-check: the purchase is cancelled, never offered; the next search leaves it out
  itemRun(401, 1, 100, { { buyoutAmount = 100, quantity = 1, auctionID = 21 } })
  MB.Press()
  rows[401] = { { buyoutAmount = 150, quantity = 1, auctionID = 21 } }
  itemAnswer(401)
  st = MB.Status()
  eq(SN.Pending(), nil, "re-check over max: the purchase is dropped"); eq(ncalls("bid"), 0, "re-check over max: no bid")
  eq(st.bad, true, "re-check over max: says why"); eq(st.note:find("max", 1, true) ~= nil, true, "re-check over max: names the max")
  eq(st.step, "search", "re-check over max: the next press searches")
  MB.Press(); itemAnswer(401)
  eq(MB.Status().ended, "none", "the dearer listing is out of range: the run ends"); eq(ncalls("bid"), 0, "still no bid")

  -- the listing turned out to be the player's own at the re-check: not bought, the next press goes to the next listing
  itemRun(402, 2, 100, { { buyoutAmount = 100, quantity = 1, auctionID = 31 }, { buyoutAmount = 100, quantity = 1, auctionID = 32 } })
  MB.Press()
  rows[402][1].containsOwnerItem = true
  itemAnswer(402)
  st = MB.Status()
  eq(SN.Pending(), nil, "own auction: dropped"); eq(ncalls("bid"), 0, "own auction: no bid"); eq(st.bought, 0, "own auction: nothing counted")
  eq(st.bad, true, "own auction: says why"); eq(st.step, "buy", "own auction: the next listing is next")
  MB.Press(); itemAnswer(402); MB.Press()
  eq(last(), "bid:32:100", "own auction: the next press buys the other listing")

  -- the Sniper's gold and bag guards hold a Mass buy: nothing is searched or bid, the note says why
  itemRun(403, 1, 100, { { buyoutAmount = 100, quantity = 1, auctionID = 41 } })
  gold = 50
  local n0 = #calls
  ok = MB.Press()
  st = MB.Status()
  eq(ok, false, "can't afford: refused"); eq(#calls, n0, "can't afford: no search, no bid")
  eq(st.bad, true, "can't afford: bad"); eq(st.note:find("costs", 1, true) ~= nil, true, "can't afford: names the cost")
  eq(st.step, "buy", "can't afford: the listing stays for a later press")
  gold = 10000000
  freeSlots = 0
  ok = MB.Press()
  st = MB.Status()
  eq(ok, false, "full bags: refused"); eq(#calls, n0, "full bags: no search, no bid")
  eq(st.note:find("bag slot", 1, true) ~= nil, true, "full bags: names the bag slots")
  freeSlots = 16
  MB.Press(); itemAnswer(403); MB.Press()
  eq(last(), "bid:41:100", "with gold and room the same listing is bought")

  -- a bid with no answer after Sniper.SENT_TIMEOUT goes late: its unit is held back, so a target of 1 never bids twice,
  -- and its BID_PLACED still counts; once LATE_KEEP passes it is forgotten and no longer counts
  local two = function() return { { buyoutAmount = 100, quantity = 1, auctionID = 51 }, { buyoutAmount = 100, quantity = 1, auctionID = 52 } } end
  itemRun(404, 1, 100, two())
  MB.Press(); itemAnswer(404); MB.Press()
  eq(last(), "bid:51:100", "late: the first bid")
  clock = clock + SN.SENT_TIMEOUT + 1
  eq((MB.Press()), false, "late: the press after the timeout gives up waiting")
  eq(MB.Status().step, "held", "late: what is left is held for it")
  n0 = #calls
  ok = MB.Press()
  eq(ok, false, "late: a press is held"); eq(#calls, n0, "late: no search, no second bid")
  eq(MB.Status().note, A.L["Waiting for the answer to an earlier purchase."], "late: says it waits")
  A.Events.Dispatch("BID_PLACED", 51)
  st = MB.Status()
  eq(st.bought, 1, "late: its success counts"); eq(st.ended, "target", "late: the target is met with one bid")
  eq(ncalls("bid"), 1, "late: never a second bid")
  itemRun(404, 1, 100, two())
  MB.Press(); itemAnswer(404); MB.Press()
  clock = clock + SN.SENT_TIMEOUT + 1; MB.Press()
  clock = clock + MB.LATE_KEEP
  eq(MB.Status().step, "search", "late, forgotten: what is left is free again")
  A.Events.Dispatch("BID_PLACED", 51)
  eq(MB.Status().bought, 0, "late, forgotten: an answer after LATE_KEEP no longer counts")

  -- an AH error right after a bid: the bid stays late for ERROR_KEEP, so a BID_PLACED after the error still counts and
  -- no second bid goes out meanwhile
  itemRun(405, 1, 100, two())
  MB.Press(); itemAnswer(405); MB.Press()
  eq(last(), "bid:51:100", "error: the bid")
  A.Events.Dispatch("AUCTION_HOUSE_SHOW_ERROR", 10)
  st = MB.Status()
  eq(st.bad, true, "error: says so"); eq(st.step, "held", "error: the unit is held")
  n0 = #calls
  MB.Press(); eq(#calls, n0, "error: no search, no second bid while held")
  A.Events.Dispatch("BID_PLACED", 51)
  st = MB.Status()
  eq(st.bought, 1, "error then success: counted"); eq(st.ended, "target", "error then success: done"); eq(ncalls("bid"), 1, "one bid")
  itemRun(405, 1, 100, two())
  MB.Press(); itemAnswer(405); MB.Press()
  A.Events.Dispatch("AUCTION_HOUSE_SHOW_ERROR", 10)
  clock = clock + MB.ERROR_KEEP + 1
  n0 = ncalls("search")
  MB.Press(); eq(ncalls("search"), n0 + 1, "error, window over: the press searches for the next listing")

  -- a pending Sniper purchase of something else holds the press
  reset()
  MB.Start({ itemID = 2589, qty = 10, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 60 } }
  commodityAnswer(2589)
  eq((SN.Buy({ itemID = 100, unitPrice = 50, qty = 5, threshold = 60, commodity = true }, 5)), true, "a Sniper purchase")
  local before = ncalls("startc")
  ok, why = MB.Press()
  eq(ok, false, "the Sniper's purchase holds Mass buy"); eq(ncalls("startc"), before, "no second purchase")
  SN.CancelPurchase()
  MB.Press(); eq(last(), "startc:2589:10", "after it, the press buys")
  MB.Stop()
  eq(SN.Pending(), nil, "Stop cancels the run's unsent purchase"); eq(MB.Status().ended, "stopped", "stopped")

  -- Pause holds the run: no press, key or wheel step does anything while paused; Resume searches again and buys nothing itself
  reset()
  MB.Start({ itemID = 2589, qty = 10, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 60 } }
  commodityAnswer(2589)
  eq(MB.Status().paused, false, "a new run is not paused"); eq(MB.Status().step, "buy", "ready to buy")
  eq(MB.Pause(), true, "a run can be paused"); eq(MB.Status().paused, true, "paused"); eq(MB.Status().active, true, "a paused run is still active")
  local held = #calls
  local pok, pwhy = MB.Press()
  eq(pok, false, "paused: a press does nothing"); eq(type(pwhy), "string", "and says why"); eq(#calls, held, "paused: no AH call from a press")
  eq((MB.WheelPress(1)), false, "paused: the wheel does nothing"); eq(#calls, held, "paused: no AH call from the wheel")
  noBuyWithoutPress("paused")
  eq(MB.Pause(), true, "pausing twice is the same hold")
  eq(MB.Resume(), true, "Resume")
  eq(MB.Status().paused, false, "resumed"); eq(ncalls("search"), 2, "Resume searches again at once")
  eq(ncalls("startc"), 0, "Resume buys nothing"); eq(MB.Status().listings, nil, "the listings from before the hold are gone")
  eq((MB.Press()), false, "the search waits for its answer: a press does nothing"); eq(ncalls("startc"), 0, "still no purchase")
  commodityAnswer(2589)
  eq(MB.Press(), true, "after the new answer a press quotes"); eq(last(), "startc:2589:10", "the quote")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 100, 1000)
  eq(MB.Pause(), true, "paused with a quote waiting")
  local armed = #calls
  eq((MB.Press()), false, "paused: no confirm"); eq(ncalls("confirmc"), 0, "paused: the quote is not confirmed")
  eq(MB.Resume(), true, "Resume with a quote out"); eq(#calls, armed, "Resume with a quote out neither searches nor confirms")
  eq(MB.Status().step, "confirm", "the quote is still there to confirm"); eq(ncalls("confirmc"), 0, "nothing confirmed by Resume")
  eq(MB.Press(), true, "a press confirms"); eq(ncalls("confirmc"), 1, "one confirm")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  eq(MB.Status().ended, "target", "done"); eq(MB.Pause(), false, "a finished run cannot be paused"); eq(MB.Resume(), false, "or resumed")
  reset()
  eq(MB.Pause(), false, "no run: nothing to pause")
  MB.Start({ itemID = 2589, qty = 10, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 60 } }
  commodityAnswer(2589)
  MB.Pause(); MB.Stop()
  eq(MB.Status().ended, "stopped", "Stop ends a paused run"); eq(MB.Status().paused, false, "and the hold with it")
  MB.Start({ itemID = 2589, qty = 10, max = 110 }); MB.Pause()
  MB.Start({ itemID = 2589, qty = 10, max = 110 })
  eq(MB.Status().paused, false, "a new run starts running")

  -- a pause during a search that finds nothing: the run ends "none", not paused, and Stop still ends it
  reset()
  MB.Start({ itemID = 2589, qty = 10, max = 110 })
  MB.Pause()
  rows[2589] = { { unitPrice = 150, quantity = 30 } }
  commodityAnswer(2589)
  eq(MB.Status().ended, "none", "an empty answer ends the run even while paused"); eq(MB.Status().paused, false, "and the hold goes with it")
  eq(MB.Stop(), true, "Stop ends a run that found no more listings")
  eq(MB.Status().ended, "stopped", "stopped")
  held = #calls
  eq((MB.Press()), false, "a stopped run: a press does nothing"); eq((MB.WheelPress(1)), false, "and neither does the wheel"); eq(#calls, held, "no AH call from either")
  eq(MB.Stop(), false, "Stop twice does nothing the second time")
  MB.Start({ itemID = 2589, qty = 10, max = 110 }); MB.Stop()
  rows[2589] = { { unitPrice = 150, quantity = 30 } }
  commodityAnswer(2589)
  eq(MB.Status().ended, "stopped", "an answer that comes after Stop does not end the run as none")

  -- closing the AH keeps the count and drops the listings
  reset()
  MB.Start({ itemID = 2589, qty = 10, max = 110 })
  commodityAnswer(2589)
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  eq(MB.Status().listings, nil, "closed: listings dropped"); eq(MB.Busy(), false, "closed: not busy")
  eq((MB.Press()), false, "closed: a press does nothing")

  SN.SnipeTag = snipeTag
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  MB.Clear()
  for _, k in ipairs(names) do _G[k] = saved[k] end

  -- the key: Bindings.xml calls the pane's global, the key binding screen has its name
  local x = io.open("ForeverAuctionatorLedger/Bindings.xml"):read("*a")
  eq(x:find('<Binding name="AHLEDGER_MASS_BUY" category="ADDONS">AHLedger_MassBuy()</Binding>', 1, true) ~= nil, true, "bindings.xml declares Mass buy next")
  local pane = io.open("ForeverAuctionatorLedger/Source/UI/MassBuyPane.lua"):read("*a")
  eq(pane:find("\nfunction AHLedger_MassBuy()", 1, true) ~= nil, true, "the Mass buy key's global is defined")
  eq(io.open("ForeverAuctionatorLedger/Source/UI/Options.lua"):read("*a"):find("BINDING_NAME_AHLEDGER_MASS_BUY", 1, true) ~= nil, true, "the Mass buy key has a name")
end

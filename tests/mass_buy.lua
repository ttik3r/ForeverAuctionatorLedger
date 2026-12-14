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
  GetMoney = function() return 10000000 end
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
    GetContainerNumFreeSlots = function() return 16, 0 end,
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

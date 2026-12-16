-- Tests for FAL-565: a purchase of more than about 3 days of the item's sales shows a warning. The pure days figure and
-- warning decision (DealMath.BuyDays / BuyWarn), then the Sniper's quote and the Mass buy step carrying it. The quantity
-- is never changed and nothing is blocked. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DM, SN, MB = A.DealMath, A.Sniper, A.MassBuy

  -- ## Pure: the days figure and the decision -----------------------------------------------------------------
  eq(DM.BUY_DAYS_WARN, 3, "the threshold is 3 days of sales")
  eq(DM.BuyDays(80, 10), 8, "80 units at 10 a day is 8 days")
  eq(DM.BuyDays(5, 10), 0.5, "5 units at 10 a day is half a day")
  eq(DM.BuyDays(5, nil), nil, "no sales a day: no figure")
  eq(DM.BuyDays(5, 0), nil, "no sales: no figure")
  eq(DM.BuyDays(5, -1), nil, "a negative pace: no figure")
  eq(DM.BuyDays(0, 10), nil, "no units: no figure")
  eq(DM.BuyDays(nil, 10), nil, "no quantity: no figure")
  eq(DM.BuyWarn(80, 10), 8, "over the threshold: warns with the days")

  -- ## The sales a day, read from the price data -----------------------------------------------------------------
  fresh()
  local H, M = A.History, A.Market
  local today = M.DayOf(NOW, M.Day0())
  local savedH, savedAge, savedCur = H.History, H.AuctionAge, M.CurrentPrice
  H.History = function(key)
    local out = {}
    if key ~= "555" then return out end
    for i = 1, 6 do -- 100 listed, 10 fewer each day
      out[i] = { day = today - (6 - i), t = M.DayStart(today - (6 - i)), low = 100, high = 100, available = 100 - (i - 1) * 10 }
    end
    return out
  end
  H.AuctionAge = function() return 0 end
  M.CurrentPrice = function() return 100 end
  H.Bump()
  local per = DM.SalesPerDay(555, NOW, "faction")
  eq(per ~= nil and math.abs(per - 10 * DM.MARKET_SHARE) < 1e-9, true, "the market's drops a day, at the market share (got " .. tostring(per) .. ")")
  eq(DM.BuyWarn(20, per), 5, "20 units at 4 a day: a warning with 5 days")
  eq(DM.BuyWarn(10, per), nil, "10 units at 4 a day: 2.5 days, no warning")
  eq(DM.SalesPerDay(556, NOW, "faction"), nil, "an item with no price data: unknown")
  H.History, H.AuctionAge, M.CurrentPrice = savedH, savedAge, savedCur
  H.Bump()
  eq(DM.BuyWarn(31, 10), nil, "3.1 days reads as about 3: no warning")
  eq(DM.BuyWarn(36, 10), 4, "3.6 days rounds to 4 and warns")
  eq(DM.BuyWarn(30, 10), nil, "exactly 3 days: no warning")
  eq(DM.BuyWarn(5, 10), nil, "under the threshold: no warning")
  eq(DM.BuyWarn(80, nil), nil, "sales unknown: no warning")
  eq(DM.BuyWarn(80, 0), nil, "no sales a day: no warning")
  eq(DM.BuyWarn(1, 0.1), 10, "one unit of a slow seller still warns")

  -- ## The Sniper's quote ----------------------------------------------------------------------------------------
  local names = { "C_AuctionHouse", "Enum", "C_Container", "C_Item", "GetMoney", "time", "GetTime", "NUM_BAG_SLOTS" }
  local saved = {}
  for _, k in ipairs(names) do saved[k] = rawget(_G, k) end
  local clock, gold = NOW, 100000000
  time = function() return clock end
  GetTime = function() return clock end
  GetMoney = function() return gold end
  local calls, rows = {}, {}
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
  local perDay = {}
  local realPerDay = DM.SalesPerDay
  DM.SalesPerDay = function(id) return perDay[id] end
  local function reset()
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
    A.Events.Dispatch("COMMODITY_PURCHASE_FAILED")
    fresh(); MB.Clear(); calls, rows, perDay = {}, {}, {}
    A.Events.Dispatch("AUCTION_HOUSE_SHOW")
    SN.SetValueProvider(function() return 1000 end)
    SN.Add(100, { pct = 0.7 }); SN.Add(200, { pct = 0.7 }) -- thresholds 700
  end
  local function scan(id, commodity)
    SN.Start({ id }); SN.Step()
    if commodity then A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    else A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id }) end
    return SN.Hits()[1]
  end
  local function ncalls(prefix) local n = 0; for _, c in ipairs(calls) do if c:find(prefix, 1, true) == 1 then n = n + 1 end end; return n end

  -- a commodity quote for 80 units of an item that sells 10 a day: 8 days
  reset()
  rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 } }
  perDay[100] = 10
  local hit = scan(100, true)
  eq((SN.Buy(hit, 80)), true, "Buy starts the quote")
  eq(SN.Pending().days, nil, "no figure before the quote arrives")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 48000)
  local p = SN.Pending()
  eq(p.status, "confirm", "the quote arms"); eq(p.days, 8, "the quote is 8 days of sales"); eq(p.qty, 80, "the quantity is the one asked for")
  eq(SN.AskInfo(), nil, "a warning asks for no extra press")
  eq((SN.Confirm()), true, "Confirm still sends"); eq(ncalls("confirmc"), 1, "one confirm for the same quantity")
  eq(calls[#calls], "confirmc:100:80", "nothing was changed")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")

  -- under the threshold: no figure
  reset()
  rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 } }
  perDay[100] = 100
  hit = scan(100, true)
  SN.Buy(hit, 80); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 48000)
  eq(SN.Pending().status, "confirm", "armed"); eq(SN.Pending().days, nil, "80 units of 100 a day: no warning")
  SN.CancelPurchase()

  -- sales unknown: no figure, the buy is not blocked
  reset()
  rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 } }
  hit = scan(100, true)
  SN.Buy(hit, 80); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 48000)
  eq(SN.Pending().status, "confirm", "armed without sales data"); eq(SN.Pending().days, nil, "no sales data: no warning")
  SN.CancelPurchase()

  -- the confirmation window carries it when the quote asks for one
  reset()
  AHLEDGER_DB.settings.sniperAsk = "always"
  rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 } }
  perDay[100] = 10
  hit = scan(100, true)
  SN.Buy(hit, 80); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 48000)
  local ok, why, info = SN.Confirm()
  eq(ok, false, "always ask: Confirm waits for the window"); eq(why, "ask", "asks")
  eq(info.days, 8, "the window's info carries the days"); eq(info.qty, 80, "for the quantity it shows")
  SN.CancelPurchase()

  -- a single auction: the stack's units against the item's sales
  reset()
  rows[200] = { { buyoutAmount = 3000, quantity = 20, auctionID = 22 } }
  perDay[200] = 5
  hit = scan(200, false)
  SN.Buy(hit, 20); A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  p = SN.Pending()
  eq(p and p.status, "confirm", "the auction is re-checked and armed"); eq(p and p.days, 4, "20 units at 5 a day is 4 days")
  SN.CancelPurchase()

  -- a broken sales reader never blocks a buy
  reset()
  rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 } }
  DM.SalesPerDay = function() error("boom") end
  hit = scan(100, true)
  SN.Buy(hit, 80); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 48000)
  eq(SN.Pending().status, "confirm", "a failing reader: still armed"); eq(SN.Pending().days, nil, "and no warning")
  eq((SN.Confirm()), true, "and Confirm sends"); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  DM.SalesPerDay = function(id) return perDay[id] end

  -- ## Mass buy: the confirm step carries the days of the quote ------------------------------------------------------
  reset()
  perDay[2589] = 10
  MB.Start({ itemID = 2589, qty = 100, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 150 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
  local st = MB.Status()
  eq(st.step, "buy", "next: buy"); eq(st.next.days, 10, "the next purchase of 100 units is 10 days of sales")
  MB.Press(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 100, 10000)
  st = MB.Status()
  eq(st.step, "confirm", "the quote arms"); eq(st.quote.days, 10, "the quote carries the days"); eq(st.quote.qty, 100, "for all 100 units")
  eq((MB.Press()), true, "the next press confirms"); eq(calls[#calls], "confirmc:2589:100", "the whole quantity, unchanged")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")

  reset()
  perDay[2589] = 100
  MB.Start({ itemID = 2589, qty = 100, max = 110 })
  rows[2589] = { { unitPrice = 100, quantity = 150 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
  eq(MB.Status().next.days, nil, "a day of sales: no warning on the next step")
  MB.Press(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 100, 10000)
  eq(MB.Status().quote.days, nil, "a day of sales: no warning on the quote")
  MB.Stop()

  DM.SalesPerDay = realPerDay
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  for _, k in ipairs(names) do rawset(_G, k, saved[k]) end
end

-- Tests for the Sniper buy guards (FAL-293): the pure afford, cap, bag-space and ask decisions, then the engine with a
-- mocked AH, gold and bags. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SN = A.Sniper

  -- ## Pure decisions ------------------------------------------------------------------------------
  eq((SN.CanAfford(1000, 1000, 0)), true, "afford: exactly the gold on hand")
  eq((SN.CanAfford(1001, 1000, 0)), false, "afford: one copper short")
  eq((SN.CanAfford(900, 1000, 100)), true, "afford: leaves exactly the reserve")
  eq((SN.CanAfford(901, 1000, 100)), false, "afford: dips into the reserve")
  local ok, why = SN.CanAfford(901, 1000, 100)
  eq(why:find("keep", 1, true) ~= nil, true, "afford: the reason names the amount kept back")
  eq((SN.CanAfford(5000, nil, 100)), false, "afford: unknown gold blocks the buy")
  eq((SN.CanAfford(5000, 100, nil)), false, "afford: no reserve given counts as none")

  eq((SN.WithinCap(5000, nil)), true, "cap: nil is no cap")
  eq((SN.WithinCap(5000, 0)), true, "cap: 0 is no cap")
  eq((SN.WithinCap(5000, 5000)), true, "cap: exactly the cap")
  ok, why = SN.WithinCap(5001, 5000)
  eq(ok, false, "cap: one copper over"); eq(type(why), "string", "cap: says why")

  eq(SN.StacksNeeded(100, 20, 0), 5, "stacks: 100 in stacks of 20")
  eq(SN.StacksNeeded(101, 20, 0), 6, "stacks: a part stack needs a slot")
  eq(SN.StacksNeeded(100, 20, 30), 4, "stacks: partial stacks in the bags take 30 units")
  eq(SN.StacksNeeded(10, 20, 10), 0, "stacks: the partial stacks take it all")
  eq(SN.StacksNeeded(3, 3, 0), 1, "stacks: a single auction is one stack")
  eq((SN.FitsBags(100, 20, 5, 0)), true, "bags: 5 stacks into 5 free slots")
  ok, why = SN.FitsBags(100, 20, 4, 0)
  eq(ok, false, "bags: 5 stacks do not fit 4 slots"); eq(why:find("5", 1, true) ~= nil, true, "bags: the reason names the slots needed")
  eq((SN.FitsBags(100, 20, 4, 20)), true, "bags: partial stacks make it fit")
  eq((SN.FitsBags(1, 1, 0, 0)), false, "bags: a full bag takes nothing")
  eq((SN.FitsBags(100, 20, nil, 0)), true, "bags: unknown space does not block")

  eq(SN.AskReason("always", 0, 1, 1), "always", "ask: always")
  eq(SN.AskReason("above", 1000, 1000, 1), nil, "ask above: exactly the amount does not ask")
  eq(SN.AskReason("above", 1000, 1001, 1), "above", "ask above: over the amount")
  eq(SN.AskReason("rise", 1000, 3000, 3000), nil, "ask on rise: the scan's price does not ask")
  eq(SN.AskReason("rise", 1000, 3001, 3000), "rise", "ask on rise: dearer than the scan")
  eq(SN.AskReason("rise", 1000, 3001, nil), nil, "ask on rise: no scan price known")

  -- ## Settings --------------------------------------------------------------------------------------
  fresh()
  eq(SN.AffordOn(), true, "default: afford check on"); eq(SN.BagCheckOn(), true, "default: bag check on")
  eq(SN.Reserve(), 0, "default: nothing kept back"); eq(SN.SpendCap(), nil, "default: no cap")
  eq(SN.AskMode(), "rise", "default: ask when the price went up"); eq(SN.AskAbove(), SN.DEFAULT_ASK_ABOVE, "default: ask above 100g")
  local st = AHLEDGER_DB.settings
  st.sniperAfford, st.sniperBagCheck, st.sniperReserve, st.sniperSpendCap = false, false, 500, 0
  eq(SN.AffordOn(), false, "afford check off"); eq(SN.BagCheckOn(), false, "bag check off")
  eq(SN.Reserve(), 500, "reserve read"); eq(SN.SpendCap(), nil, "a cap of 0 is off")
  st.sniperAsk, st.sniperReserve, st.sniperSpendCap = "nonsense", "x", -5
  eq(SN.AskMode(), "rise", "an unknown ask mode falls back"); eq(SN.Reserve(), 0, "a junk reserve is none"); eq(SN.SpendCap(), nil, "a junk cap is off")

  -- ## The engine with gold, bags and the AH mocked ------------------------------------------------------
  local names = { "C_AuctionHouse", "Enum", "C_Container", "C_Item", "GetMoney", "time", "NUM_BAG_SLOTS" }
  local saved = {}
  for _, k in ipairs(names) do saved[k] = rawget(_G, k) end
  local clock, gold = NOW, 1000000
  time = function() return clock end
  GetMoney = function() return gold end
  local calls, rows = {}, {}
  local function ncalls(prefix) local n = 0; for _, c in ipairs(calls) do if c:find(prefix, 1, true) == 1 then n = n + 1 end end; return n end
  C_AuctionHouse = {
    MakeItemKey = function(id) return { itemID = id } end,
    SendSearchQuery = function() end,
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
  -- bags: free slots per bag (family 0), and the stacks held of item 100
  NUM_BAG_SLOTS = 1
  local free, held = { [0] = 10, [1] = 10 }, {}
  C_Container = {
    GetContainerNumFreeSlots = function(bag) return free[bag] or 0, 0 end,
    GetContainerNumSlots = function() return 16 end,
    GetContainerItemInfo = function(bag, slot) local h = held[bag .. ":" .. slot]; return h and { itemID = h[1], stackCount = h[2] } or nil end,
  }
  C_Item = { GetItemMaxStackSizeByID = function() return 20 end }
  local values = { [100] = 1000, [200] = 5000 }
  local function reset()
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
    A.Events.Dispatch("COMMODITY_PURCHASE_FAILED") -- settles a purchase an earlier test left sent
    fresh(); calls, rows = {}, {}
    gold, free, held = 1000000, { [0] = 10, [1] = 10 }, {}
    A.Events.Dispatch("AUCTION_HOUSE_SHOW")
    SN.SetValueProvider(function(id) return values[id] end)
    SN.Add(100, { pct = 0.7 }); SN.Add(200, { pct = 0.7 }) -- thresholds 700 and 3500
  end
  local function scan(id, commodity)
    SN.Start({ id }); SN.Step()
    if commodity then A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", id)
    else A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id }) end
    return SN.Hits()[1]
  end
  local function commodityHit() rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 } }; return scan(100, true) end

  -- afford: blocked before anything is started
  reset()
  local hit = commodityHit()
  gold = 100 * 600 - 1
  local bok, bwhy, kind = SN.Buy(hit, 100)
  eq(bok, false, "buy above the gold on hand is blocked"); eq(kind, "afford", "kind afford"); eq(#calls, 0, "no purchase API call")
  eq(SN.Pending(), nil, "nothing pending")
  gold = nil
  bok, bwhy, kind = SN.Buy(hit, 100)
  eq(bok, false, "no buy when the wallet can't be read"); eq(kind, "wallet", "unreadable gold is not a listing price block")
  eq(#calls, 0, "the unreadable wallet does not start a purchase")
  gold = 100 * 600
  eq((SN.Buy(hit, 100)), true, "exactly the gold on hand starts"); SN.CancelPurchase()
  AHLEDGER_DB.settings.sniperReserve = 1000
  bok, bwhy, kind = SN.Buy(hit, 100)
  eq(bok, false, "the reserve is kept back"); eq(kind, "afford", "kind afford with a reserve")
  eq(SN.Budget(), 100 * 600 - 1000, "the buy list budget is the gold less the reserve")
  AHLEDGER_DB.settings.sniperAfford = false
  eq((SN.Buy(hit, 100)), false, "a reserve still blocks the buy with the afford check off")
  eq(SN.Budget(), 100 * 600 - 1000, "the buy list still keeps the reserve")
  AHLEDGER_DB.settings.sniperReserve = nil
  gold = nil
  eq((SN.Buy(hit, 100)), true, "afford check off and no reserve: an unreadable wallet does not block"); SN.CancelPurchase()
  AHLEDGER_DB.settings.sniperBudget = 777
  AHLEDGER_DB.settings.sniperAfford = true
  eq(SN.Budget(), 777, "a typed budget is used as it is")

  -- cap per purchase
  reset()
  hit = commodityHit()
  AHLEDGER_DB.settings.sniperSpendCap = 100 * 600 - 1
  bok, bwhy, kind = SN.Buy(hit, 100)
  eq(bok, false, "buy over the cap is blocked"); eq(kind, "cap", "kind cap"); eq(#calls, 0, "no purchase API call over the cap")
  eq((SN.Buy(hit, 99)), true, "fewer units fit the cap"); SN.CancelPurchase()
  AHLEDGER_DB.settings.sniperSpendCap = nil
  eq((SN.Buy(hit, 100)), true, "no cap: starts"); SN.CancelPurchase()
  -- the quote decides too: a quote over the cap is refused and its purchase cancelled
  AHLEDGER_DB.settings.sniperSpendCap = 100 * 600 + 100
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 650, 65000)
  eq(SN.Pending().status, "refused", "a quote over the cap is refused"); eq(SN.Pending().offer, nil, "and not offered")
  eq(calls[#calls], "cancelc", "the quote is cancelled"); eq(ncalls("confirmc"), 0, "never confirmed")
  eq(SN.Confirm(), false, "confirm of a refused quote does nothing"); SN.CancelPurchase()
  -- Buy next skips a listing the cap rules out, so the next press takes the next one
  reset()
  rows[100] = { { unitPrice = 600, quantity = 100, auctionID = 11 }, { unitPrice = 650, quantity = 2, auctionID = 12 } }
  scan(100, true)
  AHLEDGER_DB.settings.sniperSpendCap = 2 * 650
  local n = #SN.Hits()
  bok, bwhy = SN.BuyPress()
  eq(bok, false, "Buy next on a listing over the cap fails"); eq(bwhy:find("listing skipped", 1, true) ~= nil, true, "and says it skipped it")
  eq(#SN.Hits(), n - 1, "the listing left the results"); eq(#calls, 0, "nothing started")

  -- bags
  reset()
  hit = commodityHit() -- 100 units = 5 stacks of 20
  free = { [0] = 2, [1] = 2 }
  bok, bwhy, kind = SN.Buy(hit, 100)
  eq(bok, false, "5 stacks into 4 free slots is blocked"); eq(kind, "bags", "kind bags"); eq(#calls, 0, "no purchase API call with full bags")
  held["0:1"] = { 100, 10 }; held["1:3"] = { 100, 15 } -- partial stacks of the item: room for 10 + 5 units
  held["1:4"] = { 999, 5 }                              -- another item's stack
  bok, bwhy, kind = SN.Buy(hit, 100)
  eq(bok, false, "room for 15 units: 85 units still need 5 stacks"); eq(kind, "bags", "still bags")
  eq((SN.Buy(hit, 60)), true, "60 units: 45 left after the partial stacks, 3 stacks fit"); SN.CancelPurchase()
  free = { [0] = 0, [1] = 0 }
  eq((SN.Buy(hit, 10)), true, "10 units fit the partial stacks of a full bag"); SN.CancelPurchase()
  eq((SN.Buy(hit, 16)), false, "16 units do not")
  free = { [0] = 0, [1] = 0 }; AHLEDGER_DB.settings.sniperBagCheck = false
  eq((SN.Buy(hit, 100)), true, "bag check off: starts"); SN.CancelPurchase()
  AHLEDGER_DB.settings.sniperBagCheck = true
  C_Container.GetContainerNumFreeSlots = nil
  eq((SN.Buy(hit, 100)), true, "bag space unknown: not blocked"); SN.CancelPurchase()
  C_Container.GetContainerNumFreeSlots = function(bag) return free[bag] or 0, 0 end
  -- a free slot in a profession bag does not take general goods
  C_Container.GetContainerNumFreeSlots = function(bag) return bag == 0 and 0 or 50, bag == 0 and 0 or 1 end
  eq((SN.Buy(hit, 100)), false, "free slots of a profession bag do not count")
  C_Container.GetContainerNumFreeSlots = function(bag) return free[bag] or 0, 0 end
  -- a single auction is one stack: one free slot is enough, none is not
  reset()
  rows[200] = { { buyoutAmount = 3000, quantity = 3, auctionID = 22 } }
  hit = scan(200, false)
  free = { [0] = 0, [1] = 0 }
  bok, bwhy, kind = SN.Buy(hit, 3)
  eq(bok, false, "an auction does not fit full bags"); eq(kind, "bags", "kind bags for an auction")
  free = { [0] = 0, [1] = 1 }
  eq((SN.Buy(hit, 3)), true, "an auction needs one slot"); SN.CancelPurchase()
  free = { [0] = 0, [1] = 0 }
  eq(#calls == 0 or calls[#calls]:find("bid", 1, true) == nil, true, "no bid sent by a start")

  -- ask before paying (default: only when the price went up); never sent without the player's OK
  reset()
  hit = commodityHit() -- scan price 600 a unit, 100 units: 60000
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 60000)
  eq(SN.Pending().armed, true, "quote at the scan's price arms")
  eq(SN.AskInfo(), nil, "the same price does not ask")
  eq((SN.Confirm()), true, "so Confirm sends"); eq(ncalls("confirmc"), 1, "one confirm")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  reset()
  hit = commodityHit()
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 650, 65000) -- dearer than the scan, within the threshold
  eq(SN.Pending().armed, true, "a dearer quote within the threshold arms")
  local info = SN.AskInfo()
  eq(info ~= nil and info.reason, "rise", "a dearer quote asks"); eq(info.totalPrice, 65000, "the ask holds the total"); eq(info.wasTotal, 60000, "and the scan's price")
  local cok, cwhy, cinfo = SN.Confirm()
  eq(cok, false, "Confirm without OK sends nothing"); eq(cwhy, "ask", "it asks"); eq(cinfo.totalPrice, 65000, "with the quoted total")
  eq(ncalls("confirmc"), 0, "no purchase sent")
  cok, cwhy = SN.Confirm({ totalPrice = 65000 }); eq(cok, false, "matching copper alone does not approve a quote"); eq(cwhy, "ask", "asks again"); eq(ncalls("confirmc"), 0, "nothing sent")
  A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 660, 66000) -- the quote moves while the window is open
  cok, cwhy = SN.Confirm(info); eq(cok, false, "an OK for the old quote does not buy the new one"); eq(cwhy, "ask", "asks again at the new total"); eq(ncalls("confirmc"), 0, "nothing sent")
  cok = SN.Confirm(SN.AskInfo()); eq(cok, true, "the OK for the current total sends"); eq(ncalls("confirmc"), 1, "one confirm"); eq(calls[#calls], "confirmc:100:100", "at the quoted units")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  -- ask above an amount
  reset()
  AHLEDGER_DB.settings.sniperAsk, AHLEDGER_DB.settings.sniperAskAbove = "above", 60000
  hit = commodityHit()
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 60000)
  eq(SN.AskInfo(), nil, "at the amount: no ask"); eq((SN.Confirm()), true, "sent"); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 601, 60100)
  eq(SN.AskInfo().reason, "above", "over the amount: ask"); eq((SN.Confirm()), false, "not sent"); SN.CancelPurchase()
  -- always
  AHLEDGER_DB.settings.sniperAsk = "always"
  SN.Buy(hit, 1); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 600)
  eq(SN.AskInfo().reason, "always", "always asks"); eq(select(2, SN.Confirm()), "ask", "Confirm asks"); eq(SN.Confirm(SN.AskInfo()), true, "OK sends")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  -- Buy next: the second press asks, it does not buy
  reset()
  hit = commodityHit()
  SN.BuyPress(); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 650, 65000)
  bok, bwhy = SN.BuyPress(); eq(bok, false, "Buy next on a quote that asks"); eq(bwhy, "ask", "returns ask"); eq(ncalls("confirmc"), 0, "sends nothing")
  SN.CancelPurchase()
  -- a single auction asks too (the re-check is dearer than the scan: the scan's buyout was lower)
  reset()
  rows[200] = { { buyoutAmount = 3000, quantity = 1, auctionID = 22 } }
  hit = scan(200, false)
  SN.Buy(hit, 1)
  rows[200] = { { buyoutAmount = 3200, quantity = 1, auctionID = 22 } }
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
  eq(SN.Pending().armed, true, "re-check within the threshold arms")
  eq(SN.AskInfo().reason, "rise", "a dearer auction asks"); eq(select(2, SN.Confirm()), "ask", "Confirm asks")
  eq(ncalls("bid"), 0, "no bid sent"); eq(SN.Confirm(SN.AskInfo()), true, "the OK sends"); eq(calls[#calls], "bid:22:3200", "the bid at the re-checked buyout")

  -- a price above the threshold is offered at the new price, bought only on the player's press
  reset()
  hit = commodityHit() -- threshold 700 a unit
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 800, 80000)
  local p = SN.Pending()
  eq(p.status, "refused", "above the threshold: refused"); eq(p.why, "price", "because of the price"); eq(p.offer, true, "and offered")
  eq(ncalls("cancelc"), 0, "the quote stays open for the offer")
  info = SN.AskInfo(); eq(info.reason, "price", "the ask is about the new price"); eq(info.totalPrice, 80000, "the new total"); eq(info.wasTotal, 60000, "the scan's total")
  cok, cwhy = SN.Confirm(); eq(cok, false, "Confirm sends nothing"); eq(cwhy, "ask", "asks"); eq(ncalls("confirmc"), 0, "nothing sent")
  cok, cwhy = SN.BuyPress(); eq(cwhy, "ask", "Buy next asks too"); eq(ncalls("confirmc"), 0, "nothing sent")
  cok = SN.Confirm(info); eq(cok, true, "the player's OK buys at the new price"); eq(calls[#calls], "confirmc:100:100", "confirmed")
  eq(SN.Pending().status, "sent", "sent")
  A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
  -- the offer is dropped by Cancel, and a guard still holds at the new price
  hit = commodityHit()
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 800, 80000)
  eq(SN.Confirm(info), false, "an earlier purchase's approval does not pay the same total again")
  eq(SN.CancelPurchase(), true, "Cancel drops the offer"); eq(calls[#calls], "cancelc", "and the quote"); eq(SN.Pending(), nil, "nothing pending")
  AHLEDGER_DB.settings.sniperSpendCap = 70000
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 800, 80000)
  eq(SN.Pending().offer, nil, "a new price over the cap is not offered"); eq(SN.AskInfo(), nil, "no ask")
  eq(SN.Confirm(info), false, "even an OK does not buy it"); SN.CancelPurchase()
  AHLEDGER_DB.settings.sniperSpendCap = nil
  -- gold spent between the quote and the press
  calls = {}
  SN.Buy(hit, 100); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 60000)
  AHLEDGER_DB.settings.sniperAsk = "above"
  gold = 100
  bok, bwhy, kind = SN.Confirm()
  eq(bok, false, "Confirm re-checks the gold"); eq(kind, "afford", "afford"); eq(ncalls("confirmc"), 0, "nothing sent")
  SN.CancelPurchase()

  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  for _, k in ipairs(names) do rawset(_G, k, saved[k]) end
end

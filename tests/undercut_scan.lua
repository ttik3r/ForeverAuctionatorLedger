-- Tests for Source/Ledger/UndercutScan.lua (FAL-474). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local US = A.UndercutScan
  local savedAH, savedEnum, savedGetTime = C_AuctionHouse, Enum, GetTime
  local clock = 1000
  GetTime = function() return clock end
  local calls, throttledNow, items, comms, cancellable = {}, false, {}, {}, {}
  -- items["id:ilvl:suffix"] = result rows of that search; comms[id] = commodity rows
  C_AuctionHouse = {
    MakeItemKey = function(id, ilvl, suffix) return { itemID = id, itemLevel = ilvl or 0, itemSuffix = suffix or 0 } end,
    SendSearchQuery = function(key) calls[#calls + 1] = "search:" .. US.VariantKey(key.itemID, key.itemLevel, key.itemSuffix) end,
    IsThrottledMessageSystemReady = function() return not throttledNow end,
    GetNumCommoditySearchResults = function(id) return #(comms[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return comms[id][i] end,
    GetNumItemSearchResults = function(key) return #(items[US.VariantKey(key.itemID, key.itemLevel, key.itemSuffix)] or {}) end,
    GetItemSearchResultInfo = function(key, i) return items[US.VariantKey(key.itemID, key.itemLevel, key.itemSuffix)][i] end,
    CanCancelAuction = function(id) return cancellable[id] ~= false end,
    CancelAuction = function(id) calls[#calls + 1] = "cancel:" .. id end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  local function reset() close(); fresh(); US.Clear(); calls, throttledNow, items, comms, cancellable = {}, false, {}, {}, {} end
  local function item(id, ilvl, suffix, buyout, qty, own)
    return { itemKey = { itemID = id, itemLevel = ilvl, itemSuffix = suffix }, buyoutAmount = buyout, quantity = qty or 1,
      auctionID = math.random(1000000), owners = { own and "player" or "Seller" }, containsOwnerItem = own or false }
  end
  local function answer(id, ilvl, suffix) A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id, itemLevel = ilvl, itemSuffix = suffix }) end

  -- the report: suffix gear priced against its own suffix, not the cheapest of any suffix
  reset()
  local whale = { auctionID = 1, itemID = 100, ilvl = 30, suffix = 7, unit = 53500, qty = 1 }
  local whale2 = { auctionID = 2, itemID = 100, ilvl = 30, suffix = 7, unit = 60000, qty = 1 }
  local boots = { auctionID = 3, itemID = 200, ilvl = 40, suffix = 9, unit = 20000, qty = 1 }
  local old = { auctionID = 4, itemID = 300, unit = 500, qty = 1 } -- a snapshot from before the variant was kept
  local rows = { whale, whale2, boots, old }
  local ok, why = US.Press(rows); eq(ok, false, "AH closed: no search"); eq(why, "closed", "closed reason"); eq(#calls, 0, "nothing sent closed")
  open()
  eq(US.Verdict(whale), nil, "before a scan: not checked")
  ok, why = US.Press(rows)
  eq(ok, true, "first press searches"); eq(calls[1], "search:100:30:7", "the search carries the item level and suffix")
  eq(US.Status().total, 2, "one search per variant: the two whale auctions share one, the old row is left out")
  ok, why = US.Press(rows); eq(ok, false, "second press waits"); eq(why, "waiting", "waiting reason"); eq(#calls, 1, "still one search")
  items["100:30:7"] = { item(100, 30, 3, 9500), item(100, 25, 7, 9000), item(100, 30, 7, 54000), item(100, 30, 7, 53500, 1, true),
    { itemKey = { itemID = 100, itemLevel = 30, itemSuffix = 7 }, quantity = 1, auctionID = 9, owners = { "Bidder" } } }
  answer(100, 30, 7)
  local v = US.Verdict(whale)
  eq(v and v.status, "lowest", "other suffixes and levels, own rows and bid-only rows don't count")
  v = US.Verdict(whale2)
  eq(v and v.status, "undercut", "the dearer copy of the same variant is undercut"); eq(v and v.under, 6000, "by the cheapest other seller")
  eq(v and v.ahead, 1, "one unit ahead"); eq(v and v.t, NOW, "checked now")
  ok = US.Press(rows); eq(ok, true, "next press: the boots"); eq(calls[2], "search:200:40:9", "boots search")
  items["200:40:9"] = { item(200, 40, 9, 60000, 4), item(200, 40, 9, 40000, 2), item(200, 40, 9, 25000) }
  answer(200, 40, 9)
  v = US.Verdict(boots)
  eq(v.status, "undercut", "boots undercut"); eq(v.ahead, 4, "an equal price is not ahead"); eq(v.under, 5000, "boots under")
  eq(US.Verdict(old), nil, "the old row stays not checked")
  eq(US.Status().done, true, "the last answer ends the scan"); eq(US.Status().running, false, "not running once done")
  -- a repost is judged against what the scan saw
  eq(US.Verdict({ itemID = 200, ilvl = 40, suffix = 9, unit = 14000 }).status, "lowest", "a cheaper repost is lowest")

  -- Cancel undercut: the largest undercut first, one per press, never an auction with a bid or one the client refuses
  boots.bid = true
  local target = US.CancelTarget(rows); eq(target and target.auctionID, 2, "the boots have a bid: the whale copy is next")
  boots.bid = nil
  target = US.CancelTarget(rows); eq(target and target.auctionID, 2, "6000 under beats 5000")
  cancellable[2] = false
  target = US.CancelTarget(rows); eq(target and target.auctionID, 3, "a refused auction is skipped")
  cancellable[2] = nil
  ok = US.CancelNext(rows); eq(ok, true, "cancel sent"); eq(calls[#calls], "cancel:2", "one CancelAuction call")
  local n = #calls
  ok = US.CancelNext(rows); eq(calls[#calls], "cancel:3", "the next press cancels the next one, not the one just sent"); eq(#calls, n + 1, "one call per press")
  eq((US.CancelNext({ whale, old })), false, "nothing undercut: nothing cancelled")
  close(); eq((US.CancelNext(rows)), false, "AH closed: nothing cancelled"); open()

  -- commodities: only other sellers' units
  reset(); open()
  local herb = { auctionID = 5, itemID = 400, ilvl = 0, suffix = 0, unit = 100, qty = 20 }
  US.Press({ herb })
  comms[400] = { { unitPrice = 90, quantity = 5, numOwnerItems = 5 }, { unitPrice = 95, quantity = 10, numOwnerItems = 4 },
    { unitPrice = 100, quantity = 50, numOwnerItems = 0 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 400)
  v = US.Verdict(herb); eq(v.status, "undercut", "commodity undercut"); eq(v.ahead, 6, "own units left out"); eq(v.under, 5, "cheapest other unit")

  -- results of another search are not ours
  reset(); open()
  US.Press({ whale })
  items["999:0:0"] = { item(999, 0, 0, 1) }
  answer(999, 0, 0)
  eq(US.Status().awaiting, true, "another item's results leave the wait")

  -- throttle, timeout, browse failure
  reset(); open()
  throttledNow = true
  ok, why = US.Press({ whale, boots }); eq(ok, false, "throttled"); eq(why, "throttled", "throttled reason"); eq(#calls, 0, "no search throttled")
  throttledNow = false
  ok, why = US.Press({ whale, boots }); eq(why, "throttled", "the flag holds until the ready event")
  A.Events.Dispatch("AUCTION_HOUSE_THROTTLED_SYSTEM_READY")
  ok = US.Press({ whale, boots }); eq(ok, true, "searches after the ready event")
  clock = clock + 20
  ok = US.Press({ whale, boots }); eq(ok, true, "an unanswered search times out to the next variant"); eq(calls[2], "search:200:40:9", "boots searched")
  eq(US.Status().failed, 1, "timeout counted")
  A.Events.Dispatch("AUCTION_HOUSE_BROWSE_FAILURE")
  eq(US.Status().awaiting, false, "browse failure frees the wait"); eq(US.Status().failed, 2, "failure counted")

  -- a new scan after a finished one; the AH closing stops a running one but keeps what it saw
  reset(); open()
  US.Press({ boots }); items["200:40:9"] = { item(200, 40, 9, 1) }; answer(200, 40, 9)
  eq(US.Status().done, true, "done before rescan")
  ok = US.Press({ boots }); eq(ok, true, "a press after done starts again"); eq(#calls, 2, "rescan sent")
  close()
  eq(US.Status().running, false, "closed: not running"); eq(US.Verdict(boots).status, "undercut", "closed: verdicts kept")

  local seen
  local off = US.OnUpdate(function(kind) seen = kind end)
  open(); US.Press({ whale }); eq(seen, "progress", "a press fires progress"); off()

  reset()
  C_AuctionHouse, Enum, GetTime = savedAH, savedEnum, savedGetTime
end

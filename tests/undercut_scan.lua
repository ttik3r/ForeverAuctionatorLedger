-- Tests for Source/Ledger/UndercutScan.lua (AGB-474). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local US = A.UndercutScan
  local savedAH, savedEnum, savedGetTime = C_AuctionHouse, Enum, GetTime
  local clock = 1000
  GetTime = function() return clock end
  local calls, throttledNow, items, comms, cancellable, owned = {}, false, {}, {}, {}, {}
  -- owned = what GetOwnedAuctions() lists now (the live check before a cancel)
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
    GetOwnedAuctions = function() return owned end,
  }
  Enum = { AuctionHouseSortOrder = { Price = 4 } }
  local function open() A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
  local function close() A.Events.Dispatch("AUCTION_HOUSE_CLOSED") end
  local function reset()
    close(); fresh(); US.Clear(); calls, throttledNow, items, comms, cancellable, owned = {}, false, {}, {}, {}, {}
  end
  -- a row's auction as GetOwnedAuctions() lists it, with fields patched
  local function liveOf(r, patch)
    local e = { auctionID = r.auctionID, itemKey = { itemID = r.itemID, itemLevel = r.ilvl, itemSuffix = r.suffix },
      quantity = r.qty, buyoutAmount = r.buyout, status = 0 }
    for k, v in pairs(patch or {}) do e[k] = v end
    return e
  end
  local function item(id, ilvl, suffix, buyout, qty, own)
    return { itemKey = { itemID = id, itemLevel = ilvl, itemSuffix = suffix }, buyoutAmount = buyout, quantity = qty or 1,
      auctionID = math.random(1000000), owners = { own and "player" or "Seller" }, containsOwnerItem = own or false }
  end
  local function answer(id, ilvl, suffix) A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id, itemLevel = ilvl, itemSuffix = suffix }) end

  -- the report: suffix gear priced against its own suffix, not the cheapest of any suffix
  reset()
  local whale = { auctionID = 1, itemID = 100, ilvl = 30, suffix = 7, unit = 53500, qty = 1, buyout = 53500 }
  local whale2 = { auctionID = 2, itemID = 100, ilvl = 30, suffix = 7, unit = 60000, qty = 1, buyout = 60000 }
  local boots = { auctionID = 3, itemID = 200, ilvl = 40, suffix = 9, unit = 20000, qty = 1, buyout = 20000 }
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
  -- Matched (AGB-659): nobody cheaper, other sellers at the very same price; it is never the one to cancel
  local tie = { auctionID = 6, itemID = 200, ilvl = 40, suffix = 9, unit = 15000, qty = 1, buyout = 15000 }
  v = US.Verdict(tie)
  eq(v.status, "matched", "tied at the lowest is matched"); eq(v.tied, 4, "the other sellers' units at that price")
  eq(v.ahead, 0, "matched: none ahead"); eq(v.cheapest, 15000, "matched: the cheapest is its own price")
  eq(US.CancelTarget({ tie }), nil, "a matched auction is never the one Cancel undercut picks")

  -- Cancel undercut: the largest undercut first, one per press, never an auction with a bid or one the client refuses
  owned = { liveOf(whale), liveOf(whale2), liveOf(boots) }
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

  -- the live check: CancelAuction only for an auction GetOwnedAuctions() still lists as the snapshot saw it
  reset(); open()
  local function copy(id) return { auctionID = id, itemID = 100, ilvl = 30, suffix = 7, unit = 60000, qty = 1, buyout = 60000 } end
  local bidNow, moreNow, dearerNow, goneNow, fine = copy(11), copy(12), copy(13), copy(14), copy(15)
  local live5 = { bidNow, moreNow, dearerNow, goneNow, fine }
  US.Press(live5)
  items["100:30:7"] = { item(100, 30, 7, 50000) }
  answer(100, 30, 7)
  owned = { liveOf(bidNow, { bidder = "Player-1-0001" }), liveOf(moreNow, { quantity = 2 }), liveOf(dearerNow, { buyoutAmount = 70000 }),
    liveOf(fine) }
  ok, why = US.CancelNext(live5); eq(ok, false, "a bid after the snapshot: refused"); eq(why, "changed", "bid reason")
  ok, why = US.CancelNext(live5); eq(why, "changed", "a changed count: refused")
  ok, why = US.CancelNext(live5); eq(why, "changed", "a changed buyout: refused")
  ok, why = US.CancelNext(live5); eq(why, "gone", "no longer in the live list: refused")
  eq(#calls, 1, "no CancelAuction for any refused auction (the one call is the search)")
  ok = US.CancelNext(live5); eq(ok, true, "the unchanged one is cancelled"); eq(calls[#calls], "cancel:15", "its CancelAuction")
  eq(US.CancelTarget(live5), nil, "refused rows stay skipped")
  US.Press(live5); eq(US.CancelTarget(live5) ~= nil, true, "a new scan gives refused rows a new look")
  items["100:30:7"] = { item(100, 30, 7, 50000) }; answer(100, 30, 7)
  -- fail closed: no live list, CanCancelAuction missing or failing, an old result
  owned = nil
  local nc = #calls
  ok, why = US.CancelNext({ copy(21) }); eq(why, "missing", "no live list: refused"); eq(#calls, nc, "nothing sent")
  owned = { liveOf(copy(22)) }
  local can = C_AuctionHouse.CanCancelAuction
  C_AuctionHouse.CanCancelAuction = nil
  eq(US.CancelTarget({ copy(22) }), nil, "CanCancelAuction missing: nothing to cancel")
  C_AuctionHouse.CanCancelAuction = function() error("boom") end
  eq(US.CancelTarget({ copy(22) }), nil, "CanCancelAuction failing: nothing to cancel")
  C_AuctionHouse.CanCancelAuction = can
  eq(US.CancelTarget({ copy(22) }) ~= nil, true, "with the client's yes it is the target")
  local savedTime = time
  time = function() return NOW + US.RESULT_MAX_AGE + 1 end
  eq(US.CancelTarget({ copy(22) }), nil, "a scan result over 30 minutes old backs no cancel")
  time = savedTime

  -- an Undercut scan waits while a Sniper search or purchase check waits for its answer
  reset(); open()
  local snBusy = A.Sniper.Busy
  A.Sniper.Busy = function() return true end
  ok, why = US.Press({ whale }); eq(ok, false, "Sniper busy: no search"); eq(why, "sniper", "sniper reason"); eq(#calls, 0, "nothing sent")
  A.Sniper.Busy = snBusy
  ok = US.Press({ whale }); eq(ok, true, "searches once the Sniper is done")
  eq(US.Busy(), true, "its search waits: busy (the Sniper holds its searches)")
  clock = clock + US.SEARCH_TIMEOUT
  eq(US.Busy(), false, "an unanswered search past the timeout holds nothing")

  -- commodities: only other sellers' units
  reset(); open()
  local herb = { auctionID = 5, itemID = 400, ilvl = 0, suffix = 0, unit = 100, qty = 20 }
  US.Press({ herb })
  comms[400] = { { unitPrice = 90, quantity = 5, numOwnerItems = 5 }, { unitPrice = 95, quantity = 10, numOwnerItems = 4 },
    { unitPrice = 100, quantity = 50, numOwnerItems = 0 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 400)
  v = US.Verdict(herb); eq(v.status, "undercut", "commodity undercut"); eq(v.ahead, 6, "own units left out"); eq(v.under, 5, "cheapest other unit")
  herb.unit = 95
  v = US.Verdict(herb); eq(v.status, "matched", "commodity tie is matched"); eq(v.tied, 6, "matched: own units at that price left out")
  herb.unit = 90
  eq(US.Verdict(herb).status, "lowest", "only own units at that price: lowest")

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
  eq(US.Status().done, true, "a failure on the last variant ends the scan: the button says Rescan, not Scan 2/2")

  -- a new scan after a finished one; the AH closing stops a running one but keeps what it saw
  reset(); open()
  US.Press({ boots }); items["200:40:9"] = { item(200, 40, 9, 1) }; answer(200, 40, 9)
  eq(US.Status().done, true, "done before rescan")
  ok = US.Press({ boots }); eq(ok, true, "a press after done starts again"); eq(#calls, 2, "rescan sent")
  close()
  eq(US.Status().running, false, "closed: not running"); eq(US.Verdict(boots).status, "undercut", "closed: verdicts kept")

  -- Leave it up (AGB-564): a skipped row is passed over until the next scan; with settings.cancelSkipsLeave on, so is every row
  -- whose advice says to leave it up; off (the default), advice changes nothing
  reset(); open()
  local function twin(id) return { auctionID = id, itemID = 100, ilvl = 30, suffix = 7, unit = 60000, qty = 1, buyout = 60000 } end
  local big, mid, small = twin(31), twin(32), twin(33)
  big.unit, big.buyout = 90000, 90000
  small.unit, small.buyout = 55000, 55000
  local trio = { small, mid, big }
  US.Press(trio); items["100:30:7"] = { item(100, 30, 7, 50000) }; answer(100, 30, 7)
  owned = { liveOf(big), liveOf(mid), liveOf(small) }
  eq(US.SkipsLeave(), false, "the setting is off by default")
  big.advice, mid.advice = { action = "leave" }, { action = "repost" }
  eq(US.CancelTarget(trio).auctionID, 31, "off: the advice changes nothing, the biggest undercut is next")
  local seenKind
  local offSkip = US.OnUpdate(function(kind) seenKind = kind end)
  US.Skip(31, true); offSkip()
  eq(seenKind, "skip", "skipping tells the panel")
  eq(US.Skipped(31), true, "the row is marked left up")
  eq(US.CancelTarget(trio).auctionID, 32, "a skipped row is passed over")
  ok, why = US.CancelNext(trio); eq(ok, true, "cancel sent"); eq(calls[#calls], "cancel:32", "the next one, never the skipped one")
  US.Skip(31, false)
  eq(US.CancelTarget(trio).auctionID, 31, "put back: it is the target again")
  A.DB.Get().settings.cancelSkipsLeave = true
  eq(US.SkipsLeave(), true, "the setting reads on")
  eq(US.CancelTarget(trio).auctionID, 33, "on: the row the advice says to leave up is passed over")
  small.advice = { action = "leave" }
  eq(US.CancelTarget(trio), nil, "on: nothing but rows better left up: no target")
  A.DB.Get().settings.cancelSkipsLeave = nil
  US.Skip(31, true)
  US.Press(trio)
  eq(US.Skipped(31), false, "a new scan clears the left-up marks")

  reset()
  local seen
  local off = US.OnUpdate(function(kind) seen = kind end)
  open(); US.Press({ whale }); eq(seen, "progress", "a press fires progress"); off()

  reset()
  C_AuctionHouse, Enum, GetTime = savedAH, savedEnum, savedGetTime
end

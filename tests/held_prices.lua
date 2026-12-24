-- AGB-385: Market.HeldPrices, the prices behind the Bags page's Stash view: today's price and the price N days ago, both
-- after the AH cut. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local M = A.Market
  local real = A.History
  local day = M.DayOf(NOW, M.Day0())
  local hist = {
    ["10"] = { { day = day - 9, low = 500 }, { day = day - 3, low = 800 }, { day = day, low = 1000 } },
    ["11"] = { { day = day - 1, low = 300 } },
    ["12"] = {},
    ["13"] = { { day = day - 40, low = 900 }, { day = day, low = 1000 } },
    ["14"] = { { day = day - 3, low = 700 } }, -- priced once, no price today
  }
  local vendorPrices = { [20] = 40, [10] = 99, [14] = 60, [16] = 0 }
  local reads = 0
  A.History = { Day0 = real and real.Day0, Stamp = function() return 1 end,
    HomePrice = function(id, key) return ({ ["10"] = 1000, ["11"] = 300 })[tostring(key or id)] end,
    VendorPrice = function(id) return vendorPrices[id] end,
    History = function(key) reads = reads + 1; return hist[tostring(key)] or {} end }
  local now, before = M.HeldPrices(NOW)
  local cut = function(v) return M.AfterCut(v) end
  eq(now(10), cut(1000), "today's price is after the cut")
  eq(now("10"), cut(1000), "a key string works too")
  eq(now(12), nil, "no price today: nil")
  eq(before(10, 1), cut(800), "a day with no price: the newest priced day before it")
  eq(before(10, 3), cut(800), "a day exactly N days ago counts")
  eq(before(10, 7), cut(500), "7 days: the newest day at or before it")
  eq(before(10, 30), nil, "nothing that old: nil")
  eq(before(11, 1), cut(300), "yesterday's price")
  eq(before(11, 3), nil, "the first price is newer than the window")
  eq(before(12, 1), nil, "no history: nil")
  eq(before(13, 7), nil, "the newest price before the window is months old: nil, not a 7d change against it")
  eq(before(10, 6), nil, "the newest price is 3 days older than asked, past HELD_STALE_DAYS: nil")
  -- AGB-475: a plain item with no Auctionator price is worth its vendor price, now and N days ago, with no AH cut
  eq(now(20), 40, "no Auctionator price: the vendor price, whole")
  eq(now("20"), 40, "a key string works for the vendor price too")
  eq(before(20, 7), 40, "no Auctionator price: the same vendor price then, so the change is 0")
  eq(now(10), cut(1000), "an item Auctionator prices keeps its Auctionator price over its vendor price")
  eq(before(10, 1), cut(800), "and its old Auctionator price")
  eq(now(14), nil, "priced once, none today: Auctionator knows it, so no vendor price")
  eq(before(14, 3), cut(700), "and its old Auctionator price stands then")
  eq(now(16), nil, "a vendor price of 0 is none")
  eq(now(15), nil, "no Auctionator price and no vendor price: nil")
  eq(before(15, 1), nil, "and nil then")
  eq(now("g:12:7"), nil, "a gear key has no vendor fallback here")
  eq(before("g:12:7", 1), nil, "nor then")
  -- Stock (Capital), the recorded net worth and Wealth's Held stock price a unit the same way (HeldValue = HeldPrices)
  local db = { candles = {} }
  for _, id in ipairs({ 15, 16, 20 }) do
    eq(M.HeldValue(tostring(id), NOW, db), now(id), "HeldValue agrees with HeldPrices for item " .. id)
  end
  eq(M.HeldValue("14", NOW, db), cut(700), "an item with a history keeps its median, not the vendor price")
  eq(M.HeldValue("20", NOW, db), 40, "a vendor-only item is worth its vendor price held")
  eq(M.HeldValue("g:12:7", NOW, db), nil, "a gear key has no vendor fallback")
  local n = reads
  before(10, 1); before(10, 7)
  eq(reads, n, "a key's history is read once per pair")
  A.History = nil
  eq(select(2, M.HeldPrices(NOW))(10, 1), nil, "without Auctionator: nil")
  A.History = real
end

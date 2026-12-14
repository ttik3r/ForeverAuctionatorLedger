-- Tests for FAL-490: the disenchant history behind the Services tab's Disenchanting helper (Destroy.History).
-- Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local D, M = A.Destroy, A.Market
  local oldFair = M.FairPrice
  local price = { [10940] = 1000, [10938] = 5000 } -- dust, essence: today's prices
  M.FairPrice = function(id) return price[id] end
  local function cut(v) return math.floor(M.AfterCut(v, "faction")) end

  fresh()
  local db = A.DB.Get()
  local H = D.History(db, nil, nil, NOW)
  eq(H.n, 0, "no disenchants"); eq(H.got, 0, "nothing got"); eq(H.now, 0, "nothing worth now"); eq(next(H.items), nil, "no items")

  db.destroys = {
    { t = NOW - 3 * 86400, method = "de", srcItemID = 100, srcQty = 1, results = { { 10940, 2 } }, char = "Hero-Realm", v = 1500 },
    { t = NOW - 2 * 86400, method = "de", srcItemID = 100, srcQty = 1, results = { { 10940, 1 }, { 10938, 1 } }, char = "Alt-Realm", v = 4000 },
    { t = NOW - 40 * 86400, method = "de", srcItemID = 200, srcQty = 1, results = { { 10938, 1 } } }, -- recorded before char and v
    { t = NOW - 86400, method = "mill", srcItemID = 2447, srcQty = 5, results = { { 39151, 2 } }, char = "Hero-Realm" },
  }
  H = D.History(db, nil, nil, NOW)
  eq(H.n, 3, "every disenchant counts, mills do not")
  eq(H.oldPriced, 1, "one cast without v is priced today")
  eq(H.got, 1500 + 4000 + cut(5000), "got: v, or today's price without it")
  eq(H.items[100].times, 2, "item disenchanted twice"); eq(H.items[100].got, 5500, "its got")
  eq(H.items[200].got, cut(5000), "an old cast's got at today's price")
  eq(H.mats[10940].qty, 3, "dust summed over casts"); eq(H.mats[10938].qty, 2, "essence summed")
  eq(H.mats[10940].now, cut(3000), "dust worth now after the cut")
  eq(H.now, cut(3000) + cut(10000), "worth now: the sum of the materials")
  eq(H.mats[39151], nil, "a mill's results are not a disenchant's materials")

  -- range: casts since startT only
  H = D.History(db, NOW - 7 * 86400, nil, NOW)
  eq(H.n, 2, "7 days: the old cast is out"); eq(H.oldPriced, 0, "no old cast in range"); eq(H.items[200], nil, "nor its item")

  -- character: only that character's casts; a cast without char counts only under every character
  H = D.History(db, nil, "Hero-Realm", NOW)
  eq(H.n, 1, "one cast by Hero"); eq(H.got, 1500, "Hero's got"); eq(H.mats[10938], nil, "Hero got no essence")
  eq(D.History(db, nil, "Nobody-Realm", NOW).n, 0, "a character without casts")

  -- a new cast whose results had no price then (char, no v) got 0: it is not an old cast valued today
  db.destroys[#db.destroys + 1] = { t = NOW - 86400, method = "de", srcItemID = 300, srcQty = 1, results = { { 10940, 1 } }, char = "Hero-Realm" }
  H = D.History(db, nil, nil, NOW)
  eq(H.n, 4, "the unpriced new cast counts"); eq(H.oldPriced, 1, "it is not priced today"); eq(H.items[300].got, 0, "its got is 0")
  eq(H.mats[10940].qty, 4, "its materials still count")
  table.remove(db.destroys)

  -- a price lookup that raises while the loot handler records a cast: the cast is kept without v
  local before = #db.destroys
  M.FairPrice = function() error("price source failed") end
  local rec = D.Record(db, NOW, "de", 400, 1, { { 10940, 1 } })
  M.FairPrice = function(id) return price[id] end
  eq(rec ~= nil and rec.v, nil, "recorded without v"); eq(#db.destroys, before + 1, "the cast is kept")
  table.remove(db.destroys)

  -- unpriced materials are worth 0 now but still counted
  price[10938] = nil
  H = D.History(db, nil, nil, NOW + 1)
  eq(H.mats[10938].qty, 2, "unpriced essence counted"); eq(H.mats[10938].now, 0, "unpriced: worth 0 now")
  eq(H.items[200].got, 0, "an old cast with no price today got 0")

  -- kept while nothing moved, built again after a new cast
  local a = D.History(db, nil, nil, NOW + 1)
  eq(a == H, true, "same inputs: the same table")
  db.destroys[#db.destroys + 1] = { t = NOW, method = "de", srcItemID = 300, srcQty = 1, results = { { 10940, 1 } }, char = "Hero-Realm", v = 900 }
  eq(D.History(db, nil, nil, NOW + 1).n, 4, "a new cast shows")

  -- Worth now is coloured only when it is at least 1% of Materials got away from it
  eq(D.WorthTone(0, 0), nil, "nothing disenchanted: no colour")
  eq(D.WorthTone(456000, 456000), nil, "the same worth: no colour")
  eq(D.WorthTone(456000, 456000 + 4559), nil, "under 1% above: no colour")
  eq(D.WorthTone(456000, 456000 - 4559), nil, "under 1% below: no colour")
  eq(D.WorthTone(456000, 456000 + 4560), "green", "1% above: green")
  eq(D.WorthTone(456000, 456000 - 4560), "red", "1% below: red")
  eq(D.WorthTone(0, 100), "green", "worth now with nothing got: green")

  M.FairPrice = oldFair
end

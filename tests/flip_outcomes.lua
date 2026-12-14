-- Tests for AHL-77 (learn from your own flips): Sniper purchase tags (Ledger/Sniper.lua + Recorder/Purchase.lua),
-- Ledger/Outcomes.lua, the Trust "record" check and the calibration buckets.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local O, T, SN, P, DAY = A.Outcomes, A.Trust, A.Sniper, A.Purchase, 86400
  local T0 = NOW - 30 * DAY
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local function has(text, part) return text ~= nil and text:find(part, 1, true) ~= nil end
  local db
  local function buy(id, t, qty, price, snipe, name)
    local r = { id = A.DB.NextId(), t = t, itemID = id, itemName = name or ("Item" .. tostring(id)), qty = qty, price = price,
      unit = math.floor(price / qty), char = "Hero-Realm", house = "R-A", snipe = snipe }
    db.purchases[#db.purchases + 1] = r
    return r
  end
  local function sell(id, t, qty, gross, cut)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = "Item" .. id, qty = qty, gross = gross, cut = cut,
      char = "Hero-Realm", house = "R-A" }
  end
  local function fail(id, t, lost)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = "Item" .. id, qty = 1, kind = "expired",
      depositLost = lost, char = "Hero-Realm", house = "R-A" }
  end

  -- ## Sniper purchases carry a snipe tag, others do not (simulated buy flow) --------------------------
  do
    local oldAPI, oldEnum, oldTime, oldMoney = C_AuctionHouse, Enum, time, GetMoney
    GetMoney = function() return 1000000 end
    local clock = NOW
    time = function() return clock end
    local rows = {}
    C_AuctionHouse = {
      MakeItemKey = function(id) return { itemID = id } end,
      SendSearchQuery = function() end,
      IsThrottledMessageSystemReady = function() return true end,
      GetNumCommoditySearchResults = function(id) return #(rows[id] or {}) end,
      GetCommoditySearchResultInfo = function(id, i) return rows[id][i] end,
      GetNumItemSearchResults = function(key) return #(rows[key.itemID] or {}) end,
      GetItemSearchResultInfo = function(key, i) return rows[key.itemID][i] end,
      PlaceBid = function() end,
      StartCommoditiesPurchase = function() end,
      ConfirmCommoditiesPurchase = function(id) P.RememberCommodity(id) end, -- what the hooksecurefunc does in game
      CancelCommoditiesPurchase = function() end,
    }
    Enum = { AuctionHouseSortOrder = { Price = 4 } }
    local values = { [100] = 1000, [200] = 5000, [300] = 1000 }
    local function open() A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); A.Events.Dispatch("AUCTION_HOUSE_SHOW") end
    local function scan(id, commodity)
      SN.Start({ id }); SN.Step()
      if commodity then A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", id)
      else A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = id }) end
      return SN.Hits()[1]
    end
    local function record(id, t, qty, price) return P.Record({ itemName = "Item" .. id, qty = qty or 1, price = price or 600, t = t or clock, itemID = id }) end
    fresh(); db = A.DB.Get()
    db.settings.sniperAsk = "above" -- the quotes below rise over the scan; the ask window has its own tests (sniper_safety)
    SN.SetValueProvider(function(id) return values[id] end)
    SN.Add(100, { pct = 0.7 }); SN.Add(200, { pct = 0.7 }); SN.Add(300, { pct = 0.7 })
    rows[100] = { { unitPrice = 600, quantity = 5, auctionID = 11 } }
    rows[200] = { { buyoutAmount = 3000, quantity = 1, auctionID = 22 } }
    rows[300] = { { unitPrice = 600, quantity = 5, auctionID = 33 } }

    -- commodity through Buy next (the key binding): start, quote, confirm, success, then the mail
    open()
    local hit = scan(100, true)
    eq(hit ~= nil and hit.trust ~= nil, true, "commodity hit with a trust score")
    eq((SN.BuyPress()), true, "buy next starts the commodity purchase")
    A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 3000)
    eq((SN.BuyPress()), true, "buy next confirms")
    A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    local rec = record(100, clock + 30, 5)
    local s = rec.snipe
    eq(type(s), "table", "Sniper commodity purchase carries a snipe tag")
    if s then
      eq(s.level, hit.trust.level, "tag: trust level"); eq(s.score, hit.trust.score, "tag: trust score")
      eq(s.profit, hit.estProfitUnit, "tag: expected profit per unit"); eq(s.resell, 1000, "tag: expected resell unit price")
      eq(s.cut, hit.cut, "tag: cut"); eq(s.t, clock, "tag: time of the confirm")
      local nonzero = 0
      for _, c in ipairs(hit.trust.checks) do
        if c.points ~= 0 then nonzero = nonzero + 1; eq(s.why and s.why[c.check], c.points, "tag: reason " .. c.check) end
      end
      local n = 0
      for _ in pairs(s.why or {}) do n = n + 1 end
      eq(n, nonzero, "tag: only the checks that gave points")
    end
    eq(record(100, clock + 40, 5).snipe, nil, "a tag goes to one purchase record only")

    -- single auction: Buy, re-check, Confirm (PlaceBid), ITEM_PURCHASED
    hit = scan(200, false)
    eq((SN.Buy(hit, 1)), true, "item buy starts")
    A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
    eq((SN.Confirm()), true, "item bid placed")
    A.Events.Dispatch("ITEM_PURCHASED", 200)
    rec = record(200, nil, 1, 3000)
    eq(rec.snipe ~= nil and rec.snipe.profit == hit.estProfitUnit, true, "Sniper item purchase carries a snipe tag")

    -- outside the Sniper: no tag
    A.Events.Dispatch("ITEM_PURCHASED", 300)
    eq(record(300).snipe, nil, "a purchase made outside the Sniper has no tag")
    P.RememberCommodity(100); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    eq(record(100).snipe, nil, "a manual commodity buy has no tag")

    -- a Sniper purchase cancelled before buying leaves nothing for a manual buy of the same item
    hit = scan(300, true)
    SN.Buy(hit, 5); SN.CancelPurchase()
    P.RememberCommodity(300); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    eq(record(300).snipe, nil, "cancelled Sniper purchase: the stash is dropped")
    -- price rose (refused, then cancelled): dropped too
    hit = scan(300, true)
    SN.Buy(hit, 5); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 5000, 25000)
    SN.BuyPress(); SN.CancelPurchase()
    P.RememberCommodity(300); A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    eq(record(300).snipe, nil, "refused Sniper purchase: the stash is dropped")

    -- the purchase event must follow the Sniper press within the window
    hit = scan(300, true)
    SN.Buy(hit, 5); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 3000); SN.Confirm()
    clock = clock + P.SNIPE_WINDOW + 1
    A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    eq(record(300).snipe, nil, "unmatched within the window: no tag")

    -- the mail's purchase time must be near the purchase event
    hit = scan(300, true)
    SN.Buy(hit, 5); A.Events.Dispatch("COMMODITY_PRICE_UPDATED", 600, 3000); SN.Confirm()
    A.Events.Dispatch("COMMODITY_PURCHASE_SUCCEEDED")
    eq(record(300, clock + P.SNIPE_MATCH + 60).snipe, nil, "a mail far from the purchase event takes no tag")
    eq(record(300, clock + 60).snipe ~= nil, true, "the mail near it does")

    -- a new scan drops the pending purchase's stash: a manual buy of the item right after takes no tag
    hit = scan(200, false)
    SN.Buy(hit, 1)
    SN.Start({ 300 })
    A.Events.Dispatch("ITEM_PURCHASED", 200)
    eq(record(200, nil, 1, 3000).snipe, nil, "a scan started over a pending purchase drops its stash")
    -- the server refuses a sent bid: its stash is dropped, a manual buy of the item takes no tag
    hit = scan(200, false)
    SN.Buy(hit, 1); A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
    eq((SN.Confirm()), true, "bid sent")
    A.Events.Dispatch("AUCTION_HOUSE_SHOW_ERROR", 1)
    A.Events.Dispatch("ITEM_PURCHASED", 200)
    eq(record(200, nil, 1, 3000).snipe, nil, "refused bid: the stash is dropped")
    -- a bid tag goes only to a purchase at the price that was bid
    hit = scan(200, false)
    SN.Buy(hit, 1); A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 200 })
    SN.Confirm()
    A.Events.Dispatch("ITEM_PURCHASED", 200)
    eq(record(200, nil, 1, 2500).snipe, nil, "a purchase at another price takes no bid tag")
    eq(record(200, nil, 1, 3000).snipe ~= nil, true, "the purchase at the bid's price does")

    A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
    SN.SetValueProvider(nil)
    C_AuctionHouse, Enum, time, GetMoney = oldAPI, oldEnum, oldTime, oldMoney
  end

  -- ## Outcomes per item and class, with shrinkage and stuck aging -------------------------------------
  local classes = { [1] = { 7, 9 }, [2] = { 7, 9 }, [10] = { 7, 9 }, [13] = { 7, 9 }, [11] = { 2, 1 }, [12] = { 2, 1 } }
  local function classOf(id) local c = classes[id]; if c then return c[1], c[2] end end
  local opts = { classOf = classOf }

  fresh(); db = A.DB.Get()
  buy(1, T0, 2, 200, { level = "high", profit = 50 })
  buy(1, T0 + DAY, 2, 200); buy(1, T0 + 2 * DAY, 2, 200); buy(1, T0 + 3 * DAY, 2, 200)
  fail(1, T0 + 4 * DAY, 8)                -- 2 copper lost per open lot
  sell(1, T0 + 5 * DAY, 6, 1200, 60)      -- the three oldest lots: 380 revenue, 200 cost, 2 deposit -> 178 net each
  buy(2, NOW - DAY, 3, 300)               -- too young to judge
  buy(nil, T0, 1, 100, nil, "Nameless")   -- no item id: no class
  A.Data.Changed()
  local out = O.Get(db, NOW, opts)
  local g = out.items[1]
  eq(g.lots, 4, "item lots"); eq(g.bought, 8, "units bought"); eq(g.sold, 6, "units resold")
  eq(g.stuck, 2, "open lot older than STUCK_DAYS is stuck"); eq(g.pending, 0, "nothing pending")
  near(g.share, 0.75, "resold share of settled units")
  near(g.shrunk, (6 + 3 * 2 * 0.5) / (8 + 3 * 2), "Beta prior of 3 pseudo-lots toward neutral")
  near(g.profit, 534, "realised profit"); near(g.deposits, 8, "deposits lost, resold and held lots")
  near(g.holdDays, 4, "median hold days")
  eq(g.tLots, 1, "one tagged lot"); near(g.realised, 178, "tagged realised"); near(g.expected, 100, "tagged expected")
  near(g.vs, 0.78, "realised vs expected"); near(g.vsShrunk, 0.78 / 4, "vs shrunk toward 0")
  local g2 = out.items[2]
  eq(g2.pending, 3, "young lot pending"); eq(g2.share, nil, "no share before anything settles"); near(g2.shrunk, 0.5, "neutral shrunk")
  eq(out.items["n:Nameless"] ~= nil and out.items["n:Nameless"].lots == 1, true, "name-only lot kept per item")
  local sub = out.classes["7:9"]
  eq(sub.lots, 5, "subclass lots"); eq(sub.bought, 11, "subclass units"); eq(sub.pending, 3, "subclass pending")
  near(sub.shrunk, (6 + 3 * 2.2 * 0.5) / (8 + 3 * 2.2), "subclass shrinkage by its mean lot size")
  eq(out.classes["7"].lots, 5, "class group"); eq(out.classes["7"].stuck, 2, "class stuck")
  eq(O.Get(db, NOW, opts), out, "cached")
  local later = O.Get(db, NOW + 7 * DAY, opts)
  eq(later.items[2].stuck, 3, "pending units age into stuck"); eq(later.items[2].pending, 0, "none pending later")
  buy(1, NOW, 1, 100); A.Data.Changed()
  eq(O.Get(db, NOW + 7 * DAY, opts).items[1].lots, 5, "rebuilt after a record change")

  -- A lot bought from a Disenchant-deal scan (snipe.purpose = "de") is disenchanted, never resold: it is
  -- not stuck stock and counts in no item, class or calibration group.
  fresh(); db = A.DB.Get()
  classes[14] = { 7, 9 }
  buy(14, T0, 2, 400, { level = "medium", profit = 50, purpose = "de" })
  buy(1, T0, 1, 100)
  A.Data.Changed()
  out = O.Get(db, NOW, opts)
  eq(out.items[14], nil, "DE buy: no item record")
  eq(out.classes["7:9"].lots, 1, "DE buy: not in the subclass record"); eq(out.classes["7"].stuck, 1, "DE buy: not stuck in the class")
  eq(out.deals.lots, 0, "DE buy: not a calibration deal"); eq(out.levels.medium.lots, 0, "DE buy: not in its trust level")
  classes[14] = nil

  -- ## Stock you no longer hold is not stuck (FAL-531): units bought and then used up (crafted, vendored, mailed on) were
  -- never resold, and a record that counts them as stuck reads "resold 0 of 100" for every crafter. Only the units still
  -- held (opts.heldOf; the inventory when it has any) can be stuck, taken from the newest lots first.
  fresh(); db = A.DB.Get()
  buy(40, T0, 10, 1000); buy(40, T0 + DAY, 10, 1000)      -- 20 bought, none resold
  buy(41, T0, 4, 400); buy(41, T0 + DAY, 4, 400); buy(41, T0 + 2 * DAY, 4, 400); sell(41, T0 + 5 * DAY, 4, 800, 40) -- 12 bought, 4 resold
  buy(42, T0, 5, 500, { level = "low", profit = 30 })   -- a Sniper deal, never resold
  A.Data.Changed()
  local heldNow = { [40] = 4, [41] = 0, [42] = 0 }
  local heldOpts = { classOf = classOf, heldOf = function(id) return heldNow[id] or 0 end }
  out = O.Get(db, NOW, heldOpts)
  eq(out.items[40].stuck, 4, "only the units still held are stuck")
  eq(out.items[40].bought, 20, "the units bought stay counted")
  eq(out.items[40].pending, 0, "the units used up are no pending stock either")
  near(out.items[40].share, 0, "what is held and unsold is all that counts against the share")
  eq(out.items[41].stuck, 0, "an item you hold none of has nothing stuck"); near(out.items[41].share, 1, "its resold units are its whole share")
  eq(out.levels.low.stuck, 0, "the calibration counts only held units as stuck too")
  eq(out.levels.low.bought, 5, "the calibration still counts the units bought")
  eq(O.Record(42, NOW, { db = db, classOf = classOf, heldOf = heldOpts.heldOf }).share, nil, "nothing held and nothing resold: no share to judge")
  local r42 = T.Assess((function() local ctx = T.Build({}, nil, NOW, A.Market.Day0(), nil, nil)
    ctx.record = O.Record(42, NOW, { db = db, classOf = classOf, heldOf = heldOpts.heldOf }); return ctx end)(), 500, 0.05)
  local rc
  for _, ck in ipairs(r42.checks) do if ck.check == "record" then rc = ck end end
  eq(rc and rc.status, "unknown", "a record of used-up stock is unknown, not a warning")
  eq(rc and rc.points, 0, "and takes no points")
  -- the units held are the newest ones: a lot older than STUCK_DAYS keeps its held units, a young lot stays pending
  fresh(); db = A.DB.Get()
  buy(43, T0, 10, 1000); buy(43, NOW - DAY, 10, 1000)
  A.Data.Changed()
  out = O.Get(db, NOW, { classOf = classOf, heldOf = function() return 12 end })
  eq(out.items[43].pending, 10, "the newest lot, held, is pending"); eq(out.items[43].stuck, 2, "the rest of the held units come from the older lot")
  -- without heldOf the inventory decides, and with no inventory recorded at all nothing is capped
  fresh(); db = A.DB.Get()
  buy(44, T0, 10, 1000); buy(45, T0, 10, 1000)
  A.Data.Changed()
  eq(O.Get(db, NOW, { classOf = classOf }).items[44].stuck, 10, "no inventory recorded: every unsold old unit stays stuck")
  db.inv = { ["Hero-Realm"] = { bags = { [44] = 3 }, t = {} } }
  A.Data.Changed(); A.Inventory.rev = A.Inventory.rev + 1
  out = O.Get(db, NOW, { classOf = classOf })
  eq(out.items[44].stuck, 3, "with an inventory, only the units in it are stuck"); eq(out.items[45].stuck, 0, "an item missing from it has none")
  db.inv = nil

  -- ## Trust "your record" check --------------------------------------------------------------------
  fresh(); db = A.DB.Get()
  for i = 1, 3 do
    buy(10, T0 + i * DAY, 1, 100, { level = "high", profit = 40 }); sell(10, T0 + 10 * DAY + i, 1, 200, 10) -- +90 each
    buy(11, T0 + i * DAY, 1, 100)                                                                          -- stuck
    buy(12, T0 + i * DAY, 1, 100, { level = "medium", profit = 40 }); sell(12, T0 + 10 * DAY + i, 1, 80, 4) -- -24 each
  end
  A.Data.Changed()
  local oldItem = C_Item
  C_Item = { GetItemSubClassInfo = function(c, s) if c == 7 and s == 9 then return "Herb" end end }
  A.StatsMore.ResetCache()
  local function check(r, name) for _, c in ipairs(r.checks) do if c.check == name then return c end end end
  local day0 = A.Market.Day0()
  local function assess(id)
    local ctx = T.Build({}, nil, NOW, day0, nil, nil)
    local base = T.Assess(ctx, 500, 0.05)
    ctx.record = O.Record(id, NOW, { db = db, classOf = classOf })
    local r = T.Assess(ctx, 500, 0.05)
    return r, check(r, "record"), r.score - base.score
  end
  local r, c, d = assess(10)
  eq(c.status, "ok", "good record ok"); eq(c.points, T.RECORD_SOLD_PTS + T.RECORD_BEAT_PTS, "resold well and beat expected")
  eq(d, c.points, "good record raises the score")
  eq(c.text, "You resold 3 of 3 bought (avg +125% vs expected).", "record reason text")
  r, c, d = assess(11)
  eq(c.status, "warn", "stuck record warns"); eq(c.points, T.RECORD_STUCK_PTS, "stuck points"); eq(d < 0, true, "stuck record lowers the score")
  eq(has(c.text, "resold 0 of 3 bought") and has(c.text, "3 stuck over 7 days"), true, "stuck reason text")
  r, c, d = assess(12)
  eq(c.points, T.RECORD_SOLD_PTS + T.RECORD_LOSS_PTS, "resold but lost money"); eq(d < 0, true, "losing record lowers the score")
  eq(has(c.text, "lost ") and has(c.text, "vs expected"), true, "loss reason text")
  r, c, d = assess(13)
  eq(c.points, math.floor((T.RECORD_SOLD_PTS + T.RECORD_BEAT_PTS) * T.RECORD_CLASS_WEIGHT + 0.5), "class fallback at reduced weight")
  eq(has(c.text, "Items like it (Herb): you resold 3 of 3 bought"), true, "class fallback reason")
  buy(13, T0, 1, 100); A.Data.Changed()
  r, c = assess(13)
  eq(has(c.text, "Items like it (Herb)"), true, "fewer than 3 lots of the item: still the class")
  r, c, d = assess(99)
  eq(c.status, "unknown", "no lots: unknown"); eq(c.points, 0, "unknown has no points"); eq(d, 0, "unknown leaves the score")
  eq(has(c.text, "unknown"), true, "unknown reason text")
  eq(T.Context(10, NOW, nil, "faction").record.scope, "item", "Context fills the record")
  C_Item = oldItem
  A.StatsMore.ResetCache()

  -- ## Calibration buckets by trust level -------------------------------------------------------------
  fresh(); db = A.DB.Get()
  local hi = { level = "high", profit = 50 }
  buy(20, T0, 1, 100, hi); buy(20, T0 + DAY, 1, 100, hi); buy(21, T0 + 2 * DAY, 1, 100, hi)
  sell(20, T0 + 5 * DAY, 2, 400, 20); sell(21, T0 + 5 * DAY, 1, 200, 10)           -- +90 a unit
  buy(22, T0, 2, 200, { level = "medium", profit = 50 }); sell(22, T0 + 5 * DAY, 1, 90, 5) -- -15, one unit stuck
  buy(23, T0, 1, 100, { level = "low", profit = 30 })                                -- stuck
  buy(24, NOW - 3600, 1, 100, { profit = 30 })                                       -- no level: unknown, pending
  buy(25, T0, 1, 100)                                                                -- not a Sniper buy
  A.Data.Changed()
  local cal = O.Calibration(db, NOW, opts)
  eq(table.concat(cal.order, ","), "high,medium,low,unknown", "bucket order")
  local h, m, l, u = cal.levels.high, cal.levels.medium, cal.levels.low, cal.levels.unknown
  eq(h.lots, 3, "high deals"); near(h.share, 1, "high resold"); near(h.vs, 270 / 150 - 1, "high realised vs expected")
  eq(h.top[1].key, 20, "top item first"); eq(h.top[1].lots, 2, "top item lots"); eq(h.top[2].key, 21, "second item")
  eq(m.lots, 1, "medium deals"); near(m.share, 0.5, "medium resold"); near(m.vs, -15 / 50 - 1, "medium vs")
  eq(l.lots, 1, "low deals"); near(l.share, 0, "low resold nothing"); eq(l.vs, nil, "low: nothing resold to compare")
  eq(u.lots, 1, "no level counts as unknown"); eq(u.share, nil, "unknown still pending")
  eq(cal.deals.lots, 6, "deals: tagged lots only"); eq(cal.deals.bought, 7, "deals units"); near(cal.deals.share, 4 / 6, "deals resold")
  near(cal.deals.vs, (270 - 15) / 200 - 1, "deals realised vs expected")

  -- A tagged lot with no sale of its own is resold by a later sale of the same item (FIFO, as in Flips),
  -- never by a sale of another item that shares its name.
  fresh(); db = A.DB.Get()
  buy(30, T0, 2, 200, { level = "low", profit = 50 })
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = T0 + DAY, itemID = 31, itemName = "Item30", qty = 2, gross = 400, cut = 20,
    char = "Hero-Realm", house = "R-A" }
  A.Data.Changed()
  cal = O.Calibration(db, NOW, opts)
  eq(cal.levels.low.sold, 0, "a sale of another item with the same name resells nothing")
  eq(cal.levels.low.stuck, 2, "the lot stays stuck")
  sell(30, T0 + 2 * DAY, 2, 2000, 100)
  A.Data.Changed()
  cal = O.Calibration(db, NOW, opts)
  eq(cal.levels.low.sold, 2, "a later sale of the same item resells the lot (FIFO)")
  near(cal.levels.low.vs, 1700 / 100 - 1, "realised vs expected of that resale")

  -- A near-zero expected profit gives no ratio instead of an absurd percentage.
  fresh(); db = A.DB.Get()
  for i = 1, 4 do buy(32, T0 + i, 1, 100, { level = "high", profit = 1 }) end
  sell(32, T0 + DAY, 4, 1200, 60)
  A.Data.Changed()
  cal = O.Calibration(db, NOW, opts)
  eq(cal.levels.high.sold, 4, "tiny expected: the lots resold")
  eq(cal.levels.high.vs, nil, "expected under MIN_EXPECTED_SHARE of the cost: no ratio")
  eq(cal.deals.vs, nil, "no ratio in the deals line either")
  local rec32 = O.Record(32, NOW, { db = db, classOf = classOf })
  eq(rec32.vs == nil and rec32.vsShrunk == nil, true, "record: no ratio")
  local ctx32 = T.Build({}, nil, NOW, A.Market.Day0(), nil, nil)
  ctx32.record = rec32
  local c32 = check(T.Assess(ctx32, 500, 0.05), "record")
  eq(c32.points, T.RECORD_SOLD_PTS, "resold well, no bonus or penalty from a meaningless ratio")
  eq(has(c32.text, "vs expected"), false, "reason text leaves the ratio out")
end

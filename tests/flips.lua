-- Tests for Source/Ledger/Flips.lua. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local F, DAY = A.Flips, 86400
  local T0 = NOW - 30 * DAY
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local db
  local function buy(char, id, name, t, qty, price, ah)
    db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = qty, price = price,
      unit = math.floor(price / qty), char = char, house = "R-A", ah = ah }
  end
  local function sell(char, id, name, t, qty, gross, cut, ah)
    local rec = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = qty, gross = gross, cut = cut,
      char = char, house = "R-A", ah = ah }
    db.sales[#db.sales + 1] = rec
    return rec
  end
  local function fail(char, id, name, t, kind, lost)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t, itemID = id, itemName = name, qty = 1, kind = kind,
      depositLost = lost, char = char, house = "R-A" }
  end
  local function compute(char, opts, range) return F.Compute(db, range or "all", char, NOW, opts or { valueOf = function() return nil end }) end

  -- ## Empty data
  fresh(); db = A.DB.Get()
  local r = compute()
  eq(#r.flips, 0, "empty flips"); eq(#r.open, 0, "empty open"); eq(r.summary.count, 0, "empty count")
  eq(r.summary.winRate, nil, "empty win rate"); eq(r.summary.avgROI, nil, "empty avg roi"); eq(r.summary.unrealised, nil, "empty unrealised")
  eq(F.ItemROI(1), nil, "no item roi"); eq(F.SaleFlip(1), nil, "no sale flip")

  -- ## Partial lots, multiple buys, one sale spanning two lots
  fresh(); db = A.DB.Get()
  buy("A-R", 100, "Foo", T0, 10, 1000)            -- 100 each
  buy("A-R", 100, "Foo", T0 + DAY, 5, 1000)       -- 200 each
  local s1 = sell("A-R", 100, "Foo", T0 + 2 * DAY, 12, 3000, 150)
  r = compute()
  eq(#r.flips, 2, "sale spanning two lots makes two flips")
  local f1, f2 = r.flips[1], r.flips[2]
  if f1.buyUnit ~= 100 then f1, f2 = f2, f1 end
  eq(f1.qty, 10, "flip 1 qty"); eq(f1.buyUnit, 100, "flip 1 buy unit"); eq(f1.sellUnit, 250, "flip 1 sell unit")
  eq(f1.cut, 125, "flip 1 cut share"); eq(f1.revenue, 2375, "flip 1 revenue"); eq(f1.net, 1375, "flip 1 net")
  eq(f1.hold, 2 * DAY, "flip 1 hold"); near(f1.roi, 137.5, "flip 1 roi"); eq(f1.deposits, 0, "flip 1 no deposits")
  eq(f2.qty, 2, "flip 2 qty"); eq(f2.buyUnit, 200, "flip 2 buy unit"); eq(f2.net, 75, "flip 2 net"); eq(f2.hold, DAY, "flip 2 hold")
  eq(f1.buyAH, nil, "no ah field, no buyAH"); eq(f1.sellAH, nil, "no ah field, no sellAH")
  eq(r.summary.count, 2, "summary count"); eq(r.summary.qty, 12, "summary qty"); eq(r.summary.profit, 1450, "summary profit")
  eq(r.summary.wins, 2, "summary wins"); near(r.summary.winRate, 1, "win rate")
  near(r.summary.avgHold, (10 * 2 * DAY + 2 * DAY) / 12, "average hold per unit")
  eq(#r.open, 1, "one open lot"); eq(r.open[1].qty, 3, "open qty"); eq(r.open[1].buyUnit, 200, "open buy unit")
  eq(r.open[1].cost, 600, "open cost"); eq(r.open[1].age, 29 * DAY, "open age"); eq(r.open[1].unrealised, nil, "open P/L unknown without a price")
  local sf = F.SaleFlip(s1.id, db)
  eq(sf.qty, 12, "sale flip qty"); eq(sf.saleQty, 12, "sale flip sale qty"); eq(sf.net, 1450, "sale flip net")

  -- more sales drain the queue oldest first
  sell("A-R", 100, "Foo", T0 + 3 * DAY, 4, 1600, 80) -- 3 left of lot 2, 1 more unit with no lot
  r = compute()
  eq(#r.flips, 3, "third flip"); eq(#r.open, 0, "no open after the queue is drained")
  eq(r.summary.unmatchedQty, 1, "one unit sold without a purchase")
  local last = r.flips[1] -- newest sale first
  eq(last.qty, 3, "flip takes the 3 units left"); eq(last.buyUnit, 200, "from the second lot")
  eq(last.net, math.floor((1600 - 80) * 3 / 4 - 600 + 0.5), "net of the 3 matched units"); eq(F.ItemROI(100).flips, 3, "item roi flips")
  local named = F.ItemROI(nil, A.DB.Get().sales[1].itemName)
  eq(named and named.flips, 3, "item roi by the name of an item known by id")
  eq(F.ItemROI(nil, "No Such Item"), nil, "item roi by an unknown name")

  -- ## Sales without a purchase, and purchases made after the sale, are not flips
  fresh(); db = A.DB.Get()
  sell("A-R", 5, "Crafted", T0, 3, 3000, 150)
  buy("A-R", 5, "Crafted", T0 + DAY, 3, 900)
  r = compute()
  eq(#r.flips, 0, "sale before the purchase is no flip"); eq(r.summary.unmatchedQty, 3, "unmatched qty")
  eq(#r.open, 1, "the later purchase is open"); eq(F.SaleFlip(db.sales[1].id, db), nil, "no sale flip for unmatched sale")

  -- ## Relist deposits between buy and sale
  fresh(); db = A.DB.Get()
  buy("A-R", 7, "Bar", T0, 4, 400)
  fail("A-R", 7, "Bar", T0 + 100, "expired", 40)     -- shared over 4 open units
  sell("A-R", 7, "Bar", T0 + 200, 2, 400, 20)        -- takes half: 20 of the deposit
  fail("A-R", 8, "Other", T0 + 150, "cancelled", 999) -- other item: ignored
  r = compute()
  eq(#r.flips, 1, "one flip"); local f = r.flips[1]
  eq(f.deposits, 20, "half of the deposit lost on the relist"); eq(f.cost, 200, "cost"); eq(f.revenue, 380, "revenue after the recorded cut")
  eq(f.net, 160, "net after deposits"); near(f.roi, 160 / 220 * 100, "roi over cost plus deposits")
  eq(r.open[1].deposits, 20, "the rest of the deposit stays on the open lot")
  fail("A-R", 7, "Bar", T0 + 300, "expired", 10)       -- after the first sale: 2 units open
  sell("A-R", 7, "Bar", T0 + 400, 2, 300, 15)
  r = compute()
  eq(r.flips[1].deposits, 30, "later deposit adds to the remaining units")
  -- a deposit before the purchase does not count
  fresh(); db = A.DB.Get()
  fail("A-R", 7, "Bar", T0 - 100, "expired", 50)
  buy("A-R", 7, "Bar", T0, 1, 100); sell("A-R", 7, "Bar", T0 + 10, 1, 200, 10)
  eq(compute().flips[1].deposits, 0, "deposit before the purchase is not part of the flip")

  -- ## Alts: account-wide by default, same character with the setting
  fresh(); db = A.DB.Get()
  buy("A-R", 9, "Mail", T0, 5, 500)
  sell("B-R", 9, "Mail", T0 + DAY, 5, 1000, 50)
  r = compute()
  eq(#r.flips, 1, "account-wide: alt sale matches the purchase"); eq(r.flips[1].char, "B-R", "flip char is the seller"); eq(r.flips[1].buyChar, "A-R", "buy char")
  eq(#compute("A-R").flips, 0, "char filter follows the seller"); eq(#compute("B-R").flips, 1, "char filter B")
  eq(#compute("A-R").open, 0, "nothing open")
  r = compute(nil, { sameChar = true, valueOf = function() return nil end })
  eq(#r.flips, 0, "same character: no flip"); eq(#r.open, 1, "same character: the purchase stays open"); eq(r.summary.unmatchedQty, 5, "same character: unmatched")
  db.settings.flipsSameChar = true
  eq(#F.Compute(db, "all", nil, NOW, { valueOf = function() return nil end }).flips, 0, "setting flipsSameChar")
  eq(F.ItemROI(9), nil, "item roi follows the setting")
  db.settings.flipsSameChar = nil
  eq(F.ItemROI(9).flips, 1, "item roi account-wide")

  -- ## Open positions at market
  fresh(); db = A.DB.Get()
  buy("A-R", 11, "Lot", T0, 5, 1000)
  sell("A-R", 11, "Lot", T0 + DAY, 2, 600, 30)
  r = compute(nil, { valueOf = function(id) return id == 11 and 300 or nil end })
  eq(r.open[1].qty, 3, "open units"); eq(r.open[1].value, 300, "market value")
  eq(r.open[1].unrealised, math.floor(300 * 3 * 0.95 - 600 + 0.5), "unrealised = value minus the 5% cut minus cost")
  eq(r.summary.unrealised, r.open[1].unrealised, "summary unrealised"); eq(r.summary.openQty, 3, "summary open units"); eq(r.summary.openCost, 600, "summary open cost")
  eq(r.open[1].age, 30 * DAY, "open age")

  -- ## AH tag fields carry through
  fresh(); db = A.DB.Get()
  buy("A-R", 12, "Arb", T0, 1, 100, "Blackwater"); sell("A-R", 12, "Arb", T0 + 60, 1, 500, 25, "Home")
  f = compute().flips[1]
  eq(f.buyAH, "Blackwater", "buy AH"); eq(f.sellAH, "Home", "sell AH"); eq(f.hold, 60, "short hold")

  -- ## Items without an id: matched by the name another record carries, else by name
  fresh(); db = A.DB.Get()
  buy("A-R", nil, "Old", T0, 2, 200); sell("A-R", 13, "Old", T0 + DAY, 2, 400, 20)
  db.purchases[1].itemID = nil
  buy("A-R", 13, "Old", T0 - 5, 1, 50)  -- gives the name an id
  buy("A-R", nil, "OnlyName", T0, 1, 10); sell("A-R", nil, "OnlyName", T0 + 5, 1, 30, 1)
  r = compute()
  eq(#r.flips, 3, "name-only items and id-resolved names all match")
  eq(F.ItemROI(nil, "OnlyName").flips, 1, "item roi by name")

  -- ## Summary: win rate, best and worst items, range and tag filters
  fresh(); db = A.DB.Get()
  for i, id in ipairs({ 21, 22, 23, 24, 25, 26, 27 }) do
    buy("A-R", id, "I" .. id, T0, 1, 1000)
    sell("A-R", id, "I" .. id, T0 + DAY * i, 1, 1000 + (i - 4) * 200 + 50, 50) -- net (i-4)*200: -600..+600
  end
  r = compute()
  eq(r.summary.count, 7, "seven flips"); eq(r.summary.wins, 3, "wins"); eq(r.summary.losses, 3, "losses")
  near(r.summary.winRate, 3 / 7, "win rate"); eq(r.summary.profit, 0, "profit nets out")
  eq(#r.summary.best, 3, "best 3"); eq(r.summary.best[1].itemID, 27, "best item"); eq(r.summary.best[3].itemID, 25, "third best")
  eq(#r.summary.worst, 3, "worst 3"); eq(r.summary.worst[1].itemID, 21, "worst item"); eq(r.summary.worst[3].itemID, 23, "third worst")
  near(r.summary.avgROI, (-60 - 40 - 20 + 0 + 20 + 40 + 60) / 7, "avg roi")
  eq(#compute(nil, nil, { start = T0 + 5 * DAY, stop = T0 + 7 * DAY }).flips, 2, "range start inclusive, stop exclusive")
  eq(#F.Compute(db, "all", nil, NOW, { extra = { tagMatch = function(rec) return rec.itemID == 21 end }, valueOf = function() return nil end }).flips, 1, "tag filter")
  eq(#F.Compute(db, "all", nil, NOW, { extra = { search = "i26" }, valueOf = function() return nil end }).flips, 1, "search filter")
  -- fewer than 6 items: worst never repeats the best
  fresh(); db = A.DB.Get()
  buy("A-R", 31, "X", T0, 1, 100); sell("A-R", 31, "X", T0 + 5, 1, 500, 25)
  buy("A-R", 32, "Y", T0, 1, 100); sell("A-R", 32, "Y", T0 + 5, 1, 50, 2)
  r = compute()
  eq(#r.summary.best, 2, "best lists both"); eq(#r.summary.worst, 0, "worst skips the items already listed as best")

  -- ## Ignored characters stay out; the cache follows new records
  fresh(); db = A.DB.Get()
  buy("A-R", 41, "Z", T0, 1, 100); sell("A-R", 41, "Z", T0 + 5, 1, 300, 15)
  eq(#compute().flips, 1, "flip before ignoring")
  db.settings.ignoredChars = { ["A-R"] = true }
  eq(#compute().flips, 0, "ignored character's records are left out")
  db.settings.ignoredChars = nil
  eq(#compute().flips, 1, "not ignored again")
  buy("A-R", 41, "Z", T0 + 10, 1, 100); sell("A-R", 41, "Z", T0 + 20, 1, 300, 15)
  eq(#compute().flips, 2, "cache picks up new records")

  -- ## One pass: thousands of records stay fast
  fresh(); db = A.DB.Get()
  for i = 1, 3000 do
    local id = i % 150
    buy("A-R", id, "N" .. id, T0 + i, 3, 300)
    sell("A-R", id, "N" .. id, T0 + i + 50000, 2, 700, 35)
  end
  local c0 = os.clock()
  r = compute()
  eq(os.clock() - c0 < 2, true, "6000 records matched in under 2 s")
  eq(r.summary.count > 0, true, "perf fixture has flips")
  c0 = os.clock()
  for _ = 1, 50 do F.ItemROI(5) end
  eq(os.clock() - c0 < 0.2, true, "cached item roi lookups are cheap")

  -- ## Tooltip line
  local txt = A.Tooltip.FlipsText({ flips = 4, qty = 9, profit = 1, roi = 10, avgROI = 17.6, avgHold = 2 * DAY })
  eq((txt.text .. txt.right):find("Flips", 1, true) ~= nil and txt.right:find("+18%", 1, true) ~= nil and txt.right:find("2d", 1, true) ~= nil, true, "tooltip flips line")
  eq(A.Tooltip.FlipsText(nil), nil, "no flips, no tooltip line")
end

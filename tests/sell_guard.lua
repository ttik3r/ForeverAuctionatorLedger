-- Tests for sell protection's rule (Source/Ledger/SellGuard.lua, AHL-214, AGB-660): the post against the vendor, or what
-- you paid, after the AH cut and the deposit, and the break-even price the overlay names. The overlay itself is in
-- tests/ui_smoke.lua.
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SG, V = A.SellGuard, A.Verdict
  fresh()

  -- ## Nothing to warn about without a vendor price or a price
  eq(SG.Check({ vendor = 0, price = 1, cut = 0.05 }), nil, "vendor 0: no check")
  eq(SG.Check({ price = 1, cut = 0.05 }), nil, "no vendor price: no check")
  eq(SG.Check({ vendor = 100, price = 0, cut = 0.05 }), nil, "no price entered: no check")
  eq(SG.Check({ vendor = 100, cut = 0.05 }), nil, "price missing: no check")

  -- ## One unit: the cut is floored, as on the invoice
  local r = SG.Check({ vendor = 100, price = 105, qty = 1, cut = 0.05, deposit = 0 })
  eq(r.below, false, "105 less a 5c cut pays the vendor's 100")
  eq(r.net, 100, "net after the floored cut"); eq(r.cut, 5, "cut copper"); eq(r.vendorTotal, 100, "vendor total")
  eq(r.breakEven, 105, "break-even for one unit")
  r = SG.Check({ vendor = 100, price = 104, cut = 0.05 })
  eq(r.below, true, "104 pays 99 after the cut: below"); eq(r.net, 99, "net at 104")
  eq(SG.Check({ vendor = 19, price = 19, cut = 0.05 }).below, false, "a cut under a copper floors to 0")
  eq(SG.Check({ vendor = 100, price = 105 }).below, false, "no cut given: the faction AH's")

  -- ## Quantity: the cut is taken on the whole post
  r = SG.Check({ vendor = 100, price = 105, qty = 10, cut = 0.05 })
  eq(r.below, true, "10 at 105 pay 998 after a 52c cut, a vendor pays 1000")
  eq(r.net, 998, "net for 10"); eq(r.vendorTotal, 1000, "vendor total for 10"); eq(r.breakEven, 106, "break-even for 10")
  eq(SG.Check({ vendor = 100, price = 105, qty = 0, cut = 0.05 }).vendorTotal, 100, "quantity under 1 counts as 1")

  -- ## The deposit counts against the post
  r = SG.Check({ vendor = 100, price = 110, cut = 0.05, deposit = 6 })
  eq(r.below, true, "110 less a 5c cut and a 6c deposit pays 99"); eq(r.net, 99, "net with the deposit")
  eq(r.deposit, 6, "deposit kept"); eq(r.breakEven, 111, "break-even covers the deposit")
  eq(SG.Check({ vendor = 100, price = 110, cut = 0.05 }).below, false, "without the deposit 110 clears")
  -- the formula deposit for a post of several units comes back as the whole-copper total the game charges
  local total = SG.FormulaDeposit(83, 1, "faction", 7)
  eq(total, 29, "formula deposit for 7 at 83c, 2 h, faction AH: 29c in all")
  eq(V.FormulaDeposit(83, 1, "faction", 7) * 7 == 29, false, "the per-unit deposit times 7 is not 29 in doubles")
  r = SG.Check({ vendor = 13, price = 18, qty = 7, cut = 0.05, deposit = total })
  eq(r.net, 91, "7 at 18 pay 120 after the cut, 91 after the 29c deposit"); eq(r.below, false, "paying the vendor's 91 exactly is not below")
  eq(r.breakEven, 18, "break-even with the formula deposit")
  eq(SG.FormulaDeposit(nil, 1, "faction", 7), nil, "no vendor price: no formula deposit")
  -- the formula deposit's 1c minimum alone puts a 1c post below a 1c vendor price
  local dep = V.FormulaDeposit(1, 1, "faction", 1)
  eq(dep, 1, "the formula deposit is at least 1c")
  r = SG.Check({ vendor = 1, price = 1, cut = 0.05, deposit = dep })
  eq(r.below, true, "1c post with the 1c deposit pays 0"); eq(r.breakEven, 2, "2c clears a 1c vendor and the 1c deposit")
  eq(SG.Check({ vendor = 1, price = 2, cut = 0.05, deposit = dep }).below, false, "2c clears")

  -- ## Blackwater: its 15% cut
  local bw = A.Util.Cut("blackwater")
  r = SG.Check({ vendor = 100, price = 116, cut = bw })
  eq(r.below, true, "116 less Blackwater's 17c cut pays 99"); eq(r.cut, 17, "Blackwater cut copper"); eq(r.breakEven, 117, "Blackwater break-even")
  eq(SG.Check({ vendor = 100, price = 117, cut = bw }).below, false, "117 less a 17c cut pays the vendor's 100")
  eq(SG.Check({ vendor = 100, price = 116, cut = A.Util.Cut("faction") }).below, false, "the same post clears on the faction AH")

  -- ## breakEven is the lowest price that clears, for any cut, quantity and deposit
  local bad
  for _, c in ipairs({ { 1, 1, 0.05, 0 }, { 7, 3, 0.15, 4 }, { 123456, 200, 0.15, 98765 }, { 999, 20, 0.05, 1 }, { 50, 1, 0.29, 0 } }) do
    local inp = { vendor = c[1], qty = c[2], cut = c[3], deposit = c[4] }
    inp.price = 1
    local be = SG.Check(inp).breakEven
    inp.price = be
    local at = SG.Check(inp)
    inp.price = be - 1
    local under = be > 1 and SG.Check(inp) or { below = true }
    if at.below or not under.below then bad = bad or table.concat(c, "/") end
  end
  eq(bad, nil, "break-even clears and a copper less does not")

  -- ## What you paid (AGB-660): a second floor, the higher one binds; the vendor wins a tie
  r = SG.Check({ vendor = 100, paid = 300, price = 250, cut = 0.05 })
  eq(r.below, true, "250 pays 238 after the cut, you paid 300"); eq(r.kind, "paid", "the paid floor binds")
  eq(r.paidTotal, 300, "paid total"); eq(r.vendorTotal, 100, "vendor total kept"); eq(r.breakEven, 315, "break-even covers what you paid")
  eq(SG.Check({ vendor = 100, paid = 300, price = 315, cut = 0.05 }).below, false, "315 less a 15c cut pays the 300 you paid")
  r = SG.Check({ vendor = 100, paid = 60, price = 104, cut = 0.05 })
  eq(r.kind, "vendor", "the vendor floor wins when it is higher"); eq(r.below, true, "104 is under the vendor"); eq(r.breakEven, 105, "vendor break-even")
  eq(SG.Check({ vendor = 100, paid = 100, price = 104, cut = 0.05 }).kind, "vendor", "a tie names the vendor")
  r = SG.Check({ paid = 300, price = 250, qty = 4, cut = 0.05, deposit = 20 })
  eq(r.kind, "paid", "no vendor price: the paid floor alone"); eq(r.vendorTotal, nil, "no vendor total")
  eq(r.paidTotal, 1200, "paid for 4"); eq(r.net, 930, "4 at 250 pay 950 after the cut, 930 after the deposit"); eq(r.breakEven, 321, "break-even for 4 with the deposit")
  eq(SG.Check({ paid = 300, cut = 0.05 }), nil, "no price entered: no check")
  eq(SG.Check({ paid = 0, price = 1, cut = 0.05 }), nil, "a cost of 0 is no floor")
  eq(SG.Check({ vendor = 100, paid = 300, price = 500, cut = 0.05 }).below, false, "a price over both floors clears")

  -- ## SellGuard.Paid: manual cost, else the purchases still held, else Cost.Basis
  fresh()
  local db = A.DB.Get()
  local function buy(t, qty, price)
    db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t, itemID = 2589, itemName = "Linen Cloth", qty = qty,
      price = price, unit = math.floor(price / qty), char = "Me", house = "R-A" }
  end
  local item = { itemID = 2589 }
  eq(SG.Paid(db, item, A.Flips.Matched(db).lots), nil, "no cost known: nothing")
  buy(NOW - 30 * 86400, 10, 1000) -- 10 at 100, all sold
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 20 * 86400, itemID = 2589, itemName = "Linen Cloth", qty = 10,
    gross = 1500, cut = 75, char = "Me", house = "R-A" }
  buy(NOW - 2 * 86400, 2, 1000) -- 2 at 500, still held
  A.Data.Changed()
  local lots = A.Flips.Matched(db).lots
  eq(A.Cost.Basis(db, item), 166, "all purchases average 166")
  local unit, src = SG.Paid(db, item, lots)
  eq(unit, 500, "the old cheap buy, sold, does not hide the dear one still held"); eq(src, "purchases", "held purchases are purchases")
  buy(NOW - 86400, 2, 200) -- 2 more at 100: hold 4, newest first
  A.Data.Changed(); lots = A.Flips.Matched(db).lots
  eq(SG.Paid(db, item, lots), 300, "4 held: 2 at 500 and 2 at 100 average 300")
  eq(SG.Paid(db, item, lots, 2), 100, "2 held: the newest lot only")
  eq(SG.Paid(db, item, lots, 0), A.Cost.Basis(db, item), "none held: Cost.Basis")
  eq(SG.Paid(db, { itemID = 2589, vk = "gr:2589:1" }, lots), nil, "a random-suffix version is an item of its own")
  A.Cost.SetOverride(db, item, 777)
  unit, src = SG.Paid(db, item, lots)
  eq(unit, 777, "your own cost wins"); eq(src, "override", "manual source")
end

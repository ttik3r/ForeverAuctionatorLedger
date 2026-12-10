-- Tests for FAL-310: the labels of other gold (vendor batches, repairs, loot sources, quest titles); the totals
-- never change. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local O = A.Other

  -- The records of a result list as "source=amount" joined by ";", and their sum.
  local function shape(recs)
    local parts, sum = {}, 0
    for i, r in ipairs(recs or {}) do parts[i] = r.kind .. ":" .. r.source .. "=" .. r.amount; sum = sum + r.amount end
    return table.concat(parts, ";"), sum
  end

  -- ## Vendor batches: a change no single item explains is split by price x quantity, never handed to the oldest
  do
    local function batch(...)
      local v = O.NewVendorTracker()
      v:Open(10)
      for i, e in ipairs({ ... }) do v:Declare("sell", e[1], e[2], 10 + i * 0.01) end
      return v
    end
    local v = batch({ "A", 10 }, { "B", 20 }, { "C", 30 })
    local s, sum = shape(v:Money(50, 11))
    eq(s, "vendor:B=20;vendor:C=30", "batch: the last two items explain the change"); eq(sum, 50, "batch: total kept")
    eq(#v.pending, 1, "batch: the first item stays pending"); eq(v.pending[1].source, "A", "batch: A is the one left")
    s = shape(v:Money(10, 11.1)); eq(s, "vendor:A=10", "batch: it takes its own change later")

    v = batch({ "A", 10 }, { "B", 20 }, { "C", 30 })
    s = shape(v:Money(30, 11))
    eq(s, "vendor:A=10;vendor:B=20", "batch: the oldest items come first when they add up (before a later C of the same size)")
    eq(v.pending[1].source, "C", "batch: C still waits")

    v = batch({ "A", 10 }, { "B", 20 })
    s, sum = shape(v:Money(35, 11))
    eq(s, "vendor:A=10;vendor:B=20;vendor:Vendor=5", "batch: each item at price x qty, the rest is Vendor"); eq(sum, 35, "batch: split total kept")
    eq(#v.pending, 0, "batch: both used")

    v = batch({ "A", 10 }, { "B", 20 })
    s, sum = shape(v:Money(15, 11))
    eq(s, "vendor:A=10;vendor:Vendor=5", "batch: the items that fit, then Vendor"); eq(sum, 15, "batch: partial total kept")
    eq(#v.pending, 1, "batch: B waits")

    v = batch({ "A", 10 }, { "B", 20 })
    s, sum = shape(v:Money(5, 11))
    eq(s, "vendor:Vendor=5", "batch: a change under the first price is Vendor, not A"); eq(sum, 5, "batch: small total kept")
    eq(#v.pending, 2, "batch: nothing consumed")

    v = batch({ "A", 10 }, { "U", nil })
    s, sum = shape(v:Money(35, 11))
    eq(s, "vendor:A=10;vendor:U=25", "batch: an item with no known price takes what the priced ones leave"); eq(sum, 35, "batch: mixed total kept")

    v = O.NewVendorTracker(); v:Open(10)
    v:Declare("buy", "Thread", 10, 10.01); v:Declare("buy", "Bolt", 20, 10.02)
    s, sum = shape(v:Money(-50, 11))
    eq(s, "vendor:Thread=-10;vendor:Bolt=-20;vendor:Vendor=-20", "batch: buys split the same way"); eq(sum, -50, "batch: buy total kept")

    v = batch({ "Thread", 10 })
    s = shape(v:Money(12, 11))
    eq(s, "vendor:Thread=12", "batch: a lone item takes its real change")
  end
  -- ## Repairs: while a repair merchant is open, a drop up to the repair-all cost nothing else explains is a repair
  do
    local v = O.NewVendorTracker()
    v:Open(10); v:RepairCost(700)
    local s, sum = shape(v:Money(-120, 11))
    eq(s, "repair:Repair=-120", "repair: a small unexplained drop at a repair merchant"); eq(sum, -120, "repair: total kept")
    s = shape(v:Money(-580, 12)); eq(s, "repair:Repair=-580", "repair: the rest of the cost still counts")
    s = shape(v:Money(-1, 13)); eq(s, "vendor:Vendor=-1", "repair: nothing left to repair, so a drop is Vendor")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    eq(shape(v:Money(-701, 11)), "vendor:Vendor=-701", "repair: a drop over the repair-all cost is Vendor")
    eq(shape(v:Money(120, 11)), "vendor:Vendor=120", "repair: money in is never a repair")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(0)
    eq(shape(v:Money(-120, 11)), "vendor:Vendor=-120", "repair: a merchant with nothing to repair stays Vendor")
    v = O.NewVendorTracker(); v:Open(10)
    eq(shape(v:Money(-120, 11)), "vendor:Vendor=-120", "repair: no cost known stays Vendor")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    v:Declare("buy", "Thread", 120, 10.5)
    eq(shape(v:Money(-120, 11)), "vendor:Thread=-120", "repair: a declared purchase of that size is still the purchase")

    v = O.NewVendorTracker(); v:Open(10); v:RepairCost(700)
    v:Declare("repair", "Repair", 700, 10.5)
    eq(shape(v:Money(-700, 11)), "repair:Repair=-700", "repair: the declared repair-all is booked")
    v:RepairCost(700) -- a stale reading after the repair
    eq(shape(v:Money(-50, 12)), "vendor:Vendor=-50", "repair: after the repair, a later drop is Vendor")

    v = O.NewVendorTracker(); v:RepairCost(700)
    eq(shape(v:Money(-50, 11)), "", "repair: no merchant window, nothing is recorded")

    -- the recorder: the cost read at MERCHANT_SHOW and a PLAYER_MONEY drop with no hook behind it
    fresh()
    local OG = A.OtherGold
    local money, clock = 100000, 500
    local saved = { GetTime = GetTime, GetMoney = GetMoney, GetRepairAllCost = GetRepairAllCost }
    GetTime = function() return clock end
    GetMoney = function() return money end
    GetRepairAllCost = function() return 500, true end
    A.Events.Dispatch("PLAYER_LOGIN")
    A.Events.Dispatch("MERCHANT_SHOW")
    clock = 501; money = money - 90; A.Events.Dispatch("PLAYER_MONEY")
    local last = AHLEDGER_DB.other[#AHLEDGER_DB.other]
    eq(last and last.kind, "repair", "repair: the recorder files the unhooked small repair as a repair")
    eq(last and last.amount, -90, "repair: the recorder keeps the amount")
    clock = 502; money = money - 900; A.Events.Dispatch("PLAYER_MONEY")
    last = AHLEDGER_DB.other[#AHLEDGER_DB.other]
    eq(last.kind, "vendor", "repair: a drop over what is left is Vendor"); eq(last.amount, -900, "repair: its amount is kept")
    eq(#AHLEDGER_DB.other, 2, "repair: one record per drop")
    A.Events.Dispatch("MERCHANT_CLOSED")
    GetTime, GetMoney, GetRepairAllCost = saved.GetTime, saved.GetMoney, saved.GetRepairAllCost
  end
end

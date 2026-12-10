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
end

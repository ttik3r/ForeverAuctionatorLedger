-- AGB-385: Inventory.Storage (Ledger/Inventory.lua), what characters hold by place, valued now and N days ago (the
-- Bags page's Storage view, the Ledger home's held stock).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local I, M = A.Inventory, A.Market
  local oldKey = M.PriceKey
  M.PriceKey = function(id, vk) return vk and ("gr:" .. id .. ":" .. vk) or id end

  local db = {
    inv = {
      ["Hero-R"] = { bags = { [1] = 10, [2] = 3 }, bank = { [1] = 5, [3] = 2 }, mail = { [4] = 1 },
        t = { bags = 1, bank = 1, mail = 1 }, versions = { bank = { [3] = { s9 = 1 } } } },
      ["Alt-R"] = { bags = { [1] = 4, [5] = 1, [6] = 2 }, t = { bags = 1 }, versions = { bags = { [6] = { s8 = 2 } } } },
    },
  }
  -- now: 1 at 100, 2 at 50, 3 at 1000 (its s9 version at 3000), 4 none, 5 at 20, 6 at 10 (its s8 version none: unpriced)
  local now = { [1] = 100, [2] = 50, [3] = 1000, ["gr:3:s9"] = 3000, [5] = 20, [6] = 10 }
  -- 1 day ago: 1 at 120 (holding lost 20 a unit), 2 at 40, 3 at 1000 (its s9 version none), 5 none, 6 at 8
  -- 7 days ago: only 1, at 80
  local old = { [1] = { [1] = 120, [2] = 40, [3] = 1000, [6] = 8 }, [7] = { [1] = 80 } }
  local R = I.Storage(db, { "Hero-R", "Alt-R" }, function(k) return now[k] end,
    function(k, d) return old[d][k] end, { 1, 7 })

  eq(R.value, 19 * 100 + 3 * 50 + 3000 + 1000 + 20, "value: every priced unit, versions at their own price")
  eq(R.unpriced, 2, "item 4 and item 6's s8 version have no price now")
  eq(R.locs.mail.items[1].itemID, 4, "an unpriced item stays listed")
  eq(R.locs.mail.items[1].value, 0, "at value 0")
  eq(R.locs.bags.count, 20, "bag units of both characters")
  eq(R.locs.bags.items[1].itemID, 1, "rows by value, highest first")
  eq(R.locs.bags.items[1].count, 14, "one row per item per place, summed over characters")
  eq(R.locs.bags.items[1].chars["Alt-R"], 4, "with each character's units")
  -- item 3's s9 unit is priced today but had no price of its own a day ago: never set against the item id's old price
  -- (a false +200%), it is left out of the change; item 6's s8 units have no price of their own, never the id's
  eq(R.win[1].now - R.win[1].before, 19 * (100 - 120) + 3 * (50 - 40), "1 day: the change of the units priced then")
  eq(R.win[1].missing, 2, "item 3's version and item 5 have no price a day ago: left out and counted")
  eq(R.locs.bank.win[1].now, 500 + 1000, "per place: only item 3's base unit counts in the change")
  eq(R.win[7].now, 1900, "7 days: only item 1 counts now")
  eq(R.win[7].before, 19 * 80, "and then")
  eq(R.win[7].missing, 3, "items 2, 3 and 5 lack a price 7 days ago")
  eq(R.chars["Alt-R"].value, 420, "per character")
  eq(R.chars["Alt-R"].win[1].now - R.chars["Alt-R"].win[1].before, -80, "per character change")
  eq(R.items[1].count, 19, "per item over every place")
  eq(R.items[1].win[1].before, 19 * 120, "per item then")
  eq(R.unread["Alt-R"] and R.unread["Alt-R"].bank, true, "a bank never read is flagged")
  eq(R.unread["Alt-R"].mail, true, "so is a mailbox")
  eq(R.unread["Hero-R"], nil, "places read are not")

  local one = I.Storage(db, { "Alt-R" }, function(k) return now[k] end, function(k, d) return old[d][k] end, { 1 })
  eq(one.locs.bank.count, 0, "one character: only theirs")
  eq(one.value, 420, "one character's value")
  eq(I.Storage({}, { "Nobody" }, function() end, function() end, { 1 }).value, 0, "no snapshots: empty")

  -- AGB-551: soulbound units (a BoE necklace once equipped) are worth their vendor price, not the AH's
  local R0 = A.InventoryRecorder
  local slots = { [0] = {
    { itemID = 7, stackCount = 1, isBound = true, hyperlink = "item:7::::::9" },
    { itemID = 7, stackCount = 2, isBound = false, hyperlink = "item:7::::::8" },
    { itemID = 8, stackCount = 1 }, -- no isBound field: the tooltip says
  } }
  local oldTip, oldClass, oldVK = C_TooltipInfo, A.StatsMore.ClassOf, A.History.VersionKey
  C_TooltipInfo = { GetBagItem = function(_, s) return { lines = { { leftText = s == 3 and "Soulbound" or "Unique" } } } end }
  A.StatsMore.ClassOf = function() return 4 end
  A.History.VersionKey = function(link) return link:match(":(%d+)$") end
  local cnt, vers, bnd = R0.Count({ 0 }, function(b) return #slots[b] end, function(b, s) return slots[b][s] end)
  eq(cnt[7], 3, "count: bound and free units both held")
  eq(bnd[7], 1, "count: the isBound slot's units are bound")
  eq(bnd[8], 1, "count: gear without isBound is bound when its tooltip says Soulbound")
  eq(vers[7] and vers[7]["9"], nil, "count: a bound unit has no version (never priced by it)")
  eq(vers[7] and vers[7]["8"], 2, "count: the free units keep theirs")
  A.StatsMore.ClassOf = function() return 7 end
  eq(select(3, R0.Count({ 0 }, function(b) return #slots[b] end, function(b, s) return slots[b][s] end))[8], nil,
    "count: no tooltip read for a trade good")
  C_TooltipInfo, A.StatsMore.ClassOf, A.History.VersionKey = oldTip, oldClass, oldVK

  local bdb = { postings = {} }
  I.Set(bdb, "Hero-R", "bags", { [7] = 3, [9] = 1 }, 1, nil, { [7] = 5, [8] = 2 })
  eq(bdb.inv["Hero-R"].bound.bags[7], 3, "set: bound units capped at the count")
  eq(bdb.inv["Hero-R"].bound.bags[8], nil, "set: bound units of an item not held dropped")
  local rev = I.Stamp()
  I.Set(bdb, "Hero-R", "bags", { [7] = 3, [9] = 1 }, 2, nil, { [7] = 1 })
  eq(I.Stamp() > rev, true, "set: a change of bound units alone bumps the stamp")
  rev = I.Stamp()
  I.Set(bdb, "Hero-R", "bags", { [7] = 3, [9] = 1 }, 3, nil, { [7] = 1 })
  eq(I.Stamp(), rev, "set: the same snapshot again does not")
  I.Set(bdb, "Hero-R", "bank", { [9] = 4 }, 3, nil, { [9] = 4 })
  bdb.inv["Hero-R"].t.mail = 3

  -- item 7: AH 100 now, 120 a day ago, vendor 5; item 9: AH 50, vendor none
  local vendor = { [7] = 5 }
  local B = I.Storage(bdb, { "Hero-R" }, function(k) return ({ [7] = 100, [9] = 50 })[k] end,
    function(k) return ({ [7] = 120, [9] = 50 })[k] end, { 1 }, function(id) return vendor[id] end)
  local bags = B.locs.bags.items
  eq(#bags, 3, "storage: an item with bound and free units has two rows")
  eq(bags[1].itemID == 7 and not bags[1].bound and bags[1].count, 2, "storage: the free units in their own row")
  eq(bags[1].value, 200, "storage: free units at the AH price")
  local brow
  for _, r in ipairs(bags) do if r.bound then brow = r end end
  eq(brow and brow.count, 1, "storage: the bound units in a row marked bound")
  eq(brow.value, 5, "storage: bound units at the vendor price")
  eq(brow.win[1].now - brow.win[1].before, 0, "storage: a vendor price does not change")
  eq(B.items[7].count, 3, "storage: the item total keeps every unit")
  eq(B.locs.bank.items[1].bound and B.locs.bank.items[1].value, 0, "storage: bound without a vendor price is worth 0")
  eq(B.unpriced, 1, "storage: and counted without a price")
  eq(B.value, 200 + 5 + 50, "storage: total")
  local tie = I.Storage({ inv = { H = { bags = { [7] = 2 }, bound = { bags = { [7] = 1 } }, t = {} } } }, { "H" },
    function() return nil end, function() return nil end, { 1 }, function() return nil end).locs.bags.items
  eq(not tie[1].bound and tie[2].bound, true, "storage: at the same value the free row comes first")

  eq((I.Value(bdb, "Hero-R", function(k) return ({ [7] = 100, [9] = 50 })[k] end, 0, function() return 4 end,
    function(id) return id == 7 and 5 or nil end)), 200 + 5 + 50, "value: bound units at the vendor price")
  local _, unp = I.Value(bdb, "Hero-R", function(k) return ({ [7] = 100, [9] = 50 })[k] end, 0, function() return 4 end,
    function() return nil end)
  eq(unp, 2, "value: bound units without a vendor price are unpriced")

  M.PriceKey = oldKey
end

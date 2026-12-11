-- FAL-385: Inventory.Storage (Ledger/Inventory.lua), what characters hold by place, valued now and N days ago (the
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
  -- now: 1 at 100, 2 at 50, 3 at 1000 (its s9 version at 3000), 4 none, 5 at 20, 6 at 10 (its s8 version none: the id's)
  local now = { [1] = 100, [2] = 50, [3] = 1000, ["gr:3:s9"] = 3000, [5] = 20, [6] = 10 }
  -- 1 day ago: 1 at 120 (holding lost 20 a unit), 2 at 40, 3 at 1000 (its s9 version none), 5 none, 6 at 8
  -- 7 days ago: only 1, at 80
  local old = { [1] = { [1] = 120, [2] = 40, [3] = 1000, [6] = 8 }, [7] = { [1] = 80 } }
  local R = I.Storage(db, { "Hero-R", "Alt-R" }, function(k) return now[k] end,
    function(k, d) return old[d][k] end, { 1, 7 })

  eq(R.value, 19 * 100 + 3 * 50 + 3000 + 1000 + 20 + 2 * 10, "value: every priced unit, versions at their own price")
  eq(R.unpriced, 1, "item 4 has no price now")
  eq(R.locs.mail.items[1].itemID, 4, "an unpriced item stays listed")
  eq(R.locs.mail.items[1].value, 0, "at value 0")
  eq(R.locs.bags.count, 20, "bag units of both characters")
  eq(R.locs.bags.items[1].itemID, 1, "rows by value, highest first")
  eq(R.locs.bags.items[1].count, 14, "one row per item per place, summed over characters")
  eq(R.locs.bags.items[1].chars["Alt-R"], 4, "with each character's units")
  -- item 3's s9 unit is priced today but had no price of its own a day ago: never set against the item id's old price
  -- (a false +200%), it is left out of the change; item 6's s8 units take the id's price both now and then
  eq(R.win[1].now - R.win[1].before, 19 * (100 - 120) + 3 * (50 - 40) + 0 + 2 * (10 - 8), "1 day: the change of the units priced then")
  eq(R.win[1].missing, 2, "item 3's version and item 5 have no price a day ago: left out and counted")
  eq(R.locs.bank.win[1].now, 500 + 1000, "per place: only item 3's base unit counts in the change")
  eq(R.win[7].now, 1900, "7 days: only item 1 counts now")
  eq(R.win[7].before, 19 * 80, "and then")
  eq(R.win[7].missing, 4, "items 2, 3, 5 and 6 lack a price 7 days ago")
  eq(R.chars["Alt-R"].value, 440, "per character")
  eq(R.chars["Alt-R"].win[1].now - R.chars["Alt-R"].win[1].before, -80 + 4, "per character change")
  eq(R.items[1].count, 19, "per item over every place")
  eq(R.items[1].win[1].before, 19 * 120, "per item then")
  eq(R.unread["Alt-R"] and R.unread["Alt-R"].bank, true, "a bank never read is flagged")
  eq(R.unread["Alt-R"].mail, true, "so is a mailbox")
  eq(R.unread["Hero-R"], nil, "places read are not")

  local one = I.Storage(db, { "Alt-R" }, function(k) return now[k] end, function(k, d) return old[d][k] end, { 1 })
  eq(one.locs.bank.count, 0, "one character: only theirs")
  eq(one.value, 440, "one character's value")
  eq(I.Storage({}, { "Nobody" }, function() end, function() end, { 1 }).value, 0, "no snapshots: empty")

  M.PriceKey = oldKey
end

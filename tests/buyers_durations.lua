-- Tests for StatsMore.Buyers / Sellers / ByDuration (AHL-59). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local SM = A.StatsMore
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-9, true, label .. " (got " .. tostring(got) .. ")") end

  -- empty
  fresh()
  local db = A.DB.Get()
  local b = SM.Buyers(db, "all", nil, NOW)
  eq(#b.rows, 0, "empty buyers"); eq(b.total, 0, "empty buyers total"); eq(b.top, nil, "empty top buyer")
  eq(#SM.Sellers(db, "all", nil, NOW).rows, 0, "empty sellers")
  local d = SM.ByDuration(db, "all", nil, NOW)
  eq(#d.durations, 3, "three durations"); eq(d.durations[1].sellThrough, nil, "empty sell-through"); eq(#d.items, 0, "empty duration items")

  -- one unit sold at 24 h: a sale rate, but no best duration (Rate.Enough)
  local p1u = A.DB.NextId()
  db.postings[p1u] = { id = p1u, t = NOW - 86400, itemID = 100, itemName = "Ore", qty = 1, unit = 100, deposit = 10,
    state = "sold", remaining = 0, char = "Me-Realm", house = "R-A", duration = 3 }
  db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 86000, itemID = 100, itemName = "Ore", qty = 1, gross = 100,
    cut = 0, depositBack = 0, postingId = p1u, char = "Me-Realm", house = "R-A" }
  A.Data.Changed()
  d = SM.ByDuration(db, "all", nil, NOW)
  eq(d.durations[3].sellThrough, 1, "one unit at 24h sold"); eq(d.best, nil, "one unit is no best duration")
  -- a second 24 h posting sold in five records: 6 units, but 2 postings; a third posting makes the best
  local function post24(qty, records)
    local pid = A.DB.NextId()
    db.postings[pid] = { id = pid, t = NOW - 86400, itemID = 100, itemName = "Ore", qty = qty, unit = 100, deposit = 10,
      state = "sold", remaining = 0, char = "Me-Realm", house = "R-A", duration = 3 }
    for _ = 1, records do
      db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = NOW - 86000, itemID = 100, itemName = "Ore", qty = qty / records,
        gross = 100 * qty / records, cut = 0, depositBack = 0, postingId = pid, char = "Me-Realm", house = "R-A" }
    end
    A.Data.Changed()
  end
  post24(5, 5)
  d = SM.ByDuration(db, "all", nil, NOW)
  eq(d.durations[3].resolved, 6, "six units at 24h"); eq(d.durations[3].posts, 2, "over two postings")
  eq(d.best, nil, "enough units over two postings: no best duration")
  post24(1, 1)
  d = SM.ByDuration(db, "all", nil, NOW)
  eq(d.best and d.best.code, 3, "a third posting: 24h is the best")

  -- fixture
  fresh()
  db = A.DB.Get()
  db.gold = db.gold or {}
  db.gold["Myalt-Realm"] = db.gold["Myalt-Realm"] or { { t = NOW - 100, v = 1 } }
  local t0 = NOW - 5 * 86400
  local function post(name, dur, qty)
    local pid = A.DB.NextId()
    db.postings[pid] = { id = pid, t = t0, itemID = 100, itemName = name, qty = qty, unit = 100, deposit = 10,
      state = "sold", remaining = 0, char = "Me-Realm", house = "R-A", duration = dur }
    return pid
  end
  local function sale(name, qty, gross, buyer, pid, t)
    db.sales[#db.sales + 1] = { id = A.DB.NextId(), t = t or t0 + 60, itemID = 100, itemName = name, qty = qty, gross = gross,
      cut = 0, depositBack = 0, postingId = pid, char = "Me-Realm", house = "R-A", buyer = buyer }
  end
  local function fail(name, kind, qty, pid, lost)
    db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = t0 + 3600, itemID = 100, itemName = name, qty = qty,
      kind = kind, lost = lost, depositLost = 0, postingId = pid, char = "Me-Realm", house = "R-A" }
  end
  local function buy(name, qty, price, seller)
    db.purchases[#db.purchases + 1] = { id = A.DB.NextId(), t = t0, itemID = 100, itemName = name, qty = qty, price = price,
      unit = price / qty, seller = seller, char = "Me-Realm", house = "R-A" }
  end
  sale("Ore", 5, 500, "Bob", nil); sale("Ore", 5, 300, "bob", nil); sale("Ore", 1, 200, "Carl", nil)
  sale("Ore", 1, 900, "Myalt", nil); sale("Ore", 1, 50, "", nil); sale("Ore", 1, 50, "Unknown", nil)
  local b2 = SM.Buyers(db, "all", nil, NOW)
  eq(#b2.rows, 2, "buyers: own, blank and unknown skipped"); eq(b2.rows[1].name, "Bob", "top buyer")
  eq(b2.rows[1].count, 2, "Bob count (case-insensitive)"); eq(b2.rows[1].units, 10, "Bob units"); eq(b2.rows[1].gold, 800, "Bob gold")
  near(b2.rows[1].share, 0.8, "Bob share"); eq(b2["repeat"], 1, "one repeat buyer"); eq(b2.own, 1, "own skipped"); eq(b2.unnamed, 2, "unnamed skipped")
  eq(#SM.Buyers(db, "all", nil, NOW, nil, 1).rows, 1, "n limits rows")
  buy("Ore", 2, 400, "Sam"); buy("Ore", 1, 100, "Sam"); buy("Ore", 1, 100, "Myalt")
  local s = SM.Sellers(db, "all", nil, NOW)
  eq(#s.rows, 1, "sellers"); eq(s.rows[1].name, "Sam", "top seller"); eq(s.rows[1].gold, 500, "Sam spend"); eq(s.rows[1].units, 3, "Sam units")
  near(s.rows[1].share, 1, "Sam share")

  -- durations
  local p1, p2, p3 = post("Ore", 1, 10), post("Ore", 2, 10), post("Herb", 3, 10)
  sale("Ore", 3, 300, "X", p1); sale("Ore", 4, 400, "X", p2); sale("Herb", 6, 600, "X", p3)
  fail("Ore", "expired", 7, p1); fail("Ore", "cancelled", 2, p2); fail("Herb", "expired", 2, p3, true); fail("Herb", "expired", 2, p3)
  local r = SM.ByDuration(db, "all", nil, NOW)
  eq(r.durations[1].sold, 3, "2h sold"); eq(r.durations[1].expired, 7, "2h expired"); near(r.durations[1].sellThrough, 0.3, "2h sell-through")
  eq(r.durations[2].cancelled, 2, "8h cancelled"); near(r.durations[2].sellThrough, 1, "8h cancelled not counted")
  eq(r.durations[3].lost, 2, "24h lost"); eq(r.durations[3].expired, 2, "24h expired"); near(r.durations[3].sellThrough, 6 / 10, "24h sell-through")
  eq(r.best, nil, "no best duration: 24h has 10 units but one posting, closed by four records")
  eq(r.unknown.sold, 14, "sales without posting are unknown")
  eq(r.count, 2, "two items"); eq(r.items[1].name, "Ore", "top item by units")
  eq(r.items[1].byDuration[1].sold, 3, "item 2h sold"); near(r.items[1].byDuration[1].sellThrough, 0.3, "item 2h rate")
  eq(r.items[2].byDuration[3].sellThrough ~= nil, true, "item 24h rate")
  eq(#SM.ByDuration(db, "all", nil, NOW, nil, 1).items, 1, "item limit")
  -- an item's total counts the units with a known duration only: a sale without a posting lands in Unknown, and an item
  -- with no known-duration unit is not listed
  local oreTotal = r.items[1].total
  sale("Ore", 5, 500, "X"); sale("Cloth", 2, 200, "X")
  local r2 = SM.ByDuration(db, "all", nil, NOW)
  eq(r2.unknown.sold, r.unknown.sold + 7, "the sales without a posting are all in Unknown")
  eq(r2.count, 2, "Cloth (unknown duration only) is not an item here"); eq(#r2.items, 2, "Cloth is dropped from the list")
  for _, it in ipairs(r2.items) do eq(it.name ~= "Cloth", true, "no Cloth row") end
  eq(r2.items[1].total, oreTotal, "Ore's total ignores its unknown-duration sale")

  -- sections registered
  local keys = {}
  for _, sct in ipairs(A.Stats.SECTIONS) do keys[sct.key] = true end
  eq(keys.timing and keys.buyers, true, "sections registered")
  eq(keys.durations, nil, "Durations is part of When to post (FAL-635)")
  eq(A.Stats.SectionKey("durations"), "timing", "a saved Durations opens When to post")
  eq(A.Stats.ALIAS_VIEWS.durations, "length", "at its auction lengths")
end

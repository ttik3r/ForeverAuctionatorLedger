-- Tests for Ledger/DropSources.lua and its generated data (FAL-390): lookup by item, search by name, the build
-- filter on the real data. Loaded by tests/run.lua; `lua5.1 tests/drop_sources.lua` (scripts/test.sh) runs it alone.
local function suite(A, eq)
  local DS = A.DropSources

  -- ## The data is built on first use, never at load
  do
    eq(type(A.DropDataBuild), "function", "loading the data file only defines a builder")
    eq(A.DropData, nil, "nothing is decoded at load")
    eq(DS.Name(873), "Staff of Jordan", "the first lookup builds the data")
    eq(A.DropDataBuild, nil, "the builder is dropped after the build")
    eq(DS.Data(), A.DropData, "and the table is kept")
  end

  -- ## A world drop (reference loot): many mobs and a level range, no direct mobs
  do
    local r = DS.ForItem(873)
    eq(r ~= nil, true, "Staff of Jordan is in the data")
    eq(#r.mobs, 0, "Staff of Jordan has no direct mob")
    eq(r.world.mobs >= 100, true, "Staff of Jordan drops from over a hundred mobs: " .. tostring(r.world.mobs))
    eq(r.world.minLevel < r.world.maxLevel and r.world.minLevel > 0, true, "with a level range")
    eq(DS.ForItem(873), r, "the decoded row is kept")
  end

  -- ## A direct drop: at most 8 mobs, chance descending, every field typed
  do
    local D, best = DS.Data()
    for i = 1, #D.ids do
      local n = select(2, D.rows[i]:gsub(":", ""))
      if n == 8 and not D.rows[i]:find(";", 1, true) then best = D.ids[i]; break end
    end
    local r = DS.ForItem(best)
    eq(#r.mobs, 8, "an item with eight direct mobs keeps eight")
    eq(r.world, nil, "and has no world entry when it has no reference loot")
    local last = math.huge
    for _, m in ipairs(r.mobs) do
      eq(type(m.name) == "string" and m.name ~= "" and m.pct > 0 and m.pct <= last, true, "chance descends: " .. m.name)
      eq(m.zone == nil or type(m.zone) == "string", true, "zone is a name or nil")
      eq(m.minLevel == nil or m.minLevel <= m.maxLevel, true, "level range is ordered")
      last = m.pct
    end
    eq(DS.Name(best) ~= nil, true, "it has a name")
  end

  -- ## Both kinds on one item, and the unknown
  do
    local D, both = DS.Data()
    for i = 1, #D.ids do if D.rows[i]:find("^%d.*;") then both = D.ids[i]; break end end
    local r = DS.ForItem(both)
    eq(#r.mobs > 0 and r.world.mobs > 0, true, "an item can have direct mobs and a world entry")
    eq(DS.ForItem(1), nil, "an item that is not in the data has no row")
    eq(DS.ForItem("x"), nil, "a non-number has none")
    eq(DS.Name(1), nil, "and no name")
  end

  -- ## The filter: bind on pickup, quest and grey items are not in the data
  do
    eq(DS.ForItem(19019), nil, "Thunderfury (binds when picked up) is not listed")
    eq(DS.ForItem(2589) ~= nil, true, "Linen Cloth (common) is listed")
  end

  -- ## Search: case-insensitive plain substring, trimmed, sorted by name then id, limited
  do
    eq(DS.Search("staff of jor")[1], 873, "a name fragment finds Staff of Jordan")
    eq(DS.Search("  STAFF OF JOR  ")[1], 873, "case and edge spaces do not matter")
    eq(#DS.Search("staff of jor"), 1, "one hit")
    eq(#DS.Search(""), 0, "an empty query finds nothing")
    eq(#DS.Search("   "), 0, "a blank query finds nothing")
    eq(#DS.Search(nil), 0, "no query finds nothing")
    eq(#DS.Search("a\nb"), 0, "a query with a line break finds nothing")
    eq(#DS.Search("zzzzqqqq"), 0, "no match")
    eq(#DS.Search("sta[ff", 5), 0, "pattern characters are plain text")
    local D = DS.Data()
    local all = DS.Search("cloth")
    eq(#all > 3, true, "a common word finds several")
    eq(#DS.Search("cloth", 3), 3, "limit caps the result")
    eq(#DS.Search("cloth", 0), 0, "limit 0 returns nothing")
    local prev, prevId = "", 0
    for _, id in ipairs(all) do
      local low = DS.Name(id):lower()
      eq(low:find("cloth", 1, true) ~= nil, true, "every hit contains the query: " .. low)
      eq(low > prev or (low == prev and id > prevId), true, "sorted by name then id: " .. low)
      prev, prevId = low, id
    end
    local one = DS.Search("e", 1)
    eq(#one, 1, "the shortest query still obeys the limit")
    -- a query that matches an item id's digits but not its name finds nothing
    eq(#DS.Search("873"), 0, "ids are not searched")
    local first, count = DS.Search("linen cloth", 100), 0
    for _, id in ipairs(first) do if id == 2589 then count = count + 1 end end
    eq(count, 1, "an item appears once even when the query matches its name twice")
    eq(#DS.Search("o", #D.ids + 10) <= #D.ids, true, "a huge limit is fine")
  end
end

if rawget(_G, "AHLedger") then return suite end

-- Standalone (scripts/test.sh): just the two files, no addon around them.
AHLedger = {}
dofile("ForeverAuctionatorLedger/Source/Data/DropSources.lua")
dofile("ForeverAuctionatorLedger/Source/Ledger/DropSources.lua")
local failures = 0
suite(AHLedger, function(got, want, what)
  if got ~= want then failures = failures + 1; print("FAIL " .. tostring(what) .. ": got " .. tostring(got) .. ", want " .. tostring(want)) end
end)
if failures > 0 then os.exit(1) end
print("drop_sources: ok")

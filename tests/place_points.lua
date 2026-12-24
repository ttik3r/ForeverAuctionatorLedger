-- Tests for AGB-506: the map points of the Farming places (Ledger/PlacePoints.lua), recorded from loot windows
-- (Recorder/Capture.lua) and kept small. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P = A.PlacePoints
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

  -- ## Record and Get
  local db = {}
  eq(P.Record(db, "Elwynn Forest", "Goldshire", 1429, 0.42, 0.65, 100), true, "a point is stored")
  local m, x, y = P.Get(db, "Elwynn Forest", "Goldshire")
  eq(m == 1429 and x == 0.42 and y == 0.65, true, "...and read back")
  m, x, y = P.Get(db, "Elwynn Forest", nil)
  eq(m == 1429 and x == 0.42, true, "a zone's point is its newest place's")
  eq(P.Get(db, "Elwynn Forest", "Northshire"), nil, "another subzone has none")
  eq(P.Get(db, "Westfall", nil), nil, "another zone has none")
  eq(P.Record(db, "Elwynn Forest", "Goldshire", 1429, 0.43, 0.66, 101), false, "a point within the gap of one the place has adds nothing")
  eq(P.Record(db, "Elwynn Forest", "Goldshire", 1429, 0.45, 0.65, 101), true, "one beyond the gap is stored")
  eq(P.Record(db, "Elwynn Forest", "Goldshire", 1430, 0.42, 0.65, 102), true, "the same spot on another map is another point")
  eq(P.Record(db, "Elwynn Forest", nil, 1429, 0.1, 0.1, 103), true, "no subzone is the place \"\"")
  eq(P.Get(db, "Elwynn Forest", ""), 1429, "...read with \"\"")
  eq(db.placePoints["Elwynn Forest"][""].t, 103, "a place knows when it last stored a point")
  m, x, y = P.Get(db, "Elwynn Forest", nil)
  eq(m == 1429 and x == 0.1 and y == 0.1, true, "the zone's newest place now answers for the zone")
  eq(select(2, P.Count(db)), 4, "four points over two places stored")
  eq(P.Count(db), 2, "two places")
  eq(db.placePoints["Elwynn Forest"]["Goldshire"][1][2], 0.42, "x is kept as a fraction")
  P.Record(db, "Duskwood", "", 1431, 0.123456, 0.987654, 104)
  eq(db.placePoints["Duskwood"][""][1][2], 0.123, "x is rounded to three decimals")
  eq(db.placePoints["Duskwood"][""][1][3], 0.988, "y is rounded to three decimals")

  -- ## Unusable input stores nothing
  local before = select(2, P.Count(db))
  local nan = 0 / 0
  for _, c in ipairs({
    { "no zone", nil, "x", 1, 0.5, 0.5 }, { "empty zone", "", "x", 1, 0.5, 0.5 }, { "zone not text", 5, "x", 1, 0.5, 0.5 },
    { "subzone not text", "Z", 5, 1, 0.5, 0.5 }, { "no map", "Z", "x", nil, 0.5, 0.5 }, { "map 0", "Z", "x", 0, 0.5, 0.5 },
    { "fractional map", "Z", "x", 1.5, 0.5, 0.5 }, { "nan map", "Z", "x", nan, 0.5, 0.5 }, { "x text", "Z", "x", 1, "a", 0.5 },
    { "x 0 (the client's no position)", "Z", "x", 1, 0, 0 }, { "x nan", "Z", "x", 1, nan, 0.5 }, { "y above 1", "Z", "x", 1, 0.5, 1.2 },
    { "y negative", "Z", "x", 1, 0.5, -0.1 },
  }) do
    eq(P.Record(db, c[2], c[3], c[4], c[5], c[6], 1), false, "unusable: " .. c[1])
  end
  eq(P.Record(nil, "Z", "x", 1, 0.5, 0.5, 1), false, "no db")
  eq(select(2, P.Count(db)), before, "nothing was stored")
  eq(P.Get(nil, "Z", "x"), nil, "no db, no point")
  eq(P.Get({ placePoints = "junk" }, "Z", "x"), nil, "a damaged table answers nothing")
  eq(P.Get({ placePoints = { Z = { x = { { 1, "a", 0.5 } } } } }, "Z", "x"), nil, "a damaged point answers nothing")
  eq(P.Get({ placePoints = { Z = { x = { { 1, 0.5, 0.5 } } } } }, "Z", "x"), 1, "a plain point answers")
  eq(select(2, P.Count({ placePoints = { Z = "junk", Y = { x = "junk" } } })), 0, "damaged entries count as nothing")

  -- ## The bounds: points a place, places
  db = {}
  for i = 1, 20 do P.Record(db, "Z", "x", 1, 0.05 * i, 0.5, i) end
  local pts = db.placePoints.Z.x
  eq(#pts, P.MAX_POINTS, "a place keeps at most MAX_POINTS points")
  eq(pts[#pts][2], 1, "the newest is kept (x 1.0)")
  eq(pts[1][2], 0.85, "the oldest went first")
  eq(select(2, P.Get(db, "Z", "x")), 1, "Get answers the newest")
  db = {}
  for i = 1, P.MAX_PLACES + 50 do P.Record(db, "Zone " .. i, "s", 1, 0.5, 0.5, i) end
  eq(P.Count(db), P.MAX_PLACES, "at most MAX_PLACES places")
  eq(P.Get(db, "Zone 1", "s"), nil, "the place stored longest ago went")
  eq(P.Get(db, "Zone 50", "s"), nil, "...and the next")
  eq(P.Get(db, "Zone 51", "s"), 1, "a newer one stays")
  eq(P.Get(db, "Zone " .. (P.MAX_PLACES + 50), "s"), 1, "the newest is stored")
  local places, points = P.Count(db)
  eq(points <= P.MAX_PLACES * P.MAX_POINTS, true, "the total is bounded")
  -- a place already stored keeps being updated at the cap, without dropping another
  eq(P.Record(db, "Zone 51", "s", 1, 0.9, 0.9, 99999), true, "a place at the cap still takes a point")
  eq(P.Count(db), places, "...and no place went for it")
  eq(P.Get(db, "Zone 52", "s"), 1, "no other place went")
  eq(count(db.placePoints) <= P.MAX_PLACES, true, "zones are bounded as well")
  -- farming a place again (a point near one it has, so nothing is stored) keeps it from being the first to go
  eq(P.Record(db, "Zone 52", "s", 1, 0.5, 0.5, 100000), false, "a point near one the place has is not stored")
  P.Record(db, "Zone new", "s", 1, 0.5, 0.5, 100001)
  eq(P.Get(db, "Zone 52", "s"), 1, "...yet the place counts as used: it stays when a new place takes the room")
  eq(P.Get(db, "Zone 53", "s"), nil, "the place stored longest ago went instead")

  -- ## Saved data: new saves have the table; it is this machine's, so an import and EraseRecords keep it, the export leaves it out
  fresh()
  local D, X = A.DB, A.Export
  local d = D.Get()
  eq(type(d.placePoints), "table", "new saves have placePoints")
  d.placePoints = nil
  D.Init()
  eq(type(D.Get().placePoints), "table", "login adds the table to an older save")
  P.Record(D.Get(), "Elwynn Forest", "Goldshire", 1429, 0.42, 0.65, NOW)
  local str = X.Build(D.Get(), NOW)
  local parsed = X.Parse(str)
  eq(parsed and parsed.data.placePoints, nil, "the export string leaves the points out")
  X.Import(str, "replace")
  eq(P.Get(D.Get(), "Elwynn Forest", "Goldshire"), 1429, "a replace import keeps this machine's points")
  D.EraseRecords()
  eq(P.Get(D.Get(), "Elwynn Forest", "Goldshire"), 1429, "erasing records keeps the points (map knowledge, not records)")
  local tidy = { settings = {}, sales = { { char = "Aldric Stonehand-Normal-Alliance" } },
    placePoints = { Z = { x = { t = 1, { 1, 0.5, 0.5 } } } } }
  D.RepairKeys(tidy)
  eq(P.Get(tidy, "Z", "x"), 1, "RepairKeys leaves the points as they are (no character or house keys in them)")
end

-- Tests for FAL-619: the nearest profession trainer that teaches the rank a Level up train pin asks for
-- (Ledger/Trainers.lua over Data/Trainers.lua), and the waypoint a click on the pin sets: Polestar's arrow, else the
-- client's map pin, else none (the tooltip names the trainer). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local T = A.Trainers

  -- ## The generated data: every row has the layout Ledger/Trainers.lua reads
  local rows, bad = 0, {}
  for prof, list in pairs(A.TrainerData) do
    for _, r in ipairs(list) do
      rows = rows + 1
      local ok = type(r[1]) == "number" and type(r[2]) == "string" and (r[3] == "A" or r[3] == "H" or r[3] == "")
        and type(r[4]) == "number" and r[4] >= 1 and r[4] <= 4 and type(r[5]) == "number" and type(r[6]) == "number"
        and type(r[7]) == "number" and type(r[8]) == "number" and type(r[9]) == "number" and r[9] >= 0 and r[9] <= 1
        and type(r[10]) == "number" and r[10] >= 0 and r[10] <= 1
      if not ok then bad[#bad + 1] = prof .. " " .. tostring(r[1]) end
    end
  end
  eq(rows > 50, true, "the data knows trainers")
  eq(table.concat(bad, ", "), "", "every trainer row is well formed")
  local onContinent = {}
  for prof, list in pairs(A.TrainerData) do
    for _, r in ipairs(list) do if r[8] == 1414 or r[8] == 1415 then onContinent[#onContinent + 1] = prof .. " " .. r[1] end end
  end
  eq(table.concat(onContinent, ", "), "", "every trainer's pin goes on a zone map, never on Kalimdor's or the Eastern Kingdoms' map")
  eq(T.RANK_AT[75] == 2 and T.RANK_AT[150] == 3 and T.RANK_AT[225] == 4, true, "75 trains Journeyman, 150 Expert, 225 Artisan")

  -- ## Nearest: rank, side, continent, distance
  local real = A.TrainerData
  A.TrainerData = { Alchemy = {
    { 1, "Near A", "A", 2, 0, 0, 0, 1429, 0.5, 0.5 },
    { 2, "Expert A", "A", 3, 0, 1000, 0, 1453, 0.1, 0.2 },
    { 3, "Artisan H", "H", 4, 0, 1, 1, 1435, 0.3, 0.3 },
    { 4, "Neutral", "", 2, 1, 5, 5, 1446, 0.4, 0.4 },
    { 5, "Kalimdor A", "A", 2, 1, 0, 0, 1438, 0.6, 0.6 },
  } }
  local function id(r) return r and r[1] end
  eq(id(T.Nearest("Alchemy", 75, "Alliance", 1, 1, 0)), 1, "the nearest Alliance trainer on the player's continent")
  eq(select(2, T.Nearest("Alchemy", 75, "Alliance", 1, 1, 0)), true, "measured on the player's continent: called the nearest")
  eq(id(T.Nearest("Alchemy", 150, "Alliance", 1, 1, 0)), 2, "Expert: only a trainer that teaches Expert or higher")
  eq(id(T.Nearest("Alchemy", 75, "Horde", 900, 0, 0)), 3, "a Horde player gets the Horde trainer, never an Alliance one")
  eq(id(T.Nearest("Alchemy", 225, "Horde", 900, 0, 0)), 3, "an Artisan trainer teaches every rank below")
  eq(id(T.Nearest("Alchemy", 75, "Alliance", 1, 1, 1)), 5, "another continent: the nearest there")
  eq(id(T.Nearest("Alchemy", 75, "Horde", 4, 4, 1)), 4, "a trainer for both sides serves the Horde too")
  eq(id(T.Nearest("Alchemy", 75, "Alliance", nil, nil, nil)), 1, "no position: the first that teaches it")
  eq(select(2, T.Nearest("Alchemy", 75, "Alliance", nil, nil, nil)), false, "no position: not called the nearest")
  eq(id(T.Nearest("Alchemy", 150, "Alliance", 0, 0, 1)), 2, "none on the player's continent: the first elsewhere")
  eq(select(2, T.Nearest("Alchemy", 150, "Alliance", 0, 0, 1)), false, "none on the player's continent: not called the nearest")
  eq(T.Nearest("Alchemy", 225, "Alliance", 0, 0, 0), nil, "no Alliance trainer teaches Artisan: none")
  eq(T.Nearest("Alchemy", 300, "Alliance", 0, 0, 0), nil, "a skill no rank is trained at: none")
  eq(T.Nearest("Tailoring", 75, "Alliance", 0, 0, 0), nil, "a profession with no trainers: none")
  eq(id(T.Nearest("Alchemy", 75, nil, 0, 0, 0)), 4, "no faction: only a trainer for both sides")

  -- ## Find: the player's faction and spot from the client, a hidden or secret spot as none
  local names = { "UnitPosition", "UnitFactionGroup", "issecretvalue", "Polestar", "C_Map", "UiMapPoint", "C_SuperTrack" }
  local saved = {}
  for _, k in ipairs(names) do saved[k] = rawget(_G, k) end
  local pos = { 1, 1, 0, 1 }
  rawset(_G, "UnitPosition", function(unit) if unit == "player" and pos then return pos[1], pos[2], pos[3], pos[4] end end)
  rawset(_G, "UnitFactionGroup", function() return "Alliance" end)
  eq(id(T.Find("Alchemy", 75)), 5, "Find reads the player's continent and spot from UnitPosition")
  pos = nil
  eq(id(T.Find("Alchemy", 75)), 1, "no spot (an instance): the first that teaches it")
  local secret = {}
  rawset(_G, "issecretvalue", function(v) return v == secret end)
  pos = { secret, 1, 0, 1 }
  eq(id(T.Find("Alchemy", 75)), 1, "a secret spot counts as none")
  rawset(_G, "UnitPosition", function() error("poisoned") end)
  eq(id(T.Find("Alchemy", 75)), 1, "a failing UnitPosition counts as no spot")
  pos = { 1, 1, 0, 0 }
  rawset(_G, "UnitPosition", function() return pos[1], pos[2], pos[3], pos[4] end)

  -- ## Guide: Polestar's arrow, else the map pin, else none; nothing without a trainer
  local sent, pinned, tracked, canPin = nil, nil, nil, true
  local function polestar(taken)
    rawset(_G, "Polestar", { API = { version = 1 }, Nav = { API = { version = 1, Navigate = function(...) sent = { ... }; return taken end } } })
  end
  rawset(_G, "UiMapPoint", { CreateFromCoordinates = function(map, x, y) return { uiMapID = map, x = x, y = y } end })
  rawset(_G, "C_Map", { CanSetUserWaypointOnMap = function() return canPin end, SetUserWaypoint = function(p) pinned = p end })
  rawset(_G, "C_SuperTrack", { SetSuperTrackedUserWaypoint = function(on) tracked = on end })
  polestar(true)
  local how, r = T.Guide("Alchemy", 75)
  eq(how, "arrow", "with Polestar: its arrow")
  eq(id(r), 1, "...to the nearest trainer")
  eq(sent and sent[1] == "ForeverAuctionatorLedger" and sent[2] == 1429 and sent[3] == 0.5 and sent[4] == 0.5 and sent[5] == "Near A",
    true, "...at the trainer's map point, titled with its name")
  eq(pinned, nil, "...and no map pin")
  polestar(false)
  how = T.Guide("Alchemy", 150)
  eq(how, "pin", "Polestar refuses: the client's map pin")
  eq(pinned and pinned.uiMapID == 1453 and pinned.x == 0.1 and pinned.y == 0.2, true, "...on the trainer's map point")
  eq(tracked, true, "...tracked, so the game shows it")
  rawset(_G, "Polestar", nil)
  pinned, canPin = nil, false
  how, r = T.Guide("Alchemy", 75)
  eq(how == "none" and id(r) == 1, true, "a map that takes no pin: none, with the trainer to name")
  eq(pinned, nil, "...and no pin set")
  rawset(_G, "C_Map", nil)
  eq(T.Guide("Alchemy", 75), "none", "no map pin API: none")
  sent = nil
  polestar(true)
  eq(T.Guide("Alchemy", 225), nil, "no trainer teaches it: nothing")
  eq(sent, nil, "...and no arrow")
  local db = A.DB.Get()
  local was = db.settings.usePolestar
  db.settings.usePolestar = false
  eq(T.Guide("Alchemy", 75), "none", "Use Polestar off: no arrow")
  eq(sent, nil, "...Polestar is not asked")
  db.settings.usePolestar = was

  -- ## ZoneName: the client's name of the trainer's map
  rawset(_G, "C_Map", { GetMapInfo = function(m) return m == 1429 and { name = "Elwynn Forest" } or nil end })
  eq(T.ZoneName(1429), "Elwynn Forest", "the map's name from the client")
  eq(T.ZoneName(1), nil, "an unknown map: no name")
  rawset(_G, "C_Map", nil)
  eq(T.ZoneName(1429), nil, "no map API: no name")

  for _, k in ipairs(names) do rawset(_G, k, saved[k]) end
  A.TrainerData = real
end

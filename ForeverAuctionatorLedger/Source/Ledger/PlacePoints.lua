-- Place points (FAL-506): where on the map the player stood when a gather or a kill happened, per Farming place (zone and
-- subzone as the loot records name them), so a place row can hand Polestar's arrow a spot to walk to. Pure over the db;
-- Recorder/Capture.lua reads the position and calls Record, UI/FarmingPage.lua asks Get.
--
-- AHLEDGER_DB.placePoints[zone][subzone] = { t = last time a point was stored, { uiMapID, x, y }, ... }  (subzone "" = none;
-- x and y are 0-1 map fractions rounded to PRECISION). The saved data stays small by three bounds: at most MAX_POINTS points
-- a place (the oldest goes when a new one comes), a new point within MIN_GAP of one the place has is not stored, and at
-- most MAX_PLACES places (the one stored longest ago goes). Local to this machine: not exported or imported.
--
-- API
--   Record(db, zone, subzone, map, x, y, now) -> true when a point was stored (false: unusable input, or the place has one
--       this close already)
--   Get(db, zone, subzone) -> map, x, y | nil   the newest point of the place; subzone nil = of the newest place in the zone
--   Count(db) -> places, points
local A = AHLedger
local P = {}
A.PlacePoints = P

P.MAX_POINTS = 4
P.MAX_PLACES = 400
P.MIN_GAP = 0.03 -- of the map's width or height: a point nearer than this to one the place has adds nothing
local PRECISION = 1000

local function fraction(v) return type(v) == "number" and v == v and v > 0 and v <= 1 end

local function tbl(v) return type(v) == "table" and v or nil end

function P.Count(db)
  local places, points = 0, 0
  for _, subs in pairs(tbl(db.placePoints) or {}) do
    for _, place in pairs(tbl(subs) or {}) do
      if type(place) == "table" then
        places = places + 1
        points = points + #place
      end
    end
  end
  return places, points
end

-- The place stored longest ago, as zone, subzone (for the cap).
local function oldest(all)
  local zone, sub, at
  for z, subs in pairs(all) do
    for s, place in pairs(tbl(subs) or {}) do
      local t = type(place) == "table" and place.t or 0
      if not at or t < at then zone, sub, at = z, s, t end
    end
  end
  return zone, sub
end

function P.Record(db, zone, subzone, map, x, y, now)
  if type(db) ~= "table" or type(zone) ~= "string" or zone == "" or (subzone ~= nil and type(subzone) ~= "string") then return false end
  if type(map) ~= "number" or map ~= map or map <= 0 or map ~= math.floor(map) or not fraction(x) or not fraction(y) then return false end
  subzone = subzone or ""
  if type(db.placePoints) ~= "table" then db.placePoints = {} end
  local all = db.placePoints
  local place = type(all[zone]) == "table" and type(all[zone][subzone]) == "table" and all[zone][subzone] or nil
  x, y = math.floor(x * PRECISION + 0.5) / PRECISION, math.floor(y * PRECISION + 0.5) / PRECISION
  if place then
    place.t = now or time() -- a place you keep farming is not the one the cap drops, whether or not the point is new
    for _, p in ipairs(place) do
      if p[1] == map and math.abs(p[2] - x) < P.MIN_GAP and math.abs(p[3] - y) < P.MIN_GAP then return false end
    end
  else
    local places = P.Count(db)
    while places >= P.MAX_PLACES do
      local z, s = oldest(all)
      if not z then break end
      all[z][s] = nil
      if next(all[z]) == nil then all[z] = nil end
      places = places - 1
    end
    if type(all[zone]) ~= "table" then all[zone] = {} end
    place = { }
    all[zone][subzone] = place
  end
  place.t = now or time()
  place[#place + 1] = { map, x, y }
  while #place > P.MAX_POINTS do table.remove(place, 1) end
  return true
end

function P.Get(db, zone, subzone)
  local all = type(db) == "table" and tbl(db.placePoints)
  local subs = all and type(zone) == "string" and tbl(all[zone])
  if not subs then return nil end
  local place
  if subzone ~= nil then
    place = tbl(subs[subzone])
  else
    for _, p in pairs(subs) do
      if type(p) == "table" and #p > 0 and (not place or (p.t or 0) > (place.t or 0)) then place = p end
    end
  end
  local pt = place and place[#place]
  if type(pt) == "table" and type(pt[1]) == "number" and fraction(pt[2]) and fraction(pt[3]) then return pt[1], pt[2], pt[3] end
end

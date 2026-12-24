-- Profession trainers (AGB-619): the nearest one that teaches the rank a Level up train pin asks for, over
-- A.TrainerData (Data/Trainers.lua, generated), and the waypoint a click on the pin sets. Only the player's click calls
-- Guide.
local A = AGB
local T = {}
A.Trainers = T

-- The rank a train skill asks for (LU.RANKS): the index in Data/Trainers.lua (1 Apprentice .. 4 Artisan).
T.RANK_AT = { [75] = 2, [150] = 3, [225] = 4 }

local SIDE = { Alliance = "A", Horde = "H" }

-- The trainer row of prof (English name) that teaches the rank skill asks for, open to side ("Alliance" or "Horde"; a
-- row for both sides serves any player), nearest the world spot x (north), y (west) on continent inst (UnitPosition's).
-- No spot, or none on the player's continent: the first such row (by npcID). Returns the row and true when it is the
-- nearest (measured on the player's continent), false for that first row; nil when no known trainer teaches it.
function T.Nearest(prof, skill, side, x, y, inst)
  local rows, rank = A.TrainerData[prof], T.RANK_AT[skill]
  if not (rows and rank) then return nil end
  local s = SIDE[side]
  local first, best, bestD
  for _, r in ipairs(rows) do
    if r[4] >= rank and (r[3] == "" or r[3] == s) then
      first = first or r
      if x and r[5] == inst then
        local d = (r[6] - x) ^ 2 + (r[7] - y) ^ 2
        if not bestD or d < bestD then best, bestD = r, d end
      end
    end
  end
  if best then return best, true end
  if first then return first, false end
  return nil
end

-- The player's world spot from UnitPosition: x (north), y (west), continent; nil when the client hides it (an
-- instance), fails or answers with secret values.
local function spot()
  if not UnitPosition then return nil end
  local ok, x, y, _, inst = pcall(UnitPosition, "player")
  local R = A.Util.Readable
  if ok and type(x) == "number" and type(y) == "number" and type(inst) == "number" and R(x) and R(y) and R(inst) then
    return x, y, inst
  end
end

-- Nearest for the logged-in player: the client's faction and spot. Returns the row and whether it is the nearest.
function T.Find(prof, skill)
  local side = UnitFactionGroup and UnitFactionGroup("player")
  return T.Nearest(prof, skill, side, spot())
end

-- The client's map pin on map, x, y (0-1), super-tracked so the game shows it. false when the client has no pin API,
-- the map takes none or a call fails.
local function mapPin(map, x, y)
  local C = C_Map
  if not (C and C.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates) then return false end
  if C.CanSetUserWaypointOnMap then
    local ok, can = pcall(C.CanSetUserWaypointOnMap, map)
    if not (ok and can) then return false end
  end
  local ok, point = pcall(UiMapPoint.CreateFromCoordinates, map, x, y)
  if not (ok and point and pcall(C.SetUserWaypoint, point)) then return false end
  local ST = C_SuperTrack
  if ST and ST.SetSuperTrackedUserWaypoint then pcall(ST.SetSuperTrackedUserWaypoint, true) end
  return true
end

-- A waypoint to the nearest trainer of prof that teaches the rank skill asks for: Polestar's arrow when it takes it
-- ("arrow"), else the client's map pin ("pin"), else "none" (the caller names the trainer). Returns how and the trainer
-- row, or nil when no known trainer teaches it. Runs only on the player's click.
function T.Guide(prof, skill)
  local r = T.Find(prof, skill)
  if not r then return nil end
  if A.Polestar.Navigate(r[8], r[9], r[10], r[2]) then return "arrow", r end
  if mapPin(r[8], r[9], r[10]) then return "pin", r end
  return "none", r
end

-- The client's name of a uiMapID (C_Map.GetMapInfo), or nil.
function T.ZoneName(map)
  local C = C_Map
  if not (C and C.GetMapInfo) then return nil end
  local ok, info = pcall(C.GetMapInfo, map)
  local name = ok and type(info) == "table" and info.name
  if type(name) == "string" and A.Util.Readable(name) and name ~= "" then return name end
end

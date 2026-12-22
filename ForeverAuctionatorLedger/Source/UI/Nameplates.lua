-- Mob worth on nameplates (FAL-495; off by default: settings.plateWorth, Settings > Bags and loot > Farming). On the
-- nameplate of a mob you looted, what a kill gave you on average: Farming.OwnMob's perKill, the mob tooltip's "Per kill"
-- (its drops at today's Auctionator price, before the AH cut, and its coin), as "12s/kill", grey under
-- Farming.FEW_KILLS kills, none under settings.plateWorthMin. settings.plateWorthAt puts it above, below, left or right
-- of the plate (of its UnitFrame when it has one: Blizzard's, which Plater and ElvUI hide and draw their own beside),
-- plateWorthSize is its point size, plateWorthX and plateWorthY nudge it.
-- Off, nothing is registered. On: one font string per plate, made the first time the plate shows a worth: drawn at
-- NAME_PLATE_UNIT_ADDED, hidden at NAME_PLATE_UNIT_REMOVED (the game hands the plate to another unit), and redrawn by
-- Apply (a setting changed) and after each build of your mobs (Farming.OnOwnBuilt: the first build comes a frame after
-- the first plate asks). The plates ask for a new build only when the last is OWN_MAX_AGE old (PLATE_TTL), not
-- OWN_TTL after each loot as a hover does: while farming that would rebuild the whole loot history every 30 seconds.
-- A forbidden plate, a secret unit token or name, a player and a player's pet are left alone. While an addon
-- restriction is on (OtherGold.restricted: Midnight's combat in an instance) every text hides and no unit is read; its
-- end redraws them. Reads only; no OnUpdate.
local A = FAL
local L = A.L
local U = A.Util
local NP = {}
A.Nameplates = NP

NP.MIN_WORTHS = { 0, 100, 1000, 5000, 10000, 50000 } -- any, 1s, 10s, 50s, 1g, 5g
NP.MIN_WORTH = 100
NP.PLACES = { "above", "below", "left", "right" }
NP.PLACE_LABEL = { above = L["Above"], below = L["Below"], left = L["Left"], right = L["Right"] }
NP.ANCHOR = { above = { "BOTTOM", "TOP" }, below = { "TOP", "BOTTOM" }, left = { "RIGHT", "LEFT" },
  right = { "LEFT", "RIGHT" } } -- the text's point, the plate's
NP.SIZES = { 8, 9, 10, 12, 14, 16 }
NP.SIZE = 10
NP.NUDGES = { -20, -15, -10, -8, -6, -4, -2, 0, 2, 4, 6, 8, 10, 15, 20 } -- pixels
NP.PLATE_TTL = A.Farming.OWN_MAX_AGE -- seconds: see the head of the file

local function inList(list, v)
  for _, x in ipairs(list) do if x == v then return true end end
  return false
end

-- settings.plateWorth with its default (off); s = db.settings.
function NP.Enabled(s) return s ~= nil and s.plateWorth == true end
-- settings.plateWorthMin when it is one of MIN_WORTHS (copper), else MIN_WORTH.
function NP.MinWorth(s)
  local v = s and s.plateWorthMin
  return inList(NP.MIN_WORTHS, v) and v or NP.MIN_WORTH
end
-- settings.plateWorthAt when it is one of PLACES, else "above".
function NP.Place(s)
  local v = s and s.plateWorthAt
  return inList(NP.PLACES, v) and v or "above"
end
-- settings.plateWorthSize when it is one of SIZES, else SIZE.
function NP.Size(s)
  local v = s and s.plateWorthSize
  return inList(NP.SIZES, v) and v or NP.SIZE
end
-- settings.plateWorthX, plateWorthY: each one of NUDGES, else 0.
function NP.Nudge(s)
  local x, y = s and s.plateWorthX, s and s.plateWorthY
  return inList(NP.NUDGES, x) and x or 0, inList(NP.NUDGES, y) and y or 0
end

-- The text of a Farming mob: its worth a kill (rounded) as "12s/kill", grey under FEW_KILLS kills; nil without a kill,
-- at nothing, or under MinWorth.
function NP.Text(m, s)
  if not (m and (m.kills or 0) > 0) then return nil end
  local v = U.Round(m.perKill or 0)
  if v <= 0 or v < NP.MinWorth(s) then return nil end
  local txt = L["%s/kill"]:format(U.CoinsUnit(v))
  if m.few then txt = "|c" .. U.COLORS.muted .. txt .. "|r" end
  return txt
end

local units = {} -- [unit token] = its plate, or false until one is read: the plates the game shows now

local function readable(v) return not issecretvalue or not issecretvalue(v) end
local function settings() return A.DB.Get().settings end
local function showing()
  return A.DB.ready and not (A.OtherGold and A.OtherGold.restricted) and NP.Enabled(settings())
end
local function hide(plate)
  local fs = plate and plate.falWorth
  if fs then fs:Hide() end
end

-- The plate of a unit, or nil: none, or a forbidden one.
local function plateOf(unit)
  local np = C_NamePlate
  if not (np and np.GetNamePlateForUnit) then return nil end
  local ok, plate = pcall(np.GetNamePlateForUnit, unit)
  if not ok or type(plate) ~= "table" then return nil end
  if plate.IsForbidden then
    local okF, forbidden = pcall(plate.IsForbidden, plate)
    if not okF or not readable(forbidden) or forbidden then return nil end
  end
  return plate
end

-- The Farming mob a unit is, by its name, or nil: a secret name, a player or a player's pet, a mob you never looted.
local function mobOf(unit)
  local name = UnitName and UnitName(unit)
  if not (readable(name) and type(name) == "string") then return nil end
  local p = UnitIsPlayer and UnitIsPlayer(unit)
  if not readable(p) or p then return nil end
  p = UnitPlayerControlled and UnitPlayerControlled(unit)
  if not readable(p) or p then return nil end
  return A.Farming.OwnMob(A.DB.Get(), name, time(), NP.PLATE_TTL)
end

local function place(fs, plate, s)
  local at, x, y = NP.Place(s), NP.Nudge(s)
  local anchor = type(plate.UnitFrame) == "table" and plate.UnitFrame or plate
  if fs.falAt ~= at or fs.falX ~= x or fs.falY ~= y or fs.falAnchor ~= anchor then
    local a = NP.ANCHOR[at]
    fs:ClearAllPoints()
    fs:SetPoint(a[1], anchor, a[2], x, y)
    fs.falAt, fs.falX, fs.falY, fs.falAnchor = at, x, y, anchor
  end
  local size = NP.Size(s)
  if fs.falSize ~= size then
    fs:SetFont(fs:GetFont() or STANDARD_TEXT_FONT, size, "OUTLINE")
    fs.falSize = size
  end
end

local function draw(unit)
  local plate = units[unit]
  if not showing() then return hide(plate) end
  if not plate then
    plate = plateOf(unit)
    if not plate then return end
    units[unit] = plate
  end
  local s = settings()
  local text = NP.Text(mobOf(unit), s)
  local fs = plate.falWorth
  if not text then return hide(plate) end
  if not fs then
    if type(plate.CreateFontString) ~= "function" then return end
    fs = plate:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    plate.falWorth = fs
  end
  place(fs, plate, s)
  fs:SetText(text)
  fs:Show()
end

local function added(_, unit)
  if not (readable(unit) and type(unit) == "string") then return end
  units[unit] = false
  draw(unit)
end
local function removed(_, unit)
  if not (readable(unit) and type(unit) == "string") then return end
  hide(units[unit])
  units[unit] = nil
end

-- The units of the plates the game shows now (the forbidden ones are not in GetNamePlates).
local function scan()
  local np = C_NamePlate
  if not (np and np.GetNamePlates) then return end
  local ok, plates = pcall(np.GetNamePlates)
  if not ok or type(plates) ~= "table" then return end
  for _, plate in ipairs(plates) do
    local okU, unit = pcall(function()
      return plate.namePlateUnitToken or (type(plate.UnitFrame) == "table" and plate.UnitFrame.unit) or nil
    end)
    if okU and readable(unit) and type(unit) == "string" then units[unit] = false end
  end
end

-- Only while on are the plate events and the build and restriction hooks registered; switching on reads the plates
-- already shown, switching off hides every text and forgets them.
local on, offBuilt, offRestricted
local function setOn(want)
  if want == on then return end
  on = want
  if want then
    A.Events.Register("NAME_PLATE_UNIT_ADDED", added)
    A.Events.Register("NAME_PLATE_UNIT_REMOVED", removed)
    offBuilt = A.Farming.OnOwnBuilt(NP.Apply)
    offRestricted = A.OtherGold.OnRestricted(NP.Apply)
    scan()
  else
    A.Events.Unregister("NAME_PLATE_UNIT_ADDED", added)
    A.Events.Unregister("NAME_PLATE_UNIT_REMOVED", removed)
    if offBuilt then offBuilt(); offBuilt = nil end
    if offRestricted then offRestricted(); offRestricted = nil end
    for unit, plate in pairs(units) do hide(plate); units[unit] = nil end
  end
end
-- Whether the plate events are registered (tests).
function NP.Listening() return on == true end

-- Switch on or off with the setting, then redraw every plate shown: a setting changed (or a profile, reset or import),
-- a build of your mobs came in, a restriction began or ended. Restricted, it hides them.
function NP.Apply()
  setOn(A.DB.ready and NP.Enabled(settings()) or false)
  for unit in pairs(units) do
    local ok, err = pcall(draw, unit)
    if not ok then A.LogError("Nameplates", err) end
  end
end

A.Events.Register("PLAYER_LOGIN", function() NP.Apply() end)
A.Modules.Subscribe(function(key) if key == nil then NP.Apply() end end)

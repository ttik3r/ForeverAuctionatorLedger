-- Adapter for Polestar (the guide addon), through its public API (docs/API.md in Polestar-Guides/polestar): the one
-- file that names the Polestar global. Polestar.API.version must be 1; each call runs under pcall with type checks, and
-- a bad, missing or secret answer counts as none: without Polestar, or with a Polestar this code was not written for,
-- nothing here changes what the addon does. Runtime calls only; no Polestar code or data is copied.
local A = FAL
local P = {}
A.Polestar = P

-- Use Polestar is on unless settings.usePolestar is false (Settings > Your data > Integrations); off, every call here acts as if
-- Polestar were not loaded.
local function used()
  local db = A.DB.Get()
  return not (db and db.settings and db.settings.usePolestar == false)
end

local function loadedApi() -- Polestar.API when it is the version this adapter was written for
  local ok, v = pcall(function()
    local p = Polestar
    local a = type(p) == "table" and p.API
    return type(a) == "table" and a.version == 1 and a or nil
  end)
  return ok and v or nil
end

local function api() return used() and loadedApi() or nil end -- the same, while Use Polestar is on

-- True while Polestar is loaded with a version 1 API and Use Polestar is on.
function P.Loaded() return api() ~= nil end

-- Does a quest in the log, or one ahead in the guide the player runs, still ask for the item
-- (Polestar.API.IsItemNeeded)? false means "not known to be needed": it is also the answer for an item no quest names
-- and while Polestar's quest database is not loaded, so callers keep their own checks too.
function P.Needed(itemID)
  if type(itemID) ~= "number" or not A.Util.Readable(itemID) then return false end
  local a = api()
  if not a or type(a.IsItemNeeded) ~= "function" then return false end
  local ok, v = pcall(a.IsItemNeeded, itemID)
  return ok and v == true
end

-- Can Guide me to a recipe's source run: Polestar loaded with the calls it needs (Lookup.BuildGuide, RegisterGuide,
-- Engine.SetGuide).
function P.CanGuide()
  local ok, v = pcall(function()
    local p = Polestar
    return api() ~= nil and type(p.Lookup) == "table" and type(p.Lookup.BuildGuide) == "function"
      and type(p.RegisterGuide) == "function" and type(p.Engine) == "table" and type(p.Engine.SetGuide) == "function"
  end)
  return ok and v == true
end

-- Sets Polestar's guide to the source of a recipe item: BuildGuide("recipe", itemID), RegisterGuide, SetGuide (what its
-- own Lookup does, without opening a tab). The first answer is true; otherwise false and a reason for the caller to say:
-- Polestar's own ("unknown": no data for it, "nosource", "noguide", "nolocation"), the text RegisterGuide refused it with,
-- "refused" (SetGuide said no), "missing" (not loaded) or "error" (a call failed). Runs only on the player's click.
function P.GuideRecipe(itemID)
  if type(itemID) ~= "number" or not A.Util.Readable(itemID) or not P.CanGuide() then return false, "missing" end
  local ok, guide, why = pcall(function() return Polestar.Lookup.BuildGuide("recipe", itemID) end)
  if not ok then return false, "error" end
  if type(guide) ~= "table" or type(guide.id) ~= "string" then return false, type(why) == "string" and why or "unknown" end
  local reg, rok, rwhy = pcall(function() return Polestar.RegisterGuide(guide) end)
  if not reg then return false, "error" end
  if rok ~= true then return false, type(rwhy) == "string" and rwhy or "error" end
  local set, sok = pcall(function() return Polestar.Engine.SetGuide(guide.id) end)
  if not set then return false, "error" end
  if sok ~= true then return false, "refused" end
  return true
end

-- The guide moved on (or changed): which items are needed ahead changes with it, so the bag list is built again.
-- Polestar calls the handler inside its own message dispatch: it only asks for a debounced pass. Hooked whenever Polestar
-- is loaded, so turning Use Polestar on later needs no reload; while it is off the handler does nothing.
A.Events.Register("PLAYER_LOGIN", function()
  local ok, on = pcall(function() local p = Polestar; return type(p) == "table" and type(p.On) == "function" and p.On end)
  if not (ok and on and loadedApi()) then return end
  local function moved()
    local SA = A.SellAdvisor
    if used() and SA and SA.Request then SA.Request() end
  end
  for _, msg in ipairs({ "GUIDE_CHANGED", "STEP_CHANGED" }) do pcall(on, msg, moved) end
end)

-- Polestar.Nav.API when it is the version this adapter was written for (its arrow and travel planner, a table of its own),
-- and Use Polestar is on.
local function nav()
  if not used() then return nil end
  local ok, v = pcall(function()
    local p = Polestar
    local n = type(p) == "table" and p.Nav
    local a = type(n) == "table" and n.API
    return type(a) == "table" and a.version == 1 and type(a.Navigate) == "function" and a or nil
  end)
  return ok and v or nil
end

-- Can Guide me to a map point run: Polestar loaded with its Nav API at version 1.
function P.CanNavigate() return nav() ~= nil end

-- Sets Polestar's arrow to a map point (Polestar.Nav.API.Navigate): map a uiMapID, x and y 0-1 map fractions, title the
-- name the arrow shows. true when Polestar took it; false when it is not there, the point is unusable or it said no.
-- Runs only on the player's click.
function P.Navigate(map, x, y, title)
  local a = nav()
  if not a or type(title) ~= "string" then return false end
  if type(map) ~= "number" or type(x) ~= "number" or type(y) ~= "number" then return false end
  if not (A.Util.Readable(map) and A.Util.Readable(x) and A.Util.Readable(y)) then return false end
  local ok, took = pcall(a.Navigate, "ForeverAuctionatorLedger", map, x, y, title)
  return ok and took == true
end

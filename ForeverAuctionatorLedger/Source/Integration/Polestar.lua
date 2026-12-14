-- Adapter for Polestar (the guide addon), through its public API (docs/API.md in Polestar-Guides/polestar): the one
-- file that names the Polestar global. Polestar.API.version must be 1; each call runs under pcall with type checks, and
-- a bad, missing or secret answer counts as none: without Polestar, or with a Polestar this code was not written for,
-- nothing here changes what the addon does. Runtime calls only; no Polestar code or data is copied.
local A = AHLedger
local P = {}
A.Polestar = P

local function api() -- Polestar.API when it is the version this adapter was written for
  local ok, v = pcall(function()
    local p = Polestar
    local a = type(p) == "table" and p.API
    return type(a) == "table" and a.version == 1 and a or nil
  end)
  return ok and v or nil
end

-- True while Polestar is loaded with a version 1 API.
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

-- The guide moved on (or changed): which items are needed ahead changes with it, so the bag list is built again.
-- Polestar calls the handler inside its own message dispatch: it only asks for a debounced pass.
A.Events.Register("PLAYER_LOGIN", function()
  local ok, on = pcall(function() local p = Polestar; return type(p) == "table" and type(p.On) == "function" and p.On end)
  if not (ok and on and api()) then return end
  local function moved()
    local SA = A.SellAdvisor
    if SA and SA.Request then SA.Request() end
  end
  for _, msg in ipairs({ "GUIDE_CHANGED", "STEP_CHANGED" }) do pcall(on, msg, moved) end
end)

-- The C_AuctionHouse calls the live AH searches share (Ledger/Sniper.lua, Ledger/UndercutScan.lua): each call guarded
-- (missing on the client: false, "missing"; an error: false, err), the throttle rule, the price sort, the AH open state.
-- Every search still needs the player's press; nothing here sends one by itself.
local A = AHLedger
local AS = {}
A.AHSearch = AS

local open = false

local function cah() return type(C_AuctionHouse) == "table" and C_AuctionHouse or nil end

-- pcall of C_AuctionHouse[name](...): ok, results; false, "missing" when the client lacks it.
function AS.Call(name, ...)
  local api = cah()
  if not (api and type(api[name]) == "function") then return false, "missing" end
  return pcall(api[name], ...)
end

function AS.Has(name) local api = cah(); return api ~= nil and type(api[name]) == "function" end

-- The server takes no search now (IsThrottledMessageSystemReady() is false).
function AS.Throttled()
  if AS.Has("IsThrottledMessageSystemReady") then
    local ok, ready = AS.Call("IsThrottledMessageSystemReady")
    if ok and ready == false then return true end
  end
  return false
end

-- Cheapest first.
function AS.Sorts()
  local E = type(Enum) == "table" and Enum.AuctionHouseSortOrder
  if E and E.Price then return { { sortOrder = E.Price, reverseSort = false } } end
  return {}
end

-- The Auction House is open: since AUCTION_HOUSE_SHOW, or its frame is shown.
function AS.Open()
  if open then return true end
  local ok, shown = pcall(function() return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end)
  return ok and shown == true
end

A.Events.Register("AUCTION_HOUSE_SHOW", function() open = true end)
A.Events.Register("AUCTION_HOUSE_CLOSED", function() open = false end)

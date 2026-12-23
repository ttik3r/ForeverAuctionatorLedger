-- The merchant window (FAL-689): reads each slot of a merchant's list (Recipes.lua records the recipe items from it)
-- and, on MERCHANT_SHOW, records every item the merchant sells with its npc, zone, price, stack size, stock and
-- currency (Ledger/MerchantItems.lua), for Plan's merchant resale feed. Every call is guarded. Nothing here buys.
local A = FAL
local M = {}
A.Merchant = M

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b, c, d, e, f, g, h = pcall(fn, ...)
  if ok then return a, b, c, d, e, f, g, h end
  return nil
end

local function readable(v) if type(v) == "string" and A.Util.Readable(v) and v ~= "" then return v end end

-- One merchant slot: itemID, price in copper of one purchase (nil when it costs something else), other currency name,
-- amount, units one purchase gives (stack size), purchases left (nil = unlimited) and whether the character can buy it
-- (false: the client says it cannot, e.g. a standing it lacks).
function M.Slot(i)
  local id = call(GetMerchantItemID, i)
  if type(id) ~= "number" then id = A.Util.ItemIDFromLink(call(GetMerchantItemLink, i)) end
  if type(id) ~= "number" then return nil end
  local price, stack, avail, buyable, extended
  local info = C_MerchantFrame and call(C_MerchantFrame.GetItemInfo, i)
  if type(info) == "table" then
    price, stack, avail, buyable, extended = info.price, info.stackCount, info.numAvailable, info.isPurchasable, info.hasExtendedCost
  else
    local _, _, p, q, n, ok, _, ext = call(GetMerchantItemInfo, i)
    price, stack, avail, buyable, extended = p, q, n, ok, ext
  end
  local currency, amount
  if extended and (tonumber(call(GetMerchantItemCostInfo, i)) or 0) > 0 then
    local _, value, link, name = call(GetMerchantItemCostItem, i, 1)
    currency = readable(name) or (type(link) == "string" and A.Util.NameFromLink(link)) or nil
    amount = tonumber(value)
  end
  avail = tonumber(avail)
  return id, type(price) == "number" and price or nil, currency, amount, tonumber(stack) or 1,
    (avail and avail >= 0) and avail or nil, buyable ~= false
end

-- The open window's items the character can buy for gold, for the window's marks (UI/MerchantMarks.lua): { { slot,
-- itemID, price (copper of one unit: the purchase's price over its stack), stack, stock (purchases left; nil =
-- unlimited) } }. Items sold for another currency, and those the client says the character cannot buy, are left out.
function M.Wares()
  local out = {}
  for i = 1, tonumber(call(GetMerchantNumItems)) or 0 do
    local id, price, currency, _, stack, stock, buyable = M.Slot(i)
    if id and price and price > 0 and not currency and buyable then
      stack = math.max(1, stack)
      out[#out + 1] = { slot = i, itemID = id, price = price / stack, stack = stack, stock = stock }
    end
  end
  return out
end

-- On MERCHANT_SHOW: every item the merchant sells, under the character's faction, while the Vendor module is on (Plan's
-- merchant resale is its tool). Returns how many were recorded.
function M.OnShow()
  if not A.DB.ready or not A.Modules.On("vendor") then return 0 end
  local npc = A.Recipes.NpcID(call(UnitGUID, "npc"))
  local n = tonumber(call(GetMerchantNumItems)) or 0
  if not npc or n <= 0 then return 0 end
  local db, MI, now = A.DB.Get(), A.MerchantItems, time()
  local faction, char = MI.Faction(), A.Util.Char()
  local name, zone = readable(call(UnitName, "npc")), readable(call(GetRealZoneText))
  local seen = 0
  for i = 1, n do
    local id, price, currency, amount, stack, stock, buyable = M.Slot(i)
    if id and MI.Record(db, faction, id, npc, { name = name, zone = zone, price = price, currency = currency, amount = amount,
      stack = stack, stock = stock, buyable = buyable }, char, now) then
      seen = seen + 1
    end
  end
  if seen > 0 then A.Data.Changed() end
  return seen
end

A.Events.Register("MERCHANT_SHOW", function()
  local ok, err = pcall(M.OnShow)
  if not ok then A.LogError("merchant items", err) end
end)

-- Purchases: the buyer invoice mail is the source of truth. The purchase
-- events are only logged as timestamps in pendingPurchase.
local A = AHLedger
local P = {}
A.Purchase = P

local KEEP = 2 * 86400

local function nameOfID(id)
  if not (id and C_Item and C_Item.GetItemNameByID) then return nil end
  local ok, n = pcall(C_Item.GetItemNameByID, id)
  return ok and n or nil
end

-- Item id for a name the client has cached (bags, bank, seen links); nil otherwise.
function P.IDForName(name)
  if not (name and C_Item and C_Item.GetItemInfoInstant) then return nil end
  local ok, id = pcall(C_Item.GetItemInfoInstant, name)
  return ok and type(id) == "number" and id or nil
end

-- The invoice mail carries only the item name. Match it to the newest purchase event of this
-- character (within KEEP) that remembered an item id whose name agrees, else ask the client cache.
local function resolveID(db, info)
  if info.itemID then return info.itemID end
  local me, now = A.Util.Char(), info.t or time()
  local list = db.pendingPurchase or {}
  local best
  for _, e in ipairs(list) do
    if e.itemID and e.char == me and now - e.t <= KEEP and nameOfID(e.itemID) == info.itemName
       and (not best or e.t >= best.t) then
      best = e
    end
  end
  return best and best.itemID or P.IDForName(info.itemName)
end

-- info: itemName, qty, price (total paid, copper), t, itemID (optional)
function P.Record(info)
  local db = A.DB.Get()
  local rec = {
    itemName = info.itemName, qty = info.qty, price = info.price,
    unit = info.qty > 0 and math.floor(info.price / info.qty) or info.price,
    seller = info.seller, t = info.t,
    itemID = resolveID(db, info),
  }
  A.DB.Stamp(rec)
  table.insert(db.purchases, rec)
  A.Data.Changed()
  return rec
end

-- Commodity buys give no item id on the success event: remember it from the confirm call.
local commodityID

local function onPurchaseEvent(event, arg)
  if not A.DB.ready then return end
  local id
  if event == "ITEM_PURCHASED" then
    if type(arg) == "number" then id = arg end
  else
    id, commodityID = commodityID, nil
  end
  local list, now = A.DB.Get().pendingPurchase, time()
  table.insert(list, { t = now, event = event, char = A.Util.Char(), itemID = id })
  for i = #list, 1, -1 do
    if now - list[i].t > KEEP then table.remove(list, i) end
  end
end

function P.RememberCommodity(itemID)
  if type(itemID) == "number" then commodityID = itemID end
end

A.Events.Register("COMMODITY_PURCHASE_SUCCEEDED", onPurchaseEvent)
A.Events.Register("ITEM_PURCHASED", onPurchaseEvent)

function P.InstallHooks()
  if C_AuctionHouse and hooksecurefunc then
    for _, fn in ipairs({ "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase" }) do
      pcall(hooksecurefunc, C_AuctionHouse, fn, function(id) P.RememberCommodity(id) end)
    end
  end
end

A.OnReady(P.InstallHooks)

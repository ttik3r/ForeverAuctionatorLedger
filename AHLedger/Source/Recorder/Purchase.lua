-- Purchases: the buyer invoice mail is the source of truth. The purchase
-- events are only logged as timestamps in pendingPurchase.
local A = AHLedger
local P = {}
A.Purchase = P

local KEEP = 2 * 86400

-- info: itemName, qty, price (total paid, copper), t
function P.Record(info)
  local db = A.DB.Get()
  local rec = {
    itemName = info.itemName, qty = info.qty, price = info.price,
    unit = info.qty > 0 and math.floor(info.price / info.qty) or info.price,
    seller = info.seller, t = info.t,
  }
  A.DB.Stamp(rec)
  table.insert(db.purchases, rec)
  A.Data.Changed()
  return rec
end

local function onPurchaseEvent(event)
  if not A.DB.ready then return end
  local list, now = A.DB.Get().pendingPurchase, time()
  table.insert(list, { t = now, event = event, char = A.Util.Char() })
  for i = #list, 1, -1 do
    if now - list[i].t > KEEP then table.remove(list, i) end
  end
end

A.Events.Register("COMMODITY_PURCHASE_SUCCEEDED", onPurchaseEvent)
A.Events.Register("ITEM_PURCHASED", onPurchaseEvent)

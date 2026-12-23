-- What merchants sell (FAL-689): every item on a merchant's list, recorded when its window opens
-- (Recorder/Merchant.lua), per faction, for Plan's merchant resale feed (Plan.FromMerchant: buy it at the merchant,
-- post it on the AH). Pure Lua (offline tests).
-- Saved data:
--   AHLEDGER_DB.merchantItems[faction][itemID][npcID] = { n = merchant name, z = zone, c = price of one purchase in
--     copper (nil when it costs something else), q = units one purchase gives (the stack size), lim = purchases left
--     when the stock is limited, cur = other currency name, amt = its amount, rep = { [char] = true | false } (only for
--     an item some character could not buy: who could), t = last seen }. At most MAX_SEEN merchants per item, newest kept.
-- An item a character could not buy (the client's isPurchasable: a standing it lacks) is offered only to the characters
-- seen able to buy it there.
local A = FAL
local MI = {}
A.MerchantItems = MI

MI.MAX_SEEN = 3

-- The character's faction as the data keys it ("Alliance", "Horde"), from the market key (Util.House).
function MI.Faction()
  return A.Util.House():match("%-(%a+)$") or "Neutral"
end

-- Records one item on a merchant's list. info: { name (the merchant's), zone, price (copper of one purchase), stack,
-- stock (purchases left; nil = unlimited), currency, amount, buyable (false: char cannot buy it) }. Returns true when kept.
function MI.Record(db, faction, itemID, npc, info, char, now)
  if type(itemID) ~= "number" or npc == nil or type(info) ~= "table" or type(faction) ~= "string" then return false end
  if type(db.merchantItems) ~= "table" then db.merchantItems = {} end
  local f = db.merchantItems[faction]
  if type(f) ~= "table" then f = {}; db.merchantItems[faction] = f end
  local s = f[itemID]
  if type(s) ~= "table" then s = {}; f[itemID] = s end
  local old = type(s[npc]) == "table" and s[npc] or nil
  local rep = old and old.rep
  if info.buyable == false or rep then
    rep = rep or {}
    if type(char) == "string" then rep[char] = info.buyable ~= false end
  end
  local stack, stock = tonumber(info.stack), tonumber(info.stock)
  s[npc] = { n = info.name, z = info.zone, c = (type(info.price) == "number" and info.price > 0) and info.price or nil,
    q = (stack and stack > 1) and stack or nil, lim = (stock and stock >= 0) and stock or nil,
    cur = info.currency, amt = info.amount, rep = rep, t = now }
  local n, oldest, oldT = 0, nil, nil
  for k, e in pairs(s) do
    n = n + 1
    local t = type(e) == "table" and e.t or 0
    if k ~= npc and (not oldT or t < oldT) then oldest, oldT = k, t end
  end
  if n > MI.MAX_SEEN and oldest ~= nil then s[oldest] = nil end
  return true
end

-- The items char can buy for gold at a merchant of faction: { { itemID, npc, name (the merchant's), zone, price (copper
-- of one unit: the purchase's price over its stack), stack, stock (purchases left; nil = unlimited), t } }, one per
-- item, at its cheapest merchant. Items sold for another currency, and those under a standing char was not seen to have, are left out.
function MI.Rows(db, faction, char)
  local f = type(db.merchantItems) == "table" and db.merchantItems[faction]
  local out = {}
  if type(f) ~= "table" then return out end
  for id, s in pairs(f) do
    local best
    if type(s) == "table" then
      for npc, e in pairs(s) do
        if type(e) == "table" and e.c and not e.cur and not (e.rep and e.rep[char] ~= true) then
          local stack = e.q or 1
          local price = e.c / stack
          if not best or price < best.price then
            best = { itemID = id, npc = npc, name = e.n, zone = e.z, price = price, stack = stack, stock = e.lim, t = e.t }
          end
        end
      end
    end
    out[#out + 1] = best
  end
  table.sort(out, function(a, b) return a.itemID < b.itemID end)
  return out
end

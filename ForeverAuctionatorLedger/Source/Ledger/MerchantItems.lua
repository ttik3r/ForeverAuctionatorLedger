-- What merchants sell (FAL-689): every item on a merchant's list, recorded when its window opens
-- (Recorder/Merchant.lua), per faction, for Plan's merchant resale feed (Plan.FromMerchant: buy it at the merchant,
-- post it on the AH), and MI.Advice, the merchant window's marks (FAL-698, UI/MerchantMarks.lua): any item whose AH net
-- beats its price. Pure Lua (offline tests).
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

-- Resale advice on merchant items (FAL-698): an item is worth buying to resell on the AH when its AH net beats the
-- merchant's price of one unit; that is the whole rule. AH net = the market's sell price (min(safe, today's), the one
-- Plan sells at) after the AH cut, less the deposit of one 24 h post (Plan.MarketInputs' market, cut and deposit, at the
-- resale AH). An item whose price data cannot be trusted (DealMath: stale, thin, volatile, no sales known) has no AH net
-- and is left out, as are sold-out items and those Results' stop list or the ignore list name. How many is information
-- only, never a condition: the units the market sells over the item's window (DealMath's demand, Plan's horizon), less
-- what you hold and list, at most the merchant's stock; no other cap. rows: { itemID, price (copper of one unit), stack, stock
-- (purchases left; nil = unlimited), and MerchantItems.Rows' merchant fields }, one per item. Returns { { itemID,
-- unitPrice, sell (the AH price of one unit), sellNet (the AH net of one unit), profit (sellNet - unitPrice), qty (units
-- worth buying), stack, stock, demand (units the AH sells a day), age (days of the AH price), merchant, zone, npc,
-- seenAt } }.
local function judge(db, now, rows)
  local out = {}
  if #rows == 0 then return out end
  local P, s = A.Plan, db.settings or {}
  local inp = P.MarketInputs(db, now, { horizon = P.Horizon(s) })
  local stop, ignored = inp.stop or {}, inp.ignoredItems or {}
  for _, r in ipairs(rows) do
    local id, price = r.itemID, tonumber(r.price)
    if id and price and price > 0 and (r.stock or 1) > 0 and not stop[id] and not ignored[id] then
      local m = inp.marketOf(id)
      local net = m and m.ok and m.sell and A.Market.AfterCut(m.sell, nil, inp.cut) - (inp.depositOf(id) or 0)
      if net and net > price then
        local stack = math.max(1, tonumber(r.stack) or 1)
        local qty = math.max(0, math.ceil(m.demand * (m.hours or inp.hours) / 24) - inp.haveOf(id))
        if r.stock then qty = math.min(qty, r.stock * stack) end
        out[#out + 1] = { itemID = id, unitPrice = price, sell = m.sell, sellNet = net, profit = net - price, qty = qty,
          stack = stack, stock = r.stock, demand = m.demand, age = m.q and m.q.age, merchant = r.name, zone = r.zone,
          npc = r.npc, seenAt = r.t }
      end
    end
  end
  return out
end

-- What is worth buying at the open merchant to resell on the AH (FAL-698): judge on the window's items for gold the
-- character can buy (wares: { itemID, price (copper of one unit), stack, stock }, Merchant.Wares). Returns { [itemID] =
-- judge's entry }; an item the window lists twice is judged at its cheaper slot.
function MI.Advice(db, now, wares)
  local rows, at = {}, {}
  for _, w in ipairs(wares or {}) do
    local r = at[w.itemID]
    if not r then
      r = { itemID = w.itemID }
      at[w.itemID] = r
      rows[#rows + 1] = r
    end
    if not r.price or w.price < r.price then r.price, r.stack, r.stock = w.price, w.stack, w.stock end
  end
  local out = {}
  for _, a in ipairs(judge(db, now, rows)) do out[a.itemID] = a end
  return out
end

-- Every recorded merchant item worth reselling on the AH (FAL-702, Goblinomics > Vendor > Vendor to AH): judge, the
-- coins' rule, on MI.Rows (char's items for gold at its cheapest merchant of faction). The stock is the one seen at the
-- last visit and refills: a limited item counts at least one purchase. Returns the entries and the count of items judged.
function MI.Resale(db, now, faction, char)
  local rows = MI.Rows(db, faction, char)
  for _, r in ipairs(rows) do
    if r.stock then r.stock = math.max(r.stock, 1) end
  end
  return judge(db, now, rows), #rows
end

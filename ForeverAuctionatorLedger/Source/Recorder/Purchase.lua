-- Purchases: the buyer invoice mail is the source of truth. The purchase
-- events are only logged as timestamps in pendingPurchase.
-- Sniper tags (AHL-77): a purchase started from a Sniper hit stashes the hit's context here
-- (StashSnipe, in memory). The purchase event of that item within SNIPE_WINDOW seconds claims it onto
-- its pendingPurchase entry; an unclaimed stash is dropped (DropSnipe, or once it is older than the
-- window). The mail's purchase record then takes the tag of the closest event of the same item and
-- character within SNIPE_MATCH seconds as its `snipe` field, once; a tag that names the unit price paid
-- (single auctions, set at the confirm) only goes to a record at that unit price, so a manual buy that
-- claimed the stash of a refused Sniper bid stays untagged. Purchases made outside the Sniper carry no tag.
-- The stash also keeps the hit's link: the purchase event prices its market price (`mkt`) for that version of the item
-- (random-suffix gear) and keeps the link for the purchase record. A purchase record's `link` is the invoice mail's
-- item link, else that one; purchases without either have none.
local A = AHLedger
local P = {}
A.Purchase = P

local KEEP = 2 * 86400
P.SNIPE_WINDOW = 120  -- seconds from the Sniper press to the purchase event
P.SNIPE_MATCH = 3600  -- seconds between the purchase event and the mail's purchase time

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

-- The version a link names (History.VersionKey: random-suffix gear), nil for none.
local function versionOf(link)
  local H = A.History
  return type(link) == "string" and H and H.VersionKey and H.VersionKey(link) or nil
end

-- The newest purchase event of this character (within KEEP) that matches the item: by item id when
-- the invoice mail gave one (from its attached link), else by remembered id whose name agrees. With the
-- invoice's link, an event of that link's version (or one without a link) comes before a newer one of
-- another version of the item. Second result: whether the event's version can be the record's (false
-- for another version: its market price and link are not this purchase's).
local function findEvent(db, info)
  local me, now = A.Util.Char(), info.t or time()
  local hasLink = type(info.link) == "string"
  local vk = hasLink and versionOf(info.link)
  local best, bestFits
  for _, e in ipairs(db.pendingPurchase or {}) do
    if e.itemID and e.char == me and now - e.t <= KEEP
       and (info.itemID and e.itemID == info.itemID or (not info.itemID and nameOfID(e.itemID) == info.itemName)) then
      local fits = not (hasLink and e.link) or versionOf(e.link) == vk
      if not best or (fits and not bestFits) or (fits == bestFits and e.t >= best.t) then best, bestFits = e, fits end
    end
  end
  return best, bestFits
end

-- Item id: from the mail's link when present, else the event match, else the client cache by name.
local function resolveID(ev, info)
  if info.itemID then return info.itemID end
  return ev and ev.itemID or P.IDForName(info.itemName)
end

-- Market price per unit of an item bought around time t, for a purchase whose invoice was never read:
-- the home market price its purchase event saw, else the home market price now, else the fair value.
-- Returns unit (copper) and item id, or nil when no price is known.
function P.MarketUnit(itemName, t)
  local ev = findEvent(A.DB.Get(), { itemName = itemName, t = t })
  local id = resolveID(ev, { itemName = itemName })
  local unit = ev and ev.mkt or (A.Posting and A.Posting.Market(id))
  if not unit and id and A.Market and A.Market.FairPrice then
    local ok, v = pcall(A.Market.FairPrice, id)
    unit = ok and v or nil
  end
  if type(unit) ~= "number" or unit <= 0 then return nil, id end
  return math.floor(unit + 0.5), id
end

local snipes = {} -- [itemID] = tag stashed by the Sniper, tag.t = when
local snipeLinks = setmetatable({}, { __mode = "k" }) -- [tag] = the hit's item link (not saved with the tag)

function P.StashSnipe(itemID, tag, link)
  if type(itemID) ~= "number" or type(tag) ~= "table" then return end
  tag.t = time()
  snipes[itemID] = tag
  snipeLinks[tag] = type(link) == "string" and link or nil
end

-- Drops the stash of an item (only that tag when given: a newer stash of the item stays).
function P.DropSnipe(itemID, tag)
  if itemID and (tag == nil or snipes[itemID] == tag) then snipes[itemID] = nil end
end

local function claimSnipe(itemID, now)
  for id, s in pairs(snipes) do
    if now - s.t > P.SNIPE_WINDOW then snipes[id] = nil end
  end
  local s = itemID and snipes[itemID]
  if s then snipes[itemID] = nil end
  return s
end

-- The tag of the closest purchase event of this item and character to the mail's time; taken once. A
-- tag with a unit price (single auction) matches only a record at that unit price.
local function takeSnipe(db, itemID, t, unit)
  if not itemID then return nil end
  local me, best, bestD = A.Util.Char(), nil, nil
  for _, e in ipairs(db.pendingPurchase or {}) do
    local s = e.snipe
    if s and e.itemID == itemID and e.char == me and (s.unit == nil or s.unit == unit) then
      local d = math.abs((e.t or 0) - t)
      if d <= P.SNIPE_MATCH and (not bestD or d < bestD) then best, bestD = e, d end
    end
  end
  if not best then return nil end
  local s = best.snipe
  best.snipe = nil
  return s
end

-- info: itemName, qty, price (total paid, copper), t, itemID (optional), mkt (optional), link (optional), ah (optional:
-- the AH of the buy; else the one the matching purchase event saw)
function P.Record(info)
  local db = A.DB.Get()
  local ev, fits = findEvent(db, info)
  local rec = {
    itemName = info.itemName, qty = info.qty, price = info.price,
    unit = info.qty > 0 and math.floor(info.price / info.qty) or info.price,
    seller = info.seller, t = info.t,
    itemID = resolveID(ev, info),
    ah = info.ah or (ev and ev.ah) or nil, -- the AH open when the buy went through (the event knows it; the mail comes later)
    mkt = info.mkt or (ev and fits and ev.mkt) or nil,
    link = info.link or (ev and fits and ev.link) or nil,
  }
  rec.snipe = takeSnipe(db, rec.itemID, info.t or time(), rec.unit)
  A.DB.Stamp(rec)
  table.insert(db.purchases, rec)
  A.Debug("purchase recorded: " .. tostring(rec.itemName) .. " x" .. tostring(rec.qty))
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
  local snipe = claimSnipe(id, now)
  local link = snipe and snipeLinks[snipe]
  table.insert(list, { t = now, event = event, char = A.Util.Char(), itemID = id, ah = A.Util.AH(),
    mkt = A.Posting and A.Posting.Market(id, link), snipe = snipe, link = link })
  for i = #list, 1, -1 do
    if now - list[i].t > KEEP then table.remove(list, i) end
  end
end

-- A purchase is under way or just done: a Confirm or PlaceBid went out (BuyIntent) or a purchase event came, within
-- `window` seconds of `now`. The money it takes is the purchase's, never a cancel fee (FAL-305).
local lastBuyIntent
function P.BuyIntent() lastBuyIntent = time() end

function P.BuyNear(now, window)
  if lastBuyIntent and now - lastBuyIntent >= 0 and now - lastBuyIntent <= window then return true end
  local me = A.Util.Char()
  for i = #A.DB.Get().pendingPurchase, 1, -1 do
    local e = A.DB.Get().pendingPurchase[i]
    if e.char == me and math.abs(now - (e.t or 0)) <= window then return true end
  end
  return false
end

function P.RememberCommodity(itemID)
  if type(itemID) == "number" then commodityID = itemID end
end

A.Events.Register("COMMODITY_PURCHASE_SUCCEEDED", onPurchaseEvent)
A.Events.Register("ITEM_PURCHASED", onPurchaseEvent)

function P.InstallHooks()
  if C_AuctionHouse and hooksecurefunc then
    for _, fn in ipairs({ "StartCommoditiesPurchase", "ConfirmCommoditiesPurchase" }) do
      pcall(hooksecurefunc, C_AuctionHouse, fn, function(id)
        P.RememberCommodity(id)
        if fn == "ConfirmCommoditiesPurchase" then P.BuyIntent() end
      end)
    end
    pcall(hooksecurefunc, C_AuctionHouse, "PlaceBid", function() P.BuyIntent() end)
  end
end

A.OnReady(P.InstallHooks)

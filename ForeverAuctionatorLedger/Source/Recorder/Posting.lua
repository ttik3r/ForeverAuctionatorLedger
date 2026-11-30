-- Records postings from the C_AuctionHouse post calls.
-- The hooks run after the call, but the item is still in the bag until the
-- server answers, so the item location is read immediately.
local A = AHLedger
local P = {}
A.Posting = P

local STALE = 120 -- seconds before an unconfirmed pending posting is dropped

local function itemFromLocation(loc)
  local link, id
  if C_Item then
    local ok, v = pcall(C_Item.GetItemLink, loc); if ok then link = v end
    ok, v = pcall(C_Item.GetItemID, loc); if ok then id = v end
  end
  if not link and C_Container then
    local ok, info = pcall(function() return C_Container.GetContainerItemInfo(loc:GetBagAndSlot()) end)
    if ok and info then link = info.hyperlink end
  end
  id = id or A.Util.ItemIDFromLink(link)
  return link, id
end

-- info: itemID, link, qty, unit, duration, deposit
function P.Add(info)
  local rec = {
    itemID = info.itemID, link = info.link,
    itemName = A.Util.NameFromLink(info.link),
    qty = info.qty, unit = info.unit, duration = info.duration,
    deposit = info.deposit, state = "pending", remaining = info.qty,
  }
  rec.ah = info.ah or A.Util.AH()
  A.DB.Stamp(rec)
  A.DB.Get().postings[rec.id] = rec
  return rec
end

local function dropStale()
  local now, postings = time(), A.DB.Get().postings
  for id, p in pairs(postings) do
    if p.state == "pending" and now - p.t > STALE then postings[id] = nil end
  end
end

function P.OnCreated(auctionID)
  dropStale()
  local oldest
  for _, p in pairs(A.DB.Get().postings) do
    if p.state == "pending" and (not oldest or p.id < oldest.id) then oldest = p end
  end
  if oldest then
    oldest.auctionID = auctionID
    oldest.state = "open"
  end
end

local function hookCommodity(loc, duration, quantity, unitPrice)
  if not A.DB.ready then return end
  local link, id = itemFromLocation(loc)
  local deposit
  if id then
    local ok, d = pcall(C_AuctionHouse.CalculateCommodityDeposit, id, duration, quantity)
    if ok then deposit = d end
  end
  P.Add({ itemID = id, link = link, qty = quantity, unit = unitPrice,
          duration = duration, deposit = deposit })
end

local function hookItem(loc, duration, quantity, bid, buyout)
  if not A.DB.ready then return end
  local link, id = itemFromLocation(loc)
  local deposit
  local ok, d = pcall(C_AuctionHouse.CalculateItemDeposit, loc, duration, quantity)
  if ok then deposit = d end
  local total = (buyout and buyout > 0) and buyout or bid
  local unit = total and quantity and quantity > 0 and math.floor(total / quantity) or total
  P.Add({ itemID = id, link = link, qty = quantity, unit = unit,
          duration = duration, deposit = deposit })
end

A.OnReady(function()
  dropStale()
  if C_AuctionHouse then
    pcall(hooksecurefunc, C_AuctionHouse, "PostCommodity", function(...) pcall(hookCommodity, ...) end)
    pcall(hooksecurefunc, C_AuctionHouse, "PostItem", function(...) pcall(hookItem, ...) end)
  end
  A.Events.Register("AUCTION_HOUSE_AUCTION_CREATED", function(_, id) P.OnCreated(id) end)
end)

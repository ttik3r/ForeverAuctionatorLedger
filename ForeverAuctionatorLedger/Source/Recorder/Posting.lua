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

-- The home market price of an item right now (copper per unit), or nil when unknown.
function P.Market(itemID)
  local H = A.History
  if not (H and H.HomePrice and type(itemID) == "number") then return nil end
  local ok, v = pcall(H.HomePrice, itemID)
  if ok and type(v) == "number" and v > 0 then return v end
  return nil
end

-- info: itemID, link, qty, unit, duration, deposit, mkt (optional, else the home market price now)
function P.Add(info)
  local rec = {
    itemID = info.itemID, link = info.link,
    itemName = A.Util.NameFromLink(info.link),
    qty = info.qty, unit = info.unit, duration = info.duration,
    deposit = info.deposit, state = "pending", remaining = info.qty,
    mkt = info.mkt or P.Market(info.itemID),
  }
  rec.ah = info.ah or A.Util.AH()
  A.DB.Stamp(rec)
  A.DB.Get().postings[rec.id] = rec
  A.Debug("posting recorded: " .. tostring(rec.itemName) .. " x" .. tostring(rec.qty))
  A.Data.Changed()
  return rec
end

local function dropStale()
  local now, postings = time(), A.DB.Get().postings
  for id, p in pairs(postings) do
    if p.state == "pending" and now - p.t > STALE then postings[id] = nil; A.Data.Changed() end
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
    A.Data.Changed()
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

-- Cancel fee: the money change after C_AuctionHouse.CancelAuction. The hook runs before the server
-- answers, so GetMoney() there is the balance before; the next PLAYER_MONEY that lowers it within
-- CANCEL_WINDOW seconds gives the fee, stored on the posting (cancelFee) for its failure record.
local CANCEL_WINDOW = 10
local pendingCancel

local function money()
  if not GetMoney then return nil end
  local ok, v = pcall(GetMoney)
  return ok and type(v) == "number" and v or nil
end

function P.OnCancel(auctionID)
  if not A.DB.ready then return end
  local m = money()
  pendingCancel = m and { auctionID = auctionID, money = m, t = time() } or nil
end

function P.OnMoney()
  local c = pendingCancel
  if not c then return end
  if time() - c.t > CANCEL_WINDOW then pendingCancel = nil; return end
  local m = money()
  if not m or m >= c.money then return end
  pendingCancel = nil
  for _, p in pairs(A.DB.Get().postings) do
    if p.auctionID and p.auctionID == c.auctionID then p.cancelFee = c.money - m; break end
  end
end

-- Passive check of the 2/8/24 h duration mapping: an owned auction's timeLeftSeconds against our
-- posting's expected expiry. A gap over MISMATCH seconds is logged once per session.
local MISMATCH = 3600

function P.CheckDurations(owned, now)
  now = now or time()
  local DH = A.Query and A.Query.DURATION_HOURS or { [1] = 2, [2] = 8, [3] = 24 }
  local byID = {}
  for _, p in pairs(A.DB.Get().postings) do
    if p.state == "open" and p.auctionID then byID[p.auctionID] = p end
  end
  for _, info in ipairs(owned or {}) do
    local left = type(info) == "table" and info.timeLeftSeconds
    local p = type(left) == "number" and byID[info.auctionID]
    local hours = p and DH[p.duration]
    if hours and p.t then
      local gap = math.abs((p.t + hours * 3600 - now) - left)
      if gap > MISMATCH then
        A.Util.DebugLog("duration-mismatch", string.format(
          "posting duration %s (%d h) disagrees with the AH by %.1f h; check the 2/8/24 h mapping",
          tostring(p.duration), hours, gap / 3600))
        return true
      end
    end
  end
  return false
end

local function onOwnedUpdated()
  if not (A.DB.ready and C_AuctionHouse and C_AuctionHouse.GetOwnedAuctions) then return end
  local ok, owned = pcall(C_AuctionHouse.GetOwnedAuctions)
  if ok and type(owned) == "table" then P.CheckDurations(owned, time()) end
end

function P.InstallHooks()
  if C_AuctionHouse and hooksecurefunc then
    pcall(hooksecurefunc, C_AuctionHouse, "PostCommodity", function(...) pcall(hookCommodity, ...) end)
    pcall(hooksecurefunc, C_AuctionHouse, "PostItem", function(...) pcall(hookItem, ...) end)
    pcall(hooksecurefunc, C_AuctionHouse, "CancelAuction", function(id) pcall(P.OnCancel, id) end)
  end
end

A.OnReady(function()
  dropStale()
  P.InstallHooks()
  A.Events.Register("PLAYER_MONEY", P.OnMoney)
  A.Events.Register("OWNED_AUCTIONS_UPDATED", onOwnedUpdated)
  A.Events.Register("AUCTION_HOUSE_AUCTION_CREATED", function(_, id) P.OnCreated(id) end)
end)

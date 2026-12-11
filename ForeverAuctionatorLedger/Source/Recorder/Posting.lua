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

-- The home market price of an item right now (copper per unit), or nil when unknown. link (optional): the price of
-- that version of the item (History.HomePriceOf: a random-suffix version's own price).
function P.Market(itemID, link)
  local H = A.History
  if not (H and H.HomePriceOf and type(itemID) == "number") then return nil end
  local ok, v = pcall(H.HomePriceOf, itemID, link)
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
    mkt = info.mkt or P.Market(info.itemID, info.link),
  }
  rec.ah = info.ah or A.Util.AH()
  A.DB.Stamp(rec)
  A.DB.Get().postings[rec.id] = rec
  A.Debug("posting recorded: " .. tostring(rec.itemName) .. " x" .. tostring(rec.qty))
  A.Data.Changed()
  return rec
end

-- Login pass: pending posts older than STALE never got an answer.
local function dropStale()
  local now, postings = time(), A.DB.Get().postings
  for id, p in pairs(postings) do
    if p.state == "pending" and now - p.t > STALE then postings[id] = nil; A.Data.Changed() end
  end
end

-- The item id of an auction the AH can describe already (feature-detected; nil when it cannot).
local function auctionItemID(auctionID)
  local AH = C_AuctionHouse
  if not (AH and AH.GetAuctionInfoByID) then return nil end
  local ok, info = pcall(AH.GetAuctionInfoByID, auctionID)
  if not ok or type(info) ~= "table" then return nil end
  local id = type(info.itemKey) == "table" and info.itemKey.itemID or nil
  if type(id) ~= "number" and type(info.itemLink) == "string" then id = A.Util.ItemIDFromLink(info.itemLink) end
  return type(id) == "number" and id or nil
end

-- The server answers posts in order, each with AUCTION_HOUSE_AUCTION_CREATED or an AH error. The auction
-- goes to the oldest pending post of its item when the AH names the item, else to the oldest pending post.
-- A failed post is dropped by OnPostError, so it never takes the next post's auction id.
function P.OnCreated(auctionID)
  local itemID = auctionItemID(auctionID)
  local oldest, oldestOfItem
  local now, postings, dropped = time(), A.DB.Get().postings, false
  -- one pass: pending posts older than STALE are dropped, the rest compete for the auction
  for id, p in pairs(postings) do
    if p.state == "pending" then
      if now - p.t > STALE then
        postings[id] = nil; dropped = true
      else
        if not oldest or p.id < oldest.id then oldest = p end
        if itemID and p.itemID == itemID and (not oldestOfItem or p.id < oldestOfItem.id) then oldestOfItem = p end
      end
    end
  end
  if dropped then A.Data.Changed() end
  local p = oldestOfItem or oldest
  if p then
    p.auctionID = auctionID
    p.state = "open"
    A.Data.Changed()
  end
end

-- An AH error soon after a post is that post's answer: the oldest such pending post failed and is dropped.
-- AUCTION_HOUSE_POST_ERROR counts within ERROR_WINDOW seconds of the post. AUCTION_HOUSE_SHOW_ERROR also
-- answers bids, buys and cancels, so it only counts within SHOW_WINDOW seconds, and is ignored when its code
-- (Enum.AuctionHouseError) is one only bids and buys produce, or while a Sniper bid or commodity purchase
-- sent in the last BID_WINDOW seconds may be what failed. Both events can fire for one failure, so errors
-- in the same instant count once.
local ERROR_WINDOW = 10
local SHOW_WINDOW = 2
local BID_WINDOW = 5
local BID_ONLY = { "HigherBid", "BidIncrement", "BidOwn", "ItemNotFound", "MinBid", "DoubleBid", "ItemHasQuote" }
local lastError

-- window: how old (seconds) the failed post may be; ERROR_WINDOW when omitted.
function P.OnPostError(window)
  if not A.DB.ready then return end
  window = window or ERROR_WINDOW
  local stamp = GetTime and GetTime() or time()
  if stamp == lastError then return end
  lastError = stamp
  local now, postings, oldest = time(), A.DB.Get().postings, nil
  for _, p in pairs(postings) do
    if p.state == "pending" and now - (p.t or 0) <= window and (not oldest or p.id < oldest.id) then oldest = p end
  end
  if oldest then
    postings[oldest.id] = nil
    A.Debug("post failed: " .. tostring(oldest.itemName) .. " x" .. tostring(oldest.qty) .. " not recorded")
    A.Data.Changed()
  end
end

local function bidOnly(code)
  local E = type(Enum) == "table" and Enum.AuctionHouseError
  if type(code) ~= "number" or type(E) ~= "table" then return false end
  for _, name in ipairs(BID_ONLY) do
    if E[name] == code then return true end
  end
  return false
end

-- AUCTION_HOUSE_SHOW_ERROR handler (event, code).
function P.OnShowError(_, code)
  if bidOnly(code) then return end
  local S = A.Sniper
  if S and S.SentWithin and S.SentWithin(BID_WINDOW) then return end
  P.OnPostError(SHOW_WINDOW)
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
  -- bid and buyout are per unit: the sell frame's total is quantity x buyout
  local unit = (buyout and buyout > 0) and buyout or bid
  P.Add({ itemID = id, link = link, qty = quantity, unit = unit,
          duration = duration, deposit = deposit })
end

-- Cancel fee: the money change after C_AuctionHouse.CancelAuction. The hook runs before the server
-- answers, so GetMoney() there is the balance before. Cancels wait in order (FIFO); each PLAYER_MONEY that
-- lowers the balance gives the oldest waiting cancel (within CANCEL_WINDOW seconds) its fee, measured from
-- the balance after the previous fee, and stores it on the posting (cancelFee) for its failure record. A
-- drop equal to the deposit of a post made within CANCEL_WINDOW (pending or just opened) is that deposit (a
-- repost after the cancel), not a fee: the balance moves down and no cancel is answered.
local CANCEL_WINDOW = 10
local pendingCancels = {} -- { auctionID, t }, oldest first
local cancelBase          -- the balance the next fee is measured from
local depositsSeen = setmetatable({}, { __mode = "k" }) -- recent posts whose deposit was already taken

local function money()
  if not GetMoney then return nil end
  local ok, v = pcall(GetMoney)
  return ok and type(v) == "number" and v or nil
end

local function expireCancels(now)
  while pendingCancels[1] and now - pendingCancels[1].t > CANCEL_WINDOW do table.remove(pendingCancels, 1) end
end

-- Also marks the cancelled posting with its cancel order (cancelN: one more than any open posting's), so the
-- "Auction canceled" mails close the cancelled postings in the order they were cancelled, and not an older twin of
-- the same item and quantity (Match.fit). A counter, not the time: a mass cancel sends several in one second.
function P.OnCancel(auctionID)
  if not A.DB.ready then return end
  local m, now = money(), time()
  local hit, last = nil, 0
  for _, p in pairs(A.DB.Get().postings) do
    if p.state == "open" then
      if p.cancelN and p.cancelN > last then last = p.cancelN end
      if p.auctionID and p.auctionID == auctionID then hit = p end
    end
  end
  if hit and not hit.cancelN then hit.cancelN = last + 1 end
  if not m then return end
  expireCancels(now)
  if not pendingCancels[1] then cancelBase = m end
  pendingCancels[#pendingCancels + 1] = { auctionID = auctionID, t = now }
end

-- A post made within CANCEL_WINDOW whose deposit is `drop` and not yet taken, or nil.
local function depositPost(drop, now)
  for _, p in pairs(A.DB.Get().postings) do
    if (p.state == "pending" or p.state == "open") and p.deposit == drop and not depositsSeen[p]
       and now - (p.t or 0) <= CANCEL_WINDOW then return p end
  end
end

function P.OnMoney()
  if not pendingCancels[1] then return end
  local now = time()
  expireCancels(now)
  local m = money()
  if not (pendingCancels[1] and m) then return end
  if m >= cancelBase then cancelBase = m; return end -- money came in: later fees are measured from here
  local fee = cancelBase - m
  cancelBase = m
  local dp = depositPost(fee, now)
  if dp then depositsSeen[dp] = true; return end
  -- a purchase made just now took this money (FAL-305)
  if A.Purchase and A.Purchase.BuyNear(now, CANCEL_WINDOW) then return end
  local c = table.remove(pendingCancels, 1)
  for _, p in pairs(A.DB.Get().postings) do
    if p.auctionID and p.auctionID == c.auctionID then p.cancelFee = fee; A.Data.Changed(); break end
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
  A.Events.Register("AUCTION_HOUSE_SHOW_ERROR", P.OnShowError)
  A.Events.Register("AUCTION_HOUSE_POST_ERROR", function() P.OnPostError() end)
end)

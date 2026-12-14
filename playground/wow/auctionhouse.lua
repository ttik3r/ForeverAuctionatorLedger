-- The Auction House as add-ons see it (only loaded when an add-on runs, PG.CLIENT_FILES): C_AuctionHouse over the
-- playground's items and generated listings (data/dummy.lua's search functions), C_Item/C_Container item-location
-- calls over the mock bags, and a Blizzard-like AuctionHouseFrame (Buy, Sell and Auctions display modes, tabs that
-- other add-ons extend, SetDisplayMode/SetPostItem/SelectBrowseResult) replacing the plain-mock stub.
-- Server replies arrive on timers, each query holding the throttle until its reply.
local PG = PG
local noop = PG.noop
local AH = C_AuctionHouse
local REPLY = 0.3

NUM_BAG_SLOTS = NUM_BAG_SLOTS or 4
NUM_TOTAL_EQUIPPED_BAG_SLOTS = NUM_TOTAL_EQUIPPED_BAG_SLOTS or 5
NUM_BANKBAGSLOTS = NUM_BANKBAGSLOTS or 7
BACKPACK_CONTAINER, BANK_CONTAINER = 0, -1
AUCTION_HOUSE_DEFAULT_TITLE = "Auction House"


-- The Buy tab's category tree (Blizzard's AuctionCategories): item classes, each with the subclasses that have names.
local CategoryMixin = { HasFlag = function(self, flag) return self.flags ~= nil and self.flags[flag] == true end }
local function category(name, filters) return CreateFromMixins(CategoryMixin, { name = name, filters = filters }) end
AuctionCategories = {}
for _, c in ipairs({ 2, 4, 1, 0, 16, 7, 9, 3, 8, 12, 15 }) do
  local cat = category(C_Item.GetItemClassInfo(c) or ("Class " .. c), { { classID = c } })
  for s = 0, 20 do
    local sn = C_Item.GetItemSubClassInfo(c, s)
    if sn then
      cat.subCategories = cat.subCategories or {}
      cat.subCategories[#cat.subCategories + 1] = category(sn, { { classID = c, subClassID = s } })
    end
  end
  AuctionCategories[#AuctionCategories + 1] = cat
end

-- Tooltips over AH items (the mock tooltip shows the item as SetItemByID does)
local Tooltip = PG.classes.Tooltip
function Tooltip:SetItemKey(id) if id and PG.itemInfo(id) then self:SetItemByID(id) end end
function Tooltip:SetAuctionItem() end
function Tooltip:SetItemByGUID(guid) local l = C_Item.GetItemLinkByGUID(guid); if l then self:SetHyperlink(l) end end
function Tooltip:SetRecipeReagentItem() end
function Tooltip:SetRecipeResultItem() end
function Tooltip:SetTradeSkillItem() end
function Tooltip:SetCraftItem() end

-- C_Item.GetItemNameByID takes any item info (id, link or name) in the client
local nameById = C_Item.GetItemNameByID
C_Item.GetItemNameByID = function(x) return nameById(C_Item.GetItemIDForItemInfo(x) or x) end

-- Blizzard_AuctionHouseUtil: item names in quality colour, tooltips of result lines.
AuctionHouseUtil = {}
function AuctionHouseUtil.GetItemDisplayTextFromItemKey(key, info, hideSuffix)
  info = info or C_AuctionHouse.GetItemKeyInfo(key)
  if not info then return "" end
  local c = ITEM_QUALITY_COLORS[info.quality or 1] or ITEM_QUALITY_COLORS[1]
  return c.hex .. (info.itemName or "") .. "|r"
end
function AuctionHouseUtil.GetItemQualityColorFromItemKey(key)
  local info = C_AuctionHouse.GetItemKeyInfo(key)
  return (ITEM_QUALITY_COLORS[info and info.quality or 1] or ITEM_QUALITY_COLORS[1]).color
end
function AuctionHouseUtil.LineOnEnterCallback(line, rowData)
  local key = rowData and rowData.itemKey
  GameTooltip:SetOwner(line, "ANCHOR_RIGHT")
  if rowData and rowData.itemLink then GameTooltip:SetHyperlink(rowData.itemLink)
  elseif key then GameTooltip:SetItemKey(key.itemID, key.itemLevel, key.itemSuffix) end
  GameTooltip:Show()
end
function AuctionHouseUtil.LineOnLeaveCallback() GameTooltip:Hide() end
function AuctionHouseUtil.SetOwnerHelpTooltip() end
function AuctionHouseUtil.ConvertCategoryToSearchContext() return 0 end

local function later(sec, fn) C_Timer.After(sec, fn) end
local function fireLater(sec, event, ...) local a = { n = select("#", ...), ... }; later(sec, function() PG.fireEvent(event, unpack(a, 1, a.n)) end) end

-- ## items
local function info(id) return id and PG.itemInfo(id) end
local function idOf(x) return C_Item.GetItemIDForItemInfo(x) end
local sortedIds
local function allIds()
  if not sortedIds then
    sortedIds = {}
    for id in pairs(PG.data.byId or {}) do sortedIds[#sortedIds + 1] = id end
    table.sort(sortedIds)
  end
  return sortedIds
end

-- ## item locations over the mock bags (C_Container)
local function slot(loc)
  if type(loc) ~= "table" or not (loc.IsBagAndSlot and loc:IsBagAndSlot()) then return nil end
  local b, s = loc:GetBagAndSlot()
  return C_Container.GetContainerItemInfo(b, s)
end
C_Item.DoesItemExist = function(loc) return slot(loc) ~= nil end
C_Item.DoesItemExistByID = function(id) return C_Item.GetItemInfoInstant(id) ~= nil end
C_Item.GetItemLink = function(loc) local s = slot(loc); return s and s.hyperlink end
C_Item.GetItemID = function(loc) local s = slot(loc); return s and s.itemID end
C_Item.GetStackCount = function(loc) local s = slot(loc); return s and s.stackCount or 0 end
C_Item.IsBound = function(loc) local s = slot(loc); return s and s.isBound or false end
C_Item.GetItemQuality = function(loc) local s = slot(loc); return s and s.quality end
C_Item.GetItemName = function(loc) local s = slot(loc); return s and C_Item.GetItemNameByID(s.itemID) end
C_Item.GetItemIcon = function(loc) local s = slot(loc); return s and C_Item.GetItemIconByID(s.itemID) end
C_Item.GetCurrentItemLevel = function(loc) local s = slot(loc); local i = s and info(s.itemID); return i and i.ilvl or 1 end
C_Item.GetItemGUID = function(loc)
  local s = slot(loc); if not s then return nil end
  local b, sl = loc:GetBagAndSlot()
  return "Item-0-0-" .. b .. "-" .. sl .. "-" .. s.itemID
end
C_Item.GetItemLinkByGUID = function(guid)
  local b, sl = tostring(guid or ""):match("^Item%-0%-0%-(%-?%d+)%-(%d+)%-%d+$")
  if not b then return nil end
  local s = C_Container.GetContainerItemInfo(tonumber(b), tonumber(sl))
  return s and s.hyperlink
end
C_Item.IsLocked = function() return false end
C_Item.LockItem, C_Item.UnlockItem = noop, noop
C_Item.IsItemDataCached = function() return true end
C_Item.IsItemDataCachedByID = function(id) return info(idOf(id)) ~= nil end
C_Item.IsItemBindToAccountUntilEquip = function() return false end
C_Item.IsBoundToAccountUntilEquip = C_Item.IsItemBindToAccountUntilEquip
C_Item.GetItemSpell = function() return nil end
C_Item.GetItemInventorySlotInfo = function() return "" end
C_Item.GetDetailedItemLevelInfo = function(x)
  local i = info(idOf(x))
  local lvl = i and i.ilvl or 1
  return lvl, false, lvl
end
C_Item.IsEquippableItem = function(x) local i = info(idOf(x)); return i ~= nil and i.gear == true end
C_Item.GetItemMaxStackSizeByID = function(x) local i = info(idOf(x)); return i and (i.gear and 1 or 200) end
C_Item.GetItemQualityColor = function(q)
  local c = ITEM_QUALITY_COLORS[q or 1] or ITEM_QUALITY_COLORS[1]
  return c.r, c.g, c.b, (c.hex or "|cffffffff"):sub(3)
end
C_Item.GetItemCount = C_Item.GetItemCount or function() return 0 end

C_Container.GetContainerItemLink = function(b, s) local i = C_Container.GetContainerItemInfo(b, s); return i and i.hyperlink end
C_Container.GetContainerItemID = function(b, s) local i = C_Container.GetContainerItemInfo(b, s); return i and i.itemID end
C_Container.GetContainerItemDurability = function() return nil, nil end
C_Container.PickupContainerItem = noop
C_Container.UseContainerItem = noop
C_Container.SplitContainerItem = noop
C_Container.GetContainerItemQuestInfo = function() return { isQuestItem = false, isActive = false } end
C_Container.GetBagName = function(b) return b == 0 and "Backpack" or ("Bag " .. b) end
C_Container.ContainerIDToInventoryID = function(b) return 30 + b end
C_Container.IsBattlePayItem = function() return false end
C_Container.GetItemCooldown = function() return 0, 0, 0 end
C_Container.GetContainerNumSlots = C_Container.GetContainerNumSlots or function() return 0 end
ContainerFrameItemButton_OnClick = ContainerFrameItemButton_OnClick or noop
ContainerFrameItemButtonMixin = ContainerFrameItemButtonMixin or { OnClick = noop, OnModifiedClick = noop }

-- ## keys and listings
local function isGear(id) local i = info(id); return i ~= nil and i.gear == true end
-- Gear is keyed by item level and random suffix (data/dummy.lua's MakeItemKey keeps both): one key per variant listed.
local function keysOf(id)
  local i = info(id)
  local out = {}
  for _, v in ipairs(i and i.gear and (i.variants or { { ilvl = i.ilvl or 0, suffix = 0 } }) or { { ilvl = 0, suffix = 0 } }) do
    out[#out + 1] = AH.MakeItemKey(id, v.ilvl, v.suffix)
  end
  return out
end
local function keyOf(id) return keysOf(id)[1] end
local function locId(loc) local s = slot(loc); return s and s.itemID end

AH.GetItemKeyInfo = function(key)
  local id = key and key.itemID
  local i = info(id)
  if not i then return nil end
  return { itemID = id, battlePetSpeciesID = 0, itemName = i.name, battlePetLink = nil, appearanceLink = nil,
    quality = i.quality, iconFileID = C_Item.GetItemIconByID(id), isPet = false, isCommodity = not i.gear,
    isEquipment = i.gear == true }
end
AH.GetItemKeyFromItem = function(loc) local id = locId(loc); return id and keyOf(id) end
AH.GetItemCommodityStatus = function(loc)
  local id = locId(loc)
  if not id then return Enum.ItemCommodityStatus.Unknown end
  return isGear(id) and Enum.ItemCommodityStatus.Item or Enum.ItemCommodityStatus.Commodity
end

-- data/dummy.lua's listings, with the fields of the client's result structs filled in
local rawCommodity, rawItem = AH.GetCommoditySearchResultInfo, AH.GetItemSearchResultInfo
local rawNumCommodity, rawNumItem = AH.GetNumCommoditySearchResults, AH.GetNumItemSearchResults
AH.GetCommoditySearchResultInfo = function(id, i)
  local r = rawCommodity(id, i)
  if not r then return nil end
  return { itemID = id, quantity = r.quantity, unitPrice = r.unitPrice, auctionID = r.auctionID, owners = { "Seller" .. i },
    totalNumberOfOwners = 1, timeLeftSeconds = 3600 * (4 + i), numOwnerItems = 0, containsOwnerItem = false,
    containsAccountItem = false }
end
AH.GetItemSearchResultInfo = function(key, i)
  local r = rawItem(key, i)
  if not r then return nil end
  return { itemKey = r.itemKey, owners = { "Seller" .. i }, totalNumberOfOwners = 1, timeLeft = Enum.AuctionHouseTimeLeftBand.Long,
    auctionID = r.auctionID, quantity = r.quantity, itemLink = r.itemLink, containsOwnerItem = false, containsAccountItem = false,
    containsSocketedItem = false, bidder = nil, minBid = math.floor(r.buyoutAmount * 0.9), bidAmount = nil,
    buyoutAmount = r.buyoutAmount, timeLeftSeconds = 3600 * (4 + i) }
end
local function sumQty(n, get) local q = 0 for i = 1, n do local r = get(i); q = q + (r and r.quantity or 0) end return q end
AH.GetCommoditySearchResultsQuantity = function(id) return sumQty(rawNumCommodity(id), function(i) return rawCommodity(id, i) end) end
AH.GetItemSearchResultsQuantity = function(key) return sumQty(rawNumItem(key), function(i) return rawItem(key, i) end) end
AH.HasSearchResults = function() return true end
AH.HasFullCommoditySearchResults = function() return true end
AH.HasFullItemSearchResults = function() return true end
AH.RequestMoreCommoditySearchResults = noop
AH.RequestMoreItemSearchResults = noop
local function minPrice(id, key)
  local best, qty = nil, 0
  local gear = isGear(id)
  key = key or keyOf(id)
  local n = gear and rawNumItem(key) or rawNumCommodity(id)
  for i = 1, n do
    local r = gear and rawItem(key, i) or rawCommodity(id, i)
    local p = gear and r.buyoutAmount or r.unitPrice
    if not best or p < best then best = p end
    qty = qty + r.quantity
  end
  return best, qty
end

-- ## throttle: each query holds it until its reply
local busy = 0
AH.IsThrottledMessageSystemReady = function() return busy == 0 end
local function query(reply)
  busy = busy + 1
  fireLater(0, "AUCTION_HOUSE_THROTTLED_MESSAGE_SENT")
  later(REPLY, function()
    busy = busy - 1
    PG.fireEvent("AUCTION_HOUSE_THROTTLED_MESSAGE_RESPONSE_RECEIVED")
    reply()
    if busy == 0 then PG.fireEvent("AUCTION_HOUSE_THROTTLED_SYSTEM_READY") end
  end)
end

-- ## searches
local rawSearch = AH.SendSearchQuery
AH.SendSearchQuery = function(key, sorts, split) query(noop); rawSearch(key, sorts, split) end
AH.SendSellSearchQuery = AH.SendSearchQuery

local QUALITY_FILTER = {}
for q, name in pairs({ [0] = "PoorQuality", "CommonQuality", "UncommonQuality", "RareQuality", "EpicQuality", "LegendaryQuality", "ArtifactQuality" }) do
  QUALITY_FILTER[Enum.AuctionHouseFilter[name]] = q
end
local browse = {}
local function matches(i, q)
  local s = (q.searchString or ""):lower()
  local exact, quals = false, nil
  for _, f in ipairs(q.filters or {}) do
    if f == Enum.AuctionHouseFilter.ExactMatch then exact = true end
    if QUALITY_FILTER[f] then quals = quals or {}; quals[QUALITY_FILTER[f]] = true end
  end
  local name = i.name:lower()
  if s ~= "" then
    if exact then if name ~= s then return false end
    elseif not name:find(s, 1, true) then return false end
  end
  if quals and not quals[i.quality] then return false end
  local cf = q.itemClassFilters
  if cf and #cf > 0 then
    local ok = false
    for _, f in ipairs(cf) do
      if f.classID == i.classID and (f.subClassID == nil or f.subClassID == i.subClassID) then ok = true end
    end
    if not ok then return false end
  end
  return true
end
AH.SendBrowseQuery = function(q)
  q = q or {}
  local out = {}
  for _, id in ipairs(allIds()) do
    local i = info(id)
    if i and matches(i, q) then
      for _, key in ipairs(keysOf(id)) do
        local p, qty = minPrice(id, key)
        if p then out[#out + 1] = { itemKey = key, appearanceLink = nil, totalQuantity = qty, minPrice = p, containsOwnerItem = false } end
      end
    end
  end
  local sort = q.sorts and q.sorts[1]
  if sort and sort.sortOrder == Enum.AuctionHouseSortOrder.Name then
    table.sort(out, function(a, b) return info(a.itemKey.itemID).name < info(b.itemKey.itemID).name end)
  elseif sort and sort.sortOrder == Enum.AuctionHouseSortOrder.Price then
    table.sort(out, function(a, b) return a.minPrice < b.minPrice end)
  end
  if sort and sort.reverseSort then
    for i = 1, math.floor(#out / 2) do out[i], out[#out + 1 - i] = out[#out + 1 - i], out[i] end
  end
  browse = {}
  query(function() browse = out; PG.fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED") end)
end
AH.GetBrowseResults = function() local t = {} for i, r in ipairs(browse) do t[i] = r end return t end
AH.HasFullBrowseResults = function() return true end
AH.RequestMoreBrowseResults = function() query(function() PG.fireEvent("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", {}) end) end
AH.GetExtraBrowseInfo = function() return 0 end
AH.SearchForFavorites = function() AH.SendBrowseQuery({ searchString = "\1" }) end
AH.IsFavoriteItem = function() return false end
AH.SetFavoriteItem = noop
AH.GetAuctionItemSubClasses = function(classID)
  local t = {}
  local n = ({ [0] = 8, [2] = 20, [4] = 11, [7] = 18, [9] = 11 })[classID] or 0
  for i = 0, n do t[#t + 1] = i end
  return t
end
AH.SupportsCopperValues = function() return true end
AH.GetQuoteDurationRemaining = function() return 30 end
AH.CancelSell = noop
AH.GetCancelCost = function() return 0 end
AH.GetTimeLeftBandInfo = function(band) return ({ [0] = 1800, 7200, 43200, 172800 })[band] end

-- ## full scan (replicate): every listing of every item, 0-based
local replicate = {}
AH.ReplicateItems = function()
  local out = {}
  for _, id in ipairs(allIds()) do
    local i = info(id)
    local gear = isGear(id)
    for _, key in ipairs(gear and keysOf(id) or { false }) do
      local n = gear and rawNumItem(key) or rawNumCommodity(id)
      for k = 1, n do
        local r = gear and rawItem(key, k) or rawCommodity(id, k)
        local buyout = gear and r.buyoutAmount or r.unitPrice * r.quantity
        out[#out + 1] = { id = id, link = r.itemLink, count = r.quantity, quality = i.quality, level = gear and r.ilvl or i.ilvl or 1, buyout = buyout, name = i.name }
      end
    end
  end
  replicate = {}
  query(function() replicate = out; PG.fireEvent("REPLICATE_ITEM_LIST_UPDATE") end)
end
AH.GetNumReplicateItems = function() return #replicate end
AH.GetReplicateItemInfo = function(i)
  local r = replicate[i + 1]
  if not r then return nil end
  return r.name, C_Item.GetItemIconByID(r.id), r.count, r.quality, true, r.level, "ITEM_LEVEL", math.floor(r.buyout * 0.9), 0,
    r.buyout, 0, false, nil, "Seller", "Seller", 0, r.id, true
end
AH.GetReplicateItemLink = function(i) local r = replicate[i + 1]; return r and r.link end
AH.GetReplicateItemTimeLeft = function(i) return replicate[i + 1] and 2 or nil end
AH.GetReplicateItemBattlePetInfo = function() return 0, 0, 0 end

-- ## selling and owned auctions
local DURATION_HOURS = { 12, 24, 48 }
local function deposit(id, duration, qty)
  local i = info(id)
  local per12 = math.floor((i and i.vendor or 0) * 0.15)
  return math.max(100, per12 * (DURATION_HOURS[duration or 1] or 12) / 12 * (qty or 1))
end
AH.CalculateItemDeposit = function(loc, duration, qty) local id = locId(loc); return id and deposit(id, duration, qty) or 0 end
AH.CalculateCommodityDeposit = function(id, duration, qty) return deposit(id, duration, qty) end
AH.IsSellItemValid = function(loc)
  local s = slot(loc)
  return s ~= nil and not s.isBound
end
AH.GetAvailablePostCount = function(loc)
  local id = locId(loc)
  if not id then return 0 end
  if isGear(id) then return 1 end
  local n = 0
  for b = 0, NUM_BAG_SLOTS do
    for s = 1, C_Container.GetContainerNumSlots(b) do
      local c = C_Container.GetContainerItemInfo(b, s)
      if c and c.itemID == id then n = n + c.stackCount end
    end
  end
  return n
end

local owned, nextAuction = {}, 9000001
local function addOwned(id, link, qty, buyout, bid, hours)
  local a = { auctionID = nextAuction, itemKey = keyOf(id), itemLink = link, status = Enum.AuctionStatus.Active,
    quantity = qty, timeLeftSeconds = hours * 3600, timeLeft = hours >= 48 and 3 or 2, bidAmount = bid,
    buyoutAmount = buyout, bidder = nil }
  nextAuction = nextAuction + 1
  table.insert(owned, 1, a)
  return a
end
-- A few auctions already up, so the auction list has something in it.
do
  local n = 0
  for _, id in ipairs(allIds()) do
    local i = info(id)
    if i and not i.gear and n < 3 then
      local p = minPrice(id)
      if p then n = n + 1; addOwned(id, PG.data.linkOf(i), 5 * n, math.floor(p * 1.1), nil, 24) end
    end
  end
end
local function created(a)
  query(function()
    PG.fireEvent("AUCTION_HOUSE_AUCTION_CREATED", a.auctionID)
    PG.fireEvent("OWNED_AUCTIONS_UPDATED")
  end)
end
AH.PostItem = function(loc, duration, qty, bid, buyout)
  local s = slot(loc)
  if not s then return false end
  created(addOwned(s.itemID, s.hyperlink, qty or 1, buyout, bid, DURATION_HOURS[duration or 1] or 12))
  return true
end
AH.PostCommodity = function(loc, duration, qty, unitPrice)
  local s = slot(loc)
  if not s then return false end
  created(addOwned(s.itemID, s.hyperlink, qty or 1, (unitPrice or 0), nil, DURATION_HOURS[duration or 1] or 12))
  return true
end
AH.QueryOwnedAuctions = function() query(function() PG.fireEvent("OWNED_AUCTIONS_UPDATED") end) end
AH.GetNumOwnedAuctions = function() return #owned end
AH.GetOwnedAuctionInfo = function(i) return owned[i] end
AH.GetOwnedAuctions = function() local t = {} for i, a in ipairs(owned) do t[i] = a end return t end
AH.GetAuctionInfoByID = function(id) for _, a in ipairs(owned) do if a.auctionID == id then return a end end end
AH.CanCancelAuction = function(id) local a = AH.GetAuctionInfoByID(id); return a ~= nil and a.status == Enum.AuctionStatus.Active end
AH.CancelAuction = function(id)
  for i, a in ipairs(owned) do
    if a.auctionID == id then
      table.remove(owned, i)
      query(function() PG.fireEvent("AUCTION_CANCELED", id); PG.fireEvent("OWNED_AUCTIONS_UPDATED") end)
      return
    end
  end
end
AH.QueryBids = function() query(function() PG.fireEvent("BIDS_UPDATED") end) end
AH.GetNumBids = function() return 0 end
AH.GetBids = function() return {} end
AH.GetBidInfo = function() return nil end
AH.GetNumBidTypes = function() return 0 end
AH.GetOwnedAuctionItemLink = function(i) return owned[i] and owned[i].itemLink end
AH.CloseAuctionHouse = function() if AuctionHouseFrame then AuctionHouseFrame:Hide() end end

-- ## AuctionHouseFrame
local T = function(name, apply, inherits, ftype) PG.templates[name] = { apply = apply, inherits = inherits and { inherits } or nil, ftype = ftype } end
AuctionHouseFrameDisplayMode = {
  Buy = { "SearchBar", "CategoriesList", "BrowseResultsFrame" },
  ItemBuy = { "ItemBuyFrame" },
  CommoditiesBuy = { "CommoditiesBuyFrame" },
  ItemSell = { "ItemSellList", "ItemSellFrame" },
  CommoditiesSell = { "CommoditiesSellList", "CommoditiesSellFrame" },
  Auctions = { "AuctionsFrame" },
}
local MODE_FRAMES = { "SearchBar", "CategoriesList", "BrowseResultsFrame", "ItemBuyFrame", "CommoditiesBuyFrame",
  "ItemSellList", "ItemSellFrame", "CommoditiesSellList", "CommoditiesSellFrame", "AuctionsFrame" }
local TAB_OF = { Buy = 1, ItemBuy = 1, CommoditiesBuy = 1, ItemSell = 2, CommoditiesSell = 2, Auctions = 3 }
local function modeName(mode) for k, v in pairs(AuctionHouseFrameDisplayMode) do if v == mode then return k end end end

T("AuctionHouseFrameTabTemplate", PG.templates.PanelTabButtonTemplate.apply, nil, "Button")
T("AuctionHouseFrameDisplayModeTabTemplate", function(b)
  b:SetScript("OnClick", function(self)
    local ah = AuctionHouseFrame
    ah:SetDisplayMode(AuctionHouseFrameDisplayMode[self.displayMode])
  end)
end, "AuctionHouseFrameTabTemplate", "Button")

local function panel(f, key, l, t, r, b)
  local p = CreateFrame("Frame", nil, f)
  p:SetPoint("TOPLEFT", f, "TOPLEFT", l, t); p:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", r, b)
  p:Hide()
  f[key] = p
  return p
end
local function label(p, text, font, ...)
  local fs = p:CreateFontString(nil, "OVERLAY", font or "GameFontHighlight")
  fs:SetPoint(...)
  fs:SetText(text or "")
  fs._justH = "LEFT"
  return fs
end
local function list(p, rowH, init)
  local sb = CreateFrame("Frame", nil, p, "WowScrollBoxList")
  sb:SetPoint("TOPLEFT", p, "TOPLEFT", 4, -4); sb:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -16, 4)
  local bar = CreateFrame("EventFrame", nil, p, "MinimalScrollBar")
  bar:SetPoint("TOPLEFT", sb, "TOPRIGHT", 4, 0); bar:SetPoint("BOTTOMLEFT", sb, "BOTTOMRIGHT", 4, 0)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(rowH)
  view:SetElementInitializer("Button", function(row, data)
    if not row.text then
      row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.text:SetPoint("LEFT", row, "LEFT", 6, 0); row.text._justH, row.text._wrap = "LEFT", false
      row.right = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.right:SetPoint("RIGHT", row, "RIGHT", -6, 0); row.right._justH = "RIGHT"
      row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD"); row:GetHighlightTexture():SetVertexColor(1, 1, 1, 0.08)
    end
    init(row, data)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(sb, bar, view)
  p.ScrollBox = sb
  return sb
end
local function nameText(id) local i = info(id); if not i then return "?" end; return (ITEM_QUALITY_COLORS[i.quality] and ITEM_QUALITY_COLORS[i.quality].hex or "") .. i.name .. "|r" end

local Mixin_ = {}
function Mixin_:SetDisplayMode(mode)
  for _, k in ipairs(MODE_FRAMES) do if self[k] then self[k]:Hide() end end
  for _, k in ipairs(mode or {}) do if self[k] then self[k]:Show() end end
  self.displayMode = mode
  local name = modeName(mode)
  if name then
    self.numTabs = #self.Tabs
    PanelTemplates_SetTab(self, TAB_OF[name])
    self:SetTitle(AUCTION_HOUSE_DEFAULT_TITLE)
  end
end
function Mixin_:GetDisplayMode() return self.displayMode end
function Mixin_:SelectTab(i) self.Tabs[i]:Click() end
function Mixin_:SetPostItem(loc)
  if not (loc and C_Item.DoesItemExist(loc)) then return end
  local commodity = AH.GetItemCommodityStatus(loc) == Enum.ItemCommodityStatus.Commodity
  self:SetDisplayMode(commodity and AuctionHouseFrameDisplayMode.CommoditiesSell or AuctionHouseFrameDisplayMode.ItemSell)
  local sell = commodity and self.CommoditiesSellFrame or self.ItemSellFrame
  sell:SetItem(loc)
end
function Mixin_:SelectBrowseResult(r)
  local key = r and r.itemKey
  if not key then return end
  local gear = isGear(key.itemID)
  self:SetDisplayMode(gear and AuctionHouseFrameDisplayMode.ItemBuy or AuctionHouseFrameDisplayMode.CommoditiesBuy)
  local buy = gear and self.ItemBuyFrame or self.CommoditiesBuyFrame
  buy:SetItemKey(key)
end
function Mixin_:SendBrowseQuery(text) AH.SendBrowseQuery({ searchString = text or "", sorts = {}, filters = {}, itemClassFilters = {} }) end
function Mixin_:QueryAll() self:SendBrowseQuery("") end
function Mixin_:GetBrowseResultsFrame() return self.BrowseResultsFrame end
function Mixin_:ClearPostItem() self.ItemSellFrame:SetItem(nil); self.CommoditiesSellFrame:SetItem(nil) end
function Mixin_:TriggerEvent() end
function Mixin_:RegisterCallback() end

-- Buy: search bar, a category column and the browse results; a result opens its listings.
local function buildBuy(f)
  local bar = panel(f, "SearchBar", 8, -28, -8, 0)
  bar:ClearAllPoints(); bar:SetPoint("TOPLEFT", f, "TOPLEFT", 66, -30); bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -30); bar:SetHeight(28)
  local box = CreateFrame("EditBox", nil, bar, "SearchBoxTemplate")
  box:SetPoint("LEFT", bar, "LEFT", 100, 0); box:SetSize(300, 22); box:SetAutoFocus(false)
  bar.SearchBox = box
  local go = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
  go:SetPoint("LEFT", box, "RIGHT", 8, 0); go:SetSize(90, 22); go:SetText("Search")
  go:SetScript("OnClick", function() f:SendBrowseQuery(box:GetText()) end)
  box:SetScript("OnEnterPressed", function(self) self:ClearFocus(); f:SendBrowseQuery(self:GetText()) end)
  bar.SearchButton = go
  local cats = panel(f, "CategoriesList", 8, -64, 0, 30)
  cats:ClearAllPoints(); cats:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -64); cats:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 30); cats:SetWidth(150)
  PG.border(cats, 1, { 0.45, 0.4, 0.3, 0.6 })
  local y = -6
  for _, c in ipairs({ { "Weapons", 2 }, { "Armor", 4 }, { "Consumables", 0 }, { "Trade Goods", 7 }, { "Recipes", 9 } }) do
    local b = CreateFrame("Button", nil, cats, "AuctionCategoryButtonTemplate")
    b:SetPoint("TOPLEFT", cats, "TOPLEFT", 6, y); b:SetPoint("TOPRIGHT", cats, "TOPRIGHT", -6, y)
    b:SetText(c[1])
    b:SetScript("OnClick", function()
      AH.SendBrowseQuery({ searchString = "", sorts = {}, filters = {}, itemClassFilters = { { classID = c[2] } } })
    end)
    y = y - 22
  end
  local res = panel(f, "BrowseResultsFrame", 164, -64, -8, 30)
  PG.border(res, 1, { 0.45, 0.4, 0.3, 0.6 })
  res.ItemList = res
  res.status = label(res, "", "GameFontNormal", "CENTER", res, "CENTER", 0, 0)
  res.status._justH = "CENTER"
  function res:SetCustomError(t) self.customError = t; self.status:SetText(t or "") end
  local sb = list(res, 22, function(row, r)
    row.text:SetText(nameText(r.itemKey.itemID))
    row.right:SetText(r.totalQuantity .. "  " .. GetMoneyString(r.minPrice, true))
    row:SetScript("OnClick", function() f:SelectBrowseResult(r) end)
  end)
  local ev = CreateFrame("Frame", nil, res)
  ev:RegisterEvent("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
  ev:SetScript("OnEvent", function()
    local rs = AH.GetBrowseResults()
    sb:SetDataProvider(CreateDataProvider(rs))
    res.status:SetText(#rs == 0 and (res.customError or "No items found") or "")
  end)
  res.status:SetText("Search for an item, or pick a category")

  -- listings of one item
  for _, k in ipairs({ "CommoditiesBuyFrame", "ItemBuyFrame" }) do
    local p = panel(f, k, 8, -30, -8, 30)
    PG.border(p, 1, { 0.45, 0.4, 0.3, 0.6 })
    p.title = label(p, "", "GameFontNormalLarge", "TOPLEFT", p, "TOPLEFT", 10, -8)
    local back = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    back:SetPoint("TOPRIGHT", p, "TOPRIGHT", -8, -6); back:SetSize(80, 22); back:SetText("Back")
    back:SetScript("OnClick", function() f:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy) end)
    p.BackButton = back
    local host = CreateFrame("Frame", nil, p)
    host:SetPoint("TOPLEFT", p, "TOPLEFT", 4, -34); host:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -4, 4)
    local lsb = list(host, 22, function(row, r)
      row.text:SetText((r.quantity or 1) .. " x")
      row.right:SetText(GetMoneyString(r.unitPrice or r.buyoutAmount or 0, true))
      row:SetScript("OnClick", nil)
    end)
    local gear = k == "ItemBuyFrame"
    function p:SetItemKey(key)
      self.itemKey = key
      self.title:SetText(nameText(key.itemID))
      lsb:SetDataProvider(CreateDataProvider({}))
      AH.SendSearchQuery(key, {}, false)
    end
    function p:GetItemKey() return self.itemKey end
    local ev2 = CreateFrame("Frame", nil, p)
    ev2:RegisterEvent(gear and "ITEM_SEARCH_RESULTS_UPDATED" or "COMMODITY_SEARCH_RESULTS_UPDATED")
    ev2:SetScript("OnEvent", function(_, _, x)
      local key = p.itemKey
      if not key or not p:IsShown() then return end
      local rows = {}
      if gear then
        for i = 1, AH.GetNumItemSearchResults(key) do rows[i] = AH.GetItemSearchResultInfo(key, i) end
      elseif x == key.itemID then
        for i = 1, AH.GetNumCommoditySearchResults(key.itemID) do rows[i] = AH.GetCommoditySearchResultInfo(key.itemID, i) end
      end
      lsb:SetDataProvider(CreateDataProvider(rows))
    end)
  end
end

-- Sell: the item to post (picked from the bags list on the left), quantity and price, Post.
local function buildSell(f)
  for _, d in ipairs({ { "ItemSellFrame", "ItemSellList", false }, { "CommoditiesSellFrame", "CommoditiesSellList", true } }) do
    local s = panel(f, d[1], 8, -30, 0, 30)
    s:ClearAllPoints(); s:SetPoint("TOPLEFT", f, "TOPLEFT", 8, -30); s:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 8, 30); s:SetWidth(300)
    PG.border(s, 1, { 0.45, 0.4, 0.3, 0.6 })
    s.ItemDisplay = label(s, "Pick an item from your bags", "GameFontNormal", "TOPLEFT", s, "TOPLEFT", 12, -12)
    s.ItemDisplay:SetPoint("RIGHT", s, "RIGHT", -12, 0)
    local qty = CreateFrame("EditBox", nil, s, "InputBoxTemplate")
    qty:SetPoint("TOPLEFT", s, "TOPLEFT", 90, -50); qty:SetSize(60, 22); qty:SetNumeric(true); qty:SetAutoFocus(false)
    label(s, "Quantity", "GameFontNormalSmall", "RIGHT", qty, "LEFT", -8, 0)
    local price = CreateFrame("Frame", nil, s, "LargeMoneyInputFrameTemplate")
    price:SetPoint("TOPLEFT", s, "TOPLEFT", 90, -84)
    label(s, d[3] and "Unit price" or "Buyout", "GameFontNormalSmall", "RIGHT", price, "LEFT", -8, 0)
    s.QuantityInput, s.PriceInput = { InputBox = qty }, price
    local post = CreateFrame("Button", nil, s, "UIPanelButtonTemplate")
    post:SetPoint("BOTTOM", s, "BOTTOM", 0, 12); post:SetSize(120, 24); post:SetText("Post")
    s.PostButton = post
    function s:SetItem(loc)
      self.itemLocation = loc
      if not loc then self.ItemDisplay:SetText("Pick an item from your bags"); qty:SetText(""); price:Clear(); return end
      local id = C_Item.GetItemID(loc)
      self.ItemDisplay:SetText(nameText(id))
      qty:SetText(tostring(d[3] and AH.GetAvailablePostCount(loc) or 1))
      local p = minPrice(id)
      price:SetAmount(p and math.max(1, p - 1) or 0)
    end
    function s:GetItem() return self.itemLocation end
    function s:CachePendingPost(...) self.pendingPost = { ... } end
    function s:ClearPost() self:SetItem(nil) end
    -- duration index (1 = 12 h, 2 = 24 h, 3 = 48 h); no dropdown, 24 h unless set
    s.duration = 2
    function s:GetDuration() return self.duration end
    function s:SetDuration(i) self.duration = i end
    post:SetScript("OnClick", function()
      local loc = s.itemLocation
      if not loc then return end
      local n, amount = math.max(1, qty:GetNumber()), price:GetAmount()
      local ok
      if d[3] then ok = AH.PostCommodity(loc, s.duration, n, amount) else ok = AH.PostItem(loc, s.duration, n, nil, amount) end
      if ok then s:SetItem(nil) end
    end)
    -- the bags: items this sell frame posts
    local bl = panel(f, d[2], 314, -30, -8, 30)
    PG.border(bl, 1, { 0.45, 0.4, 0.3, 0.6 })
    local sb = list(bl, 22, function(row, e)
      row.text:SetText(nameText(e.id))
      row.right:SetText("x" .. e.count)
      row:SetScript("OnClick", function() f:SetPostItem(ItemLocation:CreateFromBagAndSlot(e.bag, e.slot)) end)
    end)
    bl:SetScript("OnShow", function()
      local rows = {}
      for b = 0, NUM_BAG_SLOTS do
        for sl = 1, C_Container.GetContainerNumSlots(b) do
          local c = C_Container.GetContainerItemInfo(b, sl)
          if c and not c.isBound and isGear(c.itemID) ~= d[3] then rows[#rows + 1] = { id = c.itemID, count = c.stackCount, bag = b, slot = sl } end
        end
      end
      sb:SetDataProvider(CreateDataProvider(rows))
    end)
  end
end

-- Auctions: what is up, with Cancel.
local function buildAuctions(f)
  local p = panel(f, "AuctionsFrame", 8, -30, -8, 30)
  PG.border(p, 1, { 0.45, 0.4, 0.3, 0.6 })
  local host = CreateFrame("Frame", nil, p)
  host:SetPoint("TOPLEFT", p, "TOPLEFT", 4, -4); host:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -4, 40)
  local selected
  local sb = list(host, 22, function(row, a)
    row.text:SetText(a.quantity .. " x " .. nameText(a.itemKey.itemID))
    row.right:SetText(GetMoneyString(a.buyoutAmount or 0, true))
    row:SetScript("OnClick", function() selected = a.auctionID end)
  end)
  local cancel = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
  cancel:SetPoint("BOTTOMRIGHT", p, "BOTTOMRIGHT", -10, 10); cancel:SetSize(120, 24); cancel:SetText("Cancel Auction")
  cancel:SetScript("OnClick", function() if selected then AH.CancelAuction(selected); selected = nil end end)
  p.CancelAuctionButton = cancel
  local function refresh() sb:SetDataProvider(CreateDataProvider(AH.GetOwnedAuctions()), true) end
  p:SetScript("OnShow", function() refresh(); AH.QueryOwnedAuctions({}) end)
  p:RegisterEvent("OWNED_AUCTIONS_UPDATED")
  p:SetScript("OnEvent", function() if p:IsShown() then refresh() end end)
end

local function buildAH()
  local f = CreateFrame("Frame", "AuctionHouseFrame", UIParent, "ButtonFrameTemplate")
  Mixin(f, Mixin_)
  f:SetSize(800, 538); f:SetPoint("CENTER", -130, 20); f:SetFrameStrata("HIGH"); f:EnableMouse(true)
  f:SetTitle(AUCTION_HOUSE_DEFAULT_TITLE)
  f.CloseButton:SetScript("OnClick", function() f:Hide() end)
  f:Hide()
  table.insert(UISpecialFrames, "AuctionHouseFrame")
  f._pgEvents = true
  buildBuy(f); buildSell(f); buildAuctions(f)
  f.Tabs = {}
  local prev
  for i, d in ipairs({ { "BuyTab", "Buy", "Buy" }, { "SellTab", "Sell", "ItemSell" }, { "AuctionsTab", "Auctions", "Auctions" } }) do
    local b = CreateFrame("Button", "AuctionHouseFrame" .. d[1], f, "AuctionHouseFrameDisplayModeTabTemplate")
    b:SetID(i); b.displayMode = d[3]
    b:SetText(d[2])
    PanelTemplates_TabResize(b, 20, nil, 70)
    if prev then b:SetPoint("LEFT", prev, "RIGHT", 3, 0) else b:SetPoint("TOPLEFT", f, "BOTTOMLEFT", 20, 2) end
    f[d[1]], prev = b, b
  end
  _G.AuctionHouseFrameTab1, _G.AuctionHouseFrameTab2, _G.AuctionHouseFrameTab3 = f.Tabs[1], f.Tabs[2], f.Tabs[3]
  f.numTabs = #f.Tabs
  f:SetDisplayMode(AuctionHouseFrameDisplayMode.Buy)
  -- opening the auctioneer: the frame shows first, then the interaction events (as the client's UI panel does)
  f:SetScript("OnShow", function()
    PG.fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_SHOW", Enum.PlayerInteractionType.Auctioneer)
    PG.fireEvent("AUCTION_HOUSE_SHOW")
  end)
  f:SetScript("OnHide", function()
    PG.fireEvent("PLAYER_INTERACTION_MANAGER_FRAME_HIDE", Enum.PlayerInteractionType.Auctioneer)
    PG.fireEvent("AUCTION_HOUSE_CLOSED")
  end)

  local mp = CreateFrame("Frame", "AuctionHouseMultisellProgressFrame", UIParent)
  mp:SetSize(300, 40); mp:SetPoint("BOTTOM", f, "BOTTOM", 0, 40); mp:SetFrameStrata("DIALOG"); mp:Hide()
  local bar = CreateFrame("Frame", nil, mp); bar:SetAllPoints(); mp.ProgressBar = bar
  bar.Text = label(bar, "", "GameFontHighlight", "CENTER", bar, "CENTER", 0, 0)
  function mp:Start(icon, total) self.total = total; self:Refresh(0, total); self:Show() end
  function mp:Refresh(done, total) bar.Text:SetText((done or 0) .. " / " .. (total or self.total or 0)) end
  return f
end
-- Blizzard_AuctionHouseUI is load-on-demand in the client: the frame appears the first time the auctioneer opens,
-- after every add-on loaded, and add-ons hook it from its ADDON_LOADED or their first AUCTION_HOUSE_SHOW.
function PG.ensureAH()
  if AuctionHouseFrame then return AuctionHouseFrame end
  local f = buildAH()
  PG.loaded["Blizzard_AuctionHouseUI"] = true
  PG.fireEvent("ADDON_LOADED", "Blizzard_AuctionHouseUI")
  return f
end

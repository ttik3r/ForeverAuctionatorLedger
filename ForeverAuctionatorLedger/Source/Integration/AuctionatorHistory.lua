-- The one place that touches Auctionator (AHL-178). Public calls go through Auctionator.API.v1; the
-- internals (Auctionator.Database, Constants, Config, EventBus, FullScan / IncrementalScan, Utilities, SavedState,
-- Tooltip, Selling, Groups, AuctionatorTabs_Selling, AuctionatorSellingFrame, AuctionatorBagCacheFrame and the saved variable
-- AUCTIONATOR_POSTING_HISTORY) are read only here. Every call is pcall-guarded and has a fallback
-- ("no history", nil, false, an error line) when Auctionator changes or is missing. Nothing outside
-- Source/Integration names Auctionator's globals; tests/integration_rule.lua enforces it.
local A = FAL
local L = A.L
local H = {}
A.History = H

local CALLER = A.ListNames.SEARCH

-- The reason a failed Auctionator call gives the player: the error text without the "file.lua:123: " a Lua error starts
-- with. A Lua error (one that had that prefix) is kept whole in A.ErrorLog for /fal bug, as `what`.
local function reason(what, err)
  local full = tostring(err)
  local short = full:gsub("^[^\n]-%.lua:%d+: ", ""):gsub("^%[string .-%]:%d+: ", "")
  if short ~= full and A.LogError then A.LogError("Auctionator " .. what, full) end
  return short
end

-- Per-item calls run through pcall(fn, args) with these module-level functions, not closures made per call
-- (they run once per item key while rows and tooltips draw). A missing API errors inside pcall: no answer.
local function apiByItem(name, arg) return Auctionator.API.v1[name](CALLER, arg) end
local function sellPriceOf(item)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  local _, _, _, _, _, _, _, _, _, _, s = get(item)
  return s
end
local function basicKey(link) return Auctionator.Utilities.BasicDBKeyFromLink(link) end
local function candlesOf(key) return A.DB.Get().candles[tostring(key)] end

local function databaseOf() return Auctionator and Auctionator.Database end
local function day0Of() return Auctionator.Constants.SCAN_DAY_0 end

local function database()
  local ok, d = pcall(databaseOf)
  if ok and type(d) == "table" and type(d.db) == "table" then return d end
  return nil
end

function H.Available()
  local d = database()
  return d ~= nil and type(d.GetPriceHistory) == "function"
end

-- Unix time of Auctionator's day 0 (history days count from here).
function H.Day0()
  local ok, v = pcall(day0Of)
  if ok and type(v) == "number" then return v end
  return nil
end

local function readable(v) return not (issecretvalue and issecretvalue(v)) end

-- Oldest-first array of { day, t, low, high, available } for a db key; fromDay (optional): only days from it on.
function H.History(dbKey, fromDay)
  local d = database()
  if not d or not dbKey then return {} end
  local ok, raw = pcall(d.GetPriceHistory, d, tostring(dbKey))
  if not ok or type(raw) ~= "table" then return {} end
  local day0 = H.Day0() or 0
  local out = {}
  for _, e in ipairs(raw) do
    local day = tonumber(e.rawDay)
    local low, high = tonumber(e.minSeen), tonumber(e.maxSeen)
    if day and (low or high) and (not fromDay or day >= fromDay) then
      out[#out + 1] = { day = day, t = day * 86400 + day0, low = low or high, high = high or low,
        available = tonumber(e.available) }
    end
  end
  table.sort(out, function(a, b) return a.day < b.day end)
  return out
end

-- The newest day (as H.History's day) a db key has a price on and that day's high (H.History's high), nil without one:
-- read off Auctionator's entry with no table built (a deal walk reads it for every gear key), else from H.History when
-- the entry is not the shape Auctionator stores.
function H.LastDay(dbKey)
  local d = database()
  if not d or not dbKey then return nil end
  local e = d.db[tostring(dbKey)]
  if type(e) == "table" and type(e.h) == "table" and type(e.l) == "table" then
    local last, lastHigh
    for k, high in pairs(e.h) do
      local day, low = tonumber(k), e.l[k]
      if day and (not last or day > last) and readable(high) and readable(low) and (tonumber(low) or tonumber(high)) then
        last, lastHigh = day, tonumber(high) or tonumber(low)
      end
    end
    return last, lastHigh
  end
  local h = H.History(dbKey)
  local n = h[#h]
  if n then return n.day, n.high end
  return nil
end

local function availableFromEntry(d, dbKey, rawDay)
  local e = d.db[tostring(dbKey)]
  if type(e) ~= "table" or type(e.h) ~= "table" or type(e.l) ~= "table" or (e.a ~= nil and type(e.a) ~= "table") then
    return false
  end
  local k = tostring(rawDay)
  if e.h[k] == nil then k = tonumber(rawDay) end
  local high = e.h[k]
  if high == nil or not (readable(high) and readable(e.l[k])) then return true, nil end
  if not (tonumber(e.l[k] or high) or tonumber(high)) then return true, nil end
  local a = e.a and e.a[k]
  if not readable(a) then return true, nil end
  return true, tonumber(a)
end

-- Auctionator's available quantity for a db key on one history day (rawDay, Auctionator's day number): the value
-- H.History gives for that day, read straight from the db entry ({ h = {[day]=high}, l = {[day]=low},
-- a = {[day]=available} }, days as strings; number keys work too) without building the history. nil when that day
-- has no price or no quantity, or the value is secret. An entry of another shape falls back to H.History.
function H.AvailableOn(dbKey, rawDay)
  local d = database()
  if not d or not dbKey or not rawDay then return nil end
  local ok, shaped, v = pcall(availableFromEntry, d, dbKey, rawDay)
  if ok and shaped then return v end
  local hist = H.History(dbKey)
  for i = #hist, 1, -1 do
    if hist[i].day == rawDay then return hist[i].available end
  end
  return nil
end

-- True while a Blackwater (neutral) AH is open: Auctionator's current prices are then the neutral
-- prices (~45% above the home faction's), written by the last scan or search there.
function H.Neutral()
  return A.Util.AH() == "blackwater"
end

-- Current Auctionator price (copper) for an item id, or nil. Second result: true when the price is a
-- neutral AH price (a Blackwater AH is open), so not the home market price.
function H.Current(itemID)
  if type(itemID) ~= "number" then return nil end
  local ok, v = pcall(apiByItem, "GetAuctionPriceByItemID", itemID)
  if ok and type(v) == "number" then return v, H.Neutral() end
  return nil
end

-- Age in days of Auctionator's price data for an item id (0 = scanned today), or nil when unknown or the
-- API is missing (Auctionator.API.v1.GetAuctionAgeByItemID). A string is one price key (DBKeyForItem: a random-suffix
-- version's own key), read from its scan days (Database:GetPriceAge). The Sniper skips items whose price is stale.
function H.AuctionAge(itemOrKey)
  local ok, v
  if type(itemOrKey) == "number" then
    ok, v = pcall(apiByItem, "GetAuctionAgeByItemID", itemOrKey)
  elseif type(itemOrKey) == "string" then
    local d = databaseOf()
    if not (d and d.GetPriceAge) then return nil end
    ok, v = pcall(d.GetPriceAge, d, itemOrKey)
  end
  if ok and type(v) == "number" and v >= 0 then return v end
  return nil
end

-- Close of the latest home candle (db.candles is home data) for a price key, or nil.
function H.HomeClose(key)
  local ok, byDay = pcall(candlesOf, key)
  if not ok or type(byDay) ~= "table" then return nil end
  local bestDay, price
  for day, c in pairs(byDay) do
    if c.c and (not bestDay or day > bestDay) then bestDay, price = day, c.c end
  end
  return price
end

-- The price to treat as the home market price: Auctionator's current price for an item id (else the
-- last seen minimum for the db key), or, while a Blackwater AH is open, the latest home candle close.
function H.HomePrice(itemID, key)
  key = key or (itemID and tostring(itemID))
  local p, neutral
  if type(itemID) == "number" then p, neutral = H.Current(itemID) end
  if not p and key then p, neutral = H.PriceByKey(key) end
  if neutral then return H.HomeClose(key) end
  return p
end

-- Auctionator's disenchant value (copper) for an item link or id, or nil (not disenchantable,
-- no price, or the API is missing).
function H.DisenchantPrice(link, itemID)
  local v
  if type(link) == "string" then
    local ok, r = pcall(apiByItem, "GetDisenchantPriceByItemLink", link)
    if ok then v = r end
  end
  if v == nil and type(itemID) == "number" then
    local ok, r = pcall(apiByItem, "GetDisenchantPriceByItemID", itemID)
    if ok then v = r end
  end
  if type(v) == "number" and v > 0 then return v end
  return nil
end

-- Vendor sell price (copper, per unit): what a vendor pays for the item, the client's sellPrice (GetItemInfo,
-- 11th return); 0 there means the item has no sell value (Blinding Powder and other vendor-bought reagents).
-- nil when unknown (the client has not loaded the item yet: GetItemInfo asks the server, and the price is there
-- after GET_ITEM_INFO_RECEIVED) or zero. Auctionator's GetVendorPriceByItemID is never used: it answers from its
-- vendor price cache, what merchants charge (4-5 times what they pay), so it is no sell price.
function H.VendorPrice(itemID, link)
  local ok, sell = pcall(sellPriceOf, link or itemID)
  if ok and type(sell) == "number" and sell > 0 then return sell end
  return nil
end

-- Last seen minimum price for any db key (gear keys have no item id API). Second result as H.Current.
function H.PriceByKey(dbKey)
  local d = database()
  if not d or not dbKey then return nil end
  local ok, v = pcall(d.GetPrice, d, tostring(dbKey))
  if ok and type(v) == "number" and v > 0 then return v, H.Neutral() end
  return nil
end

-- Iterator over every db key of the current realm's price database.
function H.Keys()
  local d = database()
  if not d then return function() return nil end end
  local k
  return function()
    while true do
      local v
      k, v = next(d.db, k)
      if k == nil then return nil end
      if type(k) == "string" and type(v) == "table" then return k end
    end
  end
end

-- True when key is one of H.Keys (a db key of the current realm's price database).
function H.Has(key)
  local d = database()
  return d ~= nil and type(d.db[key]) == "table"
end

-- Auctionator's keys for a link (Utilities.DBKeyFromLink), when it answers at once (the item is loaded): { versionKey,
-- basicKey } for gear with a version of its own ("gr:<id>:<suffix>" random-suffix gear, "g:<id>:<ilvl>"), { basicKey }
-- for the rest. A module-level catcher, not a closure per call; a late answer (the item loading later) lands in
-- keysOut, which the next call clears first.
local keysOut
local function catchKeys(keys) keysOut = keys end
local function keysFromLink(link)
  keysOut = nil
  Auctionator.Utilities.DBKeyFromLink(link, catchKeys)
  return keysOut
end

-- The index Auctionator's "gr:" keys use for a Forever suffix bonus ID. It keys gear by the suffix in the item's name
-- (Utilities.SuffixesToLabel, name -> index, one index per name), so a bonus ID whose name another bonus ID shares
-- ("of Intellect" is 1 and 14) takes the index that name holds there. A bonus ID that changes the item's base name
-- (Utilities.SuffixesExtraChecks) keeps its own (Utilities.SuffixBonusIDs). nil for a bonus ID that is no suffix.
local NONE = {}
local function suffixIndex(U, bonus)
  local index = U.SuffixBonusIDs[bonus]
  if not index then return nil end
  for _, b in ipairs(type(U.SuffixesExtraChecks) == "table" and U.SuffixesExtraChecks or NONE) do
    if b == bonus then return index end
  end
  local label = type(U.SuffixLabels) == "table" and U.SuffixLabels[index]
  local byName = label and type(U.SuffixesToLabel) == "table" and U.SuffixesToLabel[label]
  return byName or index
end

-- The "gr:<id>:<suffix>" key of a Forever link from its bonus IDs, as Auctionator names it. Read from the link itself, so
-- it answers before the client has loaded the item. Item string fields: 1 item id, 13 the number of bonus IDs, 14 on the
-- bonus IDs. nil without a suffix bonus, at once for a link with no bonus IDs.
local BONUS_PAT = "item:(%d+)" .. (":[^:|]*"):rep(11) .. ":(%d*)([:%d%-]*)"
local function keyFromBonus(link)
  local U = Auctionator.Utilities
  if type(U.SuffixBonusIDs) ~= "table" then return nil end
  local id, n, rest = link:match(BONUS_PAT)
  n = tonumber(n)
  if not n or n < 1 then return nil end
  for bonus in rest:gmatch(":(%d*)") do
    local index = suffixIndex(U, tonumber(bonus))
    if index then return "gr:" .. id .. ":" .. tostring(index) end
    n = n - 1
    if n == 0 then break end
  end
  return nil
end

-- Auctionator's key for a link's own version of the item, whether or not its database has prices for it: keys[1] of
-- Utilities.DBKeyFromLink when it gives two keys ("gr:<id>:<suffix>" random-suffix gear, "g:<id>:<ilvl>"), else from the
-- link's suffix bonus ID (keyFromBonus: the item not loaded yet). Nil for an item id, an item without versions, and when
-- Auctionator is missing. Each version is an item of its own: records and snapshots keep this key, and every price of
-- the version is read from it alone.
function H.VersionKey(link)
  if type(link) ~= "string" then return nil end
  local ok, keys = pcall(keysFromLink, link)
  local k = ok and type(keys) == "table" and #keys > 1 and keys[1]
  if type(k) == "string" then return k end
  local okB, bk = pcall(keyFromBonus, link)
  return okB and bk or nil
end

local function isGear(itemID)
  local classID = select(6, C_Item.GetItemInfoInstant(itemID))
  return classID ~= nil and Auctionator.Utilities.IsEquipment(classID)
end

-- Whether an item is gear (Auctionator's equipment classes), the only items with random-suffix versions. False when
-- Auctionator or the client can't say.
function H.IsGear(itemID)
  local ok, g = pcall(isGear, itemID)
  return ok and g or false
end

local function suffixKey(itemID, name)
  local U = Auctionator.Utilities
  if type(U.SuffixLabels) ~= "table" or not isGear(itemID) then return false end
  -- the suffix Auctionator would read: the words after the item's name, " of ..." on
  local label
  for _, l in ipairs(U.SuffixLabels) do
    if #name > #l + 1 and name:sub(-#l - 1) == " " .. l and (not label or #l > #label) then label = l end
  end
  if not label then return false end
  local base = C_Item.GetItemNameByID(itemID)
  local toLabel = type(U.SuffixesToLabel) == "table" and U.SuffixesToLabel or nil
  if not (base and toLabel and next(toLabel)) then return nil end
  if name ~= base .. " " .. label then return false end
  local index = toLabel[label]
  if not index then return nil end
  return "gr:" .. itemID .. ":" .. tostring(index)
end

-- Auctionator's key for random-suffix gear by its name, the rule its Forever keys follow: the suffix after the item's
-- own name ("of the Owl") through Utilities.SuffixesToLabel. "gr:<id>:<index>"; false for an item that is no
-- random-suffix version (not gear, no suffix at the end of its name, or the name is the item's own); nil while it can't
-- tell yet: the item's own name not loaded, or Auctionator's suffix table not built. For records that keep a name but
-- no link the client can read the suffix from.
function H.SuffixKey(itemID, name)
  if type(itemID) ~= "number" or type(name) ~= "string" then return false end
  local ok, k = pcall(suffixKey, itemID, name)
  if ok then return k end
  return false
end

-- The suffix text of a version key "gr:<id>:<index>" ("of the Owl", Utilities.SuffixLabels), nil for a key it can't read.
-- For rows that hold only the key (stock without a trade record); a version's name is the item's name and this label.
function H.VersionLabel(vk)
  local index = type(vk) == "string" and vk:match("^gr:%d+:(%d+)$")
  local U = Auctionator and Auctionator.Utilities
  local label = index and type(U) == "table" and type(U.SuffixLabels) == "table" and U.SuffixLabels[tonumber(index)]
  return type(label) == "string" and label or nil
end

-- The key to price one version of an item by: vkey (H.VersionKey) when given, whether or not Auctionator has prices for
-- it; else the item id's key. A version without prices of its own has none: the item id's key holds the cheapest listing
-- of any version, which never stands in for it.
function H.PriceKey(itemID, vkey)
  if vkey then return vkey end
  return tostring(itemID)
end

-- db key for an item id or item link. A link of gear with a version of its own gets that version's key (random-suffix
-- gear: "gr:<id>:<suffix>"), with or without prices in Auctionator's database. An id, a link without a version, or a
-- link of an item the client has not loaded yet (and no suffix bonus ID) gets the basic key, the item id.
function H.DBKeyForItem(itemOrLink)
  if type(itemOrLink) == "number" then return tostring(itemOrLink) end
  if type(itemOrLink) ~= "string" then return nil end
  local vkey = H.VersionKey(itemOrLink)
  if vkey then return vkey end
  local ok, base = pcall(basicKey, itemOrLink)
  if not (ok and base) then base = itemOrLink:match("item:(%d+)") end
  return base
end

-- The home market price (H.HomePrice) of an item as its link prices it: the price of the link's own version
-- (H.DBKeyForItem; nil when that version has none) when that differs from the item id's, else the item id's. link may be nil.
function H.HomePriceOf(itemID, link)
  local key = link and H.DBKeyForItem(link)
  if key and key ~= tostring(itemID) then return H.HomePrice(nil, key) end
  return H.HomePrice(itemID)
end

-- Ask Auctionator to call fn after its full and incremental scans (public API).
-- Returns true when registered.
function H.RegisterForDBUpdate(fn)
  local ok = pcall(function() Auctionator.API.v1.RegisterForDBUpdate(CALLER, fn) end)
  return ok
end

-- Price data stamp: a number that moves whenever Auctionator's database updates (RegisterForDBUpdate), another
-- Auctionator API shows up, or our price recorder changes the candles (a pass that changed one, the roll-up; H.Bump). Second result: whether it
-- follows Auctionator's updates; false when the callback could not be registered (retried once a second), and
-- callers then also expire what they cached by time. Caches of price-derived results key on it, not on the
-- records' A.Data.version.
local stamp, stampFollows, stampAPI, stampTried = 0, false, nil, nil
local bumpSubs = {}
local function apiV1() return Auctionator.API.v1 end
-- fn() after each H.Bump: the window refreshes the page it shows, whose price reads key on the stamp.
function H.OnBump(fn) bumpSubs[#bumpSubs + 1] = fn end
function H.Bump()
  stamp = stamp + 1
  for _, fn in ipairs(bumpSubs) do pcall(fn) end
end
function H.Stamp()
  local ok, api = pcall(apiV1)
  if not ok then api = nil end
  if api ~= stampAPI then stampAPI, stampFollows, stampTried = api, false, nil; stamp = stamp + 1 end
  if api and not stampFollows then
    local now = time()
    if stampTried ~= now then stampTried = now; stampFollows = H.RegisterForDBUpdate(H.Bump) == true end
  end
  return stamp, stampFollows
end

-- Ask Auctionator's event bus to call fn(scan) when a full scan or an incremental scan completes
-- (Auctionator.FullScan.Events / IncrementalScan.Events ScanComplete). scan = { family = "full"|"incremental",
-- data (the rows the event handed over, read with H.ScanRow), n (row count) }, or nil when the event carried no
-- rows. An error in fn is logged and never reaches Auctionator's bus. Returns true when at least one event is
-- registered; false when the tables or the bus are missing (older or changed Auctionator).
function H.RegisterForScanComplete(fn)
  local ok, n = pcall(function()
    local events, family = {}, {}
    for _, src in ipairs({ { "FullScan", "full" }, { "IncrementalScan", "incremental" } }) do
      local e = Auctionator[src[1]] and Auctionator[src[1]].Events
      if type(e) == "table" and e.ScanComplete then
        events[#events + 1] = e.ScanComplete
        family[e.ScanComplete] = src[2]
      end
    end
    if #events == 0 or not (Auctionator.EventBus and Auctionator.EventBus.Register) then return 0 end
    local listener = { ReceiveEvent = function(_, name, data)
      local scan = type(data) == "table" and { family = family[name], data = data, n = #data } or nil
      local okF, err = pcall(fn, scan)
      if not okF and A.LogError then A.LogError("scan listener", err) end
    end }
    Auctionator.EventBus:Register(listener, events)
    return #events
  end)
  return ok and n > 0
end

-- When Auctionator last started a scan (time()): the latest of its full scan (TimeOfLastReplicateScan, or
-- TimeOfLastGetAllScan at the legacy AH) and its summary scan (TimeOfLastBrowseScan) in Auctionator.SavedState.
-- nil when it never scanned or the table changed.
local SCAN_TIMES = { "TimeOfLastReplicateScan", "TimeOfLastGetAllScan", "TimeOfLastBrowseScan" }
local function lastScanOf()
  local s, last = Auctionator.SavedState, nil
  for _, k in ipairs(SCAN_TIMES) do
    local t = s[k]
    if type(t) == "number" and t > 0 and (not last or t > last) then last = t end
  end
  return last
end
function H.LastScanTime()
  local ok, t = pcall(lastScanOf)
  return ok and t or nil
end

-- One scan row: a C_AuctionHouse browse result ({ itemKey = { itemID, ... }, totalQuantity, minPrice }) from the
-- incremental scan, a replicate row ({ replicateInfo = GetReplicateItemInfo's returns, timeLeft }) from the full
-- scan, or (scan.live, H.ReplicateList) the client's replicate list itself, whose indexes start at 0.
local function unitOf(q, buyout)
  return (type(buyout) == "number" and type(q) == "number" and q > 0) and buyout / q or nil
end
local function readRow(scan, i)
  if scan.live then
    local _, _, q, _, _, _, _, _, _, buyout, _, _, _, _, _, _, id = C_AuctionHouse.GetReplicateItemInfo(i - 1)
    return id, q, unitOf(q, buyout)
  end
  local row = scan.data[i]
  if scan.family == "full" then
    local info = row.replicateInfo
    return info[17], info[3], unitOf(info[3], info[10])
  end
  return row.itemKey.itemID, row.totalQuantity, row.minPrice
end

-- Row i of a scan (H.RegisterForScanComplete, H.ReplicateList): itemID, units listed, lowest unit price (nil when
-- none), or nil when the row can't be read (changed shape, secret values).
function H.ScanRow(scan, i)
  local ok, id, q, p = pcall(readRow, scan, i)
  if not (ok and readable(id) and readable(q) and readable(p)) then return nil end
  if type(id) ~= "number" or type(q) ~= "number" or q < 0 then return nil end
  return id, q, (type(p) == "number" and p > 0) and p or nil
end

local function timeLeftOf(scan, i)
  if scan.live then
    local get = C_AuctionHouse.GetReplicateItemTimeLeft
    return get and get(i - 1)
  end
  return scan.family == "full" and scan.data[i].timeLeft or nil
end

-- Time-left band 1..4 (short, medium, long, very long) of listing row i of a full scan (Auctionator's rows or the
-- replicate list), from the client's Enum.AuctionHouseTimeLeftBand value (Short = 0 when the enum is missing); nil
-- for a browse row, an unknown value or a secret one. A separate read, so callers ask only for the rows they keep.
function H.ScanBand(scan, i)
  local ok, v = pcall(timeLeftOf, scan, i)
  if not (ok and type(v) == "number" and readable(v)) then return nil end
  local E = Enum and Enum.AuctionHouseTimeLeftBand
  local b = v - (E and type(E.Short) == "number" and E.Short or 0) + 1
  return (b >= 1 and b <= 4 and b % 1 == 0) and b or nil
end

local function replicateCount()
  local n = C_AuctionHouse.GetNumReplicateItems()
  return (type(n) == "number" and readable(n)) and n or 0
end

-- The row count of a scan now: a smaller or larger count than at the event means Auctionator reused the table
-- (or the replicate list changed).
function H.ScanRows(scan)
  local ok, n = pcall(function() return scan.live and replicateCount() or #scan.data end)
  return ok and n or -1
end

-- The client's replicate list (the listings of the full scan another addon or Auctionator asked for) as a scan
-- for H.ScanRow: { family = "full", live = true, n }. Reads only; nil when the list is empty or the API missing.
function H.ReplicateList()
  local AH = C_AuctionHouse
  if not (AH and AH.GetNumReplicateItems and AH.GetReplicateItemInfo) then return nil end
  local ok, n = pcall(replicateCount)
  if not ok or n <= 0 then return nil end
  return { family = "full", live = true, n = n }
end

-- Money as Auctionator writes its own price lines (coin icons, padded to line up), or nil when its
-- formatter is missing or fails (callers fall back to their own).
function H.PaddedMoney(copper)
  local ok, s = pcall(function() return Auctionator.Utilities.CreatePaddedMoneyString(copper) end)
  if ok and type(s) == "string" then return s end
  return nil
end

-- Calls fn after Auctionator adds its Auction line to an item tooltip (Auctionator.Tooltip.AddAuctionTip,
-- a secure post-hook). Returns true when hooked, false when the function is missing.
function H.HookAuctionTip(fn)
  local ok, hooked = pcall(function()
    local tip = Auctionator and Auctionator.Tooltip
    if type(tip) ~= "table" or type(tip.AddAuctionTip) ~= "function" then return false end
    hooksecurefunc(tip, "AddAuctionTip", fn)
    return true
  end)
  return ok and hooked == true
end

-- Auctionator's saved posting history ({ [itemKey] = { { price, quantity, time }, ... } }), or nil when
-- the variable is not there (Auctionator off for this character, or never posted).
function H.PostingHistory()
  local ok, t = pcall(function() return AUCTIONATOR_POSTING_HISTORY end)
  if ok and type(t) == "table" then return t end
  return nil
end

-- Auctionator's "price history days" setting, or nil.
function H.HistoryDays()
  local ok, v = pcall(function()
    return Auctionator.Config.Get(Auctionator.Config.Options.PRICE_HISTORY_DAYS)
  end)
  if ok and type(v) == "number" then return v end
  return nil
end

-- Shopping list through the public API. specs: array of { searchString, isExact, maxPrice }.
-- Returns count of items in the list, or nil and a reason.
function H.CreateShoppingList(listName, specs)
  H.DedupeShoppingList(listName)
  local strings = {}
  for _, spec in ipairs(specs) do
    local ok, str = pcall(function() return Auctionator.API.v1.ConvertToSearchString(CALLER, spec) end)
    if ok and type(str) == "string" then strings[#strings + 1] = str end
  end
  if #strings == 0 then return nil, L["Auctionator could not build any search strings"] end
  local ok, err = pcall(function() Auctionator.API.v1.CreateShoppingList(CALLER, listName, strings) end)
  if not ok then return nil, reason("CreateShoppingList", err) end
  return #strings
end

function H.CanCreateShoppingList()
  local ok, v = pcall(function()
    return type(Auctionator.API.v1.CreateShoppingList) == "function"
      and type(Auctionator.API.v1.ConvertToSearchString) == "function"
  end)
  return ok and v == true
end

-- Searches the AH for the items by exact name on Auctionator's Shopping tab (MultiSearchExact; the AH must be
-- open). Returns true, or nil and a reason.
function H.SearchExact(names)
  local ok, err = pcall(function()
    local fn = Auctionator.API.v1.MultiSearchExact
    if type(fn) ~= "function" then error(L["Auctionator search is not available"], 0) end
    fn(CALLER, names)
  end)
  if not ok then return nil, reason("MultiSearchExact", err) end
  return true
end

-- Auctionator's recent Shopping-tab searches, newest first (Auctionator.Shopping.Recents; it keeps 30 and saves them
-- between sessions): the text as it was searched, so a name in quotes for an exact one, or the extended form
-- "name;category;..." Searches from a shopping list are not in it. A plain array of strings, empty when there is none.
function H.RecentSearches()
  local ok, list = pcall(function() return Auctionator.Shopping.Recents.GetAll() end)
  local out = {}
  if ok and type(list) == "table" then
    for i = 1, math.min(#list, 30) do
      local s = list[i]
      if type(s) == "string" and readable(s) then out[#out + 1] = s end
    end
  end
  return out
end

-- The same search for terms with more than a name (MultiSearchAdvanced; the AH must be open): each term is
-- { searchString = exact name, isExact = true, quantity = n }. Returns true, or nil and a reason.
function H.SearchAdvanced(terms)
  local ok, err = pcall(function()
    local fn = Auctionator.API.v1.MultiSearchAdvanced
    if type(fn) ~= "function" then error(L["Auctionator search is not available"], 0) end
    fn(CALLER, terms)
  end)
  if not ok then return nil, reason("MultiSearchAdvanced", err) end
  return true
end

-- Puts a bag item up for sale on Auctionator's Selling tab: the item in the sell slot, the prices Auctionator's own.
-- The same steps as Auctionator's bag-click hook (Source_ModernAH/Selling/Hooks.lua SelectOwnItem): open the tab
-- (AuctionatorTabs_Selling:Click(), as its MultiSearch API does for Shopping), then fire BagItemClicked on its event
-- bus with the posting info of the item. Nothing is posted: the player presses Auctionator's Post button.
local SELL_SOURCE = {}

local function isFn(t, k) return type(t) == "table" and type(t[k]) == "function" end

-- Is Auctionator's Selling path all there (tab, event bus, bag cache, posting info, item location)?
function H.CanSell()
  local ok, v = pcall(function()
    return isFn(AuctionatorTabs_Selling, "Click")
      and isFn(Auctionator.EventBus, "Fire") and isFn(Auctionator.EventBus, "RegisterSource")
      and type(Auctionator.Selling.Events.BagItemClicked) == "string"
      and isFn(AuctionatorBagCacheFrame, "CacheLinkInfo") and isFn(AuctionatorBagCacheFrame, "GetByLinkInstant")
      and isFn(Auctionator.Groups.Utilities, "ToPostingItem")
      and isFn(ItemLocation, "CreateFromBagAndSlot")
      and isFn(C_Item, "GetItemLink")
      and isFn(C_AuctionHouse, "IsSellItemValid") and isFn(C_AuctionHouse, "GetAvailablePostCount")
  end)
  return ok and v == true
end

-- The bag slot holding itemID: the hinted slot while it still holds it, else the first stack the AH takes.
local function sellLocation(itemID, bag, slot)
  if not (isFn(C_Container, "GetContainerNumSlots") and isFn(C_Container, "GetContainerItemInfo")) then return nil end
  local first
  local function try(b, s)
    local ok, info = pcall(C_Container.GetContainerItemInfo, b, s)
    if not (ok and type(info) == "table" and info.itemID == itemID) then return nil end
    local loc = ItemLocation:CreateFromBagAndSlot(b, s)
    first = first or loc
    local okv, valid = pcall(function() return loc:IsValid() and C_AuctionHouse.IsSellItemValid(loc) end)
    if okv and valid then return loc end
  end
  if type(bag) == "number" and type(slot) == "number" then
    local loc = try(bag, slot)
    if loc then return loc end
  end
  local ids = A.InventoryRecorder and A.InventoryRecorder.BagIDs() or { 0, 1, 2, 3, 4 }
  for _, b in ipairs(ids) do
    local okn, n = pcall(C_Container.GetContainerNumSlots, b)
    if okn and type(n) == "number" then
      for s = 1, n do
        local loc = try(b, s)
        if loc then return loc end
      end
    end
  end
  return nil, first
end

-- Is the item in the bags and sellable at the AH? (False without the container API.)
function H.InBags(itemID)
  if type(itemID) ~= "number" or not H.CanSell() then return false end
  local ok, loc = pcall(sellLocation, itemID)
  return ok and loc ~= nil
end

-- Selling tab for the bag item itemID (bag and slot are a hint, the slot is checked). Returns true, or nil and a
-- short reason. The AH must be open. The item loads asynchronously, so a late failure is printed, not returned.
function H.SellItem(itemID, bag, slot)
  if type(itemID) ~= "number" then return nil, L["no item"] end
  if not H.CanSell() then return nil, L["Auctionator's Selling tab is not available"] end
  local open = false
  pcall(function() open = AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end)
  if not open then return nil, L["the AH is not open"] end
  local okl, loc, blocked = pcall(sellLocation, itemID, bag, slot)
  if not okl then return nil, L["bags not readable"] end
  if not loc then
    if blocked then
      pcall(function() -- Auctionator's own reason ("cannot be auctioned") on the error line
        if isFn(Auctionator.Selling, "ShowCannotSellReason") then Auctionator.Selling.ShowCannotSellReason(blocked)
        else C_AuctionHouse.IsSellItemValid(blocked, true) end
      end)
      return nil, L["the AH does not take that item"]
    end
    return nil, L["none in your bags"]
  end
  local ok, err = pcall(function()
    local link = C_Item.GetItemLink(loc)
    if type(link) ~= "string" then error(L["item not loaded yet"], 0) end
    AuctionatorTabs_Selling:Click()
    AuctionatorBagCacheFrame:CacheLinkInfo(link, function()
      local fired, why = pcall(function()
        local info = Auctionator.Groups.Utilities.ToPostingItem(AuctionatorBagCacheFrame:GetByLinkInstant(link, true))
        info.itemLink = link
        info.location = loc
        info.count = C_AuctionHouse.GetAvailablePostCount(loc)
        Auctionator.EventBus:RegisterSource(SELL_SOURCE, "ForeverAuctionatorLedger")
        Auctionator.EventBus:Fire(SELL_SOURCE, Auctionator.Selling.Events.BagItemClicked, info)
      end)
      if not fired then A.Print(L["could not put it up for sale: %s"]:format(reason("Selling", why))) end
    end)
  end)
  if not ok then return nil, reason("Selling", err) end
  return true
end

-- Auctionator's Selling tab sale form (AuctionatorSellingFrame.SaleItemFrame) as plain values for the sell guard
-- (UI/SellGuard.lua), read only: { button (its Post button), itemID, link, location, commodity, price (per unit, its
-- Price box), qty (its Quantity box), duration (index 1/2/3, nil when unknown) }. nil while the form or its Post
-- button is hidden, no item is picked, or a field is missing.
function H.SaleForm()
  local ok, f = pcall(function()
    local form = AuctionatorSellingFrame.SaleItemFrame
    local info, button = form.itemInfo, form.PostButton
    if not (form:IsVisible() and type(info) == "table" and type(button) == "table" and button:IsVisible()) then return nil end
    local d
    if isFn(form, "GetDuration") then d = form:GetDuration() end
    return { button = button, itemID = info.itemID, link = info.itemLink, location = info.location,
      commodity = info.isCommodity == true, price = form.Price:GetAmount(), qty = form.Quantity:GetNumber(), duration = d }
  end)
  if ok and type(f) == "table" then return f end
  return nil
end

-- Search term of a shopping list entry (the quoted or bare first field), lower case, or nil.
local function termOf(str)
  if type(str) ~= "string" then return nil end
  local t = str:match('^"([^"]*)"') or str:match("^([^;]*)")
  return t and t:lower() or nil
end

function H.CanAlterShoppingList()
  local ok, v = pcall(function()
    local api = Auctionator.API.v1
    return type(api.AlterShoppingListItem) == "function" and type(api.GetShoppingListItems) == "function"
  end)
  return ok and v == true
end

function H.CanRemoveShoppingListItem()
  local ok, v = pcall(function() return type(Auctionator.API.v1.DeleteShoppingListItem) == "function" end)
  return ok and v == true
end

-- Is the Auction House window open?
local function ahOpen()
  local ok, v = pcall(function() return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end)
  return ok and v == true
end

-- UpdateShoppingList's reason when a background push waits for the Auction House to close.
H.WAIT_AH = L["waiting for the AH to close"]

-- Deletes a shopping list: the API's DeleteShoppingList when Auctionator has it, else its list manager's Delete (what
-- its own Delete button calls; v358's API has no list delete). Raises an error when neither exists or the list is
-- missing (call it in a pcall).
local function deleteList(listName)
  local fn = Auctionator.API.v1.DeleteShoppingList
  if type(fn) == "function" then return fn(CALLER, listName) end
  local lm = Auctionator.Shopping and Auctionator.Shopping.ListManager
  if type(lm) ~= "table" or type(lm.Delete) ~= "function" then error(L["Auctionator cannot delete lists"], 0) end
  lm:Delete(listName)
end

local function canDeleteList()
  local ok, v = pcall(function()
    local lm = Auctionator.Shopping and Auctionator.Shopping.ListManager
    return type(Auctionator.API.v1.DeleteShoppingList) == "function" or type(lm) == "table" and type(lm.Delete) == "function"
  end)
  return ok and v or false
end

-- Brings the named list up to date in place: an entry for the same item gets its search string altered
-- (new max price and quantity); entries for items no longer wanted are reused for new items; the list
-- is created only when it does not exist yet or the alter API is missing. The API has no "add entry"
-- call, so when more items are wanted than the list has entries the list is deleted and created again
-- (when Auctionator can delete a list: deleteList), else the extra items are counted in `skipped`.
-- opts.remove: entries no longer wanted are deleted (DeleteShoppingListItem, when it exists) instead of
-- left alone, and an empty specs list empties the list.
-- opts.background: a push the player did not ask for. While the Auction House is open it never creates or
-- recreates the list: Auctionator's Shopping tab opens and searches every list CreateShoppingList makes,
-- replacing what the player is looking at. It changes nothing then and returns nil, H.WAIT_AH.
-- specs as CreateShoppingList. Returns count of wanted items, nil, { altered, reused, created, left,
-- removed, skipped, recreated } (left = old entries no longer wanted, neither reused nor removed), or nil
-- and a reason.
function H.UpdateShoppingList(listName, specs, opts)
  H.DedupeShoppingList(listName, { background = type(opts) == "table" and opts.background })
  local remove = type(opts) == "table" and opts.remove
  local background = type(opts) == "table" and opts.background
  local strings, terms = {}, {}
  for _, spec in ipairs(specs) do
    local ok, str = pcall(function() return Auctionator.API.v1.ConvertToSearchString(CALLER, spec) end)
    if ok and type(str) == "string" then strings[#strings + 1] = str; terms[#terms + 1] = termOf(str) end
  end
  if #strings == 0 and not (remove and #specs == 0) then return nil, L["Auctionator could not build any search strings"] end
  local existing
  if H.CanAlterShoppingList() then
    local ok, items = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, listName) end)
    if ok and type(items) == "table" then existing = items end
  end
  if not existing then
    if #strings == 0 then return 0, nil, { altered = 0, reused = 0, created = 0, left = 0, removed = 0, skipped = 0 } end
    if background and ahOpen() then return nil, H.WAIT_AH end
    local n, err = H.CreateShoppingList(listName, specs)
    if not n then return nil, err end
    return n, nil, { altered = 0, reused = 0, created = n, left = 0, removed = 0, skipped = 0 }
  end
  -- Plan first: each wanted item keeps its own entry (match) or takes a free one; too few free entries means
  -- the list is recreated, before anything is altered.
  local byTerm, used, match, pending = {}, {}, {}, {}
  for i, old in ipairs(existing) do
    local t = termOf(old)
    if t and not byTerm[t] then byTerm[t] = i end
  end
  for k, str in ipairs(strings) do
    local i = terms[k] and byTerm[terms[k]]
    if i and not used[i] then used[i] = true; match[k] = i else pending[#pending + 1] = str end
  end
  local free = 0
  for i in ipairs(existing) do if not used[i] then free = free + 1 end end
  if #pending > free and canDeleteList() then
    if background and ahOpen() then return nil, H.WAIT_AH end
    local ok = pcall(deleteList, listName)
    if ok then
      local n, err = H.CreateShoppingList(listName, specs)
      if not n then
        -- the old list is gone: put its entries back rather than leave the player with no list
        pcall(function() Auctionator.API.v1.CreateShoppingList(CALLER, listName, existing) end)
        return nil, err
      end
      return n, nil, { altered = 0, reused = 0, created = n, left = 0, removed = 0, skipped = 0, recreated = true }
    end
  end
  local stats = { altered = 0, reused = 0, created = 0, left = 0, removed = 0, skipped = 0 }
  local function alter(i, new)
    local ok = pcall(function() Auctionator.API.v1.AlterShoppingListItem(CALLER, listName, existing[i], new) end)
    return ok
  end
  for k, str in ipairs(strings) do
    local i = match[k]
    if i and existing[i] ~= str and alter(i, str) then stats.altered = stats.altered + 1 end
  end
  local slot = 1
  for _, str in ipairs(pending) do
    while existing[slot] and used[slot] do slot = slot + 1 end
    if existing[slot] then
      used[slot] = true
      if alter(slot, str) then stats.reused = stats.reused + 1 end
    else
      stats.skipped = stats.skipped + 1
    end
  end
  local canRemove = remove and H.CanRemoveShoppingListItem()
  for i in ipairs(existing) do
    if not used[i] then
      local ok = canRemove and pcall(function() Auctionator.API.v1.DeleteShoppingListItem(CALLER, listName, existing[i]) end)
      if ok then stats.removed = stats.removed + 1 else stats.left = stats.left + 1 end
    end
  end
  return #strings, nil, stats
end

-- Does Auctionator have a shopping list of that name? true / false from its list names when the API offers
-- them (GetAllShoppingListNames, feature-detected), else nil: cannot tell.
local function listExists(listName)
  local ok, names = pcall(function()
    local fn = Auctionator.API.v1.GetAllShoppingListNames
    if type(fn) == "function" then return fn(CALLER) end
  end)
  if not (ok and type(names) == "table") then return nil end
  for _, n in ipairs(names) do if n == listName then return true end end
  return false
end

-- Auctionator's API replaces, reads and deletes only the first list of a name, and its list manager does not stop a
-- second list of the same name (an import, its own New list button, an older build of ours): the second stays for good.
-- sameNamed gives how many lists carry the name and their entries, through the list manager's GetCount and GetByIndex
-- (the one internal, with Delete, this file uses); nil when it cannot tell.
local function sameNamed(listName)
  local ok, n, all = pcall(function()
    local lm = Auctionator.Shopping.ListManager
    if type(lm.GetCount) ~= "function" or type(lm.GetByIndex) ~= "function" then return nil end
    local c, items = 0, {}
    for i = 1, lm:GetCount() do
      local l = lm:GetByIndex(i)
      if l:GetName() == listName then c = c + 1; items[#items + 1] = l:GetAllItems() end
    end
    return c, items
  end)
  if ok then return n, all end
  return nil
end

-- Only a list of ours is merged or deleted by name: one of ListNames' names, or an earlier one (ListNames.RENAMES). A list
-- the player named (a Market watch group's list, say) may be two lists of their own on purpose.
local function ownName(listName)
  local N = A.ListNames
  return N.IsOurs(listName) or N.IsOld(listName)
end

-- Leaves one list of the name: the entries of all of them (the first list's first, none twice) go on one list. The merged
-- list is made first under "<name> (merging)" and read back; only when every entry is there are the lists of the name
-- deleted, the list made again under the name (Auctionator has no rename), read back and found exactly once, and the
-- "(merging)" copy deleted. A step that fails stops there: the lists of the name, or the verified "(merging)" copy, are
-- still there (never none), and the next call picks the copy up (its entries join the merge). Nothing is done in
-- combat, and with opts.background not while the AH is open (creating a list makes Auctionator's Shopping tab search it).
-- Returns true (also when there was nothing to merge), nil and H.WAIT_AH to try later, or nil and a reason.
function H.DedupeShoppingList(listName, opts)
  if not ownName(listName) then return true end
  local n, all = sameNamed(listName)
  if not n then return true end
  local tmp = listName .. " (merging)"
  local tn, tall = sameNamed(tmp)
  tn, tall = tn or 0, tall or {}
  if n < 2 and tn == 0 then return true end
  if (InCombatLockdown and InCombatLockdown()) or (type(opts) == "table" and opts.background and ahOpen()) then
    return nil, H.WAIT_AH
  end
  if not (canDeleteList() and H.CanCreateShoppingList()) then return nil, L["Auctionator cannot delete lists"] end
  local merged, seen = {}, {}
  for _, group in ipairs({ all, tall }) do
    for _, items in ipairs(group) do
      for _, str in ipairs(items) do
        if not seen[str] then seen[str] = true; merged[#merged + 1] = str end
      end
    end
  end
  -- makes the list (replacing the first of its name) and reads it back: nil and a reason unless every entry is there
  local function write(name)
    local okC, e = pcall(function() Auctionator.API.v1.CreateShoppingList(CALLER, name, merged) end)
    if not okC then return nil, reason("CreateShoppingList", e) end
    local okR, back = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, name) end)
    if not (okR and type(back) == "table") then return nil, L["Auctionator could not read the list \"%s\""]:format(name) end
    local got = {}
    for _, str in ipairs(back) do got[str] = true end
    for _, str in ipairs(merged) do
      if not got[str] then return nil, L["Auctionator did not keep every entry of \"%s\""]:format(name) end
    end
    return true
  end
  local ok, why = write(tmp)
  if not ok then return nil, why end
  for _ = 1, n do
    local okD, e = pcall(deleteList, listName)
    if not okD then return nil, reason("DeleteShoppingList", e) end
  end
  ok, why = write(listName)
  if not ok then return nil, why end
  local count = sameNamed(listName)
  if count and count ~= 1 then return nil, L["Auctionator did not keep every entry of \"%s\""]:format(listName) end
  local left = sameNamed(tmp) or 0
  for _ = 1, left do pcall(deleteList, tmp) end
  return true
end

-- A GetShoppingListItems error that says there is no such list (Auctionator raises one for an unknown name).
local function missingListError(err)
  local e = tostring(err):lower()
  for _, part in ipairs({ "exist", "not found", "no list", "no such", "unknown" }) do
    if e:find(part, 1, true) then return true end
  end
  return false
end

-- Does Auctionator have a shopping list of that name? true / false from its list names, else from reading the list (a
-- "no such list" error: false); nil when it cannot tell.
function H.ShoppingListExists(listName)
  local exists = listExists(listName)
  if exists ~= nil then return exists end
  local ok, items = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, listName) end)
  if ok and type(items) == "table" then return true end
  if not ok and missingListError(items) then return false end
  return nil
end

-- Moves the list oldName to newName (the API has no rename): the entries of both lists end up on newName (the ones
-- already there first, then the old list's others), and oldName is deleted. Nothing is dropped, so entries the player
-- added by hand come along. Nothing is touched when Auctionator cannot delete lists, when either list cannot be read,
-- or (opts.background) while the Auction House is open: the Shopping tab searches every list CreateShoppingList makes.
-- Returns true (moved, or there was no oldName), or nil and a reason (H.WAIT_AH while the AH is open).
function H.RenameShoppingList(oldName, newName, opts)
  H.DedupeShoppingList(oldName, opts)
  H.DedupeShoppingList(newName, opts)
  local exists = listExists(oldName)
  local ok, old = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, oldName) end)
  if exists == nil then
    if ok and type(old) == "table" then exists = true
    elseif not ok and missingListError(old) then exists = false
    else return nil, L["Auctionator could not tell whether \"%s\" exists"]:format(oldName) end
  end
  if not exists then return true end
  if type(opts) == "table" and opts.background and ahOpen() then return nil, H.WAIT_AH end
  if not (ok and type(old) == "table") then return nil, L["Auctionator could not read the list \"%s\""]:format(oldName) end
  if not (canDeleteList() and H.CanCreateShoppingList()) then return nil, L["Auctionator cannot delete lists"] end
  local okN, have = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, newName) end)
  if not (okN and type(have) == "table") then
    local newExists = listExists(newName)
    if newExists == nil then newExists = not (not okN and missingListError(have)) end
    if newExists then return nil, L["Auctionator could not read the list \"%s\""]:format(newName) end
    have = {}
  end
  local strings, seen = {}, {}
  for _, str in ipairs(have) do strings[#strings + 1] = str; seen[str] = true end
  for _, str in ipairs(old) do
    if not seen[str] then strings[#strings + 1] = str; seen[str] = true end
  end
  local okC, err = pcall(function() Auctionator.API.v1.CreateShoppingList(CALLER, newName, strings) end)
  if not okC then return nil, reason("CreateShoppingList", err) end
  -- the old list goes only once the new one reads back with every entry: Auctionator may have dropped some
  local okR, back = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, newName) end)
  if not (okR and type(back) == "table") then return nil, L["Auctionator could not read the list \"%s\""]:format(newName) end
  local got = {}
  for _, str in ipairs(back) do got[str] = true end
  for _, str in ipairs(strings) do
    if not got[str] then return nil, L["Auctionator did not keep every entry of \"%s\""]:format(newName) end
  end
  local okD, derr = pcall(deleteList, oldName)
  if not okD then return nil, reason("DeleteShoppingList", derr) end
  return true
end

-- Puts one entry on the named list and keeps the others: an entry for the same item is altered in place,
-- a new item is added by creating the list again (CreateShoppingList replaces a list) with the old
-- entries plus the new one. The list is created with the one entry only when it does not exist (its name
-- is not among Auctionator's list names, or, without that API, reading it failed with a "no such list"
-- error); a list that exists but cannot be read is left alone (nil and the reason), never recreated.
-- spec as CreateShoppingList. Returns the list's entry count, or nil and a reason.
function H.AddToShoppingList(listName, spec)
  H.DedupeShoppingList(listName)
  local ok, str = pcall(function() return Auctionator.API.v1.ConvertToSearchString(CALLER, spec) end)
  if not ok or type(str) ~= "string" then return nil, L["Auctionator could not build the search string"] end
  local okL, existing = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, listName) end)
  if not (okL and type(existing) == "table") then
    local exists = listExists(listName)
    if exists == nil then exists = not (not okL and missingListError(existing)) end
    if exists then
      return nil, L["Auctionator could not read the list \"%s\""]:format(listName) .. (okL and "" or (": " .. reason("GetShoppingListItems", existing)))
    end
    existing = nil
  end
  local strings, term = {}, termOf(str)
  for _, old in ipairs(existing or {}) do
    if term and termOf(old) == term then
      if old == str then return #existing end
      local okA = pcall(function() Auctionator.API.v1.AlterShoppingListItem(CALLER, listName, old, str) end)
      if okA then return #existing end
    else
      strings[#strings + 1] = old
    end
  end
  strings[#strings + 1] = str
  local okC, err = pcall(function() Auctionator.API.v1.CreateShoppingList(CALLER, listName, strings) end)
  if not okC then return nil, reason("CreateShoppingList", err) end
  return #strings
end

-- Deletes the named shopping list when it exists (its name is among Auctionator's list names, or, without that
-- API, reading it works), through deleteList. opts.background: a deletion the player did not ask for, never made while the Auction
-- House is open (its Shopping tab may show the list). Returns true (deleted), false (no such list), or nil and a
-- reason (cannot tell, cannot delete, or H.WAIT_AH).
function H.DeleteShoppingList(listName, opts)
  local exists = listExists(listName)
  if exists == nil then
    local ok, items = pcall(function() return Auctionator.API.v1.GetShoppingListItems(CALLER, listName) end)
    if ok and type(items) == "table" then exists = true
    elseif not ok and missingListError(items) then exists = false
    else return nil, L["Auctionator could not tell whether \"%s\" exists"]:format(listName) end
  end
  if not exists then return false end
  if type(opts) == "table" and opts.background and ahOpen() then return nil, H.WAIT_AH end
  local ok, err = pcall(deleteList, listName)
  if not ok then return nil, reason("DeleteShoppingList", err) end
  -- a second list of one of our names goes too (Auctionator deletes only the first)
  if ownName(listName) then
    for _ = 1, 20 do
      if (sameNamed(listName) or 0) == 0 or not pcall(deleteList, listName) then break end
    end
  end
  return true
end

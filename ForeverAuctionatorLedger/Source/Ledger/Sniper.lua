-- Sniper engine: find current AH listings below market value. UI-free; a page calls this API.
-- The client wants a hardware event (click) per search and per purchase, so nothing here runs on a
-- timer: the UI calls Step() from a click handler, each call issues at most one search, results
-- arrive through AH events. Buying is Buy() (items) or Buy() + Confirm() (commodities, two clicks).
-- The ledger's purchase record comes from the buyer mail (Recorder/Purchase), nothing is recorded here.
--
-- API (every action returns ok, reason; false, reason when the AH is closed or the call is invalid)
--   Ready()                              AH open?
--   List() / Add(id, opts) / Remove(id) / Set(id, opts) / Threshold(id)
--       list entry { itemID, mode = "pct"|"max", pct = 0.7, max = copper }; default pct = settings.sniperDefaultPct
--   FromWatchlist()                      itemIDs pinned on the Market page
--   RestockCandidates(opts)              entries for items you sell often and hold none of
--   SetValueProvider(fn|nil)             fn(itemID) -> copper|nil; default Market.FairPrice (14d median), else Auctionator
--   Start(list, opts) / Step() / Stop()  scan: Step = one search per click
--   Status() / Hits()                    progress and hits (sorted by pctOfValue ascending)
--   Buy(hit, qty) / Confirm() / CancelPurchase() / Pending()   buying
--   OnUpdate(fn)                         fn(kind, status); returns a function that removes it
-- Hit: { itemID, link, unitPrice, qty, value, threshold, pctOfValue, estProfitUnit, estProfit,
--        auctionID, buyout, commodity }
local A = AHLedger
local S = {}
A.Sniper = S

function S.Cut(ah) return A.Util.Cut(ah or A.Util.AH()) end -- AH cut for the profit estimate: 0.15 at Blackwater, else 0.05
S.DEFAULT_PCT = 0.7
S.MAX_ROWS = 200       -- listings read per search
S.SEARCH_TIMEOUT = 8   -- seconds before an unanswered search is given up (checked on the next click)

local open = false
local callbacks = {}
local provider
local scan                    -- running scan or nil
local pending                 -- commodity purchase waiting for a price or a confirm

local function now() return (GetTime or time)() end
local function cah() return type(C_AuctionHouse) == "table" and C_AuctionHouse or nil end
local function callApi(name, ...)
  local api = cah()
  if not (api and type(api[name]) == "function") then return false, "missing" end
  return pcall(api[name], ...)
end
local function hasApi(name) local api = cah(); return api ~= nil and type(api[name]) == "function" end

local function isID(v) return type(v) == "number" and v > 0 and v == math.floor(v) and v < 1e9 end
local function isMoney(v) return type(v) == "number" and v >= 1 and v == math.floor(v) and v < 1e12 end

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or {}
end

function S.DefaultPct()
  local p = settings().sniperDefaultPct
  if type(p) == "number" and p > 0 and p <= 1 then return p end
  return S.DEFAULT_PCT
end

-- ## Callbacks

local function copyStatus()
  local st = scan
  local out = { running = st ~= nil and not st.done, done = st ~= nil and st.done or false,
    total = st and #st.queue or 0, index = st and st.idx or 0, scanned = st and st.scanned or 0,
    skipped = st and st.skipped or 0, failed = st and st.failed or 0, hits = st and #st.hits or 0,
    awaiting = st ~= nil and st.awaiting ~= nil, throttled = st ~= nil and st.throttled or false,
    current = st and st.awaiting and st.awaiting.itemID or nil, open = S.Ready() }
  return out
end

local function fire(kind)
  for _, fn in ipairs(callbacks) do pcall(fn, kind, copyStatus()) end
end

function S.OnUpdate(fn)
  if type(fn) ~= "function" then return function() end end
  callbacks[#callbacks + 1] = fn
  return function()
    for i, f in ipairs(callbacks) do if f == fn then table.remove(callbacks, i); return end end
  end
end

-- ## AH state

function S.Ready()
  if open then return true end
  local ok, shown = pcall(function() return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown() end)
  return ok and shown == true
end

local function guard()
  if not S.Ready() then return false, "Auction House is closed" end
  return true
end

-- ## Snipe list (AHLEDGER_DB.sniper)

local function store()
  local db = A.DB and A.DB.ready and A.DB.Get()
  if not db then return nil end
  if type(db.sniper) ~= "table" then db.sniper = {} end
  return db.sniper
end

local function find(id)
  local list = store()
  if not list then return nil end
  for i, e in ipairs(list) do if e.itemID == id then return e, i end end
end

local function copyEntry(e) return { itemID = e.itemID, mode = e.mode, pct = e.pct, max = e.max } end

-- Merge opts into entry e. Returns nil or a reason.
local function apply(e, opts)
  opts = type(opts) == "table" and opts or {}
  if opts.pct ~= nil then
    if type(opts.pct) ~= "number" or opts.pct <= 0 or opts.pct > 1 then return "pct must be above 0 and at most 1" end
    e.pct = opts.pct
  end
  if opts.max ~= nil then
    if not isMoney(opts.max) then return "max must be a copper amount" end
    e.max = opts.max
  end
  if opts.mode ~= nil then
    if opts.mode ~= "pct" and opts.mode ~= "max" then return "mode must be pct or max" end
    e.mode = opts.mode
  end
  if e.mode == "max" and not e.max then return "max mode needs a max price" end
  if e.mode ~= "max" then e.mode = "pct" end
  e.pct = e.pct or S.DefaultPct()
end

function S.List()
  local out = {}
  for _, e in ipairs(store() or {}) do out[#out + 1] = copyEntry(e) end
  return out
end

function S.Add(itemID, opts)
  if not isID(itemID) then return false, "invalid item" end
  local list = store()
  if not list then return false, "database not ready" end
  if find(itemID) then return S.Set(itemID, opts) end
  local e = { itemID = itemID, mode = "pct" }
  local err = apply(e, opts)
  if err then return false, err end
  list[#list + 1] = e
  return true
end

function S.Set(itemID, opts)
  if not isID(itemID) then return false, "invalid item" end
  local e = find(itemID)
  if not e then return false, "not in the list" end
  local before = copyEntry(e)
  local err = apply(e, opts)
  if err then
    e.mode, e.pct, e.max = before.mode, before.pct, before.max
    return false, err
  end
  return true
end

function S.Remove(itemID)
  local _, i = find(itemID)
  if not i then return false, "not in the list" end
  table.remove(store(), i)
  return true
end

-- ## Market value and thresholds

function S.SetValueProvider(fn) provider = type(fn) == "function" and fn or nil end

local function defaultValue(itemID)
  local M = A.Market
  if M and type(M.FairPrice) == "function" then
    local ok, v = pcall(M.FairPrice, itemID)
    if ok and type(v) == "number" and v > 0 then return v end
    return nil
  end
  local H = A.History
  local fn = H and (H.HomePrice or H.Current)
  if type(fn) == "function" then
    local ok, v = pcall(fn, itemID)
    if ok and type(v) == "number" and v > 0 then return v end
  end
  return nil
end

local function valueOf(itemID, fn)
  local ok, v = pcall(fn or provider or defaultValue, itemID)
  if ok and type(v) == "number" and v > 0 then return v end
  return nil
end

local function thresholdFor(e, value)
  if e.mode == "max" and isMoney(e.max) then return e.max end
  if value then return math.floor(value * (e.pct or S.DefaultPct())) end
  return nil
end

-- Copper below which a listing counts as a hit; nil for an unknown item or one without a market value.
function S.Threshold(itemID)
  local e = find(itemID)
  if not e then return nil end
  if e.mode == "max" then return thresholdFor(e) end
  local v = valueOf(itemID)
  return v and thresholdFor(e, v) or nil
end

-- ## Seeds

-- Item ids pinned on the Market page (settings.watchlist holds item keys); empty when nothing is pinned.
function S.FromWatchlist()
  local w = settings().watchlist
  local out, seen = {}, {}
  if type(w) ~= "table" then return out end
  for _, key in ipairs(w) do
    local id
    if A.Market and A.Market.ParseKey then
      local ok, d = pcall(A.Market.ParseKey, key)
      id = ok and d and d.itemID
    else
      id = tonumber(tostring(key):match("^(%d+)$"))
    end
    if isID(id) and not seen[id] then seen[id] = true; out[#out + 1] = id end
  end
  return out
end

S.RESTOCK_MIN_RATE = 0.5
S.RESTOCK_MIN_SOLD = 3
S.RESTOCK_LIMIT = 50

-- Items you sell often (30 days: sale rate and units sold) with nothing in bags, bank, mail or on
-- the AH. Entries use the default percentage, best sellers first. opts: { minRate, minSold, limit }.
function S.RestockCandidates(opts)
  opts = type(opts) == "table" and opts or {}
  local db = A.DB and A.DB.ready and A.DB.Get()
  if not (db and A.Market and A.ItemStats and A.Inventory) then return {} end
  local t = time()
  local minRate, minSold = opts.minRate or S.RESTOCK_MIN_RATE, opts.minSold or S.RESTOCK_MIN_SOLD
  local ok, _, order = pcall(A.Market.OurItems, db, t)
  if not ok or type(order) ~= "table" then return {} end
  local startT = A.ItemStats.StartT("30d", t)
  local okAgg, agg = pcall(A.ItemStats.SoldLostByItem, db, startT)
  if not okAgg then return {} end
  local rows = {}
  for _, it in ipairs(order) do
    if isID(it.itemID) then
      local sold, lost = agg.sold(it.itemID, it.name), agg.lost(it.itemID, it.name)
      local posted = sold + lost
      local rate = posted > 0 and sold / posted or nil
      if rate and rate >= minRate and sold >= minSold
        and not A.Inventory.Owned(db, it.itemID, t, A.Util.Char()) then
        rows[#rows + 1] = { itemID = it.itemID, soldQty = sold, rate = rate }
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.soldQty ~= b.soldQty then return a.soldQty > b.soldQty end
    return a.itemID < b.itemID
  end)
  local out = {}
  for i = 1, math.min(opts.limit or S.RESTOCK_LIMIT, #rows) do
    local r = rows[i]
    out[i] = { itemID = r.itemID, mode = "pct", pct = S.DefaultPct(), soldQty = r.soldQty, rate = r.rate }
  end
  return out
end

-- ## Scan

local function sortHits(hits)
  table.sort(hits, function(a, b)
    if a.pctOfValue ~= b.pctOfValue then return a.pctOfValue < b.pctOfValue end
    if a.estProfit ~= b.estProfit then return a.estProfit > b.estProfit end
    return (a.auctionID or 0) < (b.auctionID or 0)
  end)
end

-- Accepts entries or bare item ids; anything else is dropped.
local function normalizeQueue(list)
  local queue, seen = {}, {}
  if type(list) ~= "table" then return queue end
  for _, v in ipairs(list) do
    local e
    if isID(v) then e = { itemID = v, mode = "pct" }
    elseif type(v) == "table" and isID(v.itemID) then e = { itemID = v.itemID, mode = v.mode, pct = v.pct, max = v.max } end
    if e and not seen[e.itemID] then
      if e.mode ~= "max" or not isMoney(e.max) then e.mode, e.max = "pct", nil end
      if type(e.pct) ~= "number" or e.pct <= 0 or e.pct > 1 then e.pct = nil end
      -- a list entry of the same item supplies its own settings when the caller passed a bare id
      if isID(v) then local own = find(v); if own then e = copyEntry(own) end end
      e.pct = e.pct or S.DefaultPct()
      seen[e.itemID] = true
      queue[#queue + 1] = e
    end
  end
  return queue
end

-- list: entries or item ids (default: the saved snipe list). opts.valueOf overrides the provider.
function S.Start(list, opts)
  local ok, why = guard()
  if not ok then return false, why end
  if list == nil then list = S.List() end
  local queue = normalizeQueue(list)
  if #queue == 0 then return false, "nothing to scan" end
  pending = nil
  scan = { queue = queue, idx = 0, hits = {}, scanned = 0, skipped = 0, failed = 0, done = false,
    valueOf = type(opts) == "table" and type(opts.valueOf) == "function" and opts.valueOf or nil }
  fire("progress")
  return true
end

local function finish(kind)
  if not scan then return end
  scan.done = true
  scan.awaiting = nil
  sortHits(scan.hits)
  fire(kind or "done")
end

function S.Stop()
  if not scan then return false, "no scan" end
  scan.done, scan.awaiting = true, nil
  fire("stopped")
  return true
end

function S.Status() return copyStatus() end

function S.Hits()
  local out = {}
  if scan then
    for i, h in ipairs(scan.hits) do
      local c = {}
      for k, v in pairs(h) do c[k] = v end
      out[i] = c
    end
  end
  return out
end

local function throttled()
  if hasApi("IsThrottledMessageSystemReady") then
    local ok, ready = callApi("IsThrottledMessageSystemReady")
    if ok and ready == false then return true end
  end
  return false
end

local function sorts()
  local E = type(Enum) == "table" and Enum.AuctionHouseSortOrder
  if E and E.Price then return { { sortOrder = E.Price, reverseSort = false } } end
  return {}
end

-- One click = at most one search. Returns true, "searching <id>" when a search went out; false,
-- reason otherwise ("done" when the queue is finished, "waiting" / "throttled" when to click later).
function S.Step()
  local ok, why = guard()
  if not ok then return false, why end
  local st = scan
  if not st or st.done then return false, st and "done" or "no scan started" end
  if st.awaiting then
    if now() - st.awaiting.t < S.SEARCH_TIMEOUT then return false, "waiting for results" end
    st.failed = st.failed + 1 -- unanswered: give the item up and move on
    st.awaiting = nil
    fire("progress")
  end
  if throttled() or st.throttled then
    st.throttled = true
    return false, "throttled"
  end
  while st.idx < #st.queue do
    st.idx = st.idx + 1
    local e = st.queue[st.idx]
    local value = valueOf(e.itemID, st.valueOf)
    local thr = value and thresholdFor(e, value)
    if not (value and thr and thr > 0) then
      st.skipped = st.skipped + 1
    else
      if not (hasApi("MakeItemKey") and hasApi("SendSearchQuery")) then
        st.idx = st.idx - 1
        return false, "search API unavailable"
      end
      local kok, key = callApi("MakeItemKey", e.itemID)
      if not (kok and key) then
        st.failed = st.failed + 1
      else
        local sok = callApi("SendSearchQuery", key, sorts(), false)
        if not sok then
          st.failed = st.failed + 1
        else
          st.awaiting = { itemID = e.itemID, value = value, threshold = thr, t = now() }
          fire("progress")
          return true, "searching " .. e.itemID
        end
      end
    end
  end
  finish("done")
  return false, "done"
end

local function addHit(st, h) st.hits[#st.hits + 1] = h end

local function makeHit(aw, unit, qty, auctionID, buyout, commodity, link)
  local cut = S.Cut()
  local profitUnit = math.floor(aw.value * (1 - cut)) - unit
  return { cut = cut, itemID = aw.itemID, link = link, unitPrice = unit, qty = qty, value = aw.value,
    threshold = aw.threshold, pctOfValue = unit / aw.value, estProfitUnit = profitUnit,
    estProfit = profitUnit * qty, auctionID = auctionID, buyout = buyout, commodity = commodity }
end

local function results(itemID, commodity, itemKey)
  local st = scan
  local aw = st and st.awaiting
  if not (aw and not st.done and aw.itemID == itemID) then return end
  local n, getter
  if commodity then
    local ok, num = callApi("GetNumCommoditySearchResults", itemID)
    n = ok and tonumber(num) or 0
    getter = function(i) local ok2, r = callApi("GetCommoditySearchResultInfo", itemID, i); return ok2 and r or nil end
  else
    local ok, num = callApi("GetNumItemSearchResults", itemKey)
    n = ok and tonumber(num) or 0
    getter = function(i) local ok2, r = callApi("GetItemSearchResultInfo", itemKey, i); return ok2 and r or nil end
  end
  for i = 1, math.min(n, S.MAX_ROWS) do
    local r = getter(i)
    if type(r) == "table" and not r.containsOwnerItem then
      local qty = tonumber(r.quantity) or 1
      if qty < 1 then qty = 1 end
      if commodity then
        local unit = tonumber(r.unitPrice)
        if unit and unit > 0 and unit <= aw.threshold and r.auctionID then
          addHit(st, makeHit(aw, unit, qty, r.auctionID, nil, true, r.itemLink))
        end
      else
        local buyout = tonumber(r.buyoutAmount)
        if buyout and buyout > 0 and r.auctionID then
          local unit = math.floor(buyout / qty)
          if unit <= aw.threshold then
            addHit(st, makeHit(aw, unit, qty, r.auctionID, buyout, false, r.itemLink))
          end
        end
      end
    end
  end
  st.awaiting = nil
  st.scanned = st.scanned + 1
  sortHits(st.hits)
  fire("hits")
end

-- ## Buying

local function removeHit(match)
  if not scan then return end
  for i = #scan.hits, 1, -1 do
    if match(scan.hits[i]) then table.remove(scan.hits, i) end
  end
end

-- Item auctions: one call, PlaceBid at the buyout. Commodities: starts the purchase and waits for the
-- price (COMMODITY_PRICE_UPDATED); the UI then asks for a second click that calls Confirm().
function S.Buy(hit, qty)
  local ok, why = guard()
  if not ok then return false, why end
  if type(hit) ~= "table" or not isID(hit.itemID) then return false, "invalid listing" end
  local thr = isMoney(hit.threshold) and hit.threshold or nil
  if not thr then return false, "listing has no threshold" end
  if not isMoney(hit.unitPrice) or hit.unitPrice > thr then return false, "price is above the threshold" end
  if hit.commodity then
    if pending then return false, "a purchase is already pending" end
    local maxQty = isMoney(hit.qty) and hit.qty or 1
    qty = (isMoney(qty) and qty) or maxQty
    if qty > maxQty then qty = maxQty end
    local sok = callApi("StartCommoditiesPurchase", hit.itemID, qty)
    if not sok then return false, "purchase API unavailable" end
    pending = { itemID = hit.itemID, qty = qty, threshold = thr, status = "waiting", hit = hit }
    fire("purchase")
    return true, "waiting for the price"
  end
  if not (hit.auctionID and isMoney(hit.buyout)) then return false, "listing has no buyout" end
  if math.floor(hit.buyout / (isMoney(hit.qty) and hit.qty or 1)) > thr then return false, "price is above the threshold" end
  local pok = callApi("PlaceBid", hit.auctionID, hit.buyout)
  if not pok then return false, "purchase API unavailable" end
  return true, "bid placed"
end

-- Second click of a commodity purchase: confirm at the quoted price if it is still within the threshold.
function S.Confirm()
  local ok, why = guard()
  if not ok then return false, why end
  local p = pending
  if not p then return false, "nothing to confirm" end
  if p.status ~= "confirm" then return false, p.status == "refused" and "price too high" or "price not received yet" end
  if p.unitPrice > p.threshold or p.totalPrice / p.qty > p.threshold then
    p.status = "refused"
    return false, "price too high"
  end
  local cok = callApi("ConfirmCommoditiesPurchase", p.itemID, p.qty)
  if not cok then return false, "purchase API unavailable" end
  p.status = "sent"
  fire("purchase")
  return true, "purchase sent"
end

function S.CancelPurchase()
  local p = pending
  if not p then return false, "nothing pending" end
  pending = nil
  callApi("CancelCommoditiesPurchase")
  fire("purchase")
  return true
end

-- { itemID, qty, unitPrice, totalPrice, threshold, status = "waiting"|"confirm"|"refused"|"sent" } or nil
function S.Pending()
  local p = pending
  if not p then return nil end
  return { itemID = p.itemID, qty = p.qty, unitPrice = p.unitPrice, totalPrice = p.totalPrice,
    threshold = p.threshold, status = p.status }
end

-- ## Events

local function reset()
  scan, pending = nil, nil
end

A.Events.Register("AUCTION_HOUSE_SHOW", function() open = true; fire("open") end)

A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  open = false
  local had = scan ~= nil or pending ~= nil
  reset()
  if had then fire("closed") end
end)

A.Events.Register("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
  if scan and scan.awaiting then results(itemID, true) end
end)

A.Events.Register("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
  local id = type(itemKey) == "table" and itemKey.itemID or itemKey
  if scan and scan.awaiting and type(id) == "number" then results(id, false, itemKey) end
end)

A.Events.Register("AUCTION_HOUSE_BROWSE_FAILURE", function()
  local st = scan
  if st and st.awaiting then
    st.awaiting = nil
    st.failed = st.failed + 1
    fire("progress")
  end
end)

A.Events.Register("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
  if scan then scan.throttled = false; fire("throttle") end
end)

A.Events.Register("COMMODITY_PRICE_UPDATED", function(_, unitPrice, totalPrice)
  local p = pending
  if not (p and p.status == "waiting") then return end
  p.unitPrice, p.totalPrice = tonumber(unitPrice), tonumber(totalPrice)
  if not (p.unitPrice and p.totalPrice) then pending = nil; callApi("CancelCommoditiesPurchase"); fire("purchase"); return end
  if p.unitPrice > p.threshold or p.totalPrice / p.qty > p.threshold then
    p.status = "refused" -- the price rose above the threshold since the scan: no confirm possible
    callApi("CancelCommoditiesPurchase")
  else
    p.status = "confirm"
  end
  fire("purchase")
end)

A.Events.Register("COMMODITY_PRICE_UNAVAILABLE", function()
  if pending then pending = nil; fire("purchase") end
end)

A.Events.Register("COMMODITY_PURCHASE_SUCCEEDED", function()
  local p = pending
  if not (p and p.status == "sent") then return end
  pending = nil
  removeHit(function(h) return h.itemID == p.itemID and h.commodity end) -- listings changed: rescan to refresh
  fire("bought")
end)

A.Events.Register("COMMODITY_PURCHASE_FAILED", function()
  if pending then pending = nil; fire("purchase") end
end)

A.Events.Register("BID_PLACED", function(_, auctionID)
  removeHit(function(h) return h.auctionID == auctionID and not h.commodity end)
  fire("bought")
end)

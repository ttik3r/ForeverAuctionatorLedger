-- Sniper engine: find current AH listings below market value. UI-free; a page calls this API.
-- The client wants a hardware event (click) per search and per purchase, so nothing here runs on a
-- timer: the UI calls Step() from a click, key press or wheel tick, each call issues at most one search,
-- results arrive through AH events. The client allows one purchase per hardware event, so a buy is always
-- two presses and never chained: Buy() starts it (a commodity quote, or a fresh search of the item that
-- re-checks the listing), the AH answers, then Confirm() sends PlaceBid / ConfirmCommoditiesPurchase.
-- The ledger's purchase record comes from the buyer mail (Recorder/Purchase), nothing is recorded here;
-- a purchase started here stashes the hit's context (SnipeTag) with Recorder/Purchase, which puts it on
-- the purchase record as `snipe` (Ledger/Outcomes learns from it). A purchase that ends without buying
-- drops its stash.
--
-- API (every action returns ok, reason; false, reason when the AH is closed or the call is invalid)
--   Ready()                              AH open?
--   List() / Add(id, opts) / Remove(id) / Set(id, opts) / Threshold(id)
--       list entry { itemID, mode = "pct"|"max", pct = 0.7, max = copper }; default pct = settings.sniperDefaultPct
--   FromWatchlist()                      itemIDs pinned on the Market page
--   SetValueProvider(fn|nil)             fn(itemID, ah) -> copper|nil; default Market.FairPrice at the resale AH, else Auctionator
--   Start(list, opts) / Step() / Stop()  scan: Step = one search per click; list nil = the snipe list, then the top
--                                        recommendations not on it (SniperPicks.ScanIDs); opts.valueOf overrides the
--                                        value provider
--   HitsVersion()                        bumped whenever the scan's hits change (caches key on it)
--   Status() / Hits()                    progress and hits (sorted by pctOfValue ascending); Status().watched and
--                                        .recommended split the queue into snipe-list items and recommendations
--   Searched()                           { [itemID] = true } of the items a scan sent a live search for today at the
--                                        AH in use (a bought hit's item stays in it; closing the AH keeps them);
--                                        Plan funds no Recommended deal of them
--   Buy(hit, qty) / Confirm(approved) / CancelPurchase(skip) / Pending()   buying (start, then confirm); a hit with
--                                        untagged = true (Mass buy, Ledger/MassBuy.lua) stashes no snipe tag
--   LastSent()                           { kind, itemID, auctionID, qty, unitPrice, totalPrice } of the last purchase
--                                        Confirm sent (whichever press sent it), or nil; a new table per purchase
--   BuyWarning(itemID, qty, ah)          days of the item's sales that qty units are, when over DealMath.BUY_DAYS_WARN, else
--                                        nil (also when its sales are unknown); the confirm panels show it as a warning:
--                                        Pending().days and AskInfo().days. Never changes the quantity or blocks a buy
--   Buy guards (FAL-293, settings sniperAfford / sniperReserve / sniperSpendCap / sniperBagCheck / sniperAsk /
--                        sniperAskAbove): CanAfford, WithinCap, FitsBags and AskReason are the pure decisions, CheckBuy
--                        applies the first three to the live gold and bags. A blocked Buy returns false, why, kind
--                        (kind "afford", "wallet", "cap" or "bags"). Confirm returns false, "ask", info when the player must
--                        press Buy first (AskInfo(); the page shows the popup) and sends nothing; the popup's
--                        accept calls Confirm(info) for exactly the quote the player saw. A quote above the threshold
--                        is offered at the new price the same way (Pending().offer), never bought without that press.
--   SnipeTag(hit)                        the context a Sniper purchase stashes: { score, level, why =
--                                        { [check] = points } (non-zero ones), resell (unit value the
--                                        profit is estimated at), profit (per unit after the cut), cut, ah,
--                                        unit (item purchases: the unit price paid, set at the confirm;
--                                        Recorder/Purchase matches the mail on it) }
--   ScanPress()                          Start (when no scan runs) + Step: the Scan key and button
--   BuyList(opts) / Queue() / Skip(hit)  budget-ranked listings (SellChance.BuyList); the top one is next;
--                                        low-trust hits stay off unless settings.sniperShowRisky (Trust.Filter);
--                                        no more units of an item than its target leaves (Targets.SniperKeep: its
--                                        Targets row, else the stock cap; units held from SniperPicks.Held)
--   BuyPress() / WheelPress(delta)       "Buy next": start on the first press, confirm on the next;
--                                        wheel up = BuyPress, but its confirm needs WHEEL_PAUSE s with no wheel
--                                        tick (WheelProgress() = 0..1 of that pause); wheel down buys nothing
--   SetAgeProvider(fn|nil)               fn(itemID) -> days since Auctionator saw the price; default History.AuctionAge
--   OnUpdate(fn)                         fn(kind, status); returns a function that removes it. kind: "start" (a
--                                        scan began, hits reset), "progress" (a scan step), "throttle", "hits",
--                                        "stopped", "open", "closed", "purchase", "bought", "rejected",
--                                        "sentTimeout", "lateFailed"
-- Hit: { itemID, link, unitPrice, qty, value, threshold, pctOfValue, ah (the resale AH: the AH open when the scan
--        started, else faction; value, cut, trust and sell chance are all read at it), cut (that AH's cut fraction),
--        estProfitUnit, estProfit (after that cut), auctionID, buyout, commodity,
--        trust (Trust.Assess result: score, level, checks), trustLevel, trustScore }
local A = AHLedger
local L = A.L
local S = {}
A.Sniper = S

-- The AH a bought item is resold at: the one open now, else the home faction AH. A scan picks it once and reads
-- the value, cut, trust and sell chance of every hit at it.
function S.ResaleAH() return A.Util.AH() or "faction" end
function S.Cut(ah) return (A.Util.Cut(ah or S.ResaleAH())) end -- AH cut for the profit estimate at that AH
S.DEFAULT_PCT = 0.7
S.MAX_ROWS = 200       -- listings read per search
S.SEARCH_TIMEOUT = 8   -- seconds before an unanswered search is given up (checked on the next click)
S.CONFIRM_TIMEOUT = 20 -- seconds a re-checked single auction stays armed for Confirm
S.SENT_TIMEOUT = 30    -- seconds a sent commodity purchase waits for COMMODITY_PURCHASE_SUCCEEDED/FAILED
S.WHEEL_PAUSE = 0.6    -- seconds with no wheel tick (and since the quote) before a wheel tick may confirm
S.MAX_AGE_DAYS = 3     -- an item whose Auctionator price is older than this is not searched

local callbacks = {}
local provider
local scan                    -- running scan or nil
local pending                 -- purchase waiting for a quote / re-check or for its confirm
local ageProvider
local lastReject              -- why the last item purchase was dropped: { itemID, reason }
local sentBid                 -- item purchase sent (PlaceBid) and not yet bought: { itemID, snipe, t }
local lateSent                -- sent commodity purchase no longer pending (timed out, AH closed, module off)
local lastSentAt              -- now() of the last bid or commodity purchase sent, kept through its answer
local lastSent                -- the last purchase sent (LastSent), set before the "purchase" it fires
local lastWheel               -- GetTime of the last wheel tick over the results
local hitsVersion = 0

local function now() return (GetTime or time)() end
local AS = A.AHSearch
local callApi, hasApi, throttled, sorts = AS.Call, AS.Has, AS.Throttled, AS.Sorts
-- The English status codes the scan and buy calls answer with, in the player's language (ReasonText).
local REASON_TEXT = { missing = L["missing"], ["no scan"] = L["no scan"], ["no scan started"] = L["no scan started"],
  ["waiting for results"] = L["waiting for results"], throttled = L["throttled"], done = L["done"],
  ["nothing to scan"] = L["nothing to scan"], scroll = L["scroll"] }
-- A reason as shown: a status code translated, "searching <id>" rebuilt, any other text as it is.
function S.ReasonText(why)
  local id = type(why) == "string" and why:match("^searching (.+)$")
  if id then return L["searching %s"]:format(id) end
  return REASON_TEXT[why] or tostring(why)
end

local function isID(v) return type(v) == "number" and v > 0 and v == math.floor(v) and v < 1e9 end
local function isMoney(v) return type(v) == "number" and v >= 1 and v == math.floor(v) and v < 1e12 end

local function settings()
  local db = A.DB and A.DB.ready and A.DB.Get()
  return db and db.settings or {}
end

function S.MaxAgeDays()
  local d = settings().sniperMaxAgeDays
  if type(d) == "number" and d >= 0 and d <= 365 then return d end -- 0 = never skip
  return S.MAX_AGE_DAYS
end

function S.SetAgeProvider(fn) ageProvider = type(fn) == "function" and fn or nil end

-- Days since Auctionator last saw the item's price (an item id, or one price key: History.AuctionAge); nil when
-- unknown (never a reason to skip).
local function ageOf(itemOrKey)
  local fn = ageProvider or (A.History and A.History.AuctionAge)
  if type(fn) ~= "function" then return nil end
  local ok, v = pcall(fn, itemOrKey)
  if ok and type(v) == "number" and v >= 0 then return v end
  return nil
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
    skipped = st and st.skipped or 0, stale = st and st.stale or 0, failed = st and st.failed or 0, hits = st and #st.hits or 0,
    awaiting = st ~= nil and st.awaiting ~= nil, throttled = st ~= nil and st.throttled or false,
    current = st and st.awaiting and st.awaiting.itemID or nil, open = S.Ready(),
    watched = st and st.watched or 0, recommended = st and st.queue and (#st.queue - (st.watched or 0)) or 0 }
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

-- The Auction House is open and the Sniper module (A.Modules, "sniper") is on: whether the addon may search it. Callers
-- that offer an AH search (the Disenchant and Vendor deal rows) fall back to the shopping list when this is false.
function S.Ready()
  if not A.Modules.On("sniper") then return false end
  return AS.Open()
end

local function guard()
  if not A.Modules.On("sniper") then return false, L["Sniper is off"] end
  if not S.Ready() then return false, L["AH is closed"] end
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
    if type(opts.pct) ~= "number" or opts.pct <= 0 or opts.pct > 1 then return L["pct must be above 0 and at most 1"] end
    e.pct = opts.pct
  end
  if opts.max ~= nil then
    if not isMoney(opts.max) then return L["max must be a copper amount"] end
    e.max = opts.max
  end
  if opts.mode ~= nil then
    if opts.mode ~= "pct" and opts.mode ~= "max" then return L["mode must be pct or max"] end
    e.mode = opts.mode
  end
  if e.mode == "max" and not e.max then return L["max mode needs a max price"] end
  if e.mode ~= "max" then e.mode = "pct" end
  e.pct = e.pct or S.DefaultPct()
end

function S.List()
  local out = {}
  for _, e in ipairs(store() or {}) do
    if not A.IgnoredItems.IsID(e.itemID) then out[#out + 1] = copyEntry(e) end -- an ignored item (Ledger/IgnoredItems.lua) stays stored, unlisted
  end
  return out
end

function S.Add(itemID, opts)
  if not isID(itemID) then return false, L["invalid item"] end
  local list = store()
  if not list then return false, L["database not ready"] end
  if A.IgnoredItems.IsID(itemID) then return false, L["item is ignored; use /fal unignore <item> before adding it"], "ignored" end
  if find(itemID) then return S.Set(itemID, opts) end
  local e = { itemID = itemID, mode = "pct" }
  local err = apply(e, opts)
  if err then return false, err end
  list[#list + 1] = e
  return true
end

function S.Set(itemID, opts)
  if not isID(itemID) then return false, L["invalid item"] end
  local e = find(itemID)
  if not e then return false, L["not on My list"] end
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
  if not i then return false, L["not on My list"] end
  table.remove(store(), i)
  return true
end

-- ## Market value and thresholds

function S.SetValueProvider(fn) provider = type(fn) == "function" and fn or nil end

-- The value at the resale AH ah (Market.FairPrice: our Blackwater candles at Blackwater, the home market else).
local function defaultValue(itemID, ah)
  local M = A.Market
  if M and type(M.FairPrice) == "function" then
    local ok, v = pcall(M.FairPrice, itemID, nil, ah)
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

local function valueOf(itemID, fn, ah)
  local ok, v = pcall(fn or provider or defaultValue, itemID, ah)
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

-- Item ids pinned on the Market page (the union of the watch groups' item keys); empty when nothing is pinned.
function S.FromWatchlist()
  local out, seen = {}, {}
  for _, key in ipairs(A.Market.WatchItems(settings())) do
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

-- ## Scan

-- Hits rank by price against value, then profit, then auction id. addHit keeps the list in that order as hits come in,
-- so a result event costs a bisection, not a sort of every hit so far.
local function hitBefore(a, b)
  if a.pctOfValue ~= b.pctOfValue then return a.pctOfValue < b.pctOfValue end
  if a.estProfit ~= b.estProfit then return a.estProfit > b.estProfit end
  return (a.auctionID or 0) < (b.auctionID or 0)
end

-- Accepts entries or bare item ids; anything else is dropped.
local function normalizeQueue(list)
  local queue, seen = {}, {}
  if type(list) ~= "table" then return queue end
  for _, v in ipairs(list) do
    local e
    if isID(v) then e = { itemID = v, mode = "pct" }
    elseif type(v) == "table" and isID(v.itemID) then e = { itemID = v.itemID, mode = v.mode, pct = v.pct, max = v.max } end
    if e and not seen[e.itemID] and not A.IgnoredItems.IsID(e.itemID) then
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

function S.HitsVersion() return hitsVersion end

-- The tag of a purchase that ends here unbought is dropped (Recorder/Purchase); a sent one may still buy.
local function unstash(p) if p and p.snipe and A.Purchase then A.Purchase.DropSnipe(p.itemID, p.snipe) end end

-- list: entries or item ids (default: the saved snipe list, then the top recommendations that are not on it).
-- opts: { valueOf }.
function S.Start(list, opts)
  local ok, why = guard()
  if not ok then return false, why end
  local watched
  if list == nil then
    list = S.List()
    watched = #list
    if A.SniperPicks then
      local skip = {}
      for _, e in ipairs(list) do skip[e.itemID] = true end
      for _, id in ipairs(A.SniperPicks.ScanIDs(skip)) do list[#list + 1] = id end
    end
  end
  local queue = normalizeQueue(list)
  if #queue == 0 then return false, "nothing to scan" end
  opts = type(opts) == "table" and opts or {}
  if pending and pending.status ~= "sent" then unstash(pending) end
  pending = nil
  scan = { queue = queue, idx = 0, hits = {}, scanned = 0, skipped = 0, stale = 0, failed = 0, done = false,
    valueOf = type(opts.valueOf) == "function" and opts.valueOf or nil, watched = watched or #queue, ah = S.ResaleAH() }
  hitsVersion = hitsVersion + 1
  fire("start") -- not "progress": the Plan tab's buy rows and the Scan 0/N button must reset on a new scan
  return true
end

local function finish(kind)
  if not scan then return end
  scan.done = true
  scan.awaiting = nil
  fire(kind or "done")
end

function S.Stop()
  if not scan then return false, "no scan" end
  scan.done, scan.awaiting = true, nil
  fire("stopped")
  return true
end

function S.Status() return copyStatus() end

-- Items a scan searched live today, per AH (searchedBy[ah][itemID]): outside the scan, so closing the AH keeps them.
local searchedDay, searchedBy = nil, {}
local function markSearched(ah, itemID)
  local day = A.Util.DayStart(time())
  if searchedDay ~= day then searchedDay, searchedBy = day, {} end
  local t = searchedBy[ah]
  if not t then t = {}; searchedBy[ah] = t end
  t[itemID] = true
end

function S.Searched()
  local out = {}
  if searchedDay ~= A.Util.DayStart(time()) then return out end
  for id in pairs(searchedBy[S.ResaleAH()] or {}) do out[id] = true end
  return out
end

function S.Hits()
  local out = {}
  if scan then
    for _, h in ipairs(scan.hits) do
      if not A.IgnoredItems.IsID(h.itemID) then
        local c = {}
        for k, v in pairs(h) do c[k] = v end
        out[#out + 1] = c
      end
    end
  end
  return out
end

-- One click = at most one search. Returns true, "searching <id>" when a search went out; false,
-- reason otherwise ("done" when the queue is finished, "waiting" / "throttled" when to click later).
function S.Step()
  local ok, why = guard()
  if not ok then return false, why end
  local st = scan
  if not st or st.done then return false, st and "done" or "no scan started" end
  -- an Undercut scan search waits for its answer: the two read the same search events by item id
  if A.UndercutScan and A.UndercutScan.Busy() then return false, "waiting for results" end
  if A.MassBuy and A.MassBuy.Busy() then return false, "waiting for results" end -- Mass buy reads the same events too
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
    local value = not A.IgnoredItems.IsID(e.itemID) and valueOf(e.itemID, st.valueOf, st.ah)
    local thr = value and thresholdFor(e, value)
    local maxAge = S.MaxAgeDays()
    local age = thr and e.mode ~= "max" and maxAge > 0 and ageOf(e.itemID) or nil
    if not (thr and thr > 0) then
      st.skipped = st.skipped + 1
    elseif age and age > maxAge then
      st.stale = st.stale + 1 -- the market value rests on an old Auctionator price: no search, no hit
    else
      if not (hasApi("MakeItemKey") and hasApi("SendSearchQuery")) then
        st.idx = st.idx - 1
        return false, L["search API unavailable"]
      end
      local kok, key = callApi("MakeItemKey", e.itemID)
      if not (kok and key) then
        st.failed = st.failed + 1
      else
        local sok = callApi("SendSearchQuery", key, sorts(), false)
        if not sok then
          st.failed = st.failed + 1
        else
          e.searched = true
          markSearched(st.ah, e.itemID)
          st.awaiting = { itemID = e.itemID, entry = e, value = value, threshold = thr, t = now() }
          fire("progress")
          return true, "searching " .. e.itemID
        end
      end
    end
  end
  finish("done")
  return false, "done"
end

local function addHit(st, h)
  local hits = st.hits
  local lo, hi = 1, #hits + 1 -- first place whose hit ranks after h: equal hits keep their arrival order
  while lo < hi do
    local mid = math.floor((lo + hi) / 2)
    if hitBefore(h, hits[mid]) then hi = mid else lo = mid + 1 end
  end
  table.insert(hits, lo, h)
  hitsVersion = hitsVersion + 1
end

local function makeHit(aw, unit, qty, auctionID, buyout, commodity, link, trustCtx, ah)
  local cut = S.Cut(ah)
  local profitUnit = A.Market.AfterCut(aw.value, nil, cut) - unit
  local trust
  if A.Trust and trustCtx then
    local ok, v = pcall(A.Trust.Assess, trustCtx, unit, cut)
    trust = ok and v or nil
  end
  return { ah = ah, cut = cut, itemID = aw.itemID, vk = aw.vk, link = link, unitPrice = unit, qty = qty, value = aw.value,
    threshold = aw.threshold, pctOfValue = unit / aw.value, estProfitUnit = profitUnit,
    estProfit = profitUnit * qty, auctionID = auctionID, buyout = buyout, commodity = commodity,
    trust = trust, trustLevel = trust and trust.level, trustScore = trust and trust.score,
    seenAt = time() } -- when the scan read it, for the age the detail pane shows
end

-- A gear listing's own version (FAL-350, FAL-539): random-suffix gear has a price key per suffix (History.DBKeyForItem),
-- each version an item of its own. A listing whose link has a key of its own is judged against that key's value and
-- threshold, and its trust against that key's history, never the item id's (that holds the cheapest listing of any
-- suffix); a listing without a key of its own against the item's (aw). nil: no hit, as that key has no value or its price
-- is older than the Sniper's age limit (MaxAgeDays, as for the item's). Only with the default value (no provider). Kept
-- per key on aw for the rest of its results.
local function versionOf(st, aw, link, search)
  if st.valueOf or provider or type(link) ~= "string" then return aw end
  local key = A.History and A.History.DBKeyForItem(link)
  if not key or key == tostring(aw.itemID) then return aw end
  aw.versions = aw.versions or {}
  local v = aw.versions[key]
  if v == nil then
    v = false
    local maxAge = aw.entry.mode ~= "max" and S.MaxAgeDays() or 0
    local age = maxAge > 0 and ageOf(key) or nil
    if age and age > maxAge then
      v = "stale"
    else
      local ok, val = pcall(A.Market.ValueOf, key, nil, nil, st.ah)
      local value = ok and type(val) == "table" and val.value
      local thr = type(value) == "number" and value > 0 and thresholdFor(aw.entry, value)
      if thr and thr > 0 then
        v = { itemID = aw.itemID, vk = A.Versions.Key(key), value = value, threshold = thr } -- an item level's "g:" key: no version
        if A.Trust then
          local okT, ctx = pcall(A.Trust.Context, aw.itemID, time(), search, st.ah, key)
          v.trustCtx = okT and ctx or nil
        end
      end
    end
    aw.versions[key] = v
  end
  if v == "stale" then return nil end
  return v or nil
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
  -- every listing (own ones too) is market depth for the trust score: units on offer, price per unit
  local list, listed, depth = {}, 0, {}
  for i = 1, math.min(n, S.MAX_ROWS) do
    local r = getter(i)
    if type(r) == "table" then
      list[#list + 1] = r
      local q = tonumber(r.quantity) or 1
      if q < 1 then q = 1 end
      listed = listed + q
      local u = commodity and tonumber(r.unitPrice) or (tonumber(r.buyoutAmount) and math.floor(r.buyoutAmount / q))
      if u and u > 0 then depth[#depth + 1] = { unit = u, qty = q } end
    end
  end
  local trustCtx
  local search = { listed = listed, listings = depth }
  if A.Trust and #list > 0 then
    local ok, ctx = pcall(A.Trust.Context, itemID, time(), search, st.ah)
    trustCtx = ok and ctx or nil
  end
  for _, r in ipairs(list) do
    if not r.containsOwnerItem then
      local qty = tonumber(r.quantity) or 1
      if qty < 1 then qty = 1 end
      if commodity then
        local unit = tonumber(r.unitPrice)
        if unit and unit > 0 and unit <= aw.threshold and r.auctionID then
          addHit(st, makeHit(aw, unit, qty, r.auctionID, nil, true, r.itemLink, trustCtx, st.ah))
        end
      else
        local buyout = tonumber(r.buyoutAmount)
        if buyout and buyout > 0 and r.auctionID then
          local unit = math.floor(buyout / qty)
          local w = versionOf(st, aw, r.itemLink, search)
          if w and unit <= w.threshold then
            addHit(st, makeHit(w, unit, qty, r.auctionID, buyout, false, r.itemLink, w.trustCtx or trustCtx, st.ah))
          end
        end
      end
    end
  end
  st.awaiting = nil
  st.scanned = st.scanned + 1
  fire("hits")
end

-- ## Buy guards (FAL-293)
-- Four settings keep a buy within what the player allows. The decisions are pure (tested directly); CheckBuy reads the
-- live gold and bags. Nothing here buys: a guard only blocks a buy or makes Confirm wait for the player's own OK.

S.ASK_MODES = { "always", "above", "rise" } -- ask before paying: every time, above an amount, or only when the price went up
S.DEFAULT_ASK = "rise"
S.DEFAULT_ASK_ABOVE = 1000000 -- 100g

local function amount(v) return type(v) == "number" and v >= 1 and v < 1e12 and v or nil end
function S.AffordOn() return settings().sniperAfford ~= false end
function S.Reserve() return amount(settings().sniperReserve) or 0 end   -- copper kept back; 0 = none
function S.SpendCap() return amount(settings().sniperSpendCap) end       -- copper at most per purchase; nil = no cap
function S.BagCheckOn() return settings().sniperBagCheck ~= false end
function S.AskMode()
  local m = settings().sniperAsk
  for _, v in ipairs(S.ASK_MODES) do if m == v then return m end end
  return S.DEFAULT_ASK
end
function S.AskAbove() return amount(settings().sniperAskAbove) or S.DEFAULT_ASK_ABOVE end

-- Can `money` pay `total` and still keep `reserve` back? Unknown gold can't be spent.
function S.CanAfford(total, money, reserve)
  if type(money) ~= "number" then return false, L["can't read your available gold"] end
  reserve = reserve or 0
  if total <= money - reserve then return true end
  local u = A.Util
  if reserve > 0 then
    return false, L["costs %s, you have %s and a reserve of %s"]:format(u.CoinsShort(total), u.CoinsShort(money), u.CoinsShort(reserve))
  end
  return false, L["costs %s, you have %s"]:format(u.CoinsShort(total), u.CoinsShort(money))
end

-- At most `cap` copper for one purchase; no cap (nil or 0) always fits.
function S.WithinCap(total, cap)
  if type(cap) ~= "number" or cap < 1 or total <= cap then return true end
  return false, L["costs %s, over your %s per-purchase cap"]:format(A.Util.CoinsShort(total), A.Util.CoinsShort(cap))
end

-- Stacks the units need: what the partial stacks already in the bags (`room` units) cannot take, in stacks of
-- `maxStack` (a single auction is one stack: pass its quantity).
function S.StacksNeeded(qty, maxStack, room)
  local rest = qty - (room or 0)
  if rest <= 0 then return 0 end
  return math.ceil(rest / math.max(1, maxStack or qty))
end

-- Do `qty` units fit `free` empty slots (plus `room` units of partial stacks)? Unknown bags (nil free) never block.
function S.FitsBags(qty, maxStack, free, room)
  if type(free) ~= "number" then return true end
  local need = S.StacksNeeded(qty, maxStack, room)
  if need <= free then return true end
  local reason = need == 1 and L["needs %d free bag slot, you have %d"] or L["needs %d free bag slots, you have %d"]
  return false, reason:format(need, free)
end

-- Why the player must press OK before this purchase is paid, or nil: "always", "above" (the total is over `above`) or
-- "rise" (the total is over what the scan listed it at, `expected`).
function S.AskReason(mode, above, total, expected)
  if mode == "always" then return "always" end
  if mode == "above" then
    if total > (above or 0) then return "above" end
    return nil
  end
  if mode == "rise" and type(expected) == "number" and total > expected then return "rise" end
  return nil
end

local function money()
  if type(GetMoney) ~= "function" then return nil end
  local ok, m = pcall(GetMoney)
  return ok and A.Util.Readable(m) and type(m) == "number" and m >= 0 and m or nil
end

-- Free slots of the general bags and the room partial stacks of the item have; nil when the client does not say.
local function bagSpace(itemID, qty, maxStack)
  local C = C_Container
  local R = A.InventoryRecorder
  if not (R and type(C) == "table" and type(C.GetContainerNumFreeSlots) == "function") then return nil end
  local ids = R.BagIDs()
  local free = R.FreeSlots(ids, C.GetContainerNumFreeSlots)
  local room = 0
  if itemID and free and free < math.ceil(qty / maxStack) and maxStack > 1
      and type(C.GetContainerNumSlots) == "function" and type(C.GetContainerItemInfo) == "function" then
    for _, bag in ipairs(ids) do
      local okn, n = pcall(C.GetContainerNumSlots, bag)
      for slot = 1, okn and A.Util.Readable(n) and type(n) == "number" and n or 0 do
        local ok, it = pcall(C.GetContainerItemInfo, bag, slot)
        if ok and type(it) == "table" and A.Util.Readable(it.itemID) and it.itemID == itemID
            and A.Util.Readable(it.stackCount) and type(it.stackCount) == "number" and it.stackCount < maxStack then
          room = room + maxStack - it.stackCount
          if room + free * maxStack >= qty then return free, room end
        end
      end
    end
  end
  return free, room
end

local function maxStackOf(itemID)
  if type(C_Item) == "table" and type(C_Item.GetItemMaxStackSizeByID) == "function" then
    local ok, n = pcall(C_Item.GetItemMaxStackSizeByID, itemID)
    if ok and A.Util.Readable(n) and type(n) == "number" and n >= 1 then return n end
  end
  local info = C_Item and C_Item.GetItemInfo or GetItemInfo
  if type(info) == "function" then
    local ok, _, _, _, _, _, _, _, stack = pcall(info, itemID)
    if ok and A.Util.Readable(stack) and type(stack) == "number" and stack >= 1 then return stack end
  end
  return nil
end

-- The guards for a purchase of `qty` units costing `total` copper (an estimate until the AH quotes it): ok, or false,
-- why, kind ("afford", "wallet", "cap", "bags"). A commodity stacks by the item's max stack size; if unknown, assume
-- one unit per slot. A single auction takes one slot.
function S.CheckBuy(itemID, qty, total, commodity)
  local reserve = S.Reserve()
  if reserve > 0 or S.AffordOn() then
    local gold = money()
    local ok, why = S.CanAfford(total, gold, reserve)
    if gold == nil then
      A.Print(L["Not bought: %s"]:format(why))
      return false, why, "wallet"
    end
    if not ok then return false, why, "afford" end
  end
  local ok, why = S.WithinCap(total, S.SpendCap())
  if not ok then return false, why, "cap" end
  if S.BagCheckOn() then
    local stack = commodity and (maxStackOf(itemID) or 1) or qty
    local free, room = bagSpace(commodity and itemID or nil, qty, stack)
    ok, why = S.FitsBags(qty, stack, free, room)
    if not ok then return false, why, "bags" end
  end
  return true
end

-- ## Buying

function S.SnipeTag(hit)
  local t = hit.trust
  local why
  for _, c in ipairs(t and t.checks or {}) do
    if c.points ~= 0 then why = why or {}; why[c.check] = c.points end
  end
  return { score = t and t.score, level = t and t.level or "unknown", why = why, resell = hit.value,
    profit = hit.estProfitUnit, cut = hit.cut, ah = hit.ah or A.Util.AH() }
end

-- The pending purchase's tag with Recorder/Purchase (again at the confirm: the time is the latest press), and the hit's
-- link: the purchase's market price is that version's (random-suffix gear).
local function stash(p)
  if p and p.snipe and A.Purchase then A.Purchase.StashSnipe(p.itemID, p.snipe, p.hit and p.hit.link) end
end

local function removeHit(match)
  if not scan then return end
  for i = #scan.hits, 1, -1 do
    if match(scan.hits[i]) then table.remove(scan.hits, i); hitsVersion = hitsVersion + 1 end
  end
end

-- Start of a purchase. Commodity: StartCommoditiesPurchase, then the quote arrives through
-- COMMODITY_PRICE_UPDATED. Single auction: a fresh search of the item; when its results arrive the
-- auction is re-validated (still listed, still at or below the threshold). Either way the purchase is
-- armed (status "confirm") and Confirm() on a later press sends it. The buy guards run first: a buy the gold, the
-- per-purchase cap or the bags do not allow returns false, why, kind and starts nothing.
function S.Buy(hit, qty)
  local ok, why = guard()
  if not ok then return false, why end
  if type(hit) ~= "table" or not isID(hit.itemID) then return false, L["invalid listing"] end
  local thr = isMoney(hit.threshold) and hit.threshold or nil
  if not thr then return false, L["listing has no Buy at price"] end
  if not isMoney(hit.unitPrice) or hit.unitPrice > thr then return false, L["price is above the Buy at price"] end
  if hit.commodity then
    if pending then return false, L["a purchase is already pending"] end
    local maxQty = isMoney(hit.qty) and hit.qty or 1
    qty = (isMoney(qty) and qty) or maxQty
    if qty > maxQty then qty = maxQty end
    local gok, gwhy, gkind = S.CheckBuy(hit.itemID, qty, hit.unitPrice * qty, true)
    if not gok then return false, gwhy, gkind end
    local sok = callApi("StartCommoditiesPurchase", hit.itemID, qty)
    if not sok then return false, L["purchase API unavailable"] end
    pending = { kind = "commodity", itemID = hit.itemID, qty = qty, threshold = thr, status = "waiting", hit = hit, t = now(),
      snipe = not hit.untagged and S.SnipeTag(hit) or nil }
    stash(pending)
    fire("purchase")
    return true, L["waiting for the price"]
  end
  if not (hit.auctionID and isMoney(hit.buyout)) then return false, L["listing has no buyout"] end
  if math.floor(hit.buyout / (isMoney(hit.qty) and hit.qty or 1)) > thr then return false, L["price is above the Buy at price"] end
  if pending and pending.kind ~= "item" then return false, L["a purchase is already pending"] end
  local gok, gwhy, gkind = S.CheckBuy(hit.itemID, isMoney(hit.qty) and hit.qty or 1, hit.buyout, false)
  if not gok then return false, gwhy, gkind end
  if pending then unstash(pending); pending = nil end
  if not (hasApi("MakeItemKey") and hasApi("SendSearchQuery")) then return false, L["search API unavailable"] end
  if throttled() then return false, "throttled" end
  local kok, key = callApi("MakeItemKey", hit.itemID)
  if not (kok and key) then return false, L["search API unavailable"] end
  if not callApi("SendSearchQuery", key, sorts(), false) then return false, L["search API unavailable"] end
  pending = { kind = "item", itemID = hit.itemID, qty = isMoney(hit.qty) and hit.qty or 1, threshold = thr,
    status = "waiting", hit = hit, auctionID = hit.auctionID, key = key, t = now(), snipe = not hit.untagged and S.SnipeTag(hit) or nil }
  stash(pending)
  fire("purchase")
  return true, L["checking the listing"]
end

-- A sent commodity purchase is never cancelled; it leaves `pending` (keeping its snipe stash, the Recorder may
-- still match it) as lateSent, whose SUCCEEDED/FAILED is still reconciled when it arrives.
local function retireSent(p)
  lateSent = p
  if pending == p then pending = nil end
end

-- A pending single-auction purchase that waited too long (no answer, or armed and left alone) is dropped.
-- A sent commodity purchase with no answer after SENT_TIMEOUT is retired (not cancelled).
local function expireItemPending()
  local p = pending
  if p and p.status == "sent" and now() - (p.sentAt or p.t) >= S.SENT_TIMEOUT then
    retireSent(p)
    fire("sentTimeout")
    return L["no answer to the purchase yet, it may still go through"], true
  end
  if not (p and p.kind == "item") then return nil end
  local limit = p.status == "waiting" and S.SEARCH_TIMEOUT or S.CONFIRM_TIMEOUT
  if now() - p.t >= limit then
    pending = nil
    unstash(p)
    fire("purchase")
    return p.status == "waiting" and L["no answer from the AH"] or L["quote expired"]
  end
  return nil
end

-- A quote (or re-check) of the pending purchase against the threshold and the guards: "confirm", or "refused" with
-- why (the guard's text, or "price" above the threshold) and offer (true: the new price may be offered to the player).
local function assess(p)
  local ok, why, kind = S.CheckBuy(p.itemID, p.qty, p.totalPrice, p.kind == "commodity")
  if not ok then return "refused", why, false, kind end
  if p.unitPrice > p.threshold or p.totalPrice / p.qty > p.threshold then return "refused", "price", true end
  return "confirm"
end

-- The scan's own price of the whole purchase: what a quote above it means "the price went up".
local function expectedTotal(p)
  local h = p.hit
  if not h then return nil end
  if p.kind == "item" then return h.buyout end
  return h.unitPrice and h.unitPrice * p.qty or nil
end

-- Why the player must press OK before this purchase is paid ("price" for a quote above the threshold, else
-- S.AskReason), or nil.
local function needAsk(p)
  if p.status == "refused" and p.offer then return "price" end
  if p.status ~= "confirm" then return nil end
  return S.AskReason(S.AskMode(), S.AskAbove(), p.totalPrice, expectedTotal(p))
end

-- BuyWarning(itemID, qty, ah): the days of the item's sales that qty units are, when that is over DealMath.BUY_DAYS_WARN
-- (a warning on the buy panels: the quantity is never changed and nothing is blocked), else nil, also when its sales
-- are unknown or cannot be read. ah: the AH it sells at, default the resale AH.
function S.BuyWarning(itemID, qty, ah)
  local DM = A.DealMath
  if not (DM and isID(itemID)) then return nil end
  local ok, perDay = pcall(DM.SalesPerDay, itemID, time(), ah or S.ResaleAH())
  return ok and DM.BuyWarn(qty, perDay) or nil
end

-- The days of sales of a quote the player is asked to confirm or accept at a new price: read once per purchase (the
-- quantity never changes), nil for a quote not shown yet or a purchase with no figure.
local function daysOf(p)
  if p.status ~= "confirm" and not (p.status == "refused" and p.offer) then return nil end
  if p.days == nil then p.days = S.BuyWarning(p.itemID, p.qty, p.hit and p.hit.ah) or false end
  return p.days or nil
end

local function askInfo(p, reason)
  if not p.approval or p.approval.reason ~= reason then
    local h = p.hit
    p.approval = { reason = reason, itemID = p.itemID, link = h.link, qty = p.qty, unitPrice = p.unitPrice,
      totalPrice = p.totalPrice, wasTotal = expectedTotal(p), above = S.AskAbove(), days = daysOf(p) }
  end
  return p.approval
end

-- What the player is asked to press OK for now (see askInfo), or nil: a quote above the threshold offered at its
-- new price, or a quote the ask setting wants approved.
function S.AskInfo()
  local p = pending
  local reason = p and needAsk(p)
  return reason and askInfo(p, reason) or nil
end

-- A regular confirmation sends nothing if this quote needs an explicit Buy press. Approval is tied to the
-- quote, so the same total on a different purchase cannot be paid with a stale confirmation.
function S.Confirm(approved)
  local ok, why = guard()
  if not ok then return false, why end
  local expired = expireItemPending()
  if expired then return false, expired end
  local p = pending
  if not p then return false, L["nothing to confirm"] end
  if not (p.status == "confirm" or (p.status == "refused" and p.offer)) then
    return false, p.status == "refused" and p.why or L["price not received yet"]
  end
  local state, swhy, offer, skind = assess(p)
  p.status, p.why, p.offer, p.block = state, swhy, offer or nil, skind
  if state == "refused" and not offer then
    unstash(p)
    if p.kind == "commodity" then callApi("CancelCommoditiesPurchase") end
    fire("purchase")
    return false, swhy, skind
  end
  local reason = needAsk(p)
  if reason then
    local info = askInfo(p, reason)
    if approved ~= info then return false, "ask", info end
  elseif approved then
    return false, L["quote changed; review the new price"]
  end
  if p.kind == "item" and p.snipe then p.snipe.unit = p.unitPrice end
  stash(p)
  if p.kind == "item" then
    local bok = callApi("PlaceBid", p.auctionID, p.buyout)
    pending = nil
    if bok then lastSent = { kind = "item", itemID = p.itemID, auctionID = p.auctionID, qty = p.qty, unitPrice = p.unitPrice, totalPrice = p.totalPrice } end
    fire("purchase")
    if not bok then unstash(p); return false, L["purchase API unavailable"] end
    sentBid = { itemID = p.itemID, snipe = p.snipe, t = now() }
    lastSentAt = sentBid.t
    return true, L["bid placed"]
  end
  local cok = callApi("ConfirmCommoditiesPurchase", p.itemID, p.qty)
  if not cok then return false, L["purchase API unavailable"] end
  p.status, p.sentAt, p.offer = "sent", now(), nil
  lastSentAt = p.sentAt
  lastSent = { kind = "commodity", itemID = p.itemID, qty = p.qty, unitPrice = p.unitPrice, totalPrice = p.totalPrice }
  fire("purchase")
  return true, L["purchase sent"]
end

function S.CancelPurchase(skip)
  local p = pending
  if not p then return false, L["nothing pending"] end
  if p.status == "sent" then return false, L["purchase already sent"] end
  pending = nil
  unstash(p)
  if p.kind ~= "item" then callApi("CancelCommoditiesPurchase") end
  if skip and scan then S.Skip(p.hit) end
  fire("purchase")
  return true
end

-- ## Buy list, Buy next, wheel

-- Copper to spend: settings.sniperBudget, else the gold on hand less the reserve, else no limit (nil).
function S.Budget()
  local b = settings().sniperBudget
  if type(b) == "number" and b >= 1 then return b end
  local gold = money()
  return gold and math.max(0, gold - S.Reserve()) or nil
end

-- The hits the buy list may show: low-trust hits are left out unless Show risky is on, and so are listings whose
-- whole quantity makes less than the minimum deal profit (Market.MinDealProfit). Returns the hits kept, how many were
-- low trust, how many were under the minimum, and that minimum (0 = off).
function S.Shown(hits)
  local hidden = 0
  hits = A.IgnoredItems.Filter(A.DB.ready and A.DB.Get() or nil, hits) -- left out of the buy list and the chime too
  if A.Trust then hits, hidden = A.Trust.Filter(hits, A.Trust.ShowRisky(settings())) end
  local min, small = A.Market.MinDealProfit(settings()), 0
  if min > 0 then
    local kept = {}
    for _, h in ipairs(hits) do
      if (h.estProfit or 0) >= min then kept[#kept + 1] = h else small = small + 1 end
    end
    hits = kept
  end
  return hits, hidden, small, min
end

-- The scan's hits ranked by (after-cut profit - cost) x sell chance at the scan's resale AH within the budget:
-- SellChance.BuyList plus the realised flip ROI of each item (Flips.ItemROI) as the tie-break, and no more units of
-- an item than its target leaves. Only S.Shown hits: result.hidden = how many were low trust, result.small = how many
-- were under the minimum deal profit, result.minProfit = that minimum (0 = off).
-- opts: { budget, hours, now }.
function S.BuyList(opts)
  opts = opts or {}
  local SC = A.SellChance
  -- SC.BuyList copies each row it ranks, so the live hits go in as they are; without it the rows are copies of them
  local hits, hidden, small, min = S.Shown(SC and (scan and scan.hits or {}) or S.Hits())
  if not SC then return { rows = hits, picked = 0, spent = 0, expected = 0, hidden = hidden, small = small, minProfit = min } end
  local roi
  if A.Flips and A.Flips.ItemROI then roi = function(id, vk) return A.Flips.ItemROI(id, nil, nil, vk) end end
  local budget = opts.budget
  if budget == nil then budget = S.Budget() end
  local db, now = A.DB.Get(), opts.now or time()
  local function room(id)
    local keep = A.Targets.SniperKeep(db, id, now)
    return keep and keep - A.SniperPicks.Held(id, db, now) or nil
  end
  local r = SC.BuyList(hits, { budget = budget, hours = opts.hours, now = opts.now, roi = roi, ah = scan and scan.ah or S.ResaleAH(), room = room })
  r.hidden, r.small, r.minProfit = hidden, small, min
  return r
end

-- Listings that fit the budget, best first; the first is "the top hit".
function S.Queue()
  local out = {}
  for _, r in ipairs(S.BuyList().rows) do if r.inBudget then out[#out + 1] = r end end
  return out
end

local function sameHit(a, b)
  return a.itemID == b.itemID and a.auctionID == b.auctionID and (a.commodity and true or false) == (b.commodity and true or false)
end

-- Drop a listing from this scan's results (the wheel-down "skip"). A pending purchase of it is cancelled.
function S.Skip(hit)
  if not scan then return false, "no scan" end
  if not hit then hit = S.Queue()[1] end
  if not hit then return false, L["no listing"] end
  local p = pending
  if p and p.status ~= "sent" and p.hit and sameHit(p.hit, hit) then S.CancelPurchase() end
  removeHit(function(h) return sameHit(h, hit) end)
  scan.dismissed = (scan.dismissed or 0) + 1
  fire("hits")
  return true
end

-- One click, key press or wheel tick of the Scan control: start a scan when none runs, then one search.
function S.ScanPress()
  local ok, why = guard()
  if not ok then return false, why end
  local st = scan
  if not st or st.done then
    local sok, swhy = S.Start()
    if not sok then return false, swhy end
  end
  return S.Step()
end

-- "Buy next". First press starts the purchase of the top listing (commodity quote or item re-check);
-- the press after the AH has answered confirms it. Never both in one press.
function S.BuyPress()
  local ok, why = guard()
  if not ok then return false, why end
  local expired, sentExpired = expireItemPending()
  if sentExpired then return false, expired end -- report the timeout; the next press moves on
  local p = pending
  if p then
    if p.status == "confirm" then return S.Confirm() end
    if p.status == "waiting" then return false, L["waiting for the price"] end
    if p.status == "sent" then return false, L["purchase in progress"] end
    if p.offer then return S.Confirm() end -- the price rose: offered at the new price (false, "ask", info)
    -- Only a listing that costs too much is skipped; a full bag or unreadable wallet may be temporary.
    local hit, why = p.hit, p.why
    S.CancelPurchase()
    if hit and (p.block == "afford" or p.block == "cap") then
      S.Skip(hit)
      return false, L["%s, listing skipped"]:format(why)
    end
    return false, why
  end
  local top = S.Queue()[1]
  if not top then
    if scan and #scan.hits > 0 then return false, L["nothing within the budget"] end
    return false, expired or L["no listing to buy"]
  end
  local bok, bwhy, bkind = S.Buy(top, top.units)
  if not bok and (bkind == "afford" or bkind == "cap") then
    S.Skip(top) -- the price is the listing's: the next press takes the next one
    return false, L["%s, listing skipped"]:format(bwhy), bkind
  end
  return bok, bwhy, bkind
end

-- Seconds an armed purchase has been left alone by the wheel: since the later of the quote and the last tick.
local function wheelQuiet(p, t)
  return t - math.max(p.armedAt or p.t, lastWheel or -math.huge)
end

-- Wheel tick over the results. Up = BuyPress, except that a confirm is accepted only after WHEEL_PAUSE
-- seconds with no wheel tick (and since the quote): a flick of ticks never buys. Down buys, skips and
-- cancels nothing (the list scrolls). Every tick restarts the pause.
function S.WheelPress(delta)
  if type(delta) ~= "number" or delta == 0 then return false, L["no movement"] end
  local t = now()
  local p = pending
  local quiet = p and p.status == "confirm" and wheelQuiet(p, t)
  lastWheel = t
  if delta < 0 then return false, "scroll" end
  if quiet and quiet < S.WHEEL_PAUSE then return false, L["pause on the wheel, then tick again to buy"] end
  return S.BuyPress()
end

-- 0..1 of the wheel pause an armed purchase has waited (1 = a wheel-up tick confirms), nil when none is armed.
function S.WheelProgress()
  local p = pending
  if not (p and p.status == "confirm") then return nil end
  return math.max(0, math.min(1, wheelQuiet(p, now()) / S.WHEEL_PAUSE))
end

-- { kind = "commodity"|"item", itemID, qty, unitPrice, totalPrice, threshold, auctionID,
--   status = "waiting"|"confirm"|"refused"|"sent", armed (= status "confirm"),
--   why (a refused quote: "price" above the threshold, or the guard's text), offer (a refused quote the player may
--   still accept at its new price), days (a quote to confirm or accept: the days of the item's sales its quantity is
--   when that is over DealMath.BUY_DAYS_WARN, else nil; only a warning) } or nil
function S.Pending()
  local p = pending
  if not p then return nil end
  return { kind = p.kind, itemID = p.itemID, qty = p.qty, unitPrice = p.unitPrice, totalPrice = p.totalPrice,
    threshold = p.threshold, auctionID = p.auctionID, status = p.status, armed = p.status == "confirm",
    why = p.why, offer = p.offer, days = daysOf(p) }
end

-- True while a Sniper search or an auction's purchase check waits for its answer: UndercutScan.Press holds its own
-- searches then, since both read ITEM_SEARCH_RESULTS_UPDATED by item id.
function S.Busy()
  local st, p = scan, pending
  if st and not st.done and st.awaiting and now() - st.awaiting.t < S.SEARCH_TIMEOUT then return true end
  return p ~= nil and p.status == "waiting" and now() - (p.t or 0) < S.SEARCH_TIMEOUT
end

-- { itemID, reason } of the last single auction dropped at its re-check ("no longer listed", "price rose"), or nil.
function S.LastReject() return lastReject end
function S.LastSent() return lastSent end

-- True when a bid or commodity purchase was sent within the last `seconds` (its answer may still come).
function S.SentWithin(seconds)
  return lastSentAt ~= nil and now() - lastSentAt <= seconds
end

-- ## Events

local function reset()
  if pending and pending.status == "sent" then retireSent(pending) elseif pending then unstash(pending) end
  if scan then hitsVersion = hitsVersion + 1 end
  scan, pending, lastWheel = nil, nil, nil
end

A.Events.Register("AUCTION_HOUSE_SHOW", function() fire("open") end)

A.Events.Register("AUCTION_HOUSE_CLOSED", function()
  local had = scan ~= nil or pending ~= nil
  reset()
  if had then fire("closed") end
end)

A.Events.Register("COMMODITY_SEARCH_RESULTS_UPDATED", function(_, itemID)
  if scan and scan.awaiting then results(itemID, true) end
end)

-- An auction that is gone or ours is dropped. Otherwise use its fresh buyout for the same guards
-- and confirmation as a commodity quote.
local function revalidate(p, itemKey)
  local ok, num = callApi("GetNumItemSearchResults", itemKey)
  local n = ok and tonumber(num) or 0
  local found
  for i = 1, math.min(n, S.MAX_ROWS) do
    local oka, r = callApi("GetItemSearchResultInfo", itemKey, i)
    if oka and type(r) == "table" and r.auctionID == p.auctionID then found = r; break end
  end
  local reason
  local buyout = found and tonumber(found.buyoutAmount)
  local qty = found and math.max(1, tonumber(found.quantity) or 1)
  if not found or found.containsOwnerItem then reason = L["no longer listed"]
  elseif not isMoney(buyout) then reason = L["no longer buyable"] end
  if reason then
    lastReject = { itemID = p.itemID, reason = reason }
    pending = nil
    unstash(p)
    removeHit(function(h) return not h.commodity and h.auctionID == p.auctionID end)
    fire("rejected")
    return
  end
  p.buyout, p.qty = buyout, qty
  p.unitPrice, p.totalPrice = math.floor(buyout / qty), buyout
  local state, why, offer, kind = assess(p)
  p.status, p.why, p.offer, p.block, p.t = state, why, offer or nil, kind, now()
  if kind then unstash(p) end
  p.armedAt = p.t
  fire("purchase")
end

A.Events.Register("ITEM_SEARCH_RESULTS_UPDATED", function(_, itemKey)
  local id = type(itemKey) == "table" and itemKey.itemID or itemKey
  if type(id) ~= "number" then return end
  local p = pending
  if p and p.kind == "item" and p.status == "waiting" and p.itemID == id then revalidate(p, type(itemKey) == "table" and itemKey or p.key) end
  if scan and scan.awaiting then results(id, false, itemKey) end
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

-- A quote, the first or a later one (the book moved): the purchase is armed, or refused. A quote above the threshold
-- keeps the commodity purchase open: the player may accept the new price (Confirm), Cancel closes it. A refusal by a
-- guard cancels it.
A.Events.Register("COMMODITY_PRICE_UPDATED", function(_, unitPrice, totalPrice)
  local p = pending
  if not (p and p.kind == "commodity" and (p.status == "waiting" or p.status == "confirm" or (p.status == "refused" and p.offer))) then return end
  if not (A.Util.Readable(unitPrice) and A.Util.Readable(totalPrice) and isMoney(unitPrice) and isMoney(totalPrice)) then
    pending = nil; unstash(p); callApi("CancelCommoditiesPurchase"); fire("purchase"); return
  end
  if p.unitPrice ~= unitPrice or p.totalPrice ~= totalPrice then p.approval = nil end
  p.unitPrice, p.totalPrice = unitPrice, totalPrice
  local state, why, offer, kind = assess(p)
  p.status, p.why, p.offer, p.block = state, why, offer or nil, kind
  if state == "confirm" then p.armedAt = now()
  elseif not offer then unstash(p); callApi("CancelCommoditiesPurchase") end
  fire("purchase")
end)

A.Events.Register("COMMODITY_PRICE_UNAVAILABLE", function()
  if pending and pending.kind == "commodity" then unstash(pending); pending = nil; fire("purchase") end
end)

-- Results come back in send order: while a retired sent purchase (timeout, AH closed, module off) is set,
-- the next SUCCEEDED or FAILED is its result, not the pending one's.
A.Events.Register("COMMODITY_PURCHASE_SUCCEEDED", function()
  local p = lateSent
  if p then lateSent = nil
  else
    p = pending
    if not (p and p.kind == "commodity" and p.status == "sent") then return end
    pending = nil
  end
  removeHit(function(h) return h.itemID == p.itemID and h.commodity end) -- listings changed: rescan to refresh
  fire("bought")
end)

A.Events.Register("COMMODITY_PURCHASE_FAILED", function()
  if lateSent then unstash(lateSent); lateSent = nil; fire("lateFailed"); return end
  local p = pending
  if p and p.kind == "commodity" and (p.status == "sent" or p.status == "waiting") then
    unstash(p); pending = nil; fire("purchase")
  end
end)

-- The server refused a sent bid (AUCTION_HOUSE_SHOW_ERROR: not enough money, already sold, ...): nothing
-- was bought, so its tag must not go to a manual buy of the item. An error later than SEARCH_TIMEOUT after
-- the bid is not about it.
A.Events.Register("AUCTION_HOUSE_SHOW_ERROR", function()
  local b = sentBid
  sentBid = nil
  if b and now() - b.t <= S.SEARCH_TIMEOUT then unstash(b) end
end)

A.Events.Register("ITEM_PURCHASED", function(_, itemID)
  if sentBid and sentBid.itemID == itemID then sentBid = nil end
end)

A.Events.Register("BID_PLACED", function(_, auctionID)
  removeHit(function(h) return h.auctionID == auctionID and not h.commodity end)
  fire("bought")
end)

-- Turning the module off stops a running scan and drops a pending purchase (nothing is bought after the switch);
-- a purchase already sent is left to finish (reset retires it).
A.Modules.Subscribe(function()
  if A.Modules.On("sniper") then return end
  if not (pending and pending.status == "sent") then S.CancelPurchase() end
  S.Stop()
  reset()
end)

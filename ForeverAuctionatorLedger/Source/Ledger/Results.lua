-- Your results first (AHL-78): what to stop posting and what to do instead, the best earners per item, per
-- item class and per hour of AH time, the drains (deposits lost, cancel fees, aging stock) and the top
-- changes for the week. Pure Lua (offline tests); every number comes from your own records, prices only value
-- held stock and feed the vendor check (Verdict.Compute).
--   Stop posting  items with the stop-posting flag (Rate.Flags) or a lost-deposit rate of RS.HIGH_LOST_RATE or
--                 more over enough closed units and postings (Rate.Enough) over the last 30 days (RS.STOP_RANGE, whatever the
--                 range; the item tooltip reads the same flag, RS.StopOf), ranked by gold lost in those days
--                 (deposits lost + cancel fees). Action, first match wins:
--                   vendor  the vendor price >= expected AH net per unit (Verdict: market x (1 - cut) - deposit
--                           x (1 - sell chance); market = market value, else your average sell price; the sell
--                           chance is SellChance's, the row's Query.Items exposure)
--                   longer  24 h postings sell (sell-through >= RS.SELLS) while 2 h / 8 h ones expire (under
--                           Rate.STOP_SELL_THROUGH), RS.MIN_UNITS resolved units and RS.MIN_POSTS resolved
--                           postings each side
--                   lower   postings at or under the market price recorded at post time (posting.mkt) sell, those
--                           above it expire (same thresholds)
--                   stop    none of the above
--   Earners       net per item and per item class = gross - cut - deposits lost; net per AH hour over the
--                 recorded AH visits (db.ahVisits). When the first visit is after the range start the rate
--                 only counts the net since that visit (short = true, since = its time).
--   Drains        deposits lost on expiries and cancels, cancel fees; aging = open flip lots and held stock
--                 older than RS.AGE_DAYS, at cost and at market.
--   Changes       the top RS.TOP_CHANGES stop-posting rows by gold lost per week (their 30 days scaled to 7).
--   Aged          the top RS.TOP_CHANGES items of aging stock held now by market value (else cost), bound units
--                 left out: a value, so a list of its own next to the weekly changes.
local A = FAL
local L = A.L
local U, Q = A.Util, A.Query
local RS = {}
A.Results = RS

RS.HIGH_LOST_RATE = 0.5 -- lost-deposit rate that lists an item even without the stop flag
RS.SELLS = 0.5          -- sell-through at or above this "sells"
RS.MIN_UNITS = 3        -- resolved units each side of a duration or price split needs
RS.MIN_POSTS = 3        -- and resolved postings (sold or expired), so one stack each side is no tip
RS.STOP_RANGE = "30d"   -- the stop-posting flag's window (Results and the item tooltip)
RS.AGE_DAYS = 14        -- held stock older than this is aging
RS.AGE_BUCKETS = { { days = 14, label = L["14-30 days"] }, { days = 30, label = L["30-60 days"] }, { days = 60, label = L["60+ days"] } }
RS.TOP_EARNERS = 8
RS.TOP_CHANGES = 3
RS.LONG_DURATION = 3    -- 24 h; codes 1 and 2 (2 h, 8 h) are short
RS.ACTIONS = {
  vendor = { label = L["Vendor it"], color = "orange" },
  longer = { label = L["Post longer"], color = "gold" },
  lower = { label = L["Price lower"], color = "gold" },
  stop = { label = L["Stop posting"], color = "red" },
  aged = { label = L["Sell aged stock"], color = "orange" },
}

local DAY = 86400

local function num(v) return type(v) == "number" and v == v and v or nil end
local function round(x) return math.floor(x + 0.5) end
local function pct(v) return string.format("%d%%", round((v or 0) * 100)) end

local function defaultValue(now)
  return function(itemID)
    if not (itemID and A.Market and A.Market.ValueOf) then return nil end
    local ok, v = pcall(A.Market.ValueOf, tostring(itemID), now)
    return ok and type(v) == "table" and num(v.value) or nil
  end
end
local function defaultVendor(itemID, link)
  if not (A.History and A.History.VendorPrice) then return nil end
  local ok, v = pcall(A.History.VendorPrice, itemID, link)
  return ok and num(v) or nil
end
local function defaultName(itemID)
  local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
  if not (itemID and get) then return nil end
  local ok, n = pcall(get, itemID)
  n = ok and U.ReadableString(n, "item name") or nil
  return n ~= "" and n or nil
end

-- ## Splits by duration and by price vs market ----------------------------------------------------------

local function split() return { sold = 0, failed = 0, posts = 0 } end
local function finish(s)
  s.resolved = s.sold + s.failed
  s.sellThrough = A.Rate.SaleRate(s.sold, s.failed)
  return s
end

local function newExtra()
  return { short = split(), long = split(), under = split(), above = split(), fees = 0, depSum = 0, depQty = 0 }
end

-- The item a record trades: its version's key (rec.vk) for a random-suffix version of gear, else its id, else its name
-- ("n:<name>").
local function recKey(r)
  local id = r.vk or r.itemID or U.ItemIDFromLink(r.link)
  if id then return id end
  return r.itemName and ("n:" .. r.itemName) or nil
end

-- Per item key (the version's key or id, or "n:<name>" for records without one): units sold and failed, and the
-- postings that sold or failed, by posting duration and by the posting price against the market at post time,
-- cancel fees and the deposit per unit posted.
local function extras(view, sales, fails, posts)
  local by, seenDur, seenPrice = {}, {}, {} -- seen: posting ids counted in a side's postings
  local function get(r)
    local k = recKey(r)
    if not k then return nil end
    local e = by[k]
    if not e then e = newExtra(); by[k] = e end
    return e
  end
  local function addOutcome(e, r, field)
    local p = r.postingId and A.Archive.PostingByID(view, r.postingId)
    if not p then return end
    local q = r.qty or 0
    if Q.DURATION_HOURS[p.duration] then
      local s = p.duration == RS.LONG_DURATION and e.long or e.short
      s[field] = s[field] + q; s.posts = s.posts + A.Rate.NewPosting(seenDur, r)
    end
    local mkt, unit = num(p.mkt), num(p.unit)
    if mkt and mkt > 0 and unit then
      local s = unit <= mkt and e.under or e.above
      s[field] = s[field] + q; s.posts = s.posts + A.Rate.NewPosting(seenPrice, r)
    end
  end
  for _, s in ipairs(sales) do
    local e = get(s)
    if e then addOutcome(e, s, "sold") end
  end
  for _, f in ipairs(fails) do
    local e = get(f)
    if e then
      if f.kind == "expired" then addOutcome(e, f, "failed") end
      local fee = num(f.fee)
      if fee and fee > 0 then e.fees = e.fees + fee end
    end
  end
  for _, p in ipairs(posts) do
    local dep, qty = num(p.deposit), num(p.qty)
    if dep and dep > 0 and qty and qty > 0 then
      local e = get(p)
      if e then e.depSum = e.depSum + dep; e.depQty = e.depQty + qty end
    end
  end
  return by
end

-- The extras of a Query.Items row: its version's or id's group plus the records of its name that carry no id.
local function extrasOf(by, it)
  local a = (it.vk or it.itemID) and by[it.vk or it.itemID]
  local b = it.itemName and by["n:" .. it.itemName]
  local out = newExtra()
  for _, e in ipairs({ a or false, b or false }) do
    if e then
      for _, f in ipairs({ "short", "long", "under", "above" }) do
        out[f].sold = out[f].sold + e[f].sold; out[f].failed = out[f].failed + e[f].failed
        out[f].posts = out[f].posts + e[f].posts
      end
      out.fees, out.depSum, out.depQty = out.fees + e.fees, out.depSum + e.depSum, out.depQty + e.depQty
    end
  end
  for _, f in ipairs({ "short", "long", "under", "above" }) do finish(out[f]) end
  return out
end

-- ## Suggested action -------------------------------------------------------------------------------------

-- "Sells" on one side and expires on the other, with enough units and postings on both.
local function tips(good, bad)
  return good.resolved >= RS.MIN_UNITS and bad.resolved >= RS.MIN_UNITS and good.posts >= RS.MIN_POSTS
    and bad.posts >= RS.MIN_POSTS and good.sellThrough >= RS.SELLS and bad.sellThrough < A.Rate.STOP_SELL_THROUGH
end

-- inp: { it (Query.Items row), e (extrasOf), market, vendor }. Returns action key, reason text, verdict.
function RS.Action(inp)
  local it, e = inp.it, inp.e
  local market = num(inp.market) or it.avgPrice
  local V = A.Verdict.Compute({ market = market, vendor = num(inp.vendor),
    deposit = e.depQty > 0 and e.depSum / e.depQty or nil, chance = it.exposure.chance,
    confidence = it.exposure.confidence, hours = it.exposure.horizon, cut = U.Cut(it.ah), noData = it.exposure.noData })
  if V and V.best == "vendor" and V.options.ah then
    if V.noData then -- the deposit risk is the prior's: no percent to print
      return "vendor", L["Vendor %s beats %s expected on the AH"]:format(U.CoinsShort(U.Round(V.net)), U.CoinsShort(U.Round(V.options.ah.net))), V
    end
    return "vendor", L["Vendor %s beats %s expected on the AH and %s deposit risk"]:format(
      U.CoinsShort(U.Round(V.net)), U.CoinsShort(U.Round(V.options.ah.net)), pct(1 - V.chance)), V
  end
  if tips(e.long, e.short) then
    return "longer", L["24h postings sold %s, 2h and 8h ones %s"]:format( pct(e.long.sellThrough),
      pct(e.short.sellThrough)), V
  end
  if tips(e.under, e.above) then
    return "lower", L["Sold %s when posted at or under market value, %s above it"]:format( pct(e.under.sellThrough),
      pct(e.above.sellThrough)), V
  end
  local why = RS.StopReason(it)
  return "stop", (why:gsub("^%l", string.upper)) .. L["; no duration or price level sold it better"], V
end

-- ## AH time ------------------------------------------------------------------------------------------------

local function visitPasses(v, char, extra, ig)
  if type(v) ~= "table" or not num(v.t) then return false end
  if char then if v.char ~= char then return false end
  elseif ig and v.char and Q.IsIgnored(v.char) then return false end
  if extra then
    if extra.realm and v.house and Q.RealmOf(v.house) ~= extra.realm then return false end
    if extra.ah and v.ah ~= extra.ah then return false end
    if extra.faction and Q.FactionOf(v.house) ~= extra.faction then return false end
  end
  return true
end

-- Seconds at the AH inside [start, stop) (start nil = all time) from db.ahVisits: { seconds, hours, visits,
-- first (time of the first recorded visit, nil when none), short (first visit after the range start) }.
function RS.AHTime(db, range, char, now, extra)
  local start = Q.StartOf(range, now)
  local stop = type(range) == "table" and range.stop or now
  local R = { seconds = 0, visits = 0 }
  local Visits = A.AHVisits
  for _, v in ipairs(type(db.ahVisits) == "table" and db.ahVisits or {}) do
    if visitPasses(v, char, extra, not char) then
      if not R.first or v.t < R.first then R.first = v.t end
      local a = math.max(v.t, start or v.t)
      local b = math.min(Visits.End(v, now), stop)
      if b > a then R.seconds = R.seconds + (b - a); R.visits = R.visits + 1 end
    end
  end
  R.hours = R.seconds / 3600
  R.short = R.first ~= nil and (start == nil or R.first > start)
  return R
end

-- ## Aging stock -------------------------------------------------------------------------------------------

-- Units held per price key for char (nil = every character not ignored): bags, bank, mail and open auctions. A key is
-- the item id for the item itself, the version's key for a random-suffix version, an item of its own, and the bound
-- units' key for the units bound to the character or account (Inventory.SplitHeld). Second result: the item id of each key.
local function heldMap(db, char, now)
  local held, idOf = {}, {}
  local I = A.Inventory
  local function add(key, n, id)
    held[key] = (held[key] or 0) + n
    idOf[key] = id
  end
  local function addAll(m, v, b) for id, n in pairs(m or {}) do I.SplitHeld(id, n, v and v[id], b and b[id], add) end end
  for c, inv in pairs(db.inv or {}) do
    if (char and c == char) or (not char and not Q.IsIgnored(c)) then
      for _, loc in ipairs(I.LOCS) do addAll(inv[loc], I.VersionsAt(inv, loc), I.BoundAt(inv, loc)) end
    end
  end
  local listed, listedVers = I.ListedByChar(db, now, true)
  for c, m in pairs(listed) do
    if (char and c == char) or (not char and not Q.IsIgnored(c)) then addAll(m, listedVers[c]) end
  end
  return held, idOf
end

-- The name of a random-suffix version: the item's name and the suffix label of the version's key "gr:<id>:<index>"
-- (History.VersionLabel); the item's own name for a key it can't read. For rows that hold only a key.
function RS.VersionName(base, vk)
  local label = A.History and A.History.VersionLabel(vk)
  if base and label then return base .. " " .. label end
  return base
end

local function bucketOf(age)
  local b
  for i, d in ipairs(RS.AGE_BUCKETS) do if age >= d.days * DAY then b = i end end
  return b
end

-- Open flip lots and held stock older than RS.AGE_DAYS. Held units beyond the open lots are taken as the newest
-- recorded crafts and loot of the item (sales use the oldest first, so what is left is the newest); units no
-- record explains have no age (unknownQty). Random-suffix gear is an item per version: each version has rows of its
-- own (vk), valued at its own price, from the lots and loot records of its version and the units the snapshots hold
-- of it. Bound units (Inventory.BoundKey) have rows of their own (bound), valued at vendorOf(itemID), from the lots and
-- records of the item the free units leave over, any version. opts: { valueOf(key) (the item id, or a version's own
-- price key: Market.PriceKey), vendorOf(itemID), priceFn (reagent prices), nameOf }.
-- Returns { rows = { { itemID, vk, bound, itemName, link, qty, cost, value (nil unpriced), age (oldest), sources } most
-- gold first }, qty, cost, value, unpriced (rows without a price), buckets = { { label, days, qty, cost, value } },
-- unknownQty }.
function RS.Aging(db, char, now, extra, opts)
  opts = opts or {}
  local valueOf, nameOf = opts.valueOf or defaultValue(now), opts.nameOf or defaultName
  local vendorOf = opts.vendorOf or defaultVendor
  local I = A.Inventory
  local R = { rows = {}, qty = 0, cost = 0, value = 0, unpriced = 0, unknownQty = 0, buckets = {} }
  for i, d in ipairs(RS.AGE_BUCKETS) do R.buckets[i] = { label = d.label, days = d.days, qty = 0, cost = 0, value = 0 } end
  local byKey, values = {}, {}
  -- A version without a price of its own has none, never the item id's; bound units have their vendor price.
  local function price(key)
    if not key then return nil end
    if values[key] == nil then
      local bound = I.BoundId(key)
      if bound then values[key] = vendorOf(bound) or false else values[key] = valueOf(key) or false end
    end
    return values[key] or nil
  end
  local search = extra and extra.search ~= "" and extra.search or nil
  if search then search = search:lower() end -- once per call, not per item
  local function passes(id, name, vk)
    if not extra then return true end
    if extra.tagMatch and not extra.tagMatch({ itemID = id, itemName = name, vk = vk }) then return false end
    if search and not (name or ""):lower():find(search, 1, true) then return false end
    return true
  end
  -- pkey: the price key of the units, the version's key, the bound units' key or the item id; a version and the bound
  -- units have rows of their own.
  local function add(id, name, link, qty, unitCost, t, source, pkey)
    local age = math.max(0, now - t)
    if age < RS.AGE_DAYS * DAY or qty <= 0 then return end
    local bound = I.BoundId(pkey) ~= nil
    local vk = not bound and type(pkey) == "string" and pkey or nil
    local key = bound and pkey or vk or id or ("n:" .. tostring(name))
    local r = byKey[key]
    if not r then
      r = { itemID = id, vk = vk, bound = bound or nil, itemName = name, link = link, qty = 0, cost = 0, age = 0,
        sources = {}, priced = true }
      byKey[key] = r; R.rows[#R.rows + 1] = r
    end
    local cost = round((unitCost or 0) * qty)
    local v = price(pkey or id)
    r.qty, r.cost = r.qty + qty, r.cost + cost
    if v then r.value = (r.value or 0) + round(v * qty) else r.priced = false end
    if age > r.age then r.age = age end
    r.sources[source] = true
    local b = R.buckets[bucketOf(age)]
    b.qty, b.cost = b.qty + qty, b.cost + cost
    if v then b.value = b.value + round(v * qty) end
  end

  -- Open flip lots (bought, not sold yet), capped per item (the version, for a random-suffix version) at the units
  -- still held: lots of mats crafted into products, or items used, vendored or destroyed, are gone. The newest lots
  -- are the ones kept. What the free units leave of a lot goes to the item's bound units (bought, then equipped).
  local F = A.Flips.Compute(db, "all", char, now, { extra = extra, valueOf = function(key) return price(key) end })
  local held, idOf = heldMap(db, char, now)
  local lots = {}
  for i, p in ipairs(F.open) do lots[i] = p end
  table.sort(lots, function(a, b) return (a.t or 0) > (b.t or 0) end)
  local lotQty = {}
  for _, p in ipairs(lots) do
    local q, pkey = p.qty, p.priceKey
    local unit = p.qty > 0 and p.cost / p.qty or 0
    if pkey then
      q = math.max(0, math.min(q, (held[pkey] or 0) - (lotQty[pkey] or 0)))
      if q > 0 then lotQty[pkey] = (lotQty[pkey] or 0) + q end
      local bkey = type(p.itemID) == "number" and I.BoundKey(p.itemID)
      local b = bkey and math.min(p.qty - q, (held[bkey] or 0) - (lotQty[bkey] or 0)) or 0
      if b > 0 then
        lotQty[bkey] = (lotQty[bkey] or 0) + b
        add(p.itemID, p.itemName, p.link, b, unit, p.t, "bought", bkey)
      end
    end
    if q > 0 then add(p.itemID, p.itemName, p.link, q, unit, p.t, "bought", pkey) end
  end

  -- Held units beyond the lots: the newest crafts and loot of the item (of the version, for a version). The bound
  -- units take what the free units leave of every record of the item (acqOf), any version.
  local acq, acqOf = {}, {}
  local function acquire(r, unitCost, source)
    local id, qty, t = r.itemID, num(r.qty), num(r.t)
    if type(id) ~= "number" or not qty or qty <= 0 or not t then return end
    local pkey = A.Market.PriceKey(id, r.vk)
    if not (held[pkey] or held[I.BoundKey(id)]) then return end
    if char and r.char ~= char then return end
    if not char and r.char and Q.IsIgnored(r.char) then return end
    local list = acq[pkey]
    if not list then list = {}; acq[pkey] = list end
    local e = { t = t, qty = qty, unitCost = unitCost, source = source, used = 0 }
    list[#list + 1] = e
    local all = acqOf[id]
    if not all then all = {}; acqOf[id] = all end
    all[#all + 1] = e
  end
  local craftCost = {}
  for _, c in ipairs(type(db.crafts) == "table" and db.crafts or {}) do
    local unit = num(c.cost) and num(c.qty) and c.qty > 0 and c.cost / c.qty or nil
    if not unit and type(c.itemID) == "number" then
      if craftCost[c.itemID] == nil then
        local ok, v = pcall(A.Crafts.CostOf, c.itemID, db, opts.priceFn)
        craftCost[c.itemID] = ok and num(v) or false
      end
      unit = craftCost[c.itemID] or nil
    end
    acquire(c, unit, "crafted")
  end
  for _, l in ipairs(type(db.loot) == "table" and db.loot or {}) do acquire(l, 0, "looted") end
  local keys = {}
  for key in pairs(held) do keys[#keys + 1] = key end
  table.sort(keys, function(a, b)
    if idOf[a] ~= idOf[b] then return idOf[a] < idOf[b] end
    local ab, bb = I.BoundId(a) ~= nil, I.BoundId(b) ~= nil
    if ab ~= bb then return bb end -- the bound units after the free ones: they take what those leave
    return tostring(a) < tostring(b)
  end)
  for _, key in ipairs(keys) do
    local rest = held[key] - (lotQty[key] or 0)
    if rest > 0 then
      local id = idOf[key]
      local bound = I.BoundId(key) ~= nil
      local vk = not bound and type(key) == "string" and key or nil
      local name = nameOf(id)
      if vk then name = RS.VersionName(name, vk) end
      if passes(id, name, vk) then
        local list = (bound and acqOf[id] or acq[key]) or {}
        table.sort(list, function(a, b) return a.t > b.t end)
        for _, a in ipairs(list) do
          if rest <= 0 then break end
          local q = math.min(rest, a.qty - a.used)
          if q > 0 then
            rest, a.used = rest - q, a.used + q
            add(id, name, nil, q, a.unitCost, a.t, a.source, key)
          end
        end
        R.unknownQty = R.unknownQty + math.max(0, rest)
      end
    end
  end

  for _, r in ipairs(R.rows) do
    if not r.priced then r.value = nil; R.unpriced = R.unpriced + 1 end
    r.priced = nil
    R.qty, R.cost, R.value = R.qty + r.qty, R.cost + r.cost, R.value + (r.value or 0)
    local s = {}
    for _, k in ipairs({ { "bought", L["bought"] }, { "crafted", L["crafted"] }, { "looted", L["looted"] } }) do
      if r.sources[k[1]] then s[#s + 1] = k[2] end
    end
    r.sources = table.concat(s, ", ")
  end
  table.sort(R.rows, function(a, b)
    local x, y = a.value or a.cost, b.value or b.cost
    if x ~= y then return x > y end
    local an, bn = tostring(a.itemName or a.itemID), tostring(b.itemName or b.itemID)
    if an ~= bn then return an < bn end
    return tostring(a.vk or "") < tostring(b.vk or "")
  end)
  return R
end

-- ## Everything ---------------------------------------------------------------------------------------------

-- True when a Query.Items row belongs on Stop posting: the stop-posting flag (Rate.Flags) or a lost-deposit rate of
-- RS.HIGH_LOST_RATE or more over enough closed units and postings (Rate.Enough).
function RS.IsStop(it)
  if it.stop then return true end
  local units = (it.soldQty or 0) + (it.expiredQty or 0)
  return it.lostDepositRate ~= nil and it.lostDepositRate >= RS.HIGH_LOST_RATE and A.Rate.Enough(units, it.closed)
end

-- Why a Query.Items row is on Stop posting: its stop-posting flag, else its lost-deposit rate. Returns the reason in
-- the player's language and in English (the API's).
function RS.StopReason(it)
  if it.stop then return it.stop, it.stopEn or it.stop end
  if it.lostDepositRate then
    local p = pct(it.lostDepositRate)
    return L["%s of deposits lost"]:format(p), p .. " of deposits lost"
  end
  return L["losing deposits"], "losing deposits"
end

-- The stop-posting list over RS.STOP_RANGE, every character not ignored: { byID = { [itemID] = reason } (the item
-- itself), byVK = { [vk] = reason } (each random-suffix version, an item of its own), byName = { [name] = reason }
-- (items with no id) }, reasons as RS.StopReason. Cached per trade version and hour;
-- shared, read-only. The Plan's stop list. The window starts at the top of the hour of `now` (a minute later in the
-- hour gives the same list, whoever asked first); RS.StopOf does the same, so the two always agree.
function RS.StopList(db, now)
  local hour = math.floor(now / 3600)
  return A.Data.TradeMemo(db, "rs|stop|" .. hour, function()
    local byID, byVK, byName, byNameEn = {}, {}, {}, {}
    for _, it in ipairs(Q.Items(db, RS.STOP_RANGE, nil, hour * 3600, nil)) do
      if RS.IsStop(it) then
        if it.vk then byVK[it.vk] = RS.StopReason(it)
        elseif it.itemID then byID[it.itemID] = RS.StopReason(it)
        elseif it.itemName then byName[it.itemName], byNameEn[it.itemName] = RS.StopReason(it) end
      end
    end
    return { byID = byID, byVK = byVK, byName = byName, byNameEn = byNameEn }
  end)
end

-- The records of the Query.Items row of item id X (version vk, nil for the item itself) over the view's lists:
-- { sales, failures, purchases }, each in list order. The row holds the records of that id and version plus the
-- id-less ones whose name belongs to exactly one item in the whole view (Query.Items' groupKey), found through the
-- per-list record index (byID: by the version's key, else the item id).
local function rowRecords(view, X, vk)
  local M = A.Market
  local ident = vk or X
  local lists = { { view.sales or {} }, { view.failures or {} }, { view.purchases or {} } }
  local names, any = {}, false
  for _, l in ipairs(lists) do
    l[2] = M.IndexOf(l[1])
    l[3] = l[2].byID[ident]
    if l[3] then
      any = true
      for _, r in ipairs(l[3]) do if r.itemName then names[r.itemName] = true end end
    end
  end
  if not any then return nil end
  local joined = {}
  for n in pairs(names) do
    local only = true
    for _, l in ipairs(lists) do
      for _, r in ipairs(l[2].byName[n] or {}) do
        local rid = r.vk or r.itemID or U.ItemIDFromLink(r.link)
        if rid and rid ~= ident then only = false; break end
      end
      if not only then break end
    end
    if only then joined[#joined + 1] = n end
  end
  local out = {}
  for i, l in ipairs(lists) do
    local ix, rows = l[2], l[3] or {}
    local extra
    for _, n in ipairs(joined) do
      local noID = ix.noID[n]
      if noID then
        extra = extra or {}
        for _, r in ipairs(noID) do extra[#extra + 1] = r end
      end
    end
    if extra then
      local merged = {}
      for _, r in ipairs(rows) do merged[#merged + 1] = r end
      for _, r in ipairs(extra) do merged[#merged + 1] = r end
      local pos = M.Positions(ix)
      table.sort(merged, function(a, b) return pos[a] < pos[b] end)
      rows = merged
    end
    out[i] = rows
  end
  return out[1], out[2], out[3]
end

-- The stop-posting reason of item = { itemID, vk, name }, or nil when it is not on the list (RS.StopList). The item
-- tooltip's flag and Stats > By item's. An item with an id is worked out from its own records (a version's from its
-- own, the plain item's without any version's), to the number the item's Query.Items row over RS.STOP_RANGE gives
-- (same group, same cost basis, same flags) without building the rows of every item; one without an id reads the list.
function RS.StopOf(db, item, now)
  now = math.floor(now / 3600) * 3600 -- the list's window (see RS.StopList)
  local id, vk = item.itemID, item.vk
  if not id then
    local m = RS.StopList(db, now)
    if not item.name then return nil end
    return m.byName[item.name], m.byNameEn[item.name]
  end
  local start = Q.StartOf(RS.STOP_RANGE, now)
  local view = A.Archive.View(db, start)
  local sales, failures, purchases = rowRecords(view, id, vk)
  if not sales then return nil end
  local it = { soldQty = 0, gross = 0, cut = 0, depositLost = 0, depositBack = 0, expiredQty = 0, cancelFees = 0,
    closed = 0, cancelledQty = 0, boughtQty = 0, spent = 0 }
  local seen = {} -- posting ids already counted in it.closed
  local hasID, name
  local function see(r)
    if name == nil then name = r.itemName or "?" end
    if r.itemID or U.ItemIDFromLink(r.link) then hasID = true end
  end
  for _, r in ipairs(Q.Filter(sales, RS.STOP_RANGE, nil, now, nil)) do
    see(r)
    it.soldQty = it.soldQty + (r.qty or 0); it.gross = it.gross + (r.gross or 0); it.cut = it.cut + (r.cut or 0)
    it.closed = it.closed + A.Rate.NewPosting(seen, r)
    it.depositBack = it.depositBack + (r.depositBack or 0)
  end
  for _, r in ipairs(Q.Filter(failures, RS.STOP_RANGE, nil, now, nil)) do
    see(r)
    it.depositLost = it.depositLost + (r.depositLost or 0)
    if r.kind == "expired" then
      it.expiredQty = it.expiredQty + (r.qty or 0); it.closed = it.closed + A.Rate.NewPosting(seen, r)
    elseif r.kind == "cancelled" then
      it.cancelledQty = it.cancelledQty + (r.qty or 0); it.cancelFees = it.cancelFees + (r.fee or 0)
    end
  end
  for _, r in ipairs(Q.Filter(purchases, RS.STOP_RANGE, nil, now, nil)) do see(r) end
  -- no record with the id in the window: the row has no item id and is listed by its name
  if not hasID then return nil end
  if A.Cost then it.avgCost = A.Cost.Basis(view, { itemID = id, name = name, vk = vk }) end
  local fl = A.Rate.Flags({ sold = it.soldQty, expired = it.expiredQty, closed = it.closed,
    depositLost = it.depositLost, depositBack = it.depositBack, gross = it.gross, cut = it.cut, cost = it.avgCost })
  it.sellThrough, it.lostDepositRate, it.stop, it.stopEn = fl.sellThrough, fl.lostDepositRate, fl.stop, fl.stopEn
  if RS.IsStop(it) then return RS.StopReason(it) end
  return nil
end

-- db, range, char, now, extra as for Query.Filter. opts: { valueOf(key) (a row is priced at its own key: the item id,
-- or a version's price key, Market.PriceKey), vendorOf(itemID, link),
-- classOf(itemID) -> classID, className(classID), priceFn, nameOf } (defaults: Market.ValueOf,
-- History.VendorPrice, StatsMore.ClassOf / ClassName, Sessions.DefaultPrice, the client's item name).
-- Returns { days, stop = { rows, lost, days (the RS.STOP_RANGE days) }, earners = { items, classes, net, ah = RS.AHTime, hourNet, perHour,
-- since }, drains = { expired, cancelled, fees, total, aging = RS.Aging }, changes }.
function RS.Compute(db, range, char, now, extra, opts)
  opts = opts or {}
  now = num(now) or time()
  local valueOf = opts.valueOf or defaultValue(now)
  local vendorOf = opts.vendorOf or defaultVendor
  local SM = A.StatsMore
  local classOf = opts.classOf or (SM and SM.ClassOf) or function() return nil end
  local className = opts.className or (SM and SM.ClassName) or function() return L["Unknown"] end

  local start = Q.StartOf(range, now)
  local stopT = type(range) == "table" and range.stop or now
  local view = A.Archive.View(db, start)
  local sales = Q.Filter(view.sales, range, char, now, extra)
  local fails = Q.Filter(view.failures, range, char, now, extra)
  local posts = Q.Filter(Q.PostingList(view, start), range, char, now, extra)
  local first = start
  if not first then
    first = stopT
    for _, list in ipairs({ sales, fails, posts }) do
      if list[1] and (list[1].t or stopT) < first then first = list[1].t end
    end
  end
  local R = { days = math.max(1, (stopT - first) / DAY) }
  local by = extras(view, sales, fails, posts)
  local items = Q.Items(db, range, char, now, extra)

  -- Stop posting over RS.STOP_RANGE, ranked by gold lost.
  local stopStart = Q.StartOf(RS.STOP_RANGE, now)
  local sby, sitems = by, items
  if range ~= RS.STOP_RANGE then
    local sview = A.Archive.View(db, stopStart)
    sby = extras(sview, Q.Filter(sview.sales, RS.STOP_RANGE, char, now, extra),
      Q.Filter(sview.failures, RS.STOP_RANGE, char, now, extra),
      Q.Filter(Q.PostingList(sview, stopStart), RS.STOP_RANGE, char, now, extra))
    sitems = Q.Items(db, RS.STOP_RANGE, char, now, extra)
  end
  local stop = { rows = {}, lost = 0, days = math.max(1, (now - stopStart) / DAY) }
  for _, it in ipairs(sitems) do
    if RS.IsStop(it) then
      local e = extrasOf(sby, it)
      local lost = (it.depositLost or 0) + e.fees
      local pkey = it.itemID and A.Market.PriceKey(it.itemID, it.vk) or it.vk
      local action, reason, V = RS.Action({ it = it, e = e, market = valueOf(pkey), vendor = vendorOf(it.itemID, it.link) })
      local row = { itemID = it.itemID, vk = it.vk, itemName = it.itemName, link = it.link, lost = lost, depositLost = it.depositLost or 0,
        fees = e.fees, sellThrough = it.sellThrough, lostDepositRate = it.lostDepositRate, flag = it.stop,
        soldQty = it.soldQty, expiredQty = it.expiredQty, cancelledQty = it.cancelledQty, net = it.net,
        action = action, label = RS.ACTIONS[action].label, reason = reason, weekly = round(lost / stop.days * 7),
        short = e.short, long = e.long, under = e.under, above = e.above, verdict = V }
      stop.rows[#stop.rows + 1] = row
      stop.lost = stop.lost + lost
    end
  end
  table.sort(stop.rows, function(a, b)
    if a.lost ~= b.lost then return a.lost > b.lost end
    return (a.itemName or "") < (b.itemName or "")
  end)
  R.stop = stop

  -- Best earners: net per item and per item class, net per AH hour.
  local E = { items = {}, classes = {}, net = 0 }
  local classes = {}
  for _, it in ipairs(items) do
    local net = it.net or 0
    E.net = E.net + net
    if (it.soldQty or 0) > 0 and net > 0 then
      E.items[#E.items + 1] = { itemID = it.itemID, vk = it.vk, itemName = it.itemName, link = it.link, net = net, profit = it.profit,
        soldQty = it.soldQty }
    end
    if (it.soldQty or 0) > 0 or (it.depositLost or 0) > 0 then
      local cid = it.itemID and classOf(it.itemID) or nil
      local k = cid or "?"
      local c = classes[k]
      if not c then
        c = { classID = cid, name = cid and className(cid) or L["Unknown"], net = 0, soldQty = 0, items = 0 }
        classes[k] = c; E.classes[#E.classes + 1] = c
      end
      c.net, c.soldQty, c.items = c.net + net, c.soldQty + (it.soldQty or 0), c.items + 1
    end
  end
  local function byNet(a, b)
    if a.net ~= b.net then return a.net > b.net end
    return (a.itemName or a.name or "") < (b.itemName or b.name or "")
  end
  table.sort(E.items, byNet)
  for i = #E.items, RS.TOP_EARNERS + 1, -1 do E.items[i] = nil end
  table.sort(E.classes, byNet)
  E.ah = RS.AHTime(db, range, char, now, extra)
  if E.ah.first then
    local from = E.ah.short and E.ah.first or start
    if E.ah.short then
      local T = Q.Totals(db, { start = from, stop = stopT }, char, now, extra)
      E.hourNet = T.gross - T.cut - T.depositLost - T.cancelFees
      E.since = E.ah.first
    else
      E.hourNet = E.net
    end
    if E.ah.seconds >= 60 then E.perHour = round(E.hourNet / E.ah.hours) end
  end
  R.earners = E

  -- Drains.
  local D = { expired = 0, cancelled = 0, fees = 0 }
  for _, f in ipairs(fails) do
    local lost = num(f.depositLost) or 0
    if f.kind == "cancelled" then D.cancelled = D.cancelled + lost else D.expired = D.expired + lost end
    local fee = num(f.fee)
    if fee and fee > 0 then D.fees = D.fees + fee end
  end
  D.total = D.expired + D.cancelled + D.fees
  D.aging = RS.Aging(db, char, now, extra, { valueOf = valueOf, priceFn = opts.priceFn, nameOf = opts.nameOf })
  R.drains = D

  -- What to change this week: the stop-posting rows' gold lost per week. Aged stock is a value, not a weekly
  -- figure, so it is a list of its own (R.aged), without bound units (they cannot go on the AH).
  local function byImpact(a, b)
    if a.impact ~= b.impact then return a.impact > b.impact end
    return (a.itemName or "") < (b.itemName or "")
  end
  local cand = {}
  for _, r in ipairs(stop.rows) do
    if r.weekly > 0 then
      cand[#cand + 1] = { kind = r.action, label = r.label, itemID = r.itemID, vk = r.vk, itemName = r.itemName, link = r.link,
        impact = r.weekly, perWeek = true, reason = r.reason }
    end
  end
  table.sort(cand, byImpact)
  R.changes = {}
  for i = 1, math.min(RS.TOP_CHANGES, #cand) do R.changes[i] = cand[i] end
  local aged = {}
  for _, r in ipairs(D.aging.rows) do
    local v = r.value or r.cost
    if v > 0 and not r.bound then
      aged[#aged + 1] = { kind = "aged", label = RS.ACTIONS.aged.label, itemID = r.itemID, vk = r.vk, itemName = r.itemName, link = r.link,
        impact = v, perWeek = false, reason = (r.value and L["%d held %d+ days (%s), worth %s"] or L["%d held %d+ days (%s), cost %s"]):format(r.qty, math.floor(r.age / DAY),
          r.sources, U.CoinsShort(v)) }
    end
  end
  table.sort(aged, byImpact)
  R.aged = {}
  for i = 1, math.min(RS.TOP_CHANGES, #aged) do R.aged[i] = aged[i] end
  return R
end

-- Compute for the UI: one value per data version and view (range, character, filters), rebuilt when the inventory
-- snapshot, the price data (History.Stamp: a scan, a recorded candle) or the hour moves (shared and read-only).
function RS.Cached(db, range, char, now, extra)
  local key = table.concat({ "rs", tostring(type(range) == "table" and range.start or range), tostring(char),
    tostring(extra and extra.search), tostring(extra and extra.realm), tostring(extra and extra.ah), tostring(extra and extra.faction),
    tostring(extra and extra.tagMatch) }, "|")
  local slot = A.Data.Memo(db, key, function() return {} end)
  local stamp = table.concat({ tostring(A.Inventory.Stamp()), tostring(A.History.Stamp()), tostring(math.floor(now / 3600)) }, "|")
  if slot.stamp ~= stamp then slot.stamp, slot.value = stamp, RS.Compute(db, range, char, now, extra) end
  return slot.value
end

-- Text of a change's impact: "1.2k/week" for a weekly saving, "1.2k" for stock value. coins formats the copper
-- (default Util.CoinsShort); the Stats section list passes Util.CoinsUnit, whose narrow cell has no room for copper.
function RS.ImpactText(c, coins)
  return (coins or U.CoinsShort)(c.impact) .. (c.perWeek and L["/week"] or "")
end

-- The one change a tile shows: the top weekly change, else the top aged stock; nil when there is neither.
function RS.Top(R)
  return R and (R.changes[1] or R.aged[1]) or nil
end

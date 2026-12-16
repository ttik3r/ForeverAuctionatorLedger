-- Sell chance and the Sniper buy list (AHL-32). Pure Lua; reads postings, sales and failures only. The one
-- engine for every sell chance: tooltip, verdict, post hint, Sniper, Plan, Capital and
-- Results read it.
--
-- Rate model (docs/research-next.md, "Sale rate and sell chance"):
--   exposure H = unit-days a unit of the item sat on the AH over the last WINDOW_DAYS days. Each sold unit counts
--     from the post to its sale; each unsold unit from the post until the posting was cancelled (a cancel is
--     exposure, not a failure), ended (its end time), ran out (the full duration) or now (still open). A posting
--     that sold out needs no end time; one with unsold units and no duration (imported) runs HORIZON_DURATION.
--   S = units sold from those postings; a sale without a posting (manual) counts nowhere. Postings with no
--     known outcome and those of ignored characters are left out: Auctionator imports, Journalator posts never
--     paired with a sale or failure (state "imported"), and posts marked sold with no sale linked to them (the
--     Journalator importer links a sale to its first matching posting only).
--   lambda0 = median S/H over the items with exposure (class median), else DEFAULT_RATE per day;
--   prior = PRIOR_DAYS days at lambda0, worth at most PRIOR_SALES sales (SC.Chance; FromCounts' maxPrior):
--   a0 = min(PRIOR_DAYS x lambda0, PRIOR_SALES), b0 = a0 / lambda0 (PRIOR_DAYS when lambda0 is 0), so shape
--   alpha = S + a0 (at least 0.5), rate beta = H + b0, shrunk rate lambda = alpha / beta;
--   chance(T hours) = 1 - (beta / (beta + T/24)) ^ alpha.
-- Horizon T: HORIZON_HOURS (24 h, the 24 h posting), unless a caller asks for other hours (the length picked in
-- the AH sell frame, the Plan's horizons). Every surface that prints a chance names its hours.
-- The cap keeps a fast-selling class (2 h postings that sell out give lambda0 of several units a day) from
-- reading every item with little or no exposure of its own as a sure sale.
-- A sample under SMALL_SAMPLE sold units uses the lower 80% bound of the rate (10th percentile of the
-- gamma, Wilson-Hilferty approximation): chance = 1 - exp(-lambdaLow x T/24). Posting price tiers and
-- the queue ahead of a listing of yours are not modelled (the AH scan data they need is not recorded).
-- Confidence badge: inferred (no postings: the prior only), stale (last activity over 3 days ago),
-- low (under 3 sold or under 2 hours listed), high (10+ sold and 24+ hours listed), else medium.
-- Scan prior (AHL-222): an item with enough of Auctionator's scans stored (Recorder/ScanDiff, ScanDiff.Get) uses
-- its scan turnover per unit-day as lambda0, still capped at PRIOR_SALES; the chance then carries `speed` (the
-- ScanDiff entry) and, with no postings of yours, scanOnly = true and the "inferred" badge.
-- The scans' chance (SC.ScanChance): a unit posted at or under the lowest is first in the queue, so it sells when the
-- market clears a unit. The market clears w x DealMath.MARKET_SHARE x prior x listed units a day (listed: the newest
-- scan's units, at least 1; w = pairs / ScanDiff.HIGH_PAIRS, at most 1, so a speed read from few scans counts less),
-- chance = DealMath.Sold(that, T/24, 1, listed), the Plan's model of one unit, at most SCAN_CAP (the scans see
-- expiries and cancels as units cleared). None when the newest scan is over SCAN_FRESH_DAYS old: the listing it
-- counted may be gone.
--   No postings of yours: the chance is the scans' (else the one-sale prior above).
--   Under SMALL_SAMPLE sold: your chance (the prior above, lower bound) and the scans' blend, yours weighted
--   closed / (closed + DealMath.OWN_K), as the Plan weighs your own chance against the market's; each unsold
--   posting pulls it toward yours. SMALL_SAMPLE sold or more: your chance alone.
-- No data yet (FAL-558): with no postings of yours and no scan prior (confidence "inferred", not scanOnly) the chance
-- is the one-sale prior at lambda0, the same number for every such item and no statement about this one. The result
-- carries noData = true; every surface that prints a chance says SC.NO_DATA ("no data yet") instead, while the callers
-- that compute with it (the verdict's deposit loss, Capital's break-even, the Sniper's score) keep the number.
-- A random-suffix version reads the item's scan ring scaled to its share of the units listed (SC.VersionShare).
-- Where the scans give the chance, lambda and lambdaLow are the rate it implies (-ln(1 - chance) / T per unit-day),
-- so Stats' Rate and Capital's days to sell read the same number. A one-sale prior read through the lower bound gave
-- about a tenth of the prior (6% for a steady seller with 1401 listed).
local A = AHLedger
local L = A.L
local SC = {}
A.SellChance = SC

SC.NO_DATA = L["no data yet"]
SC.WINDOW_DAYS = 30
SC.PRIOR_DAYS = 4
SC.PRIOR_SALES = 1         -- the most sales the prior may stand for
SC.DEFAULT_RATE = 0.25      -- units per unit-day when no item has exposure yet
SC.HORIZON_DURATION = 3     -- the 24 h posting: the sell chance horizon (deposits priced with a chance use it too),
                            -- and the end of unsold units on a posting without a duration or end (imports)
SC.HORIZON_HOURS = 24       -- = HORIZON_DURATION's hours (DH below)
SC.SMALL_SAMPLE = 10
SC.SCAN_CAP = 0.9          -- the most the scans' chance reads (SC.ScanChance)
SC.SCAN_FRESH_DAYS = 2     -- a newest scan older than this gives no scans' chance
SC.STALE_DAYS = 3
SC.LOW_SOLD, SC.LOW_HOURS = 3, 2
SC.HIGH_SOLD, SC.HIGH_HOURS = 10, 24
local Z10 = -1.2815515655446004 -- normal quantile of 10% (lower end of an 80% interval)

local DH = { [1] = 2, [2] = 8, [3] = 24 }

local function median(list)
  if #list == 0 then return nil end
  table.sort(list)
  local n = #list
  if n % 2 == 1 then return list[(n + 1) / 2] end
  return (list[n / 2] + list[n / 2 + 1]) / 2
end

-- Sales and failures by posting id: { soldBy = { [postingId] = { q (units), qt (sum of units x sale time),
-- lastT } }, failBy (failure record) }. sales, failures: record arrays.
function SC.Outcomes(sales, failures)
  local soldBy, failBy = {}, {}
  for _, s in ipairs(sales or {}) do
    local pid = s.postingId
    if pid and (s.qty or 0) > 0 then
      local e = soldBy[pid]
      if not e then e = { q = 0, qt = 0, lastT = 0 }; soldBy[pid] = e end
      e.q, e.qt = e.q + s.qty, e.qt + s.qty * (s.t or 0)
      if (s.t or 0) > e.lastT then e.lastT = s.t end
    end
  end
  for _, f in ipairs(failures or {}) do
    if f.postingId then failBy[f.postingId] = f end
  end
  return { soldBy = soldBy, failBy = failBy }
end

-- Exposure of one posting (the model above), nil without a quantity or post time or without a known outcome
-- (state "imported", or "sold" with no sale linked): { sold (units, at most qty),
-- qty, unitDays, days (how long it was up), lastT (post or last sale), closed (sold out, cancelled, ended or ran
-- out; an open posting is still exposed until now) }. o: SC.Outcomes.
function SC.Exposure(p, o, now)
  local q, t0 = p.qty or 0, p.t
  if not (q > 0 and t0) then return nil end
  local s = o.soldBy[p.id]
  if p.state == "imported" or (p.state == "sold" and not s) then return nil end
  local sold, soldSecs, lastT = 0, 0, t0
  if s then
    sold, soldSecs = s.q, math.max(0, s.qt - s.q * t0)
    if sold > q then soldSecs, sold = soldSecs * q / sold, q end
    lastT = math.max(t0, s.lastT)
  end
  local unsold = q - sold
  local stop, closed = lastT, true
  if unsold > 0 then
    local tMax = t0 + (DH[p.duration] or DH[SC.HORIZON_DURATION]) * 3600
    local fail = o.failBy[p.id]
    if fail and fail.kind == "cancelled" and fail.t then stop = math.min(fail.t, tMax)
    elseif p.state == "open" then stop, closed = math.min(now, tMax), false
    else stop = math.min(p.endT or tMax, tMax) end
    stop = math.max(t0, stop)
  end
  return { sold = sold, qty = q, unitDays = (soldSecs + unsold * (stop - t0)) / 86400,
    days = (math.max(stop, lastT) - t0) / 86400, closed = closed, lastT = lastT }
end

-- SC.Outcomes of a view's sales and failures, kept for the trade version (Data.TradeMemo, as Query.PostingList):
-- a build per AH and a build in the next minute reuse it. Shared: read-only.
local function outcomesOf(view)
  return A.Data.TradeMemo(view, "scOutcomes", function(v) return SC.Outcomes(v.sales, v.failures) end)
end

-- Calls fn(p, x, itemID, name, vk) for every posting of the window (SC.Exposure x, the filters above). ah: nil =
-- every posting; "blackwater" = postings made at a Blackwater AH only; "faction" = the others (untagged
-- postings, recorded before the AH kind was stored, count as faction). vk: the version the posting lists (p.vk, nil for
-- the item itself; a random-suffix version is an item of its own, FAL-540).
function SC.Each(db, now, ah, fn)
  local U, Q = A.Util, A.Query
  local bw = ah == "blackwater"
  local startT = now - SC.WINDOW_DAYS * 86400
  local view = A.Archive.View(db, startT)
  local o = outcomesOf(view)
  for _, p in ipairs(Q.PostingList(view, startT)) do
    if (p.t or 0) >= startT and (not ah or (p.ah == "blackwater") == bw) and not Q.IsIgnored(p.char) then
      local x = SC.Exposure(p, o, now)
      if x then
        local id = p.itemID or U.ItemIDFromLink(p.link)
        fn(p, x, id, not id and (p.itemName or U.NameFromLink(p.link)) or nil, p.vk)
      end
    end
  end
end

-- The parts of SC.Build(db, now, ah) that every AH shares, as steps (fn()) for a caller that spreads its work over
-- frames (DEDeals' walk): the window's posting list (Query.PostingListSteps, three steps), then the outcomes, both kept
-- for the trade version. A build after them is the pass over the postings only.
function SC.Steps(db, now)
  db = db or A.DB.Get()
  local startT = now - SC.WINDOW_DAYS * 86400
  local steps = A.Query.PostingListSteps(A.Archive.View(db, startT), startT)
  steps[#steps + 1] = function() outcomesOf(A.Archive.View(db, startT)) end
  return steps
end

-- Adds exposure x to the summary e ({ sold, unitDays, hours, posts, closed (postings sold out, cancelled or ended),
-- lastT }; created when nil); returns e.
function SC.Add(e, x)
  if not e then e = { sold = 0, unitDays = 0, hours = 0, posts = 0, closed = 0, lastT = 0 } end
  e.sold = e.sold + x.sold
  e.unitDays = e.unitDays + x.unitDays
  e.hours = e.hours + x.days * 24
  e.posts = e.posts + 1
  if x.closed then e.closed = e.closed + 1 end
  if x.lastT > e.lastT then e.lastT = x.lastT end
  return e
end

-- One pass over the window: { byItem = { [vk or itemID] = summary (SC.Add): a version's postings sit under its vk, the
-- item's own under its id }, byName (postings with no item id),
-- lambda0, speeds (ScanDiff.Speeds at that AH, or at the open one for ah nil; nil without scans) }. Cached per ah
-- and trade version, to the minute (and the open AH and stored scans, for the speeds).
local cache = {}

function SC.Build(db, now, ah)
  now = now or time()
  db = db or A.DB.Get()
  local slot = ah or "all"
  local SD = A.ScanDiff
  local open, sdv = ah or A.Util.AH(), SD and SD.version
  local c = cache[slot]
  if c and c.db == db and c.ver == A.Data.tradeVersion and c.now == math.floor(now / 60) and c.open == open
    and c.sdv == sdv then return c.v end
  local byItem, byName = {}, {}
  SC.Each(db, now, ah, function(_, x, id, name, vk)
    if id then
      local k = vk or id
      byItem[k] = SC.Add(byItem[k], x)
    elseif name then byName[name] = SC.Add(byName[name], x) end
  end)
  local rates = {}
  for _, map in ipairs({ byItem, byName }) do
    for _, e in pairs(map) do
      if e.unitDays > 0 then rates[#rates + 1] = e.sold / e.unitDays end
    end
  end
  local v = { byItem = byItem, byName = byName, lambda0 = median(rates) or SC.DEFAULT_RATE,
    speeds = SD and SD.Speeds(db, ah, now) }
  cache[slot] = { db = db, ver = A.Data.tradeVersion, now = math.floor(now / 60), open = open, sdv = sdv, v = v }
  return v
end

-- 10th percentile of Gamma(shape, rate): Wilson-Hilferty.
local function gammaLow(shape, rate)
  local c = 1 / (9 * shape)
  local x = 1 - c + Z10 * math.sqrt(c)
  if x < 0 then x = 0 end
  return shape / rate * x * x * x
end

-- Confidence badge of an exposure summary { sold, hours, posts, lastT } (nil = no postings). staleDays: the
-- stale window (default SC.STALE_DAYS).
function SC.Confidence(e, now, staleDays)
  if not e or e.posts == 0 then return "inferred" end
  if now - e.lastT > (staleDays or SC.STALE_DAYS) * 86400 then return "stale" end
  if e.sold < SC.LOW_SOLD or e.hours < SC.LOW_HOURS then return "low" end
  if e.sold >= SC.HIGH_SOLD and e.hours >= SC.HIGH_HOURS then return "high" end
  return "medium"
end

-- The warning a confidence deserves on a chance, in English for the API: "low confidence", "stale", "inferred" (the
-- prior came from AH scans only: scanOnly) or nil. Badge is the same in the player's language.
function SC.BadgeCode(confidence, scanOnly)
  if confidence == "low" then return "low confidence" end
  if confidence == "stale" then return "stale" end
  if confidence == "inferred" and scanOnly then return "inferred" end
  return nil
end
local BADGE_TEXT = { ["low confidence"] = L["low confidence"], stale = L["stale"], inferred = L["inferred"] }
function SC.Badge(confidence, scanOnly) return BADGE_TEXT[SC.BadgeCode(confidence, scanOnly) or ""] end

-- The shrunk chance of S units sold over H unit-days with prior rate lambda0, within `hours`; maxPrior (optional)
-- caps the sales the prior stands for: { chance (the lower bound under SMALL_SAMPLE sold), point, lambda,
-- lambdaLow, small }.
function SC.FromCounts(S, H, lambda0, hours, maxPrior)
  local T = (hours or SC.HORIZON_HOURS) / 24
  local a0 = SC.PRIOR_DAYS * lambda0
  if maxPrior and a0 > maxPrior then a0 = maxPrior end
  local alpha = math.max(0.5, S + a0)
  local beta = H + (lambda0 > 0 and a0 / lambda0 or SC.PRIOR_DAYS)
  local point = 1 - (beta / (beta + T)) ^ alpha
  local lambdaLow = gammaLow(alpha, beta)
  local small = S < SC.SMALL_SAMPLE
  local chance = point
  if small then chance = math.min(point, 1 - math.exp(-lambdaLow * T)) end
  return { chance = chance, point = point, lambda = alpha / beta, lambdaLow = lambdaLow, small = small }
end

-- Chance info of an exposure summary e (SC.Add; nil = no postings, the prior only) within `hours`: FromCounts
-- plus sold, unitDays, hours (listed), posts, closed, ageDays (since the last posting or sale, nil without data),
-- confidence, horizon (= hours asked), text.
function SC.FromSummary(e, lambda0, hours, now)
  local S, H = e and e.sold or 0, e and e.unitDays or 0
  local r = SC.FromCounts(S, H, lambda0, hours, SC.PRIOR_SALES)
  local conf = SC.Confidence(e, now)
  r.sold, r.unitDays, r.hours, r.posts = S, H, e and e.hours or 0, e and e.posts or 0
  r.closed = e and e.closed or 0
  r.ageDays = e and e.lastT > 0 and (now - e.lastT) / 86400 or nil
  r.confidence, r.horizon = conf, hours
  if conf == "inferred" then
    r.text = L["inferred, no sales of yours"]
  else
    r.text = L["%d sold, %.0fh posted, last activity %.0fd ago"]:format( S, r.hours, r.ageDays or 0)
  end
  return r
end

-- The share of an item's units listed that one random-suffix version holds. Auctionator files every listing under its
-- version's key and under the item's own, so the item's units on a day are the sum of its versions': the version's
-- units over the item's on the newest day Auctionator has a price for the item (a version it knows of with no price
-- that day holds none). Else (no history for the version, or none for the item): 1 over the versions seen, the
-- version itself and every other version of the item with postings in the build.
function SC.VersionShare(itemID, vk, b)
  local H = A.History
  local key = tostring(itemID)
  local day = H and H.LastDay(key)
  if day and H.Has(vk) then
    local total, mine = H.AvailableOn(key, day), H.AvailableOn(vk, day) or 0
    if total and total > 0 then return math.min(1, mine / total) end
  end
  local n, prefix = 1, "gr:" .. itemID .. ":"
  for k in pairs(b.byItem) do
    if k ~= vk and type(k) == "string" and k:sub(1, #prefix) == prefix then n = n + 1 end
  end
  return 1 / n
end

-- The item's scan speed read for one version: the same turnover (the part of the listed units that clears), over its
-- share of the units listed. Kept per build.
local function versionSpeed(itemID, vk, speed, b)
  local shares = b.shares
  if not shares then shares = {}; b.shares = shares end
  local v = shares[vk]
  if not v or v.of ~= speed then
    local copy = {}
    for k, x in pairs(speed) do copy[k] = x end
    copy.listed = (speed.listed or 0) * SC.VersionShare(itemID, vk, b)
    v = { of = speed, speed = copy }
    shares[vk] = v
  end
  return v.speed
end

-- Chance info of an item (SC.FromSummary): the postings of its id plus those of its name that carry no id.
-- itemID nil (and no name) = the prior only. opts: { db, now, hours (default HORIZON_HOURS), ah (see Each), name, vk,
-- build (a Build result) }. vk: the item's version key; a random-suffix version counts only its own postings and
-- outcomes, and the item itself (no vk) none of a version's. Adds speed (the item's entry in the Build's speeds, nil
-- without scans; scans are kept per item id, so a version reads the item's with its share of the units listed,
-- SC.VersionShare), scanOnly and noData (the header).
function SC.Chance(itemID, opts)
  opts = opts or {}
  local now = opts.now or time()
  local b = opts.build or SC.Build(opts.db, now, opts.ah)
  local vk = opts.vk
  local e = itemID and b.byItem[vk or itemID]
  local n = opts.name and b.byName[opts.name]
  if e and n then
    e = { sold = e.sold + n.sold, unitDays = e.unitDays + n.unitDays, hours = e.hours + n.hours,
      posts = e.posts + n.posts, closed = e.closed + n.closed, lastT = math.max(e.lastT, n.lastT) }
  end
  local speed = itemID and b.speeds and b.speeds[itemID]
  if speed and vk then speed = versionSpeed(itemID, vk, speed, b) end
  local prior = speed and speed.prior
  local hours = opts.hours or SC.HORIZON_HOURS
  local r = SC.FromSummary(e or n, prior or b.lambda0, hours, now)
  r.speed = speed
  if prior and r.confidence == "inferred" then
    r.scanOnly = true
    r.text = L["inferred from %d AH scans, no sales of yours"]:format( speed.pairs + 1)
  end
  local scan = prior and r.sold < SC.SMALL_SAMPLE and SC.ScanChance(speed, hours, now)
  if scan then
    if r.confidence == "inferred" then
      r.chance = scan
    else
      local w = r.closed / (r.closed + A.DealMath.OWN_K)
      r.ownChance = r.chance
      r.chance = w * r.chance + (1 - w) * scan
    end
    r.point = r.chance
    r.lambda = -math.log(1 - r.chance) / (hours / 24)
    r.lambdaLow = r.lambda
  end
  if r.confidence == "inferred" and not r.scanOnly then r.noData = true end
  return r
end

-- The chance that one unit posted at or under the lowest sells within `hours` (default HORIZON_HOURS), from a scan
-- speed s ({ prior, listed, pairs, lastT }; ScanDiff.Speeds) alone: see the header. nil when its newest scan is over
-- SCAN_FRESH_DAYS old at `now`.
function SC.ScanChance(s, hours, now)
  if not s.lastT or (now or time()) - s.lastT > SC.SCAN_FRESH_DAYS * 86400 then return nil end
  local DM = A.DealMath
  local listed = s.listed or 0
  local w = math.min(1, (s.pairs or 0) / A.ScanDiff.HIGH_PAIRS)
  local p = DM.Sold(w * DM.MARKET_SHARE * s.prior * math.max(listed, 1), (hours or SC.HORIZON_HOURS) / 24, 1, listed)
  return math.min(SC.SCAN_CAP, p)
end


-- Buy list. hits: Sniper hits ({ itemID, vk, unitPrice, qty, estProfitUnit, commodity, buyout, ... }). Returns
-- { rows, picked, spent, expected, budget }. Every row is a copy of its hit plus: chance, horizon (hours),
-- confidence, confText, noData (SC.Chance's), score (estProfitUnit x chance, per unit), units, cost, expected (score x
-- units; 0 for a no-data listing), flipROI and flipN (realised flips of the item, Flips.ItemROI), rank (1.. for the listings that fit the budget,
-- in order; others get 1000 + their order), inBudget. Order: the listings with a chance behind them first, the
-- no-data ones (the same one-sale prior for every item, not a chance) after them; then score (best first), then
-- realised flip ROI, then the cheaper unit price. A no-data listing still ranks and buys with what the budget leaves,
-- keeps its score (the Plan's buy actions read it) and counts nothing in the `expected` profit. Listings with
-- no profit after the AH cut (score <= 0) never rank. A single
-- auction takes its whole quantity or nothing; a commodity takes as many units as the budget allows.
-- opts: { budget (copper; nil = no limit), db, now, hours, ah (see Build), build,
--   roi = fn(itemID, vk) -> { avgROI, flips } | nil,
--   room = fn(itemID) -> units you may still buy (the Sniper's stock cap) | nil (no cap). A commodity takes at most
--   the room left, a single auction only when its whole quantity fits; rows filled earlier use the room up; a row
--   the room cut short gets capped = true. }
function SC.BuyList(hits, opts)
  opts = opts or {}
  local now = opts.now or time()
  local build = opts.build or SC.Build(opts.db, now, opts.ah)
  local chances, rois = {}, {}
  local rows = {}
  for _, h in ipairs(hits or {}) do
    if type(h) == "table" and h.itemID and h.unitPrice then
      local k = h.vk or h.itemID -- a random-suffix version is an item of its own (FAL-540)
      local c = chances[k]
      if not c then c = SC.Chance(h.itemID, { build = build, now = now, hours = opts.hours, vk = h.vk }); chances[k] = c end
      local roi = rois[k]
      if roi == nil then
        local ok, v = false, nil
        if opts.roi then ok, v = pcall(opts.roi, h.itemID, h.vk) end
        roi = ok and v or false
        rois[k] = roi
      end
      local r = {}
      for k, v in pairs(h) do r[k] = v end
      r.chance, r.horizon, r.confidence, r.confText, r.noData = c.chance, c.horizon, c.confidence, c.text, c.noData
      r.score = (h.estProfitUnit or 0) * c.chance
      r.flipROI = roi and roi.avgROI or nil
      r.flipN = roi and roi.flips or nil
      rows[#rows + 1] = r
    end
  end
  table.sort(rows, function(a, b)
    if (a.noData or false) ~= (b.noData or false) then return not a.noData end
    if a.score ~= b.score then return a.score > b.score end
    local ra, rb = a.flipROI or -math.huge, b.flipROI or -math.huge
    if ra ~= rb then return ra > rb end
    if a.unitPrice ~= b.unitPrice then return a.unitPrice < b.unitPrice end
    return (a.auctionID or 0) < (b.auctionID or 0)
  end)
  local remaining = opts.budget or math.huge
  local roomLeft = {}
  local function roomOf(r)
    if not opts.room then return math.huge end
    local left = roomLeft[r.itemID]
    if left == nil then left = opts.room(r.itemID) or math.huge; roomLeft[r.itemID] = left end
    return left
  end
  local spent, expected, picked = 0, 0, 0
  local late = 1000
  local out = {}
  for _, r in ipairs(rows) do
    local units = 0
    r.capped = nil
    if r.score > 0 then
      local qty = r.qty or 1
      local room = roomOf(r)
      if room < qty then r.capped = true end -- the stock cap, not the budget, keeps units out
      if r.commodity then
        units = math.min(qty, room, math.floor(remaining / r.unitPrice))
      elseif qty <= room and (r.buyout or r.unitPrice * qty) <= remaining then
        units = qty
      end
    end
    if units >= 1 then
      r.units = units
      r.cost = (r.commodity or not r.buyout) and r.unitPrice * units or r.buyout
      r.expected = r.noData and 0 or r.score * units
      remaining = remaining - r.cost
      if opts.room then roomLeft[r.itemID] = roomOf(r) - units end
      spent, expected, picked = spent + r.cost, expected + r.expected, picked + 1
      r.rank, r.inBudget = picked, true
    else
      r.units, r.cost, r.expected = 0, 0, 0
      late = late + 1
      r.rank, r.inBudget = late, false
    end
    out[#out + 1] = r
  end
  return { rows = out, picked = picked, spent = spent, expected = expected, budget = opts.budget }
end

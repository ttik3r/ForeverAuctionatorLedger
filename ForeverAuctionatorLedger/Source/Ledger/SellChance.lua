-- Sell chance and the Sniper buy list (AHL-32). Pure Lua; reads postings, sales and failures only.
--
-- Rate model (docs/research-next.md, "Sale rate and sell chance"):
--   exposure H = unit-days a unit of the item sat on the AH over the last WINDOW_DAYS days: each posting
--     counts qty x days from the post until it sold out, was cancelled (a cancel is exposure, not a
--     failure), ran out (the full duration) or now (still open);
--   S = units sold from those postings; a sale without a posting (imports, manual) counts nowhere.
--   lambda0 = median S/H over the items with exposure (class median), else DEFAULT_RATE per day;
--   prior = PRIOR_DAYS days at lambda0, worth at most PRIOR_SALES sales (SC.Chance; FromCounts' maxPrior):
--   a0 = min(PRIOR_DAYS x lambda0, PRIOR_SALES), b0 = a0 / lambda0 (PRIOR_DAYS when lambda0 is 0), so shape
--   alpha = S + a0 (at least 0.5), rate beta = H + b0, shrunk rate lambda = alpha / beta;
--   chance(T hours) = 1 - (beta / (beta + T/24)) ^ alpha.
-- The cap keeps a fast-selling class (2 h postings that sell out give lambda0 of several units a day) from
-- reading every item with little or no exposure of its own as a sure sale. Price advice (PriceCurve) passes no
-- cap: its prior is already the item's own rate.
-- A sample under SMALL_SAMPLE sold units uses the lower 80% bound of the rate (10th percentile of the
-- gamma, Wilson-Hilferty approximation): chance = 1 - exp(-lambdaLow x T/24). Posting price tiers and
-- the queue ahead of a listing are not modelled (the AH scan data they need is not recorded).
-- Confidence badge: inferred (no postings: the prior only), stale (last activity over 3 days ago),
-- low (under 3 sold or under 2 hours listed), high (10+ sold and 24+ hours listed), else medium.
local A = AHLedger
local SC = {}
A.SellChance = SC

SC.WINDOW_DAYS = 30
SC.PRIOR_DAYS = 4
SC.PRIOR_SALES = 1         -- the most sales the prior may stand for
SC.DEFAULT_RATE = 0.25      -- units per unit-day when no item has exposure yet
SC.TARGET_HOURS = 48        -- the chance asked for: sells within this long
SC.SMALL_SAMPLE = 10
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

-- Sales and failures by posting id: { soldBy (units), lastSaleBy (time of the last sale), failBy (failure
-- record) }. sales, failures: record arrays.
function SC.Outcomes(sales, failures)
  local soldBy, lastSaleBy, failBy = {}, {}, {}
  for _, s in ipairs(sales or {}) do
    local pid = s.postingId
    if pid then
      soldBy[pid] = (soldBy[pid] or 0) + (s.qty or 0)
      if (s.t or 0) > (lastSaleBy[pid] or 0) then lastSaleBy[pid] = s.t end
    end
  end
  for _, f in ipairs(failures or {}) do
    if f.postingId then failBy[f.postingId] = f end
  end
  return { soldBy = soldBy, lastSaleBy = lastSaleBy, failBy = failBy }
end

-- Exposure of one posting (the model above), nil without a known duration, quantity or time:
-- { sold (units, at most qty), qty, days (how long it was up), lastT (post or last sale), closed (sold out,
-- failed, expired or lost; an open posting is still exposed until now) }. o: SC.Outcomes.
function SC.Exposure(p, o, now)
  local hours = DH[p.duration]
  local q = p.qty or 0
  if not (hours and q > 0 and p.t) then return nil end
  local pid = p.id
  local t0, tMax = p.t, p.t + hours * 3600
  local sold = o.soldBy[pid] or 0
  local fail = o.failBy[pid]
  local endT, closed = nil, true
  if sold >= q and o.lastSaleBy[pid] then endT = o.lastSaleBy[pid]
  elseif fail and fail.kind == "cancelled" then endT = fail.t
  elseif fail or p.state == "expired" or p.state == "lost" then endT = tMax
  else endT, closed = math.min(now, tMax), false end
  endT = math.max(t0, math.min(endT or tMax, tMax))
  return { sold = math.min(sold, q), qty = q, days = (endT - t0) / 86400, closed = closed,
    lastT = math.max(t0, o.lastSaleBy[pid] or 0) }
end

-- One pass over the window: { byItem = { [itemID] = { sold, unitDays, hours, posts, lastT } }, lambda0 }.
-- ah: nil = every posting; "blackwater" = postings made at a Blackwater AH only; "faction" = the others
-- (untagged postings, recorded before the AH kind was stored, count as faction). Cached per ah.
local cache = {}

function SC.Build(db, now, ah)
  now = now or time()
  db = db or A.DB.Get()
  local slot = ah or "all"
  local c = cache[slot]
  if c and c.db == db and c.ver == A.Data.version and c.now == math.floor(now / 60) then return c.v end
  local bw = ah == "blackwater"
  local startT = now - SC.WINDOW_DAYS * 86400
  local o = SC.Outcomes(db.sales, db.failures)
  local byItem = {}
  for pid, p in pairs(db.postings or {}) do
    local id = p.itemID or A.Util.ItemIDFromLink(p.link)
    if id and (p.t or 0) >= startT and (not ah or (p.ah == "blackwater") == bw) then
      if not p.id then p = setmetatable({ id = pid }, { __index = p }) end
      local x = SC.Exposure(p, o, now)
      if x then
        local e = byItem[id]
        if not e then e = { sold = 0, unitDays = 0, hours = 0, posts = 0, lastT = 0 }; byItem[id] = e end
        e.sold = e.sold + x.sold
        e.unitDays = e.unitDays + x.qty * x.days
        e.hours = e.hours + x.days * 24
        e.posts = e.posts + 1
        e.lastT = math.max(e.lastT, x.lastT)
      end
    end
  end
  local rates = {}
  for _, e in pairs(byItem) do
    if e.unitDays > 0 then rates[#rates + 1] = e.sold / e.unitDays end
  end
  local v = { byItem = byItem, lambda0 = median(rates) or SC.DEFAULT_RATE }
  cache[slot] = { db = db, ver = A.Data.version, now = math.floor(now / 60), v = v }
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

-- The shrunk chance of S units sold over H unit-days with prior rate lambda0, within `hours`; maxPrior (optional)
-- caps the sales the prior stands for: { chance (the lower bound under SMALL_SAMPLE sold), point, lambda,
-- lambdaLow, small }.
function SC.FromCounts(S, H, lambda0, hours, maxPrior)
  local T = (hours or SC.TARGET_HOURS) / 24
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

-- Chance info of an item: { chance (0..1, what the ranking uses), point, lambda (per unit-day, shrunk),
-- lambdaLow, sold, hours, posts, ageDays (since the last posting or sale, nil without data), confidence,
-- small, text }. opts: { db, now, hours (target), ah (see Build), build (a Build result, tests) }.
function SC.Chance(itemID, opts)
  opts = opts or {}
  local now = opts.now or time()
  local b = opts.build or SC.Build(opts.db, now, opts.ah)
  local e = itemID and b.byItem[itemID]
  local S, H = e and e.sold or 0, e and e.unitDays or 0
  local r = SC.FromCounts(S, H, b.lambda0, opts.hours, SC.PRIOR_SALES)
  local conf = SC.Confidence(e, now)
  r.sold, r.hours, r.posts = S, e and e.hours or 0, e and e.posts or 0
  r.ageDays = e and e.lastT > 0 and (now - e.lastT) / 86400 or nil
  r.confidence = conf
  if conf == "inferred" then
    r.text = "inferred, no sales of yours"
  else
    r.text = string.format("%d sold, %.0f h listed, last activity %.0f d ago", S, r.hours, r.ageDays or 0)
  end
  return r
end

-- Buy list. hits: Sniper hits ({ itemID, unitPrice, qty, estProfitUnit, commodity, buyout, ... }). Returns
-- { rows, picked, spent, expected, budget }. Every row is a copy of its hit plus: chance, confidence,
-- confText, score (estProfitUnit x chance, per unit), units, cost, expected (score x units), flipROI and
-- flipN (realised flips of the item, Flips.ItemROI), rank (1.. for the listings that fit the budget, in
-- order; others get 1000 + their order), inBudget. Order: score (best first), then realised flip ROI, then
-- the cheaper unit price. Listings with no profit after the AH cut (score <= 0) never rank. A single
-- auction takes its whole quantity or nothing; a commodity takes as many units as the budget allows.
-- opts: { budget (copper; nil = no limit), db, now, hours, ah (see Build), build,
--   roi = fn(itemID) -> { avgROI, flips } | nil,
--   room = fn(itemID) -> units you may still buy (the Sniper's stock cap) | nil (no cap). A commodity takes at most
--   the room left, a single auction only when its whole quantity fits; rows filled earlier use the room up.
--   Disenchant and vendor hits (h.purpose) are never capped; a row the room cut short gets capped = true. }
function SC.BuyList(hits, opts)
  opts = opts or {}
  local now = opts.now or time()
  local build = opts.build or SC.Build(opts.db, now, opts.ah)
  local chances, rois = {}, {}
  local rows = {}
  for _, h in ipairs(hits or {}) do
    if type(h) == "table" and h.itemID and h.unitPrice then
      local c = chances[h.itemID]
      if not c then c = SC.Chance(h.itemID, { build = build, now = now, hours = opts.hours }); chances[h.itemID] = c end
      local roi = rois[h.itemID]
      if roi == nil then
        local ok, v = false, nil
        if opts.roi then ok, v = pcall(opts.roi, h.itemID) end
        roi = ok and v or false
        rois[h.itemID] = roi
      end
      local r = {}
      for k, v in pairs(h) do r[k] = v end
      r.chance, r.confidence, r.confText = c.chance, c.confidence, c.text
      r.score = (h.estProfitUnit or 0) * c.chance
      r.flipROI = roi and roi.avgROI or nil
      r.flipN = roi and roi.flips or nil
      rows[#rows + 1] = r
    end
  end
  table.sort(rows, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    local ra, rb = a.flipROI or -math.huge, b.flipROI or -math.huge
    if ra ~= rb then return ra > rb end
    if a.unitPrice ~= b.unitPrice then return a.unitPrice < b.unitPrice end
    return (a.auctionID or 0) < (b.auctionID or 0)
  end)
  local remaining = opts.budget or math.huge
  local roomLeft = {}
  local function roomOf(r)
    if not opts.room or r.purpose then return math.huge end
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
      r.expected = r.score * units
      remaining = remaining - r.cost
      if opts.room and not r.purpose then roomLeft[r.itemID] = roomOf(r) - units end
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

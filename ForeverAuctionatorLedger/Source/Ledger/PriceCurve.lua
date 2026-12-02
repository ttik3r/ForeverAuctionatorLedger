-- Price advice from your own outcomes (AHL-79). Pure Lua: reads postings, sales and failures only; the market
-- price now, the deposit and the cut are passed in.
-- Price curve: every closed posting of the last PC.WINDOW_DAYS days (sold out, expired, cancelled or lost) that
-- recorded the market price at post time (posting.mkt) falls in a band by ratio = posted unit price / mkt:
-- 90% or less, under 100%, 100-110%, over 110% (PC.Band). Per item and band the exposure and units sold feed
-- SellChance's model (SC.Exposure, SC.FromCounts: gamma prior of SC.PRIOR_DAYS days, lower bound under
-- SC.SMALL_SAMPLE sold, SC.Confidence badge but stale only after PC.STALE_DAYS). The prior rate of an item's band is shrunk step by step: the
-- band over all items starts from SellChance's lambda0, the item's class band shrinks to that, the subclass
-- band to the class one, the item to the subclass one; each step is (sold + PRIOR_DAYS x parent) /
-- (unit-days + PRIOR_DAYS), so thin levels stay near their parent. The rate is pooled over durations (the
-- exposure already counts the time listed); the chance is asked for the chosen duration's hours.
-- Advice (PC.Advise): price points at the market price now, one undercut step (PC.UNDERCUT) under it and, when
-- it is another band, your best band at your own mean ratio there. Each point: chance to sell within the
-- duration and the expected net per unit of that posting, Verdict.PostingNet = chance x (price - cut) -
-- (1 - chance) x deposit. The best net is marked. Nothing below the gate: PC.MIN_UNITS closed units of the item
-- with a market at post time.
-- Undercut regret (PC.Regret): sales and expiries in the range by their posting's price vs mkt, under market
-- (ratio < 1) against at or above. Sell-through = sold / (sold + expired) units (cancels are no failures). The
-- under-market sales gave up (mkt - unit) x qty; the share that would have sold at market anyway is
-- min(1, sell-through at or above / under), so givenUp = gap x share and likely = sales x share. Shown only
-- with PC.REGRET_MIN_POSTS resolved postings on each side.
local A = AHLedger
local PC = {}
A.PriceCurve = PC

PC.WINDOW_DAYS = 90
PC.UNDERCUT = 0.05        -- one undercut step under the market price
PC.MIN_UNITS = 3          -- closed units of the item with a market at post time before advice shows
PC.STALE_DAYS = 30        -- a band's confidence turns stale after this long without a posting or sale in it
PC.REGRET_MIN_POSTS = 5   -- resolved postings each side of the regret split
PC.BANDS = {
  { key = "deep", label = "90% or less", rep = 0.85 },
  { key = "under", label = "90-100%", rep = 0.95 },
  { key = "at", label = "100-110%", rep = 1.05 },
  { key = "over", label = "over 110%", rep = 1.15 },
}

local DAY = 86400

local function num(v) return type(v) == "number" and v == v and v or nil end

-- Band index 1-4 of a price / market ratio, nil when it is not a positive number.
function PC.Band(ratio)
  ratio = num(ratio)
  if not ratio or ratio <= 0 then return nil end
  if ratio <= 0.9 then return 1 end
  if ratio < 1 then return 2 end
  if ratio <= 1.1 then return 3 end
  return 4
end

local function cell(t, key, band)
  local row = t[key]
  if not row then row = {}; t[key] = row end
  local c = row[band]
  if not c then c = { sold = 0, unitDays = 0, hours = 0, posts = 0, units = 0, lastT = 0, ratioSum = 0 }; row[band] = c end
  return c
end

local function add(c, x, ratio)
  c.sold = c.sold + x.sold
  c.unitDays = c.unitDays + x.qty * x.days
  c.hours = c.hours + x.days * 24
  c.posts = c.posts + 1
  c.units = c.units + x.qty
  c.lastT = math.max(c.lastT, x.lastT)
  c.ratioSum = c.ratioSum + ratio
end

-- Curve data of the window: { items = { [itemID] = { [band] = cell } }, subs = { ["class:sub"] = ... },
-- classes = { [classID] = ... }, all = { all = { [band] = cell } }, units = { [itemID] = closed units },
-- lambda0, now }. cell = { sold, unitDays, hours, posts, units, lastT, ratioSum }. classOf(itemID) ->
-- classID, subClassID (default StatsMore.ClassOf); lambda0 default SellChance.Build's.
function PC.Build(db, now, classOf, lambda0)
  classOf = classOf or A.StatsMore.ClassOf
  local Q, U, SC = A.Query, A.Util, A.SellChance
  local startT = now - PC.WINDOW_DAYS * DAY
  local view = A.Archive.View(db, startT)
  local o = SC.Outcomes(view.sales, view.failures)
  local B = { items = {}, subs = {}, classes = {}, all = {}, units = {}, now = now,
    lambda0 = lambda0 or SC.Build(db, now).lambda0 }
  for _, p in ipairs(Q.PostingList(view, startT)) do
    local mkt, unit = num(p.mkt), num(p.unit)
    local id = p.itemID or U.ItemIDFromLink(p.link)
    local ratio = id and mkt and mkt > 0 and unit and unit / mkt
    local band = ratio and PC.Band(ratio)
    if band and (p.t or 0) >= startT and not Q.IsIgnored(p.char) then
      local x = SC.Exposure(p, o, now)
      if x and x.closed then
        add(cell(B.items, id, band), x, ratio)
        add(cell(B.all, "all", band), x, ratio)
        local c, sc = classOf(id)
        if c then
          add(cell(B.classes, c, band), x, ratio)
          if sc then add(cell(B.subs, c .. ":" .. sc, band), x, ratio) end
        end
        B.units[id] = (B.units[id] or 0) + x.qty
      end
    end
  end
  return B
end

-- Build cached per data version and hour (shared, read-only).
function PC.Cached(db, now)
  return A.Data.Memo(db, "pc|" .. math.floor(now / 3600), function() return PC.Build(db, now) end)
end

local function shrink(c, parent)
  if not c then return parent end
  return (c.sold + A.SellChance.PRIOR_DAYS * parent) / (c.unitDays + A.SellChance.PRIOR_DAYS)
end

-- Chance of the item's postings in one band selling within `hours`: SellChance.FromCounts fields plus
-- confidence (SC.Confidence of the item's own band, stale only after PC.STALE_DAYS: band behaviour changes
-- slowly), prior (the shrunk rate it starts from), source ("item" |
-- "subclass" | "class" | "all" | "prior": the closest level with data), sold, posts, units, ratio (your mean
-- ratio in the band, else the band's middle).
function PC.BandChance(B, itemID, band, hours, classID, subClassID)
  local SC = A.SellChance
  local source, prior = "prior", B.lambda0
  local function step(row, name)
    local c = row and row[band]
    if c then source = name end
    prior = shrink(c, prior)
  end
  step(B.all.all, "all")
  if classID then
    step(B.classes[classID], "class")
    if subClassID then step(B.subs[classID .. ":" .. subClassID], "subclass") end
  end
  local e = B.items[itemID] and B.items[itemID][band]
  if e then source = "item" end
  local r = SC.FromCounts(e and e.sold or 0, e and e.unitDays or 0, prior, hours)
  r.confidence = SC.Confidence(e, B.now, PC.STALE_DAYS)
  r.prior, r.source, r.band = prior, source, band
  r.sold, r.posts, r.units = e and e.sold or 0, e and e.posts or 0, e and e.units or 0
  r.ratio = e and e.ratioSum / e.posts or PC.BANDS[band].rep
  return r
end

-- Curve of one item: { bands = { [1..4] = BandChance }, units (closed units with a market at post time),
-- gate (units >= PC.MIN_UNITS), hours }. opts: { db, now, hours (default 24), build, classOf }.
function PC.Curve(itemID, opts)
  opts = opts or {}
  local now = opts.now or time()
  local B = opts.build or PC.Cached(opts.db or A.DB.Get(), now)
  local hours = opts.hours or 24
  local c, sc = (opts.classOf or A.StatsMore.ClassOf)(itemID)
  local bands = {}
  for b = 1, #PC.BANDS do bands[b] = PC.BandChance(B, itemID, b, hours, c, sc) end
  local units = B.units[itemID] or 0
  return { bands = bands, units = units, gate = units >= PC.MIN_UNITS, hours = hours }
end

-- Price points for a posting. inp: { curve (PC.Curve), market (unit price now), deposit (per unit, copper),
-- cut (fraction) }. Returns nil below the gate or without a market price, else { points, best } with points
-- { key ("market" | "undercut" | "band"), label, price, ratio, band, chance, confidence, source, net
-- (Verdict.PostingNet), cut, best }, in that order; best = index of the highest net (the first on a tie).
function PC.Advise(inp)
  local curve, market = inp.curve, num(inp.market)
  if not (curve and curve.gate and market and market > 0) then return nil end
  local V = A.Verdict
  local function point(key, label, ratio)
    local band = PC.Band(ratio)
    local r = curve.bands[band]
    local price = math.max(1, math.floor(market * ratio + 0.5))
    local net, cut = V.PostingNet(price, r.chance, inp.deposit, inp.cut)
    return { key = key, label = label, price = price, ratio = ratio, band = band, chance = r.chance,
      confidence = r.confidence, source = r.source, net = net, cut = cut }
  end
  local under = 1 - PC.UNDERCUT
  local points = { point("market", "Market", 1), point("undercut", string.format("-%d%%", math.floor(PC.UNDERCUT * 100 + 0.5)), under) }
  local used = { [PC.Band(1)] = true, [PC.Band(under)] = true }
  local extra
  for b, r in ipairs(curve.bands) do
    if not used[b] and r.source == "item" then
      local p = point("band", string.format("%d%%", math.floor(r.ratio * 100 + 0.5)), r.ratio)
      if p.band == b and (not extra or p.net > extra.net) then extra = p end
    end
  end
  points[#points + 1] = extra
  local best = 1
  for i, p in ipairs(points) do if p.net > points[best].net then best = i end end
  points[best].best = true
  return { points = points, best = best }
end

-- Undercut regret over the range (Query.Filter arguments). Returns { under, above = { posts, sold, failed,
-- sellThrough }, gap (copper below market on the under-market sales, after the cut of the posting's AH: the
-- gold you would have kept), sales, units (sold under market), share, givenUp, likely, enough }.
function PC.Regret(db, range, char, now, extra)
  local Q, AR = A.Query, A.Archive
  local start = Q.StartOf(range, now)
  local view = AR.View(db, start)
  local sides = { under = { posts = 0, sold = 0, failed = 0, seen = {} }, above = { posts = 0, sold = 0, failed = 0, seen = {} } }
  local R = { under = sides.under, above = sides.above, gap = 0, sales = 0, units = 0 }
  local function sideOf(r)
    local p = r.postingId and AR.PostingByID(view, r.postingId)
    local mkt, unit = p and num(p.mkt), p and num(p.unit)
    if not (mkt and mkt > 0 and unit) then return nil end
    local s = unit < mkt and sides.under or sides.above
    if not s.seen[p] then s.seen[p] = true; s.posts = s.posts + 1 end
    return s, mkt, unit, p
  end
  for _, sale in ipairs(Q.Filter(view.sales, range, char, now, extra)) do
    local s, mkt, unit, p = sideOf(sale)
    if s then
      local q = sale.qty or 0
      s.sold = s.sold + q
      if s == sides.under then
        R.gap, R.sales, R.units = R.gap + (mkt - unit) * q * (1 - A.Util.Cut(p.ah)), R.sales + 1, R.units + q
      end
    end
  end
  for _, f in ipairs(Q.Filter(view.failures, range, char, now, extra)) do
    if f.kind == "expired" then
      local s = sideOf(f)
      if s then s.failed = s.failed + (f.qty or 0) end
    end
  end
  for _, s in pairs(sides) do
    s.seen = nil
    local n = s.sold + s.failed
    s.sellThrough = n > 0 and s.sold / n or nil
  end
  local x, y = sides.under.sellThrough, sides.above.sellThrough
  R.share = (x and y and x > 0) and math.min(1, y / x) or 0
  R.givenUp = math.floor(R.gap * R.share + 0.5)
  R.gap = math.floor(R.gap + 0.5)
  R.likely = math.floor(R.sales * R.share + 0.5)
  R.enough = sides.under.posts >= PC.REGRET_MIN_POSTS and sides.above.posts >= PC.REGRET_MIN_POSTS
  return R
end

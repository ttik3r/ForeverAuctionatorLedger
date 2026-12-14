-- Price advice from your own outcomes (AHL-79). Pure Lua: reads postings, sales and failures only; the market
-- price now, the deposit and the cut are passed in.
-- Price curve: SellChance's postings and exposure (SC.Each: its window, filters and exposure per posting) that
-- recorded the market price at post time (posting.mkt) fall in a band by ratio = posted unit price / mkt: 90% or
-- less, under 100%, 100-110%, over 110% (PC.Band). The chance of an item's band is SellChance's model over that
-- band's postings (SC.FromSummary: its prior lambda0, prior cap, small-sample bound and confidence); a band with
-- no posting of the item is the prior estimate. So an item posted in one band only has the same chance there as
-- SellChance gives the item. The chance is asked for the chosen duration's hours, else SellChance's 24 h horizon.
-- Advice (PC.Advise): price points at the market price now, one undercut step (PC.UNDERCUT) under it and, when
-- it is another band, your best band at your own mean ratio there. Each point: chance to sell within the
-- duration and the expected net per unit of that posting, Verdict.PostingNet = chance x (price - cut) -
-- (1 - chance) x deposit. The best net is marked. Nothing below the gate: PC.MIN_UNITS closed units of the item
-- with a market at post time.
-- Undercut regret (PC.Regret): sales and expiries in the range by their posting's price vs mkt, under market
-- (ratio < 1) against at or above. Sell-through = Rate.SaleRate (cancels are no failures). The
-- under-market sales gave up (mkt - unit) x qty; the share that would have sold at market anyway is
-- min(1, sell-through at or above / under), so givenUp = gap x share and likely = sales x share. Shown only
-- with PC.REGRET_MIN_POSTS resolved postings on each side.
local A = AHLedger
local L = A.L
local PC = {}
A.PriceCurve = PC

PC.UNDERCUT = 0.05        -- one undercut step under the market price
PC.MIN_UNITS = 3          -- closed units of the item with a market at post time before advice shows
PC.REGRET_MIN_POSTS = 5   -- resolved postings each side of the regret split
PC.BANDS = {
  { key = "deep", label = L["90% or less"], rep = 0.85 },
  { key = "under", label = L["90-100%"], rep = 0.95 },
  { key = "at", label = L["100-110%"], rep = 1.05 },
  { key = "over", label = L["over 110%"], rep = 1.15 },
}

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

-- Curve data of the window: { items = { [key] = { [band] = cell } }, units = { [key] = closed units }, lambda0, now },
-- key the item id, or a random-suffix version's key for its postings (an item of its own, FAL-540). cell =
-- SellChance.Add summary plus ratioSum. ah: see SC.Each.
function PC.Build(db, now, ah)
  local SC = A.SellChance
  local sb = SC.Build(db, now, ah)
  local B = { items = {}, units = {}, now = now, lambda0 = sb.lambda0 }
  SC.Each(db, now, ah, function(p, x, id, _, vk)
    local mkt, unit = num(p.mkt), num(p.unit)
    local ratio = id and mkt and mkt > 0 and unit and unit / mkt
    local band = ratio and PC.Band(ratio)
    if band then
      local key = vk or id
      local row = B.items[key]
      if not row then row = {}; B.items[key] = row end
      local c = SC.Add(row[band], x)
      c.ratioSum = (c.ratioSum or 0) + ratio
      row[band] = c
      if x.closed then B.units[key] = (B.units[key] or 0) + x.qty end
    end
  end)
  return B
end

-- Build cached per ah and trade version, to the minute (as SellChance.Build).
local cache = {}
function PC.Cached(db, now, ah)
  local slot = ah or "all"
  local c = cache[slot]
  if c and c.db == db and c.ver == A.Data.tradeVersion and c.now == math.floor(now / 60) then return c.v end
  local v = PC.Build(db, now, ah)
  cache[slot] = { db = db, ver = A.Data.tradeVersion, now = math.floor(now / 60), v = v }
  return v
end

-- Chance of the item's postings in one band selling within `hours`: SellChance.FromSummary fields plus source
-- ("item" | "prior"), band, units, ratio (your mean ratio in the band, else the band's middle).
function PC.BandChance(B, itemID, band, hours)
  local e = B.items[itemID] and B.items[itemID][band]
  local r = A.SellChance.FromSummary(e, B.lambda0, hours, B.now)
  r.source, r.band = e and "item" or "prior", band
  r.units = B.units[itemID] or 0
  r.ratio = e and e.ratioSum / e.posts or PC.BANDS[band].rep
  return r
end

-- Curve of one item: { bands = { [1..4] = BandChance }, units (closed units with a market at post time),
-- gate (units >= PC.MIN_UNITS), hours }. opts: { db, now, hours (default SellChance.HORIZON_HOURS), ah, build, vk (a
-- random-suffix version: its own postings; nil: the item's, no version's) }.
function PC.Curve(itemID, opts)
  opts = opts or {}
  local now = opts.now or time()
  local B = opts.build or PC.Cached(opts.db or A.DB.Get(), now, opts.ah)
  local hours = opts.hours or A.SellChance.HORIZON_HOURS
  local key = opts.vk or itemID
  local bands = {}
  for b = 1, #PC.BANDS do bands[b] = PC.BandChance(B, key, b, hours) end
  local units = B.units[key] or 0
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
  local points = { point("market", L["Market"], 1), point("undercut", string.format("-%d%%", math.floor(PC.UNDERCUT * 100 + 0.5)), under) }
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
    s.sellThrough = A.Rate.SaleRate(s.sold, s.failed)
  end
  local x, y = sides.under.sellThrough, sides.above.sellThrough
  R.share = (x and y and x > 0) and math.min(1, y / x) or 0
  R.givenUp = math.floor(R.gap * R.share + 0.5)
  R.gap = math.floor(R.gap + 0.5)
  R.likely = math.floor(R.sales * R.share + 0.5)
  R.enough = sides.under.posts >= PC.REGRET_MIN_POSTS and sides.above.posts >= PC.REGRET_MIN_POSTS
  return R
end

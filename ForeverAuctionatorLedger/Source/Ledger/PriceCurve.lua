-- Undercut regret (PC.Regret, AHL-79; pure Lua, reads postings, sales and failures only): sales and expiries in the
-- range by their posting's price vs mkt, under market
-- (ratio < 1) against at or above. Sell-through = Rate.SaleRate (cancels are no failures). The
-- under-market sales gave up (mkt - unit) x qty; the share that would have sold at market anyway is
-- min(1, sell-through at or above / under), so givenUp = gap x share and likely = sales x share. Shown only
-- with PC.REGRET_MIN_POSTS resolved postings on each side.
local A = AHLedger
local PC = {}
A.PriceCurve = PC

PC.REGRET_MIN_POSTS = 5   -- resolved postings each side of the regret split

local function num(v) return type(v) == "number" and v == v and v or nil end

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

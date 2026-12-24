-- Undercut regret (PC.Regret, AHL-79; pure arithmetic on StatsMore.VsMarket): the Price vs market table's own
-- comparison (your price vs that day's market value), split into below market (the table's "< 90%" row) against
-- the rest. Sell-through = Rate.SaleRate (cancels are no failures). The below-market sales gave up
-- (market - unit) x qty after the AH cut; the share that would have sold at market anyway is
-- min(1, sell-through at or above / below), so givenUp = gap x share and likely = sales x share. Shown only
-- with PC.REGRET_MIN_POSTS resolved sales and expiries on each side.
local A = AGB
local PC = {}
A.PriceCurve = PC

PC.REGRET_MIN_POSTS = 5   -- resolved sales and expiries each side of the regret split

-- vm: a StatsMore.VsMarket result. Returns { under, above = { posts (resolved sales and expiries), sold, failed,
-- sellThrough }, gap (copper below market on the below-market sales, after the AH cut: the gold you would have
-- kept), sales, units (sold below market), share, givenUp, likely, enough }.
function PC.Regret(vm)
  local B = vm.buckets
  local function side(...)
    local s = { posts = 0, sold = 0, failed = 0 }
    for _, b in ipairs({ ... }) do
      s.posts, s.sold, s.failed = s.posts + b.resolved, s.sold + b.soldQty, s.failed + b.failedQty
    end
    s.sellThrough = A.Rate.SaleRate(s.sold, s.failed)
    return s
  end
  local under, above = side(B[1]), side(B[2], B[3])
  local R = { under = under, above = above, sales = B[1].sales, units = B[1].qty }
  local x, y = under.sellThrough, above.sellThrough
  R.share = (x and y and x > 0) and math.min(1, y / x) or 0
  R.givenUp = math.floor(B[1].gap * R.share + 0.5)
  R.gap = math.floor(B[1].gap + 0.5)
  R.likely = math.floor(R.sales * R.share + 0.5)
  R.enough = under.posts >= PC.REGRET_MIN_POSTS and above.posts >= PC.REGRET_MIN_POSTS
  return R
end

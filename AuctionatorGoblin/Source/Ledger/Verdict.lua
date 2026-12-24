-- Sell verdict (AHL-5, AHL-63): the best way to get rid of an item, post it on the AH, sell it to a
-- vendor or disenchant it, in net copper per unit. Pure: every input is passed in, so it runs offline
-- in tests (Ledger/SellAdvisor.lua gathers the inputs for the tooltip and the bag list). Nets are fractional copper;
-- whatever prints one rounds it.
--   AH net     = P x (1 - cut) - deposit loss, P the price the AH way is priced at: the market value V, or with
--                `priceNow` min(V, max(C, min(V - MAD, H))) (C Auctionator's current price, MAD the median absolute
--                deviation of the market value, the volatility the tooltip shows, H the high of the newest scanned day):
--                today's price, never above V, and under V - MAD only when the whole day's scans were (AGB-701: a crash
--                every scan shows is the market; one dumped listing under a day that priced higher is not)
--   Vendor net = the vendor price
--   DE net     = the disenchant value (gross material prices) after the cut of the AH the mats sell on,
--                de x (1 - cut); a candidate only when a character is known to disenchant
-- Deposit: your own, learned from your newest posting of the item, else the Forever formula from the
-- vendor price. Sell chance: SellChance's (its prior estimate when you never posted the item), for the duration.
-- Deposit loss: deposit x (1 - chance); with `relist`, and a chance from real data (not the noData prior), the deposit
-- of every post until it sells, deposit x (1 - chance) / chance, at most P.
-- Stack (`stackChance`, more than one unit): only the units expected to sell within the chance's horizon (DealMath.Sold
-- of the demand that chance implies) net the AH's per-unit net; the rest are worth the vendor price (0 without a vendor).
-- The AH net is then that mix per unit, so net x units is the stack's total.
-- Equal nets: vendor, then AH, then DE.
-- Held back: the AH, and DE with `deMargin`, beat the vendor only at a net of vendor x (1 + margin) or more (AGB-603;
-- settings.verdictMargin, V.Settings), and the AH never for junk (grey items, and white gear, you never sold: their AH
-- price is what sellers ask, not what buyers pay). A held way is out of the ranking: neither best nor runner.
-- Sure sale (AGB-700): the margin is there for sales that may not happen, so the AH needs none when the chance is at
-- least V.SURE_CHANCE, for the stack too (its share expected to sell), on a record of high confidence (`confidence`
-- "high", or `proven`: one gone stale, SellChance.Proven): it wins whenever it nets more.
local A = AGB
local V = {}
A.Verdict = V

-- Deposit per unit as a share of the vendor price per 2 hours, per AH kind: learned from your postings, else
-- 5% at the faction AH, 25% at Blackwater (Util.DepositRate).
V.DEPOSIT_RATE = A.Util.DEPOSIT_RATE
V.DURATION_MULT = A.Util.DEPOSIT_MULT -- 2 h, 8 h, 24 h
V.DURATION_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
V.DEFAULT_DURATION = 3
V.DEFAULT_MARGIN = 25 -- percent: the AH (and DE) must net this much more than the vendor to beat it
V.SURE_CHANCE = 0.95 -- a proven chance (and stack share) at least this is a sure sale: the AH needs no margin
local TIE = { "vendor", "ah", "de" } -- equal nets: the instant, risk-free way first

-- The verdict's settings (db.settings; nil = the default, only non-defaults are stored) as the options of one pass:
-- { margin (fraction: verdictMargin percent / 100, 0 = the AH wins whenever it nets more), priceNow (verdictPriceNow),
--   deMargin (verdictDEMargin), relist (verdictRelist), stackChance (verdictStackChance), junk (verdictJunk) }.
-- Every switch but margin is on unless false.
function V.Settings(settings)
  settings = settings or {}
  local m = settings.verdictMargin
  if type(m) ~= "number" or m ~= m or m < 0 then m = V.DEFAULT_MARGIN end
  return { margin = math.min(m, 1000) / 100, priceNow = settings.verdictPriceNow ~= false, deMargin = settings.verdictDEMargin ~= false,
    relist = settings.verdictRelist ~= false, stackChance = settings.verdictStackChance ~= false, junk = settings.verdictJunk ~= false }
end
local EPS = 1e-9
local MAX_CHANCE = 1 - 1e-6 -- a chance of 1 implies an infinite demand

local function rate(ah) return V.DEPOSIT_RATE[ah] or V.DEPOSIT_RATE.faction end
local function mult(duration) return V.DURATION_MULT[duration] or V.DURATION_MULT[V.DEFAULT_DURATION] end

-- Estimated deposit per unit (copper) from the vendor price, a duration index (1/2/3), the AH kind (nil = faction)
-- and the units in the auction (nil = 1). The game rounds down and charges at least 1c once per auction:
-- floor(vendor x qty x rate x 2 h blocks), checked against recorded postings (AHL-210).
function V.FormulaDeposit(vendor, duration, ah, qty)
  if type(vendor) ~= "number" or vendor <= 0 then return nil end
  qty = (type(qty) == "number" and qty >= 1) and qty or 1
  -- the small epsilon keeps a rate that is not exact in binary (0.29 x 100 = 28.999…) from losing a copper
  return math.max(1, math.floor(vendor * qty * mult(duration) * rate(ah) + 1e-7)) / qty
end

-- Newest own posting of each item with a deposit: { [itemID] = { base, duration } }, base = deposit per
-- unit normalised to a 2 h faction post. postings: any array or map of posting records. Kept for the last postings
-- table asked about and fed only the postings added since (Util.LearnPostings), so a post at the AH does not walk
-- the year again; another table starts over. A Blackwater base follows the learned rates when they move. The result
-- is shared: callers only read it.
local memo = {} -- LearnPostings memo + out, at, bwScale
local NO_POSTINGS = {}
function V.LearnedDeposits(postings)
  postings = postings or NO_POSTINGS
  local bwScale = rate("blackwater") / rate("faction") -- read once: the rates are learned, not constants
  local out, at = memo.out, memo.at
  A.Util.LearnPostings(memo, postings, function()
    out, at = {}, {}
    memo.out, memo.at, memo.bwScale = out, at, bwScale
  end, function(p)
    local m = V.DURATION_MULT[p.duration]
    if p.itemID and m and (p.deposit or 0) > 0 and (p.qty or 0) > 0 and (p.t or 0) >= (at[p.itemID] or -1) then
      local raw = p.deposit / p.qty / m
      local bw = p.ah == "blackwater"
      out[p.itemID] = { base = raw / (bw and memo.bwScale or 1), duration = p.duration, raw = bw and raw or nil }
      at[p.itemID] = p.t or 0
    end
  end)
  if memo.bwScale ~= bwScale then
    memo.bwScale = bwScale
    for _, e in pairs(out) do if e.raw then e.base = e.raw / bwScale end end
  end
  return out
end

-- Deposit per unit for a post of `duration` at `ah` with `qty` units in the auction (nil = 1): the learned one
-- ({ base }) scaled, else the formula. Returns copper, source ("recorded" | "formula"), or nil without either.
function V.Deposit(learned, vendor, duration, ah, qty)
  if learned and learned.base then return learned.base * mult(duration) * rate(ah) / V.DEPOSIT_RATE.faction, "recorded" end
  local f = V.FormulaDeposit(vendor, duration, ah, qty)
  if f then return f, "formula" end
  return nil
end

-- Deposit lost per unit at a sell chance: deposit x (1 - chance); relist (a chance from real data): every failed post
-- until it sells, deposit x (1 - chance) / chance, at most price (the unit's gross).
local function lossOf(deposit, chance, relist, price)
  if not relist then return deposit * (1 - chance) end
  if chance <= 0 then return price end
  return math.min(deposit * (1 - chance) / chance, price)
end

-- The share (0-1) of a stack of n > 1 units expected to sell within the chance's horizon: DealMath.Sold (the Plan's
-- model) of the demand a day that makes one unit sell at `chance` (the units listed ahead count as in SellChance's).
local function stackShare(chance, n, listed)
  local DM = A.DealMath
  listed = type(listed) == "number" and listed > 0 and listed or 0
  local demand = -math.log(1 - math.min(chance, MAX_CHANCE)) * (1 + DM.QUEUE_SHARE * listed)
  return DM.Sold(demand, 1, n, listed) / n
end

-- inp: { market (V), current (C: Auctionator's current price), mad (copper), dayHigh (H: the newest scanned day's high;
-- nil = none), priceNow (true: price the AH way at min(V, max(C, min(V - MAD, H))); without C or MAD it is V), vendor,
-- de (per unit, copper), canDE (true = DE is a candidate),
-- deposit (per unit) | nil (nil: the formula from vendor, duration and qty, the units in one auction), depositSource,
-- duration (index), ah, chance (0-1, SellChance: your own, or its prior estimate when you never posted the item),
-- confidence (SellChance's), proven (SellChance.Proven: a high-confidence record, however old), hours (the chance's
-- horizon), noData (the chance is that prior and no more: nothing prints
-- it), cut (fraction; default the faction AH's), margin (fraction the AH must net over the vendor to beat it, 1/4 = 25%;
-- nil = 0), deMargin (true: DE needs the same margin), relist (true: the relist deposit loss, see above),
-- stack (units held), stackChance (true: stack > 1 counts the units expected to sell, see above), listed (units on the
-- AH for the stack model; nil = 0), junk (true: the vendor beats the AH whatever it nets) }.
-- Returns nil when no way applies, else
-- { best ("ah" | "vendor" | "de"), net, runner, runnerNet, margin (best - runner), deposit, depositSource,
--   chance, confidence, hours, noData, lossExpected (the AH's deposit loss per unit), gate (the margin the AH had to beat:
--   the input margin, 0 for a sure sale), sure (true: a sure sale, see above), relist (true:
--   the relist loss applied), stackShare (the stack model's share of units expected to sell; nil when not applied), junk,
--   ahHeld = { net (AH net), gain (AH net - vendor net), why ("junk" | "margin") } when the AH nets more than the vendor but
--   is held back, deHeld = { net, gain, why = "margin" } likewise for DE (both are out of the ranking: neither best nor
--   runner),
--   options = { ah = { net (the ranked per-unit net), unitNet (the net of a unit that sells; with the stack model), price (P),
--   market (V), cut (P x cut), deposit, depositLoss, chance, stack, sold (units of the stack expected to sell) },
--   vendor = { net }, de = { net, eligible } } }.
function V.Compute(inp)
  local opts = {}
  local chance = math.max(0, math.min(1, inp.chance))
  local deposit, dsrc = inp.deposit, inp.depositSource or "recorded"
  if type(deposit) ~= "number" or deposit < 0 then
    deposit, dsrc = V.FormulaDeposit(inp.vendor, inp.duration, inp.ah, inp.qty), "formula"
    if not deposit then deposit, dsrc = 0, "none" end
  end
  local relist = inp.relist == true and not inp.noData
  local margin = type(inp.margin) == "number" and inp.margin > 0 and inp.margin or 0
  local cutRate = inp.cut or A.Util.Cut("faction")
  local stack = type(inp.stack) == "number" and inp.stack > 1 and inp.stack or nil
  local share = inp.stackChance and stack and stackShare(chance, stack, inp.listed) or nil
  local market = inp.market
  local loss = lossOf(deposit, chance, false, 0)
  if type(market) == "number" and market > 0 then
    local price, cur, mad, high = market, inp.current, inp.mad, inp.dayHigh
    if inp.priceNow and type(cur) == "number" and cur > 0 and type(mad) == "number" and mad >= 0 then
      local floor = market - mad
      if type(high) == "number" and high > 0 and high < floor then floor = high end
      price = math.min(market, math.max(cur, floor))
    end
    loss = lossOf(deposit, chance, relist, price)
    local unit = price * (1 - cutRate) - loss
    local vendorUnit = type(inp.vendor) == "number" and inp.vendor > 0 and inp.vendor or 0
    local net = share and share * unit + (1 - share) * vendorUnit or unit
    -- an AH that nets nothing (a deposit lost on every repost of an item that never sells) is no way to sell it
    opts.ah = { action = "ah", eligible = net > 0, net = net, price = price,
      market = market, cut = price * cutRate, deposit = deposit, depositLoss = loss, chance = chance }
    if share then opts.ah.unitNet, opts.ah.stack, opts.ah.sold = unit, stack, share * stack end
  end
  if type(inp.vendor) == "number" and inp.vendor > 0 then opts.vendor = { action = "vendor", eligible = true, net = inp.vendor } end
  if type(inp.de) == "number" and inp.de > 0 then
    opts.de = { action = "de", eligible = inp.canDE == true, net = inp.de * (1 - cutRate) }
  end
  local ahHeld, deHeld
  local ah, vendor, de = opts.ah, opts.vendor, opts.de
  local sure = ah and (inp.confidence == "high" or inp.proven) and not inp.noData and chance >= V.SURE_CHANCE
    and (share or 1) >= V.SURE_CHANCE or nil
  local gate = sure and 0 or margin
  if vendor then
    local need = vendor.net * (1 + margin) - EPS -- DE's bar with deMargin: a net under it does not beat the vendor
    if ah and ah.net > vendor.net and (inp.junk or ah.net < vendor.net * (1 + gate) - EPS) then
      ah.eligible = false
      ahHeld = { net = ah.net, gain = ah.net - vendor.net, why = inp.junk and "junk" or "margin" }
    end
    if de and de.eligible and inp.deMargin and de.net > vendor.net and de.net < need then
      de.eligible = false
      deHeld = { net = de.net, gain = de.net - vendor.net, why = "margin" }
    end
  end
  local best, second
  for _, a in ipairs(TIE) do
    local x = opts[a]
    if x and x.eligible then
      if not best or x.net > best.net then second = best; best = x
      elseif not second or x.net > second.net then second = x end
    end
  end
  if not best then return nil end
  return { best = best.action, net = best.net, runner = second and second.action, runnerNet = second and second.net,
    margin = second and best.net - second.net or nil, deposit = deposit, depositSource = dsrc, chance = chance,
    confidence = inp.confidence, hours = inp.hours, noData = inp.noData or nil, lossExpected = loss, gate = gate, sure = sure,
    relist = relist or nil, stackShare = share, junk = inp.junk or nil, ahHeld = ahHeld, deHeld = deHeld, options = opts }
end

-- Wait mark (AGB-567): the vendor is the best way today, but the usual AH price (Market.UsualPrice, not today's value)
-- after the cut and the deposit risk (the verdict's own deposit, sell chance, relist loss and stack share) would pay more
-- than the vendor: worth holding until the AH recovers. v = a Compute result, usual = copper per unit, cut = fraction
-- (default the faction AH's). Returns { net (usual AH net), vendor (vendor net), gain (net - vendor) } or nil: not
-- vendor-best, no usual price, junk, or the usual AH net does not beat the vendor by the verdict's margin (v.gate).
function V.WaitMark(v, usual, cut)
  if not (v and v.best == "vendor" and v.options and v.options.vendor) or v.junk then return nil end
  if type(usual) ~= "number" or usual <= 0 then return nil end
  local vendor = v.options.vendor.net
  local net = usual * (1 - (cut or A.Util.Cut("faction"))) - lossOf(v.deposit, v.chance, v.relist, usual)
  if v.stackShare then net = v.stackShare * net + (1 - v.stackShare) * vendor end
  if not (net > vendor and net >= vendor * (1 + (v.gate or 0)) - EPS) then return nil end
  return { net = net, vendor = vendor, gain = net - vendor }
end

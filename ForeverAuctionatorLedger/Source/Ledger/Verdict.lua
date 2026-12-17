-- Sell verdict (AHL-5, AHL-63): the best way to get rid of an item, post it on the AH, sell it to a
-- vendor or disenchant it, in net copper per unit. Pure: every input is passed in, so it runs offline
-- in tests (Ledger/SellAdvisor.lua gathers the inputs for the tooltip and the bag list).
--   AH net     = market - floor(market x cut) - round(deposit x (1 - sell chance))
--   Vendor net = the vendor price
--   DE net     = the disenchant value (gross material prices) after the cut of the AH the mats sell on,
--                floor(de x (1 - cut)) as DEDeals.Value; a candidate only when a character is known to disenchant
-- Deposit: your own, learned from your newest posting of the item, else the Forever formula from the
-- vendor price. Sell chance: SellChance's (its prior estimate when you never posted the item), for the duration.
-- Equal nets: vendor, then AH, then DE.
-- AH held back (FAL-591): the AH beats the vendor only by the min gain per unit (V.MinGain) or more, and never for junk
-- (grey items, and white gear, with no sale evidence: their AH price is what sellers ask, not what buyers pay).
local A = FAL
local V = {}
A.Verdict = V

-- Deposit per unit as a share of the vendor price per 2 hours, per AH kind: learned from your postings, else
-- 5% at the faction AH, 25% at Blackwater (Util.DepositRate).
V.DEPOSIT_RATE = A.Util.DEPOSIT_RATE
V.DURATION_MULT = A.Util.DEPOSIT_MULT -- 2 h, 8 h, 24 h
V.DURATION_HOURS = { [1] = 2, [2] = 8, [3] = 24 }
V.DEFAULT_DURATION = 3
V.DEFAULT_MIN_GAIN = 100 -- 1s a unit: the AH trip is not worth less
local TIE = { "vendor", "ah", "de" } -- equal nets: the instant, risk-free way first

-- The min gain per unit (copper) the AH needs over the vendor: settings.verdictMinGain, nil = the default, 0 = none.
function V.MinGain(settings)
  local v = settings and settings.verdictMinGain
  if type(v) ~= "number" or v < 0 then return V.DEFAULT_MIN_GAIN end
  return v
end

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

-- inp: { market, vendor, de (per unit, copper), canDE (true = DE is a candidate), deposit (per unit) | nil
-- (nil: the formula from vendor, duration and qty, the units in one auction), depositSource, duration (index), ah,
-- chance (0-1, SellChance: your own, or its prior estimate when you never posted the item), confidence (SellChance's),
-- hours (the chance's horizon), noData (the chance is that prior and no more: nothing prints it), cut (fraction; default the faction AH's),
-- minGain (copper per unit the AH must net over the vendor to beat it; nil = 0), junk (true: the vendor beats the AH whatever it nets) }.
-- Returns nil when no way applies, else
-- { best ("ah" | "vendor" | "de"), net, runner, runnerNet, margin (best - runner), deposit, depositSource,
--   chance, confidence, hours, noData, lossExpected, minGain, junk,
--   ahHeld = { net (AH net), gain (AH net - vendor net), why ("junk" | "gain") } when the AH nets more than the vendor but is
--   held back (it is then out of the ranking: neither best nor runner),
--   options = { ah = { net, price, cut, deposit, depositLoss, chance }, vendor = { net }, de = { net, eligible } } }.
function V.Compute(inp)
  local opts = {}
  local chance = math.max(0, math.min(1, inp.chance))
  local deposit, dsrc = inp.deposit, inp.depositSource or "recorded"
  if type(deposit) ~= "number" or deposit < 0 then
    deposit, dsrc = V.FormulaDeposit(inp.vendor, inp.duration, inp.ah, inp.qty), "formula"
    if not deposit then deposit, dsrc = 0, "none" end
  end
  local loss = deposit * (1 - chance)
  local market = inp.market
  if type(market) == "number" and market > 0 then
    local cut = math.floor(market * (inp.cut or A.Util.Cut("faction")))
    local lost = math.floor(loss + 0.5)
    opts.ah = { action = "ah", eligible = true, net = market - cut - lost, price = market, cut = cut,
      deposit = deposit, depositLoss = lost, chance = chance }
  end
  if type(inp.vendor) == "number" and inp.vendor > 0 then opts.vendor = { action = "vendor", eligible = true, net = inp.vendor } end
  if type(inp.de) == "number" and inp.de > 0 then
    opts.de = { action = "de", eligible = inp.canDE == true, net = math.floor(inp.de * (1 - (inp.cut or A.Util.Cut("faction")))) }
  end
  local ahHeld
  local ah, vendor = opts.ah, opts.vendor
  if ah and vendor and ah.net > vendor.net then
    local gain = ah.net - vendor.net
    if inp.junk or gain < (inp.minGain or 0) then
      ah.eligible = false
      ahHeld = { net = ah.net, gain = gain, why = inp.junk and "junk" or "gain" }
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
    confidence = inp.confidence, hours = inp.hours, noData = inp.noData or nil, lossExpected = loss, minGain = inp.minGain,
    junk = inp.junk or nil, ahHeld = ahHeld, options = opts }
end

-- Wait mark (FAL-567): the vendor is the best way today, but the usual AH price (Market.UsualPrice, not today's value)
-- after the cut and the deposit risk (the verdict's own deposit and sell chance) would pay more than the vendor: worth
-- holding until the AH recovers. v = a Compute result, usual = copper per unit, cut = fraction (default the faction
-- AH's). Returns { net (usual AH net), vendor (vendor net), gain (net - vendor) } or nil: not vendor-best, no usual price,
-- junk, or the usual AH net does not beat the vendor by the verdict's min gain.
function V.WaitMark(v, usual, cut)
  if not (v and v.best == "vendor" and v.options and v.options.vendor) or v.junk then return nil end
  if type(usual) ~= "number" or usual <= 0 then return nil end
  local net = usual - math.floor(usual * (cut or A.Util.Cut("faction"))) - math.floor(v.deposit * (1 - v.chance) + 0.5)
  local vendor = v.options.vendor.net
  if net - vendor < math.max(1, v.minGain or 0) then return nil end
  return { net = net, vendor = vendor, gain = net - vendor }
end

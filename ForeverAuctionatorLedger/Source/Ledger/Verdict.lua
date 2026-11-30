-- Auction-or-vendor verdict for the item tooltip (AHL-5). Pure: every input is passed in, so it runs
-- offline in tests. AH proceeds per unit = market x (1 - cut) - deposit x (1 - sell chance); the
-- verdict compares that with the vendor price. The deposit is the recorded one for the item when known,
-- else the Forever formula; the sell chance is the item's own sale rate, else a prior.
local A = AHLedger
local V = {}
A.Verdict = V

V.DEPOSIT_RATE = 0.05 -- of the vendor price, per 2 hours, at the faction AH
V.DURATION_MULT = { [1] = 1, [2] = 4, [3] = 12 } -- 2 h, 8 h, 24 h
V.DEFAULT_DURATION = 3
V.PRIOR = 0.5 -- sell chance for an item without enough posted units of its own
V.MIN_SAMPLES = 3 -- units sold + lost needed before the item's own rate is trusted

-- Estimated deposit per unit (copper, at least 1) from the vendor price and a duration index (1/2/3).
function V.FormulaDeposit(vendor, duration)
  if type(vendor) ~= "number" or vendor <= 0 then return nil end
  local mult = V.DURATION_MULT[duration] or V.DURATION_MULT[V.DEFAULT_DURATION]
  return math.max(1, math.floor(vendor * V.DEPOSIT_RATE * mult))
end

-- inp: { market, vendor (per unit, copper), deposit (recorded, per unit) | nil, duration (index, for the
-- formula) | nil, rate, samples (units sold + lost), cut (fraction; default the home AH's) }.
-- Returns nil without a market value or vendor price, else { ahNet, vendor, diff, deposit, depositSource,
-- chance, chanceSource, lossExpected, ah = true when the AH wins }.
function V.Compute(inp)
  local market, vendor = inp.market, inp.vendor
  if type(market) ~= "number" or market <= 0 or type(vendor) ~= "number" or vendor <= 0 then return nil end
  local cut = inp.cut or A.Util.Cut("faction")
  local deposit, dsrc = inp.deposit, "recorded"
  if type(deposit) ~= "number" or deposit < 0 then
    deposit, dsrc = V.FormulaDeposit(vendor, inp.duration), "formula"
  end
  local chance, csrc = V.PRIOR, "prior"
  if type(inp.rate) == "number" and (inp.samples or 0) >= V.MIN_SAMPLES then
    chance, csrc = math.max(0, math.min(1, inp.rate)), "own"
  end
  local loss = deposit * (1 - chance)
  local ahNet = market * (1 - cut) - loss
  local diff = math.floor(ahNet - vendor + 0.5)
  return { ahNet = ahNet, vendor = vendor, diff = diff, deposit = deposit, depositSource = dsrc,
    chance = chance, chanceSource = csrc, lossExpected = loss, ah = diff > 0 }
end

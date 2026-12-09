-- Chart indicators over a price series (array of numbers, oldest first). Pure Lua.
-- Every function returns an array the same length as the input; entries that need more
-- history than is available are nil (SMA and Bollinger: first n-1 entries).
local A = AHLedger
local L = A.L
local I = {}
A.Indicators = I

I.BB_PERIOD, I.BB_WIDTH = 20, 2
I.SMA_PERIOD = 7
I.EMA_PERIOD = 12

-- Simple moving average of the last n values.
function I.SMA(values, n)
  local out, sum = {}, 0
  for i, v in ipairs(values) do
    sum = sum + v
    if i > n then sum = sum - values[i - n] end
    if i >= n then out[i] = sum / n end
  end
  return out
end

-- Exponential moving average, smoothing 2 / (n + 1), seeded with the first value.
function I.EMA(values, n)
  local out, k, prev = {}, 2 / (n + 1), nil
  for i, v in ipairs(values) do
    prev = prev and (v - prev) * k + prev or v
    out[i] = prev
  end
  return out
end

-- Bollinger bands: SMA(n) +- width x population standard deviation of the same window.
-- Returns { mid = {...}, upper = {...}, lower = {...} }.
function I.Bollinger(values, n, width)
  n, width = n or I.BB_PERIOD, width or I.BB_WIDTH
  local mid = I.SMA(values, n)
  local upper, lower = {}, {}
  for i = n, #values do
    local m, ss = mid[i], 0
    for j = i - n + 1, i do ss = ss + (values[j] - m) ^ 2 end
    local sd = math.sqrt(ss / n)
    upper[i], lower[i] = m + width * sd, m - width * sd
  end
  return { mid = mid, upper = upper, lower = lower }
end

-- Which indicators the chart shows: settings.marketInd with defaults filled in.
I.TOGGLES = {
  { key = "bb", label = L["BB 20"], days = 20,
    tip = L["Bollinger bands: the 20-day average with a band two standard deviations either side. Near the top band is expensive for this item, near the bottom is cheap; a wide band means a volatile price."] },
  { key = "sma", label = L["SMA 7"], days = 7,
    tip = L["Simple moving average: the plain average of the last 7 days' prices. Smooths out daily noise."] },
  { key = "ema", label = L["EMA 12"], days = 2,
    tip = L["Exponential moving average over 12 days, weighting recent days more, so it turns faster than the SMA."] },
  { key = "supply", label = L["Supply"],
    tip = L["Bars of how many were listed on the AH each day; green on days the count went up. Rising supply usually pushes the price down."] },
  { key = "ref", label = L["Hist / Mkt"],
    tip = L["Two flat lines: Hist = your own average sell price for this item; Mkt = market value (median of the last 14 days' prices)."] },
}
function I.Config(settings)
  if type(settings.marketInd) ~= "table" then settings.marketInd = {} end
  local c = settings.marketInd
  for _, t in ipairs(I.TOGGLES) do
    if type(c[t.key]) ~= "boolean" then c[t.key] = false end
  end
  return c
end

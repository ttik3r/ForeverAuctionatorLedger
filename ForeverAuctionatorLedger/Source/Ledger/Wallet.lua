-- Gold over time from the daily wallet snapshots (AHLEDGER_DB.gold[char][unixDay] = copper held at
-- the end of that day, written by Recorder/Gold.lua). Pure Lua. Per character or the account total
-- (ignored characters left out). A character first seen on day d counts with its first value
-- before d, so a new alt does not show up as a jump in the account curve.
local A = AHLedger
local W = {}
A.Wallet = W

W.KEEP_DAYS = 800
W.MAX_BREAKDOWN = 12 -- characters listed per day in the hover text

function W.DayOf(t) return math.floor(t / 86400) end

-- Record copper for char at time t (the last call of a day wins).
function W.Record(db, char, copper, t)
  if not (db and char and type(copper) == "number") then return end
  db.gold = db.gold or {}
  db.gold[char] = db.gold[char] or {}
  db.gold[char][W.DayOf(t)] = copper
end

-- Drop snapshots older than KEEP_DAYS.
function W.Prune(db, now)
  local cut = W.DayOf(now) - W.KEEP_DAYS
  for _, days in pairs(db.gold or {}) do
    for d in pairs(days) do if d < cut then days[d] = nil end end
  end
end

-- Characters with snapshots that the series covers: char alone, or every character not ignored.
function W.Chars(db, char)
  local out = {}
  if char then
    if db.gold and db.gold[char] then out[1] = char end
    return out
  end
  for c in pairs(db.gold or {}) do
    if not A.Query.IsIgnored(c) then out[#out + 1] = c end
  end
  table.sort(out)
  return out
end

-- One point per day from max(startT, first snapshot) to today:
-- { uday, t, value, change (vs the day before, nil on the first point), chars = { [char] = copper } }.
function W.Series(db, char, startT, now)
  local chars = W.Chars(db, char)
  local first
  local sorted = {}
  for i, c in ipairs(chars) do
    local days = {}
    for d in pairs(db.gold[c]) do days[#days + 1] = d end
    table.sort(days)
    sorted[i] = days
    if days[1] and (not first or days[1] < first) then first = days[1] end
  end
  if not first then return {} end
  local today = W.DayOf(now)
  local from = first
  if startT then from = math.max(first, W.DayOf(startT)) end
  if from > today then from = today end
  local out, cursor, last = {}, {}, {}
  for i = 1, #chars do cursor[i] = 1 end
  for d = first, today do
    local total, per = 0, {}
    for i, c in ipairs(chars) do
      local days = sorted[i]
      while days[cursor[i] + 1] and days[cursor[i] + 1] <= d do cursor[i] = cursor[i] + 1 end
      local v = db.gold[c][days[cursor[i]]] or 0 -- before the first snapshot: the first value
      total = total + v
      per[c] = v
    end
    if d >= from then
      out[#out + 1] = { uday = d, t = d * 86400, value = total,
        change = last.value and (total - last.value) or nil, chars = #chars <= W.MAX_BREAKDOWN and per or nil }
    end
    last.value = total
  end
  return out
end

-- High, low and first/last value of a series: { high, low, first, last, diff, pct }.
function W.Summary(series)
  if #series == 0 then return nil end
  local R = { high = series[1].value, low = series[1].value, first = series[1].value, last = series[#series].value }
  for _, p in ipairs(series) do
    R.high = math.max(R.high, p.value); R.low = math.min(R.low, p.value)
  end
  R.diff = R.last - R.first
  R.pct = R.first > 0 and R.diff / R.first * 100 or nil
  return R
end

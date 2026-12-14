-- Trust score for a Sniper hit: how much to believe a listing below market value is a real deal and
-- a real resell. Score 0-100 from a base of T.BASE, each check adds or takes points and says why:
--   history    days with a price in the last 30 (a short history costs points at every AH alike)
--   margin     believable margin: profit after the AH cut at the resell value (the lower of the 7- and
--              30-day usual price); far below that usual price with little sales history = bait
--   pushed     the 7-day usual price, or the latest day's low, far above the 30-day usual (someone bought
--              out the cheap listings and relisted high); high-volume items count as real demand
--   trend      slope of the daily close over 7 days: the 7 days before today for a listing (today is the price being
--              judged; a deal is cheap because it dipped), the last 7 days with today for valuing what you hold
--   flood      listed quantity vs its recent level, or vs your sales per day
--   seller     your sell chance at this AH (Ledger/SellChance.lua: exposure model, with its confidence)
--   fresh      age of the newest price we hold
--   floor      more than 10 listings within 10% of the buy price: the price is the market floor
--   exact      only when Auctionator's price is not for this exact item version (opts.exact == false, from
--              History.IsExact: a suffix or base-item price): a note, EXACT_PTS; unknown or exact adds no check
--   record     your record (Ledger/Outcomes.lua): how the units you bought of it, or of its class when
--              you bought it fewer than Outcomes.MIN_LOTS times, resold, got stuck or lost money
-- A check without data is "unknown" (no points, history excepted) and says so; missing data alone
-- never makes a hit low. Any "bad" check makes the level low.
-- Prices are read per AH: at Blackwater only our Blackwater candles (db.candlesBW; Auctionator keeps one
-- history for both houses), at a faction AH our home candles plus Auctionator's daily lows. A candle
-- built only from partial samples (src = "p": a browse or one-item search, often this very search) never
-- gives a day its price; such days are counted apart and left out of every price check.
-- Pure Lua apart from Context(), which reads candles, Auctionator history (adapter) and SellChance.
--
-- API
--   Context(itemID, now, search, ah, key, opts) -> ctx   item data, built once per search; ah defaults to the open AH
--       opts.noHistory: our own candles only, no Auctionator history (a flip: that one history is for both houses)
--   Build(candles, history, now, day0, own, search) -> ctx   the same from plain inputs
--       own = SellChance.Chance result ({ sold, hours, posts, chance, confidence }) or nil
--       search = { listed = units on offer, listings = { { unit, qty }, ... } } (the search result)
--   Assess(ctx, unitPrice, cut, opts) -> { score, level, resell, checks = { {check, status, points, text} } }
--       opts.exact = false: the market value is not for this exact version (see the exact check)
--       opts.flip: the usual price is another AH's, not the listing's own: a far lower price there is a warning to
--       check it sells, never bait (the margin check stays a "warn")
--       opts.noMargin = true: no margin check (a product you make: its price is its materials, not a price you pay)
--       ctx.record = Outcomes.Record result (set by Context; nil = never bought: unknown)
--   Valuation(ctx, quiet) -> { {check, status, points, text} }   the checks that read the market alone, for valuing an item
--       you hold or gather (no price of a listing, no seller or record): history, pushed, trend, flood, fresh. ctx.perDay
--       is then the market's units sold a day. quiet = no text (statuses only). Farming's confidence reads them.
--   Filter(hits, showRisky) -> kept, hiddenCount;  ShowRisky(settings)
-- level: "high" | "medium" | "low" | "unknown"; status: "ok" | "warn" | "bad" | "unknown".
local A = AHLedger
local L = A.L
local T = {}
A.Trust = T

T.BASE = 50
T.HIGH = 70               -- score at or above: high
T.MEDIUM = 40             -- score at or above: medium (below: low)
T.SHORT_DAYS = 7          -- usual-price window for bait, trend and flood
T.LONG_DAYS = 30          -- usual-price window for pushed-up prices and the history check
T.MIN_DAYS = 3            -- days with a price a window needs to count
T.HISTORY_GOOD = 14       -- days of history worth +HISTORY_GOOD_PTS
T.HISTORY_GOOD_PTS, T.HISTORY_OK_PTS, T.HISTORY_SHORT_PTS, T.HISTORY_NONE_PTS = 15, 5, -5, -10
T.BAIT_PCT = 0.5          -- at or below this share of the usual price a listing looks like bait
T.BAIT_MIN_SOLD = 3       -- units you sold in 30 days that make a cheap listing believable
T.BAIT_BAD_PTS, T.BAIT_WARN_PTS, T.MARGIN_NONE_PTS, T.MARGIN_OK_PTS = -40, -15, -30, 10
T.PUSHED_RATIO = 2.2      -- usual now vs the 30-day usual that marks a pushed-up price
T.PUSHED_PTS = -30
T.VOLUME_PER_DAY = 100    -- units a day and copper a day that make an item too costly to push
T.VOLUME_TURNOVER = 2500000
T.RESELL_CAP = 1.5        -- resell value at most this times the 30-day usual price
T.FALL_WARN, T.FALL_BAD = -0.10, -0.25
T.FALL_WARN_PTS, T.FALL_BAD_PTS, T.RISE_PTS = -10, -25, 5
T.FLOOD_WARN, T.FLOOD_BAD = 2, 3
T.FLOOD_DAYS = 50         -- listed quantity worth more than this many days of your sales
T.FLOOD_WARN_PTS, T.FLOOD_BAD_PTS = -10, -20
T.SALES_DAYS = 30         -- SellChance.WINDOW_DAYS: your sales per day are its sold units over this
T.RARE_PER_DAY, T.FAST_PER_DAY = 0.1, 1
T.RARE_CHANCE, T.GOOD_CHANCE = 0.3, 0.6 -- chance to sell within SellChance's horizon
T.NONE_SOLD_HOURS = 24    -- listing hours with no sale that make a rare seller
T.RARE_PTS, T.NONE_SOLD_PTS, T.SELLS_PTS, T.FAST_PTS, T.GOOD_CHANCE_PTS = -10, -25, 5, 10, 10
T.FRESH = { { hours = 18, points = -30 }, { hours = 12, points = -20 }, { hours = 6, points = -10 } }
T.FLOOR_BAND = 0.10       -- listings within this share of the buy price
T.FLOOR_LISTINGS = 10     -- more than this many of them: market floor
T.FLOOR_CLEAR_HOURS = 6   -- unless your sales clear them in about this long
T.FLOOR_PTS = -25
T.RECORD_GOOD_SHARE = 0.7  -- shrunk resold share at or above: a good record
T.RECORD_STUCK_SHARE = 0.4 -- shrunk resold share at or below: your buys of it get stuck
T.RECORD_MISS = -0.5       -- shrunk realised vs expected profit at or below: deals fell well short
T.RECORD_SOLD_PTS, T.RECORD_BEAT_PTS, T.RECORD_STUCK_PTS, T.RECORD_LOSS_PTS = 10, 5, -15, -15
T.RECORD_CLASS_WEIGHT = 0.5 -- points scale when the record is the item's class, not the item

T.EXACT_PTS = -10         -- price from another item version: as small as the other warnings (trend, flood, rare seller)

T.LEVELS = { high = { label = L["High"], color = "green" }, medium = { label = L["Medium"], color = "orange" },
  low = { label = L["Low"], color = "red" }, unknown = { label = L["Unknown"], color = "dim" } }

local function median(list)
  local n = #list
  if n == 0 then return nil end
  local s = {}
  for i = 1, n do s[i] = list[i] end
  table.sort(s)
  if n % 2 == 1 then return s[(n + 1) / 2] end
  return (s[n / 2] + s[n / 2 + 1]) / 2
end

local function coins(c) return A.Util.CoinsShort(math.floor(c + 0.5)) end
local function pct(f) return string.format("%.0f%%", f * 100) end
-- A check's text, nil when only its status is wanted (quiet: Valuation for a long list, the words built on demand).
local function say(quiet, s, ...) if not quiet then return s:format(...) end end

-- candles: [day] = { c, a, src?, t? } (our recorder) or nil; history: Auctionator { day, low, available }.
-- A day's close is our full candle's close, else Auctionator's low (as Market.ComputeValue); a partial
-- candle (src = "p") only counts in ctx.partialDays. own, search: see the header (nil = no data).
function T.Build(candles, history, now, day0, own, search)
  local M = A.Market
  local today = M.DayOf(now, day0)
  local from = today - T.LONG_DAYS + 1
  local byDay = {}
  for _, h in ipairs(history or {}) do
    if h.day and h.day >= from and h.day <= today and h.low then byDay[h.day] = { close = h.low, avail = h.available } end
  end
  local partial = {}
  for day, c in pairs(candles or {}) do
    if type(day) == "number" and day >= from and day <= today and c.c then
      if c.src == "p" then
        if not byDay[day] then partial[day] = true end
      else
        local e = byDay[day] or {}
        e.close, e.avail, e.t = c.c, c.a or e.avail, tonumber(c.t)
        byDay[day] = e
      end
    end
  end
  local days = {}
  for day, e in pairs(byDay) do days[#days + 1] = { day = day, close = e.close, avail = e.avail, t = e.t } end
  table.sort(days, function(a, b) return a.day < b.day end)
  local nPartial = 0
  for _ in pairs(partial) do nPartial = nPartial + 1 end
  local ctx = { days = #days, partialDays = nPartial, today = today, search = search }
  local shortFrom = today - T.SHORT_DAYS + 1
  local long, short, before, shortDays = {}, {}, {}, {}
  for _, d in ipairs(days) do
    long[#long + 1] = d.close
    if d.day >= shortFrom then
      short[#short + 1] = d.close
      shortDays[#shortDays + 1] = d
      if d.avail and d.day < today then before[#before + 1] = d.avail end
    end
  end
  if #long >= T.MIN_DAYS then ctx.usualLong = median(long) end
  -- least-squares slope of the close per day over list (days from `from` on), as the change over the window vs `usual`
  local function slopeChange(list, from, usual)
    local n, sx, sy, sxx, sxy = #list, 0, 0, 0, 0
    for _, d in ipairs(list) do
      local x = d.day - from
      sx, sy, sxx, sxy = sx + x, sy + d.close, sxx + x * x, sxy + x * d.close
    end
    local den = n * sxx - sx * sx
    if den > 0 and usual > 0 then return (n * sxy - sx * sy) / den * (T.SHORT_DAYS - 1) / usual end
  end
  if #short >= T.MIN_DAYS then
    ctx.usualShort = median(short)
    ctx.change = slopeChange(shortDays, shortFrom, ctx.usualShort)
  end
  -- changeBefore (FAL-531): the same over the SHORT_DAYS days before today, against the median close of those days. What
  -- Assess reads as the trend of a listing: its price is today's, and a deal is cheap because today dipped, so counting
  -- today would read every dip as a falling market.
  local trendFrom, trendDays, trendCloses = today - T.SHORT_DAYS, {}, {}
  for _, d in ipairs(days) do
    if d.day >= trendFrom and d.day < today then
      trendDays[#trendDays + 1] = d
      trendCloses[#trendCloses + 1] = d.close
    end
  end
  if #trendDays >= T.MIN_DAYS then ctx.changeBefore = slopeChange(trendDays, trendFrom, median(trendCloses)) end
  -- latest day's close vs the days before it (a day's low that jumped once the cheap listings went)
  local last = days[#days]
  if last and #long - 1 >= T.MIN_DAYS then
    local prev = {}
    for i = 1, #days - 1 do prev[#prev + 1] = days[i].close end
    ctx.lastClose, ctx.usualBefore = last.close, median(prev)
  end
  -- age of the newest price: the candle's sample time when stored, else at least the time since that day ended
  if last then
    if last.t then ctx.ageHours = math.max(0, (now - last.t) / 3600)
    elseif last.day < today then ctx.ageHours = math.max(0, (now - M.DayStart(last.day + 1, day0)) / 3600)
    else ctx.pricedToday = true end
  end
  ctx.usualListed = #before >= 2 and median(before) or nil
  ctx.listedNow = search and search.listed
  if not ctx.listedNow and last and last.day == today then ctx.listedNow = last.avail end
  if own then
    ctx.soldQty, ctx.perDay = own.sold or 0, (own.sold or 0) / T.SALES_DAYS
    ctx.chance, ctx.confidence, ctx.listedHours, ctx.posts = own.chance, own.confidence, own.hours or 0, own.posts or 0
  end
  return ctx
end

-- The same context from the game's data at an AH ("faction" | "blackwater"; nil = the open one): that
-- AH's candles, Auctionator history at a faction AH only, your sell chance there. key (optional): the price key
-- whose candles and history it reads (a random-suffix version's, History.DBKeyForItem), else the item id's.
function T.Context(itemID, now, search, ah, key, opts)
  now = now or time()
  if ah == nil then ah = A.Util.AH() end
  key = key or tostring(itemID)
  local db = A.DB.ready and A.DB.Get() or {}
  local bw = ah == "blackwater"
  local H = A.History
  local own
  if A.SellChance and db.postings then
    local ok, c = pcall(A.SellChance.Chance, itemID, { db = db, now = now, ah = ah })
    if ok then own = c end
  end
  local candles = (bw and db.candlesBW or db.candles) or {}
  local hist = (not bw and not (opts and opts.noHistory) and H and H.History(key)) or {}
  local ctx = T.Build(candles[key], hist, now, A.Market.Day0(), own, search)
  ctx.ah = ah
  if A.Outcomes then
    local ok, rec = pcall(A.Outcomes.Record, itemID, now)
    if ok then ctx.record = rec end
  end
  return ctx
end

local function highVolume(ctx, usual)
  local per = ctx.perDay or 0
  return per >= T.VOLUME_PER_DAY and usual ~= nil and per * usual >= T.VOLUME_TURNOVER
end

-- The usual price a resell is valued at: the lower of the 7- and 30-day usual, at most RESELL_CAP x the
-- 30-day usual (high-volume items keep their higher 7-day price up to that cap).
function T.Resell(ctx)
  local s, l = ctx.usualShort, ctx.usualLong
  if not (s and l) then return s or l end
  if highVolume(ctx, l) then return math.min(s, l * T.RESELL_CAP) end
  return math.min(s, l)
end

local function history(ctx, quiet)
  local n = ctx.days
  local status, points = "unknown", T.HISTORY_NONE_PTS
  if n >= T.HISTORY_GOOD then status, points = "ok", T.HISTORY_GOOD_PTS
  elseif n >= T.SHORT_DAYS then status, points = "ok", T.HISTORY_OK_PTS
  elseif n >= T.MIN_DAYS then status, points = "warn", T.HISTORY_SHORT_PTS end
  if quiet then return status, points end
  local where = ctx.ah == "blackwater" and L["Blackwater price history"] or L["price history"]
  local partial = (ctx.partialDays or 0) > 0 and L[" %d more %s from searches only, not counted."]:format(
    ctx.partialDays, ctx.partialDays == 1 and L["day"] or L["days"]) or ""
  if status == "ok" then return status, points, L["%d days of %s."]:format(n, where) .. partial end
  if status == "warn" then return status, points, L["Short %s: %d days."]:format(where, n) .. partial end
  return status, points, L["%s%s: %d of %d days, bait and trend unknown."]:format(where:sub(1, 1):upper(),
    where:sub(2), n, T.LONG_DAYS) .. partial
end

local function margin(ctx, price, cut, resell, flip)
  if not resell then return "unknown", 0, L["Margin: unknown, no market value yet."] end
  local r = price / resell
  if r <= T.BAIT_PCT and flip then
    -- a flip compares two AHs: the cheap side is a real listing, so the question is whether it sells at the dear side
    return "warn", T.BAIT_WARN_PTS, L["Market value %s is over twice this price: check it sells there."]:format(coins(resell))
  end
  if r <= T.BAIT_PCT then
    if (ctx.soldQty or 0) >= T.BAIT_MIN_SOLD then
      return "warn", T.BAIT_WARN_PTS, L["Possible bait: %s of the market value %s, though it sells for you."]:format(pct(r), coins(resell))
    end
    return "bad", T.BAIT_BAD_PTS, L["Likely bait: %s of the market value %s with little sales history behind it."]:format(pct(r), coins(resell))
  end
  local m = A.Market.AfterCut(resell, nil, cut) - price
  if m <= 0 then
    return "bad", T.MARGIN_NONE_PTS, L["No margin: resells at %s, %s net of the %s AH cut."]:format(coins(resell),
      coins(A.Market.AfterCut(resell, nil, cut)), pct(cut))
  end
  return "ok", T.MARGIN_OK_PTS, L["Believable margin: resells at %s, %s a unit net of the %s AH cut."]:format(coins(resell), coins(m), pct(cut))
end

local function pushed(ctx, quiet)
  local l = ctx.usualLong
  local r1 = l and ctx.usualShort and l > 0 and ctx.usualShort / l or nil
  local r2 = ctx.usualBefore and ctx.usualBefore > 0 and ctx.lastClose / ctx.usualBefore or nil
  if not (r1 or r2) then return "unknown", 0, say(quiet, L["Pushed-up price: unknown."]) end
  local r = math.max(r1 or 0, r2 or 0)
  if r < T.PUSHED_RATIO then return "ok", 0, say(quiet, L["Usual price in line with the last 30 days."]) end
  local high = highVolume(ctx, l or ctx.usualBefore)
  if quiet then return high and "ok" or "bad", high and 0 or T.PUSHED_PTS end
  local what = (r1 or 0) >= (r2 or 0) and L["7-day usual price"] or L["latest day's low"]
  if high then
    return "ok", 0, L["The %s is x%.1f the 30-day usual, backed by high volume (valued at most x%.1f)."]:format(what, r, T.RESELL_CAP)
  end
  return "bad", T.PUSHED_PTS, L["Pushed-up price: the %s is x%.1f the 30-day usual."]:format(what, r)
end

-- listing: the price judged is today's (a listing), so the days before today are read (ctx.changeBefore); else the market
-- alone (Valuation), the whole week with today (ctx.change).
local function trend(ctx, quiet, listing)
  local change = ctx.change
  if listing then change = ctx.changeBefore end
  if not change then return "unknown", 0, say(quiet, L["Trend: unknown, under %s days of prices in the last %s."], T.MIN_DAYS, T.SHORT_DAYS) end
  local c = not quiet and L["%s over %s days."]:format(string.format("%+.0f%%", change * 100), T.SHORT_DAYS)
  if change <= T.FALL_BAD then return "bad", T.FALL_BAD_PTS, say(quiet, L["Falling fast: %s"], c) end
  if change <= T.FALL_WARN then return "warn", T.FALL_WARN_PTS, say(quiet, L["Falling price: %s"], c) end
  return "ok", change >= 0 and T.RISE_PTS or 0, say(quiet, L["Trend: %s"], c)
end

-- market: ctx.perDay is what the whole market sells a day (Valuation), else your own sales (Assess).
local function flood(ctx, quiet, market)
  local now = ctx.listedNow
  if not now then return "unknown", 0, say(quiet, L["Supply: unknown."]) end
  local status, points, text = "unknown", 0, nil
  if ctx.usualListed and ctx.usualListed > 0 then
    local r = now / ctx.usualListed
    if r >= T.FLOOD_BAD then status, points = "bad", T.FLOOD_BAD_PTS
    elseif r >= T.FLOOD_WARN then status, points = "warn", T.FLOOD_WARN_PTS
    else status = "ok" end
    text = say(quiet, status == "ok" and L["Supply: %d listed vs usually %d (x%.1f)."] or L["Supply flood: %d listed vs usually %d (x%.1f)."],
      now, math.floor(ctx.usualListed + 0.5), r)
  end
  if ctx.perDay and ctx.perDay > 0 then
    local days = now / ctx.perDay
    if days > T.FLOOD_DAYS and status ~= "bad" then
      status, points = "warn", T.FLOOD_WARN_PTS
      if not quiet then
        text = (text and (text .. " ") or L["Supply flood: "]) .. (market and L["%d listed is %.0f days of sales."]
          or L["%d listed is %.0f days of your sales."]):format(now, days)
      end
    elseif status == "unknown" then
      status = "ok"
      text = say(quiet, market and L["Supply: %d listed, %.0f days of sales."] or L["Supply: %d listed, %.0f days of your sales."], now, days)
    end
  end
  if status == "unknown" then return status, 0, say(quiet, L["Supply: unknown, no listing history."]) end
  return status, points, text
end

-- Your sell chance at this AH within SellChance's horizon (HORIZON_HOURS). "inferred" (never posted there) is unknown;
-- listed a day or more with no sale is a rare seller; under a day with no sale is too early to say.
local function seller(ctx)
  local posts = ctx.posts or 0
  if posts == 0 or ctx.confidence == "inferred" then
    return "unknown", 0, L["Sell chance: unknown, not posted in %s days."]:format(T.SALES_DAYS)
  end
  local hours = ctx.listedHours or 0
  if (ctx.soldQty or 0) == 0 then
    if hours >= T.NONE_SOLD_HOURS then
      return "bad", T.NONE_SOLD_PTS, L["Rare seller: none sold in %.0fh posted (%d %s in %d days)."]:format(
        hours, posts, posts == 1 and L["posting"] or L["postings"], T.SALES_DAYS)
    end
    return "unknown", 0, L["Sell chance: unknown, %.0fh posted, none sold."]:format(hours)
  end
  local per, chance = ctx.perDay or 0, ctx.chance or 0
  local target = A.SellChance.HORIZON_HOURS
  local summary = L["Sell chance %s in %dh (%s confidence), %.1f sold a day."]:format(pct(chance), target,
    A.Util.ConfText(ctx.confidence or "low"), per)
  if chance < T.RARE_CHANCE or per < T.RARE_PER_DAY then return "warn", T.RARE_PTS, L["Rare seller: %s"]:format(summary) end
  local points = (per >= T.FAST_PER_DAY and T.FAST_PTS or T.SELLS_PTS) + (chance >= T.GOOD_CHANCE and T.GOOD_CHANCE_PTS or 0)
  return "ok", points, L["Sells: %s"]:format(summary)
end

local function fresh(ctx, quiet)
  if ctx.pricedToday then return "ok", 0, say(quiet, L["Prices from today."]) end
  local h = ctx.ageHours
  if not h then return "unknown", 0, say(quiet, L["Price age: unknown, no prices."]) end
  for _, f in ipairs(T.FRESH) do
    if h >= f.hours then return "warn", f.points, say(quiet, L["Stale prices: newest is %.0fh old."], h) end
  end
  return "ok", 0, say(quiet, L["Prices %.0fh old."], h)
end

local function floor(ctx, price)
  local listings = ctx.search and ctx.search.listings
  if not listings then return "unknown", 0, L["Market floor: unknown."] end
  local n, units, self = 0, 0, false
  for _, l in ipairs(listings) do
    local u = tonumber(l.unit)
    if u and math.abs(u - price) <= price * T.FLOOR_BAND then
      if not self and u == price then self = true -- the listing itself
      else n, units = n + 1, units + (tonumber(l.qty) or 1) end
    end
  end
  if n <= T.FLOOR_LISTINGS then return "ok", 0, L["%d other listings within %s of this price."]:format(n, pct(T.FLOOR_BAND)) end
  local per = ctx.perDay or 0
  if per * T.FLOOR_CLEAR_HOURS / 24 >= units then
    return "ok", 0, L["%d listings within %s, but you sell them off in about %dh."]:format(n, pct(T.FLOOR_BAND), T.FLOOR_CLEAR_HOURS)
  end
  return "bad", T.FLOOR_PTS, L["Market floor: %d other listings within %s sell first."]:format(n, pct(T.FLOOR_BAND))
end

-- Your record with this item (or its class): resold share and realised vs expected profit up, stuck
-- stock and losses down. Shares and the realised vs expected ratio are the shrunk ones (Outcomes).
local function record(ctx)
  local r = ctx.record
  if not (r and (r.lots or 0) > 0) then return "unknown", 0, L["Your record: unknown, you never bought it."] end
  local who = L["You"]
  if r.scope ~= "item" then who = L["Items like it%s: you"]:format(r.label and (" (" .. r.label .. ")") or "") end
  local head = L["%s resold %d of %d bought"]:format(who, r.sold or 0, r.bought or 0)
  local notes = {}
  if r.vs then notes[#notes + 1] = L["avg %+.0f%% vs expected"]:format(r.vs * 100) end
  if (r.stuck or 0) > 0 then notes[#notes + 1] = L["%d stuck over %d days"]:format(r.stuck, A.Outcomes.STUCK_DAYS) end
  if (r.profit or 0) < 0 then notes[#notes + 1] = L["lost %s"]:format(coins(-r.profit)) end
  if (r.pending or 0) > 0 then notes[#notes + 1] = L["%s too recent to tell"]:format(r.pending) end
  local text = head .. (#notes > 0 and L[" (%s)"]:format(table.concat(notes, ", ")) or "") .. "."
  if not r.share then return "unknown", 0, text end
  local points = 0
  if r.shrunk >= T.RECORD_GOOD_SHARE then
    points = points + T.RECORD_SOLD_PTS
    if r.vsShrunk and r.vsShrunk >= 0 then points = points + T.RECORD_BEAT_PTS end
  end
  if r.shrunk <= T.RECORD_STUCK_SHARE then points = points + T.RECORD_STUCK_PTS end
  if (r.profit or 0) < 0 or (r.vsShrunk and r.vsShrunk <= T.RECORD_MISS) then points = points + T.RECORD_LOSS_PTS end
  if r.scope ~= "item" then points = math.floor(points * T.RECORD_CLASS_WEIGHT + 0.5) end
  return points < 0 and "warn" or "ok", points, text
end

-- Auctionator priced this link from another suffix or the base item: the market value is a guess for it.
local function exactNote()
  return "warn", T.EXACT_PTS, L["Price from another version: no data for this exact suffix."]
end

-- ctx from Build/Context; price = the listing's unit price (copper); cut = AH cut fraction; opts see the header.
function T.Assess(ctx, price, cut, opts)
  cut = cut or A.Util.Cut(nil)
  local resell = T.Resell(ctx)
  local checks, score, bads, known = {}, T.BASE, 0, false
  local function add(name, status, points, text)
    checks[#checks + 1] = { check = name, status = status, points = points, text = text }
    score = score + points
    if status == "bad" then bads = bads + 1 end
    if status ~= "unknown" and name ~= "floor" and name ~= "fresh" and name ~= "exact" then known = true end
  end
  add("history", history(ctx))
  if not (type(opts) == "table" and opts.noMargin) then
    add("margin", margin(ctx, price, cut, resell, type(opts) == "table" and opts.flip == true))
  end
  add("pushed", pushed(ctx))
  add("trend", trend(ctx, false, true))
  add("flood", flood(ctx))
  add("seller", seller(ctx))
  add("fresh", fresh(ctx))
  add("floor", floor(ctx, price))
  add("record", record(ctx))
  if type(opts) == "table" and opts.exact == false then add("exact", exactNote()) end
  score = math.max(0, math.min(100, score))
  local level
  if bads > 0 then level, score = "low", math.min(score, T.MEDIUM - 1)
  elseif not known then level = "unknown"
  elseif score >= T.HIGH then level = "high"
  elseif score >= T.MEDIUM then level = "medium"
  else level = "low" end
  return { score = score, level = level, resell = resell, checks = checks }
end

-- The market-only checks of Assess for valuing what you hold or gather: no listing price, so no margin or floor, and
-- no seller or record. ctx from Build/Context. ctx.perDay is then what the whole market sells a day (the Supply check
-- counts days of sales and a high-volume price is not pushed). quiet: statuses and points only, no text (a long list
-- is graded without building its words; Valuation(ctx) again gives them).
function T.Valuation(ctx, quiet)
  local checks = {}
  local function add(name, status, points, text) checks[#checks + 1] = { check = name, status = status, points = points, text = text } end
  add("history", history(ctx, quiet))
  add("pushed", pushed(ctx, quiet))
  add("trend", trend(ctx, quiet))
  add("flood", flood(ctx, quiet, true))
  add("fresh", fresh(ctx, quiet))
  return checks
end

-- Hits without the low-trust ones unless showRisky; second return = how many were hidden.
function T.Filter(hits, showRisky)
  if showRisky then return hits, 0 end
  local out = {}
  for _, h in ipairs(hits) do
    if not (h.trust and h.trust.level == "low") then out[#out + 1] = h end
  end
  return out, #hits - #out
end

-- settings.sniperShowRisky: show low-trust hits on the Sniper page (default off: hidden).
function T.ShowRisky(settings) return settings ~= nil and settings.sniperShowRisky == true end

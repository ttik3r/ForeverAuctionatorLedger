-- Numbers for the Ledger page (UI/LedgerPage.lua), kept pure so they can be tested offline:
-- Today / Week / range tiles with the change against the previous period, since last login, the
-- profit waterfall, winners and losers, the gold goal and the chart verdict.
local A = AHLedger
local Q, U = A.Query, A.Util
local D = {}
A.DeskData = D

D.GOAL_DAYS = 14 -- days of net the goal ETA averages

local function change(db, range, char, now, extra)
  if range == "today" then
    -- the same stretch of the day before (from its local midnight, as long as today has run so far), not the
    -- stretch right before midnight; days are calendar days, so a clock change day is 23 or 25 hours
    local start = Q.RangeStart("today", now)
    local prevStart = U.DayStart(now, -1)
    local R = { net = Q.Totals(db, "today", char, now, extra).net }
    R.prev = Q.Totals(db, { start = prevStart, stop = math.min(start, prevStart + (now - start)) }, char, now, extra).net
    R.diff = R.net - R.prev
    if R.prev ~= 0 then R.pct = R.diff / math.abs(R.prev) * 100 end
    return R
  end
  return Q.NetChange(db, range, char, now, extra)
end
D.Change = change

-- { today, week, range } each { net, prev (nil when unbounded), diff, pct }. Week = last 7 days.
function D.Tiles(db, range, char, now, extra)
  return { today = change(db, "today", char, now, extra), week = change(db, "7d", char, now, extra),
    range = change(db, range, char, now, extra) }
end

-- AH results since the previous session started (db.lastSessionStart, set at login), or nil when
-- there is no earlier session: { net, soldCount, expiredCount, depositLost, start }.
function D.SinceLogin(db, char, now, extra)
  local from = db.lastSessionStart
  if not from or from >= now then return nil end
  local T = Q.Totals(db, { start = from }, char, now, extra)
  return { net = T.net, soldCount = T.soldCount, expiredCount = T.expiredCount, depositLost = T.depositLost, start = from }
end

-- Marks a new session at login: the start of the session that just ended is kept in
-- lastSessionStart. A /reload (isReload with a session known) keeps both.
function D.StartSession(db, now, isReload)
  if isReload and db.sessionStart then return end
  if db.sessionStart then db.lastSessionStart = db.sessionStart end
  db.sessionStart = now
end

-- gross - cut - deposits - bought - fees = net, from Q.Totals. deposits = paid minus refunded (what the
-- deposits cost: the lost ones, plus those of listings still open); fees = cancel fees. The line always adds up.
function D.Waterfall(T)
  local deposits = (T.depositPaid or 0) - (T.depositBack or 0)
  local fees = T.cancelFees or 0
  return { gross = T.gross, cut = T.cut, deposits = deposits, bought = T.spent, fees = fees,
    net = T.gross - T.cut - deposits - T.spent - fees }
end

-- "Gross 40k - Cut 2k - Deposits 0.6k - Bought 6k = Net 31k" (fmt: copper -> text); " - Fees 1k" before the net
-- only when cancel fees were paid.
function D.WaterfallText(w, fmt)
  fmt = fmt or U.CoinsShort
  local fees = (w.fees or 0) > 0 and (" - Fees " .. fmt(w.fees)) or ""
  return string.format("Gross %s - Cut %s - Deposits %s - Bought %s%s = Net %s",
    fmt(w.gross), fmt(w.cut), fmt(w.deposits), fmt(w.bought), fees, fmt(w.net))
end

-- Top n items by profit (winners, positive) and the n worst (losers, negative) for the range.
-- value = profit when the cost is known, else net. Cached per data version and hour.
function D.Movers(db, range, char, now, extra, n)
  n = n or 3
  local key = table.concat({ "dm", tostring(type(range) == "table" and range.start or range), tostring(char), tostring(n),
    tostring(extra and extra.search), tostring(extra and extra.realm), tostring(extra and extra.ah), tostring(extra and extra.faction),
    tostring(extra and extra.tagMatch), tostring(math.floor(now / 3600)) }, "|")
  return A.Data.Memo(db, key, function()
    local rows = {}
    for _, it in ipairs(Q.Items(db, range, char, now, extra)) do
      local v = it.profit or it.net
      if v and v ~= 0 and (it.soldQty > 0 or it.depositLost > 0) then
        rows[#rows + 1] = { name = it.itemName, link = it.link, itemID = it.itemID, value = v }
      end
    end
    table.sort(rows, function(a, b)
      if a.value ~= b.value then return a.value > b.value end
      return (a.name or "") < (b.name or "")
    end)
    local winners, losers = {}, {}
    for i = 1, #rows do
      if rows[i].value > 0 and #winners < n then winners[#winners + 1] = rows[i] end
    end
    for i = #rows, 1, -1 do
      if rows[i].value < 0 and #losers < n then losers[#losers + 1] = rows[i] end
    end
    return { winners = winners, losers = losers }
  end)
end

-- Gold goal: { goal, gold, frac (0..1), remaining, rate (net per day over the last 14 days),
-- days (nil when the rate is 0 or less, 0 when reached) }. nil when no goal is set.
function D.Goal(db, gold, now, extra)
  local goal = db.settings and db.settings.goldGoal
  if not goal or goal <= 0 then return nil end
  local T = Q.Totals(db, { start = now - D.GOAL_DAYS * 86400 }, nil, now, extra)
  local G = { goal = goal, gold = gold, frac = math.max(0, math.min(1, gold / goal)),
    remaining = math.max(0, goal - gold), rate = T.net / D.GOAL_DAYS }
  if G.remaining == 0 then G.days = 0
  elseif G.rate > 0 then G.days = math.ceil(G.remaining / G.rate) end
  return G
end

-- Text for an ETA in days: "reached", "~41 days", "—" when it never gets there.
function D.EtaText(G)
  if not G.days then return "—" end
  if G.days == 0 then return "reached" end
  if G.days >= 365 * 5 then return "—" end
  return "~" .. G.days .. (G.days == 1 and " day" or " days")
end

-- "/ahl goal <amount|clear>" and the Settings box: copper, false (clear), nil (not an amount).
function D.ParseGoal(text)
  text = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if text == "clear" or text == "off" or text == "none" or text == "0" then return false end
  local v = A.Cost.ParseMoney(text)
  if v and v > 0 then return v end
  return nil
end

function D.SetGoal(settings, copper)
  settings.goldGoal = copper or nil
end

-- Line colour for the profit curve: green when the period ended up (or flat), red when down.
function D.Verdict(cum) return (cum or 0) >= 0 and "green" or "red" end

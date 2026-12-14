-- Tests for Source/Ledger/Trust.lua (Sniper trust score). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local T, M = A.Trust, A.Market
  local day0 = M.Day0()
  local today = M.DayOf(NOW, day0)
  local function check(r, name)
    for _, c in ipairs(r.checks) do if c.check == name then return c end end
  end
  local function has(text, part) return text ~= nil and text:find(part, 1, true) ~= nil end
  -- candles for the last n days (oldest first): fn(i) -> close, avail; i = 1 is n-1 days ago, i = n today
  local function series(n, fn)
    local c = {}
    for i = 1, n do
      local close, avail = fn(i)
      c[today - n + i] = { c = close, a = avail }
    end
    return c
  end
  local flat = series(20, function() return 1000, 50 end)
  -- own = SellChance.Chance shape: units sold, hours listed, postings, chance within 48 h, confidence
  local seller = { sold = 30, hours = 200, posts = 12, chance = 0.86, confidence = "high" }
  local function depth(n, unit) local l = {}; for i = 1, n do l[i] = { unit = unit, qty = 1 } end; return l end
  local calm = { listed = 40, listings = depth(3, 700) }

  -- ## Healthy deal: long history, steady price, sells for you, normal supply
  local ctx = T.Build(flat, nil, NOW, day0, seller, calm)
  local r = T.Assess(ctx, 700, 0.05)
  eq(r.level, "high", "healthy deal is high trust")
  eq(r.score >= T.HIGH and r.score <= 100, true, "healthy score in the high band (" .. r.score .. ")")
  eq(check(r, "margin").status, "ok", "healthy margin believable")
  eq(r.resell, 1000, "resell at the usual price")
  eq(#r.checks, 9, "every check reports a reason")
  for _, c in ipairs(r.checks) do eq(type(c.text) == "string" and #c.text > 0, true, "reason text for " .. c.check) end

  -- ## Bait: far below the usual price with little sales history behind it
  r = T.Assess(T.Build(flat, nil, NOW, day0, nil, calm), 400, 0.05)
  eq(check(r, "margin").status, "bad", "bait flagged")
  eq(has(check(r, "margin").text, "Likely bait"), true, "bait reason")
  eq(r.level, "low", "bait is low trust")
  r = T.Assess(T.Build(flat, nil, NOW, day0, seller, calm), 400, 0.05)
  eq(check(r, "margin").status, "warn", "cheap but it sells for you: only a warning")
  -- a listing above the resell value after the cut has no margin
  r = T.Assess(ctx, 980, 0.05)
  eq(check(r, "margin").status, "bad", "no margin after the cut")
  -- a craft's product: no margin check (its price is its materials), the other checks stay (FAL-447)
  r = T.Assess(ctx, 980, 0.05, { noMargin = true })
  eq(check(r, "margin"), nil, "noMargin: no margin check")
  eq(#r.checks, 8, "noMargin: the other checks report")
  eq(r.level, "high", "noMargin: a price equal to the resell value does not lower the trust")

  -- ## Falling price: negative 7-day slope of the close
  local falling = series(20, function(i) if i <= 13 then return 1300, 50 end return 1300 - (i - 13) * 100, 50 end)
  r = T.Assess(T.Build(falling, nil, NOW, day0, seller, calm), 500, 0.05)
  eq(check(r, "trend").status, "bad", "steep fall is bad")
  eq(has(check(r, "trend").text, "Falling fast"), true, "falling reason")
  eq(r.level, "low", "falling market is low trust")
  local easing = series(20, function(i) if i <= 13 then return 1060, 50 end return 1060 - (i - 14) * 20, 50 end)
  r = T.Assess(T.Build(easing, nil, NOW, day0, seller, calm), 600, 0.05)
  eq(check(r, "trend").status, "warn", "gentle fall is a warning")
  eq(check(T.Assess(ctx, 700, 0.05), "trend").status, "ok", "flat trend ok")

  -- ## The deal's own day is not the trend (FAL-531): a Recommended deal is cheap because today's price dipped, so that dip
  -- must not read as "falling fast". The slope is read over the days before today.
  local dip = series(20, function(i) if i == 20 then return 450, 50 end return 1000, 50 end)
  r = T.Assess(T.Build(dip, nil, NOW, day0, nil, calm), 450, 0.05)
  eq(check(r, "trend").status, "ok", "a one-day dip on a flat market is no falling trend")
  eq(check(r, "trend").points >= 0, true, "a flat market before the dip takes no trend points")
  local dipAfterFall = series(20, function(i) if i == 20 then return 450, 50 end if i <= 13 then return 1300, 50 end return 1300 - (i - 13) * 100, 50 end)
  r = T.Assess(T.Build(dipAfterFall, nil, NOW, day0, seller, calm), 450, 0.05)
  eq(check(r, "trend").status, "bad", "a dip that follows a steep fall of the days before is still a falling market")
  local young = {}
  for i = 1, 3 do young[today - 3 + i] = { c = 1000, a = 50 } end
  r = T.Assess(T.Build(young, nil, NOW, day0, seller, calm), 700, 0.05)
  eq(check(r, "trend").status, "unknown", "under three days of prices before today: the trend is unknown")
  eq(check(r, "trend").points, 0, "an unknown trend takes no points")

  -- ## Valuation: the market-only checks (no listing price, seller or record), for valuing what you gather
  do
    local names = {}
    local v = T.Valuation(T.Build(flat, nil, NOW, day0))
    for i, c in ipairs(v) do names[i] = c.check; eq(type(c.text) == "string" and #c.text > 0, true, "reason text for " .. c.check) end
    eq(table.concat(names, ","), "history,pushed,trend,flood,fresh", "only the checks that read the market")
    for _, c in ipairs(v) do eq(c.status, "ok", "a steady, supplied market is ok: " .. c.check) end
    local function of(list, name) for _, c in ipairs(list) do if c.check == name then return c end end end
    eq(of(T.Valuation(T.Build(falling, nil, NOW, day0)), "trend").status, "bad", "a steep fall is bad in a valuation too")
    eq(of(T.Valuation(T.Build(dip, nil, NOW, day0)), "trend").status, "bad", "a valuation reads the week with today: a market that just fell is falling")
    eq(of(T.Valuation(T.Build({}, nil, NOW, day0)), "history").status, "unknown", "no prices: history unknown")
    -- quiet: the same statuses and points, no words
    local loud, quiet = T.Valuation(T.Build(falling, nil, NOW, day0)), T.Valuation(T.Build(falling, nil, NOW, day0), true)
    for i, c in ipairs(loud) do
      eq(quiet[i].check, c.check, "same checks"); eq(quiet[i].status, c.status, "same status: " .. c.check); eq(quiet[i].points, c.points, "same points: " .. c.check)
      eq(quiet[i].text, nil, "no text: " .. c.check)
    end
    -- the market's sales a day: a flood counts days of them (not "your" sales)
    local ctx = T.Build(series(20, function() return 1000, nil end), nil, NOW, day0, nil, { listed = 80 })
    ctx.perDay = 1
    local fl = of(T.Valuation(ctx), "flood")
    eq(fl.status, "warn", "80 listed at 1 a day is 80 days of sales"); eq(has(fl.text, "days of sales"), true, "market wording: " .. fl.text)
    eq(has(fl.text, "your sales"), false, "not your sales")
    eq(of(T.Valuation(ctx, true), "flood").status, "warn", "quiet gives the same status")
  end

  -- ## Supply flood: listed now vs the usual listed quantity, or vs your sales per day
  r = T.Assess(T.Build(flat, nil, NOW, day0, seller, { listed = 200, listings = depth(3, 700) }), 700, 0.05)
  eq(check(r, "flood").status, "bad", "x4 supply is a flood")
  eq(has(check(r, "flood").text, "Supply flood"), true, "flood reason")
  eq(r.level, "low", "flood is low trust")
  r = T.Assess(T.Build(flat, nil, NOW, day0, seller, { listed = 120, listings = depth(3, 700) }), 700, 0.05)
  eq(check(r, "flood").status, "warn", "x2.4 supply is a warning")
  local noAvail = series(20, function() return 1000, nil end)
  r = T.Assess(T.Build(noAvail, nil, NOW, day0, seller, { listed = 80, listings = depth(3, 700) }), 700, 0.05)
  eq(check(r, "flood").status, "warn", "80 listed is 80 days of your sales")
  eq(has(check(r, "flood").text, "days of your sales"), true, "days-of-sales reason")
  r = T.Assess(T.Build(noAvail, nil, NOW, day0, nil, { listed = 80 }), 700, 0.05)
  eq(check(r, "flood").status, "unknown", "no supply history and no sales: unknown")

  -- ## Rare seller: your own sale rate and sales per day
  r = T.Assess(T.Build(flat, nil, NOW, day0, { sold = 0, hours = 80, posts = 10, chance = 0.05, confidence = "low" }, calm), 700, 0.05)
  eq(check(r, "seller").status, "bad", "posted, none sold")
  eq(has(check(r, "seller").text, "Rare seller"), true, "rare seller reason")
  eq(r.level, "low", "never sells is low trust")
  r = T.Assess(T.Build(flat, nil, NOW, day0, { sold = 1, hours = 200, posts = 10, chance = 0.1, confidence = "low" }, calm), 700, 0.05)
  eq(check(r, "seller").status, "warn", "10% sell chance: warning")
  eq(check(T.Assess(ctx, 700, 0.05), "seller").status, "ok", "good seller ok")
  eq(check(T.Assess(ctx, 700, 0.05), "seller").points, T.FAST_PTS + T.GOOD_CHANCE_PTS, "a sale a day and a good chance: full points")
  r = T.Assess(T.Build(flat, nil, NOW, day0, { sold = 0, hours = 6, posts = 1, chance = 0.2, confidence = "low" }, calm), 700, 0.05)
  eq(check(r, "seller").status, "unknown", "listed 6 hours, none sold yet: too early to say")
  r = T.Assess(T.Build(flat, nil, NOW, day0, { sold = 0, hours = 0, posts = 0, chance = 0.4, confidence = "inferred" }, calm), 700, 0.05)
  eq(check(r, "seller").status, "unknown", "never posted (prior only): unknown")

  -- ## Missing data is unknown, not low
  r = T.Assess(T.Build(nil, nil, NOW, day0, nil, nil), 700, 0.05)
  eq(r.level, "unknown", "no data at all: unknown")
  for _, c in ipairs(r.checks) do
    eq(c.status, "unknown", "no data: " .. c.check .. " unknown")
    eq(has(c.text:lower(), "unknown"), true, "no data: " .. c.check .. " says unknown")
  end
  r = T.Assess(T.Build(nil, nil, NOW, day0, seller, nil), 700, 0.05)
  eq(r.level, "medium", "sales but no prices: medium, not low")
  r = T.Assess(T.Build(nil, nil, NOW, day0, nil, calm), 700, 0.05)
  eq(r.level ~= "low", true, "listing depth alone never makes low")

  -- ## Pushed-up price: the 7-day usual far above the 30-day usual
  local pushed = series(30, function(i) return i <= 23 and 1000 or 2500, 50 end)
  r = T.Assess(T.Build(pushed, nil, NOW, day0, seller, calm), 1750, 0.05)
  eq(check(r, "pushed").status, "bad", "pushed-up price flagged")
  eq(r.resell, 1000, "resell at the lower 30-day usual")
  eq(r.level, "low", "pushed-up is low trust")
  -- a one-off low below half the usual must not make the normal look pushed (or baited)
  local oneOff = series(20, function(i) return i == 19 and 300 or 1000, 50 end)
  r = T.Assess(T.Build(oneOff, nil, NOW, day0, seller, calm), 700, 0.05)
  eq(check(r, "pushed").status, "ok", "one-off low does not flag pushed")
  eq(check(r, "margin").status, "ok", "one-off low does not make a normal listing bait")
  eq(r.resell, 1000, "one-off low leaves the usual price")
  -- high-volume items: the higher price is real demand, valued at most 1.5x the 30-day usual
  local big = series(30, function(i) return i <= 23 and 100000 or 250000, 5000 end)
  local busy = { sold = 4500, hours = 700, posts = 100, chance = 1, confidence = "high" }
  r = T.Assess(T.Build(big, nil, NOW, day0, busy, { listed = 5000, listings = depth(3, 140000) }), 140000, 0.05)
  eq(check(r, "pushed").status, "ok", "high volume: not pushed")
  eq(r.resell, 150000, "high volume resell capped at 1.5x the 30-day usual")
  -- Valuation: a busy market (ctx.perDay = what it sells a day) is not pushed either; the same prices with no sales read are
  do
    local ctx = T.Build(big, nil, NOW, day0)
    local function pushedOf() for _, c in ipairs(T.Valuation(ctx, true)) do if c.check == "pushed" then return c.status end end end
    eq(pushedOf(), "bad", "a jump with no sales read is pushed")
    ctx.perDay = 150
    eq(pushedOf(), "ok", "the same jump on a busy market is not")
  end

  -- ## Freshness: points off by price age (candle sample time when stored)
  local stale = series(20, function() return 1000, 50 end)
  stale[today] = nil
  stale[today - 1].t = NOW - 13 * 3600
  r = T.Assess(T.Build(stale, nil, NOW, day0, seller, calm), 700, 0.05)
  eq(check(r, "fresh").points, -20, "13 hours old: -20")
  stale[today - 1].t = NOW - 19 * 3600
  eq(check(T.Assess(T.Build(stale, nil, NOW, day0, seller, calm), 700, 0.05), "fresh").points, -30, "19 hours old: -30")
  stale[today - 1].t = NOW - 2 * 3600
  eq(check(T.Assess(T.Build(stale, nil, NOW, day0, seller, calm), 700, 0.05), "fresh").points, 0, "2 hours old: no penalty")

  -- ## Market floor: more than 10 listings within 10% of the buy price
  r = T.Assess(T.Build(flat, nil, NOW, day0, seller, { listed = 40, listings = depth(13, 700) }), 700, 0.05)
  eq(check(r, "floor").status, "bad", "12 other listings at the price: market floor")
  eq(r.level, "low", "market floor is low trust")
  local fast = { sold = 3000, hours = 700, posts = 100, chance = 1, confidence = "high" }
  r = T.Assess(T.Build(flat, nil, NOW, day0, fast, { listed = 40, listings = depth(13, 700) }), 700, 0.05)
  eq(check(r, "floor").status, "ok", "sells off the floor within 6 hours")
  eq(check(T.Assess(T.Build(flat, nil, NOW, day0, seller, nil), 700, 0.05), "floor").status, "unknown", "no depth: floor unknown")

  -- ## A short history costs the same at Blackwater as at the faction AH
  local short = series(4, function() return 1000, 50 end)
  local sctx = T.Build(short, nil, NOW, day0, seller, calm)
  eq(check(T.Assess(sctx, 500, 0.15), "history").points, check(T.Assess(sctx, 500, 0.05), "history").points, "history points same at both AHs")
  eq(check(T.Assess(sctx, 500, 0.05), "history").points, T.HISTORY_SHORT_PTS, "short history costs points")

  -- ## Auctionator history fills days our recorder missed
  local hist = {}
  for i = 1, 10 do hist[#hist + 1] = { day = today - 10 + i, low = 900, available = 30 } end
  ctx = T.Build(nil, hist, NOW, day0, seller, calm)
  eq(ctx.days, 10, "history days counted"); eq(ctx.usualShort, 900, "usual from Auctionator lows")

  -- ## Partial candles (src = "p": a browse or this very search) never set a day's price
  local part = series(19, function() return 1000, 50 end)
  for d = today - 18, today do part[d - 1] = part[d] end
  part[today] = { c = 400, a = 3, src = "p" }
  ctx = T.Build(part, nil, NOW, day0, seller, calm)
  eq(ctx.days, 19, "partial day not counted as a priced day"); eq(ctx.partialDays, 1, "partial day counted apart")
  eq(ctx.pricedToday, nil, "a partial candle does not make today priced")
  r = T.Assess(ctx, 400, 0.05)
  eq(r.resell, 1000, "partial low leaves the usual price")
  eq(check(r, "margin").status, "warn", "the partial low is still judged against the usual price")
  eq(has(check(r, "history").text, "1 more day from searches only"), true, "history says a partial day was left out")
  -- over an Auctionator low on the same day the partial candle changes nothing
  ctx = T.Build({ [today] = { c = 400, a = 3, src = "p" } }, { { day = today, low = 900, available = 30 } }, NOW, day0, nil, nil)
  eq(ctx.days, 1, "Auctionator day kept"); eq(ctx.partialDays, 0, "partial over a priced day is not counted")
  eq(ctx.pricedToday, true, "today priced by Auctionator")

  -- ## Filter: low trust hidden unless risky listings are shown
  local hits = { { trust = { level = "high" } }, { trust = { level = "low" } }, { trust = { level = "unknown" } }, {} }
  local kept, hidden = T.Filter(hits, false)
  eq(#kept, 3, "low trust hidden"); eq(hidden, 1, "one hidden")
  kept, hidden = T.Filter(hits, true)
  eq(#kept, 4, "show risky keeps all"); eq(hidden, 0, "none hidden")
  eq(T.ShowRisky({}), false, "risky hidden by default"); eq(T.ShowRisky({ sniperShowRisky = true }), true, "show risky setting")

  -- ## Engine: hits carry the trust score and the cut of the open AH (15% at Blackwater)
  fresh()
  local db = A.DB.Get()
  db.candles["100"] = flat
  -- six 24 h postings of 5 at the faction AH (untagged), each sold out 10 hours after posting
  for i = 1, 6 do
    local pid = 900 + i
    db.postings[pid] = { id = pid, itemID = 100, qty = 5, unit = 1000, duration = 3, state = "sold",
      t = NOW - i * 86400 - 10 * 3600, char = "Hero-Realm" }
    table.insert(db.sales, { itemID = 100, itemName = "Trust Cloth", qty = 5, gross = 5000, cut = 250, t = NOW - i * 86400,
      id = #db.sales + 1, char = "Hero-Realm", postingId = pid })
  end
  A.Data.Changed()
  ctx = T.Context(100, NOW, calm, "faction")
  eq(ctx.days, 20, "context reads our candles"); eq(ctx.soldQty, 30, "context reads your sales (SellChance)")
  eq(ctx.confidence, "high", "30 sold over 60 hours listed: high confidence")
  ctx = T.Context(100, NOW, calm, "blackwater")
  eq(ctx.days, 0, "Blackwater context reads only Blackwater candles"); eq(ctx.posts, 0, "faction postings do not count at Blackwater")
  local SN = A.Sniper
  local oldAPI, oldEnum, oldUFG = C_AuctionHouse, Enum, UnitFactionGroup
  local rows = { { unitPrice = 600, quantity = 2, auctionID = 1 }, { unitPrice = 610, quantity = 5, auctionID = 2 } }
  C_AuctionHouse = { MakeItemKey = function(id) return { itemID = id } end, SendSearchQuery = function() end,
    GetNumCommoditySearchResults = function() return #rows end, GetCommoditySearchResultInfo = function(_, i) return rows[i] end }
  SN.SetValueProvider(function() return 1000 end)
  local function scanAt(faction)
    UnitFactionGroup = function(unit) return unit == "npc" and faction or "Alliance" end
    A.Events.Dispatch("AUCTION_HOUSE_CLOSED"); A.Events.Dispatch("AUCTION_HOUSE_SHOW")
    SN.Start({ 100 }); SN.Step()
    A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 100)
    return SN.Hits()
  end
  hits = scanAt("Neutral")
  eq(#hits, 2, "two hits")
  eq(hits[1].cut, 0.15, "Blackwater cut on the hit")
  eq(hits[1].estProfitUnit, 850 - 600, "profit after the 15% cut")
  eq(hits[1].trust ~= nil and hits[1].trustScore == hits[1].trust.score, true, "hit carries the trust score")
  eq(hits[1].trustLevel, "unknown", "no Blackwater prices or sales: unknown at Blackwater, not low")
  eq(check(hits[1].trust, "history").status, "unknown", "Blackwater history unknown without Blackwater candles")
  hits = scanAt("Alliance")
  eq(hits[1].cut, 0.05, "faction cut on the hit"); eq(hits[1].estProfitUnit, 950 - 600, "profit after the 5% cut")
  eq(hits[1].trustLevel, "high", "healthy item scores high in the engine")
  -- low-trust hits (12 listings at 400: a market floor) stay off the buy list unless Show risky is on
  for i = 1, 12 do rows[#rows + 1] = { unitPrice = 400, quantity = 1, auctionID = 10 + i } end
  hits = scanAt("Alliance")
  eq(#hits, 14, "floor listings are hits too")
  local lows = 0
  for _, h in ipairs(hits) do if h.trustLevel == "low" then lows = lows + 1 end end
  eq(lows, 12, "the floor listings are low trust")
  local bl = SN.BuyList({ budget = 1e9 })
  eq(#bl.rows, 2, "low-trust hits kept off the buy list"); eq(bl.hidden, 12, "buy list counts the hidden hits")
  db.settings.sniperShowRisky = true
  bl = SN.BuyList({ budget = 1e9 })
  eq(#bl.rows, 14, "show risky: back on the buy list"); eq(bl.hidden, 0, "show risky: none hidden")
  db.settings.sniperShowRisky = nil
  -- the minimum deal profit compares a listing's whole stack: 2 x 350 = 700 goes, 5 x 340 = 1700 stays
  db.settings.dealMinProfit = 1000
  bl = SN.BuyList({ budget = 1e9 })
  eq(#bl.rows, 1, "min deal profit: one listing on the buy list"); eq(bl.rows[1].auctionID, 2, "the 1700 stack stays")
  eq(bl.small, 1, "min deal profit: one listing counted as small"); eq(bl.minProfit, 1000, "buy list reports the minimum")
  eq(bl.hidden, 12, "low-trust hits still counted apart")
  db.settings.dealMinProfit = nil
  bl = SN.BuyList({ budget = 1e9 })
  eq(bl.small, 0, "min deal profit off: none small")
  A.Events.Dispatch("AUCTION_HOUSE_CLOSED")
  SN.SetValueProvider(nil)
  C_AuctionHouse, Enum, UnitFactionGroup = oldAPI, oldEnum, oldUFG
end

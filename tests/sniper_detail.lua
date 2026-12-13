-- Tests for Source/Ledger/SniperDetail.lua (FAL-451): the lines of the Sniper detail pane for a scan listing, a
-- Recommended deal and a Flips row. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local D, U = A.SniperDetail, A.Util
  local today = A.Market.DayOf(NOW)
  local function keys(m) local t = {} for _, f in ipairs(m.facts) do t[#t + 1] = f.key end return table.concat(t, ",") end
  local function fact(m, key) for _, f in ipairs(m.facts) do if f.key == key then return f.text, f.label end end end

  -- ## A scan listing: the lowest listing, the normal value, after the cut, profit with the margin, and the scan's age
  fresh()
  local checks = { { check = "history", status = "ok", points = 10, text = "21 days of prices" },
    { check = "margin", status = "warn", points = -5, text = "A big margin" },
    { check = "flood", status = "bad", points = -15, text = "Far more listed than usual" },
    { check = "seller", status = "unknown", points = 0, text = "No seller data" } }
  local hit = { itemID = 2589, unitPrice = 6000, qty = 3, value = 10000, cut = 0.05, estProfitUnit = 3500, estProfit = 10500,
    seenAt = NOW - 300, trust = { score = 55, level = "medium", checks = checks } }
  local m = D.Build("hit", hit, NOW)
  eq(keys(m), "lowest,value,cut,profit,age", "hit: the lines, in order")
  eq(fact(m, "lowest"), U.CoinsShort(6000), "hit: the lowest listing")
  local _, valueLabel = fact(m, "value")
  eq(valueLabel:find("14-day median", 1, true) ~= nil, true, "hit: the normal value says it is a 14-day median")
  eq(fact(m, "value"), U.CoinsShort(10000), "hit: the normal value")
  local cutText, cutLabel = fact(m, "cut")
  eq(cutText, U.CoinsShort(9500), "hit: the value after the 5% cut"); eq(cutLabel:find("5%", 1, true) ~= nil, true, "hit: the cut is named")
  local profit = fact(m, "profit")
  eq(profit:find(U.CoinsShort(3500), 1, true) ~= nil and profit:find("+58%", 1, true) ~= nil, true, "hit: profit a unit and the margin (" .. profit .. ")")
  eq(profit:find(U.CoinsShort(10500), 1, true) ~= nil and profit:find("3", 1, true) ~= nil, true, "hit: the total for several units (" .. profit .. ")")
  eq(fact(m, "age"), "Scanned 5m ago", "hit: the price age")
  eq(m.trust.score, 55, "hit: the confidence score"); eq(m.trust.level, "medium", "hit: the level"); eq(m.trust.label, A.Trust.LEVELS.medium.label, "hit: the level's label")
  eq(#m.trust.checks, 4, "hit: every check is listed")
  eq(m.trust.checks[1].status .. m.trust.checks[2].status .. m.trust.checks[3].status .. m.trust.checks[4].status, "okwarnbadunknown", "hit: each check keeps its status for the colour")
  eq(m.trust.checks[3].text, "Far more listed than usual", "hit: each check keeps its reason")
  hit.qty, hit.estProfit, hit.seenAt = 1, 3500, nil
  m = D.Build("hit", hit, NOW)
  eq(fact(m, "profit"):find(",", 1, true), nil, "hit: one unit shows no total"); eq(fact(m, "age"), "-", "hit: an unknown scan time shows a dash")
  hit.trust = nil
  eq(D.Build("hit", hit, NOW).trust, nil, "hit: no trust, none shown")

  -- ## A Recommended deal carries no trust: it is read for the selected row, at the price now
  fresh()
  local db = A.DB.Get()
  db.candles["1"] = {}
  for d = 0, 9 do db.candles["1"][today - d] = { o = 600, h = 600, l = 600, c = 600, n = 3, a = 30 } end
  -- the usual price is above the safe price the profit rests on (Picks: AfterCut(safe) - price now)
  local pcut = A.Sniper.Cut()
  local pprofit = A.Market.AfterCut(900, nil, pcut) - 600
  local pick = { itemID = 1, key = "1", current = 600, value = 1000, safe = 900, profit = pprofit, volume = 20, days = 14, held = 0 }
  m = D.Build("pick", pick, NOW)
  eq(keys(m), "lowest,value,cut,profit,age", "pick: the lines, in order")
  eq(fact(m, "lowest"), U.CoinsShort(600), "pick: the price now"); eq(fact(m, "value"), U.CoinsShort(1000), "pick: the usual price")
  eq(fact(m, "profit"):find(string.format("%+.0f%%", pprofit / 600 * 100), 1, true) ~= nil, true, "pick: the margin is profit over the price")
  local cutText, cutLabel = fact(m, "cut")
  eq(cutText, U.CoinsShort(A.Market.AfterCut(900, nil, pcut)), "pick: the cut line is the safe price after the cut, as the profit is")
  eq(cutLabel:find("Safe price", 1, true) ~= nil, true, "pick: the cut line says it is the safe price")
  eq(select(2, fact(m, "value")), "Usual price", "pick: the value is the usual price, as in the table")
  eq(math.floor(A.Market.AfterCut(900, nil, pcut) - 600 + 0.5), math.floor(pprofit + 0.5), "pick: the cut line less the price is the row's profit")
  eq(fact(m, "age"), nil, "pick: no age line, a Recommended price is always today's")
  eq(m.trust ~= nil and type(m.trust.score) == "number" and #m.trust.checks > 0, true, "pick: a trust is read for it")
  eq(pick.trust, nil, "pick: the row itself is left alone")

  -- ## A Flips row: both sides named, the buy side's price age and units, and the hint to scan there
  fresh(); db = A.DB.Get()
  for d = 0, 2 do
    db.candles["4"] = db.candles["4"] or {}; db.candlesBW["4"] = db.candlesBW["4"] or {}
    db.candles["4"][today - d] = { o = 10000, h = 10000, l = 10000, c = 10000, n = 2, a = 40 }
    db.candlesBW["4"][today - d] = { o = 6000, h = 6000, l = 6000, c = 6000, n = 2, a = 12 }
  end
  local flip = A.Blackwater.Flips(db, NOW).rows[1]
  eq(flip.dir, "toHome", "flip: the row is a Blackwater buy")
  m = D.Build("flip", flip, NOW)
  local buyText, buyLabel = fact(m, "lowest")
  local sellText, sellLabel = fact(m, "value")
  eq(buyLabel, "Buy at Blackwater", "flip: the buy side is named"); eq(sellLabel:find("faction AH", 1, true) ~= nil and sellLabel:find("14-day median", 1, true) ~= nil, true, "flip: the sell side is named, a 14-day median")
  eq(buyText, U.CoinsShort(6000), "flip: the buy price"); eq(sellText, U.CoinsShort(10000), "flip: the sell price")
  eq(fact(m, "cut"), U.CoinsShort(9500), "flip: the sell price after the home cut")
  eq(fact(m, "profit"):find(U.CoinsShort(3500), 1, true) ~= nil, true, "flip: the profit")
  eq(fact(m, "age"), "12 listed, today", "flip: the units listed at the buy side and the age of that price")
  eq(m.note:find("Blackwater", 1, true) ~= nil and m.note:find("scan", 1, true) ~= nil, true, "flip: buying needs the buy side AH open and scanned")
  eq(m.trust ~= nil and m.trust.score == flip.trust.score, true, "flip: the trust is the row's, read at the selling AH")
  flip.age = 3 * 3600
  eq(fact(D.Build("flip", flip, NOW), "age"), "12 listed, 3h ago", "flip: an older price shows its age")
end

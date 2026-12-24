-- Tests for the sell verdict (Source/Ledger/Verdict.lua) and the bag sell advisor (Source/Ledger/SellAdvisor.lua).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local SA, V, U, T = A.SellAdvisor, A.Verdict, A.Util, A.Tooltip
  local function RUtext(...) local r = T.RunnerUpText(...); return r and (r.text .. " " .. r.right) end

  -- ## Tipping points: AH net = market - cut - deposit x (1 - chance)
  -- market 1000, cut 5% = 50, deposit 100 at a 50% chance = 50 lost: AH 900.
  local r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 899 })
  eq(r.best, "ah", "AH beats a vendor price 1c lower")
  eq(r.net, 900, "AH net after cut and deposit risk")
  eq(r.runner, "vendor", "vendor is the runner-up"); eq(r.margin, 1, "runner-up margin")
  eq(r.options.ah.depositLoss, 50, "deposit loss at a 50% chance"); eq(r.chance, 0.5, "the chance passed in")
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 900 })
  eq(r.best, "vendor", "equal nets: vendor (instant, no risk)"); eq(r.margin, 0, "tie margin 0")
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 901 })
  eq(r.best, "vendor", "vendor beats AH 1c higher"); eq(r.runnerNet, 900, "AH runner-up net")
  -- sell chance moves the deposit risk
  eq(V.Compute({ market = 1000, cut = 0.05, deposit = 100, chance = 1 }).net, 950, "sure sale loses no deposit")
  eq(V.Compute({ market = 1000, cut = 0.05, deposit = 100, chance = 0 }).net, 850, "never sells: whole deposit lost")
  local rc = V.Compute({ market = 1000, cut = 0.05, deposit = 100, chance = 0.9, confidence = "high", hours = 24, vendor = 1 })
  eq(rc.confidence, "high", "the chance's confidence carried"); eq(rc.hours, 24, "and its horizon")

  -- ## Wait mark (FAL-567): vendor is best today but the usual AH price, after the cut and the deposit risk, pays more
  -- vendor 900 beats today's AH (market 1000: 1000 - 50 - 50 = 900, a tie goes to the vendor)
  local wv = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 900 })
  local wm = V.WaitMark(wv, 1200, 0.05)
  eq(wm and wm.net, 1090, "usual 1200: 1200 - 60 cut - 50 deposit risk"); eq(wm and wm.vendor, 900, "against the vendor price")
  eq(wm and wm.gain, 190, "worth waiting for by the difference")
  eq(V.WaitMark(wv, 1000, 0.05), nil, "usual AH equal to today's: vendor still wins, no mark")
  eq(V.WaitMark(wv, 950, 0.05), nil, "usual AH net under the vendor price: no mark")
  eq(V.WaitMark(wv, 1001, 0.05).gain > 0.9 and V.WaitMark(wv, 1001, 0.05).gain < 1, true, "usual net 0.95c over the vendor price: marked, nets stay fractional")
  eq(V.WaitMark(wv, nil, 0.05), nil, "no usual price: no mark"); eq(V.WaitMark(wv, 0, 0.05), nil, "usual 0: no mark")
  eq(V.WaitMark(nil, 1200, 0.05), nil, "no verdict: no mark")
  eq(V.WaitMark(V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 100 }), 2000, 0.05), nil, "AH best: no mark")
  eq(V.WaitMark(V.Compute({ chance = 0.5, de = 5000, canDE = true, vendor = 100 }), 2000, 0.05), nil, "DE best: no mark")
  eq(V.WaitMark(wv, 1200).net, 1200 - 1200 * U.Cut("faction") - 50, "no cut given: the faction AH's")
  -- the usual price: the mean of the daily lows over USUAL_DAYS, from USUAL_MIN_DAYS days of data
  local M = A.Market
  local function days(n, low) local t = {}; for i = 1, n do t[i] = { day = i, low = low + i } end; return t end
  eq(M.MeanLow(days(M.USUAL_MIN_DAYS - 1, 100)), nil, "too few days: no usual price")
  eq(M.MeanLow(days(8, 100)), 104, "the mean of 101..108 floored")
  eq(M.MeanLow({ { day = 1, low = 0 }, { day = 2 } }), nil, "days without a low do not count")

  -- ## Blackwater: 15% cut tips the same item to the vendor
  eq(U.Cut("blackwater"), 0.15, "blackwater cut"); eq(U.Cut(nil), 0.05, "no AH open: faction cut")
  r = V.Compute({ chance = 0.5, market = 1000, cut = U.Cut("blackwater"), deposit = 100, vendor = 850 })
  eq(r.best, "vendor", "blackwater cut tips to vendor"); eq(r.runnerNet, 800, "blackwater AH net")
  r = V.Compute({ chance = 0.5, market = 1000, cut = U.Cut("faction"), deposit = 100, vendor = 850 })
  eq(r.best, "ah", "faction cut keeps AH")

  -- ## AH held back (FAL-591, FAL-603): a margin over the vendor, and never for junk with no sale evidence
  local function near(got, want, msg) eq(got ~= nil and math.abs(got - want) < 1e-9, true, msg .. ": " .. tostring(got) .. " vs " .. want) end
  -- AH 900 (market 1000 - 50 cut - 50 deposit risk) against vendor 850: a 50c gain, 5.9% of the vendor price
  local base = { chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 850 }
  local function with(t) local o = {}; for k, x in pairs(base) do o[k] = x end; for k, x in pairs(t) do o[k] = x end; return o end
  r = V.Compute(with({ margin = 0.1 }))
  eq(r.best, "vendor", "AH 50c over the vendor, under a 10% margin: vendor"); eq(r.net, 850, "at the vendor price")
  eq(r.ahHeld and r.ahHeld.net, 900, "held AH keeps its net"); eq(r.ahHeld and r.ahHeld.gain, 50, "and its gain over the vendor")
  eq(r.ahHeld and r.ahHeld.why, "margin", "held for the margin"); eq(r.runner, nil, "a held AH is no runner-up")
  eq(r.gate, 0.1, "the margin the verdict was held to")
  eq(T.VerdictWord(r) and T.VerdictWord(r):find("VENDOR", 1, true) ~= nil, true, "the verdict word shows with a held AH")
  eq(RUtext(r):find("margin", 1, true) ~= nil, true, "runner-up row says the AH lost on the margin: " .. RUtext(r))
  eq(V.Compute(with({ margin = 50 / 850 })).best, "ah", "a gain equal to the margin: AH")
  eq(V.Compute(with({ margin = 50 / 850 + 0.001 })).best, "vendor", "a gain just under the margin: vendor")
  eq(V.Compute(with({ margin = 0 })).best, "ah", "margin 0: off, the AH wins whenever it nets more")
  eq(V.Compute(with({})).ahHeld, nil, "no margin given: nothing held")
  eq(V.Compute(with({ margin = -1 })).gate, 0, "a negative margin is none")
  eq(V.Compute(with({ vendor = 900, margin = 0 })).best, "vendor", "a tie: vendor, margin or none")
  r = V.Compute(with({ vendor = 10, junk = true }))
  eq(r.best, "vendor", "junk: vendor though the AH nets 890c more"); eq(r.ahHeld and r.ahHeld.why, "junk", "held as junk")
  eq(RUtext(r):find("never sold", 1, true) ~= nil, true, "runner-up row says you never sold one: " .. RUtext(r))
  r = V.Compute(with({ vendor = 10, junk = true, de = 2000, canDE = true }))
  eq(r.best .. "/" .. tostring(r.runner), "de/vendor", "junk with an enchanter: DE still wins, vendor behind it")
  local rows = T.RunnerUpText(r)
  eq(#rows == 2 and rows[1].text:find("beats", 1, true) ~= nil and rows[2].text:find("never sold", 1, true) ~= nil, true,
    "FAL-592: DE over vendor, then the held AH: both rows")
  eq(V.Compute(with({ vendor = false, junk = true })).best, "ah", "junk no vendor buys: the AH stays")
  eq(V.Compute(with({ vendor = 950, junk = true, margin = 0.25 })).ahHeld, nil, "vendor beats the AH anyway: nothing held")
  eq(V.Compute(with({ vendor = false, margin = 0.25 })).best, "ah", "no vendor: no margin to beat")
  -- FAL-700: a sure sale (high confidence, chance and stack share at least V.SURE_CHANCE) needs no margin.
  -- Silk Cloth: about 180c net on the AH against the vendor's 150, 20% over it, under the 25% margin
  local silk = { chance = 0.998, confidence = "high", market = 190, cut = 0.05, deposit = 90, vendor = 150, margin = 0.25 }
  local function silkWith(t) local o = {}; for k, x in pairs(silk) do o[k] = x end; for k, x in pairs(t) do o[k] = x end; return o end
  r = V.Compute(silk)
  eq(r.best, "ah", "a sure sale 20% over the vendor beats it under a 25% margin"); eq(r.sure, true, "marked sure")
  eq(r.gate, 0, "a sure sale is held to no margin"); eq(r.ahHeld, nil, "nothing held")
  r = V.Compute(silkWith({ stack = 216, stackChance = true, listed = 16000 }))
  eq(r.best, "ah", "216 units into 16000 listed still sell: AH"); eq(r.stackShare > V.SURE_CHANCE, true, "share " .. r.stackShare)
  eq(V.Compute(silkWith({ confidence = "medium" })).best, "vendor", "medium confidence keeps the margin")
  eq(V.Compute(silkWith({ chance = 0.9 })).best, "vendor", "a 90% chance keeps the margin")
  -- a stale record (no activity in SellChance.STALE_DAYS) that proved itself keeps its sure sale; an unproven one does not
  eq(V.Compute(silkWith({ confidence = "stale", proven = true })).best, "ah", "stale but proven (431 sold): still sure")
  eq(V.Compute(silkWith({ confidence = "stale" })).best, "vendor", "stale and unproven keeps the margin")
  local SC = A.SellChance
  eq(SC.Proven({ sold = SC.HIGH_SOLD, hours = SC.HIGH_HOURS }), true, "high-confidence evidence is proof")
  eq(SC.Proven({ sold = SC.HIGH_SOLD - 1, hours = 500 }), false, "under HIGH_SOLD sold: not proven")
  eq(SC.Proven({ sold = 400, hours = SC.HIGH_HOURS - 1 }), false, "under HIGH_HOURS posted: not proven")
  eq(V.Compute(silkWith({ noData = true })).best, "vendor", "the no-data prior is never sure")
  r = V.Compute(silkWith({ chance = 0.96, stack = 400, stackChance = true, listed = 0 }))
  eq(r.stackShare < V.SURE_CHANCE and r.best, "vendor", "a stack the market won't take keeps the margin: share " .. r.stackShare)
  eq(V.Compute(silkWith({ junk = true })).best, "vendor", "junk stays vendor when sure")
  eq(V.Compute(silkWith({ vendor = 185 })).best, "vendor", "a sure sale still has to net more than the vendor")
  r = V.Compute(silkWith({ market = 100, de = 170, canDE = true, deMargin = true }))
  eq(r.deHeld and r.deHeld.why, "margin", "disenchant keeps its margin: the sure sale is the AH's")
  -- the wait mark needs the same margin, and never marks junk
  wv = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 900, margin = 0.2 })
  eq(wv.gate, 0.2, "the wait mark reads the verdict's margin")
  eq(V.WaitMark(wv, 1200, 0.05) ~= nil, true, "usual AH nets 1090, over the vendor's 1080 needed: marked")
  eq(V.WaitMark(wv, 1180, 0.05), nil, "usual AH nets 1071 against the 1080 the 20% margin needs: no mark")
  wv = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 900, margin = 0.25 })
  eq(V.WaitMark(wv, 1200, 0.05), nil, "usual AH 190c over the vendor, under a 25% margin: no mark")
  eq(V.WaitMark(wv, 1300, 0.05) ~= nil, true, "usual AH 285c over: marked")
  eq(V.WaitMark(V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 900, junk = true }), 5000, 0.05), nil,
    "junk: no wait mark")
  -- the settings (FAL-603): the defaults, and every switch
  local s = V.Settings(nil)
  eq(V.DEFAULT_MARGIN, 25, "the default margin is 25%")
  eq(s.margin, 0.25, "no settings: a 25% margin")
  eq(s.priceNow and s.deMargin and s.relist and s.stackChance and s.junk, true, "no settings: every policy on")
  eq(V.Settings({}).margin, 0.25, "unset: the default")
  eq(V.Settings({ verdictMargin = 0 }).margin, 0, "0: off"); eq(V.Settings({ verdictMargin = 40 }).margin, 0.4, "a set percent")
  eq(V.Settings({ verdictMargin = 5000 }).margin, 10, "capped at 1000%")
  eq(V.Settings({ verdictMargin = -5 }).margin, 0.25, "negative: the default"); eq(V.Settings({ verdictMargin = "x" }).margin, 0.25, "text: the default")
  eq(V.Settings({ verdictMargin = 0 / 0 }).margin, 0.25, "NaN: the default")
  for key, field in pairs({ verdictPriceNow = "priceNow", verdictDEMargin = "deMargin", verdictRelist = "relist",
    verdictStackChance = "stackChance", verdictJunk = "junk" }) do
    local off = V.Settings({ [key] = false })
    eq(off[field], false, key .. " false: off")
    eq(V.Settings({ [key] = true })[field], true, key .. " true: on")
    for k2, f2 in pairs({ verdictPriceNow = "priceNow", verdictDEMargin = "deMargin", verdictRelist = "relist",
      verdictStackChance = "stackChance", verdictJunk = "junk" }) do
      if k2 ~= key then eq(off[f2], true, key .. " false leaves " .. f2 .. " on") end
    end
  end
  eq(V.Compute({ chance = 0.9, market = 87, cut = 0.05, deposit = 1, vendor = 20, margin = V.Settings({}).margin }).best, "ah",
    "a reagent at 87c against a 20c vendor, default settings: AH")

  -- ## Nets stay fractional (FAL-603): no flooring of the cut, no rounding of the deposit loss
  r = V.Compute({ chance = 0.7, market = 19, cut = 0.05, deposit = 3 })
  near(r.net, 19 * 0.95 - 3 * 0.3, "AH net: 19c less 5% less 30% of a 3c deposit"); near(r.options.ah.cut, 0.95, "the cut is 0.95c, not 0")
  near(r.options.ah.depositLoss, 0.9, "the deposit loss is 0.9c, not 1")
  near(V.Compute({ chance = 1, de = 13, canDE = true, cut = 0.05 }).net, 12.35, "DE net is 13c less 5%")
  -- under 20c the old verdict floored the cut to 0 and let the AH win by a copper: a 10c item against a 10c vendor
  eq(V.Compute({ chance = 0.9, market = 10, cut = 0.05, deposit = 0, vendor = 10 }).best, "vendor", "10c at the AH after its cut is under a 10c vendor")

  -- ## Price now (FAL-603): P = min(V, max(C, V - MAD)), the AH way priced at today's price, never under V - MAD
  local bandage = { market = 12, current = 10, mad = 2, vendor = 10, deposit = 6, chance = 0.9, cut = 0.05, margin = 0.25, priceNow = true,
    relist = true, deMargin = true }
  local function bag(t) local o = {}; for k, x in pairs(bandage) do o[k] = x end; for k, x in pairs(t) do o[k] = x end; return o end
  r = V.Compute(bag({}))
  eq(r.best, "vendor", "Linen Bandage, the AH and the vendor both pay 10c: vendor"); eq(r.options.ah.price, 10, "priced at today's 10c")
  eq(r.options.ah.market, 12, "the market value is kept")
  near(r.options.ah.net, 10 * 0.95 - 6 * 0.1 / 0.9, "bandage AH net: 9.5c less the relist deposit loss")
  eq(r.ahHeld, nil, "an AH under the vendor is not 'held': it just loses")
  r = V.Compute(bag({ priceNow = false, margin = 0 }))
  eq(r.best, "ah", "price now and margin off: the bandage is AH again, as before the fix"); eq(r.options.ah.price, 12, "priced at the market value")
  r = V.Compute(bag({ priceNow = false }))
  eq(r.best .. "/" .. tostring(r.ahHeld and r.ahHeld.why), "vendor/margin", "price now off, 25% margin: 10.7c is under 12.5c")
  eq(V.Compute(bag({ current = 20 })).options.ah.price, 12, "today's price over the value: the value")
  eq(V.Compute(bag({ current = 1 })).options.ah.price, 10, "a dump at 1c: never under V - MAD")
  eq(V.Compute(bag({ current = false })).options.ah.price, 12, "no current price: the value")
  eq(V.Compute(bag({ mad = false })).options.ah.price, 12, "no volatility: the value")
  eq(V.Compute(bag({ current = 11 })).options.ah.price, 11, "today's price between V - MAD and V: today's price")
  r = V.Compute({ market = 24, current = 24, mad = 3, vendor = 13, deposit = 7, chance = 0.85, cut = 0.05, margin = 0.25, priceNow = true, relist = true })
  eq(r.best, "ah", "Linen Cloth: V 24, C 24, vendor 13: AH"); eq(r.options.ah.price, 24, "priced at the value")
  r = V.Compute({ market = 87, current = 87, mad = 8, vendor = 20, deposit = 12, chance = 0.85, cut = 0.05, margin = 0.25, priceNow = true, relist = true })
  eq(r.best, "ah", "Earthroot: V 87, C 87, vendor 20: AH")
  r = V.Compute({ market = 87, current = 1, mad = 8, vendor = 20, deposit = 12, chance = 0.85, cut = 0.05, margin = 0.25, priceNow = true, relist = true })
  eq(r.best, "ah", "Earthroot dumped to 1c: still AH"); eq(r.options.ah.price, 79, "priced at V - MAD")
  -- day high (FAL-701): one dump under a day that priced higher stays at V - MAD; a crash the whole day's scans show is
  -- the price, so Peacebloom that every scan has at 16c is no longer priced at its old 60c
  r = V.Compute({ market = 87, current = 1, mad = 8, dayHigh = 85, vendor = 20, deposit = 12, chance = 0.85, cut = 0.05, margin = 0.25, priceNow = true })
  eq(r.options.ah.price, 79, "one dump at 1c, the day's high 85c: still V - MAD")
  local crash = { market = 68, current = 16, mad = 8, dayHigh = 16, vendor = 5, deposit = 0, chance = 1, cut = 0.05, margin = 0.25, priceNow = true }
  eq(V.Compute(crash).options.ah.price, 16, "the whole day at 16c: priced at 16c")
  crash.dayHigh = 30
  eq(V.Compute(crash).options.ah.price, 30, "today's 16c under a day that reached 30c: the day's high")
  crash.dayHigh, crash.current = 16, 70
  eq(V.Compute(crash).options.ah.price, 68, "a current price over the value: the value, whatever the day's high")
  crash.current, crash.vendor = 16, 13
  eq(V.Compute(crash).best .. "/" .. tostring(V.Compute(crash).ahHeld and V.Compute(crash).ahHeld.why), "vendor/margin",
    "crashed to 16c against a 13c vendor: held by the margin, where the old 60c said AH")

  -- ## Relist (FAL-603): with a chance from real data, the deposit of every failed post until it sells
  local rl = { chance = 0.5, market = 1000, cut = 0.05, deposit = 100, relist = true }
  r = V.Compute(rl)
  near(r.options.ah.depositLoss, 100, "real data, 50%: one failed post a sale on average, deposit x 0.5 / 0.5"); near(r.net, 850, "AH net 850")
  eq(r.relist, true, "the verdict says it relisted")
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, relist = true, noData = true })
  near(r.options.ah.depositLoss, 50, "no data (the prior): deposit x (1 - chance)"); eq(r.relist, nil, "not relisted")
  near(V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100 }).options.ah.depositLoss, 50, "relist off: deposit x (1 - chance)")
  near(V.Compute({ chance = 0.9, market = 1000, cut = 0.05, deposit = 90, relist = true }).options.ah.depositLoss, 10, "90%: deposit / 9")
  near(V.Compute({ chance = 1, market = 1000, cut = 0.05, deposit = 90, relist = true }).options.ah.depositLoss, 0, "a sure sale loses nothing")
  near(V.Compute({ chance = 0.01, market = 1000, cut = 0.05, deposit = 100, relist = true, vendor = 1 }).options.ah.depositLoss, 1000, "capped at the item's price")
  near(V.Compute({ chance = 0, market = 1000, cut = 0.05, deposit = 100, relist = true, vendor = 1 }).options.ah.depositLoss, 1000, "never sells: the whole price")
  near(V.Compute({ chance = 0, market = 1000, cut = 0.05, deposit = 100 }).options.ah.depositLoss, 100, "never sells, relist off: one deposit")
  -- the wait mark loses the same relist deposits
  wv = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 900, relist = true })
  eq(wv.best, "vendor", "relist: 850 under the vendor's 900"); near(V.WaitMark(wv, 1200, 0.05).net, 1200 * 0.95 - 100, "usual AH net with the relist loss")

  -- ## Disenchant margin (FAL-603): DE nets 209 against a 200c vendor
  local dm = { chance = 0.5, vendor = 200, de = 220, canDE = true, cut = 0.05, margin = 0.25, deMargin = true }
  r = V.Compute(dm)
  eq(r.best, "vendor", "DE 9c over the vendor, under the margin: vendor"); eq(r.deHeld and r.deHeld.why, "margin", "DE held for the margin")
  near(r.deHeld.net, 209, "the held DE keeps its net"); near(r.deHeld.gain, 9, "and its gain"); eq(r.runner, nil, "a held DE is no runner-up")
  eq(r.options.de.eligible, false, "and no longer a candidate")
  dm.deMargin = false
  r = V.Compute(dm)
  eq(r.best .. "/" .. tostring(r.deHeld), "de/nil", "margin off for DE: it wins by 9c")
  dm.deMargin, dm.de = true, 260
  eq(V.Compute(dm).best, "vendor", "DE nets 247c, under the 250c the margin needs: vendor")
  dm.de = 280
  eq(V.Compute(dm).best, "de", "DE nets 266c: over 250c, DE")
  dm.margin = 0
  dm.de = 220
  eq(V.Compute(dm).best, "de", "margin 0: DE wins whenever it nets more")
  eq(V.Compute({ chance = 0.5, vendor = 200, de = 220, canDE = nil, cut = 0.05, margin = 0.25, deMargin = true }).deHeld, nil, "no enchanter: nothing held")
  -- the AH and DE are held apart: a held AH leaves DE to beat the vendor
  r = V.Compute({ chance = 0.5, market = 1000, deposit = 100, cut = 0.05, vendor = 850, de = 2000, canDE = true, margin = 0.1, deMargin = true })
  eq(r.best .. "/" .. tostring(r.runner) .. "/" .. tostring(r.ahHeld and r.ahHeld.why), "de/vendor/margin", "DE passes the margin, the AH is held")

  -- ## Stack (FAL-603): a stack of 20 sells only the units the horizon's demand takes; the rest are worth the vendor price
  local stk = { market = 24, vendor = 13, deposit = 7, chance = 0.85, cut = 0.05, stack = 20, stackChance = true, margin = 0.25 }
  local unitNet = 24 * 0.95 - 7 * 0.15
  local share = A.DealMath.Sold(-math.log(0.15), 1, 20, 0) / 20
  r = V.Compute(stk)
  near(r.stackShare, share, "the share of the stack expected to sell: DealMath.Sold of the demand the chance implies")
  eq(share > 0.05 and share < 0.15, true, "about 1.8 of 20 units: " .. share)
  near(r.options.ah.net, share * unitNet + (1 - share) * 13, "the per-unit net: sold units at the AH's net, the rest at the vendor price")
  near(r.options.ah.unitNet, unitNet, "the net of a unit that sells is kept"); near(r.options.ah.sold, share * 20, "units expected to sell")
  eq(r.options.ah.stack, 20, "of 20")
  eq(r.best .. "/" .. tostring(r.ahHeld and r.ahHeld.why), "vendor/margin", "the stack's AH gain is too small to pass the margin")
  stk.stack = 1
  eq(V.Compute(stk).best .. "/" .. tostring(V.Compute(stk).stackShare), "ah/nil", "one unit: the verdict as before, the AH")
  stk.stack = 20; stk.stackChance = false
  r = V.Compute(stk)
  eq(r.best, "ah", "the stack setting off: as before"); near(r.net, unitNet, "the unit net"); eq(r.stackShare, nil, "no share")
  stk.stackChance = true; stk.vendor = nil
  r = V.Compute(stk)
  near(r.net, share * unitNet, "no vendor buys the rest: they count 0"); eq(r.best, "ah", "the AH is the only way")
  stk.vendor, stk.margin = 13, 0
  r = V.Compute(stk)
  eq(r.best, "ah", "margin 0: the stack's AH wins by its few sold units")
  near(r.net, share * unitNet + (1 - share) * 13, "net x 20 is the stack's total")
  -- more units listed ahead sell more of the stack (the queue share of the model)
  stk.listed = 400
  eq(V.Compute(stk).stackShare > share, true, "more listed units: the demand that makes one unit sell at 85% is bigger")
  eq(V.Compute({ chance = 0, market = 24, vendor = 13, deposit = 7, cut = 0.05, stack = 20, stackChance = true }).net, 13, "chance 0: the whole stack at the vendor price")
  -- a wait mark for a stack applies the share too
  wv = V.Compute({ market = 24, vendor = 30, deposit = 7, chance = 0.85, cut = 0.05, stack = 20, stackChance = true })
  eq(wv.best, "vendor", "a 30c vendor: vendor")
  near(V.WaitMark(wv, 100, 0.05).net, wv.stackShare * (100 * 0.95 - 7 * 0.15) + (1 - wv.stackShare) * 30, "wait mark: the stack's share of the usual price's net")

  -- ## Disenchant: picked only when a character is known to disenchant. The DE value (gross mat prices)
  -- nets the same cut as the AH option.
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 200, de = 1000, canDE = true })
  eq(r.best, "de", "DE wins with an enchanter"); eq(r.runner, "ah", "AH runner-up behind DE"); eq(r.margin, 50, "DE margin")
  eq(r.options.de.net, 950, "DE net after the cut")
  eq(RUtext(r):find("DISENCHANT", 1, true) ~= nil and RUtext(r):find("beats", 1, true) ~= nil
    and RUtext(r):find("AH", 1, true) ~= nil, true, "DE text: " .. RUtext(r))
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 200, de = 940, canDE = true })
  eq(r.best, "ah", "940 gross DE nets 893: AH (900) wins")
  r = V.Compute({ chance = 0.5, market = 2000, cut = U.Cut("blackwater"), deposit = 0, de = 1000, canDE = true })
  eq(r.options.de.net, 850, "DE net at the Blackwater cut")
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 200, de = 950, canDE = nil })
  eq(r.best, "ah", "unknown DE ability: never picked"); eq(r.options.de.eligible, false, "DE kept as info")
  eq(r.runner, "vendor", "info-only DE is not the runner-up")
  eq(RUtext(r):find("isenchant", 1, true), nil, "DE ability unknown: not in the runner-up text")
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = 100, vendor = 200, de = 950, canDE = false })
  eq(RUtext(r):find("isenchant", 1, true), nil, "nobody can disenchant: not in the runner-up text")
  eq(RUtext(V.Compute({ chance = 0.5, market = 1000, de = 950, canDE = true })):find("disenchant", 1, true) ~= nil, true,
    "DE as a candidate: named in the runner-up text")
  eq(V.Compute({ chance = 0.5, de = 950, canDE = false }), nil, "DE alone without ability: no verdict")
  r = V.Compute({ chance = 0.5, vendor = 500, de = 400, canDE = true })
  eq(RUtext(r):find("VENDOR", 1, true) ~= nil and RUtext(r):find("beats", 1, true) ~= nil
    and RUtext(r):find("disenchant", 1, true) ~= nil, true, "vendor over DE text: " .. RUtext(r))

  -- ## Missing vendor price
  eq(V.Deposit(nil, nil, 1, nil), nil, "no deposit without vendor price or learned deposit")
  r = V.Compute({ chance = 0.5, market = 1000, cut = 0.05, deposit = nil })
  eq(r.best, "ah", "AH only"); eq(r.net, 950, "unknown deposit counts 0"); eq(r.runner, nil, "no runner-up")
  eq(RUtext(r), nil, "no runner-up: no runner-up line")
  eq(V.Compute({ chance = 0.5, vendor = 40 }).best, "vendor", "no AH price: vendor")
  eq(V.Compute({ chance = 0.5 }), nil, "no value: no verdict")
  eq(V.Compute({ chance = 0.5, market = 0, vendor = 0 }), nil, "zero values: no verdict")

  -- ## FAL-603 review: a held DE shows, an AH that nets nothing is no way, a split stack is priced for the units it sells
  -- DE nets 11 against a 10c vendor: under the 25% margin (12.5), so vendor, and the tooltip says why
  r = V.Compute({ chance = 0.5, vendor = 10, de = 11 / 0.95, canDE = true, cut = 0.05, margin = 0.25, deMargin = true })
  eq(r.best, "vendor", "DE 11 under a 25% margin over the 10c vendor: vendor")
  near(r.deHeld and r.deHeld.net, 11, "the held DE keeps its net")
  eq(T.VerdictWord(r) and T.VerdictWord(r):find("VENDOR", 1, true) ~= nil, true, "a held DE still gives the verdict word")
  eq(RUtext(r) and RUtext(r):find("Disenchant would net", 1, true) ~= nil, true, "a held DE has its row: " .. tostring(RUtext(r)))
  local heldRows = T.RunnerUpText(V.Compute({ chance = 0.5, market = 12, deposit = 0, cut = 0, vendor = 10, de = 11 / 0.95, canDE = true,
    margin = 0.25, deMargin = true }))
  eq(type(heldRows) == "table" and #heldRows == 2 and heldRows[1].text:find("AH would net", 1, true) ~= nil
    and heldRows[2].text:find("Disenchant would net", 1, true) ~= nil, true, "a held AH and a held DE: both rows")
  -- relisting an item that never sells loses the whole price: the AH nets nothing and is no way to sell it
  eq(V.Compute({ chance = 0, market = 100, cut = 0.05, deposit = 10, relist = true }), nil, "a real 0% chance with relist: no AH, no verdict")
  eq(V.Compute({ chance = 0, market = 100, cut = 0.05, deposit = 10, relist = true, vendor = 5 }).best, "vendor", "and the vendor wins")
  eq(V.Compute({ chance = 0, market = 100, cut = 0.05, deposit = 10 }).best, "ah", "one post's deposit: the AH still nets 85")
  -- SA.HoldBack with a context prices a split item again for the units it sells
  do
    local realHeld, realEval = SA.HeldUnits, SA.Evaluate
    local seen
    SA.HeldUnits = function() return 90 end
    SA.Evaluate = function(it) seen = it.count; return { best = "ah", net = 7 } end
    local it = { itemID = 4242, count = 100, evalCount = 100, verdict = { best = "ah", net = 1 } }
    local ok, list = pcall(SA.HoldBack, {}, { it }, NOW, {})
    local ok2 = pcall(function()
      seen = nil
      SA.HoldBack({}, { { itemID = 4242, count = 100, evalCount = 100, verdict = { best = "ah", net = 1 } } }, NOW)
    end)
    local seenNoCtx = seen
    SA.HeldUnits, SA.Evaluate = realHeld, realEval
    eq(ok and ok2, true, "HoldBack ran: " .. tostring(list))
    eq(it.count .. "/" .. it.verdict.net .. "/" .. it.evalCount, "10/7/10", "the 10 units for sale are priced again as 10")
    eq(list[2] and list[2].held and list[2].count, 90, "the 90 held units are their own copy")
    eq(seenNoCtx, nil, "without a context nothing is priced again")
  end

  -- ## Deposits: Forever formula from the vendor price, learned from postings (Blackwater normalised)
  local d, src = V.Deposit(nil, 200, 1, nil)
  eq(d, 10, "faction formula 5% of vendor per 2 h"); eq(src, "formula", "formula source")
  eq((V.Deposit(nil, 200, 1, "blackwater")), 50, "blackwater formula 25% of vendor per 2 h")
  local learned = V.LearnedDeposits({
    { itemID = 5, qty = 2, duration = 2, deposit = 160, t = NOW - 50 },             -- 8 h: 160 / 2 / 4 = 20
    { itemID = 5, qty = 1, duration = 1, deposit = 999, t = NOW - 500 },            -- older, ignored
    { itemID = 6, qty = 1, duration = 1, deposit = 250, t = NOW, ah = "blackwater" }, -- 250 / 5 = 50
    { itemID = 7, qty = 1, duration = 1, deposit = 0, t = NOW },                     -- no deposit
  })
  eq(learned[5].base, 20, "learned per unit 2 h deposit, newest posting")
  eq(learned[5].duration, 2, "learned with the posting's duration")
  eq(learned[6].base, 50, "blackwater posting normalised to faction")
  eq(learned[7], nil, "zero deposit not learned")
  d, src = V.Deposit(learned[5], 200, 1, nil)
  eq(d, 20, "learned deposit beats the formula"); eq(src, "recorded", "recorded source")
  eq((V.Deposit(learned[5], 200, 1, "blackwater")), 100, "learned deposit scaled to blackwater")
  eq((V.Deposit(learned[5], 200, 2, nil)), 80, "learned deposit at its own 8 h duration")

  -- ## Skips
  eq(SA.SkipReason({ bound = true }), "soulbound", "soulbound skipped")
  eq(SA.SkipReason({ classID = 12 }), "quest", "quest class skipped")
  eq(SA.SkipReason({ quest = true }), "quest", "quest item skipped")
  eq(SA.SkipReason({ openable = true }), "openable", "openable skipped")
  eq(SA.SkipReason({ classID = 15 }), nil, "junk is not skipped")
  local f = SA.TooltipFlags({ lines = { { leftText = "Heavy Junkbox" }, { leftText = "Locked" } } })
  eq(f.openable, true, "Locked line: lockbox")
  f = SA.TooltipFlags({ lines = { { leftText = "Small Clam" }, { leftText = "<Right Click to Open>" } } })
  eq(f.openable, true, "Right Click to Open: openable")
  f = SA.TooltipFlags({ lines = { { leftText = "Hearthstone" }, { leftText = "Soulbound" } } })
  eq(f.bound, true, "soulbound line"); eq(f.openable, nil, "not openable")
  eq(SA.TooltipFlags({ lines = { { leftText = "Quest Item" } } }).quest, true, "quest item line")
  issecretvalue = function(v) return v == "Soulbound" end
  eq(SA.TooltipFlags({ lines = { { leftText = "Soulbound" } } }).bound, nil, "secret line not read")
  issecretvalue = nil
  eq(next(SA.TooltipFlags(nil)), nil, "no data no flags")
  f = SA.TooltipFlags({ lines = { { leftText = "Bracers" }, { leftText = "Soulbound" } } })
  eq(f.soul, true, "Soulbound line: soul"); eq(f.account, nil, "Soulbound is not account-bound")
  f = SA.TooltipFlags({ lines = { { leftText = "Account Bound" } } })
  eq(f.bound and f.account, true, "account-bound line"); eq(f.soul, nil, "account-bound is not soulbound")
  eq(SA.TooltipFlags({ lines = { { leftText = "This Item Begins a Quest" } } }).starts, true, "quest starter line")

  -- ## Bound and quest items: what a quest uses, how the rest is priced
  local log = { names = { ["gnoll paw"] = true, ["murloc fin"] = true }, items = { [77] = true }, partial = false }
  eq(SA.QuestUse({ itemID = 1, name = "Gnoll Paw" }, log), true, "an item objective names it: in use")
  eq(SA.QuestUse({ itemID = 2, name = "Murloc Fin" }, log), true, "a finished objective still needs the item to turn in")
  eq(SA.QuestUse({ itemID = 77, name = "Rod" }, log), true, "a quest hands it out to use")
  eq(SA.QuestUse({ itemID = 3, name = "Old Letter" }, log), false, "no quest uses it")
  eq(SA.QuestUse({ itemID = 3, name = "Old Letter", starts = true }, log), true, "it begins a quest: in use")
  eq(SA.QuestUse({ itemID = 3, name = "Old Letter" }, nil), nil, "quest log unreadable: unknown")
  eq(SA.QuestUse({ itemID = 3 }, log), nil, "no name: unknown")
  eq(SA.QuestUse({ itemID = 3, name = "Old Letter" }, { names = {}, items = {}, partial = true }), nil,
    "partial log, not named: unknown")
  eq(SA.QuestUse({ itemID = 1, name = "Gnoll Paw" }, { names = { ["gnoll paw"] = true }, items = {}, partial = true }), true,
    "partial log, named: in use")
  local qctx = { log = log }
  local p = SA.Plan({ itemID = 9, bound = true, soul = true }, qctx)
  eq(p.noAH and p.deSelf and p.why == "soulbound" and not p.skip, true, "soulbound: priced, no AH, only this character disenchants")
  p = SA.Plan({ itemID = 9, bound = true, account = true }, qctx)
  eq(p.noAH == true and not p.deSelf, true, "account-bound: no AH, any character disenchants")
  p = SA.Plan({ itemID = 9, bound = true }, qctx)
  eq(p.deSelf, true, "bound, kind unknown: only this character disenchants")
  p = SA.Plan({ itemID = 1, name = "Gnoll Paw", quest = true }, qctx)
  eq(p.skip == "quest" and p.inUse == true, true, "quest item a quest uses: not priced, in use")
  p = SA.Plan({ itemID = 3, name = "Old Letter", quest = true }, qctx)
  eq(p.quest and p.noAH and p.why == "quest" and not p.skip, true, "quest item no quest uses: priced without the AH")
  p = SA.Plan({ itemID = 3, name = "Old Letter", classID = 12 }, qctx)
  eq(p.quest == true and not p.noAH, true, "quest class without the Quest Item line: the AH stays a way")
  p = SA.Plan({ itemID = 3, name = "Old Letter", quest = true }, { log = false })
  eq(p.skip == "quest" and not p.inUse, true, "quest log unreadable: skipped, never destroyed")
  eq(SA.Plan({ openable = true, bound = true }, qctx).skip, "openable", "openable skipped first")
  eq(next(SA.Plan({ itemID = 9 }, qctx)), nil, "a free item: no limits")
  eq(T.VerdictWord({ best = "vendor", net = 40, bound = true }):find("VENDOR", 1, true) ~= nil, true,
    "bound item: the one way left is still shown")
  eq(T.VerdictWord(SA.DESTROY):find("DESTROY", 1, true) ~= nil, true, "unused worthless quest item: DESTROY")
  eq(T.VerdictWord(SA.QUEST_KEEP):find("KEEP", 1, true) ~= nil, true, "quest item in use: KEEP")

  -- ## Profession tools (FAL-311): a tool this character's profession uses is kept, not sold
  local KNIFE, ARMY_KNIFE = 7005, 260811 -- Skinning Knife: a one-hand Miscellaneous weapon (2, 14) on Forever
  local skinner, miner = { profs = { [393] = true } }, { profs = { [186] = true } }
  eq(SA.Plan({ itemID = KNIFE, classID = 2, subClassID = 14 }, skinner).tool, true, "a skinner's Skinning Knife: kept")
  eq(next(SA.Plan({ itemID = KNIFE, classID = 2, subClassID = 14 }, miner)), nil, "a miner's Skinning Knife: priced like the rest")
  eq(SA.Plan({ itemID = KNIFE, classID = 2, subClassID = 14 }, { profs = false }).tool, true, "professions unknown: the tool is kept")
  eq(next(SA.Plan({ itemID = 9, classID = 2, subClassID = 14 }, skinner)), nil, "another Miscellaneous weapon: priced like the rest")
  eq(SA.Plan({ itemID = 9, classID = 2, subClassID = 20 }, { profs = { [356] = true } }).tool, true, "an angler's fishing pole: kept")
  eq(next(SA.Plan({ itemID = 9, classID = 2, subClassID = 20 }, skinner)), nil, "a fishing pole without Fishing: priced")
  eq(SA.Plan({ itemID = ARMY_KNIFE, classID = 7, subClassID = 1 }, miner).tool, true, "a multi-tool: kept for any profession it serves")
  p = SA.Plan({ itemID = 6218, bound = true, soul = true }, { profs = { [333] = true } })
  eq(p.tool and p.noAH and p.why == "soulbound", true, "a soulbound Runed Copper Rod: kept, still bound")
  eq(T.VerdictWord(SA.TOOL_KEEP):find("KEEP", 1, true) ~= nil, true, "a tool in use: KEEP")

  -- ## Polestar (FAL-499): an item a quest or guide step ahead still needs is kept; its false is "not known"
  do
    local savedP, needed = Polestar, { [777] = true }
    Polestar = { API = { version = 1, IsItemNeeded = function(id) return needed[id] == true end } }
    eq(SA.Plan({ itemID = 777 }, {}).polestar, true, "Polestar needs an item: kept")
    eq(SA.Plan({ itemID = 778 }, {}).polestar, nil, "Polestar does not name an item: priced like the rest")
    eq(SA.Plan({ itemID = 777, openable = true }, {}).skip, "openable", "an openable item is still skipped")
    -- a quest item no quest in the log uses, one a guide step ahead needs: kept, priced without the AH
    local log = { items = {}, names = {}, partial = false }
    local p = SA.Plan({ itemID = 777, name = "Gnoll Paw", quest = true }, { log = log })
    eq(p.polestar and p.quest and p.noAH and p.skip == nil, true, "a quest item a guide step needs: kept, not skipped")
    p = SA.Plan({ itemID = 778, name = "Gnoll Paw", quest = true }, { log = log })
    eq(p.polestar == nil and p.quest, true, "the same quest item Polestar does not name: as before")
    -- the quest log's own answer stays: Polestar's false never frees an item a quest in the log uses
    log.names["gnoll paw"] = true
    p = SA.Plan({ itemID = 778, name = "Gnoll Paw", quest = true }, { log = log })
    eq(p.skip == "quest" and p.inUse, true, "a quest in the log uses it, Polestar says nothing: still kept")
    Polestar = nil
    eq(SA.Plan({ itemID = 777 }, {}).polestar, nil, "without Polestar nothing changes")
    Polestar = { API = { version = 1, IsItemNeeded = function() error("quest database") end } }
    eq(SA.Plan({ itemID = 777 }, {}).polestar, nil, "a failing Polestar counts as none")
    Polestar = savedP
    eq(T.VerdictWord(SA.POLESTAR_KEEP):find("KEEP", 1, true) ~= nil, true, "an item Polestar needs: KEEP")
  end
  do
    local oldGP, oldGPI = GetProfessions, GetProfessionInfo
    local lines = { 2947, 186 }
    GetProfessions = function() return 1, nil, nil, 2, nil end
    GetProfessionInfo = function(i) return "Prof", 1, 75, 150, 2, 0, lines[i] end
    local have = SA.Professions()
    eq(have and have[393] and have[186] and not have[2947], true, "Forever's tier skill lines read as their profession")
    GetProfessions, lines = function() return 1, 2 end, { 773, 2944 } -- a scribe and herbalist
    have = SA.Professions()
    eq(have and have[773] and have[182] and not have[393], true, "every profession line it names counts, tool or not")
    eq(SA.Plan({ itemID = KNIFE }, { profs = have }).tool, nil, "a scribe's Skinning Knife: priced like the rest")
    GetProfessions = function() return nil end
    eq(next(SA.Professions() or { false }), nil, "no profession learned: none, not unknown")
    GetProfessions, lines = function() return 1 end, { "secret" }
    eq(SA.Professions(), nil, "a profession without a readable skill line: unknown")
    GetProfessionInfo = function() error("not yet") end
    eq(SA.Professions(), nil, "GetProfessionInfo fails: unknown")
    GetProfessions = function() error("not yet") end
    eq(SA.Professions(), nil, "GetProfessions fails: unknown")
    GetProfessions, GetProfessionInfo = nil, nil
    eq(SA.Professions(), nil, "no profession API: unknown")
    GetProfessions, GetProfessionInfo = oldGP, oldGPI
  end

  -- ## Item types inside a sell-way group
  A.StatsMore.ResetCache()
  local function typeKey(c, sc) return (SA.TypeOf(c, sc)) end
  eq(typeKey(7, 5), "7:5", "trade goods split by subclass"); eq(typeKey(7, 9), "7:9", "herbs apart from cloth")
  eq(typeKey(7, 11), "7", "other trade goods: the class"); eq(typeKey(7, nil), "7", "trade goods, no subclass")
  eq(typeKey(0, 1), "0:1", "potions"); eq(typeKey(0, 5), "0:5", "food and drink"); eq(typeKey(0, 7), "0", "bandages: consumable")
  eq(typeKey(9, 3), "9", "recipes merge across professions"); eq(typeKey(2, 7), "2", "weapons merge across kinds")
  eq(typeKey(4, 1), typeKey(4, 4), "armor merges across kinds")
  eq(typeKey(12, 0), "other", "quest items: Other"); eq(typeKey(15, 2), "other", "miscellaneous: Other")
  eq(typeKey(nil, nil), "other", "unknown class: Other")
  eq(select(2, SA.TypeOf(7, 7)), "Metal & Stone", "English fallback name"); eq(select(2, SA.TypeOf(9)), "Recipe", "class name fallback")
  do
    local oldG, oldS = GetItemClassInfo, GetItemSubClassInfo
    A.StatsMore.ResetCache()
    GetItemClassInfo = function(c) return "Class" .. c end
    GetItemSubClassInfo = function(c, s) return "Sub" .. c .. ":" .. s end
    eq(select(2, SA.TypeOf(7, 5)), "Sub7:5", "the client's subclass name wins")
    eq(select(2, SA.TypeOf(4, 1)), "Class4", "the client's class name wins")
    GetItemClassInfo, GetItemSubClassInfo = oldG, oldS
    A.StatsMore.ResetCache()
  end
  local function bagItem(id, count, net, c, sc) return { itemID = id, count = count, classID = c, subClassID = sc, verdict = { best = "ah", net = net } } end
  local tg = SA.Group({
    bagItem(1, 10, 10, 7, 5), bagItem(2, 1, 500, 4, 1), bagItem(3, 5, 30, 7, 9), bagItem(4, 2, 40, 7, 5),
    bagItem(5, 1, 300, 0, 1), bagItem(6, 1, 20, nil, nil), bagItem(7, 4, 25, 7, 9),
  })
  local tgg = tg.groups[1]
  local tord = {}
  for _, t in ipairs(tgg.types) do
    local ids = {}
    for _, it in ipairs(t.items) do ids[#ids + 1] = it.itemID end
    tord[#tord + 1] = t.key .. "=" .. t.total .. "/" .. t.count .. ":" .. table.concat(ids, ",")
  end
  eq(table.concat(tord, " "), "4=500/1:2 0:1=300/1:5 7:9=250/9:3,7 7:5=180/12:1,4 other=20/1:6",
    "types by subtotal desc, items by value desc inside, units counted")
  eq(tg.total, 1250, "the grand total does not depend on the types"); eq(tgg.total, 1250, "the group total does not either")
  eq(SA.Types(tgg), tgg.types, "7 items in 5 types: sub-headers")
  local few = SA.Group({ bagItem(1, 1, 10, 7, 5), bagItem(2, 1, 20, 4, 1), bagItem(3, 1, 30, 7, 9), bagItem(4, 1, 40, 0, 1), bagItem(5, 1, 50, nil, nil) })
  eq(SA.Types(few.groups[1]), nil, "5 items or fewer: no sub-headers")
  local one = SA.Group({ bagItem(1, 1, 10, 7, 5), bagItem(2, 1, 20, 7, 5), bagItem(3, 1, 30, 7, 5), bagItem(4, 1, 40, 7, 5), bagItem(5, 1, 50, 7, 5), bagItem(6, 1, 60, 7, 5) })
  eq(SA.Types(one.groups[1]), nil, "one type only: the group header says it")

  -- ## Who can disenchant
  eq(SA.CanDisenchant({}), nil, "nothing known")
  eq(SA.CanDisenchant({ canDE = { a = false }, inv = { a = {}, b = {} } }), nil, "an alt not checked: unknown")
  eq(SA.CanDisenchant({ canDE = { a = false, b = false }, inv = { a = {}, b = {} } }), false, "nobody can")
  eq(SA.CanDisenchant({ canDE = { a = false, b = true } }), true, "an alt can")
  A.DB.Get().settings.ignoredChars = { g = true }
  eq(SA.CanDisenchant({ canDE = { a = false, g = true }, inv = { a = {}, g = {} } }), false, "an ignored enchanter does not count")
  eq(SA.CanDisenchant({ canDE = { a = false }, inv = { a = {}, g = {} } }), false, "an ignored alt never checked: still known")
  eq(SA.CanDisenchant({ canDE = { g = false }, inv = { g = {} } }), nil, "only ignored characters checked: unknown")
  A.DB.Get().settings.ignoredChars = nil

  -- ## Evaluate with game data: own sell-through and learned deposits
  local oldAuctionator, oldCI, oldGI0 = Auctionator, C_Item, GetItemInfo
  Auctionator = { API = { v1 = {
    GetAuctionPriceByItemID = function(_, id) return ({ [500] = 1000, [501] = 200 })[id] end,
    GetDisenchantPriceByItemID = function(_, id) return ({ [500] = 2000 })[id] end,
  } } }
  -- vendor prices come from the client's sellPrice (GetItemInfo's 11th value), never from Auctionator
  local SELL = { [500] = 100, [501] = 250, [502] = 40, [503] = 70, [7005] = 30 }
  local function withSell(get)
    return function(x, ...)
      local id = type(x) == "number" and x or U.ItemIDFromLink(x)
      local n, l, q, il, e1, e2, e3, e4, e5, e6, s, cls, sub = get(x, ...)
      return n, l, q, il, e1, e2, e3, e4, e5, e6, SELL[id] or s, cls, sub
    end
  end
  if C_Item and C_Item.GetItemInfo then C_Item = setmetatable({ GetItemInfo = withSell(C_Item.GetItemInfo) }, { __index = C_Item }) end
  GetItemInfo = withSell(GetItemInfo or function() end)
  fresh(); A.Data.Changed()
  local db = A.DB.Get()
  -- earlier tests replace these adapter reads for good: price through Auctionator's id API again
  local H = A.History
  local oldCurrent, oldByKey, oldHistory = H.Current, H.PriceByKey, H.History
  H.Current = function(id) return Auctionator.API.v1.GetAuctionPriceByItemID(nil, id) end
  H.PriceByKey = function() return nil end
  H.History = function() return {} end
  local item = { itemID = 500, name = "Thing" }
  local v = SA.Evaluate(item, SA.Context(db, NOW, "faction"))
  eq(v.best, "ah", "no ability known: AH over DE")
  eq(v.duration, 3, "never posted: priced as a 24 h post")
  eq(v.deposit, 60, "formula deposit 5% x 12 of vendor 100")
  local c0 = A.SellChance.Chance(500, { db = db, now = NOW, ah = "faction" })
  near(v.net, 1000 - 50 - 60 * (1 - c0.chance), "AH net with the formula deposit at SellChance's prior estimate")
  eq(v.depositSource, "formula", "formula deposit"); eq(v.confidence, "inferred", "never posted: SellChance's prior estimate")
  eq(v.chance, c0.chance, "the prior estimate, not a fixed 50%"); eq(v.hours, c0.horizon, "for SellChance's horizon")
  -- one 2 h posting of 4 with a 160 deposit: 3 sold, 1 expired
  db.postings[1] = { id = 1, itemID = 500, itemName = "Thing", qty = 4, duration = 1, deposit = 160, unit = 1000,
    state = "expired", t = NOW - 7200, char = "Hero-Realm" }
  db.sales[1] = { id = 2, itemID = 500, itemName = "Thing", qty = 3, gross = 3000, cut = 150, t = NOW - 3600, char = "Hero-Realm", postingId = 1 }
  db.failures[1] = { id = 3, itemID = 500, itemName = "Thing", qty = 1, kind = "expired", depositLost = 40, t = NOW, char = "Hero-Realm", postingId = 1 }
  A.Data.Changed()
  v = SA.Evaluate(item, SA.Context(db, NOW, "faction"))
  local c = A.SellChance.Chance(500, { db = db, now = NOW, ah = "faction" })
  eq(v.confidence ~= "inferred", true, "own sell chance used"); eq(c.horizon, 24, "horizon: 24 h, though posted at 2 h")
  eq(v.options.ah.chance, c.chance, "SellChance at its horizon"); eq(v.hours, 24, "verdict names the horizon")
  -- the deposit is for the post the chance is for: a 24 h post, not the 2 h one the deposit was learned from
  eq(v.duration, 3, "deposit priced at the horizon's duration")
  eq(A.Verdict.DURATION_HOURS[v.duration], v.hours, "deposit duration and chance hours match")
  eq(c.chance > 0 and c.chance < 1, true, "a real chance (" .. c.chance .. ")")
  eq(v.depositSource, "recorded", "learned deposit used"); eq(v.deposit, 480, "deposit 160 / 4 units at 2 h, x12 for 24 h")
  eq(v.relist, true, "a chance from real data: the deposit is lost until it sells")
  near(v.options.ah.depositLoss, math.min(480 * (1 - c.chance) / c.chance, 1000), "deposit 480 x (1 - chance) / chance, capped at the price")
  near(v.net, 1000 - 50 - v.options.ah.depositLoss, "AH net with own history")
  local facNet = v.net
  -- At Blackwater every input is the Blackwater one: Auctionator's price counts only while it is the neutral AH's
  local homeCurrent = H.Current
  H.Current = function(id) return homeCurrent(id), true end
  A.Data.Changed()
  v = SA.Evaluate(item, SA.Context(db, NOW, "blackwater"))
  local cBW = A.SellChance.Chance(500, { db = db, now = NOW, ah = "blackwater" })
  eq(v.confidence, "inferred", "faction postings do not give a Blackwater sell chance")
  eq(v.relist, nil, "the prior is no data: no relist")
  near(v.options.ah.net, 1000 - 150 - 2400 * (1 - cBW.chance), "blackwater: 15% cut and 5x deposit at the prior estimate")
  H.Current = homeCurrent
  H.Bump() -- Auctionator's reading changed: ValueOf's cache rebuilds
  A.Data.Changed()
  v = SA.Evaluate(item, SA.Context(db, NOW, "blackwater"))
  eq(v.options.ah, nil, "AHL-166: a faction price never prices a Blackwater sale")
  db.canDE = { ["Hero-Realm"] = true }
  v = SA.Evaluate(item, SA.Context(db, NOW, "faction"))
  eq(v.best, "de", "enchanter known: DE picked"); eq(v.runner, "ah", "AH runner-up")
  db.canDE = nil
  v = SA.Evaluate({ itemID = 501 }, SA.Context(db, NOW, "faction"))
  eq(v.best, "vendor", "cheap AH price: vendor"); eq(v.net, 250, "vendor net")
  -- FAL-345: an item the client has not loaded has no vendor price yet, though Auctionator's vendor cache has one: what
  -- a merchant charges, 4 times what a vendor pays (60 here). No vendor way until it loads, then the real one.
  Auctionator.API.v1.GetVendorPriceByItemID = function(_, id) return id == 504 and 4 * 60 or nil end
  eq(H.VendorPrice(504), nil, "not loaded: no vendor price, never Auctionator's merchant price")
  SA.waiting[504] = nil
  eq(SA.Evaluate({ itemID = 504 }, SA.Context(db, NOW, "faction")), nil, "not loaded, no AH price: no verdict, no vendor way")
  eq(SA.waiting[504], true, "the item waits for its data")
  local realRequest, requests = SA.Request, 0
  SA.Request = function() requests = requests + 1 end
  eq(SA.ItemLoaded(9999), false, "an item nobody waits for changes nothing"); eq(requests, 0, "no rebuild for it")
  SELL[504] = 60
  eq(SA.ItemLoaded(504), true, "its GET_ITEM_INFO_RECEIVED is ours"); eq(requests, 1, "the bag list is built again")
  eq(SA.ItemLoaded(504), false, "only once")
  SA.Request = realRequest
  v = SA.Evaluate({ itemID = 504 }, SA.Context(db, NOW, "faction"))
  eq(v and v.best, "vendor", "loaded: vendor"); eq(v and v.net, 60, "at what a vendor pays")
  Auctionator.API.v1.GetVendorPriceByItemID, SELL[504] = nil, nil
  -- bound: no AH way; a soulbound item disenchants only when this character can
  db.canDE = { ["Alt-Realm"] = true }
  v = SA.Evaluate({ itemID = 500, noAH = true, deSelf = true }, SA.Context(db, NOW, "faction"))
  eq(v.best == "vendor" and v.options.ah == nil and v.bound == true, true, "soulbound, an alt enchants: vendor, no AH")
  eq(v.runner, nil, "soulbound: the alt's disenchant is no runner-up")
  v = SA.Evaluate({ itemID = 500, noAH = true }, SA.Context(db, NOW, "faction"))
  eq(v.best, "de", "account-bound, an alt enchants: disenchant")
  db.canDE = { ["Hero-Realm"] = true }
  v = SA.Evaluate({ itemID = 500, noAH = true, deSelf = true }, SA.Context(db, NOW, "faction"))
  eq(v.best == "de" and v.runner == "vendor", true, "soulbound, this character enchants: disenchant over vendor")
  -- its Enchanting skill, when known, must reach the item's level
  local oldSkill, oldInfo, oldGI = A.DEDeals.Skill, C_Item, GetItemInfo
  C_Item = nil
  local INFO = { [500] = { 40, 100 }, [501] = { 5, 250 }, [503] = { 5, 70 }, [998] = { 5, 0 }, [7005] = { 5, 30 } } -- ilvl, sell price
  GetItemInfo = function(id)
    local i = INFO[type(id) == "number" and id or U.ItemIDFromLink(id)]
    if i then return "Item", nil, 2, i[1], 1, "", "", 1, "", 0, i[2] end
  end
  A.DEDeals.Skill = function() return 50 end
  v = SA.Evaluate({ itemID = 500, noAH = true, deSelf = true }, SA.Context(db, NOW, "faction"))
  eq(v.best, "vendor", "soulbound, enchanting 50 < 100 for item level 40: no disenchant")
  A.DEDeals.Skill = function() return 100 end
  v = SA.Evaluate({ itemID = 500, noAH = true, deSelf = true }, SA.Context(db, NOW, "faction"))
  eq(v.best, "de", "soulbound, enchanting 100 reaches item level 40: disenchant")
  A.DEDeals.Skill = oldSkill
  db.canDE = nil
  -- FAL-591: junk with no sale evidence says vendor, the rest needs the margin (settings.verdictMargin, 25% unset)
  local JQ, plainGI, plainPrice = 0, GetItemInfo, Auctionator.API.v1.GetAuctionPriceByItemID
  GetItemInfo = function(id)
    if (type(id) == "number" and id or U.ItemIDFromLink(id)) == 505 then return "Rag", nil, JQ, 5, 1, "", "", 1, "", 0, 10 end
    return plainGI(id)
  end
  Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) if id == 505 then return 500 end return plainPrice(_, id) end
  H.Bump(); A.Data.Changed()
  eq(A.SellChance.Chance(505, { db = db, now = NOW, ah = "faction" }).noData, true, "505 never posted, never scanned: no sale evidence")
  local function verdict(classID) A.Data.Changed(); return SA.Evaluate({ itemID = 505, classID = classID }, SA.Context(db, NOW, "faction")) end
  v = verdict(7)
  eq(SA.IsJunk({ itemID = 505, classID = 7 }), true, "grey: junk")
  eq(v.best, "vendor", "grey, no sale evidence: vendor though the AH asks 50x"); eq(v.ahHeld and v.ahHeld.why, "junk", "held as junk")
  JQ = 1
  v = verdict(4)
  eq(v.best .. "/" .. tostring(v.ahHeld and v.ahHeld.why), "vendor/junk", "white armor, no sale evidence: vendor")
  eq(verdict(2).best, "vendor", "white weapon, no sale evidence: vendor")
  v = verdict(7)
  eq(SA.IsJunk({ itemID = 505, classID = 7 }), false, "a white trade good is not junk")
  eq(v.best, "ah", "white trade good, AH far over the vendor: AH"); eq(v.ahHeld, nil, "nothing held")
  db.settings.verdictMargin = 1000
  v = verdict(7)
  eq(v.best .. "/" .. tostring(v.ahHeld), "ah/nil", "a price 50x the vendor's passes even a 1000% margin")
  Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) if id == 505 then return 100 end return plainPrice(_, id) end
  H.Bump(); v = verdict(7)
  eq(v.best .. "/" .. tostring(v.ahHeld and v.ahHeld.why), "vendor/margin", "10x the vendor price, under a 1000% margin: vendor")
  db.settings.verdictMargin = nil
  Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) if id == 505 then return 500 end return plainPrice(_, id) end
  H.Bump()
  JQ = 0
  eq(verdict(7).best, "vendor", "grey with no sale evidence still vendors")
  db.settings.verdictMargin, db.settings.verdictJunk = 0, false
  v = verdict(7)
  eq(v.best .. "/" .. tostring(v.ahHeld), "ah/nil", "the junk rule off: the grey Rag goes to the AH")
  db.settings.verdictMargin, db.settings.verdictJunk = nil, nil
  -- FAL-603: a stack's AH net counts the units expected to sell; price now never prices under V - MAD
  JQ = 1
  local one = verdict(7)
  local function stack(n) A.Data.Changed(); return SA.Evaluate({ itemID = 505, classID = 7, count = n }, SA.Context(db, NOW, "faction")) end
  v = stack(20)
  eq(v.best == "ah" and v.options.ah.stack == 20 and v.stackShare ~= nil and v.stackShare > 0 and v.stackShare < 1, true, "a stack of 20: the AH, with a share expected to sell")
  eq(v.net < one.net and v.net > 10, true, "its per-unit net is under a single unit's, over the vendor price of the rest")
  eq(stack(1).net, one.net, "a stack of one: the single unit's net")
  db.settings.verdictStackChance = false
  eq(stack(20).net, one.net, "the stack switch off: the single unit's net"); eq(stack(20).stackShare, nil, "no share")
  db.settings.verdictStackChance = nil
  local day = A.Market.DayOf(NOW, A.Market.Day0())
  local lows = { 400, 450, 500, 550, 600 } -- median 500, MAD 50: volatility 10%
  H.History = function() local h = {}; for i, low in ipairs(lows) do h[i] = { day = day - 6 + i, low = low } end return h end
  Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) if id == 505 then return 300 end return plainPrice(_, id) end
  H.Bump(); A.Data.Changed()
  v = verdict(7)
  eq(v.options.ah.market, 500, "the market value is the median of the daily lows")
  eq(v.options.ah.price, 450, "today's 300 is under the value less its volatility: priced at 450")
  db.settings.verdictPriceNow = false
  v = verdict(7)
  eq(v.options.ah.price, 500, "price now off: the value")
  db.settings.verdictPriceNow = nil
  H.History = function() return {} end
  Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) if id == 505 then return 500 end return plainPrice(_, id) end
  H.Bump(); A.Data.Changed(); JQ = 0
  -- FAL-592: scans alone are no evidence (an expired listing reads as cleared): a grey item you never sold stays vendor
  local realChance = A.SellChance.Chance
  A.SellChance.Chance = function(i, o)
    local c = realChance(i, o)
    if i == 505 then c.chance, c.noData, c.scanOnly, c.sold = 0.9, nil, true, 0 end
    return c
  end
  eq(verdict(7).best, "vendor", "grey, scans say it clears, you never sold one: vendor")
  A.SellChance.Chance = function(i, o)
    local c = realChance(i, o)
    if i == 505 then c.chance, c.noData, c.sold = 0.9, nil, 3 end
    return c
  end
  eq(verdict(7).best, "ah", "grey you sold 3 of: the AH may win")
  A.SellChance.Chance = realChance
  JQ = 2
  eq(verdict(4).best, "ah", "green gear is never junk")
  -- FAL-592: not loaded yet (no quality) but a vendor price from Auctionator: junk unknown, priced again once it loads
  local loaded, gi, avp = false, GetItemInfo, Auctionator.API.v1.GetVendorPriceByItemID
  GetItemInfo = function(id)
    if not loaded and (type(id) == "number" and id or U.ItemIDFromLink(id)) == 505 then return nil end
    return gi(id)
  end
  Auctionator.API.v1.GetVendorPriceByItemID = function(_, id) if id == 505 then return 40 end return avp and avp(_, id) end
  SA.waiting[505] = nil
  eq(SA.IsJunk({ itemID = 505, classID = 4 }), nil, "not loaded: no quality, junk unknown")
  v = verdict(4)
  eq(v ~= nil and v.ahHeld == nil, true, "not loaded: the AH is not held as junk yet")
  eq(SA.waiting[505], true, "not loaded, no sale evidence: waits for the client")
  loaded, JQ = true, 0
  eq(SA.ItemLoaded(505), true, "its GET_ITEM_INFO_RECEIVED prices it again")
  eq(verdict(4).best, "vendor", "loaded as grey: vendor")
  GetItemInfo, Auctionator.API.v1.GetVendorPriceByItemID = gi, avp
  db.settings.verdictMargin, db.settings.verdictJunk = nil, nil
  GetItemInfo, Auctionator.API.v1.GetAuctionPriceByItemID = plainGI, plainPrice
  H.Bump(); A.Data.Changed()
  -- the tooltip: flags from its lines, held in the bags, the quest log from the client once it loaded
  local oldQL, oldLoaded = C_QuestLog, SA.questLogLoaded
  local quests = { { questID = 9, obj = { { type = "item", text = "Gnoll Paw: 3/8" } } } }
  C_QuestLog = { GetNumQuestLogEntries = function() return #quests end, GetInfo = function(i) return quests[i] end,
    GetQuestObjectives = function(id) for _, q in ipairs(quests) do if q.questID == id then return q.obj end end end }
  local function tip(id, name, flags, held)
    A.Data.Changed(); SA.QuestLogChanged()
    return SA.ForItem({ itemID = id, name = name, flags = flags, held = held == nil and "bags" or held or nil }, NOW)
  end
  SA.questLogLoaded = false
  eq(tip(998, "Old Letter", { quest = true }), nil, "B2: before the quest log loads: no verdict, never destroy")
  SA.questLogLoaded = true
  local tipV = tip(500, "Thing", { bound = true, soul = true })
  eq(tipV and tipV.best, "vendor", "tooltip: soulbound item vendors")
  eq(T.VerdictWord(tipV):find("VENDOR", 1, true) ~= nil, true, "tooltip: soulbound verdict on the header")
  eq(tip(500, "Thing", { bound = true, soul = true }, "equipped"), nil, "tooltip: equipped gear: no verdict")
  eq(tip(500, "Thing", { bound = true, soul = true }, false), nil, "tooltip: a link, not this character's copy: no verdict")
  eq(tip(503, "gnoll paw", { quest = true }), SA.QUEST_KEEP, "tooltip: quest item in use (any case): keep")
  eq(tip(503, "gnoll paw", { quest = true }, false), nil, "tooltip: quest item linked, not held: no verdict")
  eq(tip(503, "Paw", { quest = true }).best, "vendor", "tooltip: a name inside another objective's is no match")
  local qv = tip(501, "Old Letter", { quest = true })
  eq(qv.best == "vendor" and qv.options.ah == nil, true, "tooltip: unused quest item a vendor buys: vendor, no AH way")
  eq(tip(998, "Old Letter", { quest = true }), SA.DESTROY, "tooltip: unused quest item the client prices at 0: destroy")
  eq(tip(997, "Old Letter", { quest = true }), nil, "B3: sell price not cached: no verdict")
  A.Modules.Set("vendor", false)
  eq(tip(998, "Old Letter", { quest = true }), nil, "B3: Vendor module off: no verdict")
  A.Modules.Set("vendor", true)
  eq(tip(998, "Old Rag", { bound = true, soul = true }), nil, "tooltip: worthless soulbound item: no verdict")
  do -- a profession tool says KEEP while this character's profession uses it (FAL-311)
    local oldGP, oldGPI = GetProfessions, GetProfessionInfo
    local line = 393
    GetProfessions = function() return 1 end
    GetProfessionInfo = function() return "Prof", 1, 75, 150, 2, 0, line end
    eq(tip(KNIFE, "Skinning Knife", {}), SA.TOOL_KEEP, "tooltip: a skinner's Skinning Knife: keep")
    line = 186
    eq(tip(KNIFE, "Skinning Knife", {}).best, "vendor", "tooltip: a miner's Skinning Knife: its way to sell")
    GetProfessions = function() return nil end
    eq(tip(KNIFE, "Skinning Knife", {}).best, "vendor", "tooltip: no profession learned: its way to sell")
    GetProfessions = nil
    eq(tip(KNIFE, "Skinning Knife", {}), SA.TOOL_KEEP, "tooltip: no profession API: keep")
    GetProfessions, GetProfessionInfo = oldGP, oldGPI
  end
  do -- an item Polestar says a guide step ahead needs says KEEP (FAL-499)
    local savedP = Polestar
    local thing = { bound = true, soul = true }
    local base = tip(998, "Old Letter", { quest = true })
    eq(tip(500, "Thing", thing).best, "vendor", "tooltip: Polestar absent: its way to sell")
    Polestar = { API = { version = 1, IsItemNeeded = function(id) return id == 500 end } }
    eq(tip(500, "Thing", thing), SA.POLESTAR_KEEP, "tooltip: Polestar needs it: keep")
    eq(tip(998, "Old Letter", { quest = true }), base, "tooltip: a quest item Polestar does not name: as before")
    Polestar = { API = { version = 1, IsItemNeeded = function(id) return id == 998 end } }
    eq(tip(998, "Old Letter", { quest = true }), SA.POLESTAR_KEEP, "tooltip: a quest item a guide step needs: keep, not destroy")
    Polestar = savedP
  end
  quests[2] = { questID = 10, obj = {} }
  eq(tip(998, "Old Letter", { quest = true }), nil, "B1: a deliver or speak-with quest in the log: no verdict")
  eq(tip(503, "Gnoll Paw", { quest = true }), SA.QUEST_KEEP, "B1: a named objective still keeps it")
  quests[2] = { isHeader = true, isCollapsed = true }
  eq(tip(998, "Old Letter", { quest = true }), nil, "a collapsed header hides quests: no verdict")
  quests[2] = { questID = 10, obj = { { type = "item", text = "Gathered all the bits" } } }
  eq(tip(998, "Old Letter", { quest = true }), nil, "an item objective that does not parse: no verdict")
  quests[2] = { questID = 10, obj = { { type = "event", text = "Speak with Gryan" } } }
  eq(tip(998, "Old Letter", { quest = true }), nil, "B1: a speak-with objective may need an unnamed item: no verdict")
  quests[2] = { questID = 10, obj = { { type = "item", text = "Wolf Pelt: 1/5" }, { type = "monster", text = "Wolf slain: 2/5" } } }
  eq(tip(998, "Old Letter", { quest = true }), nil, "B1: a kill objective beside an item one: no verdict")
  eq(tip(503, "Wolf Pelt", { quest = true }), SA.QUEST_KEEP, "the item objective of a mixed quest still keeps it")
  quests[2] = { isHeader = true }
  quests[1] = quests[2]
  eq(tip(998, "Old Letter", { quest = true }), nil, "headers only: the log may not have loaded: no verdict")
  quests[1], quests[2] = nil, nil
  eq(tip(998, "Old Letter", { quest = true }), nil, "empty log: no verdict")
  -- the classic quest log API: boards of other types make it partial too
  C_QuestLog = nil
  local BOARDS = { { { "Gnoll Paw: 3/8", "item" } } }
  local oldT, oldN, oldNB, oldLB = GetQuestLogTitle, GetNumQuestLogEntries, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard
  GetNumQuestLogEntries = function() return #BOARDS end
  GetQuestLogTitle = function(i) return BOARDS[i] and "Quest " .. i, 1, 0, false, false end
  GetNumQuestLeaderBoards = function(i) return #BOARDS[i] end
  GetQuestLogLeaderBoard = function(j, i) return BOARDS[i][j][1], BOARDS[i][j][2], false end
  eq(tip(998, "Old Letter", { quest = true }), SA.DESTROY, "classic log, item objectives only: destroy")
  eq(tip(503, "Gnoll Paw", { quest = true }), SA.QUEST_KEEP, "classic log: named item kept")
  BOARDS[2] = { { "Speak with Gryan", "event" } }
  eq(tip(998, "Old Letter", { quest = true }), nil, "classic log, an event board: no verdict")
  BOARDS[2] = {}
  eq(tip(998, "Old Letter", { quest = true }), nil, "classic log, a quest without boards: no verdict")
  GetQuestLogTitle, GetNumQuestLogEntries, GetNumQuestLeaderBoards, GetQuestLogLeaderBoard = oldT, oldN, oldNB, oldLB
  eq(tip(998, "Old Letter", { quest = true }), nil, "no quest log API: no verdict")
  C_QuestLog, SA.questLogLoaded, C_Item, GetItemInfo = oldQL, oldLoaded, oldInfo, oldGI
  SA.QuestLogChanged(); A.Data.Changed()
  eq(SA.ObjectiveName("3/8 Gnoll Paw"), "Gnoll Paw", "objective: count first")
  eq(SA.ObjectiveName("Gnoll Paw: 8/8 (Complete)"), "Gnoll Paw", "objective: complete")
  eq(SA.ObjectiveName("Speak with Gryan"), nil, "objective: no count, no name")
  eq(SA.Evaluate({ itemID = 999 }, SA.Context(db, NOW, "faction")), nil, "unknown item: no verdict")
  local text = RUtext(V.Compute({ chance = 0.5, market = 12000, cut = 0, deposit = 0, vendor = 1500 }))
  eq(text:find("AH", 1, true) ~= nil and text:find("beats", 1, true) ~= nil and text:find("vendor", 1, true) ~= nil, true,
    "verdict text names winner and runner-up")

  -- ## Bag list: batches across frames, merged stacks, skips, groups and totals
  local queue = {}
  local realAfter = SA.after
  SA.after = function(_, fn) queue[#queue + 1] = fn end
  local function drain() local n = 0; while #queue > 0 do table.remove(queue, 1)(); n = n + 1 end; return n end
  local bag = {
    { itemID = 501, stackCount = 2, hyperlink = "|Hitem:501|h[Cheap]|h" },
    { itemID = 501, stackCount = 3, hyperlink = "|Hitem:501|h[Cheap]|h" },
    { itemID = 500, stackCount = 1, hyperlink = "|Hitem:500|h[Thing]|h" },
    { itemID = 502, stackCount = 1, isBound = true },
    { itemID = 504, stackCount = 1, isBound = true },
    { itemID = 503, stackCount = 1, hasLoot = true },
    { itemID = 999, stackCount = 1 },
    { itemID = 503, stackCount = 1, hyperlink = "|Hitem:503|h[Letter]|h" }, -- begins a quest: kept out of the list
    nil,
  }
  C_Container = { GetContainerNumSlots = function(b) return b == 0 and 9 or 0 end,
    GetContainerItemInfo = function(b, s) return b == 0 and bag[s] or nil end,
    GetContainerItemQuestInfo = function(_, s) return s == 8 and { isQuestItem = true, questID = 5 } or { isQuestItem = false } end }
  local got
  SA.listeners = {}
  SA.Subscribe(function(R) got = R end)
  local realBatch = SA.BATCH
  SA.BATCH = 2
  eq(SA.Scan(), true, "scan starts")
  eq(got, nil, "nothing built in the same frame")
  local frames = drain()
  eq(frames >= 5, true, "spread over several frames (" .. frames .. ")")
  eq(#got.groups, 2, "two actions")
  eq(got.groups[1].action, "ah", "AH group first"); eq(got.groups[2].action, "vendor", "vendor group next")
  eq(got.groups[2].items[1].count, 5, "stacks merged")
  eq(got.groups[2].total, 1250 + 40, "vendor total 5 x 250 and the bound item's 40")
  eq(got.groups[1].total, U.Round(facNet), "AH total, rounded to a whole copper")
  eq(got.total, U.Round(facNet) + 1250 + 40, "bag total")
  eq(got.skipped.soulbound, 1, "bound item nothing pays for skipped"); eq(got.skipped.openable, 1, "openable skipped")
  eq(got.skipped.quest, 1, "quest starter skipped, not priced at its vendor price")
  eq(got.unpriced, 1, "worthless item counted")
  -- old container API fallback (positional returns)
  C_Container = nil
  GetContainerNumSlots = function(b) return b == 0 and 2 or 0 end
  GetContainerItemInfo = function(b, s)
    if s == 1 then return 1, 4, false, 1, false, false, "|Hitem:501|h[Cheap]|h", false, false, 501 end
    if s == 2 then return 1, 1, false, 1, false, true, "|Hitem:503|h[Box]|h", false, false, 503 end
  end
  SA.Scan(); drain()
  eq(got.groups[1].action, "vendor", "old API read"); eq(got.groups[1].total, 1000, "old API stack count")
  eq(got.skipped.openable, 1, "old API lootable skipped")
  -- a request during a pass queues exactly one more
  local scans = 0
  SA.Subscribe(function() scans = scans + 1 end)
  SA.Scan(); SA.Scan(); SA.Scan(); drain()
  eq(scans, 2, "requests during a pass: one more pass")
  -- bag event bursts are debounced into one pass
  scans = 0
  for _ = 1, 10 do SA.Request() end
  drain()
  eq(scans, 1, "a burst of bag events builds once")
  -- a profession tool this character uses goes to the Keep group, out of the total (FAL-311)
  local oldGP, oldGPI = GetProfessions, GetProfessionInfo
  local line = 393
  GetProfessions = function() return 1 end
  GetProfessionInfo = function() return "Prof", 1, 75, 150, 2, 0, line end
  GetContainerItemInfo = function(b, s)
    if s == 1 then return 1, 4, false, 1, false, false, "|Hitem:501|h[Cheap]|h", false, false, 501 end
    if s == 2 then return 1, 1, false, 1, false, false, "|Hitem:7005|h[Skinning Knife]|h", false, false, 7005 end
  end
  SA.Scan(); drain()
  local keep = SA.KeepGroup(got)
  eq(keep and #keep.items == 1 and keep.items[1].itemID, KNIFE, "a skinner's Skinning Knife: in the Keep group")
  eq(keep.total, 30, "worth its vendor price there"); eq(got.total, 1000, "and out of the bag total")
  SA.Regroup(A.DB.Get())
  eq(SA.KeepGroup(got) and SA.KeepGroup(got).items[1].itemID, KNIFE, "a regroup keeps the tool kept")
  -- Ignore still applies to a tool (FAL-294): it leaves every list, Keep group included; unignored, a pass brings it back
  A.IgnoredItems.Set(A.DB.Get(), KNIFE, true); drain()
  local inItems = false
  for _, it in ipairs(got.items) do if it.itemID == KNIFE then inItems = true end end
  eq(SA.KeepGroup(got) == nil and not inItems, true, "an ignored tool: in no list, not even Keep")
  A.IgnoredItems.Set(A.DB.Get(), KNIFE, false); SA.Scan(); drain()
  eq(SA.KeepGroup(got) and SA.KeepGroup(got).items[1].itemID, KNIFE, "unignored, the tool is kept again")
  line = 186
  SA.Scan(); drain()
  eq(SA.KeepGroup(got), nil, "a miner's Skinning Knife: not kept")
  eq(got.total, 1000 + 30, "it sells with the rest")
  -- an item Polestar says a guide step ahead needs goes to the Keep group too, out of the total (FAL-499)
  do
    local savedP, needed = Polestar, { [7005] = true }
    Polestar = { API = { version = 1, IsItemNeeded = function(id) return needed[id] == true end } }
    SA.Scan(); drain()
    keep = SA.KeepGroup(got)
    eq(keep and #keep.items == 1 and keep.items[1].itemID == KNIFE and keep.items[1].polestar, true, "Polestar's item: in the Keep group")
    eq(got.total, 1000, "and out of the bag total")
    SA.Regroup(A.DB.Get())
    eq(SA.KeepGroup(got) and SA.KeepGroup(got).items[1].polestar, true, "a regroup keeps it kept")
    needed[7005] = nil -- the guide moved on: the next pass sells it again
    SA.Scan(); drain()
    eq(SA.KeepGroup(got), nil, "no longer needed: not kept"); eq(got.total, 1000 + 30, "it sells with the rest")
    Polestar = savedP
  end
  GetProfessions, GetProfessionInfo = oldGP, oldGPI
  GetContainerNumSlots, GetContainerItemInfo = nil, nil
  SA.after, SA.BATCH, SA.listeners = realAfter, realBatch, {}
  Auctionator, C_Item, GetItemInfo = oldAuctionator, oldCI, oldGI0
  H.Current, H.PriceByKey, H.History = oldCurrent, oldByKey, oldHistory
  fresh(); A.Data.Changed()
end

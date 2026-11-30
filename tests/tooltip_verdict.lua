-- Tests for the auction-or-vendor tooltip verdict (Source/Ledger/Verdict.lua, ItemStats.Verdict, Tooltip line).
return function(A, eq, fresh, NOW)
  local V, T = A.Verdict, A.Tooltip

  -- ## Formula: 5% of vendor per 2 h x 1 / 4 / 12, at least 1c
  eq(V.FormulaDeposit(10000, 1), 500, "deposit 2h")
  eq(V.FormulaDeposit(10000, 2), 2000, "deposit 8h")
  eq(V.FormulaDeposit(10000, 3), 6000, "deposit 24h")
  eq(V.FormulaDeposit(10000, nil), 6000, "deposit default 24h")
  eq(V.FormulaDeposit(3, 1), 1, "deposit minimum 1c")
  eq(V.FormulaDeposit(0, 1), nil, "no vendor price, no deposit")

  -- ## Compute: market 100000, cut 5%, vendor 90000, formula deposit 24h = 54000, prior chance 0.5
  local r = V.Compute({ market = 100000, vendor = 90000 })
  eq(r.chanceSource, "prior", "prior chance"); eq(r.depositSource, "formula", "formula deposit")
  eq(r.deposit, 54000, "deposit 54000"); eq(r.lossExpected, 27000, "expected loss")
  eq(r.ahNet, 95000 - 27000, "ah net"); eq(r.diff, 68000 - 90000, "diff"); eq(r.ah, false, "vendor wins")

  -- own rate needs 3 posted units; recorded deposit wins over the formula
  r = V.Compute({ market = 100000, vendor = 50000, deposit = 1000, rate = 0.9, samples = 10 })
  eq(r.chanceSource, "own", "own rate"); eq(r.depositSource, "recorded", "recorded deposit")
  eq(math.abs(r.lossExpected - 100) < 1e-6, true, "loss 1000 x 0.1"); eq(r.diff, 44900, "diff AH wins"); eq(r.ah, true, "AH wins")
  r = V.Compute({ market = 100000, vendor = 50000, deposit = 1000, rate = 0.9, samples = 2 })
  eq(r.chanceSource, "prior", "thin sample uses the prior")
  eq(V.Compute({ market = 100000, vendor = 50000, deposit = 0, rate = 1, samples = 5 }).lossExpected, 0, "zero deposit")
  eq(V.Compute({ market = 100000, vendor = 50000, cut = 0.15, deposit = 0, rate = 1, samples = 5 }).ahNet, 85000, "custom cut")
  eq(V.Compute({ market = nil, vendor = 5 }), nil, "no market"); eq(V.Compute({ market = 5 }), nil, "no vendor")

  -- ## Text
  local up = T.VerdictText({ ah = true, diff = 1200 })
  eq(up:find("over vendor", 1, true) ~= nil and up:find("+12", 1, true) ~= nil, true, "AH text: " .. up)
  local dn = T.VerdictText({ ah = false, diff = -300 })
  eq(dn:find("Vendor it", 1, true) ~= nil and dn:find("-3", 1, true) ~= nil
    and dn:find("after cut and deposit risk", 1, true) ~= nil, true, "vendor text: " .. dn)
  eq(T.VerdictText(nil), nil, "no verdict, no line")

  -- ## Tooltip line: option, default Shift, shown with Shift
  local def = T.Defaults()
  eq(def.lines.verdict, "shift", "verdict default Shift")
  local cfg = T.Config({})
  local S = { verdict = { ah = true, diff = 1200 }, soldQty = 0, lostQty = 0, boughtQty = 0, depositLost = 0 }
  local function has(lines) for _, l in ipairs(lines) do if l.key == "verdict" then return true end end return false end
  eq(has(T.BuildLines(S, nil, cfg, false, NOW)), false, "hidden without Shift")
  eq(has(T.BuildLines(S, nil, cfg, true, NOW)), true, "shown with Shift")
  cfg.lines.verdict = "off"
  eq(has(T.BuildLines(S, nil, cfg, true, NOW)), false, "off hides it")

  -- ## Vendor price wrapper: Auctionator first, GetItemInfo sellPrice second
  local H = A.History
  eq(H.VendorPrice(100, nil), nil, "no source, no price")
  local saveA, saveGI = Auctionator, GetItemInfo
  GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 777 end
  eq(H.VendorPrice(100, nil), 777, "GetItemInfo fallback")
  Auctionator = { API = { v1 = { GetVendorPriceByItemID = function(_, id) return id == 100 and 5000 or nil end } } }
  eq(H.VendorPrice(100, nil), 5000, "Auctionator price first")
  eq(H.VendorPrice(101, nil), 777, "falls back when Auctionator has none")
  Auctionator, GetItemInfo = saveA, saveGI

  -- ## IS.Verdict end to end: recorded deposit from the live posting, own sale rate, cached helpers
  fresh()
  local db = A.DB.Get()
  db.postings[1] = { id = 1, itemID = 100, item = "Thing", qty = 10, unit = 100000, duration = 1, deposit = 5000, char = "Jandro-Realm", t = NOW - 100 }
  db.sales[1] = { itemID = 100, itemName = "Thing", qty = 8, gross = 760000, cut = 40000, postingId = 1, char = "Jandro-Realm", t = NOW - 50 }
  db.failures[1] = { itemID = 100, itemName = "Thing", qty = 2, kind = "expired", depositLost = 1000, postingId = 1, char = "Jandro-Realm", t = NOW - 40 }
  local rd = A.ItemStats.RecordedDeposit(db, { itemID = 100, name = "Thing" }, NOW)
  eq(rd and rd.deposit, 500, "recorded deposit per unit"); eq(rd and rd.duration, 1, "recorded duration")
  eq(A.ItemStats.RecordedDeposit(db, { itemID = 999, name = "Other" }, NOW), nil, "no records, no recorded deposit")
  local item = { itemID = 100, name = "Thing" }
  GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 50000 end
  local saveV = A.Market.ValueOf
  A.Market.ValueOf = function() return { value = 100000 } end
  local S2 = A.ItemStats.Stats(db, item, "all", NOW)
  local v = A.ItemStats.Verdict(db, item, S2, "100", NOW)
  GetItemInfo = saveGI
  A.Market.ValueOf = saveV
  eq(v and v.depositSource, "recorded", "uses the recorded deposit"); eq(v and v.chanceSource, "own", "uses own rate")
  eq(v and v.diff, math.floor(95000 - 500 * 0.2 - 50000 + 0.5), "end-to-end diff")
  eq(v and v.ah, true, "end-to-end AH wins")
  eq(A.ItemStats.Verdict(db, { itemID = 5, name = "x" }, S2, "5", NOW), nil, "no vendor price, no verdict")
end

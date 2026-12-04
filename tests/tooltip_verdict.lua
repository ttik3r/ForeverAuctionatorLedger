-- Tests for the tooltip sell verdict (Source/Ledger/Verdict.lua, SellAdvisor.Evaluate, Tooltip line).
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
  eq(r.options.ah.net, 95000 - 27000, "ah net"); eq(r.margin, 90000 - 68000, "margin"); eq(r.best, "vendor", "vendor wins")
  eq(r.runner, "ah", "AH runner-up")

  -- own chance (SellChance) and a recorded deposit win over the prior and the formula
  r = V.Compute({ market = 100000, vendor = 50000, deposit = 1000, chance = 0.9 })
  eq(r.chanceSource, "own", "own chance"); eq(r.depositSource, "recorded", "recorded deposit")
  eq(math.abs(r.lossExpected - 100) < 1e-6, true, "loss 1000 x 0.1"); eq(r.margin, 44900, "margin AH wins"); eq(r.best, "ah", "AH wins")
  r = V.Compute({ market = 100000, vendor = 50000, deposit = 1000 })
  eq(r.chanceSource, "prior", "no own chance uses the prior")
  eq(V.Compute({ market = 100000, vendor = 50000, deposit = 0, chance = 1 }).lossExpected, 0, "zero deposit")
  eq(V.Compute({ market = 100000, vendor = 50000, cut = 0.15, deposit = 0, chance = 1 }).options.ah.net, 85000, "custom cut")
  eq(T.VerdictText(V.Compute({ market = nil, vendor = 5 })), nil, "no market: nothing to compare, no line")
  eq(T.VerdictText(V.Compute({ market = 5 })), nil, "no vendor: nothing to compare, no line")

  -- ## Text
  local up = T.VerdictText({ best = "ah", runner = "vendor", margin = 1200 })
  eq(up:find("over vendor", 1, true) ~= nil and up:find("+12", 1, true) ~= nil, true, "AH text: " .. up)
  local dn = T.VerdictText({ best = "vendor", runner = "ah", margin = 300 })
  eq(dn:find("Vendor it", 1, true) ~= nil and dn:find("-3", 1, true) ~= nil
    and dn:find("after cut and deposit risk", 1, true) ~= nil, true, "vendor text: " .. dn)
  eq(T.VerdictText(nil), nil, "no verdict, no line")
  eq(T.VerdictWord({ best = "vendor", runner = "ah", margin = 300 }):find("VENDOR", 1, true) ~= nil, true, "header word vendor")
  eq(T.VerdictWord({ best = "de", runner = "ah", margin = 300 }):find("DISENCHANT", 1, true) ~= nil, true, "header word DE")
  eq(T.VerdictWord({ best = "ah", net = 5 }), nil, "no runner-up, no header word")

  -- ## Tooltip line: option, default Shift, shown with Shift
  local def = T.Defaults()
  eq(def.lines.verdict, "shift", "verdict default Shift"); eq(def.verdictAt, "header", "verdict on the header by default")
  eq(T.Config({ tooltip = { verdictAt = "bogus" } }).verdictAt, "header", "config repairs verdict placement")
  local cfg = T.Config({})
  local S = { verdict = { best = "ah", runner = "vendor", margin = 1200 }, soldQty = 0, lostQty = 0, boughtQty = 0, depositLost = 0 }
  local function has(lines) for _, l in ipairs(lines) do if l.key == "verdict" then return true end end return false end
  eq(T.BuildLines(S, nil, cfg, false, NOW).header, nil, "header: hidden without Shift")
  local hl = T.BuildLines(S, nil, cfg, true, NOW)
  eq(hl.header and hl.header.text:find("AH", 1, true) ~= nil, true, "header: shown with Shift"); eq(has(hl), false, "header: no own line")
  local added = {}
  local tip = { AddLine = function(_, l) added[#added + 1] = l end, AddDoubleLine = function(_, l, r) added[#added + 1] = l .. "|" .. r end }
  eq(T.AddBlock(tip, S, nil, cfg, true, NOW), true, "header-only block is added")
  eq(#added == 1 and added[1]:find("Ledger", 1, true) ~= nil and added[1]:find("AH", 1, true) ~= nil, true, "Ledger and verdict share the line")
  cfg.verdictAt = "line"
  eq(has(T.BuildLines(S, nil, cfg, false, NOW)), false, "line: hidden without Shift")
  eq(has(T.BuildLines(S, nil, cfg, true, NOW)), true, "line: shown with Shift")
  cfg.lines.verdict = "off"
  eq(has(T.BuildLines(S, nil, cfg, true, NOW)), false, "off hides it")
  cfg.verdictAt = "header"
  eq(T.BuildLines(S, nil, cfg, true, NOW).header, nil, "off hides the header word")

  -- ## Vendor price wrapper: the client's sellPrice when known, else Auctionator
  local H = A.History
  eq(H.VendorPrice(100, nil), nil, "no source, no price")
  local saveA, saveGI = Auctionator, GetItemInfo
  GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 777 end
  eq(H.VendorPrice(100, nil), 777, "GetItemInfo fallback")
  Auctionator = { API = { v1 = { GetVendorPriceByItemID = function(_, id) return id == 100 and 5000 or nil end } } }
  eq(H.VendorPrice(100, nil), 777, "the client's sell price decides when known")
  GetItemInfo = function() return nil end
  eq(H.VendorPrice(100, nil), 5000, "Auctionator fills in when the client has no sell price")
  GetItemInfo = function() return "Thing", nil, nil, nil, nil, nil, nil, nil, nil, nil, 0 end
  eq(H.VendorPrice(100, nil), nil, "a sell price of 0 is no vendor price, whatever Auctionator has")
  Auctionator, GetItemInfo = saveA, saveGI

  -- ## SellAdvisor.Evaluate end to end: deposit learned from the posting, own sell chance, cached helpers
  fresh()
  local db = A.DB.Get()
  db.postings[1] = { id = 1, itemID = 100, item = "Thing", qty = 10, unit = 100000, duration = 1, deposit = 5000, char = "Jandro-Realm", t = NOW - 7200 }
  db.sales[1] = { itemID = 100, itemName = "Thing", qty = 8, gross = 760000, cut = 40000, postingId = 1, char = "Jandro-Realm", t = NOW - 50 }
  db.failures[1] = { itemID = 100, itemName = "Thing", qty = 2, kind = "expired", depositLost = 1000, postingId = 1, char = "Jandro-Realm", t = NOW - 40 }
  A.Data.Changed()
  local rd = A.Verdict.LearnedDeposits(db.postings)
  eq(rd[100] and rd[100].base, 500, "recorded deposit per unit"); eq(rd[100] and rd[100].duration, 1, "recorded duration")
  eq(rd[999], nil, "no postings, no recorded deposit")
  local item = { itemID = 100, name = "Thing" }
  GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 50000 end
  local saveV = A.Market.ValueOf
  A.Market.ValueOf = function() return { value = 100000 } end
  local SA = A.SellAdvisor
  local v = SA.Evaluate(item, SA.Context(db, NOW, "faction"))
  local c = A.SellChance.Chance(100, { db = db, now = NOW, hours = 2, ah = "faction" }).chance
  GetItemInfo = saveGI
  A.Market.ValueOf = saveV
  eq(v and v.depositSource, "recorded", "uses the recorded deposit"); eq(v and v.chanceSource, "own", "uses own chance")
  eq(v and v.margin, 95000 - math.floor(500 * (1 - c) + 0.5) - 50000, "end-to-end margin")
  eq(v and v.best, "ah", "end-to-end AH wins")
  eq(SA.Evaluate({ itemID = 5, name = "x" }, SA.Context(db, NOW, "faction")), nil, "no vendor or market price, no verdict")
end

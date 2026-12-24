-- Tests for the tooltip sell verdict (Source/Ledger/Verdict.lua, SellAdvisor.Evaluate, Tooltip line).
return function(A, eq, fresh, NOW)
  local V, T = A.Verdict, A.Tooltip
  local function RUtext(...) local r = T.RunnerUpText(...); return r and (r.text .. " " .. r.right) end

  -- ## Formula: 5% of vendor per 2 h x 1 / 4 / 12, at least 1c
  eq(V.FormulaDeposit(10000, 1), 500, "deposit 2h")
  eq(V.FormulaDeposit(10000, 2), 2000, "deposit 8h")
  eq(V.FormulaDeposit(10000, 3), 6000, "deposit 24h")
  eq(V.FormulaDeposit(10000, nil), 6000, "deposit default 24h")
  eq(V.FormulaDeposit(3, 1), 1, "deposit minimum 1c")
  eq(V.FormulaDeposit(0, 1), nil, "no vendor price, no deposit")
  -- rounded and at least 1c once per auction, not per unit (what the game charged for recorded stacks)
  eq(V.FormulaDeposit(13, 3, nil, 20), 156 / 20, "stack: 13c x 20 x 5% x 12 = 156c for the auction")
  eq(V.FormulaDeposit(1, 3, nil, 20), 12 / 20, "stack: cheap units share one rounding")
  eq(V.FormulaDeposit(3, 1, nil, 5), 1 / 5, "stack: the 1c minimum is per auction")
  eq(V.FormulaDeposit(30, 3, nil, nil), 18, "one unit: rounded after the 2 h blocks (30c x 5% x 12 = 18c)")
  eq(V.Deposit(nil, 13, 3, nil, 20), 156 / 20, "Deposit passes the units in the auction to the formula")

  -- ## Compute: market 100000, cut 5%, vendor 90000, formula deposit 24h = 54000, chance 0.5
  local r = V.Compute({ chance = 0.5, market = 100000, vendor = 90000 })
  eq(r.depositSource, "formula", "formula deposit")
  eq(r.deposit, 54000, "deposit 54000"); eq(r.lossExpected, 27000, "expected loss")
  eq(r.options.ah.net, 95000 - 27000, "ah net"); eq(r.margin, 90000 - 68000, "margin"); eq(r.best, "vendor", "vendor wins")
  eq(r.runner, "ah", "AH runner-up")

  -- a recorded deposit wins over the formula
  r = V.Compute({ market = 100000, vendor = 50000, deposit = 1000, chance = 0.9 })
  eq(r.depositSource, "recorded", "recorded deposit")
  eq(math.abs(r.lossExpected - 100) < 1e-6, true, "loss 1000 x 0.1"); eq(r.margin, 44900, "margin AH wins"); eq(r.best, "ah", "AH wins")
  eq(V.Compute({ market = 100000, vendor = 50000, deposit = 0, chance = 1 }).lossExpected, 0, "zero deposit")
  eq(V.Compute({ market = 100000, vendor = 50000, cut = 0.15, deposit = 0, chance = 1 }).options.ah.net, 85000, "custom cut")
  eq(RUtext(V.Compute({ chance = 0.5, market = nil, vendor = 5 })), nil, "no market: nothing to compare, no line")
  eq(RUtext(V.Compute({ chance = 0.5, market = 5 })), nil, "no vendor: nothing to compare, no line")

  -- ## Text: the runner-up and the margin, no chance (the sell chance line has it)
  local up = RUtext({ best = "ah", runner = "de", runnerNet = 4400, margin = 12610 })
  eq(up:find("AH", 1, true) ~= nil and up:find("beats", 1, true) ~= nil and up:find("disenchant", 1, true) ~= nil
    and up:find(A.Util.CoinsShort(4400), 1, true) ~= nil
    and up:find("+" .. A.Util.CoinsShort(12610), 1, true) ~= nil, true, "AH beats disenchant: " .. up)
  eq(up:find("sells", 1, true), nil, "no chance in the runner-up line")
  local dn = RUtext({ best = "vendor", runner = "ah", runnerNet = 700, margin = 300 })
  eq(dn:find("VENDOR", 1, true) ~= nil and dn:find(" AH", 1, true) ~= nil and dn:find(A.Util.CoinsShort(300), 1, true) ~= nil, true, "vendor text: " .. dn)
  eq(RUtext(nil), nil, "no verdict, no line")
  eq(T.VerdictWord({ best = "vendor", runner = "ah", margin = 300 }):find("VENDOR", 1, true) ~= nil, true, "header word vendor")
  eq(T.VerdictWord({ best = "de", runner = "ah", margin = 300 }):find("DISENCHANT", 1, true) ~= nil, true, "header word DE")
  eq(T.VerdictWord({ best = "ah", net = 5 }), nil, "no runner-up, no header word")

  -- ## Tooltip lines: verdict Always on the header, the runner-up on its own Shift line
  local def = T.Defaults()
  eq(def.lines.verdict, "always", "verdict default Always"); eq(def.lines.runnerUp, "off", "runner-up default Off")
  eq(def.verdictAt, "header", "verdict on the header by default")
  eq(T.Config({ tooltip = { verdictAt = "bogus" } }).verdictAt, "header", "config repairs verdict placement")
  local cfg = T.Config({})
  cfg.lines.runnerUp = "shift"
  local S = { verdict = { best = "ah", runner = "vendor", runnerNet = 100, margin = 1200 }, soldQty = 0, lostQty = 0, boughtQty = 0, depositLost = 0 }
  local function has(lines, key) for _, l in ipairs(lines) do if l.key == key then return true end end return false end
  local hl = T.BuildLines(S, nil, cfg, false, NOW)
  eq(hl.header and hl.header.text:find("AH", 1, true) ~= nil, true, "header: shown without Shift (Always)")
  eq(has(hl, "verdict"), false, "header: no own line"); eq(has(hl, "runnerUp"), false, "runner-up waits for Shift")
  eq(has(hl, "hint"), true, "Hold Shift for more shows: the runner-up is hidden")
  hl = T.BuildLines(S, nil, cfg, true, NOW)
  eq(has(hl, "runnerUp"), true, "runner-up shown with Shift"); eq(has(hl, "hint"), false, "no hint with Shift")
  local added = {}
  local tip = { AddLine = function(_, l) added[#added + 1] = l end, AddDoubleLine = function(_, l, r) added[#added + 1] = l .. "|" .. r end }
  eq(T.AddBlock(tip, S, nil, cfg, true, NOW), true, "block is added")
  eq(added[1], " ", "a blank line above the block")
  eq(added[2]:find("Ledger", 1, true) ~= nil and added[2]:find("AH", 1, true) ~= nil and added[2]:find("beats", 1, true) == nil, true,
    "header is only Ledger and the verdict word")
  eq(added[3]:find("beats", 1, true) ~= nil, true, "the runner-up is the line below the header")
  cfg.verdictAt = "line"
  eq(has(T.BuildLines(S, nil, cfg, false, NOW), "verdict"), true, "line: shown without Shift (Always)")
  cfg.lines.verdict = "shift"
  eq(has(T.BuildLines(S, nil, cfg, false, NOW), "verdict"), false, "line: Shift hides it without Shift")
  eq(has(T.BuildLines(S, nil, cfg, true, NOW), "verdict"), true, "line: Shift shows it with Shift")
  cfg.lines.verdict = "off"
  eq(has(T.BuildLines(S, nil, cfg, true, NOW), "verdict"), false, "off hides it")
  cfg.verdictAt = "header"
  eq(T.BuildLines(S, nil, cfg, true, NOW).header, nil, "off hides the header word")
  -- FAL-592: disenchant beat the vendor and the AH was held back: the runner-up row, then the held AH row under it
  cfg.lines.verdict = "always"
  local SH = { verdict = { best = "de", runner = "vendor", runnerNet = 100, margin = 400, ahHeld = { net = 900, gain = 800, why = "junk" } },
    soldQty = 0, lostQty = 0, boughtQty = 0, depositLost = 0 }
  local function rowsOf(key, lines) local o = {}; for _, l in ipairs(lines) do if l.key == key then o[#o + 1] = l end end return o end
  local ru = rowsOf("runnerUp", T.BuildLines(SH, nil, cfg, true, NOW))
  eq(#ru, 2, "header: the runner-up line has two rows")
  eq(ru[1] and ru[1].text:find("beats", 1, true) ~= nil, true, "first: disenchant beats vendor")
  eq(ru[2] and ru[2].text:find("never sold", 1, true) ~= nil, true, "second: the held AH")
  cfg.verdictAt = "line"
  local vr = rowsOf("verdict", T.BuildLines(SH, nil, cfg, true, NOW))
  eq(#vr, 2, "line: the verdict row, then the held AH row")
  eq(vr[1] and vr[1].right:find("beats", 1, true) ~= nil, true, "the runner-up in the verdict row's right column")
  eq(vr[2] and vr[2].text:find("never sold", 1, true) ~= nil, true, "the held AH row under it")
  SH.verdict = { best = "vendor", ahHeld = { net = 900, gain = 50, why = "margin" } }
  vr = rowsOf("verdict", T.BuildLines(SH, nil, cfg, true, NOW))
  eq(#vr == 1 and vr[1].right:find("margin", 1, true) ~= nil, true, "a held AH alone fills the right column")
  cfg.verdictAt, cfg.lines.verdict = "header", "off"
  -- FAL-682: a block of the hint alone keeps the one Ledger header, topic headers on or off
  for _, on in ipairs({ true, false }) do
    cfg.groupHeads = on
    local only = {}
    T.AddBlock({ AddLine = function(_, l) only[#only + 1] = l end, AddDoubleLine = function(_, l, r) only[#only + 1] = l .. "|" .. r end },
      S, nil, cfg, false, NOW)
    eq(#only == 3 and only[2] == T.HeadText(nil) .. "|" and only[3]:find("Hold Shift", 1, true) == 1, true,
      "the hint alone under Ledger (groupHeads " .. tostring(on) .. "): " .. table.concat(only, " / "))
  end
  cfg.groupHeads = true

  -- ## Vendor price wrapper: the client's sellPrice only (FAL-345)
  local H = A.History
  eq(H.VendorPrice(100, nil), nil, "no source, no price")
  local saveA, saveGI = Auctionator, GetItemInfo
  GetItemInfo = function() return nil, nil, nil, nil, nil, nil, nil, nil, nil, nil, 777 end
  eq(H.VendorPrice(100, nil), 777, "GetItemInfo fallback")
  -- Auctionator's vendor price cache holds what a merchant charges: 4x the 777 a vendor pays here
  Auctionator = { API = { v1 = { GetVendorPriceByItemID = function(_, id) return id == 100 and 4 * 777 or nil end } } }
  eq(H.VendorPrice(100, nil), 777, "the client's sell price decides when known")
  GetItemInfo = function() return nil end
  eq(H.VendorPrice(100, nil), nil, "client has not loaded the item: unknown, never Auctionator's merchant price")
  GetItemInfo = function() return "Thing", nil, nil, nil, nil, nil, nil, nil, nil, nil, 0 end
  eq(H.VendorPrice(100, nil), nil, "a sell price of 0 is no vendor price, whatever Auctionator has")
  Auctionator, GetItemInfo = saveA, saveGI

  -- ## SellAdvisor.Evaluate end to end: deposit learned from the posting, own sell chance, cached helpers
  fresh()
  local db = A.DB.Get()
  db.postings[1] = { id = 1, itemID = 100, item = "Thing", qty = 10, unit = 100000, duration = 1, deposit = 5000, char = "Hero-Realm", t = NOW - 7200 }
  db.sales[1] = { itemID = 100, itemName = "Thing", qty = 8, gross = 760000, cut = 40000, postingId = 1, char = "Hero-Realm", t = NOW - 50 }
  db.failures[1] = { itemID = 100, itemName = "Thing", qty = 2, kind = "expired", depositLost = 1000, postingId = 1, char = "Hero-Realm", t = NOW - 40 }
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
  local c = A.SellChance.Chance(100, { db = db, now = NOW, ah = "faction" }).chance
  GetItemInfo = saveGI
  A.Market.ValueOf = saveV
  eq(v and v.depositSource, "recorded", "uses the recorded deposit"); eq(v and v.chance, c, "uses own chance")
  eq(v and v.margin ~= nil and math.abs(v.margin - (95000 - 6000 * (1 - c) / c - 50000)) < 1e-6, true, "end-to-end margin (deposit 500 at 2 h, x12 at 24 h)")
  eq(v and v.best, "ah", "end-to-end AH wins")
  eq(SA.Evaluate({ itemID = 5, name = "x" }, SA.Context(db, NOW, "faction")), nil, "no vendor or market price, no verdict")

  -- ## The hook: every line follows its own mode under both global modes (no block-wide Shift gate)
  fresh()
  local db2 = A.DB.Get()
  db2.sales[1] = { id = 1, t = NOW - 100, qty = 2, gross = 200, cut = 10, itemID = 100, itemName = "Foo", char = "A-R" }
  local function shown(shiftHeld)
    IsShiftKeyDown = function() return shiftHeld end
    local texts = {}
    local tt = { GetItem = function() return "Foo", "|cffffffff|Hitem:100::::::::70:::::|h[Foo]|h|r" end, Show = function() end,
      AddLine = function(_, l) texts[#texts + 1] = l end, AddDoubleLine = function(_, l, r) texts[#texts + 1] = l .. "|" .. r end }
    T.Process(tt, nil)
    return table.concat(texts, "\n")
  end
  for _, pro in ipairs({ false, true }) do
    A.Mode.Set(pro)
    A.ItemStats.Invalidate()
    local c2 = T.Config()
    c2.show = "shift" -- the old block-wide switch is ignored
    c2.lines.sold, c2.lines.rate = "always", "always"
    local plain = shown(false)
    eq(plain:find("Sold", 1, true) ~= nil and plain:find("Sell chance", 1, true) ~= nil, true, "pro=" .. tostring(pro) .. ": Always shows without Shift")
    eq(plain:find("Hold Shift for more", 1, true) ~= nil, true, "pro=" .. tostring(pro) .. ": the hint shows while Shift lines are hidden")
    eq(plain:find("Trend", 1, true), nil, "pro=" .. tostring(pro) .. ": Shift lines wait")
    c2.lines.sold = "off"
    eq(shown(true):find("Sold", 1, true), nil, "pro=" .. tostring(pro) .. ": Off stays off with Shift")
    c2.lines.sold = "shift"
    eq(shown(false):find("Sold", 1, true), nil, "pro=" .. tostring(pro) .. ": Shift line hidden without Shift")
    eq(shown(true):find("Sold", 1, true) ~= nil, true, "pro=" .. tostring(pro) .. ": Shift line shown with Shift")
  end
  eq(T.Config().show, nil, "the old block-wide switch is dropped from saved settings")

  -- ## The installed hook puts the block last: lines another addon adds after our post call come before it
  do
    local saveTDP, saveEnum = TooltipDataProcessor, Enum
    local postCalls = {}
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) postCalls[#postCalls + 1] = fn end, AddLinePreCall = function() end }
    Enum = { TooltipDataType = { Item = 0 } }
    T.Install()
    TooltipDataProcessor, Enum = saveTDP, saveEnum
    local post = postCalls[#postCalls]
    IsShiftKeyDown = function() return false end
    A.ItemStats.Invalidate()
    T.Config().lastTrades = true
    local texts, scripts, shows = {}, {}, 0
    local FOO = function() return "Foo", "|cffffffff|Hitem:100::::::::70:::::|h[Foo]|h|r" end
    local tt = { GetItem = FOO, Show = function() shows = shows + 1 end,
      HookScript = function(self, name, fn) scripts[name] = fn end,
      AddLine = function(_, l) texts[#texts + 1] = l end, AddDoubleLine = function(_, l, r) texts[#texts + 1] = l .. "|" .. r end }
    local function find(s) for i, l in ipairs(texts) do if l:find(s, 1, true) then return i end end end
    local function set() -- the client clearing and filling the tooltip, then another addon's line
      for k in pairs(texts) do texts[k] = nil end
      if scripts.OnTooltipCleared then scripts.OnTooltipCleared(tt) end
      texts[1] = "Foo"
      post(tt, { id = 100 })
      tt:AddLine("Other addon")
    end
    set()
    eq(find("Ledger"), nil, "the block waits for the next frame")
    eq(find("Last sold") ~= nil and find("Last sold") < find("Other addon"), true,
      "last sold stays in the post call, above the other addon's line (Auctionator did not add it)")
    shows = 0
    scripts.OnUpdate(tt)
    local at = find("Ledger")
    eq(at and at > find("Other addon") and texts[at - 1] == " ", true,
      "other lines, then a blank line and the block: " .. table.concat(texts, "\n"))
    eq(shows > 0, true, "the tooltip is resized after the deferred block")
    local n = #texts
    scripts.OnUpdate(tt)
    eq(#texts, n, "one block per fill")
    set(); scripts.OnUpdate(tt)
    eq(#texts, n, "a refresh gets one block again, still last")
    set(); scripts.OnTooltipCleared(tt)
    local before = #texts
    scripts.OnUpdate(tt)
    eq(#texts, before, "cleared with no new fill: nothing is added")
    set()
    tt.GetItem = function() return "Bar", "|cffffffff|Hitem:200::::::::70:::::|h[Bar]|h|r" end
    scripts.OnUpdate(tt)
    eq(find("Ledger"), nil, "the tooltip shows another item by then: no block")
    tt.GetItem = FOO
    local plain = {}
    local tt2 = { GetItem = FOO, Show = function() end, AddLine = function(_, l) plain[#plain + 1] = l end,
      AddDoubleLine = function(_, l, r) plain[#plain + 1] = l .. "|" .. r end }
    post(tt2, { id = 100 })
    eq(table.concat(plain, "\n"):find("Ledger", 1, true) ~= nil, true, "a tooltip without HookScript gets the block at once")

    -- An owner that re-sets the tooltip every frame after the tooltip's own OnUpdate (the profession window's
    -- crafted item icon): the deferred block would be wiped before it is drawn, so that item gets it at once.
    local frame, saveGT = 1, GetTime
    GetTime = function() return frame end
    local function fill(id)
      for k in pairs(texts) do texts[k] = nil end
      scripts.OnTooltipCleared(tt)
      texts[1] = "Foo"
      post(tt, { id = id })
      tt:AddLine("Other addon")
    end
    local function blocks() local c = 0; for _, l in ipairs(texts) do if l:find("Ledger", 1, true) then c = c + 1 end end; return c end
    if scripts.OnHide then scripts.OnHide(tt) end
    fill(100) -- OnEnter
    for f = 2, 4 do
      frame = f
      scripts.OnUpdate(tt) -- the tooltip's own OnUpdate, then ours
      fill(100) -- the icon's OnUpdate re-sets it
      eq(blocks(), 1, "re-set every frame: the block is on the tooltip when drawn, frame " .. f)
    end
    tt.GetItem = function() return "Bar", "|cffffffff|Hitem:200::::::::70:::::|h[Bar]|h|r" end
    fill(200)
    tt.GetItem = FOO
    fill(100)
    eq(blocks(), 0, "after another item, the block waits for the next frame again")
    if scripts.OnHide then scripts.OnHide(tt) end
    frame = 10; fill(100)
    frame = 11; scripts.OnUpdate(tt)
    frame = 20; fill(100); scripts.OnUpdate(tt) -- a bag's timed refresh: re-set inside the tooltip's own OnUpdate
    eq(blocks() == 1 and find("Ledger") > find("Other addon"), true,
      "timed refresh keeps the block last: " .. table.concat(texts, "\n"))
    GetTime = saveGT
  end

  -- ## Every tooltip setting has a reader: building tooltips (with and without Shift, both line placements of the
  -- verdict) and the Sell Price hook read each key of T.Defaults, so no Settings control is left doing nothing.
  local real, read = T.Config(), {}
  local proxy = setmetatable({}, { __index = function(_, k) read[k] = true; return real[k] end,
    __newindex = function(_, k, v) real[k] = v end })
  local saveConfig = T.Config
  T.Config = function() return proxy end
  for _, at in ipairs({ "header", "line" }) do
    real.verdictAt = at
    A.ItemStats.Invalidate(); shown(false)
    A.ItemStats.Invalidate(); shown(true)
  end
  T.HideSellPrice()
  T.Config = saveConfig
  local unread = {}
  for k in pairs(T.Defaults()) do if not read[k] then unread[#unread + 1] = k end end
  table.sort(unread)
  eq(table.concat(unread, ","), "", "every tooltip setting is read while building a tooltip")
  A.Mode.Set(false)
  IsShiftKeyDown = nil

  -- ## Where the tooltip's copy is: the item GUID's location, else the character's counts
  local oldC, oldEq, oldCount = C_Item, IsEquippedItem, GetItemCount
  local function loc(equip) return { IsEquipmentSlot = function() return equip end } end
  C_Item = { GetItemLocation = function(g) return g == "worn" and loc(true) or g == "bag" and loc(false) or nil end,
    IsEquippedItem = function(id) return id == 1 end, GetItemCount = function(id) return id == 2 and 3 or 0 end }
  eq(T.HeldAt({ guid = "worn" }, 2), "equipped", "GUID in an equipment slot: equipped")
  eq(T.HeldAt({ guid = "bag" }, 1), "bags", "GUID in a bag: bags, though a copy is worn")
  eq(T.HeldAt({}, 1), "equipped", "no GUID, a copy worn: equipped")
  eq(T.HeldAt({}, 2), "bags", "no GUID, copies in the bags: bags")
  eq(T.HeldAt({}, 3), nil, "no GUID, no copy: a link")
  eq(T.HeldAt(nil, nil), nil, "nothing known: not held")
  C_Item, IsEquippedItem, GetItemCount = oldC, oldEq, oldCount
  -- ## FAL-493: saved line modes move to the new defaults unless the player changed them, once
  do
    local old = { runnerUp = "shift", trendVol = "shift", rate = "always", market = "always", exact = "always", sparks = "shift",
      sold = "shift", failed = "shift", bought = "shift", paid = "shift", flips = "shift", postHint = "shift", owned = "shift",
      stack = "shift", ahLowest = "shift", vendorPrice = "shift", craftCost = "shift", bagSlot = "shift", verdict = "always",
      disenchant = "shift", convert = "shift", recipeWhere = "always", recipeWho = "always", recipeProfit = "shift", crate = "always" }
    local function migrated(edit)
      local lines = {}
      for k, v in pairs(old) do lines[k] = v end
      if edit then edit(lines) end
      local s = { tooltip = { lines = lines } }
      A.DB.MigrateSettings(s)
      return s.tooltip.lines, s
    end
    local l = migrated()
    local added = { sellThrough = true, droppedBy = true, otherAH = true, mobWorth = true, mobMore = true, mobSkin = true,
      node = true, trend7d = true, trend30d = true, auctionMaster = true } -- new lines: T.Config fills them, the migration does not
    -- v1 then v2 (FAL-537) in one run: every line the player never touched ends on today's default
    for _, line in ipairs(T.LINES) do
      if added[line.key] then eq(l[line.key], nil, "the migration leaves the new line " .. line.key .. " to T.Config")
      else eq(l[line.key], line.def, "an untouched save takes the current default of " .. line.key) end
    end
    eq(l.ahLowest, nil, "the old AH lowest key is dropped")
    l = migrated(function(x) x.market = "off" end)
    eq(l.marketVolatility, "off", "market off: volatility off"); eq(l.marketVolume, "off", "market off: volume off")
    l = migrated(function(x) x.rate = "ctrl" end)
    eq(l.rate .. l.rateSpeed .. l.rateStop, "altaltalt", "rate ctrl: its parts follow it, and Ctrl lines wait for Alt")
    l = migrated(function(x) x.disenchant = "off"; x.exact = "always"; x.ahLowest = "always" end)
    eq(l.disenchant, "off", "a changed line stays"); eq(l.exact, nil, "the removed exact line is dropped (FAL-539)")
    eq(l.marketLowest, "always", "AH lowest the player changed moves onto marketLowest")
    local l2, s = migrated(function(x) x.market = "off" end)
    s.tooltip.lines.market = "always"; A.DB.MigrateSettings(s)
    eq(s.tooltip.lines.marketVolume, "off", "the migration runs once")
    -- a save with no tooltip table (new profile, Reset settings): marked fresh, so a later choice is never migrated
    local fresh1 = {}
    A.DB.MigrateSettings(fresh1); A.DB.MigrateSettings(fresh1)
    eq(fresh1.tooltip and fresh1.tooltip.linesV, A.DB.TOOLTIP_LINES_V, "no tooltip table: marked, two runs in a row")
    local cfgNew = T.Config(fresh1)
    cfgNew.lines.disenchant, cfgNew.lines.sparks = "shift", "always"
    A.DB.MigrateSettings(fresh1)
    eq(cfgNew.lines.disenchant .. cfgNew.lines.sparks, "shiftalways", "a choice made after a reset survives the next migration run")
    local reset = {}
    T.Config(reset).lines.sparks = "always"
    A.DB.MigrateSettings(reset)
    eq(reset.tooltip.lines.sparks, "always", "T.Config's own table is marked too")
    local bare = { tooltip = {} }
    A.DB.MigrateSettings(bare)
    eq(bare.tooltip.lines, nil, "a save with no saved modes gets none (the defaults fill in)")
  end
  -- ## FAL-590: the Herbs and Mining node lines merge into one node line, on every run whatever the mark
  do
    local function merged(herb, ore, order)
      local s = { tooltip = { linesV = A.DB.TOOLTIP_LINES_V, lines = { nodeHerb = herb, nodeOre = ore }, order = order } }
      A.DB.MigrateSettings(s)
      return s.tooltip
    end
    local t = merged("always", "always")
    eq(t.lines.node, "always", "both On: On")
    eq(t.lines.nodeHerb == nil and t.lines.nodeOre == nil, true, "the old keys are dropped")
    eq(merged("shift", "off").lines.node, "shift", "Herbs changed: its mode wins")
    eq(merged("always", "off").lines.node, "off", "Herbs left On, Mining changed: Mining's mode")
    eq(merged(nil, "alt").lines.node, "alt", "only Mining saved: its mode")
    eq(merged(nil, nil).lines.node, nil, "neither saved: T.Config fills the default")
    eq(merged("bogus", "off").lines.node, "off", "a corrupt Herbs mode loses to a changed Mining one")
    t = merged("always", "always", { mobs = { "nodeOre", "mobSkin", "nodeHerb", "mobWorth", "mobMore" } })
    eq(table.concat(T.Config({ tooltip = t }).order.mobs, ","), "mobSkin,node,mobWorth,mobMore", "the node line takes the Herbs line's place")
    t = { tooltip = { linesV = A.DB.TOOLTIP_LINES_V, lines = { node = "off", nodeHerb = "always" } } }
    A.DB.MigrateSettings(t)
    eq(t.tooltip.lines.node, "off", "a node line already saved stays")
  end
  -- ## FAL-537: a 0.1.5 save (linesV 1, every line written by T.Config) moves to the minimal defaults, its own choices stay
  do
    local function v1Save(edit)
      local s = { tooltip = { linesV = 1, lastTrades = true, lines = {} } }
      local v1Def = { runnerUp = "shift", disenchant = "always", convert = "shift", rate = "always", rateSpeed = "shift",
        market = "always", marketLowest = "shift", otherAH = "shift", sparks = "shift", sellThrough = "always", sold = "shift",
        failed = "shift", bought = "shift", paid = "shift", flips = "shift", postHint = "shift", owned = "shift", stack = "shift",
        vendorPrice = "shift", craftCost = "shift", bagSlot = "shift", recipeWhere = "always", recipeWho = "always",
        recipeProfit = "shift", crate = "always" }
      for _, line in ipairs(T.LINES) do s.tooltip.lines[line.key] = v1Def[line.key] or line.def end
      if edit then edit(s.tooltip) end
      A.DB.MigrateSettings(s)
      return s.tooltip
    end
    local t = v1Save()
    for _, line in ipairs(T.LINES) do eq(t.lines[line.key], line.def, "a 0.1.5 save left alone: " .. line.key .. " takes the new default") end
    eq(t.lastTrades, false, "Last sold / Last bought left on (the old default) turns off")
    eq(t.linesV, A.DB.TOOLTIP_LINES_V, "marked")
    t = v1Save(function(x) x.lines.sold, x.lines.rate, x.lines.market, x.lines.droppedBy, x.lastTrades = "always", "shift", "off", "alt", false end)
    eq(t.lines.sold .. t.lines.rate .. t.lines.market .. t.lines.droppedBy, "alwaysshiftoffalt", "lines the player changed keep their mode")
    eq(t.lastTrades, false, "Last sold / Last bought turned off stays off")
    t = v1Save(function(x) x.lines.owned = "ctrl" end)
    eq(t.lines.owned, "alt", "a Ctrl line waits for Alt")
    local s = { tooltip = t }
    t.lines.rate, t.lastTrades = "always", true
    A.DB.MigrateSettings(s)
    eq(t.lines.rate, "always", "the update runs once: a choice made after it stays"); eq(t.lastTrades, true, "and Last sold turned back on stays")
  end
  -- ## FAL-592: a save with Trader or Full applied before Convert first went On there (convert still Shift) takes On
  do
    local function v2Save(preset, edit)
      local t = { linesV = 2, lines = {} }
      T.ApplyPreset(t, preset)
      t.lines.convert = "shift" -- the preset's Convert first before FAL-591
      if edit then edit(t) end
      local s = { tooltip = t }
      A.DB.MigrateSettings(s)
      return s.tooltip
    end
    for _, p in ipairs({ "trader", "full" }) do
      local t = v2Save(p)
      eq(t.lines.convert .. "/" .. tostring(T.PresetOf(t)), "always/" .. p, p .. " applied before: Convert first takes On, the preset is named again")
      eq(t.linesV, A.DB.TOOLTIP_LINES_V, p .. ": marked")
    end
    local t = v2Save("trader", function(x) x.lines.sold = "always" end)
    eq(t.lines.convert, "shift", "a save that differs from the preset in another line keeps its Shift")
    t = v2Save("minimal")
    eq(t.lines.convert, "shift", "Minimal with Convert first on Shift keeps it")
    t = v2Save("trader", function(x) x.lines.convert = "alt" end)
    eq(t.lines.convert, "alt", "Convert first set to Alt stays")
    t.lines.convert = "shift"; A.DB.MigrateSettings({ tooltip = t })
    eq(t.lines.convert, "shift", "the update runs once")
  end

  -- ## FAL-493: no block on the equipped comparison; list rows follow settings.tooltip.listRows
  do
    local saveTDP, saveEnum, saveShift = TooltipDataProcessor, Enum, IsShiftKeyDown
    local postCalls = {}
    TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) postCalls[#postCalls + 1] = fn end, AddLinePreCall = function() end }
    Enum = { TooltipDataType = { Item = 0 } }
    T.Install()
    TooltipDataProcessor, Enum = saveTDP, saveEnum
    local post = postCalls[#postCalls]
    IsShiftKeyDown = function() return false end
    A.ItemStats.Invalidate()
    local function tip(name)
      local texts = {}
      return { GetName = function() return name end, Show = function() end,
        GetItem = function() return "Foo", "|cffffffff|Hitem:100::::::::70:::::|h[Foo]|h|r" end,
        AddLine = function(_, l) texts[#texts + 1] = l end, AddDoubleLine = function(_, l, r) texts[#texts + 1] = l .. "|" .. r end }, texts
    end
    local function ledger(texts) return table.concat(texts, "\n"):find("Ledger", 1, true) ~= nil end
    local t1, x1 = tip("GameTooltip"); post(t1, { id = 100 })
    eq(ledger(x1), true, "the item tooltip gets the block")
    for _, name in ipairs({ "ShoppingTooltip1", "ShoppingTooltip2" }) do
      local t, x = tip(name); post(t, { id = 100 })
      eq(#x, 0, name .. ": the comparison tooltip gets nothing, not even Last sold")
    end
    local cfg = T.Config()
    cfg.listRows = false
    local t3, x3 = tip("GameTooltip")
    T.OwnRow(function() post(t3, { id = 100 }) end)
    eq(#x3, 0, "listRows off: a list row's item tooltip gets no block")
    local t4, x4 = tip("GameTooltip"); post(t4, { id = 100 })
    eq(ledger(x4), true, "listRows off: other tooltips still get it (the row's call is over)")
    cfg.listRows = true
    local t5, x5 = tip("GameTooltip")
    T.OwnRow(function() post(t5, { id = 100 }) end)
    eq(ledger(x5), true, "listRows on: a list row's tooltip gets the block")
    eq(T.Defaults().listRows, true, "listRows is on by default")
    -- a refresh outside the row's call (Shift, the timed one) keeps the block off until the tooltip hides
    cfg.listRows = false
    local t6, x6 = tip("GameTooltip")
    t6.HookScript = function(self, name, fn) self.hooks = self.hooks or {}; self.hooks[name] = fn end
    T.OwnRow(function() post(t6, { id = 100 }) end)
    post(t6, { id = 100 })
    eq(#x6, 0, "listRows off: a refresh of a list row's tooltip adds no block")
    post(t6, { id = 200 }); post(t6, { id = 100 }); if t6.hooks.OnUpdate then t6.hooks.OnUpdate(t6) end
    eq(ledger(x6), true, "another item on that tooltip is no list row's: the block is back")
    t6.hooks.OnHide(t6)
    cfg.listRows = true
    IsShiftKeyDown = saveShift
  end
end

-- Tests for AHL-219: Waylaid Crates and Craftsman's Writs (Ledger/Favor.lua, Recorder/Favor.lua, the tooltip line, the
-- data files and scripts/build-writs.lua). Loaded by tests/run.lua; the Crates tab is covered in tests/ui_smoke.lua.
return function(A, eq, fresh, NOW)
  local F, CD, WD, T = A.Favor, A.CrateData, A.WritData, A.Tooltip
  local HERBS, SEALED1 = 248682, 248765 -- Apprentice Herbs: Peacebloom 2447 x20, Silverleaf 765 x20, Earthroot 2449 x10, ...
  local ARTISAN = 248695                -- an Artisan crate: no Favor estimate
  local WRIT, WRIT_QUEST = 264011, 94004 -- band 1, Alchemy

  -- ## Data files
  local n, bad = 0, nil
  for id, c in pairs(CD.CRATES) do
    n = n + 1
    local s = CD.SEALED[c.sealed]
    if not (s and s[1] == c.tier and (c.quality == 2) == (s[2] == 2) and #c.bundles > 0) then bad = bad or id end
    for _, b in ipairs(c.bundles) do if not (type(b[1]) == "number" and b[2] > 0 and type(b[3]) == "string") then bad = bad or id end end
  end
  eq(n >= 30, true, "every crate of the guides is in the table")
  eq(bad, nil, "each crate names its tier's sealed crate and bundles of item id, qty and name")
  local w, wbad = 0, nil
  for id, x in pairs(WD.LIST) do
    w = w + 1
    if not (x.quest > 0 and x.item > 0 and x.name ~= "" and x.band >= 1 and x.band <= 3 and F.WRIT_REP[x.band]) then wbad = wbad or id end
  end
  eq(w, 150, "150 writs generated"); eq(wbad, nil, "each writ has a quest, an item, a profession band with a reputation")

  -- ## The generator runs on a small fixture set and its output loads in Lua 5.1
  local out = os.tmpname()
  local ok = os.execute("lua5.1 scripts/build-writs.lua --csv tests/fixtures/wago --out " .. out .. " >/dev/null")
  eq(ok == 0 or ok == true, true, "build-writs runs on the fixtures")
  local saveW = A.WritData
  local chunk = loadfile(out)
  eq(chunk ~= nil, true, "the generated file compiles")
  if chunk then chunk() end
  local g = A.WritData and A.WritData.LIST or {}
  eq(g[900] and g[900].item, 500, "writ -> the crafted item of that name")
  eq(g[901] and g[901].name, "Heavy Bolt, Iron", "quoted CSV names with commas match")
  eq(g[901] and g[901].prof, "Blacksmithing", "profession from the recipe's skill line")
  eq(g[902] and g[902].band, 2, "a writ after a later profession starts the next band")
  eq(g[903], nil, "no writ for an item no profession makes")
  A.WritData = saveW
  os.remove(out)

  -- ## A crate: the cheapest priced bundle, unpriced bundles skipped
  fresh()
  local db = A.DB.Get()
  local prices = { [765] = 50, [2449] = 80, [2450] = 200 } -- Peacebloom and Mageroyal have no price
  local ctx = { priceOf = function(id) return prices[id] end, ownedOf = function(id) return id == HERBS and 2 or 0 end }
  local r = F.Crate(db, HERBS, ctx)
  eq(r.best and r.best.itemID, 2449, "the cheapest priced bundle: 10 Earthroot (800) beats 20 Silverleaf (1000)")
  eq(r.fill, 800, "fill = price x qty"); eq(r.owned, 2, "crates held")
  eq(r.favor, F.FAVOR_EST[1][1], "Apprentice white crate: the guide estimate"); eq(r.favorSource, "estimate", "marked estimated")
  eq(r.perFavor, 800 / F.FAVOR_EST[1][1], "per Favor = fill / Favor without a crate price")
  prices[HERBS] = 100
  r = F.Crate(db, HERBS, ctx)
  eq(r.perFavor, (800 + 100) / F.FAVOR_EST[1][1], "the crate's own price adds to the fill")
  prices[2449] = nil; prices[765] = nil; prices[2450] = nil
  r = F.Crate(db, HERBS, ctx)
  eq(r.best, nil, "no bundle priced: no fill"); eq(r.perFavor, nil, "and no gold per Favor")
  eq(F.Crate(db, 12345, ctx), nil, "not a crate")

  -- ## Ranking: cheapest per Favor first, unknown Favor or fill last
  prices = { [2449] = 80, [2770] = 5 } -- Apprentice Herbs 800, Apprentice Ore 20 Copper Ore = 100
  ctx.priceOf = function(id) return prices[id] end
  for _, b in ipairs(CD.CRATES[ARTISAN].bundles) do prices[b[1]] = 1 end -- priced, but Favor unknown
  local rows = F.Crates(db, NOW, ctx)
  eq(rows[1].crateID, 248683, "the cheapest per Favor first")
  eq(rows[2].crateID, HERBS, "then the next")
  local artisan
  for i, x in ipairs(rows) do if x.crateID == ARTISAN then artisan = i end end
  eq(rows[artisan].favor, nil, "Artisan Favor is unknown"); eq(rows[artisan].perFavor, nil, "and not ranked")
  eq(artisan > 2, true, "an unranked crate sorts after the ranked ones")

  -- ## Learned Favor: a value seen twice, the most seen wins (the smaller on a tie); one odd sample never counts
  eq(F.LearnFavor(db, SEALED1, 7), false, "one sample is not enough"); eq(select(2, F.FavorOf(db, HERBS)), "estimate", "still the estimate")
  eq(F.LearnFavor(db, SEALED1, 7), true, "seen twice: learned"); eq((F.FavorOf(db, HERBS)), 7, "learned Favor wins")
  eq(select(2, F.FavorOf(db, HERBS)), "learned", "marked learned")
  eq(F.LearnFavor(db, SEALED1, 3), false, "one bad sample does not replace it")
  F.LearnFavor(db, SEALED1, 9)
  eq(F.LearnFavor(db, SEALED1, 9), false, "a tie keeps the smaller (a perk bonus is not the usual pay)"); eq((F.FavorOf(db, HERBS)), 7, "still 7")
  eq(F.LearnFavor(db, SEALED1, 9), true, "seen more often: replaces it"); eq((F.FavorOf(db, HERBS)), 9, "now 9")
  for v = 20, 30 do F.LearnFavor(db, SEALED1, v) end
  local kinds = 0
  for _ in pairs(F.Trade(db).favorSeen[SEALED1]) do kinds = kinds + 1 end
  eq(kinds <= F.SEEN_MAX, true, "samples per crate are capped"); eq((F.FavorOf(db, HERBS)), 9, "and the learned value stays")
  F.LearnFavor(db, CD.CRATES[ARTISAN].sealed, 40); F.LearnFavor(db, CD.CRATES[ARTISAN].sealed, 40)
  r = F.Crate(db, ARTISAN, ctx)
  eq(r.favor, 40, "an unknown tier learns its Favor"); eq(r.perFavor ~= nil, true, "and is ranked")

  -- ## Turn-in matching: one sealed crate gone, one Favor gain and one quest turn-in within the window
  local wt = F.NewWatch()
  eq(F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW), nil, "a third of a match")
  eq(F.Watch(wt, "gain", 7, NOW + 1), nil, "two thirds")
  local id, got = F.Watch(wt, "turnin", 1, NOW + 2)
  eq(id, SEALED1, "the crate"); eq(got, 7, "its Favor")
  F.Watch(wt, "turnin", 1, NOW); F.Watch(wt, "gain", 7, NOW)
  eq((F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW + 1)), SEALED1, "any order")
  F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW); F.Watch(wt, "gain", 7, NOW)
  eq((F.Watch(wt, "turnin", 1, NOW + F.MATCH_WINDOW + 1)), nil, "too far apart: no match")
  F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW + 15)
  eq((F.Watch(wt, "gain", 3, NOW + 15)), nil, "no turn-in (a crate put in the mail and an unrelated gain): no match")
  F.Watch(wt, "drop", { [SEALED1] = 1, [248766] = 1 }, NOW + 30); F.Watch(wt, "gain", 20, NOW + 30)
  eq((F.Watch(wt, "turnin", 1, NOW + 30)), nil, "two crates at once: no match")
  F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW + 45); F.Watch(wt, "gain", 7, NOW + 45, true)
  eq((F.Watch(wt, "turnin", 1, NOW + 45)), nil, "a gain that hit the cap: no match")
  -- two quick turn-ins: A's drop, B's drop, then A's gain and turn-in must not pair B's crate with A's Favor
  F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW + 60); F.Watch(wt, "drop", { [248766] = 1 }, NOW + 61)
  F.Watch(wt, "gain", 7, NOW + 61)
  eq((F.Watch(wt, "turnin", 1, NOW + 61)), nil, "two drops in the window: no match")
  F.Watch(wt, "drop", { [SEALED1] = 1 }, NOW + 75); F.Watch(wt, "gain", 7, NOW + 75); F.Watch(wt, "gain", 7, NOW + 76)
  eq((F.Watch(wt, "turnin", 1, NOW + 76)), nil, "two gains in the window: no match")

  -- ## The recorder: bag counts (bank included), the currency and the turn-in feed the matcher
  fresh()
  db = A.DB.Get()
  local bag, favor, cap, clock = { [SEALED1] = 3, [248766] = 1 }, 100, 0, 1000
  local saveCI, saveCC, saveGIC, saveGT = C_CurrencyInfo, C_Item and C_Item.GetItemCount, GetItemCount, GetTime
  C_CurrencyInfo = { GetCurrencyInfo = function(c) return c == F.CURRENCY and { quantity = favor, maxQuantity = cap } or nil end }
  C_Item = C_Item or {}
  local bankArg
  C_Item.GetItemCount = function(i, bank) bankArg = bank; return bag[i] or 0 end
  GetTime = function() return clock end
  local Rec = A.FavorRec
  local function turnIn(id, pay)
    clock = clock + 10
    bag[id] = bag[id] - 1; Rec.OnBags()
    favor = favor + pay; Rec.OnCurrency()
    Rec.OnTurnedIn("QUEST_TURNED_IN", 1)
  end
  Rec.Start()
  eq(bankArg, true, "the counts include the bank")
  turnIn(SEALED1, 8)
  eq(F.Trade(db).favor[SEALED1], nil, "one turn-in is a sample, not yet learned")
  turnIn(SEALED1, 8)
  eq(F.Trade(db).favor[SEALED1], 8, "two matching turn-ins teach the crate's Favor")
  clock = clock + 10
  bag[SEALED1] = bag[SEALED1] - 1; Rec.OnBags() -- into the bank or the mail: counts drop...
  favor = favor + 3; Rec.OnCurrency()         -- ...and some unrelated Favor lands, but no turn-in
  clock = clock + 10; Rec.OnTurnedIn("QUEST_TURNED_IN", 1)
  eq(F.Trade(db).favorSeen[SEALED1][3], nil, "a crate moved away with an unrelated gain is no sample")
  bag[SEALED1] = 2
  clock = clock + 10; Rec.OnBags()
  cap = favor + 5
  turnIn(SEALED1, 5); turnIn(SEALED1, 5)
  eq(F.Trade(db).favorSeen[SEALED1][5], nil, "gains that hit the cap are no samples"); cap = 0
  clock = clock + 10
  bag[SEALED1], bag[248766] = 2, 1; Rec.OnBags()
  clock = clock + 10
  bag[SEALED1] = 1; Rec.OnBags(); bag[248766] = 0; Rec.OnBags()
  favor = favor + 8; Rec.OnCurrency(); Rec.OnTurnedIn("QUEST_TURNED_IN", 1)
  favor = favor + 12; Rec.OnCurrency(); Rec.OnTurnedIn("QUEST_TURNED_IN", 2)
  eq(F.Trade(db).favorSeen[248766], nil, "two quick turn-ins teach nothing")
  eq(F.Trade(db).favorSeen[SEALED1][8], 2, "and add no sample to the first crate")
  A.Modules.Set("crates", false)
  clock = clock + 10
  turnIn(SEALED1, 1); turnIn(SEALED1, 1)
  eq(F.Trade(db).favorSeen[SEALED1][1], nil, "module off: nothing learned")
  A.Modules.Set("crates", true)
  C_CurrencyInfo = { GetCurrencyInfo = function() error("boom") end }
  Rec.OnCurrency() -- a broken API is ignored
  C_CurrencyInfo, C_Item.GetItemCount, GetItemCount, GetTime = saveCI, saveCC, saveGIC, saveGT

  -- ## Writ quantity from the quest log: on accept, or once the log loads it; at the start for writs already held
  local saveQL = C_QuestLog
  local loaded = false
  C_QuestLog = { GetQuestObjectives = function(q) return q == WRIT_QUEST and loaded and { { type = "item", numRequired = 3 } } or {} end,
    IsOnQuest = function(q) return q == WRIT_QUEST end }
  Rec.OnAccepted("QUEST_ACCEPTED", 5, WRIT_QUEST)
  eq(F.Trade(db).writs[WRIT_QUEST], nil, "objectives not loaded yet")
  loaded = true; Rec.OnQuestLog()
  eq(F.Trade(db).writs[WRIT_QUEST], 3, "read on the next quest log update")
  F.Trade(db).writs[WRIT_QUEST] = nil
  loaded = false; Rec.Start()
  loaded = true; Rec.OnQuestLog()
  eq(F.Trade(db).writs[WRIT_QUEST], 3, "a writ in the log at the start is read once its objectives load")
  F.Trade(db).writs[WRIT_QUEST] = nil
  A.Modules.Set("crates", false); A.Modules.Set("crates", true)
  eq(F.Trade(db).writs[WRIT_QUEST], 3, "switching the module on reads the writs in the log")
  C_QuestLog = saveQL

  -- ## Writ cost = min(buy, craft) x qty, per reputation
  fresh()
  db = A.DB.Get()
  local item = WD.LIST[WRIT].item
  local buy, craft = 100, 60
  local wctx = { priceOf = function(i) return i == item and buy or nil end, craftOf = function(i) return i == item and craft or nil end }
  local x = F.Writ(db, WRIT, wctx)
  eq(x.qty, 1, "usually 1"); eq(x.qtyKnown, false, "until the quest log says")
  eq(x.how, "craft", "crafting is cheaper"); eq(x.cost, 60, "cost = craft")
  -- Journeyman writs pay 175 reputation since Blizzard's 8 Dec 2026 hotfix (was 75)
  eq(x.rep, 175, "band 1 reputation"); eq(x.perRep, 60 / 175, "gold per rep")
  buy = 50
  x = F.Writ(db, WRIT, wctx)
  eq(x.how, "buy", "buying is cheaper"); eq(x.cost, 50, "cost = buy")
  F.LearnWritQty(db, WRIT_QUEST, 3)
  x = F.Writ(db, WRIT, wctx)
  eq(x.qty, 3, "learned quantity"); eq(x.cost, 150, "cost x qty")
  buy, craft = nil, nil
  x = F.Writ(db, WRIT, wctx)
  eq(x.cost, nil, "no price, no cost"); eq(x.perRep, nil, "not ranked")

  -- the craft cost comes from cached recipes, materials priced through Crafting.Breakdown
  db.recipes[77001] = { n = "Test elixir", o = item, q = 2, r = { { 50001, 2 }, { 50002, 1 } } }
  db.recipes[77002] = { n = "Worse elixir", o = item, q = 1, r = { { 50001, 3 } } }
  F.ResetRecipes()
  local mat = { [50001] = 10, [50002] = 30 }
  eq(F.CraftCost(db, item, function(i) return mat[i], "auctionator" end, NOW), 25, "cheapest recipe per unit: (2x10 + 30) / 2")
  mat[50002] = nil
  eq(F.CraftCost(db, item, function(i) return mat[i], "auctionator" end, NOW), 30, "a recipe with an unpriced material is skipped")
  F.ResetRecipes()

  -- ## Tooltip bundles and the learned crate
  local text = "Waylaid Crate: Odd Stuff\nFill the crate with any bundle of the following:\n20 Peacebloom, 10x Earthroot or Mageroyal x5."
  local b = F.ParseBundles(text)
  eq(b and #b, 3, "three bundles read")
  eq(b and b[1][2] == 20 and b[1][3] == "Peacebloom", true, "\"20 Peacebloom\"")
  eq(b and b[2][2] == 10 and b[2][3] == "Earthroot", true, "\"10x Earthroot\"")
  eq(b and b[3][2] == 5 and b[3][3] == "Mageroyal", true, "\"Mageroyal x5\"")
  eq(F.ParseBundles("Waylaid Crate\nUse: open it"), nil, "no bundle line, nothing learned")
  eq(F.LearnBundles(db, HERBS, b), false, "a crate of the table is never overwritten")
  eq(F.LearnBundles(db, 990001, b), true, "an unknown crate learns its bundles")
  local names = { Peacebloom = 2447, Earthroot = 2449, Mageroyal = 785 }
  r = F.Crate(db, 990001, { priceOf = function(i) return i == 785 and 10 or nil end, idOf = function(nm) return names[nm] end })
  eq(r.best and r.best.itemID, 785, "learned bundles priced by name"); eq(r.favor, nil, "Favor of an unknown crate is ?")

  -- ## Tooltip line
  fresh()
  db = A.DB.Get()
  local tctx = { priceOf = function(i) return i == 2449 and 80 or nil end }
  local line = F.TooltipText(db, HERBS, NOW, tctx)
  eq(line and line:find("Fill: 10 Earthroot", 1, true) ~= nil, true, "the crate line names the cheapest fill")
  eq(line and line:find("per Favor (est.)", 1, true) ~= nil, true, "estimated Favor is marked")
  eq(F.TooltipText(db, ARTISAN, NOW, { priceOf = function() return 5 end }):find("Favor ?", 1, true) ~= nil, true, "unknown Favor is ?")
  eq(F.TooltipText(db, HERBS, NOW, { priceOf = function() return nil end }), "Crate: no bundle priced", "no prices")
  line = F.TooltipText(db, WRIT, NOW, { priceOf = function(i) return i == item and 40 or nil end })
  eq(line and line:find("^Writ: 1 ") ~= nil and line:find("(buy)", 1, true) ~= nil, true, "the writ line")
  eq(F.TooltipText(db, 2589, NOW, tctx), nil, "no line on other items")
  local cfg = T.Config({})
  cfg.lines.crate = "always"
  local S0, Mk0 = T.Sample(NOW)
  S0.crate = "Fill: x"
  local lines = T.BuildLines(S0, Mk0, cfg, false, NOW)
  local found
  for _, l in ipairs(lines) do if l.key == "crate" then found = l.right end end
  eq(found, "Fill: x", "the crate line shows without Shift")
  eq(T.Gather({ itemID = HERBS, name = "Crate" }, nil, cfg, NOW).crate ~= nil, true, "Gather fills the crate line")
  A.Modules.Set("crates", false)
  eq(T.Gather({ itemID = HERBS, name = "Crate" }, nil, cfg, NOW).crate, nil, "module off: no crate line")
  A.Modules.Set("crates", true)
  cfg.lines.crate = "off"
  eq(T.Gather({ itemID = HERBS, name = "Crate" }, nil, cfg, NOW).crate, nil, "line off: no crate line")

  -- the hook reads an unknown crate's bundles from its tooltip
  local tt = { Show = function() end, AddLine = function() end, AddDoubleLine = function() end }
  T.Process(tt, { id = 990002, hyperlink = "|cffffffff|Hitem:990002::::::::70:::::|h[Waylaid Crate: Odd Stuff]|h|r",
    lines = { { leftText = "Waylaid Crate: Odd Stuff" }, { leftText = "Fill the crate with any bundle of the following:" },
      { leftText = "20 Peacebloom" }, { leftText = "10 Earthroot" } } })
  eq(#(F.Trade(db).bundles[990002] or {}), 2, "the tooltip hook learns a new crate's bundles")
  A.Modules.Set("tooltip", false)
  T.Process(tt, { id = 990003, hyperlink = "|cffffffff|Hitem:990003::::::::70:::::|h[Waylaid Crate: Odder Stuff]|h|r",
    lines = { { leftText = "Fill the crate with any bundle of the following:" }, { leftText = "5 Earthroot" } } })
  eq(#(F.Trade(db).bundles[990003] or {}), 1, "the crate is learned with the tooltip lines off too")
  A.Modules.Set("crates", false)
  T.Process(tt, { id = 990004, hyperlink = "|cffffffff|Hitem:990004::::::::70:::::|h[Waylaid Crate: Oddest]|h|r",
    lines = { { leftText = "Fill the crate with any bundle of the following:" }, { leftText = "5 Earthroot" } } })
  eq(F.Trade(db).bundles[990004], nil, "but not with the Crates module off")
  A.Modules.Set("crates", true); A.Modules.Set("tooltip", true)

  -- ## Shopping list specs: the held crates' fills, merged by item
  local srows = {
    { crateID = 1, owned = 2, best = { itemID = 2449, qty = 10, name = "Earthroot" } },
    { crateID = 2, owned = 1, best = { itemID = 2449, qty = 10, name = "Earthroot" } },
    { crateID = 3, owned = 0, best = { itemID = 765, qty = 20, name = "Silverleaf" } },
    { crateID = 4, owned = 3 },
  }
  local specs = F.CrateSpecs(srows, function() return nil end)
  eq(#specs, 1, "held and priced crates only"); eq(specs[1].quantity, 30, "10 x 2 + 10 x 1 Earthroot")
  eq(specs[1].searchString, "Earthroot", "the bundle name when the client has none"); eq(specs[1].isExact, true, "exact search")
  eq(#F.CrateSpecs(srows, nil, true), 2, "all = true: every priced crate, at least one fill each")
  local cs = F.CrateSpecs(srows, function(id) if id < 100 then return "Crate " .. id end end, false, true)
  eq(#cs, 5, "with crates: each listed crate once, then the fills of the held ones")
  eq(cs[1].searchString, "Crate 1", "the crates come first, by the client's name"); eq(cs[4].searchString, "Crate 4", "a crate with no priced bundle is listed too")
  eq(cs[1].quantity, 1, "one search per crate"); eq(cs[5].searchString, "Earthroot", "the fills follow"); eq(cs[5].quantity, 30, "and merge as before")
  eq(#F.CrateSpecs({ { crateID = 1, itemName = "Waylaid Crate: A" }, { crateID = 1, itemName = "Waylaid Crate: A" } }, nil, false, true), 1, "no duplicates; the row's own name when the client has none")
  local ws = F.WritSpecs({ { itemID = 1, name = "Thing", qty = 2, owned = 3 }, { itemID = 2, name = "Other", qty = 1, owned = 0 } })
  eq(#ws, 1, "held writs only"); eq(ws[1].quantity, 6, "qty x writs held")
end

-- Tests for Source/Ledger/Plan.lua (AHL-81, Daily plan). Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local P, DAY = A.Plan, 86400
  local function near(got, want, label) eq(got ~= nil and math.abs(got - want) < 1e-6, true, label .. " (got " .. tostring(got) .. ")") end
  local mins = P.ActionMinutes(1)

  -- ## Settings and caps
  eq(P.Reserve(nil), 0, "no reserve by default"); eq(P.Reserve({ planReserve = 5000 }), 5000, "reserve setting")
  eq(P.Reserve({ planReserve = -3 }), 0, "a negative reserve is ignored")
  eq(P.Minutes({}), 30, "30 minutes by default"); eq(P.Minutes({ planMinutes = 12 }), 12, "minutes setting")
  eq(P.Minutes({ planMinutes = 0 }), 30, "zero minutes falls back")
  eq(P.Budget(10000, 2500), 7500, "budget = gold - reserve"); eq(P.Budget(1000, 2500), 0, "budget never negative")
  eq(P.Budget(nil, 0), nil, "unknown gold: no cap")
  eq(P.ActionMinutes(nil).ah, P.MINUTES.ah, "default AH minutes"); eq(mins.ah, 1, "measured AH minutes replace the default")
  eq(mins.vendor, P.MINUTES.vendor, "other kinds keep their defaults")

  -- ## Bags: post at the price curve's best point, else at market; vendor and DE
  local function ahVerdict(price, chance, deposit)
    return { best = "ah", net = price, deposit = deposit, duration = 3,
      options = { ah = { price = price, chance = chance, deposit = deposit } } }
  end
  local advice = { points = { { label = "Market", price = 1000, net = 400, chance = 0.6, confidence = "medium" } }, best = 1 }
  local asked
  local ctx = { cut = 0.05, mins = mins, stop = { [104] = true },
    advise = function(id, market, deposit, hours) asked = { id, market, deposit, hours }; if id == 101 then return advice end end }
  local bags = {
    { itemID = 101, name = "Curved", count = 5, slots = 2, verdict = ahVerdict(1000, 0.5, 10) },
    { itemID = 102, name = "Uncurved", count = 2, verdict = ahVerdict(1000, 0.5, 10) },
    { itemID = 103, name = "Junk", count = 4, slots = 3, verdict = { best = "vendor", net = 25 } },
    { itemID = 104, name = "Stopped", count = 3, verdict = ahVerdict(1000, 0.5, 10) },
    { itemID = 105, name = "Shard fodder", count = 2, slots = 2, verdict = { best = "de", net = 300 } },
    { itemID = 106, name = "Loser", count = 1, verdict = ahVerdict(100, 0.01, 50) },
    { itemID = 107, name = "Stopped junk", count = 1, verdict = { best = "vendor", net = 5 } },
  }
  ctx.stop[107] = true
  local got = {}
  for _, a in ipairs(P.FromBags(bags, ctx)) do got[a.itemID] = a end
  local post = got[101]
  eq(post.kind, "post", "AH-best bag item is a post"); eq(post.net, 400 * 5, "post net = best point net x count")
  eq(post.gold, 50, "post gold = deposit x count"); eq(post.slots, -2, "posting frees the item's stacks")
  near(post.minutes, 2, "one AH action per stack"); eq(post.confidence, "medium", "confidence of the best point")
  eq(asked[4], 24, "the curve is asked for the verdict's duration")
  near(got[102].net, 2 * (0.5 * (1000 - 50) - 0.5 * 10), "no curve: PostingNet at market")
  eq(got[102].confidence, "low", "no curve is low confidence"); eq(got[102].slots, -1, "stacks default to 1")
  eq(got[104], nil, "stop-posting item is not posted"); eq(got[106], nil, "no expected profit: left out")
  eq(got[103].kind, "vendor", "vendor item"); eq(got[103].net, 100, "vendor net x count"); eq(got[103].cash, 100, "vendor pays cash")
  eq(got[103].slots, -3, "vendoring frees every stack"); eq(got[103].gold, 0, "vendoring costs nothing")
  eq(got[107] ~= nil, true, "stop posting does not stop vendoring")
  eq(got[105].kind, "de", "disenchant item"); eq(got[105].slots, -1, "DE frees stacks but the mats take one")
  eq(got[105].cash, 0, "DE pays no cash")

  -- ## Buy list rows
  local buys = P.FromBuys({
    { itemID = 201, unitPrice = 100, qty = 10, units = 4, commodity = true, score = 30, estProfitUnit = 60, chance = 0.5,
      confidence = "high", trustLevel = "medium", pctOfValue = 0.5, auctionID = 9 },
    { itemID = 202, unitPrice = 500, qty = 2, buyout = 1000, score = 50, chance = 0.5, confidence = "high", trustLevel = "high" },
    { itemID = 203, unitPrice = 500, qty = 1, score = 0 },
    { itemID = 104, unitPrice = 500, qty = 1, score = 90 },
  }, ctx)
  eq(#buys, 2, "no-profit and stop-posting buys left out")
  eq(buys[1].net, 120, "commodity buy net = score x units the budget allows"); eq(buys[1].gold, 400, "commodity cost")
  eq(buys[1].confidence, "medium", "confidence = the lower of trust and sell chance")
  eq(buys[1].target.auctionID, 9, "buy targets the Sniper hit"); eq(buys[1].slots, 1, "a buy takes a slot")
  eq(buys[2].qty, 2, "outside the budget the whole listing"); eq(buys[2].gold, 1000, "single auction cost = buyout")
  near(buys[2].minutes, 2, "buy then post: two AH actions")

  -- ## Restock (items with a buy row left out)
  local cctx = { mins = mins, stop = {}, skip = { [201] = true },
    chanceOf = function(id) return { chance = id == 301 and 0.5 or 0.25, confidence = "high" } end }
  local rs = P.FromRestock({
    { itemID = 301, itemName = "Short", current = 100, value = 200, profit = 80, need = 5 },
    { itemID = 201, itemName = "Also a hit", current = 100, value = 200, profit = 80, need = 5 },
    { itemID = 302, itemName = "Stocked", current = 100, value = 200, profit = 80, need = 0 },
  }, cctx)
  eq(#rs, 1, "restock: buy rows and stocked items left out"); eq(rs[1].net, 80 * 5 * 0.5, "restock net = profit x need x chance")
  eq(rs[1].gold, 500, "restock gold = price x need")

  -- ## Crafts (craft loop losses left out; materials on hand need no gold)
  cctx.batch = 4
  cctx.loop = { [402] = { made = 10, sold = 8, profit = -500 }, [403] = { made = 10, sold = 9, profit = 900 } }
  local crafts = {}
  for _, a in ipairs(P.FromCrafts({
    { recipeID = 1, itemID = 401, itemName = "New", cost = 100, profit = 60, canCraft = 0, recipe = { r = { 1, 2 } } },
    { recipeID = 2, itemID = 402, itemName = "Loss", cost = 100, profit = 60, canCraft = 9 },
    { recipeID = 3, itemID = 403, itemName = "Winner", cost = 100, profit = 60, canCraft = 9 },
    { recipeID = 4, itemID = 404, itemName = "Unpriced", profit = 60 },
    { recipeID = 5, itemID = 405, itemName = "Thin", cost = 100, profit = -1 },
  }, cctx)) do crafts[a.itemID] = a end
  eq(crafts[402], nil, "craft loop loss: left out"); eq(crafts[404], nil, "unpriced materials: left out")
  eq(crafts[405], nil, "no profit: left out")
  eq(crafts[401].gold, 400, "no materials: buy them for the batch"); eq(crafts[401].confidence, "low", "no crafts recorded: low")
  near(crafts[401].net, 60 * 4 * 0.25, "craft net = profit x batch x chance")
  near(crafts[401].minutes, 2 * 1 + 4 * P.MINUTES.craft + 1, "buy each material, craft, post")
  eq(crafts[403].gold, 0, "materials on hand: no gold"); eq(crafts[403].confidence, "high", "profitable loop: chance confidence")
  eq(crafts[403].target.recipeID, 3, "craft targets its recipe")

  -- ## Relist from mail
  fresh()
  local db, char = A.DB.Get(), A.Util.Char()
  eq(#P.Relists(db, char, NOW), 0, "no mail snapshot: nothing to relist")
  db.inv = { [char] = { mail = { [100] = 3, [300] = 5 }, t = { mail = NOW } } }
  local function fail(id, t, kind, qty, extra)
    local f = { id = A.DB.NextId(), t = t, itemID = id, qty = qty, kind = kind, depositLost = 0, char = char, house = "R-A" }
    for k, v in pairs(extra or {}) do f[k] = v end
    db.failures[#db.failures + 1] = f
  end
  fail(100, NOW - DAY, "expired", 2); fail(100, NOW - 2 * DAY, "expired", 2); fail(100, NOW - DAY, "expired", 5, { lost = true })
  fail(100, NOW - DAY, "cancelled", 4); fail(200, NOW - DAY, "expired", 1); fail(300, NOW - 40 * DAY, "expired", 5)
  fail(300, NOW - DAY, "expired", 5, { char = "Other-Realm" })
  A.Data.Changed()
  local rl = P.Relists(db, char, NOW)
  eq(#rl, 1, "only recent own expiries still in the mail"); eq(rl[1].itemID, 100, "relist item")
  eq(rl[1].qty, 3, "relist capped by the mail count")
  local relist = P.FromRelist({
    { itemID = 100, qty = 3, name = "Linen", verdict = ahVerdict(1000, 0.5, 10) },
    { itemID = 101, qty = 1, name = "Vendor it", verdict = { best = "vendor", net = 30 } },
  }, { mins = mins, cut = 0.05 })
  eq(#relist, 1, "relist only where the AH is still best"); eq(relist[1].slots, 0, "relist keeps bag space")
  near(relist[1].minutes, P.MINUTES.mail + 1, "relist: take from mail, post"); eq(relist[1].gold, 30, "relist deposit")

  -- ## Mail expiring soon
  local mails = {
    { s = "Auction expired: Linen", n = 1, x = NOW + DAY },
    { s = "Auction successful: Wool", m = 5000, x = NOW + DAY },
    { s = "Gift", n = 2, x = NOW + 10 * DAY },
    { s = "Old", n = 1, x = NOW - 1 },
    { s = "Empty", x = NOW + DAY },
  }
  local mail = P.FromMail(mails, NOW, 3, { mins = mins, relisted = { Linen = true } })
  eq(#mail, 1, "mail: relisted, late, expired and empty mail left out"); eq(mail[1].net, 5000, "mail net = its gold")
  eq(mail[1].cash, 5000, "mail gold is cash"); eq(mail[1].slots, 0, "gold mail takes no slot")
  eq(#P.FromMail(mails, NOW, 3, { mins = mins }), 2, "expired-auction mail kept when no relist takes it")
  -- a long item name: the stored subject is cut for display, the stored full name still matches its relist
  local long = "Recipe: Elixir of Exceptionally Long Item Names"
  local e = A.MailExpiry.Entry("AH", "Auction expired: " .. long .. " (3)", 0, 1, 1, NOW)
  eq(e.s:sub(-3), "...", "long subject cut for display"); eq(e.i, long, "full item name kept"); eq(e.k, "expired", "mail kind kept")
  eq(#P.FromMail({ e }, NOW, 3, { mins = mins, relisted = { [long] = true } }), 0, "long-named expired mail not doubled with its relist")

  -- ## Rank: net per minute
  local function act(kind, net, minutes, gold, slots, cash, id)
    return { kind = kind, net = net, minutes = minutes, gold = gold or 0, slots = slots or 0, cash = cash, itemID = id }
  end
  local r = P.Rank({ act("buy", 300, 2, 0, 0, nil, 1), act("post", 100, 0.5, 0, 0, nil, 2), act("buy", 300, 2, 0, 0, nil, 3) })
  eq(r[1].itemID, 2, "best net per minute first"); eq(r[2].itemID, 1, "ties by item id"); eq(r[1].perMin, 200, "net per minute")

  -- ## Fill: gold, cash back, slots, freed slots, time
  local f = P.Fill(P.Rank({ act("buy", 300, 1, 500, 1, nil, 1), act("buy", 200, 1, 400, 1, nil, 2) }), { gold = 600 })
  eq(#f.steps, 1, "gold cap"); eq(f.rest[1].blocked, "gold", "blocked by gold"); eq(f.left.gold, 100, "gold left")
  f = P.Fill(P.Rank({ act("buy", 300, 1, 500, 1, nil, 1), act("vendor", 200, 1, 0, -1, 200, 2) }), { gold = 400 })
  eq(#f.steps, 2, "vendor cash pays for a buy held back"); eq(f.steps[1].itemID, 2, "vendor first, then the buy")
  eq(f.steps[2].step, 2, "steps numbered in order"); eq(f.totals.cash, 200, "cash total")
  f = P.Fill(P.Rank({ act("restock", 300, 1, 0, 1, nil, 1), act("post", 100, 1, 0, -2, nil, 2) }), { slots = 0 })
  eq(#f.steps, 2, "posting frees the slot a restock needs"); eq(f.steps[2].itemID, 1, "restock after the post")
  eq(f.left.slots, 1, "slots left"); eq(f.totals.slots, -1, "net slots")
  f = P.Fill(P.Rank({ act("restock", 300, 1, 0, 1, nil, 1) }), { slots = 0 })
  eq(f.rest[1].blocked, "slots", "no bag space")
  f = P.Fill(P.Rank({ act("post", 300, 1, nil, nil, nil, 1), act("post", 250, 1, nil, nil, nil, 2) }), { minutes = 1.5 })
  eq(#f.steps, 1, "minutes cap"); eq(f.rest[1].blocked, "time", "out of time"); near(f.left.minutes, 0.5, "minutes left")
  f = P.Fill(P.Rank({ act("buy", 300, 1, 500, 3, nil, 1), act("post", 1, 1, 0, -1, nil, 2) }), {})
  eq(#f.steps, 2, "no caps: everything"); eq(f.left.gold, nil, "unknown gold stays unknown")

  -- ## Build: empty inputs, restock skips items with a buy, stop posting
  local empty = P.Build({ now = NOW, gold = 1000, minutes = 30 })
  eq(#empty.actions, 0, "no inputs: no actions"); eq(#empty.steps, 0, "no inputs: empty plan")
  local B = P.Build({ now = NOW, cut = 0.05, mins = mins, gold = 10000, slots = 1, minutes = 30, stop = { [501] = true },
    chanceOf = function() return { chance = 0.5, confidence = "medium" } end,
    bags = { { itemID = 101, name = "Curved", count = 5, verdict = ahVerdict(1000, 0.5, 10) } },
    buys = { { itemID = 201, unitPrice = 100, qty = 1, score = 30, chance = 0.5, confidence = "high", trustLevel = "high" } },
    restock = { { itemID = 201, current = 100, value = 200, profit = 80, need = 5 },
      { itemID = 501, current = 100, value = 200, profit = 80, need = 5 } } })
  eq(#B.actions, 2, "restock of a bought or stop-posting item left out")
  eq(B.steps[1].kind, "post", "post ranks first"); eq(#B.steps, 2, "both fit")

  -- ## Minutes per AH action from your visits
  fresh()
  db = A.DB.Get()
  eq(P.AHMinutes(db, NOW).measured, false, "no visits: default")
  local v0 = NOW - 3600
  db.ahVisits = { { t = v0, stop = v0 + 600, char = char, house = "R-A" }, { t = NOW - 40 * DAY, stop = NOW - 40 * DAY + 600, char = char } }
  for i = 1, 9 do
    local id = A.DB.NextId()
    db.postings[id] = { id = id, t = v0 + i * 10, itemID = 1, qty = 1, unit = 1, duration = 3, state = "open", char = char }
  end
  local id = A.DB.NextId()
  db.postings[id] = { id = id, t = v0 + 900, itemID = 1, qty = 1, unit = 1, duration = 3, state = "open", char = char } -- after the visit
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = v0 + 300, itemID = 1, qty = 1, kind = "cancelled", char = char }
  A.Data.Changed()
  local m = P.AHMinutes(db, NOW)
  eq(m.actions, 10, "postings and cancels during a visit"); near(m.minutes, 10, "AH minutes in the window")
  eq(m.measured, true, "enough actions: measured"); near(m.ah, 1, "minutes per AH action")
  db.failures[#db.failures] = nil
  A.Data.Changed()
  eq(P.AHMinutes(db, NOW).measured, false, "below the minimum actions: default")

  -- ## Free bag slots: general bags only, stored by the bag scan
  local R = A.InventoryRecorder
  local free = { [0] = { 3, 0 }, [1] = { 2, 8 } }
  eq(R.FreeSlots({ 0, 1, 2 }, function(b) if not free[b] then error("no bag") end return free[b][1], free[b][2] end), 3,
    "profession bags and missing bags left out")
  eq(R.FreeSlots({ 2 }, function() error("no bag") end), nil, "no bag answered: unknown")
  fresh()
  db = A.DB.Get()
  A.Inventory.SetFree(db, char, 7, NOW)
  eq(P.FreeSlots(db, char), 7, "free slots from the snapshot"); eq(db.inv[char].t.free, NOW, "snapshot time")
  eq(P.FreeSlots(db, "Nobody-Realm"), nil, "no snapshot: unknown")
end

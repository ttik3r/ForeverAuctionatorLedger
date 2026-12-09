-- Tests for Source/Ledger/ToolsCard.lua (AHL-105, the Ledger page's "From your tools" card).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local TC, DAY = A.ToolsCard, 86400
  local char = A.Util.Char()

  local function ahItem(id, count) return { itemID = id, count = count, verdict = { best = "ah", net = 100 } } end
  local bagsResult = { total = 41 * 10000, groups = {
    { items = { ahItem(1, 2), ahItem(2, 1) } },
    { items = { { itemID = 3, count = 2, verdict = { best = "de", net = 500, margin = 300 } } } },
    { items = { { itemID = 4, count = 3, verdict = { best = "vendor", net = 200 } }, { itemID = 5, count = 1, verdict = { best = "vendor", net = 100, margin = 50 } } } },
    -- kept items (AHL-211) are not for sale: none of the counts below include them
    { action = "keep", items = { ahItem(6, 4), { itemID = 7, count = 9, verdict = { best = "vendor", net = 900, margin = 800 } },
      { itemID = 8, count = 1, verdict = { best = "de", net = 900, margin = 800 } } } },
  } }
  local function ctxFor(over)
    local c = { char = char, range = "30d", key = tostring(over and over.key or "k"), settings = A.DB.Get().settings,
      sniper = function() return { scanned = true, rows = { { inBudget = true, estProfitUnit = 42000 }, { inBudget = true, estProfitUnit = 100 }, { inBudget = false } } } end,
      crafts = function() return { { itemID = 10, itemName = "Small", profit = 100, cost = 5 }, { itemID = 11, itemName = "Big Potion", profit = 11000, cost = 5 },
        { itemID = 12, itemName = "Loss", profit = -5, cost = 5 } } end,
      loop = {},
      bags = function() return bagsResult end,
      verdict = function() return nil end,
      nameOf = function(k) return "Item" .. k end }
    for k, v in pairs(over or {}) do c[k] = v end
    return c
  end
  local function byKey(lines)
    local t = {}
    for i, l in ipairs(lines) do t[l.key] = l; t[i] = l.key end
    return t
  end

  fresh()
  local db = A.DB.Get()
  local H = A.History
  local realHistory = H.History
  H.History = function(key)
    if key == "7" then return { { day = 1, t = NOW - 20 * DAY, low = 1000 }, { day = 2, t = NOW - DAY, low = 880 } } end
    if key == "8" then return { { day = 1, t = NOW - 20 * DAY, low = 1000 }, { day = 2, t = NOW - DAY, low = 1050 } } end
    if key == "9" then return { { day = 1, t = NOW - 20 * DAY, low = 1000 }, { day = 2, t = NOW - DAY, low = 1500 } } end
    return {}
  end
  A.Watch.Create(db.settings, "Herbs")
  for _, k in ipairs({ "7", "8", "9" }) do A.Watch.Add(db.settings, k) end

  -- A line per module that is on, in the card's order
  local L = TC.Lines(db, NOW, ctxFor({ key = 1 }))
  local m = byKey(L)
  eq(table.concat(m, ","), "todo,sniper,crafts,de,vendor,bags,market", "lines in the card's order")
  eq(m.sniper.text, "2 buys from the last scan", "sniper counts the buys within budget"); eq(m.sniper.value, 42000, "sniper value is the best profit")
  eq(m.crafts.text, "Big Potion", "crafts names the most profitable craft"); eq(m.crafts.value, 11000, "crafts value is the profit each")
  eq(m.de.text, "1 bag item worth more as dust", "disenchant counts bag items"); eq(m.de.value, 600, "disenchant value is the gain over the next way")
  eq(m.vendor.value, 3 * 200 + 50, "vendor value sums the gain")
  eq(m.vendor.target.page, "bags", "vendor opens Bags"); eq(m.vendor.target.arg, "vendor", "vendor shows the vendor column")
  eq(m.de.target.page, "bags", "disenchant opens Bags"); eq(m.de.target.arg, "de", "disenchant shows the disenchant column")
  eq(m.bags.value, 410000, "bags value is the best-way total"); eq(m.bags.target.page, "bags", "bags opens Bags")
  eq(m.market.text, "2 watched items moved over 10%", "market counts watched items that moved over 10%")
  eq(m.market.value, "Item9 +50.0%", "market names the biggest mover"); eq(m.market.target.arg, "9", "market opens that item")
  eq(m.todo.text, "post 2", "To do shows the posts alone, no zero parts")

  -- A module that is off adds no line and computes nothing
  local called = {}
  db.settings.modules = { sniper = false, market = false, bags = false }
  local off = TC.Lines(db, NOW, ctxFor({ key = 2,
    sniper = function() called.sniper = true end, bags = function() called.bags = true end }))
  m = byKey(off)
  eq(m.sniper, nil, "Sniper off: no line"); eq(m.market, nil, "Market off: no line")
  eq(m.bags == nil and m.de == nil and m.vendor == nil, true, "Bags off: no bag lines")
  eq(called.sniper == nil and called.bags == nil, true, "a module that is off is not asked for its data")
  eq(m.crafts ~= nil, true, "the others stay")
  db.settings.modules = nil

  -- Sniper with no scan
  m = byKey(TC.Lines(db, NOW, ctxFor({ key = 3, sniper = function() return { scanned = false, rows = {} } end })))
  eq(m.sniper.text, "No scan yet", "Sniper without a scan says so"); eq(m.sniper.value, nil, "and has no number")
  m = byKey(TC.Lines(db, NOW, ctxFor({ key = 31, sniper = function() return { scanned = false, rows = {}, picks = 7, pickBest = 25000.6 } end })))
  eq(m.sniper.text, "7 deals recommended", "before a scan the Sniper line counts the recommendations")
  eq(m.sniper.value, 25000, "and shows the best one's profit per unit"); eq(m.sniper.target.tool, "snipe", "it opens the Sniper")
  m = byKey(TC.Lines(db, NOW, ctxFor({ key = 4, sniper = function() return { scanned = true, rows = { { inBudget = false } } } end })))
  eq(m.sniper, nil, "a scan with no buys has nothing to say")

  -- To do: parts gated and hidden at zero
  local function mail(n, m_, x) return { n = n, m = m_, x = NOW + x } end
  A.MailExpiry.Store(db, char, { mail(nil, 5000, 1 * DAY), mail(2, nil, 2 * DAY), mail(1, nil, 9 * DAY) }, NOW)
  db.inv = { [char] = { mail = { [100] = 3 }, t = { mail = NOW } } }
  db.failures[#db.failures + 1] = { id = A.DB.NextId(), t = NOW - DAY, itemID = 100, qty = 3, kind = "expired", depositLost = 0, char = char, house = "R-A" }
  A.Data.Changed()
  local ahVerdict = function() return { best = "ah" } end
  local todo = TC.Lines(db, NOW, ctxFor({ key = 5, verdict = ahVerdict }))[1]
  eq(todo.key, "todo", "To do comes first")
  eq(todo.text, "collect 2 mails (first expires in 1d) \194\183 relist 1 \194\183 post 2", "mails inside the alert days, relists, posts")
  eq(todo.value, 5000, "To do value is the mail gold"); eq(todo.target.page, "bags", "To do with relists and posts opens Bags")
  todo = TC.Lines(db, NOW, ctxFor({ key = 60, verdict = function() return { best = "none" } end, bags = function() return nil end }))[1]
  eq(todo and todo.text, "collect 2 mails (first expires in 1d)", "mail alone")
  eq(todo and todo.target, nil, "collecting mail opens no page: no page lists the mail")
  todo = TC.Lines(db, NOW, ctxFor({ key = 6, verdict = function() return { best = "vendor" } end }))[1]
  eq(todo.text, "collect 2 mails (first expires in 1d) \194\183 post 2", "a relist the AH is not best for is left out")
  db.settings.mailExpiryDays = 10
  A.Data.Changed()
  eq(TC.Lines(db, NOW, ctxFor({ key = 7 }))[1].text, "collect 3 mails (first expires in 1d) \194\183 post 2", "the alert days set the mail window")
  db.settings.mailExpiryDays = nil
  db.settings.modules = { mailexpiry = false }
  A.Data.Changed()
  todo = TC.Lines(db, NOW, ctxFor({ key = 8, verdict = ahVerdict }))[1]
  eq(todo and todo.text, "relist 1 \194\183 post 2", "Expiring mail alerts off drops the mail part")
  db.settings.modules = { mailexpiry = false, bags = false }
  A.Data.Changed()
  todo = TC.Lines(db, NOW, ctxFor({ key = 8, verdict = ahVerdict }))[1]
  eq(todo and todo.key ~= "todo", true, "Bags off drops the relist and post parts, so no To do without mail")
  db.inv = nil
  A.Data.Changed()
  eq(TC.Lines(db, NOW, ctxFor({ key = 9 }))[1] ~= nil and TC.Lines(db, NOW, ctxFor({ key = 9 }))[1].key == "todo", false, "no parts with a count: no To do")

  -- Nothing to say: no card
  db.settings.modules = { sniper = false, crafts = false, disenchant = false, vendor = false, bags = false, market = false, mailexpiry = false }
  A.Data.Changed()
  eq(#TC.Lines(db, NOW, ctxFor({ key = 10 })), 0, "every module off: no lines")
  db.settings.modules = nil
  H.History = realHistory
end

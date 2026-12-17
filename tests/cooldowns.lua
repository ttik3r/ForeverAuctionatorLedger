-- Profession cooldowns (AHL-68): the pure record in Ledger/Cooldowns.lua, the login notice, and the
-- recipe read that feeds it. Loaded by tests/run.lua as dofile("tests/cooldowns.lua")(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local CD = A.Cooldowns

  -- Time left reads as the Details row does
  eq(CD.Left(0), "ready", "zero seconds reads as ready")
  eq(CD.Left(45), "45s", "under a minute shows seconds")
  eq(CD.Left(600), "10m", "under an hour shows minutes")
  eq(CD.Left(3600 * 3 + 720), "3h 12m", "hours with minutes")
  eq(CD.Left(86400 * 2 + 3600 * 5), "2d 5h", "days with hours")

  -- Record, List order, ready flag, Forget
  local d = {}
  CD.Record(d, "Ann-Realm", 4001, "Linen Cloth", 3600 * 3 + 720, NOW)
  CD.Record(d, "Bob-Realm", 4002, "Transmute: Earth", 60, NOW)
  CD.Record(d, "Ann-Realm", 4003, "Ready Item", 0, NOW)
  eq(d.cooldowns["Ann-Realm"][4003], nil, "zero remaining is not stored")
  local rows = CD.List(d, NOW)
  eq(#rows, 2, "two cooldowns listed across characters")
  eq(rows[1].char, "Bob-Realm", "soonest cooldown lists first")
  eq(rows[1].ready, false, "a cooldown with time left is not ready")
  local later = CD.List(d, NOW + 61)
  eq(later[1].ready, true, "the soonest cooldown is ready after its time")
  eq(later[2].ready, false, "the other character's cooldown is still running")
  local lines = CD.Lines(d, NOW)
  eq(lines[1], "Transmute: Earth - Bob-Realm - 1m", "row text: name - char - time left")
  eq(lines[2], "Linen Cloth - Ann-Realm - 3h 12m", "second row text")

  CD.Forget(d, "Bob-Realm", 4002)
  eq(#CD.List(d, NOW), 1, "Forget removes one cooldown")
  eq(d.cooldowns["Bob-Realm"], nil, "an emptied character is dropped")
  CD.Record(d, "Ann-Realm", 4001, "Linen Cloth", 0, NOW)
  eq(d.cooldowns["Ann-Realm"][4001].readyAt, NOW, "a recipe that is ready stays recorded (FAL-442), ready from now")
  eq(CD.List(d, NOW)[1].ready, true, "and the list shows it ready")
  eq(CD.ReadyLine(d, NOW), nil, "the login line does not name a recipe a scan found idle")
  eq(#CD.Lines(d, NOW), 0, "nor does /fal cd")
  eq(CD.List(d, NOW)[1].idle, true, "the list keeps it, idle, for pricing")
  CD.Record(d, "Ann-Realm", 4001, "Linen Cloth", 3600, NOW + 10)
  eq(CD.List(d, NOW + 10)[1].idle, false, "a cooldown that runs on it makes it news again")
  eq(CD.ReadyLine(d, NOW + 10), nil, "still running: not ready")
  eq(CD.ReadyLine(d, NOW + 4000), "Profession cooldown ready: Linen Cloth (Ann-Realm).", "it comes back when the cooldown ends")
  eq(CD.Lines(d, NOW + 4000)[1], "Linen Cloth - Ann-Realm - ready", "in /fal cd too")
  CD.Record(d, "Ann-Realm", 4001, "Linen Cloth", 0, NOW + 4100)
  eq(CD.ReadyLine(d, NOW + 4100), nil, "and goes quiet again once a scan finds it ready")

  -- Length: the client's; else a guess only from a scan that sees the cooldown start (it was ready before)
  d = {}
  CD.Record(d, "Ann-Realm", 18560, "Mooncloth", 3600, NOW, 4 * 86400)
  eq(d.cooldowns["Ann-Realm"][18560].len, 4 * 86400, "the client's length is stored")
  eq(d.cooldowns["Ann-Realm"][18560].est, nil, "and is not a guess")
  CD.Record(d, "Ann-Realm", 18560, "Mooncloth", 0, NOW + 4000, 4 * 86400)
  eq(CD.List(d, NOW + 4000)[1].ready, true, "the scan that finds it ready marks it ready")
  eq(CD.List(d, NOW + 4000)[1].len, 4 * 86400, "and keeps its length")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 3600, NOW)
  eq(d.cooldowns["Bob-Realm"][7001].len, nil, "a first sighting with time left gives no length: it is only a lower bound")
  eq(CD.List(d, NOW)[#CD.List(d, NOW)].len, nil, "so no per day")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 3000, NOW + 600)
  eq(d.cooldowns["Bob-Realm"][7001].len, nil, "nor from a second look at the same cooldown")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 0, NOW + 4000)
  eq(d.cooldowns["Bob-Realm"][7001].len, nil, "nor from finding it ready")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 50000, NOW + 4100)
  eq(d.cooldowns["Bob-Realm"][7001].len, 50000, "a scan that sees it start (it was ready before) takes the time left as the length")
  eq(d.cooldowns["Bob-Realm"][7001].est, true, "flagged a guess")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 20000, NOW + 30000)
  eq(d.cooldowns["Bob-Realm"][7001].len, 50000, "a shorter time left does not shrink the guess")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 80000, NOW + 100000)
  eq(d.cooldowns["Bob-Realm"][7001].len, 80000, "a longer one grows it")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 20000, NOW + 100000, 86400)
  eq(d.cooldowns["Bob-Realm"][7001].len, 86400, "the client's length replaces the guess")
  eq(d.cooldowns["Bob-Realm"][7001].est, nil, "and it is no longer flagged")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 200000, NOW + 100000, 86400)
  eq(d.cooldowns["Bob-Realm"][7001].len, nil, "a client length shorter than the time left is dropped")
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 0, NOW + 400000)
  CD.Record(d, "Bob-Realm", 7001, "Transmute: Earth", 200000, NOW + 400000, 86400)
  eq(d.cooldowns["Bob-Realm"][7001].len, 200000, "and the observed time becomes the guess when the cooldown was seen starting")
  eq(d.cooldowns["Bob-Realm"][7001].est, true, "flagged a guess")
  CD.Record(d, "Bob-Realm", 7002, "Not a cooldown", 0, NOW)
  eq(d.cooldowns["Bob-Realm"][7002], nil, "a recipe with no cooldown is never stored")

  -- Entries saved before lengths existed: listed as before, no length, they gain it on the next record
  d = { cooldowns = { ["Ann-Realm"] = { [18560] = { name = "Mooncloth", readyAt = NOW + 1000 }, [9] = { name = "Broken", readyAt = "soon" }, [10] = "x" } } }
  local old = CD.List(d, NOW)
  eq(#old, 1, "an old entry is listed; a broken one is skipped")
  eq(old[1].len, nil, "an old entry has no length")
  eq(CD.Lines(d, NOW)[1], "Mooncloth - Ann-Realm - 16m", "/fal cd reads an old entry")
  CD.Record(d, "Ann-Realm", 18560, "Mooncloth", 0, NOW, 4 * 86400)
  eq(d.cooldowns["Ann-Realm"][18560].len, 4 * 86400, "the next record adds the length to the old entry")
  eq(d.cooldowns["Ann-Realm"][18560].readyAt, NOW, "and a client that says ready moves its time up")
  eq(d.cooldowns["Ann-Realm"][18560].name, "Mooncloth", "the name is kept")
  d = { cooldowns = { ["Ann-Realm"] = { [18560] = { name = "Mooncloth", readyAt = NOW + 1000 } } } }
  CD.Record(d, "Ann-Realm", 18560, "Mooncloth", 900, NOW + 100)
  eq(d.cooldowns["Ann-Realm"][18560].len, nil, "an old entry with time left is not given a guessed length")
  eq(CD.List(d, NOW + 100)[1].len, nil, "so no per day until the client or a seen start gives one")

  -- Profit per day and days to pay back
  eq(CD.PerDay(50000, 4 * 86400), 12500, "profit per day: one craft over 4 days")
  eq(CD.PerDay(1000, 3600), 24000, "an hourly cooldown makes 24 crafts a day")
  eq(CD.PerDay(-4000, 2 * 86400), -2000, "a loss per day")
  eq(CD.PerDay(nil, 86400), nil, "no profit, no per day")
  eq(CD.PerDay(5000, nil), nil, "no length, no per day")
  eq(CD.PaybackDays(20000, 12500), 2, "days to pay back round up")
  eq(CD.PaybackDays(12500, 12500), 1, "exactly one day")
  eq(CD.PaybackDays(100, 12500), 1, "never under a day")
  eq(CD.PaybackDays(20000, -5), nil, "a loss never pays back")
  eq(CD.PaybackDays(nil, 12500), nil, "no recipe price, no payback")

  -- The priced list: Mooncloth (recipe item 14526 teaches spell 18560; Felcloth x2 makes one bolt)
  do
    local RS = A.RecipeSources
    local char = "Ann-Realm"
    local realBase = GetSpellBaseCooldown
    GetSpellBaseCooldown = function(spell) if spell == 18560 then return 4 * 86400 * 1000, 0 end return 0, 0 end
    CD.baseLen = {}
    local prices = { [14256] = 20000, [14342] = 100000 }
    local function price(id) return prices[id], prices[id] and "auctionator" end
    local gross = prices[14342]
    local profit = A.Market.AfterCut(gross, nil, A.Util.Cut()) - 2 * prices[14256]
    local db = { profSkill = { [char] = { Tailoring = { cur = 300, max = 300, t = NOW } } }, knownRecipes = {},
      recipes = { [18560] = { n = "Mooncloth", o = 14342, q = 1, r = { { 14256, 2 } }, p = "Tailoring", kb = { [char] = true } } },
      cooldowns = { [char] = { [18560] = { name = "Mooncloth", readyAt = NOW + 3600, len = 4 * 86400 } } } }
    local function find(rows, key, val) for _, r in ipairs(rows) do if r[key] == val then return r end end end

    local rows = CD.Rows(db, NOW, price, price, nil, nil, false)
    eq(#rows, 1, "without unlearned rows only the known cooldown is listed")
    local r = rows[1]
    eq(r.kind, "known", "a known cooldown row")
    eq(r.profit, profit, "profit per craft: the product after the AH cut, less the materials")
    eq(r.perDay, math.floor(profit / 4 + 0.5), "profit per day: over the 4 day cooldown")
    eq(r.ready, false, "an hour left is not ready")
    eq(r.itemID, 14342, "the row knows its product")
    eq(r.id, 1, "rows carry a stable id")
    db.cooldowns[char][18560].readyAt = NOW - 5
    eq(CD.Rows(db, NOW, price, price, nil, nil, false)[1].ready, true, "a kept ready cooldown is still priced")
    db.cooldowns[char][18560].len = nil
    r = CD.Rows(db, NOW, price, price, nil, nil, false)[1]
    eq(r.profit, profit, "an old entry without a length still has its profit")
    eq(r.perDay, nil, "and no per day")
    db.cooldowns[char][18560].len = 4 * 86400
    prices[14256] = nil
    r = CD.Rows(db, NOW, price, price, nil, nil, false)[1]
    eq(r.profit, nil, "a material with no price: no profit")
    eq(r.reason ~= nil, true, "with the reason")
    prices[14256] = 20000
    db.recipes[18560] = nil
    r = CD.Rows(db, NOW, price, price, nil, nil, false)[1]
    eq(r.profit, nil, "a cooldown whose recipe is not cached has no profit")
    db.recipes[18560] = { n = "Mooncloth", o = 14342, q = 1, r = { { 14256, 2 } }, p = "Tailoring", kb = { [char] = true } }

    -- a recipe no character knows: the recipe item's price pays back from the profit per day
    local db2 = { profSkill = { [char] = { Tailoring = { cur = 300, max = 300, t = NOW } } }, knownRecipes = { [char] = {} } }
    rows = CD.Rows(db2, NOW, price, price, nil, function() return "Pattern: Mooncloth" end, true)
    local u = find(rows, "recipeItemID", 14526)
    eq(u ~= nil, true, "the Mooncloth recipe is listed when nobody knows it")
    eq(u.kind, "unlearned", "an unlearned row")
    eq(u.name, "Pattern: Mooncloth", "named by its recipe item")
    eq(u.len, 4 * 86400, "the length is the client's base cooldown")
    eq(u.profit, profit, "the profit of one craft from the recipe data")
    eq(u.itemID, 14342, "the product is the item one craft makes")
    eq(u.value, prices[14342], "the product's price each, for the item row under the recipe")
    eq(u.perDay, math.floor(profit / 4 + 0.5), "per day over the cooldown")
    eq(u.price, 20000, "the recipe costs the vendor price")
    eq(u.payback, CD.PaybackDays(20000, u.perDay), "days to pay back = recipe price / profit per day")
    eq(u.payback, 2, "20000 over " .. u.perDay .. " a day is 2 days")
    local others = 0
    for _, x in ipairs(rows) do if x.len ~= 4 * 86400 then others = others + 1 end end
    eq(others, 0, "only recipes whose spell has a cooldown are listed")
    local cheap = CD.Rows(db2, NOW, price, price, function(id) return id == 14526 and 15000 or nil end, nil, true)
    eq(find(cheap, "recipeItemID", 14526).price, 15000, "the lower Auctionator price is the recipe price")
    eq(find(cheap, "recipeItemID", 14526).name, "Item 14526", "an unnamed recipe item reads as its id")
    eq(find(CD.Rows(db2, NOW, price, price, nil, nil, false), "recipeItemID", 14526), nil, "unlearned rows are optional")
    -- a vendor that sells the recipe for Merchant's Favor: the Favor in gold is the price when it is the lowest
    RS.RecordSeen(db2, 14526, 777, { name = "Favor Vendor", currency = "Merchant's Favor", amount = 10 }, NOW)
    local favored = find(CD.Rows(db2, NOW, price, price, nil, nil, true, { name = "Merchant's Favor", gold = 1000 }), "recipeItemID", 14526)
    eq(favored.favor, 10, "the Favor the vendor asks")
    eq(favored.favorGold, 10000, "its gold value at the crate rate")
    eq(favored.price, 10000, "the recipe costs the Favor's gold")
    eq(favored.payback, CD.PaybackDays(10000, favored.perDay), "and pays back from it")
    eq(find(CD.Rows(db2, NOW, price, price, nil, nil, true), "recipeItemID", 14526).price, RS.Data().sold[14526][1][4], "without a Favor rate: the gold price players saw in Forever")
    db2.recipeSeen = nil
    prices[14342] = nil
    u = find(CD.Rows(db2, NOW, price, price, nil, nil, true), "recipeItemID", 14526)
    eq(u.profit, nil, "no product price: no profit")
    eq(u.payback, nil, "and no payback")
    prices[14342] = 100000

    -- once a character knows it the recipe leaves the unlearned rows
    RS.MarkKnown(db2, char, 18560)
    local _, known = CD.Rows(db2, NOW, price, price, nil, nil, true)
    eq(find(CD.Rows(db2, NOW, price, price, nil, nil, true), "recipeItemID", 14526), nil, "a character knows it: not listed as unlearned")
    local kr = find(known, "kind", "known")
    eq(kr and kr.chars[1], char, "All lists it as known by that character, with no cooldown recorded yet")
    eq(kr and kr.perDay, math.floor(profit / 4 + 0.5), "priced per day over the client's length")
    eq(kr and kr.readyAt, nil, "and no timer")
    eq(kr and kr.recipeItemID, 14526, "a known recipe has its recipe item too")
    db2.knownRecipes = {}
    db2.cooldowns = { ["Bob-Realm"] = { [18560] = { name = "Mooncloth", readyAt = NOW, len = 4 * 86400 } } }
    rows = CD.Rows(db2, NOW, price, price, nil, nil, true)
    eq(find(rows, "recipeItemID", 14526), nil, "a recorded cooldown also means it is known")
    eq(find(rows, "kind", "known") ~= nil, true, "and shows as a known row")
    local _, recorded = CD.Rows(db2, NOW, price, price, nil, nil, true)
    eq(find(recorded, "kind", "known").recipeItemID, 14526, "a recorded cooldown's recipe: the item that teaches its spell")
    -- a profession none of your characters has: All covers every cooldown recipe of the data (FAL-615)
    db2.cooldowns = nil
    db2.profSkill = { [char] = { Mining = { cur = 300, max = 300, t = NOW } } }
    local other, otherAll = CD.Rows(db2, NOW, price, price, nil, nil, true)
    eq(find(other, "recipeItemID", 14526) ~= nil, true, "a profession you do not have is listed too")
    eq(rawequal(find(otherAll, "recipeItemID", 14526), find(other, "recipeItemID", 14526)), true, "the unlearned row is in All as well")
    -- the length is asked once per spell
    db2.profSkill = { [char] = { Tailoring = { cur = 300, max = 300, t = NOW } } }
    CD.baseLen = {}
    local asked = 0
    local counting = GetSpellBaseCooldown
    GetSpellBaseCooldown = function(...) asked = asked + 1; return counting(...) end
    CD.Rows(db2, NOW, price, price, nil, nil, true)
    local first = asked
    CD.Rows(db2, NOW, price, price, nil, nil, true)
    eq(asked, first, "base cooldowns are memoised across refreshes")
    GetSpellBaseCooldown = realBase
    CD.baseLen = {}
  end

  -- Recipes that share one cooldown count once (FAL-442): the Alchemy transmutes, and running ones that end together
  do
    local char = "Ann-Realm"
    local realBase = GetSpellBaseCooldown
    GetSpellBaseCooldown = function(spell) if spell == 17559 then return 86400 * 1000, 0 end return 0, 0 end
    CD.baseLen = {}
    local prices = { [3575] = 1000, [3577] = 50000, [3860] = 3000, [6037] = 8000, [7082] = 1000, [7078] = 6000 }
    local function price(id) return prices[id], prices[id] and "auctionator" end
    local ready = NOW + 3600
    local db = { profSkill = { [char] = { Alchemy = { cur = 300, max = 300, t = NOW } } }, knownRecipes = {},
      recipes = {
        [11479] = { n = "Transmute: Iron to Gold", o = 3577, q = 1, r = { { 3575, 1 } }, p = "Alchemy", kb = { [char] = true } },
        [11480] = { n = "Transmute: Mithril to Truesilver", o = 6037, q = 1, r = { { 3860, 1 } }, p = "Alchemy", kb = { [char] = true } } },
      cooldowns = { [char] = { [11479] = { name = "Transmute: Iron to Gold", readyAt = ready, len = 86400 },
        [11480] = { name = "Transmute: Mithril to Truesilver", readyAt = ready, len = 86400 } },
        ["Bob-Realm"] = { [11480] = { name = "Transmute: Mithril to Truesilver", readyAt = ready, len = 86400 } } } }
    local function find(rows, key, val) for _, r in ipairs(rows) do if r[key] == val then return r end end end
    eq(#CD.List(db, NOW), 3, "three recipes recorded")
    local groups = CD.Groups(db, NOW)
    eq(#groups, 2, "two characters: the transmutes of one are a single cooldown")
    eq(#find(groups, "char", char).members, 2, "both transmutes are in it")
    eq(find(groups, "char", char).label, "Transmutes", "named for what they are")
    local rows = CD.Rows(db, NOW, price, price, nil, nil, false)
    eq(#rows, 2, "the list has one row per cooldown, not per recipe")
    local r = find(rows, "char", char)
    eq(r.name, "Transmute: Iron to Gold", "the row shows the recipe that earns the most per day")
    eq(r.perDay, CD.PerDay(A.Market.AfterCut(50000, nil, A.Util.Cut()) - 1000, 86400), "per day is the best recipe's")
    eq(r.others, 1, "and says how many others share the cooldown")
    eq(find(rows, "char", "Bob-Realm").others, 0, "a lone recipe shares with nobody")
    -- All: one row per recipe, whoever knows it (FAL-615)
    local _, all = CD.Rows(db, NOW, price, price, nil, nil, false)
    eq(#all, 2, "two recipes known, each once")
    local truesilver = find(all, "name", "Transmute: Mithril to Truesilver")
    eq(truesilver and #truesilver.chars, 2, "known by both characters")
    eq(truesilver.perDay, CD.PerDay(A.Market.AfterCut(8000, nil, A.Util.Cut()) - 3000, 86400), "priced per day on its own")
    eq(find(all, "name", "Transmute: Iron to Gold").chars[1], char, "the other recipe is one character's")
    local seenIDs = {}
    for _, x in ipairs(all) do seenIDs[x.id] = true end
    for _, x in ipairs(rows) do eq(seenIDs[x.id], nil, "All's rows have their own ids") end
    eq(CD.Lines(db, NOW)[1], "Transmutes - Ann-Realm - 1h 0m", "/fal cd shows one line for the shared cooldown")
    eq(#CD.Lines(db, NOW), 2, "one line each for the two characters")
    eq(CD.ReadyLine(db, NOW), nil, "nothing ready yet")
    eq(CD.ReadyLine(db, ready + 1), "Profession cooldown ready: Transmutes (Ann-Realm), Transmutes (Bob-Realm).", "the login line names the shared cooldown once per character")
    db.cooldowns[char][11480].readyAt = ready + 7200
    groups = CD.Groups(db, ready + 1)
    eq(find(groups, "char", char).ready, false, "a shared cooldown is over when its last recipe's is")
    db.cooldowns[char][11480].readyAt = ready

    -- not on the known list: running ones with the same length that end together are one cooldown
    local d2 = { cooldowns = { [char] = {
      [8001] = { name = "A", readyAt = ready, len = 4 * 86400 }, [8002] = { name = "B", readyAt = ready + 1, len = 4 * 86400 },
      [8003] = { name = "C", readyAt = ready, len = 86400 }, [8004] = { name = "D", readyAt = ready + 500, len = 4 * 86400 },
      [8005] = { name = "E", readyAt = NOW - 10, len = 4 * 86400, idle = true }, [8006] = { name = "F", readyAt = NOW - 10, len = 4 * 86400, idle = true } } } }
    eq(#CD.Groups(d2, NOW), 5, "A+B end together; a different length, a later end and ready ones stand alone")
    eq(#find(CD.Groups(d2, NOW), "label", "A").members, 2, "A and B share")

    -- an unlearned recipe that shares the cooldown only adds what it earns over the best one you know
    local best = find(rows, "char", char).perDay
    local function unlearned(db_) return find(CD.Rows(db_, NOW, price, price, nil, nil, true), "recipeItemID", 13482) end
    local u = unlearned(db)
    local own = CD.PerDay(A.Market.AfterCut(6000, nil, A.Util.Cut()) - 1000, 86400)
    eq(u.perDay, own, "its own profit per day")
    eq(u.sibling, "Transmute: Iron to Gold", "it names the recipe it shares the cooldown with")
    eq(u.gain, own - best, "the gain is what it adds over the best one")
    eq(u.payback, nil, "no gain, no payback")
    prices[3577] = 4000 -- the known one earns less than the new one
    rows = CD.Rows(db, NOW, price, price, nil, nil, false)
    best = find(rows, "char", char).perDay
    u = unlearned(db)
    eq(u.gain, own - best, "a better recipe adds the difference")
    eq(u.payback, CD.PaybackDays(u.price, u.gain), "and pays back from the gain, not its whole per day")
    eq(u.payback ~= CD.PaybackDays(u.price, u.perDay), true, "which is longer than from its whole per day")
    db.cooldowns = nil
    u = unlearned(db)
    eq(u.sibling, nil, "no transmute known: nothing shared")
    eq(u.gain, u.perDay, "the whole per day is gain")
    eq(u.payback, CD.PaybackDays(u.price, u.perDay), "and the payback is from it")
    GetSpellBaseCooldown = realBase
    CD.baseLen = {}
  end

  -- Login notice: one line for what is ready, once per load, respects the setting
  CD.shown = false
  local ld = { settings = {}, cooldowns = { ["Ann-Realm"] = { [5001] = { name = "Ready Recipe", readyAt = NOW - 5 } } } }
  eq(CD.Login(ld, NOW), "Profession cooldown ready: Ready Recipe (Ann-Realm).", "login names what is ready")
  eq(CD.Login(ld, NOW), nil, "the notice shows once per load")

  CD.shown = false
  A.Modules.Set("cooldowns", false)
  eq(CD.Login(ld, NOW), nil, "the module off suppresses the notice")

  CD.shown = false
  A.Modules.Set("cooldowns", true)
  ld.cooldowns["Ann-Realm"][5001].readyAt = NOW + 100
  eq(CD.Login(ld, NOW), nil, "nothing ready means no notice")
  CD.shown = false

  -- Recipe read: the client's remaining seconds are returned, not just a boolean, with the cooldown's length
  local saved, savedBase = C_TradeSkillUI, GetSpellBaseCooldown
  GetSpellBaseCooldown = nil
  C_TradeSkillUI = { GetRecipeCooldown = function() return 90, false, nil, 0 end }
  local on, left, len = A.Recipes.Cooldown(4001)
  eq(on, true, "a recipe with seconds left is on cooldown")
  eq(left, 90, "the seconds left are returned")
  eq(len, nil, "the client gave no length")
  C_TradeSkillUI = { GetRecipeCooldown = function() return nil, false, nil, 0 end }
  on, left = A.Recipes.Cooldown(4001)
  eq(left, 0, "no reported cooldown gives zero seconds")
  eq(on, false, "and no cooldown")
  GetSpellBaseCooldown = function() return 2 * 86400 * 1000, 0 end
  on, left, len = A.Recipes.Cooldown(4001)
  eq(on, true, "a base spell cooldown makes it a cooldown recipe even when ready")
  eq(len, 2 * 86400, "its length is the base cooldown in seconds")
  GetSpellBaseCooldown = nil
  C_TradeSkillUI = { GetRecipeCooldown = function() return 0, true, nil, 0 end }
  on, left, len = A.Recipes.Cooldown(4001)
  eq(on, true, "a daily cooldown is one")
  eq(len, 86400, "a day long")
  C_TradeSkillUI = saved
  GetSpellBaseCooldown = savedBase
end

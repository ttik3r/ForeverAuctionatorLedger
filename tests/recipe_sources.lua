-- Tests for Ledger/RecipeSources.lua and its data (AHL-220): the generated file, lookup by recipe item, who knows a
-- recipe and who can learn it, profit and payback, the merchant capture that replaces the Classic data, the tooltip
-- lines and the Can learn rows, the trainer recipes (FAL-444) and the standing a recipe needs (FAL-445). Loaded by
-- tests/run.lua; the Can learn list UI is covered in tests/ui_smoke.lua.
return function(A, eq, fresh, NOW)
  local RS = A.RecipeSources

  -- ## The data is built on first use (FAL-279), never at load and never with the module off
  do
    local builtData = A.RecipeData
    local function kb() collectgarbage(); collectgarbage(); return collectgarbage("count") end
    A.RecipeDataBuild = nil
    local base = kb()
    dofile("ForeverAuctionatorLedger/Source/Data/RecipeSources.lua") -- what loading the addon does
    local loaded = kb() - base
    local t = A.RecipeDataBuild()
    local built = kb() - base - loaded
    t = nil
    -- Module off keeps only the builder: about 460 KB against the table's 880 KB on Lua 5.1 (the game's). LuaJIT
    -- compiles the constructor to larger bytecode, so the bound only holds on Lua 5.1.
    if not jit then
      eq(built > 500, true, "the built table is big enough to measure: " .. math.floor(built) .. " KB")
      eq(loaded < built * 0.75, true, "loading the data file costs well under the built table: " .. math.floor(loaded) .. " KB of " .. math.floor(built))
    end
    A.RecipeData = nil
    eq(type(A.RecipeDataBuild), "function", "the data file only defines a builder")
    local builds, build = 0, A.RecipeDataBuild
    A.RecipeDataBuild = function() builds = builds + 1; return build() end
    fresh()
    A.Modules.Set("recipes", false)
    eq(A.Recipes.OnMerchant(), 0, "Recipe sources off: no vendors recorded")
    eq(builds, 0, "module off: nothing builds the recipe data")
    eq(A.RecipeData, nil, "module off: no recipe table in memory")
    A.Modules.Set("recipes", true)
    eq(builds, 0, "turning the module on does not build it either")
    local robe = RS.Static(2598)
    eq(builds, 1, "the first use builds it")
    eq(RS.Data(), A.RecipeData, "and keeps it")
    RS.Static(728); RS.Vendors(robe, "A"); RS.WhereText(RS.Static(2598)); RS.Data()
    eq(builds, 1, "it is built once")
    eq(A.RecipeDataBuild, nil, "the builder is dropped after the build")
    eq(robe.prof, "Tailoring", "rows read the built table")
    A.RecipeData = builtData
    A.Modules.Set("recipes", true)
  end
  local D = RS.Data()

  -- ## The generated file
  local n = 0
  for _ in pairs(D.recipes) do n = n + 1 end
  eq(n > 1000, true, "the data has the profession recipes")
  local robe = RS.Static(2598) -- Pattern: Red Linen Robe, a Classic drop
  eq(robe.prof, "Tailoring", "spot row: profession")
  eq(robe.kind, "drop", "spot row: a drop")
  eq(robe.spell, 2389, "spot row: the spell it teaches")
  eq(robe.out, 2572, "spot row: the product")
  eq(#robe.reagents > 0 and robe.reagents[1][2] > 0, true, "spot row: materials as { item, count } pairs")
  eq(#robe.mobs, 3, "at most three mobs")
  eq(robe.mobCount > 3, true, "and how many drop it in all")
  local stew = RS.Static(728) -- Recipe: Westfall Stew, sold in Stormwind
  eq(stew.kind, "vendor", "a vendor recipe")
  eq(stew.cost > 0 and #stew.vendors >= 1, true, "with its price and vendors")
  local vendor = D.npcs[stew.vendors[1]]
  eq(type(vendor[1]) == "string" and D.zones[vendor[2]] ~= nil and vendor[3] == "A", true, "a vendor has a name, a zone and a faction")
  local forever = RS.Static(249476)
  eq(forever and forever.kind, "forever", "a recipe new in Forever")
  eq(RS.Static(2589), nil, "Linen Cloth is not a recipe")
  local bad
  for id in pairs(D.recipes) do
    local r = RS.Static(id)
    if not (r.prof and type(r.skill) == "number" and RS.KIND[D.recipes[id][3]] and type(r.spell) == "number") then bad = bad or id end
    for _, v in ipairs(r.vendors or {}) do if not D.npcs[v] then bad = bad or id end end
  end
  eq(bad, nil, "every row has a profession, skill, kind and spell, and its vendors are in the NPC table")
  -- The 11 Dec hotfix cut flask herbs (FAL-643): the data is built from client build 1.60.1.71542 or later
  local titans = RS.Static(13519) -- Recipe: Flask of the Titans
  local need = {}
  for _, p in ipairs(titans.reagents) do need[p[1]] = p[2] end
  eq(titans.out, 13510, "Flask of the Titans: the product")
  eq(need[8846], 20, "Flask of the Titans takes 20 Gromsblood")
  eq(need[13423], 6, "and 6 Stonescale Oil")

  -- ## Lookup and the Classic label
  fresh()
  local db = AHLEDGER_DB
  eq(type(db.knownRecipes) == "table" and type(db.recipeSeen) == "table", true, "new saves have the recipe tables")
  eq(RS.Get(db, 2598) == robe, true, "lookup by recipe item")
  eq(RS.Get(db, 12345678), nil, "an unknown item is not a recipe")
  -- a Classic vendor recipe no player saw sold in Forever: the Classic vendors, marked Classic data
  local classicV
  for id, raw in pairs(D.recipes) do
    if raw[3] == "v" and raw[8] and not raw[13] and not D.sold[id] and (not classicV or id < classicV) then classicV = id end
  end
  local cv = RS.Static(classicV)
  local where, classic = RS.WhereText(RS.Get(db, classicV))
  local myFac = ({ Alliance = "A", Horde = "H" })[A.Util.House():match("%-(%a+)$")]
  local firstVendor = D.npcs[RS.Vendors(cv, myFac)[1]]
  local soldBy = "Sold by " .. firstVendor[1]
  eq(where:sub(1, #soldBy) == soldBy and where:find("for " .. A.Util.CoinsShort(cv.cost), 1, true) ~= nil, true, "a vendor source names the vendor and price: " .. where)
  eq(classic, true, "a static Classic source is marked as Classic data")
  -- a recipe players saw sold in Forever (EG Link): read as if seen at that vendor, not Classic data
  local shippedStew = RS.Get(db, 728)
  local stewSold = D.sold[728][1]
  eq(shippedStew.kind == "vendor" and shippedStew.confirmed and shippedStew.seen[1].shipped and shippedStew.cost == stewSold[4], true,
    "a vendor seen in Forever: confirmed, at its price")
  where, classic = RS.WhereText(shippedStew)
  eq(where, "Sold by " .. stewSold[2] .. " (" .. D.zones[stewSold[3]] .. ") for " .. A.Util.CoinsShort(stewSold[4]), "it names that vendor, its zone and price")
  eq(classic, false, "not Classic data")
  eq(db.recipeSeen[728], nil, "and nothing is saved")
  local totem = RS.Get(db, 249486) -- a Forever recipe sold for Carved Centaur Totems, an item
  eq(totem.kind == "vendor" and totem.cost == nil, true, "a Forever recipe sold for an item has no gold price")
  eq((RS.WhereText(totem)):find("for " .. D.sold[249486][1][6] .. " Carved Centaur Totem", 1, true) ~= nil, true, "it names the item and how many")
  -- the client's name for the item replaces the English one once it has the item; the English one is never kept
  local totemID, gii = -D.sold[249486][1][5], _G.GetItemInfo
  _G.GetItemInfo = function(id) if id == totemID then return "Tótem de centauro tallado" end if gii then return gii(id) end end
  eq((RS.WhereText(RS.Get(db, 249486))):find(D.sold[249486][1][6] .. " Tótem de centauro tallado", 1, true) ~= nil, true,
    "a localised client names the item once it has it, though the English name was read before")
  _G.GetItemInfo = gii
  -- a gold price the player saw is the recipe's, over a higher one a Forever vendor asked
  local ownDb = { recipeSeen = {} }
  RS.RecordSeen(ownDb, 728, 99001, { name = "Discount Vendor", zone = "Goldshire", price = stewSold[4] - 30 }, 100)
  local ownStew = RS.Get(ownDb, 728)
  eq(ownStew.cost == stewSold[4] - 30 and ownStew.seen[1].npc == 99001 and ownStew.seen[2].shipped, true,
    "the player's own price wins; the Forever vendor still follows it")
  RS.RecordSeen(ownDb, 728, 99001, { name = "Discount Vendor", zone = "Goldshire", currency = "Merchant's Favor", amount = 5 }, 200)
  eq(RS.Get(ownDb, 728).cost, stewSold[4], "with no gold price of the player's own, the Forever vendor's price stands")
  -- drops seen in Forever: a Classic drop whose mob was seen keeps its chances; mobs only Forever saw have no chance
  local foreverDrop, classicDrop
  for id in pairs(D.recipes) do
    local r = RS.Static(id)
    if r.forever and r.mobs[1] and D.npcs[r.mobs[1][1]] then
      if r.mobs[1][2] == 0 then foreverDrop = foreverDrop or r else classicDrop = classicDrop or r end
    end
  end
  where, classic = RS.WhereText(foreverDrop)
  eq(where:find("^Drops from ") ~= nil and where:find("%", 1, true) == nil and classic == false, true, "a drop seen in Forever, no chance known: no %, not Classic data: " .. where)
  where, classic = RS.WhereText(classicDrop)
  eq(where:find("%", 1, true) ~= nil and classic == false, true, "a Classic drop seen in Forever: its Classic chance, not Classic data: " .. where)
  -- Polestar's recordings: a recipe new in Forever its players saw drop, with the chance they measured
  local sentry = RS.Static(255727) -- First Aid, dropped by Syndicate Sentry
  where, classic = RS.WhereText(sentry)
  eq(sentry.kind == "drop" and sentry.forever and sentry.mobs[1][2] > 0 and where:find("Syndicate Sentry", 1, true) ~= nil
    and where:find("%", 1, true) ~= nil and classic == false, true, "a Forever drop Polestar measured: the mob and its chance: " .. where)
  -- and a Classic vendor recipe only its players saw sold in Forever: confirmed at its Classic price
  local rizz = RS.Get(db, 13308) -- Engineering, sold by Rizz Loosebolt
  where, classic = RS.WhereText(rizz)
  eq(rizz.seen[1].shipped and rizz.cost == RS.Static(13308).cost and where:find("^Sold by Rizz Loosebolt") ~= nil and classic == false, true,
    "a Classic vendor Polestar saw: that vendor at the Classic price, not Classic data: " .. where)
  where, classic = RS.WhereText(RS.Get(db, 2598))
  eq(where:find("^Drops from ") ~= nil and where:find("more", 1, true) ~= nil, true, "a drop names the top mob: " .. where)
  where, classic = RS.WhereText(forever)
  eq(classic, false, "a Forever recipe is not Classic data")
  -- a player sees their own faction's vendor first, then neutral ones, then the other faction's
  local ids = {}
  for id, n in pairs(D.npcs) do
    local f = n[3] == "AH" and "" or n[3]
    if not ids[f] or id < ids[f] then ids[f] = id end
  end
  local mixed = { kind = "vendor", vendors = { ids.A, ids.H, ids[""] } }
  eq(table.concat(RS.Vendors(mixed, "H"), ","), table.concat({ ids.H, ids[""], ids.A }, ","), "Horde: Horde vendor first, Alliance last")
  eq(table.concat(RS.Vendors(mixed, "A"), ","), table.concat({ ids.A, ids[""], ids.H }, ","), "Alliance: Alliance vendor first")
  eq(table.concat(RS.Vendors(mixed, nil), ","), table.concat(mixed.vendors, ","), "faction unknown: the data's order")
  local realFaction = UnitFactionGroup
  UnitFactionGroup = function() return "Horde" end
  eq(RS.WhereText(mixed):find("Sold by " .. D.npcs[ids.H][1], 1, true), 1, "the where line names the player's faction's vendor")
  UnitFactionGroup = realFaction

  -- ## Who knows it, who can learn it
  db.profSkill = { ["A-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } },
    ["B-Realm"] = { Tailoring = { cur = 10, max = 75, t = NOW } },
    ["C-Realm"] = { Tailoring = { cur = 60, max = 75, t = NOW } },
    ["D-Realm"] = { Alchemy = { cur = 200, max = 225, t = NOW } },
    ["E-Realm"] = { Tailoring = { cur = 40, max = 75, t = NOW } } }
  RS.MarkKnown(db, "C-Realm", robe.spell)
  db.recipes[robe.spell] = { o = robe.out, q = 1, r = robe.reagents, p = "Tailoring", kb = { ["E-Realm"] = true } }
  local known, can = RS.Who(db, robe)
  eq(table.concat(known, ","), "C-Realm,E-Realm", "knows it: our scan and the recipe cache's knowers")
  eq(table.concat(can, ","), "A-Realm", "can learn: the skill it needs and not known (B is short of skill, D has no Tailoring)")
  eq(RS.Names(known, RS.Chars(db)), "C, E", "one realm: names without it")
  -- FAL-639: a Known by cell has room for first names only; the third and later are a count
  local four = { "Thalindra Moonwhisper-Normal", "Valdrin Stormcaller-PvP", "Bram-Normal", "Cassiel-Normal" }
  eq(RS.FirstNames(four, four, 2), "Thalindra, Valdrin +2", "first names, surname and realm dropped, the rest counted")
  eq(RS.FirstNames({ "Thalindra Moonwhisper-Normal" }), "Thalindra", "one character: its first name")
  -- a first name two of the account's characters share is no name: theirs fall back to the short name that tells them apart
  local kors = { "Kor-Normal", "Kor-PvP" }
  eq(RS.FirstNames(kors, kors), "Kor-Normal, Kor-PvP", "the same name on two rulesets keeps the ruleset")
  local acct = { "Thalindra Moonwhisper-Normal", "Thalindra Stormcaller-Normal", "Bram-Normal" }
  eq(RS.FirstNames(acct, acct, 2), "Thalindra Moonwhisper, Thalindra Stormcaller +1", "a shared first name keeps the surname")
  eq(RS.FirstNames({ "Thalindra Moonwhisper-Normal", "Bram-Normal" }, acct), "Thalindra Moonwhisper, Bram",
    "the name is shared with a character outside the cell: still the surname; Bram's own is unique")

  -- ## Profit and payback
  eq(RS.Payback(1000, 300), 4, "payback rounds up")
  eq(RS.Payback(900, 300), 3, "payback on the dot")
  eq(RS.Payback(1000, 0), nil, "no payback without profit")
  eq(RS.Payback(1000, -50), nil, "no payback on a loss")
  eq(RS.Payback(nil, 300), nil, "no payback without a recipe price")
  eq(RS.Price({ cost = 500 }, 800), 500, "the recipe price is the cheaper of vendor and AH")
  eq(RS.Price({ cost = 500 }, 200), 200, "AH cheaper")
  eq(RS.Price({}, nil), nil, "no price")
  local prices = {}
  for _, e in ipairs(robe.reagents) do prices[e[1]] = 10 end
  local cost = 0
  for _, e in ipairs(robe.reagents) do cost = cost + 10 * e[2] end
  prices[robe.out] = cost + 1000
  local function buy(id) return prices[id], "auctionator" end
  local cut = A.Util.Cut()
  local q = RS.Quote(db, robe, buy, buy, function(id) return id == 2598 and 2500 or nil end)
  local profit = math.floor((cost + 1000) * (1 - cut)) - cost
  eq(q.profit ~= nil and math.abs(q.profit - profit) <= 1, true, "profit per craft after the cut")
  eq(q.payback, math.ceil(2500 / q.profit), "payback from the AH price of the recipe")
  -- a recipe a vendor sells for Merchant's Favor costs that Favor at the cheapest crate fill's gold per Favor
  local favRobe = {}
  for k, v in pairs(robe) do favRobe[k] = v end
  favRobe.seen = { { currency = "Merchant's Favor", amount = 12 }, { currency = "Merchant's Favor", amount = 15 },
    { currency = "Honor", amount = 900 } }
  eq(RS.FavorCost(favRobe, "Merchant's Favor"), 15, "the highest Favor a vendor asked")
  eq(RS.FavorCost(robe, "Merchant's Favor"), nil, "no vendor seen: no Favor")
  local fq = RS.Quote(db, favRobe, buy, buy, nil, { name = "Merchant's Favor", gold = 100 })
  eq(fq.favor, 15, "the quote keeps the Favor")
  eq(fq.favorGold, 1500, "and its gold at the crate rate")
  eq(fq.price, 1500, "the Favor in gold is the recipe's price")
  eq(fq.payback, math.ceil(1500 / fq.profit), "and pays back like gold")
  fq = RS.Quote(db, favRobe, buy, buy, function() return 900 end, { name = "Merchant's Favor", gold = 100 })
  eq(fq.price, 900, "the AH wins when cheaper than the Favor")
  eq(RS.Quote(db, favRobe, buy, buy, nil, nil).price, nil, "no crate rate: the Favor has no gold price")
  eq(RS.Price({ cost = 500 }, nil, 300), 300, "Favor gold cheaper than the vendor's gold")
  -- RS.FavorRate: the cheapest crate fill's gold per Favor, the currency's name, kept RS.FAVOR_TTL seconds per db
  do
    local favorKept, currencyKept = A.Favor, _G.C_CurrencyInfo
    local crates = { { perFavor = 250 } }
    A.Favor = { CURRENCY = 3402, Crates = function() return crates end }
    _G.C_CurrencyInfo = { GetCurrencyInfo = function(id) return id == 3402 and { name = "Favor marchand" } or nil end }
    local fdb = {}
    local rate = RS.FavorRate(fdb, 1000)
    eq(rate and rate.gold, 250, "a priced crate gives its gold per Favor")
    eq(rate and rate.name, "Favor marchand", "the currency's name as the client gives it")
    crates = { { perFavor = 400 } }
    eq(RS.FavorRate(fdb, 1000 + RS.FAVOR_TTL - 1), rate, "kept within the cache time")
    eq(RS.FavorRate(fdb, 1000 + RS.FAVOR_TTL).gold, 400, "computed again after it")
    eq(RS.FavorRate({}, 1000 + RS.FAVOR_TTL).gold, 400, "another db computes its own")
    _G.C_CurrencyInfo = { GetCurrencyInfo = function() return nil end }
    eq(RS.FavorRate({}, 5000).name, "Merchant's Favor", "the English name when the client has none")
    _G.C_CurrencyInfo = nil
    eq(RS.FavorRate({}, 5000).name, "Merchant's Favor", "and without C_CurrencyInfo")
    crates = { { perFavor = nil } }
    eq(RS.FavorRate({}, 5000), nil, "no crate priced: no rate")
    crates = {}
    eq(RS.FavorRate({}, 5000), nil, "no crate at all: no rate")
    A.Favor, _G.C_CurrencyInfo = favorKept, currencyKept
  end
  prices[robe.reagents[1][1]] = nil
  q = RS.Quote(db, robe, buy, buy, function() return 2500 end)
  eq(q.profit, nil, "a material without a price: no profit")
  eq(q.payback, nil, "and no payback")
  local T = A.Tooltip
  eq(T.RecipeProfitText({ profit = nil }), nil, "no profit line without a profit")
  local line = T.RecipeProfitText({ profit = 300, payback = 4 })
  eq(line[2].text:find("Pays for itself after", 1, true) ~= nil and line[2].right == "4 crafts", true, "payback line")
  eq(#T.RecipeProfitText({ profit = -300 }), 1, "a loss shows no payback")

  -- ## Merchant capture replaces the static source
  prices[robe.reagents[1][1]] = 10
  local merchant = { { id = 728, price = 180 }, { id = 2589, price = 10 }, { id = 999001, price = 0, cur = "Merchant's Favor", amt = 15 } }
  local saved = { UnitGUID = UnitGUID, GetMerchantNumItems = GetMerchantNumItems, GetMerchantItemID = GetMerchantItemID,
    GetMerchantItemInfo = GetMerchantItemInfo, GetMerchantItemCostInfo = GetMerchantItemCostInfo, GetMerchantItemCostItem = GetMerchantItemCostItem,
    GetItemInfoInstant = GetItemInfoInstant, GetRealZoneText = GetRealZoneText, UnitName = UnitName, C_MerchantFrame = C_MerchantFrame }
  UnitGUID = function(u) return u == "npc" and "Creature-0-1-0-1-77001-0000ABCDEF" or nil end
  GetMerchantNumItems = function() return #merchant end
  GetMerchantItemID = function(i) return merchant[i].id end
  C_MerchantFrame = { GetItemInfo = function(i) return { price = merchant[i].price, hasExtendedCost = merchant[i].cur ~= nil } end }
  GetMerchantItemCostInfo = function(i) return merchant[i].cur and 1 or 0 end
  GetMerchantItemCostItem = function(i) return nil, merchant[i].amt, nil, merchant[i].cur end
  GetItemInfoInstant = function(id) return id, "Recipe", "Tailoring", "", 0, id == 999001 and 9 or 7 end
  GetRealZoneText = function() return "Camp Town" end
  local realUnitName = UnitName
  UnitName = function(u) if u == "npc" then return "Quartermaster Ada" end return realUnitName(u) end
  eq(A.Recipes.OnMerchant(), 2, "two recipe items recorded, the cloth left out")
  local seen = RS.Get(db, 728)
  eq(seen.kind, "vendor", "seen at a vendor")
  eq(seen.confirmed, true, "seen in game")
  eq(seen.cost, 180, "the price seen replaces the Classic price")
  where, classic = RS.WhereText(seen)
  eq(where, "Sold by Quartermaster Ada (Camp Town) for " .. A.Util.CoinsShort(180) .. ", +1 more", "the vendor seen comes first, then the one players saw in Forever")
  eq(classic, false, "no longer Classic data")
  local other = RS.Get(db, 999001)
  eq(other and other.cost, nil, "a recipe sold for another currency has no gold price")
  eq((RS.WhereText(other)), "Sold by Quartermaster Ada (Camp Town) for 15 Merchant's Favor", "it names the currency")
  A.Modules.Set("recipes", false)
  eq(A.Recipes.OnMerchant(), 0, "Recipe sources off: vendors are not recorded")
  A.Modules.Set("recipes", true)
  for i = 1, RS.MAX_SEEN + 2 do RS.RecordSeen(db, 728, 80000 + i, { name = "V" .. i, price = 100 + i }, NOW + i) end
  local count = 0
  for _ in pairs(db.recipeSeen[728]) do count = count + 1 end
  eq(count, RS.MAX_SEEN, "at most MAX_SEEN vendors per recipe")
  eq(RS.Seen(db, 728)[1].name, "V" .. (RS.MAX_SEEN + 2), "newest first")
  RS.RecordSeen(db, 6344, 90001, { name = "Full price", price = 200 }, NOW)
  RS.RecordSeen(db, 6344, 90002, { name = "Revered", price = 160 }, NOW + 1)
  eq(RS.Get(db, 6344).cost, 200, "the recipe costs the highest price seen, not a reputation discount")
  db.recipeSeen[6344] = nil
  for k, v in pairs(saved) do _G[k] = v end
  UnitName = realUnitName

  -- ## Tooltip and Can learn rows
  local tip = RS.ForTooltip(db, 2598, function() return 2500 end)
  local who = T.RecipeWhoText(tip)
  eq(who[1].right .. "|" .. who[2].right, "C, E|A", "the who rows")
  eq(T.RecipeWhereText(tip).right:find("(Classic data)", 1, true) ~= nil, true, "the where line marks Classic data")
  eq(RS.ForTooltip(db, 2589), nil, "no recipe lines on other items")
  db.profSkill = {}
  db.knownRecipes = {}
  eq(T.RecipeWhoText(RS.ForTooltip(db, 2598)).right, "Needs Tailoring " .. robe.skill, "no character: what it needs")
  db.profSkill = { ["A-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } } }
  -- 2601 (a Tailoring 80 drop) is on the AH; 2406 is Leatherworking, which A does not have
  local onAH = function(id) return id == 2601 and 2500 or nil end
  local rows = RS.LearnRows(db, buy, buy, onAH, function() return nil end)
  local found, wrong
  local by = {}
  for _, r in ipairs(rows) do
    by[r.itemID] = r
    if r.itemID == 2598 then found = r end
    if r.status == "can" and (r.prof ~= "Tailoring" or r.skill > 50) then wrong = r.itemID end
  end
  eq(found ~= nil and found.status == "can" and found.who == "A" and found.profit ~= nil, true, "Can learn now lists the robe for A with a profit")
  eq(wrong, nil, "Can learn now: only Tailoring recipes at A's skill or under")
  eq(found and found.id, 2598, "a Can learn row has a stable id")
  eq(found and found.source, "Drop", "the list names the source in a word; the tooltip has the whole line")
  local above = by[2601]
  eq(above and above.status, "skill", "a Tailoring recipe above A's skill is listed, as a skill A still needs")
  eq(above and above.who, "A 50/" .. RS.Static(2601).skill, "it names the best skill against the one it needs")
  eq(above and above.best and above.best.skill, 50, "and keeps that best skill for the tooltip")
  eq(above and above.source, "AH, Drop", "a recipe item with an AH price can be bought there too")
  eq(above and above.ah, 2500, "the row keeps the AH price")
  local lw = by[2406]
  eq(lw and lw.status, "new", "a recipe of a profession no character has is listed")
  eq(lw and lw.who, "New profession", "as a new profession")
  eq(lw and lw.ah, nil, "no AH price: no AH source")
  -- Forever names are "Name Surname-Realm": the Who cell has room for the first name only
  db.profSkill["Zed Longsurname-Elsewhere"] = { Leatherworking = { cur = 20, max = 75, t = NOW } }
  local lw2
  for _, r in ipairs(RS.LearnRows(db, buy, buy, onAH, function() return nil end)) do
    if r.itemID == 2406 then lw2 = r end
  end
  eq(lw2 and lw2.who, "Zed 20/" .. RS.Static(2406).skill, "the Who cell shows the first name only")
  eq(lw2 and lw2.best and lw2.best.char, "Zed Longsurname-Elsewhere", "the tooltip keeps the whole name")
  db.profSkill["Zed Longsurname-Elsewhere"] = nil
  local profs = {}
  for _, r in ipairs(rows) do profs[r.prof] = true end
  for _, p in ipairs(D.profs) do eq(profs[p], true, "every profession of the data is listed: " .. p) end
  -- the list asks for a character's skill once per character and profession, not per recipe
  local realSkill, calls = A.Crafting.Skill, 0
  A.Crafting.Skill = function(...) calls = calls + 1; return realSkill(...) end
  db.profSkill = { ["F-Realm"] = { Tailoring = { cur = 300, max = 300, t = NOW } },
    ["G-Realm"] = { Tailoring = { cur = 300, max = 300, t = NOW } }, ["H-Realm"] = { Tailoring = { cur = 300, max = 300, t = NOW } } }
  db.knownRecipes = { ["F-Realm"] = {}, ["G-Realm"] = {}, ["H-Realm"] = {} }
  rows = RS.LearnRows(db, buy, buy, nil, nil)
  A.Crafting.Skill = realSkill
  eq(#rows > 0, true, "our skill readings fill the Can learn list")
  eq(calls <= 3 * (#D.profs + 1), true, "skill asked once per character and profession, not per recipe: " .. calls)
  db.knownRecipes = {}
  db.profSkill = { ["A-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } } }
  RS.MarkKnown(db, "A-Realm", robe.spell)
  rows = RS.LearnRows(db, buy, buy, nil, nil)
  found = nil
  for _, r in ipairs(rows) do if r.itemID == 2598 then found = r end end
  eq(found, nil, "a learned recipe leaves the list")

  -- ## The product a Can learn row's recipe makes (FAL-557): the Crafts list shows it under the recipe
  do
    db.knownRecipes = {} -- the robe was marked known just above
    local PRODUCT, MULTI, ENCH = { recipe = 2598, out = 2572 }, { recipe = 6068, out = 3824, q = 2 }, 11038
    eq(RS.Static(ENCH).out, nil, "the enchant spot row makes no item")
    local val = { [PRODUCT.out] = 8000, [MULTI.out] = 600 }
    local function priced(id) return val[id], "auctionator" end
    local byRecipe = {}
    for _, r in ipairs(RS.LearnRows(db, priced, priced, nil, nil)) do byRecipe[r.itemID] = r end
    eq(byRecipe[PRODUCT.recipe] and byRecipe[PRODUCT.recipe].product, PRODUCT.out, "a recipe item row names the item it crafts")
    eq(byRecipe[PRODUCT.recipe] and byRecipe[PRODUCT.recipe].productQty, 1, "one unit per craft")
    eq(byRecipe[PRODUCT.recipe] and byRecipe[PRODUCT.recipe].productValue, 8000, "and its market value per unit")
    eq(byRecipe[MULTI.recipe] and byRecipe[MULTI.recipe].product, MULTI.out, "a recipe that crafts several names its item once")
    eq(byRecipe[MULTI.recipe] and byRecipe[MULTI.recipe].productQty, MULTI.q, "with the units one craft makes")
    eq(byRecipe[MULTI.recipe] and byRecipe[MULTI.recipe].productValue, 600, "the value is per unit, not per craft")
    eq(byRecipe[ENCH] ~= nil, true, "an enchant formula is listed")
    eq(byRecipe[ENCH] and byRecipe[ENCH].product, nil, "an enchant makes no item, so it names no product")
    eq(byRecipe[ENCH] and byRecipe[ENCH].productQty, nil, "and no units")
    val[MULTI.out] = nil
    byRecipe = {}
    for _, r in ipairs(RS.LearnRows(db, priced, priced, nil, nil)) do byRecipe[r.itemID] = r end
    eq(byRecipe[MULTI.recipe].product, MULTI.out, "a product without a price is still named")
    eq(byRecipe[MULTI.recipe].productValue, nil, "with no value")
    -- a trainer row's item is its product already: it names none under it
    for _, r in ipairs(RS.LearnRows(db, priced, priced, nil, nil)) do
      if r.trainer then eq(r.product, nil, "a trainer row has no product under it"); break end
    end
  end

  -- ## What getting a recipe item costs, and the recipes no character knows (FAL-447, the Crafts list's Unlearned rows)
  local o = RS.Offer({ itemID = 5, cost = 500 }, function(id) return id == 5 and 300 or nil end, nil)
  eq(o.price == 300 and o.ah == 300, true, "an AH price under the vendor's: the offer's price and its AH price")
  o = RS.Offer({ itemID = 5, cost = 500 }, function() return nil end, nil)
  eq(o.price == 500 and o.ah == nil, true, "no AH price: the vendor's")
  o = RS.Offer({ itemID = 5 }, nil, nil)
  eq(o.price, nil, "no source of a price: none")
  o = RS.Offer(favRobe, nil, { name = "Merchant's Favor", gold = 100 })
  eq(o.favor == 15 and o.favorGold == 1500 and o.price == 1500, true, "a recipe for Merchant's Favor: its Favor and the gold it is worth")
  db.recipes, db.knownRecipes = {}, {}
  local un, seen, robeEntry = RS.Unlearned(db), {}, nil
  for _, x in ipairs(un) do
    eq(seen[x.id], nil, "one entry for each recipe a spell teaches: " .. x.id)
    seen[x.id] = true
    if x.itemID == 2598 then robeEntry = x end
  end
  eq(#un > 100, true, "with nothing cached or known, the data's recipes are all unlearned: " .. #un)
  eq(robeEntry ~= nil and robeEntry.id == robe.spell and robeEntry.recipe.o == robe.out and robeEntry.row.itemID == 2598, true,
    "an entry is the recipe's data with the craft it makes")
  eq(robeEntry and robeEntry.can and robeEntry.can[1], "A-Realm", "and who could learn it now")
  eq(RS.Unlearned(db) == un, true, "the list is kept while the data version holds")
  db.recipes[robe.spell] = { o = robe.out, q = 1, r = robe.reagents, p = "Tailoring" }
  A.Data.Invalidate()
  eq(#RS.Unlearned(db) == #un - 1, true, "a recipe in the recipe cache (a profession window listed it) is not unlearned")
  db.recipes = {}
  RS.MarkKnown(db, "A-Realm", robe.spell)
  A.Data.Invalidate()
  eq(#RS.Unlearned(db) == #un - 1, true, "a recipe a character is marked as knowing is not unlearned")
  fresh()

  -- ## Trainer recipes (FAL-444)
  local nTrainer = 0
  for _ in pairs(D.trainer) do nTrainer = nTrainer + 1 end
  eq(nTrainer > 300, true, "the data has the profession trainers' recipes: " .. nTrainer)
  local pants = RS.StaticTrainer(2153) -- Handstitched Leather Pants: no recipe item teaches it
  eq(pants and pants.prof, "Leatherworking", "trainer row: profession")
  eq(pants and pants.out, 2303, "trainer row: product")
  eq(pants and pants.outQty, 1, "trainer row: units per craft")
  eq(pants and #pants.reagents, 2, "trainer row: materials as { item, count } pairs")
  eq(pants and pants.yellow, 45, "trainer row: yellow is SkillLineAbility's TrivialSkillLineRankLow")
  eq(pants and pants.grey, 75, "trainer row: grey is TrivialSkillLineRankHigh")
  eq(pants and pants.skill, 15, "trainer row: the skill a Forever trainer asked")
  eq(pants and pants.skillEst, false, "is no estimate")
  eq(pants and pants.cost == 50 and pants.trainerFee == 50, true, "the fee a Forever trainer asked is its price")
  eq(pants and pants.kind, "trainer", "kind trainer")
  eq(RS.StaticTrainer(2153) == pants, true, "decoded once")
  eq(RS.StaticTrainer(1), nil, "not a trainer spell")
  eq(D.trainer[429348], nil, "a craft whose product the Forever client does not have is left out")
  eq(D.trainer[1244645] ~= nil, true, "a Forever craft with a high spell id is kept")
  eq(D.trainer[24801], nil, "a craft that turns yellow above the skill cap of 300 is a quest craft, not a trainer's")
  local overCap
  for spell, raw in pairs(D.trainer) do if raw[2] > 300 then overCap = spell end end
  eq(overCap, nil, "no trainer recipe starts above the skill cap")
  eq(RS.Static(2153), nil, "a trainer spell is not a recipe item")
  local taughtByItem = {}
  for _, raw in pairs(D.recipes) do taughtByItem[raw[4]] = true end
  local badTrainer, nEnchants = nil, 0
  for spell, raw in pairs(D.trainer) do
    -- an enchant (FAL-572) makes no item: no product and no units, Enchanting only
    local enchant = raw[4] == nil and raw[5] == nil and D.profs[raw[1]] == "Enchanting"
    if enchant then nEnchants = nEnchants + 1 end
    if taughtByItem[spell] or not (D.profs[raw[1]] and raw[2] > 0 and raw[3] > raw[2] and (enchant or raw[4] > 0 and raw[5] >= 1) and #raw[6] >= 2) then
      badTrainer = badTrainer or spell
    end
  end
  eq(badTrainer, nil, "every trainer row has a profession, yellow under grey, a product (an enchant none) and materials, and no recipe item teaches it")
  eq(nEnchants > 40, true, "the trainer's enchants are in the data: " .. nEnchants)
  local chest = RS.StaticTrainer(7420) -- Enchant Chest - Minor Health
  eq(chest and chest.prof == "Enchanting" and chest.out == nil and chest.reagents[1][1] == 10940 and chest.th.yellow == 70, true,
    "a trainer enchant: Enchanting, no product, its dust, its colours")
  local ench = RS.TrainerRecipes("Enchanting")[7420]
  eq(ench and ench.o == nil and ench.r[1][1] == 10940, true, "the planner reads it with no product")
  eq(RS.SourceLabel(pants), "Trainer", "the Source word")
  eq((RS.WhereText(pants)), "Taught by a profession trainer", "the where line")
  eq(select(2, RS.WhereText(pants)), false, "it is not Classic data")

  -- the shape the level up planner reads: LevelUp.Plan's opts.recipes
  local lwRecipes = RS.TrainerRecipes("Leatherworking")
  local rec = lwRecipes[2153]
  eq(rec and rec.o == 2303 and rec.q == 1 and rec.p == "Leatherworking" and rec.tr == true, true, "planner recipe: product, units, profession")
  eq(rec and rec.r[1][1] == 2318 and rec.r[1][2] == 4, true, "planner recipe: materials as { itemID, count }")
  local clean = A.LevelUp.CleanThresholds(rec.th)
  eq(clean and clean.yellow == 45 and clean.grey == 75 and clean.green == 60, true, "its thresholds clean to yellow 45, green 60 (midpoint), grey 75")
  eq(A.LevelUp.ColourAt(rec, 44), "orange", "orange below yellow")
  eq(A.LevelUp.ColourAt(rec, 45), "yellow", "yellow from TrivialLow")
  eq(A.LevelUp.ColourAt(rec, 60), "green", "green at the midpoint")
  eq(A.LevelUp.ColourAt(rec, 75), "grey", "grey from TrivialHigh")
  for spell, r in pairs(lwRecipes) do if r.p ~= "Leatherworking" then lwRecipes = nil; eq(spell, nil, "TrainerRecipes(prof) keeps to the profession"); break end end
  local all = RS.TrainerRecipes()
  local nAll = 0
  for _ in pairs(all) do nAll = nAll + 1 end
  eq(nAll, nTrainer, "no profession: every trainer recipe")
  local plan = A.LevelUp.Plan(AHLEDGER_DB, { prof = "Leatherworking", current = 1, target = 75, max = 75, held = {},
    recipes = RS.TrainerRecipes("Leatherworking"), costOf = function() return nil end, marketOf = function(id) return 10 end,
    chanceOf = function() return nil end, cut = 0.05 })
  eq(plan.to, 75, "a profession nobody opened plans a climb to 75 from the data alone")
  eq(#plan.steps > 0 and plan.steps[1].colour, "orange", "the first step is an orange craft")
  eq(plan.skipped.noColour, 0, "no trainer recipe lacks colours")

  -- in the list: All recipes only, Source "Trainer", the trainer's fee as price, the product opens in Market
  fresh()
  db = AHLEDGER_DB
  db.profSkill = { ["A-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } } }
  rows = RS.LearnRows(db, buy, buy, onAH, nil)
  local byId = {}
  for _, r in ipairs(rows) do byId[r.id] = r end
  local tr = byId[-2153]
  eq(tr and tr.trainer, true, "a trainer recipe is listed")
  eq(tr and tr.source, "Trainer", "Source reads Trainer")
  eq(tr and tr.itemID, 2303, "a row opens its product in Market")
  eq(tr and tr.status, "new", "Leatherworking: none of the characters has it")
  eq(tr and tr.skillEst, false, "the row's skill is the trainer's")
  eq(tr and tr.price, 50, "its price the trainer's fee")
  eq(tr and tr.classic, false, "not Classic data")
  eq(tr and tr.profit, nil, "no profit while a material has no price")
  local nTrainerRows = 0
  for _, r in ipairs(rows) do if r.trainer then nTrainerRows = nTrainerRows + 1 end end
  eq(nTrainerRows, nTrainer - nEnchants, "every trainer recipe none of the characters knows is listed, but the enchants")
  eq(byId[-7420], nil, "a trainer enchant makes no item: no Can learn row")
  -- prices make a profit
  local lwPrices = { [2303] = 5000 }
  for _, e in ipairs(pants.reagents) do lwPrices[e[1]] = 100 end
  local function lwBuy(id) return lwPrices[id], "auctionator" end
  rows = RS.LearnRows(db, lwBuy, lwBuy, nil, nil)
  for _, r in ipairs(rows) do if r.id == -2153 then tr = r end end
  eq(tr.profit ~= nil and tr.profit > 0, true, "with prices the trainer recipe has a profit per craft")
  eq(tr.payback, RS.Payback(50, tr.profit), "and a payback from the trainer's fee")
  -- a character that has the profession: skill status against the trainer's skill
  db.profSkill["B-Realm"] = { Leatherworking = { cur = 100, max = 150, t = NOW } }
  rows = RS.LearnRows(db, lwBuy, lwBuy, nil, nil)
  for _, r in ipairs(rows) do if r.id == -2153 then tr = r end end
  eq(tr.status, "can", "a Leatherworking 100 character can learn it at 15")
  eq(tr.who, "B", "and is named")
  db.profSkill["B-Realm"] = { Leatherworking = { cur = 10, max = 75, t = NOW } }
  rows = RS.LearnRows(db, lwBuy, lwBuy, nil, nil)
  for _, r in ipairs(rows) do if r.id == -2153 then tr = r end end
  eq(tr.status, "skill", "a Leatherworking 10 character is short of it")
  eq(tr.who, "B 10/15", "the Who text names the skill")
  db.profSkill["B-Realm"] = { Leatherworking = { cur = 100, max = 150, t = NOW } }
  -- a recipe a character knows leaves the list: by spell, by the recipe cache, and by product
  RS.MarkKnown(db, "B-Realm", 2153)
  rows = RS.LearnRows(db, lwBuy, lwBuy, nil, nil)
  local still = false
  for _, r in ipairs(rows) do if r.id == -2153 then still = true end end
  eq(still, false, "a trainer recipe a character knows by its spell leaves the list")
  db.knownRecipes = {}
  db.recipes[999001] = { o = 2303, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", kb = { ["B-Realm"] = true } }
  rows = RS.LearnRows(db, lwBuy, lwBuy, nil, nil)
  still = false
  for _, r in ipairs(rows) do if r.id == -2153 then still = true end end
  eq(still, false, "a character that knows another recipe making the same product has it already")
  db.recipes[999001].kb = { ["C-Realm"] = true }
  db.profSkill["C-Realm"] = { Tailoring = { cur = 5, max = 75, t = NOW } }
  rows = RS.LearnRows(db, lwBuy, lwBuy, nil, nil)
  for _, r in ipairs(rows) do if r.id == -2153 then tr = r end end
  eq(tr.who, "B", "another character's recipe of that product does not hide it from B")
  db.recipes[999001] = nil

  -- ## Skill climb (FAL-446)
  do
    fresh()
    db = AHLEDGER_DB
    db.profSkill = { ["A-Realm"] = { Tailoring = { cur = 50, max = 75, t = NOW } } }
    local skillRec, newRec = RS.Static(2601), RS.Static(2406) -- Tailoring above 50, Leatherworking (nobody has it)
    local prices = {}
    local function climbBuy(id) return prices[id] or 100, "auctionator" end
    -- each product sells for just enough to earn about 100c per craft, so a payback shows what the climb adds
    for _, rec in ipairs({ skillRec, newRec }) do
      prices[rec.out] = 100
      while (RS.Quote(db, rec, climbBuy, climbBuy).profit or -1) < 100 do prices[rec.out] = prices[rec.out] + 25 end
    end
    local onAH2 = function(id) return id == 2601 and 2500 or nil end
    local src = { costOf = function() return nil end, marketOf = function() return 10 end, chanceOf = function() return nil end,
      cut = 0.05, now = NOW }
    local LU = A.LevelUp
    local function planNet(prof, from, to, s)
      local p = LU.Plan(db, { prof = prof, current = from, target = to, recipes = RS.ClimbRecipes(db, prof), held = {},
        now = s.now, costOf = s.costOf, marketOf = s.marketOf, chanceOf = s.chanceOf, cut = s.cut })
      return p
    end
    local function byItem(rows) local m = {}; for _, r in ipairs(rows) do m[r.itemID] = r end; return m end

    local function withClimbs(s)
      local r = RS.LearnRows(db, climbBuy, climbBuy, onAH2, nil, nil)
      RS.AddClimbs(db, r, s)
      return r
    end
    local plain = byItem(RS.LearnRows(db, climbBuy, climbBuy, onAH2, nil, nil))
    eq(plain[2601].climb, nil, "the rows carry no climb until RS.AddClimbs gives it")
    local profit, price = plain[2601].profit, plain[2601].price
    eq(price, 2500, "the recipe's price is its AH price")
    eq(plain[2601].payback, RS.Payback(price, profit), "and the payback counts the recipe only")

    -- a recipe above A's best skill: the climb from 50 to its skill, and the payback counts it
    local plans, realPlan = 0, LU.Plan
    LU.Plan = function(...) plans = plans + 1; return realPlan(...) end
    local rows = withClimbs(src)
    LU.Plan = realPlan
    local by = byItem(rows)
    local row = by[2601]
    local want = planNet("Tailoring", 50, skillRec.skill, src)
    eq(row.status, "skill", "2601 is above the best skill")
    eq(want.to, skillRec.skill, "the planner reaches its skill from the cached recipes and the trainer's")
    eq(row.climbFrom, 50, "the climb starts at your best skill")
    eq(row.climbTo, skillRec.skill, "and ends at the recipe's skill")
    eq(row.climb, math.max(0, want.net), "its cost is the planner's net")
    eq(row.climb > 0, true, "and it is a cost")
    eq(row.payback, math.ceil((2500 + row.climb) / profit), "the payback counts the recipe price and the climb")
    eq(row.payback > plain[2601].payback, true, "so it takes longer than the recipe alone")
    eq(row.profit, profit, "the profit per craft is unchanged")

    -- a profession no character has: the climb starts at 1
    local lw = by[2406]
    local lwWant = planNet("Leatherworking", 1, newRec.skill, src)
    eq(lw.status, "new", "2406 is a new profession")
    eq(lw.climbFrom, 1, "its climb starts at skill 1")
    eq(lw.climb, math.max(0, lwWant.net), "and costs the planner's net from 1")
    if lw.price then eq(lw.payback, math.ceil((lw.price + lw.climb) / lw.profit), "a priced new-profession recipe counts the climb in its payback") end

    -- trainer rows climb too; no trainer price means no payback, with or without the climb
    local tr
    for _, r in ipairs(rows) do if r.trainer and r.status == "new" and r.skill > 1 then tr = r; break end end
    eq(tr ~= nil and tr.climb ~= nil and tr.climbFrom == 1, true, "a trainer recipe of a new profession has a climb from 1")
    eq(tr.payback, nil, "and no payback without a price")

    -- Can learn now rows have no climb
    local nCan = 0
    for _, r in ipairs(rows) do
      if r.status == "can" then
        nCan = nCan + 1
        if r.climb or r.climbFrom or r.climbWhy then eq(r.id, nil, "a row A could learn now has a climb") end
      end
    end
    eq(nCan > 0, true, "there are rows to learn now")

    -- memo: one planner run per profession, not per row
    local nClimb, profsClimbed = 0, {}
    for _, r in ipairs(rows) do if r.climbTo then nClimb = nClimb + 1; profsClimbed[r.prof] = true end end
    local nProfs = 0
    for _ in pairs(profsClimbed) do nProfs = nProfs + 1 end
    eq(plans, nProfs, "the planner ran once per profession: " .. plans .. " runs for " .. nClimb .. " rows")
    eq(nClimb > 20 * plans, true, "many rows share each climb: " .. nClimb .. " rows")
    -- the climb to every skill is the plan to that skill
    local lwRows = 0
    for _, r in ipairs(rows) do
      if r.prof == "Leatherworking" and r.climb and lwRows < 6 and r.skill % 7 == 0 then
        lwRows = lwRows + 1
        eq(r.climb, math.max(0, planNet("Leatherworking", 1, r.skill, src).net), "the shared climb to skill " .. r.skill .. " is that plan's net")
      end
    end
    eq(lwRows > 0, true, "checked climbs to several skills")

    -- nothing priced: no climb, the reason, and the payback is the recipe's alone
    local noPrice = { costOf = src.costOf, marketOf = function() return nil end, chanceOf = src.chanceOf, cut = src.cut, now = NOW }
    local un = byItem(withClimbs(noPrice))
    eq(un[2601].climb, nil, "no priced recipe: no climb")
    eq(un[2601].climbWhy, "no recipes", "it says why")
    eq(un[2601].climbStuck, 50, "and where it stops")
    eq(un[2601].payback, RS.Payback(2500, profit), "the payback is the recipe price alone")

    -- a climb that stops short: the skill is past the last recipe that gives skill-ups
    local partial
    for _, p in ipairs(D.profs) do
      local top = 0
      for _, r in pairs(RS.TrainerRecipes(p)) do top = math.max(top, r.th.grey) end
      for _, r in ipairs(rows) do
        if r.prof == p and r.status == "new" and not r.trainer and r.skill >= top + 20 then partial = { row = r, top = top }; break end
      end
      if partial then break end
    end
    eq(partial ~= nil, true, "some recipe needs more skill than the trainer's recipes give")
    if partial then
      eq(partial.row.climb, nil, "a climb that gets stuck is not priced")
      eq(partial.row.climbWhy, "stuck", "it is stuck")
      eq(partial.row.climbStuck <= partial.top and partial.row.climbStuck >= 1, true, "at a skill the recipes stop giving skill-ups: " .. tostring(partial.row.climbStuck))
      if partial.row.price then eq(partial.row.payback, RS.Payback(partial.row.price, partial.row.profit), "its payback is the recipe alone") end
    end

    -- the recipes the planner climbs with: cached over trainer, same spell or same product with colours
    db.recipes = {
      [2153] = { o = 2303, q = 1, r = { { 2318, 9 } }, p = "Leatherworking", th = { yellow = 40, grey = 70 } }, -- the trainer's spell, cached
      [999002] = { o = 2304, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", th = { yellow = 10, grey = 30 } }, -- another spell, same product as a trainer's
      [999003] = { o = 2305, q = 1, r = { { 2318, 1 } }, p = "Leatherworking" }, -- no colours: cannot shadow
      [999004] = { o = 2303, q = 1, r = { { 2318, 1 } }, p = "Tailoring", th = { yellow = 10, grey = 30 } },
    }
    local cr = RS.ClimbRecipes(db, "Leatherworking")
    eq(cr[2153].r[1][2], 9, "a cached recipe wins over the trainer's of the same spell")
    eq(cr[2153].tr, nil, "and is the cached table")
    local trainerMakes2304
    for spell, r in pairs(RS.TrainerRecipes("Leatherworking")) do if r.o == 2304 then trainerMakes2304 = spell end end
    if trainerMakes2304 then eq(cr[trainerMakes2304], nil, "a cached recipe with colours wins over a trainer recipe of the same product") end
    eq(cr[999003] ~= nil, true, "a cached recipe without colours is still handed over")
    eq(cr[999004], nil, "other professions' recipes stay out")

    -- no recipe data (module off, nothing built): no trainer recipes, no error; the data back: they are back
    do
      local data, builder = A.RecipeData, A.RecipeDataBuild
      A.RecipeData, A.RecipeDataBuild = nil, nil
      local ok, none = pcall(RS.TrainerRecipes, "Leatherworking")
      eq(ok and next(none) == nil, true, "without data TrainerRecipes is empty")
      A.RecipeData, A.RecipeDataBuild = data, builder
      eq(next(RS.TrainerRecipes("Leatherworking")) ~= nil, true, "and has the trainer's recipes with the data back")
    end

    -- lo: a trainer recipe is not crafted below the skill it is taught at (the profession's lowest-yellow recipes from 1),
    -- a cached recipe not below its orange threshold; a cached one without it has none
    db.recipes = {
      [999010] = { o = 2304, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", th = { orange = 40, yellow = 60, grey = 90 } },
      [999011] = { o = 2305, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", th = { yellow = 20, grey = 50 } },
    }
    cr = RS.ClimbRecipes(db, "Leatherworking")
    eq(cr[999010].lo, 40, "a cached recipe's lo is its orange threshold")
    eq(cr[999010].loEst, nil, "which is not an estimate")
    eq(db.recipes[999010].lo, nil, "the cache's own recipe is not changed")
    eq(cr[999011].lo, nil, "a cached recipe without an orange threshold or observations has no lo")
    db.recipes = { [999012] = { o = 2304, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", d = { yellow = { 35, 50 }, green = { 51, 60 } } } }
    eq(RS.ClimbRecipes(db, "Leatherworking")[999012].lo, 35, "a recipe seen at colours has the lowest skill it was seen at as lo")
    db.recipes = {
      [999010] = { o = 2304, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", th = { orange = 40, yellow = 60, grey = 90 } },
      [999011] = { o = 2305, q = 1, r = { { 2318, 1 } }, p = "Leatherworking", th = { yellow = 20, grey = 50 } },
    }
    cr = RS.ClimbRecipes(db, "Leatherworking")
    local lowestYellow, spellLowest, spellHigh
    for spell, r in pairs(RS.TrainerRecipes("Leatherworking")) do
      if not lowestYellow or r.th.yellow < lowestYellow then lowestYellow = r.th.yellow end
    end
    for spell, r in pairs(RS.TrainerRecipes("Leatherworking")) do
      if r.th.yellow == lowestYellow then spellLowest = spellLowest or spell end
      if r.th.yellow >= lowestYellow + 60 and RS.StaticTrainer(spell).skillEst then spellHigh = spellHigh or spell end
    end
    local lowRow = RS.StaticTrainer(spellLowest)
    eq(cr[spellLowest] and cr[spellLowest].lo, lowRow.skillEst and 1 or lowRow.skill, "the profession's lowest-yellow trainer recipe: its real skill, else learnable from 1")
    eq(cr[spellHigh] and cr[spellHigh].lo, RS.StaticTrainer(spellHigh).skill, "another trainer recipe from the skill it is taught at")
    eq(cr[spellHigh] and cr[spellHigh].loEst, true, "an estimate")
    eq(RS.TrainerRecipes("Leatherworking")[spellHigh].lo, nil, "TrainerRecipes itself has no lo")
    -- static thresholds (FAL-498): every recipe spell has them in the data; the skill only where it is real
    local robeTh = RS.StaticLevels(2389) -- Pattern: Red Linen Robe (spell 2389): the placeholder skill
    eq(robeTh and robeTh.yellow == 50 and robeTh.green == 67 and robeTh.grey == 85 and robeTh.orange == nil, true, "a recipe item's spell has yellow, grey and the midpoint green, no orange for the placeholder")
    local realTh = RS.StaticLevels(2332) -- a real MinSkillLineRank of 40
    eq(realTh and realTh.orange == 40 and realTh.yellow == 70 and realTh.green == 90 and realTh.grey == 110, true, "a real MinSkillLineRank is the orange threshold")
    eq(RS.StaticLevels(2332) == realTh, true, "decoded once")
    eq(RS.StaticLevels(1), nil, "a spell the data has no colours for")
    eq(RS.StaticLevels("x"), nil, "a name is no spell")
    local noLevels, nLevels = 0, 0
    for itemID, raw in pairs(D.recipes) do
      local th = RS.StaticLevels(raw[4])
      if th then nLevels = nLevels + 1 else noLevels = noLevels + 1 end
      if th and not (th.yellow < th.grey and th.green >= th.yellow and th.green <= th.grey and (not th.orange or th.orange <= th.yellow)) then noLevels = -1e9 end
    end
    eq(nLevels > 1000 and noLevels >= 0, true, "most recipe items have sound thresholds: " .. nLevels .. " with, " .. noLevels .. " without")
    local realTrainer
    for spell, raw in pairs(D.trainer) do if raw[7] and (not realTrainer or spell < realTrainer) then realTrainer = spell end end
    local rt = realTrainer and RS.StaticTrainer(realTrainer)
    eq(rt and rt.skill == D.trainer[realTrainer][7] and rt.skillEst == false and rt.th.orange == rt.skill, true, "a trainer row with a real MinSkillLineRank takes it as its skill, not an estimate")
    local estSpell
    for spell, raw in pairs(D.trainer) do if not raw[7] and (not estSpell or spell < estSpell) then estSpell = spell end end
    eq(RS.StaticTrainer(estSpell).skillEst, true, "the placeholder with no Forever trainer skill keeps the estimate")
    eq(RS.StaticLevels(realTrainer).orange, rt and rt.skill, "a trainer spell's thresholds carry it too")
    local rtPlan = RS.TrainerRecipes(rt and rt.prof)[realTrainer]
    local rtCr = RS.ClimbRecipes(db, rt.prof)[realTrainer]
    eq(rtCr.lo == rt.skill and rtCr.loEst == nil and rtPlan.th.orange == rt.skill, true, "its climb lo is that skill, not an estimate")

    -- a cached recipe with no thresholds of its own takes the static ones; its own win
    db.recipes = {
      [2389] = { o = 2572, q = 1, r = { { 2318, 1 } }, p = "Tailoring" },
      [2332] = { o = 2456, q = 1, r = { { 785, 2 } }, p = "Alchemy", d = { orange = { 1, 30 } } },
      [2335] = { o = 2459, q = 1, r = { { 785, 2 } }, p = "Alchemy", th = { yellow = 15, grey = 25 } },
    }
    cr = RS.ClimbRecipes(db, "Tailoring")
    eq(cr[2389].th and cr[2389].th.yellow == 50 and cr[2389].th.grey == 85, true, "a cached recipe without colours takes the static thresholds")
    eq(cr[2389].lo, nil, "a placeholder skill gives no lo")
    eq(db.recipes[2389].th, nil, "the cache's own recipe is not changed")
    cr = RS.ClimbRecipes(db, "Alchemy")
    eq(cr[2332].th.yellow == 70 and cr[2332].lo == 40, true, "observed colours without thresholds: the static ones, and the real skill as lo")
    eq(cr[2335].th.yellow == 15 and cr[2335].th == db.recipes[2335].th, true, "a cached recipe's own thresholds win")
    local exactPlan = LU.Plan(db, { prof = "Alchemy", current = 45, target = 60, recipes = { [2332] = cr[2332] }, held = {}, now = NOW,
      costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut })
    eq(exactPlan.to, 60, "it plans from the static thresholds")
    eq(exactPlan.estimate, false, "and the climb is no estimate")
    local seenOnly = LU.Plan(db, { prof = "Alchemy", current = 45, target = 60, recipes = { [2332] = db.recipes[2332] }, held = {}, now = NOW,
      costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut })
    eq(seenOnly.estimate == true or seenOnly.stuckAt ~= nil, true, "without the static thresholds the same recipe is an estimate or stuck")
    local pr = RS.PlanRecipes(db, db.recipes)
    eq(pr[2332].lo == 40 and pr[2332].th.yellow == 70, true, "PlanRecipes: the static real orange is lo, as in the climb")
    eq(pr[2389].lo == nil and pr[2335].lo == nil and pr[2335] == db.recipes[2335], true, "PlanRecipes: no real orange, no lo; own thresholds untouched")
    db.recipes[2332].lo = 55
    eq(RS.PlanRecipes(db, db.recipes)[2332].lo, 55, "PlanRecipes: a lo the recipe has is kept")
    db.recipes = {}

    -- a climb from 1 never crafts a recipe above the skill it is at, in any profession
    for _, p in ipairs(D.profs) do
      local recipes = RS.ClimbRecipes(db, p)
      local plan = LU.Plan(db, { prof = p, current = 1, target = 300, recipes = recipes, held = {}, now = NOW,
        costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut })
      local bad
      for _, st in ipairs(plan.steps) do
        local lo = recipes[st.recipeID].lo
        if lo and lo > st.from then bad = bad or (st.recipeID .. " from " .. st.from .. " lo " .. lo) end
      end
      eq(bad, nil, p .. ": a climb from 1 never uses a recipe above the current skill")
      eq(#plan.steps > 0, true, p .. ": and still climbs from 1")
      local unflagged
      for _, st in ipairs(plan.steps) do if recipes[st.recipeID].loEst and not st.estimate then unflagged = unflagged or st.recipeID end end
      eq(unflagged, nil, p .. ": a step on a trainer recipe with an estimated skill is an estimate")
    end

    -- the recipes learned with a profession (FAL-566): in every climb of it, with no lo and no fee
    local nStarter, nRows = 0, 0
    for _ in pairs(D.starter) do nStarter = nStarter + 1 end
    for _ in pairs(RS.StarterRecipes()) do nRows = nRows + 1 end
    eq(nStarter > 0 and nRows == nStarter, true, "every starter spell of the data is a planner recipe")
    local bolt = RS.ClimbRecipes(db, "Tailoring")[2963] -- Bolt of Linen Cloth, learned with Tailoring
    eq(bolt and bolt.st == true and bolt.p == "Tailoring" and bolt.o == 2996, true, "a Tailoring climb has Bolt of Linen Cloth")
    eq(bolt and bolt.lo == nil and bolt.fee == nil, true, "known from skill 1, no fee")
    eq(RS.ClimbRecipes(db, "Alchemy")[2963], nil, "only in its own profession")
    local boltTh = RS.StaticLevels(2963)
    eq(boltTh and boltTh.yellow == 25 and boltTh.grey == 50, true, "a starter spell has its thresholds for a cached copy")
    eq(RS.TrainerRecipes("Tailoring")[2963], nil, "it is no trainer recipe (not in Can learn)")
    for _, p in ipairs(D.profs) do
      local starters = 0
      for _ in pairs(RS.StarterRecipes(p)) do starters = starters + 1 end
      eq(starters > 0, true, p .. " has recipes learned with it")
    end
    eq(RS.StarterRecipes("Cooking")[8604] ~= nil, true, "Herb Baked Egg: learned with Cooking though a recipe item teaches it too")

    -- the recipes a plan can learn (FAL-608): the trainer's at its fee, a recipe item from a vendor or on the AH at its price
    local stewRow = RS.Get(db, 728)
    local learnC = RS.LearnRecipes(db, "Cooking", function(id) return id == 728 and 999 or nil end)
    local stewL = learnC[stewRow.spell]
    eq(stewL and stewL.ways.vendor and stewL.ways.vendor.cost .. "/" .. stewL.ways.vendor.itemID .. "/" .. tostring(stewL.ways.vendor.classic),
      stewRow.cost .. "/728/false", "a vendor's recipe: its price, its item, not Classic data once players saw it sold in Forever")
    eq(stewL and stewL.ways.ah and stewL.ways.ah.cost, 999, "and on the AH at the AH price")
    eq(stewL and stewL.rec.p == "Cooking" and #stewL.rec.r > 0 and (stewL.rec.th or stewL.rec.d) ~= nil, true, "with its reagents and colours")
    local trainerSpell = next(RS.TrainerRecipes("Cooking"))
    eq(learnC[trainerSpell] and learnC[trainerSpell].ways.trainer ~= nil, true, "a trainer's recipe is learnt at the trainer")
    local robeSpell = robe.spell
    eq(RS.LearnRecipes(db, "Tailoring", nil)[robeSpell], nil, "a recipe that drops, with no AH price: not to learn")
    local robeL = RS.LearnRecipes(db, "Tailoring", function(id) return id == 2598 and 500 or nil end)[robeSpell]
    eq(robeL and robeL.ways.ah and robeL.ways.ah.cost .. "/" .. tostring(robeL.ways.vendor), "500/nil", "on the AH it is, at that price")
    local formulaRow = RS.Get(db, 19445)
    eq(RS.LearnRecipes(db, "Enchanting", nil)[formulaRow.spell], nil, "a vendor's recipe behind a reputation: not to learn")

    -- memo: with src.memo a repeat climb costs no planner run until the data, the recipes, the prices or the hour move
    db.recipes = {}
    local memoSrc = { costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut, now = NOW, memo = true }
    local function climbRuns(s)
      local n, real = 0, LU.Plan
      LU.Plan = function(...) n = n + 1; return real(...) end
      local r = RS.LearnRows(db, climbBuy, climbBuy, onAH2, nil, nil)
      RS.AddClimbs(db, r, s)
      LU.Plan = real
      return n, byItem(r)
    end
    local first, firstRows = climbRuns(memoSrc)
    eq(first > 0, true, "the first climbs run the planner: " .. first)
    local again, againRows = climbRuns(memoSrc)
    eq(again, 0, "a repeat refresh runs no planner")
    eq(againRows[2601].climb, firstRows[2601].climb, "and gives the same climb")
    eq(againRows[2601].payback, firstRows[2601].payback, "and the same payback")
    A.Data.Changed()
    eq((climbRuns(memoSrc)), first, "changed data: the climbs are planned again")
    eq((climbRuns(memoSrc)), 0, "and kept again")
    db.recipes[999020] = { o = 2304, q = 1, r = { { 2318, 1 } }, p = "Tailoring", th = { yellow = 20, grey = 50 } }
    eq((climbRuns(memoSrc)), first, "a new cached recipe: planned again")
    -- the enchants the planner reads too (LevelUp.Recipes, FAL-572): one kept, or colours recorded on one, plans again
    db.enchants = { [999021] = { n = "Enchant Test", p = "Enchanting", r = { { 10940, 1 } } } }
    eq((climbRuns(memoSrc)), first, "a newly kept enchant: planned again")
    eq((climbRuns(memoSrc)), 0, "and kept again")
    db.enchants[999021].d = { orange = { 1, 1 } }
    eq((climbRuns(memoSrc)), first, "colours recorded on a kept enchant: planned again")
    memoSrc.now = NOW + 3600
    eq((climbRuns(memoSrc)), first, "the next hour: planned again")
    local plain2 = climbRuns(src)
    eq(plain2, first, "without src.memo every call plans")
    db.recipes, db.enchants = {}, nil
    fresh()
  end

  -- ## Reputation (FAL-445)
  local formula = RS.Static(19445) -- Formula: Enchant Weapon - Agility, Meilosh sells it to the Honored of Timbermaw Hold
  eq(formula.faction, 576, "a recipe item row names the faction it needs")
  eq(formula.rep, 6, "and the standing, as the client's id (Honored = 6)")
  eq(RS.Factions()[576], "Timbermaw Hold", "the faction's English name")
  eq(RS.Static(2598).faction, nil, "a recipe that needs no standing has none")
  local okFactions = true
  for _, raw in pairs(D.recipes) do if raw[13] and not (RS.Factions()[raw[13]] and raw[14] >= 1 and raw[14] <= 8) then okFactions = false end end
  eq(okFactions, true, "every standing a row needs names a known faction")
  eq(RS.RepText(formula), "Needs Honored with Timbermaw Hold", "the need as a sentence")
  eq(RS.RepText(RS.Static(2598)), nil, "no sentence without a need")
  eq(RS.WhereText(formula):find("Needs Honored with Timbermaw Hold$") ~= nil, true, "the where line ends with the need: " .. RS.WhereText(formula))
  eq(RS.SourceLabel(formula, false), "Vendor, Honored", "the Source word carries the standing")
  eq(RS.SourceLabel(formula, true), "AH, Vendor", "a recipe on the AH needs no standing there")
  eq(RS.SourceLabel(RS.Static(2598), false), "Drop", "other rows are unchanged")
  _G.FACTION_STANDING_LABEL6 = "Geehrt"
  eq(RS.StandingLabel(6), "Geehrt", "the client's own standing names win")
  eq(RS.RepText(formula), "Needs Geehrt with Timbermaw Hold", "and show in the sentence")
  _G.FACTION_STANDING_LABEL6 = nil
  eq(RS.StandingLabel(8), "Exalted", "without the client's names: English")

  -- the standing recorded per character
  fresh()
  db = AHLEDGER_DB
  eq(type(db.reputation), "table", "new saves have the reputation table")
  db.profSkill = { ["A-Realm"] = { Enchanting = { cur = 300, max = 300, t = NOW } }, ["B-Realm"] = { Enchanting = { cur = 300, max = 300, t = NOW } } }
  eq(RS.RecordStanding(db, "A-Realm", 576, 5), true, "a standing is recorded")
  eq(RS.RecordStanding(db, "A-Realm", 576, 5), false, "the same standing again changes nothing")
  eq(RS.RecordStanding(db, "A-Realm", 576, 9), false, "a standing outside 1..8 is not recorded")
  eq(RS.RecordStanding(db, "A-Realm", "x", 5), false, "nor one for no faction")
  local rep = RS.Rep(db, formula)
  eq(rep.best.char, "A-Realm", "the best recorded standing names its character")
  eq(rep.best.label, "Friendly", "and the standing")
  eq(rep.met, false, "Friendly is short of Honored")
  eq(RS.StandingText(rep, RS.Chars(db)), "Your best: A, Friendly", "the line for the tooltip")
  RS.RecordStanding(db, "B-Realm", 576, 7)
  rep = RS.Rep(db, formula)
  eq(rep.best.char == "B-Realm" and rep.best.label == "Revered" and rep.met, true, "the best of the characters counts; Revered is enough")
  eq(RS.Rep(db, RS.Static(2598)), nil, "no standing line for a recipe that needs none")
  eq(RS.StandingText(RS.Rep({ reputation = {} }, formula, {}), {}), "Standing not recorded yet: counted as enough.", "nothing recorded: the line says so")
  eq(RS.StandingText(nil, {}), nil, "a recipe that needs no standing: no line")
  -- an unrecorded standing counts as enough; a recorded one below the need does not
  local who = { reputation = { ["A-Realm"] = { [576] = 5 } }, profSkill = { ["A-Realm"] = { Enchanting = { cur = 300, max = 300, t = NOW } },
    ["B-Realm"] = { Enchanting = { cur = 300, max = 300, t = NOW } }, ["C-Realm"] = { Enchanting = { cur = 100, max = 300, t = NOW } } } }
  local known, can, short = RS.Who(who, formula, { "A-Realm", "B-Realm", "C-Realm" })
  eq(table.concat(can, ","), "B-Realm", "Who: B (no standing recorded) can learn it")
  eq(table.concat(short, ","), "A-Realm", "Who: A has the skill but Friendly is short of Honored")
  who.reputation["A-Realm"][576] = 6
  known, can, short = RS.Who(who, formula, { "A-Realm", "B-Realm", "C-Realm" })
  eq(table.concat(can, ","), "A-Realm,B-Realm", "Who: A at Honored can learn it")
  eq(#short, 0, "and none is short")
  local T = A.Tooltip
  local tipRow = RS.ForTooltip(db, 19445, function() return nil end)
  eq(tipRow.rep.met, true, "the tooltip data carries the standing")
  eq(T.RecipeWhereText(tipRow).right:find("Needs Honored with Timbermaw Hold", 1, true) ~= nil, true, "the where line names the faction and standing")
  eq(T.RecipeStandingText(tipRow), "|cff20ff20Your best: B, Revered|r", "your best standing, green when enough")
  RS.RecordStanding(db, "B-Realm", 576, 3)
  tipRow = RS.ForTooltip(db, 19445, function() return nil end)
  eq(T.RecipeStandingText(tipRow), "|cffff3030Your best: A, Friendly|r", "red when short")
  eq(T.RecipeStandingText(RS.ForTooltip(db, 2598)), nil, "no standing line on other recipes")
  local only = {}
  for _, l in ipairs(T.LINES) do only[l.key] = l.key == "recipeWhere" and "always" or "off" end
  local lines = T.BuildLines({ recipe = tipRow }, nil, { lines = only, hint = false }, false, NOW)
  local whereLines = 0
  for _, l in ipairs(lines) do if l.key == "recipeWhere" then whereLines = whereLines + 1 end end
  eq(whereLines, 2, "the tooltip's where line is followed by the standing line")
  -- in the list
  rows = RS.LearnRows(db, buy, buy, nil, nil)
  local fr
  for _, r in ipairs(rows) do if r.itemID == 19445 then fr = r end end
  eq(fr and fr.rep and fr.rep.need, 6, "the list row keeps the standing it needs")
  eq(fr and fr.source, "Vendor, Honored", "and the Source column names it")
  eq(fr and fr.where:find("Needs Honored with Timbermaw Hold$") ~= nil, true, "and the row's tooltip line")
  eq(fr and fr.status, "standing", "A and B have the skill but their recorded standings are short: not Can learn now")
  eq(fr and fr.who, "A is Friendly", "Who names the character with the highest standing")
  eq(fr and #fr.short, 2, "and the row keeps who is short")
  tipRow = RS.ForTooltip(db, 19445, function() return nil end)
  eq(#tipRow.can, 0, "the item tooltip does not offer them the recipe")
  eq(T.RecipeWhoText(tipRow).right, "A, B", "it names who is short of the standing")
  -- a recipe with no source seen yet keeps its standing for the tooltip: the Source column says only that
  local forever = RS.Static(251470)
  eq(forever.kind, "forever", "a Forever recipe of Timbermaw Hold")
  eq(RS.SourceLabel(forever, false), "Not seen yet", "no source seen: the Source column does not run a standing after it")
  eq(RS.WhereText(forever):find("Needs Revered with Timbermaw Hold$") ~= nil, true, "and the tooltip line has it")
  -- a character that is Honored already can learn it with the skill
  RS.RecordStanding(db, "A-Realm", 576, 6)
  rows = RS.LearnRows(db, buy, buy, nil, nil)
  for _, r in ipairs(rows) do if r.itemID == 19445 then fr = r end end
  eq(fr.rep.met and fr.rep.best.char == "A-Realm", true, "A's Honored meets the need")
  eq(fr.status == "can" and fr.who == "A", true, "A's Honored makes it Can learn now: " .. tostring(fr.status))
  eq(RS.StandingText(RS.Rep(db, formula, RS.Chars(db)), RS.Chars(db)), "Your best: A, Honored", "the standing line")

  -- recording the current character's standing, cheaply and guarded
  fresh()
  db = AHLEDGER_DB
  local realInfo, realData, realRep = GetFactionInfoByID, C_Reputation, nil
  local asked = 0
  GetFactionInfoByID = function(id) asked = asked + 1; return "Faction " .. id, "", id == 576 and 6 or 4 end
  C_Reputation = nil
  eq(A.Recipes.OnReputation() > 0, true, "the standings of the needed factions are recorded")
  local me = A.Util.Char()
  eq(db.reputation[me][576], 6, "this character's standing with Timbermaw Hold")
  local nFactions = 0
  for _ in pairs(RS.Factions()) do nFactions = nFactions + 1 end
  eq(asked, nFactions, "one call per needed faction, no more")
  eq(A.Recipes.OnReputation(), 0, "nothing changed: nothing written")
  eq(RS.FactionName(576), "Faction 576", "the client's name of the faction is kept")
  eq(RS.RepText(formula), "Needs Honored with Faction 576", "and the standing sentence uses it")
  eq(RS.Rep(db, formula).name, "Faction 576", "and the list row")
  GetFactionInfoByID = function() return nil end
  C_Reputation = { GetFactionDataByID = function(id) return id == 576 and { reaction = 7 } or nil end }
  eq(A.Recipes.OnReputation(), 1, "C_Reputation's faction data is read too")
  eq(db.reputation[me][576], 7, "and replaces the older standing")
  GetFactionInfoByID = function() error("boom") end
  C_Reputation = { GetFactionDataByID = function() error("boom") end }
  eq(A.Recipes.OnReputation(), 0, "a failing API records nothing and raises nothing")
  A.Modules.Set("recipes", false)
  GetFactionInfoByID = function() return "x", "", 5 end
  C_Reputation = nil
  eq(A.Recipes.OnReputation(), 0, "Recipe sources off: no standings recorded")
  eq(db.reputation[me][576], 7, "and the recorded standing stays")
  db.reputation[me] = nil
  A.Modules.Set("recipes", true)
  eq(db.reputation[me] and db.reputation[me][576], 5, "switching the module on mid-session records the standings at once")
  GetFactionInfoByID, C_Reputation = realInfo, realData
  for id, name in pairs(RS.Factions()) do RS.SetFactionName(id, name) end
  eq(RS.FactionName(576), "Timbermaw Hold", "the English name is the fallback")
  fresh()
end

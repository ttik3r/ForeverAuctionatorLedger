-- Tests for AHL-67: convert-first verdicts (Ledger/Convert.lua) and craft-for-vendor deals
-- (VendorDeals.CraftCompute). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local CV, VD, C = A.Convert, A.VendorDeals, A.Crafting

  -- ## Convert first: cloth (10) to a bolt (100), two cloth a craft, 5% cut
  local function rec(o, q, r, n) return { o = o, q = q, r = r, n = n or ("Item " .. o), p = "Tailoring" } end
  local prices = { [10] = 100, [100] = 260, [11] = 50 }
  local function sellOf(id) return prices[id], "market" end
  local recipes = {
    [1] = rec(100, 1, { { 10, 2 } }, "Bolt"),
    [2] = rec(101, 1, { { 10, 1 }, { 11, 1 } }),         -- two different reagents: skipped
    [3] = rec(10, 1, { { 10, 3 } }),                      -- output is the reagent: skipped
  }
  local function ctx(r, cut) return { index = CV.Index(r), sellOf = sellOf, cutRatio = cut or 0.05 } end
  local v = CV.Verdict(10, ctx(recipes))
  eq(v ~= nil, true, "cloth is worth more as a bolt")
  eq(v.rawNet, 95, "raw cloth nets its price after the 5% cut")
  eq(v.craftNet, 247, "a bolt nets 260 less the cut")
  eq(v.gainCraft, 247 - 2 * 95, "gain per craft = bolt net - 2 cloth sold raw")
  eq(v.gain, 28, "gain per raw unit, rounded down")
  eq(v.outputID, 100, "verdict names the product"); eq(v.qty, 2, "raw units per craft")
  eq(CV.Verdict(11, ctx(recipes)), nil, "a reagent of only a mixed recipe has no verdict")
  eq(CV.Verdict(100, ctx(recipes)), nil, "an item that is no reagent has none")

  -- a loss: no verdict, not a negative one
  prices[100] = 190 -- nets 180 < 2 x 95
  eq(CV.Verdict(10, ctx(recipes)), nil, "selling the cloth raw is better: no verdict")
  prices[100] = 200 -- nets 190 = 2 x 95: even
  eq(CV.Verdict(10, ctx(recipes)), nil, "a tie is no verdict")
  -- a bigger cut shrinks both nets
  prices[100] = 260
  eq(CV.Verdict(10, ctx(recipes, 0.15)).gain, 25, "a 15% cut: (221 - 2 x 85) / 2")

  -- missing prices: never a verdict
  prices[100] = nil
  eq(CV.Verdict(10, ctx(recipes)), nil, "no product price: no verdict")
  prices[100], prices[10] = 260, nil
  eq(CV.Verdict(10, ctx(recipes)), nil, "no raw price: no verdict")
  prices[10] = 100

  -- the best of several recipes wins
  local two = { [1] = recipes[1], [4] = rec(102, 1, { { 10, 5 } }, "Roll") }
  prices[102] = 1000 -- nets 950 for 5 cloth: 190 a unit, against 123.5 for the bolt
  v = CV.Verdict(10, ctx(two))
  eq(v.outputID, 102, "the more valuable conversion is the verdict"); eq(v.gain, 95, "its gain per raw unit (190 - 95)")
  prices[102] = nil

  -- alts' recipes and Mastercraft's are in the index (Crafting.AllRecipes)
  fresh()
  local db = A.DB.Get()
  db.recipes = { [7] = rec(100, 1, { { 10, 2 } }, "Alt bolt") } -- cached while an alt had the profession open
  local MC, savedRecipes = A.Mastercraft, A.Mastercraft and A.Mastercraft.Recipes
  A.Mastercraft.Recipes = function() return { [8] = rec(103, 1, { { 10, 4 } }, "MC roll") } end
  local all = CV.Index(C.AllRecipes(db))
  A.Mastercraft.Recipes = savedRecipes
  eq(#all[10], 2, "the cached recipe and Mastercraft's both convert the cloth")

  -- tooltip text
  eq(A.Tooltip.ConvertText(nil), nil, "no verdict, no line")
  local text = A.Tooltip.ConvertText({ itemID = 10, outputID = 100, name = "Bolt", gain = 28 })
  eq(text:find("Worth more as", 1, true) ~= nil and text:find("28", 1, true) ~= nil, true, "tooltip line names the gain per unit")
  eq(A.Tooltip.Defaults().lines.convert, "shift", "the convert line has its own toggle, shift by default")
  local Sx, Mx = A.Tooltip.Sample(NOW)
  Sx.convert = { itemID = 10, outputID = 100, name = "Bolt", gain = 28 }
  local cfg = A.Tooltip.Defaults()
  local function has(shift)
    for _, l in ipairs(A.Tooltip.BuildLines(Sx, Mx, cfg, shift, NOW)) do if l.key == "convert" then return true end end
    return false
  end
  eq(has(false), false, "convert line hidden without shift by default"); eq(has(true), true, "convert line shows with shift")
  cfg.lines.convert = "off"; eq(has(true), false, "convert line off")
  cfg.lines.convert = "always"; eq(has(false), true, "convert line always")

  -- ## The tooltip's index is built once while its inputs stand, not every 5 s
  fresh()
  db = A.DB.Get()
  prices = { [10] = 100, [100] = 260 }
  local mcTable = { [8] = rec(100, 1, { { 10, 2 } }, "MC bolt") }
  local savedChains, savedIndex, savedMC = C.Chains, CV.Index, A.Mastercraft.Recipes
  C.Chains = function() return sellOf, sellOf end
  A.Mastercraft.Recipes = function() return mcTable end
  local builds = 0
  CV.Index = function(r) builds = builds + 1; return savedIndex(r) end
  local t0 = NOW
  eq(CV.ForItem(10, t0).gain, 28, "the verdict from a Mastercraft recipe")
  eq(CV.ForItem(10, t0 + 60).gain, 28, "same verdict a minute later"); eq(CV.ForItem(10, t0 + 120).gain, 28, "and two")
  eq(builds, 1, "no change: the index is built once across calls more than 5 s apart")
  prices[100] = 190
  eq(CV.ForItem(10, t0 + 180), nil, "a price change shows in the verdict")
  eq(builds, 1, "a price change does not rebuild the index (it holds no prices)")
  prices[100] = 260
  mcTable = { [8] = rec(100, 1, { { 10, 1 } }, "MC bolt") } -- a Mastercraft reload: a new parse
  eq(CV.ForItem(10, t0 + 240).qty, 1, "a Mastercraft reload is read"); eq(builds, 2, "and rebuilds the index")
  prices[101], prices[102] = 1000, 2000
  db.recipes = db.recipes or {}
  A.Crafting.Add(db, 9, rec(101, 1, { { 10, 1 } }, "Own roll"))
  eq(CV.ForItem(10, t0 + 300).outputID, 101, "a new own recipe is read"); eq(builds, 3, "and rebuilds the index")
  A.Crafting.Add(db, 9, rec(102, 1, { { 10, 1 } }, "Own roll")) -- the same id, another product
  eq(CV.ForItem(10, t0 + 360).outputID, 102, "a changed own recipe is read"); eq(builds, 4, "and rebuilds the index")
  A.IgnoredItems.Set(db, 102, true, t0 + 360)
  eq(CV.ForItem(10, t0 + 360).outputID, 100, "the tooltip immediately recommends the best non-ignored product")
  A.IgnoredItems.Set(db, 102, false)
  eq(CV.ForItem(10, t0 + 360).outputID, 102, "unignoring restores the better conversion without waiting for its cache")
  db.recipes[9] = nil
  eq(CV.ForItem(10, t0 + 420).outputID, 100, "a removed own recipe is dropped"); eq(builds, 5, "and rebuilds the index")
  C.Chains, CV.Index, A.Mastercraft.Recipes = savedChains, savedIndex, savedMC

  -- the same with the real Mastercraft.Recipes: off (one shared empty table) and on (a re-walk that finds the same
  -- recipes keeps the table; a change to the saved table, edited in place as Mastercraft does, shows after its TTL)
  do
    local MCm, savedDB = A.Mastercraft, MastercraftDB
    local savedTime, clock = time, NOW
    time = function() return clock end
    local builds2 = 0
    CV.Index = function(r) builds2 = builds2 + 1; return savedIndex(r) end
    C.Chains = function() return sellOf, sellOf end
    fresh(); MCm.Recheck()
    db = A.DB.Get()
    db.recipes = { [9] = rec(100, 1, { { 10, 2 } }, "Own bolt") }
    prices = { [10] = 100, [100] = 260 }
    A.DB.Get().settings.useMastercraft = false
    eq(MCm.Recipes(), MCm.Recipes(), "Mastercraft off: the same empty table every call")
    for i = 0, 5 do eq(CV.ForItem(10, NOW + i * 60) ~= nil, true, "off: verdict " .. i); clock = NOW + (i + 1) * 60 end
    eq(builds2, 1, "Mastercraft off, calls 60 s apart: the index is built once")

    A.DB.Get().settings.useMastercraft = nil
    MastercraftDB = { recipes = { P = { Cooking = { list = {
      { id = 20, output = 100, name = "MC bolt", learned = true, reagents = { { itemID = 10, qty = 1 } } } } } } } }
    MCm.Recheck(); builds2 = 0; clock = NOW + 1000
    local t1 = clock
    eq(CV.ForItem(10, t1).recipeID, 20, "Mastercraft on: its recipe is the verdict")
    for i = 1, 5 do clock = t1 + i * 60; CV.ForItem(10, clock) end
    eq(builds2, 1, "Mastercraft on, unchanged, calls 60 s apart: the index is built once")
    MastercraftDB.recipes.P.Cooking.list[1].reagents[1].qty = 3 -- in place, as Mastercraft does
    clock = t1 + 6 * 60
    eq(CV.ForItem(10, clock).recipeID, 9, "the changed saved table is read after the TTL (the own 2-cloth bolt now wins)")
    eq(builds2, 2, "and rebuilds the index once")
    clock = t1 + 7 * 60; CV.ForItem(10, clock)
    eq(builds2, 2, "then it stays built")
    -- each field the re-walk compares, changed alone in place, gives a new table after the TTL; unchanged keeps it
    local cooking = MastercraftDB.recipes.P.Cooking
    local e = cooking.list[1]
    local function changed(what, edit)
      local before = MCm.Recipes()
      clock = clock + 11; edit()
      local after = MCm.Recipes()
      eq(rawequal(after, before), false, "Mastercraft: a changed " .. what .. " gives a new parse")
      clock = clock + 11
      eq(rawequal(MCm.Recipes(), after), true, "Mastercraft: then the same " .. what .. " keeps it")
    end
    changed("output", function() e.output = 101 end)
    changed("output count", function() e.outputQty = 2 end)
    changed("name", function() e.name = "MC bolt II" end)
    changed("reagent item", function() e.reagents[1].itemID = 11 end)
    changed("profession", function() MastercraftDB.recipes.P.Tailoring, MastercraftDB.recipes.P.Cooking = cooking, nil end)
    CV.Index, C.Chains = savedIndex, savedChains
    time, MastercraftDB = savedTime, savedDB; MCm.Recheck()
  end

  -- ## Craft for vendor
  fresh(); VD.ResetCache()
  db = A.DB.Get()
  local buy = { [10] = 100, [11] = 40, [12] = 300 }
  local function buyOf(id) return buy[id], "auctionator" end
  local vend = { [100] = 500, [101] = 0, [102] = 700, [103] = 100 }
  local function infoOf(id) return { name = "P" .. id, vendor = vend[id] or 0 } end
  local crafts = {
    [1] = rec(100, 1, { { 10, 4 } }, "Bolt"),                  -- cost 400, vendor 500: +100
    [2] = rec(101, 1, { { 10, 1 } }),                          -- no vendor buys it
    [3] = rec(102, 2, { { 10, 3 }, { 11, 5 } }, "Pair"),       -- cost 500, vendor 2 x 700 = 1400: +900
    [4] = rec(103, 1, { { 10, 2 } }),                          -- cost 200 > vendor 100: a loss
    [5] = rec(100, 1, { { 13, 1 } }),                          -- 13 has no price
  }
  local rows, st = VD.CraftCompute({ db = db, now = NOW, recipes = crafts, buyOf = buyOf, infoOf = infoOf })
  eq(#rows, 2, "two recipes pay off at a vendor")
  eq(rows[1].recipeID, 3, "ranked by profit: the pair first"); eq(rows[2].recipeID, 1, "then the bolt")
  eq(rows[1].cost, 500, "materials cost"); eq(rows[1].revenue, 1400, "vendor revenue is price x units, no AH cut")
  eq(rows[1].profit, 900, "profit per craft"); eq(rows[2].profit, 100, "bolt profit")
  eq(math.abs(rows[2].margin - 0.25) < 1e-9, true, "margin = profit / cost")
  eq(st.seen, 5, "all recipes seen"); eq(st.rows, 2, "two rows")
  -- max price per unit: the other materials as priced, break-even for the craft
  local m = rows[2].materials[1]
  eq(m.maxUnit, 125, "bolt: 4 x 125 = the 500 the vendor pays")
  local pair = rows[1].materials
  eq(pair[1].maxUnit, 100 + 900 / 3, "pair: 3 x cloth up to 400 -> 400 + 100 spare / 3")
  eq(pair[1].qty * pair[1].maxUnit + pair[2].qty * pair[2].unit, 1400, "paying a material's max leaves the craft at break-even")
  eq(pair[2].maxUnit, 40 + 900 / 5, "second material's max, the first as priced")
  -- a material price drives the row away
  buy[10] = 125
  rows = VD.CraftCompute({ db = db, now = NOW, recipes = crafts, buyOf = buyOf, infoOf = infoOf })
  eq(#rows, 1, "at the break-even price the bolt is no deal (profit 0)")
  buy[10] = 100
  -- the minimum deal profit per craft: a craft at it stays, 1c short of it goes
  db.settings.dealMinProfit = 100
  rows = VD.CraftCompute({ db = db, now = NOW, recipes = crafts, buyOf = buyOf, infoOf = infoOf })
  eq(#rows, 2, "min deal profit 100: the bolt (profit 100) stays")
  db.settings.dealMinProfit = 101
  rows = VD.CraftCompute({ db = db, now = NOW, recipes = crafts, buyOf = buyOf, infoOf = infoOf })
  eq(#rows == 1 and rows[1].recipeID == 3, true, "min deal profit 101: only the pair stays")
  -- the page's CraftCompute memo key carries it: changing the setting alone recomputes
  db.settings.dealMinProfit = nil
  VD.ResetCache()
  local savedAll, savedChains, savedInfo = A.Crafting.AllRecipes, A.Crafting.Chains, VD.ItemInfo
  A.Crafting.AllRecipes = function() return crafts end
  A.Crafting.Chains = function() return buyOf end
  VD.ItemInfo = function(id) return infoOf(id) end
  eq(#VD.CraftCompute({}), 2, "page CraftCompute: both crafts with the minimum off")
  db.settings.dealMinProfit = 101
  eq(#VD.CraftCompute({}), 1, "page CraftCompute: min deal profit 101 drops the bolt without a data change")
  db.settings.dealMinProfit = nil
  eq(#VD.CraftCompute({}), 2, "page CraftCompute: minimum off again, the bolt is back")
  A.Crafting.AllRecipes, A.Crafting.Chains, VD.ItemInfo = savedAll, savedChains, savedInfo
  VD.ResetCache()

  -- an item that loads later: the shared CraftCompute memo must not stay stale (its key carries the items loaded)
  do
    local loaded, realItem, realGet = false, C_Item, GetItemInfo
    C_Item = nil
    GetItemInfo = function(id)
      if not loaded then return nil end
      return "P" .. id, "|cffffffff|Hitem:" .. id .. "|r", 1, 1, nil, nil, nil, nil, "", nil, vend[id] or 0, 0, 0
    end
    A.Crafting.AllRecipes, A.Crafting.Chains = function() return { [1] = crafts[1] } end, function() return buyOf end
    VD.ResetCache()
    local r1, s1 = VD.CraftCompute({})
    eq(#r1, 0, "late item: nothing while the item is loading"); eq(s1.loading, 1, "and it counts as loading")
    loaded = true
    A.Events.Dispatch("GET_ITEM_INFO_RECEIVED", 100, true)
    local r2, s2 = VD.CraftCompute({})
    eq(#r2, 1, "late item: the next CraftCompute within the TTL picks the arrived item up"); eq(s2.loading, 0, "no longer loading")
    A.Crafting.AllRecipes, A.Crafting.Chains, C_Item, GetItemInfo = savedAll, savedChains, realItem, realGet
    VD.ResetCache()
  end

  -- alts' and Mastercraft's recipes come through Crafting.AllRecipes
  db.recipes = { [20] = rec(100, 1, { { 10, 4 } }, "Alt bolt") }
  A.Mastercraft.Recipes = function() return { [21] = rec(102, 2, { { 10, 3 }, { 11, 5 } }, "MC pair") } end
  rows = VD.CraftCompute({ db = db, now = NOW, buyOf = buyOf, infoOf = infoOf })
  A.Mastercraft.Recipes = savedRecipes
  eq(#rows, 2, "the cached alt recipe and Mastercraft's are both craft deals")

  -- client requests stay within VD.REQUEST_BUDGET; unpriced recipes ask for nothing
  VD.ResetCache()
  local asked = 0
  local savedC, savedGII = C_Item, GetItemInfo
  C_Item = nil
  GetItemInfo = function() asked = asked + 1; return nil end
  local many, unpriced = {}, {}
  for i = 1, 3 * VD.REQUEST_BUDGET do many[i] = rec(1000 + i, 1, { { 10, 1 } }) end
  for i = 1, 20 do unpriced[i] = rec(2000 + i, 1, { { 99, 1 } }) end
  VD.CraftCompute({ db = db, now = NOW, recipes = unpriced, buyOf = buyOf })
  eq(asked, 0, "recipes with an unpriced material request no items")
  local _, st2 = VD.CraftCompute({ db = db, now = NOW, recipes = many, buyOf = buyOf })
  eq(asked, VD.REQUEST_BUDGET, "item requests stop at the budget")
  eq(st2.loading, #many, "every product still unloaded is reported loading, asked or not")
  C_Item, GetItemInfo = savedC, savedGII
  VD.ResetCache()

  -- shopping list specs: quantities add over the batch, the lowest max wins, nameless items are skipped
  local specRows = { { materials = { { itemID = 10, qty = 4, maxUnit = 125 }, { itemID = 11, qty = 1, maxUnit = 60 } } },
    { materials = { { itemID = 10, qty = 3, maxUnit = 133 }, { itemID = 12, qty = 2, maxUnit = 9 } } } }
  local names = { [10] = "Cloth", [11] = "Thread" }
  local specs, skipped = VD.CraftSpecs(specRows, 5, function(id) return names[id] end)
  eq(#specs, 2, "two named materials"); eq(skipped, 1, "one without a name")
  eq(specs[1].searchString, "Cloth", "name"); eq(specs[1].quantity, 35, "(4 + 3) x 5 crafts")
  eq(specs[1].maxPrice, 125, "the lowest break-even price")
  eq(specs[2].quantity, 5, "single use quantity")
end

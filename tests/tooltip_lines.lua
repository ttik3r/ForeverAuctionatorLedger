-- Tests for AGB-453: the tooltip's cost to make, profit if made and sold, AH lowest (units listed, age) and vendor
-- price lines. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local T, RS, C, U = A.Tooltip, A.RecipeSources, A.Crafting, A.Util
  local function VNtext(...) local r = T.VendorText(...); return r and (r.text .. " " .. r.right) end
  local function AHtext(...) local r = T.AHLowestText(...); return r and (r.text .. " " .. r.right) end
  local H = A.History
  local saved = { HomePrice = H.HomePrice, LastDay = H.LastDay, AvailableOn = H.AvailableOn, AuctionAge = H.AuctionAge,
    LastScanTime = H.LastScanTime, VendorPrice = H.VendorPrice, Chains = C.Chains }
  local function has(s, part)
    if type(s) == "table" then s = s.text .. " " .. s.right end
    return s ~= nil and s:find(part, 1, true) ~= nil
  end

  -- ## Crafted item: a cached recipe of a made-up product (cache first, no static row)
  fresh(); local db = A.DB.Get()
  local MAT, PRODUCT, RID = 900001, 900002, 900003
  local price = { [MAT] = 100, [PRODUCT] = 1000 }
  C.Chains = function() local f = function(id) return price[id], "auctionator" end return f, f end
  db.profSkill = { ["Aldric-Realm"] = { Tailoring = { cur = 100, t = NOW } }, ["Brynna-Realm"] = { Tailoring = { cur = 100, t = NOW } } }
  C.Add(db, RID, { n = "Bolt", o = PRODUCT, q = 2, r = { { MAT, 3 } }, p = "Tailoring" }, "Aldric-Realm")
  eq(C.ByProduct(db, PRODUCT), RID, "the product finds its recipe")
  eq(C.ByProduct(db, MAT), nil, "a material is no product")
  local c = T.CraftFor(db, PRODUCT)
  eq(c.cost, 150, "cost per item: 3 x 100 for 2 items"); eq(c.prof, "Tailoring", "profession")
  eq(#c.known, 1, "one knower")
  local keep = 1 - U.Cut()
  eq(c.profit, U.Round((A.Market.AfterCut(2000) - 300) / 2), "profit per item after the cut")
  local lines = T.CraftLines(c)
  eq(#lines, 2, "cost and profit lines")
  eq(has(lines[1], "Cost to make") and has(lines[1], U.CoinsShort(150)) and has(lines[1], "Tailoring, known by"), true, "known: " .. lines[1].right)
  eq(has(lines[2], "Profit if made and sold") and has(lines[2], "+") and has(lines[2], "net"), true, "profit: " .. lines[2].right)

  -- a second recipe rebuilds the index; nobody knows it: "not learned"
  local RID2, PRODUCT2 = 900004, 900005
  C.Add(db, RID2, { n = "Cap", o = PRODUCT2, q = 1, r = { { MAT, 1 } }, p = "Tailoring" })
  eq(C.ByProduct(db, PRODUCT2), RID2, "Add refreshes the index")
  price[PRODUCT2] = 50
  c = T.CraftFor(db, PRODUCT2)
  lines = T.CraftLines(c)
  eq(has(lines[1], "not learned"), true, "unlearned: " .. lines[1].right)
  eq(c.profit < 0, true, "a loss"); eq(has(lines[2], "-") and not has(lines[2], "+"), true, "loss shows a minus: " .. lines[2].right)

  -- no price for a material: no lines; no price for the product: the cost only
  price[MAT] = nil
  eq(T.CraftFor(db, PRODUCT), nil, "a material without a price: no line")
  eq(T.CraftLines(nil), nil, "nothing, no lines")
  price[MAT], price[PRODUCT] = 100, nil
  c = T.CraftFor(db, PRODUCT); lines = T.CraftLines(c)
  eq(#lines, 1, "no sale price: the cost line alone")

  -- ## A product with no cached recipe: the static data
  local D = RS.Data()
  if D then
    local rid, raw
    for id, r in pairs(D.recipes) do
      if r[5] and r[7] and r[4] and not (db.recipes and db.recipes[r[4]]) and RS.StaticByProduct(r[5]) and RS.StaticByProduct(r[5]).itemID == id then rid, raw = id, r; break end
    end
    if raw then
      eq(RS.CraftOf(db, raw[5], false), nil, "static data off with the recipes module off")
      local sc = RS.CraftOf(db, raw[5], true)
      eq(sc.rec.o, raw[5], "the static row's product"); eq(sc.prof, D.profs[raw[1]], "the static row's profession")
      eq(#sc.known, 0, "no knower")
      C.Chains = function() local f = function() return 10, "auctionator" end return f, f end
      eq(T.CraftFor(db, raw[5]).cost > 0, true, "static recipe priced")
      A.RecipeSources.MarkKnown(db, "Aldric-Realm", raw[4])
      eq(#RS.CraftOf(db, raw[5], true).known, 1, "a known recipe names its knower")
      db.recipes[raw[4]] = { o = 900009, q = 1, r = { { MAT, 1 } } }
      eq(RS.CraftOf(db, raw[5], true), nil, "a cached recipe of that spell that makes another product is not this item's")
      db.recipes[raw[4]] = nil
    end
  end

  -- ## AH lowest
  H.HomePrice = function() return 12345 end
  H.LastDay = function() return 7 end
  H.AvailableOn = function() return 14 end
  H.AuctionAge = function() return 0 end
  H.LastScanTime = function() return NOW - 3600 end
  local a = T.AHLowestFor(5, "5", NOW)
  eq(a.price, 12345, "price"); eq(a.listed, 14, "units listed"); eq(a.t, NOW - 3600, "a price of today is as old as the last scan")
  local txt = AHtext(a, NOW)
  eq(has(txt, "AH lowest") and has(txt, U.CoinsShort(12345)) and has(txt, "14 listed") and has(txt, "1h ago"), true, "line: " .. txt)
  H.AuctionAge = function() return 2 end
  eq(has(AHtext(T.AHLowestFor(5, "5", NOW), NOW), "2d ago"), true, "age in days")
  H.AuctionAge = function() return nil end; H.AvailableOn = function() return nil end
  txt = AHtext(T.AHLowestFor(5, "5", NOW), NOW)
  eq(has(txt, "listed") or has(txt, "ago"), false, "unknown count and age are left out: " .. txt)
  H.HomePrice = function() return nil end
  eq(T.AHLowestFor(5, "5", NOW), nil, "no price, no data"); eq(AHtext(nil, NOW), nil, "no price, no line")

  -- a gear version prices by its own key, with that key's count and age
  local asked
  H.HomePrice = function(id, key) asked = { id, key }; return 777 end
  eq(T.AHLowestFor(5, "gr:5:123", NOW).price, 777, "version price")
  eq(asked[1], nil, "a version key is priced by key, not item id"); eq(asked[2], "gr:5:123", "the version's key")
  T.AHLowestFor(5, "5", NOW)
  H.HomePrice = function(id, key) if id then return 999 end return nil end
  eq(T.AHLowestFor(5, "gr:5:123", NOW), nil, "a version with no own price: no line, never the base item's price")
  eq(T.AHLowestFor(5, "5", NOW).price, 999, "the plain item keeps its price")
  eq(asked[1], 5, "the plain key is priced by item id")

  -- ## Vendor price line
  eq(has(VNtext(300), U.CoinsShort(300)), true, "vendor line"); eq(VNtext(nil), nil, "no sell price, no line"); eq(VNtext(0), nil, "zero, no line")

  -- ## Gating: modes follow the settings; the crafts module and a stack
  local cfg = T.Config()
  eq(cfg.lines.craftCost, "alt", "cost to make waits for Alt"); eq(cfg.lines.marketLowest, "off", "AH lowest is off")
  cfg.lines.craftCost, cfg.lines.marketLowest, cfg.lines.vendorPrice = "shift", "shift", "shift" -- the gating below is about Shift, not the defaults
  local S = T.Sample(NOW)
  S.craft, S.vendorPrice, S.ahLowest = T.CraftFor(db, PRODUCT2), 300, { price = 5 }
  cfg.lines.market = "off"
  local out = T.BuildLines(S, nil, cfg, false, NOW)
  local keys = {}
  for _, l in ipairs(out) do keys[l.key] = true end
  eq(keys.craftCost or keys.vendorPrice or keys.marketLowest, nil, "no Shift: none of the new lines")
  out = T.BuildLines(S, nil, cfg, true, NOW)
  keys = {}
  for _, l in ipairs(out) do keys[l.key] = (keys[l.key] or 0) + 1 end
  eq(keys.craftCost, 2, "Shift: both craft lines"); eq(keys.vendorPrice, 1, "Shift: vendor"); eq(keys.marketLowest, 1, "Shift: AH lowest")
  cfg.lines.craftCost = "off"
  keys = {}
  for _, l in ipairs(T.BuildLines(S, nil, cfg, true, NOW)) do keys[l.key] = true end
  eq(keys.craftCost, nil, "off: no craft lines")
  cfg.lines.craftCost = "shift"
  A.DB.Get().settings.modules = { crafts = false }
  local g = T.Gather({ itemID = PRODUCT2, name = "Cap" }, nil, cfg, NOW)
  eq(g.craft, nil, "crafts module off: no cost to make")
  A.DB.Get().settings.modules = nil
  H.VendorPrice = function() return 300 end
  g = T.Gather({ itemID = PRODUCT2, name = "Cap", stack = 5 }, nil, cfg, NOW)
  eq(g.vendorPrice, nil, "the client's Sell Price line shows: no vendor row of ours")
  cfg.hideSellPrice = true
  g = T.Gather({ itemID = PRODUCT2, name = "Cap", stack = 5 }, nil, cfg, NOW)
  eq(g.vendorPrice, 300, "the client's Sell Price line hidden: the vendor row is gathered")
  cfg.hideSellPrice = false
  local function vendorLine(stackMode, mods)
    cfg.lines.stack, cfg.lines.vendorPrice = stackMode, "always"
    local n = 0
    local S2 = T.Sample(NOW)
    S2.stack, S2.vendorPrice = { n = 5, vendor = 300 }, 300
    for _, l in ipairs(T.BuildLines(S2, nil, cfg, mods, NOW)) do
      if l.key == "vendorPrice" and has(l, "Vendor") then n = n + 1 end
    end
    return n
  end
  for _, m in ipairs({ "always", "off", "shift", "alt" }) do
    eq(vendorLine(m, { shift = true }), 1, "stack line " .. m .. ": the unit's vendor row stays (the stack line has its own total)")
  end
  cfg.lines.stack, cfg.lines.vendorPrice = "shift", "shift"

  H.HomePrice, H.LastDay, H.AvailableOn, H.AuctionAge = saved.HomePrice, saved.LastDay, saved.AvailableOn, saved.AuctionAge
  H.LastScanTime, H.VendorPrice = saved.LastScanTime, saved.VendorPrice
  C.Chains = saved.Chains
end

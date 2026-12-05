-- Tests for the tolerant Mastercraft adapter (Integration/Mastercraft.lua, Ledger/Cost.lua).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local MC, Co = A.Mastercraft, A.Cost
  local item = { itemID = 100, name = "Foo" }
  local function clear()
    MastercraftDB, MastercraftData, Mastercraft_DB, MastercraftForeverDB = nil, nil, nil, nil
    C_AddOns, IsAddOnLoaded = nil, nil
    A.Events.Dispatch("ADDON_LOADED", "Mastercraft") -- the adapter keeps "not found" until an addon loads
  end
  fresh(); clear()
  local db = A.DB.Get()

  -- absent: everything nil, probe still prints
  eq(MC.Installed(), false, "mc layout: not installed")
  eq(Co.Basis(db, item), nil, "mc layout: no cost when absent")
  eq(next(MC.Recipes()), nil, "mc layout: no recipes when absent")
  eq(MC.Probe()[1]:find("none loaded") ~= nil, true, "mc layout: probe reports no folder")

  -- folder detection by several names, both API forms
  for _, name in ipairs({ "Mastercraft", "MastercraftForever", "Mastercraft-Forever" }) do
    C_AddOns = { IsAddOnLoaded = function(n) return n == name end }
    eq(MC.Folder(), name, "mc layout: folder " .. name)
    eq(MC.Installed(), true, "mc layout: installed by folder " .. name)
  end
  C_AddOns = nil
  IsAddOnLoaded = function(n) return n == "Mastercraft-Forever" end
  eq(MC.Folder(), "Mastercraft-Forever", "mc layout: legacy IsAddOnLoaded")
  IsAddOnLoaded = function() error("boom") end
  eq(MC.Folder(), nil, "mc layout: erroring IsAddOnLoaded is survived")
  clear()

  -- global name scan
  for _, g in ipairs({ "MastercraftDB", "MastercraftData", "Mastercraft_DB", "MastercraftForeverDB" }) do
    clear(); _G[g] = { costs = { ["Realm-Alliance"] = { [100] = 55 } } }
    eq(select(1, MC.Global()), g, "mc layout: global " .. g)
    eq(Co.Basis(db, item), 55, "mc layout: cost via " .. g)
  end
  clear(); MastercraftFrame = { [0] = "userdata" }
  eq(MC.Global(), nil, "mc layout: frame-like global ignored"); MastercraftFrame = nil
  clear()

  -- cost shapes
  local function costWith(costs) clear(); MastercraftDB = { costs = costs }; return Co.Basis(db, item) end
  eq(costWith({ ["Realm-Alliance"] = { [100] = { c = 77 } } }), 77, "mc layout: {c} table")
  eq(costWith({ ["Realm-Alliance"] = { [100] = { price = 78 } } }), 78, "mc layout: {price} table")
  eq(costWith({ ["Realm-Alliance"] = { ["100"] = 79 } }), 79, "mc layout: string item key")
  eq(costWith({ ["us-pvp-Alliance"] = { [100] = { { q = 5, c = 190 }, { q = 10, c = 350 } } } }), 36, "mc layout: lot list")
  eq(costWith({ ["us-pvp-Alliance"] = { [100] = { q = 4, c = 100 } } }), 25, "mc layout: single lot")
  eq(costWith({ ["weird house key!"] = { [100] = 41 } }), 41, "mc layout: unknown house key is still tried")
  eq(costWith({ ["us-pvp-Horde"] = { [100] = 99 } }), nil, "mc layout: other faction house skipped")
  eq(costWith({ [100] = 33 }), 33, "mc layout: flat table keyed by item")
  eq(costWith({ houseA = { [100] = "x" }, houseB = { [100] = 12 } }), 12, "mc layout: later house used when first is garbage")
  clear(); MastercraftDB = { cost = { h = { [100] = 21 } } }
  eq(Co.Basis(db, item), 21, "mc layout: cost table named 'cost'")

  -- garbage never errors
  local garbage = {
    "text", 5, true, {}, { costs = "x" }, { costs = { h = "x" } }, { costs = { h = { [100] = { { q = "a", c = {} } } } } },
    { costs = { [1] = { [100] = -5 } } }, { recipes = { x = { { id = "a", output = {}, reagents = 4 } } } },
    { recipes = { [1] = { [2] = { [3] = { [4] = { [5] = { [6] = { id = 1, output = 2, reagents = { { 3, 4 } } } } } } } } } },
    { recipes = { { id = 1, output = 2, reagents = { "x", { itemID = "y" }, { 1 } } } } },
  }
  for i, g in ipairs(garbage) do
    clear(); MastercraftDB = g
    local ok1 = pcall(Co.Basis, db, item)
    local ok2 = pcall(MC.Recipes)
    local ok3 = pcall(MC.Probe)
    local ok4 = pcall(MC.Price, 100)
    eq(ok1 and ok2 and ok3 and ok4, true, "mc layout: garbage " .. i .. " does not error")
    eq(Co.Basis(db, item), nil, "mc layout: garbage " .. i .. " gives no cost")
  end
  clear(); MastercraftDB = { recipes = { { id = 1, output = 2, reagents = { "x", { itemID = "y" }, { 1 } } } } }
  eq(next(MC.Recipes()), nil, "mc layout: recipe with unusable reagents dropped")
  -- hostile global access: _G metatable that errors on unknown names must not break detection
  clear()
  local mt = getmetatable(_G)
  setmetatable(_G, { __index = function(_, k) if type(k) == "string" and k:sub(1, 11) == "Mastercraft" then error("strict") end end })
  eq(pcall(MC.Installed), true, "mc layout: strict _G does not error")
  setmetatable(_G, mt)

  -- recipe layouts
  clear(); MastercraftDB = { recipes = { ["Player-1"] = { Cooking = { list = {
    { id = 501, output = 600, outputQty = 2, name = "Stew", reagents = { { itemID = 700, qty = 3 } } },
    { id = 502, output = 601, learned = false, reagents = { { itemID = 700, qty = 1 } } },
  } } } } }
  local r = MC.Recipes()
  eq(r[501] and r[501].o, 600, "mc layout: nested list recipe"); eq(r[501] and r[501].p, "Cooking", "mc layout: profession from key")
  eq(r[502], nil, "mc layout: unlearned skipped")
  clear(); MastercraftDB = { recipes = { [900] = { output = 800, mats = { { 701, 2 }, { item = 702, quantity = 5 } }, name = "Flat" } } }
  eq(MC.Recipes()[900], nil, "mc layout: recipe without id field is not guessed")
  clear(); MastercraftData = { Recipes = { { recipeID = 910, outputItemID = 810, materials = { { 701, 2 }, { item = 702, quantity = 5 } }, qty = 3 } } }
  r = MC.Recipes()
  eq(r[910] and r[910].o, 810, "mc layout: alternate field names"); eq(r[910] and r[910].q, 3, "mc layout: alternate qty")
  eq(r[910] and r[910].r[2][2], 5, "mc layout: alternate reagent fields")

  -- probe prints shapes, never whole tables
  clear(); MastercraftDB = { costs = { ["us-pvp-Alliance"] = { [100] = { { q = 1, c = 5 } } } }, version = "2.1", recipes = {} }
  local lines = MC.Probe()
  local text = table.concat(lines, "\n")
  eq(text:find("global: MastercraftDB", 1, true) ~= nil, true, "mc layout: probe names global")
  eq(text:find("costs = table(1); first key us-pvp-Alliance (string) = table(1)", 1, true) ~= nil, true, "mc layout: probe shows key shapes")
  eq(text:find("version = string", 1, true) ~= nil, true, "mc layout: probe shows scalar")
  eq(text:find("c = 5", 1, true), nil, "mc layout: probe does not dump nested values")
  local big = {}
  for i = 1, 100 do big["k" .. i] = i end
  clear(); MastercraftDB = big
  eq(#MC.Probe() <= 35, true, "mc layout: probe caps key lines")

  -- switch off still hides everything
  clear(); MastercraftDB = { costs = { h = { [100] = 5 } } }
  db.settings.useMastercraft = false
  eq(Co.Basis(db, item), nil, "mc layout: switch off hides cost"); db.settings.useMastercraft = nil
  eq(Co.Basis(db, item), 5, "mc layout: switch on")
  clear()
end

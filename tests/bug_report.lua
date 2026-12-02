-- /ahl bug: the pure report builder (Core/BugReport.lua) and the error ring fed by the dispatch pcall (Core/Init.lua).
return function(A, eq, fresh, NOW)
  local BR = A.BugReport
  local env = { version = "1.2.3", build = "11.0.2 (55555)", locale = "enUS" }

  -- Content: version, build, schema and per-list counts are in the report.
  fresh()
  local db = A.DB.Get()
  db.sales[#db.sales + 1] = { t = NOW, char = "Arthas-Area52", itemName = "Silk Cloth", qty = 3, price = 123456 }
  db.sales[#db.sales + 1] = { t = NOW, char = "Arthas-Area52", itemName = "Silk Cloth", qty = 1, price = 5 }
  db.crafts[#db.crafts + 1] = { t = NOW, char = "Jaina-Proudmoore", recipeID = 1, itemID = 2, qty = 1 }
  local out = BR.Build(db, { version = env.version, build = env.build, locale = env.locale, log = {}, errors = {} })
  eq(out:find("Addon: 1.2.3", 1, true) ~= nil, true, "report carries the addon version")
  eq(out:find("Game: 11.0.2 (55555), locale enUS", 1, true) ~= nil, true, "report carries the build and locale")
  eq(out:find("Schema version: " .. tostring(db.version), 1, true) ~= nil, true, "report carries the schema version")
  eq(out:find("sales 2, purchases 0, failures 0, other 0, crafts 1, loot 0, sessions 0", 1, true) ~= nil, true,
    "report carries per-list record counts")

  -- Privacy: no character name, realm, gold amount or item name from the fixture appears in the report.
  for _, leak in ipairs({ "Arthas", "Area52", "Jaina", "Proudmoore", "123456", "Silk Cloth" }) do
    eq(out:find(leak, 1, true), nil, "report leaks " .. leak)
  end
  eq(out:find("No names, realms or gold amounts are included. Review before posting.", 1, true) ~= nil, true,
    "report carries the privacy header")

  -- Error ring: capped at 20 through the real dispatch pcall; paths reduced to file:line; Name-Realm hidden.
  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST", function() error("Interface\\AddOns\\ForeverAuctionatorLedger\\Source\\Ledger\\Foo.lua:42: boom", 0) end)
  for _ = 1, 25 do A.Events.Dispatch("AHL_BUG_TEST") end
  eq(#A.ErrorLog, 20, "error ring is capped at 20")
  local withErr = BR.Build(db, { version = "1.2.3", build = "b", locale = "enUS", log = {}, errors = A.ErrorLog })
  eq(withErr:find("Foo.lua:42: boom", 1, true) ~= nil, true, "error paths are reduced to file:line")
  eq(withErr:find("Interface", 1, true), nil, "error paths lose the directory")

  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST_NAME", function() error("Arthas-Area52 is missing", 0) end)
  A.Events.Dispatch("AHL_BUG_TEST_NAME")
  local named = BR.Build(db, { version = "1.2.3", build = "b", locale = "enUS", log = {}, errors = A.ErrorLog })
  eq(named:find("<char> is missing", 1, true) ~= nil, true, "Name-Realm in error text becomes <char>")
  eq(named:find("Arthas-Area52", 1, true), nil, "Name-Realm is not left in error text")
end

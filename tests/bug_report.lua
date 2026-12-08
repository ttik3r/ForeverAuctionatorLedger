-- /fal bug: the pure report builder (Core/BugReport.lua) and the error ring fed by the dispatch pcall (Core/Init.lua).
return function(A, eq, fresh, NOW)
  local BR = A.BugReport
  local env = { version = "1.2.3", build = "11.0.2 (55555)", locale = "enUS" }

  -- Content: version, build, schema and per-list counts are in the report.
  fresh()
  local db = A.DB.Get()
  db.sales[#db.sales + 1] = { t = NOW, char = "Arthas-Area52", itemName = "Silk Cloth", qty = 3, price = 123456 }
  db.sales[#db.sales + 1] = { t = NOW, char = "Arthas-Area52", itemName = "Silk Cloth", qty = 1, price = 5 }
  db.crafts[#db.crafts + 1] = { t = NOW, char = "Jaina-Proudmoore", recipeID = 1, itemID = 2, qty = 1 }
  local out = BR.Build(db, { version = env.version, build = env.build, locale = env.locale, errors = {} })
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

  -- Debug log is not part of the report: item names and amounts from A.debugLog never appear.
  local savedLog = A.debugLog
  A.debugLog = { "sale recorded: Silk Cloth 12g 34s" }
  local withLog = BR.Build(db, { version = "1.2.3", build = "b", locale = "enUS", errors = {} })
  A.debugLog = savedLog
  eq(withLog:find("Silk Cloth", 1, true), nil, "debug log item name is left out")
  eq(withLog:find("12g", 1, true), nil, "debug log gold amount is left out")
  eq(withLog:find("Debug log", 1, true), nil, "report has no debug log section")

  -- Error ring: capped at 20 through the real dispatch pcall; paths reduced to file:line; Name-Realm hidden.
  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST", function() error("Interface\\AddOns\\ForeverAuctionatorLedger\\Source\\Ledger\\Foo.lua:42: boom", 0) end)
  for _ = 1, 25 do A.Events.Dispatch("AHL_BUG_TEST") end
  eq(#A.ErrorLog, 20, "error ring is capped at 20")
  local withErr = BR.Build(db, { version = "1.2.3", build = "b", locale = "enUS", errors = A.ErrorLog })
  eq(withErr:find("Foo.lua:42: boom", 1, true) ~= nil, true, "error paths are reduced to file:line")
  eq(withErr:find("Interface", 1, true), nil, "error paths lose the directory")

  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST_NAME", function() error("Arthas-Area52 is missing", 0) end)
  A.Events.Dispatch("AHL_BUG_TEST_NAME")
  local named = BR.Build(db, { version = "1.2.3", build = "b", locale = "enUS", errors = A.ErrorLog })
  eq(named:find("<char> is missing", 1, true) ~= nil, true, "Name-Realm in error text becomes <char>")
  eq(named:find("Arthas-Area52", 1, true), nil, "Name-Realm is not left in error text")

  -- Error text with an item link, money amounts and a coin texture: all scrubbed.
  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST_MONEY", function()
    error("Interface\\AddOns\\ForeverAuctionatorLedger\\Source\\Ledger\\Foo.lua:7: |cffffffff|Hitem:1234|h[Silk Cloth]|h|r cost 12g 34s |TInterface\\MoneyFrame\\UI-GoldIcon:0|t", 0)
  end)
  A.Events.Dispatch("AHL_BUG_TEST_MONEY")
  local money = BR.Build(db, { version = "1.2.3", build = "b", locale = "enUS", errors = A.ErrorLog })
  eq(money:find("Foo.lua:7", 1, true) ~= nil, true, "scrubbed error keeps file:line")
  eq(money:find("<item>", 1, true) ~= nil, true, "item link in error text becomes <item>")
  eq(money:find("<money>", 1, true) ~= nil, true, "money amounts in error text become <money>")
  for _, leak in ipairs({ "Silk Cloth", "12g", "34s", "UI-GoldIcon", "|H", "|T" }) do
    eq(money:find(leak, 1, true), nil, "error text leaks " .. leak)
  end
end

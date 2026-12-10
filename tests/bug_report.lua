-- /fal bug: the pure report builder (Core/BugReport.lua) and the error ring fed by the dispatch pcall (Core/Init.lua).
return function(A, eq, fresh, NOW)
  local BR = A.BugReport
  local function has(s, part) return s:find(part, 1, true) ~= nil end
  local function decode(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
  local function param(url, key) return decode(url:match("[?&]" .. key .. "=([^&]*)") or "") end
  local function build(db, env)
    env = env or {}
    env.version = env.version or "1.2.3"
    env.build = env.build or "11.0.2 (55555)"
    env.locale = env.locale or "enUS"
    env.errors = env.errors or {}
    env.now = env.now or NOW
    return BR.Build(db, env)
  end

  -- Content: version, build, schema and per-list counts are in the report.
  fresh()
  local db = A.DB.Get()
  db.sales[#db.sales + 1] = { t = NOW, char = "Arthas-Area52", itemName = "Silk Cloth", qty = 3, price = 123456 }
  db.sales[#db.sales + 1] = { t = NOW, char = "Arthas-Area52", itemName = "Silk Cloth", qty = 1, price = 5 }
  db.crafts[#db.crafts + 1] = { t = NOW, char = "Jaina-Proudmoore", recipeID = 1, itemID = 2, qty = 1 }
  local r = build(db)
  eq(has(r.text, "Addon 1.2.3"), true, "report carries the addon version")
  eq(has(r.text, "Game 11.0.2 (55555) enUS"), true, "report carries the build and locale")
  eq(has(r.text, "Schema " .. tostring(db.version)), true, "report carries the schema version")
  eq(has(r.text, "sales 2, purchases 0, failures 0, other 0, crafts 1, loot 0, sessions 0"), true,
    "report carries per-list record counts")
  eq(has(r.text, "Area: general | Problem: Other"), true, "no picks read as area general, problem other")

  -- Privacy: no character name, realm, gold amount or item name from the fixture appears in any shape.
  for _, shape in ipairs({ "text", "discord", "url" }) do
    local s = shape == "url" and decode(r.url) or r[shape]
    for _, leak in ipairs({ "Arthas", "Area52", "Jaina", "Proudmoore", "123456", "Silk Cloth" }) do
      eq(s:find(leak, 1, true), nil, shape .. " leaks " .. leak)
    end
  end
  eq(has(r.text, "No names, realms or gold amounts are included. Review before posting."), true,
    "report carries the privacy header")

  -- Debug log is not part of the report: item names and amounts from A.debugLog never appear.
  local savedLog = A.debugLog
  A.debugLog = { "sale recorded: Silk Cloth 12g 34s" }
  local withLog = build(db).text
  A.debugLog = savedLog
  eq(withLog:find("Silk Cloth", 1, true), nil, "debug log item name is left out")
  eq(withLog:find("12g", 1, true), nil, "debug log gold amount is left out")

  -- Error ring: capped at 20 through the real dispatch pcall; paths reduced to file:line; repeats grouped.
  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST", function() error("Interface\\AddOns\\ForeverAuctionatorLedger\\Source\\Ledger\\Foo.lua:42: boom", 0) end)
  for _ = 1, 25 do A.Events.Dispatch("AHL_BUG_TEST") end
  eq(#A.ErrorLog, 20, "error ring is capped at 20")
  local withErr = build(db, { errors = A.ErrorLog }).text
  eq(has(withErr, "Foo.lua:42: boom (x20"), true, "the same error 20 times is one line with its count")
  eq(withErr:find("Interface", 1, true), nil, "error paths lose the directory")
  eq(has(withErr, "Errors (1 kinds):"), true, "the error header counts kinds")

  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST_NAME", function() error("Arthas-Area52 is missing", 0) end)
  A.Events.Dispatch("AHL_BUG_TEST_NAME")
  local named = build(db, { errors = A.ErrorLog }).text
  eq(has(named, "<char> is missing"), true, "Name-Realm in error text becomes <char>")
  eq(named:find("Arthas-Area52", 1, true), nil, "Name-Realm is not left in error text")

  -- Error text with an item link, money amounts and a coin texture: all scrubbed.
  A.ErrorLog = {}
  A.Events.Register("AHL_BUG_TEST_MONEY", function()
    error("Interface\\AddOns\\ForeverAuctionatorLedger\\Source\\Ledger\\Foo.lua:7: |cffffffff|Hitem:1234|h[Silk Cloth]|h|r cost 12g 34s |TInterface\\MoneyFrame\\UI-GoldIcon:0|t", 0)
  end)
  A.Events.Dispatch("AHL_BUG_TEST_MONEY")
  local money = build(db, { errors = A.ErrorLog })
  for _, s in ipairs({ money.text, money.discord, decode(money.url) }) do
    eq(has(s, "Foo.lua:7"), true, "scrubbed error keeps file:line")
    eq(has(s, "<item>") and has(s, "<money>"), true, "item link and money become <item> and <money>")
    for _, leak in ipairs({ "Silk Cloth", "12g", "34s", "UI-GoldIcon", "|H", "|T" }) do
      eq(s:find(leak, 1, true), nil, "error text leaks " .. leak)
    end
  end
  A.ErrorLog = {}

  -- The picked area adds its facts; gold settings say only "set", never the amount.
  db.settings.sniperReserve = 5000000
  db.sniper = { { itemID = 1 }, { itemID = 2 }, { itemID = 3 } }
  local sn = build(db, { area = "sniper", problem = "nothing" })
  eq(has(sn.text, "Area: sniper | Problem: Does nothing"), true, "the picks are in the report")
  eq(has(sn.text, "sniper: module on"), true, "the Sniper area adds its facts")
  eq(has(sn.text, "list 3"), true, "the Sniper facts count the snipe list")
  eq(has(sn.text, "reserve set"), true, "a gold setting reads set")
  eq(sn.text:find("5000000", 1, true) or sn.text:find("500g", 1, true), nil, "the reserve amount is left out")
  eq(has(sn.text, "Does nothing: in combat"), true, "the problem adds its own facts")
  db.settings.sniperReserve = nil
  -- A module that is off says so, in its facts and in the modules-off line.
  A.Modules.Set("crates", false)
  local cr = build(db, { area = "crates" }).text
  eq(has(cr, "crates: module off"), true, "an off module's facts say it is off")
  eq(has(cr, "Modules off: crates"), true, "the modules-off line names it")
  A.Modules.Set("crates", true)
  -- Every area builds without a failed fact on a fresh save.
  for _, a in ipairs(BR.Areas()) do
    for _, p in ipairs(BR.PROBLEMS) do
      local out = build(db, { area = a.key, problem = p.key })
      eq(out.text:find("failed:", 1, true), nil, "facts fail for area " .. a.key .. ", problem " .. p.key)
    end
  end

  -- The open page presets the area.
  eq(BR.AreaFor("goldmaking", "snipe"), "sniper", "the Sniper tool is the sniper area")
  eq(BR.AreaFor("goldmaking", "plan"), "plan", "Plan is the plan area")
  eq(BR.AreaFor("goldmaking", "de"), "disenchant", "the Disenchant tool is the disenchant area")
  eq(BR.AreaFor("bags"), "bags", "the Bags page is the bags area")
  eq(BR.AreaFor("activity"), "activity", "Activity is the activity area")
  eq(BR.AreaFor("help"), "general", "Help has no area")
  eq(BR.AreaFor(nil), "general", "no window has no area")

  -- What the player types: one line, a linked item kept as its name and ID, capped.
  local typed = build(db, { area = "market", problem = "wrong",
    text = "Price for |cff1eff00|Hitem:2589::::::::60:::::|h[Linen Cloth]|h|r\nis 0" })
  eq(has(typed.text, "What happened: Price for [Linen Cloth] (item 2589) is 0"), true, "a linked item reads as name and ID")
  eq(typed.title, "[market] Wrong number: Price for [Linen Cloth] (item 2589) is 0", "the issue title holds area, problem and words")
  local long = build(db, { text = string.rep("x", 1000) })
  eq(has(long.text, string.rep("x", BR.TEXT_MAX) .. "..."), true, "typed text is capped")

  -- Discord: one line, under the message limit, with the picks and facts.
  eq(typed.discord:find("\n", 1, true), nil, "the Discord text is one line")
  eq(#typed.discord <= BR.DISCORD_MAX, true, "the Discord line fits a message")
  eq(has(typed.discord, "Area: market | Problem: Wrong number"), true, "the Discord line has the picks")
  eq(has(typed.discord, "Addon 1.2.3"), true, "the Discord line has the version")

  -- GitHub: the issue form's fields filled in, under the length GitHub takes.
  local url = typed.url
  eq(url:sub(1, #BR.ISSUE_URL), BR.ISSUE_URL, "the link opens the bug report form")
  eq(param(url, "title"), typed.title, "the link fills the title")
  eq(param(url, "version"), "1.2.3", "the link fills the version")
  eq(param(url, "steps"), "Price for [Linen Cloth] (item 2589) is 0", "the link fills what happened")
  eq(has(param(url, "report"), "Area: market | Problem: Wrong number"), true, "the link fills the report")
  eq(has(param(url, "report"), "\nAddon 1.2.3"), true, "the report keeps one fact per line")
  eq(url:find("[^%w%-%._~%%:/?&=]"), nil, "the link has no unescaped characters")
  -- A long report: errors and facts are cut until the link fits.
  local errs = {}
  for i = 1, 20 do errs[i] = { t = NOW, event = "E", msg = "Foo.lua:" .. i .. ": " .. string.rep("long error text ", 14) } end
  local big = build(db, { area = "tooltip", problem = "slow", text = string.rep("words ", 50), errors = errs })
  eq(#big.url <= BR.URL_MAX, true, "a long report's link fits (" .. #big.url .. ")")
  eq(has(param(big.url, "report"), "Area: tooltip"), true, "the cut link keeps the picks")
  eq(has(big.text, "Errors (20 kinds):"), true, "the dialog text keeps every error kind count")
  eq(select(2, big.text:gsub("\n  Foo%.lua", "")), BR.ERROR_KINDS, "the dialog text lists the newest kinds only")
end

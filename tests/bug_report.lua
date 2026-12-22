-- /fal bug: the pure report builder (Core/BugReport.lua) and the error ring fed by the dispatch pcall (Core/Init.lua).
return function(A, eq, fresh, NOW)
  local BR = A.BugReport
  local function has(s, part) return s:find(part, 1, true) ~= nil end
  local function decode(s) return (s:gsub("%%(%x%x)", function(h) return string.char(tonumber(h, 16)) end)) end
  local function param(url, key) return decode(url:match("[?&]" .. key .. "=([^&]*)") or "") end
  -- True when s is well-formed UTF-8 (no cut character, no stray continuation byte).
  local function utf8ok(s)
    local i, n = 1, #s
    while i <= n do
      local c = s:byte(i)
      local len = c < 0x80 and 1 or (c >= 0xC2 and c <= 0xDF) and 2 or (c >= 0xE0 and c <= 0xEF) and 3
        or (c >= 0xF0 and c <= 0xF4) and 4 or nil
      if not len or i + len - 1 > n then return false end
      for j = i + 1, i + len - 1 do
        local b = s:byte(j)
        if b < 0x80 or b > 0xBF then return false end
      end
      i = i + len
    end
    return true
  end
  -- Names, realms, gold and item names of the fixture below: none may reach the text, the Discord line or the link.
  local LEAKS = { "Arthas", "Area52", "Jaina", "Proudmoore", "Thrall", "Durotan", "Sylvanas", "Undercity", "123456",
    "Silk Cloth" }
  local function noLeaks(r, what)
    for _, shape in ipairs({ "text", "discord", "url" }) do
      local s = shape == "url" and decode(r.url) or r[shape]
      for _, leak in ipairs(LEAKS) do eq(s:find(leak, 1, true), nil, what .. ": " .. shape .. " leaks " .. leak) end
    end
  end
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
  -- Character-keyed tables: a fact that lists their keys instead of counting them would leak the names.
  db.inv = db.inv or {}
  db.inv["Thrall-Durotan"] = { t = { bags = NOW }, bags = { [2589] = 5 }, free = 3 }
  db.settings.ignoredChars = { ["Sylvanas-Undercity"] = true }
  local r = build(db)
  eq(has(r.text, "Addon 1.2.3"), true, "report carries the addon version")
  eq(has(r.text, "Game 11.0.2 (55555) enUS"), true, "report carries the build and locale")
  eq(has(r.text, "Schema " .. tostring(db.version)), true, "report carries the schema version")
  eq(has(r.text, "sales 2, purchases 0, failures 0, other 0, crafts 1, loot 0, sessions 0"), true,
    "report carries per-list record counts")
  eq(has(r.text, "Area: general | Problem: Other"), true, "no picks read as area general, problem other")

  -- Privacy: no character name, realm, gold amount or item name from the fixture appears in any shape.
  noLeaks(r, "no picks")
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
  -- Vendor gear rows follow VendorDeals.GearOn: off on a fresh save, on only once the setting is true.
  eq(has(build(db, { area = "vendor" }).text, "gear off"), true, "vendor gear rows read off by default")
  db.settings.vendorGear = true
  eq(has(build(db, { area = "vendor" }).text, "gear on"), true, "vendor gear rows read on once turned on")
  db.settings.vendorGear = nil
  -- Every area and problem builds without a failed fact on a fresh save, and leaks nothing.
  for _, a in ipairs(BR.Areas()) do
    for _, p in ipairs(BR.PROBLEMS) do
      local out = build(db, { area = a.key, problem = p.key })
      eq(out.text:find("failed:", 1, true), nil, "facts fail for area " .. a.key .. ", problem " .. p.key)
      noLeaks(out, a.key .. "/" .. p.key)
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
  -- Characters with a meaning in a link are escaped: the typed text comes back whole and adds no field.
  local marks = build(db, { text = "Bought 5 & sold 3 #2 + tax = 0 100%" })
  eq(param(marks.url, "steps"), "Bought 5 & sold 3 #2 + tax = 0 100%", "& # + = % in the typed text survive the link")
  eq(marks.url:find("[#+ ]"), nil, "the link has no raw # + or space")
  eq(select(2, marks.url:gsub("&", "")), 4, "the link has exactly the title, version, steps and report fields")
  -- A long report: the generic lines go first, then errors, and the picked area's facts stay.
  local errs = {}
  for i = 1, 20 do errs[i] = { t = NOW, event = "E", msg = "Foo.lua:" .. i .. ": " .. string.rep("\229\148\174", 80) } end
  local big = build(db, { area = "tooltip", problem = "slow", text = string.rep("words ", 50), errors = errs })
  eq(#big.url <= BR.URL_MAX, true, "a long report's link fits (" .. #big.url .. ")")
  local bigReport = param(big.url, "report")
  eq(has(bigReport, "Area: tooltip"), true, "the cut link keeps the picks")
  eq(has(bigReport, "\ntooltip: "), true, "the cut link keeps the picked area's facts")
  eq(has(bigReport, "\nSlow: "), true, "the cut link keeps the problem's facts")
  eq(has(bigReport, "Look: ") or has(bigReport, "Records: "), false, "the cut link drops the generic lines first")
  eq(has(big.text, "Errors (20 kinds):"), true, "the dialog text keeps every error kind count")
  eq(select(2, big.text:gsub("\n  Foo%.lua", "")), BR.ERROR_KINDS, "the dialog text lists the newest kinds only")

  -- Cuts never split a UTF-8 character.
  eq(BR.Cut("a\208\191\209\128", 2), "a", "a cut inside a 2-byte character backs up before it")
  eq(BR.Cut("a\229\148\174", 3), "a", "a cut inside a 3-byte character backs up before it")
  eq(BR.Cut("\229\148\174\229\148\174", 3), "\229\148\174", "a cut at a character's end keeps it")
  eq(BR.Cut("abcdef", 4), "abcd", "ASCII cuts at the byte")
  eq(BR.Cut("abc", 10), "abc", "a short text is not cut")
  -- Russian and Chinese typed text and errors, long enough for every cap: the title (70), the typed text (300), an
  -- error (240), the Discord line (1900) and the link. The prefixes put the title and typed-text caps inside a
  -- character (asserted first, so the case keeps testing what it says).
  local ru = "x" .. string.rep("\208\191\209\128\208\190\208\180\208\176\208\182\208\176", 40) -- "продажа"
  local zh = "xy" .. string.rep("\229\148\174\229\135\186\230\178\161\232\174\176\229\189\149", 40) -- "售出没记录"
  for name, said in pairs({ ruRU = ru, zhCN = zh }) do
    eq(utf8ok(said:sub(1, 70)) or utf8ok(said:sub(1, BR.TEXT_MAX)), false, name .. ": a byte cut would split a character")
    local errsU = {}
    for i = 1, 6 do errsU[i] = { t = NOW, event = "E", msg = "Foo.lua:" .. i .. ": " .. zh } end
    local addons = {}
    for i = 1, 40 do addons[i] = "SomeAddon" .. i .. " 1.0" end
    local u = build(db, { area = "sniper", problem = "error", text = said, errors = errsU, addons = addons })
    eq(#u.discord <= BR.DISCORD_MAX, true, name .. ": the Discord line fits")
    eq(#u.url <= BR.URL_MAX, true, name .. ": the link fits")
    for what, s in pairs({ text = u.text, discord = u.discord, title = u.title, steps = param(u.url, "steps"),
      report = param(u.url, "report"), error = param(u.url, "error"), urltitle = param(u.url, "title") }) do
      eq(utf8ok(s), true, name .. ": the " .. what .. " is valid UTF-8")
    end
    eq(u.discord:sub(-3), "...", name .. ": the Discord line was cut")
  end

  -- FAL-648: the Forever auction, mail, bag and UI addons are named with their version when loaded, by their real
  -- folder names (each checked from its CurseForge zip); one not loaded is left out.
  local addons0, loaded0, meta0 = C_AddOns, IsAddOnLoaded, GetAddOnMetadata
  local FOREVER = { "AuctionMaster", "Mastercraft", "Midas", "AHledger", "GoldCap", "Craftonomics", "ForeverTrading",
    "AuctionCharts", "BagSync", "BetterBags_Forever", "Blackthornes_UI" }
  local on = {}
  for _, n in ipairs(FOREVER) do on[n] = true end
  on.Midas = nil
  C_AddOns, IsAddOnLoaded = nil, function(n) return on[n] == true end
  GetAddOnMetadata = function(n, field) return field == "Version" and "v-" .. n or nil end
  local okEnv, env = pcall(BR.Env)
  C_AddOns, IsAddOnLoaded, GetAddOnMetadata = addons0, loaded0, meta0
  eq(okEnv, true, "Env builds with the Forever addons loaded")
  local listed = {}
  for _, line in ipairs(okEnv and env.addons or {}) do listed[line] = true end
  for _, n in ipairs(FOREVER) do
    eq(listed[n .. " v-" .. n] == true, on[n] == true, "Env names " .. n .. " only when it is loaded")
  end
end

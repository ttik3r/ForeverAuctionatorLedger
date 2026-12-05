-- Tests for Core/Setup.lua (AHL-189): the first-run setup's steps, answers, Skip and Finish, the import run, copying
-- another profile's settings, and Journalator's dry run. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local Setup, P, MH, J, Mode = A.Setup, A.Profiles, A.MailHelper, A.JImport, A.Mode
  local print0, said = A.Print, {}
  A.Print = function(msg) said[#said + 1] = tostring(msg) end
  local function steps() return table.concat(Setup.Steps(), ",") end
  local function legacyLogs()
    return { Invoices = { { invoiceType = "seller", itemName = "Tin Ore", count = 10, value = 1000, deposit = 20,
      consignment = 50, time = NOW - 5000, playerName = "Buyer",
      source = { character = "Jandro", realm = "Realm", faction = "Alliance" } } } }
  end

  -- ## Steps: Alts only when the ledger knows another character on the realm
  fresh()
  local db = AHLEDGER_DB
  eq(steps(), "mode,addons,start", "no alts and no import source: Alts and Data are left out")
  db.gold = db.gold or {}
  db.gold["Ann-Realm"] = {}
  eq(steps(), "mode,alts,addons,start", "an alt: the Alts step is in")
  eq(Setup.First(), true, "one profile: first run")

  -- ## answers apply at once
  Setup.SetAlt(1, "Ann")
  eq(db.settings.mailRoutes[1].alt, "Ann", "the AH alt is the mail helper's route 1")
  local st = Setup.NewState()
  eq(st.answered[1], true, "an alt already set counts as answered")
  eq(st.answered[2], false, "an empty route is open")
  eq(st.answered.mode, false, "a fresh profile has no mode answer")
  Setup.SetAlt(1, nil)
  eq(MH.Alt(1), nil, "Not yet clears the route")
  Setup.SetMode(true)
  eq(Mode.Pro(), true, "the Goblinomics card turns Goblinomics on")
  Setup.SetMastercraft(false)
  eq(db.settings.useMastercraft, false, "Mastercraft off is saved")
  Setup.SetMastercraft(true)
  eq(db.settings.useMastercraft, nil, "Mastercraft on is the default")

  -- ## Use the usual: defaults only for what is still open
  fresh()
  db = AHLEDGER_DB
  db.gold = { ["Ann-Realm"] = {} }
  Setup.SetAlt(2, "Ann")
  st = Setup.NewState()
  db.settings.useMastercraft = false
  Setup.Usual(st)
  eq(Mode.Pro(), false, "usual: Ledger mode")
  eq(db.settings.goblinomics, false, "usual: the mode is answered")
  eq(MH.Alt(2), "Ann", "usual: an answered alt stays")
  eq(MH.Alt(1), nil, "usual: an open alt row is no alt")
  eq(db.settings.useMastercraft, false, "usual: Mastercraft turned off stays off")
  eq(st.imports.journalator, false, "usual: no Journalator import without Journalator")
  eq(st.imports.posting, false, "usual: no posting import without Auctionator's history")
  st = Setup.NewState()
  Setup.SetMode(true)
  st.answered.mode, st.seen.addons = true, true
  Setup.SetMastercraft(false)
  Setup.Usual(st)
  eq(Mode.Pro(), true, "usual: a picked mode stays")
  eq(db.settings.useMastercraft, false, "usual: a seen Add-ons step keeps its answer")

  -- ## Skip and Finish
  fresh()
  db = AHLEDGER_DB
  said = {}
  Setup.Skip()
  eq(db.settings.setupDone, true, "Skip sets the profile up")
  eq(said[1] ~= nil and said[1]:find("/ahl setup", 1, true) ~= nil, true, "Skip says how to open setup again")

  fresh()
  db = AHLEDGER_DB
  local ran, lines, finished = {}, {}, 0
  local function fake(key, stats)
    return { key = key, label = key, run = function(done) ran[#ran + 1] = key; done(stats) end,
      summary = function(s) return s.n .. " added" end }
  end
  Setup.Finish({ fake("one", { n = 3 }), fake("two", nil), fake("three", { n = 1 }) },
    function(i, line) lines[#lines + 1] = i .. " " .. line end, function() finished = finished + 1 end)
  eq(db.settings.setupDone, true, "Finish sets the profile up")
  eq(table.concat(ran, ","), "one,two,three", "imports run in order")
  eq(table.concat(lines, "|"), "1 one: importing...|1 one: 3 added|2 two: importing...|2 two: stopped, see chat|3 three: importing...|3 three: 1 added",
    "each import reports its start and its counts, or that it stopped")
  eq(finished, 1, "done once after the last import")
  fresh()
  Setup.Finish({}, nil, function() finished = finished + 1 end)
  eq(finished, 2, "Finish without imports is done at once")
  eq(AHLEDGER_DB.settings.setupDone, true, "Finish without imports sets the profile up")

  -- ## Journalator: the dry run counts without importing; the import list and its line
  fresh()
  db = AHLEDGER_DB
  JOURNALATOR_ARCHIVE, JOURNALATOR_LOGS = nil, legacyLogs()
  local got
  local safety0, safetyCalls = A.DB.Safety, 0
  A.DB.Safety = function(...) safetyCalls = safetyCalls + 1; if safety0 then return safety0(...) end end
  local before = A.DB.Counts(db).total
  J.Preview(function(stats) got = stats end)
  A.DB.Safety = safety0
  eq(got and got.sales, 1, "preview: counts the sale")
  eq(Setup.NewRecords(got), 1, "preview: one new record")
  eq(#db.sales, 0, "preview: adds nothing")
  eq(A.DB.Counts(db).total, before, "preview: the records are untouched")
  eq(safetyCalls, 0, "preview: no safety copy")
  st = Setup.NewState()
  eq(#Setup.ImportList(st), 0, "import list: nothing before the Data step offers it")
  Setup.ImportDefaults(st)
  st.imports.posting = false
  local list = Setup.ImportList(st)
  eq(#list == 1 and list[1].key, "journalator", "import list: Journalator when it is there")
  lines = {}
  Setup.Finish(list, function(_, line) lines[#lines + 1] = line end)
  eq(lines[2], "Journalator: 1 sale, 0 purchases, 0 postings, 0 failed auctions added", "Journalator's line after the import")
  eq(#db.sales, 1, "Finish imported the sale")
  got = nil
  J.Preview(function(stats) got = stats end)
  eq(Setup.NewRecords(got), 0, "preview after the import: nothing new")
  eq(got.dup > 0, true, "preview after the import: already imported")
  st.imports.journalator = false
  eq(#Setup.ImportList(st), 0, "import list: a switched-off import is left out")
  JOURNALATOR_LOGS = nil
  local called, result = false, "unset"
  J.Run(function(stats) called, result = true, stats end)
  eq(called and result, nil, "J.Run calls back with nil when it cannot run")
  eq(J.running, false, "a refused run is not running")
  got = "unset"
  J.Preview(function(stats) got = stats end)
  eq(got, nil, "preview without Journalator: nil")

  -- ## AHL-181 (one-time import prompt, folded into the Data step): the step shows only with an import source,
  -- setup shows once, and the imports are the same calls Settings makes
  do
    local JA, APA, APR, JR, status0 = J.Available, A.AuctionatorPosts.Available, A.AuctionatorPosts.Run, J.Run, A.Settings.AddonStatus
    local postCount0 = Setup.PostingCount
    -- (a) a fresh save with a source: the Data step is in
    fresh()
    JOURNALATOR_ARCHIVE, JOURNALATOR_LOGS = nil, legacyLogs()
    eq(steps(), "mode,addons,data,start", "AHL-181 (a): Journalator: the Data step is in")
    JOURNALATOR_LOGS = nil
    Setup.PostingCount = function() return 3 end
    eq(steps(), "mode,addons,data,start", "AHL-181 (a): posts to import: the Data step is in")
    Setup.PostingCount = function() return 0 end
    eq(steps(), "mode,addons,start", "AHL-181 (a): no posts left to import: no Data step")
    A.Settings.AddonStatus = function(name) return name == "TradeSkillMaster" and "installed" or "missing" end
    eq(steps(), "mode,addons,data,start", "AHL-181 (a): TSM installed: the Data step is in")
    A.Settings.AddonStatus = status0
    Setup.PostingCount = postCount0

    -- (b) shown once: after Finish or Skip, CheckSetup does not open it again
    local opened, open0 = 0, A.UI.OpenSetup
    A.UI.OpenSetup = function() opened = opened + 1 end
    fresh()
    P.CheckSetup()
    eq(opened, 1, "AHL-181 (b): a fresh profile opens setup")
    Setup.Finish({})
    P.CheckSetup()
    eq(opened, 1, "AHL-181 (b): not again after Finish")
    fresh()
    Setup.Skip()
    P.CheckSetup()
    eq(opened, 1, "AHL-181 (b): not again after Skip")
    A.UI.OpenSetup = open0

    -- (c) no source: no Data step, and Finish (directly or after Use the usual) runs no import
    local calls = {}
    J.Run = function(done) calls[#calls + 1] = "journalator"; if done then done({ sales = 0, purchases = 0, postings = 0, failures = 0 }) end end
    A.AuctionatorPosts.Run = function(done) calls[#calls + 1] = "posting"; if done then done({ postings = 0 }) end end
    fresh()
    JOURNALATOR_ARCHIVE, JOURNALATOR_LOGS = nil, nil
    eq(steps(), "mode,addons,start", "AHL-181 (c): no source: no Data step")
    st = Setup.NewState()
    Setup.Finish(Setup.ImportList(st))
    st = Setup.NewState()
    Setup.Usual(st)
    Setup.Finish(Setup.ImportList(st))
    eq(#calls, 0, "AHL-181 (c): no source: no import runs")

    -- (d) imports on: reaching the Data step or Use the usual runs nothing; Finish calls the Settings import
    -- functions, in order
    fresh()
    J.Available = function() return true end
    A.AuctionatorPosts.Available = function() return true end
    Setup.PostingCount = function() return 3 end
    st = Setup.NewState()
    Setup.ImportDefaults(st) -- what reaching the Data step does
    Setup.Usual(st)
    eq(st.imports.journalator and st.imports.posting, true, "AHL-181 (d): both imports are on")
    eq(#calls, 0, "AHL-181 (d): the Data step and Use the usual import nothing before Start")
    Setup.PostingCount = postCount0
    lines = {}
    Setup.Finish(Setup.ImportList(st), function(_, line) lines[#lines + 1] = line end)
    eq(table.concat(calls, ","), "journalator,posting", "AHL-181 (d): A.JImport.Run then A.AuctionatorPosts.Run")
    eq(lines[4], "Posting history: 0 posts added", "AHL-181 (d): each import reports its line")
    A.AuctionatorPosts.Run, J.Run = APR, JR

    -- an import that is already running when Start is pressed: setup still finishes
    local AP = A.AuctionatorPosts
    local result, finished2 = "unset", false
    AP.running = true
    AP.Run(function(stats) result = stats end)
    eq(result, nil, "AuctionatorPosts.Run calls back with nil while it is already running")
    lines = {}
    Setup.Finish({ Setup.IMPORTS[2] }, function(_, line) lines[#lines + 1] = line end, function() finished2 = true end)
    eq(finished2, true, "setup finishes when the posting import is already running")
    eq(lines[2], "Posting history: stopped, see chat", "the refused import says it stopped")
    AP.running = false
    AP.Available = function() return nil, "No Auctionator posting history." end
    result = "unset"
    AP.Run(function(stats) result = stats end)
    eq(result, nil, "AuctionatorPosts.Run calls back with nil when it cannot run")
    J.Available, AP.Available = JA, APA
  end

  -- ## Copy another profile's settings
  fresh()
  db = AHLEDGER_DB
  local s = db.settings
  eq(P.Create("Main", "blank"), true, "create the source profile")
  eq(Setup.First(), false, "two profiles: not the first run")
  db.profiles.Main.skin, db.profiles.Main.goblinomics, db.profiles.Main.watchGroups = "terminal", true, { { name = "Ore" } }
  s.skin, s.settingsSection, s.setupDone = "stone", "data", nil
  eq(Setup.CopyFrom("main"), true, "copy from another profile, any case")
  eq(s.skin, "terminal", "copy: the values come over")
  eq(Mode.Pro(), true, "copy: the mode follows")
  eq(s.settingsSection, "data", "copy: account-wide keys stay")
  eq(P.Active(), "Default", "copy: the profile keeps its name")
  eq(s.setupDone, true, "copy: the profile counts as set up")
  s.watchGroups[1].name = "Changed"
  eq(db.profiles.Main.watchGroups[1].name, "Ore", "copy: the source is not shared")
  local ok, why = Setup.CopyFrom("Nope")
  eq(ok, nil, "copy: an unknown profile is refused")
  eq(type(why), "string", "copy: with a reason")
  ok = P.CopyFrom("Default")
  eq(ok, nil, "copy: the active profile is refused")
  Mode.Set(false)

  A.Print = print0
end

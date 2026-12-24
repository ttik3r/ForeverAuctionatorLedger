-- Tests for the rename to Auctionator Goblin (AGB-709): a player's save under the old addon's names (AHLEDGER_*, written
-- to ForeverAuctionatorLedger.lua) moves to AGB_* at the first login, the stub folder carries it, key bindings move
-- to the new commands, and no old global is kept (clean cut). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local VERSION = A.DB.VERSION

  local function sale(id, gross)
    return { id = id, item = "Tin Ore", itemID = 2771, qty = 1, gross = gross, cut = 5, char = "Hero-Normal",
      house = "Normal-Alliance", ah = "faction", t = NOW - 3600 }
  end
  local function clear()
    AGB_DB, AGB_META, AGB_BAK = nil, nil, nil
    AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK = nil, nil, nil
  end
  -- The client's load: the saved variables are set, then ADDON_LOADED fires (installers left out: they ran at boot).
  local function load()
    local installers = A.installers
    A.installers = {}
    A.Events.Dispatch("ADDON_LOADED", A.name)
    A.installers = installers
  end
  local function tocOf(path)
    local f = assert(io.open(path))
    local s = f:read("*a")
    f:close()
    return s
  end

  -- ## the .toc files
  local toc = tocOf("AuctionatorGoblin/AuctionatorGoblin.toc")
  eq(toc:match("\n## SavedVariables: ([^\r\n]*)"), "AGB_DB, AGB_META, AGB_BAK", "the main .toc lists the AGB_ saves only")
  eq(toc:match("\n## OptionalDeps: ([^\r\n]*)"):find("ForeverAuctionatorLedger", 1, true) ~= nil, true,
    "the stub is an optional dependency, so it loads first and its saves are set")
  local files = {}
  for line in toc:gmatch("[^\r\n]+") do local f = line:match("^(Source/.-%.lua)%s*$"); if f then files[#files + 1] = f end end
  eq(files[1], "Source/Core/Init.lua", "Init.lua loads first")
  eq(files[2], "Source/Core/Rename.lua", "Rename.lua loads right after it, before DB.Init runs at ADDON_LOADED")
  local stub = tocOf("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc")
  eq(stub:match("\n## SavedVariables: ([^\r\n]*)"), "AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK",
    "the stub lists exactly the old saves")
  eq(stub:match("\n## Interface: ([^\r\n]*)"), toc:match("\n## Interface: ([^\r\n]*)"), "same Interface as the main .toc")
  local code = false
  for line in stub:gmatch("[^\r\n]+") do if not line:match("^#") and line:match("%S") then code = true end end
  eq(code, false, "the stub .toc lists no code files")

  -- ## a save from the old addon moves to the new names: the same tables, the old names emptied
  clear()
  AHLEDGER_DB = { version = VERSION, nextId = 2, sales = { sale(1, 700) }, settings = { skin = "stone" } }
  AHLEDGER_META = { t = NOW - 7200, counts = { total = 1, sales = 1 }, version = VERSION }
  AHLEDGER_BAK = { prev = { t = NOW - 7200, reason = "login", counts = { total = 1 }, data = { sales = { sale(1, 650) } } } }
  local oldDB, oldMeta, oldBak = AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK
  load()
  eq(A.DB.ready, true, "the ledger is ready")
  eq(AGB_DB, oldDB, "AGB_DB is the old table itself, no copy")
  eq(A.DB.Get(), oldDB, "and the ledger runs on it")
  eq(AGB_BAK, oldBak, "AGB_BAK is the old backup table")
  eq(AGB_META ~= nil and AGB_META ~= oldMeta, true, "AGB_META is written by DB.Init as ever") -- DB.Init replaces the meta table
  eq(AGB_DB.sales[1].gross, 700, "with its sale")
  eq(AGB_DB.settings.skin, "stone", "and the settings")
  eq(AHLEDGER_DB == nil and AHLEDGER_META == nil and AHLEDGER_BAK == nil, true,
    "the old names are nil, so the stub's save file is written empty (the data is stored once)")

  -- ## the move runs once: a second load with the old names empty changes nothing
  local before = AGB_DB
  load()
  eq(AGB_DB, before, "the next login keeps the AGB_ save")

  -- ## existing AGB_* data is never overwritten
  clear()
  AGB_DB = { version = VERSION, nextId = 2, sales = { sale(1, 111) } }
  AGB_META = { t = NOW - 100, counts = { total = 1, sales = 1 }, version = VERSION }
  AHLEDGER_DB = { version = VERSION, nextId = 2, sales = { sale(1, 999) } }
  local keepDB, oldOnly = AGB_DB, AHLEDGER_DB
  eq(A.Rename.Saves(), false, "nothing moves when both hold records")
  eq(AGB_DB, keepDB, "AGB_DB is untouched")
  eq(AGB_DB.sales[1].gross, 111, "with its own sale")
  eq(AHLEDGER_DB, oldOnly, "the old one is left as loaded")
  -- and the player is told once where the old records are
  local realPrint, said = A.Print, {}
  A.Print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
  load(); A.Rename.OnLogin()
  eq(#said == 1 and said[1]:find("SavedVariables\\ForeverAuctionatorLedger.lua", 1, true) ~= nil, true, "told where they are")
  load(); A.Rename.OnLogin()
  eq(#said, 1, "once per save")
  eq(AGB_DB.sales[1].gross == 111 and AHLEDGER_DB == oldOnly, true, "a login changes neither")
  A.Print = realPrint

  -- ## a login without the stub (its folder off or not copied) made an empty AGB save: the old records still move after it
  clear()
  load()
  eq(#AGB_DB.sales, 0, "the login without the stub starts empty")
  AHLEDGER_DB = { version = VERSION, nextId = 2, sales = { sale(1, 700) } }
  AHLEDGER_META = { t = NOW - 7200, counts = { total = 1, sales = 1 }, version = VERSION }
  oldDB = AHLEDGER_DB
  load()
  eq(AGB_DB, oldDB, "with the stub back, the old records are the ledger")
  eq(AGB_META.counts.total, 1, "and counted")
  eq(AHLEDGER_DB == nil and AHLEDGER_META == nil, true, "the old names are nil")

  -- ## AGB records that are only in a backup or lost in a blank load are not replaced
  clear()
  AGB_DB = { version = VERSION, sales = {} }
  AGB_BAK = { safety = { t = NOW, data = { sales = { sale(1, 222) } } } }
  AHLEDGER_DB = { version = VERSION, sales = { sale(1, 999) } }
  eq(A.Rename.Saves(), false, "a backup with records blocks the move")
  eq(AGB_BAK.safety.data.sales[1].gross, 222, "and stays")
  clear()
  AGB_META = { t = NOW, counts = { total = 5 }, version = VERSION }
  AHLEDGER_DB = { version = VERSION, sales = { sale(1, 999) } }
  eq(A.Rename.Saves(), false, "so does a blank load the meta knows held records")
  -- an old save without records replaces nothing
  clear()
  AGB_DB = { version = VERSION, sales = {}, settings = { skin = "stone" } }
  AHLEDGER_DB = { version = VERSION, sales = {} }
  eq(A.Rename.Saves(), false, "no old records: nothing to move")
  eq(AGB_DB.settings.skin, "stone", "the settings made since stay")

  -- ## a new install: an empty ledger under AGB_DB
  clear()
  load()
  eq(A.DB.ready and type(AGB_DB) == "table" and #AGB_DB.sales, 0, "an empty ledger")
  eq(AHLEDGER_DB == nil and AHLEDGER_META == nil and AHLEDGER_BAK == nil, true, "no old save is made")
  A.DB.notice = nil
  clear()
  fresh()

  -- ## key bindings: every key on an old command moves to its new one, out of combat
  local keys, saved, combat, setCalls = {}, 0, false, 0
  local realGet, realSet, realSave, realSets, realCombat = GetBindingKey, SetBinding, SaveBindings, GetCurrentBindingSet,
    InCombatLockdown
  function GetBindingKey(cmd) local k = keys[cmd]; if k then return unpack(k) end end
  function SetBinding(key, cmd)
    setCalls = setCalls + 1
    for c, ks in pairs(keys) do for i = #ks, 1, -1 do if ks[i] == key then table.remove(ks, i) end end end
    if cmd then keys[cmd] = keys[cmd] or {}; table.insert(keys[cmd], key) end
    return true
  end
  function SaveBindings() saved = saved + 1 end
  function GetCurrentBindingSet() return 1 end
  function InCombatLockdown() return combat end

  local expected = {
    FAL_TOGGLE = "AGB_TOGGLE", FAL_SNIPE_SCAN = "AGB_SNIPE_SCAN", FAL_SNIPE_BUY = "AGB_SNIPE_BUY",
    FAL_MASS_BUY = "AGB_MASS_BUY", ["CLICK FALDEButton:LeftButton"] = "CLICK AGBDEButton:LeftButton",
    FAL_HELPER_DISENCHANTING = "AGB_HELPER_DISENCHANTING", FAL_HELPER_SERVICES = "AGB_HELPER_SERVICES",
  }
  local n = 0
  for old, new in pairs(expected) do
    n = n + 1
    keys[old] = { "CTRL-" .. n, "ALT-" .. n }
  end
  keys.AGB_TOGGLE = { "SHIFT-T" } -- a key already on a new command stays
  combat = true
  A.Rename.OnLogin()
  eq(setCalls, 0, "nothing moves in combat")
  eq(saved, 0, "and nothing is saved")
  combat = false
  A.Rename.OnRegen()
  n = 0
  for old, new in pairs(expected) do
    n = n + 1
    eq(keys[old] and #keys[old] or 0, 0, old .. " has no key left")
    local has = {}
    for _, k in ipairs(keys[new] or {}) do has[k] = true end
    eq(has["CTRL-" .. n] and has["ALT-" .. n], true, new .. " got both keys")
  end
  eq(#keys.AGB_TOGGLE, 3, "AGB_TOGGLE keeps its own key and gains the old ones")
  eq(saved, 1, "the binding set is saved once")
  A.Rename.OnRegen()
  eq(saved, 1, "regen after the move does nothing more")
  A.Rename.OnLogin()
  eq(saved, 1, "a later login with nothing to move saves nothing")
  GetBindingKey, SetBinding, SaveBindings, GetCurrentBindingSet, InCombatLockdown = realGet, realSet, realSave, realSets,
    realCombat

  -- ## the Bindings.xml files: the main one declares AGB commands only, the stub the old ones, hidden, calling the AGB functions
  local x = tocOf("AuctionatorGoblin/Bindings.xml")
  eq(x:find("FAL", 1, true) == nil and x:find("AHLEDGER", 1, true) == nil and x:find("hidden", 1, true) == nil, true,
    "the main Bindings.xml has only AGB commands")
  local sx = tocOf("ForeverAuctionatorLedger/Bindings.xml")
  local count = 0
  for name, body in sx:gmatch('<Binding name="([^"]+)" hidden="true" category="ADDONS">([^<]*)</Binding>') do
    count = count + 1
    eq(expected[name] ~= nil, true, name .. " is an old command")
    eq(body:find("FAL_", 1, true) == nil, true, name .. " does not call an old function")
  end
  eq(count, 7, "the stub declares the seven old commands, hidden")
  eq(sx:find("AGB_ToggleWindow()", 1, true) ~= nil and sx:find('AGB_ToggleHelper("services")', 1, true) ~= nil, true,
    "their bodies call the AGB functions")

  -- ## clean cut: no old global, no old function
  for _, g in ipairs({ "FAL", "AHLedger", "FAL_ToggleWindow", "FAL_ToggleHelper", "FAL_SnipeScan", "FAL_SnipeBuy",
    "FAL_MassBuy", "AHLedger_ToggleWindow" }) do
    eq(rawget(_G, g), nil, g .. " is gone")
  end
  eq(AGB.API and AGB.API.v1 and AGB.API.v1.GetVersion(), 1, "AGB.API.v1 is the API")
end

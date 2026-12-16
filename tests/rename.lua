-- Tests for Core/Rename.lua (FAL-571, FAL-578): the saved data keeps its AHLEDGER_ names, a save a test build wrote under
-- FAL_* moves back to them, the old global still reaches the API, and keys bound to the old binding commands move to the
-- new ones. Loaded by tests/run.lua. The rename script skips this file: it names the old saved variables on purpose.
return function(A, eq, fresh, NOW)
  local R = A.Rename
  local VERSION = A.DB.VERSION

  local function sale(id, gross)
    return { id = id, item = "Tin Ore", itemID = 2771, qty = 1, gross = gross, cut = 5, char = "Hero-Normal",
      house = "Normal-Alliance", ah = "faction", t = NOW - 3600 }
  end
  local function oldSave(gross)
    return { version = VERSION, nextId = 2, sales = { sale(1, gross) }, settings = { skin = "stone" } }
  end
  local function clear()
    FAL_DB, FAL_META, FAL_BAK, AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK = nil, nil, nil, nil, nil, nil
  end
  -- The client's load: the saved variables are set, then ADDON_LOADED fires (installers left out: they ran at boot).
  local function load()
    local installers = A.installers
    A.installers = {}
    A.Events.Dispatch("ADDON_LOADED", A.name)
    A.installers = installers
  end

  -- ## a save from 0.1.6.1: it loads as it is, under the same names, and no FAL_* is made
  clear()
  AHLEDGER_DB = oldSave(700)
  AHLEDGER_META = { t = NOW - 7200, counts = { total = 1, sales = 1 }, version = VERSION }
  AHLEDGER_BAK = { prev = { t = NOW - 7200, reason = "login", counts = { total = 1 }, data = { sales = { sale(1, 650) } } } }
  local oldDB = AHLEDGER_DB
  eq(R.Saves(), false, "nothing to move")
  load()
  eq(A.DB.ready, true, "the ledger is ready")
  eq(A.DB.Get(), oldDB, "it runs on the loaded AHLEDGER_DB itself, no copy (the file holds the data once)")
  eq(AHLEDGER_DB.sales[1].gross, 700, "with its sale")
  eq(AHLEDGER_DB.settings.skin, "stone", "and the settings")
  eq(FAL_DB == nil and FAL_META == nil and FAL_BAK == nil, true, "no FAL_* is made")

  -- ## a save from a test build of next: FAL_* is newer than the AHLEDGER_* it left behind, and moves back
  clear()
  AHLEDGER_DB = oldSave(100)
  FAL_DB = oldSave(300)
  FAL_META = { t = NOW - 600, counts = { total = 1, sales = 1 }, version = VERSION }
  FAL_BAK = { prev = { t = NOW - 600, reason = "login", counts = { total = 1 }, data = { sales = { sale(1, 300) } } } }
  local testDB, testBak = FAL_DB, FAL_BAK
  load()
  eq(A.DB.Get(), testDB, "it runs on the test build's data")
  eq(AHLEDGER_DB, testDB, "now under AHLEDGER_DB")
  eq(AHLEDGER_DB.sales[1].gross, 300, "with the newer sale, not the frozen copy's")
  eq(AHLEDGER_BAK, testBak, "the backup moved too")
  eq(FAL_DB == nil and FAL_META == nil and FAL_BAK == nil, true, "FAL_* is cleared, so the file holds the data once")
  local db = AHLEDGER_DB
  load()
  eq(AHLEDGER_DB, db, "the next login keeps it")

  -- ## neither (a new install): an empty ledger under AHLEDGER_DB
  clear()
  load()
  eq(A.DB.ready and type(AHLEDGER_DB) == "table" and #AHLEDGER_DB.sales, 0, "an empty ledger")
  eq(FAL_DB, nil, "no FAL_DB is made")

  -- ## a blank load in a test build: FAL_BAK restores, the older AHLEDGER_DB never comes back
  clear()
  AHLEDGER_DB = oldSave(100)
  FAL_META = { t = NOW - 600, counts = { total = 1, sales = 1 }, version = VERSION }
  FAL_BAK = { prev = { t = NOW - 600, reason = "login", counts = { total = 1, sales = 1 },
    data = { version = VERSION, sales = { sale(1, 500) } } } }
  eq(R.Saves(), true, "the test build's meta and backup move")
  eq(AHLEDGER_DB, nil, "the blank FAL_DB replaces the older copy")
  load()
  eq(AHLEDGER_DB.sales[1] and AHLEDGER_DB.sales[1].gross, 500, "the backup of the test build's save is restored")
  A.DB.notice = nil
  clear()
  fresh()

  -- ## the old global: the same table, so addons and macros using AHLedger.API keep working
  eq(AHLedger, FAL, "AHLedger is FAL")
  eq(AHLedger.API and AHLedger.API.v1, FAL.API.v1, "AHLedger.API.v1 is the API")

  -- ## the old binding functions /run macros call: each runs the new one, looked up when called
  local real, got = {}, {}
  for _, n in ipairs({ "ToggleWindow", "ToggleHelper", "SnipeScan", "SnipeBuy", "MassBuy" }) do
    real[n] = _G["FAL_" .. n]
    _G["FAL_" .. n] = function(...) got[#got + 1] = { n, ... }; return n end
    eq(_G["AHLedger_" .. n]("services"), n, "AHLedger_" .. n .. " returns what FAL_" .. n .. " returns")
    _G["FAL_" .. n] = real[n]
  end
  eq(#got, 5, "every old function called its new one once")
  eq(got[2][1] .. ":" .. tostring(got[2][2]), "ToggleHelper:services", "the argument reaches the new function")

  -- ## key bindings
  local saved = { GetBindingKey = GetBindingKey, SetBinding = SetBinding, SaveBindings = SaveBindings,
    GetCurrentBindingSet = GetCurrentBindingSet, InCombatLockdown = InCombatLockdown }
  local bound, saves, combat = {}, {}, false
  GetBindingKey = function(cmd)
    local keys = {}
    for k, c in pairs(bound) do if c == cmd then keys[#keys + 1] = k end end
    table.sort(keys)
    return unpack(keys)
  end
  SetBinding = function(key, cmd) bound[key] = cmd; return true end
  SaveBindings = function(set) saves[#saves + 1] = set end
  GetCurrentBindingSet = function() return 2 end
  InCombatLockdown = function() return combat end

  bound = { ["CTRL-L"] = "AHLEDGER_TOGGLE", F5 = "AHLEDGER_TOGGLE", ["SHIFT-D"] = "CLICK AHLedgerDEButton:LeftButton",
    F6 = "FAL_SNIPE_SCAN", F7 = "AHLEDGER_HELPER_SERVICES", F8 = "TOGGLEBACKPACK" }
  combat = true
  R.OnLogin()
  eq(bound.F5, "AHLEDGER_TOGGLE", "in combat at login nothing moves")
  eq(#saves, 0, "and nothing is saved")
  combat = false
  R.OnRegen()
  eq(bound["CTRL-L"], "FAL_TOGGLE", "leaving combat moves the toggle's first key")
  eq(bound.F5, "FAL_TOGGLE", "and its second")
  eq(bound["SHIFT-D"], "CLICK FALDEButton:LeftButton", "Disenchant next clicks the renamed button")
  eq(bound.F7, "FAL_HELPER_SERVICES", "a helper key moves")
  eq(bound.F6, "FAL_SNIPE_SCAN", "a key already on a new command stays")
  eq(bound.F8, "TOGGLEBACKPACK", "the game's own keys are untouched")
  eq(select("#", GetBindingKey("AHLEDGER_TOGGLE")), 0, "no key is left on an old command")
  eq(#saves == 1 and saves[1], 2, "saved once, in the binding set in use")
  R.OnRegen()
  R.OnLogin()
  eq(#saves, 1, "the next login has nothing to move and saves nothing")

  GetBindingKey = function() error("no bindings yet") end
  eq(R.Bindings(), true, "a lookup that raises moves nothing, without an error")
  SaveBindings = nil
  eq(R.Bindings(), true, "a client without the binding API: nothing to do")
  for k, v in pairs(saved) do _G[k] = v end
end

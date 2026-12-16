-- Tests for Core/Rename.lua (FAL-571): a save written under the old names loads under the new ones and the old copy
-- stays as it was, the old global still reaches the API, and keys bound to the old binding commands move to the new
-- ones. Loaded by tests/run.lua. The rename script skips this file: it names the old saved variables on purpose.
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

  -- ## a save from before the rename: everything arrives under FAL_*, the old copy is left as loaded
  clear()
  AHLEDGER_DB = oldSave(700)
  AHLEDGER_META = { t = NOW - 7200, counts = { total = 1, sales = 1 }, version = VERSION }
  AHLEDGER_BAK = { prev = { t = NOW - 7200, reason = "login", counts = { total = 1 }, data = { sales = { sale(1, 650) } } } }
  local oldDB, oldMeta, oldBak = AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK
  load()
  eq(A.DB.ready, true, "the ledger is ready")
  eq(A.DB.Get(), FAL_DB, "it runs on FAL_DB")
  eq(#FAL_DB.sales, 1, "the sale arrived under FAL_DB")
  eq(FAL_DB.sales[1].gross, 700, "with its amount")
  eq(FAL_DB.settings.skin, "stone", "and the settings")
  eq(FAL_DB.nextId, 2, "the id counter came along")
  eq(FAL_BAK and FAL_BAK.prev and FAL_BAK.prev.counts.total, 1, "the backup arrived under FAL_BAK")
  eq(type(FAL_META), "table", "the meta is written under FAL_META")
  eq(AHLEDGER_DB == oldDB and AHLEDGER_META == oldMeta and AHLEDGER_BAK == oldBak, true, "the old variables stay")
  eq(FAL_DB ~= AHLEDGER_DB and FAL_DB.sales ~= AHLEDGER_DB.sales and FAL_BAK.prev ~= AHLEDGER_BAK.prev, true,
    "the new ones are copies, not the same tables (the file would write every change twice)")
  eq(AHLEDGER_DB.candles, nil, "the old save gets none of the defaults")
  eq(AHLEDGER_BAK.prev.data.sales[1].gross, 650, "the old backup is as it was loaded")
  eq(AHLEDGER_META.t, NOW - 7200, "the old meta is as it was loaded")
  table.insert(FAL_DB.sales, sale(2, 900))
  eq(#AHLEDGER_DB.sales, 1, "a new record goes to FAL_DB only")

  -- ## the next login: both exist, the new names win and the old copy stays as it is
  local db = FAL_DB
  load()
  eq(FAL_DB, db, "FAL_DB is kept")
  eq(#FAL_DB.sales, 2, "with the record added since")
  eq(AHLEDGER_DB, oldDB, "the old copy is not copied again")
  eq(#AHLEDGER_DB.sales, 1, "and keeps its one sale")

  -- ## new names only (a save written after the rename): nothing to copy
  clear()
  FAL_DB = oldSave(300)
  eq(R.Saves(), false, "nothing copied")
  load()
  eq(FAL_DB.sales[1].gross, 300, "the save loads as it is")
  eq(AHLEDGER_DB == nil and AHLEDGER_META == nil and AHLEDGER_BAK == nil, true, "no old variables are made")

  -- ## neither (a new install): an empty ledger, no old variables
  clear()
  load()
  eq(A.DB.ready and type(FAL_DB) == "table" and #FAL_DB.sales, 0, "an empty ledger")
  eq(AHLEDGER_DB, nil, "no old save is made")

  -- ## a blank load after the move: FAL_BAK restores, the older AHLEDGER_DB copy never comes back
  clear()
  FAL_DB = oldSave(500)
  load() -- a session under the new names: FAL_META and FAL_BAK.prev hold this save
  FAL_DB = nil
  AHLEDGER_DB = oldSave(100)
  eq(R.Saves(), false, "a blank FAL_DB with FAL_META set is not copied over")
  load()
  eq(FAL_DB.sales[1] and FAL_DB.sales[1].gross, 500, "the backup of the new save is restored")
  eq(AHLEDGER_DB.sales[1].gross, 100, "the old copy is left alone")
  A.DB.notice = nil

  -- ## only the old meta and backup (a blank load of an old save): they come along, so the blank-load guard restores
  clear()
  AHLEDGER_META = { t = NOW - 7200, counts = { total = 1, sales = 1 }, version = VERSION }
  AHLEDGER_BAK = { prev = { t = NOW - 7200, reason = "login", counts = { total = 1, sales = 1 },
    data = { version = VERSION, sales = { sale(1, 650) } } } }
  load()
  eq(FAL_DB.sales[1] and FAL_DB.sales[1].gross, 650, "the old backup restores the blank old save")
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

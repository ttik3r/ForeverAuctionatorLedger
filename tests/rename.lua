-- Tests for the rename to FAL (FAL-571, FAL-578, FAL-574): the saved data keeps its AHLEDGER_ names, so a save from
-- before the rename loads as it is, and the old AHLedger globals and key binding commands are gone in 0.1.8.
-- Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local VERSION = A.DB.VERSION

  local function sale(id, gross)
    return { id = id, item = "Tin Ore", itemID = 2771, qty = 1, gross = gross, cut = 5, char = "Hero-Normal",
      house = "Normal-Alliance", ah = "faction", t = NOW - 3600 }
  end
  local function clear() AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK = nil, nil, nil end
  -- The client's load: the saved variables are set, then ADDON_LOADED fires (installers left out: they ran at boot).
  local function load()
    local installers = A.installers
    A.installers = {}
    A.Events.Dispatch("ADDON_LOADED", A.name)
    A.installers = installers
  end

  -- ## the .toc keeps the AHLEDGER_ saved variables and nothing else
  local toc = io.open("ForeverAuctionatorLedger/ForeverAuctionatorLedger.toc"):read("*a")
  eq(toc:match("\n## SavedVariables: ([^\r\n]*)"), "AHLEDGER_DB, AHLEDGER_META, AHLEDGER_BAK",
    "the client loads and saves the AHLEDGER_ names only")
  eq(toc:find("Rename.lua", 1, true), nil, "Core/Rename.lua is gone from the .toc")

  -- ## a save from 0.1.6.1 or 0.1.7: it loads as it is, under the same names
  clear()
  AHLEDGER_DB = { version = VERSION, nextId = 2, sales = { sale(1, 700) }, settings = { skin = "stone" } }
  AHLEDGER_META = { t = NOW - 7200, counts = { total = 1, sales = 1 }, version = VERSION }
  AHLEDGER_BAK = { prev = { t = NOW - 7200, reason = "login", counts = { total = 1 }, data = { sales = { sale(1, 650) } } } }
  local oldDB = AHLEDGER_DB
  load()
  eq(A.DB.ready, true, "the ledger is ready")
  eq(A.DB.Get(), oldDB, "it runs on the loaded AHLEDGER_DB itself, no copy (the file holds the data once)")
  eq(AHLEDGER_DB.sales[1].gross, 700, "with its sale")
  eq(AHLEDGER_DB.settings.skin, "stone", "and the settings")
  eq(rawget(_G, "FAL_DB") == nil and rawget(_G, "FAL_META") == nil and rawget(_G, "FAL_BAK") == nil, true,
    "no FAL_* is made")

  -- ## a new install: an empty ledger under AHLEDGER_DB
  clear()
  load()
  eq(A.DB.ready and type(AHLEDGER_DB) == "table" and #AHLEDGER_DB.sales, 0, "an empty ledger")
  A.DB.notice = nil
  clear()
  fresh()

  -- ## the old globals are gone: addons and macros use FAL
  eq(A.Rename, nil, "no rename module")
  for _, n in ipairs({ "AHLedger", "AHLedger_ToggleWindow", "AHLedger_ToggleHelper", "AHLedger_SnipeScan",
    "AHLedger_SnipeBuy", "AHLedger_MassBuy" }) do
    eq(rawget(_G, n), nil, n .. " is gone")
  end
  eq(FAL.API and FAL.API.v1 and FAL.API.v1.GetVersion(), 1, "FAL.API.v1 is the API")

  -- ## the old key binding commands are gone from Bindings.xml
  local x = io.open("ForeverAuctionatorLedger/Bindings.xml"):read("*a")
  eq(x:find("AHLEDGER", 1, true) == nil and x:find("AHLedger", 1, true) == nil, true, "no old binding command")
  eq(x:find('hidden="true"', 1, true), nil, "no hidden binding")
end

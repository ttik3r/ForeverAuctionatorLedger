-- Tests for the ruleset-aware market key (U.Ruleset, U.House, DB.MigrateRuleset). Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local U, DB = A.Util, A.DB
  local oRealm, oEnum, oRules, oName = GetRealmName, Enum, C_GameRules, UnitName
  local realm, active = "Realm", {}
  GetRealmName = function() return realm end
  local function rules(on)
    active = on
    Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } }
    C_GameRules = { IsGameRuleActive = function(id) return active[id] == true end }
  end
  local function noRules() Enum, C_GameRules = nil, nil end
  local function reset() AHLEDGER_DB = nil; DB.Init(); U.ResetCharCache() end

  -- ## C_GameRules
  reset()
  rules({}); eq(U.Ruleset(), "Normal", "no rule active is Normal")
  rules({ [1] = true }); eq(U.Ruleset(), "PvP", "PvP alone")
  rules({ [2] = true }); eq(U.Ruleset(), "RP", "RP alone")
  rules({ [1] = true, [2] = true }); eq(U.Ruleset(), "RPPvP", "PvP and RP together")
  rules({ [3] = true }); eq(U.Ruleset(), "Hardcore", "Hardcore")
  eq(U.House(), "Hardcore-Alliance", "house is ruleset-faction")
  eq(AHLEDGER_DB.lastRuleset, "Hardcore", "last good ruleset cached")
  -- Enum.GameRule lacking entries: those rules read as inactive, the rest still counts
  Enum = { GameRule = { PvPRuleset = 1 } }; active = { [1] = true }
  eq(U.Ruleset(), "PvP", "missing Enum entries are guarded")
  -- Enum.GameRule empty: API unreadable, falls back to the realm string
  Enum = { GameRule = {} }; realm = "RP"
  eq(U.Ruleset(), "RP", "empty Enum falls back to the realm string")
  -- a throwing lookup is guarded
  Enum = { GameRule = { PvPRuleset = 1 } }; C_GameRules = { IsGameRuleActive = function() error("boom") end }; realm = "Hardcore"
  eq(U.Ruleset(), "Hardcore", "throwing lookup falls back")

  -- ## Realm string fallback: exact names only
  noRules(); reset()
  for realmName, want in pairs({ PvP = "PvP", PvE = "Normal", Normal = "Normal", RP = "RP", RPPvP = "RPPvP",
    ["RP-PvP"] = "RPPvP", Hardcore = "Hardcore" }) do
    realm = realmName
    eq(U.Ruleset(), want, "realm " .. realmName)
  end
  reset(); realm = "RP PvP"
  eq(U.Ruleset(), "Normal", "no substring matching: unknown realm gives Normal")
  eq(AHLEDGER_DB.lastRuleset, nil, "unknown realm is not cached")
  realm = "xPvPx"; eq(U.Ruleset(), "Normal", "embedded PvP is not PvP")
  -- empty realm string uses the cache
  realm = "PvP"; eq(U.Ruleset(), "PvP", "PvP from the realm")
  realm = ""; eq(U.Ruleset(), "PvP", "empty realm uses the cached ruleset")
  eq(U.House(), "PvP-Alliance", "house survives an empty realm")
  GetRealmName = nil
  eq(U.Ruleset(), "PvP", "no GetRealmName uses the cached ruleset")
  GetRealmName = function() return realm end

  -- ## Character keys keep their format; synonyms are canonical
  reset(); UnitName = function() return "Ann" end; realm = "PvE"
  eq(U.Char(), "Ann-Normal", "PvE realm key is canonical")
  eq(U.Realm(), "Normal", "realm is the canonical ruleset name")
  UnitName = oName

  -- ## Migration
  local db = {
    sales = { { char = "Ann-PvE", house = "PvE-Alliance" }, { char = "Ann-Normal", house = "Normal-Alliance" },
      { char = "Bo-RP-PvP", house = "RP-PvP-Horde" }, { char = "Cy-Stormrage", house = "Stormrage-Horde" } },
    gold = { ["Ann-PvE"] = { [1] = 5 }, ["Ann-Normal"] = { [1] = 7, [2] = 1 } },
    inv = { ["Ann-PvE"] = { bags = { [1] = 3 }, t = { bags = 9 } } },
    worth = { ["Bo-RP-PvP"] = { [1] = 2 } },
    classes = { ["Ann-PvE"] = "PRIEST", ["Ann-Normal"] = "MAGE", ["Bo-RP-PvP"] = "ROGUE" },
    settings = { ignoredChars = { ["Ann-PvE"] = true } },
    lastChar = "Ann-PvE", lastRealm = "PvE",
  }
  DB.MigrateRuleset(db)
  eq(db.sales[1].char, "Ann-Normal", "char realm canonical"); eq(db.sales[1].house, "Normal-Alliance", "PvE house canonical")
  eq(db.sales[2].house, "Normal-Alliance", "Normal house stays")
  eq(db.sales[3].char, "Bo-RPPvP", "RP-PvP char canonical"); eq(db.sales[3].house, "RPPvP-Horde", "RP-PvP house canonical")
  eq(db.sales[4].char, "Cy-Stormrage", "other realm char stays"); eq(db.sales[4].house, "Stormrage-Horde", "other realm house stays")
  eq(db.gold["Ann-PvE"], nil, "old gold key gone"); eq(db.gold["Ann-Normal"][1], 7, "gold merged, max per day")
  eq(db.gold["Ann-Normal"][2], 1, "gold keeps other days")
  eq(db.inv["Ann-Normal"].bags[1], 3, "inv moved"); eq(db.worth["Bo-RPPvP"][1], 2, "worth moved")
  eq(db.classes["Ann-PvE"], nil, "old classes key gone"); eq(db.classes["Ann-Normal"], "MAGE", "classes: the canonical key's class stays")
  eq(db.classes["Bo-RPPvP"], "ROGUE", "classes moved to the canonical key"); eq(db.classes["Bo-RP-PvP"], nil, "old RP-PvP classes key gone")
  eq(db.settings.ignoredChars["Ann-Normal"], true, "ignored moved"); eq(db.settings.ignoredChars["Ann-PvE"], nil, "ignored old gone")
  eq(db.lastChar, "Ann-Normal", "lastChar canonical"); eq(db.lastRealm, "Normal", "lastRealm canonical")
  eq(DB.MigrateRuleset(db), 0, "second run changes nothing")

  -- recorded reputation follows the character key; the higher standing of two keys wins
  db = { sales = { { char = "Ann-Normal" } }, reputation = { ["Ann-PvE"] = { [576] = 7, [529] = 5 }, ["Ann-Normal"] = { [576] = 6 } } }
  DB.MigrateRuleset(db)
  eq(db.reputation["Ann-PvE"], nil, "reputation: the old key is gone")
  eq(db.reputation["Ann-Normal"][576], 7, "reputation: the higher standing wins")
  eq(db.reputation["Ann-Normal"][529], 5, "reputation: the other factions move over")

  -- blank realm: the cached ruleset, only when unambiguous
  db = { lastRuleset = "PvP", sales = { { char = "Ann-", house = "-Alliance" }, { char = "Ann Smith-PvP", house = "PvP-Alliance" },
    { char = "Ghost-Unknown", house = "Unknown-Horde" } }, gold = { ["Ann-"] = { [1] = 1 } } }
  DB.MigrateRuleset(db)
  eq(db.sales[1].char, "Ann-PvP", "blank realm char takes the cached ruleset")
  eq(db.sales[1].house, "PvP-Alliance", "blank realm house takes the cached ruleset")
  eq(db.sales[3].char, "Ghost-PvP", "Unknown realm char"); eq(db.sales[3].house, "PvP-Horde", "Unknown realm house")
  eq(db.gold["Ann-PvP"][1], 1, "blank realm gold key moved")
  eq(DB.MigrateRuleset(db), 0, "blank realm run is idempotent")
  db = { lastRuleset = "PvP", sales = { { char = "Ann-", house = "-Alliance" }, { char = "Bo-RP", house = "RP-Alliance" } } }
  DB.MigrateRuleset(db)
  eq(db.sales[1].char, "Ann-", "two rulesets in the data: blank realm char stays")
  eq(db.sales[1].house, "-Alliance", "two rulesets in the data: blank realm house stays")
  db = { sales = { { char = "Ann-", house = "-Alliance" } } }
  DB.MigrateRuleset(db)
  eq(db.sales[1].char, "Ann-", "no cached ruleset: blank realm stays")

  -- the existing RepairKeys cases, then the ruleset migration on top
  db = { sales = { { char = "Aldric-", house = "-Alliance" }, { char = "Aldric Stonehand-PvE", house = "PvE-Alliance" } },
    gold = { ["Aldric Stonehand-PvE"] = { [1] = 1 } }, lastRuleset = "Normal" }
  DB.RepairKeys(db)
  eq(db.sales[1].char, "Aldric Stonehand-PvE", "RepairKeys maps the bare name")
  DB.MigrateRuleset(db)
  eq(db.sales[1].char, "Aldric Stonehand-Normal", "then canonical"); eq(db.sales[1].house, "Normal-Alliance", "house then canonical")
  eq(db.sales[2].char, "Aldric Stonehand-Normal", "second record canonical")
  eq(db.gold["Aldric Stonehand-Normal"][1], 1, "gold key canonical")

  -- migrate on load
  AHLEDGER_DB = { sales = { { char = "Ann-PvE", house = "PvE-Alliance" } } }
  DB.Init()
  eq(AHLEDGER_DB.sales[1].house, "Normal-Alliance", "Init migrates houses")

  GetRealmName, Enum, C_GameRules, UnitName = oRealm, oEnum, oRules, oName
  U.ResetCharCache()
end

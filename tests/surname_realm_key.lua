-- Tests for FAL-593: a character whose surname the client reports as its realm ("Corin" / "Duskmane") is keyed
-- "Corin Duskmane-<ruleset>", live (U.Refresh) and for a save that has "Corin-Duskmane" (DB.RenameSurnameKeys).
-- Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DB, U = A.DB, A.Util
  local D = A.Wallet.DayOf(NOW)

  -- ## The live key
  do
    local oName, oRealm, oFull = UnitName, GetRealmName, UnitFullName
    local nm, rl = "Corin", "Duskmane"
    UnitName = function() return nm end
    GetRealmName = function() return rl end
    UnitFullName = nil
    fresh(); U.ResetCharCache()
    AHLEDGER_DB.lastRuleset = "PvP"
    eq(U.Char(), "Corin Duskmane-PvP", "surname as the realm, ruleset known: the full name on the ruleset")
    eq(U.Realm(), "PvP", "...and its realm is the ruleset")
    eq(U.House():sub(1, 4), "PvP-", "...and the house too")
    eq(AHLEDGER_DB.lastChar, "Corin Duskmane-PvP", "...saved for the next load")
    -- another ruleset
    fresh(); U.ResetCharCache(); AHLEDGER_DB.lastRuleset = "Hardcore"
    eq(U.Char(), "Corin Duskmane-Hardcore", "the client's own ruleset, not a fixed one")
    -- the ruleset cannot be read at all: today's key
    fresh(); U.ResetCharCache(); AHLEDGER_DB.lastRuleset = nil
    eq(U.Char(), "Corin-Duskmane", "ruleset unknown: today's key")
    eq(AHLEDGER_DB.lastRuleset, nil, "...and nothing invented")
    -- a real "First Surname" / "PvP" and a bare first name on a ruleset
    fresh(); U.ResetCharCache(); AHLEDGER_DB.lastRuleset = "PvP"
    nm, rl = "Corin Duskmane", "PvP"
    eq(U.Char(), "Corin Duskmane-PvP", "the full name on a ruleset: unchanged")
    fresh(); U.ResetCharCache(); AHLEDGER_DB.lastRuleset = "PvP"
    nm, rl = "Corin", "PvP"
    eq(U.Char(), "Corin-PvP", "a first name on a ruleset: unchanged")
    -- a recorded full key still wins where it did before (knownFull)
    fresh(); U.ResetCharCache(); AHLEDGER_DB.lastRuleset = "PvP"
    AHLEDGER_DB.gold = { ["Corin Duskmane-Hardcore"] = { [D] = 1 } }
    nm, rl = "Corin", "Duskmane"
    eq(U.Char(), "Corin Duskmane-Hardcore", "the one recorded full key (another ruleset) still decides, as before")
    UnitName, GetRealmName, UnitFullName = oName, oRealm, oFull
    U.ResetCharCache()
  end

  -- ## The load repair
  local function save()
    return {
      lastRuleset = "PvP",
      classes = { ["Corin-Duskmane"] = "MAGE" },
      gold = { ["Corin-Duskmane"] = { [D - 3] = 100, [D - 1] = 120 } },
      worth = { ["Corin-Duskmane"] = { [D - 1] = 300 } },
      inv = { ["Corin-Duskmane"] = { bags = { [1] = 5 }, t = { bags = 10 } } },
      owned = { ["Corin-Duskmane"] = { t = 5, list = {} } },
      reputation = { ["Corin-Duskmane"] = { [576] = 4 } },
      sales = { { char = "Corin-Duskmane", house = "Hardcore-Alliance" }, { char = "Corin-Duskmane", house = "Hardcore-Alliance" } },
      postings = { [1] = { id = 1, char = "Corin-Duskmane", house = "Hardcore-Alliance" } },
      archive = { ["2026-01"] = { sales = { { char = "Corin-Duskmane" } }, purchases = {}, failures = {}, postings = {} } },
      recipes = { [50] = { kb = { ["Corin-Duskmane"] = true } } },
      seenMail = { ["Corin-Duskmane|Auction expired: Y"] = { 50 } },
      settings = { ignoredChars = { ["Corin-Duskmane"] = true } },
      lastChar = "Corin-Duskmane", lastRealm = "Duskmane",
      applied = { relink = true },
    }
  end
  local db = save()
  local n = DB.RenameSurnameKeys(db)
  eq(n > 0, true, "the repair renamed something")
  local new = "Corin Duskmane-Hardcore"
  for _, t in ipairs({ "classes", "gold", "worth", "inv", "owned", "reputation" }) do
    eq(db[t]["Corin-Duskmane"], nil, t .. ": the surname-as-realm key is gone")
    eq(db[t][new] ~= nil, true, t .. ": moved to the full name on the ruleset of its own records")
  end
  eq(db.gold[new][D - 3], 100, "gold keeps its days")
  eq(db.sales[1].char, new, "a sale follows"); eq(db.sales[2].char, new, "...all of them")
  eq(db.postings[1].char, new, "a posting follows")
  eq(db.archive["2026-01"].sales[1].char, new, "an archived month follows")
  eq(db.recipes[50].kb[new], true, "recipe knower follows"); eq(db.recipes[50].kb["Corin-Duskmane"], nil, "...the old one gone")
  eq(db.seenMail[new .. "|Auction expired: Y"][1], 50, "seenMail follows")
  eq(db.settings.ignoredChars[new], true, "ignored follows"); eq(db.settings.ignoredChars["Corin-Duskmane"], nil, "...old ignore gone")
  eq(db.lastChar, new, "lastChar follows"); eq(db.lastRealm, "Hardcore", "...with its realm")
  eq(db.applied.relink, nil, "records moved: relink reruns")
  eq(DB.RenameSurnameKeys(db), 0, "second run changes nothing")

  -- no record evidence: db.lastRuleset
  db = save(); db.sales, db.postings, db.archive = {}, {}, {}
  DB.RenameSurnameKeys(db)
  eq(db.gold["Corin Duskmane-PvP"] ~= nil, true, "no house on its records: the last ruleset")
  -- two rulesets on its records, or none known: no guess
  db = save(); db.sales[2].house = "PvP-Alliance"
  eq(DB.RenameSurnameKeys(db), 0, "its records disagree on the ruleset: stays")
  db = save(); db.sales, db.postings, db.archive, db.lastRuleset = {}, {}, {}, nil
  eq(DB.RenameSurnameKeys(db), 0, "no ruleset known anywhere: stays")
  -- not this shape
  db = { lastRuleset = "PvP", gold = { ["Corin-PvP"] = { [D] = 1 }, ["Corin Duskmane-PvP"] = { [D] = 1 }, ["Ann-Unknown"] = { [D] = 1 },
    ["Bob-"] = { [D] = 1 } } }
  eq(DB.RenameSurnameKeys(db), 0, "ruleset keys, full keys and empty or Unknown realms are not touched")

  -- collision with the full key
  db = save()
  db.classes["Corin Duskmane-Hardcore"] = "MAGE"
  db.gold["Corin Duskmane-Hardcore"] = { [D] = 150, [D + 1] = 160 }
  db.inv["Corin Duskmane-Hardcore"] = { bags = { [1] = 9 }, t = { bags = 20 } }
  db.seenMail[new .. "|Auction expired: Y"] = { 70 }
  DB.RenameSurnameKeys(db)
  eq(db.gold["Corin-Duskmane"], nil, "collision, same class and days in order: merged")
  eq(db.gold[new][D - 3], 100, "...the old days came over"); eq(db.gold[new][D + 1], 160, "...and the full key's stay")
  eq(db.inv[new].bags[1], 9, "...the newer holdings win")
  eq(table.concat(db.seenMail[new .. "|Auction expired: Y"], ","), "50,70", "...seenMail lists joined")
  db = save()
  db.classes["Corin Duskmane-Hardcore"] = "ROGUE"
  db.gold["Corin Duskmane-Hardcore"] = { [D] = 150 }
  eq(DB.RenameSurnameKeys(db), 0, "collision, another class: both stay")
  db = save()
  db.classes["Corin Duskmane-Hardcore"] = "MAGE"
  db.gold["Corin Duskmane-Hardcore"] = { [D - 2] = 150, [D] = 160 }
  eq(DB.RenameSurnameKeys(db), 0, "collision, days interleave: both stay")

  -- two characters of one first name stay apart
  db = save()
  db.gold["Corin-Vale"] = { [D] = 5 }; db.classes["Corin-Vale"] = "MAGE"
  DB.RenameSurnameKeys(db)
  eq(db.gold["Corin Vale-PvP"] ~= nil and db.gold[new] ~= nil, true, "two surnames of one first name: each its own key")

  -- ## The login step runs it, once, before the key merge
  fresh()
  for k, v in pairs(save()) do AHLEDGER_DB[k] = v end
  AHLEDGER_DB.applied = nil
  AHLEDGER_DB.lastChar, AHLEDGER_DB.lastRealm = nil, nil
  DB.Init()
  eq(AHLEDGER_DB.gold["Corin-Duskmane"], nil, "login: the step renamed the key")
  eq(AHLEDGER_DB.applied.surnameRealmKeys, true, "login: the step is marked")

  -- ## Own-character matching: the alt is still yours after the rename, and its mail pairs with the new key. The alt is
  -- on Hardcore, so the character playing is too (from another ruleset it is never yours, FAL-649).
  local oRuleset = AHLEDGER_DB.lastRuleset
  AHLEDGER_DB.lastRuleset = "Hardcore"; U.ResetCharCache()
  local function kinds(d)
    local own = A.Other.OwnSet(d)
    return A.Other.Kind({ kind = "mail", source = "To Corin Duskmane: Gold for you" }, own),
      A.Other.Kind({ kind = "mail", source = "Corin: Gold for you" }, own),
      A.Other.Kind({ kind = "mail", source = "To Corin Other: Gold for you" }, own),
      A.Other.Kind({ kind = "mail", source = "Postage to Corin Duskmane" }, own)
  end
  db = save()
  local a, b = kinds(db)
  eq(a, "transfer", "before: gold to the alt by its full name is a transfer"); eq(b, "transfer", "before: from its first name")
  DB.RenameSurnameKeys(db)
  local c, d
  a, b, c, d = kinds(db)
  eq(a, "transfer", "after: gold to \"First Surname\" is a transfer"); eq(b, "transfer", "after: from its first name too")
  eq(c, "mail", "after: another surname of that first name is a stranger"); eq(d, "mail", "after: postage stays mail")
  eq(A.Other.IsOwn("Corin Duskmane-Hardcore", A.Other.OwnSet(db)), true, "after: the key itself is one of yours")
  AHLEDGER_DB.lastRuleset = "PvP"; U.ResetCharCache()
  eq(A.Other.IsOwn("Corin Duskmane-Hardcore", A.Other.OwnSet(db)), false, "from another ruleset: a Hardcore key is not yours")
  AHLEDGER_DB.lastRuleset = oRuleset; U.ResetCharCache()

  -- ## Follow-up: houses, RP-PvP, the marks
  db = save(); db.sales, db.postings, db.archive = {}, {}, {}
  db.sales[1] = { char = "Corin-Duskmane", house = "Duskmane-Alliance" }
  db.postings[1] = { id = 1, char = "Corin-Duskmane", house = "Duskmane-Horde" }
  db.archive["2026-01"] = { sales = { { char = "Corin-Duskmane", house = "Duskmane-Alliance" } }, purchases = {}, failures = {}, postings = {} }
  db.applied = { repairKeys = true, ruleset = true }
  DB.RenameSurnameKeys(db)
  eq(db.sales[1].char, "Corin Duskmane-PvP", "houses: the record moved")
  eq(db.sales[1].house, "PvP-Alliance", "houses: \"Surname-Alliance\" becomes <ruleset>-<faction>, in this pass")
  eq(db.postings[1].house, "PvP-Horde", "houses: a posting too")
  eq(db.archive["2026-01"].sales[1].house, "PvP-Alliance", "houses: an archived month too")
  eq(DB.RenameSurnameKeys(db), 0, "houses: second run changes nothing")

  db = save(); db.lastRuleset = "Normal"
  db.sales = { { char = "Corin-Duskmane", house = "RP-PvP-Alliance" }, { char = "Corin-Duskmane", house = "RPPvP-Alliance" } }
  db.postings, db.archive = {}, {}
  DB.RenameSurnameKeys(db)
  eq(db.gold["Corin Duskmane-RPPvP"] ~= nil, true, "RP-PvP house: the ruleset is RPPvP, not RP")
  eq(db.gold["Corin Duskmane-RP"], nil, "...and not RP")
  eq(db.sales[1].char, "Corin Duskmane-RPPvP", "...its records follow")

  do
    local oRealm = GetRealmName
    fresh(); U.ResetCharCache()
    AHLEDGER_DB.lastRuleset, AHLEDGER_DB.applied = "Hardcore", { surnameRealmKeys = true }
    GetRealmName = function() return "PvP" end
    U.Ruleset()
    eq(AHLEDGER_DB.applied.surnameRealmKeys, nil, "a ruleset change clears the surname-key mark with the others")
    GetRealmName = oRealm
    U.ResetCharCache()
  end
end

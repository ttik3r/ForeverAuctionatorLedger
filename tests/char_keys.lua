-- Tests for DB.MergeCharKeys (one character under a first-name key and a full-name key) and the live merge in
-- Util.Refresh. Loaded by tests/run.lua: dofile(...)(A, eq, fresh, NOW).
return function(A, eq, fresh, NOW)
  local DB, U, W = A.DB, A.Util, A.Wallet
  local D = W.DayOf(NOW)
  local function rows(db)
    local out = {}
    for _, r in ipairs(W.PerChar(db, nil, NOW)) do out[r.char] = r end
    return out
  end
  local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end

  -- ## The bad shape: "First-PvP" played for a while, then the client answered the full name
  local function split()
    return {
      classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "MAGE" },
      gold = { ["Corin-PvP"] = { [D - 5] = 100, [D - 4] = 120, [D - 3] = 130 },
               ["Corin Duskmane-PvP"] = { [D - 3] = 140, [D - 2] = 150, [D - 1] = 160 } },
      worth = { ["Corin-PvP"] = { [D - 3] = 300 }, ["Corin Duskmane-PvP"] = { [D - 3] = 310, [D - 1] = 330 } },
      inv = { ["Corin-PvP"] = { bags = { [1] = 5 }, mail = { [2] = 2 }, t = { bags = 10, mail = 10 } },
              ["Corin Duskmane-PvP"] = { bags = { [1] = 9 }, t = { bags = 20 } } },
      owned = { ["Corin-PvP"] = { t = 5, list = {} } },
      profSkill = { ["Corin-PvP"] = { Cooking = { cur = 50, t = 5 } } },
      reputation = { ["Corin-PvP"] = { [576] = 4 } },
      away = { ["Corin-PvP"] = 7 }, canDE = { ["Corin-PvP"] = true },
      sales = { { char = "Corin-PvP", house = "PvP-Alliance" }, { char = "Corin Duskmane-PvP", house = "PvP-Alliance" } },
      postings = { [1] = { id = 1, char = "Corin-PvP", house = "PvP-Alliance" } },
      archive = { ["2026-01"] = { sales = { { char = "Corin-PvP" } }, purchases = {}, failures = {}, postings = {} } },
      recipes = { [50] = { kb = { ["Corin-PvP"] = true } } },
      settings = { ignoredChars = { ["Corin-PvP"] = true } },
      lastChar = "Corin-PvP", lastRealm = "PvP",
      applied = { relink = true },
    }
  end
  local db = split()
  local n = DB.MergeCharKeys(db)
  eq(n > 0, true, "split keys: the merge moved something")
  for _, t in ipairs({ "classes", "gold", "worth", "inv", "owned", "profSkill", "reputation", "away", "canDE" }) do
    eq(db[t]["Corin-PvP"], nil, "split keys: " .. t .. " has no first-name key left")
  end
  eq(db.gold["Corin Duskmane-PvP"][D - 5], 100, "gold days of the first-name key move over")
  eq(db.gold["Corin Duskmane-PvP"][D - 3], 140, "the day both wrote keeps the later key's reading (the full key)")
  eq(db.worth["Corin Duskmane-PvP"][D - 3], 310, "same for net worth")
  eq(db.inv["Corin Duskmane-PvP"].bags[1], 9, "holdings: the newer snapshot of a place wins")
  eq(db.inv["Corin Duskmane-PvP"].mail[2], 2, "holdings: a place only the first-name key had comes over")
  eq(db.owned["Corin Duskmane-PvP"].t, 5, "owned moves")
  eq(db.profSkill["Corin Duskmane-PvP"].Cooking.cur, 50, "profession skill moves")
  eq(db.reputation["Corin Duskmane-PvP"][576], 4, "reputation moves")
  eq(db.sales[1].char, "Corin Duskmane-PvP", "a sale follows")
  eq(db.postings[1].char, "Corin Duskmane-PvP", "a posting follows")
  eq(db.archive["2026-01"].sales[1].char, "Corin Duskmane-PvP", "an archived month follows")
  eq(db.recipes[50].kb["Corin Duskmane-PvP"], true, "recipe knower follows")
  eq(db.recipes[50].kb["Corin-PvP"], nil, "...and the old one is gone")
  eq(db.settings.ignoredChars["Corin Duskmane-PvP"], true, "ignored follows")
  eq(db.settings.ignoredChars["Corin-PvP"], nil, "...and the old ignore is gone")
  eq(db.lastChar, "Corin Duskmane-PvP", "saved key follows"); eq(db.lastRealm, "PvP", "...with its realm")
  eq(db.applied.relink, nil, "records moved: relink reruns")
  eq(DB.MergeCharKeys(db), 0, "second run changes nothing")
  local snap = { gold = db.gold["Corin Duskmane-PvP"][D - 5], sales = db.sales[1].char }
  DB.MergeCharKeys(db)
  eq(db.gold["Corin Duskmane-PvP"][D - 5], snap.gold, "second run: gold stays")

  -- ## Net worth: one row, nothing counted twice
  fresh()
  AHLEDGER_DB = A.DB.Get()
  local before = split()
  before.settings, before.lastChar, before.applied = nil, nil, nil
  for k, v in pairs(before) do AHLEDGER_DB[k] = v end
  local rs = rows(AHLEDGER_DB)
  eq(count(rs), 2, "before: the character is two rows")
  local total = 0
  for _, r in pairs(rs) do total = total + r.gold end
  DB.MergeCharKeys(AHLEDGER_DB)
  rs = rows(AHLEDGER_DB)
  eq(count(rs), 1, "after: one row")
  eq(rs["Corin Duskmane-PvP"].gold, 160, "after: the row is the newest balance, not the sum")
  eq(total > 160, true, "(before, the two rows added up to more)")

  -- ## The bare key is the newer one (the client fell back to the first name later)
  db = { classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "MAGE" },
    gold = { ["Corin Duskmane-PvP"] = { [D - 5] = 1, [D - 3] = 3 }, ["Corin-PvP"] = { [D - 3] = 4, [D - 1] = 9 } } }
  DB.MergeCharKeys(db)
  eq(db.gold["Corin Duskmane-PvP"][D - 3], 4, "the later key's reading of the shared day stays (here the bare key's)")
  eq(db.gold["Corin Duskmane-PvP"][D - 1], 9, "and its newer days")
  eq(db.gold["Corin-PvP"], nil, "...the bare key is gone")

  -- ## Look-alikes that stay apart
  local function same(label, d)
    eq(DB.MergeCharKeys(d), 0, label .. ": nothing merged")
    eq(count(d.gold), 2, label .. ": both keys stay")
  end
  same("another class", { classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "ROGUE" },
    gold = { ["Corin-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-PvP"] = { [D - 1] = 2 } } })
  same("no class on one", { classes = { ["Corin Duskmane-PvP"] = "MAGE" },
    gold = { ["Corin-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-PvP"] = { [D - 1] = 2 } } })
  same("no class at all", { gold = { ["Corin-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-PvP"] = { [D - 1] = 2 } } })
  same("days interleave (played in turn)", { classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "MAGE" },
    gold = { ["Corin-PvP"] = { [D - 5] = 1, [D - 2] = 1 }, ["Corin Duskmane-PvP"] = { [D - 4] = 2, [D - 1] = 2 } } })
  same("another realm", { classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-Hardcore"] = "MAGE" },
    gold = { ["Corin-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-Hardcore"] = { [D - 1] = 2 } } })
  -- two full names with the first name, both the same class and time order: no guess
  db = { classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "MAGE", ["Corin Vale-PvP"] = "MAGE" },
    gold = { ["Corin-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-PvP"] = { [D - 1] = 2 }, ["Corin Vale-PvP"] = { [D - 2] = 3 } } }
  eq(DB.MergeCharKeys(db), 0, "two full names of one first name and class: no guess")
  -- ...but the one of the same class wins over one of another class
  db = { classes = { ["Corin-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "MAGE", ["Corin Vale-PvP"] = "ROGUE" },
    gold = { ["Corin-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-PvP"] = { [D - 1] = 2 }, ["Corin Vale-PvP"] = { [D - 2] = 3 } } }
  DB.MergeCharKeys(db)
  eq(db.gold["Corin-PvP"], nil, "the one full name of the same class takes the first-name key")
  eq(db.gold["Corin Vale-PvP"][D - 2], 3, "...the other character is untouched")
  -- a first name that is not another's prefix
  db = { classes = { ["Cor-PvP"] = "MAGE", ["Corin Duskmane-PvP"] = "MAGE" },
    gold = { ["Cor-PvP"] = { [D - 5] = 1 }, ["Corin Duskmane-PvP"] = { [D - 1] = 2 } } }
  eq(DB.MergeCharKeys(db), 0, "a name that only starts like the first name stays")
  eq(DB.MergeCharKeys({}), 0, "an empty save changes nothing")

  -- ## The step runs at login and marks itself; a save with the mark does not run it again
  fresh()
  for k, v in pairs(split()) do AHLEDGER_DB[k] = v end
  AHLEDGER_DB.applied = nil
  AHLEDGER_DB.lastChar, AHLEDGER_DB.lastRealm = nil, nil
  A.DB.Init()
  eq(AHLEDGER_DB.gold["Corin-PvP"], nil, "login: the step merged the split keys")
  eq(AHLEDGER_DB.applied.charKeyMerge, true, "login: the step is marked")

  -- ## Live: the client answers the first name, then the full name
  do
    local oName, oRealm, oFull = UnitName, GetRealmName, UnitFullName
    local nm, rl = "Corin", "PvP"
    UnitName = function() return nm end
    GetRealmName = function() return rl end
    UnitFullName = nil
    fresh(); U.ResetCharCache()
    eq(U.Char(), "Corin-PvP", "live: the first name alone")
    AHLEDGER_DB.classes = { ["Corin-PvP"] = "MAGE" }
    AHLEDGER_DB.gold = { ["Corin-PvP"] = { [D - 3] = 5 } }
    AHLEDGER_DB.sales = { { char = "Corin-PvP", house = "PvP-Alliance" } }
    -- the full name's own key already has data from another login that read it
    AHLEDGER_DB.classes["Corin Duskmane-PvP"] = "MAGE"
    AHLEDGER_DB.gold["Corin Duskmane-PvP"] = { [D - 1] = 9 }
    nm = "Corin Duskmane"
    eq(U.Char(), "Corin Duskmane-PvP", "live: the full name")
    eq(AHLEDGER_DB.gold["Corin-PvP"], nil, "live: merged at once, not at the next login")
    eq(AHLEDGER_DB.gold["Corin Duskmane-PvP"][D - 3], 5, "live: the old days came over")
    eq(AHLEDGER_DB.sales[1].char, "Corin Duskmane-PvP", "live: the records came over")
    -- the surname as the realm, then the full name
    fresh(); U.ResetCharCache(); nm, rl = "Brynna", "Vale"
    eq(U.Char(), "Brynna-Vale", "live: the surname as the realm")
    AHLEDGER_DB.gold = { ["Brynna-Vale"] = { [D - 3] = 5 } }
    AHLEDGER_DB.sales = { { char = "Brynna-Vale", house = "PvP-Alliance" } }
    AHLEDGER_DB.gold["Brynna Vale-PvP"] = { [D - 1] = 7 }
    nm, rl = "Brynna Vale", "PvP"
    eq(U.Char(), "Brynna Vale-PvP", "live: the full name later")
    eq(AHLEDGER_DB.gold["Brynna-Vale"], nil, "live: the surname-as-realm key merged at once")
    eq(AHLEDGER_DB.sales[1].char, "Brynna Vale-PvP", "live: its records came over")
    UnitName, GetRealmName, UnitFullName = oName, oRealm, oFull
    U.ResetCharCache()
  end

  -- ## The name the Net worth panel shows
  eq(A.Inventory.ShortName("Corin-Duskmane", { "Corin-Duskmane", "Brynna Vale-PvP" }), "Corin Duskmane",
    "a surname as the realm is listed with its surname beside a ruleset character")
  eq(A.Inventory.ShortName("Brynna Vale-PvP", { "Corin-Duskmane", "Brynna Vale-PvP" }), "Brynna Vale-PvP", "a full key: as before")
  eq(A.Inventory.ShortName("Corin-PvP", { "Corin-PvP", "Brynna Vale-PvP" }), "Corin", "a first name on a ruleset: as before")
  eq(A.Inventory.ShortName("Ann-Stormrage", { "Ann-Stormrage", "Bob-Stormrage" }), "Ann", "real realms only: as before")
  eq(A.Inventory.ShortName("Corin-Duskmane"), "Corin", "no list to tell from: as before")
end

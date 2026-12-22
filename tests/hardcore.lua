-- Tests for the Hardcore ruleset (FAL-649): Self-Found turns off what such a character cannot do (the AH, mail, trade),
-- only on a Hardcore character; Hardcore characters and the other rulesets' never count together; a dead Hardcore
-- character moved to another ruleset keeps its history under the new key. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local U, Q, M, DB, W = A.Util, A.Query, A.Modules, A.DB, A.Wallet
  local D = W.DayOf(NOW)
  local saved = { UnitName = UnitName, GetRealmName = GetRealmName, Enum = Enum, C_GameRules = C_GameRules,
    C_PlayerInfo = C_PlayerInfo, C_UnitAuras = C_UnitAuras, UnitBuff = UnitBuff, UnitIsDeadOrGhost = UnitIsDeadOrGhost }
  local SELF_FOUND = 431567
  local hc, buff = false, false
  Enum = { GameRule = { PvPRuleset = 1, RPRuleset = 2, HardcoreRuleset = 3 } }
  C_GameRules = { IsGameRuleActive = function(id) if id == 3 then return hc end return id == 1 and not hc end }
  C_PlayerInfo = nil
  C_UnitAuras = { GetPlayerAuraBySpellID = function(id) if buff and id == SELF_FOUND then return { spellId = id } end end }
  UnitBuff = nil
  -- log in as name ("First Surname"), on Hardcore or PvP, Self-Found or not
  local function login(name, isHC, sf)
    hc, buff = isHC, sf
    UnitName = function() return name end
    GetRealmName = function() return isHC and "Hardcore" or "PvP" end
    U.ResetCharCache()
    A.Data.Changed()
    return U.Char()
  end

  -- ## Self-Found: read only on a Hardcore character
  fresh()
  eq(login("Bob Jones", false, true), "Bob Jones-PvP", "a PvP character")
  eq(U.SelfFound(), false, "another ruleset: never Self-Found, whatever the auras say")
  eq(M.On("sniper"), true, "another ruleset: the Sniper stays on")
  eq(M.Blocked("sniper"), nil, "another ruleset: no Self-Found note on a card")
  login("Anna Smith", true, false)
  eq(U.SelfFound(), false, "Hardcore without the Self-Found buff")
  eq(M.On("sniper"), true, "Hardcore, not Self-Found: the Sniper stays on")
  eq(login("Dan Solo", true, true), "Dan Solo-Hardcore", "a Hardcore character")
  eq(U.SelfFound(), true, "Hardcore with the Self-Found Adventurer buff")
  for _, k in ipairs({ "sniper", "ahpanel", "sellguard", "shopping", "mailhelper" }) do
    eq(M.On(k), false, "Self-Found: " .. k .. " is off")
    eq(type(M.Blocked(k)), "string", "Self-Found: " .. k .. "'s card says why")
  end
  for _, k in ipairs({ "crafts", "bags", "disenchant", "tooltip", "mailexpiry" }) do
    eq(M.On(k), true, "Self-Found: " .. k .. " stays on")
  end
  local mods = DB.Get().settings.modules
  eq(type(mods) == "table" and mods.sniper or nil, nil, "Self-Found writes no module setting (the switch is per account)")
  eq(M.Set("sniper", false), true, "Self-Found: the Sniper can still be switched off for the account")
  eq(DB.Get().settings.modules.sniper, false, "...and the account switch is written")
  M.Set("sniper", true)
  eq(DB.Get().settings.modules.sniper, nil, "...and switched back on")
  eq(DB.Get().selfFound["Dan Solo-Hardcore"], true, "the Self-Found character is remembered")
  eq(A.Plan.KindOn("buy"), false, "Self-Found: no Buy to resell rows")
  eq(A.Plan.KindOn("de"), false, "Self-Found: no Buy to disenchant rows")
  eq(A.Plan.KindOn("craft"), true, "Self-Found: craft rows stay")
  -- the buff gone (Self-Found turned off at an Apprentice Watcher): the next aura change turns everything back on
  buff = false
  U.RefreshSelfFound("UNIT_AURA", "player")
  eq(U.SelfFound(), false, "Self-Found turned off")
  eq(M.On("sniper"), true, "...the Sniper is back")
  eq(DB.Get().selfFound["Dan Solo-Hardcore"], nil, "...and the mark is gone")
  -- the game's own call wins over the buff when the client has it
  C_PlayerInfo = { IsSelfFoundActive = function() return true end }
  login("Dan Solo", true, false)
  eq(U.SelfFound(), true, "C_PlayerInfo.IsSelfFoundActive is read first")
  C_PlayerInfo = { IsSelfFoundActive = function() error("boom") end }
  login("Dan Solo", true, true)
  eq(U.SelfFound(), true, "a throwing call falls back to the buff")
  C_PlayerInfo, C_UnitAuras = nil, nil
  UnitBuff = function(unit, i)
    if unit == "player" and i == 1 then return "Well Fed", nil, 1, nil, 0, 0, nil, nil, nil, 19705 end
    if unit == "player" and i == 2 and buff then return "Self-Found Adventurer", nil, 1, nil, 0, 0, nil, nil, nil, SELF_FOUND end
  end
  login("Dan Solo", true, true)
  eq(U.SelfFound(), true, "without C_UnitAuras: the buff list is read")
  login("Dan Solo", true, false)
  U.RefreshSelfFound("PLAYER_ENTERING_WORLD", "player")
  eq(U.SelfFound(), false, "...and a list without the buff, once in the world, is not Self-Found")
  UnitBuff = nil
  C_UnitAuras = { GetPlayerAuraBySpellID = function(id) if buff and id == SELF_FOUND then return { spellId = id } end end }
  -- a read before the auras load says false: it keeps the saved mark and never erases it
  login("Dan Solo", true, true)
  eq(U.SelfFound(), true, "Self-Found again")
  login("Dan Solo", true, false)
  eq(U.SelfFound(), true, "before entering the world: a false read keeps the saved Self-Found mark")
  eq(DB.Get().selfFound["Dan Solo-Hardcore"], true, "...and does not erase it")
  eq(M.On("sniper"), false, "...so the Sniper stays off")
  U.RefreshSelfFound("PLAYER_ENTERING_WORLD", "player")
  eq(U.SelfFound(), false, "in the world: the read counts")
  eq(M.On("sniper"), true, "...and the Sniper is back")
  -- a first read that differs from the answer the modules saw lays them out again
  local notified = 0
  M.Subscribe(function() notified = notified + 1 end)
  local auras = C_UnitAuras
  C_UnitAuras = nil
  login("Eve New", true, true)
  eq(U.SelfFound(), false, "nothing readable, nothing saved: not Self-Found yet")
  C_UnitAuras = auras
  U.RefreshSelfFound("UNIT_AURA", "player")
  eq(U.SelfFound(), true, "the first read finds the buff")
  eq(notified > 0, true, "...and the modules are laid out again")
  notified = 0
  login("Eve New", true, true)
  U.RefreshSelfFound("PLAYER_ENTERING_WORLD", "player")
  eq(notified, 0, "a first read that matches the saved answer lays nothing out")

  -- ## Self-Found: the sell advice has no AH way
  do
    fresh()
    local SA, H, Mk = A.SellAdvisor, A.History, A.Market
    local realVP, realValue = H.VendorPrice, Mk.ValueOf
    H.VendorPrice = function() return 100 end
    Mk.ValueOf = function() return { value = 500000 } end
    local function verdict() return SA.Evaluate({ itemID = 777002, name = "Test Item" }, SA.Context(DB.Get(), NOW, "faction")) end
    login("Anna Smith", true, false)
    local v = verdict()
    eq(v and v.options and v.options.ah ~= nil, true, "Hardcore, not Self-Found: the AH is a way to sell")
    login("Dan Solo", true, true)
    v = verdict()
    eq(v and v.options and v.options.ah, nil, "Self-Found: no AH way")
    eq(v and v.bound, nil, "Self-Found: the item is not called bound")
    H.VendorPrice, Mk.ValueOf = realVP, realValue
  end

  -- ## The Hardcore levelling watch group (FAL-664): the target dummies, on a Hardcore character that can use the AH
  do
    fresh()
    local E = A.WorldEvents
    local function items(g) return g and table.concat(g.items, ",") or "none" end
    login("Bob Jones", false, false)
    eq(#E.WatchGroups(), 0, "PvP: no event watch group")
    eq(E.WatchGroup("event:hardcore"), nil, "PvP: the Hardcore group cannot be opened by its id")
    login("Anna Smith", true, false)
    local gs = E.WatchGroups()
    eq(#gs, 1, "Hardcore: one event watch group")
    eq(gs[1] and gs[1].id, "event:hardcore", "Hardcore: its id")
    eq(items(gs[1]), "4366,4392,16023", "Hardcore: Target Dummy, Advanced and Masterwork Target Dummy, as item keys")
    eq(gs[1] and gs[1].name, "Hardcore levelling", "Hardcore: its name")
    eq(type(gs[1] and gs[1].note), "string", "Hardcore: a note says why it is watched")
    eq(items(E.WatchGroup("event:hardcore")), "4366,4392,16023", "Hardcore: found by its id")
    gs[1].items[1] = "1"
    eq(items(E.WatchGroup("event:hardcore")), "4366,4392,16023", "a caller's change does not reach the data")
    eq(#(DB.Get().settings.watchGroups or {}) <= 1, true, "nothing is saved in the account's watch groups")
    login("Dan Solo", true, true)
    eq(#E.WatchGroups(), 0, "Self-Found: no event watch group (no AH)")
  end

  -- ## Self-Found: no deals that buy on the AH, in the Disenchant and Vendor tabs either (FAL-656)
  do
    fresh()
    local DD, VD = A.DEDeals, A.VendorDeals
    local function computes()
      local db = DB.Get()
      local _, de = DD.Compute({ db = db, now = NOW, keys = {} })
      local _, vd = VD.Compute({ db = db, now = NOW, keys = {} })
      local _, craft = VD.CraftCompute({ db = db, now = NOW, recipes = {} })
      return de, vd, craft
    end
    login("Anna Smith", true, false)
    local de, vd, craft = computes()
    eq(de.selfFound or vd.selfFound or craft.selfFound, nil, "Hardcore, not Self-Found: the deal walks run")
    login("Dan Solo", true, true)
    local rows, st = DD.Compute({})
    eq(#rows, 0, "Self-Found: no Disenchant deals")
    eq(st.selfFound and not st.pending, true, "...and no walk starts")
    rows, st = VD.Compute({ page = true })
    eq(#rows, 0, "Self-Found: no Vendor deals")
    eq(st.selfFound and not st.pending, true, "...and no walk starts")
    rows, st = VD.CraftCompute({})
    eq(#rows, 0, "Self-Found: no Craft for vendor rows (their materials come from the AH)")
    eq(st.selfFound, true, "...and the stats say why")
    de, vd, craft = computes()
    eq(de.selfFound and vd.selfFound and craft.selfFound, true, "Self-Found: a call with its own data is empty too")
  end

  -- ## Hardcore and the other rulesets never count together
  local function world()
    fresh()
    local db = DB.Get()
    db.gold = { ["Anna Smith-Hardcore"] = { [D] = 100 }, ["Dan Solo-Hardcore"] = { [D] = 200 },
      ["Bob Jones-PvP"] = { [D] = 300 }, ["Cara Lee-Normal"] = { [D] = 400 } }
    db.inv = { ["Anna Smith-Hardcore"] = { bags = { [2589] = 1 } }, ["Dan Solo-Hardcore"] = { bags = { [2589] = 10 } },
      ["Bob Jones-PvP"] = { bags = { [2589] = 100 } }, ["Cara Lee-Normal"] = { bags = { [2589] = 1000 } } }
    db.selfFound = { ["Dan Solo-Hardcore"] = true }
    db.knownRecipes = { ["Anna Smith-Hardcore"] = { [7] = true, [8] = true }, ["Bob Jones-PvP"] = { [7] = true } }
    db.cooldowns = { ["Anna Smith-Hardcore"] = { [18560] = { name = "Mooncloth", readyAt = NOW + 60 } },
      ["Bob Jones-PvP"] = { [18560] = { name = "Mooncloth", readyAt = NOW + 120 } } }
    return db
  end
  local function chars(db) return table.concat(W.Chars(db, nil, "gold"), ",") end
  local function own(name) return A.Other.IsOwn(name, A.Other.OwnSet(DB.Get())) end
  local db = world()
  login("Bob Jones", false, false)
  eq(chars(db), "Bob Jones-PvP,Cara Lee-Normal", "PvP: net worth has no Hardcore character")
  eq((A.Inventory.Holdings(db, NOW))[2589], 1100, "PvP: holdings have no Hardcore character's")
  eq(own("Anna Smith"), false, "PvP: a mail from a Hardcore character is no own transfer")
  eq(own("Cara Lee"), true, "PvP: a Normal alt still is")
  eq(table.concat(A.RecipeSources.Chars(db), ","), "Bob Jones-PvP", "PvP: no Hardcore recipe knower")
  eq(table.concat(A.Crafting.KnownBy(db, 7, {}, {}), ","), "Bob Jones-PvP", "PvP: a Hardcore knower is not listed")
  eq(A.RecipeSources.KnownSpells(db)[8], nil, "PvP: a recipe only a Hardcore character knows is not known")
  local function cdChars() local t = {}; for _, r in ipairs(A.Cooldowns.List(db, NOW)) do t[#t + 1] = r.char end; return table.concat(t, ",") end
  eq(cdChars(), "Bob Jones-PvP", "PvP: no Hardcore character's cooldown")
  eq(Q.IsIgnored("Anna Smith-Hardcore"), true, "PvP: a Hardcore character is out of totals")
  eq(Q.MarkedIgnored("Anna Smith-Hardcore"), false, "...but not marked ignored in Settings")
  eq(U.OtherRuleset("Anna Smith-Hardcore"), true, "PvP: the Settings character list leaves a Hardcore character out")
  eq(U.OtherRuleset("Cara Lee-Normal"), false, "PvP: ...and lists a Normal one")
  login("Anna Smith", true, false)
  eq(chars(db), "Anna Smith-Hardcore", "Hardcore: no other ruleset's character, no Self-Found alt")
  eq((A.Inventory.Holdings(db, NOW))[2589], 1, "Hardcore: holdings are the Hardcore characters' only")
  eq(own("Bob Jones"), false, "Hardcore: a PvP character is no own transfer")
  eq(table.concat(A.RecipeSources.Chars(db), ","), "Anna Smith-Hardcore", "Hardcore: no PvP recipe knower")
  eq(A.RecipeSources.KnownSpells(db)[8], true, "Hardcore: its own recipes are known")
  eq(cdChars(), "Anna Smith-Hardcore", "Hardcore: no PvP character's cooldown")
  login("Dan Solo", true, true)
  eq(chars(db), "Dan Solo-Hardcore", "Self-Found: the character alone")
  eq((A.Inventory.Holdings(db, NOW))[2589], 10, "Self-Found: its own holdings only")
  eq(own("Anna Smith"), false, "Self-Found: a Hardcore alt is no own transfer")

  -- ## Death on Hardcore is recorded; on another ruleset it is not
  fresh()
  UnitIsDeadOrGhost = function() return true end
  login("Bob Jones", false, false)
  A.Gold.RecordDeath()
  eq(next(DB.Get().hcDead), nil, "a death on PvP is not recorded")
  login("Anna Smith", true, false)
  A.Gold.RecordDeath()
  eq(DB.Get().hcDead["Anna Smith-Hardcore"], NOW, "a dead Hardcore character is recorded")
  UnitIsDeadOrGhost = function() return false end
  A.Gold.RecordDeath()
  eq(DB.Get().hcDead["Anna Smith-Hardcore"], nil, "a Hardcore character seen alive (a new one of that name): the mark goes")

  -- ## A dead Hardcore character moved to another ruleset keeps its history
  local function moved()
    return {
      classes = { ["Anna Smith-Hardcore"] = "MAGE", ["Anna Smith-PvP"] = "MAGE" },
      gold = { ["Anna Smith-Hardcore"] = { [D - 9] = 100, [D - 6] = 150 }, ["Anna Smith-PvP"] = { [D - 2] = 160, [D] = 170 } },
      inv = { ["Anna Smith-Hardcore"] = { bags = { [2589] = 3 }, t = { bags = 5 } } },
      hcDead = { ["Anna Smith-Hardcore"] = NOW - 6 * 86400 },
      sales = { { char = "Anna Smith-Hardcore", house = "Hardcore-Alliance" } },
      settings = {}, applied = {},
    }
  end
  db = moved()
  eq(DB.MergeCharKeys(db) > 0, true, "transfer: the Hardcore key moves")
  eq(db.gold["Anna Smith-Hardcore"], nil, "transfer: no Hardcore key left")
  eq(db.gold["Anna Smith-PvP"][D - 9], 100, "transfer: the Hardcore gold history follows")
  eq(db.gold["Anna Smith-PvP"][D], 170, "transfer: the new key's own days stay")
  eq(db.sales[1].char, "Anna Smith-PvP", "transfer: a sale follows the character")
  eq(db.sales[1].house, "Hardcore-Alliance", "transfer: ...and stays on the Hardcore AH it was made on")
  eq(DB.MergeCharKeys(db), 0, "transfer: a second run changes nothing")
  db = moved(); db.hcDead = {}
  DB.MergeCharKeys(db)
  eq(db.gold["Anna Smith-Hardcore"] ~= nil, true, "no death seen: both keys stay")
  db = moved(); db.classes["Anna Smith-PvP"] = "ROGUE"
  DB.MergeCharKeys(db)
  eq(db.gold["Anna Smith-Hardcore"] ~= nil, true, "another class: both keys stay")
  db = moved(); db.gold["Anna Smith-PvP"][D - 8] = 90
  DB.MergeCharKeys(db)
  eq(db.gold["Anna Smith-Hardcore"] ~= nil, true, "the other key played while the Hardcore one did: both stay")
  db = moved()
  db.classes["Anna Smith-Normal"] = "MAGE"; db.gold["Anna Smith-Normal"] = { [D - 1] = 10 }
  DB.MergeCharKeys(db)
  eq(db.gold["Anna Smith-Hardcore"] ~= nil, true, "two rulesets could be the one it moved to: no guess")
  -- a key the first-name merge moves this run is never the transfer's target (nor overwritten)
  db = {
    classes = { ["Anna-Hardcore"] = "MAGE", ["Anna-PvP"] = "MAGE", ["Anna Smith-PvP"] = "MAGE" },
    gold = { ["Anna-Hardcore"] = { [D - 9] = 100, [D - 6] = 150 }, ["Anna-PvP"] = { [D - 3] = 155 },
      ["Anna Smith-PvP"] = { [D - 2] = 160, [D] = 170 } },
    hcDead = { ["Anna-Hardcore"] = NOW - 6 * 86400 },
    settings = {}, applied = {},
  }
  DB.MergeCharKeys(db)
  eq(db.gold["Anna Smith-PvP"][D - 3], 155, "the first-name merge still runs")
  eq(db.gold["Anna-Hardcore"] ~= nil, true, "...and the transfer does not move onto the key it moved away")

  UnitName, GetRealmName, Enum, C_GameRules = saved.UnitName, saved.GetRealmName, saved.Enum, saved.C_GameRules
  C_PlayerInfo, C_UnitAuras, UnitBuff, UnitIsDeadOrGhost = saved.C_PlayerInfo, saved.C_UnitAuras, saved.UnitBuff, saved.UnitIsDeadOrGhost
  U.ResetCharCache()
  fresh()
end

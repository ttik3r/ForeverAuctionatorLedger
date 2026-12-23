-- SkillUp Forever (FAL-497, FAL-502): the adapter (Integration/SkillUp.lua) against a stubbed SkillUpForever.API (loaded, loading,
-- none, missing, poisoned, wrong version, bad answers), the trainer rows with its learn skill and fee, its colour thresholds
-- for the planner, and the trainer fees in a climb. Loaded by tests/run.lua.
return function(A, eq, fresh, NOW)
  local SU, RS, LU = A.SkillUp, A.RecipeSources, A.LevelUp
  local saved = SkillUpForever

  -- a stub of the API: fake.req[spell] / fake.skill[spell] answer, fake.state = "loading" | "none" answers that instead
  local fake, calls, subs
  local function install(extra)
    fake = { req = {}, skill = {}, chars = {}, learned = {}, parts = {}, routes = {}, state = nil }
    calls, subs = { req = 0, skill = 0, subscribe = 0, chars = 0, knows = 0, mats = 0, subs = 0, routes = 0 }, {}
    local api = {
      version = 1,
      RecipeRequirement = function(spell)
        calls.req = calls.req + 1
        if fake.state then return nil, fake.state end
        local r = fake.req[spell]
        if r == nil then return nil, "none" end
        return r
      end,
      RecipeSkill = function(spell)
        calls.skill = calls.skill + 1
        if fake.state then return nil, fake.state end
        local r = fake.skill[spell]
        if r == nil then return nil, "none" end
        return r
      end,
      RequiredMaterials = function(spell, n)
        calls.mats = calls.mats + 1
        if fake.state then return nil, fake.state end
        local p = fake.parts[spell]
        if not p or n ~= 1 then return nil, "none" end
        return p.mats
      end,
      SubComponents = function(spell, n)
        calls.subs = calls.subs + 1
        if fake.state then return nil, fake.state end
        local p = fake.parts[spell]
        if not p or n ~= 1 then return nil, "none" end
        return p.subs
      end,
      ShoppingList = function()
        calls.routes = calls.routes + 1
        if fake.state then return nil, fake.state end
        return fake.routes
      end,
      Characters = function()
        calls.chars = calls.chars + 1
        if fake.state then return nil, fake.state end
        return fake.chars
      end,
      Knows = function(key, spell)
        calls.knows = calls.knows + 1
        if fake.state then return nil, fake.state end
        if type(key) ~= "string" or type(spell) ~= "number" then return nil, "invalid" end
        return fake.learned[key] ~= nil and fake.learned[key][spell] == true
      end,
      Subscribe = function(cb) calls.subscribe = calls.subscribe + 1; subs[#subs + 1] = cb; return function() end end,
    }
    for k, v in pairs(extra or {}) do api[k] = v end
    SkillUpForever = { API = api }
    SU.Reset()
  end
  local function fire() for _, cb in ipairs(subs) do cb({ professions = true, shopping = true }) end end
  local function quietly(fn) -- Data.Changed would refresh every view
    local real = A.Data.Changed
    A.Data.Changed = function() end
    fn()
    A.Data.Changed = real
  end

  -- ## The adapter degrades to no answer ------------------------------------------------------------------------
  SkillUpForever = nil
  SU.Reset()
  eq(SU.Available(), false, "no SkillUp: not available")
  eq(SU.Requirement(2153), nil, "no SkillUp: no requirement")
  eq(SU.Levels(2153), nil, "no SkillUp: no thresholds")
  local function trainerAnswer() return { skill = 5, source = "trainer" } end
  local noAnswer = {
    ["global is no table"] = function() return "junk" end,
    ["no API"] = function() return {} end,
    ["API is no table"] = function() return { API = 5 } end,
    ["another API version"] = function() return { API = { version = 2, RecipeRequirement = trainerAnswer } } end,
    ["no version"] = function() return { API = { RecipeRequirement = trainerAnswer } } end,
    ["functions missing"] = function() return { API = { version = 1 } } end,
    ["functions are no functions"] = function() return { API = { version = 1, RecipeRequirement = 5, RecipeSkill = "x", Subscribe = true } } end,
    ["functions raise"] = function() return { API = { version = 1, RecipeRequirement = function() error("boom") end,
      RecipeSkill = function() error("boom") end, Subscribe = function() error("boom") end } } end,
    ["API poisoned"] = function()
      return { API = setmetatable({}, { __index = function() error("poisoned") end }) }
    end,
    ["global poisoned"] = function()
      return setmetatable({}, { __index = function() error("poisoned") end })
    end,
  }
  for name, make in pairs(noAnswer) do
    SkillUpForever = make()
    SU.Reset()
    local ok, req = pcall(SU.Requirement, 2153)
    eq(ok and req == nil, true, "requirement nil: " .. name)
    local ok2, lv = pcall(SU.Levels, 2153)
    eq(ok2 and lv == nil, true, "levels nil: " .. name)
    eq(pcall(SU.Available), true, "available does not raise: " .. name)
  end
  SkillUpForever = nil
  SU.Reset()
  eq(SU.Requirement("2153"), nil, "a name is no spell"); eq(SU.Levels(nil), nil, "nil is no spell")

  -- ## What it answers -----------------------------------------------------------------------------------------
  install()
  eq(SU.Available(), true, "available")
  fake.req[100] = { skill = 57, source = "trainer", trainerFee = 12345 }
  fake.req[101] = { skill = 30, source = "item", recipeItem = 9999, trainerFee = 50 }
  fake.req[102] = { skill = 20, source = "trainer", trainerFee = 0 }
  local r = SU.Requirement(100)
  eq(r and r.skill == 57 and r.source == "trainer" and r.fee == 12345 and r.recipeItem == nil, true, "a trainer recipe: skill and fee")
  r = SU.Requirement(101)
  eq(r and r.skill == 30 and r.source == "item" and r.fee == nil and r.recipeItem == 9999, true, "an item recipe: skill and recipe item, no fee")
  r = SU.Requirement(102)
  eq(r and r.skill == 20 and r.fee == nil, true, "a fee of 0 is no price")
  eq(calls.subscribe, 1, "subscribed once")
  SU.Requirement(100); SU.Requirement(101)
  eq(calls.req, 3, "an answer is kept")
  eq(SU.Requirement(103), nil, "unknown spell: none")
  SU.Requirement(103)
  eq(calls.req, 4, "a none answer is kept too")
  for i, bad in ipairs({ { skill = "x", source = "trainer" }, { skill = 0, source = "trainer" }, { skill = -4, source = "trainer" },
      { skill = 0 / 0, source = "trainer" }, { skill = math.huge, source = "trainer" }, { skill = 40, source = "moon" }, { skill = 40 },
      "junk", 5, {} }) do
    fake.req[200 + i] = bad
    eq(SU.Requirement(200 + i), nil, "a bad requirement answer is no answer: " .. i)
  end
  fake.req[300] = { skill = 40.7, source = "trainer", trainerFee = "12" }
  r = SU.Requirement(300)
  eq(r and r.skill == 40 and r.fee == nil, true, "a whole skill; a fee that is no number is no price")
  fake.req[301] = { skill = 40, source = "trainer", trainerFee = -5 }
  eq(SU.Requirement(301).fee, nil, "a negative fee is no price")

  fake.skill[100] = { orange = 40, yellow = 60, green = 75, grey = 90, chanceBonus = 0 }
  fake.skill[101] = { yellow = 60, grey = 90 }
  fake.skill[102] = { orange = 1, yellow = 90, green = 80, grey = 60 }
  fake.skill[103] = { yellow = "60", grey = 90 }
  fake.skill[104] = "junk"
  local lv = SU.Levels(100)
  eq(lv and lv.orange == 40 and lv.yellow == 60 and lv.green == 75 and lv.grey == 90, true, "thresholds")
  lv = SU.Levels(101)
  eq(lv and lv.yellow == 60 and lv.grey == 90 and lv.green == 75 and lv.orange == nil, true, "no orange; green is the midpoint when not given")
  eq(SU.Levels(102), nil, "yellow above grey is no answer")
  eq(SU.Levels(103), nil, "a threshold that is no number is no answer")
  eq(SU.Levels(104), nil, "a bad table is no answer")
  eq(SU.Levels(105), nil, "unknown: none")
  local n = calls.skill
  SU.Levels(100); SU.Levels(105)
  eq(calls.skill, n, "thresholds are kept, none too")

  -- ## Working Overtime (FAL-661): RecipeSkill's chance factor, the character's, so one for every recipe ----------------
  install()
  eq(SU.Chance(105), nil, "a recipe SkillUp does not know: no factor yet")
  fake.skill[100] = { yellow = 60, grey = 90, chanceBonus = 20, chanceMultiplier = 1.2 }
  local mul, add = SU.Chance(100)
  eq(mul == 1.2 and add == 0, true, "the multiplier; the legacy bonus is not added on top")
  mul, add = SU.Chance(105)
  eq(mul == 1.2 and add == 0, true, "once known, any recipe reads it")
  local asked = calls.skill
  SU.Chance(100); SU.Levels(100)
  eq(calls.skill, asked, "kept with the thresholds")
  -- the player turns the estimate off in SkillUp: its callback reads the factor again, and the views refresh on a change
  local refreshed, realChanged0 = 0, A.Data.Changed
  A.Data.Changed = function() refreshed = refreshed + 1 end
  fake.skill[100].chanceMultiplier, fake.skill[100].chanceBonus = 1, 0
  fire()
  mul, add = SU.Chance(100)
  eq(mul == 1 and add == 0, true, "off: 1 and no bonus")
  eq(refreshed, 1, "a changed factor refreshes the views")
  eq(calls.skill, asked + 1, "one RecipeSkill per callback")
  fire()
  eq(refreshed, 1, "an unchanged factor (a bag change) refreshes nothing")
  A.Data.Changed = realChanged0
  -- an older SkillUp: no multiplier, the additive bonus in percentage points
  install()
  fake.skill[100] = { yellow = 60, grey = 90, chanceBonus = 20 }
  mul, add = SU.Chance(100)
  eq(mul == 1 and add == 0.2, true, "no multiplier: chanceBonus, as a share")
  install()
  fake.skill[100] = { yellow = 60, grey = 90 }
  mul, add = SU.Chance(100)
  eq(mul == 1 and add == 0, true, "neither (SkillUp before minor 16): 1 and no bonus")
  for i, bad in ipairs({ "1.2", 0, -1, 0.5, 0 / 0, math.huge, {} }) do
    install()
    fake.skill[100] = { yellow = 60, grey = 90, chanceMultiplier = bad, chanceBonus = 20 }
    mul, add = SU.Chance(100)
    eq(mul == 1 and add == 0.2, true, "a bad multiplier falls back to the bonus: " .. i)
  end
  for i, bad in ipairs({ "20", -5, 0 / 0, math.huge, 101 }) do
    install()
    fake.skill[100] = { yellow = 60, grey = 90, chanceBonus = bad }
    mul, add = SU.Chance(100)
    eq(mul == 1 and add == 0, true, "a bad bonus is none: " .. i)
  end
  SkillUpForever = nil
  SU.Reset()
  eq(SU.Chance(100), nil, "no SkillUp: no factor")

  -- the planner: the factor raises every yellow and green chance (capped at 1), so a point takes fewer crafts
  fresh()
  install()
  local recs = { [100] = { p = "Tailoring", r = { { 10, 1 } }, o = 11, th = { yellow = 50, grey = 70 } } }
  local function climb()
    return LU.Plan(AHLEDGER_DB, { prof = "Tailoring", current = 50, target = 60, recipes = recs, held = {}, cut = 0.05,
      costOf = function() return nil end, marketOf = function() return 10 end, chanceOf = function() return nil end })
  end
  local pct = function(x) return x and math.floor(x * 100 + 0.5) end
  local plain = climb().steps[1]
  eq(plain.crafts, 14, "no factor: 1/1 + 1/0.95 + ... + 1/0.55, 14 crafts")
  eq(pct(plain.chanceFrom) .. ">" .. pct(plain.chanceTo), "100>55", "the chance at the step's first and last point")
  fake.skill[100] = { yellow = 50, grey = 70, chanceMultiplier = 1.2 }
  SU.Reset()
  local boosted = climb().steps[1]
  eq(boosted.crafts, 12, "x1.2, capped at 1: 12 crafts")
  eq(pct(boosted.chanceFrom) .. ">" .. pct(boosted.chanceTo), "100>66", "the chances with the factor")
  fake.skill[100] = { yellow = 50, grey = 70, chanceBonus = 20 }
  SU.Reset()
  eq(pct(climb().steps[1].chanceTo), 75, "an older SkillUp: 55% + 20 points")

  -- ## Loading: never kept, replaced when SkillUp says it is done --------------------------------------------------
  install()
  fake.req[100] = { skill = 57, source = "trainer", trainerFee = 1000 }
  fake.skill[100] = { yellow = 60, grey = 90 }
  fake.state = "loading"
  eq(SU.Requirement(100), nil, "loading: no requirement")
  eq(SU.Levels(100), nil, "loading: no thresholds")
  SU.Requirement(100)
  eq(calls.req, 2, "a loading answer is asked again, not kept")
  local v = SU.Version()
  fake.state = nil
  eq(SU.Requirement(100).skill, 57, "loaded: the answer")
  fake.skill[100] = { yellow = 70, grey = 100 }
  fake.req[100] = { skill = 58, source = "trainer", trainerFee = 1000 }
  eq(SU.Requirement(100).skill, 57, "an answer is kept until SkillUp says its answers changed")
  local changed, realChanged = 0, A.Data.Changed
  A.Data.Changed = function() changed = changed + 1 end
  fire()
  eq(SU.Version(), v + 1, "its change callback after a loading answer moves the version")
  eq(changed, 1, "and tells the views")
  eq(SU.Levels(100).yellow, 70, "and the answers are asked again")
  eq(SU.Requirement(100).skill, 58, "all of them")
  fire(); fire()
  eq(SU.Version(), v + 1, "later callbacks (a bag change moves SkillUp's shopping list) keep what is kept")
  eq(changed, 1, "and tell nobody")
  A.Data.Changed = realChanged

  -- a trainer answer is asked again at each callback (SkillUp 1.24): SkillUp says "trainer" for a recipe only the other
  -- faction's trainers teach until it has read who they are (QuestieDB), then its recipe item
  install()
  fake.req[110] = { skill = 125, source = "trainer", trainerFee = 900 }
  fake.req[111] = { skill = 90, source = "item", recipeItem = 7000 }
  eq(SU.Requirement(110).source, "trainer", "a trainer answer"); SU.Requirement(111)
  v, changed = SU.Version(), 0
  A.Data.Changed = function() changed = changed + 1 end
  fire()
  eq(SU.Version(), v, "the same trainer answer at a callback: nothing moves")
  eq(changed, 0, "and nobody is told")
  fake.req[110] = { skill = 125, source = "item", recipeItem = 7001 }
  fake.req[111] = { skill = 95, source = "item", recipeItem = 7000 }
  local asked = calls.req
  fire()
  eq(calls.req, asked + 1, "a callback asks again only the trainer answers")
  eq(SU.Version(), v + 1, "a trainer answer that turned into an item moves the version")
  eq(changed, 1, "and tells the views")
  local r2 = SU.Requirement(110)
  eq(r2.source == "item" and r2.recipeItem == 7001 and r2.fee == nil, true, "the recipe item is the answer now")
  eq(SU.Requirement(111).skill, 90, "an item answer is kept")
  fake.req[112] = { skill = 10, source = "trainer" }
  SU.Requirement(112)
  fake.req[112] = nil
  fire()
  eq(SU.Requirement(112), nil, "a trainer answer SkillUp no longer gives is dropped")
  eq(SU.Version(), v + 2, "and moves the version")
  A.Data.Changed = realChanged

  -- an API that errors on Subscribe still answers, and is not retried on every read
  install({ Subscribe = function() calls.subscribe = calls.subscribe + 1; error("no") end })
  fake.req[100] = { skill = 12, source = "trainer" }
  eq(SU.Requirement(100).skill, 12, "a failing Subscribe does not stop the answers")
  SU.Requirement(101); SU.Levels(100)
  eq(calls.subscribe, 1, "and is tried once")

  -- ## Trainer rows: the learn skill and the fee ------------------------------------------------------------------
  fresh()
  local db = AHLEDGER_DB
  local spell -- a trainer recipe the data has neither a real skill nor a fee for: its skill is the placeholder estimate
  for sp, raw in pairs(RS.Data().trainer) do if not raw[7] and not raw[8] and raw[4] and (not spell or sp < spell) then spell = sp end end
  local st = RS.StaticTrainer(spell)
  eq(st and st.skillEst, true, "the static row has an estimated skill")
  eq(st.cost, nil, "and no price")
  local function row(rows) for _, x in ipairs(rows) do if x.spell == spell then return x end end end
  local out = st.out
  local function buy(id) return id == out and 100000 or 10, "auctionator" end
  install()
  fake.req[spell] = { skill = 57, source = "trainer", trainerFee = 12345 }
  fake.skill[spell] = { orange = 57, yellow = 73, grey = 111 }
  local tr = RS.Trainer(spell)
  eq(tr.skill == 57 and tr.skillEst == false and tr.cost == 12345 and tr.trainerFee == 12345 and tr.th.yellow == 73, true, "RS.Trainer: SkillUp's answer over the static row")
  eq(tr ~= st and st.skillEst == true and st.cost == nil, true, "the shared static row is untouched")
  eq(RS.Trainer(spell) == tr, true, "kept per spell")
  local r1 = row(RS.LearnRows(db, buy, buy, nil, nil))
  eq(r1 and r1.skill == 57 and r1.skillEst == false, true, "the Can learn row has the real skill, no estimate")
  eq(r1.price == 12345 and r1.trainerFee == 12345, true, "the trainer's fee is its price")
  eq(r1.profit ~= nil and r1.profit > 0 and r1.payback == RS.Payback(12345, r1.profit), true, "and it has a payback")

  SkillUpForever = nil
  SU.Reset()
  r1 = row(RS.LearnRows(db, buy, buy, nil, nil))
  eq(r1.skillEst, true, "without SkillUp the skill is an estimate again")
  eq(r1.price, nil, "no price")
  eq(r1.payback, nil, "no payback")
  eq(r1.trainerFee, nil, "no fee")
  eq(RS.Trainer(spell) == RS.StaticTrainer(spell), true, "RS.Trainer is the static row")

  install()
  fake.state = "loading"
  fake.req[spell] = { skill = 61, source = "trainer", trainerFee = 700 }
  r1 = row(RS.LearnRows(db, buy, buy, nil, nil))
  eq(r1.skillEst == true and r1.price == nil and r1.payback == nil, true, "while SkillUp is loading the row stays as the data has it")
  fake.state = nil
  quietly(fire)
  r1 = row(RS.LearnRows(db, buy, buy, nil, nil))
  eq(r1.skill == 61 and r1.skillEst == false and r1.price == 700, true, "once loaded the row takes the answer")

  -- the data's own real skill stays when SkillUp is silent about the spell; its answer wins when it has one
  local D = RS.Data()
  local realSpell
  for sp, raw in pairs(D.trainer) do if raw[7] and raw[8] and (not realSpell or sp < realSpell) then realSpell = sp end end
  local realSkill, realFee = D.trainer[realSpell][7], D.trainer[realSpell][8]
  install()
  eq(RS.Trainer(realSpell).skill, realSkill, "SkillUp silent: the data's real skill")
  fake.req[realSpell] = { skill = realSkill + 5, source = "trainer" }
  SU.Reset()
  eq(RS.Trainer(realSpell).skill, realSkill + 5, "SkillUp's skill wins over the data's")
  eq(RS.Trainer(realSpell).cost, realFee, "SkillUp gives no fee: the fee players saw in Forever")

  -- ## Thresholds: observed > SkillUp > static > estimate -----------------------------------------------------------
  db.recipes = {
    [2389] = { o = 2572, q = 1, r = { { 2318, 1 } }, p = "Tailoring" }, -- no colours of its own
    [2335] = { o = 2459, q = 1, r = { { 785, 2 } }, p = "Alchemy", th = { yellow = 15, grey = 25 } }, -- its own thresholds
    [2332] = { o = 2456, q = 1, r = { { 785, 2 } }, p = "Alchemy", d = { orange = { 1, 30 } } }, -- observed colours, no thresholds
  }
  install()
  fake.skill[2389] = { orange = 30, yellow = 44, grey = 80 }
  fake.skill[2335] = { yellow = 70, grey = 110 }
  local cr = RS.ClimbRecipes(db, "Tailoring")
  eq(cr[2389].th.yellow == 44 and cr[2389].th.grey == 80 and cr[2389].lo == 30, true, "a cached recipe without colours takes SkillUp's thresholds over the static ones")
  eq(db.recipes[2389].th, nil, "the cache is not changed")
  cr = RS.ClimbRecipes(db, "Alchemy")
  eq(cr[2335].th.yellow, 15, "a cached recipe's own thresholds win over SkillUp's")
  eq(cr[2332].th.yellow, RS.StaticLevels(2332).yellow, "observed colours without thresholds: the static ones while SkillUp is silent")
  fake.skill[2332] = { yellow = 33, grey = 66 }
  SU.Reset()
  eq(RS.ClimbRecipes(db, "Alchemy")[2332].th.yellow, 33, "and SkillUp's when it answers")
  eq(RS.PlanRecipes(db)[2389].th.yellow, 44, "the planner's recipes (/fal levelup) take them too")
  SkillUpForever = nil
  SU.Reset()
  eq(RS.ClimbRecipes(db, "Tailoring")[2389].th.yellow, 50, "without SkillUp: the static ones")
  db.recipes = {}

  -- a trainer recipe: its thresholds from SkillUp, its learn skill as lo (no estimate)
  install()
  fake.req[spell] = { skill = 57, source = "trainer", trainerFee = 12345 }
  fake.skill[spell] = { orange = 57, yellow = 73, grey = 111 }
  local tprof = st.prof
  local trc = RS.ClimbRecipes(db, tprof)[spell]
  eq(trc.th.yellow == 73 and trc.lo == 57 and trc.loEst == nil, true, "a trainer recipe climbs from SkillUp's skill and colours")
  eq(RS.TrainerRecipes(tprof)[spell].th.yellow, st.th.yellow, "the shared trainer recipes are untouched")
  SkillUpForever = nil
  SU.Reset()
  trc = RS.ClimbRecipes(db, tprof)[spell]
  eq(trc.loEst == true and trc.fee == nil and trc.th.yellow == st.th.yellow, true, "without SkillUp: an estimated lo, the static colours, no fee")

  -- ## Trainer fees in the climb (FAL-502) --------------------------------------------------------------------------
  -- the planner pays a recipe's fee once, with its first step, however many crafts it takes
  local src = { costOf = function() return nil end, marketOf = function() return 10 end, chanceOf = function() return nil end, cut = 0.05, now = NOW }
  local function plan(recipes, curve)
    return LU.Plan(db, { prof = "Tailoring", current = 10, target = 20, recipes = recipes, held = {}, now = NOW, curve = curve,
      costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut })
  end
  local free = { [1] = { n = "Free", p = "Tailoring", o = 100, q = 1, r = { { 10, 1 } }, th = { yellow = 5, grey = 40 } } }
  local paid = { [1] = { n = "Free", p = "Tailoring", o = 100, q = 1, r = { { 10, 1 } }, th = { yellow = 5, grey = 40 }, fee = 5000 } }
  local cf, cp = {}, {}
  local pf, pp = plan(free, cf), plan(paid, cp)
  eq(pf.fees, 0, "no fee: no fees")
  eq(pp.fees, 5000, "the plan's fees: once")
  eq(#pp.steps, 1, "one step")
  eq(pp.steps[1].fee, 5000, "on the recipe's step")
  eq(pp.steps[1].crafts > 1, true, "of several crafts")
  eq(pp.net, pf.net + 5000, "the fee is in the net")
  eq(pp.gross, pf.gross + 5000, "and in the gross, so cost, resale and net still add up")
  eq(pp.steps[1].gross - pp.steps[1].credit, pp.steps[1].net, "a step's net is its gross less its credit")
  for s = 11, 20 do
    eq(cp.net[s], cf.net[s] + 5000, "the curve to " .. s .. " carries the fee")
    eq(cp.fee[s], 5000, "and says so at " .. s)
  end
  eq(cf.fee[15], 0, "a plan without fees says 0")
  eq(plan({ [1] = { n = "Free", p = "Tailoring", o = 100, q = 1, r = { { 10, 1 } }, th = { yellow = 5, grey = 40 }, fee = 0 } }).fees, 0, "a fee of 0 is nothing")

  -- the climb: a trainer recipe of a profession nobody has, no fee for a recipe some character knows
  local prof = "Leatherworking"
  local feeCopper = 900
  local function feeInstall()
    install()
    local realReq = SkillUpForever.API.RecipeRequirement
    SkillUpForever.API.RecipeRequirement = function(sp)
      local t = RS.StaticTrainer(sp)
      if t then return { skill = math.max(1, t.th.yellow - 45), source = "trainer", trainerFee = feeCopper } end -- the starter recipes are learned at 1
      return realReq(sp)
    end
    SU.Reset()
  end
  feeInstall()
  local cr2 = RS.ClimbRecipes(db, prof)
  local nFee, nTrainer, victim = 0, 0, nil
  for sp, rec in pairs(cr2) do
    if rec.tr then
      nTrainer = nTrainer + 1
      if rec.fee == 900 then nFee = nFee + 1; victim = victim or sp end
    end
  end
  eq(nTrainer > 5 and nFee == nTrainer, true, "every trainer recipe nobody knows has its fee: " .. nFee .. " of " .. nTrainer)
  db.knownRecipes = { ["A-Realm"] = { [victim] = true } }
  eq(RS.ClimbRecipes(db, prof)[victim].fee, nil, "no fee for a recipe a character knows")
  eq(RS.KnownSpells(db)[victim], true, "KnownSpells names it")
  db.knownRecipes = {}
  db.recipes = { [victim] = { o = 1, q = 1, r = { { 10, 1 } }, p = prof, th = { yellow = 5, grey = 9 }, kb = { ["B-Realm"] = true } } }
  eq(RS.KnownSpells(db)[victim], true, "and so does the recipe cache's knower")
  eq(RS.ClimbRecipes(db, prof)[victim].fee, nil, "a cached recipe has no fee")
  db.recipes = {}

  local function climbRows(s)
    local flat = function() return 100, "auctionator" end
    local rows = RS.LearnRows(db, flat, flat, nil, nil, nil)
    RS.AddClimbs(db, rows, s)
    return rows
  end
  SkillUpForever = nil
  SU.Reset()
  local nWith = 0
  for _, x in ipairs(climbRows(src)) do if x.climbFee then nWith = nWith + 1 end end
  eq(nWith > 0, true, "without SkillUp the climbs carry the trainer fees players saw in Forever: " .. nWith)
  feeInstall()
  local checked = 0
  for _, x in ipairs(climbRows(src)) do
    if x.prof == prof and x.climb and x.climbFee and checked < 8 and x.skill % 5 == 0 then
      checked = checked + 1
      local p = LU.Plan(db, { prof = prof, current = x.climbFrom, target = x.skill, recipes = RS.ClimbRecipes(db, prof), held = {}, now = NOW,
        costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut })
      eq(x.climbFee, p.fees, "the row's climb fees are the plan's: skill " .. x.skill)
      eq(x.climb, math.max(0, p.net), "and the climb is the plan's net, fees in it")
      eq(x.climbFee % 900, 0, "whole fees")
    end
  end
  eq(checked > 0, true, "climbs with fees were checked: " .. checked)

  -- a fee of 1g or more is a fee: copper is not a skill number (< 10000)
  eq(plan({ [1] = { n = "Dear", p = "Tailoring", o = 100, q = 1, r = { { 10, 1 } }, th = { yellow = 5, grey = 40 }, fee = 25000 } }, cp).fees, 25000, "a 2g50s fee is in the plan")
  eq(cp.fee[15] == 25000 and cp.net[15] == cf.net[15] + 25000, true, "and in the curve")
  eq(RS.ClimbCost(cp, 15), math.max(0, cp.net[15]), "ClimbCost's net carries it")
  eq(select(3, RS.ClimbCost(cp, 15)), 25000, "and its fees")
  feeCopper = 25000
  feeInstall()
  eq(RS.ClimbRecipes(db, prof)[victim].fee, 25000, "a trainer recipe keeps a 2g50s fee")
  checked = 0
  for _, x in ipairs(climbRows(src)) do
    if x.prof == prof and x.climb and x.climbFee and checked < 4 and x.skill % 5 == 0 then
      checked = checked + 1
      local p = LU.Plan(db, { prof = prof, current = x.climbFrom, target = x.skill, recipes = RS.ClimbRecipes(db, prof), held = {}, now = NOW,
        costOf = src.costOf, marketOf = src.marketOf, chanceOf = src.chanceOf, cut = src.cut })
      eq(x.climbFee, p.fees, "the row's climb fees are the plan's with fees over 1g: skill " .. x.skill)
      eq(x.climbFee > 0 and x.climbFee % 25000 == 0, true, "whole 2g50s fees")
    end
  end
  eq(checked > 0, true, "climbs with fees over 1g were checked: " .. checked)
  feeCopper = 900

  -- ## Learned recipes: Characters and Knows (FAL-503) ----------------------------------------------------------------
  install()
  fake.chars = { "A-Realm", 5, "", "B Bee-Realm" }
  fake.learned["A-Realm"] = { [100] = true }
  eq(table.concat(SU.Characters(), ","), "A-Realm,B Bee-Realm", "the character keys, bad entries dropped")
  SU.Characters(); SU.Characters()
  eq(calls.chars, 1, "kept")
  eq(SU.Knows("A-Realm", 100), true, "learned")
  eq(SU.Knows("A-Realm", 101), false, "not learned")
  eq(SU.Knows("Nobody-Realm", 100), false, "an unknown key reads false")
  eq(SU.Knows(5, 100), nil, "a key that is no string: no answer")
  SU.Knows("A-Realm", 100); SU.Knows("A-Realm", 101)
  eq(calls.knows, 3, "answers kept")
  local stamp = SU.Stamp()
  fake.learned["A-Realm"][101] = true
  eq(SU.Knows("A-Realm", 101), false, "kept until a callback")
  fire()
  eq(SU.Stamp(), stamp + 1, "a callback moves the stamp")
  eq(SU.Knows("A-Realm", 101), true, "and the answers are asked again")
  eq(SU.Stamp(), stamp + 1, "once")
  fake.chars = { "A-Realm", "C-Realm" }
  eq(#SU.Characters(), 2, "the characters too")
  fake.state = "loading"
  fire()
  eq(SU.Characters(), nil, "loading: no characters")
  eq(SU.Knows("A-Realm", 100), nil, "loading: no answer")
  fake.state = nil
  eq(SU.Knows("A-Realm", 100), true, "a loading answer is not kept")
  SkillUpForever = { API = { version = 1, Characters = function() error("x") end, Knows = function() error("x") end } }
  SU.Reset()
  eq(#SU.Characters(), 0, "a raising Characters: none")
  eq(SU.Knows("A-Realm", 100), false, "a raising Knows: not known")
  SkillUpForever = nil
  SU.Reset()
  eq(#SU.Characters(), 0, "no SkillUp: no characters"); eq(SU.Knows("A-Realm", 100), false, "no SkillUp: nobody knows")

  -- the merge: our keys, read-only
  fresh()
  db = AHLEDGER_DB
  local row = RS.Static(2598)
  local rprof, rskill, rspell = row.prof, row.skill, row.spell
  db.profSkill = { ["A-Realm"] = { [rprof] = { cur = rskill + 10, max = 300, t = NOW } }, ["B-Realm"] = { [rprof] = { cur = rskill + 10, max = 300, t = NOW } } }
  db.gold = { ["Cat Lady-Realm"] = 100, ["Dog A-Realm"] = 1, ["Dog B-Realm"] = 2 }
  local function dump(v, out)
    if type(v) ~= "table" then out[#out + 1] = type(v) .. ":" .. tostring(v); return out end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(x, y) return tostring(x) < tostring(y) end)
    out[#out + 1] = "{"
    for _, k in ipairs(keys) do out[#out + 1] = tostring(k) .. "="; dump(v[k], out) end
    out[#out + 1] = "}"
    return out
  end
  local function snapshot() return table.concat(dump(db, {}), ";") end
  local before = snapshot()
  local function who() return RS.Who(db, row, { "A-Realm", "B-Realm" }) end
  local known0, can0 = who()
  eq(#known0, 0, "nobody knows it by our scans"); eq(#can0, 2, "both could learn it")
  install()
  fake.chars = { "A-Realm", "B-Realm", "Cat-Realm", "Dog-Realm", "Zed-Realm" }
  fake.learned["B-Realm"] = { [rspell] = true }
  local known, can = who()
  eq(table.concat(known, ","), "B-Realm", "a recipe SkillUp says an alt knows: Known by names the alt")
  eq(table.concat(can, ","), "A-Realm", "and the alt can no longer learn it")
  eq(snapshot(), before, "the saved data is as it was")
  eq(db.knownRecipes["B-Realm"], nil, "nothing was written to knownRecipes")
  local m = RS.SkillUpChars(db)
  eq(m.toSU["A-Realm"], "A-Realm", "an exact key")
  eq(m.toSU["Cat Lady-Realm"], "Cat-Realm", "a name that is the first word of exactly one of ours")
  eq(m.toSU["Dog A-Realm"], nil, "an ambiguous name maps to none of ours")
  eq(m.toSU["Dog-Realm"], "Dog-Realm", "and stands for itself")
  eq(m.toSU["Zed-Realm"], "Zed-Realm", "a key we never saw stands for itself")
  eq(table.concat(m.extra, ","), "Dog-Realm,Zed-Realm", "and is listed as extra")
  local chars = RS.Chars(db)
  local seen = {}
  for _, c in ipairs(chars) do seen[c] = true end
  eq(seen["A-Realm"] and seen["B-Realm"] and seen["Cat Lady-Realm"] and seen["Zed-Realm"] and seen["Dog-Realm"], true, "the characters include SkillUp's")
  eq(seen["Dog A-Realm"], nil, "but not ones only in the gold records")
  -- a SkillUp-only character that learned it is named
  fake.learned["Zed-Realm"] = { [rspell] = true }
  SU.Reset()
  eq(RS.SkillUpKnows(db, "Zed-Realm", rspell), true, "a SkillUp-only character knows it")
  local knownZ = RS.Who(db, row)
  eq(table.concat(knownZ, ","), "B-Realm,Zed-Realm", "and is named under Known by (sorted)")
  -- the crafts list's Known by for a cached recipe
  db.recipes = { [rspell] = { o = 2572, q = 1, r = { { 2318, 1 } }, p = rprof } }
  eq(table.concat(A.Crafting.KnownBy(db, rspell, db.recipes[rspell], RS.Chars(db), {}), ","), "B-Realm,Zed-Realm", "Crafts' Known by names them")
  -- the trainer-row rule: a character who knows another recipe that makes the product
  db.recipes = {}
  -- no SkillUp: nothing changes
  SkillUpForever = nil
  SU.Reset()
  known, can = who()
  eq(#known == 0 and #can == 2, true, "without SkillUp the answer is as before")
  eq(#RS.Chars(db), 2, "and so are the characters")
  eq(table.concat(A.Crafting.KnownBy(db, rspell, { o = 1, q = 1, r = {}, p = rprof }, { "A-Realm" }, {}), ","), "A-Realm", "Known by without SkillUp guesses as before")
  -- loading: as before, then the answer
  install()
  fake.chars = { "B-Realm" }
  fake.learned["B-Realm"] = { [rspell] = true }
  fake.state = "loading"
  known = who()
  eq(#known, 0, "while SkillUp is loading nothing is merged")
  fake.state = nil
  quietly(fire)
  known = who()
  eq(table.concat(known, ","), "B-Realm", "once loaded it is")
  eq(snapshot(), before, "still nothing saved")
  -- a trainer recipe an alt knows costs no fee in the climb
  feeInstall()
  fake.chars = { "B-Realm" }
  local victim2
  for sp, rec in pairs(RS.ClimbRecipes(db, "Leatherworking")) do if rec.fee then victim2 = sp; break end end
  fake.learned["B-Realm"] = { [victim2] = true }
  SU.Reset()
  eq(RS.ClimbRecipes(db, "Leatherworking")[victim2].fee, nil, "no fee for a recipe SkillUp says an alt knows")

  -- ## Craft cost through SkillUp's sub-crafts (FAL-505) ---------------------------------------------------------------
  local Cr = A.Crafting
  install()
  fake.parts[900] = { mats = { { itemID = 30, count = 3 }, { itemID = 21, count = 1 } }, subs = { { recipeID = 901, itemID = 20, crafts = 1, made = 2 } } }
  fake.parts[901] = { mats = { { itemID = 30, count = 3 } }, subs = {} }
  fake.parts[902] = { mats = { { itemID = 30, count = 1.5 } }, subs = { { recipeID = 901, itemID = 20, crafts = 1, made = 2 } } }
  fake.parts[903] = { mats = { { itemID = 30, count = 1 } }, subs = { { recipeID = 901, itemID = 20, crafts = 0, made = 2 } } }
  local pp = SU.Parts(900)
  eq(pp and #pp.materials == 2 and pp.materials[1].itemID == 30 and pp.materials[1].count == 3 and pp.subs[1].recipeID == 901 and pp.subs[1].itemID == 20 and pp.subs[1].made == 2, true, "the raw inputs and the sub-crafts")
  SU.Parts(900); SU.Parts(900)
  eq(calls.mats, 1, "kept"); eq(calls.subs, 1, "kept: SubComponents too")
  fake.parts[905] = { mats = { { itemID = 30, count = 3 } }, subs = {} }
  calls.mats = 0
  eq(SU.Parts(905), nil, "no sub-craft in the answer: nothing to say")
  eq(calls.mats, 0, "and RequiredMaterials is not asked for it")
  eq(SU.Parts(901), nil, "no sub-craft in the answer: nothing to say")
  eq(SU.Parts(902), nil, "a count that is no whole number: dropped")
  eq(SU.Parts(903), nil, "a sub-craft row with no crafts: dropped")
  eq(SU.Parts(999), nil, "an unknown recipe")
  eq(SU.Parts("x"), nil, "a spell that is no number")
  fake.state = "loading"
  eq(SU.Parts(904), nil, "loading: no answer")
  fake.state = nil
  quietly(fire) -- SkillUp finished loading: SU.Version moves
  fake.parts[904] = fake.parts[900]
  eq(SU.Parts(904) ~= nil, true, "a loading answer is not kept")
  fake.parts[900] = nil
  eq(SU.Parts(900), nil, "SU.Version moved: asked again")
  A.Events.Dispatch("NEW_RECIPE_LEARNED") -- the "none" above is kept too
  fake.parts[900] = fake.parts[904]
  eq(SU.Parts(900) ~= nil, true, "answered")
  fake.parts[900] = nil
  eq(SU.Parts(900) ~= nil, true, "kept")
  fire()
  eq(SU.Parts(900) ~= nil, true, "a callback, which comes with every bag change, does not drop it")
  A.Events.Dispatch("NEW_RECIPE_LEARNED")
  eq(SU.Parts(900), nil, "asked again once a recipe is learned")
  A.Events.Dispatch("NEW_RECIPE_LEARNED")
  fake.parts[900] = fake.parts[904]
  eq(SU.Parts(900) ~= nil, true, "answered")
  fake.parts[900] = nil
  local realTime = time
  time = function() return realTime() + 299 end
  eq(SU.Parts(900) ~= nil, true, "kept inside the 5 minutes")
  time = function() return realTime() + 301 end
  eq(SU.Parts(900), nil, "asked again after the 5 minutes")
  time = realTime
  SkillUpForever = { API = { version = 1, RequiredMaterials = function() error("x") end } }
  SU.Reset()
  eq(SU.Parts(900), nil, "a raising API: nil")
  SkillUpForever = nil
  SU.Reset()
  eq(SU.Parts(900), nil, "no SkillUp: nil"); eq(Cr.Parts(900), nil, "Crafting.Parts: nil too")

  -- Breakdown: the cheaper path moves the cost and profit; the reagent lines stay the direct ones
  install()
  fake.parts[900] = { mats = { { itemID = 30, count = 3 }, { itemID = 21, count = 1 } }, subs = { { recipeID = 901, itemID = 20, crafts = 1, made = 2 } } }
  local prices = { [20] = 400, [21] = 50, [30] = 100, [500] = 2000 }
  local po = function(id) return prices[id], prices[id] and "auctionator" or nil end
  local rec = { o = 500, q = 1, r = { { 20, 2 }, { 21, 1 } } }
  local plain = Cr.Breakdown(rec, po, 0.05)
  eq(plain.cost, 850, "buying the parts: 2 x 400 + 50"); eq(plain.sub, nil, "no sub-craft without opts.parts")
  local bd = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end })
  eq(bd.cost, 350, "through the sub-crafts: 3 x 100 + 50"); eq(bd.direct, 850, "the cost of buying the parts is kept")
  eq(bd.sub.cost, 350, "sub.cost"); eq(bd.sub.saves, 500, "sub.saves"); eq(bd.sub.parts[1].itemID, 20, "which parts to craft"); eq(#bd.sub.materials, 2, "the priced raw lines")
  eq(bd.sub.materials[1].cost, 300, "a raw line's cost"); eq(#bd.reagents, 2, "the reagent lines stay the recipe's own"); eq(bd.reagents[1].itemID, 20, "direct reagent lines")
  eq(bd.profit, 1900 - 350, "profit uses the sub-craft cost"); eq(plain.profit, 1900 - 850, "and the direct one without")
  prices[30] = nil
  bd = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end })
  eq(bd.cost, 850, "a raw material with no price: the current cost"); eq(bd.sub, nil, "and no sub-craft path")
  prices[30] = 400
  bd = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end })
  eq(bd.cost, 850, "not cheaper: the current cost"); eq(bd.sub, nil, "no sub path when buying is as cheap or cheaper")
  prices[30] = 100
  local trusted = { [30] = false }
  local function mkt(id) return { q = { ok = trusted[id] ~= false, reason = "thin" }, ok = true, sell = prices[id], demand = math.huge, listed = 0, deposit = 0 } end
  bd = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end, market = mkt })
  eq(bd.sub, nil, "a raw material on data DealMath does not trust: no sub-craft path"); eq(bd.cost, 850, "the current cost")
  trusted[30] = nil
  bd = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end, market = mkt })
  eq(bd.cost, 350, "trusted: through the sub-crafts")
  -- unpriced direct reagent: no cost, so no sub path either
  prices[21] = nil
  bd = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end })
  eq(bd.cost, nil, "an unpriced reagent: no cost"); eq(bd.sub, nil, "and no sub-craft cost")
  prices[21] = 50

  -- Crafts rows: the list row and the detail's breakdown agree
  local d = { recipes = {} }
  Cr.Add(d, 900, rec)
  local items = { { itemName = "Gizmo", itemID = 500, saleRate = 0.8, perDay = 1.5, soldQty = 12, gross = 2000, cut = 100 } }
  local function rows(db) return Cr.Rows(db, po, items, function() return 0 end, function(id) return id == 500 and "Gizmo" or nil end, mkt) end
  local rs = rows(d)
  eq(#rs, 1, "the craft pays"); eq(rs[1].cost, 350, "the list's cost is the sub-craft one"); eq(rs[1].sub and rs[1].sub.saves, 500, "the row says it")
  eq(rs[1].profit, rs[1].sell - 350, "profit follows")
  local detail = Cr.Breakdown(rs[1].recipe, po, rs[1].cutRatio, nil, { parts = function() return Cr.Parts(rs[1].recipeID) end, market = mkt })
  eq(detail.profit, rs[1].profit, "the detail's profit is the row's")
  -- the shopping list buys what the row's cost assumed: the raw materials of the sub-crafts, not the parts
  local inputs = Cr.Inputs(rs[1])
  eq(#inputs == 2 and inputs[1].itemID == 30 and inputs[1].qty == 3 and inputs[2].itemID == 21, true, "a row with a sub-craft: its raw materials")
  local miss = Cr.Missing(rs, 2, function(id) return id == 20 and 99 or 0 end)
  eq(#miss == 2 and miss[1].itemID == 21 and miss[1].need == 2 and miss[2].itemID == 30 and miss[2].need == 6, true,
    "Missing buys the raw materials of the sub-crafts for the batch, whatever parts are on hand")
  local bdHeld = Cr.Breakdown(rec, po, 0.05, nil, { parts = function() return Cr.Parts(900) end, heldOf = function(id) return id == 30 and 2 or 0 end })
  eq(bdHeld.sub.materials[1].held, 2, "the raw lines carry what you hold")
  -- parts are asked only for a recipe with a price for every reagent
  local asked = 0
  local noPart = Cr.Breakdown(rec, function(id) if id ~= 21 then return prices[id], "auctionator" end end, 0.05, nil, { parts = function() asked = asked + 1 end })
  eq(asked, 0, "no price for a reagent: SkillUp is not asked"); eq(noPart.cost, nil, "and the cost is unknown")
  local d2 = { recipes = {} }
  Cr.Add(d2, 910, { o = 501, q = 1, r = { { 20, 1 }, { 77, 1 } } })
  fake.parts[910] = fake.parts[900]
  calls.subs = 0
  Cr.Rows(d2, po, items, function() return 0 end, function() return nil end, mkt)
  eq(calls.subs, 0, "a recipe with an unpriced reagent never asks SkillUp")
  -- the not-enough-data count weighs the recipes at the sub-craft cost, like the rows
  trusted[20] = false
  local _, st = Cr.Rows(d, po, items, function() return 0 end, function(id) return id == 500 and "Gizmo" or nil end, mkt, 1200)
  eq(st.noData, 1, "untrusted data: counted when it would pay through the sub-crafts (1550 against a 1200 minimum)")
  _, st = Cr.Rows(d, po, items, function() return 0 end, function(id) return id == 500 and "Gizmo" or nil end, mkt, 1600)
  eq(st.noData, 0, "and not above them")
  trusted[20] = nil
  prices[30] = 400
  rs = rows(d)
  eq(rs[1].cost, 850, "buying is cheaper: the list stays on the current cost"); eq(rs[1].sub, nil, "no sub on the row")
  miss = Cr.Missing(rs, 1, function() return 0 end)
  eq(#miss == 2 and miss[1].itemID == 20 and miss[1].need == 2 and miss[2].itemID == 21, true, "buying the parts is cheaper: Missing buys them")
  prices[30] = 100
  SkillUpForever = nil
  SU.Reset()
  rs = rows(d)
  eq(rs[1].cost, 850, "without SkillUp: the current cost"); eq(rs[1].sub, nil, "no sub")

  -- ## Tracked routes' reagents (FAL-504) --------------------------------------------------------------------------------
  install()
  fake.routes = {
    { profession = "Tailoring", skillLine = 197, target = 150, items = { { itemID = 100, need = 20, have = 5, missing = 15 }, { itemID = 101, need = 4 },
      { itemID = 102, need = 1.5 }, { itemID = "x", need = 2 } } },
    { profession = "Leatherworking", skillLine = 165, target = 75, items = { { itemID = 100, need = 30, have = 0, missing = 30 } } },
    { profession = "Mining", target = "x", items = { { itemID = 103, need = 3 } } },
    "junk",
  }
  local rts = SU.Routes()
  eq(#rts, 2, "the routes with a name and a target"); eq(#rts[1].items, 2, "bad item rows dropped")
  SU.Routes(); SU.RouteHold(100)
  eq(calls.routes, 1, "kept")
  local need, prof, target = SU.RouteHold(100)
  eq(need, 30, "the most one route needs (not summed)"); eq(prof, "Leatherworking", "that route's profession"); eq(target, 75, "and target")
  need, prof, target = SU.RouteHold(101)
  eq(need == 4 and prof == "Tailoring" and target == 150, true, "an item of one route")
  eq(SU.RouteHold(102), nil, "a fractional need: dropped"); eq(SU.RouteHold(555), nil, "an item no route needs")
  fake.routes = {}
  eq(SU.RouteHold(100), 30, "kept until a callback")
  fire()
  eq(SU.RouteHold(100), nil, "no tracked route after it")
  fake.state = "loading"
  fire()
  eq(#SU.Routes(), 0, "loading: none"); fake.state = nil
  fake.routes = { { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 2 } } } }
  eq(SU.RouteHold(100), 2, "a loading answer is not kept")
  SkillUpForever = { API = { version = 1, ShoppingList = function() error("x") end } }
  SU.Reset()
  eq(#SU.Routes(), 0, "a raising ShoppingList: none")
  SkillUpForever = nil
  SU.Reset()
  eq(#SU.Routes(), 0, "no SkillUp: none"); eq(SU.RouteHold(100), nil, "no SkillUp: nothing held")

  -- OnRoutes: the bag advice regroups when the held items change, not on every callback
  install()
  fake.routes = { { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 5 } } } }
  local told = 0
  SU.OnRoutes(function() told = told + 1 end)
  fire()
  eq(told, 0, "a callback that changed nothing it holds: not told")
  fake.routes = { { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 6 } } } }
  fire()
  eq(told, 1, "a route's need changed: told once")
  fire()
  eq(told, 1, "and not again")
  fake.routes = {}
  fire()
  eq(told, 2, "the route untracked: told")
  -- a callback reads nothing while nobody wants the routes (no bag list built), and compares from what it saw before
  local wanted = false
  SU.OnRoutes(function() told = told + 1 end, function() return wanted end)
  calls.routes = 0
  fake.routes = { { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 7 } } } }
  fire(); fire()
  eq(calls.routes, 0, "no bag list: a callback does not read ShoppingList"); eq(told, 2, "and tells nobody")
  wanted = true
  fire()
  eq(told, 3, "the bag list is there: the changed holds are told")
  SU.OnRoutes(nil)

  -- the bag advice: units held back up to what a route needs, outside the totals
  fresh()
  db = AHLEDGER_DB
  local SA = A.SellAdvisor
  local ah = { best = "ah", net = 100 }
  local function track(r) fake.routes = r; quietly(fire) end
  local function bags(n) return { { itemID = 100, count = n, verdict = ah } } end
  local function result(n) local list = SA.HoldBack(db, bags(n), NOW); return list, SA.Group(list) end
  install()
  local list, G = result(6)
  eq(G.total, 600, "no tracked route: everything sells"); eq(SA.KeepGroup(G), nil, "no Keep group")
  track({ { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 4, have = 6, missing = 0 } } } })
  list, G = result(6)
  eq(#list, 2, "the surplus splits off"); eq(G.total, 200, "6 in the bags, the route needs 4: 2 sell")
  eq(SA.KeepGroup(G).count, 4, "4 are kept"); eq(SA.KeepGroup(G).total, 400, "worth shown outside the total")
  eq(list[2].holdWhy, "SkillUp route: Tailoring to 150", "with the route as the reason")
  list, G = result(3)
  eq(G.total, 0, "fewer than the route needs: all kept"); eq(SA.KeepGroup(G).count, 3, "3 kept"); eq(list[1].held and list[1].holdWhy, "SkillUp route: Tailoring to 150", "the whole stack carries the reason")
  -- an item the route does not need
  track({ { profession = "Tailoring", target = 150, items = { { itemID = 101, need = 4 } } } })
  list, G = result(6)
  eq(G.total, 600, "another item: everything sells")
  -- Regroup folds the held copies back and applies the new need
  track({ { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 4 } } } })
  list, G = result(6)
  G.items, G.skipped, G.t, G.ah = list, { count = 0 }, NOW, "faction"
  local realRes, realLis = SA.state.result, SA.listeners
  SA.state.result, SA.listeners = G, {}
  track({ { profession = "Tailoring", target = 150, items = { { itemID = 100, need = 1 } } } })
  quietly(fire)
  SA.Regroup(db)
  eq(SA.state.result.total, 500, "the need dropped to 1: 5 sell"); eq(SA.KeepGroup(SA.state.result).count, 1, "1 kept")
  track({})
  SA.Regroup(db)
  eq(SA.state.result.total, 600, "the route untracked: all 6 sell"); eq(SA.KeepGroup(SA.state.result), nil, "nothing kept")
  SA.state.result, SA.listeners = realRes, realLis

  -- Use SkillUp Forever off (settings.useSkillUp false, Settings > Your data > Integrations): the adapter answers as if SkillUp were not
  -- loaded, and what it kept from before is not used; back on, it asks SkillUp again
  install()
  fake.req[2153] = { skill = 5, source = "trainer" }
  eq(SU.Requirement(2153) ~= nil, true, "Use SkillUp on: SkillUp answers")
  local s = A.DB.Get().settings
  s.useSkillUp = false
  SU.Reset()
  eq(SU.Available(), false, "Use SkillUp off: not available")
  eq(SU.Requirement(2153), nil, "Use SkillUp off: no requirement")
  eq(#SU.Routes(), 0, "Use SkillUp off: no route")
  local before = calls.req
  s.useSkillUp = nil
  SU.Reset()
  eq(SU.Available(), true, "Use SkillUp back on: available again")
  eq(SU.Requirement(2153) and SU.Requirement(2153).skill, 5, "Use SkillUp back on: the requirement is asked again")
  eq(calls.req, before + 1, "...once, then kept")

  -- ## Live AH prices to SkillUp's routes (ObservePrices, SkillUp 1.24) ---------------------------------------------------
  -- a commodity search's cheapest unit price at which 5 of other sellers' units are listed goes to SkillUp; items, too few
  -- units, own units and no SkillUp ObservePrices send nothing
  local realCAH = C_AuctionHouse
  local rows, observed = {}, {}
  C_AuctionHouse = {
    GetNumCommoditySearchResults = function(id) return #(rows[id] or {}) end,
    GetCommoditySearchResultInfo = function(id, i) return rows[id][i] end,
  }
  install({ ObservePrices = function(caller, prices) observed[#observed + 1] = { caller = caller, prices = prices }; return true end })
  rows[2589] = { { unitPrice = 90, quantity = 20, numOwnerItems = 20 }, { unitPrice = 0, quantity = 5 },
    { unitPrice = 104, quantity = 50, numOwnerItems = 10 }, { unitPrice = 120, quantity = 500 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
  eq(#observed, 1, "a commodity search's answer goes to SkillUp")
  eq(observed[1].caller, "ForeverAuctionatorLedger", "under our name")
  eq(observed[1].prices[2589], 104, "the cheapest unit other sellers list (own units and no price left out)")
  rows[2592] = { { unitPrice = 60, quantity = 10 }, { unitPrice = 10, quantity = 1 }, { unitPrice = 12, quantity = 2 },
    { unitPrice = 30, quantity = 4, numOwnerItems = 2 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2592)
  eq(observed[2] and observed[2].prices[2592], 30, "a bait unit or two never sets the price: the cheapest where 5 are listed")
  rows[2593] = { { unitPrice = 10, quantity = 4 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2593)
  eq(#observed, 2, "fewer than 5 units listed: nothing sent")
  local n = 0; for _ in pairs(observed[1].prices) do n = n + 1 end
  eq(n, 1, "that item only")
  rows[2590] = { { unitPrice = 50, quantity = 3, numOwnerItems = 3 } }
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2590)
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2591)
  eq(#observed, 2, "only own units, or no listing: nothing sent")
  A.Events.Dispatch("ITEM_SEARCH_RESULTS_UPDATED", { itemID = 2589 })
  eq(#observed, 2, "an item search (one price per variant) sends nothing")
  s.useSkillUp = false
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
  eq(#observed, 2, "Use SkillUp off: nothing sent")
  s.useSkillUp = nil
  -- SkillUp still loading: the price is held for its next callback, and the static answers are kept
  local loading = true
  install({ ObservePrices = function(caller, prices)
    if loading then return nil, "loading" end
    observed[#observed + 1] = { caller = caller, prices = prices }; return true
  end })
  fake.req[2153] = { skill = 5, source = "item" }
  eq(SU.Requirement(2153) and SU.Requirement(2153).skill, 5, "a requirement is kept")
  local v0, req0 = SU.Version(), calls.req
  observed = {}
  A.Events.Dispatch("COMMODITY_SEARCH_RESULTS_UPDATED", 2589)
  eq(#observed, 0, "SkillUp loading: nothing taken yet")
  loading = false
  fire()
  eq(observed[1] and observed[1].prices[2589], 104, "...the held price goes at SkillUp's next callback")
  eq(SU.Version() == v0 and SU.Requirement(2153) ~= nil and calls.req == req0, true,
    "...and a loading price answer drops no requirement")
  fire()
  eq(#observed, 1, "...once")
  install()
  eq(pcall(A.Events.Dispatch, "COMMODITY_SEARCH_RESULTS_UPDATED", 2589), true, "a SkillUp without ObservePrices: no error")
  install({ ObservePrices = function() error("boom") end })
  eq(pcall(A.Events.Dispatch, "COMMODITY_SEARCH_RESULTS_UPDATED", 2589), true, "an ObservePrices that raises: no error")
  C_AuctionHouse = realCAH

  SkillUpForever = saved
  SU.Reset()
  fresh()
end

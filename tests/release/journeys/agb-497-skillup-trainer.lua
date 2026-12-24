-- SkillUp Forever (AGB-497): Crafts > Can learn shows the real skill a trainer asks and the trainer's fee as the recipe's price,
-- with its payback, and offers it under Can learn now; a climb that crafts a trainer recipe nobody knows adds its fee once,
-- and its tooltip says so; the Level up planner uses SkillUp's skill-up colours for recipes the profession windows gave none.
-- Without SkillUp, or while it is loading, the data's own trainer skills and fees stand (those players saw in Forever,
-- AGB-625). SkillUp Forever is mocked by its public API (version 1).
local TRAINER = 12052 -- Tailoring trainer recipe no player saw at a trainer (skill ~170): 4339 x3, 10285 x2, 8343 -> 10002
local FA = 16112 -- First Aid 180, vendor recipe: a profession nobody has, climbed with trainer recipes
local SQUIRREL = 90001 -- a cached Engineering recipe no profession window gave colours for
local PRICE = { [4339] = 100, [10285] = 50, [8343] = 20, [10002] = 3000, [6451] = 5000, [4401] = 4000, [4359] = 100, [4382] = 100 }
local TRAINER_FEE, FA_FEE = 5000, 100

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end
local function cell(P, row, list, key) return P.Ids.plain(row.cells[colOf(list, key)].fs:GetText() or "") end

return {
  name = "agb-497-skillup-trainer",
  title = "A player with SkillUp Forever sees real trainer skills and fees in Can learn, the fees once in a climb, and its colours in the level up plan",
  covers = { "agb-497-skillup-trainer" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M, U, RS = A.Market, A.Util, A.RecipeSources
    local db = P.db()
    local me = A.Util.Char()
    local fake = { req = {}, skill = {}, state = nil }
    local function install()
      SkillUpForever = { API = {
        version = 1,
        RecipeRequirement = function(spell)
          if fake.state then return nil, fake.state end
          return fake.req[spell], fake.req[spell] == nil and "none" or nil
        end,
        RecipeSkill = function(spell)
          if fake.state then return nil, fake.state end
          return fake.skill[spell], fake.skill[spell] == nil and "none" or nil
        end,
        Subscribe = function() return function() end end,
      } }
      A.SkillUp.Reset()
      A.Data.Changed()
    end

    P.game("prices; Tailoring 268 (Elowen) and a cached Engineering recipe with no colours; SkillUp Forever is not loaded", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or 100 end
      A.History.HomePrice = function(id, ...) return PRICE[id] or 100 end
      for id, rec in pairs(db.recipes) do if rec.p == "Engineering" then db.recipes[id] = nil end end
      db.recipes[SQUIRREL] = { n = "Mechanical Squirrel", o = 4401, q = 1, r = { { 4359, 1 }, { 4382, 1 } }, p = "Engineering", kb = { [me] = true } }
      A.LevelUp.RecordSkill(db, me, "Engineering", 142, 225)
      db.profSkill[me].Engineering.t = time() + 5
      SkillUpForever = nil
      A.SkillUp.Reset()
      A.Data.Changed()
    end)

    P.step("without SkillUp: the trainer recipe's skill is an estimate, no price, and it waits for All recipes")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    P.eq(rowOf(P, list, function(d) return d.spell == TRAINER end), nil, "Can learn now does not offer the trainer recipe")
    P.click(learn.allChip)
    P.choose(learn.profButton, "Tailoring")
    local tr, d = rowOf(P, list, function(x) return x.spell == TRAINER end)
    if not P.expect(tr, "All recipes lists it") then return end
    P.expect(d.skillEst and d.price == nil, "the skill is an estimate and the client gives no price")
    local estSkill = d.skill
    P.eq(cell(P, tr, list, "skill"), "~" .. estSkill, "shown with a ~")

    P.step("SkillUp is loading: nothing changes")
    fake.state = "loading"
    P.game("SkillUp answers loading", install)
    tr, d = rowOf(P, list, function(x) return x.spell == TRAINER end)
    if P.expect(tr, "the row is still there") then P.eq(cell(P, tr, list, "skill"), "~" .. estSkill, "still an estimate") end

    P.step("SkillUp loaded: the trainer's skill and fee are real, the fee is the price, and the recipe is under Can learn now")
    fake.state = nil
    fake.req[TRAINER] = { skill = 125, source = "trainer", trainerFee = TRAINER_FEE }
    P.game("SkillUp knows the trainer recipe", install)
    tr, d = rowOf(P, list, function(x) return x.spell == TRAINER end)
    if not P.expect(tr, "the row is listed") then return end
    P.eq(d.skillEst, false, "the skill is no estimate now")
    P.eq(cell(P, tr, list, "skill"), "125", "the skill the trainer asks, without a ~")
    P.eq(d.price, TRAINER_FEE, "the trainer's fee is the recipe's price")
    P.expect(d.profit and d.profit > 0, "the craft makes money", tostring(d.profit))
    P.eq(d.payback, RS.Payback(TRAINER_FEE, d.profit), "its payback counts the fee")
    P.expect(cell(P, tr, list, "payback"):find("^" .. d.payback .. " craft"), "the Pays back cell shows it", cell(P, tr, list, "payback"))
    local tip = P.hover(tr)
    P.expect(tip and tip:find("Tailoring 125.", 1, true) and not tip:find("estimate", 1, true), "the tooltip gives the skill and no estimate note", tip)
    P.expect(tip and tip:find("Recipe costs " .. P.Ids.plain(U.Coins(TRAINER_FEE, true)), 1, true), "and the trainer's fee", tip)
    P.unhover()
    P.click(learn.nowChip)
    P.choose(learn.profButton, "Tailoring")
    P.expect(rowOf(P, list, function(x) return x.spell == TRAINER end), "Can learn now offers the trainer recipe")

    P.step("a climb that crafts trainer recipes nobody knows adds each fee once, and the tooltip says so")
    P.click(learn.allChip)
    P.choose(learn.profButton, "First Aid")
    local fa, faRow = rowOf(P, list, function(x) return x.itemID == FA end)
    if not P.expect(fa, "the First Aid recipe is listed") then return end
    P.expect(faRow.climbFee and faRow.climbFee > 0, "without SkillUp the climb carries the trainer fees players saw in Forever", tostring(faRow.climbFee))
    local first
    for spell in pairs(RS.Data().trainer) do -- the lowest recipe is taught at skill 1, the others at the estimate
      local st = RS.StaticTrainer(spell)
      if st.prof == "First Aid" and (not first or st.th.yellow < first) then first = st.th.yellow end
    end
    for spell in pairs(RS.Data().trainer) do
      local st = RS.StaticTrainer(spell)
      if st.prof == "First Aid" then
        fake.req[spell] = { skill = st.th.yellow <= first and 1 or st.skill, source = "trainer", trainerFee = FA_FEE }
      end
    end
    P.game("SkillUp knows the First Aid trainer recipes and their fees", install)
    fa, faRow = rowOf(P, list, function(x) return x.itemID == FA end)
    if not P.expect(fa, "the recipe is still listed") then return end
    if P.expect(faRow.climbFee and faRow.climbFee > 0, "the climb includes trainer fees", tostring(faRow.climbFee)) then
      P.eq(faRow.climbFee % FA_FEE, 0, "a whole number of fees")
      local steps = 0
      for _ in pairs(RS.TrainerRecipes("First Aid")) do steps = steps + 1 end
      P.expect(faRow.climbFee / FA_FEE < steps, "each trainer recipe's fee is paid once, however many crafts it takes", faRow.climbFee .. " of " .. steps .. " recipes")
      P.expect(faRow.climb >= faRow.climbFee, "the fees are part of the climb's cost", faRow.climb .. " < " .. faRow.climbFee)
      tip = P.hover(fa)
      P.expect(tip and tip:find("The climb includes trainer fees: " .. P.Ids.plain(U.Coins(faRow.climbFee, true)), 1, true), "the tooltip says so", tip)
      P.unhover()
    end

    P.step("the level up plan uses SkillUp's colours for a cached recipe that has none")
    local chat = P.PG.chat
    -- An Engineering recipe asking skill 190, 48 above the player's 142: its climb crafts the cached Squirrel recipe.
    local function climbOf()
      P.click(learn.allChip)
      P.choose(learn.profButton, "Engineering")
      local r, d = rowOf(P, list, function(x) return x.spell == 12596 end)
      if not P.expect(r and d.climb, "Can learn lists the Engineering recipe with a climb") then return end
      P.eq(d.climbFrom, 142, "its climb starts at the player's skill")
      P.eq(cell(P, r, list, "climb"), P.Ids.plain(U.CoinsCompact(d.climb)), "the Climb cell shows it")
      return d.climb
    end
    local climbBefore = climbOf()
    local from = #chat
    P.slash("/agb levelup 150")
    local noColours = table.concat(chat, "\n", from + 1)
    P.expect(P.Ids.plain(noColours):find("no recipe with skill-up colours", 1, true), "no colours: the plan has nothing to craft", noColours)
    fake.skill[SQUIRREL] = { orange = 100, yellow = 150, green = 170, grey = 190 }
    P.game("SkillUp knows the recipe's colours", install)
    local climbAfter = climbOf()
    P.expect(climbBefore and climbAfter and climbAfter < climbBefore,
      "the climb now crafts the cached recipe SkillUp coloured, so it costs less", tostring(climbBefore) .. " -> " .. tostring(climbAfter))
    from = #chat
    P.slash("/agb levelup 150")
    local plan = P.Ids.plain(table.concat(chat, "\n", from + 1))
    P.expect(plan:find("Engineering 142 to 150", 1, true) and plan:find("Mechanical Squirrel", 1, true), "the plan crafts it", plan)
    P.expect(not plan:find("no recipe with skill-up colours", 1, true), "and no longer lacks recipes", plan)
  end,
}

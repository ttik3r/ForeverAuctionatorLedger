-- Recipes to learn (FAL-608) and plans from skill 1 (FAL-566). Aldric learns Tailoring and opens its window: he knows one
-- recipe, made with Mooncloth. Elowen knows Linen Boots, made (in her window) with one Linen Cloth. After Aldric's whole
-- scan only his own recipe counts as known: before, the cached Boots counted as his, at no fee. His plan learns the
-- trainer's cheaper recipes (at the trainer fees the addon ships, FAL-625) and lists them under the route. The Recipes
-- menu and This character change the plan, /fal levelup plans with the same choices, a profession nobody has plans from
-- skill 1 (Zero to Hero) with every cap to 300, and /fal levelup takes a profession by its first letters, from the best
-- skill among the characters that have it.
local ELOWEN = "Elowen-Normal"
local LINEN, BOLT, MOONCLOTH = 2589, 2996, 14342
-- Real Tailoring spells, so the game data gives their colours and trainers: Brown Linen Vest (yellow 45, green 57, grey 70)
-- and Linen Boots (orange to 65).
local VEST, BOOTS = 2385, 2386
local PRICE = { [LINEN] = 5, [BOLT] = 20, [MOONCLOTH] = 50000 }

local function openWindow(P, prof, skill, max, recipes, colours)
  local A = P.A
  local saved
  P.game(("the %s window opens at %d/%d"):format(prof, skill, max), function()
    saved = C_TradeSkillUI
    local ids = {}
    for id in pairs(recipes) do ids[#ids + 1] = id end
    table.sort(ids)
    C_TradeSkillUI = {
      GetAllRecipeIDs = function() return ids end,
      GetRecipeSchematic = function(id)
        local slots = {}
        for i, g in ipairs(recipes[id].r) do slots[i] = { reagents = { { itemID = g[1] } }, quantityRequired = g[2], reagentType = 1 } end
        return { outputItemID = recipes[id].o, quantityMin = 1, quantityMax = 1, reagentSlotSchematics = slots }
      end,
      GetRecipeInfo = function(id) return { name = recipes[id].n, learned = true, relativeDifficulty = colours[id] } end,
      GetBaseProfessionInfo = function() return { professionName = prof, skillLevel = skill, maxSkillLevel = max } end,
    }
  end)
  P.event("TRADE_SKILL_SHOW")
  P.wait(A.Recipes.DEBOUNCE + 1)
  P.event("TRADE_SKILL_CLOSE")
  P.game("the window is closed", function() C_TradeSkillUI = saved end)
end

local function visible(f) return f and f:IsVisible() end

return {
  name = "fal-608-levelup-learn",
  title = "A player's level up route learns a trainer recipe an alt knows, and plans a profession nobody has from skill 1",
  covers = { "fal-608-levelup-learn", "fal-566-levelup-from-one" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp
    local chat = P.PG.chat
    local function said(line)
      local from = #chat
      P.slash(line)
      return P.Ids.plain(table.concat(chat, "\n", from + 1))
    end

    P.game("AH prices (Mooncloth dear, the rest cheap); Elowen knows Linen Boots and holds 40 Bolts of Linen", function()
      A.Market.FairPrice = function(id) return PRICE[id] or 20 end
      A.History.HomePrice = function(id) return PRICE[id] or 20 end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans = {}
      A.UI.Settings().levelUpWaysOff, A.UI.Settings().levelUpMine = nil, nil
      db.recipes[BOOTS] = { n = "Linen Boots", o = 2569, q = 1, r = { { LINEN, 1 } }, p = "Tailoring", kb = { [ELOWEN] = true } }
      for _, c in pairs(db.inv) do
        for _, loc in ipairs(A.Inventory.LOCS) do if type(c[loc]) == "table" then c[loc][BOLT] = nil end end
      end
      db.inv[ELOWEN] = db.inv[ELOWEN] or {}
      db.inv[ELOWEN].bags = db.inv[ELOWEN].bags or {}
      db.inv[ELOWEN].bags[BOLT] = 40
      A.Data.Changed()
    end)
    P.expect(A.Modules.On("recipes"), "Recipe sources is on")
    P.step("Aldric learns Tailoring and opens its window at 50: it lists only Brown Linen Vest")
    openWindow(P, "Tailoring", 50, 150, { [VEST] = { n = "Brown Linen Vest", o = 2568, r = { { MOONCLOTH, 1 } } } }, { [VEST] = "medium" })

    P.step("Level up: Aldric's Tailoring to 70 learns Linen Boots at the trainer; only his own recipe counts as known")
    P.open("levelup")
    local lp = P.view().pages.levelup
    local function rows(pred)
      local out = {}
      for _, r in ipairs(lp.railRows.items) do if visible(r) and r.sel and pred(r) then out[#out + 1] = r end end
      return out
    end
    local function routeNames()
      local out = {}
      for _, r in ipairs(lp.rungs.items) do if visible(r) and r.st then out[#out + 1] = r.st.name end end
      return table.concat(out, ", ")
    end
    local function learnRows()
      local out = {}
      for _, r in ipairs(lp.learnRows.items) do if visible(r) and r.lr then out[#out + 1] = r end end
      return out
    end
    P.click(rows(function(r) return r.sel.char == me and r.sel.key == "Tailoring" end)[1])
    P.type(lp.targetBox.edit, "70", { enter = true })
    P.eq(P.Ids.plain(lp.waysButton:GetText() or ""), "All recipes", "the Recipes menu starts on every way")
    local lrs = learnRows()
    if P.expect(#lrs > 0, "To learn lists the recipes the route learns") then
      local first = lrs[1]
      local where = P.Ids.plain(first.sub:GetText() or "")
      P.eq(first.lr.how, "trainer", "the cheapest way is the trainer's")
      P.expect(where:find("Taught by a profession trainer", 1, true), "it says where: the trainer", where)
      P.expect(where:find(tostring(first.lr.at), 1, true), "and the skill it is needed at", where)
      P.eq(P.Ids.plain(first.cost:GetText() or ""), "50", "its price is the trainer's fee the addon ships")
      local tip = P.hover(first)
      P.expect(tip and tip:find("Learn it at a trainer, once", 1, true) and not tip:find("SkillUp Forever gives it", 1, true),
        "the tooltip says how, with the fee known", tip)
      P.unhover()
      local badge
      for _, r in ipairs(lp.rungs.items) do
        if visible(r) and r.st and r.st.recipeID == first.lr.recipeID and r.st.learnFirst then badge = r end
      end
      P.expect(badge and P.Ids.plain(badge.name:GetText() or ""):find("learn", 1, true), "its first step in the route has a learn badge")
    end
    P.notSee("Brown Linen Vest", "the Mooncloth recipe gives way to the cheaper ones to learn")
    P.see(#lrs == 1 and "Learning 1 recipe saves " or "recipes saves ", "the saving over the known recipes")
    P.notSee("saves up to", "every fee is known: the saving is not an up to")
    P.look("Level up with recipes to learn")

    P.step("Only recipes I know: the route keeps to the Vest; Elowen's Boots are not Aldric's")
    P.choose(lp.waysButton, "Only recipes I know")
    P.eq(P.Ids.plain(lp.waysButton:GetText() or ""), "Known recipes", "the menu reads Known recipes")
    P.eq(routeNames(), "Brown Linen Vest", "the route crafts only Aldric's own recipe, not the cheap Boots only Elowen knows")
    P.eq(#learnRows(), 0, "nothing to learn")
    local out = said("/fal levelup tail 70")
    P.expect(out:find("Brown Linen Vest", 1, true) and not out:find("Linen Boots", 1, true), "/fal levelup plans with the same choice", out)

    P.step("the trainer's recipes back, in chat too")
    P.choose(lp.waysButton, "Trainer recipes")
    P.eq(P.Ids.plain(lp.waysButton:GetText() or ""), "Known + Trainer", "the menu names the way")
    P.expect(#learnRows() > 0 and not routeNames():find("Brown Linen Vest", 1, true), "the route learns the trainer's recipes again", routeNames())
    out = said("/fal levelup tail 70")
    P.expect(not out:find("Brown Linen Vest", 1, true) and out:find(learnRows()[1].lr.name, 1, true), "/fal levelup follows the menu", out)
    P.choose(lp.waysButton, "Recipes vendors sell")
    P.choose(lp.waysButton, "Recipes on the AH")
    P.eq(P.Ids.plain(lp.waysButton:GetText() or ""), "All recipes", "every way on again")

    P.step("Whole plan: Have counts Elowen's Bolts; This character counts only Aldric's bags and lists only his professions")
    P.click(lp.planButton)
    local function boltHeld()
      for _, c in ipairs(P.all({ within = lp.matsList.frame })) do
        if c.f.data and c.f.data.itemID == BOLT then return c.f.data.g.held end
      end
    end
    P.expect((boltHeld() or 0) > 0, "with All characters, Have counts Elowen's Bolts", tostring(boltHeld()))
    P.choose(lp.charsDrop.frame, "This character")
    P.eq(#rows(function(r) return r.sel.char == ELOWEN end), 0, "This character lists none of Elowen's professions")
    P.expect(#rows(function(r) return r.sel.char == me end) > 0, "Aldric's professions stay")
    P.eq(boltHeld() or 0, 0, "Have counts only Aldric's bags, bank and mail")
    P.choose(lp.charsDrop.frame, "All characters")
    P.expect(#rows(function(r) return r.sel.char == ELOWEN end) > 0, "All characters lists Elowen again")

    P.step("names in their class colours")
    local hex = (A.MailHelper.ClassColor(me) or ""):match("|c%x%x(%x%x%x%x%x%x)")
    local coloured = false
    for _, p in ipairs(P.PG.drawList(true)) do
      if p.k == "t" and p.s and P.Ids.plain(p.s):find("^Aldric") and p.c and hex and tostring(p.c):lower():find(hex:lower(), 1, true) then coloured = true end
    end
    P.expect(hex and coloured, "Aldric's name in the rail is in his class colour", tostring(hex))

    P.step("Zero to Hero: First Aid, which nobody has, plans from skill 1 with every cap to 300")
    for _ = 1, 10 do P.wheel(rows(function() return true end)[1], -1) end -- the rail scrolled to its end
    P.choose(lp.notLearnedDrop.frame, "First Aid")
    local sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("First Aid 1 to 75", 1, true), "the plan starts at 1 and goes to 75", sum)
    P.see("Aldric doesn't have First Aid: the plan starts at skill 1", "the note says why it starts at 1")
    local caps = {}
    for _, b in ipairs(lp.capButtons) do if visible(b) then caps[#caps + 1] = P.Ids.plain(b:GetText() or "") end end
    P.eq(table.concat(caps, ","), "75,150,225,300", "every cap to 300")
    P.click(lp.capButtons[#caps])
    sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("First Aid 1 to 300", 1, true), "the 300 cap plans to 300", sum)
    P.expect(#learnRows() > 0, "the climb learns the trainer's recipes")
    P.look("Level up from skill 1")

    P.step("/fal levelup <profession>: by its first letters, from your skill, an alt's, or skill 1")
    out = said("/fal levelup tail 60")
    P.expect(out:find("Tailoring 50 to 60", 1, true), "\"tail\" is Tailoring, from Aldric's skill", out)
    out = said("/fal levelup black")
    P.expect(out:find("you don't have Blacksmithing: the plan starts from Dunmar's skill", 1, true) and out:find("Blacksmithing 215 to", 1, true),
      "a profession only Dunmar has starts from his skill", out)
    out = said("/fal levelup first aid")
    P.expect(out:find("First Aid 1 to 75", 1, true) and out:find("nobody has First Aid yet", 1, true), "nobody has First Aid: 1 to 75", out)
    out = said("/fal levelup first aid 40")
    P.expect(out:find("First Aid 1 to 40", 1, true), "a target given: 1 to it", out)
    out = said("/fal levelup knitting")
    P.expect(out:find("no profession called \"knitting\"", 1, true), "an unknown name says so", out)

    P.step("the smallest window at the largest text, from skill 1")
    P.size(840, 498)
    P.textSize("largest")
    P.look("Level up from skill 1, smallest window, largest text")
  end,
}

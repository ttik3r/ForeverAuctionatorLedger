-- The Level up tab (AGB-587) and its route layout (AGB-604): a Ledger player opens the tab, sees every character's
-- professions in the rail (two tailors are two plans, professions at their cap fold into one line), picks a plan, reads
-- its steps on the skill bar and the rows, the whole plan's materials (stock on another character says to mail it), and
-- puts the route on the (AGB) Level up list. A route listed earlier keeps the stock it needs: the next plan's Have leaves
-- it out. A wider window keeps every tab clear of its edges.
local ELOWEN = "Elowen-Normal"
local LINEN, BOLT, LEATHER = 2589, 2996, 2318
local PRICE = { [LINEN] = 10, [BOLT] = 100, [LEATHER] = 50 }
-- Real Tailoring recipe spells, so their skill-up colours come from the game data: Brown Linen Vest (yellow 45, green 57,
-- grey 70) and Linen Boots (yellow 65, green 82, grey 100).
local VEST, BOOTS = 2385, 2386
local RECIPES = {
  [VEST] = { n = "Brown Linen Vest", o = 2568, r = { { BOLT, 1 }, { LINEN, 1 } } },
  [BOOTS] = { n = "Linen Boots", o = 2569, r = { { BOLT, 3 }, { LEATHER, 1 }, { LINEN, 1 } } },
}

-- The player opens a profession window: the client's C_TradeSkillUI lists the recipes with their colour at `skill`.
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
  name = "agb-587-levelup-tab",
  title = "A player plans every character's professions on the Level up tab, reads the route and puts it on the list",
  covers = { "agb-587-levelup-tab", "agb-604-levelup-layout" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp

    P.game("AH prices; Elowen learned Tailoring to 60 with the same recipes and holds 30 Bolts of Linen", function()
      A.Market.FairPrice = function(id) return PRICE[id] or 50 end
      A.History.HomePrice = function(id) return PRICE[id] or 50 end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans = {}
      A.UI.Settings().levelUpWaysOff = { trainer = true, vendor = true, ah = true } -- the recipes known: AGB-608 has its own journey
      db.inv[ELOWEN] = db.inv[ELOWEN] or {}
      db.inv[ELOWEN].bags = db.inv[ELOWEN].bags or {}
      db.inv[ELOWEN].bags[BOLT] = 30
      for _, c in pairs(db.inv) do
        for _, loc in ipairs(A.Inventory.LOCS) do
          if type(c[loc]) == "table" and c ~= db.inv[ELOWEN] then c[loc][BOLT], c[loc][LINEN], c[loc][LEATHER] = nil, nil, nil end
        end
      end
      for id, r in pairs(RECIPES) do
        db.recipes[id] = { n = r.n, o = r.o, q = 1, r = r.r, p = "Tailoring", kb = { [ELOWEN] = true } }
      end
      LU.RecordSkill(db, ELOWEN, "Tailoring", 60, 150)
      LU.MarkScanned(db, ELOWEN, "Tailoring")
      A.Data.Changed()
    end)
    P.step("Aldric learns Tailoring and opens its window at skill 50")
    openWindow(P, "Tailoring", 50, 150, RECIPES, { [VEST] = "medium", [BOOTS] = "optimal" })

    P.step("the Level up tab sits between Services and Bags and lists every character's professions")
    P.open("levelup")
    P.eq(P.view().page, "levelup", "the Level up tab opens its page")
    local lp = P.view().pages.levelup
    local order, tabs = {}, P.view().tabs
    for _, key in ipairs({ "helpers", "levelup", "bags" }) do
      local x = tabs[key] and tabs[key]:GetLeft()
      order[#order + 1] = x or -1
    end
    P.expect(order[1] < order[2] and order[2] < order[3], "the tab is between Services and Bags")
    local function rows(pred)
      local out = {}
      for _, r in ipairs(lp.railRows.items) do if visible(r) and r.sel and pred(r) then out[#out + 1] = r end end
      return out
    end
    local tailors = rows(function(r) return r.sel.key == "Tailoring" end)
    P.eq(#tailors, 2, "two tailors are two rows")
    P.see("At cap: Herbalism 300", "Aldric's Herbalism at its cap folds into one line")
    P.see("At cap: Alchemy 300, Herbalism 300", "Cassiel's professions at their cap fold into one line")
    P.see("Zero to Hero", "the rail offers a profession nobody has yet")
    P.look("Level up tab")

    P.step("a plan: Aldric's Tailoring from 50 to 80, each step with its crafts and net")
    P.click(rows(function(r) return r.sel.char == me and r.sel.key == "Tailoring" end)[1])
    P.type(lp.targetBox.edit, "80", { enter = true })
    local sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("Tailoring 50 to 80", 1, true) and sum:find("for Aldric", 1, true), "the summary is Aldric's plan to 80", sum)
    local steps = {}
    for _, r in ipairs(lp.rungs.items) do if visible(r) and r.st then steps[#steps + 1] = r end end
    if not P.expect(#steps >= 2, "the route has at least two steps", tostring(#steps)) then return end
    for _, r in ipairs(steps) do
      local sub = P.Ids.plain(r.sub:GetText() or "")
      P.expect(sub:find(r.st.crafts .. " craft", 1, true), "each step row says its crafts", sub)
      P.eq(P.Ids.plain(r.netLab:GetText() or ""), "net", "each step row shows its net")
    end

    P.step("the skill bar in the route: a part per step, hover shows the step, a click picks it")
    local segs = {}
    for _, t in ipairs(lp.skillSegs.items) do if visible(t) and t.st then segs[#segs + 1] = t end end
    P.eq(#segs, #steps, "one bar part per step")
    P.expect(math.abs(lp.skillBar:GetWidth() - steps[1]:GetWidth()) < 1, "the bar is as wide as the route's rows")
    local second = segs[2]
    local tip = P.hover(second)
    P.expect(tip and tip:find(second.st.name, 1, true) and tip:find("Resale", 1, true), "hovering a bar part shows its step", tip)
    P.unhover()
    P.click(second)
    P.expect(steps[2].fill:IsShown() and not steps[1].fill:IsShown(), "a click on the bar part picks its step's row")
    P.see(second.st.name, "the detail shows the picked step")
    P.see(("skill %d to %d"):format(second.st.from, second.st.to), "the detail names the step's skill")

    P.step("Whole plan: what to buy; stock on another character says to mail it")
    P.click(lp.planButton)
    local mats = lp.matsList
    local boltRow
    for _, c in ipairs(P.all({ within = mats.frame })) do
      if c.f.data and c.f.data.itemID == BOLT then boltRow = c.f end
    end
    if P.expect(boltRow, "the materials list Bolt of Linen Cloth") then
      local g = boltRow.data.g
      P.eq(g.held, math.min(30, g.want), "Have counts Elowen's Bolts")
      tip = P.hover(boltRow)
      P.expect(tip and tip:find("Elowen, mail it to Aldric", 1, true), "the tooltip says to mail the Bolts from Elowen", tip)
      P.unhover()
    end
    P.see("To buy, ", "the whole plan's total to buy")
    P.look("Level up whole plan")

    P.step("Put on (AGB) Level up: the route is kept and its missing materials go on the list")
    P.click(lp.listButton)
    local list = P.PG.data.shoppingLists[LU.LIST_NAME]
    P.expect(list and #list > 0, "the (AGB) Level up list holds the materials")
    P.expect(LU.SavedPlan(db, me, "Tailoring"), "the route is kept")
    P.eq(P.Ids.plain(lp.listButton:GetText() or ""), "Update (AGB) Level up", "the button now updates the list")
    P.expect(visible(lp.replanButton), "Replan shows for a kept route")

    P.step("Elowen's Tailoring plans after Aldric's route went on the list: Have leaves out what that route counts")
    for _ = 1, 10 do P.wheel(lp.railColumn, -1) end -- Elowen is at the rail's end, over Not learned
    P.click(rows(function(r) return r.sel.char == ELOWEN and r.sel.key == "Tailoring" end)[1])
    P.type(lp.targetBox.edit, "80", { enter = true })
    sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("Tailoring 60 to 80", 1, true) and sum:find("for Elowen", 1, true), "the summary is Elowen's plan", sum)
    P.see("Planned for Elowen", "the plan says whose it is")
    P.see("Have leaves out what Aldric's Tailoring route counts", "the note names the route listed first")
    P.click(lp.planButton)
    boltRow = nil
    for _, c in ipairs(P.all({ within = lp.matsList.frame })) do
      if c.f.data and c.f.data.itemID == BOLT then boltRow = c.f end
    end
    if P.expect(boltRow, "Elowen's materials list Bolt of Linen Cloth") then
      local g = boltRow.data.g
      P.expect((g.reserved or 0) > 0 and g.held < 30, "Have is what Aldric's route left of the 30 Bolts",
        ("held %s reserved %s"):format(tostring(g.held), tostring(g.reserved)))
      tip = P.hover(boltRow)
      P.expect(tip and tip:find("Counted by Aldric's Tailoring route", 1, true), "the tooltip says which route counts them", tip)
      P.unhover()
    end
    P.click(lp.listButton)
    P.expect(LU.SavedPlan(db, ELOWEN, "Tailoring"), "Elowen's route is kept too")
    list = P.PG.data.shoppingLists[LU.LIST_NAME]
    local want = LU.KeptBuy(db)
    P.eq(list and #list, #want, "the list holds every kept route's missing materials")
    local text = table.concat(list or {}, "\n") .. "\n"
    for _, b in ipairs(want) do
      P.expect(text:find('"' .. A.Market.NameOf(b.itemID) .. '";[;%d]*;' .. b.need .. '\n'), "the list asks for " .. b.need .. " " ..
        tostring(A.Market.NameOf(b.itemID)) .. ", what both routes still miss", text)
    end

    P.step("a window wider than the default: the page keeps a margin from both edges")
    P.size(1200, 640)
    local inset = lp.frame:GetLeft() - P.view().frame:GetLeft()
    local insetR = P.view().frame:GetRight() - lp.frame:GetRight()
    P.expect(inset >= 4 and math.abs(inset - insetR) < 1, "the page keeps an even margin", ("%.1f / %.1f"):format(inset, insetR))
    P.open("bags")
    local bp = P.view().pages.bags
    P.expect(bp.frame:GetLeft() - P.view().frame:GetLeft() >= 4, "another tab keeps the margin too")
    P.open("levelup")
    P.look("Level up, wide window")

    P.step("the smallest window at the largest text")
    P.size(840, 498)
    P.textSize("largest")
    P.look("Level up, smallest window, largest text")
  end,
}

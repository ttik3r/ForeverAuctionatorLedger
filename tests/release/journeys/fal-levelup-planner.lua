-- The level up planner's pricing and routes, through /fal levelup and the Level up tab:
-- - FAL-561: a crafted item counts at 80% of its AH price, for at most a quarter of a week of AH sales over the plan;
--   the rest at the vendor price.
-- - FAL-606: an item the sell verdict sends to a vendor counts at the vendor price, every unit.
-- - FAL-562: Mooncloth is never a step, and a recipe that needs Mooncloth counts it at its AH price, not at what making it
--   cost.
-- - FAL-568: the route put on the list is kept while prices move; skill gained drops the crafts done and the list asks
--   for what is still missing; replan plans at today's prices; a kept recipe that turns grey early is let go, with a note.
-- - FAL-572: Enchanting plans on the enchants the window showed, with no resale; with nothing that gives skill-ups it says
--   it can't plan, and asks for the window when some enchants have no colours yet.
local LINEN, BOLT, LEATHER, FELCLOTH, MOONCLOTH = 2589, 2996, 2318, 14256, 14342
-- Bolt of Linen Cloth is a real Tailoring spell (orange below 25, Linen x2 -> Bolt); the game data has no Linen
-- Wristwraps, so only its window colours count (and a grey there is the end of it).
local BOLT_SPELL, WRAPS, MOON_SPELL, ROBE = 2963, 90901, 18560, 90900
local ENCH_A, ENCH_B = 92001, 92002 -- enchants (no product) the Enchanting window lists

local function openWindow(P, prof, skill, max, recipes, colours, profID)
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
        return { outputItemID = recipes[id].o, quantityMin = recipes[id].o and 1 or nil, quantityMax = recipes[id].o and 1 or nil,
          reagentSlotSchematics = slots }
      end,
      GetRecipeInfo = function(id) return { name = recipes[id].n, learned = true, relativeDifficulty = colours[id] } end,
      GetBaseProfessionInfo = function() return { professionName = prof, professionID = profID, skillLevel = skill, maxSkillLevel = max } end,
    }
  end)
  P.event("TRADE_SKILL_SHOW")
  P.wait(A.Recipes.DEBOUNCE + 1)
  P.event("TRADE_SKILL_CLOSE")
  P.game("the window is closed", function() C_TradeSkillUI = saved end)
end

local TAILORING = {
  [BOLT_SPELL] = { n = "Bolt of Linen Cloth", o = BOLT, r = { { LINEN, 2 } } },
  [WRAPS] = { n = "Linen Wristwraps", o = 2576, r = { { LEATHER, 1 } } },
}

return {
  name = "fal-levelup-planner",
  title = "A player's level up plans price resale, skip cooldown crafts, keep the listed route and plan Enchanting",
  covers = { "fal-561-levelup-resale-cap", "fal-606-levelup-vendor", "fal-562-levelup-cooldowns", "fal-568-levelup-keep-route",
    "fal-572-levelup-enchanting" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp
    local C = A.Util.CoinsShort
    local price = { [LINEN] = 5, [BOLT] = 1000, [LEATHER] = 50, [FELCLOTH] = 20, [MOONCLOTH] = 300 }
    local chat = P.PG.chat
    local function said(line)
      local from = #chat
      P.slash(line)
      return P.Ids.plain(table.concat(chat, "\n", from + 1))
    end
    local weekly = 22 -- Bolts of Linen the AH sells a week: a quarter is 5

    P.game("AH prices, the AH's sales history (22 Bolts of Linen a week), and Aldric sells the Linen in his bags", function()
      A.Market.FairPrice = function(id) return price[id] or 20 end
      A.History.HomePrice = function(id) return price[id] or 20 end
      local quality = A.DealMath.Quality
      A.DealMath.Quality = function(key, ...)
        if tostring(key) == tostring(BOLT) then return { demand = weekly / 7 / A.DealMath.MARKET_SHARE } end
        return quality(key, ...)
      end
      -- the AH's market value of a Bolt (the sell verdict's AH side) follows the price above
      local valueOf = A.Market.ValueOf
      A.Market.ValueOf = function(key, ...)
        if tostring(key) == tostring(BOLT) then return { value = price[BOLT] } end
        return valueOf(key, ...)
      end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans, db.enchants = {}, nil
      for _, c in pairs(db.inv) do
        for _, loc in ipairs(A.Inventory.LOCS) do
          if type(c[loc]) == "table" then for _, id in ipairs({ LINEN, BOLT, LEATHER, FELCLOTH, MOONCLOTH }) do c[loc][id] = nil end end
        end
      end
      local bagInfo = C_Container.GetContainerItemInfo
      C_Container.GetContainerItemInfo = function(bag, sl)
        local info = bagInfo(bag, sl)
        if info and info.itemID == LINEN then return nil end
        return info
      end
      A.Data.Changed()
    end)
    P.event("BAG_UPDATE_DELAYED")
    P.step("Aldric learns Tailoring and opens its window at 10")
    openWindow(P, "Tailoring", 10, 75, TAILORING, { [BOLT_SPELL] = "optimal", [WRAPS] = "optimal" })
    P.open("levelup")
    local lp = P.view().pages.levelup
    P.step("only the recipes Aldric knows")
    P.choose(lp.waysButton, "Only recipes I know")

    P.step("FAL-561: 15 Bolts from 10 to 25: 5 count at 80% of the AH price, the 10 above a quarter of a week at the vendor")
    local out = said("/fal levelup tail 25")
    local cut = A.Util.Cut()
    local vendor = A.History.VendorPrice(BOLT)
    P.expect(vendor and vendor > 0, "Bolt of Linen Cloth has a vendor price", tostring(vendor))
    local res = LU.ForChar(db, 25, "Tailoring", nil, "Tailoring", false, nil, LU.PageOpts(db))
    local st = res and res.steps[1]
    if P.expect(st and st.name == "Bolt of Linen Cloth" and st.crafts == 15, "the plan makes 15 Bolts", st and st.name) then
      local want = 5 * 1000 * 0.8 * (1 - cut) + 10 * vendor
      P.eq(st.ahUnits .. "/" .. st.vendorUnits, "5/10", "5 at the AH, 10 to a vendor")
      P.expect(math.abs(st.credit - want) <= 1, "resale: 5 at 80% of the AH price after the cut, 10 at the vendor's",
        ("%s, want %s"):format(tostring(st.credit), tostring(want)))
      P.expect(out:find("Bolt of Linen Cloth: 15 crafts, 10-25 (orange), cost " .. P.Ids.plain(C(st.gross)) .. ", resale "
        .. P.Ids.plain(C(st.credit)), 1, true), "chat gives the step with that resale", out)
    end
    P.click(lp.railRows.items[1]) -- Aldric's first profession, then Tailoring
    for _, r in ipairs(lp.railRows.items) do
      if r:IsVisible() and r.sel and r.sel.char == me and r.sel.key == "Tailoring" then P.click(r) end
    end
    P.type(lp.targetBox.edit, "25", { enter = true })
    P.click(lp.rungs.items[1])
    P.see("Resale: 5 at the AH, 10 to a vendor", "the step's detail splits the resale")

    P.step("FAL-606: at an AH price the vendor matches, the sell verdict sends every Bolt to a vendor")
    P.game("Bolts of Linen sell for 30c on the AH, what a vendor pays", function() price[BOLT] = 30; A.Data.Changed() end)
    res = LU.ForChar(db, 25, "Tailoring", nil, "Tailoring", false, nil, LU.PageOpts(db))
    st = res and res.steps[1]
    local verdict = A.SellAdvisor.Evaluate({ itemID = BOLT }, A.SellAdvisor.Context(db, time()))
    P.eq(verdict and verdict.best, "vendor", "Bags and the tooltip say: sell it to a vendor")
    if P.expect(st and st.name == "Bolt of Linen Cloth", "the plan still makes Bolts") then
      P.eq(st.ahUnits .. "/" .. st.vendorUnits, "0/15", "none at the AH, all 15 to a vendor")
      P.eq(st.credit, verdict and verdict.net and 15 * verdict.net, "every Bolt at the vendor verdict's price")
    end
    P.open("levelup")
    P.click(lp.rungs.items[1])
    P.see("Resale: 0 at the AH, 15 to a vendor", "the step's detail says all go to a vendor")
    P.game("Bolts of Linen back at 1000c", function() price[BOLT] = 1000; A.Data.Changed() end)

    P.step("FAL-568: the listed route is kept when the Wristwraps gets cheaper")
    out = said("/fal levelup tail 25 list")
    P.expect(out:find("Bolt of Linen Cloth: 15 crafts", 1, true), "the plan makes Bolts", out)
    local list = P.PG.data.shoppingLists[LU.LIST_NAME]
    local function linenOnList()
      for _, s in ipairs(P.PG.data.shoppingLists[LU.LIST_NAME] or {}) do
        local n = s:match('^"Linen Cloth";[;%d]*;(%d+)$')
        if n then return tonumber(n) end
      end
    end
    local first = linenOnList()
    P.expect(list and first and first > 0, "the list asks for the Linen", list and table.concat(list, " / "))
    P.game("Linen Cloth goes up to 5s", function() price[LINEN] = 500; A.Data.Changed() end)
    out = said("/fal levelup tail 25")
    P.expect(out:find("Bolt of Linen Cloth: 15 crafts, 10-25 (orange, kept)", 1, true), "the kept route stands, marked kept", out)
    P.expect(not out:find("Linen Wristwraps", 1, true), "the cheaper Wristwraps waits for a replan", out)
    P.expect(out:find("/fal levelup replan plans again", 1, true), "the note says how to plan again", out)

    P.step("skill gained: the crafts done drop and the list asks only for what is still missing")
    openWindow(P, "Tailoring", 15, 75, TAILORING, { [BOLT_SPELL] = "optimal", [WRAPS] = "optimal" })
    out = said("/fal levelup tail 25 list")
    P.expect(out:find("Bolt of Linen Cloth: 10 crafts, 15-25 (orange, kept)", 1, true), "5 crafts done: 10 left", out)
    local second = linenOnList()
    P.eq(first and second and first - second, 10, "the list asks for 10 Linen less (5 crafts of 2)")

    P.step("/fal levelup replan: the kept route goes and the plan takes today's prices")
    out = said("/fal levelup tail 25 replan")
    P.expect(out:find("kept route dropped: planned again at today's prices", 1, true), "replan says so", out)
    P.expect(out:find("Linen Wristwraps: ", 1, true) and not out:find("kept)", 1, true), "the cheaper Wristwraps now, nothing kept", out)

    P.step("a kept recipe that turns grey early is let go, with a note")
    said("/fal levelup tail 25 list")
    openWindow(P, "Tailoring", 18, 75, TAILORING, { [BOLT_SPELL] = "optimal", [WRAPS] = "trivial" })
    P.see("Linen Wristwraps left the kept route at 18 (grey there): planned again from there.",
      "the open Level up tab says which recipe left the route, and why")
    out = said("/fal levelup tail 25")
    P.expect(out:find("Bolt of Linen Cloth: ", 1, true) and not out:find("Wristwraps", 1, true) and not out:find("kept", 1, true),
      "the plan goes on with the Bolts, nothing kept", out)

    P.step("FAL-562: Mooncloth is never a step; Moon Robe counts its Mooncloth at the AH price, not what making it cost")
    P.game("Aldric made 2 Mooncloth last week, from Felcloth at 40c each", function()
      db.crafts = db.crafts or {}
      db.crafts[#db.crafts + 1] = { itemID = MOONCLOTH, qty = 2, cost = 80, t = time() - 7 * 86400, char = me }
      A.Data.Changed()
    end)
    local basis, how = A.Cost.Basis(db, { itemID = MOONCLOTH })
    P.eq(how, "crafted", "Mooncloth's cost basis is what making it cost")
    P.expect(basis and basis < price[MOONCLOTH], "making it cost less than its AH price", tostring(basis))
    openWindow(P, "Tailoring", 250, 300, {
      [MOON_SPELL] = { n = "Mooncloth", o = MOONCLOTH, r = { { FELCLOTH, 2 } } },
      [ROBE] = { n = "Moon Robe", o = 2577, r = { { MOONCLOTH, 1 }, { LINEN, 1 } } },
    }, { [MOON_SPELL] = "optimal", [ROBE] = "optimal" })
    out = said("/fal levelup tail 251")
    P.expect(not out:find("Mooncloth:", 1, true), "no Mooncloth step, though it is the cheapest", out)
    P.expect(out:find("Moon Robe: 1 craft, 250-251 (orange), cost " .. P.Ids.plain(C(price[MOONCLOTH] + price[LINEN])), 1, true),
      "Moon Robe costs Mooncloth at its AH price plus the Linen", out)

    P.step("FAL-572: Enchanting with no enchant that gives skill-ups says it can't plan, and asks for the window")
    openWindow(P, "Enchanting", 296, 300, {
      [ENCH_A] = { n = "Enchant Chest - Lesser Shine", r = { { LINEN, 1 } } },
      [ENCH_B] = { n = "Enchant Boots - Lesser Shine", r = { { LINEN, 1 } } },
    }, { [ENCH_A] = "trivial" }, 333)
    out = said("/fal levelup ench")
    P.expect(out:find("can't plan Enchanting from 296: none of your recipes gives skill-ups there", 1, true), "no empty plan: it says so", out)
    P.expect(out:find("1 without skill-up colours: open the profession window to record them", 1, true), "and how to get the missing colours", out)
    P.expect(not out:find("cost 0", 1, true), "no 0-cost plan", out)

    P.step("FAL-572: the enchants the window shows plan Enchanting, with no resale")
    openWindow(P, "Enchanting", 296, 300, {
      [ENCH_A] = { n = "Enchant Chest - Lesser Shine", r = { { LINEN, 1 } } },
      [ENCH_B] = { n = "Enchant Boots - Lesser Shine", r = { { LINEN, 1 } } },
    }, { [ENCH_A] = "trivial", [ENCH_B] = "optimal" }, 333)
    out = said("/fal levelup ench 298")
    P.expect(out:find("Enchanting 296 to 298: cost ", 1, true), "the plan reaches 298", out)
    P.expect(out:find("Enchant Boots - Lesser Shine: 2 crafts, 296-298 (orange", 1, true), "it crafts the enchant", out)
    P.expect(not out:find("resale", 1, true), "an enchant has no resale", out)
    P.choose(lp.waysButton, "Trainer recipes")
    P.choose(lp.waysButton, "Recipes vendors sell")
    P.choose(lp.waysButton, "Recipes on the AH")
  end,
}

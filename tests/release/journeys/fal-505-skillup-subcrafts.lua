-- SkillUp Forever (FAL-505): a craft whose reagents SkillUp can make from raw materials, cheaper than buying them, is costed
-- through those sub-crafts. The craft detail's Materials tile, reagent table and profit use the raw materials and a line names
-- the parts to craft; the Crafts list, the shopping list and the Plan follow, but only when every raw material has a price.
-- Without SkillUp nothing changes. SkillUp is mocked by its public API (version 1).
local MONGOOSE = 3000 -- Elixir of the Mongoose: 13465 x2, 13466 x2, 18256 x1
local MADE, RAW = 13465, 3372 -- the reagent SkillUp crafts from 4 of the raw material
local UNPRICED = 99999

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end

return {
  name = "fal-505-skillup-subcrafts",
  title = "A player with SkillUp Forever sees a craft costed through its cheaper sub-crafts in the detail, the list, the shopping list and the Plan",
  covers = { "fal-505-skillup-subcrafts" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local C = A.Crafting
    local subs, mats
    local function install(on)
      if on then
        SkillUpForever = { API = {
          version = 1,
          SubComponents = function(spell) if spell == MONGOOSE then return subs, subs == nil and "none" or nil end return nil, "none" end,
          RequiredMaterials = function(spell) if spell == MONGOOSE then return mats end return nil, "none" end,
          Subscribe = function() return function() end end,
        } }
      else
        SkillUpForever = nil
      end
      A.SkillUp.Reset()
      A.Data.Changed()
    end
    local function craftRow(page)
      for _, r in ipairs(page.rows) do if r.recipeID == MONGOOSE then return r end end
    end

    local PRODUCT = "13452" -- the elixir the recipe makes
    P.game("Auctionator has a steady price history for the elixir, with room to sell", function()
      local D = P.PG.data
      local rec = A.DB.Get().recipes[MONGOOSE]
      rec.kb = rec.kb or {}
      rec.kb[A.Util.Char()] = true -- the Plan plans crafts of the character in the window
      for _, inv in pairs(A.DB.Get().inv) do -- none of the elixirs are held, so the Plan has room to craft them
        for _, where in ipairs({ "bags", "bank", "mail" }) do if inv[where] then inv[where][13452] = nil end end
      end
      local base = D.cur[PRODUCT] or A.Market.FairPrice(13452)
      local today, h = D.today(), {}
      for i = 1, 14 do
        local low = base
        h[i] = { rawDay = today - (14 - i), minSeen = low, maxSeen = math.floor(low * 1.1), available = 20 }
      end
      D.hist[PRODUCT] = h
      D.cur[PRODUCT] = h[14].minSeen
      Auctionator.Database.db[PRODUCT] = { m = D.cur[PRODUCT] }
      for _, cb in ipairs(D.dbCallbacks) do cb() end
    end)
    P.wait(65) -- the add-on reads Auctionator's prices again after a minute
    P.game("SkillUp Forever is not loaded", function() install(false) end)
    P.open("crafts")
    local page = P.view().pages.goldmaking
    local direct = craftRow(page)
    if not P.expect(direct, "the Mongoose craft is in the Crafts list") then return end
    local directCost, directProfit = direct.cost, direct.profit
    P.eq(direct.sub, nil, "without SkillUp the cost is the reagents'")

    P.step("without SkillUp: the detail has no sub-craft line")
    local crow = rowOf(P, page.clist, function(x) return x.recipeID == MONGOOSE end)
    if not P.expect(crow, "its row is on screen") then return end
    P.click(crow)
    P.expect(page.craftDetail.frame:IsVisible(), "the detail opens")
    P.notSee("Crafting the parts", "the detail has a sub-craft line without SkillUp")
    P.click(page.craftDetail.back)

    P.step("SkillUp crafts a reagent from a raw material that is priced: the cost goes through it")
    subs = { { recipeID = 99001, itemID = MADE, crafts = 2, made = 2 } }
    mats = { { itemID = 13466, count = 2 }, { itemID = 18256, count = 1 }, { itemID = RAW, count = 4 } }
    P.game("SkillUp Forever answers with the sub-crafts", function() install(true) end)
    local sub = craftRow(page)
    if not (P.expect(sub, "the craft is still listed") and P.expect(sub.sub, "its cost goes through the sub-crafts")) then return end
    P.expect(sub.cost < directCost, "which is cheaper", sub.cost .. " vs " .. directCost)
    P.eq(sub.sub.saves, directCost - sub.cost, "it says how much it saves")
    P.expect(sub.profit > directProfit, "so the profit is higher", tostring(sub.profit))
    P.eq(sub.profit, directProfit + (directCost - sub.cost), "by exactly the saving")
    crow = rowOf(P, page.clist, function(x) return x.recipeID == MONGOOSE end)
    if not P.expect(crow, "its row is on screen") then return end
    P.click(crow)
    P.expect(page.craftDetail.frame:IsVisible(), "the detail opens")
    P.see("Crafting the parts: " .. A.Market.NameOf(MADE) .. " (2 crafts). Materials cost", "the detail names the parts to craft, how many crafts and what the materials cost")
    P.see("instead of", "against buying them")
    P.see(A.Market.NameOf(RAW), "the reagent table shows the raw material")
    local raw = {}
    for _, m in ipairs(sub.sub.materials) do raw[m.itemID] = m.qty end
    P.eq(raw[RAW], 4, "the reagent table has the raw material")
    P.eq(raw[MADE], nil, "and no longer the part itself")
    local sum = 0
    for _, m in ipairs(sub.sub.materials) do sum = sum + m.cost end
    P.eq(sum, sub.cost, "the table adds up to the Materials tile")
    P.click(page.craftDetail.back)

    P.step("the shopping list buys the raw materials, not the parts")
    P.click(page.createButton)
    P.wait(0.3)
    local list = P.PG.data.shoppingLists[C.LIST_NAME]
    local names = list and table.concat(list, "\n") or ""
    if list then
      for _, e in ipairs(list) do names = names .. "\n" .. (type(e) == "table" and (e.searchString or e.term or "") or "") end
    end
    P.expect(list, "the Crafts list was created")
    P.expect(A.Market.NameOf(RAW) and names:find(A.Market.NameOf(RAW), 1, true), "it has the raw material", names)
    P.expect(not names:find(A.Market.NameOf(MADE), 1, true), "and not the part SkillUp crafts", names)

    P.step("the Plan costs the craft through the sub-crafts")
    local planned
    for _, r in ipairs(page:PlanCrafts()) do if r.recipeID == MONGOOSE then planned = r end end
    if P.expect(planned, "the Plan's craft rows have it") then P.eq(planned.cost, sub.cost, "at the sub-crafts' cost") end
    P.open("plan")
    P.wait(3)
    local pv = P.view().pages.goldmaking.planView
    local action
    for _, a in ipairs(pv.result.actions) do
      if a.kind == "craft" and a.target and a.target.recipeID == MONGOOSE then action = a end
    end
    if P.expect(action, "the Plan page lists the Mongoose craft") then
      P.eq(action.cost, sub.cost * action.qty, "its cost is the sub-crafts' cost for each craft")
      local planRow
      for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
        local d = c.f.data
        if d == action or (d and d.action == action) then planRow = c.f end
      end
      if P.expect(planRow, "its row is on the Plan") then
        local tip = P.hover(planRow)
        P.expect(tip and P.Ids.plain(tip):find(P.Ids.plain(A.Util.CoinsShort(sub.cost)), 1, true), "the reason's materials are the sub-crafts' cost", tip)
        P.unhover()
        P.click(planRow)
        local detail = P.Ids.plain(P.text())
        P.expect(detail:find("Materials " .. P.Ids.plain(A.Util.CoinsShort(action.cost)), 1, true), "the detail's Materials line is the sub-crafts' cost for all the crafts", detail:match("Materials.-CONFIDENCE"))
        -- The Plan never lists a craft's reagents as rows of their own: what it has you buy is the Cost column, the gold the
        -- craft needs. It is the raw materials' cost (Crafting.Inputs), not the parts' price at the AH.
        local held = math.min(action.qty, sub.canCraft or 0)
        P.eq(action.gold, sub.cost * (action.qty - held), "the gold the Plan has you spend is the raw materials' cost")
        P.expect(action.gold < directCost * (action.qty - held), "less than buying the parts would cost", action.gold .. " vs " .. directCost)
        local cells = {}
        for _, c in ipairs(planRow.cells or {}) do if c.fs and c.fs:IsVisible() then cells[#cells + 1] = P.Ids.plain(c.fs:GetText() or "") end end
        local line = table.concat(cells, " | ")
        P.expect(action.gold == 0 or line:find(P.Ids.plain(A.Util.CoinsUnit(action.gold)), 1, true), "the row's Cost column shows it", line)
      end
    end
    P.open("crafts")

    P.step("a raw material without a price: the list does not follow")
    mats[#mats + 1] = { itemID = UNPRICED, count = 1 }
    P.game("one raw material has no price", function() install(true) end)
    local again = craftRow(page)
    if P.expect(again, "the craft is still listed") then
      P.eq(again.sub, nil, "its cost is the reagents' again")
      P.eq(again.cost, directCost, "the same as without SkillUp")
    end

    P.step("SkillUp gone: nothing changes")
    P.game("SkillUp Forever is not loaded", function() install(false) end)
    local back = craftRow(page)
    if P.expect(back, "the craft is listed") then
      P.eq(back.sub, nil, "no sub-crafts")
      P.eq(back.cost, directCost, "the original cost")
      P.eq(back.profit, directProfit, "and profit")
    end
  end,
}

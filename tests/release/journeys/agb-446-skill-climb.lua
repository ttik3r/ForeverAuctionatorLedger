-- Crafts > Can learn > All recipes counts the skill climb in a new recipe's payback (AGB-446): a recipe above your best
-- skill, or in a profession none of your characters has, shows the Level up planner's net cost to reach it (from your best
-- skill or from 1) in the Climb column and in its tooltip, and Pays back counts the recipe's price plus that climb. A climb the
-- planner cannot price says why. A click on a row opens the item peek (AGB-480 dropped the Shift-click to Market).
local FA, ENG, LW = 16112, 13310, 15724
-- 16112 First Aid 180 (vendor 22s; 4306 x2 -> 6451), 13310 Engineering 180 (vendor 20s; 4371, 1529, 3864 -> 4407),
-- 15724 Leatherworking 255 (8170 x4, 15408 x4, 14341 -> 15077)
local PRODUCT = { [6451] = 5000, [4407] = 6000, [15077] = 9000 }

-- a recipe's row (not the item row under it), scrolled into view
local function rowOf(P, list, pred)
  list:ScrollTo(function(d) return not d.childOf and pred(d) end)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and not d.childOf and pred(d) then return c.f, d end
  end
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end
local function cell(P, row, list, key) return P.Ids.plain(row.cells[colOf(list, key)].fs:GetText() or "") end

return {
  name = "agb-446-skill-climb",
  title = "A player sees what the skill climb to a new recipe costs in All recipes, in the Pays back, and why a climb is not priced",
  covers = { "agb-446-skill-climb" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M, U, RS = A.Market, A.Util, A.RecipeSources
    local db = P.db()
    local me = "Thaddeus-Normal"
    local priced = true

    P.game("a character with Engineering 150 and Leatherworking 262; the three products at a price, every other item at 1s", function()
      A.LevelUp.RecordSkill(db, me, "Engineering", 150, 225)
      A.LevelUp.RecordSkill(db, me, "Leatherworking", 262, 300)
      local price = function(id) if priced then return PRODUCT[id] or 100 end end
      M.FairPrice = function(id) return price(id) end
      A.History.HomePrice = function(id) return price(id) end
      A.Data.Changed()
    end)

    P.step("Can learn now has no Climb column; All recipes brings it")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    local climbCol = colOf(list, "climb")
    P.eq(list.off[climbCol], true, "Can learn now leaves the Climb column out")
    for _, r in ipairs(learn.rows) do
      if r.climb ~= nil or r.climbTo ~= nil then P.expect(false, "Can learn now computed a climb for " .. tostring(r.itemName)) break end
    end
    P.click(learn.allChip)
    P.expect(not list.off[climbCol], "All recipes shows the Climb column")

    P.step("a profession nobody has: the climb runs from 1, and Pays back counts the recipe's price plus the climb")
    P.choose(learn.profButton, "First Aid")
    local fa, faRow = rowOf(P, list, function(d) return d.itemID == FA end)
    if not P.expect(fa, "the First Aid recipe is listed") then return end
    P.eq(faRow.status, "new", "nobody has First Aid")
    P.eq(faRow.climbFrom, 1, "the climb starts at 1")
    P.eq(faRow.climbTo, 180, "and ends at the recipe's skill")
    if P.expect(faRow.climb and faRow.climb > 0, "the climb has a cost", tostring(faRow.climb)) then
      P.eq(cell(P, fa, list, "climb"), P.Ids.plain(U.CoinsCompact(faRow.climb)), "the Climb cell shows it")
      P.eq(faRow.payback, RS.Payback(faRow.price + faRow.climb, faRow.profit), "Pays back is price + climb over the profit per craft")
      P.expect(faRow.payback > RS.Payback(faRow.price, faRow.profit), "which takes longer than the recipe's price alone")
      P.expect(cell(P, fa, list, "payback"):find("^" .. faRow.payback .. " craft"), "the Pays back cell shows it", cell(P, fa, list, "payback"))
      local tip = P.hover(fa)
      local est = faRow.climbEst and " (estimate)" or ""
      P.expect(tip and tip:find("Climb from 1 to 180: " .. P.Ids.plain(U.Coins(faRow.climb, true)) .. est, 1, true), "the tooltip gives the climb", tip)
      P.expect(tip and tip:find("Recipe and climb: " .. P.Ids.plain(U.Coins(faRow.price + faRow.climb, true)), 1, true), "and the recipe and climb together", tip)
      P.unhover()
    end

    P.step("a profession you have, a recipe above your best skill: the climb starts at that skill")
    P.choose(learn.profButton, "Engineering")
    local eng, engRow = rowOf(P, list, function(d) return d.itemID == ENG end)
    if P.expect(eng, "the Engineering recipe is listed") then
      P.eq(engRow.status, "skill", "above the best Engineering skill")
      P.eq(engRow.climbFrom, 150, "the climb starts at the best skill (Thaddeus 150)")
      P.eq(engRow.climbTo, 180, "and ends at the recipe's skill")
      P.expect(engRow.climb ~= nil, "and is priced")
      local tip = P.hover(eng)
      P.expect(tip and tip:find("Climb from 150 to 180: ", 1, true), "the tooltip gives it", tip)
      P.unhover()
    end

    P.step("a recipe a character can learn now has no climb")
    P.choose(learn.profButton, "Leatherworking")
    local lw, lwRow = rowOf(P, list, function(d) return d.itemID == LW end)
    if P.expect(lw, "the Leatherworking recipe is listed") then
      P.eq(lwRow.status, "can", "a character has the skill")
      P.eq(lwRow.climb, nil, "no climb")
      P.eq(cell(P, lw, list, "climb"), "-", "the Climb cell is empty")
      local tip = P.hover(lw)
      P.expect(tip and not tip:find("Climb from", 1, true), "no climb in its tooltip", tip)
      P.unhover()
    end

    P.step("a climb the planner cannot price says why in the tooltip")
    P.game("a new scan and no prices for anything", function()
      priced = false
      local stamp = A.History.Stamp
      A.History.Stamp = function(...) return tostring(stamp(...)) .. "x" end
      A.Data.Changed()
    end)
    P.choose(learn.profButton, "First Aid")
    fa, faRow = rowOf(P, list, function(d) return d.itemID == FA end)
    if P.expect(fa, "the First Aid recipe is listed") then
      P.eq(faRow.climb, nil, "no climb cost")
      P.expect(faRow.climbWhy ~= nil, "the row says why")
      P.eq(cell(P, fa, list, "climb"), "-", "the Climb cell shows nothing")
      local tip = P.hover(fa)
      P.expect(tip and tip:find("Climb from 1 to 180: not priced", 1, true), "the tooltip says the climb is not priced", tip)
      P.unhover()
    end

    P.step("a click on a row opens the item peek, not Market; so does a Shift-click")
    local viewBefore = P.view().page
    P.click(fa)
    local peek = P.window().peek
    P.expect(peek and peek.frame:IsVisible(), "a click opens the item peek")
    P.eq(P.view().page, viewBefore, "the page stays on Crafts")
    if peek then P.click(peek.closeButton) end
    fa = rowOf(P, list, function(d) return d.itemID == FA end)
    P.shiftClick(fa)
    peek = P.window().peek
    P.expect(peek and peek.frame:IsVisible(), "a Shift-click opens the item peek too")
    P.eq(P.view().page, viewBefore, "and does not open Market")
    if peek then P.click(peek.closeButton) end
  end,
}

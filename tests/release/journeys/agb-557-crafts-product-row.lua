-- Crafts > Can learn (AGB-557): under each recipe that makes an item, a tabbed row with that item, its market value per
-- unit under Profit and its own tooltip; a sort keeps it with its recipe; an enchant has none; the counts stay recipes.
local RS_FA, RS_ENG, RS_ENCH = 16112, 13310, 11038
-- 16112 First Aid 180 (vendor, makes 6451 from 4306 x2), 13310 Engineering 180 (vendor, makes 4407), 11038 an enchant
local PRICE = { [4306] = 100, [6451] = 2000, [4371] = 100, [1529] = 100, [3864] = 100, [4407] = 5000 }

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f, d end
  end
end
-- the row for a recipe, scrolled into view; the item row under it too when it has one
local function recipeRow(P, list, id)
  local function pred(d) return d.itemID == id and d.where ~= nil end
  local at = list:ScrollTo(pred)
  if at and at.sub then
    if not rowOf(P, list, function(d) return d == at.sub end) then list:ScrollTo(function(d) return d == at.sub end) end
  end
  return rowOf(P, list, pred)
end
local function colOf(list, key)
  for i, c in ipairs(list.columns) do if c.key == key then return i end end
end
local function cell(P, row, list, key) return P.Ids.plain(row.cells[colOf(list, key)].fs:GetText() or "") end

return {
  name = "agb-557-crafts-product-row",
  title = "A player reads what a recipe makes in Crafts > Can learn: the item sits tabbed under the recipe, priced per unit, through sorting",
  covers = { "agb-557-crafts-product-row" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M, U = A.Market, A.Util

    P.game("prices for two recipes' materials and products", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      A.Data.Changed()
    end)

    P.step("open Can learn > All recipes, filtered to First Aid")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    if not P.expect(learn.frame:IsVisible(), "Can learn opens over the Crafts list") then return end
    local list = learn.list
    P.click(learn.allChip)
    P.choose(learn.profButton, "First Aid")
    local recipe, data = recipeRow(P, list, RS_FA)
    if not P.expect(recipe, "the First Aid recipe is on screen") then return end

    P.step("the item it makes sits right under it, tabbed once, with its value per unit under Profit")
    P.eq(data.product, 6451, "the recipe row knows what it makes")
    local sub = rowOf(P, list, function(d) return d.childOf == data end)
    if not P.expect(sub, "its item row is on screen") then return end
    local _, ry = recipe:GetCenter()
    local _, sy = sub:GetCenter()
    P.expect(math.abs((ry - sy) - list.rowH) < 1.5, "the item row is the next row down: " .. ry .. " then " .. sy)
    local icon = colOf(list, "itemName")
    local tab = sub.cells[icon].icon:GetLeft() - recipe.cells[icon].icon:GetLeft()
    P.expect(math.abs(tab - recipe.cells[icon].icon:GetWidth()) < 1.5, "the item is tabbed once, an icon's width: " .. tab)
    P.eq(cell(P, sub, list, "profit"), P.Ids.plain(U.CoinsShort(PRICE[6451])), "its market value per unit stands under Profit")
    P.eq(cell(P, sub, list, "who"), "", "its other cells are empty")
    local tip = P.hover(sub)
    P.expect(tip and tip:find("Market value: " .. P.Ids.plain(U.Coins(PRICE[6451], true)) .. " each", 1, true), "its tooltip gives the value per unit", tip)
    P.unhover()

    P.step("sorting by Profit and by Recipe keeps each item row under its recipe")
    for _, key in ipairs({ "profit", "itemName" }) do
      for _ = 1, 2 do
        P.click(list.headers[colOf(list, key)])
        for i, d in ipairs(list.rows) do
          if d.childOf and list.rows[i - 1] ~= d.childOf then P.expect(false, "an item row is not under its recipe after sorting by " .. key) break end
        end
      end
    end
    P.expect(P.Ids.plain(learn.allChip.fs:GetText() or ""):find("^All recipes %(" .. #learn.rows .. "%)$"), "the chip still counts recipes only")

    P.step("an enchant has no item row")
    P.choose(learn.profButton, "Enchanting")
    local ench, enchData = recipeRow(P, list, RS_ENCH)
    if P.expect(ench, "the enchant recipe is listed") then
      P.expect(enchData.product == nil and not rowOf(P, list, function(d) return d.childOf == enchData end), "it makes no item, so no row sits under it")
    end

    P.step("at the largest text the item row stays inside its cells")
    P.textSize("largest")
    P.choose(learn.profButton, "Engineering")
    local eng, engData = recipeRow(P, list, RS_ENG)
    local engSub = eng and rowOf(P, list, function(d) return d.childOf == engData end)
    if P.expect(engSub, "the Engineering recipe's item row is listed") then
      local c = engSub.cells[icon]
      local lay = P.PG.textLayout(c.fs, c.fs:GetWidth())
      P.expect(lay and lay.w <= c.fs:GetWidth() + 0.5, "the item's name stays inside its cell")
      P.expect(c.icon:GetRight() <= c.frame:GetRight() + 0.5, "its icon stays inside its cell")
      local pfs = engSub.cells[colOf(list, "profit")].fs
      local pl = P.PG.textLayout(pfs, pfs:GetWidth())
      P.expect(pl and not pl.cut, "its value is not cut: " .. cell(P, engSub, list, "profit"))
    end
    P.look("Can learn, All recipes, item rows, largest text")
  end,
}

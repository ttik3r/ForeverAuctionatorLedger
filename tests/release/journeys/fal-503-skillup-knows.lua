-- SkillUp Forever (FAL-503): the recipes it saw your characters learn count as known. Crafts > Can learn no longer offers a
-- recipe to an alt that knows it, and the Crafts list's Known by names the alt, even for a character you never opened a
-- profession window on. Nothing is saved from SkillUp; without it nothing changes. SkillUp is mocked by its public API.
local LW = 15724 -- Leatherworking 255 vendor recipe (spell 19048); only Brynna (Leatherworking 262) has the skill
local LW_SPELL = 19048
local PRICE = { [8170] = 50, [15408] = 50, [14341] = 50, [15077] = 9000 }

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
  name = "fal-503-skillup-knows",
  title = "A player with SkillUp Forever no longer is offered a recipe an alt learned, and Known by names the alt",
  covers = { "fal-503-skillup-knows" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market
    local db = P.db()
    local learned = {} -- SkillUp's saved recipes: [key] = { [spell] = true }
    local keys = {}
    local function install(on)
      if on then
        SkillUpForever = { API = {
          version = 1,
          Characters = function() return keys end,
          Knows = function(key, spell) return learned[key] ~= nil and learned[key][spell] == true end,
          Subscribe = function() return function() end end,
        } }
      else
        SkillUpForever = nil
      end
      A.SkillUp.Reset()
      A.Data.Changed()
    end

    P.game("prices for the Leatherworking recipe's craft; SkillUp Forever is not loaded", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      install(false)
    end)

    P.step("without SkillUp: Brynna is offered the recipe she has the skill for")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    P.choose(learn.profButton, "Leatherworking")
    local row, d = rowOf(P, list, function(x) return x.itemID == LW end)
    if not P.expect(row, "Can learn now lists the recipe") then return end
    P.eq(d.status, "can", "a character can learn it")
    P.eq(cell(P, row, list, "who"), "Brynna", "Brynna")

    P.step("SkillUp saw Brynna learn it (its key names her on another realm): she is no longer offered it")
    keys[1] = "Brynna-Otherrealm"
    learned["Brynna-Otherrealm"] = { [LW_SPELL] = true }
    P.game("SkillUp Forever is loaded", function() install(true) end)
    P.eq(rowOf(P, list, function(x) return x.itemID == LW end), nil, "Can learn now no longer offers it")
    P.click(learn.allChip)
    P.choose(learn.profButton, "Leatherworking")
    list:ScrollTo(function(x) return x.itemID == LW end)
    P.wait(0.2)
    P.eq(rowOf(P, list, function(x) return x.itemID == LW end), nil, "nor does All recipes: someone knows it")
    P.eq(db.knownRecipes and db.knownRecipes["Brynna-Normal"] and db.knownRecipes["Brynna-Normal"][LW_SPELL], nil, "nothing is saved from SkillUp")
    P.eq(db.knownRecipes and db.knownRecipes["Brynna-Otherrealm"], nil, "not even its key")

    P.step("the Crafts list names an alt only SkillUp knows, in Known by")
    P.click(page.learnButton) -- closes Can learn
    local craft
    for _, r in ipairs(page.rows) do if r.who then craft = r break end end
    if not P.expect(craft, "a craft with a known-by in the list") then return end
    local before = craft.who
    P.expect(not before:find("Zephyra", 1, true), "nobody named Zephyra knows it yet", before)
    keys[#keys + 1] = "Zephyra-Normal"
    learned["Zephyra-Normal"] = { [craft.recipeID] = true }
    P.game("SkillUp saw an alt Zephyra learn it; Zephyra has no profession window recorded", function() install(true) end)
    local r2
    for _, r in ipairs(page.rows) do if r.recipeID == craft.recipeID then r2 = r end end
    if not P.expect(r2, "the craft is still in the list") then return end
    local names = table.concat(r2.knownBy, ",")
    P.expect(names:find("Zephyra-Normal", 1, true), "its known-by has Zephyra", names)
    local crow = rowOf(P, page.clist, function(x) return x.recipeID == craft.recipeID end)
    if P.expect(crow, "the craft's row is on screen") then
      local tip = P.hover(crow)
      P.expect(tip and tip:find("Zephyra", 1, true), "the tooltip lists her too", tip)
      P.unhover()
    end
    P.eq(db.knownRecipes and db.knownRecipes["Zephyra-Normal"], nil, "Zephyra is not saved either")
    P.expect(db.profSkill["Zephyra-Normal"] == nil, "no profession was saved for her")

    P.step("SkillUp gone: everything is as before")
    P.game("SkillUp Forever is not loaded", function() install(false) end)
    P.click(page.learnButton)
    P.choose(learn.profButton, "Leatherworking")
    P.click(learn.nowChip)
    P.choose(learn.profButton, "Leatherworking")
    P.expect(rowOf(P, list, function(x) return x.itemID == LW end), "Brynna is offered the recipe again")
  end,
}

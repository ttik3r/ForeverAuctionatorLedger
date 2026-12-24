-- Crafts > Can learn > All recipes lists the recipes a profession trainer teaches (Source "Trainer", the skill and fee a
-- Forever trainer asked, or an estimated skill marked ~ where no player saw one (AGB-625), their materials and profit) and
-- shows the standing a recipe's vendor needs: in its Source ("Vendor, Honored") and its tooltip, with the standing of your
-- best character once the game has told Forever (AGB-444).
local TRAINER, ESTIMATE, REP = 8483, 12052, 19215
-- 8483 Tailoring trainer recipe (4305 x3 + 2324 x2 + 4291 -> 6795; a Forever trainer asked skill 125 and 500 copper);
-- 12052 Tailoring trainer recipe no player saw at a trainer (skill ~170); 19215 Tailoring 255, sold for Honored with
-- Timbermaw Hold (14048 x8, 7076 x3, 12803 x3, 14227 x2 -> 19047)
local PRICE = { [4305] = 100, [2324] = 50, [4291] = 20, [6795] = 3000, [4339] = 100, [10285] = 50, [8343] = 20, [10002] = 3000,
  [14048] = 100, [7076] = 500, [12803] = 200, [14227] = 100, [19047] = 90000 }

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
  name = "agb-444-trainer-rep",
  title = "A player reads the trainer's recipes in All recipes and the standing a vendor recipe needs, before and after the game tells Forever",
  covers = { "agb-444-trainer-rep", "agb-625-eglink-recipe-sources" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market
    local RS = A.RecipeSources
    local db = P.db()
    local cut = function(v) return math.floor(M.AfterCut(v, "faction")) end

    P.game("prices for the materials and products; no character has told Forever a standing yet", function()
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      db.reputation = {}
      A.Data.Changed()
    end)

    P.step("open All recipes, only Tailoring")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    P.click(learn.allChip)
    P.choose(learn.profButton, "Tailoring")

    P.step("a trainer recipe: Source says Trainer, the skill and fee a Forever trainer asked, its materials and profit")
    local tr, trRow = rowOf(P, list, function(d) return d.spell == TRAINER end)
    if not P.expect(tr, "the trainer recipe is listed") then return end
    P.eq(cell(P, tr, list, "source"), "Trainer", "Source says Trainer")
    P.eq(cell(P, tr, list, "skill"), "125", "the skill a Forever trainer asked, no ~")
    P.eq(trRow.skillEst, false, "the row says it is no estimate")
    local profit = cut(PRICE[6795]) - (3 * PRICE[4305] + 2 * PRICE[2324] + PRICE[4291])
    P.eq(trRow.profit, profit, "profit: the product after the cut less the three materials")
    P.eq(trRow.price, 500, "the price is the fee a Forever trainer asked")
    local tip = P.hover(tr)
    P.expect(tip and tip:find("Taught by a profession trainer", 1, true), "the tooltip says who teaches it", tip)
    P.expect(tip and not tip:find("The skill is an estimate", 1, true), "and does not call the skill an estimate", tip)
    P.expect(tip and tip:find("Tailoring 125", 1, true), "the tooltip's skill", tip)
    P.unhover()

    P.step("a trainer recipe no player saw at a trainer: the skill is an estimate marked ~, no price")
    local est, estRow = rowOf(P, list, function(d) return d.spell == ESTIMATE end)
    if P.expect(est, "the trainer recipe is listed") then
      P.eq(cell(P, est, list, "skill"), "~" .. estRow.skill, "the skill is an estimate, marked ~")
      P.eq(estRow.skillEst == true and estRow.price == nil, true, "the row says so and has no price")
      tip = P.hover(est)
      P.expect(tip and tip:find("The skill is an estimate", 1, true), "the tooltip says the skill is an estimate", tip)
      P.expect(tip and tip:find("Tailoring ~" .. estRow.skill, 1, true), "the tooltip's skill carries the ~", tip)
      P.unhover()
    end

    P.step("a recipe sold at a standing: Source and tooltip name it; no standing recorded yet counts as enough")
    local rep, repRow = rowOf(P, list, function(d) return d.itemID == REP end)
    if not P.expect(rep, "the Honored vendor recipe is listed") then return end
    P.eq(cell(P, rep, list, "source"), "Vendor, Honored", "Source: where, then the standing it needs")
    tip = P.hover(rep)
    P.expect(tip and tip:find("Needs Honored with Timbermaw Hold", 1, true), "the tooltip names the standing and the faction", tip)
    P.expect(tip and tip:find("Standing not recorded yet: counted as enough.", 1, true), "no standing recorded yet", tip)
    P.unhover()

    P.step("the game tells Forever the standing: Friendly with Timbermaw Hold, and the tooltip shows it")
    P.game("the client answers for the faction", function()
      GetFactionInfoByID = function(id)
        if id == 576 then return "Timbermaw Hold", "", 5 end
      end
    end)
    P.event("UPDATE_FACTION")
    P.wait(A.Recipes.REP_DELAY + 1)
    P.eq(db.reputation[A.Util.Char()] and db.reputation[A.Util.Char()][576], 5, "the standing is saved for this character")
    rep = rowOf(P, list, function(d) return d.itemID == REP end)
    if P.expect(rep, "the recipe is still listed") then
      tip = P.hover(rep)
      P.expect(tip and tip:find("Your best: Aldric, Friendly", 1, true), "the tooltip shows the best character's standing", tip)
      P.expect(tip and not tip:find("not recorded yet", 1, true), "and no longer says it is not recorded", tip)
      P.eq(cell(P, rep, list, "source"), "Vendor, Honored", "the Source still names the standing the recipe needs")
      P.unhover()
    end
    P.expect(RS.Rep(db, RS.Static(REP)).best.standing == 5, "the best standing is Friendly")
  end,
}

-- A recipe that needs a standing no longer counts a character as able to learn it when their recorded standing is lower
-- (Can learn now leaves them out; All recipes names who has the skill and the standing they have); faction and standing
-- names follow the game's language; the Source column adds no standing to a recipe whose seller has not been seen (AGB-445).
local REP, UNSEEN = 19215, 276946
-- 19215 Tailoring 255, sold for Honored with Timbermaw Hold (14048 x8, 7076 x3, 12803 x3, 14227 x2 -> 19047); 276946
-- Tailoring 60, Honored with Nightclaw Druids, new in Forever. The shipped data has a seller seen for it since the EG Link
-- and Polestar sources (AGB-625, AGB-640), so the journey takes that seller out to stand for a recipe no vendor has been seen selling yet.
local PRICE = { [14048] = 100, [7076] = 500, [12803] = 200, [14227] = 100, [19047] = 90000 }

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
  name = "agb-445-rep-followup",
  title = "A character short of a recipe's standing is left out of Can learn now until the game reports the standing, in the game's language",
  covers = { "agb-445-rep-followup" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market
    local db = P.db()
    local me = A.Util.Char()
    local standing = 5

    P.game("only this character has Tailoring 268; the client speaks German and tells the standing it has", function()
      db.profSkill["Elowen-Normal"].Tailoring = nil
      A.LevelUp.RecordSkill(db, me, "Tailoring", 268, 300)
      db.reputation = {}
      A.RecipeSources.Data().sold[UNSEEN] = nil
      local fair, home = M.FairPrice, A.History.HomePrice
      M.FairPrice = function(id, ...) return PRICE[id] or fair(id, ...) end
      A.History.HomePrice = function(id, ...) return PRICE[id] or home(id, ...) end
      FACTION_STANDING_LABEL5, FACTION_STANDING_LABEL6 = "Freundlich", "Wohlwollend"
      GetFactionInfoByID = function(id)
        if id == 576 then return "Holzschlundfeste", "", standing end
        if id == 2758 then return "Nachtklauendruiden", "", standing end
      end
      A.Data.Changed()
    end)
    local function told(level)
      standing = level
      P.event("UPDATE_FACTION")
      P.wait(A.Recipes.REP_DELAY + 1)
    end

    P.step("Friendly with a faction whose recipe needs Honored: the character with the skill is short of it")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    told(5)
    P.eq(db.reputation[me] and db.reputation[me][576], 5, "Forever recorded Friendly")
    P.expect(not rowOf(P, list, function(d) return d.itemID == REP end), "Can learn now leaves the recipe out: the standing is too low")
    P.click(learn.allChip)
    P.choose(learn.profButton, "Tailoring")
    local row, d = rowOf(P, list, function(x) return x.itemID == REP end)
    if not P.expect(row, "All recipes lists it") then return end
    P.eq(d.status, "standing", "its status is short of the standing")
    P.eq(cell(P, row, list, "who"), "Aldric is Freundlich", "Who names the character with the skill and the standing they have, in the game's word")

    P.step("faction names and standings in the tooltip follow the game's language")
    local tip = P.hover(row)
    P.expect(tip and tip:find("Needs Wohlwollend with Holzschlundfeste", 1, true), "the tooltip speaks the client's language", tip)
    P.expect(tip and tip:find("Aldric has the skill, short of the standing.", 1, true), "and says who has the skill but not the standing", tip)
    P.expect(tip and tip:find("Your best: Aldric, Freundlich", 1, true), "with their standing", tip)
    P.unhover()
    P.eq(cell(P, row, list, "source"), "Vendor, Wohlwollend", "the Source names the standing in the game's word")

    P.step("a recipe whose seller has not been seen yet gets no standing in its Source")
    list:ScrollTo(function(x) return x.itemID == UNSEEN end)
    P.wait(0.2)
    local unseen, ud = rowOf(P, list, function(x) return x.itemID == UNSEEN end)
    if P.expect(unseen, "the recipe with no seller seen is listed") then
      P.eq(cell(P, unseen, list, "source"), "Not seen yet", "Source has no standing for a seller not seen")
      tip = P.hover(unseen)
      P.expect(tip and tip:find("Needs Wohlwollend with Nachtklauendruiden", 1, true), "its tooltip has the standing", tip)
      P.unhover()
      P.expect(ud.rep ~= nil, "the row knows the standing it needs")
    end

    P.step("the standing reaches Honored: the character can learn the recipe, and it is in Can learn now")
    told(6)
    P.eq(db.reputation[me][576], 6, "Forever recorded Honored")
    list:ScrollTo(function(x) return x.itemID == REP end)
    P.wait(0.2)
    row, d = rowOf(P, list, function(x) return x.itemID == REP end)
    if P.expect(row, "the recipe is still in All recipes") then
      P.eq(d.status, "can", "now the character can learn it")
      P.eq(cell(P, row, list, "who"), "Aldric", "Who names them")
    end
    P.click(learn.nowChip)
    list:ScrollTo(function(x) return x.itemID == REP end)
    P.wait(0.2)
    P.expect(rowOf(P, list, function(x) return x.itemID == REP end), "Can learn now lists it")
  end,
}

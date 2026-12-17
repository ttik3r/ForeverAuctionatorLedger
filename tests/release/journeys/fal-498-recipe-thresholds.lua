-- The game data's skill-up colours (FAL-498): Crafts > Can learn shows the skill a trainer recipe needs without a ~ where the
-- game data has it, and offers it under Can learn now; a known recipe whose colours the profession window gave only at some
-- skills is planned from the game data's thresholds, so the level up plan over it is not marked an estimate.
local REAL, EST = 2662, 12055 -- Blacksmithing trainer recipe with the skill in the game data (40); Tailoring one without
-- (8483 has its skill in the game data since the EG Link trainer data, FAL-625)
local FORGED, FAKE = 3496, 90002 -- known recipes seen at one skill only: 3496 is in the game data (yellow 180, grey 205), 90002 is not
local PRICE = { [3853] = 5000, [3859] = 100, [3466] = 100, [3486] = 100, [1705] = 100, [4234] = 100, [4401] = 5000, [4359] = 100, [4382] = 100 }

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
  name = "fal-498-recipe-thresholds",
  title = "A player sees a trainer recipe's real skill without ~ and a level up plan over a partly seen recipe that is no estimate",
  covers = { "fal-498-recipe-thresholds" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local M = A.Market
    local db = P.db()
    local me = A.Util.Char()

    P.game("prices; Aldric has Blacksmithing 175 and Engineering 175, each with one recipe seen yellow at 180 only", function()
      M.FairPrice = function(id) return PRICE[id] or 100 end
      A.History.HomePrice = function(id) return PRICE[id] or 100 end
      for id, rec in pairs(db.recipes) do if rec.p == "Blacksmithing" or rec.p == "Engineering" then db.recipes[id] = nil end end
      db.recipes[FORGED] = { n = "Copper Sentinel", o = 3853, q = 1, p = "Blacksmithing", kb = { [me] = true },
        r = { { 3859, 8 }, { 3466, 2 }, { 3486, 2 }, { 1705, 3 }, { 4234, 3 } }, d = { yellow = { 180, 180 } } }
      db.recipes[FAKE] = { n = "Mechanical Squirrel", o = 4401, q = 1, p = "Engineering", kb = { [me] = true },
        r = { { 4359, 1 }, { 4382, 1 } }, d = { yellow = { 180, 180 } } }
      A.LevelUp.RecordSkill(db, me, "Blacksmithing", 175, 225)
      A.LevelUp.RecordSkill(db, me, "Engineering", 175, 225)
      A.Data.Changed()
    end)

    P.step("Can learn: a trainer recipe whose skill is in the game data has no ~ and waits under Can learn now; one without has")
    P.open("crafts")
    local page = P.view().pages.goldmaking
    P.click(page.learnButton)
    local learn = page.learn
    local list = learn.list
    P.choose(learn.profButton, "Blacksmithing")
    list:ScrollTo(function(d) return d.spell == REAL end) -- the recipe-source data lists more Blacksmithing recipes now (FAL-625, FAL-640)
    P.wait(0.2)
    local real, rd = rowOf(P, list, function(d) return d.spell == REAL end)
    if not P.expect(real, "Can learn now lists the Blacksmithing trainer recipe") then return end
    P.eq(rd.skillEst, false, "its skill is no estimate")
    P.eq(cell(P, real, list, "skill"), "40", "the skill shows without a ~")
    P.eq(cell(P, real, list, "source"), "Trainer", "the Source says Trainer")
    local tip = P.hover(real)
    P.expect(tip and tip:find("Blacksmithing 40.", 1, true) and not tip:find("estimate", 1, true), "the tooltip has the skill and no estimate note", tip)
    P.unhover()
    P.click(learn.allChip)
    P.choose(learn.profButton, "Tailoring")
    list:ScrollTo(function(d) return d.spell == EST end)
    P.wait(0.2)
    local est, ed = rowOf(P, list, function(d) return d.spell == EST end)
    if P.expect(est, "All recipes lists a trainer recipe whose skill is not in the data") then
      P.eq(ed.skillEst, true, "its skill is an estimate")
      P.eq(cell(P, est, list, "skill"), "~" .. ed.skill, "shown with a ~")
    end
    P.click(learn.nowChip)
    P.choose(learn.profButton, "Tailoring")
    P.eq(rowOf(P, list, function(d) return d.spell == EST end), nil, "the estimate stays out of Can learn now")

    P.step("a recipe seen yellow at one skill only is planned from the game data's thresholds: no estimate")
    local chat = P.PG.chat
    local seen = 0
    local function plan(prof) -- the plan is for the profession seen last: each call sees its own one later than the one before
      seen = seen + 10
      db.profSkill[me][prof].t = time() + seen
      local from = #chat
      P.slash("/fal levelup 190")
      return P.Ids.plain(table.concat(chat, "\n", from + 1))
    end
    local exact = plan("Blacksmithing")
    P.expect(exact:find("Blacksmithing 175 to 190", 1, true), "the plan reaches the target", exact)
    P.expect(exact:find("Copper Sentinel", 1, true), "it crafts the recipe", exact)
    P.expect(not exact:find("estimate", 1, true), "and nothing in it is an estimate", exact)
    P.step("the same colours seen for a recipe the game data does not have are still an estimate")
    local guess = plan("Engineering")
    P.expect(guess:find("Engineering 175 to 190", 1, true) and guess:find("Mechanical Squirrel", 1, true), "the plan crafts the recipe", guess)
    P.expect(guess:find("estimate", 1, true), "and is marked an estimate", guess)
  end,
}

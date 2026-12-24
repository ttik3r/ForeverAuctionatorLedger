-- The skill-up chance on the level up route (AGB-661). Aldric's Tailoring is at 50/150 and knows one recipe that is yellow
-- from 40 and grey at 100, so each craft's chance falls from 83% at 50 to 2% at 99: the step's row and tooltip give that
-- range. With SkillUp Forever's Working Overtime estimate on (chanceMultiplier 1.2, mocked by its public API) the same
-- yellow step starts at 100% and takes fewer crafts.
local LINEN = 2589
local BOLT = 90661 -- a cached recipe with its own thresholds (no game data)

local function visible(f) return f and f:IsVisible() end

return {
  name = "agb-661-skillup-chance",
  title = "A player reads each level up step's skill-up chance, and SkillUp's Working Overtime estimate raises it",
  covers = { "agb-661-skillup-chance" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp

    P.game("AH prices; Aldric's Tailoring is at 50/150 and knows Smoke Bolt, yellow from 40 and grey at 100; no SkillUp", function()
      A.Market.FairPrice = function(id) return id == LINEN and 5 or 20 end
      A.History.HomePrice = function(id) return id == LINEN and 5 or 20 end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans = {}
      A.UI.Settings().levelUpWaysOff, A.UI.Settings().levelUpMine = nil, nil
      db.recipes[BOLT] = { n = "Smoke Bolt", o = 2996, q = 1, r = { { LINEN, 2 } }, p = "Tailoring", kb = { [me] = true },
        th = { yellow = 40, grey = 100 } }
      LU.RecordSkill(db, me, "Tailoring", 50, 150)
      LU.MarkScanned(db, me, "Tailoring")
      SkillUpForever = nil
      A.SkillUp.Reset()
      A.Data.Changed()
    end)

    P.step("Level up: Aldric's Tailoring to 100 on his recipe; the step gives its chance from 83% to 2%")
    P.open("levelup")
    local lp = P.view().pages.levelup
    local row
    for _, r in ipairs(lp.railRows.items) do
      if visible(r) and r.sel and r.sel.char == me and r.sel.key == "Tailoring" then row = r end
    end
    if not P.expect(row, "the rail lists Aldric's Tailoring") then return end
    P.click(row)
    P.choose(lp.waysButton, "Only recipes I know")
    P.type(lp.targetBox.edit, "100", { enter = true })
    local rung = lp.rungs.items[1]
    if not P.expect(visible(rung), "the route has a step") then return end
    local sub = P.Ids.plain(rung.sub:GetText() or "")
    P.expect(sub:find("yellow at 50, 83% to 2% chance", 1, true), "the step's row gives its chance range", sub)
    local before = tonumber(sub:match("(%d+) crafts"))
    local tip = P.hover(rung)
    P.expect(tip and tip:find("Skill-up chance", 1, true) and tip:find("83% to 2%", 1, true), "the step's tooltip gives it", tip)
    P.unhover()
    P.look("Level up step chance")

    P.step("SkillUp Forever loads with its Working Overtime estimate on (x1.2): the yellow step starts at 100% and needs fewer crafts")
    P.game("SkillUp Forever answers Smoke Bolt's thresholds with chanceMultiplier 1.2", function()
      SkillUpForever = { API = {
        version = 1,
        RecipeSkill = function(spell)
          if spell ~= BOLT then return nil, "none" end
          return { yellow = 40, grey = 100, chanceBonus = 20, chanceMultiplier = 1.2 }
        end,
        Subscribe = function() return function() end end,
      } }
      A.SkillUp.Reset()
      A.Data.Changed()
    end)
    P.settle()
    sub = P.Ids.plain(lp.rungs.items[1].sub:GetText() or "")
    P.expect(sub:find("yellow at 50, 100% to 2% chance", 1, true), "the row gives the raised chance", sub)
    local after = tonumber(sub:match("(%d+) crafts"))
    P.expect(before and after and after < before, "the step takes fewer crafts with the estimate",
      tostring(before) .. " -> " .. tostring(after))
    P.look("Level up step chance with Working Overtime")

    P.game("SkillUp Forever unloads", function()
      SkillUpForever = nil
      A.SkillUp.Reset()
      A.Data.Changed()
    end)
  end,
}

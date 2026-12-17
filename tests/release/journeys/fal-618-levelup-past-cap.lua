-- Plans past the trainer cap (FAL-618). Aldric's Tailoring is at its Apprentice cap, 70/75. A target of 160 plans on past
-- the cap: the route trains Journeyman at 75 and Expert at 150, says so on the step rows and in the notes, and the skill
-- bar pins both caps with their rank, Aldric's own cap in red. Every cap button from his skill shows, and /fal levelup
-- prints the same trainings.
local LINEN, BOLT = 2589, 2996
-- Brown Linen Vest, a real Tailoring spell: the game data gives its colours (grey from 70) and its trainer.
local VEST = 2385

local function visible(f) return f and f:IsVisible() end

return {
  name = "fal-618-levelup-past-cap",
  title = "A player at the trainer cap plans past it: the route and the skill bar say where to train each rank",
  covers = { "fal-618-levelup-past-cap" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp
    local chat = P.PG.chat

    P.game("AH prices; Aldric's Tailoring is at 70/75 and knows Brown Linen Vest; recipes from the trainer may be learned", function()
      A.Market.FairPrice = function(id) return id == LINEN and 5 or 20 end
      A.History.HomePrice = function(id) return id == LINEN and 5 or 20 end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans = {}
      A.UI.Settings().levelUpWaysOff, A.UI.Settings().levelUpMine = nil, nil
      db.recipes[VEST] = { n = "Brown Linen Vest", o = 2568, q = 1, r = { { BOLT, 1 }, { LINEN, 1 } }, p = "Tailoring", kb = { [me] = true } }
      LU.RecordSkill(db, me, "Tailoring", 70, 75)
      LU.MarkScanned(db, me, "Tailoring")
      A.Data.Changed()
    end)
    P.expect(A.Modules.On("recipes"), "Recipe sources is on")

    P.step("Level up: Aldric's Tailoring to 160 plans past his cap of 75")
    P.open("levelup")
    local lp = P.view().pages.levelup
    local row
    for _, r in ipairs(lp.railRows.items) do
      if visible(r) and r.sel and r.sel.char == me and r.sel.key == "Tailoring" then row = r end
    end
    if not P.expect(row, "the rail lists Aldric's Tailoring") then return end
    P.click(row)
    local caps = {}
    for _, b in ipairs(lp.capButtons) do if visible(b) then caps[#caps + 1] = P.Ids.plain(b:GetText() or "") end end
    P.eq(table.concat(caps, ","), "75,150,225,300", "every cap button from his skill shows, past his cap")
    P.type(lp.targetBox.edit, "160", { enter = true })
    local sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("Tailoring 70 to 160", 1, true), "the plan goes on to 160", sum)

    P.step("the route trains Journeyman at 75 and Expert at 150: the step rows, the notes and the skill bar say so")
    P.see("train Journeyman at 75", "the step that starts at 75 says to train Journeyman first")
    P.see("train Expert at 150", "the step that starts at 150 says to train Expert first")
    P.see("Train at 75, 150 on the way", "the notes list the trainings")
    local pins = {}
    for _, p in ipairs(lp.trainPins.items) do if visible(p) then pins[#pins + 1] = p.skill end end
    P.eq(table.concat(pins, ","), "75,150", "the skill bar pins both caps")
    P.see("75 = your cap", "his own cap is marked under the bar")
    P.see("Journeyman", "the rank over the pin at 75")
    P.see("Expert", "the rank over the pin at 150")
    local tip = P.hover(lp.trainPins.items[1])
    P.expect(tip and tip:find("train Journeyman at 75", 1, true), "the pin's tooltip says what to train", tip)
    P.unhover()
    P.look("Level up past the cap")

    P.step("/fal levelup plans the same, with a line for each training")
    local from = #chat
    P.slash("/fal levelup Tailoring 160")
    local out = P.Ids.plain(table.concat(chat, "\n", from + 1))
    P.expect(out:find("70 to 160", 1, true) or out:find("70-", 1, true), "the chat plan goes on to 160", out)
    P.expect(out:find("; train at 75, 150 on the way", 1, true), "the chat summary lists the trainings", out)
    P.expect(out:find("train Journeyman at 75", 1, true) and out:find("train Expert at 150", 1, true),
      "the chat route has a line for each training", out)
  end,
}

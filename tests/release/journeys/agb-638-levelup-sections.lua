-- The Level up page in sections (AGB-638). Aldric's Tailoring is at 50/150 and knows only a Mooncloth recipe, so his route
-- to 70 learns the trainer's cheaper ones. The route column shows the route line, the steps and To learn as three
-- sections, To learn about a third under the route line and scrolling on its own; with nothing to learn the steps take its
-- room. Zero to Hero sits in a Not learned section of its own under the professions: a pick there plans from skill 1 and
-- shows its row in that section.
local LINEN, MOONCLOTH = 2589, 14342
-- Brown Linen Vest, a real Tailoring spell: the game data gives its colours and its trainer.
local VEST = 2385

local function visible(f) return f and f:IsVisible() end

return {
  name = "agb-638-levelup-sections",
  title = "A player reads the level up route in sections: the route line, the steps and the recipes to learn, and Not learned under the rail",
  covers = { "agb-638-levelup-sections" },
  features = { "Goblinomics tools" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local me = A.Util.Char()
    local LU = A.LevelUp

    P.game("AH prices (Mooncloth dear); Aldric's Tailoring is at 50/150 and knows only Brown Linen Vest, made with Mooncloth", function()
      A.Market.FairPrice = function(id) return id == MOONCLOTH and 50000 or id == LINEN and 5 or 20 end
      A.History.HomePrice = function(id) return id == MOONCLOTH and 50000 or id == LINEN and 5 or 20 end
      for id, rec in pairs(db.recipes) do if rec.p == "Tailoring" then db.recipes[id] = nil end end
      db.levelUpPlans = {}
      A.UI.Settings().levelUpWaysOff, A.UI.Settings().levelUpMine = nil, nil
      db.recipes[VEST] = { n = "Brown Linen Vest", o = 2568, q = 1, r = { { MOONCLOTH, 1 } }, p = "Tailoring", kb = { [me] = true } }
      LU.RecordSkill(db, me, "Tailoring", 50, 150)
      LU.MarkScanned(db, me, "Tailoring")
      A.Data.Changed()
    end)

    P.step("Level up: Aldric's Tailoring to 70 learns the trainer's recipes; the route column is three sections")
    P.open("levelup")
    local lp = P.view().pages.levelup
    local row
    for _, r in ipairs(lp.railRows.items) do
      if visible(r) and r.sel and r.sel.char == me and r.sel.key == "Tailoring" then row = r end
    end
    if not P.expect(row, "the rail lists Aldric's Tailoring") then return end
    P.click(row)
    P.type(lp.targetBox.edit, "70", { enter = true })
    local line, steps, learn = lp.routeSections[1], lp.routeSections[2], lp.routeSections[3]
    local lrow = lp.learnRows.items[1]
    if not P.expect(visible(lrow), "To learn lists the recipes the route learns") then return end
    P.see("TO LEARN, ", "To learn has its heading")
    P.see("STEPS", "the steps have theirs")
    P.expect(visible(lp.skillBar) and lp.skillBar:GetTop() <= line:GetTop() and lp.skillBar:GetBottom() >= line:GetBottom(),
      "the skill bar sits in the route line's section")
    P.expect(line:GetBottom() > steps:GetTop() and steps:GetBottom() > learn:GetTop(), "the route line, the steps and To learn stack in that order")
    local share = learn:GetHeight() / (steps:GetHeight() + learn:GetHeight())
    P.expect(share > 0.25 and share < 0.4, "To learn takes about a third under the route line", ("%.2f"):format(share))
    P.expect(lrow:GetParent() ~= lp.rungs.items[1]:GetParent(), "To learn scrolls on its own, apart from the steps")
    P.look("Level up in sections")

    P.step("Only recipes I know: nothing to learn, the steps take To learn's room")
    P.choose(lp.waysButton, "Only recipes I know")
    P.expect(not visible(learn), "the To learn section goes")
    P.expect(math.abs(steps:GetBottom() - lp.detailColumn:GetBottom()) < 1, "the steps reach down to the materials column's foot")
    P.choose(lp.waysButton, "Trainer recipes")
    P.expect(visible(learn), "the trainer's recipes bring To learn back")

    P.step("Zero to Hero sits in a Not learned section under the professions: First Aid plans from skill 1")
    local rail, nl = lp.railColumn, lp.notLearnedColumn
    P.expect(visible(nl) and nl:GetTop() < rail:GetBottom() and math.abs(nl:GetLeft() - rail:GetLeft()) < 1,
      "Not learned is its own section under the professions")
    P.choose(lp.notLearnedDrop.frame, "First Aid")
    local sum = P.Ids.plain(lp.summaryFS:GetText() or "")
    P.expect(sum:find("First Aid 1 to", 1, true), "the plan starts at skill 1", sum)
    local nlRow = lp.notLearnedRow
    P.expect(visible(nlRow) and nlRow.fill:IsShown() and nlRow:GetTop() <= nl:GetTop() and nlRow:GetBottom() >= nl:GetBottom(),
      "the picked profession's row shows in the Not learned section")
    P.look("Level up, Not learned picked")
  end,
}

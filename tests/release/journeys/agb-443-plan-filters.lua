-- Plan filters (AGB-443): a chip per tool with its action count, a confidence menu, a count of what they hide, Reset
-- filters, and the choice saved across a /reload. The default world's Plan holds three Disenchant actions (medium
-- confidence) and two Crafts (low).

local function planView(P) return P.view().pages.goldmaking.planView end

local function plain(P, s) return P.Ids.plain(s or "") end

-- The kinds of the actions the Plan lists (funded rows and the ones past the budget), as "kind=count".
local function listed(pv)
  local by = {}
  for _, a in ipairs(pv.result.actions) do by[a.kind] = (by[a.kind] or 0) + 1 end
  return by
end

-- What the player reads on a chip, "Disenchant 3".
local function chip(P, pv, k) return plain(P, pv.chips[k]:GetText()) end

return {
  name = "agb-443-plan-filters",
  title = "A Goblinomics player hides a tool and low-confidence actions on the Plan, reads what the filters hide, resets them, and finds the choice saved after a reload",
  covers = { "agb-443-plan-filters" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  phases = {
    function(P)
      local A = P.A
      local st = A.DB.Get().settings

      P.step("open the Plan: a chip per tool counts its actions, nothing is hidden")
      P.open("plan")
      P.wait(3) -- Disenchant and Vendor walk Auctionator's prices over a few frames
      local pv = planView(P)
      local by = listed(pv)
      if not P.expect((by.de or 0) == 3 and (by.craft or 0) == 2 and #pv.result.actions == 5, "the Plan holds 3 Disenchant actions and 2 Crafts") then return end
      P.eq(chip(P, pv, "de"), "Disenchant 3", "the Disenchant chip counts its three actions")
      P.eq(chip(P, pv, "craft"), "Craft 2", "the Craft chip counts its actions")
      P.eq(chip(P, pv, "buy"), "Buy 0", "a tool with nothing to do counts 0")
      P.eq(plain(P, pv.riskMenu.frame:GetText()), "Any confidence", "the confidence menu starts on Any confidence")
      P.eq(pv.result.hidden, 0, "nothing is hidden at first")
      P.expect(not pv.reset:IsShown(), "Reset filters is not offered while nothing is filtered")
      P.notSee("hidden by filters", "the summary says nothing of filters at first")
      local net = {}
      for _, a in ipairs(pv.result.actions) do net[a.itemID] = a.net end
      P.look("plan filters, none on")

      P.step("a confidence floor: Medium+ takes the low-confidence Crafts out")
      P.choose(pv.riskMenu.frame, "Medium+ confidence")
      P.eq(st.planRisk, "medium", "the pick is saved")
      P.eq(plain(P, pv.riskMenu.frame:GetText()), "Medium+ confidence", "the menu names the floor")
      by = listed(pv)
      P.expect((by.craft or 0) == 0 and (by.de or 0) == 3, "the Crafts (low) leave, the three medium Disenchants stay")
      P.eq(pv.result.hidden, 2, "the Plan counts two hidden actions")
      P.expect(plain(P, pv.note:GetText()):find("2 hidden by filters", 1, true), "the summary bar says 2 hidden by filters", pv.note:GetText())
      P.expect(pv.reset:IsShown(), "Reset filters is offered")
      P.eq(chip(P, pv, "craft"), "Craft 0", "the Craft chip counts only what clears the floor")
      for _, a in ipairs(pv.result.actions) do
        P.eq(a.net, net[a.itemID], "nothing is priced again: " .. tostring(a.itemName) .. " keeps its expected profit")
      end

      P.step("High confidence: nothing in the Plan reaches it, and the Plan says why it is empty")
      P.choose(pv.riskMenu.frame, "High confidence")
      P.eq(st.planRisk, "high", "High is saved")
      P.eq(#pv.result.actions, 0, "no action is high")
      P.eq(#pv.rows, 0, "the table is empty")
      P.see("Every action is hidden by the filters (" .. pv.result.hidden .. "). Reset the filters to see the plan.")
      P.look("plan filters, everything hidden")

      P.step("Reset filters brings every action back")
      P.click(pv.reset)
      P.eq(st.planRisk, nil, "Reset clears the confidence floor")
      P.eq(st.planKindsOff, nil, "and the tools turned off")
      P.eq(#pv.result.actions, 5, "the five actions are back")
      P.expect(not pv.reset:IsShown(), "Reset filters goes away")
      P.eq(plain(P, pv.riskMenu.frame:GetText()), "Any confidence", "the menu is back on Any confidence")

      P.step("a tool chip turns its tool off: its rows go, the chip keeps counting what it would show")
      P.click(pv.chips.de)
      P.expect(st.planKindsOff and st.planKindsOff.de == true, "the chip saves Disenchant as off")
      by = listed(pv)
      P.expect((by.de or 0) == 0 and (by.craft or 0) == 2, "the three Disenchant actions leave, the Crafts stay")
      P.eq(chip(P, pv, "de"), "Disenchant 3", "the chip still counts its 3 actions")
      P.expect(not pv.chips.de.selected, "the chip no longer shows as on")
      P.eq(pv.result.hidden, 3, "three actions are hidden")
      P.expect(plain(P, pv.note:GetText()):find("3 hidden by filters", 1, true), "the summary bar says 3 hidden by filters", pv.note:GetText())
      P.expect(pv.reset:IsShown(), "Reset filters is offered")
      P.expect(#pv.result.steps == 2 and pv.result.steps[1].kind == "craft" and pv.result.steps[2].kind == "craft",
        "the gold goes to what is left: the Crafts are steps 1 and 2")
      P.look("plan filters, Disenchant off")

      P.step("Ctrl-click a chip keeps only that tool, Shift-click shows every tool again")
      P.ctrlClick(pv.chips.craft)
      by = listed(pv)
      P.expect((by.craft or 0) == 2 and (by.de or 0) == 0 and #pv.result.actions == 2, "only Craft is on")
      P.shiftClick(pv.chips.craft)
      P.eq(st.planKindsOff, nil, "Shift-click turns every tool on")
      P.eq(#pv.result.actions, 5, "all five actions are back")

      P.step("the time stays when the filters are reset")
      P.click("Week (7d)")
      P.eq(st.planHorizon, "week", "Week is saved")
      P.click(pv.chips.de)
      P.choose(pv.riskMenu.frame, "Medium+ confidence")
      P.click(pv.reset)
      P.eq(st.planHorizon, "week", "Reset filters leaves the Week horizon alone")
      P.eq(st.planKindsOff, nil, "tools on again")
      P.eq(st.planRisk, nil, "any confidence again")

      P.step("leave the filters on for the reload: Disenchant off, Medium+ confidence")
      P.click(pv.chips.de)
      P.choose(pv.riskMenu.frame, "Medium+ confidence")
      P.eq(#pv.result.actions, 0, "with Disenchant off and Medium+ nothing is left")
    end,
    function(P)
      local A = P.A
      local st = A.DB.Get().settings
      P.step("after a reload the Plan keeps the filters")
      P.eq(st.planRisk, "medium", "the confidence floor is still saved")
      P.expect(st.planKindsOff and st.planKindsOff.de == true, "Disenchant is still off")
      P.open("plan")
      P.wait(3)
      local pv = planView(P)
      P.eq(plain(P, pv.riskMenu.frame:GetText()), "Medium+ confidence", "the menu shows Medium+ confidence")
      P.expect(not pv.chips.de.selected, "the Disenchant chip is off")
      P.eq(chip(P, pv, "de"), "Disenchant 3", "and still counts its actions")
      P.eq(#pv.result.actions, 0, "the Plan is as the player left it")
      P.expect(pv.reset:IsShown(), "Reset filters is offered")
      P.see("Every action is hidden by the filters (" .. pv.result.hidden .. ")")
      P.look("plan filters after a reload")
      P.click(pv.reset)
      P.eq(#pv.result.actions, 5, "Reset filters brings the Plan back")
    end,
  },
}

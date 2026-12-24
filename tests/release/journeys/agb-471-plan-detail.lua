-- Plan detail panel at the smallest window and the largest text (AGB-471): the text of a selected action scrolls in its
-- own area above the Open in button, which stays at the bottom and never sits under the text.

local function planView(P) return P.view().pages.goldmaking.planView end

local function rowFor(P, pv, a)
  for _, c in ipairs(P.all({ kind = "Button", within = pv.list.frame })) do
    local d = c.f.data
    if d == a or (d and d.action == a) then return c.f end
  end
end

return {
  name = "agb-471-plan-detail",
  title = "At the smallest window and the largest text a selected Plan action's detail scrolls above the Open in button, which stays whole at the bottom",
  covers = { "agb-471-plan-detail" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    P.step("the smallest window, the largest text, the Plan")
    P.size(840, 498)
    P.textSize("largest")
    P.open("plan")
    P.wait(3)
    local pv = planView(P)
    local craft
    for _, a in ipairs(pv.result.actions) do if a.kind == "craft" then craft = a end end
    if not P.expect(craft, "the Plan has a Craft, the action with the most lines") then return end

    P.step("select the Craft: the text has its own scroll area above the button")
    P.click(rowFor(P, pv, craft))
    local scroll, body, go, det = pv.detailScroll, pv.body, pv.go, pv.detail
    P.expect(scroll:IsVisible() and go:IsVisible(), "the scroll area and the button show")
    P.expect(scroll:GetBottom() >= go:GetTop() - 0.5, string.format("the text area ends above the button: area bottom %.0f, button top %.0f", scroll:GetBottom(), go:GetTop()))
    P.expect(go:GetBottom() >= det:GetBottom() - 0.5 and go:GetBottom() <= det:GetBottom() + 14, "the button stays at the bottom of the panel")
    P.expect(go:GetLeft() >= det:GetLeft() - 0.5 and go:GetRight() <= det:GetRight() + 0.5, "the button is inside the panel")
    local viewH, bodyH = scroll:GetHeight(), body:GetHeight()
    P.expect(bodyH > viewH, string.format("the lines are taller (%.0f px) than the area (%.0f px): they scroll", bodyH, viewH))
    P.eq(scroll:GetVerticalScroll(), 0, "a new selection starts at the top")
    for _, reg in ipairs({ body:GetRegions() }) do
      if reg.GetText and reg:IsShown() and (reg:GetText() or "") ~= "" then
        P.expect(reg:GetLeft() >= det:GetLeft() - 0.5 and reg:GetRight() <= det:GetRight() + 0.5, "a line stays inside the panel: " .. P.Ids.plain(reg:GetText()):sub(1, 30))
      end
    end
    P.look("plan detail scrolled to the top")

    P.step("scroll the mouse wheel over the text: the last lines come into view above the button")
    local last
    for _, reg in ipairs({ body:GetRegions() }) do
      if reg.GetText and reg:IsShown() and P.Ids.plain(reg:GetText() or "") == "If everything sells" then last = reg end
    end
    if not P.expect(last, "the panel has the 'If everything sells' line") then return end
    P.expect(last:GetBottom() < scroll:GetBottom() - 0.5, "that last line starts below the visible area")
    for _ = 1, 40 do
      if scroll:GetVerticalScroll() >= scroll:GetVerticalScrollRange() - 0.5 then break end
      P.wheel(scroll, -1)
    end
    P.expect(scroll:GetVerticalScroll() > 0, "the wheel scrolled the text")
    P.expect(last:GetBottom() >= scroll:GetBottom() - 1 and last:GetTop() <= scroll:GetTop() + 1, "the last line is inside the area")
    P.expect(last:GetBottom() >= go:GetTop() - 0.5, "and above the button, not under it")
    P.look("plan detail scrolled to the end")

    P.step("the button still works with the text at its longest")
    local start = P.mark()
    P.click(go)
    P.eq(P.view().pages.goldmaking.mode, "crafts", "Open in Crafts opens Crafts")
    P.eq(P.calls(nil, start + 1), 0, "nothing is bought or posted")

    P.step("back on the Plan, another action shows from its top again")
    P.open("plan")
    P.wait(1)
    pv = planView(P)
    local de
    for _, a in ipairs(pv.result.actions) do if a.kind == "de" then de = a end end
    if not P.expect(de, "a Disenchant is in the Plan") then return end
    P.click(rowFor(P, pv, de))
    P.eq(pv.detailScroll:GetVerticalScroll(), 0, "the new selection starts at the top")
    P.expect(pv.detailScroll:GetBottom() >= pv.go:GetTop() - 0.5, "its text area ends above the button too")
    P.look("plan detail of a Disenchant")

    P.step("the normal text and window size")
    P.textSize("normal")
    P.size(960, 588)
    P.settle()
    P.expect(pv.detailScroll:GetBottom() >= pv.go:GetTop() - 0.5, "the text area is still above the button")
  end,
}

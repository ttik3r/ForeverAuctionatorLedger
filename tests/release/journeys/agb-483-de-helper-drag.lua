-- The Disenchant helper moves when the player drags it by a list row (the rows take the mouse for their item tooltip and
-- pass the drag on), keeps that position, and a row's tooltip follows the list when it changes under the mouse.
local function plain(P, s) return P.Ids.plain(s or "") end

local function tipText(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do out[#out + 1] = plain(P, ln.text) end
  return table.concat(out, " | ")
end

return {
  name = "agb-483-de-helper-drag",
  title = "An enchanter drags the Disenchant helper by one of its list rows, and the row's tooltip follows the list when it changes",
  covers = { "agb-483-de-helper-drag" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local UI = A.UI

    P.step("open the helper from Bags")
    P.open("bags")
    P.wait(1)
    P.click(P.view().pages.bags.columns.de)
    local helper = UI.DisenchantFrame()
    P.expect(helper and helper:IsVisible(), "the Bags button opens the helper")
    local rows = {}
    for _, r in ipairs(helper.rows) do if r:IsShown() and r.item then rows[#rows + 1] = r end end
    if not P.expect(#rows >= 3, "the helper lists at least three items", #rows) then return end

    P.step("drag the window by its second list row")
    local l0, b0 = helper:GetLeft(), helper:GetBottom()
    P.drag(rows[2], -90, 60)
    local l1, b1 = helper:GetLeft(), helper:GetBottom()
    local dx, dy = l1 - l0, b1 - b0
    -- the window is scaled, so its own units are not the screen's: the direction and the shape of the drag are
    P.expect(dx < -40 and dy > 30 and math.abs(dx / dy + 1.5) < 0.1, "the window followed the drag, left and up", dx .. "," .. dy)
    P.expect(not helper.dragging, "the drag has ended")
    local pos = P.db().settings.dePos
    P.expect(type(pos) == "table" and pos.point, "the new position is saved")

    P.step("close and open the helper: it is where the player left it")
    P.click(helper.CloseButton)
    P.expect(not helper:IsVisible(), "the X closes the helper")
    UI.OpenDisenchant()
    P.wait(1)
    P.expect(math.abs(helper:GetLeft() - l1) < 1.5 and math.abs(helper:GetBottom() - b1) < 1.5, "it opens at the saved place",
      helper:GetLeft() .. "," .. helper:GetBottom() .. " vs " .. l1 .. "," .. b1)
    P.look("Disenchant helper after the drag", { helper })

    P.step("a row's tooltip follows the list when it changes under the mouse")
    P.game("the saved position is the window's top left, so its rows stay put when the window shrinks", function()
      P.db().settings.dePos = { point = "TOPLEFT", relPoint = "BOTTOMLEFT", x = 300, y = 700 }
    end)
    P.click(helper.CloseButton)
    UI.OpenDisenchant()
    P.wait(1)
    rows = {}
    for _, r in ipairs(helper.rows) do if r:IsShown() and r.item then rows[#rows + 1] = r end end
    local second, third = rows[2], rows[3]
    local tip = P.hover(second)
    local nameOf = function(t) return A.UI.RecordItemName(t) or ("item:" .. tostring(t.itemID)) end
    local firstTip = tipText(P)
    P.expect(firstTip:find(nameOf(second.item), 1, true), "the tooltip names the second row's item", firstTip)
    local removed, next = second.item, third.item
    P.game("the second item is ignored: the list shifts up under the mouse", function()
      local db = P.db()
      db.ignoredItems = db.ignoredItems or {}
      db.ignoredItems[removed.itemID] = true
      A.Data.Changed()
      UI.RefreshDisenchant()
    end)
    P.wait(1)
    P.eq(second.item and second.item.itemID, next.itemID, "the row now holds the next item")
    local nowTip = tipText(P)
    P.expect(GameTooltip:IsShown() and GameTooltip:GetOwner() == second, "the tooltip still belongs to the row under the mouse")
    P.expect(nowTip:find(nameOf(next), 1, true) and not nowTip:find(nameOf(removed), 1, true),
      "the tooltip now names the item that moved up, not the one that left", nowTip)
    P.step("a row that empties takes its tooltip away")
    P.game("everything but one item is ignored", function()
      local db = P.db()
      for _, r in ipairs(A.DEHelper.Build(db, time()).list) do db.ignoredItems[r.itemID] = true end
      db.ignoredItems[next.itemID] = nil
      A.Data.Changed()
      UI.RefreshDisenchant()
    end)
    P.wait(1)
    P.expect(not second.item and not second:IsShown(), "the second row is gone")
    P.expect(not GameTooltip:IsShown(), "and its tooltip with it", tipText(P))
  end,
}

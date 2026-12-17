-- FAL-613: the addon's own tooltips (the (?) help tips, the hints of buttons, list rows and the chart points) sit on a
-- solid fill, so the list under them no longer shows through their text. A tooltip of the game or of another addon, which
-- takes GameTooltip with its own SetOwner, keeps the client's look: the fill is gone, and it is back for the next
-- addon tooltip.

-- The addon's fill under GameTooltip, or nil while nothing has put it there.
local function fill(P) return P.A.UI.Skin.tipBacking end

-- The drawn primitive of texture `tex`, if it is on screen.
local function drawn(P, tex)
  for _, p in ipairs(P.PG.drawList(true)) do
    if p.o == tex then return p end
  end
end

-- The addon's tooltip `what` is up: GameTooltip is shown with text, on a fill that is opaque, in the tooltip colour,
-- inside the tooltip and on screen.
local function expectSolid(P, what)
  local tip = P.tooltip()
  if not P.expect(GameTooltip:IsShown() and tip and tip ~= "", what .. ": the tooltip is up") then return end
  local back = fill(P)
  if not P.expect(back, what .. ": the addon put a fill under its tooltip") then return end
  P.expect(back:IsShown(), what .. ": the fill is shown")
  local c = back._color
  local want = TOOLTIP_DEFAULT_BACKGROUND_COLOR or { r = 0.09, g = 0.09, b = 0.19 } -- the client's tooltip colour; the add-on's own default where the mock has none
  P.expect(c and c[4] == 1, what .. ": the fill is opaque (alpha " .. tostring(c and c[4]) .. ")")
  P.expect(c and c[1] == want.r and c[2] == want.g and c[3] == want.b, what .. ": the fill is in the tooltip colour")
  local p = drawn(P, back)
  if P.expect(p, what .. ": the fill is drawn") then
    P.eq(p.a, 1, what .. ": the fill is drawn at full alpha")
    local l, b, w, h = GameTooltip:GetRect()
    local tl, tb, tw, th = back:GetRect()
    P.expect(l and tl and tl >= l - 0.5 and tb >= b - 0.5 and tl + tw <= l + w + 0.5 and tb + th <= b + h + 0.5,
      what .. ": the fill lies inside the tooltip")
    P.expect(tw > 0 and th > 0 and tw >= w - 12 and th >= h - 12, what .. ": the fill covers the tooltip's text")
  end
end

-- A tooltip that is not the addon's is up: the fill is hidden and not drawn.
local function expectOwnLook(P, what, text)
  P.expect(GameTooltip:IsShown() and P.tooltip() and P.tooltip():find(text, 1, true), what .. ": the tooltip is up", P.tooltip())
  local back = fill(P)
  if P.expect(back, what .. ": the addon's fill exists from before") then
    P.expect(not back:IsShown(), what .. ": the addon's fill is hidden")
    P.expect(not drawn(P, back), what .. ": the addon's fill is not drawn")
  end
end

local function itemRow(P, list)
  local best
  for _, c in ipairs(P.all({ within = list.frame })) do
    local d = c.f.data
    if d and d.itemName and (not best or c.y > best.y) then best = c end
  end
  return best
end

return {
  name = "fal-613-tooltip-opaque",
  title = "A player hovers help tips, hints, list rows and chart points and reads them on a solid fill; a tooltip of the game keeps its own look",
  covers = { "fal-613-tooltip-opaque" },
  features = { "How it works", "Activity" },
  boot = { pro = false },
  run = function(P)
    local view = P.view()
    P.expect(not fill(P) or not fill(P):IsShown(), "before any addon tooltip there is no fill showing")

    P.step("a (?) help tip sits on a solid fill")
    P.open("helpers")
    local help = view.pages.helpers.helpButton
    if P.expect(help and help:IsVisible(), "the Services page has its (?)") then
      P.hover(help)
      expectSolid(P, "(?) help tip")
      P.unhover()
    end

    P.step("a button's hint tooltip sits on a solid fill")
    P.open("activity")
    local chip = view.pages.activity.kindChips.sold
    if P.expect(chip and chip:IsVisible(), "Activity has its kind chips") then
      local tip = P.hover(chip)
      P.expect(tip and tip:find("Shift-click", 1, true), "the chip's tooltip carries its hints", tip)
      expectSolid(P, "chip hint")
      P.unhover()
    end

    P.step("a list row's tooltip sits on a solid fill")
    local row = itemRow(P, view.pages.activity.feed)
    if P.expect(row, "the Activity feed shows an item row") then
      P.hover(row.f)
      expectSolid(P, "list row")
      P.unhover()
    end

    P.step("a chart point's tooltip sits on a solid fill")
    P.open("ledger")
    local page = view.pages.ledger
    local col
    for _, c in ipairs({ page.chart.frame:GetChildren() }) do
      for _, bucket in ipairs({ c:GetChildren() }) do
        if bucket:IsVisible() and bucket.i then col = bucket; break end
      end
      if col then break end
    end
    if P.expect(col, "the Ledger chart has a point to hover") then
      P.hover(col)
      expectSolid(P, "chart point")
      P.unhover()
    end

    P.step("a tooltip of the game or another addon keeps its own look")
    P.game("another addon shows its own tooltip", function()
      GameTooltip:SetOwner(UIParent, "ANCHOR_CURSOR")
      GameTooltip:SetText("Other Addon Tip")
      GameTooltip:AddLine("Not from the ledger")
      GameTooltip:Show()
    end)
    expectOwnLook(P, "another addon's tooltip", "Other Addon Tip")
    P.game("the game shows a bag item", function()
      GameTooltip:Hide()
      GameTooltip:SetOwner(UIParent, "ANCHOR_RIGHT")
      GameTooltip:SetBagItem(0, 1)
      GameTooltip:Show()
    end)
    expectOwnLook(P, "a bag item's tooltip", "Runecloth")
    P.game("the game tooltip closes", function() GameTooltip:Hide() end)

    P.step("the next addon tooltip has the fill again")
    P.open("activity")
    local chip2 = view.pages.activity.kindChips.sold
    if chip2 then
      P.hover(chip2)
      expectSolid(P, "the chip hint after a game tooltip")
      P.unhover()
    end
  end,
}

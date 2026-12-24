-- Each source of gold has its own colour on every skin (AGB-457, AGB-458): the Ledger's Where gold came from, the
-- recent events' type badges (in the skin's own outline or fill style), the KPI tile accent bar and the profit chart's
-- legend all use the skin's category colours, none of which is a gain/loss/accent colour; the Out column is muted.
local function dist(a, b) -- RGB distance on the 0-255 scale
  local dr, dg, db = (a[1] - b[1]) * 255, (a[2] - b[2]) * 255, (a[3] - b[3]) * 255
  return math.sqrt(dr * dr + dg * dg + db * db)
end
local function rgbIs(t, c) return t and c and math.abs(t[1] - c[1]) + math.abs(t[2] - c[2]) + math.abs(t[3] - c[3]) < 0.01 end

-- Category token of each source the journey records.
local TOKEN = { ah = "catAh", quest = "catQuest", loot = "catLoot", mail = "catMail", trade = "catTrade",
  vendor = "catVendor", repair = "catSpend", taxi = "catSpend", trainer = "catSpend", respec = "catSpend" }

local function badges(root, out)
  out = out or {}
  if root.bg and root.edge and root.text and root._kind and root:IsVisible() then out[#out + 1] = root end
  for _, c in ipairs({ root:GetChildren() }) do badges(c, out) end
  return out
end

-- The profit chart's bars and legend swatches: each shown bar wears the colour of its source, and (Simple) the legend's
-- AH and Everything else swatches are the AH and Other category colours.
local function chartColours(P, S, page, skin, simple)
  local C = S.C
  P.click(page.chartButtons.profit)
  local chart = page.chart
  P.expect(chart.frame:IsVisible(), skin .. ": the profit chart shows")
  local bars = 0
  for _, b in ipairs(chart.bars) do
    if b.tex:IsShown() then
      bars = bars + 1
      local want = b.key == "ah" and "catAh" or b.key == "rest" and "catOther" or TOKEN[b.key]
      if want then P.expect(rgbIs(b.tex._color, C[want]), skin .. ": the profit chart's " .. tostring(b.key) .. " bar is " .. want) end
    end
  end
  P.expect(bars >= 1, skin .. ": the profit chart draws bars", tostring(bars))
  if simple then
    local swatch = {}
    for _, canvas in ipairs({ chart.frame:GetChildren() }) do
      for _, r in ipairs({ canvas:GetRegions() }) do
        if r:IsShown() and r:GetObjectType() == "Texture" and r._color and r:GetWidth() == 9 and r:GetHeight() == 8 then
          if rgbIs(r._color, C.catAh) then swatch.ah = true end
          if rgbIs(r._color, C.catOther) then swatch.rest = true end
        end
      end
    end
    P.expect(swatch.ah, skin .. ": the profit chart's legend marks the AH in the AH colour")
    P.expect(swatch.rest, skin .. ": and Everything else in the Other colour")
  end
end

return {
  name = "agb-457-category-colours",
  title = "A player switches through every skin and each source of gold keeps its own colour on the Ledger rows, badges, tiles and chart",
  covers = { "agb-457-category-colours" },
  features = { "How it works", "Activity", "Setup, profiles and settings" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local view = P.view()
    local page = view.pages.ledger
    local char, house = "Colourtester-Normal", "Normal-Alliance"
    local sources = {
      { "quest", "Quest", 50000 }, { "loot", "Loot", 40000 }, { "mail", "Orla: thanks", 30000 },
      { "trade", "Pip", 20000 }, { "vendor", "Vendor", 10000 }, { "repair", "Repair", -5000 },
      { "taxi", "Taxi", -4000 }, { "trainer", "Trainer", -3000 }, { "respec", "Talent respec", -2000 },
    }
    P.step("gold from every kind of source")
    for _, s in ipairs(sources) do
      P.game("record " .. s[1], function()
        A.OtherGold.Add({ kind = s[1], source = s[2], amount = s[3], t = time() - 60, char = char, house = house })
      end)
    end
    P.wait(1)
    P.open("ledger")
    P.choose(view.filters, char)

    local cats = { "catAh", "catMail", "catTrade", "catQuest", "catVendor", "catLoot", "catSpend", "catOther" }
    for _, skin in ipairs(A.UI.Themes.order) do
      P.step(skin .. ": the category colours are apart from each other and from gain, loss and the accent")
      P.skin(skin)
      P.open("ledger")
      local S = A.UI.Skin
      local C = S.C
      for i, tok in ipairs(cats) do
        for _, sem in ipairs({ "green", "red", "gold", "accent", "blue", "orange", "grey" }) do
          if C[sem] then P.expect(dist(C[tok], C[sem]) >= 30, skin .. ": " .. tok .. " is distinct from " .. sem) end
        end
        for j = i + 1, #cats do P.expect(dist(C[tok], C[cats[j]]) >= 30, skin .. ": " .. tok .. " is distinct from " .. cats[j]) end
      end

      P.step(skin .. ": Where gold came from rows, tile bar and recent badges wear them")
      P.click(page.layoutButtons.simple)
      local seen, ah, outRow = 0, nil, nil
      for _, r in ipairs(page.sourceRows) do
        if r:IsVisible() and r.d and (r.d.out or 0) > 0 and not r.d.excluded then outRow = r end
        if r:IsVisible() and r.d and r.d.color then
          seen = seen + 1
          local want = TOKEN[r.d.key] or TOKEN[r.d.kind]
          if r.d.key == "ah" then ah = r end
          if want then
            P.expect(r.d.color == want and rgbIs(r.catEdge._color, C[want]),
              skin .. ": the " .. tostring(r.d.key) .. " row edge is its category colour " .. want, tostring(r.d.color))
          end
        end
      end
      P.expect(seen >= 3, skin .. ": Where gold came from lists coloured sources", tostring(seen))
      P.expect(ah and rgbIs(ah.catEdge._color, C.catAh), skin .. ": the Auction house row is the AH colour")
      P.expect(outRow and outRow.out:GetText():find("|c" .. S.Hex(C.muted), 1, true),
        skin .. ": the Out column is muted, so Net carries the colour")
      local tile
      for _, t in ipairs(page.tiles) do if t._accent == "catAh" then tile = t end end
      local inset = S.theme.panel and S.theme.panel.w or 1
      P.expect(tile and tile.accent:IsShown() and rgbIs(tile.accent._color, C.catAh),
        skin .. ": the On the AH tile shows its bar in the AH colour")
      P.expect(tile and select(4, tile.accent:GetPoint(1)) == inset, skin .. ": the bar sits inside the panel's border")
      local shownBars = 0
      for _, t in ipairs(page.tiles) do if t:IsVisible() and t.accent:IsShown() then shownBars = shownBars + 1 end end
      P.expect(shownBars == #page.tiles, skin .. ": every KPI tile draws its accent bar", tostring(shownBars))

      local found
      for _, b in ipairs(badges(page.recentRows[1]:GetParent())) do
        if TOKEN[b._kind] then
          found = true
          local kc = S.CatColor(b._kind)
          P.expect(rgbIs(kc, C[TOKEN[b._kind]]), skin .. ": the " .. b._kind .. " badge colour is " .. TOKEN[b._kind])
          local bg, edge = b.bg._color, b.edge.c1
          if S.theme.badge == "outline" then
            P.expect(rgbIs(bg, C.badgeBg) and rgbIs(edge, kc) and (edge[4] or 1) == 1,
              skin .. ": the " .. b._kind .. " badge is outlined in its colour")
          else
            P.expect(rgbIs(bg, kc) and math.abs((bg[4] or 1) - 0.2) < 0.01 and edge and (edge[4] or 1) == 0,
              skin .. ": the " .. b._kind .. " badge is a 20% tint, no border")
          end
          local r, g, bl = b.text:GetTextColor()
          P.expect(rgbIs({ r, g, bl }, kc), skin .. ": the " .. b._kind .. " badge label is its colour")
        end
      end
      P.expect(found, skin .. ": the recent events show a source badge")
      chartColours(P, S, page, skin, true)

      P.step(skin .. ": the Detailed list bars and the Activity badges wear them too")
      P.click(page.layoutButtons.detailed)
      local dots = 0 -- rows with a bar
      for _, r in ipairs(page.flow.rows) do
        if r:IsVisible() and r.d and r.catEdge:IsShown() then
          local want = TOKEN[r.d.kind or r.d.key]
          if want then
            dots = dots + 1
            P.expect(rgbIs(r.catEdge._color, C[want]) and rgbIs(r.catBar._color, C[want]),
              skin .. ": the " .. tostring(r.d.kind or r.d.key) .. " bar is " .. want)
          end
        end
      end
      P.expect(dots >= 3, skin .. ": the Detailed list has coloured bars", tostring(dots))
      chartColours(P, S, page, skin, false)
      P.click(page.layoutButtons.simple)
      P.open("activity")
      P.click(P.view().pages.activity.viewButtons.other)
      local act = 0
      for _, b in ipairs(badges(P.view().pages.activity.frame or P.view().window or UIParent)) do
        if TOKEN[b._kind] then
          act = act + 1
          P.expect(rgbIs({ b.text:GetTextColor() }, S.CatColor(b._kind)),
            skin .. ": the Activity " .. b._kind .. " badge keeps the colour from the Ledger")
        end
      end
      P.expect(act >= 3, skin .. ": Activity lists source badges", tostring(act))
      P.look(skin .. " Activity source badges")
    end
    P.skin("stone")
  end,
}

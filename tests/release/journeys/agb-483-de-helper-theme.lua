-- The Disenchant helper is as narrow as its content (not about 440 px), and its Disenchant next button keeps the skin's look
-- (dimmed, not the stock flat grey disabled one) when there is nothing to disenchant, on every skin.
local function rgb(tex)
  local r, g, b = tex:GetVertexColor()
  return { r, g, b }
end

local function same(a, b) return math.abs(a[1] - b[1]) + math.abs(a[2] - b[2]) + math.abs(a[3] - b[3]) < 0.005 end

return {
  name = "agb-483-de-helper-theme",
  title = "An enchanter opens the Disenchant helper on every skin: a narrow window, and the button keeps the skin's look with nothing to disenchant",
  covers = { "agb-483-de-helper-theme" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local UI, S = A.UI, A.UI.Skin
    local db = P.db()

    P.step("open the helper from Bags")
    P.open("bags")
    P.wait(1)
    P.click(P.view().pages.bags.columns.de)
    local helper, btn = UI.DisenchantFrame(), UI.DisenchantButton()
    P.expect(helper and helper:IsVisible(), "the Bags button opens the helper")

    for _, skin in ipairs(A.UI.Themes.order) do
      P.step(skin .. ": the window is narrow, the button wears the skin")
      P.skin(skin)
      P.game("every item is back on the list", function() db.ignoredItems = {}; A.Data.Changed(); UI.RefreshDisenchant() end)
      P.wait(1)
      P.expect(UI.DisenchantTarget(), skin .. ": a pick is queued")
      local w = helper:GetWidth()
      P.expect(w >= 300 and w < 360, skin .. ": the window is sized to its content, not about 440 px wide", w)
      P.eq(btn:GetHeight(), S.theme.btnH, skin .. ": the button has the skin's height")
      P.eq(btn:GetAlpha(), 1, skin .. ": the button is lit while there is a pick")
      P.expect(btn:IsEnabled(), skin .. ": the button is live")
      local live = rgb(btn.bg)
      local liveText = { btn.fs:GetTextColor() }
      P.look(skin .. ": Disenchant helper with a pick", { helper })

      P.game("everything is ignored: nothing to disenchant", function()
        for _, r in ipairs(A.DEHelper.Build(db, time()).list) do db.ignoredItems[r.itemID] = true end
        A.Data.Changed()
        UI.RefreshDisenchant()
      end)
      P.wait(1)
      P.eq(UI.DisenchantTarget(), nil, skin .. ": nothing is queued")
      P.eq(P.Ids.plain(helper.pick.msg:GetText()), A.L["Nothing to disenchant"], skin .. ": the line says why")
      P.expect(helper.pick.msg:IsVisible(), skin .. ": and it shows")
      P.eq(btn:GetAlpha(), 0.55, skin .. ": the button is dimmed")
      P.expect(btn:IsEnabled(), skin .. ": the button is dimmed, not disabled (the stock disabled look is a flat grey)")
      P.expect(same(rgb(btn.bg), live), skin .. ": its colours are still the skin's", table.concat(rgb(btn.bg), ","))
      local dimText = { btn.fs:GetTextColor() }
      P.expect(same(dimText, liveText), skin .. ": its label keeps the skin's colour")
      P.eq(btn:GetAttribute("type"), nil, skin .. ": a press does nothing: the button is blanked")
      P.eq(btn:GetHeight(), S.theme.btnH, skin .. ": the button keeps the skin's height")
      P.expect(helper:GetWidth() < 360, skin .. ": the window stays narrow", helper:GetWidth())
      P.look(skin .. ": Disenchant helper with nothing to disenchant", { helper })
    end
  end,
}

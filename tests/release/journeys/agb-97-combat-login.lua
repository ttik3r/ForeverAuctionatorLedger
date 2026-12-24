-- A login in combat, and a skin change in a fight, never touch the Disenchant helper's secure button (AGB-97): the
-- client blocks sizing a protected frame in combat ("Interface action failed because of an AddOn"). The helper is built
-- when the fight ends, a request in the fight says so, and a new skin reaches the button after the fight.
return {
  {
    name = "agb-97-combat-login",
    title = "A player logs in during a fight and asks for the Disenchant helper: it waits for the fight to end, and a skin change in a fight reaches its button afterwards",
    covers = { "agb-97-secure-button-combat" },
    features = { "Goblinomics tools" },
    boot = { pro = true, combat = true },
    run = function(P)
      local A, PG = P.A, P.PG
      local UI, S, L = A.UI, A.UI.Skin, A.L

      P.step("log in during a fight")
      P.expect(PG.inCombat, "the player logged in during a fight")
      P.eq(UI.DisenchantButton(), nil, "the helper's secure button is not built in the fight")

      P.step("ask for the helper from Bags during the fight")
      P.open("bags")
      P.wait(1)
      local mark = #PG.chat
      P.click(P.view().pages.bags.columns.de)
      local said = P.Ids.plain(table.concat(PG.chat, "\n", mark + 1))
      P.expect(said:find(L["Disenchant helper: not in combat"], 1, true), "the player is told the helper waits for the fight to end", said)
      P.eq(UI.DisenchantFrame(), nil, "nothing is built in the fight")

      P.step("the fight ends: the helper is built and opens")
      P.combat(false)
      P.wait(1)
      local helper, btn = UI.DisenchantFrame(), UI.DisenchantButton()
      P.expect(helper and btn, "the helper is built when the fight ends")
      P.click(P.view().pages.bags.columns.de)
      P.expect(helper and helper:IsVisible(), "the Bags button opens the helper now")
      if not btn then return end

      P.step("change the skin during a fight: the button waits for the fight to end")
      local base, other = S.theme.btnH, nil
      P.game("find a skin with another button height", function()
        local start = S.theme.name
        for _, name in ipairs(A.UI.Themes.order) do
          S.SetTheme(name)
          if not other and S.theme.btnH ~= base then other = name end
        end
        S.SetTheme(start)
      end)
      if not P.expect(other, "a skin has another button height than the current one: the step below would prove nothing") then return end
      P.eq(btn:GetHeight(), base, "the button has the current skin's height")
      P.combat(true)
      P.skin(other)
      P.wait(1)
      P.eq(btn:GetHeight(), base, "the button keeps its height while the fight goes on")
      P.combat(false)
      P.wait(1)
      P.eq(btn:GetHeight(), S.theme.btnH, "the button takes the new skin's height when the fight ends")
      P.look("Disenchant helper after a skin change in a fight", { helper })
    end,
  },
}

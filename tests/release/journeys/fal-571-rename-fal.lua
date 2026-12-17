-- The internal name is FAL (FAL-571): keys a player bound before the update, still on the old binding commands, are on
-- the new ones after the login (after combat when the login is in combat) and show in Settings > Key bindings; chat
-- lines start with "FAL:"; addons reading the old global still reach the API. The rename script skips this file: it
-- names the old commands on purpose.
local function chatFrom(P, mark)
  local out = {}
  for i = mark + 1, #P.PG.chat do out[#out + 1] = P.Ids.plain(P.PG.chat[i]) end
  return out
end

return {
  name = "fal-571-rename-fal",
  title = "After the update to the FAL name, a player's keys and chat work as before",
  covers = { "fal-571-rename-fal" },
  features = { "Setup, profiles and settings" },
  run = function(P)
    local A = P.A
    P.step("keys bound before the update move to the new commands at login, after combat")
    P.game("the binding set still has keys on the old commands", function()
      SetBinding("CTRL-F10", "AHLEDGER_TOGGLE")
      SetBinding("F9", "CLICK AHLedgerDEButton:LeftButton")
    end)
    P.combat(true)
    P.event("PLAYER_LOGIN")
    P.eq(GetBindingKey("AHLEDGER_TOGGLE"), "CTRL-F10", "a login in combat leaves the keys where they are")
    P.combat(false)
    P.eq(GetBindingKey("FAL_TOGGLE"), "CTRL-F10", "leaving combat moves the window key to the new command")
    P.eq(GetBindingKey("CLICK FALDEButton:LeftButton"), "F9", "and the Disenchant next key to the renamed button")
    P.eq(GetBindingKey("AHLEDGER_TOGGLE"), nil, "no key is left on an old command")
    P.eq(P.PG.bindingsSaved, 1, "the binding set is saved")

    P.step("Settings > Key bindings shows the moved keys")
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("everyday", "keys")
    P.look("key bindings after the move")
    P.eq(P.Ids.text(page.keyRows.FAL_TOGGLE.button), GetBindingText("CTRL-F10"), "the window key row shows the key")
    P.eq(P.Ids.text(page.keyRows["CLICK FALDEButton:LeftButton"].button), GetBindingText("F9"),
      "the Disenchant next row shows its key")

    P.step("chat says FAL:, the old global still reaches the API")
    local mark = #P.PG.chat
    P.slash("/fal pro on")
    local said = chatFrom(P, mark)
    P.expect(#said >= 1 and said[#said]:find("^FAL: ") ~= nil, "a chat line starts with FAL:", table.concat(said, " / "))
    P.expect(AHLedger == A and AHLedger.API.v1 == A.API.v1, "AHLedger.API.v1 is the API addons read")
  end,
}

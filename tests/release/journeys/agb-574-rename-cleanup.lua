-- The old AHLedger names are gone in 0.1.8 (AGB-574): a player's ledger saved before that rename (under the save names
-- of the time, now AGB_*) loads with its records, the keys bound to the AGB commands show in Settings > Key bindings, chat
-- lines start with "AGB:", and addons find the API on AGB alone.
local function chatFrom(P, mark)
  local out = {}
  for i = mark + 1, #P.PG.chat do out[#out + 1] = P.Ids.plain(P.PG.chat[i]) end
  return out
end

return {
  name = "agb-574-rename-cleanup",
  title = "After the old AHLedger names go, a player's ledger, keys and chat work as before",
  covers = { "agb-574-rename-cleanup" },
  features = { "Setup, profiles and settings" },
  run = function(P)
    local A = P.A
    P.step("the ledger saved under AGB_DB loads with its records")
    P.expect(A.DB.ready and A.DB.Get() == P.db(), "the ledger runs on the loaded AGB_DB")
    P.expect(#P.db().sales > 0, "with its sales", tostring(#P.db().sales))

    P.step("Settings > Key bindings shows the keys on the AGB commands")
    P.game("the player binds keys to the window and Disenchant next", function()
      SetBinding("CTRL-F10", "AGB_TOGGLE")
      SetBinding("F9", "CLICK AGBDEButton:LeftButton")
    end)
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("everyday", "keys")
    P.look("key bindings")
    P.eq(P.Ids.text(page.keyRows.AGB_TOGGLE.button), GetBindingText("CTRL-F10"), "the window key row shows the key")
    P.eq(P.Ids.text(page.keyRows["CLICK AGBDEButton:LeftButton"].button), GetBindingText("F9"),
      "the Disenchant next row shows its key")

    P.step("chat says AGB:, addons find the API on AGB and no longer on AHLedger")
    local mark = #P.PG.chat
    P.slash("/agb pro on")
    local said = chatFrom(P, mark)
    P.expect(#said >= 1 and said[#said]:find("^AGB: ") ~= nil, "a chat line starts with AGB:", table.concat(said, " / "))
    P.expect(AGB == A and AGB.API.v1.GetVersion() == 1, "AGB.API.v1 is the API addons read")
    P.expect(rawget(_G, "AHLedger") == nil and rawget(_G, "AHLedger_ToggleWindow") == nil, "the old globals are gone")
  end,
}

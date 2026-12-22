-- The old AHLedger names are gone in 0.1.8 (FAL-574): a player's ledger saved before the rename (under the AHLEDGER_
-- saved variables) loads with its records, the keys bound to the FAL commands show in Settings > Key bindings, chat
-- lines start with "FAL:", and addons find the API on FAL alone.
local function chatFrom(P, mark)
  local out = {}
  for i = mark + 1, #P.PG.chat do out[#out + 1] = P.Ids.plain(P.PG.chat[i]) end
  return out
end

return {
  name = "fal-574-rename-cleanup",
  title = "After the old AHLedger names go, a player's ledger, keys and chat work as before",
  covers = { "fal-574-rename-cleanup" },
  features = { "Setup, profiles and settings" },
  run = function(P)
    local A = P.A
    P.step("the ledger saved under AHLEDGER_DB loads with its records")
    P.expect(A.DB.ready and A.DB.Get() == P.db(), "the ledger runs on the loaded AHLEDGER_DB")
    P.expect(#P.db().sales > 0, "with its sales", tostring(#P.db().sales))

    P.step("Settings > Key bindings shows the keys on the FAL commands")
    P.game("the player binds keys to the window and Disenchant next", function()
      SetBinding("CTRL-F10", "FAL_TOGGLE")
      SetBinding("F9", "CLICK FALDEButton:LeftButton")
    end)
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("everyday", "keys")
    P.look("key bindings")
    P.eq(P.Ids.text(page.keyRows.FAL_TOGGLE.button), GetBindingText("CTRL-F10"), "the window key row shows the key")
    P.eq(P.Ids.text(page.keyRows["CLICK FALDEButton:LeftButton"].button), GetBindingText("F9"),
      "the Disenchant next row shows its key")

    P.step("chat says FAL:, addons find the API on FAL and no longer on AHLedger")
    local mark = #P.PG.chat
    P.slash("/fal pro on")
    local said = chatFrom(P, mark)
    P.expect(#said >= 1 and said[#said]:find("^FAL: ") ~= nil, "a chat line starts with FAL:", table.concat(said, " / "))
    P.expect(FAL == A and FAL.API.v1.GetVersion() == 1, "FAL.API.v1 is the API addons read")
    P.expect(rawget(_G, "AHLedger") == nil and rawget(_G, "AHLedger_ToggleWindow") == nil, "the old globals are gone")
  end,
}

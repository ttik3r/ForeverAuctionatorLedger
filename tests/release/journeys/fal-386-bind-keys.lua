-- Settings > Key bindings: the Sniper and Disenchant keys are set with the same click-a-button, press-a-key as the
-- window key, and each has its own Clear.
return {
  name = "fal-386-bind-keys",
  title = "In Settings > Key bindings, a player binds and clears the Sniper and Disenchant keys",
  covers = { "fal-386-bind-keys" },
  features = { "Setup, profiles and settings" },
  run = function(P)
    local A, L = P.A, P.A.L
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.keys)
    P.look("key bindings")
    local rows = {
      { "AHLEDGER_SNIPE_SCAN", "F7", "Scan the next item" },
      { "AHLEDGER_SNIPE_BUY", "F8", "Buy next" },
      { "CLICK AHLedgerDEButton:LeftButton", "F9", "Disenchant next" },
    }
    for _, d in ipairs(rows) do
      local action, key, name = d[1], d[2], d[3]
      local row = page.keyRows[action]
      local function press(k) P.press("press " .. k, row.button:GetScript("OnKeyDown"), row.button, k) end
      P.step("bind and clear the " .. name .. " key")
      P.eq(P.Ids.text(row.button), L["Not Bound"], name .. " starts without a key")
      P.click(row.button)
      P.eq(P.Ids.text(row.button), L["Press a key..."], "the button prompts for a key")
      press("ESCAPE")
      P.eq(P.Ids.text(row.button), L["Not Bound"], "Escape leaves the key unset")
      P.click(row.button)
      press(key)
      P.eq(A.Settings.BoundKeys(action)[1], key, "the game now binds " .. key .. " to " .. name)
      P.eq(P.Ids.text(row.button), key, "the key name is shown in Settings")
      P.click(row.clear)
      P.eq(A.Settings.BoundKeys(action)[1], nil, "Clear removes the binding from the game")
      P.eq(P.Ids.text(row.button), L["Not Bound"], "Settings shows the cleared binding")
    end
  end,
}

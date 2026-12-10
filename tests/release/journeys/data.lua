local function records(P)
  return P.A.DB.Counts(P.A.DB.Get()).total
end

local function dataPage(P)
  P.open("settings")
  local page = P.view().pages.settings
  P.click(page.rows.data)
  return page
end

local function clickAction(P, page, label, direction)
  local target = { text = P.A.L[label], within = page.scroll }
  local scroll = page.scroll
  while not P.has(target) do
    local before = scroll:GetVerticalScroll()
    P.wheel(scroll, direction or -4)
    if scroll:GetVerticalScroll() == before then break end
  end
  P.click(target)
end

-- The playground does not draw Blizzard StaticPopup frames; keep the actual request and press its real Accept action.
local function popupPress(P, name, click)
  local pending, show = nil, StaticPopup_Show
  StaticPopup_Show = function(which, text, arg, data)
    pending = { which = which, text = text, data = data }
    return show(which, text, arg, data)
  end
  click()
  StaticPopup_Show = show
  if not P.expect(pending and pending.which == name, "the UI asks for confirmation: " .. name) then return end
  return function() P.press("confirm " .. name, StaticPopupDialogs[name].OnAccept, nil, pending.data) end
end

local function copyExport(P)
  local d = AHLedgerExportFrame
  if not P.expect(d and d:IsShown(), "the export opens a copyable window") then return "" end
  P.see(P.A.L["Export string (Ctrl+C to copy)"]:upper())
  local text = d.edit:GetText()
  P.expect(#text > 0, "the export box contains a save")
  P.escape()
  return text
end

local function paste(P, d, text)
  -- A single clipboard paste, not typing a serialized save one character at a time.
  P.press("paste into the import box", d.edit.SetText, d.edit, text)
end

return {
  {
    name = "data-settings",
    title = "A player exports, imports, backs up and restores their records in Settings",
    covers = {},
    features = { "Backups, imports and exports" },
    boot = { pro = false },
    run = function(P)
      local A, L = P.A, P.A.L
      local initial = records(P)
      P.expect(initial > 0, "the Ledger has records to move")
      P.step("export a string from Data & backups")
      local page = dataPage(P)
      P.look("Data & backups")
      clickAction(P, page, "Export string...")
      local text = copyExport(P)
      P.step("erase asks first; a safety copy can bring the records back")
      local accept = popupPress(P, "AHLEDGER_ERASE_ALL", function() clickAction(P, page, "Erase all records...") end)
      P.eq(records(P), initial, "opening Erase all records changes nothing")
      if accept then accept() end
      P.eq(records(P), 0, "the confirmation erases the records")
      page = dataPage(P)
      accept = popupPress(P, "AHLEDGER_RESTORE_BACKUP", function() P.click(page.restoreButtons.safety) end)
      P.eq(records(P), 0, "opening Restore safety copy changes nothing")
      if accept then accept() end
      P.eq(records(P), initial, "the safety copy restores the erased records")

      P.step("a valid export merges without adding duplicates")
      page = dataPage(P)
      clickAction(P, page, "Import string...")
      local d = AHLedgerDataImportFrame
      P.expect(d and d:IsShown(), "Import string opens the paste dialog")
      P.type(d.edit, "not-a-ledger-export")
      P.expect(not d.merge:IsEnabled() and not d.replace:IsEnabled(), "bad text cannot be imported")
      paste(P, d, text)
      P.expect(d.merge:IsEnabled() and d.replace:IsEnabled(), "a valid string permits Merge or Replace")
      P.look("valid import string")
      P.click(d.merge)
      P.eq(records(P), initial, "merging the same export does not duplicate records")
      P.escape()

      P.step("replacement needs two presses and saves a safety copy")
      P.slash("/fal add sale Release test item 1 2g")
      P.eq(records(P), initial + 1, "the current Ledger now holds one more sale than the export")
      clickAction(P, dataPage(P), "Import string...")
      paste(P, d, text)
      P.click(d.replace)
      P.expect(P.Ids.text(d.replace) == L["Click again to replace"], "Replace shows its confirmation label")
      P.eq(records(P), initial + 1, "the first press does not replace records")
      P.click(d.replace)
      P.eq(records(P), initial, "the second press replaces the Ledger with the export")
      P.escape()
      page = dataPage(P)
      accept = popupPress(P, "AHLEDGER_RESTORE_BACKUP", function() P.click(page.restoreButtons.safety) end)
      if accept then accept() end
      P.eq(records(P), initial + 1, "the safety copy restores the extra sale")
      local previous = A.DB.BackupInfo().prev
      if P.expect(previous ~= nil, "the generated save has a previous-session copy") then
        page = dataPage(P)
        accept = popupPress(P, "AHLEDGER_RESTORE_BACKUP", function() P.click(page.restoreButtons.prev) end)
        if accept then accept() end
        P.eq(records(P), previous.counts.total, "the previous-session copy replaces the current records")
      end
    end,
  },
  {
    name = "data-reset-settings",
    title = "A player cancels, confirms and then undoes both Settings resets without losing records",
    covers = {},
    features = { "Setup, profiles and settings", "Backups, imports and exports" },
    boot = { pro = false, size = "1100x700" },
    run = function(P)
      local A, L = P.A, P.A.L
      local settings = function() return A.DB.Get().settings end
      local initial = records(P)
      P.open("settings")
      local page = P.view().pages.settings
      P.click(page.rows.look)
      P.choose(page.keys.skin.control, A.UI.Themes.terminal.label)
      P.eq(settings().skin, "terminal", "there is a skin choice to reset")
      page = dataPage(P)
      P.step("measure saved data size")
      clickAction(P, page, "Measure saved data size")
      P.wheel(page.scroll, -2)
      P.see(L["Estimated SavedVariables size (a sample of each part, not exact):"])

      P.step("reset settings is inert until confirmed")
      clickAction(P, page, "Reset settings...")
      local d = AHLedgerResetDialog
      P.expect(d and d:IsShown(), "reset opens a confirmation dialog")
      P.eq(settings().skin, "terminal", "opening the dialog keeps the chosen skin")
      P.see(L["Cleared"]:upper())
      P.see(L["Kept"]:upper())
      P.look("reset confirmation", { d })
      P.click(d.cancel)
      P.eq(settings().skin, "terminal", "Cancel keeps the chosen skin")
      P.eq(records(P), initial, "Cancel keeps the records")
      clickAction(P, page, "Reset settings...")
      P.click(d.go)
      P.eq(A.UI.Skin.theme.name, A.DB.DEFAULT_SKIN, "confirm restores the default skin")
      P.eq(records(P), initial, "reset settings does not erase records")
      P.expect(settings().setupDone, "Reset settings does not run setup again")
      local toast = AHLedgerResetToast
      P.expect(toast and toast:IsShown(), "the window offers a quick way back")
      P.click(toast.ok)
      page = dataPage(P)
      clickAction(P, page, "Restore settings from before the reset")
      P.eq(A.UI.Skin.theme.name, "terminal", "Data & backups restores the chosen skin")

      P.step("reset everything starts setup; the toast can restore")
      page = dataPage(P)
      clickAction(P, page, "Reset everything I made...")
      P.expect(d:IsShown(), "Reset everything also asks for confirmation")
      P.eq(settings().skin, "terminal", "nothing changes before the confirm press")
      P.click(d.go)
      P.eq(records(P), initial, "Reset everything still keeps records")
      P.expect(not settings().setupDone, "Reset everything clears the setup flag")
      P.eq(P.view().page, "setup", "setup opens again")
      P.click(toast.restore)
      P.eq(A.UI.Skin.theme.name, "terminal", "Restore on the toast brings back the previous settings")
      P.expect(settings().setupDone, "the previous setup state comes back")
      P.click(toast.ok)
    end,
  },
  {
    name = "data-slash",
    title = "The slash commands export, import, measure, reset and restore only after confirmation",
    covers = {},
    features = { "Backups, imports and exports", "Commands and bug reports" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local initial = records(P)
      local previous = A.DB.BackupInfo().prev
      P.step("export and measure with slash commands")
      P.slash("/fal export")
      local text = copyExport(P)
      local before = #P.PG.chat
      P.slash("/fal size")
      P.expect(#P.PG.chat > before, "/fal size prints the size estimate")

      P.step("reset and restore each need confirm")
      P.slash("/fal reset")
      P.eq(records(P), initial, "/fal reset without confirm does not erase anything")
      P.expect(P.PG.chat[#P.PG.chat]:find("/fal reset confirm", 1, true), "chat tells the player how to confirm")
      P.slash("/fal reset confirm")
      P.eq(records(P), 0, "the confirmed command erases records")
      P.slash("/fal restore safety")
      P.eq(records(P), 0, "describing the safety copy does not restore it")
      P.expect(P.PG.chat[#P.PG.chat]:find("/fal restore safety confirm", 1, true), "chat explains how to confirm the restore")
      P.slash("/fal restore safety confirm")
      P.eq(records(P), initial, "confirm restores the saved records")
      if P.expect(previous ~= nil, "the generated save has a previous-session copy") then
        P.slash("/fal restore")
        P.eq(records(P), initial, "the default restore command only describes the previous-session copy")
        P.slash("/fal restore previous confirm")
        P.eq(records(P), previous.counts.total, "the confirmed command restores the previous session")
      end

      P.step("import the exported data with the slash command")
      P.slash("/fal reset confirm")
      P.eq(records(P), 0, "a fresh ledger is ready to import")
      P.slash("/fal import string")
      local d = AHLedgerDataImportFrame
      P.expect(d and d:IsShown(), "/fal import string opens the import window")
      paste(P, d, text)
      P.click(d.merge)
      P.eq(records(P), initial, "Merge brings the exported records into the empty Ledger")
      P.escape()
    end,
  },
}

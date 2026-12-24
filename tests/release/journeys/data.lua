local function records(P)
  return P.A.DB.Counts(P.A.DB.Get()).total
end

-- Settings > Your data (export, import, backups, danger) or Prices and deals > Price history.
local function dataPage(P, tab)
  P.open("settings")
  local page = P.view().pages.settings
  P.settingsData(tab)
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
  local hit = P.all(target)[1]
  if hit then P.settingsReach(hit.f) end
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
  local d = FALExportFrame
  if not P.expect(d and d:IsShown(), "the export opens a copyable window") then return "" end
  P.see(P.A.L["Export string (Ctrl+C to copy)"])
  local text = d.edit:GetText()
  P.expect(#text > 0, "the export box contains a save")
  P.escape()
  return text
end

local function paste(P, d, text)
  -- A single clipboard paste, not typing a serialized save one character at a time.
  P.press("paste into the import box", d.edit.SetText, d.edit, text)
end

local PAIRING = {
  cloth = { name = "Release Pairing Cloth", id = 90011,
    postA = { qty = 5, unit = 100, deposit = 20 }, postB = { qty = 5, unit = 80, deposit = 16 } },
  linen = { name = "Release Pairing Linen", id = 90012,
    postA = { qty = 20, unit = 50, deposit = 30 }, postB = { qty = 10, unit = 60, deposit = 12 } },
}

-- Journalator's saved logs as the game hands them to the add-on (the other add-on's file, not ours). Aldric posted
-- each item twice; Journalator logs no link from an outcome to its post, and the sales have no item link.
--   Cloth: 5 at 100 (deposit 20), then 5 at 80 (deposit 16). One sale of 5 at 400 refunds 16: the cheaper post. An
--   expiry of 5 a day later closes the other one.
--   Linen: 20 at 50 (deposit 30), then 10 at 60 (deposit 12). A cancel of 10 closes the post of ten; the sale of 20
--   at 1000 refunds 30.
local function journalator(P)
  P.game("Journalator's logs are loaded", function()
    local now, H = time(), 3600
    local T0 = now - 30 * H
    local function link(it) return "|cffffffff|Hitem:" .. it.id .. "::::::::|h[" .. it.name .. "]|h|r" end
    local function src() return { character = "Aldric", realm = "Normal", faction = "Alliance" } end
    local function post(it, p, t)
      return { itemName = it.name, itemLink = link(it), buyout = p.unit, count = p.qty, deposit = p.deposit, time = t, source = src() }
    end
    local c, l = PAIRING.cloth, PAIRING.linen
    JOURNALATOR_ARCHIVE = nil
    JOURNALATOR_LOGS = {
      Posting = {
        post(c, c.postA, T0), post(c, c.postB, T0 + 600),
        post(l, l.postA, T0 + 60), post(l, l.postB, T0 + 360),
      },
      Invoices = {
        { invoiceType = "seller", itemName = c.name, count = 5, value = 400, deposit = 16, consignment = 20,
          time = T0 + H, source = src(), playerName = "Buyer" },
        { invoiceType = "seller", itemName = l.name, count = 20, value = 1000, deposit = 30, consignment = 50,
          time = T0 + 3 * H, source = src(), playerName = "Buyer" },
      },
      Failures = {
        { failedType = "cancelled", itemName = l.name, count = 10, time = T0 + 2 * H, source = src() },
        { failedType = "expired", itemName = c.name, count = 5, time = T0 + 25 * H, source = src() },
      },
    }
  end)
end

-- The imported record of an item in a list ("sales" | "failures" | "postings"); a post by its unit price.
local function recordOf(P, list, name, unit)
  for _, r in pairs(P.db()[list]) do
    if r.src == "journalator" and r.itemName == name and (unit == nil or r.unit == unit) then return r end
  end
end

-- What the save holds after the import: each outcome points at the post it closed, and that post says how it ended.
local function checkRecords(P)
  local c, l = PAIRING.cloth, PAIRING.linen
  local function pair(it, post, list, state, soldQty, depositLost)
    local p = recordOf(P, "postings", it.name, post.unit)
    local r = recordOf(P, list, it.name)
    if not (P.expect(p, it.name .. ": the post of " .. post.unit .. " is in the Ledger") and P.expect(r, it.name .. ": the " .. list .. " record is in the Ledger")) then return end
    P.eq(r.postingId, p.id, it.name .. ": the " .. (r.kind or "sale") .. " is linked to the post of " .. post.unit)
    P.eq(p.state, state, it.name .. ": the post of " .. post.unit .. " ended " .. state)
    P.eq(p.soldQty, soldQty, it.name .. ": the post of " .. post.unit .. " sold " .. tostring(soldQty))
    P.eq(r.depositLost, depositLost, it.name .. ": the deposit lost on the " .. (r.kind or "sale"))
    P.expect(r.itemID == it.id, it.name .. ": the record takes the item of its post")
  end
  pair(c, c.postB, "sales", "sold", 5, nil)
  pair(c, c.postA, "failures", "expired", nil, c.postA.deposit)
  pair(l, l.postA, "sales", "sold", 20, nil)
  pair(l, l.postB, "failures", "cancelled", nil, l.postB.deposit)
  P.expect(recordOf(P, "postings", c.name, c.postB.unit).ah ~= nil, "the post of the sale is tagged with its auction house")
  P.expect(recordOf(P, "postings", c.name, c.postA.unit).ah == nil, "the post of the expiry shows no auction house of its own")
end

-- The rows of one list, top to bottom.
local function listRows(P, list)
  local out = {}
  for _, c in ipairs(P.all({ within = list.frame })) do
    local d = c.f.data
    if d ~= nil then out[#out + 1] = { f = c.f, d = d, y = c.y } end
  end
  table.sort(out, function(a, b) return a.y > b.y end)
  return out
end

-- Activity: the player searches for the two items and reads what each outcome says about its post.
local function checkActivity(P, mode)
  local A, U = P.A, P.A.Util
  local c, l = PAIRING.cloth, PAIRING.linen
  local function plain(s) return (P.Ids.plain(s)) end
  P.step(mode .. ": search Activity")
  P.open("activity")
  local pg = P.view().pages.activity
  P.type(pg.searchBox.edit, "Release Pairing")
  local function row(kind, name)
    for _, r in ipairs(listRows(P, pg.feed)) do
      if r.d.kind == kind and r.d.itemName == name then return r.f end
    end
  end
  local function tip(kind, name)
    local f = row(kind, name)
    if not P.expect(f, mode .. ": Activity lists the " .. kind .. " row of " .. name) then return "" end
    local text = P.hover(f) or ""
    P.unhover()
    return text
  end
  local function lost(copper) return A.L["Deposit lost"] .. "  " .. plain(U.Coins(copper, true)) end

  P.step(mode .. ": the expiry and the cancel lose their own post's deposit")
  local t = tip("expired", c.name)
  P.expect(t:find(lost(c.postA.deposit), 1, true), mode .. ": the expiry of " .. c.name .. " loses the " .. c.postA.deposit .. "c deposit of the post it closed: " .. t)
  t = tip("cancelled", l.name)
  P.expect(t:find(lost(l.postB.deposit), 1, true), mode .. ": the cancel of " .. l.name .. " loses the " .. l.postB.deposit .. "c deposit of the post of ten: " .. t)

  P.step(mode .. ": each sale and post is listed once")
  for _, it in ipairs({ { c, 400, 16, 20 }, { l, 1000, 30, 50 } }) do
    local sale = tip("sold", it[1].name)
    local received = A.L["Received"] .. "  " .. plain(U.Coins(it[2] + it[3], true)) .. "   " .. A.L["AH cut"] .. "  " .. plain(U.Coins(it[4], true))
    P.expect(sale:find(received, 1, true), mode .. ": the sale of " .. it[1].name .. " reads " .. received .. ": " .. sale)
  end
  local counts = {}
  for _, r in ipairs(listRows(P, pg.feed)) do counts[r.d.kind] = (counts[r.d.kind] or 0) + 1 end
  P.eq(counts.posted, 4, mode .. ": the four imported posts are listed")
  P.eq(counts.sold, 2, mode .. ": the two imported sales are listed")
  P.look(mode .. " imported activity")
  P.type(pg.searchBox.edit, "")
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
      P.step("export a string from Your data")
      local page = dataPage(P, "export")
      P.look("Your data")
      clickAction(P, page, "Export string...")
      local text = copyExport(P)
      P.step("erase asks first; a safety copy can bring the records back")
      page = dataPage(P, "danger")
      local accept = popupPress(P, "FAL_ERASE_ALL", function() clickAction(P, page, "Erase all records...") end)
      P.eq(records(P), initial, "opening Erase all records changes nothing")
      if accept then accept() end
      P.eq(records(P), 0, "the confirmation erases the records")
      page = dataPage(P, "backups")
      accept = popupPress(P, "FAL_RESTORE_BACKUP", function() P.settingsReach(page.restoreButtons.safety); P.click(page.restoreButtons.safety) end)
      P.eq(records(P), 0, "opening Restore safety copy changes nothing")
      if accept then accept() end
      P.eq(records(P), initial, "the safety copy restores the erased records")

      P.step("a valid export merges without adding duplicates")
      page = dataPage(P, "import")
      clickAction(P, page, "Import string...")
      local d = FALDataImportFrame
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
      clickAction(P, dataPage(P, "import"), "Import string...")
      paste(P, d, text)
      P.click(d.replace)
      P.expect(P.Ids.text(d.replace) == L["Click again to replace"], "Replace shows its confirmation label")
      P.eq(records(P), initial + 1, "the first press does not replace records")
      P.click(d.replace)
      P.eq(records(P), initial, "the second press replaces the Ledger with the export")
      P.escape()
      page = dataPage(P, "backups")
      accept = popupPress(P, "FAL_RESTORE_BACKUP", function() P.settingsReach(page.restoreButtons.safety); P.click(page.restoreButtons.safety) end)
      if accept then accept() end
      P.eq(records(P), initial + 1, "the safety copy restores the extra sale")
      local previous = A.DB.BackupInfo().prev
      if P.expect(previous ~= nil, "the generated save has a previous-session copy") then
        page = dataPage(P, "backups")
        accept = popupPress(P, "FAL_RESTORE_BACKUP", function() P.settingsReach(page.restoreButtons.prev); P.click(page.restoreButtons.prev) end)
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
      P.settingsCard("everyday", "look")
      P.choose(page.keys.skin.control, A.UI.Themes.terminal.label)
      P.eq(settings().skin, "terminal", "there is a skin choice to reset")
      page = dataPage(P, "prices")
      P.step("measure saved data size")
      clickAction(P, page, "Measure saved data size")
      P.wheel(page.scroll, -2)
      P.see(L["Estimated SavedVariables size (a sample of each part, not exact):"])

      P.step("reset settings is inert until confirmed")
      page = dataPage(P, "danger")
      clickAction(P, page, "Reset settings...")
      local d = FALResetDialog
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
      local toast = FALResetToast
      P.expect(toast and toast:IsShown(), "the window offers a quick way back")
      P.click(toast.ok)
      page = dataPage(P, "danger")
      clickAction(P, page, "Restore settings from before the reset")
      P.eq(A.UI.Skin.theme.name, "terminal", "Your data restores the chosen skin")

      P.step("reset everything starts setup; the toast can restore")
      page = dataPage(P, "danger")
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
      local d = FALDataImportFrame
      P.expect(d and d:IsShown(), "/fal import string opens the import window")
      paste(P, d, text)
      P.click(d.merge)
      P.eq(records(P), initial, "Merge brings the exported records into the empty Ledger")
      P.escape()
    end,
  },
  {
    name = "data-journalator-pairing",
    title = "A player imports Journalator history from Your data and each sale, expiry and cancel shows its own post",
    covers = { "fal-307-journalator-pairing" },
    features = { "Backups, imports and exports", "Activity", "Stats" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      P.step("Journalator is installed")
      journalator(P)
      local cloth = PAIRING.cloth
      P.expect(A.JImport.Available(), "Journalator's saved logs are there to import")

      P.step("import its history from Your data")
      local page = dataPage(P, "import")
      clickAction(P, page, "Import Journalator history")
      P.wait(5)
      P.eq(A.JImport.running, false, "the import finishes")
      local said = false
      for _, line in ipairs(P.PG.chat) do
        if line:find("Journalator import done: 2 sales, 0 purchases, 4 postings, 2 failures added", 1, true) then said = true end
      end
      P.expect(said, "chat reports the imported sales, postings and failures")
      checkRecords(P)

      for _, pro in ipairs({ false, true }) do
        P.step("Activity in " .. (pro and "Goblinomics" or "Ledger"))
        P.mode(pro)
        checkActivity(P, pro and "Goblinomics" or "Ledger")
      end

      P.step("By item shows the post hint of the sold and the expired post")
      P.mode(false)
      P.open("stats")
      local stats = P.view().pages.stats
      P.click(stats.rows.items)
      P.type(stats.searchBox.edit, cloth.name)
      local row
      stats.itemList.scrollBox:ForEachFrame(function(r)
        if r.data and r.data.itemName == cloth.name then row = r end
      end)
      if P.expect(row, "By item lists " .. cloth.name) then
        local tip = P.hover(row) or ""
        P.expect(tip:find("to sell", 1, true), "the hint gives a time to sell: " .. tip)
        -- each tier is its own tooltip row: the label left, its sell-through rate right (FAL-493)
        P.expect(tip:find("at or below%s+100%%"), "the cheaper post counts as sold: " .. tip)
        P.expect(tip:find("above%s+0%%"), "the dearer post counts as expired, not sold: " .. tip)
        P.unhover()
      end
      P.type(stats.searchBox.edit, "")
      P.look("by item")
    end,
  },
  {
    name = "data-journalator-relink",
    title = "History imported by an earlier version is paired again at the next login",
    covers = { "fal-307-journalator-pairing" },
    features = { "Backups, imports and exports", "Activity" },
    boot = { pro = false },
    phases = {
      function(P)
        P.step("import Journalator history")
        journalator(P)
        local page = dataPage(P, "import")
        clickAction(P, page, "Import Journalator history")
        P.wait(5)
        P.eq(P.A.JImport.running, false, "the import finishes")
        checkRecords(P)

        -- The save an earlier version left behind: every outcome sits on the oldest post of its item, an expiry
        -- and a cancel took that post's deposit, the posts have no auction house, and no login has paired it yet.
        P.step("the save as an earlier version wrote it")
        P.game("an earlier version's pairing", function()
          local db = P.db()
          local oldest = {}
          for _, p in pairs(db.postings) do
            if p.src == "journalator" and (not oldest[p.itemName] or p.t < oldest[p.itemName].t) then oldest[p.itemName] = p end
          end
          for _, p in pairs(db.postings) do
            if p.src == "journalator" then p.state, p.soldQty, p.endT, p.ah = "imported", nil, nil, nil end
          end
          for _, list in ipairs({ db.sales, db.failures }) do
            for _, r in ipairs(list) do
              local p = r.src == "journalator" and oldest[r.itemName]
              if p then
                r.postingId, r.ah = p.id, nil
                p.state = r.kind or "sold"
                if r.kind then r.depositLost = p.deposit * r.qty / p.qty end
              end
            end
          end
          if db.applied then db.applied.journalatorPairs = nil end -- (a save without it runs every step at login)
        end)
        local expired = recordOf(P, "failures", PAIRING.cloth.name)
        P.eq(expired and expired.depositLost, PAIRING.cloth.postA.deposit, "the earlier version took the older post's deposit on the expiry")
        local cancel = recordOf(P, "failures", PAIRING.linen.name)
        P.eq(cancel and cancel.depositLost, PAIRING.linen.postA.deposit / 2, "the earlier version split the older post's deposit over the cancel")
      end,
      function(P)
        P.step("the next login")
        checkRecords(P)
        checkActivity(P, "Ledger")
      end,
    },
  },
}

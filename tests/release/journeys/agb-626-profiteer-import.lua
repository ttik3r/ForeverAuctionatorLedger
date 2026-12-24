-- AGB-626: a player who kept their gold history in Forever Profiteer brings it into the Ledger from Settings > Your data >
-- Export, import and backups > Import Forever Profiteer history; a second press adds nothing, Undo last import takes it out.
local WHO = "Journey Smith-CAMWOWUS2Realm1PvE"
local ITEM = "Release Profiteer Cloth"
local QUEST = "Release Profiteer Quest"

local function backupPage(P)
  P.open("settings")
  local page = P.view().pages.settings
  P.settingsData("backup")
  return page
end

-- Scrolls the page until the button labelled `label` shows; its target.
local function reach(P, page, label)
  local target = { text = P.A.L[label], within = page.scroll }
  local scroll = page.scroll
  while not P.has(target) do
    local before = scroll:GetVerticalScroll()
    P.wheel(scroll, -4)
    if scroll:GetVerticalScroll() == before then break end
  end
  return target
end

local function clickAction(P, page, label) P.click(reach(P, page, label)) end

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

local function sales(P)
  local n = 0
  for _, s in ipairs(P.db().sales) do if s.itemName == ITEM then n = n + 1 end end
  return n
end

local function quests(P)
  local n = 0
  for _, o in ipairs(P.db().other) do if o.kind == "quest" and o.source == QUEST then n = n + 1 end end
  return n
end

-- Presses the import and lets it run to the end (it applies in batches over frames).
local function import(P, page)
  clickAction(P, page, "Import Forever Profiteer history")
  for _ = 1, 20 do
    if not P.A.ProfiteerImport.running then break end
    P.wait(0.5)
  end
  P.expect(not P.A.ProfiteerImport.running, "the import finishes")
end

return {
  name = "agb-626-profiteer-import",
  title = "A player imports their Forever Profiteer history from Settings, presses it again with nothing added, then undoes it",
  covers = { "agb-626-profiteer-import" },
  features = { "Backups, imports and exports" },
  boot = { pro = false },
  run = function(P)
    local A = P.A

    P.game("Forever Profiteer is enabled: its ledger holds a posting, its sale and a quest", function()
      local now = time()
      ForeverProfiteerDB = { ledger = { chars = { [WHO] = { faction = "Alliance" } }, tx = {
        { type = "deposit", t = now - 7200, char = WHO, amount = 20, itemID = 90012, name = ITEM, qty = 5, hours = 24, ah = "f" },
        { type = "sale", t = now - 3600, char = WHO, amount = 400, itemID = 90012, name = ITEM, qty = 5, refund = 20,
          note = "AH cut 0g 0s 20c", ah = "f", other = "Buyer" },
        { type = "quest", t = now - 1800, char = WHO, amount = 150, note = QUEST },
      } } }
      A.Data.Changed()
    end)

    P.step("Settings > Your data > Export, import and backups offers the Profiteer import")
    local page = backupPage(P)
    local button = P.all(reach(P, page, "Import Forever Profiteer history"))[1]
    P.expect(button and button.f:IsEnabled(), "Import Forever Profiteer history is shown and can be pressed")

    P.step("Import Forever Profiteer history brings in the sale and the quest")
    local before = A.DB.Counts(P.db()).total
    import(P, page)
    P.eq(sales(P), 1, "the Profiteer sale is in the Ledger")
    P.eq(quests(P), 1, "the Profiteer quest gold is in the Ledger")
    P.expect(A.DB.Counts(P.db()).total > before, "the Ledger holds more records")
    P.look("after the Profiteer import")

    P.step("a second press adds nothing")
    local after = A.DB.Counts(P.db()).total
    import(P, page)
    P.eq(sales(P), 1, "still one Profiteer sale")
    P.eq(quests(P), 1, "still one Profiteer quest")
    P.eq(A.DB.Counts(P.db()).total, after, "no record is added")
    P.eq(#P.db().imports, 1, "the import log holds the one Profiteer import")

    P.step("Undo last import removes it")
    local confirm = popupPress(P, A.ImportLog.POPUP, function() clickAction(P, page, "Undo last import") end)
    if confirm then confirm() end
    P.eq(sales(P), 0, "the Profiteer sale is gone")
    P.eq(quests(P), 0, "the Profiteer quest gold is gone")
    P.eq(A.DB.Counts(P.db()).total, before, "the Ledger is back to what it held")

    P.game("Forever Profiteer is disabled again", function() ForeverProfiteerDB = nil; A.Data.Changed() end)
  end,
}

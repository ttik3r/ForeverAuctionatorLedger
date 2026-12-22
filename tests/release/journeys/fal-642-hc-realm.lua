-- FAL-642: Journalator logs the ruleset as the realm on Forever ("HC" for Hardcore), and older entries can have a blank
-- realm. A player imports both from Settings > Your data > Export, import and backups > Import Journalator history: the
-- Hardcore entry lands on the Hardcore character, the blank one on Unknown (never "Name-"). A record an earlier import
-- left under "Name-HC" is on the Hardcore character after the next /reload.
local WHO = "Journey Stonefist"
local HC_ITEM = "Release Hardcore Ore"
local BLANK_ITEM = "Release Blank Realm Ore"
local OLD_ITEM = "Release Old HC Ore"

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

local function postingOf(P, name)
  for _, r in pairs(P.db().postings) do
    if r.src == "journalator" and r.itemName == name then return r end
  end
end

local function saleOf(P, name)
  for _, r in ipairs(P.db().sales) do if r.itemName == name then return r end end
end

return {
  name = "fal-642-hc-realm",
  title = "A player imports Journalator history logged on a Hardcore realm and with a blank realm; each lands on a real key",
  covers = { "fal-642-hc-realm" },
  features = { "Backups, imports and exports" },
  boot = { pro = false },
  phases = {
    function(P)
      local A = P.A
      P.game("the save holds a sale an earlier import left under the HC realm", function()
        local db = P.db()
        db.sales[#db.sales + 1] = { id = A.DB.NextId(), itemName = OLD_ITEM, qty = 1, gross = 100, cut = 5,
          depositBack = 0, char = WHO .. "-HC", house = "HC-Alliance", t = time() - 7200, src = "journalator",
          key = "fal-642-old" }
        A.Data.Changed()
      end)
      P.game("Journalator's logs hold a post on the Hardcore realm (HC) and one with a blank realm", function()
        local t = time() - 3600
        local function post(name, realm)
          return { itemName = name, buyout = 100, count = 1, deposit = 5, time = t,
            source = { character = WHO, realm = realm, faction = "Alliance" } }
        end
        JOURNALATOR_ARCHIVE = nil
        JOURNALATOR_LOGS = { Posting = { post(HC_ITEM, "HC"), post(BLANK_ITEM, "") }, Invoices = {}, Failures = {} }
      end)
      P.expect(A.JImport.Available(), "Journalator's saved logs are there to import")

      P.step("Import Journalator history")
      local page = backupPage(P)
      P.click(reach(P, page, "Import Journalator history"))
      for _ = 1, 20 do
        if not A.JImport.running then break end
        P.wait(0.5)
      end
      P.eq(A.JImport.running, false, "the import finishes")

      local hc, blank = postingOf(P, HC_ITEM), postingOf(P, BLANK_ITEM)
      if P.expect(hc, "the Hardcore post is in the Ledger") then
        P.eq(hc.char .. " " .. hc.house, WHO .. "-Hardcore Hardcore-Alliance", "the HC post is on the Hardcore character")
      end
      if P.expect(blank, "the blank-realm post is in the Ledger") then
        P.eq(blank.char .. " " .. blank.house, WHO .. "-Unknown Unknown-Alliance", "the blank-realm post is on Unknown")
      end
      P.eq(P.db().applied, nil, "the import asks for the key repairs at the next login")
      P.game("Journalator is disabled again", function() JOURNALATOR_LOGS = nil; A.Data.Changed() end)
    end,
    function(P)
      P.step("after a /reload the old HC sale is on the Hardcore character")
      local old = saleOf(P, OLD_ITEM)
      if P.expect(old, "the old sale is still in the Ledger") then
        P.eq(old.char .. " " .. old.house, WHO .. "-Hardcore Hardcore-Alliance", "the old HC sale moved to Hardcore")
      end
    end,
  },
}

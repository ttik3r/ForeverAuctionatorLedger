-- AGB-652: Journalator before 20 Nov 2026 logged the Forever realm's full name ("CAMWOWUS2Realm8PvP"), which ends with
-- its ruleset. A player imports such history from Settings > Your data > Export, import and backups > Import Journalator
-- history: each entry lands on the character of the ruleset its realm name ends with ("... RP-PvP" is RPPvP, not PvP),
-- not on a character of its own.
local WHO = "Journey Ironvale"
local PVP_ITEM = "Release Full Realm PvP Ore"
local RPPVP_ITEM = "Release Full Realm RP-PvP Ore"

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

return {
  name = "agb-652-journalator-realm-names",
  title = "A player imports Journalator history logged under the realm's full name; each entry lands on its ruleset's character",
  covers = { "agb-652-journalator-realm-names" },
  features = { "Backups, imports and exports" },
  boot = { pro = false },
  phases = {
    function(P)
      local A = P.A
      P.game("Journalator's logs hold a post on realm CAMWOWUS2Realm8PvP and one on CAMWOWUS2 Realm3 RP-PvP", function()
        local t = time() - 3600
        local function post(name, realm)
          return { itemName = name, buyout = 100, count = 1, deposit = 5, time = t,
            source = { character = WHO, realm = realm, faction = "Horde" } }
        end
        JOURNALATOR_ARCHIVE = nil
        JOURNALATOR_LOGS = { Posting = { post(PVP_ITEM, "CAMWOWUS2Realm8PvP"), post(RPPVP_ITEM, "CAMWOWUS2 Realm3 RP-PvP") },
          Invoices = {}, Failures = {} }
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

      local pvp, rppvp = postingOf(P, PVP_ITEM), postingOf(P, RPPVP_ITEM)
      if P.expect(pvp, "the post from the PvP realm is in the Ledger") then
        P.eq(pvp.char .. " " .. pvp.house, WHO .. "-PvP PvP-Horde", "the CAMWOWUS2Realm8PvP post is on the PvP character")
      end
      if P.expect(rppvp, "the post from the RP-PvP realm is in the Ledger") then
        P.eq(rppvp.char .. " " .. rppvp.house, WHO .. "-RPPvP RPPvP-Horde",
          "the CAMWOWUS2 Realm3 RP-PvP post is on the RPPvP character, not PvP")
      end
      P.game("Journalator is disabled again", function() JOURNALATOR_LOGS = nil; A.Data.Changed() end)
    end,
  },
}

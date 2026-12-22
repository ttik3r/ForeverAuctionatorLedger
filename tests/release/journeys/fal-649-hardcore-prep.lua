-- FAL-649: Hardcore characters and the others never count together: Settings > Your data > Characters on a Normal
-- character lists no Hardcore alt, and on a Hardcore one no Normal alt. A Self-Found Hardcore character has the auction
-- house and mail modules off, its Settings cards say why, and their switch cannot turn them on; when Self-Found ends
-- they come back. The standalone playground has no game rules and sits on the Normal realm, so the journey moves the
-- realm name (the add-on reads the ruleset from it without C_GameRules, Util.KnownRuleset) and gives the player the
-- Self-Found Adventurer buff (spell 431567) through C_UnitAuras with a real UNIT_AURA.
local SELF_FOUND = 431567

local function has(list, key)
  for _, c in ipairs(list) do if c == key then return true end end
  return false
end

return {
  name = "fal-649-hardcore-prep",
  title = "A player with Hardcore and Normal characters sees each side alone, and a Self-Found one has no auction house",
  covers = { "fal-649-hardcore-prep" },
  features = { "What gets counted", "Setup, profiles and settings" },
  boot = { data = "empty", pro = true },
  run = function(P)
    local A = P.A
    local L = A.L
    local realm, auras = GetRealmName, C_UnitAuras

    P.step("Finish first login; the save has a Normal alt and a Hardcore alt")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    P.game("Bob Jones-Normal and Anna Smith-Hardcore each have gold and a sale on record", function()
      local db = P.db()
      local d = A.Wallet.DayOf(time())
      db.classes["Bob Jones-Normal"], db.classes["Anna Smith-Hardcore"] = "ROGUE", "MAGE"
      db.gold["Bob Jones-Normal"] = { [d - 1] = 50000 }
      db.gold["Anna Smith-Hardcore"] = { [d - 1] = 70000 }
      for char, house in pairs({ ["Bob Jones-Normal"] = "Normal-Alliance", ["Anna Smith-Hardcore"] = "Hardcore-Alliance" }) do
        db.sales[#db.sales + 1] = A.DB.Stamp({ char = char, house = house, item = "Linen Cloth", itemID = 2589,
          qty = 1, price = 100, gross = 100, cut = 5, t = time() - 86400 })
      end
      A.Data.Changed()
    end)

    local function charList()
      P.size(1180, 700)
      P.open("settings")
      P.settingsCard("yours", "chars")
      P.wait(0.1)
      return P.view().pages.settings.charList
    end

    P.step("On the Normal character the Characters list has the Normal alt and no Hardcore one")
    charList()
    P.see("Bob Jones-Normal", "the Normal alt is listed")
    P.notSee("Anna Smith-Hardcore", "the Hardcore alt is not")
    P.eq(A.Query.IsIgnored("Anna Smith-Hardcore"), true, "the Hardcore alt is out of the totals")
    P.eq(has(A.Wallet.Chars(P.db(), nil, "gold"), "Anna Smith-Hardcore"), false, "...and of net worth")
    P.look("Settings > Characters on a Normal character")

    P.step("On a Hardcore character the list has the Hardcore alt and no Normal one")
    P.game("move the character to a Hardcore realm", function()
      GetRealmName = function() return "Hardcore" end
      A.Util.Refresh()
      A.Data.Changed()
    end)
    charList()
    P.see("Anna Smith-Hardcore", "the Hardcore alt is listed")
    P.notSee("Bob Jones-Normal", "the Normal alt is not")
    P.eq(has(A.Wallet.Chars(P.db(), nil, "gold"), "Bob Jones-Normal"), false, "the Normal alt is out of net worth")
    P.eq(A.Modules.On("sniper"), true, "Hardcore without Self-Found: the Sniper stays on")
    P.look("Settings > Characters on a Hardcore character")

    P.step("The character is Self-Found: the auction house and mail modules are off, and their cards say why")
    P.game("the Self-Found Adventurer buff", function()
      C_UnitAuras = { GetPlayerAuraBySpellID = function(id) if id == SELF_FOUND then return { spellId = id } end end }
    end)
    P.event("UNIT_AURA", "player")
    for _, k in ipairs({ "sniper", "ahpanel", "mailhelper" }) do P.eq(A.Modules.On(k), false, "Self-Found: " .. k .. " is off") end
    P.eq(A.Modules.On("bags"), true, "Self-Found: Bags stays on")
    local blocked = L["Off: this character is Self-Found and cannot use the auction house, mail or trade."]
    local card = P.settingsCard("market", "sniper")
    P.wait(0.1)
    P.see(blocked, "the Sniper card says why it is off")
    if card and card.switch then
      P.click(card.switch)
      P.eq(A.Modules.On("sniper"), false, "the switch does not turn it on")
      P.eq(P.db().settings.modules and P.db().settings.modules.sniper, nil, "...and the account's switch is left as it was")
    end
    P.look("Settings > Sniper on a Self-Found character")

    P.step("Self-Found ends: the modules come back")
    P.game("the buff is gone", function()
      C_UnitAuras = { GetPlayerAuraBySpellID = function() end }
    end)
    P.event("UNIT_AURA", "player")
    P.eq(A.Modules.On("sniper"), true, "the Sniper is back on")
    P.wait(0.1)
    P.notSee(blocked, "the card no longer says Self-Found")

    P.game("back to the Normal realm", function()
      GetRealmName, C_UnitAuras = realm, auras
      A.Util.Refresh()
      A.Data.Changed()
    end)
  end,
}

-- FAL-656: a Self-Found Hardcore character cannot use the auction house, so Goblinomics' Disenchant and Vendor tabs list
-- no deals that buy there and the Crafts tab shows no AH profit; each list says why. The same save on its own (Normal)
-- realm keeps every list. The standalone playground has no game rules, so the journey moves the realm name (the add-on
-- reads the ruleset from it, Util.KnownRuleset) and gives the player the Self-Found Adventurer buff (spell 431567)
-- through C_UnitAuras with a real UNIT_AURA.
local SELF_FOUND = 431567

return {
  name = "fal-656-selffound-tabs",
  title = "A Self-Found character sees no AH deals in Disenchant and Vendor and no AH profit in Crafts, and is told why",
  covers = { "fal-656-selffound-tabs" },
  features = { "Goblinomics tools" },
  run = function(P)
    local A = P.A
    local L = A.L
    local realm, auras = GetRealmName, C_UnitAuras
    local DEALS = L["Self-Found: this character cannot buy on the AH, so there are no deals here."]
    local CRAFTS = L["Self-Found: this character cannot sell on the AH, so crafts have no AH profit to show."]
    local dp

    local function counts(why)
      P.open("crafts"); P.wait(3)
      dp = P.view().pages.goldmaking
      local c = #dp.rows
      P.open("de"); P.wait(3)
      local d = #dp.de.rows
      P.open("vendor"); P.wait(3)
      local v = #dp.vd.rows
      P.look(why, { P.window() })
      return c, d, v
    end

    P.step("On the Normal character Crafts, Disenchant and Vendor list rows")
    local c, d, v = counts("Vendor deals on a Normal character")
    P.expect(c > 0 and d > 0 and v > 0, ("the lists have rows: crafts %d, disenchant %d, vendor %d"):format(c, d, v))
    P.notSee(DEALS, "no Self-Found note on a Normal character")

    P.step("The character is Self-Found on Hardcore: each list is empty and says why")
    P.game("move the character to a Hardcore realm and give it the Self-Found Adventurer buff", function()
      GetRealmName = function() return "Hardcore" end
      C_UnitAuras = { GetPlayerAuraBySpellID = function(id) if id == SELF_FOUND then return { spellId = id } end end }
      A.Util.Refresh()
      A.Data.Changed()
    end)
    P.event("UNIT_AURA", "player")
    P.eq(A.Util.SelfFound(), true, "the character reads as Self-Found")
    P.open("crafts"); P.wait(3)
    P.eq(#dp.rows, 0, "Crafts lists no AH profit")
    P.see(CRAFTS, "Crafts says why")
    P.look("Crafts on a Self-Found character", { P.window() })
    P.open("de"); P.wait(3)
    P.eq(#dp.de.rows, 0, "Disenchant lists no deal")
    P.see(DEALS, "Disenchant says why")
    P.open("vendor"); P.wait(3)
    P.eq(#dp.vd.rows, 0, "Vendor lists no deal")
    P.see(DEALS, "Vendor says why")
    P.look("Vendor deals on a Self-Found character", { P.window() })
    P.click("Craft for vendor"); P.wait(3)
    P.eq(#dp.vd.craftRows, 0, "Craft for vendor lists nothing to buy")
    P.see(DEALS, "Craft for vendor says why")
    P.click("Under the vendor price"); P.wait(0.5)

    P.step("Back on the Normal realm without the buff: the rows come back")
    P.game("back to the Normal realm, the buff is gone", function()
      GetRealmName, C_UnitAuras = realm, auras
      A.Util.Refresh()
      A.Data.Changed()
    end)
    P.event("UNIT_AURA", "player")
    local c2, d2, v2 = counts("Vendor deals back on a Normal character")
    P.eq(c2 .. "/" .. d2 .. "/" .. v2, c .. "/" .. d .. "/" .. v, "Crafts, Disenchant and Vendor list the same rows again")
    P.notSee(DEALS, "no Self-Found note")
  end,
}

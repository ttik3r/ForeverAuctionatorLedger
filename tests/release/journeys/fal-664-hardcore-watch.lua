-- FAL-664: on a Hardcore character that can use the auction house, the Market page's groups list Hardcore levelling
-- under Game events: Target Dummy, Advanced Target Dummy and Masterwork Target Dummy. A Normal character and a
-- Self-Found one have no such group, and it is never saved with the account's watch groups. The standalone playground
-- has no game rules, so the journey moves the realm name (Util.KnownRuleset) and gives the player the Self-Found
-- Adventurer buff (spell 431567) through C_UnitAuras with a real UNIT_AURA.
local SELF_FOUND = 431567

return {
  name = "fal-664-hardcore-watch",
  title = "A Hardcore character watches the target dummies in Market > Game events; Normal and Self-Found ones do not",
  covers = { "fal-664-hardcore-watch" },
  features = { "What gets counted" },
  run = function(P)
    local A = P.A
    local L = A.L
    local realm, auras = GetRealmName, C_UnitAuras
    local NAME, EVENTS = L["Hardcore levelling"], L["Game events"]
    local NOTE = L["Target dummies hold mobs off while Hardcore characters level. The Hardcore AH opens empty: stock comes from crafters."]
    local function savedNames()
      local out = {}
      for _, g in ipairs(A.Watch.Groups(P.db().settings)) do out[#out + 1] = A.Watch.GroupName(g) end
      return table.concat(out, "|")
    end
    local saved = savedNames()

    P.step("On a Normal character the Market groups have no Game events")
    P.size(1180, 700)
    P.open("market"); P.wait(0.5)
    local mv = P.view().pages.market
    P.notSee(NAME, "no Hardcore levelling group")
    P.notSee(EVENTS:upper(), "no Game events heading")

    P.step("On a Hardcore character Game events has Hardcore levelling with the three target dummies")
    P.game("move the character to a Hardcore realm", function()
      GetRealmName = function() return "Hardcore" end
      A.Util.Refresh()
      A.Data.Changed()
    end)
    P.event("UNIT_AURA", "player")
    P.eq(A.Util.IsHardcore() and not A.Util.SelfFound(), true, "the character reads as Hardcore, not Self-Found")
    P.wait(0.5)
    P.see(EVENTS:upper(), "the Game events heading")
    local tip = P.hover(NAME) or ""
    P.expect(tip:find(NOTE, 1, true) ~= nil, "the group's tooltip says why it is watched: " .. tip)
    P.unhover()
    P.click(NAME); P.wait(1)
    P.eq(mv:Group(), A.WorldEvents.HARDCORE_GROUP, "the click opens the group")
    local got = {}
    for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" then got[#got + 1] = tostring(r.itemID) end end
    table.sort(got)
    P.eq(table.concat(got, ","), "16023,4366,4392", "the group lists Target Dummy, Advanced and Masterwork Target Dummy")
    P.eq(mv.buttons.rename:IsEnabled() or mv.buttons.delete:IsEnabled(), false, "the group cannot be renamed or deleted")
    P.eq(savedNames(), saved, "nothing is saved with the account's watch groups")
    P.look("Market > Hardcore levelling", { P.window() })

    P.step("A Self-Found character has no Hardcore levelling group")
    P.game("the Self-Found Adventurer buff", function()
      C_UnitAuras = { GetPlayerAuraBySpellID = function(id) if id == SELF_FOUND then return { spellId = id } end end }
    end)
    P.event("UNIT_AURA", "player")
    P.eq(A.Util.SelfFound(), true, "the character reads as Self-Found")
    P.wait(0.5)
    P.notSee(NAME, "no Hardcore levelling group")
    P.eq(mv:Group(), "all", "the page falls back to All watched")

    P.step("Back on the Normal realm: no Game events")
    P.game("back to the Normal realm, the buff is gone", function()
      GetRealmName, C_UnitAuras = realm, auras
      A.Util.Refresh()
      A.Data.Changed()
    end)
    P.event("UNIT_AURA", "player")
    P.wait(0.5)
    P.notSee(NAME, "no Hardcore levelling group")
    P.eq(savedNames(), saved, "the account's watch groups are as they were")
  end,
}

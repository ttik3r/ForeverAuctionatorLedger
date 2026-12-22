-- FAL-649: the Hardcore realms' opening (4 Feb 2027) is a game event on a Hardcore character only. Stats > Before & after
-- offers it in its date picker; a Normal character's picker does not. The standalone playground client has no game
-- rules and sits on the Normal realm, so the journey moves the realm name to Hardcore and back (the add-on reads the
-- ruleset from the realm string when C_GameRules is missing, Util.KnownRuleset).
-- The clock is set to 20 Jan 2027, inside the 45 days markers reach ahead.
local function entries(P)
  local out = {}
  for _, e in ipairs(P.menu()) do out[#out + 1] = e.label end
  return out
end

local function has(list, text)
  for _, s in ipairs(list) do if s:find(text, 1, true) then return s end end
end

return {
  name = "fal-649-hardcore-event",
  title = "A Hardcore player looks for the realms' opening in Before & after; a Normal player never sees it",
  covers = { "fal-649-hardcore-event" },
  features = { "Stats" },
  boot = { data = "empty", pro = true, clock = { year = 2027, month = 1, day = 20, hour = 12 } },
  run = function(P)
    local A = P.A
    local L = A.L
    local label = L["Hardcore realms open"]

    P.step("Finish first login with the usual settings")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()

    P.step("On a Normal character Before & after lists the game's events, without the Hardcore opening")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.phases)
    P.wait(0.2)
    local ph = page.sections.phases
    P.click(ph.picker.frame)
    local list = entries(P)
    P.expect(#list > 0 and P.menuOpen(), "the date picker opens")
    P.expect(has(list, L["Game events"]), "it lists game events")
    P.eq(has(list, label), nil, "a Normal character is not offered the Hardcore opening")
    P.escape()

    P.step("On a Hardcore realm the picker now offers the opening under Game events")
    local realm = GetRealmName
    P.game("move the character to a Hardcore realm", function() GetRealmName = function() return "Hardcore" end end)
    P.click(ph.picker.frame)
    list = entries(P)
    local row = has(list, label)
    P.expect(row, "a Hardcore character is offered \"" .. label .. "\"", table.concat(list, " | "))
    P.expect(row and row:find("2027-02-0", 1, true), "it is dated on 4 Feb 2027 (the day the instant falls on locally)", row)

    P.step("Picking it compares around the opening, and Remove stays off for a game event")
    if row then P.pick(row) end
    P.wait(0.2)
    P.see(label, "the picker shows the Hardcore opening")
    P.expect(not ph.remove:IsEnabled(), "Remove is off for a game event")
    P.look("Before & after around the Hardcore opening")

    P.step("Back on a Normal character the opening is gone from the picker")
    P.game("move the character back to the Normal realm", function() GetRealmName = realm end)
    P.click(ph.picker.frame)
    list = entries(P)
    P.eq(has(list, label), nil, "the picker follows the realm again")
    P.escape()
  end,
}

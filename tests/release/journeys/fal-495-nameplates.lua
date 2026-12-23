-- Mob worth on nameplates (FAL-495): off by default; the switch in Settings > Bags and loot > Farming puts what a kill
-- gave on average (the mob tooltip's Per kill, as "12s/kill") on the nameplate of a mob the player looted, the plates
-- already shown included. A mob never looted gets nothing, and the switch off takes every text away.
local DUST = 10940
local MERC, FIGHTER = "Venture Co. Mercenary", "Kurzen Jungle Fighter"

-- What the client says while the player loots a corpse (as the mob tooltip journey): the zone, the loot window, the target.
local function lootClient(P)
  local win = { items = {} }
  P.game("the client reports the zone, the loot window and the target the player has", function()
    local real = { UnitExists = UnitExists, UnitIsDead = UnitIsDead, UnitName = UnitName, UnitGUID = UnitGUID }
    GetRealZoneText = function() return win.zone end
    GetSubZoneText = function() return "" end
    IsInInstance = function() return false end
    UnitLevel = function(unit) if unit == "target" and win.mob then return 40 end end
    UnitExists = function(unit) return (unit == "target" and win.mob ~= nil) or real.UnitExists(unit) end
    UnitIsDead = function(unit) if unit == "target" then return win.mob ~= nil end return real.UnitIsDead(unit) end
    UnitName = function(unit) if unit == "target" and win.mob then return win.mob end return real.UnitName(unit) end
    UnitGUID = function(unit) if unit == "target" and win.mob then return win.guid end return real.UnitGUID(unit) end
    GetNumLootItems = function() return #win.items end
    GetLootSlotType = function() return 1 end
    GetLootSourceInfo = function() return win.guid, 1 end
    GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
    GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
  end)
  return function(w)
    win.zone, win.mob, win.items = "Stranglethorn Vale", MERC, w.items
    win.guid = "Creature-0-0-0-0-2977-" .. w.n
    P.event("LOOT_READY")
    for i = 1, #w.items do P.event("LOOT_SLOT_CLEARED", i) end
    P.event("LOOT_CLOSED")
    P.wait(3)
  end
end

-- The game's nameplates: a plate frame per unit token, the mob each one is, and C_NamePlate over them.
local function plateClient(P)
  local plates, mobs = {}, {}
  P.game("the client has nameplates for the mobs around the player", function()
    local real = { UnitName = UnitName, UnitIsPlayer = UnitIsPlayer, UnitPlayerControlled = UnitPlayerControlled }
    C_NamePlate = {
      GetNamePlateForUnit = function(unit) return mobs[unit] and plates[unit] or nil end,
      GetNamePlates = function()
        local out = {}
        for unit, p in pairs(plates) do if mobs[unit] then out[#out + 1] = p end end
        return out
      end,
    }
    UnitName = function(unit) if mobs[unit] then return mobs[unit] end return real.UnitName(unit) end
    UnitIsPlayer = function(unit) if mobs[unit] then return false end return real.UnitIsPlayer and real.UnitIsPlayer(unit) end
    UnitPlayerControlled = function(unit)
      if mobs[unit] then return false end
      return real.UnitPlayerControlled and real.UnitPlayerControlled(unit)
    end
  end)
  local api = {}
  -- A mob comes into view: the game shows its plate.
  function api.show(unit, name)
    P.game("a nameplate shows over " .. name, function()
      local p = plates[unit]
      if not p then
        p = CreateFrame("Frame", nil, UIParent)
        p:SetSize(120, 30); p:SetPoint("CENTER", UIParent, "CENTER", (#unit * 7) % 300 - 150, 150)
        p.namePlateUnitToken = unit
        plates[unit] = p
      end
      mobs[unit] = name
      p:Show()
    end)
    P.event("NAME_PLATE_UNIT_ADDED", unit)
  end
  -- The plate's worth as the player reads it, or nil.
  function api.worth(unit)
    local fs = plates[unit] and plates[unit].falWorth
    return fs and fs:IsVisible() and P.Ids.plain(fs:GetText() or "") or nil
  end
  return api
end

return {
  name = "fal-495-nameplates",
  title = "A player farms mercenaries, turns on mob worth on nameplates and reads what a kill gave over a mercenary, sees none over a mob never looted, and turns it off",
  covers = { "fal-495-nameplates" },
  features = { "Alerts and chat" },
  boot = { pro = false, data = "empty" },
  run = function(P)
    local A, L = P.A, P.A.L
    local U = A.Util
    P.step("first login: the player skips the setup")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    local loot = lootClient(P)

    P.step("the player kills and loots three mercenaries")
    for i, drop in ipairs({ { DUST, 2 }, { DUST, 1 }, { DUST, 2 } }) do loot { n = i, items = { drop } } end

    P.step("off by default: the plates of a mercenary and a mob never looted show nothing")
    local np = plateClient(P)
    np.show("nameplate1", MERC)
    np.show("nameplate2", FIGHTER)
    P.wait(1)
    P.eq(P.db().settings.plateWorth, nil, "the setting is off on a new install")
    P.expect(np.worth("nameplate1") == nil and np.worth("nameplate2") == nil, "no text on any plate while off",
      tostring(np.worth("nameplate1")))

    P.step("Settings > Bags and loot > Farming: the switch on puts a kill's worth on the mercenary's plate")
    P.open("settings")
    local page = P.view().pages.settings
    P.settingsCard("bags", "farming")
    local sw = page.keys.plateWorth and page.keys.plateWorth.control
    if not P.expect(sw ~= nil, "the Farming card has the Mob worth on nameplates switch") then return end
    P.see(L["Mob worth on nameplates"], "the nameplate switch")
    if P.settingsReach(sw) then P.click(sw) end
    P.eq(P.db().settings.plateWorth, true, "the switch is saved on")
    P.wait(1) -- the first build of the player's mobs comes a frame after the plates ask
    local mob = A.Farming.OwnMob(A.DB.Get(), MERC, time())
    if not P.expect(mob and mob.kills == 3 and mob.perKill > 0, "the mercenary has three kills with a worth", mob and mob.kills) then return end
    P.eq(np.worth("nameplate1"), P.Ids.plain(L["%s/kill"]:format(U.CoinsUnit(U.Round(mob.perKill)))),
      "the mercenary's plate (shown before the switch) has the tooltip's Per kill")
    P.eq(np.worth("nameplate2"), nil, "a mob never looted gets nothing")

    P.step("another mercenary comes into view: its plate gets the worth too")
    np.show("nameplate3", MERC)
    P.eq(np.worth("nameplate3"), np.worth("nameplate1"), "a new mercenary's plate shows the same worth")
    P.look("Settings > Bags and loot > Farming, nameplate worth on")

    P.step("the switch off takes every text away")
    if P.settingsReach(sw) then P.click(sw) end
    P.eq(P.db().settings.plateWorth, nil, "the switch is saved off")
    P.expect(np.worth("nameplate1") == nil and np.worth("nameplate3") == nil, "no text on the plates", tostring(np.worth("nameplate1")))
    np.show("nameplate4", MERC)
    P.eq(np.worth("nameplate4"), nil, "off, a new plate gets nothing")
  end,
}

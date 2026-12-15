-- Valuable drop cards (FAL-377): looting a drop worth the amount set in Settings > Chat & alerts (10g by default) pops a
-- card with the item, its count, what it is worth and the mob it came from; cheaper loot pops none. The amount and the
-- switch are in Settings > Chat & alerts > Drops. In a group the loot window also clears what another player won: that
-- loot is no card and no Farming record (FAL-553); alone every cleared slot is recorded.
local RUNECLOTH, RUBY = 14047, 7910
local MERC = "Venture Co. Mercenary"

-- What the client says while the player loots a corpse (as the Farming journey): the zone, the loot window, the target.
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
    GetLootSlotLink = function(i) return win.link(win.items[i][1]) end
    GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
    IsInGroup = function() return win.group == true end
  end)
  win.link = function(id) return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
  -- who: nil alone (the window clears the slots, the player's own line follows); "other" in a group another player wins
  -- the slots and the window clears them with a "Bob receives loot" line; "me" in a group the player wins them
  return function(n, items, who)
    local someoneElse = who == "other"
    win.group = who ~= nil
    win.zone, win.mob, win.items = "Stranglethorn Vale", MERC, items
    win.guid = "Creature-0-0-0-0-2977-" .. n
    P.event("LOOT_READY")
    for i, it in ipairs(items) do
      P.event("LOOT_SLOT_CLEARED", i)
      if someoneElse then
        P.event("CHAT_MSG_LOOT", "Bob receives loot: " .. win.link(it[1]) .. (it[2] > 1 and ("x" .. it[2]) or "") .. ".")
      else
        local line = it[2] > 1 and (LOOT_ITEM_SELF_MULTIPLE or "You receive loot: %sx%d."):format(win.link(it[1]), it[2])
          or (LOOT_ITEM_SELF or "You receive loot: %s."):format(win.link(it[1]))
        P.event("CHAT_MSG_LOOT", line)
      end
    end
    P.event("LOOT_CLOSED")
    P.wait(1)
  end
end

-- The cards on screen as text: "Valuable drop: Star Ruby x3 / Worth ...", plain.
local function cards(P)
  local out = {}
  for _, f in ipairs(P.A.UI.AlertCard.Shown()) do
    out[#out + 1] = { f = f, title = P.Ids.plain(f.title:GetText() or ""), detail = P.Ids.plain(f.detail:GetText() or "") }
  end
  return out
end
local function closeAll(P)
  for _, c in ipairs(cards(P)) do P.click(c.f) end
end

return {
  name = "fal-377-drop-card",
  title = "A player loots a valuable drop and gets a card with what it is worth, lowers the amount in Settings, and turns the card off",
  covers = { "fal-377-drop-card", "fal-553-group-loot-farming" },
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
    local price = A.Farming.Pricer(A.DB.Get(), time())
    local ruby, cloth = price(RUBY), price(RUNECLOTH)
    if not P.expect(3 * ruby >= 100000 and ruby < 100000 and ruby >= 10000 and 2 * cloth < 10000,
      "three Star Rubies are worth 10g or more, one 1g to 10g, two Runecloth under 1g", ruby .. " / " .. cloth) then return end

    P.step("two Runecloth from a mercenary: under 10g, no card")
    loot(1, { { RUNECLOTH, 2 } })
    P.eq(#cards(P), 0, "cheap loot pops no card")

    P.step("three Star Rubies: a card with the item, its count, its worth and the mob")
    loot(2, { { RUBY, 3 } })
    local list = cards(P)
    if not P.expect(#list == 1, "one card for the rubies: " .. #list) then return end
    P.eq(list[1].title, "Valuable drop: " .. C_Item.GetItemNameByID(RUBY) .. " x3", "the title names the drop and its count")
    P.eq(list[1].detail, P.Ids.plain(("Worth %s · from %s"):format(U.Coins(3 * ruby), MERC)), "the line under it: its worth and the mob")
    closeAll(P)

    local function looted(id) local n = 0 for _, r in ipairs(P.db().loot) do if r.itemID == id then n = n + r.qty end end return n end
    P.eq(looted(RUBY), 3, "alone, the three rubies are in Farming's loot")

    P.step("in a group, three Star Rubies another player wins: no card, no Farming loot")
    loot(3, { { RUBY, 3 } }, "other")
    P.eq(#cards(P), 0, "a slot with no loot line of the player's pops no card")
    P.eq(looted(RUBY), 3, "the rubies another player won are not Farming loot")

    P.step("in a group, the player wins three Star Rubies: a card and one Farming record")
    loot(6, { { RUBY, 3 } }, "me")
    P.eq(#cards(P), 1, "the player's own loot line pops the card")
    P.eq(looted(RUBY), 6, "the rubies the player won are Farming loot, once")
    closeAll(P)

    P.step("Settings > Chat & alerts > Drops: the amount set to 1g lets one ruby through")
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.chat)
    P.settingsTab("alerts")
    P.see(L["Card when you loot a valuable drop"], "the drop card switch")
    P.choose(page.keys.alertDropMin.control, P.Ids.plain(U.CoinsShort(10000)))
    P.eq(P.db().settings.alertDropMin, 10000, "1g is saved")
    loot(4, { { RUBY, 1 }, { RUNECLOTH, 2 } })
    list = cards(P)
    P.expect(#list == 1 and list[1].detail == P.Ids.plain(("Worth %s · from %s"):format(U.Coins(ruby), MERC)),
      "one ruby now pops a card, the cloth still none", list[1] and list[1].detail)
    closeAll(P)

    P.step("the switch off: three rubies pop no card")
    P.click(P.find({ text = L["Card when you loot a valuable drop"], within = page.scroll }).f)
    P.eq(P.db().settings.alertDrop, false, "the switch is saved off")
    P.expect(not page.keys.alertDropMin.control:IsEnabled(), "the amount is greyed out while the switch is off")
    loot(5, { { RUBY, 3 } })
    P.eq(#cards(P), 0, "no card with the switch off")
    P.look("Settings > Chat & alerts > Drops")
  end,
}

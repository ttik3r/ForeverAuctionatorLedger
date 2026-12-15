-- Mob tooltips (FAL-494, FAL-377, FAL-545): hovering a mob you looted shows what a kill gave on average, its best drops and
-- what skinning it gave (the Skinning line is On like the others, and waits for Shift when the player sets it so). Players
-- and mobs you never looted get no lines, and each line has its mode under Settings > Tooltips > Mob and node tooltips.
local DUST, ESSENCE, LEATHER = 10940, 10998, 2318
local SKINNING = 8613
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
    GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
    GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
  end)
  return function(w)
    win.zone, win.mob, win.items = w.zone, w.mob, w.items
    win.guid = "Creature-0-0-0-0-" .. w.id .. "-" .. w.n
    if w.cast then P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", w.cast) end
    P.event("LOOT_READY")
    for i = 1, #w.items do P.event("LOOT_SLOT_CLEARED", i) end
    P.event("LOOT_CLOSED")
    P.wait(w.after or 1)
  end
end

-- The unit under the mouse, and the game filling its tooltip: SetUnit clears the tooltip and runs the unit post calls
-- (the toolkit mock dispatches none), as the client does when a modifier re-sets it too.
local over = { name = nil, player = false }
local post
local function hoverMob(P, name, opts)
  opts = opts or {}
  P.press(opts.shift and "hold Shift" or "release Shift", P.PG.setMods, opts.shift and true or false, false, false)
  P.game("the game shows the tooltip of the unit under the mouse", function()
    local tip = GameTooltip
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      local posts = {}
      TooltipDataProcessor = { AddTooltipPostCall = function(kind, fn) posts[kind] = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0, Unit = 2 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
      post = posts[2]
      tip.IsForbidden = function() return false end
      local realName, setUnit = UnitName, tip.SetUnit
      UnitName = function(unit) if unit == "mouseover" then return over.name end return realName(unit) end
      UnitIsPlayer = function(unit) return unit == "player" or (unit == "mouseover" and over.player) end
      tip.SetUnit = function(self, unit)
        P.PG.fire(self, "OnTooltipCleared")
        setUnit(self, unit)
        if post then post(self, {}) end
        self:Show()
      end
    end
    over.name, over.player = name, opts.player or false
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    tip:SetUnit("mouseover")
  end)
end

local function rows(P)
  local out = {}
  for _, ln in ipairs(GameTooltip._lines or {}) do
    out[#out + 1] = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
  end
  return out
end
local function rowWith(P, text)
  for _, r in ipairs(rows(P)) do if r:find(text, 1, true) then return r end end
end

-- Is the frame on screen where a click can reach it (not scrolled out of the page)?
local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end
local function reach(P, page, f)
  if onScreen(P, f) then return true end
  local scroll = page.scroll
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = scroll:GetVerticalScroll()
      P.wheel(scroll, delta)
      if onScreen(P, f) then return true end
      if scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view")
  return false
end

return {
  name = "fal-494-mob-tooltip",
  title = "A player hovers a mob they farmed and reads what a kill is worth, its best drops and what skinning gave, sets Skinning to wait for Shift, and turns the lines off",
  covers = { "fal-494-mob-tooltip" },
  features = { "What gets counted" },
  boot = { pro = false, data = "empty" },
  run = function(P)
    local A = P.A
    local U = A.Util
    P.step("first login: the player skips the setup")
    P.wait(3.5)
    P.click("Skip setup")
    P.escape()
    local loot = lootClient(P)

    P.step("the player kills four mercenaries and skins one of them")
    local kills = { { DUST, 2 }, { DUST, 2 }, { DUST, 1 }, { ESSENCE, 1 } }
    for i, drop in ipairs(kills) do
      loot { zone = "Stranglethorn Vale", mob = MERC, id = 2977, n = i, items = { drop }, after = 3 }
    end
    loot { zone = "Stranglethorn Vale", mob = MERC, id = 2977, n = 4, cast = SKINNING, items = { { LEATHER, 2 } }, after = 40 }

    P.step("hovering the mercenary shows what a kill gave and its best drops, a frame after the hover asked for them")
    hoverMob(P, MERC)
    P.wait(0.2)
    local mob = A.Farming.OwnMob(A.DB.Get(), MERC, time())
    if not P.expect(mob and mob.kills == 4 and mob.skinned == 1, "the mercenary has four kills, one skinned", mob and (mob.kills .. " kills")) then return end
    local function money(c) return P.Ids.plain(U.CoinsShort(U.Round(c))) end
    local per = rowWith(P, "Per kill")
    P.expect(per and per:find(money(mob.perKill), 1, true) and per:find("(4 kills)", 1, true),
      "a Per kill row with the average and the kills", per or P.tooltip())
    local dust = rowWith(P, C_Item.GetItemNameByID(DUST))
    P.expect(dust and dust:find("75%", 1, true) and dust:find(money(mob.looted[DUST].value / 4), 1, true),
      "the dust dropped on 3 of 4 kills, its share of a kill right", dust or P.tooltip())
    P.expect(rowWith(P, C_Item.GetItemNameByID(ESSENCE)), "the essence is one of the best drops", P.tooltip())
    P.step("with no key held the Skinning line is there too: what skinning a corpse gave and the best skins")
    local skin = rowWith(P, "Skinning")
    P.expect(skin and skin:find("(1 skinned)", 1, true) and skin:find(money(mob.skins[LEATHER].value / mob.skinned), 1, true),
      "a Skinning row with the value of a skinned corpse and the corpses skinned", skin or P.tooltip())
    local leather = rowWith(P, C_Item.GetItemNameByID(LEATHER))
    P.expect(leather and leather:find("100%", 1, true), "the leather came from every skinned corpse", leather or P.tooltip())
    P.expect(not rowWith(P, "Hold Shift for more"), "nothing waits for Shift: there is no more to show", P.tooltip())

    P.step("a player of the same name, and a mob never looted, get no Ledger lines")
    hoverMob(P, MERC, { shift = true, player = true })
    P.expect(not rowWith(P, "Ledger"), "no Ledger block on a player", P.tooltip())
    hoverMob(P, "Defias Bandit", { shift = true })
    P.expect(not rowWith(P, "Ledger"), "no Ledger block on a mob never looted", P.tooltip())

    P.step("Settings > Tooltips has the mob lines under Mob and node tooltips; Skinning set to Shift waits for the key")
    P.game("the mouse leaves the mob", function() GameTooltip:Hide() end)
    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.tooltips)
    P.expect(page.tipLines.mobWorth and page.tipLines.mobMore and page.tipLines.mobSkin, "a button for each mob line")
    if not reach(P, page, page.tipLines.mobSkin) then return end
    P.eq(A.Tooltip.Config().lines.mobSkin, "always", "Skinning is On to begin with")
    P.click(page.tipLines.mobSkin)
    P.eq(A.Tooltip.Config().lines.mobSkin, "shift", "a click moves Skinning to Shift")
    hoverMob(P, MERC)
    P.expect(not rowWith(P, "Skinning"), "Skinning waits for Shift", P.tooltip())
    P.expect(rowWith(P, "Hold Shift for more"), "the hint names Shift", P.tooltip())
    hoverMob(P, MERC, { shift = true })
    P.expect(rowWith(P, "Skinning"), "Shift shows Skinning", P.tooltip())
    P.expect(not rowWith(P, "Hold Shift for more"), "nothing waits any more", P.tooltip())
    P.step("Off takes the lines away")
    P.game("the mouse leaves the mob", function() GameTooltip:Hide() end)
    for _, key in ipairs({ "mobWorth", "mobMore", "mobSkin" }) do
      local b = page.tipLines[key]
      if not reach(P, page, b) then return end
      if key == "mobWorth" then P.see("Mob and node tooltips", "the lines sit under a Mob and node tooltips heading") end
      for _ = 1, 5 do
        if A.Tooltip.Config().lines[key] == "off" then break end
        P.click(b)
      end
      P.eq(A.Tooltip.Config().lines[key], "off", key .. " goes Off")
    end
    hoverMob(P, MERC, { shift = true })
    P.expect(not rowWith(P, "Ledger"), "both lines Off: the mercenary has no Ledger block", P.tooltip())
  end,
}

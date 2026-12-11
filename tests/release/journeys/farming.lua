-- The Farming tab (FAL-285): Gathering by zone and subzone, Mobs & Drops, the Drop finder and recipe drops, read off
-- the loot the client reports.
local SPELL_HERB = 2366 -- Herb Gathering
local DREAMFOIL, SANSAM, DUST, ESSENCE = 13463, 13464, 10940, 10998
local VILEBRANCH = "Vilebranch Hideskinner" -- killed for Warlord's Halberd's plans, a recipe the game's data says it can drop
local HALBERD = 15760

local function plainOf(P, s) return P.Ids.plain(s or "") end

-- What the client says while the player loots: the zone, the loot window's slots and, for a corpse, the target.
local function lootClient(P)
  local win = { items = {} }
  P.game("the client reports the zone, the loot window and the target the player has", function()
    local real = { UnitExists = UnitExists, UnitIsDead = UnitIsDead, UnitName = UnitName, UnitGUID = UnitGUID }
    GetRealZoneText = function() return win.zone end
    GetSubZoneText = function() return win.sub end
    IsInInstance = function() return false end
    UnitLevel = function(unit) if unit == "target" and win.mob then return win.level end end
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
  -- The player (casts, then) opens the loot window and takes every slot.
  return function(w)
    win.zone, win.sub, win.mob, win.level, win.items = w.zone, w.sub or "", w.mob, w.level, w.items
    win.guid = (w.mob and "Creature-0-0-0-0-" or "GameObject-0-0-0-0-") .. (w.id or 1) .. "-" .. (w.n or 1)
    if w.cast then P.event("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", w.cast) end
    P.event("LOOT_READY")
    for i = 1, #w.items do P.event("LOOT_SLOT_CLEARED", i) end
    P.event("LOOT_CLOSED")
    P.wait(w.after or 1)
  end
end

-- The drawn rows of a list as one plain line each, top to bottom.
local function rowsOf(P, list)
  local out = {}
  list.scrollBox:ForEachFrame(function(row)
    if row.data and row:IsVisible() then
      local parts = {}
      for _, c in ipairs(row.cells or {}) do if c.fs and c.fs:IsVisible() then parts[#parts + 1] = plainOf(P, c.fs:GetText()) end end
      out[#out + 1] = { top = row:GetTop(), text = table.concat(parts, " "), frame = row, data = row.data }
    end
  end)
  table.sort(out, function(a, b) return a.top > b.top end)
  return out
end

local function rowWith(P, list, text)
  for _, r in ipairs(rowsOf(P, list)) do if r.text:find(text, 1, true) then return r end end
end

-- Every line of text on the page fits its box, and nothing drawn leaves the window. A list row that has a tooltip may
-- abbreviate its names, as the layout sweep allows (tests/layout_scan.lua), so only the text outside the rows counts.
local function fits(P, label)
  local page, win = P.view().pages.farming, P.window()
  local wl, wb, ww, wh = win:GetRect()
  local wr, wt = wl + ww, wb + wh
  local function walk(f)
    for _, r in ipairs({ f:GetRegions() }) do
      if r:GetObjectType() == "FontString" and r:IsVisible() and (r:GetText() or "") ~= "" and r:GetWidth() > 0 then
        local row, inRow = r:GetParent(), false
        for _ = 1, 3 do if row and rawget(row, "cells") then inRow = true end; row = row and row:GetParent() end
        local text, lay = plainOf(P, r:GetText()), P.PG.textLayout(r, r:GetWidth())
        P.expect(inRow or not lay.cut, label .. ": \"" .. text .. "\" is cut off", math.floor(r:GetWidth()) .. " px wide")
        local l, b, w, h = r:GetRect()
        P.expect(l >= wl - 0.5 and b >= wb - 0.5 and l + w <= wr + 0.5 and b + h <= wt + 0.5, label .. ": \"" .. text .. "\" is outside the window")
      end
    end
    for _, c in ipairs({ f:GetChildren() }) do if c:IsVisible() then walk(c) end end
  end
  walk(page.frame)
end

-- The layout scan lets a list row with a tooltip abbreviate the names it knows. The sweep learns them from the saved
-- records; the journey lists the zones, subzones and mobs the player looted, and a mob with the "few kills" flag.
local function knowNames(P)
  P.checks.names = P.checks.names or {}
  local names = P.checks.names
  for _, it in pairs(P.PG.data.byId or {}) do if it.name then names[it.name] = true end end
  for _, r in ipairs(P.A.DB.Get().loot) do
    for _, s in ipairs({ r.zone or "", r.subzone or "", r.sourceName or "" }) do names[s] = true end
    if r.sourceName then names[r.sourceName .. " few kills"] = true end
  end
end

return {
  {
    name = "farming-tab",
    title = "/fal farming opens the Farming tab: gold per hour by zone and subzone with items and trips, then mobs ranked by gold per kill and the Drop finder",
    covers = { "fal-285-farming-tab" },
    features = { "What gets counted" },
    boot = { pro = false, size = "840x498", data = "empty" },
    run = function(P)
      local A = P.A
      local U = A.Util
      local function worth(id) return A.Market.HeldValue(tostring(id), time(), A.DB.Get()) end
      local loot = lootClient(P)

      P.step("the player gathers Felwood's herbs on two trips, and kills three kinds of mob")
      loot { zone = "Felwood", sub = "Jadefire Glen", id = 176583, n = 1, cast = SPELL_HERB, items = { { DREAMFOIL, 2 } }, after = 30 }
      loot { zone = "Felwood", sub = "Jadefire Glen", id = 176583, n = 2, cast = SPELL_HERB, items = { { DREAMFOIL, 1 }, { SANSAM, 1 } }, after = 30 }
      loot { zone = "Felwood", sub = "Shatter Scar Vale", id = 176584, n = 3, cast = SPELL_HERB, items = { { SANSAM, 2 } }, after = 1200 }
      loot { zone = "Felwood", sub = "Jadefire Glen", id = 176583, n = 4, cast = SPELL_HERB, items = { { DREAMFOIL, 1 } } }
      local kills = { { DUST, 2 }, { DUST, 2 }, { DUST, 1 }, { ESSENCE, 1 } }
      for i, drop in ipairs(kills) do
        loot { zone = "Stranglethorn Vale", sub = "Booty Bay", mob = "Venture Co. Mercenary", level = 40, id = 2977, n = i, items = { drop }, after = 20 }
      end
      for i = 1, 2 do
        loot { zone = "Westfall", mob = "Defias Bandit", level = 11, id = 116, n = i, items = { { DUST, 1 } }, after = 20 }
      end
      loot { zone = "Azshara", mob = VILEBRANCH, level = 52, id = 8497, n = 1, items = { { ESSENCE, 1 } } }

      P.step("/fal farming opens the Farming page on Gathering")
      P.slash("/fal farming")
      local fp = P.view().pages.farming
      if not P.expect(fp and P.view().page == "farming" and fp.frame:IsVisible(), "/fal farming opens the Farming page") then return end
      for _, s in ipairs({ "Gathering", "Mobs & Drops", "GATHERS", "VALUE GOT", "GOLD PER HOUR", "BEST PLACE", "Items got", "Trips", "What to gather" }) do
        P.see(s, "the Farming page shows \"" .. s .. "\"")
      end
      P.eq(fp.view, "gathering", "the Farming page opens on Gathering")

      P.step("Gathering: the zone shows what the herbs earn an hour")
      local value = 4 * worth(DREAMFOIL) + 3 * worth(SANSAM)
      P.see(plainOf(P, U.CoinsShort(value)), "the Value got tile adds up the herbs at today's prices")
      P.eq(fp.tiles[1].value:GetText(), "4", "the Gathers tile counts the four nodes (herbs gathered by their cast)")
      local zone = rowWith(P, fp.places, "Felwood")
      if not P.expect(zone, "Felwood is listed among the places") then return end
      P.expect(not rowWith(P, fp.places, "Westfall"), "mob loot is not a place: Westfall is not listed")
      local gph = fp:Data().G.places[1].gph
      P.expect(gph > 0, "Felwood earns gold per hour")
      P.expect(zone.text:find(plainOf(P, U.CoinsShort(math.floor(gph + 0.5))), 1, true), "Felwood's row shows its gold per hour", zone.text)
      P.expect(zone.text:find("2 sources", 1, true), "Felwood's row says it has two sources, the subzones", zone.text)

      P.step("a click selects the place, its arrow opens the subzones")
      P.click(zone.frame)
      P.expect(plainOf(P, fp.detailTitle:GetText()) == "Felwood", "the detail names Felwood", fp.detailTitle:GetText())
      P.expect(not rowWith(P, fp.places, "Jadefire Glen"), "a click on the row leaves the subzones closed")
      P.click({ text = "+", within = zone.frame })
      local sub = rowWith(P, fp.places, "Jadefire Glen")
      P.expect(sub and rowWith(P, fp.places, "Shatter Scar Vale"), "the arrow lists Felwood's two subzones, Jadefire Glen and Shatter Scar Vale")
      P.expect(sub and sub.text:find("Herbs", 1, true), "a subzone says what it was gathered from: Herbs", sub and sub.text)
      if sub then P.click(sub.frame) end
      P.expect(plainOf(P, fp.detailTitle:GetText()):find("Jadefire Glen", 1, true), "the detail follows to Jadefire Glen", fp.detailTitle:GetText())

      P.step("the detail lists its items and its two trips")
      P.click(zone.frame)
      local items = rowsOf(P, fp.detailLists.items)
      P.eq(#items, 2, "Items got lists the two herbs")
      P.expect(rowWith(P, fp.detailLists.items, "Dreamfoil") and rowWith(P, fp.detailLists.items, "Golden Sansam"), "Items got names Dreamfoil and Golden Sansam")
      local dream = rowWith(P, fp.detailLists.items, "Dreamfoil")
      P.expect(dream and dream.text:find("4", 1, true), "Dreamfoil was gathered 4 times", dream and dream.text)
      P.click({ text = "Trips" })
      P.eq(#rowsOf(P, fp.detailLists.trips), 2, "Trips lists the two trips, split by the 20-minute break")
      P.click({ text = "What to gather" })
      P.expect(rowWith(P, fp.detailLists.what, "Dreamfoil"), "What to gather lists what was gathered here")
      P.click({ text = "Items got" })
      knowNames(P)
      fits(P, "Gathering")
      P.look("Farming > Gathering")

      P.step("Mobs & Drops ranks the mobs by gold per kill")
      P.click("Mobs & Drops")
      P.expect(fp.view == "mobs", "Mobs & Drops is shown")
      for _, s in ipairs({ "MOBS BY GOLD PER KILL", "DROP FINDER", "RECIPE DROPS" }) do P.see(s, "Mobs & Drops shows " .. s) end
      local mobs = rowsOf(P, fp.mobs)
      P.eq(#mobs, 3, "the three mobs killed are listed")
      local merc, bandit = rowWith(P, fp.mobs, "Venture Co. Mercenary"), rowWith(P, fp.mobs, "Defias Bandit")
      if not P.expect(merc and bandit, "the Mercenary and the Bandit are listed") then return end
      P.expect(merc.top > bandit.top, "the Mercenary, worth more a kill, ranks above the Bandit")
      local perKill = (5 * worth(DUST) + worth(ESSENCE)) / 4
      P.expect(merc.text:find(plainOf(P, U.CoinsShort(math.floor(perKill + 0.5))), 1, true), "the Mercenary's row shows its gold per kill", merc.text)
      P.expect(merc.text:find("4", 1, true) and merc.text:find("40", 1, true), "the row shows 4 kills and level 40", merc.text)
      P.expect(bandit.text:find("Westfall", 1, true), "the Bandit's row shows its zone, Westfall", bandit.text)

      P.step("the Drop finder names the mobs that dropped an item, and how often")
      P.type(fp.searchBox.edit, "strange dust")
      P.wait(0.5)
      local finds = rowsOf(P, fp.finds)
      P.eq(#finds, 2, "two mobs dropped Strange Dust")
      local first, second = finds[1] and finds[1].text or "", finds[2] and finds[2].text or ""
      P.expect(first:find("Defias Bandit", 1, true) and first:find("2 of 2 kills", 1, true) and first:find("100%", 1, true),
        "the best rate comes first: the Bandit dropped it on 2 of 2 kills, 100%", first)
      P.expect(second:find("Venture Co. Mercenary", 1, true) and second:find("3 of 4 kills", 1, true) and second:find("75%", 1, true),
        "then the Mercenary: Strange Dust on 3 of its 4 kills, 75%", second)
      P.type(fp.searchBox.edit, "no such thing")
      P.wait(0.5)
      P.eq(#rowsOf(P, fp.finds), 0, "an item no mob dropped lists no mob")
      P.see("No kills recorded that dropped", "the finder says nothing was dropped")
      P.type(fp.searchBox.edit, "strange dust")
      P.wait(0.5)

      P.step("the recipes the killed mobs can drop")
      local recipe = rowWith(P, fp.recipes, C_Item.GetItemNameByID(HALBERD))
      P.expect(recipe and recipe.text:find(VILEBRANCH, 1, true), "the recipe list names the Hideskinner, which dropped no recipe yet", recipe and recipe.text)
      P.expect(recipe and recipe.text:find("5.0%", 1, true), "it shows the original game's drop chance", recipe and recipe.text)
      fits(P, "Mobs & Drops")
      P.look("Farming > Mobs & Drops")
    end,
  },
}

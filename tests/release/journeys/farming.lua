-- The Farming tab (FAL-285, FAL-390): Gathering by zone and subzone, then Mobs & Drops (the mobs by gold per hour, their
-- loot and runs, who dropped an item, Find loot and the Classic drop data), read off the loot the client reports.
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
-- records; the journey lists the zones, subzones and mobs the player looted.
local function knowNames(P)
  P.checks.names = P.checks.names or {}
  local names = P.checks.names
  for _, it in pairs(P.PG.data.byId or {}) do if it.name then names[it.name] = true end end
  for _, r in ipairs(P.A.DB.Get().loot) do
    for _, s in ipairs({ r.zone or "", r.subzone or "", r.sourceName or "" }) do names[s] = true end
  end
end

return {
  {
    name = "farming-tab",
    title = "/fal farming opens the Farming tab: gold per hour by zone and subzone with items and trips, then mobs ranked by gold per hour, their loot, and Find loot with the Classic drop data",
    covers = { "fal-285-farming-tab", "fal-390-mobs-loot", "fal-429-world-drop-plural", "fal-377-place-keys", "farming-item-drops-sort" },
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
      -- The tile captions and panel titles are sentence case since FAL-459/FAL-460; the detail's figures stay capitals.
      for _, s in ipairs({ "Gathering", "Mobs & Drops", "Gathers", "Value got", "Gold per hour", "Best place", "Items got", "Trips", "What to gather" }) do
        P.see(s, "the Farming page shows \"" .. s .. "\"")
      end
      for i, caption in ipairs({ "Gathers", "Value got", "Gold per hour", "Best place" }) do
        P.eq(plainOf(P, fp.tiles[i].label:GetText()), caption, "the Gathering tile " .. i .. " is captioned " .. caption)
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

      P.step("after the click, the arrow keys and Enter walk the places")
      local function key(k) P.press("press " .. k, fp.frame:GetScript("OnKeyDown"), fp.frame, k) end
      local function title() return plainOf(P, fp.detailTitle:GetText()) end
      key("LEFT")
      P.eq(title(), "Felwood", "Left goes from the subzone back to Felwood")
      P.expect(rowWith(P, fp.places, "Jadefire Glen"), "its subzones stay listed")
      key("LEFT")
      P.expect(not rowWith(P, fp.places, "Jadefire Glen"), "Left again closes Felwood")
      key("RIGHT")
      P.expect(rowWith(P, fp.places, "Jadefire Glen"), "Right opens it")
      key("DOWN")
      local first = fp.places.rows[2] and fp.places.rows[2].place.subzone
      P.expect(first and title():find(first, 1, true), "Down selects its first subzone", title())
      key("UP")
      P.eq(title(), "Felwood", "Up goes back to Felwood")
      key("ENTER")
      P.expect(not rowWith(P, fp.places, "Jadefire Glen"), "Enter closes it")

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

      P.step("Mobs & Drops ranks the mobs by gold per hour")
      P.click("Mobs & Drops")
      P.expect(fp.view == "mobs", "Mobs & Drops is shown")
      for _, s in ipairs({ "Looted", "Coin", "Gold per hour", "Best mob", "Where to farm", "Find loot", "Open world" }) do
        P.see(s, "Mobs & Drops shows " .. s)
      end
      for i, caption in ipairs({ "Looted", "Coin", "Gold per hour", "Best mob" }) do
        P.eq(plainOf(P, fp.mobTiles[i].label:GetText()), caption, "the Mobs & Drops tile " .. i .. " is captioned " .. caption)
      end
      P.see("needs 20+ kills", "no mob has 20 kills, so the Best mob tile says what it needs")
      local mobs = rowsOf(P, fp.mobs)
      P.eq(#mobs, 3, "the three mobs killed are listed")
      local merc, bandit = rowWith(P, fp.mobs, "Venture Co. Mercenary"), rowWith(P, fp.mobs, "Defias Bandit")
      if not P.expect(merc and bandit, "the Mercenary and the Bandit are listed") then return end
      P.expect(merc.top > bandit.top, "the Mercenary, worth more an hour, ranks above the Bandit")
      local mercM
      for _, m in ipairs((fp:MobList())) do if m.name == "Venture Co. Mercenary" then mercM = m end end
      -- four kills about 20 s apart are one run: the time between the first and last, plus the minute counted for the first
      local mercValue = 5 * worth(DUST) + worth(ESSENCE)
      P.expect(mercM and mercM.value == mercValue and mercM.secs >= 120 and mercM.secs < 150,
        "the Mercenary's one run takes about 2 minutes and holds its loot's worth", mercM and (mercM.value .. " in " .. mercM.secs .. " s"))
      local mercGph = mercM and mercValue * 3600 / mercM.secs or 0
      local mercMoney = plainOf(P, U.CoinsShort(math.floor(mercGph + 0.5)))
      P.expect(merc.text:find(mercMoney, 1, true), "the Mercenary's row shows its gold per hour", merc.text)
      P.expect(merc.text:find(" few 4 2 min ", 1, true), "the row shows 4 kills, flagged \"few\" in the Kills column, over 2 min", merc.text)
      local mercName = plainOf(P, merc.frame.cells[1].fs:GetText())
      P.eq(mercName, "Venture Co. Mercenary", "the Mob cell holds the name alone, so a long name never cuts the flag off")

      P.step("a mob row opens the mob: its zone, figures, loot and runs")
      P.click(bandit.frame)
      local title = plainOf(P, fp.mobHead.title:GetText())
      P.expect(title:find("Defias Bandit", 1, true) and title:find("Westfall", 1, true), "the detail names the Bandit and its zone, Westfall", title)
      P.eq(plainOf(P, fp.mobHead.stats[1].label:GetText()), "KILLS", "the first figure is the kills")
      P.expect(plainOf(P, fp.mobHead.stats[1].value:GetText()):find("^2"), "the Bandit was killed twice", fp.mobHead.stats[1].value:GetText())
      local dustName = C_Item.GetItemNameByID(DUST)
      P.eq(#rowsOf(P, fp.mobLoot), 1, "the Bandit's Loot lists its one item")
      local bDust = rowWith(P, fp.mobLoot, dustName)
      P.expect(bDust and bDust.text:find("100%", 1, true), "the Bandit dropped Strange Dust on every kill, 100%", bDust and bDust.text)
      P.click(merc.frame)
      P.expect(plainOf(P, fp.mobHead.title:GetText()):find("Stranglethorn Vale", 1, true), "the Mercenary's detail names Stranglethorn Vale", fp.mobHead.title:GetText())
      local mDust, mEss = rowWith(P, fp.mobLoot, dustName), rowWith(P, fp.mobLoot, C_Item.GetItemNameByID(ESSENCE))
      P.expect(mDust and mDust.text:find("75%", 1, true), "the Mercenary dropped Strange Dust on 3 of its 4 kills, 75%", mDust and mDust.text)
      P.expect(mEss and mEss.text:find("25%", 1, true), "and an essence on 1 of 4, 25%", mEss and mEss.text)
      P.click(fp.mobTabs.runs)
      local runs = rowsOf(P, fp.runs)
      P.eq(#runs, 1, "Runs lists the Mercenary's one run")
      P.expect(runs[1] and runs[1].text:find(mercMoney, 1, true), "the run shows its gold per hour", runs[1] and runs[1].text)
      P.click(fp.mobTabs.loot)

      P.step("an item of the loot names the mobs that dropped it, and how often")
      mDust = rowWith(P, fp.mobLoot, dustName)
      if mDust then P.click(mDust.frame) end
      P.expect(plainOf(P, fp.mobHead.title:GetText()) == dustName, "the detail names Strange Dust", fp.mobHead.title:GetText())
      local who = {}
      for _, r in ipairs(rowsOf(P, fp.itemDrops)) do if r.data.mob then who[#who + 1] = r end end
      P.eq(#who, 2, "two mobs dropped Strange Dust")
      local first, second = who[1] and who[1].text or "", who[2] and who[2].text or ""
      P.expect(first:find("Defias Bandit", 1, true) and first:find("2 of 2", 1, true) and first:find("100%", 1, true),
        "the best rate comes first: the Bandit dropped it on 2 of 2 kills, 100%", first)
      P.expect(second:find("Venture Co. Mercenary", 1, true) and second:find("3 of 4", 1, true) and second:find("75%", 1, true),
        "then the Mercenary: Strange Dust on 3 of its 4 kills, 75%", second)

      P.step("a click on the Rate header sorts who dropped it the other way")
      local rateHead
      for i, c in ipairs(fp.itemDrops.columns) do if c.key == "rate" then rateHead = fp.itemDrops.headers[i] end end
      if not P.expect(rateHead and rateHead:IsVisible(), "the item's drop list has a Rate header") then return end
      P.click(rateHead)
      who = {}
      for _, r in ipairs(rowsOf(P, fp.itemDrops)) do if r.data.mob then who[#who + 1] = r end end
      P.expect(#who == 2 and who[1].text:find("Venture Co. Mercenary", 1, true) and who[2].text:find("Defias Bandit", 1, true),
        "the lower rate comes first now: the Mercenary, then the Bandit", who[1] and who[1].text)
      if who[1] then P.click(who[1].frame) end
      P.expect(fp.pick and fp.pick.kind == "mob" and fp.pick.name == "Venture Co. Mercenary", "the Mercenary's row opens the Mercenary")

      P.step("Find loot searches what was looted, then the Classic data for what never was")
      P.type(fp.searchBox.edit, "strange dust")
      P.wait(0.5)
      local found = {}
      for _, r in ipairs(rowsOf(P, fp.loot)) do if r.data.itemID and not r.data.classic then found[#found + 1] = r end end
      P.eq(#found, 1, "the search lists the one looted item it matches")
      P.expect(found[1] and found[1].text:find(dustName .. " 7", 1, true), "Strange Dust, looted 7 times off both mobs", found[1] and found[1].text)
      P.type(fp.searchBox.edit, "no such thing")
      P.wait(0.5)
      P.eq(#rowsOf(P, fp.loot), 0, "an item nobody looted and the Classic data does not know lists nothing")
      P.see("No loot matches \"no such thing\".", "Find loot says nothing matches")
      P.type(fp.searchBox.edit, "staff of jordan")
      P.wait(0.5)
      P.see("NOT LOOTED YET - CLASSIC DATA", "a never-looted item sits under the Classic header")
      local staff = rowWith(P, fp.loot, "Staff of Jordan")
      if P.expect(staff and staff.data.classic, "the Classic data lists Staff of Jordan", staff and staff.text) then P.click(staff.frame) end
      P.expect(plainOf(P, fp.mobHead.title:GetText()) == "Staff of Jordan", "the detail names Staff of Jordan", fp.mobHead.title:GetText())
      P.eq(plainOf(P, fp.mobHead.stats[1].value:GetText()), "never", "it was never looted")
      P.see("CLASSIC DROP DATA", "the detail shows the Classic drop data")
      local world = rowWith(P, fp.itemDrops, "World drop: ")
      P.expect(world and world.text:find("^World drop: %d+ mobs, level %d+%-%d+$"), "Staff of Jordan is a world drop: its mob count and levels", world and world.text)
      P.type(fp.searchBox.edit, "adept's gloves")
      P.wait(0.5)
      local gloves
      for _, r in ipairs(rowsOf(P, fp.loot)) do if r.data.itemID == 4768 then gloves = r end end
      if P.expect(gloves, "Find loot lists Adept's Gloves") then P.click(gloves.frame) end
      world = rowWith(P, fp.itemDrops, "World drop: ")
      P.expect(world and world.text:find("^World drop: 1 mob, level %d+%-%d+$"), "Adept's Gloves is a world drop of one mob: the count reads in the singular",
        world and world.text)
      P.type(fp.searchBox.edit, "")
      P.wait(0.5)

      P.step("a mob's loot lists the recipes it can drop")
      local vile = rowWith(P, fp.mobs, VILEBRANCH)
      if P.expect(vile, "the Hideskinner is listed") then P.click(vile.frame) end
      P.see("CAN ALSO DROP (CLASSIC DATA)", "the Hideskinner's loot has the recipes it can drop under their own header")
      local recipe = rowWith(P, fp.mobLoot, C_Item.GetItemNameByID(HALBERD))
      P.expect(recipe and recipe.data.classic, "the loot names Warlord's Halberd's plans, which the Hideskinner dropped none of yet", recipe and recipe.text)
      P.expect(recipe and recipe.text:find("4.96%", 1, true), "it shows the original game's drop chance at two decimals", recipe and recipe.text)
      fits(P, "Mobs & Drops")
      P.look("Farming > Mobs & Drops")
    end,
  },
}

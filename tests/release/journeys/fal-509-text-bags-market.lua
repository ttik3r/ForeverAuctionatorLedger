-- FAL-509: shorter text on Bags, Market and Farming. A player reads the Bags summary and a bag row's hover, the Market
-- empty-list notes, the Filters help, the range prompt's error, the chart's range note and a column tip, and the
-- Farming headings and tips, and meets the short wording.
local LINEN = 2589
local VILEBRANCH, HALBERD, ESSENCE = "Vilebranch Hideskinner", 15760, 10998

-- The client says what the player loots (the farming journey's helper): one mob's kill with one item.
local function lootClient(P)
  local win = {}
  P.game("the client reports the zone, the loot window and the target the player has", function()
    local real = { UnitExists = UnitExists, UnitIsDead = UnitIsDead, UnitName = UnitName, UnitGUID = UnitGUID }
    GetRealZoneText = function() return win.zone end
    GetSubZoneText = function() return "" end
    IsInInstance = function() return false end
    UnitLevel = function(unit) if unit == "target" and win.mob then return win.level end end
    UnitExists = function(unit) return (unit == "target" and win.mob ~= nil) or real.UnitExists(unit) end
    UnitIsDead = function(unit) if unit == "target" then return win.mob ~= nil end return real.UnitIsDead(unit) end
    UnitName = function(unit) if unit == "target" and win.mob then return win.mob end return real.UnitName(unit) end
    UnitGUID = function(unit) if unit == "target" and win.mob then return win.guid end return real.UnitGUID(unit) end
    GetNumLootItems = function() return 1 end
    GetLootSlotType = function() return 1 end
    GetLootSourceInfo = function() return win.guid, 1 end
    GetLootSlotLink = function() return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(win.id, C_Item.GetItemNameByID(win.id)) end
    GetLootSlotInfo = function() return nil, C_Item.GetItemNameByID(win.id), 1 end
  end)
  return function(zone, mob, level, npc, item)
    win.zone, win.mob, win.level, win.id = zone, mob, level, item
    win.guid = "Creature-0-0-0-0-" .. npc .. "-1"
    P.event("LOOT_READY")
    P.event("LOOT_SLOT_CLEARED", 1)
    P.event("LOOT_CLOSED")
    P.wait(1)
  end
end

local function popups(P)
  local shown, real = {}, StaticPopup_Show
  StaticPopup_Show = function(which, text1, text2, data) shown[#shown + 1] = { which = which, text1 = text1, data = data } end
  local pop = { shown = shown }
  function pop.accept(which, text)
    local s = shown[#shown]
    if not P.expect(s and s.which == which, "the popup " .. which .. " was not asked (last: " .. tostring(s and s.which) .. ")") then return false end
    local box = { GetText = function() return text end }
    P.press("press Accept on " .. which .. ' with "' .. text .. '"', function()
      StaticPopupDialogs[which].OnAccept({ editBox = box, EditBox = box, GetEditBox = function() return box end }, s.data)
    end)
    return true
  end
  function pop.restore() StaticPopup_Show = real end
  return pop
end

local function headerOf(mv)
  local r = mv.results.rows and mv.results.rows[1]
  return r and r.kind == "header" and r.text or nil
end

local function note(mv)
  local r = mv.results.rows and mv.results.rows[2]
  return r and r.kind == "note" and r.text or nil
end

local function rowsOf(P, list)
  local out = {}
  list.scrollBox:ForEachFrame(function(row)
    if row.data and row:IsVisible() then
      local parts = {}
      for _, c in ipairs(row.cells or {}) do if c.fs and c.fs:IsVisible() then parts[#parts + 1] = P.Ids.plain(c.fs:GetText() or "") end end
      out[#out + 1] = { top = row:GetTop(), text = table.concat(parts, " "), frame = row, data = row.data }
    end
  end)
  table.sort(out, function(a, b) return a.top > b.top end)
  return out
end

local function tipHas(P, tip, text, why)
  P.expect(tip and tip:find(text, 1, true), why or ("the tooltip says " .. text), tip)
end

local function tipLacks(P, tip, text, why)
  P.expect(not (tip and tip:find(text, 1, true)), why or ("the tooltip no longer says " .. text), tip)
end

return {
  name = "fal-509-text-bags-market",
  title = "A player reads the short wording on Bags, Market and Farming",
  covers = { "fal-509-text-bags-market" },
  features = { "Selling", "How it works" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local pop = popups(P)
    local loot = lootClient(P)

    P.step("Bags: the summary and a bag row's hover")
    P.open("bags")
    P.wait(4)
    P.see("best way per item", "the summary line says it in four words")
    P.notSee("at the best way each", "the long wording is gone")
    local bc = P.view().pages.bags.columns

    P.step("the Auction House panel's Bags list: a bag row's hover")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    local function rowOf(pred)
      for _, r in ipairs(panel.bags.rows) do
        if r:IsVisible() and r.e and r.e.it and pred(r.e.it) then return r end
      end
    end
    local row = rowOf(function(it) return not it.kept and not it.held end)
    if P.expect(row, "the panel's Bags list has an item to sell") then
      local tip = P.hover(row)
      tipHas(P, tip, "Click post it", "the row's click hint says post it")
      tipLacks(P, tip, "put it up for sale in Auctionator")
      P.unhover()
    end
    P.slash("/fal target " .. LINEN .. " 100000")
    P.wait(1)
    for _ = 1, 25 do P.wheel(panel.bags.frame, -1) end
    row = rowOf(function(it) return it.itemID == LINEN and (it.held or it.kept) end)
    if P.expect(row, "Linen Cloth is held for its Target") then
      local tip = P.hover(row)
      tipHas(P, tip, "Held for Target x", "the held row says Held for Target")
      tipLacks(P, tip, "Held for Targets")
      P.unhover()
    end
    P.slash("/fal target " .. LINEN .. " clear")
    P.ah(false)
    P.open("bags")
    bc = P.view().pages.bags.columns

    P.step("Bags > Stash: an alt's bank not read yet")
    local me = A.Util.Char()
    local alt = "Goldbank-" .. me:match("^.-%-(.+)$")
    P.game("an alt's bags are saved, its bank and mailbox never read", function()
      P.db().inv[alt] = { bags = { [LINEN] = 30 }, t = { bags = time() - 300 } }
      A.Inventory.rev = A.Inventory.rev + 1
      A.Data.Changed()
    end)
    P.click(bc.viewButtons.stash)
    P.choose(bc.dropdown.frame, "Goldbank")
    P.eq(P.Ids.plain(bc.cols[2].empty:GetText()), "Open Goldbank's bank once", "the empty bank column is one short line")
    P.eq(P.Ids.plain(bc.cols[3].empty:GetText()), "Open Goldbank's mailbox once", "so is the empty mailbox column")
    P.notSee("has not been read yet")
    P.look("bags stash with an unread bank")

    P.step("Market: the Filters help reads short")
    P.open("market")
    local mv = P.view().pages.market
    P.click(mv.buttons.filters)
    local tip = P.hover(mv.buttons.owned)
    tipHas(P, tip, "Held in bags, bank, mail or on the AH, any character.", "Owned says it in one line")
    tip = P.hover(mv.buttons.usable)
    tipHas(P, tip, "Level and armor type your character can use. Weapons are not checked.", "Usable")
    tip = P.hover(mv.buttons.exact)
    tipHas(P, tip, "Only the item named exactly like the search.", "Exact name")
    tip = P.hover(mv.boxes.reqMin.edit)
    tipHas(P, tip, "Level needed to use it. Unloaded items show once loaded.", "Level")
    tip = P.hover(mv.boxes.ilvlMin.edit)
    tipHas(P, tip, "Item level, or of the gear variant in a row.", "Item level")
    P.unhover()

    P.step("Market: a column's tip")
    local hdr = mv.results.header.buttons
    tip = P.hover(hdr.net)
    tipHas(P, tip, "Sales minus the AH cut and deposits lost", "Net")
    tip = P.hover(hdr.change)
    tipHas(P, tip, "Price change over the range: green up, red down", "Change")
    P.unhover()

    P.step("Market: the chart's range note is short")
    local function rangeEntry(key)
      for _, r in ipairs(A.Market.RANGES) do if r.key == key then return r end end
    end
    local was = rangeEntry(A.UI.Range())
    P.click(P.view().rangeDrop)
    P.pick("24 hours")
    local short = rangeEntry(A.UI.Range()).label
    local itemRow
    for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" and not itemRow then itemRow = r end end
    if P.expect(itemRow, "Market lists an item") then
      local D, key = P.PG.data, nil
      P.click({ text = itemRow.displayName, within = mv.results.frame })
      key = mv.sel
      local function history(days)
        P.game("Auctionator's history of the item has priced days " .. table.concat(days, ", ") .. " days ago", function()
          local today, h = D.today(), {}
          for i, ago in ipairs(days) do h[i] = { rawDay = today - ago, minSeen = 1000 + i, maxSeen = 1100 + i, available = 5 } end
          D.hist[key] = h
          P.db().candles[key] = nil
          A.Data.Changed()
        end)
        P.click({ text = itemRow.displayName, within = mv.results.frame })
        return mv.detail.chart.spec.note
      end
      P.eq(history({ 6, 4, 3 }), "Last 7 days: " .. short .. " has under 2 priced days", "a week of history is drawn, and the note says why")
      P.eq(history({ 20, 18, 15 }), "All history: " .. short .. " has under 2 priced days", "older history is all drawn, and the note says why")
      P.notSee("Showing all history", "the old wording is gone")
      P.look("market chart range note")
    end
    P.click(P.view().rangeDrop)
    P.pick(was.full or was.label)

    P.step("Market: a search that finds nothing in a group and in All watched")
    P.click(mv.buttons.groups)
    P.click(mv.buttons.new)
    pop.accept("AHLEDGER_NEW_GROUP", "Empty")
    P.eq(headerOf(mv), "Nothing in this group yet", "an empty group says so")
    P.click(mv.searchBox.edit)
    P.type(mv.searchBox.edit, "zzqx")
    P.wait(1)
    P.eq(headerOf(mv), "No matches in this group", "the header says there is no match in this group")
    P.eq(note(mv), "Try All watched.", "the note says what to try, in three words")
    P.type(mv.searchBox.edit, "")
    P.wait(1)

    P.step("Market: a range the filter does not understand")
    P.size(840, 498)
    P.click(mv.filtersButton)
    P.pick("Required level...")
    local last = pop.shown[#pop.shown]
    P.expect(last and last.which == "AHLEDGER_MARKET_RANGE" and last.text1:find("10-40", 1, true), "Required level asks for a range", last and last.text1)
    local before = #P.PG.chat
    pop.accept("AHLEDGER_MARKET_RANGE", "banana")
    local said = P.PG.chat[#P.PG.chat]
    P.expect(#P.PG.chat > before and P.Ids.plain(said or ""):find("Range: 10-40, 10+, -40", 1, true), "a bad range is answered in one short line", said)
    pop.restore()

    P.step("Farming: headings and tips carry no explanation line")
    P.size(960, 588)
    local kill = loot
    kill("Azshara", VILEBRANCH, 52, 8497, ESSENCE)
    P.slash("/fal farming")
    local fp = P.view().pages.farming
    P.click(fp.viewButtons.mobs)
    P.see("Where")
    P.see("Find loot")
    P.notSee("the arrow opens it", "the Where heading has no hint")
    P.notSee("click an item for who drops it", "the Find loot heading has no hint")
    local vile
    for _, r in ipairs(rowsOf(P, fp.mobs)) do if r.text:find(VILEBRANCH, 1, true) then vile = r end end
    if P.expect(vile, "the Hideskinner is listed") then P.click(vile.frame) end
    local recipe
    for _, r in ipairs(rowsOf(P, fp.mobLoot)) do if r.data.classic and r.text:find(C_Item.GetItemNameByID(HALBERD), 1, true) then recipe = r end end
    if P.expect(recipe, "the Hideskinner's loot lists a recipe from the Classic data") then
      tip = P.hover(recipe.frame)
      tipHas(P, tip, "Drop % from original Classic data.", "the Classic row's tip is short")
      tipLacks(P, tip, "Drop % is original Classic's data.")
      P.unhover()
    end
    P.click(fp.viewButtons.materials)
    P.wait(2)
    tip = P.hover(fp.watchButton)
    tipHas(P, tip, "Watch all, grouped by kind.", "the Watch tip is one line")
    tipLacks(P, tip, "Puts the items listed on the Market watchlist")
    P.unhover()
    P.look("farming materials")
  end,
}

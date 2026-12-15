-- Item tooltips, three new lines and a button in Settings > Tooltips: "Your postings" (units sold of those posted, only
-- for items you posted), "Dropped by" (the top three mobs with zone and percent, the Classic data with your own loot put
-- over it), "Other AH" (the price at the other auction house with its median, on Shift), and the button next to
-- Disenchant that picks which AH prices the materials.
local SWORD, LINEN = 15210, 2589
local DUST, ESSENCE, SHARD = 10940, 10998, 10978

local post
local function hoverItem(P, id, shift)
  P.press(shift and "hold Shift" or "release Shift", P.PG.setMods, shift and true or false, false, false)
  P.game("the game shows the item tooltip", function()
    GameTooltip.IsForbidden = function() return false end
    if not post then
      local processor, enums = TooltipDataProcessor, Enum
      TooltipDataProcessor = { AddTooltipPostCall = function(_, fn) post = fn end, AddLinePreCall = function() end }
      Enum = { TooltipDataType = { Item = 0 } }
      P.A.Tooltip.Install()
      TooltipDataProcessor, Enum = processor, enums
    end
    local tip = GameTooltip
    P.PG.fire(tip, "OnTooltipCleared")
    tip:Hide()
    tip:SetOwner(UIParent, "ANCHOR_RIGHT")
    local data = { id = id, hyperlink = select(2, C_Item.GetItemInfo(id)) }
    tip:SetHyperlink(data.hyperlink)
    tip.GetItem = function() return C_Item.GetItemNameByID(id), data.hyperlink end
    post(tip, data)
    P.PG.fire(tip, "OnTooltipCleared")
    P.A.Tooltip.Process(tip, data)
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

local function rowStarting(P, label)
  for _, r in ipairs(rows(P)) do if r:sub(1, #label) == label then return r end end
end

local function onScreen(P, f)
  if not (f and f:IsVisible()) then return false end
  for _, c in ipairs(P.Ids.controls(P.PG, { f }, nil, nil, true)) do
    if c.f == f then return not c.covered end
  end
  return false
end

local function reach(P, page, f)
  if onScreen(P, f) then return true end
  for _, delta in ipairs({ -2, 2 }) do
    while true do
      local before = page.scroll:GetVerticalScroll()
      P.wheel(page.scroll, delta)
      if onScreen(P, f) then return true end
      if page.scroll:GetVerticalScroll() == before then break end
    end
  end
  P.emit("missing-control", "fail", "reach " .. P.Ids.label(f), "the control never scrolled into view")
  return false
end

-- Settings > Tooltips with a button clicked until the line reads mode.
local function setLine(P, key, mode)
  P.open("settings")
  local page = P.view().pages.settings
  P.click(page.rows.tooltips)
  local b = page.tipChips[key]
  local view = (mode == "shift" or mode == "alt") and mode or "always"
  P.press("switch the preview to " .. view, P.A.UI.TooltipPreview.SetView, view)
  if not reach(P, page, b) then return end
  for _ = 1, 6 do
    if P.A.Tooltip.Config().lines[key] == mode then break end
    P.click(b)
  end
  P.eq(P.A.Tooltip.Config().lines[key], mode, key .. " is " .. mode)
end

local function lootClient(P)
  local win = { items = {} }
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
    GetNumLootItems = function() return #win.items end
    GetLootSlotType = function() return 1 end
    GetLootSourceInfo = function() return win.guid, 1 end
    GetLootSlotLink = function(i) local id = win.items[i][1]; return ("|cffffffff|Hitem:%d::::::::::::::|h[%s]|h|r"):format(id, C_Item.GetItemNameByID(id)) end
    GetLootSlotInfo = function(i) return nil, C_Item.GetItemNameByID(win.items[i][1]), win.items[i][2] end
  end)
  return function(w)
    win.zone, win.mob, win.level, win.items = w.zone, w.mob, w.level, w.items
    win.guid = "Creature-0-0-0-0-" .. w.id .. "-" .. w.n
    P.event("LOOT_READY")
    for i = 1, #w.items do P.event("LOOT_SLOT_CLEARED", i) end
    P.event("LOOT_CLOSED")
    P.wait(20)
  end
end

return {
  name = "fal-510-tooltip-parts",
  title = "A player reads her postings' sell-through, the mobs that drop an item, the price at the other AH, and picks which AH values the disenchant materials",
  covers = { "fal-510-tooltip-parts" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A = P.A
    local db = P.db()
    local U = A.Util

    P.step("Your postings: an item you never posted has no such row")
    A.Tooltip.Config().lines.sellThrough = "always" -- the line is Off by default
    hoverItem(P, SWORD)
    P.expect(not rowStarting(P, "Your postings"), "the sword was never posted: no row", P.tooltip())

    P.step("seven of nine units posted sold")
    P.game("the records: 7 sword units sold, 2 expired", function()
      local now = time()
      local pid = A.DB.NextId()
      db.postings[pid] = { id = pid, t = now - 3 * 86400, house = U.House(), char = U.Char(), itemID = SWORD, itemName = "Raider Shortsword",
        link = select(2, C_Item.GetItemInfo(SWORD)), qty = 9, unit = 1900, duration = 3, deposit = 100, state = "sold", remaining = 0, ah = "faction", mkt = 1900 }
      local sid = A.DB.NextId()
      db.sales[#db.sales + 1] = { id = sid, t = now - 2 * 86400, house = U.House(), char = U.Char(), itemID = SWORD, itemName = "Raider Shortsword",
        link = select(2, C_Item.GetItemInfo(SWORD)), qty = 7, gross = 13300, cut = 665, depositBack = 100, postingId = pid, ah = "faction", buyer = "Halric" }
      local fid = A.DB.NextId()
      db.failures[#db.failures + 1] = { id = fid, t = now - 2 * 86400, house = U.House(), char = U.Char(), itemID = SWORD, itemName = "Raider Shortsword",
        link = select(2, C_Item.GetItemInfo(SWORD)), qty = 2, kind = "expired", depositLost = 100, postingId = pid, ah = "faction" }
      A.Data.Changed()
    end)
    hoverItem(P, SWORD)
    local sold = rowStarting(P, "Your postings")
    P.expect(sold and sold:find("7 of 9 sold", 1, true), "the row says 7 of 9 sold, without Shift (the line is On)", sold or P.tooltip())

    P.step("the line has its own setting: Off takes it away")
    setLine(P, "sellThrough", "off")
    hoverItem(P, SWORD)
    P.expect(not rowStarting(P, "Your postings"), "Off: no row", P.tooltip())
    setLine(P, "sellThrough", "always")

    P.step("Dropped by is off by default")
    P.eq(A.Tooltip.Config().lines.droppedBy, "off", "the line is Off")
    hoverItem(P, LINEN, true)
    P.expect(not rowStarting(P, "Dropped by"), "Linen's tooltip has no Dropped by row", P.tooltip())
    setLine(P, "droppedBy", "always")
    local classic = A.DropSources.ForItem(LINEN).mobs
    P.expect(#classic > 3, "the Classic data has more than three mobs for Linen")
    hoverItem(P, LINEN)
    local function dropRows()
      local out, on = {}, false
      for _, ln in ipairs(GameTooltip._lines) do
        local text = P.Ids.plain((ln.text or "") .. ((ln.right and ln.right ~= "") and ("  " .. ln.right) or ""))
        if on then
          if (ln.text or ""):find("^    ") then out[#out + 1] = text else break end
        elseif text == "Dropped by" then on = true end
      end
      return out
    end
    local drops = dropRows()
    P.eq(#drops, 4, "the top three mobs and a +n more row")
    for i = 1, 3 do
      local m = classic[i]
      P.expect(drops[i] and drops[i]:find(m.name, 1, true), "row " .. i .. " is " .. m.name, drops[i])
      local pct = m.pct >= 10 and tostring(math.floor(m.pct + 0.5)) or string.format("%.1f", m.pct)
      P.expect(drops[i] and drops[i]:find(pct .. "%", 1, true), m.name .. " shows " .. pct .. "%", drops[i])
      if m.zone then P.expect(drops[i] and drops[i]:find("(" .. m.zone .. ")", 1, true), m.name .. " shows its zone", drops[i]) end
    end
    local more = drops[4] and tonumber(drops[4]:match("^%+(%d+) more"))
    P.expect(more and more >= #classic - 3, "the rest is counted", drops[4])
    local first = classic[1].name

    P.step("the player kills the first mob 20 times (Linen dropped in 10) and a new mob 20 times (Linen every time)")
    local loot = lootClient(P)
    for n = 1, 20 do
      loot { zone = "Elwynn Forest", mob = first, level = 5, id = 100001, n = n, items = { n <= 10 and { LINEN, 1 } or { DUST, 1 } } }
    end
    for n = 1, 20 do
      loot { zone = "Redridge Mountains", mob = "Journey Gnoll", level = 20, id = 100002, n = n, items = { { LINEN, 1 } } }
    end
    hoverItem(P, LINEN)
    P.wait(0.2) -- the hover asks for a build of her mobs; it runs on the next frame
    hoverItem(P, LINEN)
    drops = dropRows()
    P.expect(drops[1] and drops[1]:find("Journey Gnoll", 1, true) and drops[1]:find("100%", 1, true) and drops[1]:find("(20 of 20)", 1, true),
      "a mob only she saw drops it joins, on top, with her kills beside it", drops[1])
    P.expect(drops[1] and drops[1]:find("(Redridge Mountains)", 1, true), "with the zone she saw it in", drops[1])
    P.expect(drops[2] and drops[2]:find(first, 1, true) and drops[2]:find("50%", 1, true) and drops[2]:find("(10 of 20)", 1, true),
      first .. ": her 10 of 20 replace the Classic percent", drops[2])
    P.expect(not drops[2]:find("46%", 1, true), "the Classic percent is gone", drops[2])

    P.step("Disenchant's AH: the materials priced at the current AH, at Blackwater, or at the better of the two")
    P.game("Blackwater's candles for the materials: dust dear at home, essence dear at Blackwater", function()
      local day = A.Market.DayOf(time())
      db.candlesBW = db.candlesBW or {}
      local bw = { [DUST] = 20, [ESSENCE] = 4000, [SHARD] = 646 }
      for id, price in pairs(bw) do
        db.candlesBW[tostring(id)] = { [day] = { o = price, h = price, l = price, c = price, a = 10, n = 5 } }
      end
      A.ItemStats.Invalidate(); A.History.Bump(); A.Data.Changed()
    end)
    local function deRows(mode)
      hoverItem(P, SWORD, true) -- Disenchant waits for Shift
      local header, mats, on = nil, {}, false
      for _, ln in ipairs(GameTooltip._lines) do
        local left = P.Ids.plain(ln.text)
        if left:find("^Disenchant %(") then header, on = { left = left, right = ln.right }, true
        elseif on and ln.text:find("^    ") then mats[#mats + 1] = { left = left, right = ln.right }
        elseif on then break end
      end
      return header, mats
    end
    local function copper(raw)
      local total, unit = 0, { Gold = 10000, Silver = 100, Copper = 1 }
      for n, kind in (raw or ""):gmatch("(%d+)|TInterface\\MoneyFrame\\UI%-(%a+)Icon") do total = total + tonumber(n) * unit[kind] end
      return total
    end
    local header, mats = deRows()
    P.expect(header and not header.left:find("Blackwater", 1, true), "the current AH prices them: no AH named", header and header.left)
    local homeNet = copper(header.right)

    P.open("settings")
    local page = P.view().pages.settings
    P.click(page.rows.tooltips)
    P.expect(page.tipDEAH, "a button sits next to the Disenchant line")
    reach(P, page, page.tipDEAH)
    P.click(page.tipDEAH)
    P.eq(A.Tooltip.Config().deAH, "blackwater", "the button picks Blackwater")
    header, mats = deRows()
    P.expect(header.left:find("Blackwater", 1, true), "the header names Blackwater", header.left)
    local bwNet = copper(header.right)
    P.expect(bwNet ~= homeNet, "the value changed with the prices", homeNet .. " -> " .. bwNet)
    local expectBW = 0
    local d = A.ItemStats.Destroy({ itemID = SWORD, link = select(2, C_Item.GetItemInfo(SWORD)) }, time(), "blackwater")
    for _, m in ipairs(d.mats) do
      local row
      for _, r in ipairs(mats) do if r.left:find(C_Item.GetItemNameByID(m.id), 1, true) then row = r end end
      if m.id == ESSENCE and P.expect(row, "the essence row shows") then
        local want = math.floor(4000 * (m.qty or (m.low + m.high) / 2) * m.chance * (1 - U.Cut("blackwater")) + 0.5)
        P.eq(copper(row.right), want, "the essence is valued at Blackwater's 4000 less its cut")
      end
      expectBW = expectBW + (row and copper(row.right) or 0)
    end
    P.expect(math.abs(expectBW - bwNet) <= #mats, "the rows add up to the header", expectBW .. " vs " .. bwNet)
    P.click(page.tipDEAH)
    P.eq(A.Tooltip.Config().deAH, "best", "the button picks the better of the two")
    header, mats = deRows()
    P.expect(header.left:find("best AH", 1, true), "the header says best AH", header.left)
    for _, r in ipairs(mats) do
      if r.left:find("Lesser Astral Essence", 1, true) then P.expect(r.left:find("Blackwater", 1, true), "the essence is sold at Blackwater", r.left) end
      if r.left:find("Strange Dust", 1, true) then P.expect(not r.left:find("Blackwater", 1, true), "the dust stays at the home AH", r.left) end
    end
    P.expect(copper(header.right) > math.max(homeNet, bwNet) - 1, "the better of both is worth at least either", copper(header.right))
    P.click(page.tipDEAH)
    P.eq(A.Tooltip.Config().deAH, "home", "and back to the current AH")

    P.step("Other AH: the price there with its market value and age, on Shift")
    P.game("Blackwater has candles for Linen: 70c, the latest two days old", function()
      local today = A.Market.DayOf(time())
      local c = {}
      for i = 2, 15 do c[today - i] = { o = 70, h = 75, l = 65, c = 70, a = 12, n = 6 } end
      db.candlesBW[tostring(LINEN)] = c
      A.ItemStats.Invalidate(); A.History.Bump(); A.Data.Changed()
    end)
    A.Tooltip.Config().lines.otherAH = "shift" -- the line is Off by default
    hoverItem(P, LINEN)
    P.expect(not rowStarting(P, "Blackwater"), "without Shift the other AH waits", P.tooltip())
    hoverItem(P, LINEN, true)
    local other = rowStarting(P, "Blackwater")
    P.expect(other, "Shift shows the Blackwater row at the home AH", P.tooltip())
    P.expect(other and other:find(P.Ids.plain(U.CoinsShort(70)), 1, true), "with its price", other)
    P.expect(other and other:find("market value", 1, true) and other:find("2d ago", 1, true), "its median and age", other)

    P.step("at Blackwater the other AH is the faction one")
    P.game("the player stands at the Blackwater auctioneer", function()
      local realFaction = UnitFactionGroup
      UnitFactionGroup = function(unit, ...)
        if unit == "npc" then return "Neutral" end
        return realFaction(unit, ...)
      end
      P.PG.fireEvent("AUCTION_HOUSE_SHOW")
    end)
    P.eq(U.AH(), "blackwater", "the Blackwater AH is the one in use")
    hoverItem(P, LINEN, true)
    P.expect(not rowStarting(P, "Blackwater"), "the row is no longer Blackwater's", P.tooltip())
    local name = A.SniperDetail.AHName("faction"):gsub("^%l", string.upper)
    local fac = rowStarting(P, name)
    P.expect(fac, "it names the faction AH: " .. name, P.tooltip())
    P.event("AUCTION_HOUSE_CLOSED")
  end,
}

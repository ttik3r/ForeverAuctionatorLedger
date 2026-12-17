-- Sell badges on bag items (FAL-563). A corner badge on each item button of the game's bags, and of its bank while it is
-- open, names the way the Bags page would sell the item: AH (BW at the Blackwater AH), DE, V or K. Settings > Bags and
-- loot > Bags turns them on, as does /fal badges; they are off by default. The Bags card picks the corner.
-- What the playground does not have is made here, as the game would make it: the bag windows (ContainerFrameN with
-- their item buttons, the classic layout), the bank window and its slots, a Baganator whose corner widget API captures
-- what the add-on registers (the journey then draws an item button as Baganator would), and a BetterBags ItemFrame
-- module (with the item data each draw gives its buttons). The real Baganator and BetterBags cannot be loaded here: only
-- the API the add-on calls on them is exercised, as in tests/bag_badges.lua.
local FLOOR_AH, STRONG_AH, VENDOR, DE, LINEN = 14047, 13468, 15760, 15877, 2589
local CODE = { ah = "AH", vendor = "V", de = "DE", keep = "K" }
local SWITCH = "Sell badges on bag items (/fal badges on | off)"
local BANK_ITEMS = { 14047, 15760, 15877 } -- slots 1..3 of the bank's main container, the stack of the bag copy each

local function plain(P, s) return P.Ids.plain(s or "") end

-- The way the Bags page sells an item now: the only way group that lists it, else Keep (an item in two way groups: none).
local function wayOf(P, id)
  local SA, ways, count, way = P.A.SellAdvisor, {}, 0, nil
  for _, g in ipairs(SA.state.result and SA.state.result.groups or {}) do
    for _, it in ipairs(g.items) do if it.itemID == id then ways[g.action] = true end end
  end
  for a in pairs(ways) do if a ~= SA.KEEP then way, count = a, count + 1 end end
  if count == 1 then return way elseif count == 0 and ways[SA.KEEP] then return SA.KEEP end
end

local function bagRow(P, id)
  local function find()
    for _, col in ipairs(P.view().pages.bags.columns.cols) do
      for _, r in ipairs(col.rows) do
        if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == id then return r end
      end
    end
  end
  local r = find()
  if r then return r end
  for _, c in ipairs(P.view().pages.bags.columns.cols) do
    for _ = 1, 60 do
      P.wheel(c.frame, -1)
      r = find()
      if r then return r end
    end
    for _ = 1, 60 do P.wheel(c.frame, 1) end
  end
end

return {
  name = "fal-563-bag-badges",
  title = "A player turns on bag badges and reads how Bags would sell each item on the game's bags, its bank, Baganator and BetterBags",
  covers = { "fal-563-bag-badges" },
  features = { "Selling", "Setup, profiles and settings", "Commands and bug reports" },
  boot = { pro = false },
  run = function(P)
    local A, U, PG = P.A, P.A.Util, P.PG
    local SA = A.SellAdvisor
    local frames, bankButtons, bankFrame = {}, {}, nil
    local widget, registered, refreshes = nil, 0, 0 -- Baganator
    local betterItems, itemProto = {}, nil -- BetterBags

    -- The badge text on a game button, nil when it has none showing.
    local function badge(btn) local fs = btn.falBadge; return fs and fs:IsShown() and fs:GetText() or nil end
    -- The buttons of the game's bags that hold item `id`.
    local function buttons(id)
      local out = {}
      for _, f in ipairs(frames) do
        for _, b in ipairs(f.buttons) do
          local info = C_Container.GetContainerItemInfo(f:GetID(), b:GetID())
          if info and info.itemID == id then out[#out + 1] = b end
        end
      end
      return out
    end
    local function eachBagButton(fn)
      for _, f in ipairs(frames) do for _, b in ipairs(f.buttons) do fn(b, f) end end
    end
    local function allBadges()
      local out = {}
      eachBagButton(function(b) local t = badge(b); if t then out[t] = (out[t] or 0) + 1 end end)
      return out
    end
    -- Every button holding `id` shows `text` (and there is at least one such button).
    local function allShow(id, text, why)
      local list = buttons(id)
      local bad = 0
      for _, b in ipairs(list) do if badge(b) ~= text then bad = bad + 1 end end
      P.expect(#list > 0 and bad == 0, why, ("item %d: %d buttons, %d not showing %s (first: %s)"):format(id, #list, bad, tostring(text),
        tostring(list[1] and badge(list[1]))))
    end

    -- The item data BetterBags gives a button it draws.
    local function betterData(id, bag, slot)
      return { bagid = bag, slotid = slot, itemInfo = { itemLink = select(2, C_Item.GetItemInfo(id)), isBound = false } }
    end

    P.step("Open Bags and let the login bag scan finish")
    P.open("bags")
    P.wait(4)

    P.step("The game has its bag windows, the bank, Baganator and BetterBags")
    P.game("the game's bag windows, bank, Baganator and BetterBags", function()
      ContainerFrame_Update = function() end -- the classic bag redraw; the add-on hooks it when the badges first go on
      for bag = 0, NUM_BAG_SLOTS or 4 do
        local n = C_Container.GetContainerNumSlots(bag)
        local f = CreateFrame("Frame", "ContainerFrame" .. (bag + 1), UIParent)
        f:SetID(bag); f.size = n; f.buttons = {}
        f:SetSize(160, math.ceil(math.max(n, 1) / 4) * 40); f:SetPoint("BOTTOMRIGHT", UIParent, "BOTTOMRIGHT", -10 - bag * 170, 10)
        for i = 1, n do
          local b = CreateFrame("Button", "ContainerFrame" .. (bag + 1) .. "Item" .. i, f)
          b:SetID(n - i + 1) -- numbered from the bag's last slot
          b:SetSize(37, 37); b:SetPoint("TOPLEFT", f, "TOPLEFT", ((i - 1) % 4) * 40, -math.floor((i - 1) / 4) * 40)
          f.buttons[#f.buttons + 1] = b
        end
        f:Show()
        frames[#frames + 1] = f
      end
      -- the bank: its main container's first slots hold copies of three bag stacks
      bankFrame = CreateFrame("Frame", "BankFrame", UIParent)
      bankFrame:SetSize(200, 100); bankFrame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", 30, -100)
      bankFrame:Hide()
      BankFrameItemButton_Update = function() end
      NUM_BANKGENERIC_SLOTS = #BANK_ITEMS
      local bankInfo = {}
      for i, id in ipairs(BANK_ITEMS) do
        local b = CreateFrame("Button", "BankFrameItem" .. i, bankFrame)
        b:SetID(i); b:SetSize(37, 37); b:SetPoint("TOPLEFT", bankFrame, "TOPLEFT", (i - 1) * 40, 0)
        bankButtons[i] = b
        local link = select(2, C_Item.GetItemInfo(id))
        local count = 1
        for bag = 0, NUM_BAG_SLOTS or 4 do
          for slot = 1, C_Container.GetContainerNumSlots(bag) do
            local info = C_Container.GetContainerItemInfo(bag, slot)
            if info and info.itemID == id then count = info.stackCount end
          end
        end
        bankInfo[i] = { itemID = id, stackCount = count, hyperlink = link, quality = 1 }
      end
      local info = C_Container.GetContainerItemInfo
      C_Container.GetContainerItemInfo = function(bag, slot)
        if bag == -1 then return bankInfo[slot] end
        return info(bag, slot)
      end
      -- Baganator: its corner widget API, which keeps what is registered
      Baganator = { Constants = { RefreshReason = { ItemWidgets = 8 } }, API = {
        RegisterCornerWidget = function(label, id, onDraw, onInit, defaults)
          registered = registered + 1
          widget = { label = label, id = id, draw = onDraw, init = onInit, defaults = defaults }
        end,
        IsCornerWidgetActive = function() return true end,
        RequestItemButtonsRefresh = function() refreshes = refreshes + 1 end,
      } }
      -- BetterBags: the ItemFrame module whose item prototype draws every bag and bank button
      itemProto = {}
      function itemProto:SetItemFromData(_, data) self.currentData = data end
      function itemProto:ResetVisuals() self.currentData = nil end
      local itemFrame = { itemProto = itemProto, activeItems = setmetatable({}, { __mode = "k" }) }
      local addon = { GetModule = function(_, name) return name == "ItemFrame" and itemFrame or nil end }
      local ace = { GetAddon = function(_, name) return name == "BetterBags" and addon or nil end }
      LibStub = function(name) return name == "AceAddon-3.0" and ace or nil end
      for i = 1, 3 do
        local holder = CreateFrame("Frame", nil, UIParent)
        holder:Show()
        local btn = CreateFrame("Button", nil, holder)
        btn:SetSize(37, 37)
        local item = setmetatable({ button = btn, frame = holder }, { __index = itemProto })
        itemFrame.activeItems[item] = true
        betterItems[i] = item
      end
    end)

    P.step("Off by default: no badge on a bag button, nothing registered with Baganator or BetterBags")
    P.eq(P.db().settings.bagBadges, nil, "the setting is not saved")
    P.eq(next(allBadges()), nil, "no bag button shows a badge")
    P.game("the game redraws its bags", function() for _, f in ipairs(frames) do ContainerFrame_Update(f) end end)
    P.eq(next(allBadges()), nil, "a redraw of the bags by the game still shows none")
    P.eq(registered, 0, "the add-on registers no widget with Baganator")
    P.game("BetterBags draws a button", function() betterItems[1]:SetItemFromData({}, betterData(STRONG_AH, 0, 1)) end)
    P.eq(badge(betterItems[1].button), nil, "BetterBags' button has no badge either")
    P.eq(buttons(LINEN)[1] and buttons(LINEN)[1].falBadge, nil, "no badge was even made")

    P.step("Settings > Bags and loot > Bags: the switch is off, then turned on")
    P.open("settings")
    P.settingsCard("bags", "bags")
    local sw = P.find({ text = SWITCH })
    if not P.expect(sw, "the Bags card has the \"" .. SWITCH .. "\" switch") then return end
    P.settingsReach(sw.f)
    P.expect(not sw.f:GetChecked(), "the switch shows off")
    P.click(sw.f)
    P.eq(P.db().settings.bagBadges, true, "the switch saves the setting on")
    P.wait(1)

    P.step("Every item of the game's bags shows the way the Bags page sells it")
    P.open("bags")
    P.wait(2)
    local seen, matched = {}, 0
    eachBagButton(function(b, f)
      local info = C_Container.GetContainerItemInfo(f:GetID(), b:GetID())
      if not info then
        P.expect(badge(b) == nil, "an empty slot has no badge")
        return
      end
      local way = wayOf(P, info.itemID)
      if way then
        matched = matched + 1
        seen[CODE[way]] = true
        P.eq(badge(b), CODE[way], ("item %d: the badge is the Bags page's way (%s)"):format(info.itemID, way))
      end
    end)
    P.expect(matched > 10, "the Bags page sells most of the bag's items", matched)
    P.expect(seen.AH and seen.V and seen.DE, "the badges include AH, V and DE", seen.AH and seen.V and seen.DE or "AH " .. tostring(seen.AH) .. " V " .. tostring(seen.V) .. " DE " .. tostring(seen.DE))
    allShow(STRONG_AH, "AH", "a valuable item reads AH")
    allShow(VENDOR, "V", "an item only a vendor pays for reads V")
    allShow(DE, "DE", "an item worth more disenchanted reads DE")
    local first = buttons(STRONG_AH)[1]
    P.eq(first.falBadge:GetPoint(1), "TOPLEFT", "the badge sits in the top left corner by default (the stack count is bottom right)")
    local r, g, b = first.falBadge:GetTextColor()
    P.expect(r == 1 and math.abs(g - 0.82) < 0.01 and b == 0, "AH is in the Bags page's gold", ("%s %s %s"):format(r, g, b))
    P.eq(registered, 1, "Baganator got one corner widget")
    P.eq(badge(betterItems[1].button), "AH", "the BetterBags button drawn before the badges went on has its badge")
    P.look("Bags page with badges on the game's bags")

    P.step("Keep an item on the Bags page: its badge reads K")
    P.eq(wayOf(P, LINEN), "ah", "Linen Cloth is for the AH")
    allShow(LINEN, "AH", "Linen Cloth reads AH")
    P.rightClick(bagRow(P, LINEN))
    P.pick("Keep this item")
    P.wait(2)
    allShow(LINEN, "K", "the kept item reads K")

    P.step("The game redraws a bag: the badge is drawn again")
    local lin = buttons(LINEN)[1]
    P.game("a badge is hidden and the game redraws that bag", function()
      lin.falBadge:Hide()
      for _, f in ipairs(frames) do if lin:GetParent() == f then ContainerFrame_Update(f) end end
    end)
    P.eq(badge(lin), "K", "the redraw shows K again")

    P.step("The bank is closed: its slots show nothing; opened, the game draws them and they show the Bags page's way")
    for i = 1, #BANK_ITEMS do P.eq(bankButtons[i].falBadge, nil, "bank slot " .. i .. " has no badge while the bank is closed") end
    P.event("BANKFRAME_OPENED")
    P.game("the bank opens and the game draws its slots", function()
      bankFrame:Show()
      for _, bt in ipairs(bankButtons) do BankFrameItemButton_Update(bt) end
    end)
    P.wait(1)
    for i, id in ipairs(BANK_ITEMS) do
      P.eq(badge(bankButtons[i]), CODE[wayOf(P, id)], "bank slot " .. i .. " (item " .. id .. ") shows the way Bags sells it")
    end
    P.eq(badge(bankButtons[2]), "V", "a vendor item in the bank reads V")
    P.eq(badge(bankButtons[3]), "DE", "a disenchant item in the bank reads DE")
    P.look("Bank open with badges")

    P.step("The Bags card picks the corner")
    P.open("settings")
    P.settingsCard("bags", "bags")
    local page = P.view().pages.settings
    P.settingsReach(page.keys.bagBadgeCorner.control)
    P.expect(page.keys.bagBadgeCorner.control:IsEnabled(), "the corner dropdown is enabled while the badges are on")
    P.choose(page.keys.bagBadgeCorner.control, "Bottom left")
    P.eq(P.db().settings.bagBadgeCorner, "BOTTOMLEFT", "the picked corner is saved")
    P.eq(first.falBadge:GetPoint(1), "BOTTOMLEFT", "a bag badge moves to the bottom left")
    P.eq(bankButtons[2].falBadge:GetPoint(1), "BOTTOMLEFT", "and so does a bank badge")
    P.choose(page.keys.bagBadgeCorner.control, "Top right")
    P.eq(first.falBadge:GetPoint(1), "TOPRIGHT", "then the top right")
    P.choose(page.keys.bagBadgeCorner.control, "Top left")
    P.eq(first.falBadge:GetPoint(1), "TOPLEFT", "and back")

    P.step("Baganator shows it as one of its corner widgets: first in the corner the Bags card chose when it registered")
    if P.expect(widget, "Baganator's corner widget API was called") then
      P.eq(widget.id, "fal_sell_badge", "the widget has the add-on's id")
      P.eq(widget.defaults and widget.defaults.corner, "top_left", "it asks for the top left, the card's corner")
      P.eq(registered, 1, "and registered once, the later corner picks left to Baganator's own settings")
      local fs
      P.game("Baganator makes its widget text on an item button", function()
        fs = widget.init(CreateFrame("Button", nil, UIParent))
      end)
      local function draw(id, bound)
        local link = select(2, C_Item.GetItemInfo(id))
        local shown
        P.game("Baganator draws the widget for item " .. id, function() shown = widget.draw(fs, { itemLink = link, isBound = bound }) end)
        return shown, fs:GetText()
      end
      local shown, text = draw(STRONG_AH)
      P.expect(shown and text == "AH", "a valuable item reads AH on Baganator's button", tostring(text))
      shown, text = draw(VENDOR)
      P.expect(shown and text == "V", "a vendor item reads V", tostring(text))
      shown, text = draw(DE)
      P.expect(shown and text == "DE", "a disenchant item reads DE", tostring(text))
      shown, text = draw(LINEN)
      P.expect(shown and text == "K", "the kept item reads K", tostring(text))
      shown = draw(6948) -- Hearthstone: the Bags page lists no way for it
      P.expect(not shown, "an item the Bags page has no way for shows no badge")
      P.expect(refreshes > 0, "the add-on asked Baganator to redraw its widgets when the ways changed", refreshes)
    end

    P.step("BetterBags draws its item buttons, which show the badge")
    P.game("BetterBags draws three item buttons", function()
      betterItems[1]:SetItemFromData({}, betterData(STRONG_AH, 0, 1))
      betterItems[2]:SetItemFromData({}, betterData(VENDOR, 0, 2))
      betterItems[3]:SetItemFromData({}, { bagid = 0, slotid = 3, isItemEmpty = true })
    end)
    P.wait(1)
    P.eq(badge(betterItems[1].button), "AH", "a BetterBags button of a valuable item reads AH")
    P.eq(badge(betterItems[2].button), "V", "a vendor item reads V")
    P.eq(badge(betterItems[3].button), nil, "an empty slot has no badge")
    P.game("BetterBags blanks the first button", function() betterItems[1]:ResetVisuals() end)
    P.eq(badge(betterItems[1].button), nil, "BetterBags blanking a button takes the badge away")
    P.game("BetterBags draws it again", function() betterItems[1]:SetItemFromData({}, betterData(STRONG_AH, 0, 1)) end)
    P.eq(badge(betterItems[1].button), "AH", "and drawing it again gives the badge back")

    P.step("At the Blackwater AH the AH badge reads BW")
    P.game("the player stands at the neutral auctioneer", function()
      local faction = UnitFactionGroup
      UnitFactionGroup = function(unit) if unit == "npc" then return "Neutral" end return faction(unit) end
    end)
    P.ah(true)
    P.wait(3)
    P.eq(U.AH(), "blackwater", "the add-on knows it is Blackwater")
    allShow(STRONG_AH, "BW", "a valuable item reads BW there")
    allShow(VENDOR, "V", "a vendor item still reads V")
    allShow(LINEN, "K", "a kept item still reads K")
    P.eq(allBadges().AH, nil, "no bag button reads AH at Blackwater")
    P.eq(badge(betterItems[1].button), "BW", "BetterBags' button reads BW")
    if widget then
      local fs = widget.init(CreateFrame("Button", nil, UIParent))
      local ok = widget.draw(fs, { itemLink = select(2, C_Item.GetItemInfo(STRONG_AH)), isBound = false })
      P.expect(ok and fs:GetText() == "BW", "Baganator's widget reads BW", fs:GetText())
    end
    P.look("Bags at the Blackwater AH")
    P.ah(false)
    P.wait(3)
    allShow(STRONG_AH, "AH", "back to AH when the Blackwater AH closes")
    P.eq(badge(betterItems[1].button), "AH", "and on BetterBags' button")

    P.step("/fal badges off takes every badge away, /fal badges on brings them back")
    local mark = #PG.chat
    P.slash("/fal badges off")
    P.wait(1)
    P.eq(P.db().settings.bagBadges, nil, "off is the default and is not saved")
    P.eq(next(allBadges()), nil, "no bag button shows a badge")
    P.eq(badge(bankButtons[2]), nil, "nor the bank")
    P.eq(badge(betterItems[1].button), nil, "nor BetterBags")
    if widget then
      local fs = widget.init(CreateFrame("Button", nil, UIParent))
      P.expect(not widget.draw(fs, { itemLink = select(2, C_Item.GetItemInfo(STRONG_AH)), isBound = false }), "Baganator's widget draws nothing")
    end
    local said = false
    for i = mark + 1, #PG.chat do if plain(P, tostring(PG.chat[i])):find("Sell badges on bag items are off.", 1, true) then said = true end end
    P.expect(said, "the add-on says the badges are off")
    mark = #PG.chat
    P.slash("/fal badges on")
    P.wait(2)
    P.eq(P.db().settings.bagBadges, true, "on is saved")
    allShow(STRONG_AH, "AH", "the AH badge is back on the bags")
    P.eq(badge(bankButtons[2]), "V", "and on the open bank")
    said = false
    for i = mark + 1, #PG.chat do if plain(P, tostring(PG.chat[i])):find("Sell badges on bag items are on.", 1, true) then said = true end end
    P.expect(said, "the add-on says the badges are on")
    P.slash("/fal badges")
    P.wait(1)
    P.eq(P.db().settings.bagBadges, nil, "a bare /fal badges toggles them off")
    P.eq(next(allBadges()), nil, "and the bags show none")

    P.step("Settings > Bags and loot > Bags: the switch is off, and the corner is greyed out")
    P.open("settings")
    P.settingsCard("bags", "bags")
    sw = P.find({ text = SWITCH })
    P.settingsReach(sw.f)
    P.expect(not sw.f:GetChecked(), "the switch shows off")
    P.expect(not P.view().pages.settings.keys.bagBadgeCorner.control:IsEnabled(), "the corner dropdown is greyed out")
  end,
}

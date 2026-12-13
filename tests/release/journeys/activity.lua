-- Journeys of a player on the Activity page: the toolbar (view switch, search, chips, Group by, Add entry), the rows
-- (click, shift-click, ctrl-click, right-click), the Other view and its labels, and Goblinomics' own Activity tab.
-- The window is only touched by clicks, typing and keys; the recorders are fed the game's events.

-- ---------------------------------------------------------------- helpers (local: a journey file stands alone)
local function plain(P, s) return (P.Ids.plain(s)) end

-- The data rows a list shows, top to bottom.
local function listRows(P, list)
  local out = {}
  for _, c in ipairs(P.all({ within = list.frame })) do
    local d = c.f.data
    if d ~= nil then out[#out + 1] = { f = c.f, d = d, y = c.y } end
  end
  table.sort(out, function(a, b) return a.y > b.y end)
  return out
end

-- The events footer: "<n> events    In <x>    Out <y>    Net <z>" -> n (number), or nil.
local function eventCount(P)
  local n = P.text():match("(%d+) events")
  return n and tonumber(n) or nil
end

local function activity(P) return P.view().pages.activity end

-- What the page lists now: the kinds of the visible rows.
local function kindsOf(P, list)
  local set, n = {}, 0
  for _, r in ipairs(listRows(P, list)) do set[r.d.kind] = (set[r.d.kind] or 0) + 1; n = n + 1 end
  return set, n
end

local function menuHas(P, label)
  for _, e in ipairs(P.menu()) do if e.label == label then return true end end
  return false
end

local function tipHas(P, row, label)
  local tip = P.hover(row)
  P.expect(tip and tip:find(label, 1, true), "the row tooltip says " .. label, tip)
end

-- ---------------------------------------------------------------- journeys
local J = {}

-- Ledger mode, the usual window: every control of the toolbar, the cache that keeps search/filter/sort cheap, and rows.
J[#J + 1] = {
  name = "activity-toolbar",
  title = "A Ledger player filters, searches, groups and sorts Activity with the toolbar",
  covers = { "fal-301-activity-toolbar", "fal-256-activity-cache", "fal-257-realm-filter" },
  features = { "Activity", "What gets counted" },
  boot = { pro = false, size = "960x588" },
  run = function(P)
    local A = P.A
    P.step("open Activity")
    P.open("activity")
    P.eq(P.view().page, "activity", "the Activity tab opens its page")
    local pg = activity(P)
    P.look("activity ah")
    P.see("Auction House"); P.see("Other"); P.see("Search items"); P.see("Add entry"); P.see("Group by: None")
    for _, k in ipairs({ "Sold", "Bought", "Posted", "Expired", "Cancelled" }) do P.see(k) end
    for _, h in ipairs({ "WHEN", "TYPE", "ITEM", "QTY", "UNIT", "AMOUNT", "CHARACTER" }) do P.see(h) end
    P.notSee("FLIP", "Ledger mode has no Flip column")
    P.notSee("Flips", "Ledger mode has no Flips chip")
    local all = eventCount(P)
    P.expect(all and all > 20, "the events footer counts the history", tostring(all))
    local _, shownRows = kindsOf(P, pg.feed)
    P.expect(shownRows > 5, "the list shows rows (" .. tostring(shownRows) .. ")")

    -- The model's own count of the base events, to compare what each filter leaves with.
    local base = pg:BaseEvents().events
    local byKind = {}
    for _, e in ipairs(base) do byKind[e.kind] = (byKind[e.kind] or 0) + 1 end
    P.eq(all, #base, "the footer counts every event of the range")

    -- The cache: after the first build, search, chips, sort and Group by only filter and re-sort what was built.
    P.step("filters work on the cached events")
    local built = 0
    local realActivity = A.Query.Activity
    P.game("count the activity queries", function()
      A.Query.Activity = function(...) built = built + 1; return realActivity(...) end
    end)

    -- Geometry of the two fixed rows, to see that nothing moves between views and filters.
    local function geometry()
      return { ah = pg.viewButtons.ah:GetLeft(), ahTop = pg.viewButtons.ah:GetTop(), other = pg.viewButtons.other:GetLeft(),
        grp = pg.groupButton:GetLeft(), add = pg.addButton:GetLeft(), list = pg.feed.frame:GetTop(),
        chipsTop = pg.kindChips.sold:GetTop() }
    end
    local g0 = geometry()

    P.click(pg.kindChips.sold)
    local kinds = kindsOf(P, pg.feed)
    P.expect(next(kinds) ~= nil and not kinds.sold, "toggling Sold off leaves only non-sale rows")
    P.eq(eventCount(P), all - byKind.sold, "the Sold chip removes sales from the totals")
    P.ctrlClick(pg.kindChips.sold)
    kinds = kindsOf(P, pg.feed)
    P.expect(kinds.sold and next(kinds, "sold") == nil and next(kinds) == "sold", "Ctrl-click shows only sales")
    P.eq(eventCount(P), byKind.sold, "the footer counts only sales")

    P.type(pg.searchBox.edit, "bOlT")
    local matching = 0
    for _, e in ipairs(base) do
      if e.kind == "sold" and e.itemName:lower():find("bolt", 1, true) then matching = matching + 1 end
    end
    P.expect(matching > 0 and matching < byKind.sold, "search fixture has matching and nonmatching sales")
    P.eq(eventCount(P), matching, "search is case insensitive and respects the Sold chip")
    P.click({ text = "ITEM", within = pg.feed.frame })
    local last = ""
    for _, r in ipairs(listRows(P, pg.feed)) do
      local name = r.d.itemName:lower()
      P.expect(name:find("bolt", 1, true) and name >= last, "matching items are ordered by name A–Z")
      last = name
    end
    P.type(pg.searchBox.edit, "NoSuchAuctionFixture")
    P.see("No activity for this filter")
    P.eq(eventCount(P), 0, "no-match search clears the footer")
    P.look("no matches")
    P.type(pg.searchBox.edit, "")
    P.choose(pg.groupButton, "Type")
    local groups = listRows(P, pg.groups)
    P.expect(#groups == 1 and groups[1].d.kind == "sold" and groups[1].d.count == byKind.sold,
      "Group by Type shows one Sold group with the sales counted")
    P.see("Group by: Type")
    P.look("sales grouped by type")
    P.choose(pg.groupButton, "None")
    P.shiftClick(pg.kindChips.sold)
    P.eq(eventCount(P), all, "Shift-click restores every type")
    P.eq(built, 0, "typing, chips, grouping and sorting do not re-query the history within the same minute")
    A.Query.Activity = realActivity

    P.step("switch the fixed toolbar to Other and back")
    P.click(pg.viewButtons.other)
    P.see("Questing"); P.see("Looting"); P.see("Sessions"); P.see("SOURCE")
    P.notSee("Search items", "the item search belongs to the Auction House view")
    P.eq(pg.other.list.frame:GetTop(), g0.list, "the Other list starts at the same height")
    P.eq(pg.other.chips.quest:GetTop(), g0.chipsTop, "the Other chips use the same second row")
    for _, key in ipairs({ "ah", "ahTop", "other", "grp", "add" }) do
      P.eq(geometry()[key], g0[key], key .. " stays in its first-row position")
    end
    P.look("other toolbar")
    P.click(pg.viewButtons.ah)
    P.see("Search items")
    P.eq(eventCount(P), all, "the AH totals return when switching back")

    P.step("filter by a character on this realm")
    local char
    for _, e in ipairs(base) do if e.char ~= "" then char = e.char; break end end
    if not P.expect(char ~= nil, "the history has a character to pick") then return end
    local count = 0
    for _, e in ipairs(base) do if e.char == char then count = count + 1 end end
    P.choose(P.view().filters, char)
    P.eq(eventCount(P), count, "the character filter counts only the selected character's events")
    for _, r in ipairs(listRows(P, pg.feed)) do P.eq(r.d.char, char, "every shown event is for this character") end
    P.see("Filters (1)")
    P.choose(P.view().filters, "All characters")
    P.eq(eventCount(P), all, "clearing the character filter restores the history")
  end,
}

J[#J + 1] = {
  name = "activity-row-actions",
  title = "A player opens, selects, edits and deletes entries in Activity",
  features = { "Activity" },
  boot = { pro = false },
  run = function(P)
    P.step("open and select sale rows")
    P.open("activity")
    local pg = activity(P)
    P.ctrlClick(pg.kindChips.sold)
    local rows = listRows(P, pg.feed)
    if not P.expect(#rows >= 3 and rows[1].d.itemID, "the feed shows several item sales") then return end
    local first = rows[1]
    P.click(first.f)
    local peek = P.window().peek
    if not P.expect(peek and peek.frame:IsVisible(), "normal click opens the item peek") then return end
    P.look("sale item peek")
    P.click(peek.closeButton)
    P.shiftClick(first.f)
    P.expect(P.view().page ~= "market", "Shift-click without a selection no longer opens Market")
    peek = P.window().peek
    if peek and peek.frame:IsVisible() then P.click(peek.closeButton) end
    P.open("activity")
    rows = listRows(P, pg.feed)
    P.ctrlClick(rows[1].f)
    P.see("1 selected")
    P.shiftClick(rows[3].f)
    P.see("3 selected")
    local net = 0
    for i = 1, 3 do net = net + rows[i].d.inn - rows[i].d.out end
    P.see("net " .. plain(P, P.A.UI.Skin.Signed(net)), "the selection footer nets the selected sales")
    P.click(pg.clearButton)
    P.notSee("selected", "Clear restores the events footer")
    tipHas(P, rows[1].f, "AH cut")
    P.rightClick(rows[1].f)
    for _, entry in ipairs({ "Open item", "Edit quantity / amount...", "Keep this item", "Ignore this item" }) do
      P.expect(menuHas(P, entry), "the recorded item menu offers " .. entry)
    end
    P.expect(not menuHas(P, "Delete manual entry"), "recorded sales cannot be deleted from the item menu")
    local quantity = rows[1].d.qty
    P.pick("Edit quantity / amount...")
    local dialog = AHLedgerEntryFrame
    if not P.expect(dialog and dialog:IsVisible(), "the recorded item menu opens the edit form") then return end
    P.type(dialog.qty.edit, tostring(quantity + 1))
    P.click(dialog.ok)
    P.see("(edited)", "a corrected recorded sale is marked edited")
    tipHas(P, listRows(P, pg.feed)[1].f, "Quantity was " .. quantity)

    P.step("add a manual payment in Other")
    P.click(pg.viewButtons.other)
    local count = eventCount(P)
    P.click(pg.addButton)
    if not P.expect(dialog and dialog:IsVisible(), "Add entry opens its dialog") then return end
    P.look("manual entry form", { dialog })
    P.click(dialog.kindButtons.other)
    P.type(dialog.name.edit, "Journey payout")
    P.type(dialog.gold.edit, "12g")
    P.click(dialog.ok)
    P.see("Journey payout")
    P.see("(manual)")
    P.eq(eventCount(P), count and count + 1, "the footer includes the manual payment")
    local row = listRows(P, pg.other.list)[1]
    if not P.expect(row and row.d.source == "Journey payout", "the new payment is at the top") then return end
    P.eq(row.d.amount, 120000, "the player gets the entered 12g")
    P.rightClick(row.f)
    P.pick("Edit quantity / amount...")
    P.see("EDIT ENTRY")
    P.type(dialog.gold.edit, "17g")
    P.click(dialog.ok)
    P.see("(manual)", "an edited manual entry stays marked manual")
    row = listRows(P, pg.other.list)[1]
    if not row then return end
    P.eq(row.d.amount, 170000, "editing replaces the amount")
    tipHas(P, row.f, "Manual entry (right-click to edit or delete)")
    P.look("edited payment")
    P.rightClick(row.f)
    P.pick("Delete manual entry")
    P.notSee("Journey payout")
    P.eq(eventCount(P), count, "deleting the manual entry restores the original count")
  end,
}

J[#J + 1] = {
  name = "activity-goblinomics",
  title = "A Goblinomics player opens Activity from its tab and switches modes without losing the view",
  covers = { "fal-322-goblin-activity", "fal-301-activity-toolbar" },
  features = { "How it works", "Activity" },
  boot = { pro = true, size = "840x498", text = "largest" },
  run = function(P)
    local view = P.view()
    P.step("Activity is right of Ledger in Goblinomics")
    local ledger, tab = view.tradeTabs.ledger, view.tradeTabs.activity
    if not P.expect(ledger and ledger:IsVisible() and tab and tab:IsVisible(),
      "Ledger and Activity are one-click destinations even at minimum size") then return end
    P.expect(tab:GetLeft() >= ledger:GetRight(), "Activity sits right of Ledger")
    P.click(tab)
    P.eq(view.page, "activity", "the Goblinomics Activity tab opens Activity")
    local pg = activity(P)
    P.see("FLIP", "Goblinomics displays the Flip column")
    local newest = listRows(P, pg.feed)[1]
    if P.expect(newest and newest.d.itemName, "the AH feed shows its latest record") then
      P.see(newest.d.itemName, "a short item name is readable even at minimum width and the largest text")
    end
    local listTop = pg.feed.frame:GetTop()
    local groupTop = pg.groupButton:GetTop()
    P.look("Goblinomics AH activity")
    P.click(pg.flipChip)
    local rows = listRows(P, pg.feed)
    P.expect(#rows > 0, "the fixture has flipped sales")
    for _, row in ipairs(rows) do
      P.expect(row.d.kind == "sold" and row.d.flip ~= nil, "the Flips chip only shows matched sales")
    end
    P.click(pg.viewButtons.other)
    P.eq(pg.other.list.frame:GetTop(), listTop, "the list does not jump at minimum size")
    P.eq(pg.groupButton:GetTop(), groupTop, "Group by stays on the same toolbar row")
    P.look("Goblinomics Other")

    -- The fragment's fold into More: at the minimum window and largest text every chip still fits (nothing folds in
    -- either view), so More must stay out of the way and the chips must sit whole on the second row.
    P.step("every chip fits at the minimum window: no More, chips on their own second row")
    local flow, otherFlow = pg.chipFlow, pg.other.flow
    P.expect(not otherFlow.more:IsShown() and #otherFlow.hidden == 0, "Other: no chip folds into More at minimum size")
    P.click(pg.viewButtons.ah)
    P.expect(not flow.more:IsShown() and #flow.hidden == 0, "Auction House: no chip folds into More at minimum size")
    local chipsTop, rowTop = pg.kindChips.sold:GetTop(), pg.viewButtons.ah:GetTop()
    P.expect(chipsTop < rowTop - pg.viewButtons.ah:GetHeight() + 1, "the chips are on the second row, below the view switch")
    P.expect(pg.flipChip:IsShown() and pg.flipChip:GetTop() == chipsTop, "the Flips chip shares the chips' row")
    for _, k in ipairs({ "sold", "bought", "posted", "expired", "cancelled" }) do
      P.expect(pg.kindChips[k]:IsShown() and pg.kindChips[k]:GetRight() <= pg.bar:GetRight(), "the " .. k .. " chip is whole inside the bar")
    end
    P.click(pg.viewButtons.other)

    P.step("keep Other Activity and its range through the mode switch")
    P.choose(view.rangeDrop, "7 days")
    local count = eventCount(P)
    P.expect(count and count > 0, "Other contains gold in the chosen range")
    P.mode(false)
    P.eq(view.page, "activity", "switching to Ledger mode stays on Activity")
    P.see("SOURCE")
    P.eq(eventCount(P), count, "the same Other history is shown in Ledger mode")
    P.look("Ledger Other after switching modes")
    P.mode(true)
    P.eq(view.page, "activity", "switching to Goblinomics stays on Activity")
    P.eq(eventCount(P), count, "the same Other history is shown in Goblinomics")
    P.click(pg.viewButtons.ah)
    rows = listRows(P, pg.feed)
    local nonSale
    for _, row in ipairs(rows) do if row.d.kind ~= "sold" then nonSale = true; break end end
    P.expect(nonSale, "leaving Goblinomics cleared the flips-only filter")
    P.look("AH activity after returning to Goblinomics")
  end,
}

J[#J + 1] = {
  name = "activity-other-labels",
  title = "A player checks merchant, loot and quest labels in Other Activity",
  covers = { "fal-316-other-labels-p3" },
  features = { "Activity", "What gets counted" },
  boot = { pro = false },
  run = function(P)
    P.open("activity")
    local pg = activity(P)
    P.click(pg.viewButtons.other)
    P.choose(P.view().rangeDrop, "This session")
    local initial = #P.db().other

    P.step("a guild-funded repair leaves no repair cost on the player")
    P.vendor.open({ repair = 900 })
    P.press("repair all with guild funds", RepairAllItems, true)
    P.eq(#P.db().other, initial, "guild funds do not count as the player's repair spend")
    P.money(-150)
    P.vendor.close()
    local row = listRows(P, pg.other.list)[1]
    P.expect(row and row.d.kind == "vendor" and row.d.source == "Vendor" and row.d.amount == -150,
      "the unrelated 1s 50c merchant expense is Vendor, not Repair")
    P.see("Vendors")

    P.step("a node tooltip can name loot only while pointing at the world")
    local guid = "GameObject-0-1-2-3-4-5"
    local function loot(owner, title, gold)
      P.game("the loot window opens under the cursor", function()
        GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
        GameTooltip:SetText(title)
        GameTooltip:Show()
        GameTooltipTextLeft1 = { GetText = function() return title end }
        GameTooltip.GetTooltipData = function() return { guid = guid } end
        P.PG.fireEvent("LOOT_OPENED")
      end)
      P.money(gold * 10000)
      P.event("CHAT_MSG_MONEY", "You loot " .. gold .. " Gold")
      P.event("LOOT_CLOSED")
      P.game("the world tooltip closes", function() GameTooltip:Hide() end)
    end
    P.game("the client has one gold loot slot", function()
      GetNumLootItems = function() return 1 end
      GetLootSlotType = function() return 2 end
      GetLootSourceInfo = function() return guid, 1 end
    end)
    loot(UIParent, "Journey Copper Vein", 3)
    P.see("Journey Copper Vein", "the cursor on the world names the node")
    loot(pg.addButton, "Unrelated Cursor Name", 4)
    row = listRows(P, pg.other.list)[1]
    local newest = row and (row.d.parts and row.d.parts[1] or row.d) -- a run of coins shows folded (Looted × n)
    P.expect(newest and newest.kind == "loot" and newest.source == "Loot" and newest.amount == 40000,
      "a tooltip owned by a button leaves the node's source generic")

    P.step("an opened item gets its name from its bag GUID")
    guid = "Item-0-1-2-3-4-5"
    P.game("the pouch is in the player's backpack", function()
      local bags = C_Container
      local num, info = bags.GetContainerNumSlots, bags.GetContainerItemInfo
      bags.GetContainerNumSlots = function(bag) return bag == 0 and math.max(1, num(bag)) or num(bag) end
      bags.GetContainerItemInfo = function(bag, slot)
        if bag == 0 and slot == 1 then return { hyperlink = "|Hitem:2589::::::::|h[Journey Pouch]|h" } end
        return info(bag, slot)
      end
      ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
      C_Item = C_Item or {}
      C_Item.GetItemGUID = function(loc) if loc.bag == 0 and loc.slot == 1 then return guid end end
    end)
    loot(pg.addButton, "Unrelated Cursor Name", 5)
    row = listRows(P, pg.other.list)[1]
    local tip = row and P.hover(row.f) or ""
    P.expect(tip:find("Journey Pouch", 1, true), "the opened item is found by its bag GUID, not by the cursor tooltip", tip)
    P.expect(not tip:find("Unrelated Cursor Name", 1, true), "the cursor tooltip's name is not the source", tip)
    P.unhover()
    P.notSee("Unrelated Cursor Name")

    P.step("an abandoned quest drops its cached title")
    local title = "Abandoned Journey"
    P.game("the quest log knows the title while accepted", function()
      C_QuestLog = C_QuestLog or {}
      C_QuestLog.GetTitleForQuestID = function(id) if id == 7010 then return title end end
    end)
    P.event("QUEST_ACCEPTED", 7010)
    title = nil
    P.event("QUEST_REMOVED", 7010)
    P.event("QUEST_TURNED_IN", 7010, 0, 60000)
    row = listRows(P, pg.other.list)[1]
    P.expect(row and row.d.kind == "quest" and row.d.source == "Quest" and row.d.amount == 60000,
      "a reward for the same ID with no available title cannot inherit a title from the abandoned quest")
    P.notSee("Abandoned Journey")
    P.look("Other shows the new source labels")
  end,
}

J[#J + 1] = {
  name = "activity-loot-session",
  title = "A player's loot is read once and appears in the active session",
  covers = { "fal-259-recorder-lighter", "fal-259-views" },
  features = { "Activity", "What gets counted" },
  boot = { pro = false },
  run = function(P)
    P.open("activity")
    local pg = activity(P)
    P.click(pg.viewButtons.other)
    P.click(pg.other.toggle)
    P.expect(pg.other.sessionsOn, "the Sessions button opens the sessions list")
    P.see(" sessions    Net ") -- the Sessions footer; its gold-per-hour formula is Goblinomics-only (fal-lean-text)
    local sessions = pg.other.sessions
    local before = listRows(P, sessions)[1]
    if not P.expect(before and before.d.open, "the newest session is the current one") then return end
    P.look("active play session")

    P.step("loot one window with coins and two stacks of linen")
    local linkReads = 0
    local coin = "2 Gold"
    P.game("the client exposes three loot slots", function()
      GetNumLootItems = function() return 3 end
      GetLootSlotType = function(i) return i == 1 and 2 or 1 end
      GetLootSlotInfo = function(i) if i == 1 then return nil, coin, 1 end; return nil, "Linen Cloth", i end
      GetLootSlotLink = function()
        linkReads = linkReads + 1
        return "|Hitem:2589::::::::|h[Linen Cloth]|h"
      end
    end)
    P.event("LOOT_READY")
    P.event("LOOT_OPENED")
    P.eq(linkReads, 2, "LOOT_READY and LOOT_OPENED inspect each item slot once")
    P.event("LOOT_SLOT_CLEARED", 1)
    P.event("CHAT_MSG_MONEY", "You loot " .. coin)
    P.event("LOOT_SLOT_CLEARED", 2)
    P.event("LOOT_SLOT_CLEARED", 3)
    P.event("LOOT_CLOSED")
    local after = listRows(P, sessions)[1]
    if not P.expect(after ~= nil, "the active session is still on screen") then return end
    P.eq(after.d.gold, before.d.gold + 20000, "the session counts the coins once, not both the slot and chat")
    P.eq(after.d.items, before.d.items + 5, "the session counts all five looted units")
    tipHas(P, after.f, tostring(after.d.items) .. " items looted")
    P.look("updated session with the new loot")

    P.step("reopen Sessions with both stacks in history")
    local sessionsAPI, reads = P.A.Sessions, 0
    local price = sessionsAPI.DefaultPrice
    P.click(pg.other.toggle)
    sessionsAPI.DefaultPrice = function(id)
      if id == 2589 then reads = reads + 1 end
      return price(id)
    end
    P.click(pg.other.toggle)
    sessionsAPI.DefaultPrice = price
    P.eq(reads, 1, "one price lookup values both stacks when the Sessions list is built")
    P.eq(listRows(P, sessions)[1].d.itemValue, after.d.itemValue, "reopening Sessions keeps the same item proceeds")
  end,
}

-- The AH feed's columns: the visible key set, and the cells whose text is wider than the room it has.
local function feedColumns(feed)
  local on = {}
  for i, c in ipairs(feed.columns) do
    if not feed.off[i] and feed.headers[i]:IsVisible() then on[c.key] = true end
  end
  return on
end

local function clippedCells(P, feed)
  local out = {}
  for _, row in ipairs(listRows(P, feed)) do
    for i, c in ipairs(feed.columns) do
      local cell = not feed.off[i] and row.f.cells[i]
      local fs = cell and cell.fs
      if fs then
        local full = (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0
        if full > (fs:GetWidth() or 0) + 0.5 then
          out[#out + 1] = string.format("%s %q needs %d px, has %d", c.key, plain(P, fs:GetText() or ""), math.ceil(full), math.floor(fs:GetWidth() or 0))
        end
      end
    end
  end
  return out
end

J[#J + 1] = {
  name = "activity-names-small",
  title = "At the largest text in the smallest window, Activity keeps item and character names whole in both modes",
  covers = { "fal-332-activity-names" },
  features = { "Activity" },
  boot = { pro = false, size = "840x498", text = "largest" },
  run = function(P)
    local feed
    local function names(where, pro)
      local rows = listRows(P, feed)
      P.expect(#rows > 3, where .. ": the feed lists rows (" .. #rows .. ")")
      local clipped = clippedCells(P, feed)
      P.expect(#clipped == 0, where .. ": a cell is cut short: " .. table.concat(clipped, "; ", 1, math.min(#clipped, 3)))
      local on = feedColumns(feed)
      for _, k in ipairs({ "t", "kind", "itemName", "qty", "amount", "char" }) do
        P.expect(on[k], where .. ": the " .. k .. " column stays")
      end
      if pro then
        P.expect(not on.unit, where .. ": Unit gives way to the names at this size")
        P.notSee("UNIT", where .. ": the Unit heading is gone with its column")
      end
      P.expect((on.flipNet or false) == pro, where .. ": Flip " .. (pro and "stays after Unit gives way" or "belongs to Goblinomics only"))
      P.see("ITEM"); P.see("CHARACTER")
      for _, r in ipairs(rows) do
        P.expect(not (r.d.itemName or ""):find("%.%.%.$"), where .. ": the item name " .. tostring(r.d.itemName) .. " is whole")
      end
      for i = 1, math.min(#rows, 4) do
        P.see(plain(P, rows[i].d.itemName), where .. ": row " .. i .. " names its item")
        if rows[i].d.char ~= "" then P.see(rows[i].d.char, where .. ": row " .. i .. " names its character in full") end
      end
    end

    P.step("Ledger: open the Auction House feed")
    P.open("activity")
    local pg = activity(P)
    P.click(pg.viewButtons.ah)
    feed = pg.feed
    names("Ledger", false)
    P.look("Ledger Activity names at the largest text")

    P.step("Goblinomics: Flip stays and the row tooltip keeps the Flip line")
    P.mode(true)
    P.eq(P.view().page, "activity", "the mode switch stays on Activity")
    names("Goblinomics", true)
    local flipped
    for _, r in ipairs(listRows(P, feed)) do if r.d.flip ~= nil then flipped = r; break end end
    if P.expect(flipped, "the feed has a flipped sale") then
      local tip = P.hover(flipped.f) or ""
      P.expect(tip:find("Flip:", 1, true), "the row tooltip still carries the Flip line", tip)
      P.unhover()
    end
    P.look("Goblinomics Activity names at the largest text")

    P.step("the normal text size brings every column back")
    P.textSize("normal")
    local on = feedColumns(feed)
    P.expect(on.unit and on.flipNet, "at the normal text size Unit and Flip show in Goblinomics")
    P.see("UNIT")
    P.mode(false)
    on = feedColumns(feed)
    P.expect(on.unit and not on.flipNet, "at the normal text size Ledger shows Unit")
    P.look("Ledger Activity at the normal text size")
    P.eq(#clippedCells(P, feed), 0, "no cell is cut short at the normal size")
  end,
}

J[#J + 1] = {
  name = "activity-filters-small",
  title = "A player at the smallest window and largest text picks a character and an auction house in Filters",
  covers = { "fal-335-filters-width", "fal-337-filters-width" },
  features = { "Activity" },
  boot = { pro = false, size = "840x498", text = "largest" },
  run = function(P)
    -- The Filters button's label is drawn whole: its text fits the text's own box and is on screen, not cut to "Filters..."
    local function labelWhole(want, where)
      local b = P.view().filters
      P.eq(b:GetText(), want, where .. ": the button reads " .. want)
      local lay = P.PG.textLayout(b.fs, b.fs:GetWidth())
      P.expect(not lay.cut and #lay.lines == 1 and lay.w <= b.fs:GetWidth() + 0.5,
        where .. ": \"" .. want .. "\" is cut off (needs " .. lay.w .. " in " .. b.fs:GetWidth() .. ", " .. #lay.lines .. " lines)")
      P.expect(b.fs:GetUnboundedStringWidth() + 16 <= b:GetWidth() + 0.5,
        where .. ": \"" .. want .. "\" leaves its padding in the button (text " .. b.fs:GetUnboundedStringWidth() .. " in " .. b:GetWidth() .. ")")
      P.see(want, where .. ": \"" .. want .. "\" is not drawn whole on screen")
    end
    P.step("open Activity")
    P.open("activity")
    local pg = activity(P)
    local all = eventCount(P)
    P.expect(all and all > 0, "the history is listed", tostring(all))
    local base = pg:BaseEvents().events
    local char
    for _, e in ipairs(base) do if e.char ~= "" then char = e.char; break end end
    if not P.expect(char ~= nil, "the history has a character to pick") then return end
    local function chars() local n = 0; for _, e in ipairs(base) do if e.char == char then n = n + 1 end end; return n end

    P.step("pick a character, then an auction house, in the Filters menu")
    P.choose(P.view().filters, char)
    local afterChar = eventCount(P)
    P.eq(afterChar, chars(), "the character filter narrows the rows")
    labelWhole("Filters (1)", "one filter picked")
    P.click(P.view().filters)
    local chosen, seenDivider = nil, false
    for _, e in ipairs(P.menu()) do
      if e.label == "All available" then seenDivider = true
      elseif seenDivider and not chosen then chosen = e.label end
    end
    if not P.expect(chosen ~= nil, "Filters lists an auction house for this character") then P.escape(); return end
    P.pick(chosen)
    P.eq(P.view().filters:GetText(), "Filters (2)", "the Filters button shows the count of both filters")
    labelWhole("Filters (2)", "both filters picked")
    local afterAh = eventCount(P)
    P.expect(afterAh and afterAh > 0 and afterAh <= afterChar, "both filters apply: rows narrowed (" .. tostring(afterAh) .. ")")
    P.expect(afterAh < all, "the two filters leave fewer rows than the whole history")
    for _, r in ipairs(listRows(P, pg.feed)) do P.eq(r.d.char, char, "every shown event is for the picked character") end
    P.look("filters two chosen small window")
  end,
}

-- FAL-379: the Other gold a player sees across a /reload, a group loot, two equal gold mails and a disenchant.
J[#J + 1] = {
  name = "activity-other-recorder-fixes",
  title = "A player reloads, loots coin in a group, opens two equal gold mails and disenchants, and Other counts each once",
  covers = { "fal-379-recorder" },
  features = { "Activity", "What gets counted" },
  boot = { pro = false },
  run = function(P)
    local function otherRows(kind, amount)
      local n = 0
      for _, r in ipairs(listRows(P, activity(P).other.list)) do
        if r.d.kind == kind and (not amount or r.d.amount == amount) then n = n + 1 end
      end
      return n
    end
    P.open("activity")
    local pg = activity(P)
    P.click(pg.viewButtons.other)
    P.choose(P.view().rangeDrop, "This session")

    P.step("loot gold, then /reload: This session still holds it")
    P.loot.open(30000, "Journey Boar", "Creature")
    P.loot.take()
    P.loot.close()
    P.wait(4)
    P.eq(otherRows("loot", 30000), 1, "the 3g loot is in This session")
    local start = P.db().sessionStart
    P.wait(10)
    -- the client's order on a /reload: PLAYER_LOGIN carries nothing, PLAYER_ENTERING_WORLD says it is a reload
    P.event("PLAYER_LOGIN")
    P.event("PLAYER_ENTERING_WORLD", false, true)
    P.eq(P.db().sessionStart, start, "a /reload keeps the session's start")
    P.choose(P.view().rangeDrop, "This session")
    P.eq(otherRows("loot", 30000), 1, "the loot from before the /reload is still in This session")
    P.look("this session after a reload")

    P.step("in a party, take a corpse's 6g: only the 1g 20s share books")
    P.loot.open(60000, "Journey Wolf", "Creature")
    P.event("LOOT_SLOT_CLEARED", 1)
    P.money(12000)
    P.event("CHAT_MSG_MONEY", "Your share of the loot is 1 Gold, 20 Silver.")
    P.loot.close()
    P.wait(4) -- past the slot's fallback window
    P.eq(otherRows("loot", 12000), 1, "the share is one Loot row")
    P.eq(otherRows("loot", 60000), 0, "the corpse's whole coin is not booked beside it")
    P.see("group share")
    P.look("group share once")

    P.step("Open All on two equal gold mails from an alt: both book")
    P.mail.add({ sender = "Journeyalt", subject = "Gold", money = 50000 })
    P.mail.add({ sender = "Journeyalt", subject = "Gold", money = 50000 })
    P.mail.open()
    P.wait(1)
    P.mail.clickTake(1)
    P.wait(1) -- the inbox updates and the second mail moves up to the first row
    P.mail.clickTake(1)
    P.wait(1)
    P.mail.close()
    P.eq(otherRows("mail", 50000), 2, "both 5g mails are in Other")
    P.look("two equal gold mails")

    P.step("disenchant: the dust does not raise the session's items")
    P.click(pg.other.toggle)
    P.expect(pg.other.sessionsOn, "the Sessions button opens the sessions list")
    P.see(" sessions    Net ")
    local before = listRows(P, pg.other.sessions)[1]
    if not P.expect(before and before.d.open, "the newest session is the current one") then return end
    local loots = #P.db().loot
    P.game("disenchanting opens a loot window on the item", function()
      GetNumLootItems = function() return 1 end
      GetLootSlotType = function() return 1 end
      GetLootSlotInfo = function() return nil, "Strange Dust", 2 end
      GetLootSlotLink = function() return "|Hitem:10940::::::::|h[Strange Dust]|h" end
      GetLootSourceInfo = function() return "Item-0-0-0-0-0-00000ABC", 2 end
    end)
    P.event("LOOT_READY")
    P.event("LOOT_OPENED")
    P.event("LOOT_SLOT_CLEARED", 1)
    P.event("LOOT_CLOSED")
    P.wait(4)
    local rec = P.db().loot[loots + 1]
    P.expect(rec and rec.source == "item", "the dust is recorded as loot from an item")
    local after = listRows(P, pg.other.sessions)[1]
    if not P.expect(after ~= nil, "the active session is still on screen") then return end
    P.eq(after.d.items, before.d.items, "the session's items do not count the dust")
    P.eq(after.d.itemValue, before.d.itemValue, "nor its item value")
    P.look("session after a disenchant")
  end,
}

return J

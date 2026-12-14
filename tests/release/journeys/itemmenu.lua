-- The item right-click menu (FAL-321): a right-click on an item row anywhere opens one menu (Add to shopping list, Add to
-- Market watch, Search on the AH now, Open in Market, Keep, Ignore). The Shopping list window (quantity, prices, Search on
-- AH), the Market watch and the search work from it, nothing is written until the player picks an entry, and nothing is
-- ever written to Auctionator's list "Ledger Shopping" (FAL-373: the list stays on the Ledger's side).
local SHOP = "Ledger Shopping"

-- ---------------------------------------------------------------- helpers (local: a journey file stands alone)
local function plain(P, s) return (P.Ids.plain(tostring(s))) end

-- The data rows a list shows, top to bottom: { f = row frame, d = its data }.
local function listRows(P, list)
  local out = {}
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if type(d) == "table" and d.itemID then out[#out + 1] = { f = c.f, d = d, y = c.y } end
  end
  table.sort(out, function(a, b) return a.y > b.y end)
  return out
end

local function labels(P)
  local out = {}
  for _, e in ipairs(P.menu()) do out[#out + 1] = e.label end
  return out
end

-- The open menu holds the entries of `want` (labels, exact) in that order, anywhere among others.
local function menuHasInOrder(P, want, what)
  local have, at = labels(P), 0
  for _, w in ipairs(want) do
    local found
    for i = at + 1, #have do if have[i] == w then found = i; break end end
    if not found then
      P.expect(false, what .. ": the menu lacks \"" .. w .. "\" after position " .. at .. " (menu: " .. table.concat(have, " | ") .. ")")
      return false
    end
    at = found
  end
  return true
end

-- Chat lines said since index `mark`, one text.
local function chatSince(P, mark)
  local out = {}
  for i = mark + 1, #P.PG.chat do
    local line = plain(P, P.PG.chat[i])
    -- the playground's own notes on Auctionator's lists are not the add-on talking to the player
    if not line:find("^%[playground%]") then out[#out + 1] = line end
  end
  return table.concat(out, "\n")
end

-- What Auctionator's side holds: its list "Ledger Shopping", which the add-on no longer makes (nil).
local function shopList(P) return P.PG.data.shoppingLists[SHOP] end

-- Auctionator and the Auction House as the server: every write to the list "Ledger Shopping" (there should be none) and
-- every Auction House search the add-on sends (rec.searches: one exact name, rec.advanced: the temporary search with
-- quantities), each with whether a press of the player's made it.
local function recorder(P)
  local rec = { writes = {}, searches = {}, advanced = {} }
  P.game("Auctionator records what the add-on asks of it", function()
    local api = Auctionator.API.v1
    for _, key in ipairs({ "CreateShoppingList", "AlterShoppingListItem", "DeleteShoppingListItem", "DeleteShoppingList" }) do
      local orig = api[key]
      if type(orig) == "function" then
        api[key] = function(caller, listName, ...)
          if listName == SHOP then rec.writes[#rec.writes + 1] = { call = key, press = P.Guard.depth > 0 } end
          return orig(caller, listName, ...)
        end
      end
    end
    local lm = Auctionator.Shopping and Auctionator.Shopping.ListManager
    if lm and lm.Delete then
      local del = lm.Delete
      lm.Delete = function(self, listName)
        if listName == SHOP then rec.writes[#rec.writes + 1] = { call = "Delete", press = P.Guard.depth > 0 } end
        return del(self, listName)
      end
    end
    api.MultiSearchExact = function(_, names)
      rec.searches[#rec.searches + 1] = { names = names, press = P.Guard.depth > 0 }
    end
    api.MultiSearchAdvanced = function(_, terms)
      rec.advanced[#rec.advanced + 1] = { terms = terms, press = P.Guard.depth > 0 }
    end
  end)
  -- every write so far was made by a press
  function rec.allPressed()
    for _, w in ipairs(rec.writes) do if not w.press then return false, w.call end end
    return true
  end
  return rec
end

local ENTRIES_CLOSED = { "Add to shopping list", "Add to Market watch", "Search on the AH now (Auction House closed)",
  "Open in Market", "Keep this item", "Ignore this item" }

-- Right-clicks a row, reads the menu without picking anything: the entries in the documented order, and nothing
-- written to the shopping list, the Market watch or the search because of the click that opened it.
local function openMenu(P, rec, row, itemID, what, watched)
  local A = P.A
  local st = P.db().settings
  local nWatch, nList, nWrites, nSearch, mark = #A.Watch.All(st), A.Shopping.Count(P.db()), #rec.writes, #rec.searches, #P.PG.chat
  P.rightClick(row)
  if not P.expect(P.menuOpen(), what .. ": a right-click on the item row opens a menu") then return false end
  local want = { "Add to shopping list", watched and "Remove from Market watch" or "Add to Market watch",
    "Search on the AH now (Auction House closed)", "Open in Market", "Keep this item", "Ignore this item" }
  menuHasInOrder(P, want, what)
  P.eq(#A.Watch.All(st), nWatch, what .. ": opening the menu changes no Market watch")
  P.eq(A.Shopping.Count(P.db()), nList, what .. ": opening the menu adds nothing to the shopping list")
  P.eq(#rec.writes, nWrites, what .. ": opening the menu writes no Auctionator list")
  P.eq(#rec.searches, nSearch, what .. ": opening the menu searches nothing")
  P.eq(chatSince(P, mark), "", what .. ": opening the menu says nothing in chat")
  return true
end

-- Adds the item to the shopping list from its row's menu: the list holds it, Auctionator's lists are not written, and the
-- entry now reads Remove.
local function addToShopping(P, rec, row, itemID, name, what)
  local A = P.A
  P.expect(not A.Shopping.Has(P.db(), itemID), what .. ": " .. name .. " starts off the shopping list")
  local writes, mark = #rec.writes, #P.PG.chat
  P.rightClick(row)
  P.pick("Add to shopping list")
  P.expect(A.Shopping.Has(P.db(), itemID), what .. ": Add to shopping list put " .. name .. " on the list")
  P.expect(shopList(P) == nil and #rec.writes == writes, what .. ": nothing is written to Auctionator's list \"" .. SHOP .. "\"")
  P.expect(chatSince(P, mark):find("added to the shopping list", 1, true), what .. ": chat says it was added: " .. chatSince(P, mark))
  P.expect(not (A.UI.ShoppingFrame() and A.UI.ShoppingFrame():IsShown()), what .. ": adding an item does not open the window")
  P.rightClick(row)
  P.expect(menuHasInOrder(P, { "Remove from shopping list" }, what), what .. ": the entry now says Remove")
  P.escape()
end

local function minimapMenu(P, entry)
  local b = AHLedgerMinimapButton
  if P.window():IsShown() then P.slash("/fal") end -- the Ledger window lies over the minimap button
  P.rightClick(b)
  P.pick(P.A.L[entry])
end

-- ---------------------------------------------------------------- journeys
local J = {}

J[#J + 1] = {
  name = "itemmenu-pages",
  title = "A player right-clicks item rows on Activity, Market, Bags and Stats, fills the shopping list and the Market watch",
  covers = { "fal-321-item-menu" },
  features = { "Selling", "Activity", "Stats" },
  boot = { pro = false },
  run = function(P)
    local A, PG = P.A, P.PG
    local rec = recorder(P)
    P.expect(shopList(P) == nil, "Auctionator has no list \"" .. SHOP .. "\"")

    -- Activity: the feed row of an item the player does not watch yet
    P.step("right-click an Activity row")
    P.open("activity")
    local feed = P.view().pages.activity.feed
    local row
    for _, r in ipairs(listRows(P, feed)) do
      if not A.UI.ItemWatched(r.d.itemID) then row = r; break end
    end
    if not P.expect(row, "the Activity feed lists an item that is not on the Market watch") then return end
    local watchedItem, watchedName = row.d.itemID, row.d.itemName
    local key = tostring(watchedItem)
    if not openMenu(P, rec, row.f, watchedItem, "Activity row", false) then return end
    P.expect(labels(P)[1] == watchedName or P.menu()[1].label:find(watchedName, 1, true), "the menu opens with the item's name")
    menuHasInOrder(P, { "Open item", "Edit quantity / amount...", "Add to shopping list", "Open in Market", "Keep this item" },
      "Activity row (its own entries stay)")
    P.look("Activity item menu")

    P.step("the search entry is greyed out with the Auction House closed")
    P.pick("Search on the AH now (Auction House closed)")
    P.expect(P.menuOpen(), "a greyed-out search entry leaves the menu open")
    P.eq(#rec.searches, 0, "the greyed-out search entry sends no search")
    P.eq(chatSince(P, #PG.chat), "", "and says nothing")

    P.step("Add to Market watch from the Activity row")
    P.expect(A.Watch.GroupOf(P.db().settings, key) == nil, watchedName .. " starts off the Market watch")
    P.pick("Add to Market watch")
    P.expect(A.Watch.GroupOf(P.db().settings, key) ~= nil, "Add to Market watch put " .. watchedName .. " on the watchlist")
    P.rightClick(row.f)
    menuHasInOrder(P, { "Remove from Market watch" }, "Activity row")
    P.escape()

    P.step("Add to shopping list from the Activity row")
    addToShopping(P, rec, row.f, watchedItem, watchedName, "Activity row")

    -- Market: the watched item is on the list; its menu has the shared entries after the group ones
    P.step("the Market watch shows the item; its row menu")
    P.open("market")
    local mv = P.view().pages.market
    P.click({ text = "All watched", within = mv.groupList })
    P.expect(P.has({ text = watchedName, within = mv.results.frame }), "the Market watchlist lists " .. watchedName)
    P.rightClick({ text = watchedName, within = mv.results.frame })
    menuHasInOrder(P, { "Remove from shopping list", "Remove from Market watch", "Open in Market", "Keep this item", "Ignore this item" },
      "Market row")
    P.pick("Remove from Market watch")
    P.expect(A.Watch.GroupOf(P.db().settings, key) == nil, "Remove from Market watch takes " .. watchedName .. " off the watchlist")
    P.notSee(watchedName, "the Market list no longer shows " .. watchedName)
    local linenRow = { text = "Linen Cloth", within = mv.results.frame }
    if openMenu(P, rec, linenRow, 2589, "Market row", true) then
      P.pick("Add to shopping list")
      P.expect(A.Shopping.Has(P.db(), 2589), "Market row: Linen Cloth is on the shopping list")
    end

    -- Bags
    P.step("right-click a Bags row")
    -- the lightweight playground omits the bag-tooltip methods from its standalone boot
    GameTooltip.SetBagItem = function(tip, bag, slot)
      local item = C_Container.GetContainerItemInfo(bag, slot)
      if item then tip:SetHyperlink(item.hyperlink) end
    end
    GameTooltip.IsForbidden = function() return false end
    P.open("bags")
    P.wait(1)
    local bagRow
    for _, col in ipairs(P.view().pages.bags.columns.cols) do
      for _, r in ipairs(col.rows) do
        if r:IsVisible() and r.e and r.e.it and r.e.it.itemID == 14047 then bagRow = r end
      end
    end
    if P.expect(bagRow, "Bags lists Runecloth") and openMenu(P, rec, bagRow, 14047, "Bags row", A.UI.ItemWatched(14047)) then
      P.pick("Add to shopping list")
      P.expect(A.Shopping.Has(P.db(), 14047), "Bags row: Runecloth is on the shopping list")
    end

    -- Stats > By item
    P.step("right-click a Stats By item row")
    P.open("stats")
    local page = P.view().pages.stats
    P.click(page.rows.items)
    local srow
    for _, r in ipairs(listRows(P, page.itemList)) do
      if not A.Shopping.Has(P.db(), r.d.itemID) then srow = r; break end
    end
    if P.expect(srow, "Stats By item lists an item") then
      local id, name = srow.d.itemID, srow.d.itemName
      P.rightClick(srow.f)
      menuHasInOrder(P, { "Set cost per unit...", "Add to shopping list", "Open in Market", "Keep this item", "Ignore this item" }, "Stats row")
      P.pick("Add to shopping list")
      P.expect(A.Shopping.Has(P.db(), id), "Stats row: " .. name .. " is on the shopping list")
    end
    P.eq(A.Shopping.Count(P.db()), 4, "four rows on four pages put four items on the list")
    P.eq(#rec.writes, 0, "nothing was written to \"" .. SHOP .. "\"")
  end,
}

-- The first `n` distinct items of the Activity feed, as rows { f, d }, top to bottom.
local function feedItems(P, n)
  P.open("activity")
  local out, seen = {}, {}
  for _, r in ipairs(listRows(P, P.view().pages.activity.feed)) do
    if not seen[r.d.itemID] then
      seen[r.d.itemID] = true
      out[#out + 1] = r
      if #out == n then break end
    end
  end
  return out
end

local function shopWindow(P) return P.A.UI.ShoppingFrame() end
local function shopRows(P)
  local w, out = shopWindow(P), {}
  for _, r in ipairs(w and w.rows or {}) do if r:IsShown() then out[#out + 1] = r end end
  return out
end

-- The click spot of a row that is not its middle (the quantity box): the item's name, as pixels from the row's middle.
local function nameAt(row)
  local rx, ry = row:GetCenter()
  local nx, ny = row.name:GetCenter()
  return { dx = nx - rx, dy = ny - ry }
end

J[#J + 1] = {
  name = "itemmenu-shopping-window",
  title = "A player opens the Shopping list window, sets quantities, searches from it, takes items off, and finds it after a reload",
  covers = { "fal-321-item-menu", "fal-373-shopping-qty" },
  features = { "Selling" },
  boot = { pro = false },
  phases = {
    function(P)
      local A, PG = P.A, P.PG
      local rec = recorder(P)
      P.step("put three Activity items on the shopping list")
      local rows = feedItems(P, 3)
      if not P.expect(#rows == 3, "the Activity feed lists three different items") then return end
      local names = {}
      for i, r in ipairs(rows) do
        names[i] = r.d.itemName
        P.rightClick(r.f)
        P.pick("Add to shopping list")
      end
      P.eq(A.Shopping.Count(P.db()), 3, "three items are on the list")
      P.expect(not (shopWindow(P) and shopWindow(P):IsShown()), "the window does not open by itself")
      P.expect(shopList(P) == nil, "Auctionator gets no list")

      P.step("open the window from the minimap button")
      minimapMenu(P, "Shopping list")
      local w = shopWindow(P)
      if not P.expect(w and w:IsShown(), "the minimap menu's Shopping list opens the window") then return end
      P.eq(#shopRows(P), 3, "the window has one row per item")
      for i, name in ipairs(names) do
        P.expect(plain(P, shopRows(P)[i].name:GetText()):find(name, 1, true), "row " .. i .. " is " .. name .. ", in the order added")
        P.see(name)
      end
      P.notSee("Nothing on the list", "the empty text goes once there are items")
      P.notSee("Click an item to search it on the Auction House", "the help text is gone")
      P.look("shopping list window", { w })

      P.step("a click on a row with the Auction House closed")
      local tip = P.hover(shopRows(P)[1], nameAt(shopRows(P)[1]))
      P.expect(tip and tip:find("search the Auction House (closed now)", 1, true), "the row tooltip says the search needs the AH", tip)
      P.unhover()
      local mark = #PG.chat
      P.click(shopRows(P)[1], nameAt(shopRows(P)[1]))
      P.expect(chatSince(P, mark):find("can't search the Auction House: Auction House closed", 1, true), "chat says the Auction House is closed: " .. chatSince(P, mark))
      P.eq(#rec.searches, 0, "no search is sent")

      P.step("a click on a row with the Auction House open")
      P.ah(true)
      P.click(shopRows(P)[2], nameAt(shopRows(P)[2]))
      P.eq(#rec.searches, 1, "the click sends one search")
      P.expect(rec.searches[1] and rec.searches[1].names[1] == names[2], "it searches " .. names[2])
      P.expect(rec.searches[1] and rec.searches[1].press, "the search is the player's click")
      P.ah(false)

      P.step("Search on AH needs the Auction House")
      local search = w.search
      P.expect(not search:IsEnabled(), "with the AH closed the button is greyed out")
      local why = P.hover(search) or ""
      P.expect(why:find("Open the AH first", 1, true), "the greyed-out button says why", why)
      P.ah(true)
      P.expect(search:IsEnabled() and plain(P, search:GetText()) == "Search on AH", "with the AH open the button is on")
      P.type(shopRows(P)[2].qty.edit, "4", { enter = true })
      P.eq(A.Shopping.Items(P.db())[2].qty, 4, "the second row's quantity box saves 4")
      P.click(search)
      P.eq(#rec.advanced, 1, "the button sends one temporary search")
      local terms = rec.advanced[1] and rec.advanced[1].terms or {}
      P.eq(#terms, 3, "with every entry")
      P.expect(terms[2] and terms[2].searchString == names[2] and terms[2].isExact == true and terms[2].quantity == 4, "each exact, with its quantity")
      P.expect(rec.advanced[1] and rec.advanced[1].press, "the search is the player's click")
      P.ah(false)
      P.expect(not search:IsEnabled(), "closing the AH greys the button out again")

      P.step("take items off")
      local first = rows[1].d.itemID
      P.click(shopRows(P)[1].remove)
      P.expect(not A.Shopping.Has(P.db(), first), "x takes " .. names[1] .. " off the list")
      P.eq(#shopRows(P), 2, "the window closes the gap")
      P.expect(plain(P, shopRows(P)[1].name:GetText()):find(names[2], 1, true), "the next item moves up")
      P.rightClick(shopRows(P)[1], nameAt(shopRows(P)[1]))
      P.pick("Remove from shopping list")
      P.eq(#shopRows(P), 1, "the item menu's Remove takes the second item off")
      P.eq(#rec.writes, 0, "nothing was written to Auctionator's lists")

      P.step("close the window and bring it back with /fal shopping")
      P.click(w.CloseButton or { text = "x", within = w })
      P.expect(not w:IsShown(), "the close button closes the window")
      P.slash("/fal shopping")
      P.expect(w:IsShown() and #shopRows(P) == 1, "/fal shopping opens it with the item left")
    end,
    function(P)
      local A = P.A
      P.step("the list is still there after a reload")
      P.expect(A.Shopping.Count(P.db()) == 1, "one item stays on the saved list")
      P.slash("/fal shopping")
      local w = shopWindow(P)
      if not P.expect(w and w:IsShown(), "/fal shopping opens the window") then return end
      P.eq(#shopRows(P), 1, "the window shows the saved item")
      local name = plain(P, shopRows(P)[1].name:GetText())
      P.see(name)
      P.step("take the last item off")
      P.click(shopRows(P)[1].remove)
      P.eq(A.Shopping.Count(P.db()), 0, "the list is empty")
      P.see("Nothing on the list")
      P.eq(#shopRows(P), 0, "no rows are left")
      P.expect(shopList(P) == nil, "Auctionator still has no list \"" .. SHOP .. "\"")
    end,
  },
}

J[#J + 1] = {
  name = "itemmenu-ah-open",
  title = "At the Auction House a right-click on a panel row searches, and a shopping add writes nothing to Auctionator",
  covers = { "fal-321-item-menu" },
  features = { "Selling" },
  boot = { pro = false },
  run = function(P)
    local A, PG = P.A, P.PG
    local rec = recorder(P)
    P.step("open the Auction House and right-click a Recent row")
    P.ah(true)
    local panel = A.UI.AHPanelFrame()
    for _, tab in ipairs(panel.tabs) do
      if tab.key == "recent" then P.click(tab) end
    end
    P.eq(panel.section.name:GetText(), "Recent", "the Recent side tab opens Recent (the panel opens on Bags)")
    local rows = {}
    for _, r in ipairs(panel.rows) do
      if r:IsVisible() and r.e and r.e.itemID then rows[#rows + 1] = r end
    end
    if not P.expect(#rows >= 2, "the Ledger panel's Recent tab lists two items") then return end
    local first, second = rows[1], rows[2]
    local id, name = first.e.itemID, A.Market.NameOf(first.e.itemID)
    local id2, name2 = second.e.itemID, A.Market.NameOf(second.e.itemID)
    P.expect(id ~= id2, "the two rows are different items")
    P.rightClick(first)
    if not P.expect(P.menuOpen(), "a right-click on the panel row opens the item menu") then return end
    menuHasInOrder(P, { "Add to shopping list", "Add to Market watch", "Search on the AH now", "Open in Market", "Keep this item",
      "Ignore this item" }, "AH panel row")
    P.look("AH panel item menu")

    P.step("Search on the AH now with the Auction House open")
    P.pick("Search on the AH now")
    P.eq(#rec.searches, 1, "the entry sends one search")
    P.expect(rec.searches[1] and rec.searches[1].names[1] == name, "it searches " .. tostring(name))
    P.expect(rec.searches[1] and rec.searches[1].press, "the search is the player's click")

    P.step("Add to shopping list while the Auction House is open")
    local mark = #PG.chat
    P.rightClick(first)
    P.pick("Add to shopping list")
    P.expect(A.Shopping.Has(P.db(), id), name .. " is on the Ledger's list")
    P.expect(shopList(P) == nil, "Auctionator's list \"" .. SHOP .. "\" is not created while the AH is open")
    P.eq(#rec.writes, 0, "nothing is written to it while the AH is open")
    P.expect(chatSince(P, mark):find("added to the shopping list", 1, true), "chat says it was added: " .. chatSince(P, mark))
    P.rightClick(second)
    P.pick("Add to shopping list")
    P.expect(A.Shopping.Has(P.db(), id2) and shopList(P) == nil, "a second add writes nothing either")

    P.step("Open in Market from the panel row")
    P.rightClick(first)
    P.pick("Open in Market")
    P.expect(P.window():IsShown(), "Open in Market shows the Ledger window")
    P.eq(P.view().page, "market", "the window is on Market")
    P.eq(P.view().pages.market.sel, tostring(id), "Market selects " .. name)

    P.step("right-click a row on the panel's Bags tab")
    -- the lightweight playground omits the bag-tooltip methods from its standalone boot
    GameTooltip.SetBagItem = function(tip, bag, slot)
      local item = C_Container.GetContainerItemInfo(bag, slot)
      if item then tip:SetHyperlink(item.hyperlink) end
    end
    GameTooltip.IsForbidden = function() return false end
    local tab
    for _, t in ipairs(panel.tabs) do if t.key == "bags" then tab = t end end
    if P.expect(tab, "the panel has a Bags tab") then
      P.click(tab)
      local bagRow
      for _, r in ipairs(panel.bags.rows) do
        if not bagRow and r:IsVisible() and r.e and r.e.it and r.e.it.itemID then bagRow = r end
      end
      if P.expect(bagRow, "the Bags tab lists an item") then
        local posts = P.calls("PostItem") + P.calls("PostCommodity")
        P.rightClick(bagRow)
        P.expect(P.menuOpen(), "a right-click on a Bags tab row opens the item menu")
        menuHasInOrder(P, { "Add to shopping list", "Search on the AH now", "Open in Market", "Keep this item" }, "AH Bags tab row")
        P.eq(#rec.searches, 1, "opening the menu sends no search")
        P.eq(P.calls("PostItem") + P.calls("PostCommodity"), posts, "and posts nothing")
        P.escape()
      end
    end

    P.step("close the Auction House")
    P.ah(false)
    P.wait(0.5)
    P.expect(shopList(P) == nil and A.Shopping.Has(P.db(), id) and A.Shopping.Has(P.db(), id2), "once the AH is closed both items are still on the Ledger's list only")
    P.eq(#rec.writes, 0, "and nothing was written to Auctionator")
    P.eq(#rec.searches, 1, "no further search was sent")
  end,
}

-- The row of a window list (a Lists.lua list: row.data is the row's data) matching pred, or nil.
local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if type(d) == "table" and pred(d) then return c.f end
  end
end

-- Every Auctionator list the Ledger keeps for a tool (Disenchant, Vendor, Crates, Crafts, Writs) with its length: a
-- left-click on a deal row writes one of them, a right-click must not. Targets and Shopping are the add-on's own.
local function toolLists(P)
  local out = {}
  for name, list in pairs(P.PG.data.shoppingLists) do
    if name ~= "Ledger Targets" and name ~= SHOP then out[#out + 1] = name .. "=" .. #list end
  end
  table.sort(out)
  return table.concat(out, ",")
end

J[#J + 1] = {
  name = "itemmenu-goblinomics",
  title = "A right-click on a Disenchant, Vendor, Crates, Crafts, Plan or Sniper row opens the item menu, not the row's own action",
  covers = { "fal-321-item-menu" },
  features = { "Goblinomics tools", "Selling" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local rec = recorder(P)
    local function page() return P.view().pages.goldmaking end

    -- opens the menu on a row of the tool and reads that nothing else happened
    local function rightClickDeal(key, label, list, pred)
      P.step(label .. ": right-click a row")
      P.open(key)
      P.wait(3) -- Disenchant and Vendor walk Auctionator's prices over a few frames
      local row = rowOf(P, list(), pred or function() return true end)
      if not P.expect(row, label .. " lists a row with an item") then return end
      local d = row.data
      local name = d.itemName or d.name
      local before, tab, count = toolLists(P), A.DB.Get().settings.goldTab, A.Shopping.Count(P.db())
      P.rightClick(row)
      if not P.expect(P.menuOpen(), label .. ": a right-click opens a menu") then return end
      P.expect(P.menu()[1].label == name, label .. ": the menu opens with the item's name " .. tostring(name) .. ", not " .. tostring(P.menu()[1].label))
      menuHasInOrder(P, { "Add to shopping list", "Add to Market watch", "Search on the AH now (Auction House closed)",
        "Open in Market", "Keep this item", "Ignore this item" }, label)
      P.eq(toolLists(P), before, label .. ": the right-click put nothing on the tool's own shopping list")
      P.eq(A.DB.Get().settings.goldTab, tab, label .. ": the page stays on " .. key)
      P.eq(A.Shopping.Count(P.db()), count, label .. ": the right-click adds nothing to the Ledger shopping list")
      return row, d, name
    end

    -- Disenchant: the menu adds to the Ledger's shopping list and leaves the deal's own list alone; no Auctionator list
    local row, d, name = rightClickDeal("de", "Disenchant", function() return page().de.list end, function(r) return r.itemID and r.profit > 0 end)
    if row then
      local writes = #rec.writes
      P.pick("Add to shopping list")
      P.expect(A.Shopping.Has(P.db(), d.itemID), "Disenchant: " .. name .. " is on the Ledger shopping list")
      P.expect(P.PG.data.shoppingLists["Ledger Disenchant"] == nil, "Disenchant: the deal's own list \"Ledger Disenchant\" is still not made")
      P.expect(page().de.frame:IsVisible(), "Disenchant: the tool stays open")
      P.expect(shopList(P) == nil and #rec.writes == writes, "Disenchant: nothing is written to Auctionator's list \"" .. SHOP .. "\"")
    end

    -- Vendor: Add to Market watch
    row, d, name = rightClickDeal("vendor", "Vendor", function() return page().vd.list end, function(r) return r.itemID end)
    if row then
      local key = tostring(d.itemID)
      local watched = A.Watch.GroupOf(P.db().settings, key) ~= nil
      P.expect(not watched, "Vendor: " .. name .. " starts off the Market watch")
      P.pick(watched and "Remove from Market watch" or "Add to Market watch")
      P.expect(A.Watch.GroupOf(P.db().settings, key) ~= nil, "Vendor: the entry put " .. name .. " on the Market watch")
      P.expect(P.PG.data.shoppingLists["Ledger Vendor"] == nil, "Vendor: the deal's own list \"Ledger Vendor\" is still not made")
    end

    rightClickDeal("crates", "Crates", function() return page().cr.list end)
    P.escape()
    P.expect(P.PG.data.shoppingLists["Ledger Crates"] == nil, "Crates: the right-click made no crate shopping list")

    -- a recipe the generated character does not watch yet
    rightClickDeal("crafts", "Crafts", function() return page().clist end,
      function(r) return r.itemID and not A.Watch.GroupOf(P.db().settings, tostring(r.itemID)) end)
    P.escape()
    P.expect(P.PG.data.shoppingLists["Ledger Crafts"] == nil, "Crafts: the right-click made no crafts shopping list")

    -- Plan: the row's own click selects it for the detail panel, a right-click opens the item menu
    P.step("Plan: right-click a row")
    P.open("plan")
    local pv = page().planView
    local prow = rowOf(P, pv.list, function(r) return r.itemID and not r.divider end)
    if P.expect(prow, "Plan lists a row with an item") then
      local sel = pv.sel
      P.rightClick(prow)
      P.expect(P.menuOpen() and P.menu()[1].label == (prow.data.itemName or prow.data.name), "Plan: a right-click opens the item menu")
      P.eq(pv.sel, sel, "Plan: the right-click does not select the row")
      P.escape()
    end

    -- Sniper: a row of My list
    P.step("Sniper: right-click a My list row")
    P.open("snipe")
    local dp = page()
    P.click({ pattern = "^My list" })
    P.type(dp.itemBox.edit, "Linen Cloth", { enter = true })
    local erow = rowOf(P, dp.elist, function(e) return e.itemID == 2589 end)
    if P.expect(erow, "My list shows Linen Cloth") then
      local n = #A.Sniper.List()
      -- the row's middle is its Buy at button: a player right-clicks the item's name at the row's left edge
      local PG = P.PG
      local x, y = erow:GetLeft() + 40, select(2, erow:GetCenter())
      P.press("right-click the name on the My list row", function()
        PG.tick(0)
        PG.mouseMove(x, PG.SH - y)
        PG.mouseDown(x, PG.SH - y, 2)
        PG.mouseUp(x, PG.SH - y, 2)
      end)
      P.expect(P.menuOpen() and P.menu()[1].label == "Linen Cloth", "Sniper: a right-click on the My list row opens the item menu")
      P.eq(#A.Sniper.List(), n, "Sniper: the right-click leaves My list as it was")
    end
  end,
}

return J

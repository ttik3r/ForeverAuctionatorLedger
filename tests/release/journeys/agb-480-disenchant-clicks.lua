-- A click on an item row of Disenchant, Vendor (both views), Crates (both views) and the Farming Materials list opens the
-- item peek beside the window; on the first three Shift-click puts the row on its Auctionator shopping list; a Shift-click
-- never opens the Market page; the right-click menu is unchanged.
local function sniperPage(P) return P.view().pages.goldmaking end

local function rowOf(P, list, pred)
  for _, c in ipairs(P.all({ kind = "Button", within = list.frame })) do
    local d = c.f.data
    if d and pred(d) then return c.f end
  end
end

local function peekKey(P)
  local peek = P.window().peek
  return peek and peek:Key(), peek
end

return {
  name = "agb-480-disenchant-clicks",
  title = "A player clicks item rows on Disenchant, Vendor, Crates and Farming: a click peeks at the item, Shift-click fills the shopping list and never opens Market",
  covers = { "agb-480-disenchant-clicks" },
  features = { "Goblinomics tools" },
  boot = { pro = true },
  run = function(P)
    local A = P.A
    local api = Auctionator.API.v1
    local writes = {}
    P.game("Auctionator records the shopping list writes", function()
      local create = api.CreateShoppingList
      api.CreateShoppingList = function(caller, name, strings)
        writes[name] = (writes[name] or 0) + 1
        return create(caller, name, strings)
      end
    end)

    local function closePeek()
      local key, peek = peekKey(P)
      if key then P.click(peek.closeButton) end
      P.expect(not (peekKey(P)), "the peek is closed")
    end

    -- One kind of row: a click peeks (no list write, no Market), Shift-click writes `listName` and does not open Market
    -- (crates: only when the row has a priced bundle), the right-click menu offers the item menu.
    local function rowClicks(label, open, pick, listName, writeOnShift)
      P.step(label .. ": a click opens the item peek")
      open()
      P.wait(3) -- the walk over Auctionator's prices runs over a few frames
      local row = pick()
      if not P.expect(row ~= nil, label .. " lists a row to click") then return end
      local d = row.data
      local id = d.itemID or d.crateID or d.writID
      local before = listName and (writes[listName] or 0) or 0
      local page = P.view().page
      P.expect(not (peekKey(P)), "no peek is open before the click")
      P.click(row)
      local key, peek = peekKey(P)
      P.eq(key, tostring(d.itemID), label .. ": the peek shows the clicked item")
      P.expect(peek.frame:IsVisible(), "the peek is on screen")
      P.eq(P.view().page, page, "the page stays on " .. label)
      if listName then P.eq(writes[listName] or 0, before, "a plain click writes no shopping list") end
      P.look(label .. " with the item peek")
      closePeek()

      P.step(label .. ": Shift-click puts the row on its shopping list, not on Market")
      open()
      row = pick()
      if not P.expect(row ~= nil, label .. " still lists the row") then return end
      P.shiftClick(row)
      P.expect(P.view().page ~= "market", "Shift-click on a " .. label .. " row does not open Market")
      P.eq(P.view().page, page, "the page stays on " .. label)
      if listName and writeOnShift then
        P.expect((writes[listName] or 0) > before, "Shift-click writes the \"" .. listName .. "\" shopping list")
      end
      closePeek()

      P.step(label .. ": the right-click menu is the item menu")
      open()
      row = pick()
      P.rightClick(row)
      P.expect(not (peekKey(P)), "a right-click does not open the peek")
      P.see("Add to Ledger Shopping List")
      P.escape()
    end

    rowClicks("Disenchant", function() P.open("de") end, function()
      return rowOf(P, sniperPage(P).de.list, function(d) return d.de and d.profit > 0 and d.itemID and d.name end)
    end, A.DEDeals.LIST_NAME, true)
    rowClicks("Vendor", function() P.open("vendor") end, function()
      return rowOf(P, sniperPage(P).vd.list, function(d) return d.kind == "under" and d.itemID and d.name end)
    end, A.VendorDeals.LIST_NAME, true)
    rowClicks("Craft for vendor", function()
      P.open("vendor")
      P.click("Craft for vendor")
    end, function()
      return rowOf(P, sniperPage(P).vd.craftList, function(d) return d.itemID and d.itemName end)
    end, A.VendorDeals.CRAFT_LIST_NAME, true)
    rowClicks("Crates", function()
      P.open("crates")
      P.click("Crates")
    end, function()
      return rowOf(P, sniperPage(P).cr.list, function(d) return d.itemID and d.itemName and d.best end)
    end, A.Favor.CRATE_LIST, true)
    rowClicks("Writs", function()
      P.open("crates")
      P.click("Writs")
      P.game("the client has loaded the writs' items", function()
        local D = P.PG.data
        for _, r in ipairs(sniperPage(P).cr.writRows or {}) do
          if r.itemID and not D.byId[r.itemID] then
            D.byId[r.itemID] = { id = r.itemID, name = r.itemName, quality = 1, ilvl = 10, classID = 4, subClassID = 0, vendor = 100 }
          end
        end
      end)
    end, function()
      return rowOf(P, sniperPage(P).cr.writList, function(d) return d.itemID and d.itemName end)
    end, A.Favor.WRIT_LIST, true)

    P.step("Farming Materials: a click peeks at the item, Shift-click does not open Market")
    P.open("farming")
    local fp = P.view().pages.farming
    P.click("Materials")
    P.wait(1)
    local row
    fp.materials.scrollBox:ForEachFrame(function(r) if not row and r.data and r.data.itemID and r:IsVisible() then row = r end end)
    if P.expect(row, "the Materials list has a row") then
      local id = row.data.itemID
      P.click(row)
      P.eq((peekKey(P)), tostring(id), "the peek shows the clicked material")
      P.eq(P.view().page, "farming", "Farming stays open")
      closePeek()
      P.shiftClick(row)
      P.expect(P.view().page ~= "market", "Shift-click on a material does not open Market")
      closePeek()
    end

    P.step("Farming Gathering: the item and What to farm lists peek at the item on a click")
    P.click("Gathering")
    P.wait(1)
    for _, which in ipairs({ "items", "what" }) do
      local list = fp.detailLists[which]
      local tab = fp.detailTabs and fp.detailTabs[which]
      if tab then P.click(tab) end
      local grow
      if list.scrollBox then
        list.scrollBox:ForEachFrame(function(r) if not grow and r.data and r.data.itemID and r:IsVisible() then grow = r end end)
      end
      if P.expect(grow, "the " .. which .. " list has an item row") then
        local id = grow.data.itemID
        P.click(grow)
        P.eq((peekKey(P)), tostring(id), "a click on the " .. which .. " list's row peeks at the item")
        P.eq(P.view().page, "farming", "Farming stays open")
        closePeek()
        P.shiftClick(grow)
        P.expect(P.view().page ~= "market", "Shift-click on the " .. which .. " list's row does not open Market")
        closePeek()
      end
    end
  end,
}

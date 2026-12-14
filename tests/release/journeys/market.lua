-- Market journeys: the search box (typing, the pause, Enter), the watch groups, the item list, the item detail and
-- its market value. A player clicks, types and reads; popups the mock does not draw (StaticPopup_Show) are answered
-- through a local helper that presses their Accept button the way the game would.

-- The Market page object (its search box, groups and list live on it).
local function mkt(P) return P.view().pages.market end

-- Answers the add-on's popups: catches StaticPopup_Show, then `accept(which, text)` presses the popup's Accept button
-- with the text typed into its edit box (a press of the player's; the mock draws no popup frame).
local function popups(P)
  local shown, real = {}, StaticPopup_Show
  StaticPopup_Show = function(which, text1, text2, data) shown[#shown + 1] = { which = which, text1 = text1, data = data } end
  local pop = { shown = shown }
  function pop.last() return shown[#shown] end
  function pop.accept(which, text)
    local s = shown[#shown]
    if not P.expect(s and s.which == which, "the popup " .. which .. " was not asked (last: " .. tostring(s and s.which) .. ")") then return false end
    local box = { GetText = function() return text end }
    P.press("press Accept on " .. which .. (text and (' with "' .. text .. '"') or ""), function()
      StaticPopupDialogs[which].OnAccept({ editBox = box, EditBox = box, GetEditBox = function() return box end }, s.data)
    end)
    return true
  end
  function pop.restore() StaticPopup_Show = real end
  return pop
end

-- The rows of the results list (item rows only, in order).
local function itemRows(mv)
  local out = {}
  for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" then out[#out + 1] = r end end
  return out
end
local function headerOf(mv)
  local r = mv.results.rows and mv.results.rows[1]
  return r and r.kind == "header" and r.text or nil
end

-- Types `text` into a box and gives back the Market query right after the last key (before any pause) and once the
-- pause has passed. The player's clicks focus the box first.
local function typeBurst(P, mv, box, text)
  local during
  P.press("type " .. text .. " in a burst", function()
    for ch in text:gmatch(".") do P.PG.char(ch); P.PG.tick(0) end
    during = mv.query
  end)
  return during
end

return {
  {
    name = "market-search",
    title = "A player searches the Market: the box waits for a pause, Enter opens the best match, the list is fast",
    covers = { "fal-256-market-search", "fal-256-search-debounce" },
    features = { "How it works" },
    boot = { pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      P.step("open Market")
      P.open("market")
      P.eq(P.view().page, "market", "the Market tab opens Market")
      local mv = mkt(P)
      P.see("WATCH GROUPS", "the wide Market shows its watch groups")
      P.eq(headerOf(mv), "Watchlist", "the list opens on the watchlist")
      local watchRows = #itemRows(mv)
      P.expect(watchRows >= 5, "the watchlist has the generated items (" .. watchRows .. ")")
      P.look("market watchlist")

      P.step("typing waits for a pause")
      local box = mv.searchBox.edit
      local searches, realSearch = 0, A.Market.Search
      A.Market.Search = function(...) searches = searches + 1; return realSearch(...) end
      P.click(box)
      P.eq(PG.focus, box, "a click puts the cursor in the search box")
      local during = typeBurst(P, mv, box, "linen")
      P.eq(during, "", "no search yet while the letters are still coming")
      P.eq(mv.query, "linen", "the search runs after a short pause")
      P.eq(searches, 1, "one search for the five letters, not one per letter")
      P.eq(headerOf(mv), "Search results", "the list shows Search results")
      local rows = itemRows(mv)
      P.expect(#rows >= 1 and rows[1].displayName and rows[1].displayName:lower():find("linen", 1, true),
        "the best match for linen is a Linen item: " .. tostring(rows[1] and rows[1].displayName))
      P.expect(P.has({ text = "Linen Cloth", within = mv.results.frame }), "Linen Cloth is a row on screen")
      P.eq(P.db().settings.marketQuery, "linen", "the search is remembered in the settings")
      P.look("market search linen")

      P.step("more letters search again after the next pause")
      local before = searches
      P.type(box, "en", { keep = true })
      P.eq(mv.query, "linenen", "the added letters are in the query")
      P.expect(searches - before == 1, "the added letters cost one more search (" .. (searches - before) .. ")")
      P.expect((headerOf(mv) or ""):find("^No matches"), "a name nobody has says no matches: " .. tostring(headerOf(mv)))
      P.type(box, "linen")
      P.eq(mv.query, "linen", "retyping the name finds it again")

      P.step("one letter does not search")
      P.type(box, "l")
      P.eq(headerOf(mv), "Watchlist", "a single letter brings the watchlist back, not a search")

      P.step("Enter does not wait")
      local atEnter
      P.type(box, "")
      P.press("type rune and press Enter at once", function()
        for ch in ("rune"):gmatch(".") do PG.char(ch); PG.tick(0) end
        local waited = mv.query
        PG.key("Enter")
        atEnter = { waited = waited, now = mv.query }
      end)
      P.eq(atEnter and atEnter.waited, "", "the box was still waiting when Enter came")
      P.eq(atEnter and atEnter.now, "rune", "Enter searches at once")
      local first = itemRows(mv)[1]
      P.expect(first and mv.sel == first.key, "Enter opens the first match on the right (" .. tostring(mv.sel) .. ")")
      P.expect(first and P.text():find(first.displayName, 1, true), "the detail shows the item's name")
      P.eq(PG.focus, nil, "Enter hands the keyboard back")
      P.look("market search enter")

      P.step("the saved item list is indexed once")
      local ix1 = A.Market.SearchIndex()
      P.type(box, "silk")
      P.type(box, "cloth")
      P.expect(rawequal(ix1, A.Market.SearchIndex()), "the search index is built once for the session")
      P.expect(#itemRows(mv) >= 3, "cloth finds several cloths (" .. #itemRows(mv) .. ")")
      A.Market.Search = realSearch

      P.step("clearing the box")
      local cleared
      P.click(box)
      P.press("clear the search box", function()
        box._hl = true; PG.key("Backspace")
        cleared = mv.query
      end)
      P.eq(cleared, "", "a cleared box shows the watchlist at once")
      P.eq(headerOf(mv), "Watchlist", "the watchlist is back")
      P.eq(P.db().settings.marketQuery, nil, "the cleared search is not remembered")
      P.escape()
      P.eq(PG.focus, nil, "Escape leaves the box")

      P.step("the Ledger page search opens Market")
      P.open("ledger")
      local ledgerBox = P.view().pages.ledger.searchBox.edit
      P.type(ledgerBox, "silk", { enter = true })
      P.eq(P.view().page, "market", "Enter in the Ledger search opens Market")
      P.eq(mv.query, "silk", "the query is in the Market box")
      local best = itemRows(mv)[1]
      P.expect(best and mv.sel == best.key, "the best silk match is open: " .. tostring(mv.sel))
      P.look("market from ledger search")
    end,
  },
  {
    name = "market-watch",
    title = "A player organises the Market watch groups, pins and unwatches items, filters and sorts the list, then reloads",
    covers = { "fal-448-market-filters" },
    features = { "How it works", "Selling" },
    boot = { pro = false },
    phases = {
      function(P)
        local A = P.A
        local pop = popups(P)
        P.step("open the groups")
        P.open("market")
        local mv = mkt(P)
        local s = P.db().settings
        local W = A.Watch
        P.see("All watched")
        P.see("Ungrouped")
        local g1name
        for _, g in ipairs(W.Groups(s)) do if g.id == "g1" then g1name = g.name end end
        P.expect(g1name ~= nil, "the generated data has a first watch group")
        local all0 = #A.Market.Watchlist(s, P.db(), time())

        P.step("pick a group")
        P.click({ text = g1name, within = mv.groupList })
        P.eq(mv:Group(), "g1", "clicking a group row opens that group")
        P.eq(headerOf(mv), g1name, "the list is headed by the group's name")
        local want = #W.Items(s, "g1")
        P.eq(#itemRows(mv), want, "the list holds the group's " .. want .. " items")
        P.eq(s.marketGroup, "g1", "the open group is saved")
        P.look("market group " .. g1name)
        P.click({ text = "All watched", within = mv.groupList })
        P.eq(mv:Group(), "all", "All watched shows every group's items")
        P.eq(#itemRows(mv), all0, "All watched lists every watched item")

        P.step("new group")
        P.click("New")
        local ask = pop.last()
        P.expect(ask and ask.which == "AHLEDGER_NEW_GROUP", "New asks for a name")
        pop.accept("AHLEDGER_NEW_GROUP", "Dust run")
        local did = W.Find(s, "Dust run")
        P.expect(did ~= nil, "the group Dust run exists")
        P.eq(mv:Group(), did, "the new group opens")
        P.eq((headerOf(mv) or ""):lower():find("nothing in this group yet", 1, true) ~= nil, true, "an empty group says so: " .. tostring(headerOf(mv)))
        P.see("Dust run")
        local groups = #W.Groups(s)
        P.click("New")
        pop.accept("AHLEDGER_NEW_GROUP", "flask HERBS")
        P.eq(#W.Groups(s), groups, "a name already taken does not create another group")
        local refused = false
        for _, l in ipairs(P.PG.chat) do if tostring(l):find("already exists", 1, true) then refused = true end end
        P.expect(refused, "the refusal is said in chat")

        P.step("move an item into the group")
        P.click({ text = "All watched", within = mv.groupList })
        P.rightClick({ text = "Linen Cloth", within = mv.results.frame })
        P.expect(P.menuOpen(), "right-click on a row opens its menu")
        local labels = {}
        for _, e in ipairs(P.menu()) do labels[#labels + 1] = e.label end
        local menuText = table.concat(labels, " | ")
        P.expect(menuText:find("Linen Cloth", 1, true), "the menu names the item: " .. menuText)
        P.expect(menuText:find("Unwatch", 1, true), "a watched item can be unwatched: " .. menuText)
        P.expect(menuText:find("Keep this item", 1, true) and menuText:find("Ignore this item", 1, true),
          "the menu offers Keep and Ignore: " .. menuText)
        P.pick("Dust run")
        P.eq(W.GroupOf(s, "2589"), did, "Linen Cloth moved into Dust run")
        P.click({ text = "Dust run", within = mv.groupList })
        P.eq(#itemRows(mv), 1, "the group holds the one item")
        P.expect(P.has({ text = "Linen Cloth", within = mv.results.frame }), "Linen Cloth is listed in Dust run")

        P.step("rename the group")
        P.click("Rename")
        pop.accept("AHLEDGER_RENAME_GROUP", "Dust trade")
        P.eq(W.Find(s, "Dust trade"), did, "the group was renamed")
        P.eq(W.Find(s, "Dust run"), nil, "the old name is gone")
        P.see("Dust trade")

        P.step("unwatch and pin back")
        P.rightClick({ text = "Linen Cloth", within = mv.results.frame })
        P.pick("Unwatch")
        P.eq(W.GroupOf(s, "2589"), nil, "Unwatch takes Linen Cloth off the watchlist")
        P.eq(#itemRows(mv), 0, "the group is empty again")
        P.click({ text = "All watched", within = mv.groupList })
        P.eq(#itemRows(mv), all0 - 1, "All watched has one item less")
        local box = mv.searchBox.edit
        P.type(box, "linen cloth", { enter = true })
        P.eq(mv.sel, itemRows(mv)[1].key, "searching and Enter opens the item")
        P.eq(P.find({ text = "Pin", within = mv.detail.frame }) ~= nil, true, "its detail offers Pin")
        P.click(mv.detail.pinButton)
        P.eq(W.GroupOf(s, mv.sel), W.UNGROUPED, "Pin puts it in Ungrouped")
        P.eq(mv.detail.pinButton:GetText(), "Unpin", "the button now says Unpin")
        P.type(box, "")
        P.rightClick({ text = "Linen Cloth", within = mv.results.frame })
        P.pick("Dust trade")
        P.eq(W.GroupOf(s, "2589"), did, "the row menu pins it to the group")
        P.click({ text = "Dust trade", within = mv.groupList })

        P.step("filters and sort")
        P.click({ text = "All watched", within = mv.groupList })
        local n0 = #itemRows(mv)
        P.click(mv.buttons.filters)
        P.expect(mv.pane == "filters", "the Filters tab shows the filters and the category tree")
        P.click({ text = "Trade goods", within = mv.catList })
        P.eq(mv.cat, 7, "the category is picked")
        P.expect(#itemRows(mv) < n0, "the category cuts the list")
        P.eq(P.db().settings.marketCat, 7, "the category is saved")
        P.click({ text = "Cloth", within = mv.catList })
        P.eq(mv.sub, 5, "a subclass is picked")
        P.eq(P.db().settings.marketSub, 5, "the subclass is saved")
        P.click({ text = "All Categories", within = mv.catList })
        P.eq(#itemRows(mv), n0, "All Categories brings the whole list back")
        P.eq(P.db().settings.marketSub, nil, "All Categories drops the subclass too")
        P.click(mv.buttons.owned)
        P.eq(mv.fOwned, true, "Owned filters to what you hold")
        local owned = #itemRows(mv)
        P.expect(owned < n0 and owned >= 1, "Owned keeps some of the list (" .. owned .. " of " .. n0 .. ")")
        P.click(mv.buttons.owned)
        P.eq(#itemRows(mv), n0, "unticking Owned shows the list again")
        P.click(mv.buttons.sold)
        P.eq(mv.fSold, true, "Sold before filters to items you sold")
        P.expect(#itemRows(mv) >= 1, "some watched items were sold before")
        P.click(mv.buttons.sold)
        P.click(mv.buttons.groups)
        local hdr = mv.results.header.buttons
        P.click(hdr.name)
        local names = {}
        for _, r in ipairs(itemRows(mv)) do names[#names + 1] = (r.displayName or r.key):lower() end
        local sorted = true
        for i = 2, #names do if names[i - 1] > names[i] then sorted = false end end
        P.expect(sorted and mv.sortKey == "name" and mv.sortAsc, "the Item header sorts A to Z")
        P.click(hdr.name)
        P.eq(mv.sortAsc, false, "a second click sorts Z to A")
        P.click(hdr.name)
        P.eq(mv.sortKey, nil, "a third click restores the list order")
        P.click(hdr.price)
        local prices, desc = {}, true
        for _, r in ipairs(itemRows(mv)) do prices[#prices + 1] = r.price or -1 end
        for i = 2, #prices do if prices[i - 1] < prices[i] then desc = false end end
        P.expect(desc, "the Price header puts the dearest first")
        P.eq(P.db().settings.marketSort, "price", "the sort is saved")
        P.look("market sorted by price")

        P.step("select an item and leave a group deleted")
        P.click({ text = "Dust trade", within = mv.groupList })
        P.click("Delete")
        pop.accept("AHLEDGER_DELETE_GROUP")
        P.eq(W.Find(s, "Dust trade"), nil, "Delete removes the group")
        P.eq(W.GroupOf(s, "2589"), W.UNGROUPED, "its item moved to Ungrouped and stays watched")
        P.eq(mv:Group(), "all", "the page falls back to All watched")
        P.click({ text = "New", within = mv.filters })
        pop.accept("AHLEDGER_NEW_GROUP", "Keepers")
        P.click({ text = "All watched", within = mv.groupList })
        P.type(box, "Runecloth")
        P.click({ text = "Runecloth", within = mv.results.frame })
        P.eq(mv.sel, "14047", "clicking a row selects Runecloth")
        P.eq(s.marketSel, "14047", "the selection is saved")
        P.type(box, "")
        P.click({ text = "Keepers", within = mv.groupList })
        pop.restore()
      end,
      function(P)
        local A = P.A
        P.step("after the reload")
        P.open("market")
        local mv = mkt(P)
        local W = A.Watch
        local s = P.db().settings
        local kid = W.Find(s, "Keepers")
        P.expect(kid ~= nil, "the group Keepers survived the reload")
        P.eq(W.Find(s, "Dust trade"), nil, "the deleted group stays deleted")
        P.eq(W.GroupOf(s, "2589"), W.UNGROUPED, "Linen Cloth is still in Ungrouped")
        P.eq(mv:Group(), kid, "the page opens on the group it was left on")
        P.eq(mv.sel, "14047", "the page opens on the item it was left on")
        P.see("Runecloth")
        P.eq(s.marketCat, nil, "no category is left over")
        P.look("market after reload")
      end,
    },
  },
  {
    name = "market-variants",
    title = "A player opens the other versions of a piece of gear under its Market row and closes them again",
    covers = { "fal-449-market-variants" },
    features = { "How it works" },
    boot = { pro = false },
    run = function(P)
      local A, D = P.A, P.PG.data
      local base, extra = "gr:15811:10", { "gr:15811:11", "g:15811:55" }
      for i, k in ipairs(extra) do
        D.hist[k], D.cur[k] = D.hist[base], D.cur[base] + 1000 * i
        Auctionator.Database.db[k] = { m = D.cur[k] }
      end
      A.History.Bump()
      local s = P.db().settings
      local gid = A.Watch.Create(s, "Gear")
      A.Watch.Add(s, base, gid)

      P.step("open the gear group")
      P.open("market")
      local mv = mkt(P)
      P.click({ text = "Gear", within = mv.groupList })
      P.eq(#itemRows(mv), 1, "the group lists the one pinned version")

      P.step("open its other versions")
      P.click({ path = "expand", within = mv.results.frame })
      local rows = itemRows(mv)
      P.eq(#rows, 3, "the other two versions sit under the item")
      P.eq(rows[2].key, "g:15811:55", "the item level version comes first")
      P.expect(rows[2].price and rows[3].price, "each version has its own price")
      P.look("market variants open")

      P.step("pick a version")
      local versionRow
      for _, c in ipairs(P.all({ within = mv.results.frame })) do
        if c.f.data and c.f.data.key == "gr:15811:11" then versionRow = c.f end
      end
      P.expect(versionRow ~= nil, "the second version has a row on screen")
      P.click(versionRow)
      P.eq(mv.sel, "gr:15811:11", "a click on a version selects it")

      P.step("close the versions")
      P.click({ path = "expand", within = mv.results.frame })
      P.eq(#itemRows(mv), 1, "the versions fold away")
    end,
  },
  {
    name = "market-narrow",
    title = "A player on a small window finds the Market filters in one menu",
    covers = { "fal-256-search-debounce", "fal-448-market-filters" },
    features = { "How it works" },
    boot = { pro = false, size = "840x498" },
    run = function(P)
      local A = P.A
      P.step("open Market small")
      P.open("market")
      local mv = mkt(P)
      P.eq(mv:Layout(), "narrow", "an 840 wide window uses the two-pane layout")
      P.notSee("WATCH GROUPS", "the filters pane folds away")
      P.look("market narrow")
      P.step("the Filters menu")
      P.click(mv.filtersButton)
      P.expect(P.menuOpen(), "Filters opens a menu")
      local labels = {}
      for _, e in ipairs(P.menu()) do labels[#labels + 1] = e.label end
      local text = table.concat(labels, " | ")
      P.expect(text:find("All watched", 1, true) and text:find("Ungrouped", 1, true), "the menu lists the watch groups: " .. text)
      P.expect(text:find("Owned", 1, true) and text:find("Sold before", 1, true), "and the quick filters: " .. text)
      P.pick("Ungrouped")
      P.eq(mv:Group(), "ungrouped", "picking a group opens it")
      P.eq(mv.filtersButton:GetText(), "Filters (1)", "the button counts the open filter")
      P.click(mv.filtersButton)
      P.pick("Owned")
      P.eq(mv.fOwned, true, "Owned is ticked from the menu")
      P.eq(mv.filtersButton:GetText(), "Filters (2)", "two filters are counted")
      P.look("market narrow filtered")
      P.step("search in the narrow layout")
      local box = mv.searchBox.edit
      P.click(box)
      local during = typeBurst(P, mv, box, "silk")
      P.eq(during, "", "the narrow box waits for the pause too")
      P.eq(mv.query, "silk", "the query lands after the pause")
      P.expect((headerOf(mv) or ""):find("^No matches in this group"), "the search is narrowed to Ungrouped")
      P.look("market narrow search")
    end,
  },
  {
    name = "market-item",
    title = "A player opens an item: price, market value from the last 14 days, range, chart type and indicators",
    covers = { "fal-257-market-value" },
    features = { "How it works" },
    boot = { pro = false },
    run = function(P)
      local A, PG = P.A, P.PG
      local M, U = A.Market, A.Util
      P.step("open Market and read the value line")
      P.open("market")
      local mv = mkt(P)
      local det = mv.detail
      local rows = itemRows(mv)
      P.expect(#rows >= 4, "the watchlist has items")

      -- the history reads the player's value line triggers
      local asked = {}
      local realHistory = A.History.History
      A.History.History = function(key, fromDay)
        asked[#asked + 1] = { key = tostring(key), fromDay = fromDay }
        return realHistory(key, fromDay)
      end
      A.History.Bump() -- Auctionator's prices moved: every value is worked out again
      local ok, err = pcall(function()
        for i = 1, math.min(#rows, 6) do
          local r = rows[i]
          P.click({ text = r.displayName, within = mv.results.frame })
          P.eq(mv.sel, r.key, "clicking " .. r.displayName .. " opens it")
          P.see(r.displayName)
          local v = M.ValueOf(r.key)
          if v and v.value then
            local want = ("Market value " .. U.CoinsShort(v.value)):gsub("|T.-|t", "")
            P.expect(P.text():gsub("%s+", " "):find(want, 1, true), "the value line reads " .. want .. " for " .. r.displayName)
            P.see("Volatility", "the value line has the volatility")
            P.see("/day", "the value line has the daily volume")
            if v.source ~= "median" then
              P.see("days of history", "an item with little history says its value is the current price")
              P.expect(v.days < M.VALUE_MIN_DAYS, "a thin item has fewer than " .. M.VALUE_MIN_DAYS .. " days (" .. v.days .. ")")
            else
              P.expect(v.days >= M.VALUE_MIN_DAYS, "a median value rests on at least " .. M.VALUE_MIN_DAYS .. " days")
            end
          else
            P.see("not enough price data", "an item without prices says so")
          end
          if i == 1 then P.look("market item detail") end
        end
        P.eq(M.VALUE_DAYS, 14, "the market value covers 14 days")
        local today = M.DayOf(time(), M.Day0())
        local read = 0
        for _, a in ipairs(asked) do
          if a.fromDay then
            read = read + 1
            P.expect(a.fromDay >= today - M.VALUE_DAYS + 1, "the value reads from day " .. a.fromDay .. ", not older than 14 days (today " .. today .. ")")
          end
        end
        P.expect(read >= 1, "the value line asked the price history for a window (" .. read .. " windowed reads)")
        local last = rows[1].key
        local all, window = #realHistory(last), #realHistory(last, today - M.VALUE_DAYS + 1)
        P.expect(all > window, "the history is longer than the window the value reads (" .. all .. " > " .. window .. ")")
      end)
      A.History.History = realHistory
      if not ok then error(err, 0) end

      P.step("range")
      for _, r in ipairs(M.RANGES) do
        P.click(P.view().rangeDrop)
        P.pick(r.full or r.label)
        P.eq(A.UI.Range(), r.key, "the range " .. (r.full or r.label) .. " is picked")
        P.eq(P.view().rangeDrop:GetText(), r.label, "the range button names it")
      end
      P.look("market item range")

      P.step("chart type and indicators")
      local first = det.modeButton:GetText()
      P.click(det.modeButton)
      P.expect(det.modeButton:GetText() ~= first, "the chart-type button changes its name (" .. first .. " > " .. det.modeButton:GetText() .. ")")
      P.eq(P.db().settings.marketMode, "candles", "the chart type is saved")
      P.look("market candles")
      P.click(det.modeButton)
      P.eq(det.modeButton:GetText(), first, "and changes back")
      local cfg = A.Indicators.Config(P.db().settings)
      for _, t in ipairs(A.Indicators.TOGGLES) do
        local before = cfg[t.key] and true or false
        P.click(det.toggles[t.key])
        local now = A.Indicators.Config(P.db().settings)[t.key] and true or false
        P.expect(now ~= before, "the " .. t.label .. " button flips its indicator")
        P.click(det.toggles[t.key])
        P.eq(A.Indicators.Config(P.db().settings)[t.key] and true or false, before, "and flips it back")
      end

      P.step("hover a row")
      local r2 = itemRows(mv)[2]
      P.hover({ text = r2.displayName, within = mv.results.frame })
      P.expect(P.tooltip():find(r2.displayName, 1, true), "hovering a row shows the item's tooltip")
      P.expect(P.tooltip():find("Right-click", 1, true), "and says what a right-click does: " .. P.tooltip():gsub("\n", " / "))
      P.look("market row tooltip")
    end,
  },
  {
    name = "market-deals-recover",
    title = "Disenchant deals lose an old price-read note when the player switches auction houses",
    covers = { "fal-278-stale-note" },
    features = { "Goblinomics tools" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local DD, H = A.DEDeals, A.History
      local realKeys, realFaction, extraKeys = H.Keys, UnitFactionGroup, DD.ExtraKeys
      local realBudget = DD.FRAME_MS
      local faction, faults, slow = "Alliance", 0, false
      local compute, readingDeals = DD.Compute, false
      DD.Compute = function(opts)
        readingDeals = true
        local rows, stats = compute(opts)
        readingDeals = false
        return rows, stats
      end
      UnitFactionGroup = function(unit, ...)
        if unit == "npc" then return faction end
        return realFaction(unit, ...)
      end
      H.Keys = function()
        if readingDeals and faults > 0 then
          faults = faults - 1
          error("simulated Auctionator price read failure")
        end
        if not slow then return realKeys() end
        -- Keep this price walk alive across the auctioneer changes, even in a fast Lua process.
        local i, iter = 0, realKeys()
        return function()
          i = i + 1
          if i < 100 then return "15210" end
          return iter()
        end
      end
      local function switchAuctioneer(to)
        P.event("AUCTION_HOUSE_CLOSED")
        faction = to
        P.event("AUCTION_HOUSE_SHOW")
        P.open("de")
      end
      -- Since FAL-486 the note that the deals are from the last look is a status sentence of the (?), not a line of the page.
      local function help()
        local tip = (P.hover("(?)") or ""):gsub("%s+", " ")
        P.unhover()
        P.expect(tip:find("Gear worth more disenchanted", 1, true), "the (?) is Disenchant's help", tip)
        return tip
      end

      P.step("open the home-faction Disenchant deal list")
      switchAuctioneer("Alliance")
      P.wait(1)
      P.see("Raider Shortsword", "the home AH shows a priced disenchant deal")
      P.expect(not help():find(DD.STALE, 1, true), "no read has failed: the (?) has no stale note")
      P.look("disenchant deals before the read failure")

      P.step("show the last deals with a read failure note")
      P.allow("addon-error", "simulated Auctionator price read failure")
      faults = DD.MAX_FAILS
      P.game("Auctionator's next price data cannot be read", H.Bump)
      P.wait(DD.TTL + 1)
      P.open("de")
      P.wait(1)
      P.eq(faults, 0, "the list retried the failed read before giving up")
      P.see("Raider Shortsword", "the last priced deals stay on screen")
      local tip = help()
      P.expect(tip:find(DD.STALE, 1, true), "the list explains why the displayed prices are stale", tip)
      P.look("disenchant deals with the stale note")

      P.step("switch to Blackwater and back before the next walk finishes")
      faults, slow, DD.FRAME_MS = 1, true, 0
      switchAuctioneer("Neutral")
      P.eq(A.Util.AH(), "blackwater", "the Blackwater auctioneer is active")
      P.eq(faults, 0, "Blackwater had one failed read before its running retry")
      P.notSee("Raider Shortsword", "home-faction deals aren't reused at Blackwater")
      -- The game's record-derived items are still loading on the first look back at the home AH.
      DD.ExtraKeys = function() return nil end
      switchAuctioneer("Alliance")
      P.eq(A.Util.AH(), "faction", "the home auctioneer is active again")
      P.see("Raider Shortsword", "the previous home deals are visible while Auctionator refreshes")
      tip = help()
      P.expect(not tip:find(DD.STALE, 1, true), "the old stale note is already gone before the new pass finishes", tip)
      P.notSee(DD.FAILED)
      P.look("disenchant deals before the new price pass finishes")
      H.Keys, UnitFactionGroup, DD.ExtraKeys, DD.FRAME_MS = realKeys, realFaction, extraKeys, realBudget
      DD.Compute = compute
      P.wait(1)
      tip = help()
      P.expect(not tip:find(DD.STALE, 1, true), "the note stays gone once prices are loaded", tip)
    end,
  },
  {
    name = "market-no-match-hint",
    title = "A player's Market search finds nothing and the window says why, whole, at the smallest size",
    covers = { "fal-334-market-hint" },
    features = { "How it works" },
    boot = { pro = false, size = "840x498" },
    run = function(P)
      local L = P.A.L
      P.open("market")
      local mv = mkt(P)
      -- The note row under the header, or nil.
      local function note()
        local r = mv.results.rows and mv.results.rows[2]
        return r and r.kind == "note" and r.text or nil
      end
      local function search(text)
        P.click(mv.searchBox.edit)
        P.type(mv.searchBox.edit, text)
        P.wait(1)
      end
      for _, size in ipairs({ "normal", "largest" }) do
        P.step("no match in a group at the " .. size .. " text")
        P.textSize(size)
        P.click(mv.filtersButton)
        P.pick(L["Ungrouped"])
        P.eq(mv:Group(), "ungrouped", "the player is in a group")
        search("zzqx")
        P.eq(headerOf(mv), L["No matches in this group"], "the header says there is no match in this group")
        P.eq(note(), L["Try All watched."], "a line under it says how to search every item")
        P.see(L["No matches in this group"]:upper())
        P.see(L["Try All watched."])
        P.look("no match in a group, " .. size .. " text")
        local sel = mv.sel
        local noteRow
        mv.results.scrollBox:ForEachFrame(function(row)
          if row.data and row.data.kind == "note" and row:IsVisible() then noteRow = row end
        end)
        if P.expect(noteRow, "the note row is on screen") then
          P.click(noteRow)
          P.eq(mv.sel, sel, "a click on the note changes nothing")
        end

        P.step("no match in All watched at the " .. size .. " text")
        P.click(mv.filtersButton)
        P.pick(L["All watched"])
        P.eq(headerOf(mv), L["No matches"], "the header says there is no match")
        P.eq(note(), L["Names may be loading."], "a line under it says names may still be loading")
        P.see(L["Names may be loading."])
        P.look("no match in All watched, " .. size .. " text")

        P.step("clearing the search drops the note at the " .. size .. " text")
        search("")
        P.eq(note(), nil, "with no search there is no note")
      end
    end,
  },
  {
    name = "market-watch-send",
    title = "A right-click on a watch group sends exactly its items to an Auctionator shopping list named after it",
    covers = { "fal-366-watch-shopping" },
    features = { "How it works", "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      local pop = popups(P)
      local W, s = A.Watch, P.db().settings
      local SEND = "Send to Auctionator list"
      local lists = P.PG.data.shoppingLists -- Auctionator's side
      local function send(groupName)
        P.rightClick({ text = groupName, within = mkt(P).groupList })
        P.expect(P.menuOpen(), "a right-click on " .. groupName .. " opens its menu")
        return P.pick(SEND)
      end
      -- the item names on an Auctionator list, sorted
      local function namesOn(list)
        local out = {}
        for _, e in ipairs(list or {}) do out[#out + 1] = e:match('^"?([^";]+)') end
        table.sort(out)
        return table.concat(out, ",")
      end
      local function namesOf(keys)
        local out, seen = {}, {}
        for _, k in ipairs(keys) do
          local n = A.Market.NameOf(tonumber(k))
          if n and not seen[n] then seen[n] = true; out[#out + 1] = n end
        end
        table.sort(out)
        return table.concat(out, ",")
      end
      local function said(from) return table.concat(P.PG.chat, "\n", from + 1) end

      P.step("send a watch group")
      P.open("market")
      local g1 = W.Groups(s)[1]
      for _, g in ipairs(W.Groups(s)) do if g.id == "g1" then g1 = g end end
      local name = W.GroupName(g1)
      local items = W.Items(s, g1.id)
      if not P.expect(#items > 1, "the generated data has a watch group with several items") then return end
      P.eq(lists[name], nil, "Auctionator has no list called " .. name .. " yet")
      local chat = #P.PG.chat
      send(name)
      P.eq(namesOn(lists[name]), namesOf(items), "the list " .. name .. " holds exactly the group's items")
      P.expect(said(chat):find(#items .. " items sent to the Auctionator list \"" .. name .. "\"", 1, true), "the chat says what was sent", said(chat))
      P.eq(A.Shopping.Count(P.db()), 0, "the Ledger Shopping list is left alone")
      P.look("watch group sent")

      P.step("move one item out of the group and send it again")
      local moved = items[1]
      P.click({ text = name, within = mkt(P).groupList })
      P.rightClick({ text = A.Market.NameOf(tonumber(moved)), within = mkt(P).results.frame })
      P.pick("Ungrouped")
      local left = W.Items(s, g1.id)
      P.eq(#left, #items - 1, "the group holds one item fewer")
      send(name)
      P.eq(namesOn(lists[name]), namesOf(left), "sending again updates the list: the moved item left it")

      P.step("All watched and an item whose name the client has not loaded yet")
      P.game("the saved watchlist holds an item the client has not loaded yet", function() W.Add(s, "190001") end)
      chat = #P.PG.chat
      send("All watched")
      local all = A.Market.Watchlist(s, P.db(), time())
      P.eq(namesOn(lists["All watched"]), namesOf(all), "All watched goes to a list of its own, with every loaded item")
      P.expect(said(chat):find("1 skipped: item names not loaded yet", 1, true), "the chat counts the item it skipped", said(chat))

      P.step("a list of the player's own with the same name is replaced only on a yes")
      P.game("the player made an Auctionator list called Ungrouped", function() lists["Ungrouped"] = { '"Copper Ore";0;0;0;0;0;0;0;0;;#;;' } end)
      send("Ungrouped")
      local ask = pop.last()
      P.expect(ask and ask.which == "AHLEDGER_REPLACE_LIST", "the player is asked before their list is replaced")
      P.eq(namesOn(lists["Ungrouped"]), "Copper Ore", "the player's list is unchanged until they say yes")
      pop.accept("AHLEDGER_REPLACE_LIST")
      P.eq(namesOn(lists["Ungrouped"]), namesOf(W.Items(s, W.UNGROUPED)), "after the yes it holds the Ungrouped items")
      local asked = #pop.shown
      send("Ungrouped")
      P.eq(#pop.shown, asked, "sending it again asks no more: the list is the Ledger's now")

      P.step("with the Auction House open a new list waits until it closes")
      P.game("the player deletes the list " .. name .. " in Auctionator", function() lists[name] = nil end)
      P.ah(true)
      P.open("market")
      chat = #P.PG.chat
      send(name)
      P.eq(lists[name], nil, "the list is not made while the Auction House is open (Auctionator would open and search it)")
      P.expect(said(chat):find("updates when you close the AH", 1, true), "the chat says when it updates", said(chat))
      P.ah(false)
      P.wait(1)
      P.eq(namesOn(lists[name]), namesOf(W.Items(s, g1.id)), "closing the Auction House updates the list")
      pop.restore()
    end,
  },
}

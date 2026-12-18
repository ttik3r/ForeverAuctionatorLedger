local function section(P, page, key)
  P.click(page.rows[key])
  P.eq(page.section, key, "clicking the section entry selects " .. key)
  P.expect(page.sections[key]:IsVisible(), "the selected report is visible")
end

-- Every shown, non-empty FontString under a frame (the report's own content), as { fs, text }.
local function shownTexts(f, out)
  out = out or {}
  for _, r in ipairs({ f:GetRegions() }) do
    if r.GetObjectType and r:GetObjectType() == "FontString" and r:IsVisible() then
      local t = r:GetText()
      if t and t ~= "" then out[#out + 1] = { fs = r, text = t } end
    end
  end
  for _, c in ipairs({ f:GetChildren() }) do
    if c:IsVisible() then shownTexts(c, out) end
  end
  return out
end

-- The report's title: a shown text reading `label` that sits in the right panel, not in the navigation list.
local function titleShown(page, label, left)
  for _, e in ipairs(shownTexts(page.frame)) do
    if e.text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") == label and e.fs:GetLeft() >= left - 1 then return true end
  end
  return false
end

local function pickRange(P, range)
  P.click(P.view().rangeDrop)
  P.pick(range.full or range.label)
  P.eq(P.A.UI.Range(), range.key, "the picked range applies to Stats")
  P.eq(P.view().rangeDrop:GetText(), range.label, "the range button shows the selected range")
end

-- The font string of column `key` in the drawn, visible row of `list` whose data passes pred, or nil (a row scrolled
-- out of the list is not drawn).
local function cell(list, pred, key)
  local fs
  list.scrollBox:ForEachFrame(function(row)
    if row.data and pred(row.data) and row:IsVisible() then
      for i, c in ipairs(list.columns) do if c.key == key then fs = row.cells[i].fs end end
    end
  end)
  return fs
end

-- True when the font string is on screen and its whole text fits its box (nothing cut with "...", no line dropped).
local function fits(P, fs)
  if not (fs and fs:IsVisible()) then return false end
  local lay = P.PG.textLayout(fs, fs:GetWidth())
  return not lay.cut and lay.h <= fs:GetHeight() + 0.5
end

return {
  {
    name = "stats-sections",
    title = "Read each Stats report from its navigation entry, and switch the reporting range",
    covers = { "fal-254-stats-refresh" },
    features = { "Stats" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      P.open("stats")
      local page = P.view().pages.stats
      P.step("the optional reports wait to be opened")
      for _, key in ipairs({ "flips", "crafts", "blackwater" }) do
        P.eq(page.rows[key].head:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""), "...",
          "the unopened " .. key .. " entry shows it is not calculated yet")
      end
      P.look("stats overview before opening optional reports")
      for _, d in ipairs(A.Stats.SECTIONS) do
        P.step("open " .. d.label)
        section(P, page, d.key)
        P.expect(titleShown(page, d.label, page.sections[d.key]:GetLeft()),
          d.label .. " report shows its own title above the report")
        P.expect(#shownTexts(page.sections[d.key]) > 0, d.label .. " report draws its own content")
        P.look("stats " .. d.key)
      end
      P.step("change range through the range menu")
      section(P, page, "money")
      local money = page.stats.money
      for _, range in ipairs(A.Market.RANGES) do pickRange(P, range) end
      P.expect(page.stats.money.activeDays ~= money.activeDays, "a different range changes the days counted")
      P.eq(page.section, "money", "changing the range keeps the current report open")
      P.look("stats money after a range change")
    end,
  },
  {
    name = "stats-by-item",
    title = "Search and sort By item without recounting, then record a sale and tag the item",
    covers = { "fal-254-stats-refresh", "fal-294-ignored-items" },
    features = { "Stats", "Selling" },
    boot = { pro = false },
    run = function(P)
      local A = P.A
      P.open("stats")
      local page = P.view().pages.stats
      P.step("open By item in Ledger mode")
      for _, d in ipairs(A.Stats.SECTIONS) do
        if d.pro then P.expect(not page.rows[d.key]:IsVisible(), d.label .. " is not shown in Ledger mode") end
      end
      section(P, page, "items")
      P.look("stats by item")
      local count, queryItems = 0, A.Query.Items
      A.Query.Items = function(...) count = count + 1; return queryItems(...) end
      P.step("filter to Linen Cloth and sort the result")
      P.type(page.searchBox.edit, "Linen Cloth")
      local list = page.itemList
      local function linen()
        local frame
        list.scrollBox:ForEachFrame(function(r)
          if r.data and r.data.itemName == "Linen Cloth" then frame = r end
        end)
        return frame or { text = "Linen Cloth", within = list.frame }
      end
      local results = page:ItemRows()
      P.eq(#results, 1, "only Linen Cloth matches")
      P.eq(results[1].itemName, "Linen Cloth", "the match is Linen Cloth")
      P.see("1 item")
      P.click({ text = "Sold", within = list.frame })
      P.eq(list.sortKey, "soldQty", "the Sold column sorts the result")
      P.eq(count, 0, "search and sort do not recount the same records")
      A.Query.Items = queryItems

      P.step("record another sale while the filtered report is open")
      local before = page:ItemRows()[1].soldQty
      P.slash("/fal add sale Linen Cloth 11 2")
      P.wait(1)
      P.eq(page:ItemRows()[1].soldQty, before + 11, "By item includes the eleven newly recorded units")
      P.eq(page.section, "items", "the current report stays open")
      P.see("1 item", "the search remains applied after the data changes")
      P.look("stats after recording a sale")

      P.step("create a tag from the row menu and read its totals")
      local real, popup = StaticPopup_Show, nil
      StaticPopup_Show = function(which, _, _, data) popup = { which = which, item = data } end
      P.rightClick(linen())
      P.pick("New tag...")
      StaticPopup_Show = real
      if P.expect(popup and popup.which == "FAL_NEW_TAG", "New tag opens the name popup") then
        local editBox = { GetText = function() return "Cloth sales" end }
        P.press("type Cloth sales and press Accept", function()
          StaticPopupDialogs[popup.which].OnAccept({ editBox = editBox, EditBox = editBox,
            GetEditBox = function() return editBox end }, popup.item)
        end)
      end
      P.hover(linen())
      P.expect((P.tooltip() or ""):find("Tags: Cloth sales", 1, true), "the Linen Cloth row tooltip shows its new tag")
      P.unhover()
      section(P, page, "tags")
      P.see("Cloth sales", "the new tag appears in Stats > Tags")
      P.look("stats cloth tag")

      P.step("ignore Linen Cloth without hiding its trade record")
      section(P, page, "items")
      P.rightClick(linen())
      P.pick("Ignore this item")
      P.expect(A.IgnoredItems.Is(P.db(), 2589), "the Stats item menu marks Linen Cloth ignored")
      P.eq(page:ItemRows()[1].soldQty, before + 11, "ignored items keep their trade records")
      P.open("bags")
      P.wait(1)
      P.notSee("Linen Cloth", "the ignored item is not offered for sale in Bags")
    end,
  },
  {
    name = "stats-long-values",
    title = "Long item names and silver-and-copper amounts show whole on the Ledger tile, Stats > Characters, Crates and Plan",
    covers = { "fal-328-truncations" },
    features = { "Stats", "Goblinomics tools" },
    boot = { pro = false, text = "largest" },
    run = function(P)
      local A, Ids = P.A, P.Ids
      -- The text without colour codes and icons, its runs of spaces one (the drawn text puts a coin's icon between)
      local function words(s) return (Ids.plain(s or ""):gsub("%s+", " ")) end
      -- ...and no space before a full stop or comma that follows an icon
      local function tight(s) return (words(s):gsub(" ([%.,])", "%1")) end
      local function drawn(s, why)
        P.expect(tight(P.text()):find(tight(s), 1, true), why .. ": \"" .. words(s) .. "\" is not drawn whole")
      end
      local view = P.view()
      local page = view.pages.stats
      -- Elowen, the one alt with today's net worth breakdown: her Gear and Other are under a gold
      local function underGold(r) return r.char:find("^Elowen") ~= nil end
      local function silverCopper(fs, silver, copper)
        local t = fs and fs:GetText() or ""
        local s, c = t:match("^(%d+)|T[^|]*Silver[^|]*|t (%d+)|T[^|]*Copper[^|]*|t$")
        return s == tostring(silver) and c == tostring(copper)
      end
      local function amounts(label)
        local worth = page.sections.chars.worthList
        local gear, other = cell(worth, underGold, "gear"), cell(worth, underGold, "other")
        if P.expect(gear and other, label .. ": the alt's Gear and Other cells are on screen") then
          P.expect(silverCopper(gear, 95, 74), label .. ": Gear reads in silver and copper", tostring(gear:GetText()))
          P.expect(silverCopper(other, 74, 59), label .. ": Other reads in silver and copper", tostring(other:GetText()))
          P.expect(fits(P, gear), label .. ": Gear shows 95s 74c whole")
          P.expect(fits(P, other), label .. ": Other shows 74s 59c whole")
          drawn(gear:GetText(), label .. " Gear")
          drawn(other:GetText(), label .. " Other")
        end
      end

      P.step("Stats > Characters at the default window")
      P.open("stats")
      P.click(page.rows.chars)
      P.eq(page.section, "chars", "the Characters report opens")
      amounts("default window")
      P.look("stats characters")

      P.step("shrink the window to its smallest with the resize grip")
      P.drag(P.window().grip, -400, 300)
      P.eq(P.window():GetWidth(), 840, "the window stops at its smallest width")
      P.eq(P.window():GetHeight(), 498, "the window stops at its smallest height")
      P.eq(A.Settings.TextOffset(A.UI.Settings()), 2, "the text is at its largest")
      P.look("stats characters smallest")

      P.step("Stats > Characters at the smallest window: scroll the unsorted list down to the alt")
      -- Picking a range fills the list again at this size, so its columns are sized by the rows on screen now (the
      -- alt's row is not one of them)
      local ranges = {}
      for _, range in ipairs(A.Market.RANGES) do ranges[range.key] = range end
      pickRange(P, ranges["7d"])
      pickRange(P, ranges["30d"])
      local worth = page.sections.chars.worthList
      for _ = 1, 4 do
        if cell(worth, underGold, "gear") then break end
        P.wheel(worth.frame, -1)
      end
      P.expect(cell(worth, underGold, "gear"), "scrolling brings the alt's row on screen")
      P.look("characters scrolled unsorted") -- FAL-349: the columns were sized before this row came into view
      for _ = 1, 4 do P.wheel(worth.frame, 1) end -- back to the top, so the sort below puts the alt in view

      P.step("Stats > Characters at the smallest window: sort by Gear to bring the alt up")
      P.click({ text = "GEAR", within = page.sections.chars.worthList.frame })
      amounts("smallest window")
      P.look("stats characters sorted by gear")

      P.step("the Ledger Next move tile names the top weekly change; its tooltip lists the aging stock")
      local potion = "Greater Nature Protection Potion"
      local function tile(label)
        P.eq(view.page, "ledger", label .. ": the Ledger tab opens")
        local t = view.pages.ledger.tiles[5]
        local ch = view.pages.ledger.change
        local top = A.Results.Top({ changes = ch.changes or {}, aged = ch.aged or {} })
        local name = top and top.itemName or "?"
        P.expect(top and top.perWeek, label .. ": the tile's change is a weekly one (FAL-629: weekly changes come first)")
        P.expect(words(t.sub:GetText()):find(name, 1, true), label .. ": the tile's sub line names " .. name .. ", got " .. words(t.sub:GetText()))
        P.expect(fits(P, t.sub), label .. ": the tile shows its sub line whole")
        local tip = words(P.hover(t) or "")
        P.expect(tip:find("Aged stock to sell, held now", 1, true) and tip:find(potion, 1, true),
          label .. ": the tile's tooltip lists the aging " .. potion .. " under its heading", tip)
        P.unhover()
        P.look(label .. " change tile")
      end
      P.open("ledger")
      P.click(view.pages.ledger.layoutButtons.detailed)
      tile("Ledger")

      -- At the largest text the tools past the window's width fold into the More menu.
      local function trading(key, label)
        if view.tradeTabs[key]:IsVisible() then P.click(view.tradeTabs[key]) else P.choose(view.tradeFlow.more, label) end
        P.eq(view.page, key == "ledger" and "ledger" or "goldmaking", label .. " opens its page")
      end
      P.mode(true)
      trading("ledger", "Ledger")
      tile("Goblinomics")

      P.step("Crates: the cheapest fill keeps its count and its long name")
      trading("crates", "Crates")
      local cr = view.pages.goldmaking.cr
      P.click(cr.chips.crates)
      local fill = cell(cr.list, function(r) return r.crateID == 248704 end, "fillName")
      if P.expect(fill, "the Parts crate is on screen") then
        P.eq(words(fill:GetText()), "16 Handful of Copper Bolts", "the cheapest fill reads with its count")
        P.expect(fits(P, fill), "the cheapest fill shows whole")
        P.see("16 Handful of Copper Bolts", "the drawn text has the whole fill")
      end
      P.look("crates")

      P.step("Plan: under a gold the summary shows its silver and copper, and the Over budget line shows whole")
      trading("plan", "Plan")
      local plan = view.pages.goldmaking.planView
      P.type(plan.box.edit, "97s", { enter = true })
      P.eq(A.DB.Get().settings.planInvest, 9700, "an Invest of 97s is saved in copper")
      -- every generated action costs 2g or more: none fits 97s, and the summary says what the cheapest costs
      P.eq(#plan.result.steps, 0, "no action fits 97s")
      P.see("Nothing fits 97", "the summary names the amount in silver")
      P.expect(fits(P, plan.summary), "the summary shows whole")
      P.expect(fits(P, plan.note), "the note beside the summary fits, or has given way")
      drawn(plan.summary:GetText(), "the Plan summary")
      local divider = cell(plan.list, function(a) return a.divider end, "itemName")
      if P.expect(divider, "the Over budget line is on screen") then
        P.expect(words(divider:GetText()):find("Over budget", 1, true), "the divider says Over budget: " .. words(divider:GetText()))
        P.expect(fits(P, divider), "the Over budget line shows whole")
        drawn(divider:GetText(), "the Over budget line")
      end
      P.look("plan 97s")
    end,
  },
  {
    name = "stats-char-pick",
    title = "A player picks a character on Stats > Characters and Stats > Capital and sees which one is picked",
    covers = { "fal-335-char-pick", "fal-335-filters-width", "fal-355-356-cuts" },
    features = { "Stats" },
    boot = { pro = true, size = "840x498", text = "largest" },
    run = function(P)
      local A = P.A
      local view = P.view()
      local page = view.pages.stats
      -- The drawn row of `list` showing character `char`, or nil when it is scrolled out.
      local function rowOf(list, char)
        local found
        list.scrollBox:ForEachFrame(function(row)
          if row.data and row.data.char == char and row:IsVisible() then found = row end
        end)
        return found
      end
      local function picked(list, char) -- the drawn rows showing as picked
        local out = {}
        list.scrollBox:ForEachFrame(function(row)
          if row.data and row:IsVisible() and row.sel and row.sel:IsShown() then out[#out + 1] = row.data.char end
        end)
        return out
      end
      for _, e in ipairs({
        { key = "chars", name = "Stats > Characters", list = function() return page.sections.chars.worthList end },
        { key = "capital", name = "Stats > Capital", list = function() return page.sections.capital.charList end },
      }) do
        P.step(e.name .. ": click a character")
        P.open("stats")
        P.click(page.rows[e.key])
        P.eq(page.section, e.key, e.name .. " opens")
        local list = e.list()
        local rows = list.rows or {}
        if P.expect(#rows >= 2, e.name .. ": the test needs two character rows, not " .. #rows) then
          P.eq(#picked(list), 0, e.name .. ": no row shows as picked before a click")
          local char = rows[1].char
          local row = rowOf(list, char)
          if P.expect(row, e.name .. ": the row of " .. char .. " is on screen") then
            P.click(row)
            P.eq(A.UI.state.char, char, e.name .. ": the click filters the window to the character")
            P.eq(view.filters:GetText(), "Filters (1)", e.name .. ": the Filters button counts the pick")
            local lay = P.PG.textLayout(view.filters.fs, view.filters.fs:GetWidth())
            P.expect(not lay.cut and lay.w <= view.filters.fs:GetWidth() + 0.5,
              e.name .. ": \"Filters (1)\" is drawn whole at the largest text in the smallest window (needs "
              .. lay.w .. " in " .. view.filters.fs:GetWidth() .. ")")
            P.see("Filters (1)")
            local on = picked(list)
            P.eq(#on, 1, e.name .. ": exactly one row shows as picked")
            P.eq(on[1], char, e.name .. ": the picked row is the clicked character")
            P.look(e.name .. " picked")

            P.step(e.name .. ": Filters clears the pick")
            P.choose(view.filters, "All characters")
            P.eq(A.UI.state.char, nil, e.name .. ": All characters clears the filter")
            P.eq(#picked(list), 0, e.name .. ": no row shows as picked after the filter is cleared")
          end
        end
      end
    end,
  },
  {
    name = "stats-crafts-per-hour",
    title = "The Stats list shows Crafts gold per hour in one coin unit, whole in the smallest window at the largest text",
    covers = { "fal-338-gph-header" },
    features = { "Stats" },
    boot = { pro = true, size = "840x498", text = "largest" },
    run = function(P)
      local A = P.A
      local suffix = A.L["%s/h"]:gsub("^%%s", "")
      local page = P.view().pages.stats
      local compute = A.CraftLoop.Compute
      local function coins(s, icon) -- how many times the coin icon is drawn in the text
        local n = 0
        for _ in s:gmatch("|T[^|]*" .. icon .. "[^|]*|t") do n = n + 1 end
        return n
      end

      P.open("stats")
      P.eq(P.window():GetWidth(), 840, "the window is at its smallest width")
      P.eq(A.Settings.TextOffset(A.UI.Settings()), 2, "the text is at its largest")
      local head = page.rows.crafts.head
      -- the headline box is as wide as its text: the section name keeps the room it needs (FAL-635)
      for _, case in ipairs({
        { 6287, "+", "Silver", "silver, with its copper left out" },
        { -6287, "-", "Silver", "a loss in silver" },
        { 87, "+", "Copper", "copper alone" },
        { 99990000, "+", "Gold", "four-digit gold" },
      }) do
        local v, sign, icon, what = case[1], case[2], case[3], case[4]
        P.step("crafting earns " .. v .. " copper an hour: " .. what)
        P.click(page.rows.money) -- the Crafts figure is worked out again when the report opens
        P.game("the crafting sessions earn " .. v .. " copper an hour", function()
          A.CraftLoop.Compute = function(...)
            local R = compute(...)
            if R and #R.items > 0 then R.perHour = v end
            return R
          end
          A.UI.ChangedNow()
        end)
        P.click(page.rows.crafts)
        P.eq(page.section, "crafts", "the Crafts entry opens its report")
        local text = (head:GetText() or ""):gsub("^|c%x%x%x%x%x%x%x%x", ""):gsub("|r$", "")
        P.expect(text:sub(1, 1) == sign and text:sub(-#suffix) == suffix,
          "the Crafts headline is a signed amount per hour: " .. text)
        P.expect(coins(text, icon) == 1, "the headline shows its " .. icon:lower() .. " unit once: " .. text)
        P.expect(coins(text, "Gold") + coins(text, "Silver") + coins(text, "Copper") == 1,
          "the headline shows one coin unit, not two (" .. P.Ids.plain(text) .. ")")
        P.expect(head:IsVisible(), "the Crafts headline shows beside its name")
        local lay = P.PG.textLayout(head, head:GetWidth())
        P.expect(not lay.cut and lay.lines and #lay.lines == 1 and lay.w <= head:GetWidth() + 0.5,
          "the Crafts headline fits its box whole (needs " .. lay.w .. " of " .. head:GetWidth() .. ")")
        P.look("stats list crafts " .. v)
      end
      P.step("no crafting time recorded: the list shows the units crafted and says so")
      P.click(page.rows.money)
      P.game("the crafting sessions have no pace", function()
        A.CraftLoop.Compute = function(...)
          local R = compute(...)
          if R and #R.items > 0 then R.perHour = nil end
          return R
        end
        A.UI.ChangedNow()
      end)
      P.click(page.rows.crafts)
      P.eq(page.rows.crafts.headTip, A.L["Units crafted: no crafting time recorded"], "the Crafts row explains a units figure")
      A.CraftLoop.Compute = compute
    end,
  },
  {
    name = "stats-fees-bars",
    title = "Stats > Fees keeps each bar clear of its amount at the largest text, and a label cut for the bar shows whole on hover",
    covers = { "fal-342-fees-bar" },
    features = { "Stats" },
    boot = { pro = true, size = "840x498", text = "largest" },
    run = function(P)
      local A = P.A
      local view = P.view()
      local page = view.pages.stats
      local order = { "cut", "lost", "exp", "can", "paid", "back", "fee", "tot" }
      local function visible(f) return f and f:IsVisible() end
      -- every bar has its room, its fill stays off the amount and every label ends before its bar
      local function clear(fees, where)
        for _, key in ipairs(order) do
          local r = fees.rows[key]
          local fill = r.bar.fill
          P.expect(r.bar:GetWidth() >= 39, where .. ": the " .. key .. " bar keeps its room (" .. r.bar:GetWidth() .. " px)")
          P.expect(not visible(fill) or fill:GetRight() <= r.bar:GetRight() + 0.5,
            where .. ": the " .. key .. " bar's fill stays inside its bar")
          P.expect(r.bar:GetRight() <= r.value:GetLeft() + 0.5, where .. ": the " .. key .. " bar ends before its amount")
          local lay = P.PG.textLayout(r.value, r.value:GetWidth())
          P.expect(not lay.cut and lay.w <= r.value:GetWidth() + 0.5, where .. ": the " .. key .. " amount shows whole")
          P.expect(r.label:GetRight() < r.bar:GetLeft(), where .. ": the " .. key .. " label ends before its bar")
        end
      end

      P.step("open Stats > Fees in the smallest window at the largest text")
      P.open("stats")
      P.click(page.rows.fees)
      P.eq(page.section, "fees", "the Fees entry opens its report")
      P.eq(P.window():GetWidth(), 840, "the window is at its smallest width")
      P.eq(A.Settings.TextOffset(A.UI.Settings()), 2, "the text is at its largest")
      local fees = page.sections.fees
      clear(fees, "this language")
      P.look("stats fees")

      P.step("a label too long for its row, as in a long translation")
      local tot = fees.rows.tot
      local text = tot.label:GetText()
      local long = text .. " " .. text .. " " .. text
      -- the cut is the point: the label gives way so the bar keeps its room, and the layout check reports it
      P.allow("layout", "truncated FALWindow/label  " .. text:sub(1, 10):gsub("%p", "%%%0"))
      P.game("the Total label is three times as long", function() tot.label:SetText(long) end)
      P.textSize(A.Settings.TextSize(A.UI.Settings()).key) -- the labels are laid out again
      clear(fees, "a long label")
      P.expect(tot.cut, "the Total label no longer fits beside its bar and is cut")
      P.look("stats fees long label")
      local tip = P.hover(tot.label)
      P.expect(tip and tip:find(long, 1, true), "hovering the cut label shows it whole: " .. tostring(tip))
      P.unhover()
      P.expect(P.tooltip() == nil, "moving away closes the tooltip")
      local cutKey
      for _, key in ipairs(order) do if not fees.rows[key].cut then cutKey = key; break end end
      if cutKey then
        local shown = P.hover(fees.rows[cutKey].label)
        P.expect(shown == nil, "a label that fits shows no tooltip: " .. tostring(shown))
        P.unhover()
      end
    end,
  },
  {
    name = "stats-capital-width",
    title = "A player reads Stats > Capital's By character list whole in the smallest window",
    covers = { "fal-341-capital-width" },
    features = { "Stats" },
    boot = { pro = true, size = "840x498" },
    run = function(P)
      local page = P.view().pages.stats
      P.step("open Stats > Capital")
      P.open("stats")
      P.click(page.rows.capital)
      P.eq(page.section, "capital", "Stats > Capital opens")
      local list = page.sections.capital.charList
      local big, slow = false, false
      for _, r in ipairs(list.rows or {}) do
        big = big or math.abs(r.value or 0) >= 1000 * 10000
        slow = slow or (r.turnDays or 0) >= 100
      end
      P.expect(big and slow, "the world has a character with 1000g of stock and one whose stock takes 100 days to turn")

      P.step("every amount and day count is drawn whole")
      local cells, shown = { value = true, cost = true, unrealised = true, turnDays = true }, 0
      list.scrollBox:ForEachFrame(function(row)
        if not (row:IsVisible() and row.data) then return end
        shown = shown + 1
        for i, col in ipairs(list.columns) do
          local fs = row.cells[i].fs
          if cells[col.key] and fs:IsVisible() then
            local lay = P.PG.textLayout(fs, fs:GetWidth())
            P.expect(not lay.cut, string.format("Capital's %s cell %q for %s is drawn whole (needs %.0f px, has %.0f)",
              col.key, fs:GetText() or "", tostring(row.data.char), P.PG.textLayout(fs).w, fs:GetWidth()))
          end
        end
      end)
      P.expect(shown >= 2, "Capital lists at least two characters, not " .. shown)
      P.look("Stats > Capital at 840x498")
    end,
  },
  {
    name = "stats-filters-prices",
    title = "A player scans, picks characters in Filters and reads Capital, Buyers, Money and Market's Sold",
    covers = { "fal-383-stats-numbers" },
    features = { "Stats" },
    boot = { pro = true },
    run = function(P)
      local A = P.A
      local function plain(s) return (tostring(s or ""):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
      P.open("stats")
      local page = P.view().pages.stats

      P.step("an Auctionator scan reprices Capital at once")
      section(P, page, "capital")
      local before = page.sections.capital.Data().value
      P.scan()
      P.wait(1)
      P.open("ledger"); P.open("stats")
      local want = A.Capital.Compute(P.db(), nil, time(), A.UI.Extra()).value
      P.expect(want ~= before, "the scan moved the stock's market value (" .. tostring(before) .. ")")
      P.eq(page.sections.capital.Data().value, want, "Capital shows the stock at the scan's prices")
      P.look("stats capital after a scan")

      P.step("the Buyers & sellers entry follows a character picked in Filters")
      section(P, page, "overview")
      local function view() return P.db(), A.UI.Range(), A.UI.state.char, time(), A.UI.Extra() end
      local function buyers() return tostring(A.StatsMore.Buyers(view()).distinct) end
      local differs = false
      for _, range in ipairs(A.Market.RANGES) do
        if range.key == "7d" or range.key == "all" then
          pickRange(P, range)
          local allBuyers = plain(page.rows.buyers.head:GetText())
          for _, char in ipairs(A.Query.Chars(P.db(), A.Util.Ruleset())) do
            P.choose(P.view().filters, char)
            P.eq(page.section, "overview", "picking a character keeps Overview open")
            P.eq(plain(page.rows.buyers.head:GetText()), buyers(), "the Buyers entry counts " .. char .. "'s buyers")
            differs = differs or buyers() ~= allBuyers
          end
          P.choose(P.view().filters, A.L["All characters"])
        end
      end
      P.expect(differs, "a character's buyer count differs from the account's, so the entry had to change")

      P.step("a character with quest gold and no AH record reads Money and Overview")
      local quester = "Questa-" .. A.Util.Ruleset()
      P.game("Questa hands in a quest for 12g 34s", function()
        local db = P.db()
        db.other[#db.other + 1] = { id = A.DB.NextId(), t = time() - 60, char = quester, kind = "quest", amount = 123400, source = "Quest" }
        A.Data.Changed()
      end)
      P.choose(P.view().filters, quester)
      section(P, page, "money")
      P.expect(page.stats.empty, "Questa has no AH record in the range")
      P.see(A.L["All gold, by source"], "Money shows the all-gold table")
      P.notSee(A.L["Nothing in this range"], "Money does not say Nothing in this range")
      section(P, page, "overview")
      P.eq(page.overview and page.overview.allNet, 123400, "Overview's All gold net is the quest gold")
      P.look("stats overview with only quest gold")
      P.click(page.rows.fees)
      P.see(A.L["Nothing in this range"], "an AH-only report says Nothing in this range")
      P.choose(P.view().filters, A.L["All characters"])

      P.step("Market's Sold column follows the character picked in Filters")
      P.open("market")
      local mv = P.view().pages.market
      local function sold()
        local out = {}
        for _, r in ipairs(mv.results.rows or {}) do if r.kind == "item" then out[r.key] = r.sold or 0 end end
        return out
      end
      local all = sold()
      local fewer, more = false, false
      for _, char in ipairs(A.Query.Chars(P.db(), A.Util.Ruleset())) do
        P.choose(P.view().filters, char)
        for key, n in pairs(sold()) do
          if n < (all[key] or 0) then fewer = true end
          if n > (all[key] or 0) then more = true end
        end
      end
      P.choose(P.view().filters, A.L["All characters"])
      P.expect(fewer, "a character picked sells fewer of some watched item than the account")
      P.expect(not more, "no character sells more of an item than the account")
      P.look("market after the Filters picks")
    end,
  },
}

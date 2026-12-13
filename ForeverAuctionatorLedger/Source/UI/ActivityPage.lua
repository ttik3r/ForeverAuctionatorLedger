-- Activity page: one feed of every event (sold, bought, posted, expired, cancelled) with a
-- type badge, item icon, quantity, unit price, signed amount and character. Filter chips per
-- type, search, and "Group by" none / type / character / day / month (In, Out, Net per group).
-- Ctrl-click toggles a row, Shift-click (after a Ctrl-click) selects a range; the footer then shows the
-- selection's in / out / net (Esc or Clear drops it). Right-click: edit a row's quantity / amount, delete
-- a manual entry. "Add entry" opens the manual entry dialog (UI/ManualEntry.lua).
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U = A.Query, A.Util

local GROUPS = {
  { key = "none", label = L["None"] }, { key = "type", label = L["Type"] }, { key = "char", label = L["Character"] },
  { key = "day", label = L["Day"] }, { key = "month", label = L["Month"] },
}
UI.ACTIVITY_GROUPS = GROUPS

local NATURAL = "_natural"
-- the chip row's top: row 1 is a button high at y 1, then a 4 px gap; the bar holds two such rows, whatever the
-- view, width or text size (the skin sets the button height)
local function row2Y() return 1 + S.theme.btnH + 4 end
local function barH() return row2Y() + S.theme.btnH + 1 end
local FEED_FLEX = 310 -- least room for the AH feed's Item and Character together, at the normal text size
local SEARCH_MAX, SEARCH_MIN = 320, 140 -- the search box fills row 1 between the view switch and Group by, within these

local function groupLabel(key)
  for _, g in ipairs(GROUPS) do if g.key == key then return g.label end end
  return L["None"]
end

function UI.CreateActivityPage(parent, ctx)
  local page = { group = "none", kinds = {}, search = "" }
  for _, k in ipairs(Q.KINDS) do page.kinds[k] = true end
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Toolbar, two fixed rows (the list below never moves): row 1 holds the view switch, the search (Auction House view),
  -- Group by and Add entry; row 2 holds the current view's filter chips, a one-line Skin.Flow whose chips that do not
  -- fit fold into More (page:Layout). Room for a later Services view sits in the view switch.
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(barH())
  page.bar = bar

  -- View switch: Auction House (default) or Other (quests, loot, mail, trades; UI/OtherActivity.lua).
  local viewAH = S.FitWidth(S.Button(bar, L["Auction House"], 104, nil, function() page:SetView("ah") end), 104)
  viewAH:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -1)
  local viewOther = S.FitWidth(S.Button(bar, L["Other"], 56, nil, function() page:SetView("other") end), 56)
  viewOther:SetPoint("LEFT", viewAH, "RIGHT", 4, 0)
  page.viewButtons = { ah = viewAH, other = viewOther }
  local ahControls = {}

  local search = S.SearchBox(bar, L["Search items"], function(t)
    if t ~= page.search then page.search = t; page:Refresh() end
  end)
  search:SetPoint("LEFT", viewOther, "RIGHT", 14, 0)
  search:SetWidth(SEARCH_MAX) -- page:Layout narrows it to the room row 1 leaves
  ahControls[#ahControls + 1] = search
  page.searchBox = search

  -- The chips live on ahBar (the whole toolbar), so the view switch hides them with one call.
  local ahBar = CreateFrame("Frame", nil, bar)
  ahBar:SetAllPoints(bar)
  ahControls[#ahControls + 1] = ahBar
  local ahFlow = S.Flow(ahBar, { gap = 4, rowGap = 4, maxLines = 1 })
  local chips, kindItems = {}, {}
  page.kindChips, page.chipFlow = chips, ahFlow
  for _, k in ipairs(Q.KINDS) do
    local kind = S.KINDS[k]
    local b = S.FitWidth(S.Button(ahBar, kind.label, k == "cancelled" and 74 or 62, nil, function()
      S.ChipClick(Q.KINDS, page.kinds, chips, k)
      page:Layout() -- More shows whether a folded chip is on
      page:Refresh()
    end), k == "cancelled" and 74 or 62)
    S.ChipTip(b)
    b:SetAccent(kind.color)
    b:SetSelected(true)
    chips[k] = b
    kindItems[#kindItems + 1] = { b = b, label = kind.label, selected = function() return page.kinds[k] end,
      pick = function()
        page.kinds[k] = not page.kinds[k]
        b:SetSelected(page.kinds[k])
        page:Layout() -- More shows whether a folded chip is on
        page:Refresh()
      end }
  end

  -- "Flips" chip (Goblinomics only): only sold rows that resell purchased stock (Ledger/Flips.lua).
  local function toggleFlips()
    page.flipsOnly = not page.flipsOnly
    page.flipChip:SetSelected(page.flipsOnly)
    page:Layout()
    page:Refresh()
  end
  local flipChip = S.FitWidth(S.Button(ahBar, L["Flips"], 52, nil, toggleFlips), 52)
  page.flipChip = flipChip
  -- lead + rule: a wider gap with a divider sets it apart from the kind chips (a different kind of filter). The rule
  -- is the chip's own texture, so it hides with the chip (Ledger mode, folded into More).
  local flipRule = S.Divider(flipChip, C.border, 0.9)
  flipRule:SetSize(1, 14)
  page.flipRule = flipRule
  local flipItem = { b = flipChip, label = L["Flips"], lead = 8, rule = flipRule,
    selected = function() return page.flipsOnly == true end, pick = toggleFlips }
  local proItems = { unpack(kindItems) }
  proItems[#proItems + 1] = flipItem

  local addBtn = S.FitWidth(S.Button(bar, L["Add entry"], 76, nil, function() UI.ShowEntryDialog() end), 76)
  addBtn:SetPoint("TOPRIGHT", bar, "TOPRIGHT", 0, -1)
  addBtn:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if tip then tip:Title(L["Also /fal add sale|purchase|other <item or text> <qty> <gold>"]):Show() end
  end)
  addBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.addButton = addBtn

  local groupBtn = S.FitWidth(S.Button(bar, "", 130, nil, function(self)
    UI.OpenMenu(self, function(_, root)
      for _, g in ipairs(GROUPS) do
        root:CreateRadio(g.label, function() return page.group == g.key end,
          function() page:SetGroup(g.key) end)
      end
    end)
  end), 130)
  groupBtn:SetPoint("RIGHT", addBtn, "LEFT", -4, 0)
  page.groupButton = groupBtn -- shown by page:Layout: the AH view and the Other list (not Sessions)

  -- Footer line
  local footer = S.Text(f, S.FONT, "LEFT")
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 2, 3)
  footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 3)
  footer:SetHeight(16)

  -- Row selection (shared by the AH feed and the Other view): page.sel = { [id] = true }.
  page.sel = {}
  local clearBtn = S.Button(f, L["Clear"], 50, nil, function() page:ClearSelection() end)
  clearBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 2)
  clearBtn:Hide()
  page.clearButton = clearBtn

  function page:SelCount()
    local n = 0
    for _ in pairs(self.sel) do n = n + 1 end
    return n
  end

  -- Footer: the view's totals line, or the selection's sum while rows are selected.
  function page:SetFooter(rows, text)
    self.footRows, self.footText = rows, text
    local s = Q.SumSelected(rows, self.sel)
    if s.n > 0 then
      footer:SetText(L["%d selected \194\183 in %s \194\183 out %s \194\183 net %s"]:format(s.n,
        S.Color(U.CoinsShort(s.inn), "green"), S.Color(U.CoinsShort(s.out), "red"), S.Signed(s.net)))
    else
      footer:SetText(text or "")
    end
    clearBtn:SetShown(s.n > 0)
    return s
  end

  function page:AfterSelection()
    local n = self:SelCount()
    if self.feed then self.feed:RefreshSelection() end
    if self.other then self.other.list:RefreshSelection() end
    self:SetFooter(self.footRows, self.footText)
    -- Esc clears the selection while there is one; every other key goes on to the game.
    UI.SetKeyboard(f, n > 0)
  end

  function page:ClearSelection()
    if next(self.sel) == nil and not self.anchor then return end
    self.sel, self.anchor = {}, nil
    self:AfterSelection()
  end

  -- True when the row is selected: a folded Other row (Other.Fold: ids, no id) when every record in it is.
  function page:IsSelected(d)
    if not d.ids then return d.id ~= nil and self.sel[d.id] == true end
    for _, id in ipairs(d.ids) do if not self.sel[id] then return false end end
    return true
  end

  -- mode "toggle" (Ctrl-click) or "range" (Shift-click from the last toggled row); list = the list clicked. A folded
  -- Other row selects or clears every record in it.
  function page:Select(list, d, mode)
    local ids = d.ids or (d.id ~= nil and { d.id })
    if not ids then return end
    if mode == "toggle" then
      local on = (not self:IsSelected(d)) or nil
      for _, id in ipairs(ids) do self.sel[id] = on end
      self.anchor = ids[1]
    else
      Q.SelectRange(list.rows or {}, self.sel, self.anchor, ids[1])
    end
    self:AfterSelection()
  end

  function page:CanRange() return self.anchor ~= nil end

  f:SetScript("OnKeyDown", function(self, key)
    if key == "ESCAPE" and page:SelCount() > 0 then
      UI.SetPropagate(self, false)
      page:ClearSelection()
    else
      UI.SetPropagate(self, true)
    end
  end)

  local function amount(r) return r.amount and S.Signed(r.amount) or S.Color("-", "dim") end
  local function rowTip(d, tip)
    tip = S.TipOn(tip)
    if d.t then tip:Line(date("%Y-%m-%d %H:%M:%S", d.t)) end
    if d.kind == "sold" then
      local fl = d.flip -- only in Goblinomics (page:Events)
      if fl then
        tip:Good(L["Flip: %d of %d units bought on the AH, %s, held %s%s"]:format(fl.qty, fl.saleQty,
          (fl.net >= 0 and "+" or "-") .. U.Coins(math.abs(fl.net), true), U.Elapsed(fl.hold),
          fl.roi and (", " .. L["ROI %+.0f%%"]:format(fl.roi)) or ""))
      end
      tip:Line(L["Received %s, AH cut %s"]:format(U.Coins(d.inn, true), U.Coins(d.out, true)))
      if d.buyer then tip:Line(L["Buyer: %s"]:format(d.buyer)) end
    elseif d.kind == "bought" and d.seller and d.seller ~= "" then
      tip:Line(L["Seller: %s"]:format(d.seller))
    elseif d.kind == "posted" then
      tip:Line(L["Deposit %s"]:format(U.Coins(d.out, true)))
    elseif (d.kind == "expired" or d.kind == "cancelled") and d.depositLost then
      tip:Line(L["Deposit lost %s"]:format(U.Coins(d.depositLost, true)))
    end
    if d.char and d.char ~= "" then tip:Line(L["Character: %s"]:format(d.char)) end
    if d.estimated then
      tip:Warn(L["Estimated at the market price (invoice not readable)"])
    elseif d.provisional then
      tip:Warn(L["Estimated from the mail (invoice not readable)"])
    end
    if d.manual then tip:Line(L["Manual entry (right-click to edit or delete)"], "gold") end
    if d.edited then
      tip:Line(L["Edited by hand"], "gold")
      for _, line in ipairs(A.Manual.OrigLines(d.orig)) do tip:Line(line) end
    end
  end

  local function goMarket(d)
    local key = d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)
    UI.ShowItem(key)
  end

  -- Right-click menu: edit quantity / amount of any record, delete a manual entry.
  local function rowMenu(row, d)
    UI.OpenMenu(row, function(_, root)
      root:CreateTitle(d.itemName or A.Other.SourceText(d.source, d.kind) or L["Entry"])
      if d.itemName then root:CreateButton(L["Open item"], function() goMarket(d) end) end
      if not d.n then
        root:CreateButton(L["Edit quantity / amount..."], function() UI.ShowEntryDialog(d.id) end)
        if d.manual then
          root:CreateButton(L["Delete manual entry"], function()
            if A.Manual.Delete(A.DB.Get(), d.id) then page.sel[d.id] = nil end
          end)
        end
      end
      if d.itemID then root:CreateDivider(); UI.AddItemEntries(root, d.itemID, { name = d.itemName }) end
    end)
  end
  page.RowMenu = rowMenu


  local function flipText(r)
    local fl = r.flip
    if not fl then return "" end
    local d = U.HoldText(fl.hold)
    return S.Color(L["Flip"] .. " ", "muted") .. S.Signed(fl.net) .. S.Color(" \194\183 " .. d, "muted")
  end

  -- Above the normal text size in a narrow window, Unit (Amount / Qty) hides first, then Flip (the row tooltip
  -- keeps it), so Item and Character keep FEED_FLEX px between them (FAL-332).
  local feedCols = {
    { key = "t", title = L["When"], width = 76, kind = "text", text = function(r) return S.Color(U.Ago(time() - (r.t or 0)), "muted") end },
    { key = "kind", title = L["Type"], width = 92, firstAsc = true, kind = "badge", badge = function(r) return r.kind end },
    { key = "itemName", title = L["Item"], weight = 40, firstAsc = true, kind = "item",
      text = function(r) return S.ItemName(r.itemName, r.itemID, r.link) .. S.Color(A.Manual.Mark(r), "muted") end },
    { key = "qty", title = L["Qty"], width = 50, text = function(r) return tostring(r.qty) end },
    { key = "unit", title = L["Unit"], width = 104, drop = 2,
      text = function(r) return r.unit and U.CoinsShort(r.unit) or "" end },
    { key = "amount", title = L["Amount"], width = 124, text = amount },
    { key = "flipNet", title = L["Flip"], width = 130, drop = 1, text = flipText, shown = function() return A.Mode.Pro() end },
    { key = "char", title = L["Character"], weight = 22, firstAsc = true,
      text = function(r) return S.Color(r.char or "", "muted") end },
  }
  -- The empty lists' Show all button (page:ClearOwnFilters, then the shared character, AH and range picks).
  page.showAll = UI.ShowAllAction(function() return page:HintOpts() end, function() page:ClearOwnFilters() end)
  local feed = UI.CreateList(f, feedCols, { sortKey = "t", sortAsc = false, id = "activity.feed", minFlex = FEED_FLEX, ownMenu = true,
    onSort = function() page:Refresh() end,
    onTooltip = rowTip, onItemOpen = goMarket, emptyText = L["No activity for this filter"], emptyHint = function() return page:EmptyHint() end,
    emptyAction = page.showAll,
    onClick = function(d, button, row)
      if button == "RightButton" and row then rowMenu(row, d) else goMarket(d) end
    end,
    onSelect = function(d, mode) page:Select(page.feed, d, mode) end,
    canRange = function() return page:CanRange() end,
    isSelected = function(d) return d.id ~= nil and page.sel[d.id] == true end })
  feed.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  feed.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 2, 4)

  local groupCols = {
    { key = "name", title = L["Group"], weight = 40, firstAsc = true,
      text = function(r) return r.kind and S.Color(S.KINDS[r.kind].label, S.KINDS[r.kind].color) or r.name end },
    { key = "count", title = L["Events"], width = 80, text = function(r) return tostring(r.count) end },
    { key = "inn", title = L["In"], weight = 18, text = function(r) return S.Color(U.CoinsShort(r.inn), r.inn > 0 and "green" or "muted") end },
    { key = "out", title = L["Out"], weight = 18, text = function(r) return S.Color(U.CoinsShort(r.out), r.out > 0 and "red" or "muted") end },
    { key = "net", title = L["Net"], weight = 18, text = function(r) return S.Signed(r.net) end },
  }
  local groups = UI.CreateList(f, groupCols, { sortKey = NATURAL, sortAsc = true, rowH = 26, id = "activity.groups",
    onSort = function() page:Refresh() end, emptyText = L["No activity for this filter"],
    emptyHint = function() return page:EmptyHint() end, emptyAction = page.showAll })
  groups.frame:SetAllPoints(feed.frame)
  groups.frame:Hide()
  page.feed, page.groups = feed, groups

  local other = UI.CreateOtherView(page, f, bar, footer, ctx)
  page.other = other

  -- Lays the toolbar out for the view and mode: row 1 is the same in both views (the search only in the Auction House
  -- view, where it filters items); row 2 holds the view's chips, folding what does not fit into More. The bar's height is
  -- fixed. Which list is up is re-derived from the view and group every time (SyncLists), never left to the last transition.
  function page:Layout()
    self:SyncLists()
    local w = bar:GetWidth() or 0
    if self.view == "other" then
      local sessions = other.sessionsOn
      groupBtn:SetShown(not sessions)
      other:Fit(w, row2Y())
    else
      groupBtn:Show()
      local items = A.Mode.Pro() and proItems or kindItems
      if not A.Mode.Pro() then flipChip:Hide() end
      local left = viewAH:GetWidth() + 4 + viewOther:GetWidth() + 14
      local sw = SEARCH_MAX
      if w > 0 then
        sw = math.max(SEARCH_MIN, math.min(SEARCH_MAX, w - left - 12 - groupBtn:GetWidth() - 4 - addBtn:GetWidth() - 4))
      end
      search:SetWidth(sw)
      ahFlow:Set(items)
      ahFlow:Fit(w, { x = 0, y = row2Y() })
    end
    if math.abs((bar:GetHeight() or 0) - barH()) > 0.5 then bar:SetHeight(barH()) end
  end
  bar:SetScript("OnSizeChanged", function() page:Layout() end)
  S.OnRelayout(function() page:Layout() end) -- after every button's own text size / skin refit

  -- "ah" | "other"; the choice is remembered in settings.activityView.
  function page:SetView(view, noSave)
    view = view == "other" and "other" or "ah"
    self.view = view
    self:ClearSelection()
    if not noSave then UI.Settings().activityView = view ~= "ah" and view or nil end
    local ah = view == "ah"
    for _, c in ipairs(ahControls) do c:SetShown(ah) end
    other:SetShown(not ah)
    viewAH:SetSelected(ah)
    viewOther:SetSelected(not ah)
    self:Layout()
    self:Refresh()
  end

  -- Which list is up: the feed or the Other list when ungrouped, the group list when grouped (both views), Sessions.
  function page:SyncLists()
    local ah, grouped = self.view ~= "other", self.group ~= "none"
    local sessions = not ah and other.sessionsOn
    feed.frame:SetShown(ah and not grouped)
    groups.frame:SetShown(grouped and not sessions)
    other.list.frame:SetShown(not ah and not grouped and not sessions)
    other.sessions.frame:SetShown(sessions and true or false)
  end

  function page:SetGroup(key)
    self.group = key
    self:ClearSelection()
    groupBtn:SetLabel(L["Group by: %s"]:format(groupLabel(key)))
    self:Layout()
    groups:SetSort(NATURAL, true) -- types in feed order, characters A-Z, days and months newest first
    self:Refresh()
  end

  -- Every event of the range with its flip (Goblinomics), built once per data, range, character, filter or minute
  -- change: the search, the chips and the sort then work on this list instead of querying the records again.
  local base -- dropped when the page hides: the events are most of the page's memory
  f:HookScript("OnHide", function() base = nil end)
  local function sameFilter(a, b)
    for k, v in pairs(a) do if b[k] ~= v then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
  end

  function page:BaseEvents()
    local db, now = A.DB.Get(), time()
    local extra, range, char = ctx.Extra(), UI.Range(), UI.state.char
    local pro = A.Mode.Pro() -- flips are a Goblinomics feature
    local minute, same = now - now % 60, pro and A.Flips.SameChar(db) or false
    local b = base
    if b and b.db == db and b.v == A.Data.version and b.range == range and b.char == char and b.minute == minute
      and b.pro == pro and b.same == same and sameFilter(b.extra, extra) then
      return b
    end
    local events = Q.Activity(db, range, char, now, extra)
    if pro then
      for _, e in ipairs(events) do
        if e.kind == "sold" then
          e.flip = A.Flips.SaleFlip(e.id, db)
          e.flipNet = e.flip and e.flip.net or nil
        end
      end
    end
    base = { db = db, v = A.Data.version, range = range, char = char, minute = minute, pro = pro, same = same,
      extra = extra, events = events, low = {} }
    return base
  end

  -- The reason an empty list gives (UI.FilterHint): realm, character and range apply to both views; the AH pick and the item
  -- search only to the AH view, which also names the types its chips hide and the Flips chip. Other has no AH pick or search.
  function page:HintOpts()
    local otherView = self.view == "other"
    local extra = {}
    local q = not otherView and (self.search or ""):match("^%s*(.-)%s*$")
    if q and q ~= "" then extra[#extra + 1] = '"' .. q .. '"' end
    local hidden = {}
    if otherView then
      for _, label in ipairs(other:HiddenKinds()) do hidden[#hidden + 1] = label end
    else
      for _, k in ipairs(Q.KINDS) do if not self.kinds[k] then hidden[#hidden + 1] = S.KINDS[k].label end end
      if self.flipsOnly and A.Mode.Pro() then extra[#extra + 1] = L["Flips"] end
    end
    if #hidden > 0 then extra[#extra + 1] = L["hiding %s"]:format(table.concat(hidden, ", ")) end
    return { range = true, noAH = otherView, extra = extra }
  end
  function page:EmptyHint() return UI.FilterHint(self:HintOpts()) end

  -- The empty list's Show all: every type chip on (what Shift-click on a chip does), the search and the Flips chip off,
  -- and the character, AH and range picks the reason names back to all.
  function page:ClearOwnFilters()
    if self.view == "other" then
      other:ShowAllKinds()
    else
      S.ChipsAll(Q.KINDS, self.kinds, chips)
      self.flipsOnly = false
      flipChip:SetSelected(false)
      self.search = ""
      search:SetText("")
    end
    self:Layout() -- More shows whether a folded chip is on
    self:Refresh()
  end

  -- The events the chips and the search let through: newest first, or in the order of column `key` (asc) when given.
  -- A new list. The base list is sorted once per column and direction; filtering keeps that order, so a chip or a
  -- letter in the search never sorts again.
  function page:Events(key, asc)
    local b = self:BaseEvents()
    local from = b.events
    if key and not (key == "t" and asc == false) then
      if b.sortKey ~= key or b.sortAsc ~= asc then
        local copy = {}
        for i, e in ipairs(from) do copy[i] = e end
        b.sorted, b.sortKey, b.sortAsc = Q.Sort(copy, key, asc), key, asc
      end
      from = b.sorted
    end
    local want = (self.search or ""):lower()
    local flipsOnly = self.flipsOnly and b.pro
    local low, out = b.low, {}
    for _, e in ipairs(from) do
      if self.kinds[e.kind] and (not flipsOnly or e.flip) then
        local keep = true
        if want ~= "" then
          local name = low[e]
          if not name then name = e.itemName ~= "?" and e.itemName:lower() or ""; low[e] = name end -- "?": no name recorded
          keep = name:find(want, 1, true) ~= nil
        end
        if keep then out[#out + 1] = e end
      end
    end
    return out
  end

  -- Ledger mode drops the Flips chip, the Flip column and the flips-only filter; Goblinomics brings them back.
  function page:ApplyMode()
    if not A.Mode.Pro() then
      self.flipsOnly = false
      flipChip:SetSelected(false)
      if feed.sortKey == "flipNet" then feed:SetSort("t", false) end
    end
    feed:Reflow()
    self:Layout()
    if f:IsVisible() then self:Refresh() end
  end

  -- Events or Other rows grouped by self.group, in the group list's sort; kinds = the Type groups' order (AH feed's default).
  function page:GroupRows(events, kinds)
    local rows = Q.GroupEvents(events, self.group, kinds)
    if groups.sortKey ~= NATURAL then Q.Sort(rows, groups.sortKey, groups.sortAsc) end
    return rows
  end

  function page:Rows()
    if self.group == "none" then
      local events = self:Events(feed.sortKey, feed.sortAsc)
      return events, events
    end
    local events = self:Events()
    return self:GroupRows(events), events
  end

  function page:Refresh()
    if not A.DB.ready then return end
    local want = UI.Settings().activityView == "other" and "other" or "ah"
    if want ~= self.view then return self:SetView(want, true) end
    if self.view == "other" then return other:Refresh() end
    local rows, events = self:Rows()
    local list = self.group == "none" and feed or groups
    list:SetRows(rows)
    local inn, out = 0, 0
    for _, e in ipairs(events) do inn = inn + e.inn; out = out + e.out end
    self:SetFooter(events, L["%d events    In %s    Out %s    Net %s"]:format(#events,
      S.Color(U.CoinsShort(inn), "green"), S.Color(U.CoinsShort(out), "red"), S.Signed(inn - out)))
    groupBtn:SetLabel(L["Group by: %s"]:format(groupLabel(self.group)))
    self:Layout()
  end

  function page:Export()
    if not A.DB.ready then return end
    if self.view == "other" then return other:Export() end
    local rows, events = self:Rows()
    if self.group == "none" then return Q.ActivityCSV(rows) end
    return Q.GroupCSV(rows)
  end

  groupBtn:SetLabel(L["Group by: %s"]:format(L["None"]))
  page.view = "ah"
  viewAH:SetSelected(true)
  page:ApplyMode()
  A.Mode.Subscribe(function() page:ApplyMode() end)
  return page
end

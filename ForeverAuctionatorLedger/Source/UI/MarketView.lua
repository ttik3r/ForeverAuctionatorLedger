-- Market page: the trading terminal. This file is the shell and the filters pane; the results list is
-- UI/MarketResults.lua and the item detail is UI/MarketDetail.lua. See docs/design.md, "Market view".
--   Wide window:   filters + watch groups | sortable results | detail
--   Narrow window: results (search + Filters menu) | detail
-- The layout is the same in Ledger and Goblinomics mode.
-- The page state (search, group, category and quick filters, sort, selection) is saved in settings
-- (marketQuery, marketGroup, marketCat, marketOwned, marketSold, marketSort, marketSortAsc, marketSel), so a
-- rebuilt window opens as it was. Watch groups change only through A.Watch.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local M = A.Market
local W = A.Watch
local U = A.Util
local R = UI.MarketRow
-- Looked up per call: AuctionatorHistory.lua may load after this file.
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local FILTERS_W = 178   -- filters pane (wide layout)
local MIN_RESULTS = 330
local MIN_DETAIL = 400
local GAP = 6
local ROW_H = 24

local function settings() return UI.Settings() end

local function boxText(self)
  local box = self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
  return box and box:GetText() or ""
end

-- ## Group popups: new, rename, delete. data = { mv, id, key }: key is an item to put in the new group.
StaticPopupDialogs["AHLEDGER_NEW_GROUP"] = {
  text = L["Name of the new watch group (for example Raid prep):"],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  OnAccept = function(self, data)
    local s = settings()
    local id, why = W.Create(s, boxText(self))
    if not id then A.Print(why); return end
    if data and data.key then M.PinTo(s, data.key, id, A.DB.Get(), time()) end
    if data and data.mv then data.mv:SetGroup(id) else A.Data.Changed() end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["AHLEDGER_RENAME_GROUP"] = {
  text = L["New name for the watch group %s:"],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  OnAccept = function(self, data)
    local ok, why = W.Rename(settings(), data.id, boxText(self))
    if not ok then A.Print(why); return end
    if data.mv then data.mv:Refresh() else A.Data.Changed() end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["AHLEDGER_DELETE_GROUP"] = {
  text = L["Delete the watch group %s? Its items move to Ungrouped and stay watched."],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  OnAccept = function(_, data)
    local ok, why = W.Delete(settings(), data.id)
    if not ok then A.Print(why); return end
    if not data.mv then A.Data.Changed()
    elseif data.mv.group == data.id then data.mv:SetGroup("all") else data.mv:Refresh() end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function groupName(id)
  for _, g in ipairs(W.Groups(settings())) do if g.id == id then return W.GroupName(g) end end
end

function UI.CreateMarketView(parent, ctx)
  local mv = { query = "", group = "all", sortAsc = false }
  local f = CreateFrame("Frame", nil, parent)
  mv.frame = f
  function mv.Extra() return ctx and ctx.Extra and ctx.Extra() or nil end

  local s0 = A.DB.ready and settings() or {}
  mv.query = s0.marketQuery or ""
  mv.group = s0.marketGroup or "all"
  mv.cat, mv.fOwned, mv.fSold = s0.marketCat, s0.marketOwned == true, s0.marketSold == true
  mv.sortKey, mv.sortAsc = s0.marketSort, s0.marketSortAsc == true
  mv.sel = s0.marketSel

  -- ## Panes ---------------------------------------------------------------------
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(FILTERS_W)
  mv.filters = left
  mv.results = UI.CreateMarketResults(f, mv)
  mv.detail = UI.CreateMarketDetail(f, mv)
  local res, det = mv.results, mv.detail

  -- The one search box: at the top of the filters pane in the three-pane layout, else above the results.
  local searchBox = S.SearchBox(res.toolbar, L["Search items"], function(t)
    if t == mv.query then return end
    mv.query = t
    settings().marketQuery = t ~= "" and t or nil
    mv:Refresh()
  end)
  mv.searchBox = searchBox
  searchBox:SetText(mv.query)

  -- Narrow layout: the filters fold into this menu.
  local filtersButton = S.FitWidth(S.Button(res.toolbar, L["Filters"], 70, nil, function(self) mv:FiltersMenu(self) end), 70)
  mv.filtersButton = filtersButton

  -- ## Filters pane ----------------------------------------------------------------
  local groupsLabel = S.Label(left, L["Watch groups"])

  local content = CreateFrame("Frame", nil, left)
  local scrollBox = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
  scrollBox:SetAllPoints(content)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 2, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 2, 2)
  mv.groupBox, mv.groupList = scrollBox, content
  local view = CreateScrollBoxListLinearView()
  local rowH = S.RowH(ROW_H)
  view:SetElementExtent(rowH)
  view:SetElementInitializer("AHLedgerRowTemplate", function(row, d)
    if not row.name then
      row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
      row.sel:SetAllPoints(); S.SelectFill(row.sel)
      row.selBar = row:CreateTexture(nil, "ARTWORK")
      row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0); row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
      row.selBar:SetWidth(2); S.SetColor(row.selBar, C.gold)
      row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
      local hl = row:GetHighlightTexture()
      if hl then S.SetColor(hl, C.hi) end
      row.count = S.Text(row, S.FONT_SMALL, "RIGHT", C.muted)
      row.count:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row.pct = S.Text(row, S.FONT_SMALL, "RIGHT")
      row.pct:SetPoint("RIGHT", row.count, "LEFT", -6, 0)
      row.name = S.Text(row, S.FONT_SMALL)
      row.name:SetPoint("LEFT", row, "LEFT", 8, 0)
      row.name:SetPoint("RIGHT", row.pct, "LEFT", -6, 0)
      row:SetScript("OnEnter", function(self)
        local c = self.data and self.data.change
        if not (c and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.data.name, 1, 0.82, 0)
        GameTooltip:AddLine(L["24h price change of the group's items, summed: %s to %s."]:format(U.CoinsShort(c.first), U.CoinsShort(c.last)), 1, 1, 1, true)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      row:SetScript("OnClick", function(self, button)
        if not self.data then return end
        if button == "RightButton" then mv:GroupMenu(self.data, self) else mv:SetGroup(self.data.id) end
      end)
    end
    row.data = d
    row:SetHeight(rowH)
    local on = d.id == mv:Group()
    row.sel:SetShown(on); row.selBar:SetShown(on)
    row.name:SetText(d.name)
    row.pct:SetText(d.change and R.ChangeText(d.change) or "")
    row.count:SetText(tostring(d.count))
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

  -- The block under the list: the group buttons, the category dropdown on a line of its own (full width, names
  -- the chosen category), then the Owned and Sold before checks on one line (the pane widens to fit them).
  local block = CreateFrame("Frame", nil, left)
  block:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 8, 8)
  block:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
  local newBtn = S.FitWidth(S.Button(block, L["New"], 40, nil, function() mv:NewGroup() end), 40, 14)
  local renBtn = S.FitWidth(S.Button(block, L["Rename"], 50, nil, function() mv:RenameGroup() end), 50, 14)
  local delBtn = S.FitWidth(S.Button(block, L["Delete"], 46, nil, function() mv:DeleteGroup() end), 46, 14)
  local catBtn = S.Button(block, L["All Categories"], 80, nil, function(self) mv:CategoryMenu(self) end)
  local ownedCheck = S.Check(block, L["Owned"], function(self)
    self:SetChecked(not self:GetChecked()); mv:SetFilter("fOwned", self:GetChecked())
  end)
  local soldCheck = S.Check(block, L["Sold before"], function(self)
    self:SetChecked(not self:GetChecked()); mv:SetFilter("fSold", self:GetChecked())
  end)
  local groupFlow = S.Flow(block, { gap = 4, wrap = true })
  groupFlow:Set({ { b = newBtn }, { b = renBtn }, { b = delBtn } })
  local CHECK_GAP = 8
  local checkFlow = S.Flow(block, { gap = CHECK_GAP, wrap = true })
  checkFlow:Set({ { b = ownedCheck }, { b = soldCheck } })
  -- The filters pane's width: FILTERS_W, wider when the text size needs it for both checks on one line.
  local function filtersW()
    return math.max(FILTERS_W, math.ceil(ownedCheck:GetWidth() + CHECK_GAP + soldCheck:GetWidth()) + 16)
  end
  mv.buttons = { new = newBtn, rename = renBtn, delete = delBtn, category = catBtn, owned = ownedCheck, sold = soldCheck }
  local function hintOn(b, title, text)
    b:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(title, 1, 0.82, 0)
      GameTooltip:AddLine(text, 1, 1, 1, true)
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  hintOn(ownedCheck, L["Owned"], L["Only items you hold (bags, bank, mail or listed on the AH, any character)."])

  local function categoryLabel()
    for _, c in ipairs(R.CATEGORIES) do if c[1] == mv.cat then return c[2] end end
  end

  -- Vertical layout of the pane: search, label, list, then the block.
  function mv:ArrangeFilters()
    local pw = left:GetWidth() or FILTERS_W
    local inner = math.max(40, pw - 16)
    local sh = S.theme.btnH
    searchBox:SetHeight(sh)
    groupsLabel:ClearAllPoints()
    groupsLabel:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -(8 + sh + 10))
    catBtn:SetLabel(categoryLabel() or L["All Categories"])
    renBtn:SetEnabled(self:EditableGroup() ~= nil)
    delBtn:SetEnabled(self:EditableGroup() ~= nil)
    local gap = 6
    local y = groupFlow:Fit(inner) + gap
    catBtn:SetWidth(inner)
    catBtn:ClearAllPoints()
    catBtn:SetPoint("TOPLEFT", block, "TOPLEFT", 0, -y)
    y = y + catBtn:GetHeight() + gap
    y = y + checkFlow:Fit(inner, { y = y })
    block:SetHeight(math.max(1, y))
    local bh = block:GetHeight()
    local rh = S.RowH(ROW_H)
    if rh ~= rowH then rowH = rh; view:SetElementExtent(rh) end
    content:ClearAllPoints()
    content:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -(8 + sh + 10 + 16))
    content:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -14, 8 + bh + 8)
  end

  -- 24h change per item key ({ first, last, ... } or false), dropped when the price data moves (History.Stamp).
  local change24, change24Stamp = {}, nil
  local function changeOf(key)
    local stamp = A.History.Stamp()
    if stamp ~= change24Stamp then change24, change24Stamp = {}, stamp end
    local c = change24[key]
    if c == nil then c = M.Change24h(H.History(key)) or false; change24[key] = c end
    return c or nil
  end

  function mv:RefreshGroups()
    local s = settings()
    local all = M.Watchlist(s, A.DB.Get(), time())
    local rows = { { id = "all", name = L["All watched"], count = #all, change = M.SumChange(all, changeOf) } }
    for _, g in ipairs(W.Groups(s)) do
      rows[#rows + 1] = { id = g.id, name = W.GroupName(g), count = #g.items, change = M.SumChange(g.items, changeOf) }
    end
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    ownedCheck:SetChecked(self.fOwned)
    soldCheck:SetChecked(self.fSold)
    self:ArrangeFilters()
    self.groupRows = rows
  end

  -- ## State ---------------------------------------------------------------------
  -- The open group: "all" when the saved group no longer exists.
  function mv:Group()
    if self.group ~= "all" and groupName(self.group) then return self.group end
    return "all"
  end

  -- Id of the open group when it can be renamed or deleted (not All watched, not Ungrouped).
  function mv:EditableGroup()
    local id = self:Group()
    if id == "all" or id == W.UNGROUPED then return nil end
    return id
  end

  function mv:SetGroup(id)
    self.group = id or "all"
    settings().marketGroup = self.group ~= "all" and self.group or nil
    self:Refresh()
  end

  function mv:SetFilter(name, value)
    self[name] = value
    local keys = { fOwned = "marketOwned", fSold = "marketSold", cat = "marketCat" }
    settings()[keys[name]] = value or nil
    self:Refresh()
  end

  -- Column header click: first click sorts one way, the second the other way, the third restores the list order.
  function mv:Sort(key)
    local first = key == "name"
    if self.sortKey ~= key then self.sortKey, self.sortAsc = key, first
    elseif self.sortAsc == first then self.sortAsc = not first
    else self.sortKey, self.sortAsc = nil, false end
    local s = settings()
    s.marketSort, s.marketSortAsc = self.sortKey, self.sortKey and self.sortAsc or nil
    self:Refresh()
  end

  function mv:NewGroup(key)
    if StaticPopup_Show then StaticPopup_Show("AHLEDGER_NEW_GROUP", nil, nil, { mv = self, key = key }) end
  end
  function mv:RenameGroup()
    local id = self:EditableGroup()
    if id and StaticPopup_Show then StaticPopup_Show("AHLEDGER_RENAME_GROUP", groupName(id), nil, { mv = self, id = id }) end
  end
  function mv:DeleteGroup()
    local id = self:EditableGroup()
    if id and StaticPopup_Show then StaticPopup_Show("AHLEDGER_DELETE_GROUP", groupName(id), nil, { mv = self, id = id }) end
  end

  -- ## Menus -----------------------------------------------------------------------
  function mv:CategoryMenu(owner)
    UI.OpenMenu(owner, function(_, root)
      root:CreateRadio(L["All Categories"], function() return self.cat == nil end, function() self:SetFilter("cat", nil) end)
      for _, c in ipairs(R.CATEGORIES) do
        root:CreateRadio(c[2], function() return self.cat == c[1] end, function() self:SetFilter("cat", c[1]) end)
      end
    end)
  end

  -- The whole filters pane as one menu, for the narrow layout.
  function mv:FiltersMenu(owner)
    UI.OpenMenu(owner, function(_, root)
      for _, g in ipairs(self.groupRows or {}) do
        root:CreateRadio(string.format("%s (%d)", g.name, g.count), function() return self:Group() == g.id end,
          function() self:SetGroup(g.id) end)
      end
      root:CreateButton(L["New group..."], function() self:NewGroup() end)
      if self:EditableGroup() then
        root:CreateButton(L["Rename group..."], function() self:RenameGroup() end)
        root:CreateButton(L["Delete group..."], function() self:DeleteGroup() end)
      end
      root:CreateDivider()
      root:CreateRadio(L["All Categories"], function() return self.cat == nil end, function() self:SetFilter("cat", nil) end)
      for _, c in ipairs(R.CATEGORIES) do
        root:CreateRadio(c[2], function() return self.cat == c[1] end, function() self:SetFilter("cat", c[1]) end)
      end
      root:CreateDivider()
      root:CreateCheckbox(L["Owned"], function() return self.fOwned end, function() self:SetFilter("fOwned", not self.fOwned) end)
      root:CreateCheckbox(L["Sold before"], function() return self.fSold end, function() self:SetFilter("fSold", not self.fSold) end)
    end)
  end

  -- Right-click on a watch group row: send its items to an Auctionator shopping list named after the group. All watched
  -- is the Market page's own watchlist, so an empty watchlist sends the default list the page shows (M.Watchlist).
  -- Greyed out and labelled while Auctionator's shopping list API is missing.
  function mv:GroupMenu(d, row)
    if not A.Modules.On("shopping") then return end
    UI.OpenMenu(row, function(_, root)
      root:CreateTitle(d.name)
      local can = A.History.CanCreateShoppingList()
      local b = root:CreateButton(can and L["Send to Auctionator shopping list"] or L["Send to Auctionator shopping list (Auctionator not loaded)"], function()
        local s = settings()
        local keys
        if d.id == "all" then keys = M.Watchlist(s, A.DB.Get(), time())
        else keys = W.Items(s, d.id) end
        UI.SendToShoppingList(d.name, keys)
      end)
      if not can and b and b.SetEnabled then b:SetEnabled(false) end
    end)
  end

  -- Right-click on a result row: move it to a group or unwatch it.
  function mv:RowMenu(d, row)
    local s, db, now = settings(), A.DB.Get(), time()
    local gid = W.GroupOf(s, d.key)
    UI.OpenMenu(row, function(_, root)
      root:CreateTitle(d.displayName or d.key)
      local sub = root:CreateButton(gid and L["Move to group"] or L["Pin to group"])
      for _, g in ipairs(W.Groups(s)) do
        sub:CreateRadio(W.GroupName(g), function() return gid == g.id end, function()
          M.PinTo(s, d.key, g.id, db, now)
          self:Refresh()
        end)
      end
      sub:CreateButton(L["New group..."], function() self:NewGroup(d.key) end)
      if d.pinned then
        root:CreateButton(L["Unwatch"], function() self:TogglePin(d.key) end)
      else
        root:CreateButton(L["Pin to watchlist"], function() self:TogglePin(d.key) end)
      end
      if d.itemID then root:CreateDivider(); UI.AddItemEntries(root, d.itemID, { name = d.name }) end
    end)
  end

  -- ## Layout --------------------------------------------------------------------
  -- "wide" | "narrow"; what the last Arrange chose.
  function mv:Layout() return self.layout end

  function mv:Arrange()
    local w = f:GetWidth() or 0
    if w <= 0 then return end
    local fw = filtersW()
    local layout = w >= fw + MIN_RESULTS + MIN_DETAIL + 2 * GAP and "wide" or "narrow"
    local resW
    if layout == "wide" then resW = math.min(460, math.max(MIN_RESULTS, w - fw - MIN_DETAIL - 2 * GAP))
    else resW = math.min(460, math.max(300, math.floor(w * 0.46))) end
    self.layout = layout
    left:SetWidth(fw)
    left:SetShown(layout == "wide")
    local x = layout == "wide" and (fw + GAP) or 0
    local rf = res.frame
    rf:ClearAllPoints()
    rf:SetPoint("TOPLEFT", f, "TOPLEFT", x, 0)
    rf:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, 0)
    rf:SetWidth(resW)
    det.frame:ClearAllPoints()
    det.frame:SetPoint("TOPLEFT", rf, "TOPRIGHT", GAP, 0)
    det.frame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
    searchBox:SetParent(layout == "wide" and left or res.toolbar)
    searchBox:ClearAllPoints()
    if layout == "wide" then
      searchBox:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -8)
      searchBox:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -8)
    else
      searchBox:SetPoint("TOPLEFT", res.toolbar, "TOPLEFT", 0, 0)
      searchBox:SetPoint("TOPRIGHT", filtersButton, "TOPLEFT", -4, 0)
    end
    filtersButton:SetShown(layout == "narrow")
    filtersButton:ClearAllPoints()
    filtersButton:SetPoint("TOPRIGHT", res.toolbar, "TOPRIGHT", 0, 0)
    local n = (self:Group() ~= "all" and 1 or 0) + (self.cat and 1 or 0) + (self.fOwned and 1 or 0) + (self.fSold and 1 or 0)
    filtersButton:SetLabel(n > 0 and L["Filters (%s)"]:format(n) or L["Filters"])
    filtersButton:SetSelected(n > 0)
    res:Arrange(layout == "wide" and 0 or S.theme.btnH)
    if layout == "wide" then self:ArrangeFilters() end
  end
  f:SetScript("OnSizeChanged", function() mv:Arrange() end)
  S.OnRelayout(function() mv:Arrange(); if f:IsVisible() then mv:Refresh() end end)
  A.Mode.Subscribe(function() mv:Arrange(); mv:Refresh() end)

  -- ## Keys ---------------------------------------------------------------------
  -- Up/Down select and Enter scrolls to the selection after using the list. Typing, Escape or
  -- leaving the page hands the keyboard back to the game.
  f:HookScript("OnHide", function() mv.keyIntent = nil end)
  UI.SetKeyboard(f, true)
  f:SetScript("OnKeyDown", function(self, key)
    local move = (key == "UP" and -1) or (key == "DOWN" and 1) or nil
    local typing = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil
    if key == "ESCAPE" or typing or not self:IsMouseOver() then mv.keyIntent = nil end
    local handled = mv.keyIntent and mv.sel ~= nil and (move or key == "ENTER")
    if not UI.SetPropagate(self, not handled) or not handled then return end
    if move then
      local nxt = res:Neighbor(move)
      if nxt and nxt ~= mv.sel then mv:Select(nxt) end
    end
    res:ScrollTo(mv.sel)
  end)
  -- Enter in the search box opens the first item of the list and gives the keyboard back.
  searchBox.edit:HookScript("OnEnterPressed", function(edit)
    local first
    for _, r in ipairs(res.rows or {}) do
      if r.kind == "item" then first = r.key; break end
    end
    if first then mv.keyIntent = true; mv:Select(first); res:ScrollTo(first) end
    edit:ClearFocus()
  end)

  -- ## Actions ----------------------------------------------------------------
  function mv:Select(key)
    self.sel = key
    settings().marketSel = key
    self:Refresh()
  end

  -- The Ledger page's search: the query goes into the search box (the same Market.Search that lists the
  -- results) and the best match opens on the right. No match leaves the selection as it was. The search
  -- covers every item, so it leaves the open group.
  function mv:OpenSearch(q)
    q = q or ""
    if self.group ~= "all" then self.group = "all"; settings().marketGroup = nil end
    local same = self.query == q
    searchBox:SetText(q) -- a new query refreshes the list through the box
    self.query = q
    settings().marketQuery = q ~= "" and q or nil
    if not A.DB.ready then return end
    if same then res:Invalidate() end -- the list was built before: a name may have arrived since, so search again
    self:Refresh()
    -- the visible Refresh just searched for the results list: its best match is the one to open
    local first = res.searchFirst
    if not f:IsVisible() then
      local found = M.Search(q, self.oursList, 1)
      first = found[1] and found[1].key
    end
    if first then self:Select(first) end
  end

  function mv:TogglePin(key)
    M.TogglePin(settings(), key, A.DB.Get(), time())
    self:Refresh()
  end

  function mv:Refresh()
    if not f:IsVisible() or not A.DB.ready then return end -- a closed window: the Ledger view refreshes it on open
    local db, now = A.DB.Get(), time()
    if not self.sel then
      local w = M.Watchlist(settings(), db, now)
      self.sel = w[1] or M.GOLD_KEY
    end
    local ok, err = pcall(function()
      self:Arrange()
      res:Refresh()
      self:RefreshGroups()
      res:PaintSort()
      res:RefreshSelection()
      det:Refresh()
    end)
    if not ok then UI.LogOnce("market", "Market view error: " .. tostring(err)) end
  end

  -- Item names arrive asynchronously: refresh once after a burst of load events.
  local pending
  local function onItemInfo()
    if not M.waiting or pending or not f:IsVisible() then return end
    pending = true
    local function go()
      pending = false
      M.waiting = false
      res:Invalidate()
      if f:IsVisible() then mv:Refresh() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
  end
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemInfo)
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemInfo)

  -- Daily series of what is charted, as CSV.
  function mv:Export() return det:Export() end

  return mv
end

-- Market page: the trading terminal. This file is the shell and the filters pane; the results list is
-- UI/MarketResults.lua and the item detail is UI/MarketDetail.lua. See docs/design.md, "Market view".
--   Wide window:   filters + watch groups | sortable results | detail
--   Narrow window: results (search + Filters menu) | detail
-- The layout is the same in Ledger and Goblinomics mode.
-- The page state (search, group, category and quick filters, sort, selection) is saved in settings
-- (marketQuery, marketGroup, marketCat, marketSub, marketQuality, marketReqMin/Max, marketIlvlMin/Max, marketUsable,
-- marketExact, marketOwned, marketSold, marketSort, marketSortAsc, marketSel, marketAH), so a rebuilt window opens as it was.
-- marketAH is the AH the page reads (nil: your faction's, "blackwater"): the switch at the top of the results list.
-- Watch groups change only through A.Watch.
local A = FAL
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

local FILTERS_W = 178   -- filters pane (wide layout) at the normal text size; it grows with larger text
local MIN_RESULTS = 330
local MIN_DETAIL = 400
local GAP = 6 -- the Market page keeps 6: its stat cells and result columns are tight at 840 wide
local ROW_H = 24

local function settings() return UI.Settings() end

local function editBoxOf(self)
  return self and (self.editBox or self.EditBox or (self.GetEditBox and self:GetEditBox()))
end

local function boxText(self)
  local box = editBoxOf(self)
  return box and box:GetText() or ""
end

-- A range as the player types it: "10-40", "10+", "-40", "25"; "" without bounds.
local function rangeString(lo, hi)
  if lo and hi then return lo == hi and tostring(lo) or (lo .. "-" .. hi) end
  if lo then return lo .. "+" end
  return hi and ("-" .. hi) or ""
end

-- ## Group popups: new, rename, delete. data = { mv, id, key }: key is an item to put in the new group.
StaticPopupDialogs["FAL_NEW_GROUP"] = {
  text = L["Name of the new watch group (for example Raid prep):"],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
  OnAccept = function(self, data)
    local s = settings()
    local id, why = W.Create(s, boxText(self))
    if not id then A.Print(why); return end
    if data and data.key then M.PinTo(s, data.key, id, A.DB.Get(), time()) end
    if data and data.mv then data.mv:SetGroup(id) else A.Data.Changed() end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["FAL_RENAME_GROUP"] = {
  text = L["New name for the watch group %s:"],
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
  OnAccept = function(self, data)
    local ok, why = W.Rename(settings(), data.id, boxText(self))
    if not ok then A.Print(why); return end
    if data.mv then data.mv:Refresh() else A.Data.Changed() end
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

StaticPopupDialogs["FAL_DELETE_GROUP"] = {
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

-- Required level and item level from the narrow Filters menu: the player types a range (M.ParseRange).
-- data = { mv, min, max: the two filter names, current: the range now on }; the box starts with the current range.
StaticPopupDialogs["FAL_MARKET_RANGE"] = {
  text = "%s",
  button1 = ACCEPT or "Accept",
  button2 = CANCEL or "Cancel",
  hasEditBox = true,
  EditBoxOnEnterPressed = function(box) A.Util.PopupEnter(box) end,
  OnShow = function(self, data)
    local box = editBoxOf(self)
    if box and data and data.current then
      box:SetText(data.current)
      if box.HighlightText then box:HighlightText() end
    end
  end,
  OnAccept = function(self, data)
    local lo, hi, ok = M.ParseRange(boxText(self))
    if not ok then A.Print(L["Range: 10-40, 10+, -40"]); return end
    data.mv:SetBounds(data.min, data.max, lo, hi)
  end,
  timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

-- A saved group's name, or an event group's (WorldEvents.WatchGroup: Hardcore levelling on a Hardcore character).
local function groupName(id)
  for _, g in ipairs(W.Groups(settings())) do if g.id == id then return W.GroupName(g) end end
  local eg = A.WorldEvents.WatchGroup(id)
  return eg and eg.name or nil
end

function UI.CreateMarketView(parent, ctx)
  local mv = { query = "", group = "all", sortAsc = false }
  local f = CreateFrame("Frame", nil, parent)
  mv.frame = f
  -- The records the page counts: the page's filters, with the AH the switch picked (Market.ScopeAH). Blackwater counts the
  -- Blackwater AH's records whatever the Ledger's own AH filter says; your faction's AH keeps that filter and leaves the
  -- Blackwater records out, so Sold, Net, Avg sell and the markers never mix the two cuts.
  function mv.Extra() return M.ScopeAH(ctx and ctx.Extra and ctx.Extra() or nil, mv.ah) end

  local s0 = A.DB.ready and settings() or {}
  mv.query = s0.marketQuery or ""
  mv.group = s0.marketGroup or "all"
  mv.cat, mv.sub = s0.marketCat, s0.marketCat ~= nil and s0.marketSub or nil
  mv.fQuality = s0.marketQuality
  mv.fReqMin, mv.fReqMax, mv.fIlvlMin, mv.fIlvlMax = s0.marketReqMin, s0.marketReqMax, s0.marketIlvlMin, s0.marketIlvlMax
  mv.fUsable, mv.fExact = s0.marketUsable == true, s0.marketExact == true
  mv.fOwned, mv.fSold = s0.marketOwned == true, s0.marketSold == true
  mv.pane = "groups"  -- the filters pane's view: "groups" or "filters" (not saved)
  mv.catOpen = {}     -- item classes open in the category tree (not saved)
  mv.sortKey, mv.sortAsc = s0.marketSort, s0.marketSortAsc == true
  if mv.sortKey == "vs" then mv.sortKey, s0.marketSort = nil, nil end -- the vs Market column is gone
  mv.ah = s0.marketAH == "blackwater" and "blackwater" or "faction"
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
  -- Narrow layout: the Groups button opens the group list where the item detail is, and closes it again.
  mv.groupsOpen = false
  local groupsButton = S.FitWidth(S.Button(res.toolbar, L["Groups"], 60, nil, function() mv:SetGroupsOpen(not mv.groupsOpen) end), 60)
  mv.groupsButton = groupsButton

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
  view:SetElementInitializer("FALRowTemplate", function(row, d)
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
      row.head = S.Label(row, "") -- a section heading row of the list (My groups, Default groups)
      row.head:SetPoint("LEFT", row, "LEFT", 8, 0)
      row.head:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row:SetScript("OnEnter", function(self)
        local d = self.data
        if not (d and not d.header and GameTooltip) then return end
        local tip = S.Tip(self, "ANCHOR_RIGHT"):Title(d.name, "gold")
        local c = d.change
        if c then
          tip:Line(L["Price change of the group's items, summed: %s to %s."]:format(U.CoinsShort(c.first), U.CoinsShort(c.last)), "white", true)
        else
          tip:Line(L["No item of the group has two priced days to compare."], "white", true)
        end
        tip:Line(L["Range: %s"]:format(UI.RANGE_NAME[UI.Range()] or UI.Range()))
        if d.note then tip:Line(d.note, "white", true) end
        tip:Show()
      end)
      row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      row:SetScript("OnClick", function(self, button)
        if not self.data or self.data.header then return end
        if button == "RightButton" then mv:GroupMenu(self.data, self) else mv:SetGroup(self.data.id) end
      end)
    end
    row.data = d
    row:SetHeight(rowH)
    local head = d.header == true
    row:EnableMouse(not head) -- a heading is no button: no highlight, no click
    row.head:SetShown(head)
    row.name:SetShown(not head); row.pct:SetShown(not head); row.count:SetShown(not head)
    local on = not head and d.id == mv:Group()
    row.sel:SetShown(on); row.selBar:SetShown(on)
    if head then row.head:SetText(d.name:upper()); return end
    row.name:SetText(d.name)
    row.pct:SetText(R.ChangeText(d.change))
    row.count:SetText(tostring(d.count))
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

  -- The group buttons under the groups list.
  local block = CreateFrame("Frame", nil, left)
  block:SetPoint("BOTTOMLEFT", left, "BOTTOMLEFT", 8, 8)
  block:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
  local newBtn = S.FitWidth(S.Button(block, L["New"], 40, nil, function() mv:NewGroup() end), 40, 14)
  local renBtn = S.FitWidth(S.Button(block, L["Rename"], 50, nil, function() mv:RenameGroup() end), 50, 14)
  local delBtn = S.FitWidth(S.Button(block, L["Delete"], 46, nil, function() mv:DeleteGroup() end), 46, 14)
  local groupFlow = S.Flow(block, { gap = 4, wrap = true })
  groupFlow:Set({ { b = newBtn }, { b = renBtn }, { b = delBtn } })

  -- The pane has two views under the search box, picked by the tabs: Groups (the watch groups) and Filters (quality,
  -- levels, usable, exact name, owned, sold before, then the item class tree: a class opens to its subclasses).
  local tabBar = CreateFrame("Frame", nil, left)
  local function tab(label, pane)
    return S.FitWidth(S.Button(tabBar, label, 40, nil, function() mv:SetPane(pane) end), 40, 12)
  end
  local tabGroups, tabFilt = tab(L["Groups"], "groups"), tab(L["Filters"], "filters")
  local tabFlow = S.Flow(tabBar, { gap = 4, wrap = true })
  tabFlow:Set({ { b = tabGroups }, { b = tabFilt } })

  -- Category view
  local catContent = CreateFrame("Frame", nil, left)
  local catBox = CreateFrame("Frame", nil, catContent, "WowScrollBoxList")
  local catBar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
  catBox:SetAllPoints(catContent)
  catBar:SetPoint("TOPLEFT", catBox, "TOPRIGHT", 2, -2)
  catBar:SetPoint("BOTTOMLEFT", catBox, "BOTTOMRIGHT", 2, 2)
  mv.catBox, mv.catList = catBox, catContent
  local catView = CreateScrollBoxListLinearView()
  catView:SetElementExtent(rowH)
  local EXPAND_W, INDENT = 16, 14
  catView:SetElementInitializer("FALRowTemplate", function(row, d)
    if not row.name then
      row:RegisterForClicks("LeftButtonUp")
      row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
      row.sel:SetAllPoints(); S.SelectFill(row.sel)
      row.selBar = row:CreateTexture(nil, "ARTWORK")
      row.selBar:SetPoint("TOPLEFT", row, "TOPLEFT", 0, 0); row.selBar:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 0)
      row.selBar:SetWidth(2); S.SetColor(row.selBar, C.gold)
      row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
      local hl = row:GetHighlightTexture()
      if hl then S.SetColor(hl, C.hi) end
      row.expand = CreateFrame("Button", nil, row)
      row.expand.fs = S.Text(row.expand, S.FONT_SMALL, "CENTER", C.muted)
      row.expand.fs:SetPoint("CENTER", row.expand, "CENTER", 0, 0)
      row.expand:SetScript("OnClick", function(self) if row.data and row.data.expandable then mv:ToggleClass(row.data.class) end end)
      row.name = S.Text(row, S.FONT_SMALL)
      row:SetScript("OnClick", function(self) if self.data then mv:PickCategory(self.data) end end)
    end
    row.data = d
    row:SetHeight(rowH)
    local on
    if d.all then on = mv.cat == nil
    elseif d.sub ~= nil then on = mv.cat == d.class and mv.sub == d.sub
    else on = mv.cat == d.class and mv.sub == nil end
    row.sel:SetShown(on); row.selBar:SetShown(on)
    local x = 4 + d.level * INDENT
    row.expand:ClearAllPoints()
    row.expand:SetPoint("LEFT", row, "LEFT", x, 0)
    row.expand:SetSize(EXPAND_W, rowH)
    row.expand:SetShown(d.expandable == true)
    row.expand.fs:SetText(d.open and "-" or "+")
    row.name:ClearAllPoints()
    row.name:SetPoint("LEFT", row, "LEFT", x + EXPAND_W + 2, 0)
    row.name:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    row.name:SetText(d.name)
  end)
  ScrollUtil.InitScrollBoxListWithScrollBar(catBox, catBar, catView)

  -- Filters view
  local fBody = CreateFrame("Frame", nil, left)
  local qualityLabel, levelLabel, ilvlLabel = S.Label(fBody, L["Quality"]), S.Label(fBody, L["Level"]), S.Label(fBody, L["Item level"])
  local catLabel = S.Label(fBody, L["Category"])
  local qualityDD = S.Dropdown(fBody, {
    width = 100,
    items = function()
      local t = { { value = false, text = L["Any quality"] } }
      for _, q in ipairs(R.QUALITIES) do t[#t + 1] = { value = q, text = R.QualityName(q) } end
      return t
    end,
    get = function() return mv.fQuality or false end,
    set = function(v) mv:SetFilter("fQuality", v or nil) end,
  })
  local function numberBox(placeholder, name)
    local b = S.SearchBox(fBody, placeholder, function(t) mv:SetNumber(name, t) end, 0.4)
    b.edit:SetNumeric(true) -- digits only: the 4-letter cap would cut typed text such as a colour code mid-escape
    b.edit:SetMaxLetters(4)
    return b
  end
  local boxes = {
    reqMin = numberBox(L["At least"], "fReqMin"), reqMax = numberBox(L["At most"], "fReqMax"),
    ilvlMin = numberBox(L["At least"], "fIlvlMin"), ilvlMax = numberBox(L["At most"], "fIlvlMax"),
  }
  local function filterCheck(label, name)
    return S.Check(fBody, label, function(self) self:SetChecked(not self:GetChecked()); mv:SetFilter(name, self:GetChecked()) end)
  end
  local usableCheck, exactCheck = filterCheck(L["Usable"], "fUsable"), filterCheck(L["Exact name"], "fExact")
  local ownedCheck, soldCheck = filterCheck(L["Owned"], "fOwned"), filterCheck(L["Sold before"], "fSold")
  local clearBtn = S.Button(fBody, L["Clear filters"], 80, nil, function() mv:ClearFilters() end)
  local checkFlow = S.Flow(fBody, { gap = 8, wrap = true })
  checkFlow:Set({ { b = usableCheck }, { b = exactCheck }, { b = ownedCheck }, { b = soldCheck } })
  mv.buttons = { new = newBtn, rename = renBtn, delete = delBtn, groups = tabGroups, filters = tabFilt,
    quality = qualityDD.frame, usable = usableCheck, exact = exactCheck, owned = ownedCheck, sold = soldCheck, clear = clearBtn }
  mv.boxes = boxes
  local function hintOn(b, title, text)
    b:HookScript("OnEnter", function(self)
      if not GameTooltip then return end
      S.Tip(self, "ANCHOR_RIGHT"):Title(title, "gold"):Line(text, "white", true):Show()
    end)
    b:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  end
  hintOn(ownedCheck, L["Owned"], L["Held in bags, bank, mail or on the AH, any character."])
  hintOn(usableCheck, L["Usable"], L["Level and armor type your character can use. Weapons are not checked."])
  hintOn(exactCheck, L["Exact name"], L["Only the item named exactly like the search."])
  hintOn(boxes.reqMin.edit, L["Level"], L["Level needed to use it. Unloaded items show once loaded."])
  hintOn(boxes.ilvlMin.edit, L["Item level"], L["Item level, or of the gear variant in a row."])

  -- Filters of the Filters tab that are on (a level range counts once).
  function mv:FilterCount()
    local n = 0
    if self.fQuality then n = n + 1 end
    if self.fReqMin or self.fReqMax then n = n + 1 end
    if self.fIlvlMin or self.fIlvlMax then n = n + 1 end
    if self.fUsable then n = n + 1 end
    if self.fExact then n = n + 1 end
    if self.fOwned then n = n + 1 end
    if self.fSold then n = n + 1 end
    return n
  end

  -- Vertical layout of the pane: search, tabs, then the picked view.
  function mv:ArrangeFilters()
    local pw = left:GetWidth() or FILTERS_W
    local inner = math.max(40, pw - 16)
    local sh = S.theme.btnH
    local lead = self.layout == "narrow" and 0 or sh + 6 -- the search box tops the pane in the wide layout only
    local _, labelSize = S.Fonts.label:GetFont()
    local lh = math.ceil(labelSize) + 4
    searchBox:SetHeight(sh)
    local filts = self:FilterCount()
    local picks = filts + (self.cat and 1 or 0) -- the category pick counts with the filters, and Clear filters clears it
    tabFilt:SetLabel(picks > 0 and L["Filters (%s)"]:format(picks) or L["Filters"]); tabFilt.fit()
    local pane = self.pane
    tabGroups:SetSelected(pane == "groups")
    tabFilt:SetSelected(pane == "filters")
    tabBar:ClearAllPoints()
    tabBar:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -(8 + lead))
    tabBar:SetWidth(inner)
    local th = tabFlow:Fit(inner)
    tabBar:SetHeight(math.max(1, th))
    local top = 8 + lead + th + 8
    local rh = S.RowH(ROW_H)
    if rh ~= rowH then rowH = rh; view:SetElementExtent(rh); catView:SetElementExtent(rh) end

    local g = pane == "groups"
    groupsLabel:SetShown(g); content:SetShown(g); scrollBar:SetShown(g); block:SetShown(g)
    if g then
      groupsLabel:ClearAllPoints()
      groupsLabel:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -top)
      renBtn:SetEnabled(self:EditableGroup() ~= nil)
      delBtn:SetEnabled(self:EditableGroup() ~= nil)
      block:SetHeight(math.max(1, groupFlow:Fit(inner)))
      content:ClearAllPoints()
      content:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -(top + 16))
      content:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -14, 8 + block:GetHeight() + 8)
    end

    local fv = pane == "filters"
    fBody:SetShown(fv); catContent:SetShown(fv); catBar:SetShown(fv)
    if fv then
      fBody:ClearAllPoints()
      fBody:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -top)
      fBody:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -8, 8)
      local y, half = 0, math.floor((inner - 4) / 2)
      local function put(w, x, width)
        w:ClearAllPoints()
        w:SetPoint("TOPLEFT", fBody, "TOPLEFT", x, -y)
        if width then w:SetWidth(width) end
      end
      put(qualityLabel, 2); y = y + lh
      put(qualityDD.frame, 0, inner); y = y + qualityDD.frame:GetHeight() + 6
      put(levelLabel, 2); y = y + lh
      put(boxes.reqMin, 0, half); put(boxes.reqMax, half + 4, half); y = y + sh + 6
      put(ilvlLabel, 2); y = y + lh
      put(boxes.ilvlMin, 0, half); put(boxes.ilvlMax, half + 4, half); y = y + sh + 6
      y = y + checkFlow:Fit(inner, { y = y }) + 6
      put(clearBtn, 0, inner)
      clearBtn:SetEnabled(picks > 0)
      y = y + sh + 6
      -- the category tree takes the height that is left, and scrolls
      put(catLabel, 2); y = y + lh
      catContent:ClearAllPoints()
      catContent:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -(top + y))
      catContent:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -14, 8)
    end
  end

  -- Price change over the page's range per item key ({ first, last, ... } or false), dropped when the price data moves
  -- (History.Stamp) or another range is picked.
  local rangeChange, rangeStamp, rangeKey, rangeAH = {}, nil, nil, nil
  local function changeOf(key)
    local stamp, range = A.History.Stamp(), UI.Range()
    if stamp ~= rangeStamp or range ~= rangeKey or mv.ah ~= rangeAH then rangeChange, rangeStamp, rangeKey, rangeAH = {}, stamp, range, mv.ah end
    local c = rangeChange[key]
    if c == nil then c = M.RangeChange(M.History(key, mv.ah, A.DB.Get()), range, M.StartT(range, time())) or false; rangeChange[key] = c end
    return c or nil
  end

  function mv:RefreshGroups()
    local s = settings()
    local all = M.Watchlist(s, A.DB.Get(), time())
    local rows = { { id = "all", name = L["All watched"], count = #all, change = M.SumChange(all, changeOf) } }
    -- All watched and Ungrouped, then the groups the player made, then the ones the addon made (each in stored order)
    local mine, made = {}, {}
    for _, g in ipairs(W.Groups(s)) do
      local row = { id = g.id, name = W.GroupName(g), count = #g.items, change = M.SumChange(g.items, changeOf) }
      if g.id == W.UNGROUPED then rows[#rows + 1] = row
      elseif W.IsDefault(g) then made[#made + 1] = row
      else mine[#mine + 1] = row end
    end
    for _, sect in ipairs({ { L["My groups"], mine }, { L["Default groups"], made } }) do
      if #sect[2] > 0 then
        rows[#rows + 1] = { header = true, name = sect[1] }
        for _, row in ipairs(sect[2]) do rows[#rows + 1] = row end
      end
    end
    -- the groups a game event brings (FAL-664), never saved: they cannot be renamed, deleted or pinned to
    local events = A.WorldEvents.WatchGroups()
    if #events > 0 then rows[#rows + 1] = { header = true, name = L["Game events"] } end
    for _, g in ipairs(events) do
      rows[#rows + 1] = { id = g.id, name = g.name, note = g.note, count = #g.items, change = M.SumChange(g.items, changeOf) }
    end
    scrollBox:SetDataProvider(CreateDataProvider(rows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    if self.pane == "filters" then
      local trows = { { all = true, name = L["All Categories"], level = 0 } }
      for _, c in ipairs(R.Tree()) do
        local open = self.catOpen[c.class] == true
        trows[#trows + 1] = { class = c.class, name = c.name, level = 0, expandable = c.subs ~= nil, open = open and c.subs ~= nil }
        if open and c.subs then
          for _, sc in ipairs(c.subs) do trows[#trows + 1] = { class = c.class, sub = sc.sub, name = sc.name, level = 1 } end
        end
      end
      catBox:SetDataProvider(CreateDataProvider(trows), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
      self.catRows = trows
    end
    usableCheck:SetChecked(self.fUsable)
    exactCheck:SetChecked(self.fExact)
    ownedCheck:SetChecked(self.fOwned)
    soldCheck:SetChecked(self.fSold)
    qualityDD.Update()
    for name, box in pairs({ fReqMin = boxes.reqMin, fReqMax = boxes.reqMax, fIlvlMin = boxes.ilvlMin, fIlvlMax = boxes.ilvlMax }) do
      local want = self[name] and tostring(self[name]) or ""
      -- a box being typed in keeps its text; it is the filter that follows it
      if box:GetText() ~= want and not box.edit:HasFocus() then box:SetText(want) end
    end
    self:ArrangeFilters()
    self.groupRows = rows
  end

  -- ## State ---------------------------------------------------------------------
  -- The open group: "all" when the saved group no longer exists.
  function mv:Group()
    if self.group ~= "all" and groupName(self.group) then return self.group end
    return "all"
  end

  -- Id of the open group when it can be renamed or deleted (not All watched, not Ungrouped, not an event's group).
  function mv:EditableGroup()
    local id = self:Group()
    if id == "all" or id == W.UNGROUPED or A.WorldEvents.WatchGroup(id) then return nil end
    return id
  end

  function mv:SetGroup(id)
    self.group = id or "all"
    settings().marketGroup = self.group ~= "all" and self.group or nil
    self:Refresh()
  end

  -- The AH the page reads (FAL-550): "faction" (yours) or "blackwater". The prices, the change, the cut and the history of
  -- the list and the detail follow it, and so do the records behind Sold and Net. Not a filter: Clear filters leaves it.
  function mv:SetAH(ah)
    ah = ah == "blackwater" and "blackwater" or "faction"
    if ah == self.ah then return end
    self.ah = ah
    settings().marketAH = ah == "blackwater" and ah or nil
    self:Refresh()
  end

  local FILTER_KEYS = { fOwned = "marketOwned", fSold = "marketSold", fQuality = "marketQuality", fReqMin = "marketReqMin",
    fReqMax = "marketReqMax", fIlvlMin = "marketIlvlMin", fIlvlMax = "marketIlvlMax", fUsable = "marketUsable",
    fExact = "marketExact" }

  -- One filter (a name of FILTER_KEYS) changes; the list follows unless the caller sets more first (norefresh).
  function mv:SetFilter(name, value, norefresh)
    if name == "cat" then return self:SetCategory(value, nil) end
    self[name] = value
    settings()[FILTER_KEYS[name]] = value or nil
    if not norefresh then self:Refresh() end
  end

  -- The category pick: an item class and, inside it, a subclass (nil: the whole class, or all items).
  function mv:SetCategory(cat, sub)
    self.cat, self.sub = cat, cat ~= nil and sub or nil
    local s = settings()
    s.marketCat, s.marketSub = self.cat, self.sub
    if cat ~= nil then self.catOpen[cat] = true end
    self:Refresh()
  end

  -- A pick in the category tree (a row of mv.catRows).
  function mv:PickCategory(d)
    if d.all then self:SetCategory(nil, nil) else self:SetCategory(d.class, d.sub) end
  end

  function mv:ToggleClass(class)
    self.catOpen[class] = not self.catOpen[class] or nil
    self:RefreshGroups()
  end

  function mv:SetPane(pane)
    self.pane = pane
    self:Refresh()
  end

  -- A level box: whole numbers only; anything else leaves the filter off.
  function mv:SetNumber(name, text)
    local n = tonumber(text)
    n = n and n >= 0 and math.floor(n) or nil
    if self[name] == n then return end
    self:SetFilter(name, n)
  end

  -- A level range from the Filters menu's popup: both bounds at once.
  function mv:SetBounds(minName, maxName, lo, hi)
    self:SetFilter(minName, lo, true)
    self:SetFilter(maxName, hi)
  end

  -- Clears every filter of the Filters tab and the category pick (the group stays).
  function mv:ClearFilters()
    for name in pairs(FILTER_KEYS) do
      self:SetFilter(name, (name == "fUsable" or name == "fExact" or name == "fOwned" or name == "fSold") and false or nil, true)
    end
    self.cat, self.sub = nil, nil
    local s = settings()
    s.marketCat, s.marketSub = nil, nil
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
    if StaticPopup_Show then StaticPopup_Show("FAL_NEW_GROUP", nil, nil, { mv = self, key = key }) end
  end
  function mv:RenameGroup()
    local id = self:EditableGroup()
    if id and StaticPopup_Show then StaticPopup_Show("FAL_RENAME_GROUP", groupName(id), nil, { mv = self, id = id }) end
  end
  function mv:DeleteGroup()
    local id = self:EditableGroup()
    if id and StaticPopup_Show then StaticPopup_Show("FAL_DELETE_GROUP", groupName(id), nil, { mv = self, id = id }) end
  end

  -- ## Menus -----------------------------------------------------------------------
  -- Asks for a level range in a popup (narrow layout; the wide pane has boxes).
  function mv:RangePopup(minName, maxName, text)
    if StaticPopup_Show then
      StaticPopup_Show("FAL_MARKET_RANGE", text, nil,
        { mv = self, min = minName, max = maxName, current = rangeString(self[minName], self[maxName]) })
    end
  end

  -- The whole filters pane as one menu, for the narrow layout. A class with subclasses is a submenu: its first entry is
  -- the whole class.
  function mv:FiltersMenu(owner)
    UI.OpenMenu(owner, function(_, root)
      for _, g in ipairs(self.groupRows or {}) do
        if g.header then
          root:CreateTitle(g.name)
        else
          root:CreateRadio(string.format("%s (%d)", g.name, g.count), function() return self:Group() == g.id end,
            function() self:SetGroup(g.id) end)
        end
      end
      root:CreateButton(L["New group..."], function() self:NewGroup() end)
      if self:EditableGroup() then
        root:CreateButton(L["Rename group..."], function() self:RenameGroup() end)
        root:CreateButton(L["Delete group..."], function() self:DeleteGroup() end)
      end
      root:CreateDivider()
      root:CreateRadio(L["All Categories"], function() return self.cat == nil end, function() self:SetCategory(nil, nil) end)
      for _, c in ipairs(R.Tree()) do
        local whole = function() return self.cat == c.class and self.sub == nil end
        if c.subs then
          local sub = root:CreateButton(c.name)
          sub:CreateRadio(c.name, whole, function() self:SetCategory(c.class, nil) end)
          for _, sc in ipairs(c.subs) do
            sub:CreateRadio(sc.name, function() return self.cat == c.class and self.sub == sc.sub end,
              function() self:SetCategory(c.class, sc.sub) end)
          end
        else
          root:CreateRadio(c.name, whole, function() self:SetCategory(c.class, nil) end)
        end
      end
      root:CreateDivider()
      local q = root:CreateButton(L["Quality"])
      q:CreateRadio(L["Any quality"], function() return self.fQuality == nil end, function() self:SetFilter("fQuality", nil) end)
      for _, qv in ipairs(R.QUALITIES) do
        q:CreateRadio(R.QualityName(qv), function() return self.fQuality == qv end, function() self:SetFilter("fQuality", qv) end)
      end
      root:CreateButton(L["Required level..."], function()
        self:RangePopup("fReqMin", "fReqMax", L["Required level (like 10-40, 10+ or -40; empty for any):"])
      end)
      root:CreateButton(L["Item level..."], function()
        self:RangePopup("fIlvlMin", "fIlvlMax", L["Item level (like 200-300, 200+ or -300; empty for any):"])
      end)
      root:CreateCheckbox(L["Usable"], function() return self.fUsable end, function() self:SetFilter("fUsable", not self.fUsable) end)
      root:CreateCheckbox(L["Exact name"], function() return self.fExact end, function() self:SetFilter("fExact", not self.fExact) end)
      root:CreateCheckbox(L["Owned"], function() return self.fOwned end, function() self:SetFilter("fOwned", not self.fOwned) end)
      root:CreateCheckbox(L["Sold before"], function() return self.fSold end, function() self:SetFilter("fSold", not self.fSold) end)
      root:CreateDivider()
      root:CreateButton(L["Clear filters"], function() self:ClearFilters() end)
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
      local b = root:CreateButton(can and L["Send to Auctionator List"] or L["Send to Auctionator List (Auctionator not loaded)"], function()
        local s = settings()
        local keys
        if d.id == "all" then keys = M.Watchlist(s, A.DB.Get(), time())
        else
          local eg = A.WorldEvents.WatchGroup(d.id)
          keys = eg and eg.items or W.Items(s, d.id)
        end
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

  -- Opens or closes the group list of the narrow layout (the wide layout always shows its pane).
  function mv:SetGroupsOpen(on)
    on = on == true and self.layout == "narrow"
    if on == self.groupsOpen then return end
    self.groupsOpen = on
    if on then self.pane = "groups" end
    self:Refresh()
  end

  function mv:Arrange()
    local w = f:GetWidth() or 0
    if w <= 0 then return end
    local fw = math.ceil(FILTERS_W * (1 + 0.08 * math.max(0, S.textOffset or 0))) -- the pane grows with the text size
    local layout = w >= fw + MIN_RESULTS + MIN_DETAIL + 2 * GAP and "wide" or "narrow"
    local resW
    if layout == "wide" then resW = math.min(460, math.max(MIN_RESULTS, w - fw - MIN_DETAIL - 2 * GAP))
    else resW = math.min(460, math.max(300, math.floor(w * 0.46))) end
    self.layout = layout
    if layout == "wide" then self.groupsOpen = false end
    local over = self.groupsOpen -- the group list stands in for the detail
    left:SetWidth(fw)
    left:SetShown(layout == "wide" or over)
    local x = layout == "wide" and (fw + GAP) or 0
    local rf = res.frame
    rf:ClearAllPoints()
    rf:SetPoint("TOPLEFT", f, "TOPLEFT", x, 0)
    rf:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", x, 0)
    rf:SetWidth(resW)
    left:ClearAllPoints()
    if over then
      left:SetPoint("TOPLEFT", rf, "TOPRIGHT", GAP, 0)
      left:SetPoint("BOTTOMLEFT", rf, "BOTTOMRIGHT", GAP, 0)
    else
      left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
      left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
    end
    det.frame:SetShown(not over)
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
      searchBox:SetPoint("TOPRIGHT", groupsButton, "TOPLEFT", -4, 0)
    end
    filtersButton:SetShown(layout == "narrow")
    filtersButton:ClearAllPoints()
    filtersButton:SetPoint("TOPRIGHT", res.toolbar, "TOPRIGHT", 0, 0)
    groupsButton:SetShown(layout == "narrow")
    groupsButton:ClearAllPoints()
    groupsButton:SetPoint("TOPRIGHT", filtersButton, "TOPLEFT", -4, 0)
    groupsButton:SetSelected(over)
    local n = (self:Group() ~= "all" and 1 or 0) + (self.cat and 1 or 0) + self:FilterCount()
    filtersButton:SetLabel(n > 0 and L["Filters (%s)"]:format(n) or L["Filters"])
    filtersButton:SetSelected(n > 0)
    res:Arrange(layout == "wide" and 0 or S.theme.btnH)
    if layout == "wide" or over then self:ArrangeFilters() end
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
    local closeGroups = key == "ESCAPE" and mv.groupsOpen -- Escape closes the group list first
    local handled = closeGroups or (mv.keyIntent and mv.sel ~= nil and (move or key == "ENTER"))
    if not UI.SetPropagate(self, not handled) or not handled then return end
    if closeGroups then mv:SetGroupsOpen(false); return end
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

  -- Item names arrive asynchronously: refresh once after a burst of load events. An item a filter holds back for its info
  -- (res.pendingIDs) refreshes the list whenever it arrives, however late; M.waiting covers the names the rows wait for.
  local pending
  local function onItemInfo(_, itemID)
    if pending or not f:IsVisible() then return end
    if not (M.waiting or (itemID and res.pendingIDs[itemID])) then return end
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

-- Activity page: one feed of every event (sold, bought, posted, expired, cancelled) with a
-- type badge, item icon, quantity, unit price, signed amount and character. Filter chips per
-- type, search, and "Group by" none / type / character / day / month (In, Out, Net per group).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, U = A.Query, A.Util

local GROUPS = {
  { key = "none", label = "None" }, { key = "type", label = "Type" }, { key = "char", label = "Character" },
  { key = "day", label = "Day" }, { key = "month", label = "Month" },
}
UI.ACTIVITY_GROUPS = GROUPS

local NATURAL = "_natural"

local function groupLabel(key)
  for _, g in ipairs(GROUPS) do if g.key == key then return g.label end end
  return "None"
end

function UI.CreateActivityPage(parent, ctx)
  local page = { group = "none", kinds = {}, search = "" }
  for _, k in ipairs(Q.KINDS) do page.kinds[k] = true end
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Toolbar: search, type chips, group by
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(24)

  -- View switch: Auction House (default) or Other (quests, loot, mail, trades; UI/OtherActivity.lua).
  local viewAH = S.Button(bar, "Auction House", 104, 22, function() page:SetView("ah") end)
  viewAH:SetPoint("LEFT", bar, "LEFT", 0, 0)
  local viewOther = S.Button(bar, "Other", 56, 22, function() page:SetView("other") end)
  viewOther:SetPoint("LEFT", viewAH, "RIGHT", 4, 0)
  page.viewButtons = { ah = viewAH, other = viewOther }
  local ahControls = {}

  local search = S.SearchBox(bar, "Search items", function(t)
    if t ~= page.search then page.search = t; page:Refresh() end
  end)
  search:SetPoint("LEFT", viewOther, "RIGHT", 14, 0)
  search:SetWidth(150)
  ahControls[#ahControls + 1] = search
  page.searchBox = search

  local chips, prev = {}, search
  for _, k in ipairs(Q.KINDS) do
    local kind = S.KINDS[k]
    local b = S.Button(bar, kind.label, k == "cancelled" and 74 or 62, 22, function()
      S.ChipClick(Q.KINDS, page.kinds, chips, k)
      page:Refresh()
    end)
    S.ChipTip(b, kind.label)
    b:SetAccent(kind.color)
    b:SetSelected(true)
    b:SetPoint("LEFT", prev, "RIGHT", prev == search and 12 or 4, 0)
    ahControls[#ahControls + 1] = b
    chips[k] = b
    prev = b
  end

  -- "Flips" chip: only sold rows that resell purchased stock (Ledger/Flips.lua).
  local flipChip = S.Button(bar, "Flips", 52, 22, function(self)
    page.flipsOnly = not page.flipsOnly
    self:SetSelected(page.flipsOnly)
    page:Refresh()
  end)
  flipChip:SetPoint("LEFT", prev, "RIGHT", 4, 0)
  ahControls[#ahControls + 1] = flipChip
  page.flipChip = flipChip

  local groupBtn = S.Button(bar, "", 130, 22, function(self)
    UI.OpenMenu(self, function(_, root)
      root:CreateTitle("Group by")
      for _, g in ipairs(GROUPS) do
        root:CreateRadio(g.label, function() return page.group == g.key end,
          function() page:SetGroup(g.key) end)
      end
    end)
  end)
  groupBtn:SetPoint("RIGHT", bar, "RIGHT", 0, 0)
  page.groupButton = groupBtn
  ahControls[#ahControls + 1] = groupBtn

  -- Footer line
  local footer = S.Text(f, S.FONT, "LEFT")
  footer:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 2, 3)
  footer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -2, 3)
  footer:SetHeight(16)

  local function amount(r) return r.amount and S.Signed(r.amount) or S.Color("-", "dim") end
  local function rowTip(d, tip)
    if d.t then tip:AddLine(date("%Y-%m-%d %H:%M:%S", d.t), 0.8, 0.8, 0.8) end
    if d.kind == "sold" then
      local fl = d.flip
      if fl then
        tip:AddLine(string.format("Flip: %d of %d units bought on the AH, %s, held %s%s", fl.qty, fl.saleQty,
          (fl.net >= 0 and "+" or "-") .. U.Coins(math.abs(fl.net), true), U.Elapsed(fl.hold),
          fl.roi and string.format(", ROI %+.0f%%", fl.roi) or ""), 0.4, 1, 0.4)
      end
      tip:AddLine("Received " .. U.Coins(d.inn, true) .. ", AH cut " .. U.Coins(d.out, true), 0.8, 0.8, 0.8)
      if d.buyer then tip:AddLine("Buyer: " .. d.buyer, 0.8, 0.8, 0.8) end
    elseif d.kind == "bought" and d.seller and d.seller ~= "" then
      tip:AddLine("Seller: " .. d.seller, 0.8, 0.8, 0.8)
    elseif d.kind == "posted" then
      tip:AddLine("Deposit " .. U.Coins(d.out, true), 0.8, 0.8, 0.8)
    elseif (d.kind == "expired" or d.kind == "cancelled") and d.depositLost then
      tip:AddLine("Deposit lost " .. U.Coins(d.depositLost, true), 0.8, 0.8, 0.8)
    end
    if d.char and d.char ~= "" then tip:AddLine("Character: " .. d.char, 0.8, 0.8, 0.8) end
  end

  local function goMarket(d)
    local key = d.itemID and tostring(d.itemID) or ("n:" .. d.itemName)
    ctx.Go("market", key)
  end

  local function flipText(r)
    local fl = r.flip
    if not fl then return "" end
    local d = fl.hold < 3600 and "<1h" or fl.hold < 48 * 3600 and (U.Round(fl.hold / 3600) .. "h") or (U.Round(fl.hold / 86400) .. "d")
    return S.Color("Flip ", "muted") .. S.Signed(fl.net) .. S.Color(" \194\183 " .. d, "muted")
  end

  local feedCols = {
    { key = "t", title = "When", width = 76, kind = "text", text = function(r) return S.Color(U.Ago(time() - (r.t or 0)), "muted") end },
    { key = "kind", title = "Type", width = 92, firstAsc = true, kind = "badge", badge = function(r) return r.kind end },
    { key = "itemName", title = "Item", weight = 40, firstAsc = true, kind = "item" },
    { key = "qty", title = "Qty", width = 50, align = "RIGHT", text = function(r) return tostring(r.qty) end },
    { key = "unit", title = "Unit", width = 104, align = "RIGHT",
      text = function(r) return r.unit and U.CoinsShort(r.unit) or "" end },
    { key = "amount", title = "Amount", width = 124, align = "RIGHT", text = amount },
    { key = "flipNet", title = "Flip", width = 130, align = "RIGHT", text = flipText },
    { key = "char", title = "Character", weight = 22, firstAsc = true,
      text = function(r) return S.Color(r.char or "", "muted") end },
  }
  local feed = UI.CreateList(f, feedCols, { sortKey = "t", sortAsc = false, onSort = function() page:Refresh() end,
    onTooltip = rowTip, onClick = goMarket, onItemOpen = goMarket, emptyText = "No activity for this filter" })
  feed.frame:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -6)
  feed.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 2, 4)

  local groupCols = {
    { key = "name", title = "Group", weight = 40, firstAsc = true,
      text = function(r) return r.kind and S.Color(S.KINDS[r.kind].label, S.KINDS[r.kind].color) or r.name end },
    { key = "count", title = "Events", width = 80, align = "RIGHT", text = function(r) return tostring(r.count) end },
    { key = "inn", title = "In", weight = 18, align = "RIGHT", text = function(r) return S.Color(U.CoinsShort(r.inn), r.inn > 0 and "green" or "muted") end },
    { key = "out", title = "Out", weight = 18, align = "RIGHT", text = function(r) return S.Color(U.CoinsShort(r.out), r.out > 0 and "red" or "muted") end },
    { key = "net", title = "Net", weight = 18, align = "RIGHT", text = function(r) return S.Signed(r.net) end },
  }
  local groups = UI.CreateList(f, groupCols, { sortKey = NATURAL, sortAsc = true, rowH = 26,
    onSort = function() page:Refresh() end, emptyText = "No activity for this filter" })
  groups.frame:SetAllPoints(feed.frame)
  groups.frame:Hide()
  page.feed, page.groups = feed, groups

  local other = UI.CreateOtherView(page, f, bar, footer, viewOther, ctx)
  page.other = other

  -- "ah" | "other"; the choice is remembered in settings.activityView.
  function page:SetView(view, noSave)
    view = view == "other" and "other" or "ah"
    self.view = view
    if not noSave then UI.Settings().activityView = view ~= "ah" and view or nil end
    local ah = view == "ah"
    for _, c in ipairs(ahControls) do c:SetShown(ah) end
    feed.frame:SetShown(ah and self.group == "none")
    groups.frame:SetShown(ah and self.group ~= "none")
    other:SetShown(not ah)
    viewAH:SetSelected(ah)
    viewOther:SetSelected(not ah)
    self:Refresh()
  end

  function page:SetGroup(key)
    self.group = key
    groupBtn:SetText("Group by: " .. groupLabel(key))
    feed.frame:SetShown(self.view ~= "other" and key == "none")
    groups.frame:SetShown(self.view ~= "other" and key ~= "none")
    groups:SetSort(NATURAL, true) -- types in feed order, characters A-Z, days and months newest first
    self:Refresh()
  end

  function page:Events()
    local db, now = A.DB.Get(), time()
    local extra = ctx.Extra()
    extra.search = self.search
    local events = Q.Activity(db, UI.Range(), UI.state.char, now, extra)
    for _, e in ipairs(events) do
      if e.kind == "sold" then
        e.flip = A.Flips.SaleFlip(e.id, db)
        e.flipNet = e.flip and e.flip.net or nil
      end
    end
    events = Q.FilterKinds(events, self.kinds)
    if self.flipsOnly then
      local out = {}
      for _, e in ipairs(events) do if e.flip then out[#out + 1] = e end end
      events = out
    end
    return events
  end

  function page:Rows()
    local events = self:Events()
    if self.group == "none" then
      return Q.Sort(events, feed.sortKey, feed.sortAsc), events
    end
    local rows = Q.GroupEvents(events, self.group)
    if groups.sortKey ~= NATURAL then Q.Sort(rows, groups.sortKey, groups.sortAsc) end
    return rows, events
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
    footer:SetText(string.format("%d events    In %s    Out %s    Net %s", #events,
      S.Color(U.CoinsShort(inn), "green"), S.Color(U.CoinsShort(out), "red"), S.Signed(inn - out)))
    groupBtn:SetText("Group by: " .. groupLabel(self.group))
  end

  function page:Export()
    if not A.DB.ready then return end
    if self.view == "other" then return other:Export() end
    local rows, events = self:Rows()
    if self.group == "none" then return Q.ActivityCSV(rows) end
    return Q.GroupCSV(rows)
  end

  groupBtn:SetText("Group by: None")
  page.view = "ah"
  viewAH:SetSelected(true)
  return page
end

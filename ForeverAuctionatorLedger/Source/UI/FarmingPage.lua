-- Farming page (FAL-285, FAL-71, FAL-441), a Ledger-mode tab: what your own loot says about farming, and what the
-- materials sell for, in three views.
--   Gathering: four tiles (gathers, value got, gold per hour, best place), the places (zones, the arrow opens their
--     subzones; after a click, the arrow keys and Enter walk them) by gold per hour, and the selected place's detail: gold
--     per hour per trip, six figures and the tabs Items got, Trips and What to gather (price, sold a day, 7d trend, per
--     day and a Confidence, high, medium or low; low rows are dimmed, the tooltip gives the reasons). Chips pick one
--     gather kind.
--   Mobs & Drops: four tiles (looted, coin, gold per hour, best mob), Where to farm (the mobs by gold per hour, Open
--     world) over Find loot (what you looted, searched by name; with the Classic drop data, items you never looted),
--     and the detail of the picked mob (its loot and its runs) or item (who drops it, you and Classic data).
--   Materials: every herb, ore, leather, cloth, fish and elemental in Auctionator's price database, looted by you or not:
--     price, normal (market value), price against normal, 24h change, 7d trend, sold a day, the gold a day it makes and a
--     Confidence, by gold a day. Chips pick one kind; Watch these puts the items on the Market watchlist, a group for each kind.
-- A right-click on a place row adds Guide me there while Polestar can guide and the place has a recorded map point
-- (Ledger/PlacePoints.lua, FAL-506).
-- The numbers come from Ledger/Farming.lua over the loot in the window's range and character filter, valued at today's
-- prices after the AH cut (the vendor price when the item has none). The view is remembered in settings.farmingView.
local A = FAL
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local U, Q, F = A.Util, A.Query, A.Farming

local function barH() return S.theme.btnH + 1 end -- the view buttons sit 1 px down; the skin sets their height
local GAP = 4
local CLASSIC_FIND = 20 -- Find loot: Classic items listed under the ones you looted, at most
local REBUILD = 5 -- seconds: new records rebuild the shown page at most this often (a pick rebuilds it at once)
local MATERIALS_TTL = 60 -- seconds the Materials list is kept (prices and demand are cached a minute each)
local WALK_EVERY = 2000 -- price keys classified per frame while the Materials list is first built

local KIND_LABEL = { herb = L["Herbs"], ore = L["Mining"], skin = L["Skinning"], cloth = L["Cloth"], fish = L["Fishing"],
  chest = L["Chests"] }
UI.FARMING_KIND_LABEL = KIND_LABEL
-- The materials' kinds: the chips, the Type column and the names of the Market groups Watch these makes.
local MATERIAL_LABEL = { herb = L["Herbs"], ore = L["Mining"], skin = L["Skinning"], cloth = L["Cloth"],
  fish = L["Fish & meat"], elemental = L["Elementals"] }

local nameOf = function(id) return UI.RecordItemName({ itemID = id }) end
local function money(c) return (c and c > 0) and U.CoinsShort(math.floor(c + 0.5)) or S.Color("-", "dim") end
local function zoneName(z) return (z and z ~= "") and z or L["Unknown zone"] end
local function subName(s) return (s and s ~= "") and s or L["No subzone"] end
local function minutes(secs)
  if secs >= 3600 then return L["%sh"]:format(string.format("%.1f", secs / 3600)) end
  return L["%d min"]:format(math.floor(secs / 60 + 0.5))
end
local function pct(v) return string.format("%d%%", math.floor(v * 100 + 0.5)) end
-- A drop rate: whole percent from 10%, one decimal under it (a 0.4% drop is not 0%).
local function rate(v) return v >= 0.1 and pct(v) or string.format("%.1f%%", v * 100) end

-- A change as a fraction, shown in percent with its sign: up green, down red; faded (a low-confidence row) all dim.
local function signed(v, faded)
  if not v then return S.Color("-", "dim") end
  local p = math.floor(math.abs(v) * 100 + 0.5)
  if p == 0 then return faded and S.Color("0%", "dim") or "0%" end
  if faded then return S.Color((v > 0 and "+" or "-") .. p .. "%", "dim") end
  return v > 0 and S.Color("+" .. p .. "%", "green") or S.Color("-" .. p .. "%", "red")
end
-- Low-confidence rows (Farming.Confidence) are dimmed, not hidden.
local function fade(d, text) return d.conf == "low" and S.Color(text, "dim") or text end
local CONF_COLOR = { high = "green", medium = "orange", low = "red" }
local function confCell(d) return d.conf and S.Color(U.ConfText(d.conf), CONF_COLOR[d.conf]) or "" end
-- The confidence of a row in its tooltip (a Skin.Tip): the level, then the reasons (days of history, volatility, sold a day, ...).
local STATUS_COLOR = { ok = "green", warn = "orange", bad = "red" }
local function confTip(d, tip)
  if not d.conf then return end
  tip:Line(" ")
  tip:Data(L["Confidence"], U.ConfText(d.conf), CONF_COLOR[d.conf])
  for _, r in ipairs(F.Why(d.info)) do tip:Line(r.text, STATUS_COLOR[r.status] or "dim", true) end
  if d.conf == "low" then tip:Line(L["A low confidence row is dimmed: its value a day may not hold."], "dim", true) end
end

-- The market read behind a row's trend and confidence (Farming.Confidence), memoised in `memo` so an item is read once:
-- days with a price in the last Trust.LONG_DAYS, DealMath's volatility, demand and age of the price, Trust's 7-day trend
-- and its market checks (statuses; the context stays for the tooltip's words). quality(id) -> DealMath.Quality or nil.
local function assessor(now, quality, memo)
  local H, M, T = A.History, A.Market, A.Trust
  local db, day0 = A.DB.Get(), M.Day0()
  local from = M.DayOf(now, day0) - T.LONG_DAYS + 1
  return function(id)
    local info = memo[id]
    if info == nil then
      local key = tostring(id)
      local ctx = T.Build((db.candles or {})[key], H and H.History(key, from) or {}, now, day0)
      local q = quality(id)
      ctx.perDay = q and q.demand -- the market's sales: a busy item is not pushed, and a flood counts days of them
      info = { days = ctx.days, sigma = q and q.sigma, demand = q and q.demand, age = q and q.age, change = ctx.change,
        checks = T.Valuation(ctx, true), ctx = ctx } -- statuses now; the words when a tooltip asks (Farming.Why)
      memo[id] = info
    end
    return info
  end
end

-- The memo of those reads, one per item for as long as the price database (History.Stamp: a scan moves it) and the day
-- stay the same; What to gather and Materials share it, so a scan or midnight makes both read again.
local function assessReads(page, now)
  local H, M = A.History, A.Market
  local stamp = H and H.Stamp and H.Stamp() or 0
  local today = M.DayOf(now, M.Day0())
  local memo = page.assessMemo
  if not (memo and memo.stamp == stamp and memo.today == today) then
    memo = { stamp = stamp, today = today, reads = {} }
    page.assessMemo = memo
  end
  return memo.reads
end
-- The Classic drop data (A.DropSources, Ledger/DropSources.lua), nil when it is missing or has no data.
local function dropData()
  local DS = A.DropSources
  return DS and DS.Data() and DS or nil
end

-- A heading over a list: the title (S.Heading, panel level, no rule: the list's frame has one) and a dim note on the right.
local function heading(parent, title, note)
  local h = CreateFrame("Frame", nil, parent)
  h.title = S.Heading(h, title, "panel")
  h.title:SetPoint("LEFT", h, "LEFT", 4, 0)
  h.note = S.Text(h, S.FONT_LABEL, "RIGHT", C.muted)
  h.note:SetPoint("RIGHT", h, "RIGHT", -4, 0)
  h.note:SetPoint("LEFT", h.title, "RIGHT", 8, 0)
  h.note:SetText(note or "")
  function h:Fit() self:SetHeight(math.ceil(math.max(self.title:GetStringHeight() or 12, 12)) + 6) end
  h:Fit()
  return h
end

-- The head of a detail pane: the title (an icon before it when shown), a sparkline with its caption, and six figures in
-- two rows of three. sparkTip is the sparkline's tooltip title.
local function detailHead(pane, sparkTip)
  local h = { stats = {} }
  h.title = S.Text(pane, S.FONT, "LEFT", C.head)
  h.title:SetWordWrap(true)
  h.title:SetMaxLines(2)
  h.icon = S.Icon(pane, 20)
  h.spark = S.Sparkline(pane, 96, 22)
  h.spark:SetPoint("TOPRIGHT", pane, "TOPRIGHT", -10, -5)
  h.spark:EnableMouse(true)
  h.spark:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    tip:Title(sparkTip)
    if self.caption then tip:Line(self.caption, "dim", true) end
    tip:Show()
  end)
  h.spark:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  h.cap = S.Text(pane, S.FONT_LABEL, "RIGHT", C.muted)
  h.cap:SetPoint("TOPRIGHT", h.spark, "BOTTOMRIGHT", 0, -1)
  h.cap:SetPoint("LEFT", pane, "LEFT", 10, 0)
  for i = 1, 6 do
    local lab = S.Label(pane, "", C.muted)
    lab:SetWordWrap(true) -- a long label (esES "MEJOR PROBABILIDAD") takes a second line
    lab:SetMaxLines(2)
    local val = S.Text(pane, S.FONT_SMALL, "LEFT", C.text)
    val:SetWordWrap(true) -- a long value (a subzone's name as the best source) takes a second line
    val:SetMaxLines(2)
    val:SetJustifyV("TOP")
    h.stats[i] = { label = lab, value = val }
  end
  -- icon: an item's icon before the title (id, name), nil for none
  function h:SetIcon(id, name)
    self.title:ClearAllPoints()
    self.icon:ClearAllPoints()
    if id then
      self.icon:Set(id, name)
      self.icon:SetPoint("TOPLEFT", pane, "TOPLEFT", 10, -5)
      self.icon:Show()
      self.title:SetPoint("TOPLEFT", self.icon, "TOPRIGHT", 7, -2)
    else
      self.icon:Hide()
      self.title:SetPoint("TOPLEFT", pane, "TOPLEFT", 10, -7)
    end
    self.title:SetPoint("RIGHT", self.spark, "LEFT", -8, 0)
  end
  -- figures: { { label, value }, ... } six
  function h:SetFigures(figures)
    for i, st in ipairs(self.stats) do
      local f = figures and figures[i]
      st.label:SetText(f and f[1]:upper() or "")
      st.value:SetText(f and f[2] or "")
    end
    self:Layout() -- a label's line count sets its row's height
  end
  -- the sparkline and the line under it: "one run so far" or up / down over the series
  function h:SetTrend(series, one, up, down)
    self.spark:SetData(series)
    local cap
    if #series < 2 then cap = one
    elseif series[1] > 0 then
      local ch = series[#series] / series[1] - 1
      cap = (ch >= 0 and up or down):format(pct(math.abs(ch)))
    end
    self.spark.caption = cap
    self.cap:SetText(cap or "")
  end
  -- three columns across the pane, two rows under the title and the sparkline
  function h:Layout()
    local W = pane:GetWidth() or 0
    local colW = math.max(60, math.floor((W - 20) / 3))
    local y = -(7 + math.max(math.ceil(self.title:GetStringHeight() or 14), 22 + math.ceil(self.cap:GetStringHeight() or 10))) - 4
    for row = 0, 1 do -- a row's values line up under its tallest label
      local lh, vh = 0, 0
      for c = 1, 3 do
        local st = self.stats[row * 3 + c]
        st.label:SetWidth(colW - 6)
        st.value:SetWidth(colW - 6)
        lh = math.max(lh, math.ceil(st.label:GetStringHeight() or 0))
        vh = math.max(vh, math.ceil(st.value:GetStringHeight() or 0))
      end
      for c = 1, 3 do
        local st, x = self.stats[row * 3 + c], 10 + (c - 1) * colW
        st.label:ClearAllPoints()
        st.label:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y)
        st.value:ClearAllPoints()
        st.value:SetPoint("TOPLEFT", pane, "TOPLEFT", x, y - lh - 1)
        st.value:SetHeight(vh) -- as tall as the row's tallest value, so what anchors below one clears them all
      end
      y = y - lh - 1 - vh - 4
    end
  end
  h:SetIcon(nil)
  return h
end

function UI.CreateFarmingPage(parent, ctx)
  local page = { kind = nil, open = {}, sel = nil, tab = "items", openWorld = false, query = "", pick = nil, mtab = "loot" }
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- ## Toolbar: the view switch, and the gather kind chips (Gathering) on the right --------------------------------
  local bar = CreateFrame("Frame", nil, f)
  bar:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  bar:SetPoint("TOPRIGHT", f, "TOPRIGHT", 0, 0)
  bar:SetHeight(barH())
  local viewG = S.FitWidth(S.Button(bar, L["Gathering"], 84, nil, function() page:SetView("gathering") end), 84)
  viewG:SetPoint("TOPLEFT", bar, "TOPLEFT", 0, -1)
  local viewM = S.FitWidth(S.Button(bar, L["Mobs & Drops"], 100, nil, function() page:SetView("mobs") end), 100)
  viewM:SetPoint("LEFT", viewG, "RIGHT", 4, 0)
  local viewT = S.FitWidth(S.Button(bar, L["Materials"], 76, nil, function() page:SetView("materials") end), 76)
  viewT:SetPoint("LEFT", viewM, "RIGHT", 4, 0)
  page.viewButtons = { gathering = viewG, mobs = viewM, materials = viewT }

  local chipHost = CreateFrame("Frame", nil, bar)
  chipHost:SetAllPoints(bar)
  local flow = S.Flow(chipHost, { gap = 4, maxLines = 1 })
  local chips, chipItems = {}, {}
  page.kindChips = chips
  local function pickKind(k)
    page.kind = k
    for key, b in pairs(chips) do b:SetSelected(key == (k or "all")) end
    page.sel = nil
    page:Layout()
    page:Refresh()
  end
  local chipKeys = { "all" }
  for _, k in ipairs(F.KINDS) do chipKeys[#chipKeys + 1] = k end
  for _, k in ipairs(chipKeys) do
    local label = k == "all" and L["All"] or KIND_LABEL[k]
    local b = S.FitWidth(S.Button(chipHost, label, 40, nil, function() pickKind(k ~= "all" and k or nil) end), 40)
    b:SetSelected(k == "all")
    chips[k] = b
    chipItems[#chipItems + 1] = { b = b, label = label, selected = function() return (page.kind or "all") == k end,
      pick = function() pickKind(k ~= "all" and k or nil) end }
  end
  flow:Set(chipItems)
  -- Show all on an empty Farming list: the gather kind (or Open world) the reason names, then the shared filters.
  page.showAll = UI.ShowAllAction({ range = true, noAH = true }, function() pickKind(nil) end)
  page.showAllMobs = UI.ShowAllAction({ range = true, noAH = true }, function() page.openWorld = false end)

  -- The Materials view's kind chips, in the same place on the toolbar.
  local mchipHost = CreateFrame("Frame", nil, bar)
  mchipHost:SetAllPoints(bar)
  local mflow = S.Flow(mchipHost, { gap = 4, maxLines = 1, btnH = 22 })
  local mchips, mchipItems = {}, {}
  page.materialChips = mchips
  local function pickMaterialKind(k)
    page.mkind, page.mMsg = k, nil
    for key, b in pairs(mchips) do b:SetSelected(key == (k or "all")) end
    page:Refresh()
  end
  for _, k in ipairs({ "all", unpack(F.MATERIAL_KINDS) }) do
    local label = k == "all" and L["All"] or MATERIAL_LABEL[k]
    local b = S.FitWidth(S.Button(mchipHost, label, 40, nil, function() pickMaterialKind(k ~= "all" and k or nil) end), 40)
    b:SetSelected(k == "all")
    mchips[k] = b
    mchipItems[#mchipItems + 1] = { b = b, label = label, selected = function() return (page.mkind or "all") == k end,
      pick = function() pickMaterialKind(k ~= "all" and k or nil) end }
  end
  mflow:Set(mchipItems)

  -- ## Gathering ---------------------------------------------------------------------------------------------------
  local gath = CreateFrame("Frame", nil, f)
  gath:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -GAP)
  gath:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.gathering = gath
  local kpiRow, tiles = UI.KpiRow(gath, { 1, 1, 1, 1.2 }, GAP)
  for _, t in ipairs(tiles) do t:SetStyle("dense") end
  page.tiles = tiles
  kpiRow:SetPoint("TOPLEFT", gath, "TOPLEFT", 0, 0)
  kpiRow:SetPoint("TOPRIGHT", gath, "TOPRIGHT", 0, 0)

  local body = CreateFrame("Frame", nil, gath)
  body:SetPoint("TOPLEFT", kpiRow, "BOTTOMLEFT", 0, -GAP)
  body:SetPoint("BOTTOMRIGHT", gath, "BOTTOMRIGHT", 0, 0)
  local left, right = CreateFrame("Frame", nil, body), S.Panel(body)
  S.SplitH(body, { left, right }, { 1.3, 1 }, GAP, function(i) return i == 1 and 300 or 250 end)
  page.detail = right

  local whereHead = heading(left, L["Where"])
  whereHead:SetPoint("TOPLEFT", left, "TOPLEFT", 0, 0)
  whereHead:SetPoint("TOPRIGHT", left, "TOPRIGHT", 0, 0)

  local function placeTip(d, tip)
    tip = S.TipOn(tip)
    local p = d.place
    tip:Line(" ")
    tip:Line(zoneName(p.zone) .. (d.sub and (" \194\187 " .. subName(p.subzone)) or ""), "gold", true)
    tip:Data(L["Gathers"], tostring(p.gathers))
    tip:Data(L["Time"], minutes(p.secs))
    tip:Data(L["Gold/hour"], money(p.gph))
    if p.few then tip:Line(L["Fewer than %d gathers: the rate may not hold."]:format(F.FEW_GATHERS), "dim", true) end
  end
  -- Guide me there (FAL-506): the place's newest recorded map point (Ledger/PlacePoints) as Polestar's arrow, on the click.
  -- nil without Polestar's Nav API or without a point for the place: then the menu has no such entry.
  local function placeGuide(zone, subzone)
    if not A.Polestar.CanNavigate() then return end
    local map, x, y = A.PlacePoints.Get(A.DB.Get(), zone, subzone)
    if not map then return end
    return function()
      local title = zoneName(zone) .. ((subzone and subzone ~= "") and (" \194\187 " .. subzone) or "")
      if not A.Polestar.Navigate(map, x, y, title) then A.Print(L["can't guide you there: Polestar would not set its arrow"]) end
    end
  end
  -- A right-click on a place: the top item's shared item menu (when the row has one) and, with a point, Guide me there.
  local function placeMenu(owner, d)
    local go = placeGuide(d.place.zone, d.sub and d.place.subzone or nil)
    local item = type(d.itemID) == "number" and d.itemID or nil
    if not (item or go) then return end
    if GameTooltip then GameTooltip:Hide() end
    UI.OpenMenu(owner, function(_, root)
      if item then
        local name = type(d.itemName) == "string" and d.itemName or A.Market.NameOf(item)
        root:CreateTitle(name or L["item %s"]:format(item))
        UI.AddItemEntries(root, item, { name = name })
        if go then root:CreateDivider() end
      end
      if go then root:CreateButton(L["Guide me there (Polestar)"], go) end
    end)
  end
  -- A row's item name for the rows on screen only: the client's, else asked for once (the load event redraws the page).
  local function rowName(d)
    local n = d.itemName
    if not n and d.itemID then
      n = A.Market.NameOf(d.itemID)
      if n then d.itemName = n else A.Market.RequestName(d.itemID); page.namesPending = true end
    end
    return n
  end
  -- The name alone (the tooltip names the zone and subzone whole); the "few" flag sits in the Gathers column.
  local function whereText(d)
    local name = d.sub and ("   " .. subName(d.place.subzone)) or zoneName(d.place.zone)
    return d.sub and S.Color(name, "muted") or name
  end
  -- Where is a fixed column, so it grows to the longest place name the rows show (UI/Lists.lua list.fit); What, the
  -- top item, takes the room left, down to an icon, and abbreviates its name (the row's tooltip is that item's).
  -- When the fixed columns don't fit, at any text size (dropAnySize), Each hides first, then From (it names the gather).
  local placeCols = {
    -- a 26 px button after the cell padding: minWidth scales with the text, and at the smaller sizes it keeps room for "+"
    { key = "arrow", title = "", width = 40, minWidth = 40, kind = "button", nosort = true,
      label = function(d) if not d.sub and #d.place.subs > 0 then return page.open[d.place.zone] and "-" or "+" end end,
      click = function(d) page:Toggle(d.place.zone) end },
    { key = "where", title = L["Where"], width = 110, firstAsc = true, text = whereText },
    { key = "from", title = L["From"], width = 64, firstAsc = true, drop = 1, text = function(d)
      if d.sub then return KIND_LABEL[d.place.kind] or "" end
      local n = #d.place.subs
      return n == 1 and L["1 source"] or L["%d sources"]:format(n)
    end },
    { key = "what", title = L["What"], weight = 40, kind = "item", firstAsc = true,
      text = function(d) return d.itemID and S.ItemName(rowName(d) or "?", d.itemID) or S.Color("-", "dim") end },
    { key = "gathers", title = L["Gathers"], width = 56, align = "RIGHT", text = function(d)
      return (d.place.few and (S.Color(L["few"], "orange") .. " ") or "") .. tostring(d.place.gathers)
    end },
    { key = "each", title = L["Each"], width = 60, align = "RIGHT", drop = 2, text = function(d) return money(d.place.value / d.place.gathers) end },
    { key = "gph", title = L["Gold/hour"], width = 74, align = "RIGHT", text = function(d) return money(d.place.gph) end },
  }
  local places = UI.CreateList(left, placeCols, { id = "farming.places", sortKey = "gph", sortAsc = false, rowH = 22, minFlex = 40,
    dropAnySize = true, emptyText = L["Nothing gathered with this filter yet."], emptyHint = function() return page:EmptyHint() end, emptyAction = page.showAll,
    onSort = function() page:Refresh() end, ownMenu = true,
    onClick = function(d, button, row)
      if button == "RightButton" then return placeMenu(row, d) end
      page.keyIntent = true
      page:Select(d.place.zone, d.sub and d.place.subzone or nil)
    end,
    isSelected = function(d)
      local s = page.sel
      return s ~= nil and s.zone == d.place.zone and s.sub == (d.sub and d.place.subzone or nil)
    end,
    onTooltip = placeTip })
  places.frame:SetPoint("TOPLEFT", whereHead, "BOTTOMLEFT", 0, -2)
  places.frame:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", 0, 0)
  page.places = places

  -- Detail: title and sparkline, six figures, the tabs and their list.
  local head = detailHead(right, L["Gold per hour on each trip"])
  local dTitle, spark, sparkCap, stats = head.title, head.spark, head.cap, head.stats
  page.detailTitle, page.spark, page.sparkCaption, page.stats = dTitle, spark, sparkCap, stats

  local tabDefs = { { "items", L["Items got"] }, { "trips", L["Trips"] }, { "what", L["What to gather"] } }
  local tabs = {}
  for i, td in ipairs(tabDefs) do
    local b = S.FitWidth(S.Button(right, td[2], 60, nil, function() page:SetTab(td[1]) end), 60)
    if i == 1 then b:SetPoint("TOPLEFT", stats[4].value, "BOTTOMLEFT", 0, -6)
    else b:SetPoint("LEFT", tabs[tabDefs[i - 1][1]], "RIGHT", 4, 0) end
    tabs[td[1]] = b
  end
  page.detailTabs = tabs

  local function itemRow(id, extra)
    extra.itemID, extra.itemName = id, nameOf(id)
    return extra
  end
  local itemsList = UI.CreateList(right, {
    { key = "item", title = L["Item"], weight = 40, kind = "item", firstAsc = true,
      text = function(d) return S.ItemName(rowName(d), d.itemID) end },
    { key = "qty", title = L["Qty"], width = 44, align = "RIGHT", text = function(d) return tostring(d.qty) end },
    { key = "each", title = L["Each"], width = 60, align = "RIGHT", text = function(d) return money(d.each) end },
    { key = "value", title = L["Worth now"], width = 70, align = "RIGHT", text = function(d) return money(d.value) end },
    { key = "share", title = L["Share"], width = 46, align = "RIGHT", text = function(d) return pct(d.share) end },
  }, { id = "farming.items", sortKey = "value", sortAsc = false, rowH = 22, emptyText = L["Nothing gathered with this filter yet."], emptyHint = function() return page:EmptyHint() end, emptyAction = page.showAll,
    onSort = function() page:RefreshDetail() end, onClick = UI.PeekRow })
  local tripsList = UI.CreateList(right, {
    { key = "start", title = L["Trip"], weight = 1, firstAsc = false, text = function(d) return date("%m/%d %H:%M", d.start) end },
    { key = "secs", title = L["Min"], width = 36, align = "RIGHT", drop = 2, text = function(d) return tostring(math.floor(d.secs / 60 + 0.5)) end },
    { key = "gathers", title = L["Gathers"], width = 50, align = "RIGHT", drop = 1, text = function(d) return tostring(d.gathers) end },
    { key = "value", title = L["Value"], width = 58, align = "RIGHT", text = function(d) return money(d.value) end },
    { key = "gph", title = L["Gold/hour"], width = 66, align = "RIGHT", text = function(d) return money(d.gph) end },
  }, { id = "farming.trips", sortKey = "start", sortAsc = false, rowH = 22, minFlex = 84, emptyText = L["Nothing gathered with this filter yet."], emptyHint = function() return page:EmptyHint() end, emptyAction = page.showAll,
    onSort = function() page:RefreshDetail() end })
  local whatList = UI.CreateList(right, {
    { key = "item", title = L["Item"], weight = 40, kind = "item", nosort = true,
      text = function(d)
        if d.span then return S.Color(L["Worth gathering elsewhere"]:upper(), "label") end
        local n = rowName(d)
        return d.conf == "low" and S.Color(n or "?", "dim") or S.ItemName(n, d.itemID, d.link)
      end },
    { key = "price", title = L["Price"], width = 62, align = "RIGHT", nosort = true, text = function(d) return not d.span and fade(d, money(d.price)) or "" end },
    { key = "perDay", title = L["Sold/day"], width = 58, align = "RIGHT", nosort = true, drop = 1,
      text = function(d) return d.span and "" or d.perDay and fade(d, string.format("%.1f", d.perDay)) or S.Color("-", "dim") end },
    { key = "trend", title = L["7d"], width = 46, align = "RIGHT", nosort = true, drop = 2,
      text = function(d) return not d.span and signed(d.trend, d.conf == "low") or "" end },
    { key = "gold", title = L["Per day"], width = 70, align = "RIGHT", nosort = true, text = function(d) return not d.span and fade(d, money(d.gold)) or "" end },
    { key = "conf", title = L["Confidence"], width = 78, nosort = true, text = function(d) return not d.span and confCell(d) or "" end },
  }, { id = "farming.what", sortKey = "none", rowH = 22, minFlex = 100, dropAnySize = true, onClick = UI.PeekRow,
    emptyText = L["Nothing gathered with this filter yet."], emptyHint = function() return page:EmptyHint() end, emptyAction = page.showAll,
    isSelected = function(d) return d.here == true end,
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      if d.here then tip:Good(L["You gathered it here."]) end
      confTip(d, tip)
    end })
  local detailLists = { items = itemsList, trips = tripsList, what = whatList }
  for _, l in pairs(detailLists) do
    l.frame:SetPoint("TOPLEFT", tabs.items, "BOTTOMLEFT", -6, -4)
    l.frame:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", -2, 2)
  end
  page.detailLists = detailLists

  -- ## Mobs & Drops ------------------------------------------------------------------------------------------------
  local mobsView = CreateFrame("Frame", nil, f)
  mobsView:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -GAP)
  mobsView:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.mobsView = mobsView
  local mKpi, mTiles = UI.KpiRow(mobsView, { 1, 1, 1, 1.2 }, GAP)
  for _, t in ipairs(mTiles) do t:SetStyle("dense") end
  page.mobTiles = mTiles
  mKpi:SetPoint("TOPLEFT", mobsView, "TOPLEFT", 0, 0)
  mKpi:SetPoint("TOPRIGHT", mobsView, "TOPRIGHT", 0, 0)
  local mBody = CreateFrame("Frame", nil, mobsView)
  mBody:SetPoint("TOPLEFT", mKpi, "BOTTOMLEFT", 0, -GAP)
  mBody:SetPoint("BOTTOMRIGHT", mobsView, "BOTTOMRIGHT", 0, 0)
  local mLeft, mRight = CreateFrame("Frame", nil, mBody), S.Panel(mBody)
  S.SplitH(mBody, { mLeft, mRight }, { 1, 1.05 }, GAP, function(i) return i == 1 and 260 or 250 end)
  page.mobDetail = mRight

  -- Left column: Where to farm over Find loot.
  local farmBox, lootBox = CreateFrame("Frame", nil, mLeft), CreateFrame("Frame", nil, mLeft)
  farmBox:SetPoint("TOPLEFT", mLeft, "TOPLEFT", 0, 0)
  farmBox:SetPoint("TOPRIGHT", mLeft, "TOPRIGHT", 0, 0)
  lootBox:SetPoint("TOPLEFT", farmBox, "BOTTOMLEFT", 0, -GAP)
  lootBox:SetPoint("BOTTOMRIGHT", mLeft, "BOTTOMRIGHT", 0, 0)
  mLeft:SetScript("OnSizeChanged", function(self, _, h) farmBox:SetHeight(math.max(60, math.floor(((h or 0) - GAP) * 0.55))) end)

  local farmHead = heading(farmBox, L["Where to farm"], L["gold per hour"])
  farmHead:SetPoint("TOPLEFT", farmBox, "TOPLEFT", 0, 0)
  farmHead:SetPoint("TOPRIGHT", farmBox, "TOPRIGHT", 0, 0)
  local worldChip = S.FitWidth(S.Button(farmBox, L["Open world"], 80, nil, function()
    page.openWorld = not page.openWorld
    page:Refresh()
  end), 80)
  worldChip:SetPoint("TOPLEFT", farmHead, "BOTTOMLEFT", 0, -2)
  page.worldChip = worldChip

  local function faded(d, text) return d.mob.few and S.Color(text, "dim") or text end
  local function mobTip(d, tip)
    tip = S.TipOn(tip)
    local m = d.mob
    tip:Title(m.name)
    tip:Data(L["Kills"], tostring(m.kills))
    tip:Data(L["Coin"], money(m.coin))
    tip:Data(L["Drops"], money(m.value))
    tip:Data(L["Per kill"], money(m.perKill))
    if m.inst then tip:Line(L["Killed in an instance"], "dim") end
    if m.few then tip:Line(L["Fewer than %d kills: the rate may not hold."]:format(F.FEW_KILLS), "dim", true) end
  end
  -- The name alone (the row's tooltip names the mob whole); the "few" flag sits in the Kills column, which grows to
  -- fit it, so a long name never cuts it off (as Gathers does for the places).
  local mobs = UI.CreateList(farmBox, {
    { key = "name", title = L["Mob"], weight = 40, firstAsc = true, text = function(d) return faded(d, d.mob.name) end },
    { key = "kills", title = L["Kills"], width = 46, align = "RIGHT", text = function(d)
      return (d.mob.few and (S.Color(L["few"], "orange") .. " ") or "") .. faded(d, tostring(d.mob.kills))
    end },
    { key = "secs", title = L["Time"], width = 56, align = "RIGHT", text = function(d) return faded(d, minutes(d.mob.secs)) end },
    { key = "gph", title = L["Gold/hour"], width = 74, align = "RIGHT", text = function(d) return money(d.mob.gph) end },
  }, { id = "farming.mobs", sortKey = "gph", sortAsc = false, rowH = 22, minFlex = 120, emptyText = L["No mobs match these filters."],
    emptyHint = function() return page:EmptyHint(true) end, emptyAction = page.showAllMobs,
    onSort = function() page:RefreshMobs() end, onTooltip = mobTip,
    onClick = function(d, button) if button ~= "RightButton" then page:SelectMob(d.mob.name) end end,
    isSelected = function(d) local p = page.pick; return p ~= nil and p.kind == "mob" and p.name == d.mob.name end })
  mobs.frame:SetPoint("TOPLEFT", worldChip, "BOTTOMLEFT", 0, -3)
  mobs.frame:SetPoint("BOTTOMRIGHT", farmBox, "BOTTOMRIGHT", 0, 0)
  page.mobs = mobs

  local lootHead = heading(lootBox, L["Find loot"])
  lootHead:SetPoint("TOPLEFT", lootBox, "TOPLEFT", 0, 0)
  lootHead:SetPoint("TOPRIGHT", lootBox, "TOPRIGHT", 0, 0)
  local search = S.SearchBox(lootBox, L["Search loot..."], function(t)
    if t ~= page.query then page.query = t; page:RefreshLoot() end
  end)
  search:SetPoint("TOPLEFT", lootHead, "BOTTOMLEFT", 0, -2)
  search:SetPoint("RIGHT", lootBox, "RIGHT", 0, 0)
  page.searchBox = search
  local function pickItem(d, button) if button ~= "RightButton" and d.itemID then page:SelectItem(d.itemID) end end
  local function isItemPicked(d) local p = page.pick; return p ~= nil and p.kind == "item" and d.itemID == p.id end
  -- a divider row over a list's first column: { span = <that column's key>, noIcon = true, header = text, dim = bool }
  local function headerText(d) return d.dim and S.Color(d.header, "dim") or S.Color(d.header:upper(), "label") end
  local loot = UI.CreateList(lootBox, {
    { key = "item", title = L["Item"], weight = 40, kind = "item", firstAsc = true, text = function(d)
      if d.span then return headerText(d) end
      if d.classic then return S.Color(d.itemName or "?", "dim") end
    end },
    { key = "qty", title = L["Qty"], width = 44, align = "RIGHT", text = function(d)
      return d.span and "" or d.classic and S.Color("-", "dim") or tostring(d.qty)
    end },
    { key = "value", title = L["Worth now"], width = 70, align = "RIGHT", text = function(d)
      return d.span and "" or d.classic and S.Color("-", "dim") or money(d.value)
    end },
  }, { id = "farming.loot", sortKey = "value", sortAsc = false, rowH = 22, emptyText = L["Nothing looted with these filters."],
    onSort = function() page:RefreshLoot() end, onClick = pickItem, isSelected = isItemPicked })
  loot.frame:SetPoint("TOPLEFT", search, "BOTTOMLEFT", 0, -3)
  loot.frame:SetPoint("BOTTOMRIGHT", lootBox, "BOTTOMRIGHT", 0, 0)
  page.loot = loot

  -- Right column: the picked mob (title, runs sparkline, six figures, the tabs Loot and Runs) or the picked item
  -- (title, six figures, who drops it).
  local mHead = detailHead(mRight, L["Gold per hour on each run"])
  page.mobHead = mHead
  local mTabDefs = { { "loot", L["Loot"] }, { "runs", L["Runs"] } }
  local mTabs = {}
  for i, td in ipairs(mTabDefs) do
    local b = S.FitWidth(S.Button(mRight, td[2], 60, nil, function() page:SetMobTab(td[1]) end), 60)
    if i == 1 then b:SetPoint("TOPLEFT", mHead.stats[4].value, "BOTTOMLEFT", 0, -6)
    else b:SetPoint("LEFT", mTabs[mTabDefs[i - 1][1]], "RIGHT", 4, 0) end
    mTabs[td[1]] = b
  end
  page.mobTabs = mTabs

  local mobLoot = UI.CreateList(mRight, {
    { key = "item", title = L["Item"], weight = 40, kind = "item", firstAsc = true, text = function(d)
      if d.span then return headerText(d) end
      if d.classic then return S.Color(d.itemName or "?", "dim") end
    end },
    { key = "qty", title = L["Qty"], width = 44, align = "RIGHT", text = function(d)
      return d.span and "" or d.classic and S.Color("-", "dim") or tostring(d.qty)
    end },
    { key = "value", title = L["Worth now"], width = 70, align = "RIGHT", text = function(d)
      return d.span and "" or d.classic and S.Color("-", "dim") or money(d.value)
    end },
    { key = "rate", title = L["Rate"], width = 50, align = "RIGHT", text = function(d)
      if d.span then return "" end
      if d.classic then return S.Color(string.format("%.2f%%", d.pct), "dim") end
      return rate(d.rate)
    end },
  }, { id = "farming.mobloot", sortKey = "value", sortAsc = false, rowH = 22, emptyText = L["Nothing looted with these filters."],
    onSort = function() page:RefreshDetailMobs() end, onClick = pickItem,
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      if d.n then tip:Line(L["%d of %d kills"]:format(d.n, d.m)) end
      if d.classic then
        tip:Line(L["You looted it on %d of %d kills."]:format(d.got, d.m))
        tip:Line(L["Drop % from original Classic data."], "dim", true)
      end
    end })
  local runsList = UI.CreateList(mRight, {
    { key = "start", title = L["Run start"], weight = 1, firstAsc = false, text = function(d) return date("%m/%d %H:%M", d.start) end },
    { key = "secs", title = L["Min"], width = 36, align = "RIGHT", drop = 2, text = function(d) return tostring(math.floor(d.secs / 60 + 0.5)) end },
    { key = "kills", title = L["Kills"], width = 46, align = "RIGHT", drop = 1, text = function(d) return tostring(d.kills) end },
    { key = "value", title = L["Value"], width = 58, align = "RIGHT", text = function(d) return money(d.value) end },
    { key = "gph", title = L["Gold/hour"], width = 66, align = "RIGHT", text = function(d) return money(d.gph) end },
  }, { id = "farming.runs", sortKey = "start", sortAsc = false, rowH = 22, minFlex = 84, emptyText = L["Nothing looted with these filters."],
    onSort = function() page:RefreshDetailMobs() end })
  local itemDrops = UI.CreateList(mRight, {
    { key = "mob", title = L["Dropped by"], weight = 40, firstAsc = true, text = function(d)
      if d.span then return d.header and headerText(d) or S.Color(d.text, "dim") end
      return d.classic and S.Color(d.name, "dim") or d.mob.name
    end },
    { key = "zone", title = L["Zone"], weight = 26, firstAsc = true, drop = 1, text = function(d)
      if d.span then return "" end
      local z = d.classic and d.zone or (d.mob and d.mob.zone)
      return d.classic and S.Color(z or "", "dim") or (z or "-")
    end },
    { key = "on", title = L["Dropped on"], width = 78, align = "RIGHT", text = function(d)
      if d.span then return "" end
      if d.classic then return S.Color(d.levels or "", "dim") end
      return L["%d of %d"]:format(d.n, d.m)
    end },
    { key = "rate", title = L["Rate"], width = 50, align = "RIGHT", text = function(d)
      if d.span then return "" end
      if d.classic then return S.Color(string.format("%.2f%%", d.pct), "dim") end
      return rate(d.rate)
    end },
    { key = "perKill", title = L["Per kill"], width = 64, align = "RIGHT", text = function(d)
      return d.span and "" or d.classic and S.Color("-", "dim") or money(d.perKill)
    end },
  }, { id = "farming.itemdrops", sortKey = "rate", sortAsc = false, rowH = 22, minFlex = 100, emptyText = L["You have not looted this item in this range."],
    onSort = function() page:RefreshDetailMobs() end,
    -- the mob's name whole (a long one is cut in the narrow list) and its zone (its column drops first)
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      if d.span then tip:Title(d.header or d.text or ""); return end
      tip:Title(d.classic and d.name or d.mob.name)
      local z = d.mob and d.mob.zone or d.zone -- a Classic row has no mob; some have no zone
      if z and z ~= "" then tip:Line(z) end
      if d.classic then tip:Line(L["(Classic data: not checked in Forever)"], "dim", true) end
    end,
    onClick = function(d, button) if button ~= "RightButton" and d.mob and not d.classic then page:SelectMob(d.mob.name) end end })
  local mobLists = { loot = mobLoot, runs = runsList }
  for _, l in pairs(mobLists) do
    l.frame:SetPoint("TOPLEFT", mTabs.loot, "BOTTOMLEFT", -6, -4)
    l.frame:SetPoint("BOTTOMRIGHT", mRight, "BOTTOMRIGHT", -2, 2)
  end
  itemDrops.frame:SetPoint("TOPLEFT", mHead.stats[4].value, "BOTTOMLEFT", -6, -8)
  itemDrops.frame:SetPoint("BOTTOMRIGHT", mRight, "BOTTOMRIGHT", -2, 2)
  page.mobLoot, page.runs, page.itemDrops = mobLoot, runsList, itemDrops

  -- ## Materials ---------------------------------------------------------------------------------------------------
  local matView = CreateFrame("Frame", nil, f)
  matView:SetPoint("TOPLEFT", bar, "BOTTOMLEFT", 0, -GAP)
  matView:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)
  page.materialsView = matView
  local matBar = CreateFrame("Frame", nil, matView)
  matBar:SetPoint("TOPLEFT", matView, "TOPLEFT", 0, 0)
  matBar:SetPoint("TOPRIGHT", matView, "TOPRIGHT", 0, 0)
  matBar:SetHeight(barH())
  local watchBtn = S.FitWidth(S.Button(matBar, L["Add to Watchlist"], 90, nil, function() page:WatchMaterials() end), 90)
  watchBtn:SetPoint("TOPRIGHT", matBar, "TOPRIGHT", 0, -1)
  page.watchButton = watchBtn
  watchBtn:HookScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    tip:Title(L["Add to Watchlist"], "gold"):Line(L["Watch all, grouped by kind."], "white", true):Show()
  end)
  watchBtn:HookScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  local matNote = S.Text(matBar, S.FONT_SMALL, "LEFT", C.muted)
  matNote:SetWordWrap(true)
  matNote:SetMaxLines(2)
  matNote:SetJustifyV("TOP")
  matNote:SetPoint("TOPLEFT", matBar, "TOPLEFT", 4, -5)
  page.materialNote = matNote

  local function plain(v, fmt, d) return v and fade(d, string.format(fmt, v)) or S.Color("-", "dim") end
  local matCols = {
    { key = "item", title = L["Item"], weight = 40, kind = "item", firstAsc = true,
      text = function(d) return d.conf == "low" and S.Color(rowName(d) or "?", "dim") or S.ItemName(rowName(d) or "?", d.itemID) end },
    { key = "kind", title = L["Type"], width = 84, firstAsc = true, drop = 4,
      text = function(d) return S.Color(MATERIAL_LABEL[d.kind] or "", "muted") end },
    { key = "price", title = L["Price"], width = 66, align = "RIGHT", text = function(d) return fade(d, money(d.price)) end },
    { key = "normal", title = L["Market value"], width = 66, align = "RIGHT", text = function(d) return fade(d, money(d.normal)) end },
    { key = "vs", title = L["vs Market"], width = 66, align = "RIGHT", drop = 2, text = function(d) return signed(d.vs, d.conf == "low") end },
    { key = "day", title = L["24h"], width = 52, align = "RIGHT", drop = 3, text = function(d) return signed(d.day and d.day / 100, d.conf == "low") end },
    { key = "trend", title = L["7d"], width = 46, align = "RIGHT", drop = 3, text = function(d) return signed(d.trend, d.conf == "low") end },
    { key = "demand", title = L["Sold/day"], width = 62, align = "RIGHT", text = function(d) return plain(d.demand, "%.1f", d) end },
    { key = "gold", title = L["Per day"], width = 70, align = "RIGHT", text = function(d) return fade(d, money(d.gold)) end },
    { key = "conf", title = L["Confidence"], width = 78, text = function(d) return confCell(d) end },
    { key = "got", title = L["Looted"], width = 60, align = "RIGHT", drop = 1, text = function(d) return d.got and fade(d, tostring(d.got)) or S.Color("-", "dim") end },
  }
  local matList = UI.CreateList(matView, matCols, { id = "farming.materials", sortKey = "gold", sortAsc = false, rowH = 22,
    minFlex = 110, dropAnySize = true, emptyText = L["No prices for these yet. Scan the AH."],
    onSort = function() page:RefreshMaterials() end, onClick = UI.PeekRow,
    onTooltip = function(d, tip)
      tip = S.TipOn(tip)
      tip:Line(" ")
      tip:Line(L["Per day is the net market value times what sells a day."], "dim", true)
      if d.got then tip:Good(L["You looted %d in this range."]:format(d.got)) end
      confTip(d, tip)
    end })
  matList.frame:SetPoint("TOPLEFT", matBar, "BOTTOMLEFT", 0, -2)
  matList.frame:SetPoint("BOTTOMRIGHT", matView, "BOTTOMRIGHT", 0, 0)
  page.materials = matList


  -- ## Layout ------------------------------------------------------------------------------------------------------
  function page:Layout()
    local w = bar:GetWidth() or 0
    if math.abs((bar:GetHeight() or 0) - barH()) > 0.5 then bar:SetHeight(barH()) end
    local left = viewG:GetWidth() + 4 + viewM:GetWidth() + 4 + viewT:GetWidth() + 12
    chipHost:SetShown(self.view == "gathering")
    mchipHost:SetShown(self.view == "materials")
    if self.view == "gathering" and w > 0 then flow:Fit(w - left, { x = left, y = 1, align = "right" }) end
    if self.view == "materials" and w > 0 then mflow:Fit(w - left, { x = left, y = 1, align = "right" }) end
    matNote:SetWidth(math.max(60, (matBar:GetWidth() or 0) - (watchBtn:IsShown() and watchBtn:GetWidth() + 16 or 0) - 8))
    matBar:SetHeight(math.max(barH(), math.ceil(matNote:GetStringHeight() or 0) + 10))
    kpiRow:SetHeight(S.KpiHeight("dense"))
    mKpi:SetHeight(S.KpiHeight("dense"))
    for _, h in ipairs({ whereHead, farmHead, lootHead }) do h:Fit() end
    head:Layout()
    mHead:Layout()
  end
  bar:SetScript("OnSizeChanged", function() page:Layout() end)
  right:HookScript("OnSizeChanged", function() page:Layout() end)
  mRight:HookScript("OnSizeChanged", function() page:Layout() end)
  S.OnRelayout(function() page:Layout() end)

  -- "gathering" | "mobs" | "materials"; remembered in settings.farmingView.
  function page:SetView(view, noSave)
    if view ~= "mobs" and view ~= "materials" then view = "gathering" end
    self.view, self.mMsg = view, nil
    if not noSave then UI.Settings().farmingView = view ~= "gathering" and view or nil end
    gath:SetShown(view == "gathering")
    mobsView:SetShown(view == "mobs")
    matView:SetShown(view == "materials")
    viewG:SetSelected(view == "gathering")
    viewM:SetSelected(view == "mobs")
    viewT:SetSelected(view == "materials")
    self:Layout()
    self:Refresh()
  end

  function page:SetTab(key)
    self.tab = key
    for k, b in pairs(tabs) do b:SetSelected(k == key) end
    for k, l in pairs(detailLists) do l.frame:SetShown(k == key) end
    self:RefreshDetail()
  end

  function page:Toggle(zone)
    self.open[zone] = not self.open[zone] or nil
    self:RefreshPlaces()
  end

  function page:Select(zone, sub)
    self.sel = { zone = zone, sub = sub }
    places:RefreshSelection()
    self:RefreshDetail()
  end

  -- ## Keys: after a click on a place, Up and Down pick the row above or below (held at the first and last), Right opens
  -- the selected zone, Left closes it (on a subzone: back to its zone) and Enter opens or closes it. Any other key, or one
  -- with nothing to do there, goes to the game, as do all of them while typing, after Escape, with the mouse off the
  -- page or in another view.
  local function selRow()
    local s = page.sel
    if not s then return nil end
    for i, r in ipairs(places.rows or {}) do
      if r.place.zone == s.zone and (r.sub and r.place.subzone or nil) == s.sub then return i, r end
    end
  end
  f:HookScript("OnHide", function() page.keyIntent = nil end)
  UI.SetKeyboard(f, true)
  f:SetScript("OnKeyDown", function(self, key)
    local typing = GetCurrentKeyBoardFocus and GetCurrentKeyBoardFocus() ~= nil
    if key == "ESCAPE" or typing or not self:IsMouseOver() or page.view ~= "gathering" then page.keyIntent = nil end
    local at, r
    if page.keyIntent then at, r = selRow() end
    local move = at and ((key == "UP" and -1) or (key == "DOWN" and 1))
    local zone = r and r.place.zone
    local back = r and r.sub and key == "LEFT"
    local toggle = r and not r.sub and #r.place.subs > 0
      and (key == "ENTER" or (key == "RIGHT" and not page.open[zone]) or (key == "LEFT" and page.open[zone]))
    local handled = move or back or toggle
    if not UI.SetPropagate(self, not handled) or not handled then return end
    if move then
      local rows = places.rows
      local n = rows[math.max(1, math.min(#rows, at + move))]
      if n ~= r then page:Select(n.place.zone, n.sub and n.place.subzone or nil) end
    elseif back then
      page:Select(zone)
    else
      page:Toggle(zone)
    end
    local s = page.sel
    places:ScrollTo(function(row) return row.place.zone == s.zone and (row.sub and row.place.subzone or nil) == s.sub end)
  end)

  -- The data of the range, character filter and gather kind. A pick (those, or UI.ChangedNow) rebuilds it at once; new
  -- records only every REBUILD seconds while the page shows, since a loot pickup changes the data while farming and
  -- the walk covers the whole loot history. A hidden window does nothing (LedgerView marks it dirty).
  function page:Data()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, UI.Extra()
    local rk = type(range) == "table" and ((range.start or "") .. "-" .. (range.stop or "")) or tostring(range)
    local pick = table.concat({ rk, tostring(char), tostring(self.kind), tostring(extra and extra.ah), tostring(UI.nowStamp) }, "|")
    local v, c = A.Data and A.Data.version, self.cache
    if c and c.pick == pick then
      if c.v == v then return c end
      local wait = c.at + REBUILD - GetTime()
      if wait > 0 and C_Timer and C_Timer.After then
        if not self.rebuildPending then
          self.rebuildPending = true
          C_Timer.After(wait, function()
            self.rebuildPending = false
            if f:IsVisible() then self:Refresh() end
          end)
        end
        return c
      end
    end
    local scope = Q.RealmScope(extra)
    local loot = Q.Filter(A.Archive.LootList(db), range, char, now, scope)
    Q.SortByTime(loot) -- the archive's months come in any order
    local coins = {}
    for _, r in ipairs(Q.Filter(A.Archive.OtherList(db), range, char, now, scope)) do
      if r.kind == "loot" then coins[#coins + 1] = r end
    end
    local price = F.Pricer(db, now)
    self.cache = { pick = pick, v = v, at = GetTime(), now = now, price = price, loot = loot,
      G = F.Gathering(loot, { price = price, kind = self.kind }), mobs = F.Mobs(loot, coins, { price = price }) }
    return self.cache
  end

  -- Farming uses realm, character and range; only Gathering uses the gather kind.
  function page:EmptyHint(mobsView)
    local label
    if mobsView then
      if self.openWorld then label = L["Open world"] end
    else
      label = KIND_LABEL[self.kind]
    end
    return UI.FilterHint({ range = true, noAH = true, extra = label and { label } })
  end

  local function sortPlaces(list, key, asc)
    local function v(p)
      if key == "where" then return p.subzone and subName(p.subzone) or zoneName(p.zone) end
      if key == "from" then return p.subzone and (KIND_LABEL[p.kind] or "") or #p.subs end
      if key == "what" then return p.top and nameOf(p.top) or "" end
      if key == "gathers" then return p.gathers end
      if key == "each" then return p.value / p.gathers end
      return p.gph
    end
    local out = { unpack(list) }
    table.sort(out, function(a, b)
      local x, y = v(a), v(b)
      if x ~= y then if asc then return x < y end return x > y end
      return (a.subzone or a.zone) < (b.subzone or b.zone)
    end)
    return out
  end

  function page:RefreshPlaces()
    if not A.DB.ready then return end
    local G = self:Data().G
    local rows = {}
    for _, z in ipairs(sortPlaces(G.places, places.sortKey, places.sortAsc)) do
      rows[#rows + 1] = itemRow(z.top, { place = z })
      if self.open[z.zone] then
        for _, s in ipairs(sortPlaces(z.subs, places.sortKey, places.sortAsc)) do rows[#rows + 1] = itemRow(s.top, { place = s, sub = true }) end
      end
    end
    for i, r in ipairs(rows) do r._i = i end
    places:SetRows(rows)
  end

  -- The tiles, the places and the detail.
  function page:RefreshGathering()
    local G = self:Data().G
    tiles[1]:Set(L["Gathers"], tostring(G.gathers), L["%s gathering"]:format(minutes(G.secs)))
    tiles[2]:Set(L["Value got"], money(G.value), L["at today's prices"])
    tiles[3]:Set(L["Gold per hour"], money(G.gph), L["while gathering"])
    if G.best then
      tiles[4]:Set(L["Best place"], zoneName(G.best.zone), L["%s an hour, %d+ gathers"]:format(U.CoinsShort(math.floor(G.best.gph)), F.FEW_GATHERS), "green")
    else
      tiles[4]:Set(L["Best place"], "-", L["needs %d+ gathers"]:format(F.FEW_GATHERS))
    end
    -- the selection: kept while its place is still there, else the best place (or the first)
    local s = self.sel
    local found = s and F.Scope(G, s.zone, s.sub)
    if not found then
      local p = G.best or G.places[1]
      self.sel = p and { zone = p.zone } or nil
    end
    self:RefreshPlaces()
    self:RefreshDetail()
  end

  function page:RefreshDetail()
    if not A.DB.ready then return end
    local D = self:Data()
    local s = self.sel
    local sc = s and F.Scope(D.G, s.zone, s.sub)
    right:SetShown(true)
    if not sc then
      dTitle:SetText(S.Color(L["Nothing gathered with this filter yet."], "muted"))
      head:SetTrend({})
      head:SetFigures(nil)
      for _, l in pairs(detailLists) do l:SetRows({}) end
      return
    end
    dTitle:SetText(zoneName(s.zone) .. (s.sub and S.Color(" \194\187 " .. subName(s.sub), "muted") or ""))
    self:Layout() -- a zone and subzone can take the title's second line
    local series = {}
    for i, tr in ipairs(sc.trips) do series[i] = tr.gph end
    head:SetTrend(series, L["one trip so far"], L["up %s over the trips"], L["down %s over the trips"])
    head:SetFigures({
      { L["Gathers"], tostring(sc.gathers) }, { L["Time"], minutes(sc.secs) }, { L["Gold/hour"], money(sc.gph) },
      { L["Value got"], money(sc.value) },
      s.sub and { L["Item"], sc.top and (rowName({ itemID = sc.top }) or "?") or "-" } or { L["Best source"], sc.best and subName(sc.best) or "-" },
      { L["Last visit"], sc.last and U.Ago(D.now - sc.last) or "-" },
    })
    local list = detailLists[self.tab]
    if self.tab == "items" then
      local rows = {}
      for _, it in ipairs(sc.items) do rows[#rows + 1] = itemRow(it.itemID, { qty = it.qty, value = it.value, each = it.each, share = it.share }) end
      Q.Sort(rows, list.sortKey == "item" and "itemName" or list.sortKey, list.sortAsc)
      for i, r in ipairs(rows) do r._i = i end
      list:SetRows(rows)
    elseif self.tab == "trips" then
      local rows = {}
      for _, tr in ipairs(sc.trips) do rows[#rows + 1] = { start = tr.start, secs = tr.secs, gathers = tr.gathers, value = tr.value, gph = tr.gph } end
      Q.Sort(rows, list.sortKey, list.sortAsc)
      for i, r in ipairs(rows) do r._i = i end
      list:SetRows(rows)
    else
      local Mk = A.Market
      local now = time() -- the reads follow a scan or midnight (assessReads), not the loot data's age
      local function quality(id)
        local ok, q = pcall(A.DealMath.Quality, id, now)
        return ok and q or nil
      end
      local W = F.WhatToGather(D.G, sc, {
        price = function(id) return Mk.HeldValue(tostring(id), now, A.DB.Get()) end,
        demand = function(id) local q = quality(id); return q and q.demand or nil end,
        assess = assessor(now, quality, assessReads(self, now)) })
      local rows = {}
      for _, r in ipairs(W.here) do r.here = true; rows[#rows + 1] = itemRow(r.itemID, r) end
      if #W.elsewhere > 0 then rows[#rows + 1] = { span = "item", noIcon = true } end
      for _, r in ipairs(W.elsewhere) do rows[#rows + 1] = itemRow(r.itemID, r) end
      for i, r in ipairs(rows) do r._i = i end
      list:SetRows(rows)
    end
  end

  -- ## Mobs & Drops: the data, the tiles and the lists ---------------------------------------------------------------

  -- The mobs under the Open world chip, with their totals.
  function page:MobList()
    local D = self:Data()
    local list = {}
    for _, m in ipairs(D.mobs) do
      if not (self.openWorld and m.inst) then list[#list + 1] = m end
    end
    return list, F.MobTotals(list), D
  end

  local function byName(list, name)
    for _, m in ipairs(list) do if m.name == name then return m end end
  end

  -- Whether the pick still exists in the shown mobs: a mob listed, an item some mob dropped or the Classic data knows.
  local function pickStands(p, list)
    if not p then return false end
    if p.kind == "mob" then return byName(list, p.name) ~= nil end
    if #F.ItemDrops(list, p.id) > 0 then return true end
    local DS = dropData()
    return DS ~= nil and DS.ForItem(p.id) ~= nil
  end

  function page:SelectMob(name)
    self.pick = { kind = "mob", name = name }
    mobs:RefreshSelection()
    loot:RefreshSelection()
    self:RefreshDetailMobs()
  end

  function page:SelectItem(id)
    self.pick = { kind = "item", id = id }
    mobs:RefreshSelection()
    loot:RefreshSelection()
    self:RefreshDetailMobs()
  end

  function page:SetMobTab(key)
    self.mtab = key
    self:RefreshDetailMobs()
  end

  function page:RefreshMobs()
    local list, T, D = self:MobList()
    mTiles[1]:Set(L["Looted"], money(T.value), L["at today's prices"])
    mTiles[2]:Set(L["Coin"], money(T.coin), L["%d kills"]:format(T.kills))
    mTiles[3]:Set(L["Gold per hour"], money(T.gph), L["%s killing"]:format(minutes(T.secs)))
    if T.best then
      mTiles[4]:Set(L["Best mob"], T.best.name, L["%s an hour, %d+ kills"]:format(U.CoinsShort(math.floor(T.best.gph)), F.FEW_KILLS), "green")
    else
      mTiles[4]:Set(L["Best mob"], "-", L["needs %d+ kills"]:format(F.FEW_KILLS))
    end
    worldChip:SetSelected(self.openWorld)
    local rows = {}
    for _, m in ipairs(list) do rows[#rows + 1] = { mob = m, name = m.name, kills = m.kills, secs = m.secs, gph = m.gph } end
    Q.Sort(rows, mobs.sortKey, mobs.sortAsc)
    for i, r in ipairs(rows) do r._i = i end
    mobs:SetRows(rows)
    -- the pick: kept while it still exists, else the best mob (or the first)
    if not pickStands(self.pick, list) then
      local top = T.best
      if not top then for _, m in ipairs(list) do if not top or m.gph > top.gph then top = m end end end
      self.pick = top and { kind = "mob", name = top.name } or nil
    end
    self:RefreshLoot()
    self:RefreshDetailMobs()
  end

  -- The name of an item for a list or a search: the client's, else the Classic data's.
  local function itemName(id)
    local n = nameOf(id)
    if n then return n end
    local DS = dropData()
    return DS and DS.Name(id) or nil
  end

  -- Find loot: what the shown mobs dropped for you, then (a search) the Classic data's items you never looted.
  function page:RefreshLoot()
    local list = self:MobList()
    local q = (self.query or ""):match("^%s*(.-)%s*$")
    local items = F.Looted(list, q, itemName)
    local rows, listed = {}, {}
    for _, it in ipairs(items) do
      listed[it.itemID] = true
      rows[#rows + 1] = { itemID = it.itemID, itemName = itemName(it.itemID), qty = it.qty, value = it.value }
    end
    Q.Sort(rows, loot.sortKey == "item" and "itemName" or loot.sortKey, loot.sortAsc)
    local DS = q ~= "" and dropData()
    local classic = {}
    if DS then
      for _, id in ipairs(DS.Search(q, CLASSIC_FIND + #rows)) do
        if not listed[id] and #classic < CLASSIC_FIND then classic[#classic + 1] = id end
      end
    end
    if #classic > 0 then rows[#rows + 1] = { span = "item", noIcon = true, header = L["Not looted yet - Classic data"] } end
    for _, id in ipairs(classic) do rows[#rows + 1] = { itemID = id, itemName = itemName(id), classic = true } end
    for i, r in ipairs(rows) do r._i = i end
    loot:SetEmptyText(q ~= "" and L["No loot matches \"%s\"."]:format(q) or L["Nothing looted with these filters."])
    loot:SetRows(rows)
  end

  function page:RefreshDetailMobs()
    if not A.DB.ready then return end
    local list, T, D = self:MobList()
    local p = self.pick
    local isMob, isItem = p and p.kind == "mob", p and p.kind == "item"
    local m = isMob and byName(list, p.name)
    for k, b in pairs(mTabs) do b:SetShown(isMob == true); b:SetSelected(k == self.mtab) end
    for k, l in pairs(mobLists) do l.frame:SetShown(isMob == true and k == self.mtab) end
    itemDrops.frame:SetShown(isItem == true)
    if m then return self:ShowMob(m, list, D) end
    if isItem then return self:ShowItem(p.id, list, D) end
    mHead:SetIcon(nil)
    mHead.title:SetText(S.Color(L["No mobs match these filters."], "muted"))
    mHead:SetTrend({})
    mHead:SetFigures(nil)
    mHead:Layout()
  end

  function page:ShowMob(m, list, D)
    mHead:SetIcon(nil)
    local place = m.zone and (S.Color(" \194\187 " .. m.zone .. (m.inst and (" (" .. L["instance"] .. ")") or ""), "muted")) or ""
    mHead.title:SetText(m.name .. place)
    mHead:Layout()
    local series = {}
    for i, r in ipairs(m.runs) do series[i] = r.gph end
    mHead:SetTrend(series, L["one run so far"], L["up %s over the runs"], L["down %s over the runs"])
    mHead:SetFigures({
      { L["Kills"], tostring(m.kills) .. (m.few and (" " .. S.Color(L["few"], "orange")) or "") }, { L["Time"], minutes(m.secs) },
      { L["Gold/hour"], money(m.gph) }, { L["Looted"], money(m.value) }, { L["Coin"], money(m.coin) },
      { L["Per kill"], money(m.perKill) } })
    local rows = {}
    if self.mtab == "runs" then
      for _, r in ipairs(m.runs) do rows[#rows + 1] = { start = r.start, secs = r.secs, kills = r.kills, value = r.value, gph = r.gph } end
      Q.Sort(rows, runsList.sortKey, runsList.sortAsc)
      for i, r in ipairs(rows) do r._i = i end
      runsList:SetRows(rows)
      return
    end
    for id, d in pairs(m.drops) do
      rows[#rows + 1] = { itemID = id, itemName = itemName(id), qty = d.qty, value = d.value, n = d.kills, m = m.kills, rate = d.kills / m.kills }
    end
    Q.Sort(rows, mobLoot.sortKey == "item" and "itemName" or mobLoot.sortKey, mobLoot.sortAsc)
    local also = F.RecipeDrops({ m }, function(id) return D.price(id) end)
    if #also > 0 then rows[#rows + 1] = { span = "item", noIcon = true, header = L["Can also drop (Classic data)"] } end
    for _, r in ipairs(also) do
      rows[#rows + 1] = { itemID = r.itemID, itemName = itemName(r.itemID), classic = true, pct = r.pct, got = r.n, m = r.m }
    end
    for i, r in ipairs(rows) do r._i = i end
    mobLoot:SetRows(rows)
  end

  -- The Classic rows of an item: its mobs (name, zone, level range, chance), then the world-drop line.
  local function classicRows(id, rows)
    local DS = dropData()
    local c = DS and DS.ForItem(id)
    if not c then return end
    rows[#rows + 1] = { span = "mob", header = L["Classic drop data"] }
    for _, e in ipairs(c.mobs) do
      local levels = e.minLevel and (e.maxLevel and e.maxLevel ~= e.minLevel and (e.minLevel .. "-" .. e.maxLevel) or tostring(e.minLevel))
      rows[#rows + 1] = { classic = true, name = e.name, zone = e.zone, levels = levels and (L["Lvl"] .. " " .. levels) or "", pct = e.pct }
    end
    local w = c.world
    if w and w.minLevel and w.maxLevel then -- the data gives a world entry's levels; nil ones would break %d
      rows[#rows + 1] = { span = "mob", text = (w.mobs == 1 and L["World drop: %d mob, level %d-%d"] or L["World drop: %d mobs, level %d-%d"])
        :format(w.mobs, w.minLevel, w.maxLevel) }
    end
  end

  function page:ShowItem(id, list, D)
    local name = itemName(id)
    mHead:SetIcon(id, name)
    mHead.title:SetText(name or "?")
    mHead:Layout()
    mHead:SetTrend({})
    local drops = F.ItemDrops(list, id)
    local qty, value, bestPer = 0, 0, 0
    for _, r in ipairs(drops) do qty, value, bestPer = qty + r.qty, value + r.value, math.max(bestPer, r.perKill) end
    local dash = S.Color("-", "dim")
    mHead:SetFigures({
      { L["Looted"], #drops > 0 and tostring(qty) or L["never"] }, { L["Worth now"], #drops > 0 and money(value) or dash },
      { L["Price each"], money(D.price(id)) }, { L["Mobs"], #drops > 0 and tostring(#drops) or dash },
      { L["Best rate"], #drops > 0 and rate(drops[1].rate) or dash }, { L["Best per kill"], #drops > 0 and money(bestPer) or dash } })
    local rows = {}
    for _, r in ipairs(drops) do
      rows[#rows + 1] = { mob = r.mob, name = r.mob.name, zone = r.mob.zone or "", n = r.n, m = r.m, rate = r.rate, perKill = r.perKill }
    end
    Q.Sort(rows, itemDrops.sortKey == "mob" and "name" or (itemDrops.sortKey == "on" and "n" or itemDrops.sortKey), itemDrops.sortAsc)
    classicRows(id, rows)
    for i, r in ipairs(rows) do r._i = i end
    itemDrops:SetRows(rows)
  end

  -- Fill the Find loot box.
  function page:Find(q)
    search:SetText(q or "")
  end

  -- ## Materials: the list, the note and Watch these ------------------------------------------------------------------

  -- The static item data of an id: classID, subClassID (no server request, so it answers for items not loaded yet).
  local function instant(id)
    local fn = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
    if not fn then return nil end
    local ok, _, _, _, _, _, class, sub = pcall(fn, id)
    if ok and type(class) == "number" then return class, sub end
  end

  -- Units of each item in the loot of the range (any source: a node, a corpse, a chest), built once per data rebuild.
  local function lootedUnits(loot)
    local got = {}
    for _, r in ipairs(loot) do
      local id = r.itemID
      if type(id) == "number" then got[id] = (got[id] or 0) + (type(r.qty) == "number" and r.qty or 1) end
    end
    return got
  end

  -- The ids and kinds of the materials among the price database's keys (tens of thousands on a real save): walked once per
  -- price database change (History.Stamp), not per loot record. The first walk asks the client for every item's class,
  -- so it is spread over frames; until it is done the page says so, and a later walk shows the old list meanwhile.
  function page:MaterialItems()
    local H = A.History
    local stamp = H and H.Stamp() or 0
    local c = self.matItems
    if c and c.stamp == stamp then return c.items end
    if not (H and H.Keys) then
      self.matItems = { stamp = stamp, items = {} }
      return self.matItems.items
    end
    if not self.matBuild then
      local co = coroutine.create(function() return F.MaterialItems(H.Keys(), instant, WALK_EVERY) end)
      self.matBuild = true
      local function step(first)
        local ok, items = coroutine.resume(co)
        if not ok then -- a bug in the walk: report it, and the next refresh walks again
          self.matBuild = nil
          local handler = geterrorhandler and geterrorhandler()
          local trace = (debug and debug.traceback) and debug.traceback(co, tostring(items)) or tostring(items) -- the game has no debug library
          if handler then handler(trace) end
          return
        end
        if coroutine.status(co) == "suspended" then
          if C_Timer and C_Timer.After then return C_Timer.After(0, step) end
          return step(first)
        end
        self.matBuild = nil
        self.matItems = { stamp = stamp, items = items }
        if not first and f:IsVisible() and self.view == "materials" then self:RefreshMaterials() end
      end
      step(true)
    end
    return self.matItems and self.matItems.items
  end

  -- Every material the price database prices, by gold a day: priced again once a minute or on a new price database
  -- (prices and demand are cached a minute each), not per refresh or per loot record. A pick of a kind or a sort only
  -- filters and sorts it. Nil while the first walk is not done.
  function page:Materials()
    local items = self:MaterialItems()
    if not items then return nil end
    local now = time()
    local c = self.mat
    if c and c.items == items and now >= c.now and now - c.now < MATERIALS_TTL then return c end
    local H, M = A.History, A.Market
    local db, today = A.DB.Get(), M.DayOf(now, M.Day0())
    local lastId, lastQ
    local function quality(id) -- price and demand come from one Quality
      if id ~= lastId then
        local ok, q = pcall(A.DealMath.Quality, tostring(id), now)
        lastId, lastQ = id, ok and q or nil
      end
      return lastQ
    end
    -- the market read behind 7d and Confidence: shared with What to gather, one per item (assessReads)
    local reads = assessReads(self, now)
    c = { items = items, now = now, rows = F.Gatherables(items, {
      afterCut = M.AfterCut,
      assess = assessor(now, quality, reads),
      price = function(id) local q = quality(id); return q and q.current end,
      demand = function(id) local q = quality(id); return q and q.demand end,
      normal = function(id) return M.ValueOf(tostring(id), now, db).value end,
      change = function(id)
        local ch = M.Change24h(H.History(tostring(id), today - 3))
        return ch and ch.pct
      end }) }
    self.mat = c
    return c
  end

  -- Sorts by the column's shown value: a name or a kind by its text (in the client's language), the rest by number.
  local function sortMaterials(rows, key, asc)
    if key == "item" then
      for _, r in ipairs(rows) do r.sortName = (A.Market.NameOf(r.itemID) or ""):lower() end
      key = "sortName"
    elseif key == "conf" then
      key = "confRank"
    elseif key == "kind" then
      for _, r in ipairs(rows) do r.sortName = (MATERIAL_LABEL[r.kind] or ""):lower() end
      key = "sortName"
    end
    table.sort(rows, function(a, b)
      local x, y = a[key], b[key]
      if x == nil or y == nil then
        if x ~= y then return x ~= nil end
      elseif x ~= y then
        if asc then return x < y end
        return x > y
      end
      return F.ByDay(a, b)
    end)
  end

  function page:RefreshMaterials()
    if not A.DB.ready then return end
    local market = A.Modules.On("market") -- Watch these puts items in Market's watchlist
    local c = self:Materials()
    local rows, looted = {}, 0
    if c then
      local D = self:Data()
      D.got = D.got or lootedUnits(D.loot)
      for _, r in ipairs(c.rows) do
        if not self.mkind or r.kind == self.mkind then
          r.got = D.got[r.itemID]
          rows[#rows + 1] = r
          if r.got then looted = looted + 1 end
        end
      end
      sortMaterials(rows, matList.sortKey, matList.sortAsc)
    end
    self.mRows = rows
    for key, b in pairs(mchips) do b:SetSelected(key == (self.mkind or "all")) end
    local m = self.mMsg
    if m and m.c ~= c then m = nil end -- a message belongs to the list it was made on
    matNote:SetText(not c and L["Reading the item list..."] or m and m.text or L["%d items, %d you looted"]:format(#rows, looted))
    watchBtn:SetShown(market)
    watchBtn:SetEnabled(#rows > 0)
    matList:SetRows(rows)
  end

  -- Watch these: each listed item not yet watched goes into its kind's Market group (found by name, else made).
  function page:WatchMaterials()
    local rows = self.mRows
    if not A.Modules.On("market") or not (rows and #rows > 0) then return end
    local s, M = UI.Settings(), A.Market
    if #A.Watch.All(s) == 0 then -- an empty watchlist starts from the default list, as pinning an item does
      for _, k in ipairs(M.DefaultWatchlist(A.DB.Get(), time(), 10)) do A.Watch.Add(s, k) end
    end
    local res = F.WatchThese(s, rows, function(kind) return MATERIAL_LABEL[kind] end)
    local c = self:Materials()
    self.mMsg = { c = c, text = res.added > 0 and L["%d new in Market: %s."]:format(res.added, table.concat(res.groups, ", ")) or L["Already watched."] }
    self:RefreshMaterials()
    self:Layout() -- the note can take a second line
  end

  -- Item names arrive after a request: one redraw a moment after the first, while a list shows names it waits for.
  local infoPending = false
  local function onItemInfo()
    if infoPending or not page.namesPending or not f:IsVisible() then return end
    infoPending = true
    local function go()
      infoPending = false
      if not f:IsVisible() then return end
      page.namesPending = false -- set again by a redrawn row whose name is still loading
      if page.view == "materials" then page:RefreshMaterials()
      elseif page.view == "gathering" then page:RefreshPlaces(); page:RefreshDetail() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
  end
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemInfo)
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemInfo)

  function page:Refresh()
    if not A.DB.ready then return end
    local want = UI.Settings().farmingView
    if want ~= "mobs" and want ~= "materials" then want = "gathering" end
    if want ~= self.view then return self:SetView(want, true) end
    if self.view == "mobs" then self:RefreshMobs()
    elseif self.view == "materials" then self:RefreshMaterials()
    else self:RefreshGathering() end
    self:Layout()
  end

  page.view = "gathering"
  viewG:SetSelected(true)
  mobsView:Hide()
  matView:Hide()
  mchipHost:Hide()
  page:SetTab("items")
  return page
end

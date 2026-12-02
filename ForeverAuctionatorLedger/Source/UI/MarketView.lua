-- Market page: the trading terminal. Watchlist with search on the left; header, price chart
-- (or the profit curve) and a stats strip on the right. Uses the global range of the shell.
-- See docs/design.md, "Market view".
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local M = A.Market
local Q = A.Query
local U = A.Util
-- Looked up per call: AuctionatorHistory.lua may load after this file.
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local LEFT_W = 312
local ROW_H = 26
local SEARCH_LIMIT = 50
local NAME_REQUEST_BUDGET = 150
local HINT = "Not enough history \226\128\148 raise Auctionator's price history days"

local function qualityColor(item) return S.QualityColor(item.itemID, item.link) end

local function coloredName(item, name)
  return qualityColor(item) .. (name or item.key) .. "|r"
end

local function signedColor(v)
  if not v or v == 0 then return nil end
  return v > 0 and "green" or "red"
end

local function changeText(change)
  if not change then return S.Color("-", "dim") end
  local col = signedColor(change.diff)
  if not col then return S.Color("0%", "muted") end
  return S.Color(M.PctText(change.pct), col)
end

local function star(parent)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetSize(11, 11)
  local ok
  if C_Texture and C_Texture.GetAtlasInfo then
    for _, atlas in ipairs({ "auctionhouse-icon-favorite", "PetJournal-FavoritesIcon" }) do
      if C_Texture.GetAtlasInfo(atlas) then ok = pcall(t.SetAtlas, t, atlas); if ok then break end end
    end
  end
  if not ok then t:SetColorTexture(1, 0.82, 0, 1); t:SetSize(6, 6) end
  return t
end

function UI.CreateMarketView(parent, ctx)
  local mv = { dirty = true, query = "" }
  local f = CreateFrame("Frame", nil, parent)
  mv.frame = f

  local function settings() return UI.Settings() end
  local function range() return UI.Range() end
  local function mode() return settings().marketMode == "candles" and "candles" or "line" end
  local function scoped(db, now) return Q.Scoped(db, UI.state.char, now, ctx and ctx.Extra and ctx.Extra() or nil) end

  -- ## Left: search + watchlist ----------------------------------------------
  local left = S.Panel(f, { role = "side" })
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)

  local searchBox = S.SearchBox(left, "Search items", function(t)
    if t ~= mv.query then mv.query = t; mv:RefreshList() end
  end)
  searchBox:SetPoint("TOPLEFT", left, "TOPLEFT", 8, -8)
  searchBox:SetPoint("TOPRIGHT", left, "TOPRIGHT", -8, -8)
  mv.searchBox = searchBox

  local content = CreateFrame("Frame", nil, left)
  content:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -36)
  content:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -16, 4)
  local scrollBox = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
  scrollBox:SetAllPoints(content)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 2)
  local view = CreateScrollBoxListLinearView()
  local rowH = S.RowH(ROW_H)
  view:SetElementExtent(rowH)

  local function initRow(row, data)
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
      row.icon = S.Icon(row, 18)
      row.icon:SetPoint("LEFT", row, "LEFT", 8, 0)
      row.star = star(row)
      row.star:SetPoint("CENTER", row.icon, "TOPLEFT", 1, -1)
      row.pct = S.Text(row, S.FONT_SMALL, "RIGHT")
      row.pct:SetPoint("RIGHT", row, "RIGHT", -6, 0); row.pct:SetWidth(46)
      row.pct24 = S.Text(row, S.FONT_SMALL, "RIGHT")
      row.pct24:SetPoint("RIGHT", row.pct, "LEFT", -2, 0); row.pct24:SetWidth(46)
      row.price = S.Text(row, S.FONT_SMALL, "RIGHT")
      row.price:SetPoint("RIGHT", row.pct24, "LEFT", -4, 0); row.price:SetWidth(62)
      row.name = S.Text(row, S.FONT_SMALL)
      row.name:SetPoint("LEFT", row.icon, "RIGHT", 7, 0)
      row.name:SetPoint("RIGHT", row.price, "LEFT", -4, 0)
      row.head = S.Label(row, "")
      row.head:SetPoint("LEFT", row, "LEFT", 8, -4)
      row.head:SetPoint("RIGHT", row, "RIGHT", -6, 0)
      row:SetScript("OnClick", function(self, button)
        local d = self.data
        if not d or d.kind == "header" then return end
        if button == "RightButton" then
          if d.kind == "item" then mv:TogglePin(d.key) end
        else
          mv:Select(d.key)
        end
      end)
      row:SetScript("OnEnter", function(self)
        local d = self.data
        if not (d and d.kind == "item" and GameTooltip) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        local shown = d.itemID and pcall(GameTooltip.SetItemByID, GameTooltip, d.itemID)
        if not shown then GameTooltip:SetText(d.displayName or d.key) end
        GameTooltip:AddLine("Columns: price, 24h change, change over the chosen range", 0.7, 0.7, 0.7)
        GameTooltip:AddLine(d.pinned and "Right-click: unpin" or "Right-click: pin to watchlist", 0.7, 0.7, 0.7)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    row.data = data
    row:SetHeight(rowH)
    row.icon:SetSize(math.min(18, rowH - 4), math.min(18, rowH - 4))
    local isHeader = data.kind == "header"
    local selected = not isHeader and data.key == mv.sel
    row.sel:SetShown(selected)
    row.selBar:SetShown(selected)
    row.head:SetShown(isHeader)
    row.icon:SetShown(not isHeader)
    row.name:SetShown(not isHeader)
    row.price:SetShown(not isHeader)
    row.pct:SetShown(not isHeader)
    row.pct24:SetShown(not isHeader)
    row.star:SetShown(data.kind == "item" and data.pinned == true)
    if isHeader then
      row.head:SetText(data.text:upper())
    elseif data.kind == "gold" then
      row.icon.tex:SetTexture(data.icon)
      row.name:SetText(S.Color(data.label, "gold"))
      local v = data.price
      row.price:SetText(v and (data.key == M.GOLD_KEY and S.Signed(v) or U.CoinsShort(v)) or "")
      row.pct:SetText("")
      row.pct24:SetText("")
    else
      row.icon:Set(data.itemID or data.link, data.name or data.displayName)
      row.name:SetText(coloredName(data, data.displayName))
      row.price:SetText(data.price and U.CoinsShort(data.price) or S.Color("-", "dim"))
      row.pct:SetText(changeText(data.change))
      row.pct24:SetText(changeText(data.change24))
    end
  end
  view:SetElementInitializer("AHLedgerRowTemplate", initRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

  -- ## Right: header, chart, stats -------------------------------------------
  local right = CreateFrame("Frame", nil, f)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 6, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

  local head = S.Panel(right)
  head:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  head:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
  head:SetHeight(96)
  local hicon = S.Icon(head, 34)
  hicon:SetPoint("LEFT", head, "LEFT", 10, 0)
  local nameFS = S.Text(head, S.FONT_TITLE)
  nameFS:SetPoint("TOPLEFT", head, "TOPLEFT", 54, -9)
  local priceFS = S.Text(head, S.FONT_BIG)
  priceFS:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 54, 45)
  local changeFS = S.Text(head, S.FONT)
  changeFS:SetPoint("LEFT", priceFS, "RIGHT", 14, 0)
  -- Market value line: 14-day median of daily closes, volatility and typical daily volume.
  local valueFS = S.Text(head, S.FONT_SMALL, "LEFT")
  valueFS:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 54, 27)
  valueFS:SetPoint("RIGHT", head, "RIGHT", -10, 0)
  valueFS:SetJustifyH("LEFT")
  -- Range stats on the bottom line of the header: High, Low, Avg supply, Sold/day.
  local statFS = S.Text(head, S.FONT_SMALL, "LEFT")
  statFS:SetPoint("BOTTOMLEFT", head, "BOTTOMLEFT", 54, 8)
  statFS:SetPoint("RIGHT", head, "RIGHT", -10, 0)
  statFS:SetJustifyH("LEFT")

  local modeButton = S.Button(head, "Line", 76, 22)
  modeButton:SetPoint("TOPRIGHT", head, "TOPRIGHT", -10, -8)
  modeButton:SetScript("OnClick", function()
    settings().marketMode = mode() == "line" and "candles" or "line"
    mv:Refresh()
  end)
  local pinButton = S.Button(head, "Pin", 56, 22)
  pinButton:SetPoint("RIGHT", modeButton, "LEFT", -4, 0)
  pinButton:SetScript("OnClick", function() if mv.sel and not M.IsSpecialKey(mv.sel) then mv:TogglePin(mv.sel) end end)
  nameFS:SetPoint("RIGHT", pinButton, "LEFT", -8, 0)

  -- Stats strip: six label / value pairs
  local footer = S.Panel(right)
  footer:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 0, 0)
  footer:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  footer:SetHeight(46)
  local cells = {}
  for i = 1, 6 do
    cells[i] = { label = S.Label(footer, ""), value = S.Text(footer, S.FONT) }
  end
  local function layoutFooter()
    local w = footer:GetWidth() or 0
    if w <= 0 then return end
    local cw = math.floor((w - 12) / 6)
    for i, c in ipairs(cells) do
      local x = 12 + (i - 1) * cw
      c.label:ClearAllPoints(); c.label:SetPoint("TOPLEFT", footer, "TOPLEFT", x, -9); c.label:SetWidth(cw - 6)
      c.value:ClearAllPoints(); c.value:SetPoint("TOPLEFT", footer, "TOPLEFT", x, -23); c.value:SetWidth(cw - 6)
    end
  end
  footer:SetScript("OnSizeChanged", layoutFooter)

  -- Indicator toggles above the chart (item charts only).
  local tools = CreateFrame("Frame", nil, right)
  tools:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
  tools:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -6)
  tools:SetHeight(22)
  local toggles, prevTool, toggleKeys = {}, nil, {}
  for _, t in ipairs(A.Indicators.TOGGLES) do toggleKeys[#toggleKeys + 1] = t.key end
  for _, t in ipairs(A.Indicators.TOGGLES) do
    local b = S.Button(tools, t.label, t.key == "ref" and 84 or 64, 22, function()
      S.ChipClick(toggleKeys, A.Indicators.Config(settings()), toggles, t.key)
      mv:RefreshChart()
    end)
    if prevTool then b:SetPoint("LEFT", prevTool, "RIGHT", 4, 0) else b:SetPoint("LEFT", tools, "LEFT", 0, 0) end
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(t.label, 1, 0.82, 0)
      GameTooltip:AddLine(t.tip, 1, 1, 1, true)
      if t.days and self.haveDays and self.haveDays < t.days then
        GameTooltip:AddLine(string.format("Needs %d days of prices; this item has %d, so nothing is drawn yet.", t.days, self.haveDays), 1, 0.4, 0.4, true)
      end
      GameTooltip:AddLine(self.selected and "On" or "Off", 0.6, 0.6, 0.6)
      S.ChipHelp(GameTooltip, "line")
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    toggles[t.key] = b
    prevTool = b
  end
  mv.toggles = toggles

  local chart = A.Chart.Create(right)
  chart.frame:SetPoint("TOPLEFT", tools, "BOTTOMLEFT", 0, -4)
  chart.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 6)
  mv.chart = chart

  -- ## Data -------------------------------------------------------------------
  local function nameOf(id) return M.NameOf(id) end
  local resolve = M.Resolve

  local function price(item)
    return H.HomePrice(item.itemID and item.kind == "item" and item.itemID or nil, item.key)
  end

  local function rowFor(item, startT, pinnedSet)
    local hist = H.History(item.key)
    local change = M.HistoryChange(hist, startT)
    local d = item
    local p = price(item)  -- needs the original kind (plain items use the id API)
    d.kind = "item"        -- list row kind
    d.change = change
    d.change24 = M.Change24h(hist)
    d.price = p or (change and change.last) or (#hist > 0 and hist[#hist].low) or nil
    d.pinned = pinnedSet[item.key] == true
    return d
  end

  function mv:BuildRows(db, now)
    local startT = M.StartT(range(), now)
    local ours = self.ours
    local list = M.Watchlist(settings(), db, now)
    local pinnedSet = {}
    for _, k in ipairs(list) do pinnedSet[k] = true end
    local gold = { kind = "gold", key = M.GOLD_KEY, label = "AH Gold Gains", icon = "Interface\\Icons\\INV_Misc_Coin_01" }
    local net = M.NetSeries(scoped(db, now), startT, now, M.Day0())
    gold.price = net[#net] and net[#net].cum or nil
    local wallet = { kind = "gold", key = M.WALLET_KEY, label = "Your gold", icon = "Interface\\Icons\\INV_Misc_Bag_08" }
    local ws = A.Wallet.Series(db, UI.state.char, nil, now)
    wallet.price = ws[#ws] and ws[#ws].value or nil
    local worth = { kind = "gold", key = M.WORTH_KEY, label = "Net worth", icon = "Interface\\Icons\\INV_Misc_Gem_Variety_01" }
    local wn = A.Wallet.NetWorth(db, UI.state.char, nil, now)
    worth.price = wn[#wn] and wn[#wn].value or nil
    local rows = { gold, wallet, worth, { kind = "header", text = "Watchlist" } }
    for _, key in ipairs(list) do rows[#rows + 1] = rowFor(resolve(key, ours), startT, pinnedSet) end
    if #list == 0 then rows[#rows + 1] = { kind = "header", text = "Nothing pinned yet" } end
    local q = self.query or ""
    if #q:gsub("%s", "") >= 2 then
      local budget = NAME_REQUEST_BUDGET
      local found = M.Search(q, self.oursList, H.Keys(), function(it)
        return M.DisplayName(it, nameOf)
      end, SEARCH_LIMIT + #list, function(it)
        if budget > 0 and it.itemID then budget = budget - 1; M.RequestName(it.itemID) end
      end)
      rows[#rows + 1] = { kind = "header", text = "Search results" }
      local n = 0
      for _, it in ipairs(found) do
        if not pinnedSet[it.key] and n < SEARCH_LIMIT then
          n = n + 1
          local copy = resolve(it.key, ours)
          copy.displayName = it.displayName
          rows[#rows + 1] = rowFor(copy, startT, pinnedSet)
        end
      end
      if n == 0 then rows[#rows + 1] = { kind = "header", text = "No matches (names may still be loading)" } end
    end
    for i, r in ipairs(rows) do r._i = i end
    return rows
  end

  function mv:RefreshList()
    if not f:IsShown() then self.dirty = true; return end
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    self.ours, self.oursList = M.OurItems(db, now)
    local rows = self:BuildRows(db, now)
    scrollBox:SetDataProvider(CreateDataProvider(rows),
      ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
    self.rows = rows
  end
  S.OnRelayout(function() -- row height follows the theme and text size (Skin.RowH)
    local h = S.RowH(ROW_H)
    if h == rowH then return end
    rowH = h
    view:SetElementExtent(h)
    if mv.rows then mv:RefreshList() end
  end)

  local function dayText(day) return date("%m/%d", M.DayStart(day)) end

  local function salesLines(tip, label, list, r, g, b)
    for _, s in ipairs(list) do
      tip:AddLine(string.format("%s %dx @ %s", label, s.qty, U.Coins(s.unit, true)), r, g, b)
    end
  end

  -- Chart spec for an item.
  function mv:ItemSpec(db, now, item, startT)
    local base = M.DisplayName({ itemID = item.itemID, name = item.name, kind = "item" }, nameOf)
    local recs = M.ItemRecords(db, item, startT, base)
    local day0 = M.Day0()
    local points, priced = M.Series(H.History(item.key), recs, startT, day0, (db.candles or {})[item.key],
      (db.weeks or {})[item.key])
    local phaseMarks = A.Phases.Markers(settings())
    local spec = { points = points, formatX = dayText, tooltip = function(p, tip)
      tip:AddLine(date("%Y-%m-%d", p.t), 1, 1, 1)
      if p.low then
        tip:AddLine("Low: " .. U.Coins(p.low, true), 1, 0.82, 0)
        tip:AddLine("High: " .. U.Coins(p.high or p.low, true), 1, 0.82, 0)
      end
      if p.open then
        tip:AddLine("Open: " .. U.Coins(p.open, true) .. "   Close: " .. U.Coins(p.close, true), 1, 0.82, 0)
      end
      if p.weekly then tip:AddLine("Week of " .. dayText(p.day) .. " (rolled up)", 0.8, 0.8, 0.8) end
      if p.samples then tip:AddLine("Samples: " .. p.samples, 0.8, 0.8, 0.8) end
      if p.available then tip:AddLine("Available: " .. p.available, 0.8, 0.8, 0.8) end
      salesLines(tip, "Sold", p.sells, 1, 0.3, 0.3)
      salesLines(tip, "Bought", p.buys, 0.3, 1, 0.3)
      if p.lostQty > 0 then tip:AddLine("Expired/cancelled: " .. p.lostQty, 0.6, 0.6, 0.6) end
      for _, m in ipairs(phaseMarks) do
        if M.DayOf(m.t, day0) == p.day then tip:AddLine("Phase: " .. m.label, 1, 0.5, 0.1) end
      end
    end }
    if #points > 0 then spec.xmin, spec.xmax = points[1].day, points[#points].day end

    local maxVol, maxAvail = 0, 0
    for _, p in ipairs(points) do
      maxVol = math.max(maxVol, p.soldQty + p.lostQty)
      maxAvail = math.max(maxAvail, p.available or 0)
    end
    local pts = {}
    for i, p in ipairs(points) do
      pts[i] = { day = p.day, a = p.soldQty, b = p.lostQty,
        line = (p.available and maxAvail > 0) and p.available / maxAvail or nil }
    end
    spec.bars = { mode = "stack", ymin = 0, ymax = math.max(1, maxVol), pts = pts,
      labels = { tostring(math.max(1, maxVol)), "0" } }

    if priced < 2 then
      spec.message = H.Available() and HINT or "Auctionator price history is not available"
      if H.Available() then
        local days = H.HistoryDays()
        if days then spec.message = spec.message .. " (now " .. days .. ")" end
      end
    else
      local candles = mode() == "candles"
      local lo, hi
      local pp, prevVal = {}, nil
      for _, p in ipairs(points) do
        if p.low then
          local top = candles and p.high or p.value
          local bottom = candles and p.low or p.value
          lo = math.min(lo or bottom, bottom); hi = math.max(hi or top, top)
          local up = prevVal and (p.value >= prevVal) or nil
          if p.open then up = p.close >= p.open end
          pp[#pp + 1] = { day = p.day, lo = p.low, hi = p.high, open = p.open, close = p.close, val = p.value, up = up }
          prevVal = p.value
        end
      end
      local ind = A.Indicators.Config(settings())
      local I = A.Indicators
      local vals = {}
      for i, p in ipairs(pp) do vals[i] = p.val end
      for _, b in pairs(mv.toggles or {}) do b.haveDays = #vals end -- for the "needs N days" tooltip
      local band, ilines, refs = nil, {}, {}
      local function extend(v) lo = math.min(lo, v); hi = math.max(hi, v) end
      local function series(arr)
        local out = {}
        for i, v in pairs(arr) do out[#out + 1] = { day = pp[i].day, v = v } end
        table.sort(out, function(a, b) return a.day < b.day end)
        return out
      end
      if ind.bb and #vals >= I.BB_PERIOD then
        local bb = I.Bollinger(vals)
        band = {}
        for i = I.BB_PERIOD, #vals do
          band[#band + 1] = { day = pp[i].day, lo = bb.lower[i], hi = bb.upper[i] }
          extend(bb.lower[i]); extend(bb.upper[i])
        end
      end
      if ind.sma and #vals >= I.SMA_PERIOD then
        ilines[#ilines + 1] = { key = "orange", pts = series(I.SMA(vals, I.SMA_PERIOD)) }
      end
      if ind.ema and #vals >= 2 then
        ilines[#ilines + 1] = { key = "text", pts = series(I.EMA(vals, I.EMA_PERIOD)) }
      end
      if ind.ref then
        local hist = M.ItemStats(M.ItemRecords(db, item, nil, base)).avgSell
        if hist then refs[#refs + 1] = { label = "Hist", v = hist, key = "green" }; extend(hist) end
        local okV, mv14 = pcall(M.ValueOf, item.key)
        local mkt = okV and mv14 and mv14.value or price(item) -- market value (14-day median)
        if mkt then refs[#refs + 1] = { label = "Mkt", v = mkt, key = "gold" }; extend(mkt) end
      end
      local ymin, ymax, ticks = M.Scale(lo, hi, 4)
      local markers = {}
      for _, p in ipairs(points) do
        for _, s in ipairs(p.sells) do markers[#markers + 1] = { day = p.day, y = s.unit, kind = "sell" } end
        for _, s in ipairs(p.buys) do markers[#markers + 1] = { day = p.day, y = s.unit, kind = "buy" } end
      end
      local vlines = {}
      for _, m in ipairs(phaseMarks) do
        local day = M.DayOf(m.t, day0)
        if spec.xmin and day >= spec.xmin and day <= spec.xmax then
          vlines[#vlines + 1] = { day = day, label = A.Phases.Short(m) }
        end
      end
      spec.price = { mode = candles and "candles" or "line", ymin = ymin, ymax = ymax, ticks = ticks,
        format = U.CoinsShort, pts = pp, markers = markers,
        band = band, lines = ilines, refs = refs, vlines = vlines }
      -- Supply bars: listed quantity per day, green on up days and red on down days.
      if I.Config(settings()).supply and maxAvail > 0 then
        local upByDay = {}
        for _, p in ipairs(pp) do upByDay[p.day] = p.up end
        local sp, latest = {}, nil
        for i, p in ipairs(points) do
          sp[i] = { day = p.day, a = p.available, up = upByDay[p.day] }
          if p.available then latest = p.available end
        end
        spec.bars = { mode = "supply", ymin = 0, ymax = maxAvail, pts = sp,
          labels = { tostring(maxAvail), "0" }, title = latest and ("Supply: " .. latest) or nil }
      end
    end
    return spec, points, recs
  end

  -- "Market value 12g  Volatility 6% steady  Volume 340/day" (see Market.ComputeValue).
  local function valueText(v, minDays)
    if not v or not v.value then return S.Color("Market value", "muted") .. " " .. S.Color("not enough price data", "dim") end
    local parts = { S.Color("Market value", "muted") .. " " .. S.Color(U.CoinsShort(v.value), "gold")
      .. (v.source == "median" and "" or S.Color(string.format(" (current price, %d/%d days of history)", v.days, minDays), "dim")) }
    if v.volatility then
      local word, col = M.VolatilityLabel(v.volatility)
      parts[#parts + 1] = S.Color("Volatility", "muted") .. " " .. S.Color(string.format("%.0f%% %s", v.volatility, word), col)
    end
    if v.volume then parts[#parts + 1] = S.Color("Volume", "muted") .. " " .. string.format("%.0f/day", v.volume) end
    return table.concat(parts, "   ")
  end

  local function cell(i, label, value)
    cells[i].label:SetText(label:upper())
    cells[i].value:SetText(value or S.Color("-", "dim"))
  end

  function mv:RefreshChart()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local startT = M.StartT(range(), now)
    local sel = self.sel
    if sel == M.WALLET_KEY or sel == M.WORTH_KEY then
      local worth = sel == M.WORTH_KEY
      local spec, series = A.Chart.WalletSpec(db, UI.state.char, startT, now, worth)
      chart:SetData(spec)
      nameFS:SetText(S.Color(worth and "Net worth" or "Your gold", "gold"))
      hicon.tex:SetTexture(worth and "Interface\\Icons\\INV_Misc_Gem_Variety_01" or "Interface\\Icons\\INV_Misc_Bag_08")
      local R = A.Wallet.Summary(series)
      priceFS:SetText(R and U.CoinsShort(R.last) or S.Color("no data", "dim"))
      if R and R.diff ~= 0 then
        changeFS:SetText(S.Signed(R.diff) .. (R.pct and ("  " .. S.Color(M.PctText(R.pct), R.diff > 0 and "green" or "red")) or ""))
      else
        changeFS:SetText("")
      end
      local chars = A.Wallet.Chars(db, UI.state.char)
      local lastP = series[#series]
      cell(1, "Now", R and U.CoinsShort(R.last))
      cell(2, "Change", R and S.Signed(R.diff))
      cell(3, "High", R and U.CoinsShort(R.high))
      cell(4, "Low", R and U.CoinsShort(R.low))
      if worth then
        cell(5, "Gold", lastP and U.CoinsShort(lastP.gold))
        cell(6, "Items", lastP and U.CoinsShort(lastP.items))
      else
        cell(5, "Characters", tostring(#chars))
        cell(6, "Since", series[1] and date("%m/%d", series[1].t))
      end
      modeButton:Hide(); pinButton:Hide(); tools:Hide(); statFS:SetText(""); valueFS:SetText("")
      chart.frame:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
      return
    end
    if sel == M.GOLD_KEY then
      local spec, series = A.Chart.GoldSpec(scoped(db, now), startT, now)
      chart:SetData(spec)
      nameFS:SetText(S.Color("AH Gold Gains", "gold"))
      hicon.tex:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
      local cum = series[#series] and series[#series].cum or 0
      priceFS:SetText(S.Signed(cum))
      local T = Q.Totals(db, range(), UI.state.char, now, ctx and ctx.Extra and ctx.Extra() or nil)
      changeFS:SetText(string.format("In %s   Out %s", S.Color(U.CoinsShort(T.inflow), "green"), S.Color(U.CoinsShort(T.outflow), "red")))
      cell(1, "Sold", tostring(T.soldQty))
      cell(2, "Sale rate", T.saleRate and string.format("%.0f%%", T.saleRate * 100))
      cell(3, "Posts", tostring(T.postCount))
      cell(4, "AH cut", S.Color(U.CoinsShort(T.cut), "red"))
      cell(5, "Purchases", S.Color(U.CoinsShort(T.spent), "red"))
      cell(6, "Net", S.Signed(T.net))
      modeButton:Hide(); pinButton:Hide(); tools:Hide(); statFS:SetText(""); valueFS:SetText("")
      chart.frame:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
      return
    end
    modeButton:Show(); pinButton:Show(); tools:Show()
    chart.frame:SetPoint("TOPLEFT", tools, "BOTTOMLEFT", 0, -4)
    local ind = A.Indicators.Config(settings())
    for key, b in pairs(toggles) do b:SetSelected(ind[key]) end
    modeButton:SetText(mode() == "candles" and "Candles" or "Line")
    local item = resolve(sel, self.ours or {})
    local spec, points, recs = self:ItemSpec(db, now, item, startT)
    chart:SetData(spec)
    nameFS:SetText(coloredName(item, item.displayName))
    hicon:Set(item.itemID or item.link, item.name or item.displayName)
    pinButton:SetText(M.IsPinned((M.Watchlist(settings(), db, now)), sel) and "Unpin" or "Pin")
    local cur = price(item)
    local change = M.Change(points)
    priceFS:SetText(cur and U.CoinsShort(cur) or (change and U.CoinsShort(change.last)) or S.Color("no price", "dim"))
    if change then
      local col = signedColor(change.diff)
      local diff = col and S.Color((change.diff < 0 and "-" or "+") .. U.CoinsShort(math.abs(change.diff)), col) or ""
      changeFS:SetText(diff .. "  " .. changeText(change))
    else
      changeFS:SetText("")
    end
    valueFS:SetText(valueText(M.ValueOf(sel, now, db), M.VALUE_MIN_DAYS))
    local R = M.RangeStats(points, startT, now)
    local function stat(label, v) return S.Color(label, "muted") .. " " .. (v or S.Color("-", "dim")) end
    statFS:SetText(table.concat({
      stat("High", R.high and U.CoinsShort(R.high)), stat("Low", R.low and U.CoinsShort(R.low)),
      stat("Supply", R.avgSupply and string.format("%.0f", R.avgSupply)),
      stat("Sold/day", R.soldPerDay and string.format("%.1f", R.soldPerDay)) }, "   "))
    local St = M.ItemStats(recs)
    local held
    if item.itemID and C_Item and C_Item.GetItemCount then
      local ok, n = pcall(C_Item.GetItemCount, item.itemID, true)
      if ok and n then held = tostring(n) end
    end
    cell(1, "Held", held)
    cell(2, "Avg buy", St.avgBuy and U.CoinsShort(St.avgBuy))
    cell(3, "Avg sell", St.avgSell and U.CoinsShort(St.avgSell))
    local IX = A.ItemStats.Stats(db, item, "all", now)
    local chance = IX.sellChance and (string.format("%.0f%%", IX.sellChance * 100) .. (IX.confidence and (" (" .. IX.confidence .. ")") or ""))
    if chance and IX.stop then chance = chance .. " " .. S.Color("Stop posting", "red") end
    cell(4, "Sell chance", chance)
    cell(5, "Net profit", St.hasTrades and S.Signed(St.net))
    cell(6, "Last sold", St.lastT and U.Ago(now - St.lastT))
  end

  -- ## Actions ----------------------------------------------------------------
  function mv:Select(key)
    self.sel = key
    settings().marketSel = key
    self:Refresh()
  end

  -- The Ledger page's search: the query goes into the search box (the same Market.Search that lists the
  -- results) and the best match opens on the right. No match leaves the selection as it was.
  function mv:OpenSearch(q)
    q = q or ""
    searchBox:SetText(q)
    self.query = q
    if not A.DB.ready then return end
    self:RefreshList()
    local found = M.Search(q, self.oursList, H.Keys(), function(it) return M.DisplayName(it, nameOf) end, 1)
    if found[1] then self:Select(found[1].key) end
  end

  function mv:TogglePin(key)
    local db, now = A.DB.Get(), time()
    M.TogglePin(settings(), key, db, now)
    self:Refresh()
  end

  function mv:Refresh()
    if not f:IsShown() then self.dirty = true; return end
    self.dirty = false
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    if not self.sel then
      local s = settings().marketSel
      if s then self.sel = s
      else
        local w = M.Watchlist(settings(), db, now)
        self.sel = w[1] or M.GOLD_KEY
      end
    end
    local ok, err = pcall(self.RefreshList, self)
    if ok then ok, err = pcall(self.RefreshChart, self) end
    if not ok then UI.LogOnce("market", "Market view error: " .. tostring(err)) end
  end

  -- Item names arrive asynchronously: refresh once after a burst of load events.
  local pending
  local function onItemInfo()
    if not M.waiting or pending or not f:IsShown() then return end
    pending = true
    local function go()
      pending = false
      M.waiting = false
      if f:IsShown() then mv:Refresh() end
    end
    if C_Timer and C_Timer.After then C_Timer.After(0.5, go) else go() end
  end
  A.Events.Register("ITEM_DATA_LOAD_RESULT", onItemInfo)
  A.Events.Register("GET_ITEM_INFO_RECEIVED", onItemInfo)

  -- Daily series of what is charted, as CSV.
  function mv:Export()
    if not A.DB.ready or not self.sel then return end
    local db, now = A.DB.Get(), time()
    local startT = M.StartT(range(), now)
    local lines = {}
    if self.sel == M.WALLET_KEY then
      for _, p in ipairs(A.Wallet.Series(db, UI.state.char, startT, now)) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.value, p.change }
      end
      return Q.CSV({ "Date", "Gold", "Change" }, lines)
    end
    if self.sel == M.WORTH_KEY then
      for _, p in ipairs(A.Wallet.NetWorth(db, UI.state.char, startT, now)) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.value, p.gold, p.items, p.change }
      end
      return Q.CSV({ "Date", "Net worth", "Gold", "Items and auctions", "Change" }, lines)
    end
    if self.sel == M.GOLD_KEY then
      for _, p in ipairs(M.NetSeries(scoped(db, now), startT, now, M.Day0())) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.inn, p.out, p.net, p.cum }
      end
      return Q.CSV({ "Date", "In", "Out", "Net", "Cumulative" }, lines)
    end
    local item = resolve(self.sel, self.ours or {})
    local _, points = self:ItemSpec(db, now, item, startT)
    for _, p in ipairs(points) do
      lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.low, p.high, p.available, p.soldQty, p.boughtQty, p.lostQty }
    end
    return Q.CSV({ "Date", "Low", "High", "Available", "Sold", "Bought", "Expired/cancelled" }, lines)
  end

  return mv
end

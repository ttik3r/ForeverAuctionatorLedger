-- Market page, right pane: the selected item (or the AH profit curve, your gold, net worth): header with price and
-- change, indicator toggles, price chart with volume bars and the stats footer. Reads the page state
-- (selection, item list) from MarketView; nothing here changes it except the Pin button. See docs/design.md.
local A = AHLedger
local L = A.L
local UI = A.UI
local S = UI.Skin
local C = S.C
local M = A.Market
local Q = A.Query
local U = A.Util
local R = UI.MarketRow
-- Looked up per call: AuctionatorHistory.lua may load after this file.
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local HINT = L["Not enough history \226\128\148 raise Auctionator's price history days"]
local coloredName, changeText, signedColor = R.ColoredName, R.ChangeText, R.SignedColor
local WIDE = 470 -- from this width the footer is one row of six cells, else two rows of three

function UI.CreateMarketDetail(parent, mv)
  local det = {}
  local right = CreateFrame("Frame", nil, parent)
  det.frame = right
  local function settings() return UI.Settings() end
  local function range() return UI.Range() end
  local function mode() return settings().marketMode == "candles" and "candles" or "line" end
  local function scoped(db, now) return Q.Scoped(db, UI.state.char, now, mv.Extra()) end
  local function nameOf(id) return M.NameOf(id) end
  local resolve = M.Resolve
  local function price(item)
    return H.HomePrice(item.itemID and item.kind == "item" and item.itemID or nil, item.key)
  end

  local head = S.Panel(right)
  head:SetPoint("TOPLEFT", right, "TOPLEFT", 0, 0)
  head:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, 0)
  head:SetHeight(96)
  det.head = head
  -- Line height of a font object at the current text size.
  local function lineH(key) local _, size = S.Fonts[key]:GetFont(); return math.ceil(size or 12) + 4 end
  local hicon = S.Icon(head, 34)
  hicon:SetPoint("LEFT", head, "LEFT", 10, 0)
  local nameFS = S.Text(head, S.FONT_TITLE)
  nameFS:SetWordWrap(true) -- a long item name takes a second line; layoutHead makes the header as tall as it is
  nameFS:SetMaxLines(2)
  local priceFS = S.Text(head, S.FONT_BIG)
  local changeFS = S.Text(head, S.FONT)
  det.nameFS, det.priceFS = nameFS, priceFS
  changeFS:SetPoint("LEFT", priceFS, "RIGHT", 14, 0)
  -- Market value line: 14-day median of daily closes, volatility and typical daily volume.
  local valueFS = S.Text(head, S.FONT_SMALL, "LEFT")
  valueFS:SetJustifyH("LEFT")
  valueFS:SetWordWrap(true) -- a narrow pane or a big text size wraps it; layoutHead makes the header as tall as it is
  -- Range stats on the bottom line of the header: High, Low, Avg supply, Sold/day.
  local statFS = S.Text(head, S.FONT_SMALL, "LEFT")
  statFS:SetJustifyH("LEFT")
  statFS:SetWordWrap(true) -- like the value line: a narrow pane or a big text size wraps it

  local modeButton = S.FitWidth(S.Button(head, L["Line"], 76, 22, function()
    settings().marketMode = mode() == "line" and "candles" or "line"
    mv:Refresh()
  end), 76)
  modeButton:SetPoint("TOPRIGHT", head, "TOPRIGHT", -10, -8)
  local pinButton = S.FitWidth(S.Button(head, L["Pin"], 56, 22, function()
    if mv.sel and not M.IsSpecialKey(mv.sel) then mv:TogglePin(mv.sel) end
  end), 56)
  pinButton:SetPoint("RIGHT", modeButton, "LEFT", -4, 0)
  det.modeButton, det.pinButton = modeButton, pinButton
  -- Name, price, market value and range stats stack by their font heights, so a bigger text size grows the head.
  local function layoutHead()
    local y = 8
    nameFS:ClearAllPoints()
    nameFS:SetPoint("TOPLEFT", head, "TOPLEFT", 54, -y)
    nameFS:SetPoint("RIGHT", pinButton, "LEFT", -8, 0)
    y = y + math.max(lineH("title"), math.ceil(nameFS:GetStringHeight() or 0) + 4)
    priceFS:ClearAllPoints(); priceFS:SetPoint("TOPLEFT", head, "TOPLEFT", 54, -y)
    y = y + lineH("big")
    valueFS:ClearAllPoints()
    valueFS:SetPoint("TOPLEFT", head, "TOPLEFT", 54, -y); valueFS:SetPoint("RIGHT", head, "RIGHT", -10, 0)
    y = y + math.max(lineH("small"), math.ceil(valueFS:GetStringHeight() or 0) + 4)
    statFS:ClearAllPoints()
    statFS:SetPoint("TOPLEFT", head, "TOPLEFT", 54, -y); statFS:SetPoint("RIGHT", head, "RIGHT", -10, 0)
    head:SetHeight(math.max(96, y + math.max(lineH("small"), math.ceil(statFS:GetStringHeight() or 0) + 4) + 6))
  end
  layoutHead()
  S.OnRelayout(layoutHead)
  -- A wallet, net worth or gold view's title, fitted to the name's width (nil for an item, whose name wraps).
  local fitTitle
  local function setTitle(title)
    fitTitle = title
    UI.FitRangeHeader(nameFS, nameFS:GetWidth(), title, range())
  end
  -- A resize of the pane (the window's grip) refits the title and restacks the wrapped lines; layoutHead sets only
  -- the height, so a width that did not change stops there.
  local headW
  head:SetScript("OnSizeChanged", function(_, w)
    w = math.floor((w or 0) + 0.5)
    if w == headW or w <= 0 then return end
    headW = w
    if fitTitle then setTitle(fitTitle) end
    layoutHead()
  end)

  -- Stats strip: six label / value pairs, one row, or two rows of three in a narrow pane.
  local footer = S.Panel(right)
  footer:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 0, 0)
  footer:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  footer:SetHeight(46)
  det.footer = footer
  local cells = {}
  for i = 1, 6 do
    cells[i] = { label = S.Label(footer, ""), value = S.Text(footer, S.FONT) }
    cells[i].value:SetWordWrap(true) -- a long value (a sell chance with its stop flag) takes a second line
  end
  -- The special views name the range once in their title; item stats sit alongside current and all-time values.
  local shortStats = { [L["Avg buy"]] = L["BUY"], [L["Avg sell"]] = L["SELL"], [L["Net profit"]] = L["NET"], [L["Last sold"]] = L["SOLD"] }
  local shortCaptions = { [L["Sell chance"]] = L["CHANCE"], [L["Sale rate"]] = L["RATE"] } -- when the whole caption is wider than its cell
  local function fitCellLabel(c)
    if not c.caption then return end
    local short = not M.IsSpecialKey(mv.sel) and shortStats[c.caption]
    if short then
      UI.FitRangeHeader(c.label, c.label:GetWidth(), c.caption:upper(), range(), short)
    else
      c.label:SetText(c.caption:upper())
      local alt = shortCaptions[c.caption]
      if alt and c.label:GetUnboundedStringWidth() > c.label:GetWidth() then c.label:SetText(alt) end
    end
  end
  local function layoutFooter()
    local w = footer:GetWidth() or 0
    if w <= 0 then return end
    -- six across when the pane is wide and every value fits on one line, else two rows of three
    local per = w >= WIDE and 6 or 3
    if per == 6 then
      local room = math.floor((w - 12) / 6) - 6
      for _, c in ipairs(cells) do
        if c.value:GetUnboundedStringWidth() > room then per = 3; break end
      end
    end
    local rowsN = 6 / per
    local cw = math.floor((w - 12) / per)
    local labelH = lineH("label")
    local valueH = lineH("base")
    for _, c in ipairs(cells) do valueH = math.max(valueH, math.ceil(c.value:GetStringHeight() or 0) + 4) end
    local rowH = math.max(S.RowH(37), labelH + valueH + 6)
    local h = rowsN * rowH + 9
    if math.abs((footer:GetHeight() or 0) - h) > 0.5 then footer:SetHeight(h) end
    for i, c in ipairs(cells) do
      local col, row = (i - 1) % per, math.floor((i - 1) / per)
      local x, y = 12 + col * cw, 9 + row * rowH
      c.label:ClearAllPoints(); c.label:SetPoint("TOPLEFT", footer, "TOPLEFT", x, -y); c.label:SetWidth(cw - 6)
      c.value:ClearAllPoints(); c.value:SetPoint("TOPLEFT", footer, "TOPLEFT", x, -(y + labelH)); c.value:SetWidth(cw - 6)
      fitCellLabel(c)
    end
  end
  footer:SetScript("OnSizeChanged", layoutFooter)
  S.OnRelayout(layoutFooter)

  -- Indicator toggles above the chart (item charts only). Buttons size to their labels and wrap onto a
  -- second line when the pane is narrow.
  local tools = CreateFrame("Frame", nil, right)
  tools:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6)
  tools:SetPoint("TOPRIGHT", head, "BOTTOMRIGHT", 0, -6)
  tools:SetHeight(22)
  local toggles, toggleKeys, toolOrder = {}, {}, {}
  for _, t in ipairs(A.Indicators.TOGGLES) do toggleKeys[#toggleKeys + 1] = t.key end
  for _, t in ipairs(A.Indicators.TOGGLES) do
    local b = S.FitWidth(S.Button(tools, t.label, t.key == "ref" and 84 or 64, 22, function()
      S.ChipClick(toggleKeys, A.Indicators.Config(settings()), toggles, t.key)
      det:Refresh()
    end), t.key == "ref" and 84 or 64)
    b:HookScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText(t.tip, 1, 1, 1, 1, true)
      if t.days and self.haveDays and self.haveDays < t.days then
        GameTooltip:AddLine(L["Needs %d days of prices; this item has %d, so nothing is drawn yet."]:format( t.days, self.haveDays), 1, 0.4, 0.4, true)
      end
      S.ChipHelp(GameTooltip, L["line"])
      GameTooltip:Show()
    end)
    b:HookScript("OnLeave", function() GameTooltip:Hide() end)
    toggles[t.key] = b
    toolOrder[#toolOrder + 1] = b
  end
  det.toggles = toggles
  local chart = A.Chart.Create(right)
  det.chart = chart
  local toolsOn = true
  local function anchorChart(withTools)
    toolsOn = withTools
    chart.frame:ClearAllPoints()
    if withTools then chart.frame:SetPoint("TOPLEFT", tools, "BOTTOMLEFT", 0, -4)
    else chart.frame:SetPoint("TOPLEFT", head, "BOTTOMLEFT", 0, -6) end
    chart.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 6)
  end
  local function layoutTools()
    local w = tools:GetWidth() or 0
    if w <= 0 then w = math.huge end
    local x, y, rowTall = 0, 0, 22
    for _, b in ipairs(toolOrder) do
      local bw = b:GetWidth()
      if x > 0 and x + bw > w then x = 0; y = y + rowTall + 4 end
      b:ClearAllPoints()
      b:SetPoint("TOPLEFT", tools, "TOPLEFT", x, -y)
      x = x + bw + 4
    end
    local h = y + rowTall
    if math.abs((tools:GetHeight() or 0) - h) > 0.5 then tools:SetHeight(h) end
  end
  tools:SetScript("OnSizeChanged", layoutTools)
  S.OnTextSize(layoutTools)
  layoutTools()
  anchorChart(true)

  -- ## Data -------------------------------------------------------------------
  local function dayText(day) return date("%m/%d", M.DayStart(day)) end

  local function salesLines(tip, label, list, r, g, b)
    for _, s in ipairs(list) do
      tip:AddLine(string.format("%s %dx @ %s", label, s.qty, U.Coins(s.unit, true)), r, g, b)
    end
  end

  -- Chart spec for an item.
  function det:ItemSpec(db, now, item, startT)
    local base = M.DisplayName({ itemID = item.itemID, name = item.name, kind = "item" }, nameOf)
    local rangeRecs = M.ItemRecords(db, item, startT, base, UI.state.char, mv.Extra())
    local day0 = M.Day0()
    local rangePoints, priced = M.Series(H.History(item.key), rangeRecs, startT, day0, (db.candles or {})[item.key],
      (db.weeks or {})[item.key])
    local points, recs, note = rangePoints, rangeRecs, nil
    if priced < 2 then
      -- A range with under two priced days (Today, say) draws no line. When the item's history has more, the chart
      -- widens to the last 7 days, or to all of it, and says so; the header and footer keep following the range
      -- (FAL-396).
      local function series(from)
        recs = M.ItemRecords(db, item, from, base, UI.state.char, mv.Extra())
        points, priced = M.Series(H.History(item.key), recs, from, day0, (db.candles or {})[item.key], (db.weeks or {})[item.key])
      end
      series(now - 7 * 86400)
      local span = L["Showing the last 7 days: %s has under 2 priced days"]
      if priced < 2 then
        series(nil)
        span = L["Showing all history: %s has under 2 priced days"]
      end
      if priced >= 2 then
        local label = range()
        for _, r in ipairs(M.RANGES) do if r.key == label then label = r.label end end
        note = span:format(label)
      else
        points, recs, priced = rangePoints, rangeRecs, 0 -- the whole history has under two days: the Auctionator hint
      end
    end
    local phaseMarks = A.Phases.All(settings(), now)
    local spec = { points = points, formatX = dayText, tooltip = function(p, tip)
      tip:AddLine(date("%Y-%m-%d", p.t), 1, 1, 1)
      if p.low then
        tip:AddLine(L["Low: %s"]:format(U.Coins(p.low, true)), 1, 0.82, 0)
        tip:AddLine(L["High: %s"]:format(U.Coins(p.high or p.low, true)), 1, 0.82, 0)
      end
      if p.open then
        tip:AddLine(L["Open: %s   Close: %s"]:format(U.Coins(p.open, true), U.Coins(p.close, true)), 1, 0.82, 0)
      end
      if p.weekly then tip:AddLine(L["Week of %s (rolled up)"]:format(dayText(p.day)), 0.8, 0.8, 0.8) end
      if p.samples then tip:AddLine(L["Samples: %s"]:format(p.samples), 0.8, 0.8, 0.8) end
      if p.available then tip:AddLine(L["Available: %s"]:format(p.available), 0.8, 0.8, 0.8) end
      salesLines(tip, L["Sold"], p.sells, 1, 0.3, 0.3)
      salesLines(tip, L["Bought"], p.buys, 0.3, 1, 0.3)
      if p.lostQty > 0 then tip:AddLine(L["Expired/cancelled: %s"]:format(p.lostQty), 0.6, 0.6, 0.6) end
      for _, m in ipairs(phaseMarks) do
        if M.DayOf(m.t, day0) == p.day then tip:AddLine(L["Phase: %s"]:format(m.label), 1, 0.5, 0.1) end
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
      spec.message = H.Available() and HINT or L["Auctionator price history is not available"]
      if H.Available() then
        local days = H.HistoryDays()
        if days then spec.message = spec.message .. " " .. L["(now %s)"]:format(days) end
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
      for _, b in pairs(det.toggles or {}) do b.haveDays = #vals end -- for the "needs N days" tooltip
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
        local hist = M.ItemStats(M.ItemRecords(db, item, nil, base, UI.state.char, mv.Extra())).avgSell
        if hist then refs[#refs + 1] = { label = L["Hist"], v = hist, key = "green" }; extend(hist) end
        local okV, mv14 = pcall(M.ValueOf, item.key)
        local mkt = okV and mv14 and mv14.value or price(item) -- market value (14-day median)
        if mkt then refs[#refs + 1] = { label = L["Mkt"], v = mkt, key = "gold" }; extend(mkt) end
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
        format = U.CoinsUnit, pts = pp, markers = markers,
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
          labels = { tostring(maxAvail), "0" }, title = latest and L["Supply: %s"]:format(latest) or nil }
      end
    end
    spec.note = note
    return spec, rangePoints, rangeRecs
  end

  local function valueText(v, minDays)
    if not v or not v.value then return S.Color(L["Market value"], "muted") .. " " .. S.Color(L["not enough price data"], "dim") end
    local parts = { S.Color(L["Market value"], "muted") .. " " .. S.Color(U.CoinsShort(v.value), "gold")
      .. (v.source == "median" and "" or S.Color(L[" (current price, %d/%d days of history)"]:format( v.days, minDays), "dim")) }
    if v.volatility then
      local word, col = M.VolatilityLabel(v.volatility)
      parts[#parts + 1] = S.Color(L["Volatility"], "muted") .. " " .. S.Color(string.format("%.0f%% %s", v.volatility, word), col)
    end
    if v.volume then parts[#parts + 1] = S.Color(L["Volume"], "muted") .. " " .. L["%.0f/day"]:format(v.volume) end
    return table.concat(parts, "   ")
  end

  local function cell(i, label, value)
    local c = cells[i]
    c.caption = label
    fitCellLabel(c)
    c.value:SetText(value or S.Color("-", "dim"))
    if i == #cells then layoutFooter() end -- the last value is in: the row is as tall as the longest
  end

  function det:Refresh()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local startT = M.StartT(range(), now)
    local sel = mv.sel
    if sel == M.WALLET_KEY or sel == M.WORTH_KEY then
      local worth = sel == M.WORTH_KEY
      local spec, series = A.Chart.WalletSpec(db, UI.state.char, startT, now, worth)
      chart:SetData(spec)
      setTitle(S.Color(worth and L["Net worth"] or L["Your gold"], "gold"))
      hicon.tex:SetTexture(worth and "Interface\\Icons\\INV_Misc_Gem_Variety_01" or "Interface\\Icons\\INV_Misc_Bag_08")
      local R = A.Wallet.Summary(series)
      priceFS:SetText(R and U.CoinsShort(R.last) or S.Color(L["no data"], "dim"))
      if R and R.diff ~= 0 then
        changeFS:SetText(S.Signed(R.diff) .. (R.pct and ("  " .. S.Color(M.PctText(R.pct), R.diff > 0 and "green" or "red")) or ""))
      else
        changeFS:SetText("")
      end
      local chars = A.Wallet.Chars(db, UI.state.char)
      local lastP = series[#series]
      cell(1, L["Now"], R and U.CoinsShort(R.last))
      cell(2, L["Change"], R and S.Signed(R.diff))
      cell(3, L["High"], R and U.CoinsShort(R.high))
      cell(4, L["Low"], R and U.CoinsShort(R.low))
      if worth then
        cell(5, L["Gold"], lastP and U.CoinsShort(lastP.gold))
        local mailLine = lastP and (lastP.mail or 0) > 0 and ("\n" .. L["Mailbox: %s"]:format(U.CoinsShort(lastP.mail))) or ""
        cell(6, L["Items"], lastP and (U.CoinsShort(lastP.items) .. mailLine))
      else
        cell(5, L["Characters"], tostring(#chars))
        cell(6, L["Since"], series[1] and date("%m/%d", series[1].t))
      end
      modeButton:Hide(); pinButton:Hide(); tools:Hide(); statFS:SetText(""); valueFS:SetText(""); layoutHead()
      anchorChart(false)
      return
    end
    if sel == M.GOLD_KEY then
      local spec, series = A.Chart.GoldSpec(scoped(db, now), startT, now)
      chart:SetData(spec)
      setTitle(S.Color(L["AH Gold Gains"], "gold"))
      hicon.tex:SetTexture("Interface\\Icons\\INV_Misc_Coin_01")
      local cum = series[#series] and series[#series].cum or 0
      priceFS:SetText(S.Signed(cum))
      local T = Q.Totals(db, range(), UI.state.char, now, mv.Extra())
      changeFS:SetText(L["In %s   Out %s"]:format( S.Color(U.CoinsShort(T.inflow), "green"), S.Color(U.CoinsShort(T.outflow), "red")))
      cell(1, L["Sold"], tostring(T.soldQty))
      cell(2, L["Sale rate"], T.saleRate and string.format("%.0f%%", T.saleRate * 100))
      cell(3, L["Posts"], tostring(T.postCount))
      cell(4, L["AH cut"], S.Color(U.CoinsShort(T.cut), "red"))
      cell(5, L["Purchases"], S.Color(U.CoinsShort(T.spent), "red"))
      cell(6, L["Net"], S.Signed(T.net))
      modeButton:Hide(); pinButton:Hide(); tools:Hide(); statFS:SetText(""); valueFS:SetText(""); layoutHead()
      anchorChart(false)
      return
    end
    modeButton:Show(); pinButton:Show(); tools:Show()
    anchorChart(true)
    local ind = A.Indicators.Config(settings())
    for key, b in pairs(toggles) do b:SetSelected(ind[key]) end
    modeButton:SetLabel(mode() == "candles" and L["Candles"] or L["Line"])
    local item = resolve(sel, mv.ours or {})
    local spec, points, recs = self:ItemSpec(db, now, item, startT)
    chart:SetData(spec)
    fitTitle = nil
    nameFS:SetText(coloredName(item, item.displayName))
    hicon:Set(item.itemID or item.link, item.name or item.displayName)
    pinButton:SetLabel(M.IsPinned((M.Watchlist(settings(), db, now)), sel) and L["Unpin"] or L["Pin"])
    local cur = price(item)
    local change = M.Change(points)
    priceFS:SetText(cur and U.CoinsShort(cur) or (change and U.CoinsShort(change.last)) or S.Color(L["no price"], "dim"))
    if change then
      local col = signedColor(change.diff)
      local diff = col and S.Color((change.diff < 0 and "-" or "+") .. U.CoinsShort(math.abs(change.diff)), col) or ""
      changeFS:SetText(S.Color(UI.ShortRangeName(range()) .. ":", "muted") .. "  " .. diff .. "  " .. changeText(change))
    else
      changeFS:SetText("")
    end
    valueFS:SetText(valueText(M.ValueOf(sel, now, db), M.VALUE_MIN_DAYS))
    local R = M.RangeStats(points, startT, now)
    local function stat(label, v) return S.Color(label, "muted") .. " " .. (v or S.Color("-", "dim")) end
    statFS:SetText(S.Color(UI.ShortRangeName(range()) .. ":", "gold") .. "   " .. table.concat({
      stat(L["High"], R.high and U.CoinsShort(R.high)), stat(L["Low"], R.low and U.CoinsShort(R.low)),
      stat(L["Supply"], R.avgSupply and string.format("%.0f", R.avgSupply)),
      stat(L["Sold/day"], R.soldPerDay and string.format("%.1f", R.soldPerDay)) }, "   "))
    layoutHead()
    local St = M.ItemStats(recs)
    local held
    if item.itemID and C_Item and C_Item.GetItemCount then
      local ok, n = pcall(C_Item.GetItemCount, item.itemID, true)
      if ok and n then held = tostring(n) end
    end
    cell(1, L["Held"], held)
    cell(2, L["Avg buy"], St.avgBuy and U.CoinsShort(St.avgBuy))
    cell(3, L["Avg sell"], St.avgSell and U.CoinsShort(St.avgSell))
    local IX = A.ItemStats.Stats(db, item, "all", now)
    local ex = IX.exposure
    local chance = (ex.confidence ~= "inferred" or ex.scanOnly) and (L["%.0f%% in %dh"]:format(IX.sellChance * 100, ex.horizon)
      .. (IX.confidence and (" (" .. U.ConfText(IX.confidence) .. ")") or "")) or nil
    -- a no-break space keeps the flag on one line
    if chance and IX.stop then chance = chance .. " " .. S.Color(L["Stop\194\160posting"], "red") end
    -- the sell speed from Auctionator's scans (Recorder/ScanDiff), when the item has any stored
    if ex.speed then
      local speed = S.Color(L["Speed"], "muted") .. " " .. A.ScanDiff.Text(ex.speed, true)
      chance = chance and (chance .. " " .. speed) or speed
    end
    cell(4, L["Sell chance"], chance)
    cell(5, L["Net profit"], St.hasTrades and S.Signed(St.net))
    cell(6, L["Last sold"], St.lastT and U.Ago(now - St.lastT))
  end

  function det:Export()
    if not A.DB.ready or not mv.sel then return end
    local db, now = A.DB.Get(), time()
    local startT = M.StartT(range(), now)
    local lines = {}
    if mv.sel == M.WALLET_KEY then
      for _, p in ipairs(A.Wallet.Series(db, UI.state.char, startT, now)) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.value, p.change }
      end
      return Q.CSV({ "Date", "Gold", "Change" }, lines)
    end
    if mv.sel == M.WORTH_KEY then
      for _, p in ipairs(A.Wallet.NetWorth(db, UI.state.char, startT, now)) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.value, p.gold, p.items, p.change, p.mail }
      end
      return Q.CSV({ "Date", "Net worth", "Gold", "Items and auctions", "Change", "Mailbox" }, lines)
    end
    if mv.sel == M.GOLD_KEY then
      local step = M.CurveStep(startT, now) -- the same buckets as the chart (Chart.GoldSpec)
      for _, p in ipairs(M.NetSeries(scoped(db, now), startT, now, M.Day0(), nil, step)) do
        lines[#lines + 1] = { M.CurveDate(p.t, step), p.inn, p.out, p.net, p.cum }
      end
      return Q.CSV({ "Date", "In", "Out", "Net", "Cumulative" }, lines)
    end
    local item = resolve(mv.sel, mv.ours or {})
    local _, points = self:ItemSpec(db, now, item, startT)
    for _, p in ipairs(points) do
      lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.low, p.high, p.available, p.soldQty, p.boughtQty, p.lostQty }
    end
    return Q.CSV({ "Date", "Low", "High", "Available", "Sold", "Bought", "Expired/cancelled" }, lines)
  end

  return det
end

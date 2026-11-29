-- Market tab: watchlist with search on the left; header, price chart, volume (or
-- daily net) bars and footer stats on the right. See docs/design.md, "Market view".
local A = AHLedger
local UI = A.UI
local M = A.Market
local Q = A.Query
local U = A.Util
-- Looked up per call: AuctionatorHistory.lua may load after this file.
local H = setmetatable({}, { __index = function(_, k) return A.History[k] end })

local LEFT_W = 250
local ROW_H = 22
local SEARCH_LIMIT = 50
local NAME_REQUEST_BUDGET = 150
local HINT = "Not enough history \226\128\148 raise Auctionator's price history days"

local function qualityColor(item)
  local id = item.itemID
  if id and C_Item and C_Item.GetItemQualityByID then
    local ok, q = pcall(C_Item.GetItemQualityByID, id)
    local c = ok and q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    local hex = c and c.hex
    if hex then return hex:sub(1, 2) == "|c" and hex or ("|c" .. hex) end
  end
  local fromLink = item.link and item.link:match("^(|c%x%x%x%x%x%x%x%x)")
  return fromLink or "|cffffffff"
end

local function coloredName(item, name)
  return qualityColor(item) .. (name or item.key) .. "|r"
end

local function signedColor(v)
  if not v or v == 0 then return nil end
  return v > 0 and "green" or "red"
end

local function changeText(change)
  if not change then return "|cff8c8c8c-|r" end
  local col = signedColor(change.diff)
  local pct = M.PctText(change.pct)
  if not col then return "|cff8c8c8c0%|r" end
  local c = U.COLORS[col]
  return "|c" .. c .. pct .. "|r"
end

local function star(parent)
  local t = parent:CreateTexture(nil, "OVERLAY")
  t:SetSize(12, 12)
  local ok
  if C_Texture and C_Texture.GetAtlasInfo then
    for _, atlas in ipairs({ "auctionhouse-icon-favorite", "PetJournal-FavoritesIcon" }) do
      if C_Texture.GetAtlasInfo(atlas) then ok = pcall(t.SetAtlas, t, atlas); if ok then break end end
    end
  end
  if not ok then t:SetColorTexture(1, 0.82, 0, 1); t:SetSize(6, 6) end
  return t
end

function UI.CreateMarketView(parent, opts)
  opts = opts or {}
  local mv = { dirty = true, query = "" }
  local f = CreateFrame("Frame", nil, parent)
  mv.frame = f

  local function settings() return UI.Settings() end
  local function range() return settings().marketRange or "30d" end
  local function mode() return settings().marketMode == "candles" and "candles" or "line" end

  -- ## Left: search + watchlist ----------------------------------------------
  local left = CreateFrame("Frame", nil, f)
  left:SetPoint("TOPLEFT", f, "TOPLEFT", 0, 0)
  left:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 0, 0)
  left:SetWidth(LEFT_W)
  local okInset, inset = pcall(CreateFrame, "Frame", nil, left, "InsetFrameTemplate")
  if okInset and inset then inset:SetAllPoints(left)
  else local bg = left:CreateTexture(nil, "BACKGROUND"); bg:SetAllPoints(); bg:SetColorTexture(0, 0, 0, 0.45) end

  local okS, search = pcall(CreateFrame, "EditBox", nil, left, "SearchBoxTemplate")
  if not okS then search = CreateFrame("EditBox", nil, left, "InputBoxTemplate") end
  search:SetPoint("TOPLEFT", left, "TOPLEFT", 10, -6)
  search:SetPoint("TOPRIGHT", left, "TOPRIGHT", -6, -6)
  search:SetHeight(22)
  search:SetAutoFocus(false)
  search:SetMaxLetters(48)
  if search.Instructions then search.Instructions:SetText("Search items") end
  search:HookScript("OnTextChanged", function(self)
    local t = self:GetText() or ""
    if t ~= mv.query then mv.query = t; mv:RefreshList() end
  end)

  local content = CreateFrame("Frame", nil, left)
  content:SetPoint("TOPLEFT", left, "TOPLEFT", 4, -32)
  content:SetPoint("BOTTOMRIGHT", left, "BOTTOMRIGHT", -22, 4)
  local scrollBox = CreateFrame("Frame", nil, content, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, left, "MinimalScrollBar")
  scrollBox:SetAllPoints(content)
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 6, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 6, 2)
  local view = CreateScrollBoxListLinearView()
  view:SetElementExtent(ROW_H)

  local function initRow(row, data)
    if not row.name then
      row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
      row.stripe = row:CreateTexture(nil, "BACKGROUND")
      row.stripe:SetAllPoints(); row.stripe:SetColorTexture(1, 1, 1, 0.05)
      row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
      row.sel:SetAllPoints(); row.sel:SetColorTexture(1, 0.82, 0, 0.18)
      row:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
      local hl = row:GetHighlightTexture()
      if hl then hl:SetVertexColor(1, 1, 1, 0.12) end
      row.star = star(row)
      row.star:SetPoint("LEFT", row, "LEFT", 4, 0)
      row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.name:SetPoint("LEFT", row, "LEFT", 20, 0)
      row.name:SetJustifyH("LEFT"); row.name:SetWordWrap(false)
      row.pct = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.pct:SetPoint("RIGHT", row, "RIGHT", -4, 0)
      row.pct:SetWidth(46); row.pct:SetJustifyH("RIGHT")
      row.price = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      row.price:SetPoint("RIGHT", row.pct, "LEFT", -4, 0)
      row.price:SetWidth(70); row.price:SetJustifyH("RIGHT"); row.price:SetWordWrap(false)
      row.name:SetPoint("RIGHT", row.price, "LEFT", -4, 0)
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
        GameTooltip:AddLine(d.pinned and "Right-click: unpin" or "Right-click: pin to watchlist", 0.7, 0.7, 0.7)
        GameTooltip:Show()
      end)
      row:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    end
    row.data = data
    row.stripe:SetShown((data._i or 0) % 2 == 1 and data.kind ~= "header")
    row.sel:SetShown(data.kind ~= "header" and data.key == mv.sel)
    row.star:SetShown(data.kind == "item" and data.pinned == true)
    if data.kind == "header" then
      row.name:SetText("|cffffd100" .. data.text .. "|r")
      row.price:SetText(""); row.pct:SetText("")
    elseif data.kind == "gold" then
      row.name:SetText("|cffffd100Your AH gold|r")
      local v = data.price
      row.price:SetText(v and ("|c" .. U.COLORS[v < 0 and "red" or "green"] .. U.CoinsShort(v) .. "|r") or "")
      row.pct:SetText("")
    else
      row.name:SetText(coloredName(data, data.displayName))
      row.price:SetText(data.price and U.CoinsShort(data.price) or "|cff8c8c8c-|r")
      row.pct:SetText(changeText(data.change))
    end
  end
  view:SetElementInitializer("AHLedgerRowTemplate", initRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, view)

  -- ## Right: header, chart, footer ------------------------------------------
  local right = CreateFrame("Frame", nil, f)
  right:SetPoint("TOPLEFT", left, "TOPRIGHT", 8, 0)
  right:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 0)

  local nameFS = right:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  nameFS:SetPoint("TOPLEFT", right, "TOPLEFT", 4, -2)
  nameFS:SetJustifyH("LEFT"); nameFS:SetWordWrap(false)
  local priceFS = right:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
  priceFS:SetPoint("TOPLEFT", nameFS, "BOTTOMLEFT", 0, -4)
  priceFS:SetJustifyH("LEFT")
  local changeFS = right:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  changeFS:SetPoint("LEFT", priceFS, "RIGHT", 14, 0)
  changeFS:SetJustifyH("LEFT")

  local function button(text, w)
    local b = CreateFrame("Button", nil, right, "UIPanelButtonTemplate")
    b:SetSize(w, 22); b:SetText(text)
    return b
  end
  -- Range buttons, right-aligned: 7d 30d 90d All
  mv.rangeButtons = {}
  local prev
  for i = #M.RANGES, 1, -1 do
    local r = M.RANGES[i]
    local b = button(r.label, 42)
    if prev then b:SetPoint("RIGHT", prev, "LEFT", -2, 0) else b:SetPoint("TOPRIGHT", right, "TOPRIGHT", 0, -2) end
    b:SetScript("OnClick", function() settings().marketRange = r.key; mv:Refresh() end)
    mv.rangeButtons[r.key] = b
    prev = b
  end
  local modeButton = button("Line", 66)
  modeButton:SetPoint("RIGHT", prev, "LEFT", -10, 0)
  modeButton:SetScript("OnClick", function()
    settings().marketMode = mode() == "line" and "candles" or "line"
    mv:Refresh()
  end)
  local pinButton = button("Pin", 50)
  pinButton:SetPoint("RIGHT", modeButton, "LEFT", -4, 0)
  pinButton:SetScript("OnClick", function() if mv.sel and mv.sel ~= M.GOLD_KEY then mv:TogglePin(mv.sel) end end)
  nameFS:SetPoint("RIGHT", pinButton, "LEFT", -8, 0)

  local footer = CreateFrame("Frame", nil, right)
  footer:SetPoint("BOTTOMLEFT", right, "BOTTOMLEFT", 0, 0)
  footer:SetPoint("BOTTOMRIGHT", right, "BOTTOMRIGHT", 0, 0)
  footer:SetHeight(36)
  local cells = {}
  for i = 1, 6 do
    local fs = footer:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT"); fs:SetWordWrap(false)
    cells[i] = fs
  end
  local function layoutFooter()
    local w = footer:GetWidth() or 0
    if w <= 0 then return end
    local cw = math.floor((w - 8) / 3)
    for i, fs in ipairs(cells) do
      local col, row = (i - 1) % 3, math.floor((i - 1) / 3)
      fs:ClearAllPoints()
      fs:SetPoint("TOPLEFT", footer, "TOPLEFT", 6 + col * cw, -2 - row * 16)
      fs:SetWidth(cw - 6)
    end
  end
  footer:SetScript("OnSizeChanged", layoutFooter)

  local chart = A.Chart.Create(right)
  chart.frame:SetPoint("TOPLEFT", right, "TOPLEFT", 0, -56)
  chart.frame:SetPoint("BOTTOMRIGHT", footer, "TOPRIGHT", 0, 2)
  mv.chart = chart

  -- ## Data -------------------------------------------------------------------
  local function nameOf(id) return M.NameOf(id) end

  local function resolve(key, ours)
    local item = ours[key]
    if item then
      local copy = {}
      for k, v in pairs(item) do copy[k] = v end
      item = copy
    else
      item = M.ParseKey(key)
    end
    if item.kind ~= "item" and item.kind ~= "name" and ours[key] == nil then
      -- gear or pet key: borrow our record's name for the base item when we have one
      local base = item.itemID and ours[tostring(item.itemID)]
      if base then item.link = base.link end
    end
    item.displayName = M.DisplayName(item, nameOf)
    if not item.displayName and item.itemID then M.RequestName(item.itemID) end
    return item
  end

  local function price(item)
    return (item.itemID and item.kind == "item" and H.Current(item.itemID)) or H.PriceByKey(item.key)
  end

  local function rowFor(item, startT, pinnedSet)
    local hist = H.History(item.key)
    local change = M.HistoryChange(hist, startT)
    local d = item
    local p = price(item)  -- needs the original kind (plain items use the id API)
    d.kind = "item"        -- list row kind
    d.change = change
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
    local gold = { kind = "gold", key = M.GOLD_KEY }
    local net = M.NetSeries(db, startT, now, M.Day0())
    gold.price = net[#net] and net[#net].cum or nil
    local rows = { gold, { kind = "header", text = "Watchlist" } }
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
    local points, priced = M.Series(H.History(item.key), recs, startT, day0, (db.candles or {})[item.key])
    local spec = { points = points, formatX = dayText, tooltip = function(p, tip)
      tip:AddLine(date("%Y-%m-%d", p.t), 1, 1, 1)
      if p.low then
        tip:AddLine("Low: " .. U.Coins(p.low, true), 1, 0.82, 0)
        tip:AddLine("High: " .. U.Coins(p.high or p.low, true), 1, 0.82, 0)
      end
      if p.open then
        tip:AddLine("Open: " .. U.Coins(p.open, true) .. "   Close: " .. U.Coins(p.close, true), 1, 0.82, 0)
      end
      if p.samples then tip:AddLine("Samples: " .. p.samples, 0.8, 0.8, 0.8) end
      if p.available then tip:AddLine("Available: " .. p.available, 0.8, 0.8, 0.8) end
      salesLines(tip, "Sold", p.sells, 1, 0.3, 0.3)
      salesLines(tip, "Bought", p.buys, 0.3, 1, 0.3)
      if p.lostQty > 0 then tip:AddLine("Expired/cancelled: " .. p.lostQty, 0.6, 0.6, 0.6) end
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
      local ymin, ymax, ticks = M.Scale(lo, hi, 4)
      local markers = {}
      for _, p in ipairs(points) do
        for _, s in ipairs(p.sells) do markers[#markers + 1] = { day = p.day, y = s.unit, kind = "sell" } end
        for _, s in ipairs(p.buys) do markers[#markers + 1] = { day = p.day, y = s.unit, kind = "buy" } end
      end
      spec.price = { mode = candles and "candles" or "line", ymin = ymin, ymax = ymax, ticks = ticks,
        format = U.CoinsShort, pts = pp, markers = markers }
    end
    return spec, points, recs
  end

  -- Chart spec for "Your AH gold".
  function mv:GoldSpec(db, now, startT)
    local series = M.NetSeries(db, startT, now, M.Day0())
    local spec = { points = series, formatX = dayText, tooltip = function(p, tip)
      tip:AddLine(date("%Y-%m-%d", p.t), 1, 1, 1)
      tip:AddLine("In: " .. U.Coins(p.inn, true), 0.3, 1, 0.3)
      tip:AddLine("Out: " .. U.Coins(p.out, true), 1, 0.3, 0.3)
      tip:AddLine("Day net: " .. U.SignedMoney(p.net), 1, 1, 1)
      tip:AddLine("Total: " .. U.SignedMoney(p.cum), 1, 0.82, 0)
    end }
    if #series == 0 then
      spec.message = "No ledger records in this range"
      return spec, series
    end
    spec.xmin, spec.xmax = series[1].day, series[#series].day
    local lo, hi, nlo, nhi
    local pp, bp = {}, {}
    for i, p in ipairs(series) do
      lo = math.min(lo or p.cum, p.cum); hi = math.max(hi or p.cum, p.cum)
      nlo = math.min(nlo or p.net, p.net); nhi = math.max(nhi or p.net, p.net)
      pp[i] = { day = p.day, lo = p.cum }
      bp[i] = { day = p.day, a = p.net }
    end
    if #series < 2 then spec.message = "Only one day of records so far" end
    local ymin, ymax, ticks = M.Scale(math.min(lo, 0), math.max(hi, 0), 4)
    spec.price = { mode = "line", ymin = ymin, ymax = ymax, ticks = ticks, format = U.CoinsShort, pts = pp }
    spec.bars = { mode = "signed", ymin = math.min(nlo, 0), ymax = math.max(nhi, 0), pts = bp,
      labels = { U.CoinsShort(math.max(nhi, 0)), U.CoinsShort(math.min(nlo, 0)) } }
    return spec, series
  end

  local function cell(i, label, value)
    cells[i]:SetText("|cffffd100" .. label .. ":|r " .. (value or "|cff8c8c8c-|r"))
  end

  function mv:RefreshChart()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local startT = M.StartT(range(), now)
    for key, b in pairs(self.rangeButtons) do
      if key == range() then b:LockHighlight() else b:UnlockHighlight() end
    end
    local sel = self.sel
    if sel == M.GOLD_KEY then
      local spec, series = self:GoldSpec(db, now, startT)
      chart:SetData(spec)
      nameFS:SetText("Your AH gold")
      local cum = series[#series] and series[#series].cum or 0
      priceFS:SetText(U.SignedMoney(cum))
      local T = Q.Totals(db, range(), nil, now, nil)
      changeFS:SetText(string.format("In %s   Out %s", U.Colored(T.inflow, "green", true), U.Colored(T.outflow, "red", true)))
      cell(1, "Sold", tostring(T.soldQty))
      cell(2, "Sale rate", T.saleRate and string.format("%.0f%%", T.saleRate * 100))
      cell(3, "Posts", tostring(T.postCount))
      cell(4, "AH cut", U.Colored(T.cut, "red", true))
      cell(5, "Purchases", U.Colored(T.spent, "red", true))
      cell(6, "Net", U.Colored(math.abs(T.net), T.net < 0 and "red" or "green", true))
      modeButton:Hide(); pinButton:Hide()
      return
    end
    modeButton:Show(); pinButton:Show()
    modeButton:SetText(mode() == "candles" and "Candles" or "Line")
    local item = resolve(sel, self.ours or {})
    local spec, points, recs = self:ItemSpec(db, now, item, startT)
    chart:SetData(spec)
    nameFS:SetText(coloredName(item, item.displayName))
    pinButton:SetText(M.IsPinned((M.Watchlist(settings(), db, now)), sel) and "Unpin" or "Pin")
    local cur = price(item)
    local change = M.Change(points)
    priceFS:SetText(cur and U.Coins(cur, true) or (change and U.Coins(change.last, true)) or "|cff8c8c8cno price|r")
    if change then
      local col = signedColor(change.diff)
      local diff = col and U.Colored(math.abs(change.diff), col, true) or ""
      local txt = changeText(change)
      changeFS:SetText((change.diff < 0 and "-" or change.diff > 0 and "+" or "") .. diff .. "  " .. txt)
    else
      changeFS:SetText("")
    end
    local S = M.ItemStats(recs)
    local held
    if item.itemID and C_Item and C_Item.GetItemCount then
      local ok, n = pcall(C_Item.GetItemCount, item.itemID, true)
      if ok and n then held = tostring(n) end
    end
    cell(1, "Held", held)
    cell(2, "Avg buy", S.avgBuy and U.Colored(S.avgBuy, "red", true))
    cell(3, "Avg sell", S.avgSell and U.Colored(S.avgSell, "green", true))
    cell(4, "Sale rate", S.saleRate and string.format("%.0f%%", S.saleRate * 100))
    cell(5, "Net profit", S.hasTrades and U.Colored(math.abs(S.net), S.net < 0 and "red" or "green", true))
    cell(6, "Last sold", S.lastT and (U.Elapsed(now - S.lastT) .. " ago @ " .. U.Coins(S.lastUnit, true)))
  end

  -- ## Actions ----------------------------------------------------------------
  function mv:Select(key)
    self.sel = key
    settings().marketSel = key
    self:Refresh()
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

  f:SetScript("OnShow", function() mv:Refresh() end)
  A.Data.Subscribe(function() mv:Refresh() end)
  return mv
end

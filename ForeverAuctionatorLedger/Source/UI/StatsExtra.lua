-- Stats page, extra sections: Overview (dense grid of headline numbers, each cell jumps to its
-- detail section) and the detail sections Time to sell, Timing, Vs market, Fees, Categories,
-- Characters (table) and Items per day. Numbers come from StatsMore (pure Lua); every call passes the
-- page's range, character and filter arguments, so these views follow the page exactly. Data is
-- computed on demand per section and cached until the next page refresh (page.cache).
-- Colours go through S.SetColor / S.BindText with token tables, so the sections re-skin live.
-- UI.BuildStatsExtra(page, ctx, section, H) is called by StatsPage with its section factory and
-- the shared small helpers (H).
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

local GAP = 6

local function pctText(v, digits) return v and string.format("%." .. (digits or 0) .. "f%%", v * 100) or nil end

function UI.BuildStatsExtra(page, ctx, section, H)
  local tint, inn, out, dash, plural, duration, rateColor = H.tint, H.inn, H.out, H.dash, H.plural, H.duration, H.rateColor
  local textBlock = H.textBlock
  page.cache = {}

  local function args() return A.DB.Get(), UI.Range(), UI.state.char, time(), ctx.Extra() end

  -- Data of one StatsMore call, cached until page.cache is reset.
  local function data(name, ...)
    local c = page.cache
    if c[name] == nil then
      local db, range, char, now, extra = args()
      c[name] = A.StatsMore[name](db, range, char, now, extra, ...) or false
    end
    return c[name]
  end
  local function overview(st)
    local c = page.cache
    if c.Overview == nil then
      local db, range, char, now, extra = args()
      c.Overview = A.StatsMore.Overview(db, range, char, now, extra, st)
    end
    return c.Overview
  end

  local function tip(owner, title, lines)
    if not GameTooltip then return end
    GameTooltip:SetOwner(owner, "ANCHOR_RIGHT")
    GameTooltip:SetText(title)
    for _, l in ipairs(lines or {}) do
      if l ~= "" then GameTooltip:AddLine(l, 1, 1, 1, true) end
    end
    GameTooltip:Show()
  end
  local function hideTip() if GameTooltip then GameTooltip:Hide() end end

  -- A wrapped note from where the caller anchors its left to the right edge of `parent`.
  local function note(parent)
    local fs = S.Text(parent, S.FONT_DISABLE_SMALL, "LEFT")
    fs:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
    fs:SetWordWrap(true)
    return fs
  end

  -- A label-above-value cell (a Button, so it can jump to a section).
  local function newCell(parent, label, onClick)
    local b = CreateFrame("Button", nil, parent)
    b.bg = b:CreateTexture(nil, "BACKGROUND")
    b.bg:SetAllPoints()
    S.SetColor(b.bg, C.text, 0.045)
    b:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    local hl = b:GetHighlightTexture()
    if hl then S.Track(hl, function(t) t:SetVertexColor(C.hi[1], C.hi[2], C.hi[3], C.hi[4]) end) end
    b.label = S.Label(b, label, C.muted)
    b.label:SetPoint("TOPLEFT", b, "TOPLEFT", 6, -6)
    b.label:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.value = S.Text(b, S.FONT_TITLE, "LEFT", C.text)
    b.value:SetPoint("TOPLEFT", b.label, "BOTTOMLEFT", 0, -3)
    b.value:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    b.sub = S.Text(b, S.FONT_LABEL, "LEFT", C.dim)
    b.sub:SetPoint("BOTTOMLEFT", b, "BOTTOMLEFT", 6, 5)
    b.sub:SetPoint("RIGHT", b, "RIGHT", -2, 0)
    if onClick then b:SetScript("OnClick", onClick) end
    -- the sub line: the whole text, or its short form when the whole one is wider than the cell
    function b:SetSub(text, short)
      self._sub, self._short = text or "", short
      self.sub:SetText(self._sub)
      if short and (self:GetWidth() or 0) > 0 and self.sub:GetUnboundedStringWidth() > self:GetWidth() - 8 then
        self.sub:SetText(short)
      end
    end
    return b
  end

  -- Lay cells out in equal columns across `row`.
  local function layoutCells(row, cells)
    local function go()
      local w = row:GetWidth()
      if not w or w <= 0 then return end
      local n = #cells
      local cw = (w - GAP * (n - 1)) / n
      for i, c in ipairs(cells) do
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", row, "TOPLEFT", (i - 1) * (cw + GAP), 0)
        c:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", (i - 1) * (cw + GAP), 0)
        c:SetWidth(cw)
        if c.SetSub then c:SetSub(c._sub, c._short) end
      end
    end
    row:SetScript("OnSizeChanged", go)
    go()
  end

  -- ## Overview ---------------------------------------------------------------------------
  local ov = section("overview")
  local CELL_H, HEAD_H, ROW_GAP = 62, 16, 8

  local function perDay(r)
    if not r then return dash(), nil end
    return S.Signed(math.floor(r.perDay or 0)), r.name
  end
  local function hourText(h) return string.format("%02d:00", h) end
  local function cov(o)
    local c = o.timeCoverage
    return (c and c < 1) and ("  (" .. pctText(c) .. ")") or ""
  end
  local function perDayTip(key, label)
    return function(o)
      local r = o[key]
      return r and r.name or label, r and { r.costKnown and "Profit per day" or "Net per day (cost unknown)" } or nil
    end
  end

  -- cell: { label, target section, fn(o) -> value, sub, short sub; tip(o) -> title, lines }
  local rowsDef = {
    { title = "Money", cells = {
      { "Net", "money", function(o) return S.Signed(o.net), plural(o.activeDays, "active day", "active days") end },
      { "All gold net", "money", function(o) return S.Signed(o.allNet), "all sources" end },
      { "Gross", "money", function(o) return inn(o.gross), o.cut > 0 and ("cut " .. U.CoinsShort(o.cut)) or nil end },
      { "Net / day", "money", function(o) return o.avgNetPerDay and S.Signed(o.avgNetPerDay) or dash(), nil end },
      { "Biggest sale", "records", function(o)
          local b = o.biggestSale
          return b and inn(b.gross) or dash(), b and b.name or nil
        end, function(o) local b = o.biggestSale; return b and b.name or "Biggest sale", b and { b.date or "" } or nil end },
      { "Spent", "money", function(o) return out(o.spent), "purchases" end },
    } },
    { title = "Sales", cells = {
      { "Sales", "items", function(o) return tostring(o.soldCount), plural(o.soldQty, "unit", "units") end },
      { "Avg sale", "items", function(o) return o.avgSale and inn(o.avgSale) or dash(), o.avgUnit and (U.CoinsShort(o.avgUnit) .. " / unit") or nil end },
      { "Items sold", "items", function(o) return tostring(o.uniqueItemsSold), "different items" end },
      { "Sale rate", "listings", function(o)
          return o.saleRate and tint(pctText(o.saleRate), rateColor(o.saleRate)) or dash(), plural(o.posts, "post", "posts")
        end },
      { "Time to sell", "tts", function(o)
          local median = o.medianTimeToSell and ("median " .. duration(o.medianTimeToSell))
          return duration(o.avgTimeToSell), median and (median .. cov(o)) or nil, median
        end, function(o)
          return "Time to sell", { "Average " .. duration(o.avgTimeToSell), "Median " .. duration(o.medianTimeToSell),
            o.timeCoverage and ("Known for " .. pctText(o.timeCoverage) .. " of sales (sales matched to a recorded posting)") or "No sale with a known post time" }
        end },
    } },
    { title = "Fees and losses", cells = {
      { "AH cut", "fees", function(o) return out(o.cut), o.cutPct and (pctText(o.cutPct, 1) .. " of gross") or nil end },
      { "Deposits lost", "losses", function(o) return out(o.depositLost), o.depositLostPct and (pctText(o.depositLostPct, 1) .. " of gross") or nil end },
      { "Exp / canc", "losses", function(o)
          return o.expiredCount .. " / " .. o.cancelledCount, plural(o.expiredQty + o.cancelledQty, "unit", "units") .. " lost"
        end },
      { "Relists / sale", "tts", function(o)
          return o.avgRelists and string.format("%.2f", o.avgRelists) or dash(), "before a sale" .. cov(o), "before a sale"
        end },
      { "On the AH now", "listings", function(o)
          local a = o.activeListings
          return a and tostring(a.count or 0) or dash(), a and a.gold and (U.CoinsShort(a.gold) .. " listed") or nil
        end, function(o)
          local a = o.activeListings or {}
          return "On the AH now", { plural(a.qty or 0, "unit", "units") .. " in " .. plural(a.count or 0, "listing", "listings"),
            (a.soon or 0) .. " ending soon, " .. (a.overdue or 0) .. " overdue", "Open listings now, whatever the range." }
        end },
    } },
    { title = "Patterns", cells = {
      { "Best item", "perday", function(o) return perDay(o.bestItem) end, perDayTip("bestItem", "Best item per day") },
      { "Worst item", "perday", function(o) return perDay(o.worstItem) end, perDayTip("worstItem", "Worst item per day") },
      { "Post hour", "timing", function(o)
          local b = o.bestPostHour
          if b then return tint(hourText(b.index), "gold"), pctText(b.saleRate) .. " sold" end
          if o.peakSaleHour then return tint(hourText(o.peakSaleHour), "gold"), "by sales" end
          return dash(), nil
        end },
      { "Post day", "timing", function(o)
          local b = o.bestPostWeekday
          if b then return tint(b.label, "gold"), pctText(b.saleRate) .. " sold" end
          if o.peakSaleWeekday then return tint(A.Stats.WEEKDAYS[o.peakSaleWeekday], "gold"), "by sales" end
          return dash(), nil
        end },
      { "Streak", "records", function(o)
          return o.streak and o.streak > 0 and plural(o.streak, "day", "days") or dash(), "in a row"
        end },
      { "Top char", "chars", function(o)
          local c, t = o.topChar, o.topTag
          return c and c.name:match("^[^-]+") or dash(), t and ("tag " .. t.name) or (c and U.CoinsShort(c.net)) or nil
        end, function(o)
          local c, t = o.topChar, o.topTag
          local lines = {}
          if c then lines[#lines + 1] = c.name .. ": net " .. U.CoinsShort(c.net) end
          if t then lines[#lines + 1] = "Top tag " .. t.name .. ": net " .. U.CoinsShort(t.net) end
          return "Top character", lines
        end },
    } },
  }

  local FULL = { ["Time to sell"] = "Average time to sell", ["Exp / canc"] = "Expired / cancelled listings",
    ["Best item"] = "Best item per day", ["Worst item"] = "Worst item per day", ["Post hour"] = "Best hour to post",
    ["Post day"] = "Best weekday to post", ["Streak"] = "Longest sale streak", ["Top char"] = "Top character",
    ["Net / day"] = "Average net per active day", ["Relists / sale"] = "Relists per sale" }

  ov.cells, ov.heads, ov.grids = {}, {}, {}
  for ri, rd in ipairs(rowsDef) do
    local head = S.Text(ov, S.FONT_LABEL, "LEFT", C.accent)
    head:SetText(rd.title:upper())
    local row = CreateFrame("Frame", nil, ov)
    ov.heads[ri], ov.grids[ri] = head, row
    local cells = {}
    for ci, d in ipairs(rd.cells) do
      local cell = newCell(row, d[1], function() page:Select(d[2]) end)
      if ri == 4 then cell.value:SetFontObject(S.FONT_NORMAL) end
      cell.def = d
      cell:SetScript("OnEnter", function(self)
        local o = page.overview
        if not o then return end
        local title, lines
        if d[4] then title, lines = d[4](o) end
        title = title or FULL[d[1]]
        if not title then return end -- the label says it all: no tooltip
        tip(self, title, lines)
      end)
      cell:SetScript("OnLeave", hideTip)
      cells[ci] = cell
      ov.cells[#ov.cells + 1] = cell
    end
    layoutCells(row, cells)
  end
  -- Cell height follows the room (62 down to 50) so four rows plus the hint always fit.
  local function layoutGrid()
    local h = ov:GetHeight()
    local cellH = CELL_H
    if h and h > 0 then cellH = math.max(50, math.min(62, math.floor((h - 18 - 4 * (HEAD_H + ROW_GAP)) / 4))) end
    for ri = 1, #rowsDef do
      local y = (ri - 1) * (HEAD_H + cellH + ROW_GAP)
      ov.heads[ri]:ClearAllPoints()
      ov.heads[ri]:SetPoint("TOPLEFT", ov, "TOPLEFT", 2, -y)
      local row = ov.grids[ri]
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", ov, "TOPLEFT", 0, -(y + HEAD_H))
      row:SetPoint("TOPRIGHT", ov, "TOPRIGHT", 0, -(y + HEAD_H))
      row:SetHeight(cellH)
    end
  end
  ov:SetScript("OnSizeChanged", layoutGrid)
  layoutGrid()
  local ovHint = S.Text(ov, S.FONT_DISABLE_SMALL, "LEFT")
  ovHint:SetPoint("BOTTOMLEFT", ov, "BOTTOMLEFT", 2, 0)
  ovHint:SetText("Click a number to open its section.")

  function ov.Refresh(st)
    local o = overview(st)
    page.overview = o
    for _, cell in ipairs(ov.cells) do
      local value, sub, short = cell.def[3](o, st)
      cell.value:SetText(value or dash())
      cell:SetSub(sub, short)
    end
  end

  -- ## Shared helpers ------------------------------------------------------------------------
  local function sortRows(rows, key, asc)
    table.sort(rows, function(a, b)
      local x, y = a[key], b[key]
      if x == y then return (a._n or 0) < (b._n or 0) end
      if x == nil then return false end
      if y == nil then return true end
      if type(x) == "string" then x, y = x:lower(), y:lower() end
      if asc then return x < y end
      return x > y
    end)
  end

  local function money(v) return v and v > 0 and U.CoinsShort(v) or dash() end

  -- ## Time to sell -----------------------------------------------------------------------------
  local tt = section("tts")
  local ttRow = CreateFrame("Frame", nil, tt)
  ttRow:SetPoint("TOPLEFT", tt, "TOPLEFT", 0, 0)
  ttRow:SetPoint("TOPRIGHT", tt, "TOPRIGHT", 0, 0)
  ttRow:SetHeight(62)
  tt.kpis = {}
  for i, l in ipairs({ "Average", "Median", "Known post time", "Relists per sale" }) do
    tt.kpis[i] = newCell(ttRow, l)
  end
  layoutCells(ttRow, tt.kpis)
  local ttNote = textBlock(tt, nil, "foot", 6)
  local ttList
  ttList = UI.CreateList(tt, {
    { key = "itemName", title = "Item", weight = 1, firstAsc = true, kind = "item" },
    { key = "sales", title = "Sales", width = 60, align = "RIGHT", text = function(r) return tostring(r.sales) end },
    { key = "avg", title = "Avg time", width = 90, align = "RIGHT", text = function(r) return duration(r.avg) end },
    { key = "median", title = "Median", width = 90, align = "RIGHT", text = function(r) return duration(r.median) end },
    { key = "relists", title = "Relists", width = 70, align = "RIGHT", text = function(r) return tostring(r.relists) end },
  }, { sortKey = "sales", sortAsc = false, rowH = 26,
    onSort = function(k, asc) if tt.rows then sortRows(tt.rows, k, asc); ttList:SetRows(tt.rows) end end,
    onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
    emptyText = "No sales in this range" })
  ttList.frame:SetPoint("TOPLEFT", ttRow, "BOTTOMLEFT", 0, -8)
  ttList.frame:SetPoint("BOTTOMRIGHT", ttNote, "TOPRIGHT", 0, 0)

  function tt.Refresh()
    local d = data("TimeToSell")
    tt.kpis[1].value:SetText(duration(d.avg))
    tt.kpis[2].value:SetText(duration(d.median))
    tt.kpis[3].value:SetText(d.coverage and tint(pctText(d.coverage), d.coverage >= 0.8 and "green" or "orange") or dash())
    tt.kpis[3].sub:SetText(d.timed .. " of " .. d.sales .. " sales")
    tt.kpis[4].value:SetText(d.avgRelists and string.format("%.2f", d.avgRelists) or dash())
    tt.kpis[4].sub:SetText(d.relists .. " relists")
    tt.kpis[1].sub:SetText("")
    tt.kpis[2].sub:SetText("")
    local rows = {}
    for i, it in ipairs(d.items) do
      rows[i] = { _n = i, itemName = it.name, itemID = it.itemID, link = it.link, sales = it.sales, avg = it.avg,
        median = it.median, relists = it.relists }
    end
    sortRows(rows, ttList.sortKey, ttList.sortAsc)
    tt.rows = rows
    ttList:SetRows(rows)
    ttNote:SetText(d.unknown > 0 and (d.unknown .. " of " .. d.sales .. " sales have no recorded post time (imported or unmatched) and are left out of the times.") or "")
  end

  -- ## Timing (sale rate by posting time, sales by time of sale) ---------------------------------------------------------------------------------
  local bt = section("timing")
  bt.mode = "rate"
  local modes = {}
  local function setMode(m)
    bt.mode = m
    for k, b in pairs(modes) do b:SetSelected(k == m) end
    bt.Refresh()
  end
  modes.rate = S.Button(bt, "Sale rate by posting time", 170, 22, function() setMode("rate") end)
  modes.rate:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, 0)
  modes.sales = S.Button(bt, "Sales by time of sale", 150, 22, function() setMode("sales") end)
  modes.sales:SetPoint("LEFT", modes.rate, "RIGHT", 6, 0)
  modes.rate:SetSelected(true)
  local rateBox = CreateFrame("Frame", nil, bt)
  rateBox:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, -30)
  rateBox:SetPoint("BOTTOMRIGHT", bt, "BOTTOMRIGHT", 0, 0)
  bt.rateBox = rateBox
  bt.salesBox = CreateFrame("Frame", nil, bt) -- filled by StatsPage
  bt.salesBox:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, -30)
  bt.salesBox:SetPoint("BOTTOMRIGHT", bt, "BOTTOMRIGHT", 0, 0)
  bt.salesBox:Hide()

  -- Row of sale-rate bars (n slots) in a titled area. Set(buckets, best).
  local function rateBars(parent, titleText, n, labelEvery)
    local box = CreateFrame("Frame", nil, parent)
    local head = S.Text(box, S.FONT_NORMAL, "LEFT", C.accent)
    head:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
    head:SetText(titleText)
    box.hint = S.Text(box, S.FONT_LABEL, "RIGHT", C.dim)
    box.hint:SetPoint("TOPRIGHT", box, "TOPRIGHT", 0, -2)
    local area = CreateFrame("Frame", nil, box)
    area:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -22)
    area:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    local base = S.Divider(area, C.text, 0.18)
    base:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", 0, 34)
    base:SetPoint("BOTTOMRIGHT", area, "BOTTOMRIGHT", 0, 34)
    box.slots = {}
    for i = 1, n do
      local slot = CreateFrame("Frame", nil, area)
      slot:EnableMouse(true)
      slot.bar = slot:CreateTexture(nil, "ARTWORK")
      slot.bar:SetPoint("BOTTOM", slot, "BOTTOM", 0, 35)
      slot.value = S.Text(slot, S.FONT_LABEL, "CENTER", C.gold)
      slot.value:SetPoint("BOTTOM", slot.bar, "TOP", 0, 2)
      slot.value:SetWidth(50)
      slot.label = S.Text(slot, S.FONT_LABEL, "CENTER", C.muted)
      slot.label:SetPoint("BOTTOM", slot, "BOTTOM", 0, 19)
      slot.label:SetWidth(50)
      slot.count = S.Text(slot, S.FONT_LABEL, "CENTER", C.dim)
      slot.count:SetPoint("BOTTOM", slot, "BOTTOM", 0, 4)
      slot.count:SetWidth(40)
      slot:SetScript("OnEnter", function(self)
        local b = self.bucket
        if not b then return end
        tip(self, b.label, { plural(b.posts, "posting", "postings") .. ", " .. plural(b.units, "unit", "units"),
          "Sold " .. b.soldQty .. ", expired " .. b.expiredQty .. ", cancelled " .. b.cancelledQty,
          "Sale rate " .. (pctText(b.saleRate) or "-"),
          b.qualifies and "" or ("Fewer than " .. A.StatsMore.MIN_POSTS .. " postings, not counted as best.") })
      end)
      slot:SetScript("OnLeave", hideTip)
      box.slots[i] = slot
    end
    local function layout()
      local w = area:GetWidth()
      if not w or w <= 0 then return end
      local cw = w / n
      for i, slot in ipairs(box.slots) do
        slot:ClearAllPoints()
        slot:SetPoint("TOPLEFT", area, "TOPLEFT", (i - 1) * cw, 0)
        slot:SetPoint("BOTTOMLEFT", area, "BOTTOMLEFT", (i - 1) * cw, 0)
        slot:SetWidth(cw)
        slot.bar:SetWidth(math.max(3, math.min(n > 10 and 18 or 48, cw - (n > 10 and 5 or 22))))
      end
    end
    local function fill(buckets, best)
      layout()
      local h = area:GetHeight()
      local avail = (h and h > 0 and h or 150) - 35 - 16
      for i, b in ipairs(buckets) do
        local slot = box.slots[i]
        slot.bucket = b
        local isBest = best and b.index == best.index
        local bh = b.saleRate and math.max(2, math.floor(b.saleRate * avail)) or 0
        slot.bar:SetHeight(math.max(bh, 1))
        S.SetColor(slot.bar, isBest and C.gold or (b.qualifies and C.accent or C.muted),
          bh == 0 and 0.12 or isBest and 0.95 or b.qualifies and 0.65 or 0.25)
        slot.value:SetText((isBest or (n <= 10 and b.qualifies)) and pctText(b.saleRate) or "")
        slot.label:SetText(labelEvery(i) and (n > 10 and string.format("%02d", i - 1) or b.label) or "")
        S.BindText(slot.label, isBest and C.gold or b.qualifies and C.muted or C.dim)
        slot.count:SetText(b.posts > 0 and tostring(b.posts) or "")
      end
    end
    function box.Set(buckets, best) box.last = { buckets, best }; fill(buckets, best) end
    area:SetScript("OnSizeChanged", function() if box.last then fill(box.last[1], box.last[2]) end end)
    return box
  end
  local hours = rateBars(rateBox, "Sale rate by hour posted", 24, function(i) return (i - 1) % 3 == 0 end)
  hours:SetPoint("TOPLEFT", rateBox, "TOPLEFT", 0, 0)
  hours:SetPoint("BOTTOMRIGHT", rateBox, "RIGHT", 0, 6)
  local btNote = textBlock(rateBox, nil, "foot", 6)
  local days = rateBars(rateBox, "Sale rate by weekday posted", 7, function() return true end)
  days:SetPoint("TOPLEFT", rateBox, "LEFT", 0, -6)
  days:SetPoint("BOTTOMRIGHT", btNote, "TOPRIGHT", 0, 4)
  bt.hours, bt.days = hours, days

  function bt.Refresh(st)
    st = st or page.stats
    local sales = bt.mode == "sales"
    rateBox:SetShown(not sales)
    bt.salesBox:SetShown(sales)
    if sales then
      if st and bt.RefreshSales then bt.RefreshSales(st) end
      return
    end
    local d = data("BestTimes")
    hours.Set(d.hours, d.bestHour)
    days.Set(d.weekdays, d.bestWeekday)
    hours.hint:SetText(d.bestHour and ("best " .. d.bestHour.label .. ", " .. pctText(d.bestHour.saleRate)) or "no hour has enough postings yet")
    days.hint:SetText(d.bestWeekday and ("best " .. d.bestWeekday.label .. ", " .. pctText(d.bestWeekday.saleRate)) or "no weekday has enough postings yet")
    btNote:SetText("Bar = share of posted units that sold. Number under a bar = postings. Dimmed bars have fewer than "
      .. d.minPosts .. " postings." .. (d.unattributedSales > 0 and ("  " .. d.unattributedSales .. " sales without a recorded posting are not counted.") or ""))
  end

  -- ## Vs market ------------------------------------------------------------------------------------
  local mk = section("market")
  local mkList = UI.CreateList(mk, {
    { key = "label", title = "Your price vs market value", weight = 1, nosort = true, text = function(r) return r.label end },
    { key = "sales", title = "Sales", width = 60, align = "RIGHT", nosort = true, text = function(r) return tostring(r.sales) end },
    { key = "qty", title = "Units", width = 60, align = "RIGHT", nosort = true, text = function(r) return tostring(r.qty) end },
    { key = "time", title = "Avg time to sell", width = 120, align = "RIGHT", nosort = true, text = function(r) return duration(r.avgTimeToSell) end },
    { key = "rate", title = "Sale rate", width = 100, kind = "bar", nosort = true, value = function(r) return r.saleRate end },
  }, { sortKey = "none", rowH = 34 })
  mkList.frame:SetPoint("TOPLEFT", mk, "TOPLEFT", 0, 0)
  mkList.frame:SetPoint("TOPRIGHT", mk, "TOPRIGHT", 0, 0)
  local function mkPlace() mkList.frame:SetHeight(mkList.headerH + 3 * mkList.rowH + 8) end
  mkPlace()
  S.OnRelayout(mkPlace)
  local mkNote = note(mk)
  mkNote:SetPoint("TOPLEFT", mkList.frame, "BOTTOMLEFT", 2, -12)
  local mkExplain = note(mk)
  mkExplain:SetPoint("TOPLEFT", mkNote, "BOTTOMLEFT", 0, -10)
  mkExplain:SetText("Each sale and each expired listing is compared with the market value on that day (your own recorded daily close). Sale rate = units sold / (units sold + units that expired) in that price band; a cancel is not a failure.")
  -- Undercut regret (PriceCurve.Regret): only with enough resolved postings on both sides.
  local mkRegret = S.Text(mk, S.FONT, "LEFT", C.text)
  mkRegret:SetPoint("RIGHT", mk, "RIGHT", -2, 0)
  mkRegret:SetWordWrap(true)
  mkRegret:SetPoint("TOPLEFT", mkExplain, "BOTTOMLEFT", 0, -12)
  mk.regret = mkRegret

  function mk.Refresh()
    local d = data("VsMarket")
    mkList:SetRows(d.buckets)
    if d.priced + d.unpriced == 0 then
      mkNote:SetText("No sales in this range.")
    else
      mkNote:SetText(tint(pctText(d.coverage or 0) .. " of sales", d.coverage and d.coverage >= 0.8 and "green" or "orange")
        .. " have a market value to compare with (" .. d.priced .. " of " .. (d.priced + d.unpriced) .. "). The rest are left out.")
    end
    local c = page.cache
    if c.Regret == nil then c.Regret = A.PriceCurve.Regret(args()) end
    local r = c.Regret
    if r.enough then
      mkRegret:SetText(string.format("Undercut regret: posting under the market price at post time sold %s vs %s at or above. You gave up ~%s in price for %s that would likely have sold anyway.",
        tint(pctText(r.under.sellThrough or 0), "gold"), tint(pctText(r.above.sellThrough or 0), "gold"),
        tint(U.CoinsShort(r.givenUp), r.givenUp > 0 and "red" or "dim"), plural(r.likely, "sale", "sales")))
    else
      mkRegret:SetText("")
    end
  end

  -- ## Fees -------------------------------------------------------------------------------------------
  local fs = section("fees")
  local FROW = 30
  local fdefs = {
    { "cut", "AH cut", "cutPct", "cut", "red" },
    { "lost", "Deposits lost", "depositLostPct", "depositLost", "red" },
    { "exp", "   expired listings", nil, "depositLostExpired", "orange", true },
    { "can", "   cancelled listings", nil, "depositLostCancelled", "orange", true },
    { "paid", "Deposits paid on posts", "depositPaidPct", "depositPaid", "grey" },
    { "back", "Deposits refunded on sales", "depositBackPct", "depositBack", "green" },
    { "fee", "Cancel fees", "cancelFeesPct", "cancelFees", "red" },
    { "tot", "Total fees (cut, deposits lost, cancel fees)", "totalPct", "total", "gold" },
  }
  H.subheading(fs, "Where the fees go", 0, 0)
  fs.gross = S.Text(fs, S.FONT, "RIGHT", C.muted)
  fs.gross:SetPoint("TOPRIGHT", fs, "TOPRIGHT", -2, -2)
  fs.rows = {}
  for i, d in ipairs(fdefs) do
    local r = CreateFrame("Frame", nil, fs)
    r:SetHeight(FROW)
    r:SetPoint("TOPLEFT", fs, "TOPLEFT", 0, -(26 + (i - 1) * FROW))
    r:SetPoint("TOPRIGHT", fs, "TOPRIGHT", 0, -(26 + (i - 1) * FROW))
    H.separator(r)
    r.label = S.Text(r, S.FONT, "LEFT", d[6] and C.dim or C.muted)
    r.label:SetPoint("LEFT", r, "LEFT", 2, 0)
    r.label:SetWordWrap(false)
    r.label:SetText(d[2])
    r.pct = S.Text(r, S.FONT, "RIGHT", C.muted)
    r.pct:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.pct:SetWidth(56)
    r.value = S.Text(r, S.FONT, "RIGHT", C.text)
    r.value:SetPoint("RIGHT", r.pct, "LEFT", -10, 0)
    r.value:SetWidth(100)
    r.bar = H.span(r, 12)
    r.bar:SetPoint("RIGHT", r.value, "LEFT", -12, 0)
    fs.rows[d[1]] = r
  end
  -- the bars start after the widest label at the current text size
  local function fPlace()
    local w = 0
    for _, r in pairs(fs.rows) do w = math.max(w, math.ceil(r.label:GetUnboundedStringWidth())) end
    for _, r in pairs(fs.rows) do
      r.label:SetWidth(w + 2)
      r.bar:SetPoint("LEFT", r, "LEFT", w + 14, 0)
    end
  end
  fPlace()
  S.OnTextSize(fPlace)
  local fnote = note(fs)
  fnote:SetPoint("TOPLEFT", fs, "TOPLEFT", 2, -(26 + #fdefs * FROW + 14))
  fnote:SetText("Percentages are of gross sales. Deposits paid come back as a refund when the item sells; only expired and cancelled listings lose theirs.")

  function fs.Refresh()
    local d = data("Fees")
    fs.gross:SetText("Gross sales " .. inn(d.gross) .. tint("  = 100%", "muted"))
    for _, def in ipairs(fdefs) do
      local r = fs.rows[def[1]]
      local v = d[def[4]] or 0
      local p = def[3] and d[def[3]] or (d.gross > 0 and v / d.gross or nil)
      r.value:SetText(def[5] == "green" and inn(v) or out(v))
      r.pct:SetText(p and pctText(p, 1) or "")
      r.bar:Set(0, p and math.min(1, p) or 0, def[5])
    end
  end

  -- ## Categories -------------------------------------------------------------------------------------
  local cs = section("categories")
  cs.open = {}
  local csList
  local function catRows(d)
    local rows = {}
    for i, c in ipairs(d.classes) do
      local key = c.classID or "?"
      if cs.open[key] == nil and i == 1 then cs.open[key] = true end
      c.isClass, c.key = true, key
      c.title = (cs.open[key] and "- " or "+ ") .. c.name
      rows[#rows + 1] = c
      if cs.open[key] then
        for _, sc in ipairs(c.subs) do
          sc.isClass, sc.key = false, key
          sc.title = "      " .. sc.name
          rows[#rows + 1] = sc
        end
      end
    end
    return rows
  end
  csList = UI.CreateList(cs, {
    { key = "title", title = "Category", weight = 1, nosort = true, text = function(r)
        return S.Color(r.title, r.isClass and "text" or "muted")
      end },
    { key = "items", drop = 2, title = "Items", width = 50, align = "RIGHT", nosort = true, text = function(r) return tostring(r.items) end },
    { key = "sold", title = "Sold", width = 56, align = "RIGHT", nosort = true, text = function(r) return tostring(r.soldQty) end },
    { key = "gross", title = "Gross", width = 84, align = "RIGHT", nosort = true, text = function(r) return inn(r.gross) end },
    { key = "net", title = "Net", width = 84, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.net) end },
    { key = "rate", drop = 1, title = "Sale rate", width = 100, kind = "bar", nosort = true, value = function(r) return r.saleRate end },
  }, { minFlex = 150, sortKey = "none", rowH = 26,
    onTooltip = function(r, t)
      t:SetText(r.name)
      t:AddLine(plural(r.soldQty, "unit", "units") .. " sold, " .. r.expiredQty .. " expired, " .. r.cancelledQty .. " cancelled", 1, 1, 1)
      t:AddLine("Cut " .. U.CoinsShort(r.cut) .. ", deposits lost " .. U.CoinsShort(r.depositLost) .. ", spent " .. U.CoinsShort(r.spent), 1, 1, 1)
    end,
    onClick = function(r)
      if r.isClass then
        cs.open[r.key] = not cs.open[r.key]
        csList:SetRows(catRows(cs.data))
      end
    end, emptyText = "No items traded in this range" })
  csList.frame:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, 0)
  local csNote = textBlock(cs, nil, "foot", 6)
  csList.frame:SetPoint("BOTTOMRIGHT", csNote, "TOPRIGHT", 0, 0)
  csNote:SetText("Click a category to show or hide its subcategories. Item types come from the client; unknown items are grouped as Unknown.")
  function cs.Refresh()
    cs.data = data("Categories")
    csList:SetRows(catRows(cs.data))
  end

  -- ## Characters: what you have now (net worth = cash + items by category, Wallet.PerChar), then where it came
  -- from (the auction house in the range, StatsMore.PerCharacter). Net worth is now; only the second part follows the range.
  local ch = section("chars")
  local CATS, CAT_LABEL = A.Inventory.CATS, A.Inventory.CAT_LABEL
  local chRow = CreateFrame("Frame", nil, ch)
  chRow:SetPoint("TOPLEFT", ch, "TOPLEFT", 0, 0)
  chRow:SetPoint("TOPRIGHT", ch, "TOPRIGHT", 0, 0)
  chRow:SetHeight(62)
  ch.kpis = {}
  local KPI = { { "value", "Net worth" }, { "gold", "Cash" }, { "items", "Items" } }
  for _, k in ipairs(CATS) do KPI[#KPI + 1] = { k, CAT_LABEL[k] } end
  for i, d in ipairs(KPI) do ch.kpis[i] = newCell(chRow, d[2]); ch.kpis[i].key = d[1] end
  layoutCells(chRow, ch.kpis)

  local function worthMoney(v) return v == nil and tint("?", "dim") or money(v) end
  H.subheading(ch, "By character", 0, 62 + 10)
  local wcols = {
    { key = "char", title = "Character", weight = 1, firstAsc = true, text = function(r) return r.char end },
    { key = "gold", drop = 4, title = "Cash", width = 76, align = "RIGHT", text = function(r) return money(r.gold) end },
    { key = "items", drop = 3, title = "Items", width = 76, align = "RIGHT", text = function(r) return money(r.items) end },
  }
  local CAT_SHORT = { mat = "Mats", gear = "Gear", cons = "Cons", other = "Other" }
  for _, k in ipairs(CATS) do
    wcols[#wcols + 1] = { key = k, drop = k == "other" and 2 or nil, title = CAT_SHORT[k], width = 72, align = "RIGHT", text = function(r) return worthMoney(r[k]) end }
  end
  wcols[#wcols + 1] = { key = "value", title = "Net worth", width = 84, align = "RIGHT",
    text = function(r) return S.Color(U.CoinsShort(r.value), "gold") end }
  wcols[#wcols + 1] = { key = "share", drop = 1, title = "Share", width = 100, kind = "bar", color = "gold", value = function(r) return r.share end }
  local worthList
  worthList = UI.CreateList(ch, wcols, { minFlex = 130, sortKey = "value", sortAsc = false, rowH = 26,
    onSort = function(k, asc) if ch.worthRows then sortRows(ch.worthRows, k, asc); worthList:SetRows(ch.worthRows) end end,
    onClick = function(r) UI.state.char = r.char; A.Data.Changed() end,
    onTooltip = function(r, t)
      t:SetText(r.char)
      t:AddLine("Updated " .. U.Ago(math.max(0, time() - r.t)), 1, 1, 1)
      if not r.parts then t:AddLine("Categories show after this character's next login.", 1, 1, 1, true) end
      t:AddLine("Click to show only this character.", 0.7, 0.7, 0.7)
    end,
    emptyText = "No net worth recorded yet: log in and open your bags" })
  worthList.frame:SetPoint("TOPLEFT", ch, "TOPLEFT", 0, -(62 + 32))
  worthList.frame:SetPoint("TOPRIGHT", ch, "TOPRIGHT", 0, -(62 + 32))
  ch.worthList = worthList

  local ahHead = S.Text(ch, S.FONT_NORMAL, "LEFT", C.accent)
  ahHead:SetPoint("TOPLEFT", worthList.frame, "BOTTOMLEFT", 0, -12)
  local chList
  chList = UI.CreateList(ch, {
    { key = "name", title = "Character", weight = 1, firstAsc = true, text = function(r) return r.name end },
    { key = "gross", title = "Gross", width = 80, align = "RIGHT", text = function(r) return inn(r.gross) end },
    { key = "net", title = "Net", width = 80, align = "RIGHT", text = function(r) return S.Signed(r.net) end },
    { key = "soldQty", title = "Units sold", width = 64, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
    { key = "posts", drop = 4, title = "Posts", width = 50, align = "RIGHT", text = function(r) return tostring(r.posts) end },
    { key = "failed", drop = 2, title = "Expired / cancelled", width = 90, align = "RIGHT", text = function(r) return r.expiredCount .. " / " .. r.cancelledCount end },
    { key = "avgSale", drop = 3, title = "Avg per sale", width = 80, align = "RIGHT", text = function(r) return money(r.avgSale) end },
    { key = "saleRate", drop = 1, title = "Sale rate", width = 100, kind = "bar", value = function(r) return r.saleRate end },
  }, { minFlex = 130, sortKey = "gross", sortAsc = false, rowH = 28,
    onSort = function(k, asc) if ch.rows then sortRows(ch.rows, k, asc); chList:SetRows(ch.rows) end end,
    onTooltip = function(r, t)
      t:SetText(r.name)
      t:AddLine(plural(r.soldCount, "sale", "sales") .. ", " .. plural(r.soldQty, "unit", "units"), 1, 1, 1)
      t:AddLine("Cut " .. U.CoinsShort(r.cut) .. ", deposits lost " .. U.CoinsShort(r.depositLost) .. ", spent " .. U.CoinsShort(r.spent), 1, 1, 1)
    end,
    emptyText = "No auction house activity in this range" })
  chList.frame:SetPoint("TOPLEFT", ahHead, "BOTTOMLEFT", 0, -8)
  chList.frame:SetPoint("BOTTOMRIGHT", ch, "BOTTOMRIGHT", 0, 0)

  -- The net worth list shows every character, leaving the AH list room for at least three rows.
  local function fitWorth()
    local n = math.max(1, #(ch.worthRows or {}))
    local h = ch:GetHeight() or 0
    if h > 0 then
      local room = h - (62 + 32) - 12 - 28 - (chList.headerH + 3 * chList.rowH + 6)
      n = math.max(1, math.min(n, math.floor((room - worthList.headerH - 6) / worthList.rowH)))
    end
    worthList.frame:SetHeight(worthList.headerH + n * worthList.rowH + 6) -- the list's content sits 3 px inside top and bottom
  end
  S.OnRelayout(fitWorth)
  ch:HookScript("OnSizeChanged", fitWorth)

  function ch.Refresh()
    local pc = A.Wallet.PerChar(A.DB.Get(), UI.state.char, time())
    local acc, withParts = { value = 0, gold = 0, items = 0 }, 0
    for _, d in ipairs(pc) do
      acc.value, acc.gold, acc.items = acc.value + d.value, acc.gold + d.gold, acc.items + d.items
      if d.parts then
        withParts = withParts + 1
        for _, k in ipairs(CATS) do acc[k] = (acc[k] or 0) + (d.parts[k] or 0) end
      end
    end
    for _, cell in ipairs(ch.kpis) do
      local k, v = cell.key, acc[cell.key]
      local value, sub
      if #pc == 0 then
        value, sub = dash(), ""
      elseif k == "value" then
        value, sub = S.Color(U.CoinsShort(v), "gold"), plural(#pc, "char", "chars")
      elseif k == "gold" or k == "items" then
        value, sub = money(v), acc.value > 0 and (pctText(v / acc.value) .. " share") or ""
      elseif v == nil then
        value, sub = tint("?", "dim"), "after each character's next login"
      else
        value = money(v)
        sub = withParts < #pc and (withParts .. "/" .. #pc .. " chars")
          or (acc.items > 0 and (pctText(v / acc.items) .. " of items") or "")
      end
      cell.value:SetText(value)
      cell.sub:SetText(sub)
    end
    local wrows = {}
    for i, d in ipairs(pc) do
      local r = { _n = i, char = d.char, gold = d.gold, items = d.items, value = d.value, t = d.t, parts = d.parts,
        share = acc.value > 0 and d.value / acc.value or 0 }
      for _, k in ipairs(CATS) do r[k] = d.parts and d.parts[k] end
      wrows[i] = r
    end
    sortRows(wrows, worthList.sortKey, worthList.sortAsc)
    ch.worthRows = wrows
    worthList:SetRows(wrows)
    fitWorth()

    ahHead:SetText("Where it came from: auction house, " .. ((UI.RANGE_NAME and UI.RANGE_NAME[UI.Range()]) or UI.Range()))
    local d = data("PerCharacter")
    local rows = {}
    for i, r in ipairs(d) do
      local c = {}
      for k, v in pairs(r) do c[k] = v end
      c._n, c.failed = i, (r.expiredCount or 0) + (r.cancelledCount or 0)
      rows[i] = c
    end
    sortRows(rows, chList.sortKey, chList.sortAsc)
    ch.rows = rows
    chList:SetRows(rows)
  end

  -- ## Items per day --------------------------------------------------------------------------------------
  local pd = section("perday")
  local pdNote = textBlock(pd, nil, "foot", 6)
  local function pdList(titleText, rightSide)
    local box = CreateFrame("Frame", nil, pd)
    if rightSide then
      box:SetPoint("TOPLEFT", pd, "TOP", 6, 0)
      box:SetPoint("BOTTOMRIGHT", pdNote, "TOPRIGHT", 0, 4)
    else
      box:SetPoint("TOPLEFT", pd, "TOPLEFT", 0, 0)
      box:SetPoint("BOTTOMRIGHT", pdNote, "TOP", -6, 4)
    end
    H.subheading(box, titleText, 0, 0)
    local list = UI.CreateList(box, {
      { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
      { key = "sold", title = "Sold", width = 44, align = "RIGHT", nosort = true, text = function(r) return tostring(r.soldQty) end },
      { key = "perDay", title = "Per day", width = 100, align = "RIGHT", nosort = true, text = function(r)
          return S.Signed(math.floor(r.perDay)) .. (r.costKnown and "" or tint(" net", "dim"))
        end },
    }, { sortKey = "none", rowH = 28, onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
      onTooltip = function(r, t)
        t:AddLine(" ")
        t:AddLine(r.costKnown and "Profit per day (cost known)" or "Net per day: no cost basis, so purchases are not deducted", 1, 1, 1, true)
        t:AddLine(S.Signed(r.value) .. " over " .. plural(r.days, "day", "days"), 1, 1, 1)
      end, emptyText = "No items in this range" })
    list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    list.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    return list
  end
  local bestList, worstList = pdList("Best by profit per day", false), pdList("Worst by profit per day", true)
  pdNote:SetText("Per day = profit divided by the days in the range. Rows marked net have no known cost, so they show net (gross minus fees).")
  function pd.Refresh()
    local d = data("ItemsByProfitPerDay", 8)
    local function rows(list)
      local res = {}
      for i, r in ipairs(list) do
        res[i] = { itemName = r.name, itemID = r.itemID, link = r.link, soldQty = r.soldQty, perDay = r.perDay,
          costKnown = r.costKnown, value = r.value, days = r.days }
      end
      return res
    end
    bestList:SetRows(rows(d.best))
    worstList:SetRows(rows(d.worst))
  end

  -- ## Flips -----------------------------------------------------------------------------------------------
  -- Purchases resold later (Ledger/Flips.lua): summary lines, best and worst items, open positions.
  local fl = section("flips")
  local function flipData()
    local c = page.cache
    if c.Flips == nil then
      local db, range, char, now, extra = args()
      c.Flips = A.Flips.Compute(db, range, char, now, { extra = extra })
    end
    return c.Flips
  end
  local flSummary = textBlock(fl, S.FONT, nil, 8)
  local flNote = textBlock(fl, nil, "foot", 6)
  local function flList(titleText, rightSide)
    local box = CreateFrame("Frame", nil, fl)
    if rightSide then
      box:SetPoint("TOPLEFT", flSummary, "BOTTOM", 6, 0)
      box:SetPoint("BOTTOMRIGHT", flNote, "TOPRIGHT", 0, 4)
    else
      box:SetPoint("TOPLEFT", flSummary, "BOTTOMLEFT", 0, 0)
      box:SetPoint("BOTTOMRIGHT", flNote, "TOP", -6, 4)
    end
    H.subheading(box, titleText, 0, 0)
    local list = UI.CreateList(box, {
      { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
      { key = "flips", title = "Flips", width = 44, align = "RIGHT", nosort = true, text = function(r) return tostring(r.flips) end },
      { key = "profit", title = "Profit", width = 90, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.profit) end },
      { key = "roi", title = "ROI", width = 56, align = "RIGHT", nosort = true,
        text = function(r) return r.roi and string.format("%+.0f%%", r.roi) or "" end },
    }, { sortKey = "none", rowH = 28, onItemOpen = H.openMarket, onClick = function(d) H.openMarket(d) end,
      emptyText = "No flips in this range" })
    list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    list.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    return list
  end
  local flBest, flWorst = flList("Best items", false), flList("Worst items", true)
  flNote:SetText("A flip is a sale of units bought on the AH earlier (oldest purchase first). Profit = sale minus AH cut, purchase price and deposits lost on relists in between. ROI = profit over what the units cost.")
  local function holdText(sec)
    if not sec then return "-" end
    if sec < 3600 then return "<1 h" end
    if sec < 48 * 3600 then return string.format("%.1f h", sec / 3600) end
    return string.format("%.1f days", sec / 86400)
  end
  function fl.Refresh()
    local d = flipData()
    local sm = d.summary
    local lines = {}
    if sm.count == 0 then
      lines[1] = tint("No flips in this range.", "dim")
    else
      lines[1] = "Flip profit " .. S.Signed(sm.profit) .. "    " .. plural(sm.count, "flip", "flips") .. ", " .. plural(sm.qty, "unit", "units")
      lines[2] = "Win rate " .. tint(pctText(sm.winRate) or "-", "text") .. " (" .. sm.wins .. " won, " .. sm.losses .. " lost)    Average ROI "
        .. tint(sm.avgROI and string.format("%+.0f%%", sm.avgROI) or "-", "text") .. "    Average hold " .. tint(holdText(sm.avgHold), "text")
    end
    local pos = "Open positions " .. tint(plural(sm.openCount, "lot", "lots") .. ", " .. plural(sm.openQty, "unit", "units")
      .. ", cost " .. U.CoinsShort(sm.openCost), "text")
    if sm.unrealised then pos = pos .. "    Unrealised " .. S.Signed(sm.unrealised) end
    lines[#lines + 1] = pos
    if sm.unmatchedQty > 0 then
      lines[#lines + 1] = tint(plural(sm.unmatchedQty, "unit", "units") .. " sold without a matching purchase (not flips)", "dim")
    end
    flSummary:SetText(table.concat(lines, "\n"))
    local function rows(list)
      local res = {}
      for i, r in ipairs(list) do
        res[i] = { itemName = r.itemName or "?", itemID = r.itemID, link = r.link, flips = r.flips, profit = r.profit, roi = r.roi }
      end
      return res
    end
    flBest:SetRows(rows(sm.best))
    flWorst:SetRows(rows(sm.worst))
  end

  -- ## Crafts -------------------------------------------------------------------------------------------
  -- Crafts made vs sold and held, realised profit and profit per craft hour (Ledger/CraftLoop.lua).
  local cf = section("crafts")
  local function craftData()
    local c = page.cache
    if c.Crafts == nil then
      local db, range, char, now, extra = args()
      c.Crafts = A.CraftLoop.Compute(db, range, char, now, extra)
    end
    return c.Crafts
  end
  local cfSummary = textBlock(cf, S.FONT, nil, 8)
  local cfHead = H.subheading(cf, "By crafted item", 0, 0)
  cfHead:ClearAllPoints()
  cfHead:SetPoint("TOPLEFT", cfSummary, "BOTTOMLEFT", 0, 0)
  local cfNote = textBlock(cf, nil, "foot", 6)
  local function cfOpen(d) if d.itemID then UI.ShowItem(d.itemID) end end
  local cfList = UI.CreateList(cf, {
    { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
    { key = "made", title = "Made", width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.made) end },
    { key = "sold", title = "Sold", width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.sold) end },
    { key = "held", title = "Held", width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.held) end },
    { key = "profit", title = "Profit", width = 90, align = "RIGHT", nosort = true,
      text = function(r) return r.profit and ((r.estimated and tint("~", "dim") or "") .. S.Signed(r.profit)) or "-" end },
    { key = "perHour", title = "Per hour", width = 80, align = "RIGHT", nosort = true, text = function(r) return r.perHour and S.Signed(r.perHour) or "-" end },
  }, { sortKey = "none", rowH = 28, onItemOpen = cfOpen, onClick = cfOpen, emptyText = "No crafts in this range" })
  cfList.frame:SetPoint("TOPLEFT", cfHead, "BOTTOMLEFT", 0, -8)
  cf.list = cfList

  -- Craft stocks (AHL-66, Ledger/CraftStock.lua): targets, stock, missing, profit per craft, on the list or why not.
  -- Not range bound: stock is what you hold now.
  local stBox = CreateFrame("Frame", nil, cf)
  stBox:SetPoint("BOTTOMLEFT", cfNote, "TOPLEFT", 0, 4)
  stBox:SetPoint("BOTTOMRIGHT", cfNote, "TOPRIGHT", 0, 4)
  H.subheading(stBox, "Craft stocks", 0, 0)
  local stPush = S.Button(stBox, "Update list", 90, nil, function() A.CraftStock.SlashList("") end)
  stPush:SetPoint("TOPRIGHT", stBox, "TOPRIGHT", 0, 2)
  local stInfo = S.Text(stBox, S.FONT_SMALL, "LEFT", C.dim)
  stInfo:SetPoint("LEFT", stBox, "TOPLEFT", 100, -8)
  stInfo:SetPoint("RIGHT", stPush, "LEFT", -8, 0)
  if stInfo.SetWordWrap then stInfo:SetWordWrap(false) end
  local function stockData()
    local c = page.cache
    if c.CraftStock == nil then c.CraftStock = A.CraftStock.Compute(A.DB.Get(), time()) end
    return c.CraftStock
  end
  local stList = UI.CreateList(stBox, {
    { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
    { key = "keep", title = "Keep", width = 48, align = "RIGHT", nosort = true, text = function(r) return r.keep and tostring(r.keep) or "-" end },
    { key = "stock", title = "Stock", width = 52, align = "RIGHT", nosort = true, text = function(r) return tostring(r.stock) end },
    { key = "missing", title = "Missing", width = 56, align = "RIGHT", nosort = true, text = function(r) return tostring(r.missing) end },
    { key = "profit", title = "Per craft", width = 80, align = "RIGHT", nosort = true,
      text = function(r) return r.profit and S.Signed(r.profit) or "-" end },
    { key = "status", title = "On list", width = 150, nosort = true, text = function(r) return r.status end },
  }, { sortKey = "none", rowH = 24, onItemOpen = cfOpen, onClick = cfOpen,
    emptyText = "No targets: use /ahl keep <item> <n>",
    onTooltip = function(r, t)
      t:AddLine(" ")
      t:AddDoubleLine("Stock", r.held .. " held, " .. r.listed .. " on the AH", 0.75, 0.75, 0.75, 1, 1, 1)
      if r.crafts > 0 then t:AddDoubleLine("Crafts to refill", tostring(r.crafts), 0.75, 0.75, 0.75, 1, 1, 1) end
      if r.extra > 0 then t:AddDoubleLine("Extra crafts asked for", tostring(r.extra), 0.75, 0.75, 0.75, 1, 1, 1) end
      local how = r.source == "realised" and "realised from your sales"
        or r.source == "sales" and "from your sales, older crafts' reagents at today's prices (estimated)"
        or "market after the cut - reagents"
      t:AddDoubleLine("Profit per craft", r.profit and how or "unknown", 0.75, 0.75, 0.75, 1, 1, 1)
    end })
  stList.frame:SetPoint("TOPLEFT", stBox, "TOPLEFT", 0, -24)
  stList.frame:SetPoint("TOPRIGHT", stBox, "TOPRIGHT", 0, -24)
  cf.stockList = stList
  local function cfPlace()
    local h = stList.headerH + 4 * stList.rowH + 6 -- four whole rows at the theme's heights (Skin.RowH), the rest scrolls
    stList.frame:SetHeight(h)
    stBox:SetHeight(h + 24)
    cfList.frame:SetPoint("BOTTOMRIGHT", stBox, "TOPRIGHT", 0, 10)
  end
  cfPlace()
  S.OnRelayout(cfPlace)
  cfNote:SetText("Sold = units of the item sold after its first craft; held = bags, bank, mail and open auctions of every character. Profit = sales minus the AH cut minus what the reagents cost when you crafted (sold units beyond what you crafted are not counted); ~ marks an estimate: crafts recorded before costs were kept take their reagents at today's prices. Per hour = profit over the time spent crafting: crafts less than 10 minutes apart form one session of last craft - first craft + 1 minute.")
  local function stockRefresh()
    local d = stockData()
    local rows, onList = {}, 0
    for i, r in ipairs(d.rows) do
      local status = A.CraftStock.Status(r)
      if r.onList then onList = onList + 1 end
      rows[i] = { itemName = r.name, itemID = r.itemID, keep = r.keep, stock = r.stock, held = r.held, listed = r.listed,
        missing = r.missing, crafts = r.crafts, extra = r.extra, profit = r.profit, source = r.source, status = status }
    end
    stList:SetRows(rows)
    stInfo:SetText(#rows > 0 and (plural(onList, "item", "items") .. " on \"" .. A.CraftStock.LIST_NAME .. "\", "
      .. plural(#d.reagents, "reagent", "reagents") .. " to buy") or "")
  end
  function cf.Refresh()
    stockRefresh()
    local d = craftData()
    if #d.items == 0 then
      cfSummary:SetText(tint("No crafts in this range. Crafts are recorded while a profession window is open.", "dim"))
      cfList:SetRows({})
      return
    end
    local lines = {}
    lines[1] = "Made " .. tint(tostring(d.made), "text") .. "    Sold " .. tint(tostring(d.sold), "text") .. "    Held " .. tint(tostring(d.held), "text")
    lines[2] = (d.estimated and "Profit (partly estimated) " or "Realised profit ") .. S.Signed(d.profit) .. "    Per craft hour " .. (d.perHour and S.Signed(d.perHour) or tint("-", "dim"))
    lines[3] = tint(plural(#d.sessions, "crafting session", "crafting sessions") .. ", " .. string.format("%.1f", d.hours) .. " h", "dim")
    cfSummary:SetText(table.concat(lines, "\n"))
    local rows = {}
    for i, r in ipairs(d.items) do
      local name = GetItemInfo and GetItemInfo(r.itemID)
      rows[i] = { itemName = name or ("item " .. r.itemID), itemID = r.itemID, made = r.made, sold = r.sold, held = r.held,
        profit = r.profit, estimated = r.estimated, perHour = r.perHour }
    end
    cfList:SetRows(rows)
  end

  -- ## Blackwater ----------------------------------------------------------------------------------------
  -- Per-AH profit, the Blackwater premium and the best buy-and-resell candidates both ways (Ledger/Blackwater.lua).
  local bw = section("blackwater")
  local function bwData()
    local c = page.cache
    if c.Blackwater == nil then
      local db, range, char, now, extra = args()
      local B = A.Blackwater
      c.Blackwater = { perAH = B.PerAH(db, range, char, now, extra), premium = B.Premium(db, now),
        cand = B.Candidates(db, now) }
    end
    return c.Blackwater
  end
  local BW_NAMES = { faction = "Home faction AH", blackwater = "Blackwater AH", unknown = "Unknown AH" }
  local bwHead = H.subheading(bw, "Profit by auction house", 0, 0)
  local bwTable = UI.CreateList(bw, {
    { key = "name", title = "Auction house", weight = 1, nosort = true, text = function(r) return r.name end },
    { key = "net", title = "Net", width = 90, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.net) end },
    { key = "gross", title = "Gross", width = 90, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.gross) end },
    { key = "cut", title = "Cut", width = 80, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.cut) end },
    { key = "cutPct", title = "Cut %", width = 56, align = "RIGHT", nosort = true, text = function(r) return pctText(r.cutPct, 1) or "" end },
    { key = "dep", title = "Deposits", width = 80, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.depositPaid) end },
    { key = "sold", title = "Sold", width = 50, align = "RIGHT", nosort = true, text = function(r) return tostring(r.soldCount) end },
  }, { sortKey = "none", rowH = 24, emptyText = "No auction house sales or purchases in this range" })
  bwTable.frame:SetPoint("TOPLEFT", bw, "TOPLEFT", 0, -24)
  bwTable.frame:SetPoint("TOPRIGHT", bw, "TOPRIGHT", 0, -24)
  local function bwPlace() bwTable.frame:SetHeight(bwTable.headerH + 3 * bwTable.rowH + 6) end
  bwPlace()
  S.OnRelayout(bwPlace)
  local bwPremium = textBlock(bw, S.FONT, bwTable.frame, 10)
  bwPremium:SetPoint("TOPLEFT", bwTable.frame, "BOTTOMLEFT", 0, -8)
  bwPremium:SetPoint("TOPRIGHT", bwTable.frame, "BOTTOMRIGHT", 0, -8)
  local bwNote = textBlock(bw, nil, "foot", 6)
  local function bwList(titleText, rightSide)
    local box = CreateFrame("Frame", nil, bw)
    if rightSide then
      box:SetPoint("TOPLEFT", bwPremium, "BOTTOM", 6, 0)
      box:SetPoint("BOTTOMRIGHT", bwNote, "TOPRIGHT", 0, 4)
    else
      box:SetPoint("TOPLEFT", bwPremium, "BOTTOMLEFT", 0, 0)
      box:SetPoint("BOTTOMRIGHT", bwNote, "TOP", -6, 4)
    end
    H.subheading(box, titleText, 0, 0)
    local function open(d) if d.itemID then UI.ShowItem(d.itemID) end end
    local list = UI.CreateList(box, {
      { key = "itemName", title = "Item", weight = 1, kind = "item", nosort = true },
      { key = "buy", title = "Buy", width = 64, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.buy) end },
      { key = "profit", title = "Profit", width = 70, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.profit) end },
      { key = "roi", title = "ROI", width = 50, align = "RIGHT", nosort = true, text = function(r) return string.format("%+.0f%%", r.roi * 100) end },
      { key = "conf", title = "Data", width = 52, align = "RIGHT", nosort = true, text = function(r) return r.confidence end },
    }, { sortKey = "none", rowH = 28, onItemOpen = open, onClick = open,
      emptyText = "No items with a profit" })
    list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    list.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    return list
  end
  local bwToHome, bwToBW = bwList("Buy on Blackwater, sell at home", false), bwList("Buy at home, sell on Blackwater", true)
  local bwEmpty = note(bw)
  bwEmpty:SetPoint("TOPLEFT", bwPremium, "BOTTOMLEFT", 2, 0)
  bwEmpty:SetText("Visit a Blackwater auctioneer and scan to collect prices.")
  bwNote:SetText("Profit per unit from the last 14 days of daily closes (median), after the AH cut of the side you sell on (5% home, 15% Blackwater); deposits are not counted. Data: high = 3+ days with prices on both sides, medium = 3+ days on each side, low = fewer. Blackwater has less volume, so a listed price is not a guaranteed sale.")
  function bw.Refresh()
    local d = bwData()
    local rows = {}
    for _, k in ipairs(A.Blackwater.AH_ORDER) do
      local o = d.perAH[k]
      if not o.empty then
        local r = { name = BW_NAMES[k] }
        for f, v in pairs(o) do r[f] = v end
        rows[#rows + 1] = r
      end
    end
    bwTable:SetRows(rows)
    local pr = d.premium
    local hasData = d.cand.count > 0
    if pr.median then
      bwPremium:SetText("Blackwater premium " .. tint(string.format("%+.0f%%", pr.median * 100), "gold")
        .. " (median over " .. plural(pr.count, "item", "items") .. " seen on both AHs, data " .. pr.confidence .. ")")
    else
      bwPremium:SetText(tint("Blackwater premium: no item has prices on both AHs yet.", "dim"))
    end
    bwEmpty:SetShown(not hasData)
    bwToHome.frame:GetParent():SetShown(hasData)
    bwToBW.frame:GetParent():SetShown(hasData)
    local function conv(list, buyKey)
      local res = {}
      for i, r in ipairs(list) do
        res[i] = { itemName = r.name, itemID = r.itemID, buy = r[buyKey], profit = r.profit, roi = r.roi, confidence = r.confidence }
      end
      return res
    end
    bwToHome:SetRows(conv(d.cand.toHome, "bw"))
    bwToBW:SetRows(conv(d.cand.toBW, "home"))
  end

  -- ## Headlines and header text -----------------------------------------------------------------------------
  -- text, colour token for the section list (nil for sections StatsPage answers itself).
  function page:ExtraHead(key)
    if key == "blackwater" then
      local m = bwData().premium.median
      return m and string.format("%+.0f%%", m * 100) or "-", m and "gold" or "dim"
    end
    local o = self.overview
    if not o then return nil end
    if key == "tts" then return o.medianTimeToSell and duration(o.medianTimeToSell) or "-", o.medianTimeToSell and "text" or "dim"
    elseif key == "timing" then
      local h = o.bestPostHour and hourText(o.bestPostHour.index) or o.peakSaleHour and hourText(o.peakSaleHour)
      return h or "-", h and "gold" or "dim"
    elseif key == "fees" then
      local t = o.feesTotal or 0
      return t > 0 and U.CoinsShort(t) or "0", t > 0 and "red" or "dim"
    elseif key == "perday" then
      local r = o.bestItem
      return r and S.Signed(math.floor(r.perDay or 0)) or "-", r and "text" or "dim"
    elseif key == "flips" then
      local sm = flipData().summary
      if sm.count == 0 then return "-", "dim" end
      return (sm.profit > 0 and "+" or "") .. U.CoinsShort(sm.profit), sm.profit > 0 and "green" or sm.profit < 0 and "red" or "muted"
    elseif key == "crafts" then
      local d = craftData()
      if #d.items == 0 then return "-", "dim" end
      return d.perHour and ((d.perHour > 0 and "+" or "") .. U.CoinsShort(d.perHour) .. "/h") or tostring(d.made), d.perHour and (d.perHour > 0 and "green" or d.perHour < 0 and "red" or "muted") or "text"
    elseif key == "market" or key == "categories" then return "", "dim" end
  end

  function page:ExtraDetail(key, st)
    if key == "blackwater" then return plural(bwData().cand.count, "item", "items") .. " on both AHs" end
    local o = self.overview
    if key == "overview" then return o and plural(o.soldCount, "sale", "sales") or ""
    elseif key == "tts" then return o and o.timeCoverage and (pctText(o.timeCoverage) .. " of sales timed") or ""
    elseif key == "timing" then return plural(st.listings.posts, "posting", "postings") .. ", " .. plural(st.listings.soldCount, "sale", "sales")
    elseif key == "market" then return ""
    elseif key == "fees" then return o and o.feesPct and (pctText(o.feesPct, 1) .. " of gross") or ""
    elseif key == "categories" then return o and plural(o.distinctItems, "item", "items") or ""
    elseif key == "perday" then return o and plural(o.distinctItems, "item", "items") .. " ranked" or ""
    elseif key == "flips" then return plural(flipData().summary.count, "flip", "flips")
    elseif key == "crafts" then return plural(craftData().made, "unit", "units") .. " crafted" end
    return nil
  end
end

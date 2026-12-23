-- Stats page, extra sections: Overview (dense grid of headline numbers, each cell jumps to its
-- detail section) and the detail sections Selling speed (tts), When to post (timing), Price vs market (market), Fees, Categories,
-- Characters (table). Numbers come from StatsMore (pure Lua); every call passes the
-- page's range, character and filter arguments, so these views follow the page exactly. Data is
-- computed on demand per section and cached until the next page refresh (page.cache).
-- Colours go through S.SetColor / S.BindText with token tables, so the sections re-skin live.
-- UI.BuildStatsExtra(page, ctx, section, H) is called by StatsPage with its section factory and
-- the shared small helpers (H).
local A = FAL
local UI = A.UI
local S = UI.Skin
local C = S.C
local U = A.Util

local GAP = 6 -- the stat cells are tight: they keep 6 (the panel and tile gutter is Space.s)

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
      c.Overview = A.StatsMore.Overview(db, range, char, now, extra, st, data("BestTimes") or nil, data("TimeToSell") or nil)
    end
    return c.Overview
  end

  local function tip(owner, title, lines)
    if not GameTooltip then return end
    local t = S.Tip(owner, "ANCHOR_RIGHT"):Title(title)
    -- lines: text rows (the first white, the rest grey), { foot = text } a dim side note, { key, action } a hint
    local first = true
    for _, l in ipairs(lines or {}) do
      if type(l) == "table" then
        if l.foot then t:Foot(l.foot) else t:Hint(l[1], l[2]) end
      elseif l ~= "" then
        t:Line(l, first and "white" or "grey", true)
        first = false
      end
    end
    t:Show()
  end
  local function hideTip() if GameTooltip then GameTooltip:Hide() end end

  -- A wrapped note from where the caller anchors its left to the right edge of `parent`.
  local function note(parent)
    local fs = S.Text(parent, S.FONT_DISABLE_SMALL, "LEFT")
    fs:SetPoint("RIGHT", parent, "RIGHT", -2, 0)
    fs:SetWordWrap(true)
    return fs
  end

  -- A label-above-value cell (a Button, so it can jump to a section). short: the label when the row is tight.
  local function newCell(parent, label, onClick, short)
    local b = CreateFrame("Button", nil, parent)
    b.fullLabel, b.shortLabel = label, short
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

  -- Lay cells out in equal columns across `row`; a cell whose label, value or short sub line is wider than its share
  -- gets the width it needs, and the others give it up. When the row cannot give every cell that, the cells with a
  -- short label take it.
  local function layoutCells(row, cells)
    local weights = {}
    for i = 1, #cells do weights[i] = 1 end
    local function need(c)
      local w = math.max(c.label:GetUnboundedStringWidth(), c.value:GetUnboundedStringWidth())
      if c._short then -- the sub line falls back to it, so it has to fit; fitSubs puts the right text back after
        c.sub:SetText(c._short)
        w = math.max(w, c.sub:GetUnboundedStringWidth())
      end
      return math.ceil(w) + 10
    end
    S.SplitH(row, cells, weights, GAP, function(i) return need(cells[i]) end)
    local split = row.Relayout
    local function pickLabels()
      local sum = GAP * (#cells - 1)
      for _, c in ipairs(cells) do
        if c.shortLabel then c.label:SetText(c.fullLabel:upper()) end
        sum = sum + need(c)
      end
      if sum <= (row:GetWidth() or 0) then return end
      for _, c in ipairs(cells) do if c.shortLabel then c.label:SetText(c.shortLabel:upper()) end end
    end
    local function fitSubs() for _, c in ipairs(cells) do if c.SetSub then c:SetSub(c._sub, c._short) end end end
    local function relayout() pickLabels(); split(); fitSubs() end
    row:SetScript("OnSizeChanged", relayout)
    row.Relayout = relayout
    S.OnTextSize(relayout)
    relayout()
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
      return r and r.name or label, r and { r.costKnown and A.L["Profit per day"] or A.L["Sales net per day (cost unknown)"] } or nil
    end
  end

  -- cell: { label, target section, fn(o) -> value, sub, short sub; tip(o) -> title, lines }
  local rowsDef = {
    { title = A.L["Money"], cells = {
      { A.L["AH net"], "money", function(o) return S.Signed(o.net), plural(o.activeDays, A.L["day with activity"], A.L["days with activity"]), plural(o.activeDays, A.L["day"], A.L["days"]) end,
        function() return A.L["AH net"], { A.L["AH gold in minus out: sales and deposit refunds, less the AH cut, deposits, purchases and cancel fees."] } end },
      { A.L["All gold net"], "money", function(o) return S.Signed(o.allNet), A.L["all sources"] end,
        function() return A.L["All gold net"], { A.L["AH net plus all other gold in and out: quests, loot, vendors, repairs, mail and trades."] } end },
      { A.L["Gross"], "money", function(o) return inn(o.gross), o.cut > 0 and A.L["cut %s"]:format(U.CoinsShort(o.cut)) or nil end },
      { A.L["AH net / day"], "money", function(o) return o.avgNetPerDay and S.Signed(o.avgNetPerDay) or dash(), nil end },
      { A.L["Biggest sale"], "records", function(o)
          local b = o.biggestSale
          return b and inn(b.gross) or dash(), b and b.name or nil
        end, function(o) local b = o.biggestSale; return b and b.name or A.L["Biggest sale"], b and { b.date and U.DayText(b.date) or "" } or nil end },
      { A.L["Purchases"], "money", function(o) return out(o.spent), nil end },
    } },
    { title = A.L["Sales"], cells = {
      { A.L["Sales"], "items", function(o) return tostring(o.soldCount), plural(o.soldQty, A.L["unit"], A.L["units"]) end },
      { A.L["Avg sale"], "items", function(o) return o.avgSale and inn(o.avgSale) or dash(), o.avgUnit and A.L["%s / unit"]:format(U.CoinsShort(o.avgUnit)) or nil end },
      { A.L["Items sold"], "items", function(o) return tostring(o.uniqueItemsSold), A.L["different items"] end },
      { A.L["Sale rate"], "listings", function(o)
          return o.saleRate and tint(pctText(o.saleRate), rateColor(o.saleRate)) or dash(),
            o.saleRate and A.L["of %s"]:format(plural(o.soldQty + o.expiredQty, A.L["unit"], A.L["units"])) or nil
        end },
      { A.L["Time to sell"], "tts", function(o)
          local avg = o.avgTimeToSell and A.L["average %s"]:format(duration(o.avgTimeToSell))
          return duration(o.medianTimeToSell), avg and (avg .. cov(o)) or nil, avg
        end, function(o)
          return A.L["Time to sell"], { A.L["Median %s"]:format(duration(o.medianTimeToSell)), A.L["Average %s"]:format(duration(o.avgTimeToSell)),
            o.timeCoverage and A.L["%s of sales matched to a posting"]:format(pctText(o.timeCoverage)) or A.L["No sale matched to a posting"] }
        end },
    } },
    { title = A.L["Fees and losses"], cells = {
      { A.L["AH cut"], "fees", function(o) return out(o.cut), o.cutPct and A.L["%s of gross"]:format(pctText(o.cutPct, 1)) or nil end },
      { A.L["Deposits lost"], "losses", function(o) return out(o.depositLost), o.depositLostPct and A.L["%s of gross"]:format(pctText(o.depositLostPct, 1)) or nil end },
      { A.L["Exp / canc"], "losses", function(o)
          return o.expiredCount .. " / " .. o.cancelledCount, A.L["%s returned"]:format(o.expiredQty + o.cancelledQty)
        end },
      { A.L["Relists / sale"], "tts", function(o)
          return o.avgRelists and string.format("%.2f", o.avgRelists) or dash(), A.L["before a sale"] .. cov(o), A.L["before a sale"]
        end },
      { A.L["On the AH now"], "ledger", function(o)
          local a = o.activeListings
          return a and tostring(a.count or 0) or dash(), a and a.gold and A.L["%s posted"]:format(U.CoinsShort(a.gold)) or nil
        end, function(o)
          local a = o.activeListings or {}
          return A.L["On the AH now"], { A.L["%s in %s"]:format(plural(a.qty or 0, A.L["unit"], A.L["units"]), plural(a.count or 0, A.L["listing"], A.L["listings"])),
            A.L["%s ending soon, %s overdue"]:format(a.soon or 0, a.overdue or 0), { foot = A.L["Open now, any range."] },
            { "click", A.L["open the Ledger"] } }
        end, go = function() ctx.Go("ledger") end },
    } },
    { title = A.L["Patterns"], cells = {
      { A.L["Best item/day"], "items", function(o) return perDay(o.bestItem) end, perDayTip("bestItem", A.L["Best item per day"]), short = A.L["Best item"] },
      { A.L["Worst item/day"], "items", function(o) return perDay(o.worstItem) end, perDayTip("worstItem", A.L["Worst item per day"]), short = A.L["Worst item"] },
      { A.L["Post hour"], "timing", function(o)
          local b = o.bestPostHour
          if b then return tint(hourText(b.index), "gold"), A.L["%s sold"]:format(pctText(b.saleRate)) end
          if o.peakSaleHour then return tint(hourText(o.peakSaleHour), "gold"), A.L["by sales"] end
          return dash(), nil
        end },
      { A.L["Post day"], "timing", function(o)
          local b = o.bestPostWeekday
          if b then return tint(b.label, "gold"), A.L["%s sold"]:format(pctText(b.saleRate)) end
          if o.peakSaleWeekday then return tint(A.Stats.WEEKDAYS[o.peakSaleWeekday], "gold"), A.L["by sales"] end
          return dash(), nil
        end },
      { A.L["Streak"], "records", function(o)
          return o.streak and o.streak > 0 and plural(o.streak, A.L["day"], A.L["days"]) or dash(), A.L["in a row"]
        end },
      { A.L["Top char"], "chars", function(o)
          local c, t = o.topChar, o.topTag
          return c and c.name:match("^[^-]+") or dash(), c and A.L["%s net"]:format(U.CoinsShort(c.net)) or nil
        end, function(o)
          local c, t = o.topChar, o.topTag
          local lines = {}
          if c then lines[#lines + 1] = A.L["%s: AH net %s"]:format(c.name, U.CoinsShort(c.net)) end
          if t then lines[#lines + 1] = A.L["Top tag %s: AH net %s"]:format(t.name, U.CoinsShort(t.net)) end
          return A.L["Top character"], lines
        end },
    } },
  }

  local FULL = { [A.L["Time to sell"]] = A.L["Median time to sell"], [A.L["Exp / canc"]] = A.L["Expired / cancelled postings"],
    [A.L["Best item/day"]] = A.L["Best item per day"], [A.L["Worst item/day"]] = A.L["Worst item per day"], [A.L["Post hour"]] = A.L["Best hour to post"],
    [A.L["Post day"]] = A.L["Best weekday to post"], [A.L["Streak"]] = A.L["Longest sale streak"], [A.L["Top char"]] = A.L["Top character"],
    [A.L["AH net / day"]] = A.L["Average AH net per active day"], [A.L["Relists / sale"]] = A.L["Relists per sale"] }

  ov.cells, ov.heads, ov.grids = {}, {}, {}
  for ri, rd in ipairs(rowsDef) do
    local head = S.Heading(ov, rd.title:upper(), "sub")
    local row = CreateFrame("Frame", nil, ov)
    ov.heads[ri], ov.grids[ri] = head, row
    local cells = {}
    for ci, d in ipairs(rd.cells) do
      local cell = newCell(row, d[1], d.go or function() page:Select(d[2]) end, d.short)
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

  function ov.Refresh(st)
    local o = overview(st)
    page.overview = o
    for _, cell in ipairs(ov.cells) do
      local value, sub, short = cell.def[3](o, st)
      cell.value:SetText(value or dash())
      cell:SetSub(sub, short)
    end
    for _, grid in ipairs(ov.grids) do grid.Relayout() end -- the values changed what each cell needs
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
  for i, l in ipairs({ A.L["Average"], A.L["Median"], A.L["Matched to a posting"], A.L["Relists per sale"] }) do
    tt.kpis[i] = newCell(ttRow, l)
  end
  layoutCells(ttRow, tt.kpis)
  local ttNote = textBlock(tt, nil, "foot", 6)
  local MIN_ITEM_SALES = 3 -- an item with fewer sales shows its times dim: one or two sales say little
  local function fewSales(r, text) return r.sales < MIN_ITEM_SALES and tint(text, "dim") or text end
  local ttList
  ttList = UI.CreateList(tt, {
    { key = "itemName", title = A.L["Item"], weight = 1, firstAsc = true, kind = "item" },
    { key = "sales", title = A.L["Sales"], width = 60, align = "RIGHT", text = function(r) return tostring(r.sales) end },
    { key = "avg", title = A.L["Avg time"], width = 90, align = "RIGHT", text = function(r) return fewSales(r, duration(r.avg)) end },
    { key = "median", title = A.L["Median"], width = 90, align = "RIGHT", text = function(r) return fewSales(r, duration(r.median)) end },
    { key = "avgRelists", title = A.L["Relists / sale"], width = 100, align = "RIGHT", text = function(r) return fewSales(r, string.format("%.2f", r.avgRelists)) end },
  }, { id = "stats.posting", sortKey = "sales", sortAsc = false, rowH = 26,
    onSort = function(k, asc) if tt.rows then sortRows(tt.rows, k, asc); ttList:SetRows(tt.rows) end end,
    onClick = function(d) H.openMarket(d) end,
    emptyText = A.L["No sales in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }) })
  ttList.frame:SetPoint("TOPLEFT", ttRow, "BOTTOMLEFT", 0, -8)
  ttList.frame:SetPoint("BOTTOMRIGHT", ttNote, "TOPRIGHT", 0, 0)

  function tt.Refresh()
    local d = data("TimeToSell")
    tt.kpis[1].value:SetText(duration(d.avg))
    tt.kpis[2].value:SetText(duration(d.median))
    tt.kpis[3].value:SetText(d.coverage and tint(pctText(d.coverage), d.coverage >= 0.8 and "green" or "orange") or dash())
    tt.kpis[3]:SetSub(A.L["%s of %s sales"]:format(d.timed, d.sales))
    tt.kpis[4].value:SetText(d.avgRelists and string.format("%.2f", d.avgRelists) or dash())
    tt.kpis[4]:SetSub(A.L["%s relists"]:format(d.relists))
    tt.kpis[1]:SetSub("")
    tt.kpis[2]:SetSub("")
    ttRow.Relayout()
    local rows = {}
    for i, it in ipairs(d.items) do
      rows[i] = { _n = i, itemName = it.name, itemID = it.itemID, link = it.link, sales = it.sales, avg = it.avg,
        median = it.median, avgRelists = it.avgRelists }
    end
    sortRows(rows, ttList.sortKey, ttList.sortAsc)
    tt.rows = rows
    ttList:SetRows(rows)
    ttNote:SetText(A.L["Dim: under %s sales."]:format(MIN_ITEM_SALES)
      .. (d.unknown > 0 and ("  " .. A.L["%s of %s sales left out of the times: not matched to a posting"]:format(d.unknown, d.sales)) or ""))
  end

  -- ## When to post (sale rate by posting time, sales by time of sale, sale rate by auction length) ----------------------
  local bt = section("timing")
  bt.mode = "rate"
  local modes = {}
  -- quiet: only switch; the caller refreshes
  local function setMode(m, quiet)
    bt.mode = m
    for k, b in pairs(modes) do b:SetSelected(k == m) end
    if not quiet then bt.Refresh() end
  end
  bt.SetView = setMode -- an old section key opens its part (Stats.ALIAS_VIEWS)
  modes.rate = S.FitWidth(S.Button(bt, A.L["Sale rate by posting time"], 170, nil, function() setMode("rate") end), 170)
  modes.rate:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, 0)
  modes.sales = S.FitWidth(S.Button(bt, A.L["Sales by time of sale"], 150, nil, function() setMode("sales") end), 150)
  modes.sales:SetPoint("LEFT", modes.rate, "RIGHT", 6, 0)
  modes.length = S.FitWidth(S.Button(bt, A.L["By auction length"], 130, nil, function() setMode("length") end), 130)
  modes.length:SetPoint("LEFT", modes.sales, "RIGHT", 6, 0)
  modes.rate:SetSelected(true)
  local rateBox = CreateFrame("Frame", nil, bt)
  rateBox:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, -30)
  rateBox:SetPoint("BOTTOMRIGHT", bt, "BOTTOMRIGHT", 0, 0)
  bt.rateBox = rateBox
  bt.salesBox = CreateFrame("Frame", nil, bt) -- filled by StatsPage
  bt.salesBox:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, -30)
  bt.salesBox:SetPoint("BOTTOMRIGHT", bt, "BOTTOMRIGHT", 0, 0)
  bt.salesBox:Hide()
  bt.lengthBox = CreateFrame("Frame", nil, bt) -- filled by CounterpartiesPanel
  bt.lengthBox:SetPoint("TOPLEFT", bt, "TOPLEFT", 0, -30)
  bt.lengthBox:SetPoint("BOTTOMRIGHT", bt, "BOTTOMRIGHT", 0, 0)
  bt.lengthBox:Hide()

  -- Row of sale-rate bars (n slots) in a titled area. Set(buckets, best).
  local function rateBars(parent, titleText, n, labelEvery)
    local box = CreateFrame("Frame", nil, parent)
    local head = S.Heading(box, titleText, "section", { rule = false })
    head:SetPoint("TOPLEFT", box, "TOPLEFT", 0, 0)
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
        tip(self, b.label, { plural(b.posts, A.L["posting"], A.L["postings"]) .. ", " .. plural(b.units, A.L["unit"], A.L["units"]),
          A.L["Sold %s, expired %s, cancelled %s"]:format(b.soldQty, b.expiredQty, b.cancelledQty),
          A.L["Sale rate %s"]:format(pctText(b.saleRate) or "-"),
          b.qualifies and "" or b.posts < A.StatsMore.MIN_POSTS and A.L["Under %s postings: not ranked"]:format(A.StatsMore.MIN_POSTS)
            or A.L["Under %s sold or expired: not ranked"]:format(A.StatsMore.MIN_FINISHED) })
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
        if not b.qualifies then bh = math.min(bh, 4) end -- too few postings to rank: a stub, the tooltip has the numbers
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
  local hours = rateBars(rateBox, A.L["Sale rate by hour posted (computer time)"], 24, function(i) return (i - 1) % 3 == 0 end)
  hours:SetPoint("TOPLEFT", rateBox, "TOPLEFT", 0, 0)
  hours:SetPoint("BOTTOMRIGHT", rateBox, "RIGHT", 0, 6)
  local btNote = textBlock(rateBox, nil, "foot", 6)
  local days = rateBars(rateBox, A.L["Sale rate by weekday posted"], 7, function() return true end)
  days:SetPoint("TOPLEFT", rateBox, "LEFT", 0, -6)
  days:SetPoint("BOTTOMRIGHT", btNote, "TOPRIGHT", 0, 4)
  bt.hours, bt.days = hours, days

  function bt.Refresh(st)
    st = st or page.stats
    local sales, length = bt.mode == "sales", bt.mode == "length"
    rateBox:SetShown(bt.mode == "rate")
    bt.salesBox:SetShown(sales)
    bt.lengthBox:SetShown(length)
    if sales then
      if st and bt.RefreshSales then bt.RefreshSales(st) end
      return
    elseif length then
      if bt.RefreshLength then bt.RefreshLength() end
      return
    end
    local d = data("BestTimes")
    hours.Set(d.hours, d.bestHour)
    days.Set(d.weekdays, d.bestWeekday)
    hours.hint:SetText(d.bestHour and A.L["best %s, %s"]:format(d.bestHour.label, pctText(d.bestHour.saleRate)) or A.L["no hour has enough postings yet"])
    days.hint:SetText(d.bestWeekday and A.L["best %s, %s"]:format(d.bestWeekday.label, pctText(d.bestWeekday.saleRate)) or A.L["no weekday has enough postings yet"])
    btNote:SetText(A.L["Bar: share sold. Number: postings. Short grey bar: under %s postings, or under %s sold or expired, too few to rank."]:format(d.minPosts, d.minFinished)
      .. (d.unattributedSales > 0 and ("  " .. A.L["%s sales without a posting left out."]:format(d.unattributedSales)) or ""))
  end

  -- ## Vs market ------------------------------------------------------------------------------------
  local mk = section("market")
  local mkList = UI.CreateList(mk, {
    { key = "label", title = A.L["Your price vs market value"], weight = 1, nosort = true, text = function(r) return r.label end },
    { key = "sales", title = A.L["Sales"], width = 60, align = "RIGHT", nosort = true, text = function(r) return tostring(r.sales) end },
    { key = "qty", drop = 1, title = A.L["Units"], width = 60, align = "RIGHT", nosort = true, text = function(r) return tostring(r.qty) end },
    { key = "time", title = A.L["Avg time to sell"], width = 120, align = "RIGHT", nosort = true, text = function(r) return duration(r.avgTimeToSell) end },
    { key = "rate", title = A.L["Sale rate"], width = 100, kind = "bar", nosort = true, value = function(r) return r.saleRate end },
  }, { id = "stats.market", sortKey = "none", rowH = 34, minFlex = 170 })
  mkList.frame:SetPoint("TOPLEFT", mk, "TOPLEFT", 0, 0)
  mkList.frame:SetPoint("TOPRIGHT", mk, "TOPRIGHT", 0, 0)
  local function mkPlace() mkList.frame:SetHeight(mkList.headerH + 3 * mkList.rowH + 8) end
  mkPlace()
  S.OnRelayout(mkPlace)
  local mkNote = note(mk)
  mkNote:SetPoint("TOPLEFT", mkList.frame, "BOTTOMLEFT", 2, -12)
  local mkExplain = note(mk)
  mkExplain:SetPoint("TOPLEFT", mkNote, "BOTTOMLEFT", 0, -10)
  -- Undercut regret (PriceCurve.Regret on the table's own buckets): only with enough resolved sales and expiries
  -- on both sides.
  local mkRegret = S.Text(mk, S.FONT, "LEFT", C.text)
  mkRegret:SetPoint("RIGHT", mk, "RIGHT", -2, 0)
  mkRegret:SetWordWrap(true)
  mkRegret:SetPoint("TOPLEFT", mkExplain, "BOTTOMLEFT", 0, -12)
  mk.regret = mkRegret

  function mk.Refresh()
    local d = data("VsMarket")
    mkList:SetRows(d.buckets)
    local explain = A.L["Your price vs that day's market value.\nSales and expiries only."]
    if A.Mode.Pro() then explain = explain .. "\n" .. A.L["Sale rate = sold / (sold + expired)"] end
    mkExplain:SetText(explain)
    if d.priced + d.unpriced == 0 then
      mkNote:SetText(A.L["No sales in this range."])
    else
      local cov = tint(pctText(d.coverage or 0), d.coverage and d.coverage >= 0.8 and "green" or "orange")
      local fails = d.failedPriced + d.failedUnpriced
      mkNote:SetText(fails > 0
        and A.L["%s of sales (%s of %s) and %s of %s expiries have a market value to compare with. The rest are left out."]:format(
          cov, d.priced, d.priced + d.unpriced, d.failedPriced, fails)
        or A.L["%s of sales (%s of %s) have a market value to compare with. The rest are left out."]:format(cov, d.priced, d.priced + d.unpriced))
    end
    local c = page.cache
    if c.Regret == nil then c.Regret = A.PriceCurve.Regret(d) end
    local r = c.Regret
    if r.enough then
      mkRegret:SetText(A.L["Below market (<90%%): %s sold. At 90%% or above: %s. Left on the table ~%s; %s of those sales likely sold anyway."]:format(
        tint(pctText(r.under.sellThrough or 0), "gold"), tint(pctText(r.above.sellThrough or 0), "gold"),
        tint(U.CoinsShort(r.givenUp), r.givenUp > 0 and "red" or "dim"), r.likely))
    else
      mkRegret:SetText("")
    end
  end

  -- ## Fees -------------------------------------------------------------------------------------------
  local fs = section("fees")
  local FROW = 30
  local fdefs = {
    { "cut", A.L["AH cut"], "cutPct", "cut", "red" },
    { "lost", A.L["Deposits lost"], "depositLostPct", "depositLost", "red" },
    { "exp", "   " .. A.L["expired postings"], nil, "depositLostExpired", "orange", true },
    { "can", "   " .. A.L["cancelled postings"], nil, "depositLostCancelled", "orange", true },
    { "paid", A.L["Deposits paid on postings"], "depositPaidPct", "depositPaid", "grey" },
    { "open", "   " .. A.L["still on open postings"], nil, "depositOpen", "grey", true },
    { "back", A.L["Deposits refunded on sales"], "depositBackPct", "depositBack", "green" },
    { "fee", A.L["Cancel fees"], "cancelFeesPct", "cancelFees", "red" },
    { "tot", A.L["Total fees (AH cut, deposits lost, cancel fees)"], "totalPct", "total", "gold" },
  }
  H.subheading(fs, A.L["Where the fees go"], 0, 0)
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
    -- a label cut short to leave the bar its room shows in full on hover
    r:EnableMouse(true)
    r:SetScript("OnEnter", function(self) if self.cut then tip(self, (self.label:GetText():gsub("^%s+", ""))) end end)
    r:SetScript("OnLeave", hideTip)
    fs.rows[d[1]] = r
  end
  -- the bars start after the widest label at the current text size, but a label never takes the bar's last
  -- FMIN_BAR px: right of the bar sit the value and the percent (180 px), left of it the label and a 14 px gap
  local FMIN_BAR = 40
  local function fPlace()
    local w = 0
    for _, r in pairs(fs.rows) do w = math.max(w, math.ceil(r.label:GetUnboundedStringWidth())) end
    local room = (fs:GetWidth() or 0) - 180 - 14 - FMIN_BAR
    if room > 0 and w > room then w = math.floor(room) end
    for _, r in pairs(fs.rows) do
      r.label:SetWidth(w + 2)
      r.cut = r.label:GetUnboundedStringWidth() > w + 2
      r.bar:SetPoint("LEFT", r, "LEFT", w + 14, 0)
    end
  end
  fPlace()
  S.OnTextSize(fPlace)
  fs:HookScript("OnSizeChanged", fPlace)
  local fnote = note(fs)
  fnote:SetPoint("TOPLEFT", fs, "TOPLEFT", 2, -(26 + #fdefs * FROW + 14))
  fnote:SetText(A.L["Percent of gross sales.\nDeposit lost on expiry or cancel.\nStill on open postings = paid - refunded - lost; below zero, refunds of postings from before the range.\nGold flow's deposit step is refunded - paid."])

  function fs.Refresh()
    local d = data("Fees")
    fs.gross:SetText(A.L["Gross sales %s"]:format(inn(d.gross)) .. (d.gross > 0 and tint("  = 100%", "muted") or ""))
    for _, def in ipairs(fdefs) do
      local r = fs.rows[def[1]]
      local v = d[def[4]] or 0
      local p = def[3] and d[def[3]] or (d.gross > 0 and v / d.gross or nil)
      if def[1] == "open" then -- paid - refunded - lost: below zero when refunds of older postings outweigh it
        r.value:SetText(tint((v < 0 and "-" or "") .. U.CoinsShort(math.abs(v)), "muted"))
      else
        r.value:SetText((def[5] == "green" or v < 0) and inn(math.abs(v)) or out(v))
      end
      r.pct:SetText(p and pctText(p, 1) or "")
      r.bar:Set(0, p and math.max(0, math.min(1, p)) or 0, def[5])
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
    { key = "title", title = A.L["Category"], weight = 1, nosort = true, text = function(r)
        return S.Color(r.title, r.isClass and "text" or "muted")
      end },
    { key = "items", drop = 2, title = A.L["Items"], width = 50, align = "RIGHT", nosort = true, text = function(r) return tostring(r.items) end },
    { key = "sold", title = A.L["Sold"], width = 56, align = "RIGHT", nosort = true, text = function(r) return tostring(r.soldQty) end },
    { key = "gross", title = A.L["Gross"], width = 84, align = "RIGHT", nosort = true, text = function(r) return inn(r.gross) end },
    { key = "net", title = A.L["Sales net"], tip = A.L["Gross sales minus the AH cut, deposits lost and cancel fees. Purchases are not taken off."],
      width = 84, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.net) end },
    { key = "rate", drop = 1, title = A.L["Sale rate"], width = 100, kind = "bar", nosort = true, value = function(r) return r.saleRate end },
  }, { id = "stats.sessions", minFlex = 150, sortKey = "none", rowH = 26,
    onTooltip = function(r, t)
      S.TipOn(t):Title(r.name)
        :Data(A.L["Sold"], plural(r.soldQty, A.L["unit"], A.L["units"])):Data(A.L["Expired"], tostring(r.expiredQty)):Data(A.L["Cancelled"], tostring(r.cancelledQty))
        :Gap():Money(A.L["AH cut"], r.cut):Money(A.L["Deposits lost"], r.depositLost):Money(A.L["Spent"], r.spent)
    end,
    onClick = function(r)
      if r.isClass then
        cs.open[r.key] = not cs.open[r.key]
        csList:SetRows(catRows(cs.data))
      end
    end, emptyText = A.L["No items traded in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }) })
  csList.frame:SetPoint("TOPLEFT", cs, "TOPLEFT", 0, 0)
  csList.frame:SetPoint("BOTTOMRIGHT", cs, "BOTTOMRIGHT", 0, 0)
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
  local KPI = { { "value", A.L["Net worth"] }, { "gold", A.L["Cash"] }, { "items", A.L["Items"] } }
  for _, k in ipairs(CATS) do KPI[#KPI + 1] = { k, CAT_LABEL[k] } end
  local KPI_SHORT = { value = A.L["Worth"], mat = A.L["Mats"], cons = A.L["Cons"] }
  for i, d in ipairs(KPI) do ch.kpis[i] = newCell(chRow, d[2], nil, KPI_SHORT[d[1]]); ch.kpis[i].key = d[1] end
  layoutCells(chRow, ch.kpis)

  local function worthMoney(v) return v == nil and tint(UI.UNKNOWN, "dim") or money(v) end
  H.subheading(ch, A.L["By character"], 0, 62 + 10)
  local wcols = {
    { key = "char", title = A.L["Character"], weight = 1, firstAsc = true, text = function(r) return r.char end },
    { key = "gold", drop = 4, title = A.L["Cash"], width = 76, align = "RIGHT", text = function(r) return money(r.gold) end },
    { key = "items", drop = 3, title = A.L["Items"], width = 76, align = "RIGHT", text = function(r) return money(r.items) end },
  }
  local CAT_SHORT = { mat = A.L["Mats"], gear = A.L["Gear"], cons = A.L["Cons"], other = A.L["Other"] }
  for _, k in ipairs(CATS) do
    wcols[#wcols + 1] = { key = k, drop = k == "other" and 2 or nil, title = CAT_SHORT[k], width = 72, align = "RIGHT", text = function(r) return worthMoney(r[k]) end }
  end
  wcols[#wcols + 1] = { key = "value", title = A.L["Net worth"], width = 84, align = "RIGHT",
    text = function(r) return S.Color(U.CoinsShort(r.value), "gold") end }
  wcols[#wcols + 1] = { key = "share", drop = 1, title = A.L["Share"], width = 100, kind = "bar", color = "gold", value = function(r) return r.share end }
  local worthList
  worthList = UI.CreateList(ch, wcols, { id = "stats.worth", minFlex = 130, sortKey = "value", sortAsc = false, rowH = 26,
    onSort = function(k, asc) if ch.worthRows then sortRows(ch.worthRows, k, asc); worthList:SetRows(ch.worthRows) end end,
    onClick = function(r) UI.state.char = UI.state.char ~= r.char and r.char or nil; UI.ChangedNow() end, -- again: all characters
    isSelected = function(r) return UI.state.char == r.char end,
    onTooltip = function(r, t)
      t = S.TipOn(t)
      t:Title(r.char)
      if (r.mail or 0) > 0 then t:Money(A.L["Gold in the mailbox"], r.mail) end
      if not r.parts then t:Foot(A.L["Shown after next login"]) end
      t:Foot(A.L["Updated %s"]:format(U.Ago(math.max(0, time() - r.t))))
      t:Hint("click", UI.state.char == r.char and A.L["show all characters"] or A.L["show only this character"])
    end,
    emptyText = A.L["No net worth recorded yet: log in and open your bags"] })
  worthList.frame:SetPoint("TOPLEFT", ch, "TOPLEFT", 0, -(62 + 32))
  worthList.frame:SetPoint("TOPRIGHT", ch, "TOPRIGHT", 0, -(62 + 32))
  ch.worthList = worthList

  local ahHead = S.Heading(ch, "", "section", { rule = false })
  ahHead:SetPoint("TOPLEFT", worthList.frame, "BOTTOMLEFT", 0, -12)
  local chList
  chList = UI.CreateList(ch, {
    { key = "name", title = A.L["Character"], weight = 1, firstAsc = true, text = function(r) return r.name end },
    { key = "gross", title = A.L["Gross"], width = 80, align = "RIGHT", text = function(r) return inn(r.gross) end },
    { key = "net", title = A.L["AH net"], tip = A.L["AH gold in minus out: sales and deposit refunds, less the AH cut, deposits, purchases and cancel fees."],
      width = 80, align = "RIGHT", text = function(r) return S.Signed(r.net) end },
    { key = "soldQty", title = A.L["Units sold"], width = 64, align = "RIGHT", text = function(r) return tostring(r.soldQty) end },
    { key = "posts", drop = 4, title = A.L["Postings"], width = 50, align = "RIGHT", text = function(r) return tostring(r.posts) end },
    { key = "failed", drop = 2, title = A.L["Expired / cancelled"], width = 90, align = "RIGHT", text = function(r) return r.expiredCount .. " / " .. r.cancelledCount end },
    { key = "avgSale", drop = 3, title = A.L["Avg per sale"], width = 80, align = "RIGHT", text = function(r) return money(r.avgSale) end },
    { key = "saleRate", drop = 1, title = A.L["Sale rate"], width = 100, kind = "bar", value = function(r) return r.saleRate end },
  }, { id = "stats.characters", minFlex = 130, sortKey = "gross", sortAsc = false, rowH = 28,
    onSort = function(k, asc) if ch.rows then sortRows(ch.rows, k, asc); chList:SetRows(ch.rows) end end,
    onTooltip = function(r, t)
      S.TipOn(t):Title(r.name)
        :Data(A.L["Sales"], tostring(r.soldCount)):Data(A.L["Units sold"], tostring(r.soldQty))
        :Gap():Money(A.L["AH cut"], r.cut):Money(A.L["Deposits lost"], r.depositLost):Money(A.L["Spent"], r.spent)
    end,
    emptyText = A.L["No AH activity in this range"], emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }) })
  chList.frame:SetPoint("TOPLEFT", ahHead, "BOTTOMLEFT", 0, -8)
  chList.frame:SetPoint("BOTTOMRIGHT", ch, "BOTTOMRIGHT", 0, 0)
  ch.ahList = chList

  -- The net worth list shows every character, leaving the AH list room for at least three rows.
  local function fitWorth()
    local n = math.max(1, #(ch.worthRows or {}))
    local h = ch.scroll and ch.scroll:GetHeight() or 0 -- the body's room: the section's own height follows its content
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
      local value, sub, short -- short: the sub line for a narrow cell
      if #pc == 0 then
        value, sub = dash(), ""
      elseif k == "value" then
        value, sub = S.Color(U.CoinsShort(v), "gold"), plural(#pc, A.L["char"], A.L["chars"])
      elseif k == "gold" or k == "items" then
        value = money(v)
        if acc.value > 0 then short = pctText(v / acc.value); sub = A.L["%s share"]:format(short) else sub = "" end
      elseif v == nil then
        value, sub, short = tint(UI.UNKNOWN, "dim"), A.L["after each character's next login"], A.L["next login"]
      else
        value = money(v)
        if withParts < #pc then
          short = withParts .. "/" .. #pc; sub = A.L["%s chars"]:format(short)
        elseif acc.items > 0 then
          short = pctText(v / acc.items); sub = A.L["%s of items"]:format(short)
        else
          sub = ""
        end
      end
      cell.value:SetText(value)
      cell:SetSub(sub, short)
    end
    chRow.Relayout()
    local wrows = {}
    for i, d in ipairs(pc) do
      local r = { _n = i, char = d.char, gold = d.gold, items = d.items, mail = d.mail, value = d.value, t = d.t, parts = d.parts,
        share = acc.value > 0 and d.value / acc.value or 0 }
      for _, k in ipairs(CATS) do r[k] = d.parts and d.parts[k] end
      wrows[i] = r
    end
    sortRows(wrows, worthList.sortKey, worthList.sortAsc)
    ch.worthRows = wrows
    fitWorth() -- before the rows go in: the rows on screen then note their widths, not only the ones the old height showed
    worthList:SetRows(wrows)

    ahHead:SetText(A.L["Where it came from: AH, %s"]:format((UI.RANGE_NAME and UI.RANGE_NAME[UI.Range()]) or UI.Range()))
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
  local flRow = CreateFrame("Frame", nil, fl)
  flRow:SetPoint("TOPLEFT", fl, "TOPLEFT", 0, 0)
  flRow:SetPoint("TOPRIGHT", fl, "TOPRIGHT", 0, 0)
  flRow:SetHeight(62)
  fl.kpis = {}
  for i, l in ipairs({ A.L["Flip profit"], A.L["Win rate"], A.L["Average ROI"], A.L["Average hold"], A.L["Open positions"] }) do
    fl.kpis[i] = newCell(flRow, l)
  end
  layoutCells(flRow, fl.kpis)
  local flSummary = textBlock(fl, S.FONT, flRow, 8)
  local flNote = textBlock(fl, nil, "foot", 6)
  local function flList(titleText, rightSide, idKey)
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
      { key = "itemName", title = A.L["Item"], weight = 1, kind = "item", nosort = true },
      { key = "flips", title = A.L["Flips"], width = 44, align = "RIGHT", nosort = true, drop = 1, text = function(r) return tostring(r.flips) end },
      { key = "profit", title = A.L["Profit"], width = 90, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.profit) end },
      { key = "roi", title = A.L["ROI"], width = 56, align = "RIGHT", nosort = true,
        text = function(r) return r.roi and string.format("%+.0f%%", r.roi) or "" end },
    }, { id = "stats.items." .. idKey, sortKey = "none", rowH = 28, onClick = function(d) H.openMarket(d) end,
      emptyText = A.L["No flips in this range"], emptyHint = function() return UI.FilterHint({ range = true, noAH = true }) end, emptyAction = UI.ShowAllAction({ range = true, noAH = true }) })
    list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    list.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    return list
  end
  local flBest, flWorst = flList(A.L["Best items"], false, "best"), flList(A.L["Worst items"], true, "worst")
  flNote:SetText(A.L["A flip: selling units you bought on the AH (oldest first).\nProfit = sale - AH cut - price paid - deposits lost\nROI = profit / cost"])
  local function holdText(sec)
    if not sec then return "-" end
    if sec < 3600 then return A.L["<1h"] end
    if sec < 48 * 3600 then return A.L["%.1fh"]:format(sec / 3600) end
    return A.L["%.1fd"]:format(sec / 86400)
  end
  function fl.Refresh()
    local d = flipData()
    local sm = d.summary
    local none = sm.count == 0
    local k = fl.kpis
    k[1].value:SetText(none and dash() or S.Signed(sm.profit))
    k[1]:SetSub("")
    k[2].value:SetText(none and dash() or tint(pctText(sm.winRate) or "-", "text"))
    k[2]:SetSub(not none and A.L["%s won, %s lost"]:format(sm.wins, sm.losses) or "")
    k[3].value:SetText(none and dash() or tint(sm.avgROI and string.format("%+.0f%%", sm.avgROI) or "-", "text"))
    k[3]:SetSub("")
    k[4].value:SetText(none and dash() or tint(holdText(sm.avgHold), "text"))
    k[4]:SetSub("")
    k[5].value:SetText(sm.openCount > 0 and tostring(sm.openCount) or dash())
    k[5]:SetSub(sm.openCount > 0 and A.L["cost %s"]:format(U.CoinsShort(sm.openCost)) or "")
    flRow.Relayout()
    local lines = {}
    if sm.unrealised then
      lines[#lines + 1] = A.L["Unrealised %s: the open positions sold at today's market value, after the AH cut"]:format(S.Signed(sm.unrealised))
    end
    if sm.unmatchedQty > 0 then
      lines[#lines + 1] = tint(A.L["%s sold without a matching purchase (not flips)"]:format(plural(sm.unmatchedQty, A.L["unit"], A.L["units"])), "dim")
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
  local cfHead = H.subheading(cf, A.L["By crafted item"], 0, 0)
  cfHead:ClearAllPoints()
  cfHead:SetPoint("TOPLEFT", cfSummary, "BOTTOMLEFT", 0, 0)
  local cfNote = textBlock(cf, nil, "foot", 6)
  local function cfOpen(d) if d.itemID then UI.PeekItem(d.itemID) end end
  local cfList = UI.CreateList(cf, {
    { key = "itemName", title = A.L["Item"], weight = 1, kind = "item", nosort = true },
    { key = "made", title = A.L["Made"], width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.made) end },
    { key = "sold", title = A.L["Sold"], width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.sold) end },
    { key = "held", title = A.L["Held"], width = 48, align = "RIGHT", nosort = true, text = function(r) return tostring(r.held) end },
    { key = "profit", title = A.L["Profit"], width = 90, align = "RIGHT", nosort = true,
      text = function(r) return r.profit and (S.Signed(r.profit) .. (r.estimated and tint("*", "gold") or "")) or "-" end },
    { key = "perHour", title = A.L["Per hour"], width = 80, align = "RIGHT", nosort = true, text = function(r) return r.perHour and S.Signed(r.perHour) or "-" end },
  }, { id = "stats.crafts", sortKey = "none", rowH = 28, onClick = cfOpen, emptyText = A.L["No crafts in this range. Crafts are recorded while a profession window is open."],
    emptyHint = function() return UI.FilterHint({ range = true }) end, emptyAction = UI.ShowAllAction({ range = true }) })
  cfList.frame:SetPoint("TOPLEFT", cfHead, "BOTTOMLEFT", 0, -8)
  cf.list = cfList
  cfNote:SetText(A.L["Sold: units sold since the first craft. Held: bags, bank, mail and postings.\nProfit = sales - AH cut - reagent cost at craft time\n* = older crafts, reagents at today's prices\nPer hour = profit / crafting time"])
  cfList.frame:SetPoint("RIGHT", cf, "RIGHT", 0, 0)
  cfList.frame:SetPoint("BOTTOM", cfNote, "TOP", 0, 10)
  function cf.Refresh()
    local d = craftData()
    if #d.items == 0 then
      cfSummary:SetText("") -- the empty list says it
      cfList:SetRows({})
      return
    end
    local lines = {}
    lines[1] = A.L["Made %s    Sold %s    Held %s"]:format(tint(tostring(d.made), "text"), tint(tostring(d.sold), "text"), tint(tostring(d.held), "text"))
    lines[2] = (d.estimated and A.L["Profit (partly estimated) %s"] or A.L["Realised profit %s"]):format(S.Signed(d.profit)) .. "    " .. A.L["Per craft hour %s"]:format(d.perHour and S.Signed(d.perHour) or tint("-", "dim"))
    lines[3] = tint(plural(#d.sessions, A.L["crafting session"], A.L["crafting sessions"]) .. ", " .. A.L["%.1fh"]:format(d.hours), "dim")
    cfSummary:SetText(table.concat(lines, "\n"))
    local rows = {}
    for i, r in ipairs(d.items) do
      local get = (C_Item and C_Item.GetItemInfo) or GetItemInfo
      local name = get and get(r.itemID)
      rows[i] = { itemName = name or A.L["item %s"]:format(r.itemID), itemID = r.itemID, made = r.made, sold = r.sold, held = r.held,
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
  -- the names Filters uses: the faction AH is "Alliance AH" or "Horde AH" when one is picked
  local function bwName(k)
    if k == "blackwater" then return A.L["%s AH"]:format(UI.AH_LABEL.blackwater) end
    if k == "unknown" then return A.L["Unknown AH"] end
    local ah = UI.state.ah
    return (ah == "Alliance" or ah == "Horde") and A.L["%s AH"]:format(UI.AH_LABEL[ah]) or A.L["Alliance/Horde AH"]
  end
  local bwHead = H.subheading(bw, A.L["Profit by AH"], 0, 0)
  local bwTable = UI.CreateList(bw, {
    { key = "name", title = A.L["AH"], weight = 1, nosort = true, text = function(r) return r.name end },
    { key = "net", title = A.L["AH net"], tip = A.L["AH gold in minus out: sales and deposit refunds, less the AH cut, deposits, purchases and cancel fees."],
      width = 90, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.net) end },
    { key = "gross", title = A.L["Gross"], width = 90, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.gross) end },
    { key = "cut", title = A.L["AH cut"], width = 80, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.cut) end },
    { key = "cutPct", title = A.L["AH cut %"], width = 56, align = "RIGHT", nosort = true, text = function(r) return pctText(r.cutPct, 1) or "" end },
    { key = "dep", title = A.L["Deposits paid"], width = 96, align = "RIGHT", nosort = true, text = function(r) return U.CoinsShort(r.depositPaid) end },
    { key = "sold", title = A.L["Sold"], width = 50, align = "RIGHT", nosort = true, text = function(r) return tostring(r.soldCount) end },
  }, { id = "stats.blackwater", minFlex = 130, sortKey = "none", rowH = 24, emptyText = A.L["No AH sales or purchases in this range"],
    -- PerAH splits rows by AH, but still applies a selected faction to the records.
    emptyHint = function() return UI.FilterHint({ range = true, noAH = UI.state.ah == "blackwater" }) end,
    emptyAction = UI.ShowAllAction(function() return { range = true, noAH = UI.state.ah == "blackwater" } end) })
  bwTable.frame:SetPoint("TOPLEFT", bw, "TOPLEFT", 0, -24)
  bwTable.frame:SetPoint("TOPRIGHT", bw, "TOPRIGHT", 0, -24)
  local function bwPlace() bwTable.frame:SetHeight(bwTable.headerH + 3 * bwTable.rowH + 6) end
  bwPlace()
  S.OnRelayout(bwPlace)
  local bwPremium = textBlock(bw, S.FONT, bwTable.frame, 10)
  bwPremium:SetPoint("TOPLEFT", bwTable.frame, "BOTTOMLEFT", 0, -8)
  bwPremium:SetPoint("TOPRIGHT", bwTable.frame, "BOTTOMRIGHT", 0, -8)
  local bwNote = textBlock(bw, nil, "foot", 6)
  local function bwList(titleText, rightSide, idKey)
    local box = CreateFrame("Frame", nil, bw)
    if rightSide then
      box:SetPoint("TOPLEFT", bwPremium, "BOTTOM", 6, 0)
      box:SetPoint("BOTTOMRIGHT", bwNote, "TOPRIGHT", 0, 4)
    else
      box:SetPoint("TOPLEFT", bwPremium, "BOTTOMLEFT", 0, 0)
      box:SetPoint("BOTTOMRIGHT", bwNote, "TOP", -6, 4)
    end
    H.subheading(box, titleText, 0, 0)
    local function open(d) if d.itemID then UI.PeekItem(d.itemID) end end
    local list = UI.CreateList(box, {
      { key = "itemName", title = A.L["Item"], weight = 1, kind = "item", nosort = true },
      { key = "buy", title = A.L["Buy"], width = 64, align = "RIGHT", nosort = true, text = function(r) return U.CoinsUnit(r.buy) end },
      { key = "profit", title = A.L["Profit"], width = 70, align = "RIGHT", nosort = true, text = function(r) return S.Signed(r.profit, U.CoinsUnit) end },
      { key = "roi", title = A.L["ROI"], width = 50, align = "RIGHT", nosort = true, text = function(r) return string.format("%+.0f%%", r.roi * 100) end },
      { key = "conf", drop = 1, title = A.L["Data"], width = 52, align = "RIGHT", nosort = true, text = function(r) return U.ConfText(r.confidence) end },
    }, { id = "stats.blackwater." .. idKey, sortKey = "none", rowH = 28, onClick = open,
      emptyText = A.L["No items with a profit"] })
    list.frame:SetPoint("TOPLEFT", box, "TOPLEFT", 0, -24)
    list.frame:SetPoint("BOTTOMRIGHT", box, "BOTTOMRIGHT", 0, 0)
    return list
  end
  local bwToHome, bwToBW = bwList(A.L["Buy on Blackwater, sell at the faction AH"], false, "toHome"), bwList(A.L["Buy at the faction AH, sell on Blackwater"], true, "toBW")
  local bwEmpty = note(bw)
  bwEmpty:SetPoint("TOPLEFT", bwPremium, "BOTTOMLEFT", 2, 0)
  bwEmpty:SetText(A.L["Visit a Blackwater auctioneer and scan to collect prices."])
  function bw.Refresh()
    local d = bwData()
    bwNote:SetText(A.L["Profit per unit = sell price x (1 - AH cut) - buy price. AH cut: %d%% faction AH, %d%% Blackwater.\nPrices and candidates: market value now, whatever the range. Deposits not counted.\nData (per item): high = priced on 3+ days on both AHs, medium = 3+ days on each, low = fewer.\nBlackwater sells less, so a posting may not sell. Unknown AH: records saved without an AH."]
      :format(math.floor(U.Cut("faction") * 100 + 0.5), math.floor(U.Cut("blackwater") * 100 + 0.5)))
    local rows = {}
    for _, k in ipairs(A.Blackwater.AH_ORDER) do
      local o = d.perAH[k]
      if not o.empty then
        local r = { name = bwName(k) }
        for f, v in pairs(o) do r[f] = v end
        rows[#rows + 1] = r
      end
    end
    bwTable:SetRows(rows)
    local pr = d.premium
    local hasData = d.cand.count > 0
    if pr.median then
      bwPremium:SetText(A.L["Blackwater premium %s (median of %s on both AHs; %s confidence: 10+ items high, 4+ medium)"]:format(tint(string.format("%+.0f%%", pr.median * 100), "gold"),
        plural(pr.count, A.L["item"], A.L["items"]), U.ConfText(pr.confidence)))
    else
      bwPremium:SetText(tint(A.L["Blackwater premium: no item priced on both AHs"], "dim"))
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
    local min = A.Market.MinDealProfit()
    local empty = min > 0 and A.L["No items with a profit of %s or more (under Min profit hidden)"]:format(U.CoinsShort(min))
      or A.L["No items with a profit"]
    bwToHome:SetEmptyText(empty); bwToBW:SetEmptyText(empty)
    bwToHome:SetRows(conv(d.cand.toHome, "bw"))
    bwToBW:SetRows(conv(d.cand.toBW, "home"))
  end

  -- ## Headlines and header text -----------------------------------------------------------------------------
  -- text, colour token and an optional tip for the section list (nil for sections StatsPage answers itself). Cheap: the numbers come
  -- from the Stats.Compute result (Timing's best post hour is one StatsMore call per view and data version); Flips,
  -- Crafts and Blackwater need a calculation of their own and show "..." (with a tip) until the section has been
  -- opened (its data is in page.cache); Before & after shows "-" until then.
  local PENDING, PENDING_TIP = "...", A.L["Open this section to calculate it."]
  local ST_PEAK = A.Stats.PeakIndex
  function page:ExtraHead(key)
    local st, c = self.stats, self.cache
    if not st then return nil end
    if key == "tts" then
      local m = st.listings.medianTimeToSell
      return m and duration(m) or "-", m and "text" or "dim"
    elseif key == "money" then
      return A.Stats.SignedCoins(data("GoldFlow").total.net) -- the all-gold total the page leads with, not the AH net
    elseif key == "fees" then
      local T = st.totals
      local t = T.cut + T.depositLost + T.cancelFees
      return t > 0 and U.CoinsShort(t) or "0", t > 0 and "red" or "dim"
    elseif key == "timing" then
      if st.empty then return nil end
      local b = data("BestTimes").bestHour -- the best hour to post; none yet falls back to the peak sale hour, and says so
      if b then return hourText(b.index), "gold", A.L["Best hour to post, by sale rate (computer time)."] end
      local i = ST_PEAK(st.hour)
      if i then
        return hourText(tonumber(st.hour[i].label)), "muted",
          A.L["No hour has enough postings yet, so this is the hour with the most gold sold (computer time)."]
      end
      return "-", "dim"
    elseif key == "blackwater" then
      local d = c.Blackwater
      if not d then return PENDING, "muted", PENDING_TIP end
      local m = d.premium.median
      return m and string.format("%+.0f%%", m * 100) or "-", m and "gold" or "dim"
    elseif key == "flips" then
      local d = c.Flips
      if not d then return PENDING, "muted", PENDING_TIP end
      local sm = d.summary
      if sm.count == 0 then return "-", "dim" end
      return (sm.profit > 0 and "+" or "") .. U.CoinsShort(sm.profit), sm.profit > 0 and "green" or sm.profit < 0 and "red" or "muted"
    elseif key == "crafts" then
      local d = c.Crafts
      if not d then return PENDING, "muted", PENDING_TIP end
      if #d.items == 0 then return "-", "dim" end
      -- one coin unit ("62s/h", not "62s 87c/h"): the section list's 84 px headline box holds it in every locale
      if not d.perHour then return tostring(d.made), "text", A.L["Units crafted: no crafting time recorded"] end
      return (d.perHour > 0 and "+" or "") .. A.L["%s/h"]:format(U.CoinsUnit(d.perHour)), d.perHour > 0 and "green" or d.perHour < 0 and "red" or "muted"
    elseif key == "phases" then
      local top = self:PhasesTop()
      if not top then return "-", "dim" end
      local v = top.row.R.closePct
      return string.format("%+.0f%%", v), v > 0 and "green" or v < 0 and "red" or "muted"
    elseif key == "market" or key == "categories" then return "", "dim" end
  end

  function page:ExtraDetail(key, st)
    if key == "blackwater" then return A.L["%s on both AHs"]:format(plural(bwData().cand.count, A.L["item"], A.L["items"])) end
    if key == "phases" then
      local top = page:PhasesTop()
      return top and A.L["Biggest move: %s"]:format(top.row.itemName) or ""
    end
    local T, L = st.totals, st.listings
    if st.empty and (key == "overview" or key == "categories") then return "" end
    if key == "overview" then return plural(T.soldCount, A.L["sale"], A.L["sales"])
    elseif key == "tts" then return T.soldCount > 0 and A.L["%s of sales timed"]:format(pctText(L.timedSales / T.soldCount)) or ""
    elseif key == "timing" then
      local best = data("ByDuration").best -- the auction length with the best sale rate over enough postings
      return plural(L.posts, A.L["posting"], A.L["postings"]) .. ", "
        .. (best and A.L["best length %sh"]:format(best.hours) or plural(L.soldCount, A.L["sale"], A.L["sales"]))
    elseif key == "market" then return ""
    elseif key == "fees" then return T.gross > 0 and A.L["%s of gross"]:format(pctText((T.cut + T.depositLost + T.cancelFees) / T.gross, 1)) or ""
    elseif key == "categories" then return plural(st.records.distinctItems, A.L["item"], A.L["items"])
    elseif key == "flips" then return plural(flipData().summary.count, A.L["flip"], A.L["flips"])
    elseif key == "crafts" then return A.L["%s crafted"]:format(plural(craftData().made, A.L["unit"], A.L["units"])) end
    return nil
  end
end

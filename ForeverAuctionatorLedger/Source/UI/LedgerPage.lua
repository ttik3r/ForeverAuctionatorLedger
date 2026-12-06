-- Ledger page (the default page): a search box that opens Market, five tiles (Today, This week, the range net,
-- On the AH, Change this week), the profit waterfall line, three panels side by side (net worth, profit curve,
-- since last login with the gold goal, winners, losers and profession cooldowns) and the most recent events,
-- as many as the page has room for. In Goblinomics a "From your tools" card (Ledger/ToolsCard.lua) sits under the
-- profit waterfall line: a line per module that is on and has something to say, two columns, each opening its tool.
-- Numbers come from Ledger/DeskData.lua and Query.Totals; nothing is computed here.
-- See docs/design.md, "UI v2: Trading desk" and docs/plan-modes.md.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local DD = A.DeskData

-- Row heights are the stock ones; Skin.RowH scales them for compact themes.
local RECENT_MAX, RECENT_ROW_H = 40, 17 -- the newest events shown, as many as there is room for
local WATERFALL_H = 22
local WL_ROWS, WL_ROW_H = 3, 16 -- winners and losers
local CD_ROWS = 4 -- profession cooldowns shown in the side panel
local WORTH_W, WORTH_W_MAX, WORTH_ROW_H, WORTH_STALE = 180, 380, 20, 7 * 86400
-- Net worth columns: cash, the holdings by category (Inventory.CATS), the total. A narrow panel keeps cash and the total.
local WORTH_COL_W, WORTH_NAME_MIN, WORTH_HEAD_H = 46, 56, 14
local WORTH_COLS = { { key = "gold", title = "CASH" }, { key = "mat", title = "MATS" }, { key = "gear", title = "GEAR" },
  { key = "cons", title = "CONS" }, { key = "other", title = "OTHER" }, { key = "value", title = "TOTAL" } }
local WORTH_COLS_NARROW = { WORTH_COLS[1], WORTH_COLS[6] }
-- The net worth widths are for the normal text size and grow with the small text.
local function worthScale() local _, size = S.Fonts.small:GetFont(); return math.max(1, (size or 10) / 10) end
local function worthColW() return math.ceil(WORTH_COL_W * worthScale()) end
local function worthFullW() return 8 + 12 + math.ceil(WORTH_NAME_MIN * worthScale()) + 6 * worthColW() end -- fits every column
local function worthBaseW() return math.ceil(WORTH_W * worthScale()) end
local GAP = 6

-- Tiles in one row, laid out by weight: the Ledger page's five, the Plan page's four.
function UI.KpiRow(parent, weights, gap)
  local row = CreateFrame("Frame", nil, parent)
  local tiles = {}
  for i = 1, #weights do tiles[i] = S.Kpi(row) end
  S.SplitH(row, tiles, weights, gap, function(i) return tiles[i]:MinWidth() end)
  return row, tiles
end

-- A tile whose label names the range ("Net · 7 days"); the label drops to the short chip ("7d") when the tile is
-- too narrow for the full one, and follows the tile's width.
local function rangedTile(tile, title, shortTitle)
  local range
  local function fit()
    if range then UI.FitRangeHeader(tile.label, tile:GetWidth() - 20, title, range, shortTitle) end
  end
  function tile:SetRanged(key, value, sub, accent, shortSub)
    range = key
    self:Set((shortTitle or title) .. " · " .. UI.ShortRangeName(key), value, sub, accent, shortSub)
    fit()
  end
  tile:HookScript("OnSizeChanged", fit)
end

-- The first four tiles: Today, This week, the range net and On the AH.
local function setMoneyTiles(tiles, db, now, range, char, extra)
  local TL = DD.Tiles(db, range, char, now, extra)
  local L = Q.OpenListings(db, now, char, extra)
  -- the change against the previous period, and the same without the period's name for a narrow tile
  local function vsPrev(ch, label)
    if ch.prev == nil then return S.Color("all recorded time", "muted") end
    if ch.diff == 0 then return S.Color("same as " .. label, "muted"), S.Color("same", "muted") end
    local short = S.Signed(ch.diff) .. (ch.pct and S.Color(" (" .. S.Pct(ch.pct, 0) .. ")", "muted") or "")
    return short .. S.Color(" vs " .. label, "muted"), short
  end
  local function tone(ch) return ch.net >= 0 and "green" or "red" end
  local sub, short = vsPrev(TL.today, "yesterday")
  tiles[1]:Set("Today", S.Signed(TL.today.net), sub, tone(TL.today), short)
  sub, short = vsPrev(TL.week, "prev week")
  tiles[2]:Set("This week", S.Signed(TL.week.net), sub, tone(TL.week), short)
  sub, short = vsPrev(TL.range, (range == "session" or range == "today" or range == "reset") and "before" or ("prev " .. range))
  tiles[3]:SetRanged(range, S.Signed(TL.range.net), sub, tone(TL.range), short)
  local soon = L.soon > 0 and S.Color(string.format("%d expire in 2h", L.soon), "orange")
    or S.Color("none expire in 2h", "muted")
  local count = string.format("%d %s", L.count, L.count == 1 and "posting" or "postings")
  tiles[4]:Set("On the AH", U.CoinsShort(L.gold), count .. ", " .. soon, "gold",
    count .. (L.soon > 0 and S.Color(string.format(", %d soon", L.soon), "orange") or ""))
end

function UI.CreateLedgerPage(parent, ctx)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Search: Enter or [>] opens Market with the query and selects the first match.
  local searchBox = S.SearchBox(f, "Search any item for its price and your history...")
  local goBtn = S.Button(f, ">", 28, nil, function() page:Search() end)
  searchBox.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); page:Search() end)
  page.searchBox, page.goButton = searchBox, goBtn
  function page:Search()
    local q = searchBox:GetText()
    searchBox:SetText("")
    ctx.Search(q)
  end

  -- KPI row: Today, This week, the range net, On the AH, Change this week
  local kpiRow, tiles = UI.KpiRow(f, { 1, 1, 1, 1, 1.3 }, GAP)
  page.tiles = tiles
  local changeTile = tiles[5]
  rangedTile(tiles[3], "NET")
  rangedTile(changeTile, "CHANGE THIS WEEK", "CHANGE")
  -- The top change of Stats > Results; click opens it, hover lists the top changes.
  local change = CreateFrame("Button", nil, changeTile)
  change:SetAllPoints(changeTile)
  change:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(change:GetHighlightTexture(), C.hi)
  change:SetScript("OnClick", function() ctx.Go("stats", "results") end)
  change:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("What to change this week · " .. UI.RANGE_NAME[UI.Range()], C.gold[1], C.gold[2], C.gold[3])
    local weekly = false
    for i, c in ipairs(self.changes or {}) do
      GameTooltip:AddDoubleLine(i .. ". " .. UI.ResultsChangeText(c), A.Results.ImpactText(c), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddLine(c.reason, C.muted[1], C.muted[2], C.muted[3], true)
      weekly = weekly or c.perWeek
    end
    if weekly then GameTooltip:AddLine("/week: gold lost per week over the last 30 days.", C.muted[1], C.muted[2], C.muted[3], true) end
    if A.Mode.Pro() and A.Modules.On("stats") then GameTooltip:AddLine("Click for Stats > Results.", C.muted[1], C.muted[2], C.muted[3], true) end
    GameTooltip:Show()
  end)
  change:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.change = change


  -- Profit waterfall: one line, click opens Stats > Money
  local wf = CreateFrame("Button", nil, f)
  wf.bg = wf:CreateTexture(nil, "BACKGROUND")
  wf.bg:SetAllPoints()
  S.SetColor(wf.bg, C.panel)
  wf.text = S.Text(wf, S.FONT_SMALL, "LEFT")
  wf.text:SetPoint("LEFT", wf, "LEFT", 10, 0)
  wf.text:SetPoint("RIGHT", wf, "RIGHT", -10, 0)
  wf:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(wf:GetHighlightTexture(), C.hi)
  wf:SetScript("OnClick", function() ctx.Go("stats", "money") end)
  wf:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("Profit waterfall", 1, 0.82, 0)
    GameTooltip:AddLine("Deposits are paid minus refunded, so the line adds up to the net." .. (A.Modules.On("stats") and " Click for Stats > Money." or ""), 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  wf:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.waterfall = wf

  -- From your tools (Goblinomics only): lines of ToolsCard.Lines, drawn column by column, built on demand.
  local card = S.Panel(f, { title = "From your tools" })
  card:Hide()
  page.card = card
  local CARD_HEAD, CARD_PAD, CARD_COL_GAP, CARD_LABEL_W = 26, 4, 8, 84
  local cardLines, cardRows = {}, {}
  page.cardRows = cardRows
  local function openLine(line)
    local t = line.target
    if not t then return end
    if t.tool then ctx.Trade(t.tool) else ctx.Go(t.page, t.arg) end
  end
  local function cardRow(i)
    if cardRows[i] then return cardRows[i] end
    local r = CreateFrame("Button", nil, card)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.label = S.Text(r, S.FONT_SMALL, "LEFT", C.gold)
    r.label:SetWidth(math.ceil(CARD_LABEL_W * worthScale()))
    r.go = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.go:SetText(">")
    r.value = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.text = S.Text(r, S.FONT_SMALL)
    r.text:SetWordWrap(true) -- a long line wraps; its row grows (placeCard)
    r:SetScript("OnClick", function(self) if self.line then openLine(self.line) end end)
    cardRows[i] = r
    return r
  end
  local function cardValue(l)
    local v = l.value
    if v == nil then return "" end
    local s = type(v) == "number" and (l.signed and S.Signed(v) or U.CoinsShort(v)) or tostring(v)
    return (l.prefix and S.Color(l.prefix, "muted") or "") .. s .. (l.suffix and S.Color(l.suffix, "muted") or "")
  end
  local function cardRowH() return S.RowH(20, S.Fonts.small) end
  local function lineH(font) local _, size = font:GetFont(); return math.ceil((size or 10) * 1.2) end
  -- The lines' texts, and the rows beyond them hidden.
  local function fillCard()
    for i, line in ipairs(cardLines) do
      local r = cardRow(i)
      r.line = line
      r.label:SetText(line.label)
      r.text:SetText(line.text)
      r.value:SetText(cardValue(line))
      local live = line.target ~= nil -- a line with no page is plain text: no highlight, no ">", no clicks
      r:SetEnabled(live)
      r:EnableMouse(live)
      r.go:SetShown(live)
      r:GetHighlightTexture():SetAlpha(live and 1 or 0)
      r:Show()
    end
    for i = #cardLines + 1, #cardRows do cardRows[i]:Hide() end
  end

  -- Recent activity: the newest events; "All activity >" opens the Activity page
  local recent = S.Panel(f, { title = "Recent activity" })
  page.recent = recent
  local more = CreateFrame("Button", nil, recent)
  more.fs = S.ButtonText(more, S.Fonts.label, "All activity >")
  more:SetSize(more.fs:GetStringWidth() + 8, 16)
  more:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -6, -6)
  more:SetScript("OnClick", function() ctx.Go("activity") end)
  more:SetScript("OnEnter", function(self) self.fs:SetTextColor(C.num[1], C.num[2], C.num[3]) end)
  more:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
  more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  page.allActivity = more

  local events, recentFit = {}, 0
  local renderRecent

  -- Rows are built on demand, up to RECENT_MAX, as the page grows.
  local rrows = {}
  page.recentRows = rrows
  local function recentRow(i)
    if rrows[i] then return rrows[i] end
    local r = CreateFrame("Button", nil, recent)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.ago = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.ago:SetPoint("LEFT", r, "LEFT", 6, 0); r.ago:SetWidth(54)
    r.badge = S.Badge(r, 62)
    r.badge:SetPoint("LEFT", r, "LEFT", 62, 0)
    r.icon = S.Icon(r, 14)
    r.icon:SetPoint("LEFT", r, "LEFT", 134, 0)
    r.amount = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.amount:SetWidth(120)
    r.qty = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.qty:SetPoint("RIGHT", r.amount, "LEFT", -8, 0); r.qty:SetWidth(40)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.qty, "LEFT", -8, 0)
    r:SetScript("OnClick", function() ctx.Go("activity") end)
    rrows[i] = r
    return r
  end
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText("No activity recorded yet")

  -- Net worth | profit curve | since last login (with the winners, losers and cooldowns)
  local worthPanel = S.Panel(f, { title = "Net worth" })
  local chartPanel = S.Panel(f, { title = "Profit curve" })
  local side = S.Panel(f, { title = "Since last login" })

  -- Net worth per character (Wallet.PerChar: the last point of the Market "Net worth" series), one column per part.
  local wrows, worthData, worthAcc = {}, {}, nil
  local function cells(parent, color)
    local t = {}
    for i = 1, #WORTH_COLS do t[i] = S.Text(parent, S.FONT_SMALL, "RIGHT", color) end
    return t
  end
  local WROWS = 12
  for i = 1, WROWS do
    local r = CreateFrame("Button", nil, worthPanel)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.cells = cells(r)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
    r:SetScript("OnClick", function(self)
      if not self.char then return end
      UI.state.char = self.char
      A.Data.Changed()
      ctx.Go("market", M.WORTH_KEY)
    end)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not (d and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(d.char, 1, 0.82, 0)
      GameTooltip:AddDoubleLine("Net worth", U.Coins(d.value, true), 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine("Cash", U.Coins(d.gold, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddDoubleLine("Items and auctions, after the AH cut", U.Coins(d.items, true), 0.6, 0.6, 0.6, 1, 1, 1)
      if d.parts and (d.parts.unpriced or 0) > 0 then
        GameTooltip:AddLine(d.parts.unpriced .. " items without a price, not counted", 0.7, 0.7, 0.7)
      end
      if not d.parts then GameTooltip:AddLine("Categories show after this character's next login", 0.7, 0.7, 0.7) end
      GameTooltip:AddLine("Updated " .. U.Ago(math.max(0, time() - d.t)), 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Click for the Net worth chart", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    wrows[i] = r
  end
  local worthHead = CreateFrame("Frame", nil, worthPanel)
  worthHead:SetPoint("TOPLEFT", worthPanel, "TOPLEFT", 4, -24)
  worthHead:SetPoint("TOPRIGHT", worthPanel, "TOPRIGHT", -4, -24)
  worthHead:SetHeight(WORTH_HEAD_H)
  worthHead.cells = cells(worthHead, C.muted)
  worthPanel.rule = worthPanel:CreateTexture(nil, "ARTWORK")
  worthPanel.rule:SetHeight(1)
  worthPanel.rule:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 8, 26)
  worthPanel.rule:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -8, 26)
  S.SetColor(worthPanel.rule, C.border)
  worthPanel.totalLabel = S.Text(worthPanel, S.FONT_SMALL, "LEFT", C.muted)
  worthPanel.totalLabel:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 10, 8)
  local worthTotal = CreateFrame("Frame", nil, worthPanel)
  worthTotal:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 4, 4)
  worthTotal:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -4, 4)
  worthTotal:SetHeight(20)
  worthTotal.cells = cells(worthTotal)
  local worthEmpty = S.Text(worthPanel, S.FONT_DISABLE, "CENTER")
  worthEmpty:SetPoint("LEFT", worthPanel, "LEFT", 12, -8)
  worthEmpty:SetPoint("RIGHT", worthPanel, "RIGHT", -12, -8)
  worthEmpty:SetHeight(32)
  worthEmpty:SetWordWrap(true)
  worthEmpty:SetText("Open your bags to record net worth")
  -- Capital line above the total: held stock after the AH cut and at cost, days to turn; click opens Stats > Capital.
  local stock = CreateFrame("Button", nil, worthPanel)
  stock:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 4, 28)
  stock:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -4, 28)
  stock:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(stock:GetHighlightTexture(), C.hi)
  local function stockLink() stock:GetHighlightTexture():SetAlpha(A.Mode.Pro() and 1 or 0) end
  stockLink(); A.Mode.Subscribe(stockLink)
  stock.text = S.Text(stock, S.FONT_SMALL, "LEFT")
  stock.text:SetPoint("TOPLEFT", stock, "TOPLEFT", 6, -1)
  stock.text:SetPoint("BOTTOMRIGHT", stock, "BOTTOMRIGHT", -6, 1)
  stock.text:SetWordWrap(true)
  -- Capital is a Goblinomics section: in Ledger mode the line is information only (no link, no highlight).
  stock:SetScript("OnClick", function() if A.Mode.Pro() then ctx.Go("stats", "capital") end end)
  stock:SetScript("OnEnter", function(self)
    local R = self.R
    if not (R and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Capital tied up", C.gold[1], C.gold[2], C.gold[3])
    GameTooltip:AddDoubleLine("After the AH cut (14-day median)", U.CoinsShort(R.value), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("At cost", U.CoinsShort(R.cost), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Unrealised P/L", S.Signed(R.unrealised), 0.8, 0.8, 0.8, 1, 1, 1)
    if R.uncounted > 0 then
      GameTooltip:AddLine(R.uncounted .. (R.uncounted == 1 and " item" or " items") .. " not counted: no price or no known cost.", 0.7, 0.7, 0.7, true)
    end
    if R.underwater > 0 then GameTooltip:AddDoubleLine("Underwater", R.underwater .. " items, " .. U.CoinsShort(R.atRisk) .. " at risk", 0.8, 0.8, 0.8, 1, 0.4, 0.4) end
    GameTooltip:AddLine("Days to turn: held units over your own sale rate, weighted by gold.", 0.7, 0.7, 0.7, true)
    if A.Mode.Pro() and A.Modules.On("stats") then GameTooltip:AddLine("Click for Stats > Capital.", 0.7, 0.7, 0.7) end
    GameTooltip:Show()
  end)
  stock:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.stock = stock
  local function stockH()
    if not stock:IsShown() then return 0 end
    return math.ceil(stock.text:GetStringHeight() or 0) + 4
  end

  -- A cell: "-" for nothing, "?" when the character has no category breakdown yet; under 1g drops the copper,
  -- from 100,000g on "123k" / "1.2M" so it fits the column.
  local function worthText(d, key)
    local v = (key == "gold" or key == "value") and d[key] or (d.parts and d.parts[key])
    if v == nil then return S.Color("?", "dim") end
    if v <= 0 then return S.Color("-", "dim") end
    if v < 10000 then return U.Coins(v >= 100 and v - v % 100 or v) end
    return U.CoinsCompact(v)
  end
  local function placeCells(list, parent, cols)
    for i, fs in ipairs(list) do
      fs:SetShown(cols[i] ~= nil)
      if cols[i] then
        fs:ClearAllPoints()
        fs:SetPoint("RIGHT", parent, "RIGHT", -6 - (#cols - i) * worthColW(), 0)
        fs:SetWidth(worthColW() - 4)
      end
    end
  end

  local function layoutWorth()
    local h = worthPanel:GetHeight() or 0
    local sh = stockH()
    stock:SetHeight(math.max(1, sh))
    local fit = h > 0 and math.max(1, math.floor((h - 62 - WORTH_HEAD_H - sh) / S.RowH(WORTH_ROW_H, S.Fonts.small))) or WROWS
    local shown = math.min(#worthData, fit, WROWS)
    local cols = (worthPanel:GetWidth() or 0) >= worthFullW() and WORTH_COLS or WORTH_COLS_NARROW
    for i, r in ipairs(wrows) do
      local d = worthData[i]
      r:SetShown(d ~= nil and i <= shown)
      placeCells(r.cells, r, cols)
      r.name:SetPoint("RIGHT", r, "RIGHT", -6 - #cols * worthColW(), 0)
      if d then
        for j, col in ipairs(cols) do r.cells[j]:SetText(worthText(d, col.key)) end
      end
    end
    worthHead:SetShown(#worthData > 0)
    placeCells(worthHead.cells, worthHead, cols)
    for j, col in ipairs(cols) do worthHead.cells[j]:SetText(col.title) end
    placeCells(worthTotal.cells, worthTotal, cols)
    -- account categories sum only the characters with a breakdown: dimmed until every character has one
    for j, col in ipairs(cols) do
      local txt = worthAcc and worthText(worthAcc, col.key) or ""
      if worthAcc and col.key == "value" then txt = S.Color(U.CoinsCompact(worthAcc.value), "gold")
      elseif worthAcc and worthAcc.partial and col.key ~= "gold" then txt = S.Color(txt, "dim") end
      worthTotal.cells[j]:SetText(txt)
    end
    local hidden = #worthData - shown
    local label = worthPanel.totalLabel
    local room = (worthPanel:GetWidth() or 0) - 10 - #cols * worthColW() - 2
    for _, t in ipairs({ "TOTAL  +" .. hidden .. " more", "TOTAL  +" .. hidden, "TOTAL" }) do
      label:SetText(hidden > 0 and t or (#worthData > 0 and "TOTAL" or ""))
      if hidden <= 0 or label:GetUnboundedStringWidth() <= room then break end
    end
  end
  worthPanel:SetScript("OnSizeChanged", layoutWorth)

  chartPanel.total = S.Text(chartPanel, S.FONT, "RIGHT")
  chartPanel.total:SetPoint("TOPRIGHT", chartPanel, "TOPRIGHT", -10, -7)
  local function textW(fs) return (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0 end
  -- the least width the panel needs to show its short title next to the total
  local function chartTitleNeed()
    UI.FitRangeHeader(chartPanel.title, 0, "PROFIT CURVE", UI.Range(), "PROFIT", 3)
    return math.ceil(textW(chartPanel.title) + textW(chartPanel.total)) + 19 + 8
  end
  local function fitChartTitle()
    local title, total = chartPanel.title, chartPanel.total
    local room = (chartPanel:GetWidth() or 0) - 19 - 8 - textW(total)
    UI.FitRangeHeader(title, room, "PROFIT CURVE", UI.Range(), "PROFIT")
  end
  local chart = A.Chart.Create(chartPanel, { flat = true })
  chart.frame:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 2, -26)
  chart.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -2, 2)
  page.chart = chart
  page.panels = { worthPanel, chartPanel, side }

  -- Side panel: since last login, gold goal, winners and losers
  side.login = S.Text(side, S.FONT_SMALL, "LEFT")
  side.login:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -28)
  side.login:SetPoint("RIGHT", side, "RIGHT", -10, 0)
  side.goal = S.Text(side, S.FONT_SMALL, "LEFT")
  side.goal:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -52)
  side.eta = S.Text(side, S.FONT_SMALL, "RIGHT", C.muted)
  side.eta:SetPoint("TOPRIGHT", side, "TOPRIGHT", -10, -52)
  side.goal:SetPoint("RIGHT", side.eta, "LEFT", -8, 0)
  side.goalLink = UI.SettingsLink(side, "Set gold goal", "general") -- shown instead of the ETA while there is no goal
  side.goalLink:SetPoint("TOPRIGHT", side, "TOPRIGHT", -10, -48)
  page.goalLink = side.goalLink
  side.bar = S.Bar(side, 100, 8)
  side.bar:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -68)
  side.bar:SetPoint("TOPRIGHT", side, "TOPRIGHT", -10, -68)
  local wlBox = CreateFrame("Frame", nil, side)
  wlBox:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -86)
  wlBox:SetPoint("TOPRIGHT", side, "TOPRIGHT", -10, -86)
  local wlCol = { CreateFrame("Frame", nil, wlBox), CreateFrame("Frame", nil, wlBox) }
  S.SplitH(wlBox, wlCol, { 1, 1 }, 12)
  local wlRows = {}
  for c = 1, 2 do
    local col = wlCol[c]
    col.head = S.Label(col, c == 1 and "Top winners" or "Top losers", c == 1 and C.green or C.red)
    col.head:SetPoint("TOPLEFT", col, "TOPLEFT", 0, 0)
    wlRows[c] = {}
    for i = 1, WL_ROWS do
      local r = CreateFrame("Frame", nil, col)
      r.val = S.Text(r, S.FONT_SMALL, "RIGHT")
      r.val:SetPoint("RIGHT", r, "RIGHT", 0, 0)
      r.name = S.Text(r, S.FONT_SMALL)
      r.name:SetPoint("LEFT", r, "LEFT", 0, 0)
      r.name:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
      r:EnableMouse(true) -- a long name is cut: the tooltip has all of it
      r:SetScript("OnEnter", function(self)
        if not (GameTooltip and self.d) then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(self.d.name)
        GameTooltip:AddLine(S.Signed(self.d.value), 1, 1, 1)
        GameTooltip:Show()
      end)
      r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
      wlRows[c][i] = r
    end
  end
  local wlColW = 0
  local function fitMoverHeads() -- both columns take the same form
    local range = UI.Range()
    local a = UI.FitRangeHeader(wlCol[1].head, wlColW, "TOP WINNERS", range, "WINNERS")
    local b = UI.FitRangeHeader(wlCol[2].head, wlColW, "TOP LOSERS", range, "LOSERS")
    if a < b then UI.FitRangeHeader(wlCol[1].head, wlColW, "TOP WINNERS", range, "WINNERS", b)
    elseif b < a then UI.FitRangeHeader(wlCol[2].head, wlColW, "TOP LOSERS", range, "LOSERS", a) end
  end
  -- Profession cooldowns: one row per cooldown across characters, under the losers; hidden with none
  local cdHead = S.Label(side, "Cooldowns", C.muted)
  local cdRows, cdList, cdShown = {}, {}, 0
  for i = 1, CD_ROWS do cdRows[i] = S.Text(side, S.FONT_SMALL, "LEFT") end
  page.cooldowns = cdRows
  side.none = S.Text(side, S.FONT_DISABLE, "CENTER")
  side.none:SetPoint("TOP", side, "TOP", 0, -112)
  side.none:SetText("No profit or loss by item in this range")

  local function placeRows(list, parentPanel, top, h, inset)
    inset = inset or 4
    for i, r in ipairs(list) do
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", inset, -top - (i - 1) * h)
      r:SetPoint("TOPRIGHT", parentPanel, "TOPRIGHT", -inset, -top - (i - 1) * h)
    end
  end
  local function place(p, x, y, w, h)
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", f, "TOPLEFT", x, -y)
    p:SetSize(math.max(1, w), math.max(1, h))
  end
  -- Top to bottom: search, tiles, waterfall, the three panels, then the recent list down to the bottom edge.
  -- The recent list wants RECENT_WANT rows; the panels take the rest, never less than their content needs.
  -- The card under the waterfall: its lines fill the left column first, then the right one. Returns the height it takes.
  -- Lines that do not fit in maxH (what the rest of the page leaves) are not shown, the last ones first.
  local function placeCard(y, W, maxH)
    local n = #cardLines
    local lh = cardRowH()
    local colW = math.max(1, (W - 2 * CARD_PAD - CARD_COL_GAP) / 2)
    fillCard()
    -- rows are as tall as their text needs at the column's width; the card is as tall as its taller column
    local function layout(count)
      local perCol = math.ceil(count / 2)
      local colH = { 0, 0 }
      for i = 1, count do
        local r = cardRows[i]
        local col = i > perCol and 2 or 1
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", card, "TOPLEFT", CARD_PAD + (col - 1) * (colW + CARD_COL_GAP), -(CARD_HEAD + colH[col]))
        r:SetSize(colW, lh)
        -- every part hangs from the same line; the text may take more than one
        local off = math.max(2, math.floor((lh - lineH(S.Fonts.small)) / 2))
        r.label:ClearAllPoints(); r.label:SetPoint("TOPLEFT", r, "TOPLEFT", 6, -off)
        r.go:ClearAllPoints(); r.go:SetPoint("TOPRIGHT", r, "TOPRIGHT", -6, -off)
        r.value:ClearAllPoints(); r.value:SetPoint("TOPRIGHT", r.go, "TOPLEFT", -8, 0)
        r.text:ClearAllPoints()
        r.text:SetPoint("TOPLEFT", r.label, "TOPRIGHT", 8, 0)
        r.text:SetPoint("TOPRIGHT", r.value, "TOPLEFT", -8, 0)
        local th = math.ceil(r.text:GetStringHeight() or 0)
        r.text:SetHeight(math.max(1, th))
        local h = math.max(lh, th + 2 * off)
        r:SetHeight(h)
        colH[col] = colH[col] + h
      end
      return CARD_HEAD + math.max(colH[1], colH[2]) + CARD_PAD
    end
    local count, h = n, 0
    while count > 0 do
      h = layout(count)
      if h + GAP <= maxH then break end
      count = count - 1
    end
    for i = count + 1, #cardRows do cardRows[i]:Hide() end
    card:SetShown(count > 0)
    if count == 0 then return 0 end
    place(card, 0, y, W, h)
    return h + GAP
  end

  local RECENT_WANT, RECENT_MIN = 8, 3
  local function arrange()
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    if W <= 0 or H <= 0 or not A.DB.ready then return end
    local kpiH = S.KpiHeight()
    local rh, wh = S.RowH(RECENT_ROW_H, S.Fonts.small), S.RowH(WORTH_ROW_H, S.Fonts.small)
    local lh = S.RowH(WL_ROW_H, S.Fonts.small)
    local searchOn = A.Modules.On("market") -- the search opens Market: without it the box is gone and the tiles move up
    searchBox:SetShown(searchOn)
    goBtn:SetShown(searchOn)
    local searchH = searchOn and (searchBox:GetHeight() or 24) or 0
    place(goBtn, W - goBtn:GetWidth(), 0, goBtn:GetWidth(), searchH)
    place(searchBox, 0, 0, W - goBtn:GetWidth() - GAP, searchH)
    local y = searchOn and (searchH + GAP) or 0
    place(kpiRow, 0, y, W, kpiH)
    y = y + kpiH + GAP
    place(wf, 0, y, W, WATERFALL_H)
    y = y + WATERFALL_H + GAP

    local headH, padB = 26, 4
    local wlTop = 86 + 16 + WL_ROWS * lh -- the side panel: login, goal, bar, then winners and losers
    local cdTop = wlTop + 8
    local sideNeed = wlTop + 6
    if #cdList > 0 then sideNeed = cdTop + 16 + lh + 4 end -- the cooldown header and one row
    local midMin = math.max(sideNeed, 120)
    local recentMin = headH + RECENT_MIN * rh + padB
    y = y + placeCard(y, W, H - y - GAP - midMin - recentMin)
    local avail = H - y
    local recentH = math.max(recentMin, math.min(headH + RECENT_WANT * rh + padB, avail - GAP - midMin))
    recentH = math.min(recentH, math.max(1, avail - GAP - midMin)) -- never push the panels under the minimum on a tiny page
    recentH = math.max(recentH, headH + rh + padB)
    local midH = math.max(1, avail - GAP - recentH)

    -- the panel widens to fit the category columns when 40% of the page holds them; else cash and total only
    local wide = W * 0.4 >= worthFullW()
    local worthW = wide and math.floor(math.min(WORTH_W_MAX, W * 0.4)) or worthBaseW()
    local rest = W - worthW - GAP
    local chartW = math.floor((rest - GAP) * (wide and 0.5 or 0.55))
    chartW = math.max(chartW, math.min(chartTitleNeed(), rest - GAP - 40)) -- its title never runs into its total
    place(worthPanel, 0, y, worthW, midH)
    place(chartPanel, worthW + GAP, y, chartW, midH)
    place(side, worthW + chartW + 2 * GAP, y, rest - chartW - GAP, midH)
    placeRows(wrows, worthPanel, 26 + WORTH_HEAD_H, wh)
    wlBox:SetHeight(16 + WL_ROWS * lh)
    for c = 1, 2 do placeRows(wlRows[c], wlCol[c], 16, lh, 0) end
    fitChartTitle()
    wlColW = (rest - chartW - GAP - 20 - 12) / 2
    fitMoverHeads()
    -- cooldowns: as many rows as the side panel has room for below the winners and losers
    cdShown = #cdList > 0 and math.max(0, math.min(#cdList, CD_ROWS, math.floor((midH - cdTop - 16 - 4) / lh))) or 0
    cdHead:ClearAllPoints()
    cdHead:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -cdTop)
    cdHead:SetShown(cdShown > 0)
    for i, r in ipairs(cdRows) do
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -(cdTop + 16 + (i - 1) * lh))
      r:SetPoint("RIGHT", side, "RIGHT", -10, 0)
      r:SetShown(i <= cdShown)
    end
    y = y + midH + GAP

    place(recent, 0, y, W, recentH)
    recentFit = math.max(1, math.min(RECENT_MAX, math.floor((recentH - headH - padB) / rh)))
    for i = 1, recentFit do
      local r = recentRow(i)
      r:SetHeight(rh)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", recent, "TOPLEFT", 4, -headH - (i - 1) * rh)
      r:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -4, -headH - (i - 1) * rh)
      r.icon:SetSize(math.min(14, rh - 2), math.min(14, rh - 2))
    end
    more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    more:SetSize(more.fs:GetStringWidth() + 8, 16)
    layoutWorth()
    renderRecent()
  end
  f:SetScript("OnSizeChanged", arrange)
  A.Modules.Subscribe(function() if f:IsVisible() then arrange(); page:RefreshCard() end end) -- the search box, the card's lines
  A.Mode.Subscribe(function() if f:IsVisible() then page:RefreshCard() end end)
  A.SellAdvisor.Subscribe(function() if f:IsVisible() then page:RefreshCard() end end)
  A.SniperPicks.Subscribe(function() if f:IsVisible() then page:RefreshCard() end end)

  -- The card's lines (Goblinomics only), with the tools' own cached rows as sources. The page re-arranges when the
  -- number of lines changed, since what is below moves.
  local function cardSources()
    local Sn, SA = A.Sniper, A.SellAdvisor
    local db, now = A.DB.Get(), time()
    local tools = ctx.Page("goldmaking")
    local last = SA.state.result
    if A.Modules.On("bags") and not SA.state.running and (not last or (last.t or 0) < now - 60) then SA.Scan() end
    local ours
    local picks, pst = A.SniperPicks.Compute()
    return {
      char = UI.state.char or U.Char(), range = UI.Range(), settings = UI.Settings(),
      key = table.concat({ tostring(UI.state.char), tostring(UI.state.ah), tostring(last and last.t), tostring(Sn.HitsVersion()),
        pst.picked, picks[1] and picks[1].profit or 0 }, "|"),
      sniper = function()
        return { scanned = Sn.Status().total > 0, rows = Sn.BuyList().rows, picks = pst.picked, pickBest = picks[1] and picks[1].profit }
      end,
      crafts = function() return tools and tools:CraftRows() or {} end,
      bags = function() return SA.state.result end,
      nameOf = function(key)
        ours = ours or (M.OurItems(db, now))
        local item = M.Resolve(key, ours)
        return item and item.displayName or tostring(key)
      end,
    }
  end
  function page:RefreshCard()
    local lines = {}
    if A.Mode.Pro() and A.DB.ready then lines = A.ToolsCard.Lines(A.DB.Get(), time(), cardSources()) end
    local changed = #lines ~= #cardLines
    cardLines = lines
    if changed then arrange() else fillCard() end
  end
  S.OnRelayout(arrange)

  function page:Refresh()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, ctx.Extra()
    local rname = UI.RANGE_NAME[range]
    setMoneyTiles(tiles, db, now, range, char, extra)

    -- Waterfall for the range
    local W = DD.Waterfall(Q.Totals(db, range, char, now, extra))
    wf.text:SetText(S.Color(rname:gsub("^%l", string.upper) .. ":  ", "muted") .. DD.WaterfallText(W, function(v) return U.CoinsShort(v) end)
      :gsub("Net (.*)$", function(v) return "Net " .. S.Color(v, W.net >= 0 and "green" or "red") end))

    local RS = A.Results.Cached(db, range, char, now, extra)
    local top = RS.changes[1]
    change.changes = RS.changes
    if top then
      changeTile:SetRanged(range, A.Results.ImpactText(top), UI.ResultsChangeText(top), top.perWeek and "green" or "gold")
    else
      changeTile:SetRanged(range, S.Color("-", "dim"), S.Color("nothing to fix in this range", "muted"), "accent")
    end
    self:RefreshPanels(db, now, range, char, extra)
    self:RefreshCard()

    -- Recent activity (newest first): the most the list can hold, so a taller page needs no new query
    events = Q.Activity(db, "all", char, now, extra, RECENT_MAX)
    recentEmpty:SetShown(#events == 0)
    more:SetShown(#events > 0)
    renderRecent(now)
  end

  function page:RefreshPanels(db, now, range, char, extra)
    -- Profit curve
    local scoped = Q.Scoped(db, char, now, extra)
    local spec, series = A.Chart.GoldSpec(scoped, M.StartT(range, now), now)
    local cum = series[#series] and series[#series].cum or 0
    if spec.price then spec.price.lineKey = DD.Verdict(cum) end -- green when the period ended up
    chart:SetData(spec)
    chartPanel.total:SetText(#series > 0 and S.Signed(cum) or "")
    fitChartTitle()
    fitMoverHeads()

    -- Net worth per character
    worthData = A.Wallet.PerChar(db, char, now)
    for i, r in ipairs(wrows) do
      local d = worthData[i]
      r.d, r.char = d, d and d.char
      if d then
        local names = {}
        for _, w in ipairs(worthData) do names[#names + 1] = w.char end
        r.name:SetText(A.Inventory.ShortName(d.char, names):match("^[^%-]+") or d.char)
        local stale = now - d.t > WORTH_STALE
        r:SetAlpha(stale and 0.5 or 1)
      end
    end
    -- the total row: category sums cover the characters that have them
    worthAcc = nil
    if #worthData > 0 then
      worthAcc = { value = 0, gold = 0 }
      for _, d in ipairs(worthData) do
        worthAcc.value, worthAcc.gold = worthAcc.value + d.value, worthAcc.gold + d.gold
        if d.parts then
          worthAcc.parts = worthAcc.parts or {}
          for _, k in ipairs(A.Inventory.CATS) do worthAcc.parts[k] = (worthAcc.parts[k] or 0) + (d.parts[k] or 0) end
        else
          worthAcc.partial = true
        end
      end
    end
    worthEmpty:SetShown(#worthData == 0)
    -- Stock line (Ledger/Capital.lua): market after the cut, cost, days to turn
    local CPR = A.Capital.Cached(db, char, now, extra)
    local line = A.Capital.Summary(CPR)
    stock.R = CPR
    stock:SetShown(line ~= nil)
    stock.text:SetText(line or "")
    layoutWorth()

    -- Since last login
    local SL = DD.SinceLogin(db, char, now, extra)
    side.login:SetText(SL and (S.Signed(SL.net) .. S.Color(string.format("   %d sold, %d expired (%s lost)", SL.soldCount, SL.expiredCount,
      U.CoinsShort(SL.depositLost)), "muted")) or S.Color("No earlier session recorded yet", "muted"))

    -- Gold goal (account gold against settings.goldGoal)
    local gold = 0
    for _, d in ipairs(char and A.Wallet.PerChar(db, nil, now) or worthData) do gold = gold + d.gold end
    local G = DD.Goal(db, gold, now, extra)
    side.bar:SetShown(G ~= nil)
    side.eta:SetShown(G ~= nil)
    side.goalLink:SetShown(G == nil)
    if G then
      side.goal:SetText(S.Color("GOAL ", "muted") .. U.CoinsShort(G.goal) .. S.Color(string.format("   %.0f%%", G.frac * 100), "muted"))
      side.eta:SetText(DD.EtaText(G))
      side.bar:SetValue(G.frac, "gold")
    else
      side.goal:SetText(S.Color("No gold goal", "muted"))
    end

    -- Winners and losers by profit
    local WL = DD.Movers(db, range, char, now, extra, WL_ROWS)
    side.none:SetShown(#WL.winners == 0 and #WL.losers == 0)
    for c, list in ipairs({ WL.winners, WL.losers }) do
      for i, r in ipairs(wlRows[c]) do
        local d = list[i]
        r:SetShown(d ~= nil)
        r.d = d
        if d then
          r.name:SetText(S.ItemName(d.name, d.itemID, d.link))
          r.val:SetText(S.Signed(d.value))
        end
      end
    end

    -- Profession cooldowns (AHL-68): ready first, then the soonest; every character
    local had = #cdList > 0
    cdList = A.Cooldowns.Enabled() and A.Cooldowns.List(db, now) or {}
    for i, r in ipairs(cdRows) do
      local d = cdList[i]
      if d then
        local left = d.ready and S.Color("ready", "green") or S.Color(A.Cooldowns.Left(d.readyAt - now), "muted")
        r:SetText(tostring(d.name) .. " - " .. d.char .. " - " .. left)
      end
    end
    if had ~= (#cdList > 0) or math.min(#cdList, CD_ROWS) ~= cdShown then arrange() end
  end

  function renderRecent(now)
    now = now or time()
    for i, r in ipairs(rrows) do
      local e = i <= recentFit and events[i] or nil
      r:SetShown(e ~= nil)
      if e then
        r.ago:SetText(U.Ago(now - (e.t or now)))
        r.badge:SetKind(e.kind)
        r.icon:Set(e.itemID or e.link, e.itemName)
        r.name:SetText(S.ItemName(e.itemName, e.itemID, e.link))
        r.qty:SetText("x" .. e.qty)
        r.amount:SetText(e.amount and S.Signed(e.amount) or S.Color("-", "dim"))
      end
    end
  end

  function page:Export()
    if not A.DB.ready then return end
    local db, now = A.DB.Get(), time()
    local scoped = Q.Scoped(db, UI.state.char, now, ctx.Extra())
    local lines = {}
    for _, p in ipairs(M.NetSeries(scoped, M.StartT(UI.Range(), now), now, M.Day0())) do
      lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.inn, p.out, p.net, p.cum }
    end
    return Q.CSV({ "Date", "In", "Out", "Net", "Cumulative" }, lines)
  end

  return page
end

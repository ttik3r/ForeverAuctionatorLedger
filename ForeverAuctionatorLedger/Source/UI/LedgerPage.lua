-- Ledger page (the default page): a search box that opens Market, five tiles (Today, This week, the range net,
-- On the AH, Next move), three panels side by side (net worth, profit curve, where gold came from) and the
-- most recent events, as many as the page has room for. The money tiles, the curve, the sources panel and the
-- recent events count all gold: the AH plus quests, loot, vendors, repairs and the rest of Ledger/Other.lua. In
-- Goblinomics a "From your tools" card (Ledger/ToolsCard.lua) sits under the tiles: a line per module that is on and
-- has something to say, two columns, each opening its tool; the rest of the page is the same in both modes.
-- Numbers come from Ledger/DeskData.lua; nothing is computed here.
-- See docs/design.md, "UI v2: Trading desk" and docs/plan-modes.md.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local DD = A.DeskData

-- Row heights are the stock ones; Skin.RowH scales them for compact themes.
local RECENT_MAX, RECENT_ROW_H = 40, 17 -- the newest events shown, as many as there is room for
-- Where gold came from: rows built (the AH and every Other kind) and the in / out bar's width range (narrower: no bar)
local SRC_MAX, SRC_ROW_H, SRC_BAR_MIN, SRC_BAR_MAX = 12, 16, 24, 64
local WORTH_W, WORTH_W_MAX, WORTH_ROW_H, WORTH_STALE = 180, 380, 20, 7 * 86400
-- Net worth columns: cash, the holdings by category (Inventory.CATS), the total. A narrow panel keeps cash and the total.
local WORTH_COL_W, WORTH_NAME_MIN, WORTH_HEAD_H = 46, 56, 14
local WORTH_COLS = { { key = "gold", title = A.L["CASH"] }, { key = "mat", title = A.L["MATS"] }, { key = "gear", title = A.L["GEAR"] },
  { key = "cons", title = A.L["CONS"] }, { key = "other", title = A.L["OTHER"] }, { key = "value", title = A.L["TOTAL"] } }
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

-- The first four tiles: Today, This week, the range net (all gold) and On the AH.
local function setMoneyTiles(tiles, db, now, range, char, extra)
  local TL = DD.Tiles(db, range, char, now, extra)
  local L = Q.OpenListings(db, now, char, extra)
  -- the change against the previous period, and the same without the period's name for a narrow tile
  local function vsPrev(ch, label)
    if ch.prev == nil then return S.Color(A.L["all recorded time"], "muted") end
    if ch.diff == 0 then return S.Color(A.L["same as %s"]:format(label), "muted"), S.Color(A.L["same"], "muted") end
    local short = S.Signed(ch.diff) .. (ch.pct and S.Color(" (" .. S.Pct(ch.pct, 0) .. ")", "muted") or "")
    return short .. S.Color(" " .. A.L["vs %s"]:format(label), "muted"), short
  end
  local function tone(ch) return ch.net >= 0 and "green" or "red" end
  local sub, short = vsPrev(TL.today, A.L["yesterday"])
  tiles[1]:Set(A.L["Today"], S.Signed(TL.today.net), sub, tone(TL.today), short)
  sub, short = vsPrev(TL.week, A.L["prev week"])
  tiles[2]:Set(A.L["This week"], S.Signed(TL.week.net), sub, tone(TL.week), short)
  sub, short = vsPrev(TL.range, (range == "session" or range == "today" or range == "reset") and A.L["before"] or A.L["prev %s"]:format(range))
  tiles[3]:SetRanged(range, S.Signed(TL.range.net), sub, tone(TL.range), short)
  local soon = L.soon > 0 and S.Color(A.L["%d expire in 2h"]:format(L.soon), "orange")
    or S.Color(A.L["none expire in 2h"], "muted")
  local count = (L.count == 1 and A.L["%d posting"] or A.L["%d postings"]):format(L.count)
  tiles[4]:Set(A.L["On the AH"], U.CoinsShort(L.gold), count .. ", " .. soon, "gold",
    count .. (L.soon > 0 and S.Color(", " .. A.L["%d soon"]:format(L.soon), "orange") or ""))
end

function UI.CreateLedgerPage(parent, ctx)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f

  -- Search: Enter or [>] opens Market with the query and selects the first match.
  local searchBox = S.SearchBox(f, A.L["Search any item for its price and your history..."])
  local goBtn = S.Button(f, ">", 28, nil, function() page:Search() end)
  searchBox.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); page:Search() end)
  page.searchBox, page.goButton = searchBox, goBtn
  function page:Search()
    local q = searchBox:GetText()
    searchBox:SetText("")
    ctx.Search(q)
  end

  -- KPI row: Today, This week, the range net, On the AH, Next move
  local kpiRow, tiles = UI.KpiRow(f, { 1, 1, 1, 1, 1.3 }, GAP)
  page.tiles = tiles
  local changeTile = tiles[5]
  rangedTile(tiles[3], A.L["NET"])
  rangedTile(changeTile, A.L["NEXT MOVE"], A.L["NEXT"])
  -- The top change of Stats > Results; click opens it, hover lists the top changes.
  local change = CreateFrame("Button", nil, changeTile)
  change:SetAllPoints(changeTile)
  change:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(change:GetHighlightTexture(), C.hi)
  change:SetScript("OnClick", function() ctx.Go("stats", "results") end)
  change:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText(A.L["Next moves"] .. " · " .. UI.RANGE_NAME[UI.Range()], C.gold[1], C.gold[2], C.gold[3])
    local weekly = false
    for i, c in ipairs(self.changes or {}) do
      GameTooltip:AddDoubleLine(i .. ". " .. UI.ResultsChangeText(c), A.Results.ImpactText(c), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddLine(c.reason, C.muted[1], C.muted[2], C.muted[3], true)
      weekly = weekly or c.perWeek
    end
    if weekly then GameTooltip:AddLine(A.L["/week: gold lost per week over the last 30 days."], C.muted[1], C.muted[2], C.muted[3], true) end
    if A.Mode.Pro() and A.Modules.On("stats") then GameTooltip:AddLine(A.L["Click for Stats > Results."], C.muted[1], C.muted[2], C.muted[3], true) end
    GameTooltip:Show()
  end)
  change:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.change = change

  -- From your tools (Goblinomics only): lines of ToolsCard.Lines, drawn column by column, built on demand.
  local card = S.Panel(f, { title = A.L["From your tools"] })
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
  -- cardPlaced: how many lines the last placement had room for (nil: not placed yet, show them all). A refresh that
  -- keeps the same lines must not show again the rows the card dropped for lack of room.
  local cardPlaced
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
      r:SetShown(i <= (cardPlaced or #cardLines))
    end
    for i = #cardLines + 1, #cardRows do cardRows[i]:Hide() end
  end

  -- Recent activity: the newest events; "All activity >" opens the Activity page
  local recent = S.Panel(f, { title = A.L["Recent activity"] })
  page.recent = recent
  local more = CreateFrame("Button", nil, recent)
  more.fs = S.ButtonText(more, S.Fonts.label, A.L["All activity >"])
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
    -- opens Activity on the view that holds the event: the AH events or Other (as the view toggle does, remembered)
    r:SetScript("OnClick", function(self)
      ctx.Go("activity")
      local ap = ctx.Page("activity")
      if ap and self.e then ap:SetView(self.e.other and "other" or "ah") end
    end)
    r:SetScript("OnEnter", function(self)
      if not (GameTooltip and self.e) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(self.name:GetText() or "")
      GameTooltip:AddLine(A.L["Click: open it in Activity"], 0.8, 0.8, 0.8)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    rrows[i] = r
    return r
  end
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText(A.L["No activity recorded yet"])

  -- Net worth | profit curve | where gold came from
  local worthPanel = S.Panel(f, { title = A.L["Net worth"] })
  local chartPanel = S.Panel(f, { title = A.L["Profit curve"] })
  local side = S.Panel(f, { title = A.L["Where gold came from"] })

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
      UI.ChangedNow()
      ctx.Go("market", M.WORTH_KEY)
    end)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not (d and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(d.char, 1, 0.82, 0)
      GameTooltip:AddDoubleLine(A.L["Net worth"], U.Coins(d.value, true), 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine(A.L["Cash"], U.Coins(d.gold, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddDoubleLine(A.L["Items and auctions, after the AH cut"], U.Coins(d.items, true), 0.6, 0.6, 0.6, 1, 1, 1)
      if d.parts and (d.parts.unpriced or 0) > 0 then
        GameTooltip:AddLine(A.L["%s items without a price, not counted"]:format(d.parts.unpriced), 0.7, 0.7, 0.7)
      end
      if not d.parts then GameTooltip:AddLine(A.L["Categories show after this character's next login"], 0.7, 0.7, 0.7) end
      GameTooltip:AddLine(A.L["Updated %s"]:format(U.Ago(math.max(0, time() - d.t))), 0.7, 0.7, 0.7)
      GameTooltip:AddLine(A.L["Click for the Net worth chart"], 0.7, 0.7, 0.7)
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
  worthEmpty:SetText(A.L["Open your bags to record net worth"])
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
    GameTooltip:SetText(A.L["Capital tied up"], C.gold[1], C.gold[2], C.gold[3])
    GameTooltip:AddDoubleLine(A.L["After the AH cut (14-day median)"], U.CoinsShort(R.value), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["At cost"], U.CoinsShort(R.cost), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["Unrealised P/L"], S.Signed(R.unrealised), 0.8, 0.8, 0.8, 1, 1, 1)
    if R.uncounted > 0 then
      GameTooltip:AddLine((R.uncounted == 1 and A.L["%s item not counted: no price or no known cost."] or A.L["%s items not counted: no price or no known cost."]):format(R.uncounted), 0.7, 0.7, 0.7, true)
    end
    if R.underwater > 0 then GameTooltip:AddDoubleLine(A.L["Underwater"], A.L["%s items, %s at risk"]:format(R.underwater, U.CoinsShort(R.atRisk)), 0.8, 0.8, 0.8, 1, 0.4, 0.4) end
    GameTooltip:AddLine(A.L["Days to turn: held units over your own sale rate, weighted by gold."], 0.7, 0.7, 0.7, true)
    if A.Mode.Pro() and A.Modules.On("stats") then GameTooltip:AddLine(A.L["Click for Stats > Capital."], 0.7, 0.7, 0.7) end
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
    for _, t in ipairs({ A.L["TOTAL  +%s more"]:format(hidden), A.L["TOTAL  +%s"]:format(hidden), A.L["TOTAL"] }) do
      label:SetText(hidden > 0 and t or (#worthData > 0 and A.L["TOTAL"] or ""))
      if hidden <= 0 or label:GetUnboundedStringWidth() <= room then break end
    end
  end
  worthPanel:SetScript("OnSizeChanged", layoutWorth)

  chartPanel.total = S.Text(chartPanel, S.FONT, "RIGHT")
  chartPanel.total:SetPoint("TOPRIGHT", chartPanel, "TOPRIGHT", -10, -7)
  local function textW(fs) return (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0 end
  -- the least width the panel needs to show its short title next to the total
  local function chartTitleNeed()
    UI.FitRangeHeader(chartPanel.title, 0, A.L["PROFIT CURVE"], UI.Range(), A.L["PROFIT"], 3)
    return math.ceil(textW(chartPanel.title) + textW(chartPanel.total)) + 19 + 8
  end
  local function fitChartTitle()
    local title, total = chartPanel.title, chartPanel.total
    local room = (chartPanel:GetWidth() or 0) - 19 - 8 - textW(total)
    UI.FitRangeHeader(title, room, A.L["PROFIT CURVE"], UI.Range(), A.L["PROFIT"])
  end
  local chart = A.Chart.Create(chartPanel, { flat = true })
  chart.frame:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 2, -26)
  chart.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -2, 2)
  page.chart = chart
  page.panels = { worthPanel, chartPanel, side }

  -- Side panel: where gold came from (DeskData.Sources). A header (In, Out, Net), a row per source with a bar of its
  -- in against its out, the last row folding the sources there is no room for; the total and the gold on hand at the
  -- bottom. A narrow panel drops the bar, then the In and Out columns. A click opens Stats > Money.
  local srcData, srcW, srcH, srcBarW, srcBarR, srcThree = nil, 0, 0, 0, 0, true
  local function srcTip(self)
    local d = self.d
    if not (d and GameTooltip) then return end
    local gray = C.muted
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(d.label .. " · " .. UI.RANGE_NAME[UI.Range()], C.gold[1], C.gold[2], C.gold[3])
    GameTooltip:AddDoubleLine(A.L["In"], U.Coins(d.inn, true), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["Out"], U.Coins(d.out, true), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["Net"], U.SignedMoney(d.net), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["Records"], tostring(d.count), 0.8, 0.8, 0.8, 1, 1, 1)
    if d.key == "ah" then
      GameTooltip:AddLine(A.L["In: sales and refunded deposits.\nOut: AH cut, deposits, purchases and cancel fees."], gray[1], gray[2], gray[3], true)
    elseif d.key == "total" then
      GameTooltip:AddLine((A.Other.IncludeTransfers() and A.L["Every source."] or A.L["Every source, transfers between your characters left out."]), gray[1], gray[2], gray[3], true)
    elseif d.names then
      GameTooltip:AddLine(table.concat(d.names, ", "), gray[1], gray[2], gray[3], true)
    end
    if d.excluded then
      GameTooltip:AddLine(A.L["Gold moved between your own characters: not in the total (Settings > General > Gold counting)."], gray[1], gray[2], gray[3], true)
    end
    if A.Modules.On("stats") then GameTooltip:AddLine(A.L["Click for Stats > Money."], gray[1], gray[2], gray[3]) end
    GameTooltip:Show()
  end
  local function srcRow()
    local r = CreateFrame("Button", nil, side)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.dot = r:CreateTexture(nil, "ARTWORK")
    r.dot:SetSize(6, 6)
    r.label = S.Text(r, S.FONT_SMALL)
    r.inn = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.out = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.net = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.barIn = r:CreateTexture(nil, "ARTWORK")
    S.SetColor(r.barIn, C.green, 0.7)
    r.barOut = r:CreateTexture(nil, "ARTWORK")
    S.SetColor(r.barOut, C.red, 0.7)
    r:SetScript("OnClick", function() ctx.Go("stats", "money") end)
    r:SetScript("OnEnter", srcTip)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return r
  end
  local srcHead = CreateFrame("Frame", nil, side)
  for k, title in pairs({ inn = A.L["IN"], out = A.L["OUT"], net = A.L["NET"] }) do
    srcHead[k] = S.Text(srcHead, S.FONT_LABEL, "RIGHT", C.muted)
    srcHead[k]:SetText(title)
  end
  local srcRows = {}
  for i = 1, SRC_MAX do srcRows[i] = srcRow() end
  local srcTotal = srcRow()
  srcTotal.dot:Hide()
  srcTotal.rule = srcTotal:CreateTexture(nil, "ARTWORK")
  srcTotal.rule:SetHeight(1)
  srcTotal.rule:SetPoint("TOPLEFT", srcTotal, "TOPLEFT", 4, 0)
  srcTotal.rule:SetPoint("TOPRIGHT", srcTotal, "TOPRIGHT", -4, 0)
  S.SetColor(srcTotal.rule, C.border)
  -- the change of the gold on hand against what the ledger recorded
  local srcFoot = CreateFrame("Frame", nil, side)
  srcFoot:EnableMouse(true)
  srcFoot.text = S.Text(srcFoot, S.FONT_SMALL, "LEFT", C.muted)
  srcFoot.text:SetPoint("LEFT", srcFoot, "LEFT", 6, 0)
  srcFoot.text:SetPoint("RIGHT", srcFoot, "RIGHT", -6, 0)
  srcFoot:SetScript("OnEnter", function(self)
    local d = srcData
    if not (d and d.held and GameTooltip) then return end
    local gray = C.muted
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText(A.L["Gold on hand"], C.gold[1], C.gold[2], C.gold[3])
    GameTooltip:AddDoubleLine(A.L["Change since %s"]:format(date("%Y-%m-%d %H:%M", d.since)), U.SignedMoney(d.held), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["Recorded, transfers included"], U.SignedMoney(d.held - d.unexplained), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine(A.L["Not explained"], U.SignedMoney(d.unexplained), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddLine(A.L["Counts from the start of the range's first day (UTC)."], gray[1], gray[2], gray[3], true)
    GameTooltip:AddLine(A.L["Not explained: gold with no record,\nlike mail taken before the addon loaded\nor a character played without it."], gray[1], gray[2], gray[3], true)
    GameTooltip:Show()
  end)
  srcFoot:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.sourceRows, page.sourceTotal, page.sourceFoot = srcRows, srcTotal, srcFoot

  local function fitSourcesTitle()
    UI.FitRangeHeader(side.title, (side:GetWidth() or 0) - 20, A.L["WHERE GOLD CAME FROM"], UI.Range(), A.L["SOURCES"])
  end
  local function srcMoney(v, dim)
    if v == 0 then return S.Color("-", "dim") end
    return dim and S.Color(U.CoinsShort(v), "dim") or U.CoinsShort(v)
  end
  local function setSrc(row, d)
    row.d = d
    if d.color then S.SetColor(row.dot, C[d.color] or C.grey) end
    row.dot:SetShown(d.color ~= nil and row ~= srcTotal)
    row.label:SetText(d.excluded and S.Color(d.label, "dim") or d.label)
    row.inn:SetText(srcMoney(d.inn, d.excluded))
    row.out:SetText(srcMoney(-d.out, d.excluded))
    row.net:SetText(d.excluded and srcMoney(d.net, true) or S.Signed(d.net))
  end
  -- max: the largest in or out of the rows shown (nil: no bar, the total)
  local function setBar(row, max)
    local d = row.d
    local on = max ~= nil and max > 0 and srcBarW > 0 and not d.excluded
    row.barIn:SetShown(on and d.inn > 0)
    row.barOut:SetShown(on and d.out > 0)
    if not on then return end
    local half = srcBarW / 2
    local cx = srcBarR + half
    row.barIn:ClearAllPoints()
    row.barIn:SetPoint("RIGHT", row, "RIGHT", -cx, 0)
    row.barIn:SetSize(math.max(1, d.inn / max * half), 6)
    row.barOut:ClearAllPoints()
    row.barOut:SetPoint("LEFT", row, "RIGHT", -cx, 0)
    row.barOut:SetSize(math.max(1, d.out / max * half), 6)
  end
  -- Columns from the right edge: Net, Out, the bar, In, each as wide as its widest text (header and total
  -- included); the label takes the rest. In and Out go when the label would not fit; the bar comes only with room
  -- to spare.
  local function placeColumns()
    local rows = { srcHead, srcTotal }
    for _, r in ipairs(srcRows) do if r:IsShown() then rows[#rows + 1] = r end end
    local function widest(k)
      local w = 0
      for _, r in ipairs(rows) do if r[k] then w = math.max(w, r[k]:GetStringWidth() or 0) end end
      return math.ceil(w) + 2
    end
    local lw, iw, ow, nw = widest("label"), widest("inn"), widest("out"), widest("net")
    local room = srcW - 8 - 16 - 6 - nw - 4 -- the row inset, the dot, the right pad and Net
    local spare = room - (iw + 4 + ow + 4) - lw
    srcThree = spare >= 0
    srcBarW = (srcThree and spare >= SRC_BAR_MIN + 4) and math.min(SRC_BAR_MAX, spare - 4) or 0
    local outR = 6 + nw + 4
    srcBarR = outR + ow + 4
    local innR = srcBarR + (srcBarW > 0 and srcBarW + 4 or 0)
    local labelR = srcThree and (innR + iw + 4) or outR
    local function at(fs, row, right, w, shown)
      fs:ClearAllPoints()
      fs:SetPoint("RIGHT", row, "RIGHT", -right, 0)
      fs:SetWidth(w)
      fs:SetShown(shown)
    end
    local all = { srcHead, srcTotal }
    for _, r in ipairs(srcRows) do all[#all + 1] = r end
    for _, row in ipairs(all) do
      at(row.net, row, 6, nw, true)
      at(row.out, row, outR, ow, srcThree)
      at(row.inn, row, innR, iw, srcThree)
      if row.label then
        row.dot:ClearAllPoints()
        row.dot:SetPoint("LEFT", row, "LEFT", 6, 0)
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", row, "LEFT", 16, 0)
        row.label:SetPoint("RIGHT", row, "RIGHT", -labelR, 0)
      end
    end
  end
  local function fillSources()
    local d = srcData
    if not d then return end
    local list, n = d.rows, #d.rows
    -- the rows that fit between the header and the total; the gold on hand line only when it fits as well
    local lh = S.RowH(SRC_ROW_H, S.Fonts.small)
    local free = srcH - 26 - 2 * lh - 8
    local foot = d.held ~= nil and free >= lh
    if foot then free = free - lh end
    local shown = math.min(n, math.max(0, math.floor(free / lh)), #srcRows)
    local fold -- the last row shown holds the sources that do not fit (never the AH row)
    if n > shown and shown >= 2 then
      fold = { key = "more", label = A.L["+%s more"]:format(n - shown + 1), inn = 0, out = 0, count = 0, names = {} }
      for i = shown, n do
        local r = list[i]
        fold.names[#fold.names + 1] = r.label
        if not r.excluded then fold.inn, fold.out, fold.count = fold.inn + r.inn, fold.out + r.out, fold.count + r.count end
      end
      fold.net = fold.inn - fold.out
    end
    local function at(i) return (fold and i == shown) and fold or list[i] end
    local max = 0
    for i = 1, shown do
      local r = at(i)
      if not r.excluded then max = math.max(max, r.inn, r.out) end
    end
    for i, row in ipairs(srcRows) do
      local r = i <= shown and at(i) or nil
      row:SetShown(r ~= nil)
      if r then setSrc(row, r) end
    end
    local T = d.total
    setSrc(srcTotal, { key = "total", label = A.L["Total"], inn = T.inn, out = T.out, net = T.net, count = T.count })
    placeColumns()
    for i = 1, shown do setBar(srcRows[i], max) end
    setBar(srcTotal, nil)
    srcFoot:SetShown(foot)
    if foot then
      -- the longest wording that fits the panel (the tooltip has the numbers)
      local u, held = d.unexplained, S.Signed(d.held)
      local rest = u == 0 and A.L["all of it recorded"] or A.L["%s not explained"]:format(U.CoinsShort(math.abs(u)))
      local room = srcW - 8 - 12
      for _, s in ipairs({ A.L["Gold on hand %s, %s"]:format(held, rest), A.L["On hand %s, %s"]:format(held, rest),
        A.L["On hand %s"]:format(held) }) do
        srcFoot.text:SetText(s)
        if (srcFoot.text:GetStringWidth() or 0) <= room then break end
      end
    end
    srcTotal:ClearAllPoints()
    srcTotal:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 4, 6 + (foot and lh or 0))
    srcTotal:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -4, 6 + (foot and lh or 0))
  end
  -- w, h: the panel's size
  local function layoutSources(w, h)
    local lh = S.RowH(SRC_ROW_H, S.Fonts.small)
    srcW, srcH = w, h
    local top = 26
    for i, row in ipairs(srcRows) do
      row:SetHeight(lh)
      row:ClearAllPoints()
      row:SetPoint("TOPLEFT", side, "TOPLEFT", 4, -(top + i * lh))
      row:SetPoint("TOPRIGHT", side, "TOPRIGHT", -4, -(top + i * lh))
    end
    srcHead:SetHeight(lh)
    srcTotal:SetHeight(lh)
    srcHead:ClearAllPoints()
    srcHead:SetPoint("TOPLEFT", side, "TOPLEFT", 4, -top)
    srcHead:SetPoint("TOPRIGHT", side, "TOPRIGHT", -4, -top)
    srcFoot:SetHeight(lh)
    srcFoot:ClearAllPoints()
    srcFoot:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", 4, 6)
    srcFoot:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -4, 6)
    fillSources()
  end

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
  -- Top to bottom: search, tiles, the three panels, then the recent list down to the bottom edge.
  -- The recent list wants RECENT_WANT rows; the panels take the rest, never less than their content needs.
  -- The card under the tiles: its lines fill the left column first, then the right one. Returns the height it takes.
  -- Lines that do not fit in maxH (what the rest of the page leaves) are not shown, the last ones first.
  local function placeCard(y, W, maxH)
    local n = #cardLines
    local lh = cardRowH()
    local colW = math.max(1, (W - 2 * CARD_PAD - CARD_COL_GAP) / 2)
    cardPlaced = nil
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
    cardPlaced = count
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
    local lh = S.RowH(SRC_ROW_H, S.Fonts.small)
    local searchOn = A.Modules.On("market") -- the search opens Market: without it the box is gone and the tiles move up
    searchBox:SetShown(searchOn)
    goBtn:SetShown(searchOn)
    local searchH = searchOn and (searchBox:GetHeight() or 24) or 0
    place(goBtn, W - goBtn:GetWidth(), 0, goBtn:GetWidth(), searchH)
    place(searchBox, 0, 0, W - goBtn:GetWidth() - GAP, searchH)
    local y = searchOn and (searchH + GAP) or 0
    place(kpiRow, 0, y, W, kpiH)
    y = y + kpiH + GAP

    local headH, padB = 26, 4
    local sideNeed = 26 + 5 * lh + 8 -- the sources panel: header, the AH and one more row, total, gold on hand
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
    fitChartTitle()
    layoutSources(rest - chartW - GAP, midH)
    fitSourcesTitle()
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
      crafts = function() local tools = ctx.Page("goldmaking"); return tools and tools:CraftRows() or {} end,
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
    setMoneyTiles(tiles, db, now, range, char, extra)

    local RS = A.Results.Cached(db, range, char, now, extra)
    local top = RS.changes[1]
    change.changes = RS.changes
    if top then
      -- a long item name drops the action (the hover lists it in full)
      changeTile:SetRanged(range, A.Results.ImpactText(top), UI.ResultsChangeText(top), top.perWeek and "green" or "gold",
        S.ItemName(top.itemName or "?", top.itemID, top.link))
    else
      changeTile:SetRanged(range, S.Color("-", "dim"), S.Color(A.L["nothing to fix in this range"], "muted"), "accent")
    end
    self:RefreshPanels(db, now, range, char, extra)
    self:RefreshCard()

    -- Recent activity (newest first, AH and other gold): the most the list can hold, so a taller page needs no new query
    events = DD.Recent(db, char, now, extra, RECENT_MAX)
    if #events == 0 then
      local hint = UI.FilterHint()
      recentEmpty:SetText(hint and (A.L["No activity recorded yet"] .. "\n" .. hint) or A.L["No activity recorded yet"])
    end
    recentEmpty:SetShown(#events == 0)
    more:SetShown(#events > 0)
    renderRecent(now)
  end

  function page:RefreshPanels(db, now, range, char, extra)
    -- Profit curve
    local scoped = Q.Scoped(db, char, now, extra)
    local spec, series = A.Chart.GoldSpec(scoped, M.StartT(range, now), now, DD.OtherCounted(db, char, now, extra))
    local cum = series[#series] and series[#series].cum or 0
    if spec.price then spec.price.lineKey = DD.Verdict(cum) end -- green when the period ended up
    chart:SetData(spec)
    chartPanel.total:SetText(#series > 0 and S.Signed(cum) or "")
    fitChartTitle()
    fitSourcesTitle()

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

    -- Where gold came from
    srcData = DD.Sources(db, range, char, now, extra)
    fillSources()
  end

  function renderRecent(now)
    now = now or time()
    for i, r in ipairs(rrows) do
      local e = i <= recentFit and events[i] or nil
      r:SetShown(e ~= nil)
      if e then
        r.ago:SetText(U.Ago(now - (e.t or now)))
        r.e = e
        r.badge:SetKind(e.kind)
        r.icon:SetShown(not e.other)
        if e.other then
          r.name:SetText(A.Other.SourceText(e.source, e.kind))
          r.qty:SetText("")
        else
          r.icon:Set(e.itemID or e.link, e.itemName)
          r.name:SetText(S.ItemName(e.itemName, e.itemID, e.link))
          r.qty:SetText(A.L["x%s"]:format(e.qty))
        end
        r.amount:SetText(e.amount and S.Signed(e.amount) or S.Color("-", "dim"))
      end
    end
  end

  function page:Export()
    if not A.DB.ready then return end
    local db, now, char = A.DB.Get(), time(), UI.state.char
    local extra = ctx.Extra()
    local scoped = Q.Scoped(db, char, now, extra)
    local lines = {}
    local startT = M.StartT(UI.Range(), now)
    local step = M.CurveStep(startT, now)
    for _, p in ipairs(M.NetSeries(scoped, startT, now, M.Day0(), DD.OtherCounted(db, char, now, extra), step)) do
      lines[#lines + 1] = { M.CurveDate(p.t, step), p.ah, p.other, p.inn, p.out, p.net, p.cum }
    end
    return Q.CSV({ "Date", "AH net", "Other net", "In", "Out", "Net", "Cumulative" }, lines)
  end

  return page
end

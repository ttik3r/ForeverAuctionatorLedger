-- Ledger page (the default page), in two layouts (FAL-402; DeskData.Layout: Settings > Ledger page and the Simple |
-- Detailed switch in the page's top row pick one per mode). Both: a search box that opens Market, the tiles, three
-- panels side by side and the newest events, scrolling, along the bottom.
--   Simple: three tiles (Today, the range net, On the AH), net worth, the profit chart (UI/ProfitChart.lua: bars
--     stacked Auction house / everything else, the running total) and where gold came from.
--   Detailed: five tiles (Today, This week, the range net, On the AH, Next move), Wealth with the held stock, the
--     profit chart coloured by source and where gold came from with diverging bars, linked to the chart
--     (UI/LedgerHome.lua); the recent list names today's farming gold per hour.
-- The money tiles, the chart, the sources and the recent events count all gold: the AH plus quests, loot, vendors,
-- repairs and the rest of Ledger/Other.lua. In Goblinomics a "From your tools" ribbon (Ledger/ToolsCard.lua) sits
-- under the tiles: one part per module that is on and has something to say, each opening its tool.
-- The chart panel has a Profit | Gold | Net worth switch: Gold draws the gold held per day, Net worth gold plus items (A.Chart.WalletSpec).
-- The title bar gold opens the page on Gold, a Net worth row on Net worth. Numbers come from Ledger/DeskData.lua; nothing is computed here.
-- See docs/design.md, "UI v2: Trading desk" and docs/plan-modes.md.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local DD = A.DeskData

-- Row heights are the stock ones; Skin.RowH scales them for compact themes.
local RECENT_MAX, RECENT_ROW_H = 100, 17 -- the newest events the list scrolls through; older ones are in Activity
-- Where gold came from: rows built (the AH and every Other kind) and the in / out bar's width range (narrower: no bar)
local SRC_MAX, SRC_ROW_H, SRC_BAR_MIN, SRC_BAR_MAX = 12, 16, 24, 64
local WORTH_W, WORTH_W_MAX, WORTH_ROW_H, WORTH_STALE = 180, 380, 20, 7 * 86400
-- Net worth columns: cash, the holdings by category (Inventory.CATS), the total, and the gold in the mailbox before the
-- total while some character has any (the widest set only where it fits). A narrow panel keeps cash and the total.
local WORTH_COL_W, WORTH_NAME_MIN, WORTH_HEAD_H = 46, 56, 14
local WORTH_COLS = { { key = "gold", title = A.L["CASH"] }, { key = "mat", title = A.L["MATS"] }, { key = "gear", title = A.L["GEAR"] },
  { key = "cons", title = A.L["CONS"] }, { key = "other", title = A.L["OTHER"] }, { key = "value", title = A.L["TOTAL"] } }
local WORTH_COLS_NARROW = { WORTH_COLS[1], WORTH_COLS[6] }
local WORTH_COLS_MAIL = { WORTH_COLS[1], WORTH_COLS[2], WORTH_COLS[3], WORTH_COLS[4], WORTH_COLS[5],
  { key = "mail", title = A.L["MAIL"] }, WORTH_COLS[6] }
-- The net worth widths are for the normal text size and grow with the small text.
local function worthScale() local _, size = S.Fonts.small:GetFont(); return math.max(1, (size or 10) / 10) end
local function worthColW() return math.ceil(WORTH_COL_W * worthScale()) end
local function worthFullW(cols) return 8 + 12 + math.ceil(WORTH_NAME_MIN * worthScale()) + #cols * worthColW() end -- fits every column of cols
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

-- The money tiles by key: today, week, range (the range net, all gold) and ah (On the AH); a missing key is skipped.
local function setMoneyTiles(t, db, now, range, char, extra)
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
  t.today:Set(A.L["Today"], S.Signed(TL.today.net), sub, tone(TL.today), short)
  if t.week then
    sub, short = vsPrev(TL.week, A.L["prev week"])
    t.week:Set(A.L["This week"], S.Signed(TL.week.net), sub, tone(TL.week), short)
  end
  sub, short = vsPrev(TL.range, (range == "session" or range == "today" or range == "reset") and A.L["before"] or A.L["prev %s"]:format(range))
  t.range:SetRanged(range, S.Signed(TL.range.net), sub, tone(TL.range), short)
  local soon = L.soon > 0 and S.Color(A.L["%d expire in 2h"]:format(L.soon), "orange")
    or S.Color(A.L["none expire in 2h"], "muted")
  local count = (L.count == 1 and A.L["%d posting"] or A.L["%d postings"]):format(L.count)
  t.ah:Set(A.L["On the AH"], U.CoinsShort(L.gold), count .. ", " .. soon, "catAh",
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

  -- The layout switch at the right of the search row: Simple | Detailed, the current mode's pick (DeskData.Layout).
  local switch = CreateFrame("Frame", nil, f)
  page.layoutButtons = {}
  local function layout() return DD.Layout(UI.Settings(), A.Mode.Pro()) end
  page.Layout = function() return layout() end
  do
    local prev
    for _, v in ipairs({ { "simple", A.L["Simple"] }, { "detailed", A.L["Detailed"] } }) do
      local b = S.FitWidth(S.Button(switch, v[2], 64, 24, function() page:SetLayout(v[1]) end), 64)
      b:SetPoint("LEFT", prev or switch, prev and "RIGHT" or "LEFT", prev and 4 or 0, 0)
      page.layoutButtons[v[1]], prev = b, b
    end
  end
  local function switchW() return page.layoutButtons.simple:GetWidth() + 4 + page.layoutButtons.detailed:GetWidth() end

  -- KPI rows: Detailed's Today, This week, the range net, On the AH, Next move; Simple's Today, the range net, On the AH
  local kpiRow, tiles = UI.KpiRow(f, { 1, 1, 1, 1, 1.3 }, GAP)
  local kpi3, tiles3 = UI.KpiRow(f, { 1, 1, 1 }, GAP)
  page.tiles, page.tiles5, page.tiles3 = tiles, tiles, tiles3
  local changeTile = tiles[5]
  rangedTile(tiles[3], A.L["NET"])
  rangedTile(tiles3[2], A.L["NET"])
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

  -- From your tools (Goblinomics only): one line of ToolsCard.Lines under the tiles, in both layouts.
  local ribbon = UI.LedgerRibbon(f, ctx)
  ribbon.frame:Hide()
  page.ribbon = ribbon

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
  -- Detailed: today's farming gold per hour, left of "All activity >"
  local farm = S.Text(recent, S.FONT_SMALL, "RIGHT", C.muted)
  farm:SetPoint("RIGHT", more, "LEFT", -10, 0)
  farm:SetWordWrap(false)
  farm:Hide()
  page.farming = farm

  local events, recentNow, recentExtent = {}, 0, RECENT_ROW_H
  local renderRecent

  -- The list scrolls (wheel and scroll bar, as the other lists): a ScrollBox builds only the rows on screen
  -- and reuses them; rrows holds those built.
  local scrollBox = CreateFrame("Frame", nil, recent, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, recent, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 2)
  local recentView = CreateScrollBoxListLinearView()
  recentView:SetElementExtent(RECENT_ROW_H)
  page.recentBox = scrollBox
  local rrows = {}
  page.recentRows = rrows
  local function buildRow(r)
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
      if self.e.other then UI.AddFoldedParts(GameTooltip, self.e) end
      GameTooltip:AddLine(A.L["Click: open it in Activity"], 0.8, 0.8, 0.8)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    rrows[#rrows + 1] = r
  end
  local function fillRow(r, e)
    if not r.built then r.built = true; buildRow(r) end
    r.icon:SetSize(math.min(14, recentExtent - 2), math.min(14, recentExtent - 2))
    r.ago:SetText(U.Ago(recentNow - (e.t or recentNow)))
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
  recentView:SetElementInitializer("AHLedgerRowTemplate", fillRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, recentView)
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText(A.L["No activity recorded yet"])

  -- Net worth | profit curve | where gold came from
  local worthPanel = S.Panel(f, { title = A.L["Net worth"] })
  local chartPanel = S.Panel(f, { title = A.L["Profit curve"] })
  local side = S.Panel(f, { title = A.L["Where gold came from"] })

  -- Net worth per character (Wallet.PerChar: the last point of the Net worth chart's series), one column per part.
  local wrows, worthData, worthAcc = {}, {}, nil
  local function cells(parent, color)
    local t = {}
    for i = 1, #WORTH_COLS_MAIL do t[i] = S.Text(parent, S.FONT_SMALL, "RIGHT", color) end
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
      page:ShowChart("worth")
      UI.ChangedNow()
    end)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not (d and GameTooltip) then return end
      GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
      GameTooltip:SetText(d.char, 1, 0.82, 0)
      GameTooltip:AddDoubleLine(A.L["Net worth"], U.Coins(d.value, true), 0.8, 0.8, 0.8, 1, 1, 1)
      GameTooltip:AddDoubleLine(A.L["Cash"], U.Coins(d.gold, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddDoubleLine(A.L["Items and auctions, after the AH cut"], U.Coins(d.items, true), 0.6, 0.6, 0.6, 1, 1, 1)
      if (d.mail or 0) > 0 then
        GameTooltip:AddDoubleLine(A.L["Gold in the mailbox"], U.Coins(d.mail, true), 0.6, 0.6, 0.6, 1, 1, 1)
      end
      if d.parts and (d.parts.unpriced or 0) > 0 then
        GameTooltip:AddLine(A.L["%s items without a price, not counted"]:format(d.parts.unpriced), 0.7, 0.7, 0.7)
      end
      if not d.parts then GameTooltip:AddLine(A.L["Categories show after this character's next login"], 0.7, 0.7, 0.7) end
      GameTooltip:AddLine(A.L["Updated %s"]:format(U.Ago(math.max(0, time() - d.t))), 0.7, 0.7, 0.7)
      GameTooltip:AddLine(A.L["Click for this character's net worth chart"], 0.7, 0.7, 0.7)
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
    local v = (key == "gold" or key == "value" or key == "mail") and d[key] or (d.parts and d.parts[key])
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
    local pw = worthPanel:GetWidth() or 0
    local cols = (worthAcc and worthAcc.mail > 0 and pw >= worthFullW(WORTH_COLS_MAIL)) and WORTH_COLS_MAIL
      or pw >= worthFullW(WORTH_COLS) and WORTH_COLS or WORTH_COLS_NARROW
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
      elseif worthAcc and worthAcc.partial and col.key ~= "gold" and col.key ~= "mail" then txt = S.Color(txt, "dim") end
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

  -- Profit | Gold | Net worth on a row under the panel's header: the profit curve, the gold held per day, or gold plus
  -- items per day (the Filters character or all). The pick lasts for the session; the title bar gold opens the page
  -- on Gold and a Net worth row on Net worth.
  local chartView = "profit"
  page.chartButtons = {}
  do
    local prev
    for _, v in ipairs({ { "profit", A.L["Profit"] }, { "gold", A.L["Gold"] }, { "worth", A.L["Net worth"] } }) do
      local b = S.FitWidth(S.Button(chartPanel, v[2], 40, 18, function() page:SetChart(v[1]) end), 40)
      if prev then b:SetPoint("LEFT", prev, "RIGHT", 4, 0) else b:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 8, -24) end
      page.chartButtons[v[1]], prev = b, b
    end
  end
  chartPanel.total = S.Text(chartPanel, S.FONT, "RIGHT")
  chartPanel.total:SetPoint("TOPRIGHT", chartPanel, "TOPRIGHT", -10, -7)
  local function textW(fs) return (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0 end
  local function fitHeader(room, minStep)
    if chartView == "gold" then
      UI.FitRangeHeader(chartPanel.title, room, A.L["YOUR GOLD"], UI.Range(), A.L["GOLD"], minStep)
    elseif chartView == "worth" then
      UI.FitRangeHeader(chartPanel.title, room, A.L["NET WORTH"], UI.Range(), A.L["NET WORTH"], minStep)
    else
      UI.FitRangeHeader(chartPanel.title, room, A.L["PROFIT CURVE"], UI.Range(), A.L["PROFIT"], minStep)
    end
  end
  -- the least width the panel needs to show its short title next to the total
  local function chartTitleNeed()
    fitHeader(0, 3)
    return math.ceil(textW(chartPanel.title) + textW(chartPanel.total)) + 19 + 8
  end
  local function fitChartTitle()
    fitHeader((chartPanel:GetWidth() or 0) - 19 - 8 - textW(chartPanel.total))
  end
  local chart = UI.CreateProfitChart(chartPanel)
  chart.frame:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 6, -46)
  chart.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -6, 4)
  page.chart = chart
  -- the Gold and Net worth views: the gold curve (Chart.WalletSpec) drawn on the panel itself
  local goldChart = A.Chart.Create(chartPanel, { flat = true })
  goldChart.frame:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 6, -46)
  goldChart.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -6, 4)
  goldChart.frame:Hide()
  page.goldChart = goldChart
  function page:ChartView() return chartView end
  -- "profit" | "gold" | "worth": what the chart shows; the caller refreshes (SetChart does)
  function page:ShowChart(v)
    chartView = (v == "gold" or v == "worth") and v or "profit"
    for k, b in pairs(page.chartButtons) do b:SetSelected(k == chartView) end
  end
  function page:SetChart(v)
    self:ShowChart(v)
    self:Refresh()
  end
  page:ShowChart("profit")
  -- Detailed: Wealth and where gold came from with diverging bars, linked to the chart
  local wealth = UI.LedgerWealth(f, ctx)
  local flow = UI.LedgerFlow(f, ctx)
  flow.chart = chart
  page.wealth, page.flow = wealth, flow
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
  -- tone: a colour name for the amount (the excluded rows dim, the Out column muted), nil for plain text
  local function srcMoney(v, tone)
    if v == 0 then return S.Color("-", "dim") end
    return tone and S.Color(U.CoinsShort(v), tone) or U.CoinsShort(v)
  end
  local function setSrc(row, d)
    row.d = d
    if d.color then S.SetColor(row.dot, C[d.color] or C.grey) end
    row.dot:SetShown(d.color ~= nil and row ~= srcTotal)
    row.label:SetText(d.excluded and S.Color(d.label, "dim") or d.label)
    row.inn:SetText(srcMoney(d.inn, d.excluded and "dim"))
    row.out:SetText(srcMoney(-d.out, d.excluded and "dim" or "muted")) -- Net carries the gain or loss colour
    row.net:SetText(d.excluded and srcMoney(d.net, "dim") or S.Signed(d.net))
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
  -- Top to bottom: the search row (with the layout switch), the tiles, the ribbon (Goblinomics), the three panels,
  -- then the recent list down to the bottom edge. The recent list wants RECENT_WANT rows; the panels take the rest,
  -- never less than their content needs.
  local RECENT_WANT, RECENT_MIN = 8, 3
  local shownLayout, arrangedMail
  local function arrange()
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    if W <= 0 or H <= 0 or not A.DB.ready then return end
    local detailed = layout() == "detailed"
    shownLayout = layout()
    arrangedMail = worthAcc ~= nil and worthAcc.mail > 0 -- the Net worth panel's width follows it
    local kpiH = S.KpiHeight()
    local rh, wh = S.RowH(RECENT_ROW_H, S.Fonts.small), S.RowH(WORTH_ROW_H, S.Fonts.small)
    local lh = S.RowH(SRC_ROW_H, S.Fonts.small)
    local searchOn = A.Modules.On("market") -- the search opens Market: without it the box is gone, the switch stays
    searchBox:SetShown(searchOn)
    goBtn:SetShown(searchOn)
    local rowH = searchBox:GetHeight() or 24
    local sw = switchW()
    place(switch, W - sw, 0, sw, rowH)
    for k, b in pairs(page.layoutButtons) do b:SetHeight(rowH); b:SetSelected(k == shownLayout) end
    place(goBtn, W - sw - GAP - goBtn:GetWidth(), 0, goBtn:GetWidth(), rowH)
    place(searchBox, 0, 0, W - sw - goBtn:GetWidth() - 2 * GAP, rowH)
    local y = rowH + GAP
    kpiRow:SetShown(detailed)
    kpi3:SetShown(not detailed)
    page.tiles = detailed and tiles or tiles3
    place(detailed and kpiRow or kpi3, 0, y, W, kpiH)
    y = y + kpiH + GAP
    local ribbonOn = A.Mode.Pro() and ribbon:Count() > 0
    ribbon.frame:SetShown(ribbonOn)
    if ribbonOn then
      local bh = S.RowH(22, S.Fonts.small)
      place(ribbon.frame, 0, y, W, bh)
      ribbon:Layout()
      y = y + bh + GAP
    end

    local headH, padB = 26, 4
    local sideNeed = 26 + 5 * lh + 8 -- the sources panel: header, the AH and one more row, total, gold on hand
    local midMin = math.max(sideNeed, 120)
    if detailed then midMin = math.max(midMin, 26 + 8 * S.RowH(16, S.Fonts.small) + 16) end
    local recentMin = headH + RECENT_MIN * rh + padB
    local avail = H - y
    local recentH = math.max(recentMin, math.min(headH + RECENT_WANT * rh + padB, avail - GAP - midMin))
    recentH = math.min(recentH, math.max(1, avail - GAP - midMin)) -- never push the panels under the minimum on a tiny page
    recentH = math.max(recentH, headH + rh + padB)
    local midH = math.max(1, avail - GAP - recentH)

    worthPanel:SetShown(not detailed); side:SetShown(not detailed)
    wealth.panel:SetShown(detailed); flow.panel:SetShown(detailed)
    if detailed then
      local ww = math.floor((W - 2 * GAP) * 0.32)
      local fw = math.floor((W - 2 * GAP) * 0.32)
      local cw = W - ww - fw - 2 * GAP
      place(wealth.panel, 0, y, ww, midH)
      place(chartPanel, ww + GAP, y, cw, midH)
      place(flow.panel, ww + cw + 2 * GAP, y, fw, midH)
      page.panels = { wealth.panel, chartPanel, flow.panel }
      wealth:Layout(); flow:Layout()
    else
      -- the panel widens to fit the category columns when 40% of the page holds them; else cash and total only
      local wide = W * 0.4 >= worthFullW(WORTH_COLS)
      local maxW = (worthAcc and worthAcc.mail > 0) and math.max(WORTH_W_MAX, worthFullW(WORTH_COLS_MAIL)) or WORTH_W_MAX
      local worthW = wide and math.floor(math.min(maxW, W * 0.4)) or worthBaseW()
      local rest = W - worthW - GAP
      local chartW = math.floor((rest - GAP) * (wide and 0.5 or 0.55))
      chartW = math.max(chartW, math.min(chartTitleNeed(), rest - GAP - 40)) -- its title never runs into its total
      place(worthPanel, 0, y, worthW, midH)
      place(chartPanel, worthW + GAP, y, chartW, midH)
      place(side, worthW + chartW + 2 * GAP, y, rest - chartW - GAP, midH)
      placeRows(wrows, worthPanel, 26 + WORTH_HEAD_H, wh)
      layoutSources(rest - chartW - GAP, midH)
      fitSourcesTitle()
      page.panels = { worthPanel, chartPanel, side }
    end
    fitChartTitle()
    y = y + midH + GAP

    place(recent, 0, y, W, recentH)
    scrollBox:ClearAllPoints()
    scrollBox:SetPoint("TOPLEFT", recent, "TOPLEFT", 4, -headH)
    -- whole rows only: no half row at the bottom, at rest or scrolled to the end
    local room = recentH - headH - padB
    scrollBox:SetPoint("BOTTOMRIGHT", recent, "BOTTOMRIGHT", -16, padB + room - math.max(1, math.floor(room / rh)) * rh)
    if rh ~= recentExtent then recentExtent = rh; recentView:SetElementExtent(rh) end
    more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    more:SetSize(more.fs:GetStringWidth() + 8, 16)
    -- the farming line only where it fits beside the heading and the link
    farm:SetShown(detailed and (farm:GetText() or "") ~= "")
    if farm:IsShown() then
      local room = W - 20 - textW(recent.title) - more:GetWidth() - 30
      farm:SetWidth(math.max(1, room))
      farm:SetShown(room >= textW(farm))
    end
    if not detailed then layoutWorth() end
    renderRecent()
  end
  f:SetScript("OnSizeChanged", arrange)
  -- a layout pick, the mode or the modules can change what the page shows
  local function relayout() if f:IsVisible() then arrange(); page:Refresh() end end
  A.Modules.Subscribe(relayout) -- the search box, the ribbon's parts
  A.Mode.Subscribe(relayout) -- the mode's layout, the ribbon
  A.SellAdvisor.Subscribe(function() if f:IsVisible() then page:RefreshCard() end end)
  A.SniperPicks.Subscribe(function() if f:IsVisible() then page:RefreshCard() end end)
  -- The switch: the current mode's pick (both with Same layout in both modes).
  function page:SetLayout(v)
    DD.SetLayout(UI.Settings(), A.Mode.Pro(), v)
    arrange()
    self:Refresh()
    if UI.RefreshSettings then UI.RefreshSettings() end
  end

  -- The ribbon's parts (Goblinomics only), with the tools' own cached rows as sources. The page re-arranges when the
  -- number of parts changed (none: no ribbon, what is below moves up).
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
    local changed = (#lines > 0) ~= (ribbon:Count() > 0)
    ribbon:Set(lines)
    if changed then arrange() end
  end
  S.OnRelayout(arrange)

  -- Held stock for Wealth (Inventory.Storage at 1, 3 and 7 days), cached until the data, bags or prices change.
  local storeCache
  local function storage(db, now, char, realm)
    local I, H = A.Inventory, A.History
    local key = table.concat({ tostring(char), tostring(realm), M.DayOf(now), A.Data.version or 0,
      I.Stamp(), H and H.Stamp() or 0 }, "|")
    if storeCache and storeCache.key == key then return storeCache.R end
    local chars = A.Wallet.Chars(db, char, "inv", realm)
    if char and #chars > 0 and realm then
      local known = Q.CharRealms(db)[char]
      if known and known ~= realm then chars[1] = nil end
    end
    local priceOf, thenOf = M.HeldPrices(now)
    storeCache = { key = key, R = I.Storage(db, chars, priceOf, thenOf, { 1, 3, 7 }) }
    return storeCache.R
  end
  -- Today's farming (DeskData.FarmingToday), cached per data version and minute.
  local farmCache
  local function farmText(db, now, char, extra)
    if not A.Modules.PageOn("farming") then return "" end
    local key = table.concat({ tostring(char), A.Data.version or 0, math.floor(now / 60) }, "|")
    if not (farmCache and farmCache.key == key) then
      local F = DD.FarmingToday(db, char, now, extra, UI.FarmPricer(db, now))
      local txt = ""
      if F then
        local m = math.floor(F.secs / 60)
        txt = A.L["Farming today %s/hour · %s"]:format(U.CoinsShort(F.gph), string.format("%dh %02dm", math.floor(m / 60), m % 60))
      end
      farmCache = { key = key, text = txt }
    end
    return farmCache.text
  end

  function page:Refresh()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, ctx.Extra()
    if shownLayout ~= layout() then arrange() end
    local detailed = layout() == "detailed"
    if detailed then
      setMoneyTiles({ today = tiles[1], week = tiles[2], range = tiles[3], ah = tiles[4] }, db, now, range, char, extra)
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
    else
      setMoneyTiles({ today = tiles3[1], range = tiles3[2], ah = tiles3[3] }, db, now, range, char, extra)
    end
    self:RefreshPanels(db, now, range, char, extra)
    self:RefreshCard()

    -- Recent activity (newest first, AH and other gold): RECENT_MAX events, so a taller page or a scroll needs no new query
    events = DD.Recent(db, char, now, extra, RECENT_MAX)
    if #events == 0 then
      local hint = UI.FilterHint()
      recentEmpty:SetText(hint and (A.L["No activity recorded yet"] .. "\n" .. hint) or A.L["No activity recorded yet"])
    end
    recentEmpty:SetShown(#events == 0)
    more:SetShown(#events > 0)
    local ft = detailed and farmText(db, now, char, extra) or ""
    if ft ~= (farm:GetText() or "") then farm:SetText(ft); arrange() end
    renderRecent(now)
  end

  -- The profit chart's data: DeskData.ProfitBuckets with colours, the legend and the tooltip per bucket.
  local function partName(k)
    if k == "ah" then return A.L["Auction house"] end
    if k == "rest" then return A.L["Everything else"] end
    return A.Other.KIND_LABEL[k] or k
  end
  local function chartSpec(db, now, range, char, extra, detailed)
    local P = DD.ProfitBuckets(db, range, char, now, extra, detailed)
    P.colors = S.CAT_COLORS
    local hourly = P.step < 86400
    local legend = {}
    if not detailed then
      legend[1] = { color = S.CatColor("ah"), text = A.L["Auction house"] }
      legend[2] = { color = S.CatColor("rest"), text = A.L["Everything else"] }
    end
    legend[#legend + 1] = { text = A.L["running total"] }
    legend[#legend + 1] = { plain = true, text = hourly and A.L["Per hour"] or A.L["Per day"] }
    legend[#legend + 1] = { mark = C.green, text = A.L["best"] }
    legend[#legend + 1] = { mark = C.red, text = A.L["worst"] }
    P.legend = legend
    P.tooltip = function(i, tip)
      local b = P.buckets[i]
      if not b then return end
      tip:SetText(date(hourly and "%Y-%m-%d %H:00" or "%Y-%m-%d", b.t), C.gold[1], C.gold[2], C.gold[3])
      for _, k in ipairs(P.keys) do
        local v = b.parts[k]
        if v then tip:AddDoubleLine(partName(k), U.SignedMoney(v), 0.8, 0.8, 0.8, 1, 1, 1) end
      end
      tip:AddDoubleLine(A.L["Net"], U.SignedMoney(b.net), 1, 1, 1, 1, 1, 1)
      tip:AddDoubleLine(A.L["Running total"], U.SignedMoney(b.cum), 0.8, 0.8, 0.8, 1, 1, 1)
      if i == P.best then tip:AddLine(A.L["Best of the range"], C.green[1], C.green[2], C.green[3]) end
      if i == P.worst then tip:AddLine(A.L["Worst of the range"], C.red[1], C.red[2], C.red[3]) end
    end
    return P
  end

  function page:RefreshPanels(db, now, range, char, extra)
    local detailed = layout() == "detailed"
    -- The chart: the profit curve, the gold held per day, or gold plus items. Wealth (Detailed) reads the profit buckets either way.
    local gold = chartView ~= "profit"
    local P = (detailed or not gold) and chartSpec(db, now, range, char, extra, detailed) or nil
    chart.frame:SetShown(not gold)
    goldChart.frame:SetShown(gold)
    -- Detailed links the flow list to the profit chart's bars only: the Gold and Net worth views have none to hover
    chart.onHover = (detailed and not gold) and function(i) flow:ShowBucket(i and chart.spec.buckets[i] or nil) end or nil
    if not detailed or gold then flow:ShowBucket(nil) end
    if gold then
      local spec, series = A.Chart.WalletSpec(db, char, M.StartT(range, now), now, chartView == "worth", extra and extra.realm)
      goldChart:SetData(spec)
      local held = series[#series]
      chartPanel.total:SetText(held and S.Color(U.CoinsShort(held.value), "gold") or "")
    else
      chart:SetData(P)
      local last = P.buckets[#P.buckets]
      chartPanel.total:SetText(last and S.Signed(last.cum) or "")
    end
    fitChartTitle()
    -- Stock line (Ledger/Capital.lua): market after the cut, cost, days to turn
    local CPR = A.Capital.Cached(db, char, now, extra)
    local line = A.Capital.Summary(CPR)
    if detailed then
      wealth:Refresh(db, now, range, char, extra, storage(db, now, char, extra and extra.realm), line, CPR, P.buckets)
      flow:Refresh(db, now, range, char, extra)
      return
    end
    fitSourcesTitle()

    -- Net worth per character
    worthData = A.Wallet.PerChar(db, char, now, extra and extra.realm)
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
      worthAcc = { value = 0, gold = 0, mail = 0 }
      for _, d in ipairs(worthData) do
        worthAcc.value, worthAcc.gold, worthAcc.mail = worthAcc.value + d.value, worthAcc.gold + d.gold, worthAcc.mail + (d.mail or 0)
        if d.parts then
          worthAcc.parts = worthAcc.parts or {}
          for _, k in ipairs(A.Inventory.CATS) do worthAcc.parts[k] = (worthAcc.parts[k] or 0) + (d.parts[k] or 0) end
        else
          worthAcc.partial = true
        end
      end
    end
    worthEmpty:SetShown(#worthData == 0)
    if not detailed and arrangedMail ~= (worthAcc ~= nil and worthAcc.mail > 0) then arrange() end
    stock.R = CPR
    stock:SetShown(line ~= nil)
    stock.text:SetText(line or "")
    layoutWorth()

    -- Where gold came from
    srcData = DD.Sources(db, range, char, now, extra)
    fillSources()
  end

  function renderRecent(now)
    recentNow = now or time()
    scrollBox:SetDataProvider(CreateDataProvider(events), ScrollBoxConstants and ScrollBoxConstants.RetainScrollPosition or nil)
  end

  function page:Export()
    if not A.DB.ready then return end
    local db, now, char = A.DB.Get(), time(), UI.state.char
    local extra = ctx.Extra()
    local scoped = Q.Scoped(db, char, now, extra)
    local lines = {}
    local startT = M.StartT(UI.Range(), now)
    local realm = extra and extra.realm
    if chartView == "gold" then
      for _, p in ipairs(A.Wallet.Series(db, char, startT, now, realm)) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.value, p.change }
      end
      return Q.CSV({ "Date", "Gold", "Change" }, lines)
    elseif chartView == "worth" then
      for _, p in ipairs(A.Wallet.NetWorth(db, char, startT, now, realm)) do
        lines[#lines + 1] = { date("%Y-%m-%d", p.t), p.gold, p.items, p.mail or 0, p.value }
      end
      return Q.CSV({ "Date", "Gold", "Items", "Mail", "Net worth" }, lines)
    end
    local step = M.CurveStep(startT, now)
    for _, p in ipairs(M.NetSeries(scoped, startT, now, M.Day0(), DD.OtherCounted(db, char, now, extra), step)) do
      lines[#lines + 1] = { M.CurveDate(p.t, step), p.ah, p.other, p.inn, p.out, p.net, p.cum }
    end
    return Q.CSV({ "Date", "AH net", "Other net", "In", "Out", "Net", "Cumulative" }, lines)
  end

  return page
end

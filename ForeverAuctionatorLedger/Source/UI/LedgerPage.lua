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
local A = FAL
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local DD = A.DeskData
local SP = S.Space

-- Panel rows are S.PanelRowH tall (21 px).
local RECENT_MAX = 100 -- the newest events the list scrolls through; older ones are in Activity
-- Where gold came from: rows built (the AH and every Other kind), the in / out bar's width range (narrower: no bar)
-- and the narrowest category bar behind a label
local SRC_MAX, SRC_BAR_MIN, SRC_BAR_MAX, SRC_CAT_MIN = 12, 24, 64, 4
local SRC_LABEL_PAD = 6 -- the label's text starts this far into its category bar (past the 2 px edge)
local WORTH_W, WORTH_W_MAX, WORTH_STALE = 180, 380, 7 * 86400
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
local function worthFullW(cols) return 2 * SP.xs + 2 * SP.s + math.ceil(WORTH_NAME_MIN * worthScale()) + #cols * worthColW() end -- fits every column of cols
local function worthBaseW() return math.ceil(WORTH_W * worthScale()) end
local GAP = SP.s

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
    if range then UI.FitRangeHeader(tile.label, tile:GetWidth() - S.KPI_INSET, title, range, shortTitle) end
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
  local searchBox = S.SearchBox(f, A.L["Search items"])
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
      local b = S.FitWidth(S.Button(switch, v[2], 64, nil, function() page:SetLayout(v[1]) end), 64)
      b:SetPoint("LEFT", prev or switch, prev and "RIGHT" or "LEFT", prev and SP.xs or 0, 0)
      page.layoutButtons[v[1]], prev = b, b
    end
  end
  local function switchW() return page.layoutButtons.simple:GetWidth() + SP.xs + page.layoutButtons.detailed:GetWidth() end

  -- KPI rows: Detailed's Today, This week, the range net, On the AH, Next move; Simple's Today, the range net, On the AH
  local kpiRow, tiles = UI.KpiRow(f, { 1, 1, 1, 1, 1.3 }, GAP)
  local kpi3, tiles3 = UI.KpiRow(f, { 1, 1, 1 }, GAP)
  page.tiles, page.tiles5, page.tiles3 = tiles, tiles, tiles3
  local changeTile = tiles[5]
  rangedTile(tiles[3], A.L["Net"])
  rangedTile(tiles3[2], A.L["Net"])
  -- Next move names no range: its lists are the last 30 days (weekly leaks) and the stock held now.
  -- The top change of Stats > Results; click opens it, hover lists the top changes.
  local change = CreateFrame("Button", nil, changeTile)
  change:SetAllPoints(changeTile)
  change:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(change:GetHighlightTexture(), C.hi)
  change:SetScript("OnClick", function() ctx.Go("stats", "results") end)
  change:SetScript("OnEnter", function(self)
    local tip = S.Tip(self, "ANCHOR_BOTTOM")
    if not tip then return end
    tip:Title(A.L["Next move"], "gold")
    local weekly = false
    for i, c in ipairs(self.changes or {}) do
      if i == 1 then tip:Line(A.L["What to change, last 30 days"], "gold") end
      tip:Data(i .. ". " .. UI.ResultsChangeText(c), A.Results.ImpactText(c))
      tip:Line(c.reason, "dim", true)
      weekly = weekly or c.perWeek
    end
    for i, c in ipairs(self.aged or {}) do
      if i == 1 then tip:Line(A.L["Aged stock to sell, held now"], "gold") end
      tip:Data(i .. ". " .. UI.ResultsChangeText(c), A.Results.ImpactText(c))
      tip:Line(c.reason, "dim", true)
    end
    if weekly then tip:Line(A.L["/week: gold lost per week over the last 30 days."], "dim", true) end
    if A.Mode.Pro() and A.Modules.On("stats") then tip:Hint("click", A.L["open Stats > Results"]) end
    tip:Show()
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
  more:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -SP.m, -(SP.s - 1))
  more:SetScript("OnClick", function() ctx.Go("activity") end)
  more:SetScript("OnEnter", function(self) self.fs:SetTextColor(C.num[1], C.num[2], C.num[3]) end)
  more:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.accent[1], C.accent[2], C.accent[3]) end)
  more.fs:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
  page.allActivity = more
  -- Detailed: today's farming gold per hour, left of "All activity >"
  local farm = S.Text(recent, S.FONT_SMALL, "RIGHT", C.muted)
  farm:SetPoint("RIGHT", more, "LEFT", -SP.m, 0)
  farm:SetWordWrap(false)
  farm:Hide()
  page.farming = farm

  local events, recentNow, recentExtent = {}, 0, S.PanelRowH()
  local renderRecent

  -- The list scrolls (wheel and scroll bar, as the other lists): a ScrollBox builds only the rows on screen
  -- and reuses them; rrows holds those built.
  local scrollBox = CreateFrame("Frame", nil, recent, "WowScrollBoxList")
  local scrollBar = CreateFrame("EventFrame", nil, recent, "MinimalScrollBar")
  scrollBar:SetPoint("TOPLEFT", scrollBox, "TOPRIGHT", 4, -2)
  scrollBar:SetPoint("BOTTOMLEFT", scrollBox, "BOTTOMRIGHT", 4, 2)
  local recentView = CreateScrollBoxListLinearView()
  recentView:SetElementExtent(recentExtent)
  page.recentBox = scrollBox
  local rrows = {}
  page.recentRows = rrows
  local function buildRow(r)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.ago = S.Text(r, S.FONT_SMALL, "LEFT", C.muted)
    r.ago:SetPoint("LEFT", r, "LEFT", SP.s, 0); r.ago:SetWidth(54)
    r.badge = S.Badge(r, 62)
    r.badge:SetPoint("LEFT", r, "LEFT", SP.s + 56, 0)
    r.icon = S.Icon(r, 14)
    r.icon:SetPoint("LEFT", r, "LEFT", SP.s + 128, 0)
    r.amount = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.amount:SetPoint("RIGHT", r, "RIGHT", -SP.s, 0)
    r.amount:SetWidth(120)
    r.qty = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.qty:SetPoint("RIGHT", r.amount, "LEFT", -SP.s, 0); r.qty:SetWidth(40)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.qty, "LEFT", -SP.s, 0)
    -- opens Activity on the view that holds the event: the AH events or Other (as the view toggle does, remembered)
    r:SetScript("OnClick", function(self)
      ctx.Go("activity")
      local ap = ctx.Page("activity")
      if ap and self.e then ap:SetView(self.e.other and "other" or "ah") end
    end)
    r:SetScript("OnEnter", function(self)
      if not self.e then return end
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      tip:Title(self.name:GetText() or "")
      if self.e.other then UI.AddFoldedParts(tip, self.e) end
      tip:Hint("click", A.L["open it in Activity"]):Show()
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
    local oname, ocount, oprefix, oid
    if e.other then oname, ocount, oprefix, oid = A.Other.RowItem(e, S.IDForName) end
    r.icon:SetShown(not e.other or oname ~= nil)
    if oname then -- a vendor or mount line: the item's icon (the question mark while its id is unknown), name and count
      r.icon:Set(oid, oname)
      r.name:SetText(S.VendorItemName(oname, oid, oprefix))
      r.qty:SetText(A.L["x%s"]:format(ocount))
    elseif e.other then
      r.name:SetText(A.Other.SourceText(e.source, e.kind))
      r.qty:SetText("")
    else
      r.icon:Set(e.itemID or e.link, e.itemName)
      r.name:SetText(S.ItemName(e.itemName, e.itemID, e.link))
      r.qty:SetText(A.L["x%s"]:format(e.qty))
    end
    r.amount:SetText(e.amount and S.Signed(e.amount) or S.Color("-", "dim"))
  end
  recentView:SetElementInitializer("FALRowTemplate", fillRow)
  ScrollUtil.InitScrollBoxListWithScrollBar(scrollBox, scrollBar, recentView)
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText(A.L["No activity recorded yet"])

  -- Net worth | profit curve | where gold came from
  local worthPanel = S.Panel(f, { title = A.L["Net worth"] })
  local chartPanel = S.Panel(f, { title = A.L["Profit curve"] })
  local side = S.Panel(f, { title = A.L["Where gold came from"] })

  -- Net worth per character (Wallet.PerChar: the last point of the Net worth chart's series), one column per part. The
  -- rows that fit show; with more characters the wheel scrolls them (FAL-639), Total and Stock stay put.
  local wrows, worthData, worthAcc, worthNames, worthNow = {}, {}, nil, {}, 0
  local function cells(parent, color)
    local t = {}
    for i = 1, #WORTH_COLS_MAIL do t[i] = S.Text(parent, S.FONT_SMALL, "RIGHT", color) end
    return t
  end
  local function wrow(i)
    if wrows[i] then return wrows[i] end
    local r = CreateFrame("Button", nil, worthPanel)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.cells = cells(r)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r, "LEFT", SP.s, 0)
    r:SetScript("OnClick", function(self)
      if not self.char then return end
      UI.state.char = self.char
      page:ShowChart("worth")
      UI.ChangedNow()
    end)
    r:SetScript("OnEnter", function(self)
      local d = self.d
      if not d then return end
      local tip = S.Tip(self, "ANCHOR_RIGHT")
      if not tip then return end
      tip:Title(d.char, "gold")
      tip:Data(A.L["Net worth"], U.Coins(d.value, true))
      tip:Data(A.L["Cash"], U.Coins(d.gold, true))
      tip:Data(A.L["Items and postings"], U.Coins(d.items, true))
      if (d.mail or 0) > 0 then
        tip:Data(A.L["Gold in the mailbox"], U.Coins(d.mail, true))
      end
      if d.parts and (d.parts.unpriced or 0) > 0 then
        tip:Line(A.L["%s items without a price, not counted"]:format(d.parts.unpriced), "dim")
      end
      if not d.parts then tip:Line(A.L["Shown after next login"], "dim") end
      tip:Line(A.L["Updated %s"]:format(U.Ago(math.max(0, time() - d.t))), "dim")
      tip:Hint("click", A.L["open this character's net worth chart"]):Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    wrows[i] = r
    return r
  end
  local layoutWorth
  local worthScroll = S.RowScroller(worthPanel, function() layoutWorth() end)
  -- the head row (column titles, muted capitals) sits one gap under the title; the total row at the bottom, a rule over it
  local worthHead = CreateFrame("Frame", nil, worthPanel)
  worthHead:SetHeight(WORTH_HEAD_H)
  worthHead.cells = cells(worthHead, C.muted)
  worthPanel.rule = worthPanel:CreateTexture(nil, "ARTWORK")
  worthPanel.rule:SetHeight(1)
  S.SetColor(worthPanel.rule, C.border)
  worthPanel.totalLabel = S.Text(worthPanel, S.FONT_SMALL, "LEFT", C.text)
  local worthTotal = CreateFrame("Frame", nil, worthPanel)
  worthTotal:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", SP.xs, SP.xs)
  worthTotal:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -SP.xs, SP.xs)
  worthTotal.cells = cells(worthTotal, C.text)
  worthPanel.totalLabel:SetPoint("LEFT", worthTotal, "LEFT", SP.s, 0)
  local worthEmpty = S.Text(worthPanel, S.FONT_DISABLE, "CENTER")
  worthEmpty:SetPoint("LEFT", worthPanel, "LEFT", SP.m, -8)
  worthEmpty:SetPoint("RIGHT", worthPanel, "RIGHT", -SP.m, -8)
  worthEmpty:SetHeight(32)
  worthEmpty:SetWordWrap(true)
  worthEmpty:SetText(A.L["Open your bags to record net worth"])
  -- Capital line above the total: held stock after the AH cut and at cost, days to turn; click opens Stats > Capital.
  local stock = CreateFrame("Button", nil, worthPanel)
  stock:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(stock:GetHighlightTexture(), C.hi)
  local function stockLink() S.SetColor(stock:GetHighlightTexture(), C.hi, (not A.Mode.Pro()) and 0 or nil) end
  stockLink(); A.Mode.Subscribe(stockLink)
  stock.text = S.Text(stock, S.FONT_SMALL, "LEFT")
  stock.text:SetPoint("TOPLEFT", stock, "TOPLEFT", SP.s, -1)
  stock.text:SetPoint("BOTTOMRIGHT", stock, "BOTTOMRIGHT", -SP.s, 1)
  stock.text:SetWordWrap(true)
  -- Capital is a Goblinomics section: in Ledger mode the line is information only (no link, no highlight).
  stock:SetScript("OnClick", function() if A.Mode.Pro() then ctx.Go("stats", "capital") end end)
  stock:SetScript("OnEnter", function(self)
    local R = self.R
    if not R then return end
    local tip = S.Tip(self, "ANCHOR_RIGHT")
    if not tip then return end
    tip:Title(A.L["Capital tied up"], "gold")
    tip:Data(A.L["Market value (14-day median)"], U.CoinsShort(R.value))
    tip:Data(A.L["At cost"], U.CoinsShort(R.cost))
    tip:Data(A.L["Unrealised P/L"], S.Signed(R.unrealised))
    if R.uncounted > 0 then
      tip:Line((R.uncounted == 1 and A.L["%s item not counted: no price or no known cost."] or A.L["%s items not counted: no price or no known cost."]):format(R.uncounted), "dim", true)
    end
    if R.underwater > 0 then tip:Data(A.L["Underwater"], A.L["%s items, %s at risk"]:format(R.underwater, U.CoinsShort(R.atRisk)), "red") end
    tip:Line(A.L["Days to turn: held units over your own sale rate, weighted by gold."], "dim", true)
    if A.Mode.Pro() and A.Modules.On("stats") then tip:Hint("click", A.L["open Stats > Capital"]) end
    tip:Show()
  end)
  stock:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.stock = stock
  page.worth = { panel = worthPanel, rows = wrows, scroll = worthScroll }
  local function stockH()
    if not stock:IsShown() then return 0 end
    return math.ceil(stock.text:GetStringHeight() or 0) + 4
  end

  -- A cell: "-" for nothing, a dim en dash when the character has no category breakdown yet (the row's tooltip says
  -- so); under 1g drops the copper,
  -- from 100,000g on "123k" / "1.2M" so it fits the column.
  local function worthText(d, key)
    local v = (key == "gold" or key == "value" or key == "mail") and d[key] or (d.parts and d.parts[key])
    if v == nil then return S.Color(UI.UNKNOWN, "dim") end
    if v <= 0 then return S.Color("-", "dim") end
    if v < 10000 then return U.Coins(v >= 100 and v - v % 100 or v) end
    return U.CoinsCompact(v)
  end
  local function placeCells(list, parent, cols)
    for i, fs in ipairs(list) do
      fs:SetShown(cols[i] ~= nil)
      if cols[i] then
        fs:ClearAllPoints()
        fs:SetPoint("RIGHT", parent, "RIGHT", -SP.s - (#cols - i) * worthColW(), 0)
        fs:SetWidth(worthColW() - 4)
      end
    end
  end

  function layoutWorth()
    local h = worthPanel:GetHeight() or 0
    local sh = stockH()
    local wh = S.PanelRowH()
    local headY = S.HeadH()
    stock:SetHeight(math.max(1, sh))
    worthHead:ClearAllPoints()
    worthHead:SetPoint("TOPLEFT", worthPanel, "TOPLEFT", SP.xs, -headY)
    worthHead:SetPoint("TOPRIGHT", worthPanel, "TOPRIGHT", -SP.xs, -headY)
    worthTotal:SetHeight(wh)
    worthPanel.rule:ClearAllPoints()
    worthPanel.rule:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", SP.m, SP.xs + wh + 2)
    worthPanel.rule:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -SP.m, SP.xs + wh + 2)
    stock:ClearAllPoints()
    stock:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", SP.xs, SP.xs + wh + 4)
    stock:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -SP.xs, SP.xs + wh + 4)
    local fit = h > 0 and math.max(1, math.floor((h - headY - WORTH_HEAD_H - sh - wh - SP.xs - 4) / wh)) or 0
    local shown = math.min(#worthData, fit)
    local off = worthScroll:Set(#worthData, shown)
    local pw = worthPanel:GetWidth() or 0
    local cols = (worthAcc and worthAcc.mail > 0 and pw >= worthFullW(WORTH_COLS_MAIL)) and WORTH_COLS_MAIL
      or pw >= worthFullW(WORTH_COLS) and WORTH_COLS or WORTH_COLS_NARROW
    local top = headY + WORTH_HEAD_H
    for i = 1, math.max(shown, #wrows) do
      local d = i <= shown and worthData[off + i] or nil
      local r = d and wrow(i) or wrows[i]
      r:SetShown(d ~= nil)
      r.d, r.char = d, d and d.char
      if d then
        r:SetHeight(wh)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", worthPanel, "TOPLEFT", 4, -top - (i - 1) * wh)
        r:SetPoint("TOPRIGHT", worthPanel, "TOPRIGHT", -4, -top - (i - 1) * wh)
        placeCells(r.cells, r, cols)
        r.name:SetPoint("RIGHT", r, "RIGHT", -SP.s - #cols * worthColW(), 0)
        r.name:SetText(A.Inventory.ShortName(d.char, worthNames):match("^[^%-]+") or d.char)
        r:SetAlpha(worthNow - d.t > WORTH_STALE and 0.5 or 1)
        for j, col in ipairs(cols) do r.cells[j]:SetText(worthText(d, col.key)) end
      end
    end
    worthScroll:Place(top, shown * wh)
    worthHead:SetShown(#worthData > 0)
    placeCells(worthHead.cells, worthHead, cols)
    for j, col in ipairs(cols) do worthHead.cells[j]:SetText(col.title) end
    placeCells(worthTotal.cells, worthTotal, cols)
    -- account categories sum only the characters with a breakdown: dimmed until every character has one
    for j, col in ipairs(cols) do
      local txt = worthAcc and worthText(worthAcc, col.key) or ""
      if worthAcc and col.key == "value" then txt = U.CoinsCompact(worthAcc.value)
      elseif worthAcc and worthAcc.partial and col.key ~= "gold" and col.key ~= "mail" then txt = S.Color(txt, "dim") end
      worthTotal.cells[j]:SetText(txt)
    end
    local hidden = #worthData - shown
    local label = worthPanel.totalLabel
    -- up to the left edge of the first column's cell (placeCells), 4 px clear of it
    local room = pw - 2 * SP.xs - 2 * SP.s - #cols * worthColW()
    for _, t in ipairs({ A.L["Total  +%s more"]:format(hidden), A.L["Total  +%s"]:format(hidden), A.L["Total"] }) do
      label:SetText(hidden > 0 and t or (#worthData > 0 and A.L["Total"] or ""))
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
      local b = S.FitWidth(S.Button(chartPanel, v[2], 40, nil, function() page:SetChart(v[1]) end), 40)
      if prev then b:SetPoint("LEFT", prev, "RIGHT", SP.xs, 0) end
      page.chartButtons[v[1]], prev = b, b
    end
  end
  chartPanel.total = S.Text(chartPanel, S.FONT, "RIGHT")
  chartPanel.total:SetPoint("TOPRIGHT", chartPanel, "TOPRIGHT", -SP.m, -(SP.s - 1))
  local function textW(fs) return (fs.GetUnboundedStringWidth or fs.GetStringWidth)(fs) or 0 end
  local function fitHeader(room, minStep)
    if chartView == "gold" then
      UI.FitRangeHeader(chartPanel.title, room, A.L["Your gold"], UI.Range(), A.L["Gold"], minStep)
    elseif chartView == "worth" then
      UI.FitRangeHeader(chartPanel.title, room, A.L["Net worth"], UI.Range(), A.L["Net worth"], minStep)
    else
      UI.FitRangeHeader(chartPanel.title, room, A.L["Profit curve"], UI.Range(), A.L["Profit"], minStep)
    end
  end
  -- the least width the panel needs to show its short title next to the total
  local function chartTitleNeed()
    fitHeader(0, 3)
    return math.ceil(UI.HeaderWidth(chartPanel.title) + textW(chartPanel.total)) + 2 * SP.m + SP.s
  end
  local function fitChartTitle()
    fitHeader((chartPanel:GetWidth() or 0) - 2 * SP.m - SP.s - textW(chartPanel.total))
  end
  local chart = UI.CreateProfitChart(chartPanel)
  page.chart = chart
  -- the Gold and Net worth views: the gold curve (Chart.WalletSpec) drawn on the panel itself
  local goldChart = A.Chart.Create(chartPanel, { flat = true })
  goldChart.frame:Hide()
  -- the view buttons one gap under the title (as tall as the theme's btnH), the chart under them; follows the text size
  -- (arrange)
  local function placeChartBody()
    local top = S.HeadH()
    local first = page.chartButtons.profit
    first:ClearAllPoints()
    first:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", SP.m, -top)
    for _, c in ipairs({ chart, goldChart }) do
      c.frame:ClearAllPoints()
      c.frame:SetPoint("TOPLEFT", first, "BOTTOMLEFT", 0, -SP.xs)
      c.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -SP.m, SP.s)
    end
  end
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
  -- bottom. A narrow panel drops the bar, then the In and Out columns. A click opens Stats > Gold flow.
  local srcData, srcW, srcH, srcBarW, srcBarR, srcThree = nil, 0, 0, 0, 0, true
  local srcLabelW = 0 -- the label column: where a category bar can reach
  local function srcTip(self)
    local d = self.d
    local tip = d and S.Tip(self, "ANCHOR_LEFT")
    if not tip then return end
    tip:Title(d.label .. " · " .. UI.RANGE_NAME[UI.Range()], "gold")
    tip:Data(A.L["In"], U.Coins(d.inn, true)):Data(A.L["Out"], U.Coins(d.out, true))
    tip:Data(A.L["Net"], U.SignedMoney(d.net)):Data(A.L["Records"], tostring(d.count))
    if d.key == "ah" then
      tip:Line(A.L["In: sales and refunded deposits.\nOut: AH cut, deposits, purchases and cancel fees."], "dim", true)
    elseif d.key == "total" then
      tip:Line(A.Other.IncludeTransfers() and A.L["Every source."] or A.L["Every source, transfers between your characters left out."], "dim", true)
    elseif d.names then
      tip:Line(table.concat(d.names, ", "), "dim", true)
    end
    if d.excluded then
      tip:Line(A.L["Gold moved between your own characters: not in the total (Settings > Your data > Gold counting)."], "dim", true)
    end
    if A.Modules.On("stats") then tip:Hint("click", A.L["open Stats > Gold flow"]) end
    tip:Show()
  end
  local function srcRow()
    local r = CreateFrame("Button", nil, side)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    -- the category bar behind the label: as wide as the source's share of the largest in or out (setCat), in its
    -- category colour at 30% with a 2 px solid left edge
    r.catBar = r:CreateTexture(nil, "BACKGROUND")
    r.catEdge = r:CreateTexture(nil, "BORDER")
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
  srcTotal.catBar:Hide(); srcTotal.catEdge:Hide()
  srcTotal.rule = srcTotal:CreateTexture(nil, "ARTWORK")
  srcTotal.rule:SetHeight(1)
  srcTotal.rule:SetPoint("TOPLEFT", srcTotal, "TOPLEFT", 4, 0)
  srcTotal.rule:SetPoint("TOPRIGHT", srcTotal, "TOPRIGHT", -4, 0)
  S.SetColor(srcTotal.rule, C.border)
  -- the change of the gold on hand against what the ledger recorded
  local srcFoot = CreateFrame("Frame", nil, side)
  srcFoot:EnableMouse(true)
  srcFoot.text = S.Text(srcFoot, S.FONT_SMALL, "LEFT", C.muted)
  srcFoot.text:SetPoint("LEFT", srcFoot, "LEFT", SP.s, 0)
  srcFoot.text:SetPoint("RIGHT", srcFoot, "RIGHT", -SP.s, 0)
  srcFoot:SetScript("OnEnter", function(self)
    local d = srcData
    local tip = d and d.held and S.Tip(self, "ANCHOR_LEFT")
    if not tip then return end
    tip:Title(A.L["Gold on hand"], "gold")
    tip:Data(A.L["Change since %s"]:format(date("%Y-%m-%d %H:%M", d.since)), U.SignedMoney(d.held))
    tip:Data(A.L["Recorded, transfers included"], U.SignedMoney(d.held - d.unexplained))
    tip:Data(A.L["Not explained"], U.SignedMoney(d.unexplained))
    if d.inMail then tip:Data(A.L["In the mail"], U.Money(d.inMail)) end
    tip:Help({ sections = { { rows = {
      A.L["Gold with no record, like mail taken before the addon loaded or a character played without it."] } } },
      foot = A.L["Counts from the start of the UTC day the range starts in; a character first seen later counts from the day after its first reading."] })
    tip:Show()
  end)
  srcFoot:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.sourceRows, page.sourceTotal, page.sourceFoot = srcRows, srcTotal, srcFoot

  local function fitSourcesTitle()
    UI.FitRangeHeader(side.title, (side:GetWidth() or 0) - 2 * SP.m, A.L["Where gold came from"], UI.Range(), A.L["Sources"])
  end
  -- tone: a colour name for the amount (the excluded rows dim, the Out column muted), nil for plain text
  local function srcMoney(v, tone)
    if v == 0 then return S.Color("-", "dim") end
    return tone and S.Color(U.CoinsShort(v), tone) or U.CoinsShort(v)
  end
  local function setSrc(row, d)
    row.d = d
    if d.color then
      S.SetColor(row.catBar, C[d.color] or C.grey, 0.3)
      S.SetColor(row.catEdge, C[d.color] or C.grey, 1)
    end
    row.label:SetText(d.excluded and S.Color(d.label, "dim") or d.label)
    row.inn:SetText(srcMoney(d.inn, d.excluded and "dim"))
    row.out:SetText(srcMoney(-d.out, d.excluded and "dim" or "muted")) -- Net carries the gain or loss colour
    row.net:SetText(d.excluded and srcMoney(d.net, "dim") or S.Signed(d.net))
  end
  -- max: the largest in or out of the rows shown (nil: no bars, the total)
  local function setBar(row, max)
    local d = row.d
    -- the category bar behind the label: the source's larger side against the largest, at most the label's column
    local cat = max ~= nil and max > 0 and d.color ~= nil and not d.excluded
    row.catBar:SetShown(cat); row.catEdge:SetShown(cat)
    if cat then
      local w = math.min(srcLabelW, math.max(SRC_CAT_MIN, math.floor(math.max(d.inn, d.out) / max * srcLabelW + 0.5)))
      local h = math.max(1, (row:GetHeight() or 0) - 4)
      row.catBar:ClearAllPoints(); row.catBar:SetPoint("LEFT", row, "LEFT", SP.s, 0); row.catBar:SetSize(w, h)
      row.catEdge:ClearAllPoints(); row.catEdge:SetPoint("LEFT", row, "LEFT", SP.s, 0); row.catEdge:SetSize(2, h)
    end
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
    local room = srcW - 2 * SP.xs - SP.s - SRC_LABEL_PAD - SP.s - nw - 4 -- the row insets, the bar's pad, the label's, the right pad and Net
    local spare = room - (iw + 4 + ow + 4) - lw
    srcThree = spare >= 0
    srcBarW = (srcThree and spare >= SRC_BAR_MIN + 4) and math.min(SRC_BAR_MAX, spare - 4) or 0
    local outR = SP.s + nw + 4
    srcBarR = outR + ow + 4
    local innR = srcBarR + (srcBarW > 0 and srcBarW + 4 or 0)
    local labelR = srcThree and (innR + iw + 4) or outR
    srcLabelW = math.max(0, srcW - 2 * SP.xs - SP.s - labelR)
    local function at(fs, row, right, w, shown)
      fs:ClearAllPoints()
      fs:SetPoint("RIGHT", row, "RIGHT", -right, 0)
      fs:SetWidth(w)
      fs:SetShown(shown)
    end
    local all = { srcHead, srcTotal }
    for _, r in ipairs(srcRows) do all[#all + 1] = r end
    for _, row in ipairs(all) do
      at(row.net, row, SP.s, nw, true)
      at(row.out, row, outR, ow, srcThree)
      at(row.inn, row, innR, iw, srcThree)
      if row.label then
        row.label:ClearAllPoints()
        row.label:SetPoint("LEFT", row, "LEFT", SP.s + SRC_LABEL_PAD, 0)
        row.label:SetPoint("RIGHT", row, "RIGHT", -labelR, 0)
      end
    end
  end
  local function fillSources()
    local d = srcData
    if not d then return end
    local list, n = d.rows, #d.rows
    -- the rows that fit between the header and the total; the gold on hand line only when it fits as well
    local lh = S.PanelRowH()
    local free = srcH - S.HeadH() - 2 * lh - 8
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
      if d.inMail then rest = rest .. ", " .. A.L["%s in the mail"]:format(U.CoinsShort(d.inMail)) end
      local room = srcW - 2 * SP.xs - 2 * SP.s
      for _, s in ipairs({ A.L["Gold on hand %s, %s"]:format(held, rest), A.L["On hand %s, %s"]:format(held, rest),
        A.L["On hand %s"]:format(held) }) do
        srcFoot.text:SetText(s)
        if (srcFoot.text:GetStringWidth() or 0) <= room then break end
      end
    end
    srcTotal:ClearAllPoints()
    srcTotal:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", SP.xs, SP.s + (foot and lh or 0))
    srcTotal:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -SP.xs, SP.s + (foot and lh or 0))
  end
  -- w, h: the panel's size
  local function layoutSources(w, h)
    local lh = S.PanelRowH()
    srcW, srcH = w, h
    local top = S.HeadH()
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
    srcFoot:SetPoint("BOTTOMLEFT", side, "BOTTOMLEFT", SP.xs, SP.s)
    srcFoot:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -SP.xs, SP.s)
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
    local rh = S.PanelRowH()
    local lh = rh
    placeChartBody()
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

    local headH, padB = S.HeadH(), SP.xs
    local sideNeed = headH + 5 * lh + 8 -- the sources panel: header, the AH and one more row, total, gold on hand
    local midMin = math.max(sideNeed, 120)
    if detailed then midMin = math.max(midMin, headH + 8 * lh + 16) end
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
      layoutSources(rest - chartW - GAP, midH)
      fitSourcesTitle()
      page.panels = { worthPanel, chartPanel, side }
    end
    fitChartTitle()
    y = y + midH + GAP

    place(recent, 0, y, W, recentH)
    scrollBox:ClearAllPoints()
    scrollBox:SetPoint("TOPLEFT", recent, "TOPLEFT", SP.xs, -headH)
    -- whole rows only: no half row at the bottom, at rest or scrolled to the end
    local room = recentH - headH - padB
    scrollBox:SetPoint("BOTTOMRIGHT", recent, "BOTTOMRIGHT", -16, padB + room - math.max(1, math.floor(room / rh)) * rh)
    if rh ~= recentExtent then recentExtent = rh; recentView:SetElementExtent(rh) end
    more.fs:SetTextColor(C.accent[1], C.accent[2], C.accent[3])
    more:SetSize(more.fs:GetStringWidth() + 8, 16)
    -- the farming line only where it fits beside the heading and the link
    farm:SetShown(detailed and (farm:GetText() or "") ~= "")
    if farm:IsShown() then
      local room = W - 4 * SP.m - UI.HeaderWidth(recent.title) - more:GetWidth()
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
    local picks = A.SniperPicks.Shown() -- the deals the Deals list shows: low-trust ones only with Show low-trust
    return {
      char = UI.state.char or U.Char(), range = UI.Range(), settings = UI.Settings(),
      key = table.concat({ tostring(UI.state.char), tostring(UI.state.ah), tostring(last and last.t), tostring(Sn.HitsVersion()),
        #picks, picks[1] and picks[1].profit or 0 }, "|"),
      sniper = function()
        return { scanned = Sn.Status().total > 0, rows = Sn.BuyList().rows, picks = #picks, pickBest = picks[1] and picks[1].profit }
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
      local F = DD.FarmingToday(db, char, now, extra, A.Farming.Pricer(db, now))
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
      local top = A.Results.Top(RS)
      change.changes, change.aged = RS.changes, RS.aged
      if top then
        -- a long item name drops the action (the hover lists it in full)
        changeTile:Set(A.L["Next move"], A.Results.ImpactText(top), UI.ResultsChangeText(top), top.perWeek and "green" or "gold",
          S.ItemName(top.itemName or "?", top.itemID, top.link))
      else
        changeTile:Set(A.L["Next move"], S.Color("-", "dim"), S.Color(A.L["nothing to fix now"], "muted"), "accent")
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
    if k == "ah" then return A.L["AH"] end
    if k == "rest" then return A.L["Everything else"] end
    return A.Other.KIND_LABEL[k] or k
  end
  local function chartSpec(db, now, range, char, extra, detailed)
    local P = DD.ProfitBuckets(db, range, char, now, extra, detailed)
    P.colors = S.CAT_COLORS
    local hourly = P.step < 86400
    local legend = {}
    if not detailed then
      legend[1] = { color = S.CatColor("ah"), text = A.L["AH"] }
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
      tip = S.TipOn(tip)
      tip:Title(date(hourly and "%Y-%m-%d %H:00" or "%Y-%m-%d", b.t), "gold")
      for _, k in ipairs(P.keys) do
        local v = b.parts[k]
        if v then tip:Data(partName(k), U.SignedMoney(v)) end
      end
      tip:Data(A.L["Net"], U.SignedMoney(b.net))
      tip:Data(A.L["Running total"], U.SignedMoney(b.cum))
      if i == P.best then tip:Good(A.L["Best of the range"]) end
      if i == P.worst then tip:Line(A.L["Worst of the range"], "red") end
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
    worthNow, worthNames = now, {}
    for _, w in ipairs(worthData) do worthNames[#worthNames + 1] = w.char end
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

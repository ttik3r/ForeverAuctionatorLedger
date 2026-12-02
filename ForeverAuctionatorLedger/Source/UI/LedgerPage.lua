-- Ledger page (the default page): a search box that opens Market, four totals tiles (Today, This week, the
-- range net, On the AH), the profit waterfall line and the ten most recent events, then a Details toggle
-- (settings.ledgerDetails) that adds Change this week, the profit curve (daily net bars green when the period
-- ended up, red when down), net worth, since last login, the gold goal and winners and losers. Closed, the
-- page fits the window (the recent list shows as many rows as there is room for); open, it scrolls.
-- Numbers come from Ledger/DeskData.lua and Query.Totals; nothing is computed here.
-- See docs/design.md, "UI v2: Trading desk" and docs/plan-modes.md.
local A = AHLedger
local UI = A.UI
local S = UI.Skin
local C = S.C
local Q, M, U = A.Query, A.Market, A.Util
local DD = A.DeskData

-- Row heights are the stock ones; Skin.RowH scales them for compact themes.
local RECENT_ROWS, RECENT_ROW_H = 10, 17 -- the newest events shown, as many as there is room for
local WATERFALL_H = 22
local CHART_H = 170
local WL_ROWS, WL_ROW_H = 3, 16 -- winners and losers
local WORTH_W, WORTH_ROW_H, WORTH_STALE = 180, 20, 7 * 86400
local GAP = 6

local RANGE_NAME = { session = "this session", today = "today", ["7d"] = "7 days", ["30d"] = "30 days",
  ["90d"] = "90 days", reset = "since weekly reset", all = "all time" }
UI.RANGE_NAME = RANGE_NAME

function UI.CreateLedgerPage(parent, ctx)
  local page = {}
  local f = CreateFrame("Frame", nil, parent)
  page.frame = f
  -- Everything sits on a scrolling child. Details closed, the child is as tall as the page and does not scroll.
  local scroll = CreateFrame("ScrollFrame", nil, f)
  scroll:SetAllPoints(f)
  local content = CreateFrame("Frame", nil, scroll)
  content:SetSize(1, 1)
  scroll:SetScrollChild(content)
  page.scroll, page.content = scroll, content

  -- Search: Enter or [>] opens Market with the query and selects the first match.
  local searchBox = S.SearchBox(content, "Search any item for its price and your history...")
  local goBtn = S.Button(content, ">", 28, nil, function() page:Search() end)
  searchBox.edit:SetScript("OnEnterPressed", function(self) self:ClearFocus(); page:Search() end)
  page.searchBox, page.goButton = searchBox, goBtn
  function page:Search()
    local q = searchBox:GetText()
    searchBox:SetText("")
    ctx.Search(q)
  end

  -- KPI row: Today, This week, the range net, On the AH
  local kpiRow = CreateFrame("Frame", nil, content)
  local tiles = {}
  for i = 1, 4 do tiles[i] = S.Kpi(kpiRow) end
  S.SplitH(kpiRow, tiles, { 1, 1, 1, 1 }, GAP)

  -- Details block: Change this week, profit curve, net worth, since last login (shown by the toggle below)
  local det = CreateFrame("Frame", nil, content)
  local changeTile = S.Kpi(det)
  -- The top change of Stats > Results; click opens it, hover lists the top changes.
  local change = CreateFrame("Button", nil, changeTile)
  change:SetAllPoints(changeTile)
  change:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(change:GetHighlightTexture(), C.hi)
  change:SetScript("OnClick", function() ctx.Go("stats", "results") end)
  change:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    GameTooltip:SetText("What to change this week", C.gold[1], C.gold[2], C.gold[3])
    for i, c in ipairs(self.changes or {}) do
      GameTooltip:AddDoubleLine(i .. ". " .. UI.ResultsChangeText(c), A.Results.ImpactText(c), 1, 1, 1, 1, 1, 1)
      GameTooltip:AddLine(c.reason, C.muted[1], C.muted[2], C.muted[3], true)
    end
    GameTooltip:AddLine("Click for Stats > Results.", C.muted[1], C.muted[2], C.muted[3], true)
    GameTooltip:Show()
  end)
  change:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.change = change

  -- Profit waterfall: one line, click opens Stats > Money
  local wf = CreateFrame("Button", nil, content)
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
    GameTooltip:AddLine("Deposits are paid minus refunded, so the line adds up to the net. Click for Stats > Money.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  wf:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)

  page.waterfall = wf

  -- Recent activity: the newest events; "All activity >" opens the Activity page
  local recent = S.Panel(content, { title = "Recent activity" })
  local more = CreateFrame("Button", nil, recent)
  more.fs = S.ButtonText(more, S.Fonts.label, "All activity >")
  more:SetSize(more.fs:GetStringWidth() + 8, 16)
  more:SetPoint("TOPRIGHT", recent, "TOPRIGHT", -6, -6)
  more:SetScript("OnClick", function() ctx.Go("activity") end)
  more:SetScript("OnEnter", function(self) self.fs:SetTextColor(1, 1, 1) end)
  more:SetScript("OnLeave", function(self) self.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3]) end)
  more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
  page.allActivity = more

  local events, recentFit = {}, RECENT_ROWS
  local renderRecent

  local rrows = {}
  for i = 1, RECENT_ROWS do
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
    r.qty = S.Text(r, S.FONT_SMALL, "RIGHT", C.muted)
    r.qty:SetPoint("RIGHT", r.amount, "LEFT", -8, 0); r.qty:SetWidth(40)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r.icon, "RIGHT", 6, 0)
    r.name:SetPoint("RIGHT", r.qty, "LEFT", -8, 0)
    r:SetScript("OnClick", function() ctx.Go("activity") end)
    rrows[i] = r
  end
  local recentEmpty = S.Text(recent, S.FONT_DISABLE, "CENTER")
  recentEmpty:SetPoint("CENTER", recent, "CENTER", 0, -8)
  recentEmpty:SetText("No activity recorded yet")

  -- Details panels: profit curve, then net worth | since last login
  local worthPanel = S.Panel(det, { title = "Net worth" })
  local chartPanel = S.Panel(det, { title = "Profit curve" })
  local side = S.Panel(det, { title = "Since last login" })

  -- Profession cooldowns (AHL-68): one row per cooldown across characters; the panel is hidden with none
  local cdPanel = S.Panel(det, { title = "Cooldowns" })
  local CD_ROWS = 6
  local cdRows = {}
  for i = 1, CD_ROWS do cdRows[i] = S.Text(cdPanel, S.FONT_SMALL, "LEFT") end
  local cdShown = 0

  -- Net worth per character (Wallet.PerChar: the last point of the Market "Net worth" series).
  local wrows, worthData = {}, {}
  local WROWS = 12
  for i = 1, WROWS do
    local r = CreateFrame("Button", nil, worthPanel)
    r:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
    S.SetColor(r:GetHighlightTexture(), C.hi)
    r.val = S.Text(r, S.FONT_SMALL, "RIGHT")
    r.val:SetPoint("RIGHT", r, "RIGHT", -6, 0)
    r.name = S.Text(r, S.FONT_SMALL)
    r.name:SetPoint("LEFT", r, "LEFT", 6, 0)
    r.name:SetPoint("RIGHT", r.val, "LEFT", -6, 0)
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
      GameTooltip:AddDoubleLine("Gold", U.Coins(d.gold, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddDoubleLine("Items and auctions", U.Coins(d.items, true), 0.6, 0.6, 0.6, 1, 1, 1)
      GameTooltip:AddLine("Updated " .. U.Ago(math.max(0, time() - d.t)), 0.7, 0.7, 0.7)
      GameTooltip:AddLine("Click for the Net worth chart", 0.7, 0.7, 0.7)
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    wrows[i] = r
  end
  worthPanel.rule = worthPanel:CreateTexture(nil, "ARTWORK")
  worthPanel.rule:SetHeight(1)
  worthPanel.rule:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 8, 26)
  worthPanel.rule:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -8, 26)
  S.SetColor(worthPanel.rule, C.border)
  worthPanel.totalLabel = S.Text(worthPanel, S.FONT_SMALL, "LEFT", C.muted)
  worthPanel.totalLabel:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 10, 8)
  worthPanel.total = S.Text(worthPanel, S.FONT_SMALL, "RIGHT")
  worthPanel.total:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -10, 8)
  local worthEmpty = S.Text(worthPanel, S.FONT_DISABLE, "CENTER")
  worthEmpty:SetPoint("CENTER", worthPanel, "CENTER", 0, -8)
  worthEmpty:SetWidth(WORTH_W - 24)
  worthEmpty:SetHeight(32)
  worthEmpty:SetWordWrap(true)
  worthEmpty:SetText("Open your bags to record net worth")
  -- Capital line above the total: held stock at market and cost, days to turn; click opens Stats > Capital.
  local stock = CreateFrame("Button", nil, worthPanel)
  stock:SetPoint("BOTTOMLEFT", worthPanel, "BOTTOMLEFT", 4, 28)
  stock:SetPoint("BOTTOMRIGHT", worthPanel, "BOTTOMRIGHT", -4, 28)
  stock:SetHighlightTexture("Interface\\Buttons\\WHITE8X8", "ADD")
  S.SetColor(stock:GetHighlightTexture(), C.hi)
  stock.text = S.Text(stock, S.FONT_SMALL, "LEFT")
  stock.text:SetPoint("TOPLEFT", stock, "TOPLEFT", 6, -1)
  stock.text:SetPoint("BOTTOMRIGHT", stock, "BOTTOMRIGHT", -6, 1)
  stock.text:SetWordWrap(true)
  stock:SetScript("OnClick", function() ctx.Go("stats", "capital") end)
  stock:SetScript("OnEnter", function(self)
    local R = self.R
    if not (R and GameTooltip) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Capital tied up", C.gold[1], C.gold[2], C.gold[3])
    GameTooltip:AddDoubleLine("At market, after the cut", U.CoinsShort(R.value), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("At cost", U.CoinsShort(R.cost), 0.8, 0.8, 0.8, 1, 1, 1)
    GameTooltip:AddDoubleLine("Unrealised P/L", S.Signed(R.unrealised), 0.8, 0.8, 0.8, 1, 1, 1)
    if R.underwater > 0 then GameTooltip:AddDoubleLine("Underwater", R.underwater .. " items, " .. U.CoinsShort(R.atRisk) .. " at risk", 0.8, 0.8, 0.8, 1, 0.4, 0.4) end
    GameTooltip:AddLine("Days to turn: held units over your own sale rate, weighted by gold.", 0.7, 0.7, 0.7, true)
    GameTooltip:AddLine("Click for Stats > Capital.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  stock:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  page.stock = stock
  local function stockH()
    if not stock:IsShown() then return 0 end
    return 2 * (math.ceil(select(2, S.Fonts.small:GetFont()) or 10) + 1) + 4
  end

  local function layoutWorth()
    local h = worthPanel:GetHeight() or 0
    local sh = stockH()
    stock:SetHeight(math.max(1, sh))
    local fit = h > 0 and math.max(1, math.floor((h - 62 - sh) / S.RowH(WORTH_ROW_H, S.Fonts.small))) or WROWS
    local shown = math.min(#worthData, fit, WROWS)
    for i, r in ipairs(wrows) do
      local d = worthData[i]
      r:SetShown(d ~= nil and i <= shown)
    end
    local hidden = #worthData - shown
    worthPanel.totalLabel:SetText(hidden > 0 and ("TOTAL  +" .. hidden .. " more") or (#worthData > 0 and "TOTAL" or ""))
  end
  worthPanel:SetScript("OnSizeChanged", layoutWorth)

  chartPanel.total = S.Text(chartPanel, S.FONT, "RIGHT")
  chartPanel.total:SetPoint("TOPRIGHT", chartPanel, "TOPRIGHT", -10, -7)
  local chart = A.Chart.Create(chartPanel, { flat = true })
  chart.frame:SetPoint("TOPLEFT", chartPanel, "TOPLEFT", 2, -26)
  chart.frame:SetPoint("BOTTOMRIGHT", chartPanel, "BOTTOMRIGHT", -2, 2)
  page.chart = chart

  -- Side panel: since last login, gold goal, winners and losers
  side.login = S.Text(side, S.FONT_SMALL, "LEFT")
  side.login:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -28)
  side.login:SetPoint("RIGHT", side, "RIGHT", -10, 0)
  side.goal = S.Text(side, S.FONT_SMALL, "LEFT")
  side.goal:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -52)
  side.eta = S.Text(side, S.FONT_SMALL, "RIGHT", C.muted)
  side.eta:SetPoint("TOPRIGHT", side, "TOPRIGHT", -10, -52)
  side.goal:SetPoint("RIGHT", side.eta, "LEFT", -8, 0)
  side.bar = S.Bar(side, 100, 8)
  side.bar:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -68)
  side.bar:SetPoint("TOPRIGHT", side, "TOPRIGHT", -10, -68)
  local wlBox = CreateFrame("Frame", nil, side)
  wlBox:SetPoint("TOPLEFT", side, "TOPLEFT", 10, -86)
  wlBox:SetPoint("BOTTOMRIGHT", side, "BOTTOMRIGHT", -10, 4)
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
      wlRows[c][i] = r
    end
  end
  side.none = S.Text(side, S.FONT_DISABLE, "CENTER")
  side.none:SetPoint("BOTTOM", side, "BOTTOM", 0, 22)
  side.none:SetText("No profit or loss by item in this range")

  -- Details toggle and its hint, under the recent list
  local toggle = S.Button(content, "v Details", 96, nil, function() page:SetDetails(not page:DetailsOpen()) end)
  S.FitWidth(toggle, 96, 16)
  local hint = S.Text(content, S.FONT_SMALL, "LEFT", C.muted)
  hint:SetText("profit curve - change this week - goal - winners and losers - net worth")
  page.toggle, page.details = toggle, det

  -- Thin scroll indicator, over the right edge (the Settings page and Stats use the same look)
  local ind = CreateFrame("Frame", nil, f)
  ind:SetAllPoints(f)
  ind:SetFrameLevel((scroll:GetFrameLevel() or 1) + 8)
  local track = ind:CreateTexture(nil, "ARTWORK")
  track:SetWidth(3)
  track:SetPoint("TOPRIGHT", ind, "TOPRIGHT", -1, 0)
  track:SetPoint("BOTTOMRIGHT", ind, "BOTTOMRIGHT", -1, 0)
  S.SetColor(track, C.text, 0.07)
  local thumb = ind:CreateTexture(nil, "OVERLAY")
  thumb:SetWidth(3)
  S.SetColor(thumb, C.gold, 0.6)
  local function syncThumb()
    local range, h = scroll:GetVerticalScrollRange() or 0, scroll:GetHeight() or 0
    if range <= 0 or h <= 0 then thumb:Hide(); track:Hide(); return end
    track:Show(); thumb:Show()
    local ch = content:GetHeight() or h
    local th = math.max(24, h * h / math.max(ch, h))
    thumb:SetHeight(th)
    thumb:ClearAllPoints()
    thumb:SetPoint("TOPRIGHT", ind, "TOPRIGHT", -1, -((scroll:GetVerticalScroll() or 0) / range) * (h - th))
  end
  scroll:EnableMouseWheel(true)
  scroll:SetScript("OnMouseWheel", function(self, d)
    self:SetVerticalScroll(math.max(0, math.min(self:GetVerticalScrollRange() or 0, (self:GetVerticalScroll() or 0) - d * 36)))
    syncThumb()
  end)

  function page:DetailsOpen() return UI.Settings().ledgerDetails == true end

  -- Rows at the theme's heights (Skin.RowH). Top to bottom: search, tiles, waterfall, recent, toggle, details.
  local function placeRows(list, parentPanel, top, h, inset)
    inset = inset or 4
    for i, r in ipairs(list) do
      r:SetHeight(h)
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", parentPanel, "TOPLEFT", inset, -top - (i - 1) * h)
      r:SetPoint("TOPRIGHT", parentPanel, "TOPRIGHT", -inset, -top - (i - 1) * h)
    end
  end
  local function place(p, x, y, w, h, base)
    p:ClearAllPoints()
    p:SetPoint("TOPLEFT", base or content, "TOPLEFT", x, -y)
    p:SetSize(math.max(1, w), math.max(1, h))
  end
  local function arrange()
    local W, H = f:GetWidth() or 0, f:GetHeight() or 0
    if W <= 0 or H <= 0 or not A.DB.ready then return end
    local open = page:DetailsOpen()
    if open then W = W - 8 end -- room for the scroll indicator
    local kpiH = S.KpiHeight()
    local rh, wh = S.RowH(RECENT_ROW_H, S.Fonts.small), S.RowH(WORTH_ROW_H, S.Fonts.small)
    local searchH, toggleH = searchBox:GetHeight() or 24, toggle:GetHeight() or 24
    place(goBtn, W - goBtn:GetWidth(), 0, goBtn:GetWidth(), searchH)
    place(searchBox, 0, 0, W - goBtn:GetWidth() - GAP, searchH)
    local y = searchH + GAP
    place(kpiRow, 0, y, W, kpiH)
    y = y + kpiH + GAP
    place(wf, 0, y, W, WATERFALL_H)
    y = y + WATERFALL_H + GAP
    -- recent: all rows when there is room (or Details is open and the page scrolls), else as many as fit
    local headH, padB = 30, 4
    local rows = RECENT_ROWS
    if not open then rows = math.max(1, math.min(RECENT_ROWS, math.floor((H - y - GAP - toggleH - headH - padB) / rh))) end
    recentFit = rows
    local recentH = headH + rows * rh + padB
    place(recent, 0, y, W, recentH)
    placeRows(rrows, recent, 26, rh)
    for _, r in ipairs(rrows) do
      r.icon:SetSize(math.min(14, rh - 2), math.min(14, rh - 2))
      r.amount:SetWidth(120)
      r.qty:SetWidth(40)
    end
    more.fs:SetTextColor(C.gold[1], C.gold[2], C.gold[3])
    more:SetSize(more.fs:GetStringWidth() + 8, 16)
    y = y + recentH + GAP
    place(toggle, 0, y, toggle:GetWidth(), toggleH)
    toggle:SetText(open and "^ Details" or "v Details")
    toggle:SetSelected(open)
    hint:ClearAllPoints()
    hint:SetPoint("LEFT", toggle, "RIGHT", 10, 0)
    hint:SetPoint("RIGHT", content, "RIGHT", -6, 0)
    hint:SetShown(not open)
    local bottom = y + toggleH
    det:SetShown(open)
    if open then
      local dy = bottom + GAP
      place(changeTile, 0, 0, W, kpiH, det)
      place(chartPanel, 0, kpiH + GAP, W, CHART_H, det)
      local lowY = kpiH + CHART_H + 2 * GAP
      local lh = S.RowH(WL_ROW_H, S.Fonts.small)
      local lowH = math.max(190, 86 + 16 + 3 * lh + 10)
      place(worthPanel, 0, lowY, WORTH_W, lowH, det)
      place(side, WORTH_W + GAP, lowY, W - WORTH_W - GAP, lowH, det)
      placeRows(wrows, worthPanel, 26, wh)
      for c = 1, 2 do placeRows(wlRows[c], wlCol[c], 16, lh, 0) end
      local blockH = lowY + lowH
      if cdShown > 0 then
        local cdY = blockH + GAP
        local cdH = 26 + cdShown * lh + 8
        place(cdPanel, 0, cdY, W, cdH, det)
        placeRows(cdRows, cdPanel, 26, lh, 8)
        blockH = cdY + cdH
      end
      place(det, 0, dy, W, blockH)
      bottom = dy + blockH
    end
    content:SetSize(W, math.max(H, bottom))
    scroll:SetVerticalScroll(open and math.min(scroll:GetVerticalScroll() or 0, scroll:GetVerticalScrollRange() or 0) or 0)
    if open then layoutWorth() end
    if renderRecent then renderRecent() end
    syncThumb()
  end
  f:SetScript("OnSizeChanged", arrange)
  S.OnRelayout(arrange)

  -- Show or hide the Details block; saved in settings.ledgerDetails.
  function page:SetDetails(on)
    UI.Settings().ledgerDetails = on and true or false
    arrange()
    self:Refresh()
  end

  function page:Refresh()
    local db, now = A.DB.Get(), time()
    local range, char, extra = UI.Range(), UI.state.char, ctx.Extra()
    local rname = RANGE_NAME[range]
    local TL = DD.Tiles(db, range, char, now, extra)
    local L = Q.OpenListings(db, now, char, extra)

    -- KPI tiles: Today, This week and the range, each with the change against the period before
    local function vsPrev(ch, label)
      if ch.prev == nil then return S.Color("all recorded time", "muted") end
      if ch.diff == 0 then return S.Color("same as " .. label, "muted") end
      return S.Signed(ch.diff) .. (ch.pct and S.Color(" (" .. S.Pct(ch.pct, 0) .. ")", "muted") or "") .. S.Color(" vs " .. label, "muted")
    end
    local function tone(ch) return ch.net >= 0 and "green" or "red" end
    tiles[1]:Set("Today", S.Signed(TL.today.net), vsPrev(TL.today, "yesterday"), tone(TL.today))
    tiles[2]:Set("This week", S.Signed(TL.week.net), vsPrev(TL.week, "prev week"), tone(TL.week))
    tiles[3]:Set("Net (" .. range .. ")", S.Signed(TL.range.net),
      vsPrev(TL.range, (range == "session" or range == "today" or range == "reset") and "before" or ("prev " .. range)), tone(TL.range))
    local soon = L.soon > 0 and S.Color(string.format("%d expire within 2h", L.soon), "orange")
      or S.Color("none expire within 2h", "muted")
    tiles[4]:Set("On the AH", U.CoinsShort(L.gold),
      string.format("%d %s, %s", L.count, L.count == 1 and "posting" or "postings", soon), "gold")

    -- Waterfall for the range
    local W = DD.Waterfall(Q.Totals(db, range, char, now, extra))
    wf.text:SetText(S.Color(rname:gsub("^%l", string.upper) .. ":  ", "muted") .. DD.WaterfallText(W, function(v) return U.CoinsShort(v) end)
      :gsub("Net (.*)$", function(v) return "Net " .. S.Color(v, W.net >= 0 and "green" or "red") end))

    -- Recent activity (newest first)
    events = Q.Activity(db, "all", char, now, extra, RECENT_ROWS)
    recentEmpty:SetShown(#events == 0)
    more:SetShown(#events > 0)
    renderRecent(now)

    -- Details: only computed while the block is open
    if self:DetailsOpen() then self:RefreshDetails(db, now, range, char, extra, rname) end
  end

  function page:RefreshDetails(db, now, range, char, extra, rname)
    local RS = A.Results.Cached(db, range, char, now, extra)
    local top = RS.changes[1]
    change.changes = RS.changes
    if top then
      changeTile:Set("Change this week", A.Results.ImpactText(top), UI.ResultsChangeText(top), top.perWeek and "green" or "gold")
    else
      changeTile:Set("Change this week", S.Color("-", "dim"), S.Color("nothing to fix in this range", "muted"), "accent")
    end

    -- Profit curve
    local scoped = Q.Scoped(db, char, now, extra)
    local spec, series = A.Chart.GoldSpec(scoped, M.StartT(range, now), now)
    local cum = series[#series] and series[#series].cum or 0
    if spec.price then spec.price.lineKey = DD.Verdict(cum) end -- green when the period ended up
    chart:SetData(spec)
    chartPanel.title:SetText(("PROFIT CURVE  -  " .. rname):upper())
    chartPanel.total:SetText(#series > 0 and S.Signed(cum) or "")

    -- Net worth per character
    worthData = A.Wallet.PerChar(db, char, now)
    local sum = 0
    for i, r in ipairs(wrows) do
      local d = worthData[i]
      r.d, r.char = d, d and d.char
      if d then
        local names = {}
        for _, w in ipairs(worthData) do names[#names + 1] = w.char end
        r.name:SetText(A.Inventory.ShortName(d.char, names):match("^[^%-]+") or d.char)
        r.val:SetText(U.CoinsShort(d.value))
        local stale = now - d.t > WORTH_STALE
        r:SetAlpha(stale and 0.5 or 1)
      end
    end
    for _, d in ipairs(worthData) do sum = sum + d.value end
    worthEmpty:SetShown(#worthData == 0)
    worthPanel.total:SetText(#worthData > 0 and S.Color(U.CoinsShort(sum), "gold") or "")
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
    if G then
      side.goal:SetText(S.Color("GOAL ", "muted") .. U.CoinsShort(G.goal) .. S.Color(string.format("   %.0f%%", G.frac * 100), "muted"))
      side.eta:SetText(DD.EtaText(G))
      side.bar:SetValue(G.frac, "gold")
    else
      side.goal:SetText(S.Color("No gold goal.  /ahl goal <gold>", "muted"))
    end

    -- Winners and losers by profit
    local WL = DD.Movers(db, range, char, now, extra, WL_ROWS)
    side.none:SetShown(#WL.winners == 0 and #WL.losers == 0)
    for c, list in ipairs({ WL.winners, WL.losers }) do
      for i, r in ipairs(wlRows[c]) do
        local d = list[i]
        r:SetShown(d ~= nil)
        if d then
          r.name:SetText(S.ItemName(d.name, d.itemID, d.link))
          r.val:SetText(S.Signed(d.value))
        end
      end
    end

    -- Profession cooldowns (AHL-68): ready first, then the soonest; every character
    local CDL = A.Cooldowns.List(db, now)
    for i, r in ipairs(cdRows) do
      local d = CDL[i]
      r:SetShown(d ~= nil)
      if d then
        local left = d.ready and S.Color("ready", "green") or S.Color(A.Cooldowns.Left(d.readyAt - now), "muted")
        r:SetText(tostring(d.name) .. " - " .. d.char .. " - " .. left)
      end
    end
    local n = math.min(#CDL, CD_ROWS)
    cdPanel:SetShown(n > 0)
    if n ~= cdShown then cdShown = n; arrange() end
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
